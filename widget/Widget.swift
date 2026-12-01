import WidgetKit
import SwiftUI

// MARK: - 跨系统版本兼容
//
// `containerBackground` 是 macOS 14 才有的 API（连 macOS 13 SDK 里都没有），
// 所以既要判断运行期版本，也要用 `#if compiler` 兜住用旧 SDK 编译的情况。

extension View {
    @ViewBuilder
    func widgetBackground<Background: View>(@ViewBuilder _ background: () -> Background) -> some View {
        #if compiler(>=5.9)
        if #available(macOS 14.0, *) {
            self.containerBackground(for: .widget, content: background)
        } else {
            ZStack { background(); self }
        }
        #else
        ZStack { background(); self }
        #endif
    }
}

// MARK: - Shared payload (mirrors src/Model.swift; the widget must not link IOBluetooth)

struct WidgetBattery: Codable, Equatable {
    var left: Int?
    var right: Int?
    var caseLevel: Int?
    var chargingLeft = false
    var chargingRight = false
    var chargingCase = false
}

enum WidgetANC: Int, Codable {
    case normal = 0
    case anc = 1
    case awareness = 2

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

enum WidgetLevel: Int, Codable {
    case balanced = 0
    case comfort = 1
    case deep = 2
    case dynamic = 3

    var title: String {
        switch self {
        case .balanced: return "均衡"
        case .comfort: return "轻度"
        case .deep: return "深度"
        case .dynamic: return "动态"
        }
    }
}

struct WidgetData: Codable, Equatable {
    var connected: Bool = false
    var battery = WidgetBattery()
    var ancMode: WidgetANC = .anc
    var ancLevel: WidgetLevel = .balanced
    var inEarLeft = false
    var inEarRight = false
    var firmware = ""
    var model = ""
    var updatedAt = Date.distantPast

    static let empty = WidgetData()

    static func load() -> WidgetData {
        var candidates: [URL] = []
        if let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            candidates.append(support.appendingPathComponent("FreeBudsWidget/state.json"))
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        candidates.append(home.appendingPathComponent("Library/Containers/com.local.freebuds.widget/Data/Library/Application Support/FreeBudsWidget/state.json"))
        candidates.append(home.appendingPathComponent("Library/Application Support/FreeBudsWidget/state.json"))
        for url in candidates {
            if let data = try? Data(contentsOf: url),
               let value = try? JSONDecoder().decode(WidgetData.self, from: data) {
                return value
            }
        }
        return .empty
    }
}

// MARK: - Timeline

struct FreeBudsEntry: TimelineEntry {
    let date: Date
    let data: WidgetData
}

struct FreeBudsProvider: TimelineProvider {
    func placeholder(in context: Context) -> FreeBudsEntry {
        FreeBudsEntry(date: Date(), data: WidgetData(connected: true,
                                                     battery: WidgetBattery(left: 86, right: 88, caseLevel: 63),
                                                     ancMode: .anc, ancLevel: .dynamic,
                                                     inEarLeft: true, inEarRight: true,
                                                     firmware: "HarmonyOS 4.2.0.258", model: "FreeBuds Pro 2"))
    }

    func getSnapshot(in context: Context, completion: @escaping (FreeBudsEntry) -> Void) {
        completion(FreeBudsEntry(date: Date(), data: WidgetData.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FreeBudsEntry>) -> Void) {
        let entry = FreeBudsEntry(date: Date(), data: WidgetData.load())
        completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(60))))
    }
}

// MARK: - Views

private func ringColor(_ value: Int?) -> Color {
    guard let value else { return .gray.opacity(0.35) }
    if value <= 10 { return .red }
    if value <= 20 { return .orange }
    return .green
}

struct WidgetRing: View {
    let title: String
    let value: Int?
    let charging: Bool
    var size: CGFloat = 46

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.10), lineWidth: 5)
                Circle()
                    .trim(from: 0, to: max(0.03, CGFloat(value ?? 0) / 100.0))
                    .stroke(ringColor(value), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    if charging {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundStyle(.yellow)
                    }
                    Text(value.map { "\($0)" } ?? "--")
                        .font(.system(size: size * 0.28, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
            }
            .frame(width: size, height: size)
            Text(title)
                .font(.system(size: 8, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }
}

struct BatteryBar: View {
    let title: String
    let value: Int?
    let charging: Bool

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 10, alignment: .leading)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.08))
                    Capsule()
                        .fill(ringColor(value))
                        .frame(width: max(3, geo.size.width * CGFloat(value ?? 0) / 100.0))
                }
            }
            .frame(height: 5)

            HStack(spacing: 1) {
                if charging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 7))
                        .foregroundStyle(.yellow)
                }
                Text(value.map { "\($0)%" } ?? "--")
                    .font(.system(size: 9, weight: .medium))
                    .monospacedDigit()
                    .frame(width: 30, alignment: .trailing)
            }
        }
    }
}

struct FreeBudsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FreeBudsEntry

    private var data: WidgetData { entry.data }

    private var cardBackground: some View {
        ZStack {
            Rectangle().fill(.thinMaterial)
            LinearGradient(colors: [Color.accentColor.opacity(0.10), .clear],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    var body: some View {
        switch family {
        case .systemMedium:
            medium
        default:
            small
        }
    }

    private var header: some View {
        HStack(spacing: 5) {
            Image(systemName: "headphones")
                .font(.system(size: 11, weight: .semibold))
            Text("FreeBuds")
                .font(.system(size: 11, weight: .semibold))
            Spacer(minLength: 0)
            Circle()
                .fill(data.connected ? Color.green : Color.secondary.opacity(0.4))
                .frame(width: 5, height: 5)
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            BatteryBar(title: "L", value: data.battery.left, charging: data.battery.chargingLeft)
            BatteryBar(title: "R", value: data.battery.right, charging: data.battery.chargingRight)
            BatteryBar(title: "C", value: data.battery.caseLevel, charging: data.battery.chargingCase)

            Spacer(minLength: 4)

            HStack(spacing: 5) {
                Image(systemName: data.ancMode.symbol)
                    .font(.system(size: 9))
                Text(data.ancMode.title)
                    .font(.system(size: 9, weight: .medium))
                if data.ancMode == .anc {
                    Text(data.ancLevel.title)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .widgetBackground { cardBackground }
    }

    private var medium: some View {
        HStack(spacing: 14) {
            VStack(spacing: 8) {
                WidgetRing(title: "左耳", value: data.battery.left, charging: data.battery.chargingLeft, size: 54)
                WidgetRing(title: "右耳", value: data.battery.right, charging: data.battery.chargingRight, size: 54)
            }

            VStack(spacing: 8) {
                WidgetRing(title: "充电盒", value: data.battery.caseLevel, charging: data.battery.chargingCase, size: 54)
            }

            VStack(alignment: .leading, spacing: 6) {
                header
                Divider().opacity(0.4)
                HStack(spacing: 4) {
                    Image(systemName: data.ancMode.symbol)
                        .font(.system(size: 10))
                    Text(data.ancMode.title)
                        .font(.system(size: 11, weight: .semibold))
                    if data.ancMode == .anc {
                        Text(data.ancLevel.title)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 6) {
                    Circle().fill(data.inEarLeft ? Color.green : Color.secondary.opacity(0.3)).frame(width: 5, height: 5)
                    Text("L").font(.system(size: 9)).foregroundStyle(.secondary)
                    Circle().fill(data.inEarRight ? Color.green : Color.secondary.opacity(0.3)).frame(width: 5, height: 5)
                    Text("R").font(.system(size: 9)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Text(data.updatedAt == .distantPast ? "未连接" : data.updatedAt.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 8))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .widgetBackground { cardBackground }
    }
}

// MARK: - Widget

struct FreeBudsWidget: Widget {
    let kind = "FreeBudsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FreeBudsProvider()) { entry in
            FreeBudsWidgetView(entry: entry)
        }
        .configurationDisplayName("FreeBuds 耳机")
        .description("查看耳机与充电盒电量、佩戴状态和降噪模式。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct FreeBudsWidgetBundle: WidgetBundle {
    var body: some Widget {
        FreeBudsWidget()
    }
}
