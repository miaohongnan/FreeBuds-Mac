import Foundation
import IOBluetooth
import Combine
import WidgetKit

/// Owns the RFCOMM link to the earbuds and keeps `state` up to date.
/// RFCOMM only works when this code runs inside a proper .app bundle.
final class FreeBudsController: NSObject, ObservableObject, IOBluetoothRFCOMMChannelDelegate {
    static let shared = FreeBudsController()

    static let deviceAddress = "94-08-C7-9D-D6-0A"
    static let channelID: BluetoothRFCOMMChannelID = 1

    @Published private(set) var state = EarbudsState()
    @Published private(set) var link: LinkStatus = .searching
    @Published private(set) var lastError: String?
    @Published var autoReconnect: Bool {
        didSet { UserDefaults.standard.set(autoReconnect, forKey: "autoReconnect") }
    }

    private var device: IOBluetoothDevice?
    private var channel: IOBluetoothRFCOMMChannel?
    private var pendingChannel: IOBluetoothRFCOMMChannel?
    private var rxBuffer: [UInt8] = []

    private var timer: Timer?
    private var opening = false
    private var openStartedAt = Date.distantPast
    private var lastOpenAttempt = Date.distantPast
    private var lastConnectAttempt = Date.distantPast
    private var observedConnected = false
    private var connectedAt = Date.distantPast
    private var pollCount = 0
    private var lastWidgetReload = Date.distantPast

    private override init() {
        autoReconnect = UserDefaults.standard.bool(forKey: "autoReconnect")
        super.init()
        loadCached()
    }

    // MARK: - Lifecycle

    func start() {
        device = IOBluetoothDevice(addressString: Self.deviceAddress)
        observedConnected = device?.isConnected() ?? false
        if observedConnected { connectedAt = Date().addingTimeInterval(-5) }
        link = observedConnected ? .connecting : .searching

        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        tick()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        channel?.close()
        channel = nil
        device?.closeConnection()
    }

    func connectNow() {
        guard let device else { return }
        lastConnectAttempt = Date()
        link = .connecting
        let result = device.openConnection()
        if result != kIOReturnSuccess {
            lastError = "连接失败 (\(result))"
        }
    }

    func disconnect() {
        channel?.close()
        channel = nil
        device?.closeConnection()
        observedConnected = false
        state.connected = false
        link = .searching
    }

    // MARK: - Tick

    private func tick() {
        guard device != nil else { return }
        let now = Date()

        if opening, now.timeIntervalSince(openStartedAt) > 6 {
            opening = false
            pendingChannel = nil
            lastError = "打开控制通道超时"
        }

        if let device, device.isConnected() {
            if !observedConnected {
                observedConnected = true
                connectedAt = now
                link = .connecting
            }

            if channel == nil, !opening,
               now.timeIntervalSince(connectedAt) >= 2.0,
               now.timeIntervalSince(lastOpenAttempt) >= 2.0 {
                openChannel()
            }

            if let channel, channel.isOpen() {
                link = .connected
                if !state.connected {
                    state.connected = true
                    state.lastUpdate = now
                }
                pollCount += 1
                send(Cmd.battery)
                if pollCount % 5 == 0 { send(Cmd.ancRead) }
            }
        } else {
            if observedConnected {
                observedConnected = false
                channel = nil
                pendingChannel = nil
                state.connected = false
                link = .searching
                persist()
            }
            if autoReconnect, now.timeIntervalSince(lastConnectAttempt) > 8 {
                lastConnectAttempt = now
                let result = device?.openConnection() ?? kIOReturnError
                if result == kIOReturnSuccess {
                    link = .connecting
                }
            }
        }
    }

    // MARK: - Channel

    private func openChannel() {
        guard let device else { return }
        opening = true
        openStartedAt = Date()
        lastOpenAttempt = Date()

        var rfcomm: IOBluetoothRFCOMMChannel?
        let result = device.openRFCOMMChannelAsync(&rfcomm, withChannelID: Self.channelID, delegate: self)
        if result == kIOReturnSuccess {
            pendingChannel = rfcomm
        } else {
            opening = false
            pendingChannel = nil
            lastError = "打开控制通道失败 (\(result))"
        }
    }

    func rfcommChannelOpenComplete(_ rfcommChannel: IOBluetoothRFCOMMChannel!, status error: IOReturn) {
        DispatchQueue.main.async {
            self.opening = false
            self.pendingChannel = nil
            if error == kIOReturnSuccess {
                self.channel = rfcommChannel
                self.rxBuffer.removeAll()
                self.state.connected = true
                self.link = .connected
                self.lastError = nil
                self.handshake()
            } else {
                self.channel = nil
                self.lastError = "控制通道状态 \(error)"
            }
        }
    }

    func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        DispatchQueue.main.async {
            self.channel = nil
            self.state.connected = false
            self.link = self.observedConnected ? .connecting : .searching
            // Allow a quick retry on the next tick.
            self.lastOpenAttempt = Date().addingTimeInterval(-3)
            self.persist()
        }
    }

    func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel!,
                           data dataPointer: UnsafeMutableRawPointer!,
                           length dataLength: Int) {
        guard let dataPointer, dataLength > 0 else { return }
        let bytes = Array(UnsafeBufferPointer(start: dataPointer.assumingMemoryBound(to: UInt8.self),
                                              count: dataLength))
        DispatchQueue.main.async {
            self.rxBuffer.append(contentsOf: bytes)
            for packet in Hua.drain(buffer: &self.rxBuffer) {
                self.handle(packet)
            }
        }
    }

    // MARK: - Sending

    private func send(_ command: UInt16, _ tlvs: [(UInt8, [UInt8])] = []) {
        guard let channel, channel.isOpen() else { return }
        var frame = Hua.encode(command: command, tlvs: tlvs)
        let result = frame.withUnsafeMutableBufferPointer { buffer -> IOReturn in
            channel.writeSync(buffer.baseAddress, length: UInt16(buffer.count))
        }
        if result != kIOReturnSuccess {
            lastError = String(format: "写入 %04X 失败 (%d)", command, result)
        }
    }

    private func handshake() {
        let commands: [UInt16] = [
            Cmd.deviceInfo, Cmd.battery, Cmd.ancRead, Cmd.autoPauseRead,
            Cmd.longTapRead, Cmd.ancCycleRead, Cmd.swipeRead, Cmd.eqRead,
            Cmd.qualityRead, Cmd.dualRead, Cmd.voiceRead
        ]
        for (index, command) in commands.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(index) * 0.12) { [weak self] in
                self?.send(command)
            }
        }
    }

    // MARK: - Incoming

    private func handle(_ packet: Hua.Packet) {
        switch packet.command {
        case Cmd.battery, Cmd.batteryChanged:
            applyBattery(packet)
        case Cmd.ancRead:
            applyANC(packet)
        case Cmd.inEar:
            applyInEar(packet)
        case Cmd.inEarAlt:
            applyInEarAlt(packet)
        case Cmd.deviceInfo:
            applyInfo(packet)
        case Cmd.autoPauseRead:
            if let value = packet.tlvs[1]?.first {
                state.autoPause = value != 0
                persist()
            }
        case Cmd.longTapRead:
            applyLongTap(packet)
        case Cmd.ancCycleRead:
            if let value = packet.tlvs[1]?.first {
                state.ancCycle = Int(value)
                persist()
            }
        case Cmd.swipeRead:
            if let value = packet.tlvs[1]?.first {
                state.swipeEnabled = value == 0
                persist()
            }
        case Cmd.eqRead:
            applyEQ(packet)
        case Cmd.qualityRead:
            if let value = packet.tlvs[2]?.first {
                state.soundQuality = Int(value)
                persist()
            }
        case Cmd.dualRead:
            if let value = packet.tlvs[1]?.first {
                state.dualConnect = value != 0
                persist()
            }
        case Cmd.voiceRead:
            if let data = packet.tlvs[3], let text = String(bytes: data, encoding: .utf8) {
                state.voiceLanguages = text.split(separator: ",").map(String.init)
                if let current = state.voiceLanguages.first {
                    state.voiceLanguage = current
                }
                persist()
            }
        default:
            break
        }
    }

    private func applyBattery(_ packet: Hua.Packet) {
        guard let values = packet.tlvs[2], values.count >= 3 else { return }
        state.battery.left = Int(values[0])
        state.battery.right = Int(values[1])
        state.battery.caseLevel = Int(values[2])
        if let charging = packet.tlvs[3] {
            state.battery.chargingLeft = charging.count > 0 && charging[0] != 0
            state.battery.chargingRight = charging.count > 1 && charging[1] != 0
            state.battery.chargingCase = charging.count > 2 && charging[2] != 0
        }
        state.lastUpdate = Date()
        persist()
    }

    private func applyANC(_ packet: Hua.Packet) {
        guard let values = packet.tlvs[1], !values.isEmpty else { return }
        if values.count >= 2 {
            state.ancLevel = ANCLevel(rawValue: Int(values[0])) ?? state.ancLevel
            state.ancMode = ANCMode(rawValue: Int(values[1])) ?? state.ancMode
        } else {
            state.ancMode = ANCMode(rawValue: Int(values[0])) ?? state.ancMode
        }
        state.lastUpdate = Date()
        persist()
    }

    private func applyInEar(_ packet: Hua.Packet) {
        if let left = packet.tlvs[8]?.first { state.inEarLeft = left == 1 }
        if let right = packet.tlvs[9]?.first { state.inEarRight = right == 1 }
        state.lastUpdate = Date()
        persist()
    }

    private func applyInEarAlt(_ packet: Hua.Packet) {
        if let left = packet.tlvs[1]?.first { state.inEarLeft = left == 1 }
        if let right = packet.tlvs[2]?.first { state.inEarRight = right == 1 }
        state.lastUpdate = Date()
        persist()
    }

    private func applyInfo(_ packet: Hua.Packet) {
        if let data = packet.tlvs[7], let text = String(bytes: data, encoding: .utf8) { state.firmware = text }
        if let data = packet.tlvs[3], let text = String(bytes: data, encoding: .utf8) { state.hardware = text }
        if let data = packet.tlvs[9], let text = String(bytes: data, encoding: .utf8) { state.serial = text }
        if let data = packet.tlvs[0x0A], let text = String(bytes: data, encoding: .utf8) { state.deviceModel = text }
        persist()
    }

    private func applyLongTap(_ packet: Hua.Packet) {
        let left = packet.tlvs[1]?.first
        let right = packet.tlvs[2]?.first
        state.longTapAnc = (left == 10) || (right == 10)
        persist()
    }

    private func applyEQ(_ packet: Hua.Packet) {
        if let value = packet.tlvs[2]?.first {
            state.eqPresetID = Int(Int8(bitPattern: value))
        }
        if let options = packet.tlvs[3] {
            state.eqOptions = options.map { Int(Int8(bitPattern: $0)) }
        }
        persist()
    }

    // MARK: - Commands from UI

    func setANC(mode: ANCMode) {
        // 单字节写模式：设备自行选择合适档位，透传/关闭都更稳。
        send(Cmd.ancWrite, [(1, [UInt8(mode.rawValue)])])
        state.ancMode = mode
        switch mode {
        case .normal:
            state.ancLevel = .balanced
        case .awareness:
            // 透传只有两档：1 语音增强 / 2 普通；越界值设备会直接忽略。
            if state.ancLevel != .comfort && state.ancLevel != .deep {
                state.ancLevel = .comfort
            }
        case .anc:
            break
        }
        state.lastUpdate = Date()
        persist()
    }

    func setANCLevel(_ level: ANCLevel) {
        switch state.ancMode {
        case .normal:
            return
        case .anc:
            send(Cmd.ancWrite, [(1, [UInt8(ANCMode.anc.rawValue), UInt8(level.rawValue)])])
            state.ancLevel = level
        case .awareness:
            let mapped: ANCLevel = level == .deep ? .deep : .comfort
            send(Cmd.ancWrite, [(1, [UInt8(ANCMode.awareness.rawValue), UInt8(mapped.rawValue)])])
            state.ancLevel = mapped
        }
        state.lastUpdate = Date()
        persist()
    }

    func setEQ(_ presetID: Int) {
        send(Cmd.eqWrite, [(1, [UInt8(truncatingIfNeeded: presetID)])])
        state.eqPresetID = presetID
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.send(Cmd.eqRead)
        }
        persist()
    }

    func setAutoPause(_ enabled: Bool) {
        send(Cmd.autoPauseWrite, [(1, [enabled ? 1 : 0])])
        state.autoPause = enabled
        persist()
    }

    func setLongTapAnc(_ enabled: Bool) {
        let value: UInt8 = enabled ? 10 : 0xFF
        send(Cmd.longTapWrite, [(1, [value])])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.send(Cmd.longTapWrite, [(2, [value])])
        }
        state.longTapAnc = enabled
        persist()
    }

    func setAncCycle(_ value: Int) {
        let raw = UInt8(truncatingIfNeeded: value)
        send(Cmd.ancCycleWrite, [(1, [raw])])
        send(Cmd.ancCycleWrite, [(2, [raw])])
        state.ancCycle = value
        persist()
    }

    func setSwipeEnabled(_ enabled: Bool) {
        let value: UInt8 = enabled ? 0 : 0xFF
        send(Cmd.swipeWrite, [(1, [value]), (2, [value])])
        state.swipeEnabled = enabled
        persist()
    }

    func setSoundQuality(_ quality: Int) {
        send(Cmd.qualityWrite, [(1, [UInt8(truncatingIfNeeded: quality)])])
        state.soundQuality = quality
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.send(Cmd.qualityRead)
        }
        persist()
    }

    func setDualConnect(_ enabled: Bool) {
        send(Cmd.dualWrite, [(1, [enabled ? 1 : 0])])
        state.dualConnect = enabled
        persist()
    }

    func setVoiceLanguage(_ language: String) {
        send(Cmd.voiceWrite, [(1, Array(language.utf8)), (2, [1])])
        state.voiceLanguage = language
        persist()
    }

    func refreshAll() {
        handshake()
    }

    // MARK: - Persistence

    private func loadCached() {
        let payload = WidgetPayload.load()
        guard payload.updatedAt != .distantPast else { return }
        state.battery = payload.battery
        state.ancMode = payload.ancMode
        state.ancLevel = payload.ancLevel
        state.inEarLeft = payload.inEarLeft
        state.inEarRight = payload.inEarRight
        state.firmware = payload.firmware
        state.deviceModel = payload.model
        state.lastUpdate = payload.updatedAt
    }

    private func persist() {
        SharedStore.write(state)
        let now = Date()
        if now.timeIntervalSince(lastWidgetReload) > 30 {
            lastWidgetReload = now
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}
