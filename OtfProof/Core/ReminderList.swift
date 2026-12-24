import Foundation

/// The reminders the page asks for. The page works out which days (repeats, edits, deletions);
/// the app only keeps the latest list and schedules the nearest of it. The app writes the text
/// itself, so nothing reaches the Lock Screen unless the person chose to show event names.
struct ReminderList: Codable, Equatable {
    struct Event: Codable, Equatable {
        var id: String
        /// Wall-clock "yyyy-MM-dd" and "HH:mm", read in whatever zone the phone is in.
        var date: String
        var time: String
        var title: String?
    }
    struct Evening: Codable, Equatable {
        var time: String
        /// Days that need no reminder, usually because the check-in is done.
        var skip: [String] = []
    }

    var events: [Event] = []
    var evening: Evening?
    var sound = false

    static let version = 1
    static let maxEvents = 500

    /// nil when the message is not a list this build understands; what is stored then stays.
    init?(message: [String: Any]) {
        guard message["v"] as? Int == Self.version, let rows = message["events"] as? [Any] else { return nil }
        let showTitles = message["showTitles"] as? Bool == true
        sound = message["sound"] as? Bool == true
        events = rows.prefix(Self.maxEvents).compactMap { row in
            guard let o = row as? [String: Any], let id = o["id"] as? String, !id.isEmpty, id.count <= 80,
                  let date = o["date"] as? String, let time = o["time"] as? String,
                  Self.day(date) != nil, Self.clock(time) != nil else { return nil }
            // Titles are not even stored unless they are to be shown.
            let title = showTitles ? (o["title"] as? String).map { String($0.prefix(80)) } : nil
            return Event(id: id, date: date, time: time, title: title)
        }
        if let o = message["evening"] as? [String: Any], let time = o["time"] as? String, Self.clock(time) != nil {
            evening = Evening(time: time, skip: (o["skip"] as? [Any] ?? []).prefix(60).compactMap { $0 as? String })
        }
    }

    init(events: [Event] = [], evening: Evening? = nil, sound: Bool = false) {
        self.events = events
        self.evening = evening
        self.sound = sound
    }

    static func day(_ text: String) -> (year: Int, month: Int, day: Int)? {
        let p = text.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        guard text.count == 10, p.count == 3, let y = p[0], let m = p[1], let d = p[2], (1...12).contains(m), (1...31).contains(d) else { return nil }
        return (y, m, d)
    }

    static func clock(_ text: String) -> (hour: Int, minute: Int)? {
        let p = text.split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
        guard text.count == 5, p.count == 2, let h = p[0], let m = p[1], (0...23).contains(h), (0...59).contains(m) else { return nil }
        return (h, m)
    }
}

struct PlannedReminder: Equatable {
    var id: String
    /// No time zone: the reminder follows the wall clock, through zone and clock changes.
    var when: DateComponents
    var title: String
    var body: String
}

enum ReminderPlan {
    static let prefix = "user-"
    static let category = "USER_REMINDER"
    /// iOS keeps at most 64 pending requests per app.
    static let systemLimit = 64
    /// Left free for the rest, money and signing notifications that come and go.
    static let reserve = 8
    static let eveningDays = 14

    static func room(otherPending: Int) -> Int { max(0, systemLimit - reserve - otherPending) }

    /// Everything the list asks for, past and future, soonest first.
    static func all(_ list: ReminderList, now: Date, calendar: Calendar) -> [(date: Date, reminder: PlannedReminder)] {
        var out: [(Date, PlannedReminder)] = []
        var seen = Set<String>()
        func add(_ id: String, _ date: String, _ time: String, _ title: String, _ body: String) {
            guard let d = ReminderList.day(date), let t = ReminderList.clock(time), seen.insert(id).inserted else { return }
            var when = DateComponents(year: d.year, month: d.month, day: d.day, hour: t.hour, minute: t.minute)
            guard let moment = calendar.date(from: when) else { return }
            when.calendar = Calendar(identifier: .gregorian)
            out.append((moment, PlannedReminder(id: id, when: when, title: title, body: body)))
        }
        for e in list.events {
            add("\(prefix)ev-\(e.id)-\(e.date)-\(e.time)", e.date, e.time, e.title ?? "Event", "At \(e.time)")
        }
        if let evening = list.evening {
            let skip = Set(evening.skip)
            for offset in 0..<eveningDays {
                guard let day = calendar.date(byAdding: .day, value: offset, to: now) else { continue }
                let p = calendar.dateComponents([.year, .month, .day], from: day)
                let date = String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
                if !skip.contains(date) {
                    add("\(prefix)evening-\(date)", date, evening.time, "Evening check-in", "How did today go?")
                }
            }
        }
        return out.sorted { ($0.0, $0.1.id) < ($1.0, $1.1.id) }.map { (date: $0.0, reminder: $0.1) }
    }

    static func next(_ list: ReminderList, now: Date, calendar: Calendar, limit: Int) -> [PlannedReminder] {
        Array(all(list, now: now, calendar: calendar).filter { $0.date > now }.prefix(max(0, limit)).map(\.reminder))
    }
}
