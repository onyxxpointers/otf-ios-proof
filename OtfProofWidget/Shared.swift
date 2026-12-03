import Foundation
import ActivityKit
import AppIntents
import WidgetKit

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
        static func start(name: String) {
        SharedStore.setTaskName(name)
        SharedStore.setStartedAt(Date())
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        if Activity<TimerAttrs>.activities.isEmpty {
            let attrs = TimerAttrs(taskName: name)
            let state = TimerAttrs.ContentState(startedAt: Date(), restEndsAt: nil, paused: false)
            try? Activity<TimerAttrs>.request(attributes: attrs, content: .init(state: state, staleDate: nil), pushType: nil)
        }
    }
        static func update(rest: Date?, paused: Bool = false) {
        SharedStore.setRestEndsAt(rest)
        let state = TimerAttrs.ContentState(startedAt: SharedStore.startedAt(), restEndsAt: rest, paused: paused)
        Task {
            for a in Activity<TimerAttrs>.activities { await a.update(.init(state: state, staleDate: nil)) }
        }
    }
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

enum WidgetState {
    static var d: UserDefaults? { SharedStore.suite }
    static func set(_ key: String, _ v: Any?) { if let v { d?.set(v, forKey: key) } else { d?.removeObject(forKey: key) } }
    static func str(_ key: String) -> String { d?.string(forKey: key) ?? "" }
    static func num(_ key: String) -> Double { d?.double(forKey: key) ?? 0 }
    static func bool(_ key: String) -> Bool { d?.bool(forKey: key) ?? false }
    static func pend(_ cmd: String) { set("pendingCmd", cmd) }
}

struct PauseTimer: AppIntent {
    static var title: LocalizedStringResource = "Pause timer"
    static var openAppWhenRun: Bool = false
    func perform() async throws -> some IntentResult {
        WidgetState.set("timerPausedAt", Date().timeIntervalSince1970)
        WidgetState.pend("pausetimer")
        await LiveTimer.update(rest: SharedStore.restEndsAt(), paused: true)
        await WidgetCenterReload.now()
        return .result()
    }
}

struct StopTimer: AppIntent {
    static var title: LocalizedStringResource = "Stop and log"
    static var openAppWhenRun: Bool = false
    func perform() async throws -> some IntentResult {
        WidgetState.pend("stoptimer")
        await LiveTimer.stop()
        await WidgetCenterReload.now()
        return .result()
    }
}

struct LogGlass: AppIntent {
    static var title: LocalizedStringResource = "Log a glass"
    static var openAppWhenRun: Bool = false
    func perform() async throws -> some IntentResult {
        WidgetState.set("waterMl", WidgetState.num("waterMl") + 250)
        WidgetState.pend("logwater")
        await WidgetCenterReload.now()
        return .result()
    }
}

struct MarkDone: AppIntent {
    static var title: LocalizedStringResource = "Mark done"
    static var openAppWhenRun: Bool = false
    func perform() async throws -> some IntentResult {
        WidgetState.pend("donetask")
        await WidgetCenterReload.now()
        return .result()
    }
}

struct FileMoney: AppIntent {
    static var title: LocalizedStringResource = "File it"
    static var openAppWhenRun: Bool = true
    func perform() async throws -> some IntentResult {
        WidgetState.pend("file")
        return .result()
    }
}

enum WidgetCenterReload {
    @MainActor
    static func now() {
        WidgetCenter.current.reloadAllTimelines()
    }
}
