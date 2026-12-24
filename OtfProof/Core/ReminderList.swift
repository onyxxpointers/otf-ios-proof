import Foundation
import UserNotifications

/// The reminders the page asks for. The page decides which exist and what they say; the app
/// keeps the latest list and schedules the nearest of it.
struct ReminderList: Codable, Equatable {
    struct Item: Codable, Equatable {
        var id: String
        /// Wall-clock "yyyy-MM-dd" and "HH:mm" in the zone the phone was in when the list
        /// arrived, so 18:00 stays 18:00 if the zone or the clock changes afterwards.
        var date: String
        var time: String
        var title: String
        var body: String
    }

    var items: [Item]

    static let version = 1
    static let maxItems = 500
    /// What `window.otfNativeCaps` must hold for the page to send a list.
    static let capability = "reminders"

    init(items: [Item]) {
        self.items = items
    }

    /// `{v: 1, items: [{id, at, title, body}]}`, `at` in seconds since 1970. nil when the
    /// message is not a list this build understands; what is stored then stays.
    init?(message: [String: Any], calendar: Calendar) {
        guard message["v"] as? Int == Self.version, let rows = message["items"] as? [Any] else { return nil }
        items = rows.prefix(Self.maxItems).compactMap { row in
            guard let o = row as? [String: Any], let id = o["id"] as? String,
                  id.hasPrefix(ReminderPlan.prefix), id.count <= 200,
                  let at = (o["at"] as? NSNumber)?.doubleValue, at > 0, at < 1e11 else { return nil }
            let p = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: Date(timeIntervalSince1970: at))
            let title = String((o["title"] as? String ?? "").prefix(80))
            return Item(id: id,
                        date: String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0),
                        time: String(format: "%02d:%02d", p.hour ?? 0, p.minute ?? 0),
                        title: title.isEmpty ? "Reminder" : title,
                        body: String((o["body"] as? String ?? "").prefix(120)))
        }
    }
}

struct PlannedReminder: Equatable {
    var id: String
    /// No time zone: the reminder follows the wall clock.
    var when: DateComponents
    var title: String
    var body: String
}

enum ReminderPlan {
    /// Every id the page sends starts with this, which is how the app knows its own.
    static let prefix = "otf.rem."
    static let category = "USER_REMINDER"
    /// iOS keeps at most 64 pending requests per app.
    static let systemLimit = 64
    /// Left free, beyond what is already pending, for the rest and money notifications that
    /// come and go. Kept small: the next seven days have to fit.
    static let reserve = 3

    /// Whether a reminder would reach the person: permission, and somewhere to show it. Only
    /// then may the app tell the page it takes reminders, because the web push then stays away.
    static func reaches(_ status: UNAuthorizationStatus, shownIn places: [UNNotificationSetting]) -> Bool {
        (status == .authorized || status == .provisional) && places.contains(.enabled)
    }

    static func room(otherPending: Int) -> Int { max(0, systemLimit - reserve - otherPending) }

    /// The nearest of the list that are still ahead, soonest first.
    static func next(_ list: ReminderList, now: Date, calendar: Calendar, limit: Int) -> [PlannedReminder] {
        var seen = Set<String>()
        var out: [(Date, PlannedReminder)] = []
        for item in list.items {
            let d = item.date.split(separator: "-").compactMap { Int($0) }
            let t = item.time.split(separator: ":").compactMap { Int($0) }
            guard d.count == 3, t.count == 2, seen.insert(item.id).inserted else { continue }
            var when = DateComponents(year: d[0], month: d[1], day: d[2], hour: t[0], minute: t[1])
            guard let moment = calendar.date(from: when), moment > now else { continue }
            when.calendar = Calendar(identifier: .gregorian)
            out.append((moment, PlannedReminder(id: item.id, when: when, title: item.title, body: item.body)))
        }
        out.sort { ($0.0, $0.1.id) < ($1.0, $1.1.id) }
        return out.prefix(max(0, limit)).map { $0.1 }
    }
}
