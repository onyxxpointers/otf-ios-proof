import UIKit
import UserNotifications

/// Local reminders before the free signature runs out, and the jump to SideStore.
/// Refreshed on every launch, activation and background refresh, because renewing
/// replaces the profile.
enum ExpiryNotifier: ReminderCenter {
    case shared

    static func schedule() {
        ExpiryScheduler(center: ExpiryNotifier.shared, store: .standard).refresh(expiration: ProvisionProfile.load()?.expiration)
    }

    func removePending(_ ids: [String]) { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids) }
    func removeDelivered(_ ids: [String]) { UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids) }

    func add(_ reminder: ExpiryReminder, now: Date) {
        let c = UNMutableNotificationContent()
        c.title = reminder.daysBefore == 1 ? "OTF expires tomorrow" : "OTF expires in \(reminder.daysBefore) days"
        c.body = "Tap to open SideStore, then refresh OTF there."
        c.categoryIdentifier = Renewal.category
        c.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, reminder.fireAt.timeIntervalSince(now)), repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: reminder.id, content: c, trigger: trigger))
    }

    @MainActor private static var renewRequested = false

    /// Called when a reminder is tapped. Opening another app only works once we are active.
    @MainActor
    static func renew() {
        renewRequested = true
        openIfRequested()
    }

    @MainActor
    static func openIfRequested() {
        guard renewRequested, UIApplication.shared.applicationState == .active else { return }
        renewRequested = false
        UIApplication.shared.open(Renewal.url, options: [:]) { opened in
            if !opened { Task { @MainActor in showMissingSideStore() } }
        }
    }

    @MainActor
    private static func showMissingSideStore() {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        guard var top = scene?.windows.first(where: \.isKeyWindow)?.rootViewController else { return }
        while let presented = top.presentedViewController { top = presented }
        let alert = UIAlertController(title: "SideStore is not installed",
                                      message: "OTF could not open SideStore. Install SideStore on this iPhone, or renew OTF with the tool you installed it with, before it expires.",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        top.present(alert, animated: true)
    }
}
