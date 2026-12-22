import Foundation

enum DayKey {
    static func string(_ d: Date, _ calendar: Calendar) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = calendar.timeZone
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
}

enum SleepMath {
    /// Union of the intervals: time reported by two sources is counted once.
    static func merge(_ intervals: [DateInterval]) -> [DateInterval] {
        var out: [DateInterval] = []
        for i in intervals.sorted(by: { $0.start < $1.start }) {
            if let last = out.last, i.start <= last.end {
                out[out.count - 1] = DateInterval(start: last.start, end: max(last.end, i.end))
            } else {
                out.append(i)
            }
        }
        return out
    }

    /// Asleep minutes per wake day. Stretches separated by less than `sessionGap` are one
    /// night (getting up for a while does not split it), and the whole night counts for
    /// the day on which it ended.
    static func minutesByWakeDay(_ intervals: [DateInterval], calendar: Calendar, sessionGap: TimeInterval = 2 * 3600) -> [String: Int] {
        var totals: [String: TimeInterval] = [:]
        var asleep: TimeInterval = 0
        var end: Date?
        func close() {
            if let end { totals[DayKey.string(end, calendar), default: 0] += asleep }
            asleep = 0
        }
        for i in merge(intervals) {
            if let e = end, i.start.timeIntervalSince(e) >= sessionGap { close() }
            asleep += i.duration
            end = i.end
        }
        close()
        return totals.mapValues { Int($0 / 60) }
    }
}
