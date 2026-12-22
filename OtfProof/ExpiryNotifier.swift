import Foundation
import UserNotifications

/// Local reminders before the free signature runs out. Rescheduled on every activation,
/// because a refresh replaces the profile.
enum ExpiryNotifier {
    static func schedule(now: Date = Date()) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ExpiryPlan.ids)
        for r in ExpiryPlan.reminders(expiration: ProvisionProfile.load()?.expiration, now: now) {
            let c = UNMutableNotificationContent()
            c.title = r.daysBefore == 1 ? "OTF expires tomorrow" : "OTF expires in \(r.daysBefore) days"
            c.body = "Refresh the app's signature before then so it keeps opening."
            c.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, r.fireAt.timeIntervalSince(now)), repeats: false)
            center.add(UNNotificationRequest(identifier: r.id, content: c, trigger: trigger))
        }
    }
}
