import Foundation

/// The session the page has stored. The page owns the timer; the card only shows it.
struct PageTimer: Equatable {
    var startedAt: Date
    var pausedAt: Date?
    var pausedTotal: TimeInterval
    var title: String
    var area = ""
}

enum PageTimerState: Equatable {
    /// The page could not be asked, so nothing may be concluded.
    case unreadable
    case stopped
    case running(PageTimer)

    /// Answers `"none"` or the session as JSON with times in milliseconds.
    static let script = """
    (function () {
      var t = JSON.parse(localStorage.getItem('otfTimer') || 'null');
      if (!t || !t.startedAt) return 'none';
      var p = JSON.parse(localStorage.getItem('planner') || 'null');
      var task = p && (p.tasks || []).filter(function (x) { return x.id === t.taskId; })[0];
      return JSON.stringify({ startedAt: t.startedAt, pausedAt: t.pausedAt || 0, pausedTotal: t.pausedTotal || 0, title: task ? task.title : (t.title || ''), area: (task && task.pillar) || '' });
    })()
    """

    init(answer: Any?) {
        guard let text = answer as? String else { self = .unreadable; return }
        guard text != "none" else { self = .stopped; return }
        guard let o = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
              let started = (o["startedAt"] as? NSNumber)?.doubleValue, started > 0 else { self = .unreadable; return }
        let paused = (o["pausedAt"] as? NSNumber)?.doubleValue ?? 0
        let title = o["title"] as? String ?? ""
        self = .running(PageTimer(startedAt: Date(timeIntervalSince1970: started / 1000),
                                  pausedAt: paused > 0 ? Date(timeIntervalSince1970: paused / 1000) : nil,
                                  pausedTotal: ((o["pausedTotal"] as? NSNumber)?.doubleValue ?? 0) / 1000,
                                  title: title.isEmpty ? "activity" : title,
                                  area: o["area"] as? String ?? ""))
    }
}

enum TimerReconcile {
    enum Action: Equatable {
        case keep, end
        case replace(PageTimer)
    }

    /// Never starts a card for a clock that is not running here: a stop tapped on the card
    /// may not have reached the page yet. Pause and resume arrive as their own messages.
    static func action(page: PageTimerState, running: Bool, startedAt: Date, hasCard: Bool) -> Action {
        switch page {
        case .unreadable: return .keep
        case .stopped: return running || hasCard ? .end : .keep
        case .running(let timer):
            guard running else { return hasCard ? .end : .keep }
            // Both sides note the start within a moment of each other; further apart is another session.
            return abs(timer.startedAt.timeIntervalSince(startedAt)) > 60 ? .replace(timer) : .keep
        }
    }
}
