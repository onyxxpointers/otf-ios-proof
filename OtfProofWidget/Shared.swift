import Foundation
import ActivityKit
import AppIntents
import WidgetKit
import os

struct TimerAttrs: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var startedAt: Date
        var restEndsAt: Date?
        var paused: Bool
        var pausedElapsed: TimeInterval = 0
        var area = ""
    }
    var taskName: String
}

enum SharedStore {
    static var suite: UserDefaults? { OtfGroup.defaults }
    static func restEndsAt() -> Date? {
        guard let t = suite?.double(forKey: "restEndsAt"), t > 0 else { return nil }
        return Date(timeIntervalSince1970: t)
    }
    static func setRestEndsAt(_ d: Date?) { suite?.set(d?.timeIntervalSince1970 ?? 0, forKey: "restEndsAt") }
    static func taskName() -> String { suite?.string(forKey: "timerTitle") ?? "Training (football or gym)" }
    static func timer() -> TimerState { TimerState.load(suite) }
}

enum WidgetState {
    static var d: UserDefaults? { SharedStore.suite }
    static func set(_ key: String, _ v: Any?) { if let v { d?.set(v, forKey: key) } else { d?.removeObject(forKey: key) } }
    static func str(_ key: String) -> String { d?.string(forKey: key) ?? "" }
    static func num(_ key: String) -> Double { d?.double(forKey: key) ?? 0 }
}

enum LiveTimer {
    /// The card of a rest between sets while no session is timed; a workout runs no timer.
    static let restName = "Rest"
    static let log = Logger(subsystem: "app.otf.proof", category: "card")

    static func contentState(_ t: TimerState, now: Date = Date()) -> TimerAttrs.ContentState {
        let rest = SharedStore.restEndsAt().flatMap { $0 > now ? $0 : nil }
        return TimerAttrs.ContentState(startedAt: t.effectiveStart, restEndsAt: rest, paused: t.paused, pausedElapsed: t.elapsed(at: now), area: WidgetState.str("timerArea"))
    }

    /// `from` carries on a session that began somewhere else.
    static func start(name: String, from: TimerState? = nil) async {
        // The timer takes priority over the renewal card.
        for card in Activity<RenewalAttrs>.activities { await card.end(nil, dismissalPolicy: .immediate) }
        WidgetState.set("timerTitle", name)
        if from == nil { WidgetState.set("timerArea", nil) }
        SharedStore.setRestEndsAt(nil)
        var t = from ?? TimerState()
        if from == nil { t.start(at: Date()) }
        t.save(SharedStore.suite)
        WidgetCenter.shared.reloadAllTimelines()
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        // An activity's name cannot change, so a task switch replaces it.
        var showing = false
        for a in Activity<TimerAttrs>.activities where a.activityState == .active || a.activityState == .stale {
            if a.attributes.taskName == name { showing = true } else { await a.end(nil, dismissalPolicy: .immediate) }
        }
        if !showing {
            _ = try? Activity<TimerAttrs>.request(attributes: TimerAttrs(taskName: name), content: .init(state: contentState(t), staleDate: nil), pushType: nil)
        } else {
            await refresh()
        }
    }

    static func setRest(_ rest: Date?) async {
        SharedStore.setRestEndsAt(rest)
        if SharedStore.timer().running { return await refresh() }
        let cards = Activity<TimerAttrs>.activities.filter {
            $0.attributes.taskName == restName && ($0.activityState == .active || $0.activityState == .stale)
        }
        if let rest, rest > Date() {
            // It cannot end itself; past this date it shows that the rest is over.
            let content = ActivityContent(state: contentState(SharedStore.timer()), staleDate: rest)
            if let card = cards.first {
                await card.update(content)
            } else if ActivityAuthorizationInfo().areActivitiesEnabled {
                for card in Activity<RenewalAttrs>.activities { await card.end(nil, dismissalPolicy: .immediate) }
                _ = try? Activity<TimerAttrs>.request(attributes: TimerAttrs(taskName: restName), content: content, pushType: nil)
            }
        } else {
            for card in cards { await card.end(nil, dismissalPolicy: .immediate) }
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// From the card: moves the rest, and leaves the change for the page.
    static func nudgeRest(_ seconds: Double) async {
        await setRest(max(Date(), (SharedStore.restEndsAt() ?? Date()).addingTimeInterval(seconds)))
        WidgetState.set("restAdj", WidgetState.num("restAdj") + seconds)
        await MainActor.run { NotificationCenter.default.post(name: Commands.changed, object: nil) }
    }

    static func refresh() async {
        let content = ActivityContent(state: contentState(SharedStore.timer()), staleDate: nil)
        for a in Activity<TimerAttrs>.activities { await a.update(content) }
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Applies a change to the stored timer and shows it. Returns false if it did not apply.
    @discardableResult
    static func change(_ body: (inout TimerState) -> Bool) async -> Bool {
        var t = SharedStore.timer()
        guard body(&t) else {
            log.notice("timer change did not apply, running=\(t.running) paused=\(t.paused)")
            return false
        }
        t.save(SharedStore.suite)
        log.notice("timer change: running=\(t.running) paused=\(t.paused) cards=\(Activity<TimerAttrs>.activities.count)")
        await refresh()
        return true
    }

    static func stop() async {
        var t = SharedStore.timer()
        let final = contentState(t)
        _ = t.stop()
        t.save(SharedStore.suite)
        SharedStore.setRestEndsAt(nil)
        for a in Activity<TimerAttrs>.activities { await a.end(.init(state: final, staleDate: nil), dismissalPolicy: .immediate) }
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// Commands tapped outside the web app: persisted first, then sent.
enum Commands {
    /// The app listens for this and tells the web view to pull.
    static let changed = Notification.Name("otfCommandsChanged")

    static let queue = CommandQueue(directory: (OtfGroup.container
        ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])
        .appendingPathComponent("queue", isDirectory: true))

    static let sender = CommandSender(queue: queue, base: Backend.baseURL, code: { SyncCode.read() }, transport: { try await Backend.send($0) })

    static func issue(_ kind: OtfCommand.Kind, payload: OtfCommand.Payload = .init()) async {
        queue.append(OtfCommand(kind, payload: payload))
        await flush(urgent: true)
    }

    static func flush(urgent: Bool = false) async {
        await sender.flush(urgent: urgent)
        await MainActor.run { NotificationCenter.default.post(name: changed, object: nil) }
    }
}

// The intents below conform to LiveActivityIntent so that the system performs them in the
// app's process: the Live Activity can be updated at once and the sync code stays in the app.

struct RestPlus15: LiveActivityIntent {
    static var title: LocalizedStringResource = "Plus 15 seconds"
    static var description: IntentDescription = "Adds 15 seconds to the rest timer"
    func perform() async throws -> some IntentResult {
        await LiveTimer.nudgeRest(15)
        return .result()
    }
}

struct RestMinus15: LiveActivityIntent {
    static var title: LocalizedStringResource = "Minus 15 seconds"
    static var description: IntentDescription = "Removes 15 seconds from the rest timer"
    func perform() async throws -> some IntentResult {
        await LiveTimer.nudgeRest(-15)
        return .result()
    }
}

struct PauseTimer: LiveActivityIntent {
    static var title: LocalizedStringResource = "Pause timer"
    func perform() async throws -> some IntentResult {
        if await LiveTimer.change({ $0.pause(at: Date()) }) { await Commands.issue(.timerPause) }
        return .result()
    }
}

struct ResumeTimer: LiveActivityIntent {
    static var title: LocalizedStringResource = "Resume timer"
    func perform() async throws -> some IntentResult {
        if await LiveTimer.change({ $0.resume(at: Date()) }) { await Commands.issue(.timerResume) }
        return .result()
    }
}

struct StopTimer: LiveActivityIntent {
    static var title: LocalizedStringResource = "Stop and log"
    func perform() async throws -> some IntentResult {
        let wasRunning = SharedStore.timer().running
        await LiveTimer.stop()
        if wasRunning { await Commands.issue(.timerStop) }
        return .result()
    }
}

struct LogGlass: LiveActivityIntent {
    static var title: LocalizedStringResource = "Log a glass"
    func perform() async throws -> some IntentResult {
        WidgetState.set("waterMl", WidgetState.num("waterMl") + 250)
        WidgetCenter.shared.reloadAllTimelines()
        await Commands.issue(.logWater, payload: .init(ml: 250))
        return .result()
    }
}

struct MarkDone: LiveActivityIntent {
    static var title: LocalizedStringResource = "Mark done"
    func perform() async throws -> some IntentResult {
        // Clear the line first so a second tap cannot complete a second task.
        let title = WidgetState.str("topMit")
        guard !title.isEmpty else { return .result() }
        let taskId = WidgetState.str("topMitId")
        WidgetState.set("topMit", "")
        WidgetState.set("topMitId", "")
        WidgetCenter.shared.reloadAllTimelines()
        await Commands.issue(.markDone, payload: .markDone(taskId: taskId, title: title))
        return .result()
    }
}

struct FileMoney: AppIntent {
    static var title: LocalizedStringResource = "File it"
    static var openAppWhenRun: Bool = true
    func perform() async throws -> some IntentResult {
        WidgetState.set("pendingOpen", "file")
        await MainActor.run { NotificationCenter.default.post(name: Commands.changed, object: nil) }
        return .result()
    }
}

/// A tick tapped on a widget, by the task's title, which is all the page shows.
struct TickThing: LiveActivityIntent {
    static var title: LocalizedStringResource = "Tick a task"
    static var isDiscoverable: Bool = false

    @Parameter(title: "Task") var name: String

    init() {}
    init(name: String) { self.name = name }

    func perform() async throws -> some IntentResult {
        // Off the list first, so a second tap cannot complete a second task.
        guard DaySummary.tick(name) else { return .result() }
        WidgetCenter.shared.reloadAllTimelines()
        await Commands.issue(.markDone, payload: .markDone(title: name))
        return .result()
    }
}
