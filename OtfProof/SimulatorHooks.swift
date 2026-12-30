#if targetEnvironment(simulator)
import Foundation
import HealthKit
import ActivityKit
import UserNotifications

/// Test-only behaviour driven by the launch environment. Not compiled into device builds.
enum SimulatorHooks {
    /// Keeps the app's own sync from raising a second permission sheet while a test is set up.
    @MainActor static var holdsSync = ProcessInfo.processInfo.environment["OTF_SKIP_HEALTH"] == "1"
        || ProcessInfo.processInfo.environment["OTF_RING_TEST"] == "1"

    @MainActor
    static func run() {
        let env = ProcessInfo.processInfo.environment
        // A test-provided expiry, or none.
        let expiry = env["OTF_TEST_EXPIRY_HOURS"].flatMap(Double.init).map { Date().addingTimeInterval($0 * 3600) }
        RenewalCenter.bundledExpiry = { expiry }
        if env["OTF_TEST_RESET_REMINDERS"] == "1" {
            UserDefaults.standard.removeObject(forKey: RenewalCenter.snoozeKey)
        }
        if let code = env["OTF_TEST_SYNC_CODE"] { SyncCode.store(code) }
        if env["OTF_TEST_CLEAR_PAY"] == "1" {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            try? FileManager.default.removeItem(at: support.appendingPathComponent("pay"))
        }
        if env["OTF_RUN_INTENTS"] == "1" {
            Task {
                try? await Task.sleep(for: .seconds(3))
                Commands.queue.remove(ids: Set(Commands.queue.all().map(\.id)))
                await LiveTimer.start(name: "Stub session")
                _ = try? await PauseTimer().perform()
                _ = try? await LogGlass().perform()
                WidgetState.set("topMit", "Stub task")
                _ = try? await MarkDone().perform()
            }
        }
        if env["OTF_RUN_PAY_INTENT"] == "1" {
            Task {
                var intent = LogCardPaymentIntent()
                intent.amount = env["OTF_PAY_AMOUNT"] ?? "12,50 z\u{142}"
                intent.merchant = env["OTF_PAY_SHOP"] ?? "Stub shop & co"
                intent.card = env["OTF_PAY_CARD"] ?? "Stub card"
                _ = try? await intent.perform()
            }
        }
        // Widgets have something to show before the page sends its own day.
        if let text = env["OTF_SEED_DAY"], DaySummary.load() == nil,
           let message = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] {
            DaySummary(message: message)?.save()
        }
        if env["OTF_TEST_PAGE_PROBE"] == "1" {
            Task { @MainActor in
                while true {
                    Bridge.shared.probe(pageProbe) { value in
                        guard let text = value as? String,
                              let found = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return }
                        Task { await post("_page", found) }
                    }
                    try? await Task.sleep(for: .seconds(1))
                }
            }
        }
        if env["OTF_HEARTBEAT"] == "1" {
            // A blocked main thread ends the app at once, with every thread's stack in the
            // crash report, instead of leaving the test to wait for minutes.
            Thread.detachNewThread {
                Thread.sleep(forTimeInterval: 5)
                while true {
                    let answered = DispatchSemaphore(value: 0)
                    DispatchQueue.main.async { answered.signal() }
                    if answered.wait(timeout: .now() + 15) == .timedOut { fatalError("main thread did not answer for 15 s") }
                    Thread.sleep(forTimeInterval: 1)
                }
            }
            // Beats come from the main thread, so they stop when it is blocked.
            Task { @MainActor in
                while true {
                    await post("beat", ["builds": IconPicker.builds])
                    // While the change is pending, under the system's alert, rebuild the picker
                    // again and again. Not before: the screen is left alone while it opens.
                    if IconPicker.changing { IconSheet.shared.redraw += 1 }
                    try? await Task.sleep(for: .milliseconds(500))
                }
            }
        }
        if env["OTF_RING_TEST"] == "1" {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                await seedAndSync()
            }
        }
    }

    /// What the page itself holds: the rest, the timer, the water and what is ticked today.
    private static let pageProbe = """
    (function () {
      var get = function (k) { return JSON.parse(localStorage.getItem(k) || 'null'); };
      var s = get('otfSess'), t = get('otfTimer'), p = get('planner') || { tasks: [] }, d = new Date();
      var day = d.getFullYear() + '-' + ('0' + (d.getMonth() + 1)).slice(-2) + '-' + ('0' + d.getDate()).slice(-2);
      var w = p.tasks.filter(function (x) { return x.id === 'seed-water'; })[0];
      return JSON.stringify({ restEnd: (s && s.restEnd) || 0, timer: !!(t && t.startedAt), paused: !!(t && t.pausedAt),
        water: w ? ((w.history || {})[day] || 0) : 0,
        done: p.tasks.filter(function (x) { return x.done || (x.history || {})[day]; }).map(function (x) { return x.title; }) });
    })()
    """

    /// Tells the stub which timer cards exist, so a test can see them without the Lock Screen.
    static func reportCards() async {
        let names = Activity<TimerAttrs>.activities
            .filter { $0.activityState == .active || $0.activityState == .stale }
            .map(\.attributes.taskName)
        await post("cards", ["cards": names])
    }

    /// Tells the stub what the app's own notification requests are.
    static func reportReminders() async {
        let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
        let rows: [[String: Any]] = pending.filter { $0.identifier.hasPrefix(ReminderPlan.prefix) }.map {
            ["id": $0.identifier, "title": $0.content.title, "body": $0.content.body, "silent": $0.content.sound == nil,
             "quiet": $0.content.interruptionLevel != .timeSensitive && $0.content.interruptionLevel != .critical]
        }
        await post("pending", ["pending": rows])
    }

    private static func post(_ path: String, _ body: [String: Any]) async {
        var request = URLRequest(url: URL(string: Backend.baseURL + "/" + path)!)
        request.httpMethod = "POST"
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        _ = try? await URLSession.shared.data(for: request)
    }

    private static func env(_ name: String, _ fallback: Double) -> Double {
        ProcessInfo.processInfo.environment[name].flatMap(Double.init) ?? fallback
    }

    /// Writes known samples through the normal permission sheet, then runs a real sync.
    @MainActor
    private static func seedAndSync() async {
        let store = HKHealthStore()
        let steps = HKQuantityType(.stepCount)
        let rest = HKQuantityType(.restingHeartRate)
        let sleep = HKCategoryType(.sleepAnalysis)
        let read: Set<HKObjectType> = [steps, rest, sleep, HKQuantityType(.heartRateVariabilitySDNN)]
        do {
            try await store.requestAuthorization(toShare: [steps, rest, sleep], read: read)
            let now = Date()
            let dayStart = Calendar.current.startOfDay(for: now)
            func ago(_ s: TimeInterval) -> Date { max(dayStart, now.addingTimeInterval(-s)) }
            let asleep = HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue
            // Two sources' worth of overlap: the union is 59 minutes, the naive sum 88.
            try await store.save([
                HKQuantitySample(type: steps, quantity: HKQuantity(unit: .count(), doubleValue: env("OTF_SEED_STEPS", 4321)), start: ago(3600), end: now),
                HKQuantitySample(type: rest, quantity: HKQuantity(unit: HKUnit.count().unitDivided(by: .minute()), doubleValue: 51), start: ago(180), end: ago(120)),
                HKCategorySample(type: sleep, value: asleep, start: ago(3600), end: ago(60)),
                HKCategorySample(type: sleep, value: asleep, start: ago(1800), end: ago(60)),
            ])
            holdsSync = false
            let ok = await RingSync.sync()
            RingSync.log.info("seeded sync ok=\(ok)")
        } catch {
            RingSync.log.error("seed failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
#endif
