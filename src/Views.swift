import SwiftUI
import AppKit

// MARK: - Small components

struct StatusDot: View {
    let color: Color
    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 6, height: 6)
            .shadow(color: color.opacity(0.7), radius: 3)
    }
}

struct BatteryRing: View {
    let title: String
    let value: Int?
    let charging: Bool
    var size: CGFloat = 66

    private var ringColor: Color {
        guard let value else { return Color.gray.opacity(0.35) }
        if value <= 10 { return .red }
        if value <= 20 { return .orange }
        return .green
    }

    var body: some View {
        VStack(spacing: 7) {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.08), lineWidth: 7)
                Circle()
                    .trim(from: 0, to: max(0.02, CGFloat(value ?? 0) / 100.0))
                    .stroke(
                        AngularGradient(colors: [ringColor.opacity(0.75), ringColor],
                                        center: .center, startAngle: .degrees(-90), endAngle: .degrees(270)),
                        style: StrokeStyle(lineWidth: 7, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut(duration: 0.45), value: value)

                VStack(spacing: 0) {
                    if charging {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.yellow)
                    }
                    Text(value.map { "\($0)" } ?? "--")
                        .font(.system(size: size * 0.25, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(value == nil ? .secondary : .primary)
                }
            }
            .frame(width: size, height: size)

            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }
}

struct InEarBadge: View {
    let side: String
    let inEar: Bool
    var available: Bool = true

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(available ? (inEar ? Color.green : Color.secondary.opacity(0.25))
                                : Color.secondary.opacity(0.15))
                .frame(width: 5, height: 5)
            Text(available ? "\(side) \(inEar ? "佩戴" : "摘下")" : "\(side) --")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(available ? (inEar ? Color.primary : Color.secondary)
                                           : Color.secondary.opacity(0.55))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
    }
}

struct SegmentButton: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(selected ? Color.accentColor : Color.primary.opacity(0.05))
                )
                .foregroundStyle(selected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }
}

struct ChipButton: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(
                    Capsule().fill(selected ? Color.accentColor.opacity(0.9) : Color.primary.opacity(0.06))
                )
                .foregroundStyle(selected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Status content (popover + floating panel)

struct StatusContent: View {
    @ObservedObject var controller: FreeBudsController
    var compact: Bool = false

    private var isOnline: Bool { controller.link == .connected }

    private var linkColor: Color {
        switch controller.link {
        case .connected: return .green
        case .connecting: return .orange
        case .failed: return .red
        case .searching: return .secondary
        }
    }

    private var ancLevels: [ANCLevel] {
        guard controller.state.caps.ancLevels else { return [] }
        return controller.state.caps.ancDynamic ? [.dynamic, .deep, .balanced, .comfort] : [.deep, .balanced, .comfort]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 14 : 16) {
            header
            batteryRow
            ancSection
            footerRow
            Divider().opacity(0.5)
            actionRow
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [.accentColor.opacity(0.30), .accentColor.opacity(0.06)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "headphones")
                    .font(.system(size: 16, weight: .medium))
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 2) {
                Text(controller.state.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                HStack(spacing: 5) {
                    StatusDot(color: linkColor)
                    Text(controller.link.rawValue)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if controller.link == .connected {
                Button("断开") { controller.disconnect() }
                    .buttonStyle(.borderless)
                    .font(.system(size: 11))
            } else {
                Button("连接") { controller.connectNow() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .font(.system(size: 11))
            }
        }
    }

    // MARK: Battery

    @ViewBuilder
    private var batteryRow: some View {
        HStack(alignment: .center, spacing: 0) {
            if controller.state.caps.twsBattery {
                BatteryRing(title: "左耳", value: isOnline ? controller.state.battery.left : nil,
                            charging: isOnline && controller.state.battery.chargingLeft,
                            size: compact ? 66 : 72)
                    .frame(maxWidth: .infinity)
                BatteryRing(title: "右耳", value: isOnline ? controller.state.battery.right : nil,
                            charging: isOnline && controller.state.battery.chargingRight,
                            size: compact ? 66 : 72)
                    .frame(maxWidth: .infinity)
                if controller.state.caps.caseBattery {
                    BatteryRing(title: "充电盒", value: isOnline ? controller.state.battery.caseLevel : nil,
                                charging: isOnline && controller.state.battery.chargingCase,
                                size: compact ? 66 : 72)
                        .frame(maxWidth: .infinity)
                }
            } else {
                // 颈挂 / 头戴：设备只给一个整体电量
                BatteryRing(title: "电量", value: isOnline ? controller.state.battery.headline : nil,
                            charging: isOnline && controller.state.battery.isCharging,
                            size: compact ? 78 : 84)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: ANC

    @ViewBuilder
    private var ancSection: some View {
        if controller.state.caps.anc {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("降噪")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if controller.state.ancMode == .anc, controller.state.caps.ancDynamic {
                        Text("自适应")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 4) {
                    ForEach(ANCMode.allCases) { mode in
                        SegmentButton(title: mode.title, selected: controller.state.ancMode == mode) {
                            controller.setANC(mode: mode)
                        }
                    }
                }

                switch controller.state.ancMode {
                case .anc:
                    if !ancLevels.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(ancLevels) { level in
                                ChipButton(title: level.title, selected: controller.state.ancLevelSelection == level) {
                                    controller.setANCLevel(level)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.top, 2)
                    }
                case .awareness:
                    if controller.state.caps.voiceBoost {
                        HStack(spacing: 6) {
                            ChipButton(title: "语音增强", selected: controller.state.ancLevel == .comfort) {
                                controller.setANCLevel(.comfort)
                            }
                            ChipButton(title: "普通", selected: controller.state.ancLevel == .deep) {
                                controller.setANCLevel(.deep)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.top, 2)
                    }
                case .normal:
                    EmptyView()
                }
            }
            .opacity(isOnline ? 1 : 0.4)
            .disabled(!isOnline)
        }
    }

    // MARK: In-ear + auto pause

    @ViewBuilder
    private var footerRow: some View {
        if controller.state.caps.inEar || controller.state.caps.autoPause {
            HStack(spacing: 8) {
                if controller.state.caps.inEar {
                    InEarBadge(side: "L", inEar: controller.state.inEarLeft, available: isOnline)
                    InEarBadge(side: "R", inEar: controller.state.inEarRight, available: isOnline)
                }
                Spacer(minLength: 0)
                if controller.state.caps.autoPause {
                    Toggle(isOn: Binding(get: { controller.state.autoPause },
                                         set: { controller.setAutoPause($0) })) {
                        Text("摘下暂停")
                            .font(.system(size: 10))
                    }
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .disabled(!isOnline)
                    .opacity(isOnline ? 1 : 0.4)
                }
            }
        }
    }

    // MARK: Actions

    private var actionRow: some View {
        HStack(spacing: 8) {
            Button {
                AppDelegate.shared?.openSettings()
            } label: {
                Label("设置", systemImage: "gearshape")
                    .font(.system(size: 11))
            }
            .buttonStyle(.borderless)

            Button {
                AppDelegate.shared?.togglePanel()
            } label: {
                Label("面板", systemImage: "rectangle.on.rectangle")
                    .font(.system(size: 11))
            }
            .buttonStyle(.borderless)

            Spacer()

            Button {
                NSApp.terminate(nil)
            } label: {
                Image(systemName: "power")
                    .font(.system(size: 11))
            }
            .buttonStyle(.borderless)
            .help("退出")
        }
        .foregroundStyle(.secondary)
    }
}

// MARK: - Popover

struct PopoverView: View {
    @ObservedObject var controller: FreeBudsController

    var body: some View {
        StatusContent(controller: controller, compact: true)
            .padding(16)
            .frame(width: 330)
    }
}

// MARK: - Floating desktop card

struct FloatingCardView: View {
    @ObservedObject var controller: FreeBudsController

    var body: some View {
        StatusContent(controller: controller, compact: false)
            .padding(18)
            .frame(width: 330)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(.ultraThinMaterial)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(
                        LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.06)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1
                    )
            )
            .shadow(color: .black.opacity(0.25), radius: 22, y: 10)
    }
}

// MARK: - Settings

final class SettingsModel: ObservableObject {
    @Published var launchAtLogin = LaunchAgent.isEnabled
    @Published var panelVisible = UserDefaults.standard.object(forKey: "panelVisible") as? Bool ?? true
    @Published var panelOnTop = UserDefaults.standard.bool(forKey: "panelOnTop")
}

/// 设置页的分组卡片。
///
/// 不用 `Form` + `Section`：`formStyle(.grouped)` 需要 macOS 13，而 macOS 12 上
/// 默认的 Form 是老的扁平布局（没有分组底色、控件顶到边缘）。自己画一套卡片，
/// macOS 12 / 13 / 14 上观感完全一致，也不用再为 FormStyle 做版本判断。
struct SettingsCard<Content: View>: View {
    private let title: String
    private let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 12)

            VStack(alignment: .leading, spacing: 10) {
                content
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )
        }
    }
}

struct SettingsView: View {
    @ObservedObject var controller: FreeBudsController
    @ObservedObject private var model = SettingsModel()

    private var state: EarbudsState { controller.state }

    private var ancLevelOptions: [ANCLevel] {
        state.caps.ancDynamic ? [.dynamic, .deep, .balanced, .comfort] : [.deep, .balanced, .comfort]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SettingsCard("设备") {
                    InfoRow("当前设备") {
                        if controller.candidates.count > 1 {
                            Picker("", selection: Binding(get: { controller.currentAddress ?? "" },
                                                          set: { address in
                                                              if let picked = controller.candidates.first(where: { $0.address == address }) {
                                                                  controller.select(picked)
                                                              }
                                                          })) {
                                ForEach(controller.candidates) { candidate in
                                    Text(candidate.name).tag(candidate.address)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .frame(width: 190)
                        } else {
                            Text(controller.state.title)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    InfoRow("机型", value: state.profileName)
                    if state.profileID == DeviceCatalog.genericID {
                        Text("未收录的型号，功能由设备实际应答推断。")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Spacer()
                        Button("重新扫描") { controller.rescan() }
                            .controlSize(.small)
                    }
                }

                SettingsCard("连接") {
                    switchRow("自动连接此 Mac", isOn: $controller.autoReconnect)
                    InfoRow("状态", muted: true) {
                        HStack(spacing: 6) {
                            Text(controller.link.rawValue)
                            Button("重新读取") { controller.refreshAll() }
                                .buttonStyle(.borderless)
                        }
                    }
                }

                if state.caps.anc {
                    SettingsCard("降噪") {
                        pickerRow("模式", selection: Binding(get: { state.ancMode },
                                                             set: { controller.setANC(mode: $0) })) {
                            ForEach(ANCMode.allCases) { Text($0.title).tag($0) }
                        }
                        if state.ancMode == .anc, state.caps.ancLevels {
                            pickerRow("等级", selection: Binding(get: { state.ancLevelSelection },
                                                                 set: { controller.setANCLevel($0) })) {
                                ForEach(ancLevelOptions, id: \.self) { Text($0.title).tag($0) }
                            }
                        } else if state.ancMode == .awareness, state.caps.voiceBoost {
                            pickerRow("透传档位", selection: Binding(get: { state.ancLevel },
                                                                     set: { controller.setANCLevel($0) })) {
                                Text("语音增强").tag(ANCLevel.comfort)
                                Text("普通").tag(ANCLevel.deep)
                            }
                        }

                        if state.caps.longTap {
                            switchRow("长按切换降噪", isOn: Binding(get: { state.longTapAnc },
                                                                set: { controller.setLongTapAnc($0) }))
                        }
                        if state.caps.ancCycle {
                            pickerRow("长按循环", selection: Binding(get: { state.ancCycle },
                                                                     set: { controller.setAncCycle($0) })) {
                                Text("关闭 + 降噪").tag(1)
                                Text("循环全部").tag(2)
                                Text("降噪 + 透传").tag(3)
                                Text("关闭 + 透传").tag(4)
                            }
                        }
                    }
                }

                if state.caps.swipe || state.caps.autoPause {
                    SettingsCard("手势与佩戴") {
                        if state.caps.swipe {
                            switchRow("滑动调节音量", isOn: Binding(get: { state.swipeEnabled },
                                                                set: { controller.setSwipeEnabled($0) }))
                        }
                        if state.caps.autoPause {
                            switchRow("摘下耳机自动暂停", isOn: Binding(get: { state.autoPause },
                                                                  set: { controller.setAutoPause($0) }))
                        }
                    }
                }

                if state.caps.eq || state.caps.soundQuality {
                    SettingsCard("音质") {
                        if state.caps.eq {
                            pickerRow("EQ 预设", selection: Binding(get: { state.eqSelection },
                                                                    set: { controller.setEQ($0) })) {
                                ForEach(state.availableEQPresets, id: \.self) { id in
                                    Text(EarbudsState.eqName(id)).tag(id)
                                }
                            }
                        }
                        if state.caps.soundQuality {
                            pickerRow("音质偏好", selection: Binding(get: { state.soundQuality },
                                                                 set: { controller.setSoundQuality($0) })) {
                                Text("连接稳定").tag(0)
                                Text("音质优先").tag(1)
                            }
                        }
                    }
                }

                if state.caps.dualConnect || state.caps.voiceLanguage {
                    SettingsCard("多设备") {
                        if state.caps.dualConnect {
                            switchRow("双设备连接", isOn: Binding(get: { state.dualConnect },
                                                               set: { controller.setDualConnect($0) }))
                        }
                        if state.caps.voiceLanguage, !state.voiceLanguages.isEmpty {
                            pickerRow("语音语言", selection: Binding(get: { state.voiceLanguage },
                                                                     set: { controller.setVoiceLanguage($0) })) {
                                ForEach(state.voiceLanguages, id: \.self) { Text($0).tag($0) }
                            }
                        }
                    }
                }

                SettingsCard("设备信息") {
                    InfoRow("型号", value: state.deviceModel.isEmpty ? "—" : state.deviceModel)
                    InfoRow("固件", value: state.firmware.isEmpty ? "—" : state.firmware)
                    InfoRow("硬件", value: state.hardware.isEmpty ? "—" : state.hardware)
                    InfoRow("序列号", value: state.serial.isEmpty ? "—" : state.serial)
                    InfoRow("更新时间", value: state.lastUpdate == .distantPast
                            ? "—" : state.lastUpdate.formatted(date: .omitted, time: .standard))
                }

                SettingsCard("通用") {
                    switchRow("开机自动启动", isOn: $model.launchAtLogin)
                        .onValueChange(of: model.launchAtLogin) { newValue in
                            UserDefaults.standard.set(newValue, forKey: "launchAtLogin")
                            LaunchAgent.set(newValue)
                        }
                    switchRow("显示桌面面板", isOn: $model.panelVisible)
                        .onValueChange(of: model.panelVisible) { newValue in
                            AppDelegate.shared?.setPanelVisible(newValue)
                        }
                    switchRow("面板总在最前", isOn: $model.panelOnTop)
                        .onValueChange(of: model.panelOnTop) { newValue in
                            AppDelegate.shared?.setPanelOnTop(newValue)
                        }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 440, height: 660)
    }

    // MARK: - Rows

    private func switchRow(_ title: String, isOn: Binding<Bool>) -> some View {
        InfoRow(title) {
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }

    private func pickerRow<S: Hashable, C: View>(_ title: String,
                                                 selection: Binding<S>,
                                                 @ViewBuilder content: () -> C) -> some View {
        InfoRow(title) {
            Picker("", selection: selection, content: content)
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 170)
        }
    }
}

// MARK: - Launch at login

enum LaunchAgent {
    static let label = "com.local.freebuds.launcher"

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var currentProgram: String? {
        guard let text = try? String(contentsOf: plistURL, encoding: .utf8),
              let start = text.range(of: "<string>/"),
              let end = text.range(of: "</string>", range: start.upperBound..<text.endIndex)
        else { return nil }
        return String(text[start.lowerBound..<end.lowerBound])
            .replacingOccurrences(of: "<string>", with: "")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func set(_ enabled: Bool) {
        if enabled {
            let installed = "/Applications/FreeBuds.app"
            let appPath = FileManager.default.fileExists(atPath: installed)
                ? installed : Bundle.main.bundlePath
            let exe = appPath + "/Contents/MacOS/FreeBuds"
            let plist = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0">
            <dict>
                <key>Label</key><string>\(label)</string>
                <key>ProgramArguments</key><array><string>\(exe)</string></array>
                <key>RunAtLoad</key><true/>
                <key>ProcessType</key><string>Interactive</string>
            </dict>
            </plist>
            """
            try? FileManager.default.createDirectory(at: plistURL.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            try? plist.write(to: plistURL, atomically: true, encoding: .utf8)
            // 这里故意不 launchctl load：RunAtLoad 会立刻再拉起一个进程，
            // 和当前正在运行的实例抢同一条 RFCOMM 通道。写好 plist 就够了，
            // 下次登录生效。
        } else {
            runLaunchctl(["unload", plistURL.path])
            try? FileManager.default.removeItem(at: plistURL)
        }
    }

    private static func runLaunchctl(_ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        try? process.run()
        process.waitUntilExit()
    }
}
