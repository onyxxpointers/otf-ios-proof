import Foundation
import UserNotifications

/// Keeps the pending notifications equal to the page's latest list. The system delivers them,
/// so they arrive with the app closed. They are silent and never break through a Focus.
@MainActor
enum ReminderCenter {
    private static let key = "userReminders"
    private static var work: Task<Void, Never>?
    private static let allowedKey = "userRemindersAllowed"

    /// As last asked, so it is known before the page's first script runs.
    static var allowed: Bool { UserDefaults.standard.bool(forKey: allowedKey) }

    static var capabilities: [String] { (allowed ? [ReminderList.capability] : []) + (IconSwitch.offered ? ["icons"] : []) }

    static func checkAllowed() async {
        let s = await UNUserNotificationCenter.current().notificationSettings()
        let reaches = ReminderPlan.reaches(s.authorizationStatus, shownIn: [s.alertSetting, s.lockScreenSetting, s.notificationCenterSetting])
        UserDefaults.standard.set(reaches, forKey: allowedKey)
    }

    static var stored: ReminderList? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(ReminderList.self, from: $0) }
    }

    /// A new list replaces the old one, which is how edits and deletions take effect.
    static func replace(_ list: ReminderList) {
        UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: key)
        refill()
    }

    /// Also at every opening: the system holds only the nearest, so more follow as those pass.
    static func refill() {
        let previous = work
        work = Task {
            await previous?.value
            guard let list = stored else { return }
            await apply(list)
            await confirm()
            #if targetEnvironment(simulator)
            await SimulatorHooks.reportReminders()
            #endif
        }
    }

    /// Tells the page what the system really holds, so the server leaves exactly those out of
    /// the web push. Read back, never taken from the plan: a refused request is not claimed.
    private static func confirm() async {
        guard allowed else { return }
        let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
        Bridge.shared.remindersScheduled(pending.map(\.identifier).filter { $0.hasPrefix(ReminderPlan.prefix) }.sorted())
    }

    private static func apply(_ list: ReminderList) async {
        let center = UNUserNotificationCenter.current()
        // The stored dates are Gregorian whatever calendar the phone shows.
        let calendar = Calendar(identifier: .gregorian)
        let pending = await center.pendingNotificationRequests().map(\.identifier)
        let ours = pending.filter { $0.hasPrefix(ReminderPlan.prefix) }
        let plan = ReminderPlan.next(list, now: Date(), calendar: calendar,
                                     limit: ReminderPlan.room(otherPending: pending.count - ours.count))
        let wanted = Set(plan.map(\.id))
        center.removePendingNotificationRequests(withIdentifiers: ours.filter { !wanted.contains($0) })
        for reminder in plan {
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.body
            content.categoryIdentifier = ReminderPlan.category
            content.sound = nil
            content.interruptionLevel = .active
            let trigger = UNCalendarNotificationTrigger(dateMatching: reminder.when, repeats: false)
            // The same identifier replaces the request, so nothing is ever doubled.
            try? await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
        }
    }
}
