import Foundation

struct TimerState: Equatable {
    var running = false
    var startedAt = Date(timeIntervalSince1970: 0)
    var pausedAt: Date?
    var pausedTotal: TimeInterval = 0

    var paused: Bool { running && pausedAt != nil }
    /// Start date shifted by time spent paused, for self-updating timer text.
    var effectiveStart: Date { startedAt.addingTimeInterval(pausedTotal) }
    func elapsed(at now: Date) -> TimeInterval { max(0, (pausedAt ?? now).timeIntervalSince(effectiveStart)) }

    mutating func start(at now: Date) { self = TimerState(running: true, startedAt: now) }

    mutating func pause(at now: Date) -> Bool {
        guard running, pausedAt == nil else { return false }
        pausedAt = now
        return true
    }

    mutating func resume(at now: Date) -> Bool {
        guard running, let p = pausedAt else { return false }
        pausedTotal += max(0, now.timeIntervalSince(p))
        pausedAt = nil
        return true
    }

    mutating func stop() -> Bool {
        guard running else { return false }
        running = false
        pausedAt = nil
        return true
    }

    static func load(_ d: UserDefaults?) -> TimerState {
        guard let d else { return TimerState() }
        let p = d.double(forKey: "timerPausedAt")
        return TimerState(running: d.bool(forKey: "timerRunning"),
                          startedAt: Date(timeIntervalSince1970: d.double(forKey: "timerStartedAt")),
                          pausedAt: p > 0 ? Date(timeIntervalSince1970: p) : nil,
                          pausedTotal: d.double(forKey: "timerPausedTotal"))
    }

    func save(_ d: UserDefaults?) {
        d?.set(running, forKey: "timerRunning")
        d?.set(startedAt.timeIntervalSince1970, forKey: "timerStartedAt")
        d?.set(pausedAt?.timeIntervalSince1970 ?? 0, forKey: "timerPausedAt")
        d?.set(pausedTotal, forKey: "timerPausedTotal")
    }
}
