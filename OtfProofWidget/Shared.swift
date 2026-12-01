import Foundation
import ActivityKit
import AppIntents

struct TimerAttrs: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var startedAt: Date
        var restEndsAt: Date?
        var paused: Bool
    }
    var taskName: String
}

enum SharedStore {
    static let suite = UserDefaults(suiteName: "group.otf.proof")
    static func restEndsAt() -> Date? {
        guard let t = suite?.double(forKey: "restEndsAt"), t > 0 else { return nil }
        return Date(timeIntervalSince1970: t)
    }
    static func setRestEndsAt(_ d: Date?) {
        if let d { suite?.set(d.timeIntervalSince1970, forKey: "restEndsAt") } else { suite?.set(0, forKey: "restEndsAt") }
    }
    static func taskName() -> String { suite?.string(forKey: "taskName") ?? "Training (football or gym)" }
    static func setTaskName(_ s: String) { suite?.set(s, forKey: "taskName") }
    static func startedAt() -> Date {
        let t = suite?.double(forKey: "startedAt") ?? 0
        return t > 0 ? Date(timeIntervalSince1970: t) : Date()
    }
    static func setStartedAt(_ d: Date) { suite?.set(d.timeIntervalSince1970, forKey: "startedAt") }
}

enum LiveTimer {
    @MainActor
    static func start(name: String) {
        SharedStore.setTaskName(name)
        SharedStore.setStartedAt(Date())
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        if Activity<TimerAttrs>.current == nil {
            let attrs = TimerAttrs(taskName: name)
            let state = TimerAttrs.ContentState(startedAt: Date(), restEndsAt: nil, paused: false)
            try? Activity<TimerAttrs>.request(attributes: attrs, content: .init(state: state, staleDate: nil), pushType: nil)
        }
    }
    @MainActor
    static func update(rest: Date?, paused: Bool = false) {
        SharedStore.setRestEndsAt(rest)
        let state = TimerAttrs.ContentState(startedAt: SharedStore.startedAt(), restEndsAt: rest, paused: paused)
        Task {
            for a in Activity<TimerAttrs>.activities { await a.update(.init(state: state, staleDate: nil)) }
        }
    }
    @MainActor
    static func stop() {
        SharedStore.setRestEndsAt(nil)
        let state = TimerAttrs.ContentState(startedAt: SharedStore.startedAt(), restEndsAt: nil, paused: true)
        Task {
            for a in Activity<TimerAttrs>.activities { await a.end(.init(state: state, staleDate: nil), dismissalPolicy: .immediate) }
        }
    }
}

struct RestPlus15: AppIntent {
    static var title: LocalizedStringResource = "Plus 15 seconds"
    static var description: IntentDescription = "Adds 15 seconds to the rest timer"
    static var openAppWhenRun: Bool = false
    func perform() async throws -> some IntentResult {
        let cur = SharedStore.restEndsAt() ?? Date()
        await LiveTimer.update(rest: cur.addingTimeInterval(15))
        return .result()
    }
}

struct RestMinus15: AppIntent {
    static var title: LocalizedStringResource = "Minus 15 seconds"
    static var description: IntentDescription = "Removes 15 seconds from the rest timer"
    static var openAppWhenRun: Bool = false
    func perform() async throws -> some IntentResult {
        let cur = SharedStore.restEndsAt() ?? Date()
        await LiveTimer.update(rest: max(Date(), cur.addingTimeInterval(-15)))
        return .result()
    }
}
