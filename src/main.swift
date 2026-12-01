import AppKit

// 单实例：开机自启（LaunchAgent）和手动启动可能同时发生，
// 两个进程会抢同一条 RFCOMM 通道，所以后启动的那个直接退出。
let bundleID = Bundle.main.bundleIdentifier ?? "com.local.freebuds"
let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
    .filter { $0.processIdentifier != getpid() }
if !others.isEmpty {
    for other in others { other.activate(options: []) }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
