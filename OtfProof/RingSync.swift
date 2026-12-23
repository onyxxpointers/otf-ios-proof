import Foundation
import HealthKit
import BackgroundTasks
import UIKit
import os

enum RingSync {
    static let fallbackTaskID = "app.otf.proof.ringrefresh"
    static var taskID: String {
        TaskIdentifier.resolve(permitted: Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String] ?? [],
                               suffix: ".ringrefresh", fallback: fallbackTaskID)
    }
    static let log = Logger(subsystem: "app.otf.proof", category: "ringsync")

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskID, using: .main) { task in
            guard let t = task as? BGAppRefreshTask else { return }
            schedule()
            let work = Task { @MainActor in
                await RenewalCenter.refresh()
                await Commands.flush()
                let ok = await sync()
                t.setTaskCompleted(success: ok && !Task.isCancelled)
            }
            t.expirationHandler = { work.cancel() }
        }
    }

    static func schedule() {
        let req = BGAppRefreshTaskRequest(identifier: taskID)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 4 * 3600)
        try? BGTaskScheduler.shared.submit(req)
    }

    private static var running: Task<Bool, Never>?

    /// Overlapping callers share one run, so there is only ever one permission request.
    @MainActor
    static func sync() async -> Bool {
        if let running { return await running.value }
        let task = Task { @MainActor in
            let ok = await perform()
            running = nil
            return ok
        }
        running = task
        return await task.value
    }

    private static var readTypes: Set<HKObjectType> {
        [HKQuantityType(.stepCount), HKQuantityType(.restingHeartRate),
         HKQuantityType(.heartRateVariabilitySDNN), HKCategoryType(.sleepAnalysis)]
    }

    @MainActor
    private static func perform() async -> Bool {
        #if targetEnvironment(simulator)
        if SimulatorHooks.holdsSync { return false }
        #endif
        guard HealthAccess.isSigned(MachOEntitlements.ofRunningExecutable()),
              HKHealthStore.isHealthDataAvailable(), let code = SyncCode.read() else { return false }
        let store = HKHealthStore()
        do {
            // HealthKit never says whether reads were granted, only whether it still has to ask.
            let status = try await store.statusForAuthorizationRequest(toShare: [], read: readTypes)
            if status == .shouldRequest {
                // The sheet needs a visible app; wait for the user's answer however long it takes.
                guard UIApplication.shared.applicationState == .active else { return false }
                try await store.requestAuthorization(toShare: [], read: readTypes)
            }
            // A query error (for example a locked device) aborts, so partial data is never uploaded.
            let days = try await collect(store: store)
            guard !days.isEmpty else { return false }
            return await upload(code: code, days: days)
        } catch {
            log.error("sync failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    private static func collect(store: HKHealthStore) async throws -> [[String: Any]] {
        let cal = Calendar.current
        let now = Date()
        let start = cal.startOfDay(for: cal.date(byAdding: .day, value: -29, to: now)!)
        // One day earlier, so the night that began before the window is whole.
        let lead = cal.date(byAdding: .day, value: -1, to: start)!
        let window = HKQuery.predicateForSamples(withStart: start, end: now, options: .strictStartDate)

        let stepQuery = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.stepCount), predicate: window),
            options: .cumulativeSum, anchorDate: start, intervalComponents: DateComponents(day: 1))
        var steps: [String: Double] = [:]
        for s in try await stepQuery.result(for: store).statistics() {
            if let q = s.sumQuantity() { steps[DayKey.string(s.startDate, cal)] = q.doubleValue(for: .count()) }
        }

        let sleepQuery = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: HKQuery.predicateForSamples(withStart: lead, end: now, options: []))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        let asleep = HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue)
        let intervals = try await sleepQuery.result(for: store)
            .filter { asleep.contains($0.value) }
            .map { DateInterval(start: $0.startDate, end: $0.endDate) }
        let sleep = SleepMath.minutesByWakeDay(intervals, calendar: cal)

        func quantities(_ id: HKQuantityTypeIdentifier) async throws -> [HKQuantitySample] {
            try await HKSampleQueryDescriptor(
                predicates: [.quantitySample(type: HKQuantityType(id), predicate: window)],
                sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store)
        }
        var hr: [String: Double] = [:]
        for s in try await quantities(.restingHeartRate) {
            hr[DayKey.string(s.startDate, cal)] = s.quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        }
        var hrvSum: [String: (Double, Int)] = [:]
        for s in try await quantities(.heartRateVariabilitySDNN) {
            let d = DayKey.string(s.startDate, cal)
            let cur = hrvSum[d] ?? (0, 0)
            hrvSum[d] = (cur.0 + s.quantity.doubleValue(for: .secondUnit(with: .milli)), cur.1 + 1)
        }

        return (0...29).reversed().compactMap { i in
            let d = DayKey.string(cal.date(byAdding: .day, value: -i, to: now)!, cal)
            var row: [String: Any] = ["date": d]
            if let v = steps[d] { row["steps"] = Int(v) }
            if let v = sleep[d] { row["sleep"] = v }
            if let v = hr[d] { row["hr"] = Int(v) }
            if let v = hrvSum[d] { row["hrv"] = Int(v.0 / Double(v.1)) }
            return row.count > 1 ? row : nil
        }
    }

    private static func upload(code: String, days: [[String: Any]]) async -> Bool {
        func post(_ path: String, _ body: [String: Any]) async -> Bool {
            var b = body
            b["code"] = code
            guard let data = try? JSONSerialization.data(withJSONObject: b),
                  let req = Backend.request(path, code: code, body: data),
                  let (_, status) = try? await Backend.send(req) else { return false }
            return status == 200
        }
        var ok = true
        // Only today's row may be reported as today.
        if let today = days.last, today["date"] as? String == DayKey.string(Date(), Calendar.current) {
            // A missing step count is left out: sent as 0 it would overwrite the real one.
            var body: [String: Any] = ["hr": today["hr"] ?? NSNull(), "sleep": today["sleep"] ?? NSNull(), "source": "healthkit"]
            body["steps"] = today["steps"]
            ok = await post("/ingest", body)
        }
        let history = await post("/ingest-history", ["days": days])
        return ok && history
    }
}
