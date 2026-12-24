import Foundation
import UserNotifications

/// Keeps the pending notifications equal to the page's latest list. They are delivered by the
/// system, so they arrive with the app closed. Silent unless the list asks for sound.
@MainActor
enum ReminderCenter {
    private static let key = "userReminders"
    private static var work: Task<Void, Never>?

    struct Result: Equatable {
        var allowed: Bool
        var scheduled: Int
        var until: Date?
    }

    static var stored: ReminderList? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(ReminderList.self, from: $0) }
    }

    /// A new list replaces the old one, which is how edits and deletions take effect.
    static func replace(_ list: ReminderList, done: @escaping @MainActor (Result) -> Void) {
        UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: key)
        refill(done: done)
    }

    /// Also at every opening: the system holds only the nearest, so more follow as those pass.
    static func refill(done: (@MainActor (Result) -> Void)? = nil) {
        let previous = work
        work = Task {
            await previous?.value
            guard let list = stored else { return }
            let result = await apply(list)
            done?(result)
        }
    }

    private static func apply(_ list: ReminderList) async -> Result {
        let center = UNUserNotificationCenter.current()
        let now = Date()
        // The page's dates are Gregorian whatever calendar the phone shows.
        let calendar = Calendar(identifier: .gregorian)
        let pending = await center.pendingNotificationRequests().map(\.identifier)
        let ours = pending.filter { $0.hasPrefix(ReminderPlan.prefix) }
        let plan = ReminderPlan.next(list, now: now, calendar: calendar,
                                     limit: ReminderPlan.room(otherPending: pending.count - ours.count))
        let wanted = Set(plan.map(\.id))
        center.removePendingNotificationRequests(withIdentifiers: ours.filter { !wanted.contains($0) })
        // Shown ones go too when their event was deleted or moved.
        let listed = Set(ReminderPlan.all(list, now: now, calendar: calendar).map(\.reminder.id))
        let delivered = await center.deliveredNotifications().map(\.request.identifier)
        center.removeDeliveredNotifications(withIdentifiers: delivered.filter {
            $0.hasPrefix(ReminderPlan.prefix + "ev-") && !listed.contains($0)
        })

        var scheduled: [PlannedReminder] = []
        for reminder in plan {
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.body
            content.categoryIdentifier = ReminderPlan.category
            content.sound = list.sound ? .default : nil
            content.interruptionLevel = .active
            let trigger = UNCalendarNotificationTrigger(dateMatching: reminder.when, repeats: false)
            do {
                // The same identifier replaces the request, so nothing is ever doubled.
                try await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
                scheduled.append(reminder)
            } catch {
                break
            }
        }
        let status = await center.notificationSettings().authorizationStatus
        return Result(allowed: status == .authorized || status == .provisional, scheduled: scheduled.count,
                      until: scheduled.last.flatMap { calendar.date(from: $0.when) })
    }
}
