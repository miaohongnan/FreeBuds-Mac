import SwiftUI

// MARK: - 跨系统版本兼容层
//
// 目标：同一份源码在 macOS 12（Intel Mac 能升级到的版本）与 macOS 14 / 15 上
// 都能编译、都能跑。规则只有一条：只直接使用 macOS 12 就有的 API，
// 之后版本才出现的 API 一律走 `#available` 分支，需要更新 SDK 才能编译的
// （比如 macOS 14 SDK 才有的 `containerBackground`）再套一层 `#if compiler`。

/// 设置里的「标题 + 值」行，替代只有 macOS 13+ 才提供的 `LabeledContent`。
struct InfoRow<Content: View>: View {
    private let title: String
    private let muted: Bool
    private let content: Content

    init(_ title: String, muted: Bool = false, @ViewBuilder content: () -> Content) {
        self.title = title
        self.muted = muted
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
            Spacer(minLength: 8)
            content.foregroundStyle(muted ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
        }
    }
}

extension InfoRow where Content == Text {
    /// 只读信息行：标题在左，值在右并弱化显示。
    init(_ title: String, value: String) {
        self.init(title, muted: true) { Text(value) }
    }
}

extension View {
    /// macOS 14 起 `onChange` 的闭包变成 `(oldValue, newValue)` 两个参数，
    /// macOS 12 / 13 只有一个 `newValue`。这里统一成只关心新值的写法。
    @ViewBuilder
    func onValueChange<V: Equatable>(of value: V, perform action: @escaping (V) -> Void) -> some View {
        #if compiler(>=5.9)
        if #available(macOS 14.0, *) {
            self.onChange(of: value) { _, newValue in action(newValue) }
        } else {
            self.onChange(of: value, perform: action)
        }
        #else
        self.onChange(of: value, perform: action)
        #endif
    }
}
