import Foundation
import IOBluetooth
import Combine
import WidgetKit

/// 已配对设备里的候选耳机。
enum DeviceLocator {
    struct Candidate: Identifiable, Equatable {
        let address: String
        let name: String
        let connected: Bool

        var id: String { address }
    }

    static let defaultsKey = "deviceAddress"

    /// 列出本机所有已配对、且看起来是华为耳机的设备，在线的排前面。
    static func paired() -> [Candidate] {
        let devices = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        var result: [Candidate] = []
        var seen = Set<String>()

        for device in devices {
            guard let address = device.addressString, !address.isEmpty else { continue }
            let name = device.name ?? ""
            guard !name.isEmpty else { continue }
            guard DeviceCatalog.looksLikeEarbuds(name) else { continue }
            guard seen.insert(address).inserted else { continue }
            result.append(Candidate(address: address, name: name, connected: device.isConnected()))
        }

        return result.sorted { lhs, rhs in
            if lhs.connected != rhs.connected { return lhs.connected }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    static var storedAddress: String? {
        get { UserDefaults.standard.string(forKey: defaultsKey) }
        set {
            if let newValue {
                UserDefaults.standard.set(newValue, forKey: defaultsKey)
            } else {
                UserDefaults.standard.removeObject(forKey: defaultsKey)
            }
        }
    }
}

/// Owns the RFCOMM link to the earbuds and keeps `state` up to date.
/// RFCOMM only works when this code runs inside a proper .app bundle.
final class FreeBudsController: NSObject, ObservableObject, IOBluetoothRFCOMMChannelDelegate {
    static let shared = FreeBudsController()

    static let channelID: BluetoothRFCOMMChannelID = 1

    @Published private(set) var state = EarbudsState()
    @Published private(set) var link: LinkStatus = .searching
    @Published private(set) var lastError: String?
    /// 已配对的候选耳机，设置页用来切换。
    @Published private(set) var candidates: [DeviceLocator.Candidate] = []
    /// 当前连接的蓝牙地址，界面用来高亮。
    @Published private(set) var currentAddress: String?
    @Published var autoReconnect: Bool {
        didSet { UserDefaults.standard.set(autoReconnect, forKey: "autoReconnect") }
    }

    private var device: IOBluetoothDevice?
    private var channel: IOBluetoothRFCOMMChannel?
    private var pendingChannel: IOBluetoothRFCOMMChannel?
    private var rxBuffer: [UInt8] = []
    private var profile = DeviceCatalog.generic

    /// 所有会阻塞的 IOBluetooth 调用都走这个串行队列。
    /// `openConnection` / `closeConnection` / 设备表扫描都会卡住调用者好几秒，
    /// 一旦放在主线程上，界面会直接冻住（耳机未连接时的表现）。
    private let ioQueue = DispatchQueue(label: "com.local.freebuds.io", qos: .utility)
    private var scanInFlight = false
    private var connectInFlight = false
    private var connectStartedAt = Date.distantPast
    private var adoptingAddress: String?
    /// 断开 / 换设备时递增，用来丢弃还在后台跑的那次连接尝试的结果。
    private var ioGeneration = 0
    /// 用户主动点过「断开」后，先别自动连回去。
    private var userDisconnected = false
    /// 自动重连的间隔，失败一次放宽一倍，最多 30 秒。
    private var reconnectDelay: TimeInterval = 8

    private var timer: Timer?
    private var opening = false
    private var openStartedAt = Date.distantPast
    private var lastOpenAttempt = Date.distantPast
    private var lastConnectAttempt = Date.distantPast
    private var lastScan = Date.distantPast
    private var observedConnected = false
    private var connectedAt = Date.distantPast
    private var pollCount = 0
    private var lastWidgetReload = Date.distantPast

    // 握手侦测：用来推断未收录机型到底支持哪些功能。
    private var handshakeAt = Date.distantPast
    private var answered: Set<UInt16> = []
    private var probeDone = false
    private var sawTWSBattery = false

    private override init() {
        autoReconnect = UserDefaults.standard.bool(forKey: "autoReconnect")
        super.init()
        loadCached()
    }

    // MARK: - Lifecycle

    func start() {
        resolveDevice(force: true)

        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        let channel = self.channel
        let device = self.device
        self.channel = nil
        self.device = nil
        ioGeneration += 1
        connectInFlight = false
        ioQueue.async {
            channel?.close()
            device?.closeConnection()
        }
    }

    /// 重新扫描已配对设备并尝试接管。
    func rescan() {
        resolveDevice(force: true)
    }

    /// 手动切换到某台耳机。
    func select(_ candidate: DeviceLocator.Candidate) {
        let channel = self.channel
        let device = self.device
        self.channel = nil
        self.device = nil
        ioQueue.async {
            channel?.close()
            device?.closeConnection()
        }
        observedConnected = false
        state.connected = false
        userDisconnected = false
        ioGeneration += 1
        connectInFlight = false
        reconnectDelay = 8
        lastConnectAttempt = .distantPast
        DeviceLocator.storedAddress = candidate.address
        adopt(candidate)
        link = .connecting
    }

    private func resolveDevice(force: Bool = false) {
        let now = Date()
        if !force, now.timeIntervalSince(lastScan) < 6 { return }
        guard !scanInFlight else { return }
        lastScan = now
        scanInFlight = true

        // 扫描要问 bluetoothd，可能耗时几百毫秒到几秒，必须离开主线程。
        ioQueue.async { [weak self] in
            let candidates = DeviceLocator.paired()
            DispatchQueue.main.async {
                guard let self else { return }
                self.scanInFlight = false
                self.applyScan(candidates)
            }
        }
    }

    private func applyScan(_ list: [DeviceLocator.Candidate]) {
        candidates = list

        if let current = currentAddress,
           let match = list.first(where: { $0.address == current }) {
            if device == nil { adopt(match) }
            return
        }
        if let stored = DeviceLocator.storedAddress,
           let match = list.first(where: { $0.address == stored }) {
            adopt(match)
            return
        }
        if let best = list.first(where: { $0.connected }) ?? list.first {
            adopt(best)
            return
        }

        device = nil
        currentAddress = nil
        adoptingAddress = nil
        link = .searching
        lastError = list.isEmpty ? "没有找到已配对的华为耳机" : nil
    }

    private func adopt(_ candidate: DeviceLocator.Candidate) {
        // 设备对象是异步创建的，这里用 adoptingAddress 挡住重复接管。
        if currentAddress == candidate.address, device != nil || adoptingAddress == candidate.address {
            return
        }

        DeviceLocator.storedAddress = candidate.address
        currentAddress = candidate.address
        adoptingAddress = candidate.address

        profile = DeviceCatalog.match(name: candidate.name) ?? DeviceCatalog.generic
        state.deviceName = candidate.name
        state.profileID = profile.id
        state.caps = profile.caps
        probeDone = false
        sawTWSBattery = false
        answered.removeAll()

        observedConnected = candidate.connected
        if observedConnected { connectedAt = Date().addingTimeInterval(-5) }
        link = observedConnected ? .connecting : .searching
        lastConnectAttempt = .distantPast
        reconnectDelay = 8

        // IOBluetoothDevice(addressString:) 会查系统设备表，同样放到 IO 队列。
        ioQueue.async { [weak self] in
            let device = IOBluetoothDevice(addressString: candidate.address)
            DispatchQueue.main.async {
                guard let self, self.currentAddress == candidate.address else { return }
                self.adoptingAddress = nil
                self.device = device
            }
        }
    }

    func connectNow() {
        userDisconnected = false
        reconnectDelay = 8
        lastConnectAttempt = .distantPast
        requestConnection()
    }

    /// 真正发起连接。`openConnection()` 是同步阻塞的，必须扔到 IO 队列，
    /// 否则耳机没开的时候主线程会一直卡在寻呼超时上。
    private func requestConnection() {
        guard let device, !connectInFlight else { return }
        connectInFlight = true
        connectStartedAt = Date()
        link = .connecting
        let generation = ioGeneration

        ioQueue.async { [weak self] in
            let result = device.openConnection()
            DispatchQueue.main.async {
                guard let self, self.ioGeneration == generation else { return }
                self.connectInFlight = false
                if result == kIOReturnSuccess {
                    self.lastError = nil
                    self.link = .connecting
                    self.reconnectDelay = 8
                } else {
                    self.link = self.observedConnected ? .connecting : .searching
                    // 耳机在盒子里时寻呼一定失败，逐步放宽重试间隔，
                    // 既不至于一直空转，也能在耳机取出后很快连上。
                    self.reconnectDelay = min(self.reconnectDelay * 2, 30)
                }
            }
        }
    }

    func disconnect() {
        let channel = self.channel
        let device = self.device
        self.channel = nil
        ioQueue.async {
            channel?.close()
            device?.closeConnection()
        }
        ioGeneration += 1
        connectInFlight = false
        observedConnected = false
        state.connected = false
        link = .searching
        userDisconnected = true
        reconnectDelay = 8
    }

    // MARK: - Tick

    private func tick() {
        let now = Date()

        if device == nil {
            resolveDevice()
            return
        }

        if opening, now.timeIntervalSince(openStartedAt) > 6 {
            opening = false
            pendingChannel = nil
            lastError = "打开控制通道超时"
        }

        // 兜底：openConnection 理论上会自己超时返回，万一卡太久就把标志放开。
        if connectInFlight, now.timeIntervalSince(connectStartedAt) > 45 {
            connectInFlight = false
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
                applyProbeIfNeeded(now: now)
            }
        } else {
            if observedConnected {
                observedConnected = false
                channel = nil
                pendingChannel = nil
                state.connected = false
                link = .searching
                probeDone = false
                answered.removeAll()
                persist()
            }
            if autoReconnect, !userDisconnected, !connectInFlight,
               now.timeIntervalSince(lastConnectAttempt) > reconnectDelay {
                lastConnectAttempt = now
                requestConnection()
            }
        }
    }

    // MARK: - 能力推断

    /// 未收录的机型：握手时把各功能读一遍，谁没应答就说明不支持，
    /// 界面据此隐藏无效控件。已收录机型以机型表为准，只额外补一个
    /// 例外——机型表标了「无降噪」但设备真的应答了降噪读取（FreeBuds 3）。
    private func applyProbeIfNeeded(now: Date) {
        guard !probeDone, now.timeIntervalSince(handshakeAt) > 3.5 else { return }
        probeDone = true

        // 链路本身要有反应，否则判定不可信。
        guard answered.contains(Cmd.battery) else { return }

        if profile.id == DeviceCatalog.genericID {
            var caps = DeviceCapabilities()
            caps.anc = answered.contains(Cmd.ancRead)
            caps.ancLevels = caps.anc
            caps.ancDynamic = caps.anc
            caps.voiceBoost = caps.anc
            caps.ancCycle = caps.anc && answered.contains(Cmd.ancCycleRead)
            caps.inEar = answered.contains(Cmd.inEar) || answered.contains(Cmd.inEarAlt)
            caps.eq = answered.contains(Cmd.eqRead)
            caps.dualConnect = answered.contains(Cmd.dualRead)
            caps.voiceLanguage = answered.contains(Cmd.voiceRead)
            caps.autoPause = answered.contains(Cmd.autoPauseRead)
            caps.swipe = answered.contains(Cmd.swipeRead)
            caps.longTap = answered.contains(Cmd.longTapRead)
            caps.soundQuality = answered.contains(Cmd.qualityRead)
            caps.twsBattery = sawTWSBattery
            caps.caseBattery = sawTWSBattery
            caps.eqPresets = answered.contains(Cmd.eqRead) ? state.eqOptions : []
            state.caps = caps
        } else if !state.caps.anc, answered.contains(Cmd.ancRead) {
            state.caps.anc = true
            state.caps.ancLevels = true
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
        let frame = Hua.encode(command: command, tlvs: tlvs)

        // writeSync 在通道异常时会阻塞，交给 IO 队列，界面不受影响。
        ioQueue.async { [weak self] in
            var buffer = frame
            let result = buffer.withUnsafeMutableBufferPointer { pointer -> IOReturn in
                channel.writeSync(pointer.baseAddress, length: UInt16(pointer.count))
            }
            guard result != kIOReturnSuccess else { return }
            DispatchQueue.main.async {
                self?.lastError = String(format: "写入 %04X 失败 (%d)", command, result)
            }
        }
    }

    private func handshake() {
        handshakeAt = Date()
        probeDone = false
        answered.removeAll()
        sawTWSBattery = false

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
        answered.insert(packet.command)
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

    /// 电量包有两种形态：
    /// - 真无线机型：TLV 2 = [左, 右, 仓] 三个字节
    /// - 颈挂 / 头戴：只有 TLV 1 的整体电量
    /// 机型表已经说明是哪种时以机型表为准，否则按实际收到的字段判断。
    private func applyBattery(_ packet: Hua.Packet) {
        let tws = packet.tlvs[2]
        let global = packet.tlvs[1]?.first
        let preferGlobal = !state.caps.twsBattery

        var updated = false

        func applyTWS() -> Bool {
            guard let tws else { return false }
            if tws.count >= 3 {
                state.battery.left = Int(tws[0])
                state.battery.right = Int(tws[1])
                state.battery.caseLevel = Int(tws[2])
            } else if tws.count == 2 {
                state.battery.left = Int(tws[0])
                state.battery.right = Int(tws[1])
                state.battery.caseLevel = nil
            } else {
                return false
            }
            state.battery.global = nil
            sawTWSBattery = true
            return true
        }

        func applyGlobal() -> Bool {
            guard let global else { return false }
            state.battery.global = Int(global)
            state.battery.left = nil
            state.battery.right = nil
            state.battery.caseLevel = nil
            sawTWSBattery = false
            return true
        }

        if preferGlobal {
            updated = applyGlobal() || applyTWS()
        } else {
            updated = applyTWS() || applyGlobal()
        }
        guard updated else { return }

        if let charging = packet.tlvs[3] {
            if state.battery.global != nil {
                let on = charging.contains(1)
                state.battery.chargingLeft = on
                state.battery.chargingRight = on
                state.battery.chargingCase = false
            } else {
                state.battery.chargingLeft = charging.count > 0 && charging[0] != 0
                state.battery.chargingRight = charging.count > 1 && charging[1] != 0
                state.battery.chargingCase = charging.count > 2 && charging[2] != 0
            }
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
        // 15 = 机型名，10 = 子型号（形如 BTFT0006-000131）。优先用前者。
        if let data = packet.tlvs[15], let text = readable(data), !text.isEmpty {
            state.deviceModel = text
        } else if let data = packet.tlvs[0x0A], let text = readable(data), !text.isEmpty {
            state.deviceModel = text
        }
        persist()
    }

    /// 设备上报的字符串可能是 UTF-8，也可能是国标编码。
    private func readable(_ data: [UInt8]) -> String? {
        if let text = String(bytes: data, encoding: .utf8) { return text }
        let gbk = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        return String(bytes: data, encoding: String.Encoding(rawValue: gbk))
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
        guard state.caps.anc else { return }
        // 单字节写模式：设备自行选择合适档位，透传/关闭都更稳。
        send(Cmd.ancWrite, [(1, [UInt8(mode.rawValue)])])
        state.ancMode = mode
        switch mode {
        case .normal:
            state.ancLevel = .balanced
        case .awareness:
            if state.caps.voiceBoost {
                // 透传两档：1 语音增强 / 2 普通
                if state.ancLevel != .comfort && state.ancLevel != .deep {
                    state.ancLevel = .comfort
                }
            } else {
                // 没有语音增强的机型只有「普通」一档
                state.ancLevel = .deep
            }
        case .anc:
            break
        }
        state.lastUpdate = Date()
        persist()
    }

    func setANCLevel(_ level: ANCLevel) {
        guard state.caps.anc, state.caps.ancLevels else { return }
        switch state.ancMode {
        case .normal:
            return
        case .anc:
            send(Cmd.ancWrite, [(1, [UInt8(ANCMode.anc.rawValue), UInt8(level.rawValue)])])
            state.ancLevel = level
        case .awareness:
            if state.caps.voiceBoost {
                let mapped: ANCLevel = level == .deep ? .deep : .comfort
                send(Cmd.ancWrite, [(1, [UInt8(ANCMode.awareness.rawValue), UInt8(mapped.rawValue)])])
                state.ancLevel = mapped
            } else {
                send(Cmd.ancWrite, [(1, [UInt8(ANCMode.awareness.rawValue), UInt8(ANCLevel.deep.rawValue)])])
                state.ancLevel = .deep
            }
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
