import AppKit
import SwiftUI
import Combine

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: AppDelegate?

    private(set) var controller = FreeBudsController.shared

    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var panel: FloatingPanel?
    private var settingsWindow: NSWindow?
    private var cancellables: [AnyCancellable] = []
    private var panelObserver: NSObjectProtocol?

    private let panelWidth: CGFloat = 330

    func logDebug(_ message: String) {
        let line = "[\(Date())] \(message)\n"
        let url = URL(fileURLWithPath: "/tmp/freebuds-app.log")
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(line.data(using: .utf8)!)
            handle.closeFile()
        } else {
            try? line.data(using: .utf8)!.write(to: url)
        }
    }

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        NSApp.setActivationPolicy(.accessory)

        syncLoginItem()
        BatteryNotifier.shared.setup()
        setUpStatusItem()
        setUpPopover()
        setUpPanel()

        cancellables.append(controller.$state.sink { [weak self] state in
            self?.refreshStatusItem(state)
            BatteryNotifier.shared.check(state, connected: self?.controller.link == .connected)
        })
        cancellables.append(controller.$link.sink { [weak self] _ in
            guard let self else { return }
            self.refreshStatusItem(self.controller.state)
        })

        controller.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.stop()
    }

    /// 首次启动默认开启登录项；之后跟随设置里的开关状态。
    private func syncLoginItem() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "launchAtLogin") == nil {
            defaults.set(true, forKey: "launchAtLogin")
        }
        let wants = defaults.bool(forKey: "launchAtLogin")
        let expected = "/Applications/FreeBuds.app/Contents/MacOS/FreeBuds"
        if wants {
            if !LaunchAgent.isEnabled || LaunchAgent.currentProgram != expected {
                LaunchAgent.set(true)
            }
        } else if LaunchAgent.isEnabled {
            LaunchAgent.set(false)
        }
    }

    // MARK: - Status item

    private func setUpStatusItem() {
        logDebug("setUpStatusItem begin")
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        logDebug("statusItem=\(statusItem != nil)")
        guard let button = statusItem.button else { logDebug("no button"); return }
        logDebug("button frame=\(button.frame)")
        button.image = NSImage(systemSymbolName: "headphones", accessibilityDescription: "FreeBuds")
        button.image?.isTemplate = true
        button.imagePosition = .imageLeading
        button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        button.target = self
        button.action = #selector(statusItemClicked(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    private func refreshStatusItem(_ state: EarbudsState) {
        guard let button = statusItem.button else { return }
        switch controller.link {
        case .connected:
            if let level = state.battery.headline {
                let bolt = state.battery.isCharging ? "⚡" : ""
                button.title = " \(level)%\(bolt)"
            } else {
                button.title = ""
            }
        case .connecting:
            button.title = " …"
        default:
            button.title = ""
        }
    }

    @objc private func statusItemClicked(_ sender: Any?) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showMenu()
        } else {
            togglePopover()
        }
    }

    private func setUpPopover() {
        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 330, height: 420)
        popover.contentViewController = NSHostingController(rootView: PopoverView(controller: controller))
    }

    private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func showMenu() {
        let menu = NSMenu()

        menu.addItem(withTitle: "打开设置…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())

        let panelItem = NSMenuItem(title: "显示桌面面板", action: #selector(togglePanelMenu(_:)), keyEquivalent: "")
        panelItem.target = self
        panelItem.state = panelIsVisible() ? .on : .off
        menu.addItem(panelItem)

        let topItem = NSMenuItem(title: "面板总在最前", action: #selector(togglePanelOnTop(_:)), keyEquivalent: "")
        topItem.target = self
        topItem.state = UserDefaults.standard.bool(forKey: "panelOnTop") ? .on : .off
        menu.addItem(topItem)

        menu.addItem(.separator())
        menu.addItem(withTitle: "刷新状态", action: #selector(refreshState), keyEquivalent: "r").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 FreeBuds", action: #selector(quit), keyEquivalent: "q").target = self

        if let button = statusItem.button {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
        }
    }

    // MARK: - Panel

    private func setUpPanel() {
        let hosting = NSHostingView(rootView: FloatingCardView(controller: controller))
        hosting.layoutSubtreeIfNeeded()
        let height = max(hosting.fittingSize.height, 300)

        let panel = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: panelWidth, height: height),
                                  styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered,
                                  defer: false)
        panel.isFloatingPanel = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.level = desktopLevel()
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.contentView = hosting
        panel.isReleasedWhenClosed = false

        if let saved = UserDefaults.standard.string(forKey: "panelFrame"), !saved.isEmpty {
            panel.setFrame(NSRectFromString(saved), display: false)
        } else if let screen = NSScreen.main {
            let f = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: f.maxX - panelWidth - 24, y: f.maxY - height - 24))
        }

        panelObserver = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification,
                                                              object: panel, queue: .main) { [weak self] _ in
            self?.savePanelFrame()
        }

        self.panel = panel

        if panelIsVisible() {
            panel.orderFront(nil)
        }
    }

    private func desktopLevel() -> NSWindow.Level {
        let desktopIcon = Int(CGWindowLevelForKey(.desktopIconWindow))
        return NSWindow.Level(rawValue: desktopIcon + 1)
    }

    private func panelIsVisible() -> Bool {
        UserDefaults.standard.object(forKey: "panelVisible") as? Bool ?? true
    }

    func setPanelVisible(_ visible: Bool) {
        UserDefaults.standard.set(visible, forKey: "panelVisible")
        if visible {
            panel?.orderFront(nil)
            savePanelFrame()
        } else {
            panel?.orderOut(nil)
        }
    }

    func togglePanel() {
        setPanelVisible(!panelIsVisible())
    }

    func setPanelOnTop(_ onTop: Bool) {
        UserDefaults.standard.set(onTop, forKey: "panelOnTop")
        panel?.level = onTop ? .floating : desktopLevel()
    }

    private func savePanelFrame() {
        guard let panel else { return }
        UserDefaults.standard.set(NSStringFromRect(panel.frame), forKey: "panelFrame")
    }

    // MARK: - Menu actions

    @objc private func togglePanelMenu(_ sender: NSMenuItem) {
        setPanelVisible(!panelIsVisible())
        sender.state = panelIsVisible() ? .on : .off
    }

    @objc private func togglePanelOnTop(_ sender: NSMenuItem) {
        let value = !UserDefaults.standard.bool(forKey: "panelOnTop")
        setPanelOnTop(value)
        sender.state = value ? .on : .off
    }

    @objc private func refreshState() {
        controller.refreshAll()
    }

    @objc func openSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 660),
                                  styleMask: [.titled, .closable, .miniaturizable],
                                  backing: .buffered,
                                  defer: false)
            window.title = "FreeBuds 设置"
            window.isReleasedWhenClosed = false
            window.contentViewController = NSHostingController(rootView: SettingsView(controller: controller))
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
