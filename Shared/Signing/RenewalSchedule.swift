import Foundation

enum Renewal {
    /// `refresh-all` is added by the patched SideStore built on branch claude/sidestore-health.
    /// Stock SideStore ignores an unknown host (SideStore/DeepLinks/URLHandler.swift), so
    /// there the link only brings SideStore to the front.
    static let url = URL(string: "sidestore://refresh-all")!
    /// Optional, made by the user: turns the VPN on, waits, then opens `url`.
    static let shortcutName = "Renew OTF"
    static let shortcutURL = URL(string: "shortcuts://run-shortcut?name=Renew%20OTF")!
    static let useShortcutKey = "renewalUsesShortcut"
    static let requirement = "Wi-Fi and WireGuard must be on."
    static let category = "EXPIRY"
    static let unknownCategory = "EXPIRY_UNKNOWN"
    static let renewAction = "RENEW"
    static let snoozeAction = "SNOOZE_SIGNING"
    static let snooze: TimeInterval = 3 * 3600
    static let window: TimeInterval = 3 * 86400
}

/// When to remind. Pure date arithmetic in the given calendar, so time zones and DST are
/// whatever the calendar says.
enum RenewalSchedule {
    /// Prompts happen from 10:00 up to, but not at, 21:00. No exceptions.
    static let quietFrom = 21
    static let quietUntil = 10

    static func isQuiet(_ date: Date, _ calendar: Calendar) -> Bool {
        let hour = calendar.component(.hour, from: date)
        return hour >= quietFrom || hour < quietUntil
    }

    private static func at(_ hour: Int, _ minute: Int = 0, on day: Date, _ calendar: Calendar) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
    }

    /// 11:00 daily from three days before expiry; every two hours in the last 24 hours.
    static func dates(expiry: Date?, now: Date, calendar: Calendar) -> [Date] {
        guard let expiry, expiry > now else { return [] }
        let lastDay = expiry.addingTimeInterval(-86400)
        let expiryDay = calendar.startOfDay(for: expiry)
        var out: [Date] = []
        for offset in [3, 2, 1, 0] {
            let day = calendar.date(byAdding: .day, value: -offset, to: expiryDay)!
            var times: [Date] = []
            if at(11, on: day, calendar) < lastDay { times.append(at(11, on: day, calendar)) }
            times += [10, 12, 14, 16, 18, 20].map { at($0, on: day, calendar) }.filter { $0 >= lastDay }
            out += times.filter { $0 > now && $0 < expiry }
        }
        if out.isEmpty, expiry.timeIntervalSince(now) <= Renewal.window, let last = lastChance(expiry: expiry, now: now, calendar: calendar) {
            out = [last]
        }
        return out
    }

    /// End unknown: 11:00 the day after, then every seven days. Counted from a fixed day, so
    /// opening the app does not keep pushing the next one away.
    static func weekly(since: Date?, now: Date, calendar: Calendar) -> [Date] {
        guard let since else { return [] }
        var day = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: since))!
        var out: [Date] = []
        while out.count < 4 {
            if at(11, on: day, calendar) > now { out.append(at(11, on: day, calendar)) }
            day = calendar.date(byAdding: .day, value: 7, to: day)!
        }
        return out
    }

    /// No regular slot is left before expiry: the next quarter hour, kept out of quiet hours.
    private static func lastChance(expiry: Date, now: Date, calendar: Calendar) -> Date? {
        var t = Date(timeIntervalSince1970: (floor(now.timeIntervalSince1970 / 900) + 1) * 900)
        if isQuiet(t, calendar) {
            let morning = at(quietUntil, on: now, calendar)
            let evening = at(quietFrom - 1, 55, on: now, calendar)
            if now < morning { t = morning } else if now < evening { t = evening } else { return nil }
        }
        return t < expiry ? t : nil
    }

    /// Three hours from now, moved out of quiet hours and, when possible, before expiry.
    static func snoozeDate(expiry: Date?, now: Date, calendar: Calendar) -> Date? {
        var t = now.addingTimeInterval(Renewal.snooze)
        let expiry = expiry.flatMap { $0 > now ? $0 : nil }
        if let expiry, t >= expiry { t = now.addingTimeInterval(expiry.timeIntervalSince(now) / 2) }
        guard isQuiet(t, calendar) else { return t }
        let sameMorning = at(quietUntil, on: t, calendar)
        let morning = sameMorning >= t ? sameMorning : calendar.date(byAdding: .day, value: 1, to: sameMorning)!
        if let expiry, morning >= expiry {
            // Expiry falls before the quiet hours end: alert once more before they start.
            let evening = at(quietFrom - 1, 55, on: now, calendar)
            return evening > now.addingTimeInterval(60) && evening < expiry ? evening : nil
        }
        return morning
    }

    /// The in-app sheet: any hour, because the person is already using the app.
    static func promptDue(expiry: Date?, now: Date, snoozedUntil: Date?) -> Bool {
        guard let expiry, expiry.timeIntervalSince(now) <= Renewal.window else { return false }
        // A snooze further off than one period means the clock moved; do not stay silent.
        guard let until = snoozedUntil else { return true }
        return now >= until || until.timeIntervalSince(now) > Renewal.snooze
    }

    /// The Lock Screen card: the same, but only inside the daytime window.
    static func cardDue(expiry: Date?, now: Date, snoozedUntil: Date?, calendar: Calendar) -> Bool {
        guard let expiry, expiry > now, !isQuiet(now, calendar) else { return false }
        return promptDue(expiry: expiry, now: now, snoozedUntil: snoozedUntil)
    }

    static func promptSnoozeUntil(expiry: Date?, now: Date) -> Date {
        let normal = now.addingTimeInterval(Renewal.snooze)
        guard let expiry, expiry > now, normal >= expiry else { return normal }
        return now.addingTimeInterval(expiry.timeIntervalSince(now) / 2)
    }
}
