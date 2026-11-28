import Foundation

enum ANCMode: Int, Codable, CaseIterable, Identifiable {
    case normal = 0
    case anc = 1
    case awareness = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .normal: return "关闭"
        case .anc: return "降噪"
        case .awareness: return "透传"
        }
    }

    var symbol: String {
        switch self {
        case .normal: return "ear"
        case .anc: return "waveform.path"
        case .awareness: return "ear.badge.waveform"
        }
    }
}

enum ANCLevel: Int, Codable, CaseIterable, Identifiable {
    case balanced = 0
    case comfort = 1
    case deep = 2
    case dynamic = 3

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .balanced: return "均衡"
        case .comfort: return "轻度"
        case .deep: return "深度"
        case .dynamic: return "动态"
        }
    }
}

struct BatteryState: Codable, Equatable {
    var left: Int?
    var right: Int?
    var caseLevel: Int?
    var chargingLeft = false
    var chargingRight = false
    var chargingCase = false

    var earbudsMin: Int? {
        let values = [left, right].compactMap { $0 }
        return values.isEmpty ? nil : values.min()
    }

    var isCharging: Bool { chargingLeft || chargingRight || chargingCase }
}

struct EarbudsState: Codable, Equatable {
    var connected = false
    var battery = BatteryState()
    var ancMode: ANCMode = .anc
    var ancLevel: ANCLevel = .balanced
    var supportsDynamic = true
    var inEarLeft = false
    var inEarRight = false
    var autoPause = true
    var eqPresetID = 5
    var eqOptions: [Int] = [2, 3, 5, 9]
    var longTapAnc = true
    var ancCycle = 2
    var swipeEnabled = true
    var dualConnect = true
    var soundQuality = 0
    var voiceLanguage = "zh-CN"
    var voiceLanguages: [String] = []
    var deviceModel = ""
    var firmware = ""
    var serial = ""
    var hardware = ""
    var lastUpdate = Date.distantPast

    static func eqName(_ id: Int) -> String {
        switch id {
        case 1: return "默认"
        case 2: return "低音增强"
        case 3: return "高音增强"
        case 5: return "均衡"
        case 9: return "人声"
        default: return "预设 \(id)"
        }
    }
}

enum LinkStatus: String {
    case searching = "未连接"
    case connecting = "连接中…"
    case connected = "已连接"
    case failed = "连接失败"
}

// MARK: - Persistence

enum SharedStore {
    static let appFolderName = "FreeBudsWidget"

    /// Primary (app) location.
    static var appStateURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent(appFolderName).appendingPathComponent("state.json")
    }

    /// Widget container location (sandboxed extension reads from inside its own container).
    static var widgetStateURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home
            .appendingPathComponent("Library/Containers/com.local.freebuds.widget/Data/Library/Application Support/\(appFolderName)/state.json")
    }

    static func write(_ state: EarbudsState) {
        let payload = WidgetPayload(connected: state.connected, battery: state.battery,
                                    ancMode: state.ancMode, ancLevel: state.ancLevel,
                                    inEarLeft: state.inEarLeft, inEarRight: state.inEarRight,
                                    firmware: state.firmware, model: state.deviceModel,
                                    updatedAt: state.lastUpdate)
        guard let data = try? JSONEncoder().encode(payload) else { return }
        for url in [appStateURL, widgetStateURL] {
            let dir = url.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }
}

struct WidgetPayload: Codable, Equatable {
    var connected: Bool
    var battery: BatteryState
    var ancMode: ANCMode
    var ancLevel: ANCLevel
    var inEarLeft: Bool
    var inEarRight: Bool
    var firmware: String
    var model: String
    var updatedAt: Date

    static let empty = WidgetPayload(connected: false, battery: BatteryState(), ancMode: .anc,
                                     ancLevel: .balanced, inEarLeft: false, inEarRight: false,
                                     firmware: "", model: "", updatedAt: .distantPast)

    static func load() -> WidgetPayload {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let candidates = [
            home.appendingPathComponent("Library/Containers/com.local.freebuds.widget/Data/Library/Application Support/\(SharedStore.appFolderName)/state.json"),
            home.appendingPathComponent("Library/Application Support/\(SharedStore.appFolderName)/state.json")
        ]
        for url in candidates {
            if let data = try? Data(contentsOf: url),
               let payload = try? JSONDecoder().decode(WidgetPayload.self, from: data) {
                return payload
            }
        }
        return .empty
    }
}
