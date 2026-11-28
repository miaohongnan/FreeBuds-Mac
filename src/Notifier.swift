import Foundation
import UserNotifications

final class BatteryNotifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = BatteryNotifier()

    private var armed = true
    private var lastPosted = Date.distantPast

    func setup() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func check(_ state: EarbudsState, connected: Bool) {
        guard connected, let min = state.battery.earbudsMin else {
            armed = true
            return
        }
        if state.battery.isCharging || min > 25 {
            armed = true
            return
        }
        guard min <= 20, armed, Date().timeIntervalSince(lastPosted) > 300 else { return }
        armed = false
        lastPosted = Date()

        let content = UNMutableNotificationContent()
        content.title = "耳机电量低"
        content.body = "剩余 \(min)%，请及时充电。"
        content.sound = .default

        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
