import Foundation
import HealthKit
import BackgroundTasks

enum RingSync {
    static let taskID = "app.otf.proof.ringrefresh"
    static let syncURL = "https://otf-sync.clipping-onyxpointmanagement-net.workers.dev"
    static var group: UserDefaults? { UserDefaults(suiteName: "group.otf.proof") }

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskID, using: nil) { task in
            guard let t = task as? BGAppRefreshTask else { return }
            t.expirationHandler = { t.setTaskCompleted(success: false) }
            syncNow { _ in
                schedule()
                t.setTaskCompleted(success: true)
            }
        }
    }

    static func schedule() {
        let req = BGAppRefreshTaskRequest(identifier: taskID)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 4 * 3600)
        try? BGTaskScheduler.shared.submit(req)
    }

    static func storeCode(_ c: String) {
        guard !c.isEmpty else { return }
        group?.set(c, forKey: "otfCode")
    }

    static func day(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone.current
        return f.string(from: d)
    }

    static func plog(_ s: String) {
        guard let u = URL(string: syncURL + "/prooflog") else { return }
        let esc = s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        var req = URLRequest(url: u)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.httpBody = ("{\"line\":\"" + esc + "\"}").data(using: .utf8)
        let sem = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: req) { _, _, _ in sem.signal() }.resume()
        _ = sem.wait(timeout: .now() + 5)
    }

    static func syncNow(_ done: @escaping (Bool) -> Void) {
        guard HKHealthStore.isHealthDataAvailable() else { plog("syncNow no-health"); done(false); return }
        let code = group?.string(forKey: "otfCode") ?? ""
        guard !code.isEmpty else { plog("syncNoCode"); done(false); return }
        plog("syncNow enter")
        let store = HKHealthStore()
        guard let stepT = HKQuantityType.quantityType(forIdentifier: .stepCount),
              let restT = HKQuantityType.quantityType(forIdentifier: .restingHeartRate),
              let hrvT = HKQuantityType.quantityType(forIdentifier: .heartRateVariabilitySDNN),
              let sleepT = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else { done(false); return }
        let lock = NSLock()
        var started = false
        func begin(_ tag: String) {
            lock.lock()
            let first = !started
            started = true
            lock.unlock()
            guard first else { return }
            plog("syncPath " + tag)
            collect(store: store) { days, today in
                plog("collect days=" + String(days.count) + " todaySteps=" + String(describing: today["steps"]))
                guard !days.isEmpty else { plog("collect empty skip"); done(false); return }
                upload(code: code, days: days, today: today) { ok2 in
                    plog("upload ok=" + (ok2 ? "1" : "0"))
                    done(ok2)
                }
            }
        }
        if store.authorizationStatus(for: stepT) == .sharingAuthorized {
            begin("db-auth")
        } else {
            store.requestAuthorization(toShare: [], read: [stepT, restT, hrvT, sleepT]) { ok, _ in
                plog("syncAuth ok=" + (ok ? "1" : "0"))
                guard ok else { return }
                begin("auth")
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 8) { begin("timeout") }
        }
    }

    static func collect(store: HKHealthStore, _ done: @escaping ([[String: Any]], [String: Any]) -> Void) {
        let cal = Calendar.current
        let now = Date()
        let start = cal.startOfDay(for: cal.date(byAdding: .day, value: -29, to: now)!)
        var steps: [String: Double] = [:]
        var sleep: [String: Double] = [:]
        var hr: [String: Double] = [:]
        var hrv: [String: Double] = [:]
        let g = DispatchGroup()
        g.enter()
        let iq = HKStatisticsCollectionQuery(quantityType: HKQuantityType.quantityType(forIdentifier: .stepCount)!, quantitySamplePredicate: nil, options: .cumulativeSum, anchorDate: cal.startOfDay(for: now), intervalComponents: DateComponents(day: 1))
        iq.initialResultsHandler = { _, res, qerr in
            if let e = qerr { plog("qerr steps=" + e.localizedDescription) }
            res?.enumerateStatistics(from: start, to: now) { s, _ in
                if let q = s.sumQuantity() { steps[day(s.startDate)] = q.doubleValue(for: .count()) }
            }
            g.leave()
        }
        store.execute(iq)
        g.enter()
        let sp = HKSampleQuery(sampleType: HKObjectType.categoryType(forIdentifier: .sleepAnalysis)!, predicate: HKQuery.predicateForSamples(withStart: start, end: now, options: .strictStartDate), limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, _ in
            for case let s as HKCategorySample in samples ?? [] {
                let v = s.value
                guard v == HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue || v == HKCategoryValueSleepAnalysis.asleepCore.rawValue || v == HKCategoryValueSleepAnalysis.asleepDeep.rawValue || v == HKCategoryValueSleepAnalysis.asleepREM.rawValue else { continue }
            let d = day(s.startDate)
                sleep[d, default: 0] += s.endDate.timeIntervalSince(s.startDate) / 60
            }
            g.leave()
        }
        store.execute(sp)
        g.enter()
        let rq = HKSampleQuery(sampleType: HKQuantityType.quantityType(forIdentifier: .restingHeartRate)!, predicate: HKQuery.predicateForSamples(withStart: start, end: now, options: .strictStartDate), limit: HKObjectQueryNoLimit, sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]) { _, samples, _ in
            for case let s as HKQuantitySample in samples ?? [] {
                hr[day(s.startDate)] = s.quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
            }
            g.leave()
        }
        store.execute(rq)
        g.enter()
        let hq = HKSampleQuery(sampleType: HKQuantityType.quantityType(forIdentifier: .heartRateVariabilitySDNN)!, predicate: HKQuery.predicateForSamples(withStart: start, end: now, options: .strictStartDate), limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, _ in
            var acc: [String: (Double, Int)] = [:]
            for case let s as HKQuantitySample in samples ?? [] {
                let d = day(s.startDate)
                let v = s.quantity.doubleValue(for: HKUnit.secondUnit(with: .milli))
                let cur = acc[d] ?? (0, 0)
                acc[d] = (cur.0 + v, cur.1 + 1)
            }
            for (k, v) in acc { hrv[k] = v.0 / Double(max(1, v.1)) }
            g.leave()
        }
        store.execute(hq)
        g.notify(queue: .global()) {
            var days: [[String: Any]] = []
            for i in 0...29 {
                let d = day(cal.date(byAdding: .day, value: -i, to: now)!)
                var row: [String: Any] = ["date": d]
                if let v = steps[d] { row["steps"] = Int(v) }
                if let v = sleep[d] { row["sleep"] = Int(v) }
                if let v = hr[d] { row["hr"] = Int(v) }
                if let v = hrv[d] { row["hrv"] = Int(v) }
                if row.count > 1 { days.append(row) }
            }
            days.reverse()
            done(days, days.last ?? [:])
        }
    }

    static func upload(code: String, days: [[String: Any]], today: [String: Any], _ done: @escaping (Bool) -> Void) {
        func post(_ path: String, _ body: [String: Any], _ cb: @escaping (Bool) -> Void) {
            var b = body
            b["code"] = code
            guard let data = try? JSONSerialization.data(withJSONObject: b), let u = URL(string: syncURL + path) else { cb(false); return }
            var req = URLRequest(url: u)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "content-type")
            req.httpBody = data
            URLSession.shared.dataTask(with: req) { _, res, _ in
                cb((res as? HTTPURLResponse)?.statusCode == 200)
            }.resume()
        }
        post("/ingest", ["steps": today["steps"] ?? 0, "hr": today["hr"] ?? NSNull(), "sleep": today["sleep"] ?? NSNull(), "source": "healthkit"]) { _ in
            post("/ingest-history", ["days": days]) { ok in done(ok) }
        }
    }
}
