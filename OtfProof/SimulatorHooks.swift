#if targetEnvironment(simulator)
import Foundation
import HealthKit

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
        if env["OTF_RING_TEST"] == "1" {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                await seedAndSync()
            }
        }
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
                HKQuantitySample(type: steps, quantity: HKQuantity(unit: .count(), doubleValue: 4321), start: ago(3600), end: now),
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
