import SwiftUI
import WebKit
import UserNotifications
import HealthKit

class Bridge: NSObject, WKScriptMessageHandler, UNUserNotificationCenterDelegate {
    weak var web: WKWebView?
    func userContentController(_ uc: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let dict = m.body as? [String: Any], let cmd = dict["cmd"] as? String else { return }
        switch cmd {
        case "timerStart":
            let title = dict["title"] as? String ?? "Training (football or gym)"
            LiveTimer.start(name: title)
            WidgetState.set("timerRunning", true)
            WidgetState.set("timerTitle", title)
            WidgetState.set("timerStartedAt", Date().timeIntervalSince1970)
            WidgetState.set("timerPausedAt", nil)
        case "timerStop":
            LiveTimer.stop()
            WidgetState.set("timerRunning", false)
        case "timerPause":
            WidgetState.set("timerPausedAt", Date().timeIntervalSince1970)
        case "waterLog":
            WidgetState.set("waterMl", (dict["ml"] as? Double) ?? 0)
        case "taskDone":
            WidgetState.set("topMit", (dict["next"] as? String) ?? "")
        case "moneyLine":
            WidgetState.set("lastMoney", (dict["line"] as? String) ?? "")
        case "restStart":
            let secs = (dict["secs"] as? Double) ?? 90
            LiveTimer.update(rest: Date().addingTimeInterval(secs))
            scheduleRestNotification(in: secs)
        case "restAdjust":
            let d = (dict["d"] as? Double) ?? 15
            let cur = SharedStore.restEndsAt() ?? Date()
            LiveTimer.update(rest: max(Date(), cur.addingTimeInterval(d)))
        case "moneyMoved":
            let line = dict["line"] as? String ?? "Money moved"
            scheduleMoneyNotification(line: line)
        default: break
        }
    }
    func scheduleRestNotification(in secs: Double) {
        let c = UNMutableNotificationContent()
        c.title = "Resting"
        c.body = "Tap the buttons right here, no app needed."
        c.categoryIdentifier = "REST"
        c.sound = .default
        let req = UNNotificationRequest(identifier: "rest-\(Int(Date().timeIntervalSince1970))", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, secs), repeats: false))
        UNUserNotificationCenter.current().add(req)
    }
    func scheduleMoneyNotification(line: String) {
        let c = UNMutableNotificationContent()
        c.title = "Money moved"
        c.body = line
        c.categoryIdentifier = "MONEY"
        c.sound = .default
        let req = UNNotificationRequest(identifier: "money-\(Int(Date().timeIntervalSince1970))", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false))
        UNUserNotificationCenter.current().add(req)
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        switch r.actionIdentifier {
        case "PLUS15": LiveTimer.update(rest: (SharedStore.restEndsAt() ?? Date()).addingTimeInterval(15))
        case "MINUS15": LiveTimer.update(rest: max(Date(), (SharedStore.restEndsAt() ?? Date()).addingTimeInterval(-15)))
        case "FILE": try? await web?.evaluateJavaScript("window.location.href='./?action=file'")
        case "STOPTIMER": try? await web?.evaluateJavaScript("window.location.href='./?action=stoptimer'")
        case "PAUSETIMER": try? await web?.evaluateJavaScript("window.location.href='./?action=pausetimer'")
        case "LOGWATER": try? await web?.evaluateJavaScript("window.location.href='./?action=logwater'")
        case "DONETASK": try? await web?.evaluateJavaScript("window.location.href='./?action=donetask'")
        default: break
        }
    }
}

struct WebHold: UIViewRepresentable {
    let bridge: Bridge
    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.userContentController.add(bridge, name: "otfNative")
        let w = WKWebView(frame: .zero, configuration: cfg)
        bridge.web = w
        if let u = URL(string: "https://otf-9q0.pages.dev/") { w.load(URLRequest(url: u)) }
        return w
    }
    func updateUIView(_ v: WKWebView, context: Context) {}
}

@main
struct OtfProofApp: App {
    @UIApplicationDelegateAdaptor(AppDel.self) var del
    var body: some Scene { WindowGroup { MainView() } }
}

class AppDel: NSObject, UIApplicationDelegate {
    static func grabCode() {
        Task { @MainActor in
            guard let v = try? await BridgeHolder.shared.bridge.web?.evaluateJavaScript("(JSON.parse(localStorage.getItem('otfSync')||'null')||{}).code||''"), let s = v as? String, !s.isEmpty else { return }
            RingSync.storeCode(s)
            RingSync.syncNow { _ in }
        }
    }
    func applicationDidBecomeActive(_ a: UIApplication) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { AppDel.grabCode() }
        let cmd = WidgetState.str("pendingCmd")
        if !cmd.isEmpty {
            WidgetState.set("pendingCmd", nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                let js = "window.location.href='./?action=" + cmd + "'"
                Task { @MainActor in try? await BridgeHolder.shared.bridge.web?.evaluateJavaScript(js) }
            }
        }
    }
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let center = UNUserNotificationCenter.current()
        let plus = UNNotificationAction(identifier: "PLUS15", title: "+15 s", options: [])
        let minus = UNNotificationAction(identifier: "MINUS15", title: "-15 s", options: [])
        let file = UNNotificationAction(identifier: "FILE", title: "Say why", options: [])
        let stop = UNNotificationAction(identifier: "STOPTIMER", title: "Stop and log", options: [])
        let pause = UNNotificationAction(identifier: "PAUSETIMER", title: "Pause", options: [])
        let glass = UNNotificationAction(identifier: "LOGWATER", title: "Log a glass", options: [])
        let done = UNNotificationAction(identifier: "DONETASK", title: "Mark done", options: [])
        center.setNotificationCategories([UNNotificationCategory(identifier: "REST", actions: [plus, minus], intentIdentifiers: []), UNNotificationCategory(identifier: "MONEY", actions: [file], intentIdentifiers: []), UNNotificationCategory(identifier: "TIMER", actions: [pause, stop], intentIdentifiers: []), UNNotificationCategory(identifier: "WATER", actions: [glass], intentIdentifiers: []), UNNotificationCategory(identifier: "TASK", actions: [done], intentIdentifiers: [])])
        #if targetEnvironment(simulator)
        center.requestAuthorization(options: [.provisional, .sound]) { _, _ in }
        #else
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        #endif
        center.delegate = BridgeHolder.shared.bridge
        RingSync.register()
        RingSync.schedule()
        RingSync.syncNow { _ in }
        if ProcessInfo.processInfo.environment["OTF_RING_TEST"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                RingSync.plog("hook start")
                RingSync.storeCode("ringchain-proof-1208")
                let store = HKHealthStore()
                guard let stepT = HKQuantityType.quantityType(forIdentifier: .stepCount), let restT = HKQuantityType.quantityType(forIdentifier: .restingHeartRate) else { return }
                let cal = Calendar.current
                let now = Date()
                var s1Start = max(cal.startOfDay(for: now), now.addingTimeInterval(-3600))
                if s1Start >= now { s1Start = now.addingTimeInterval(-60) }
                let s2End = now.addingTimeInterval(-120)
                var s2Start = max(cal.startOfDay(for: now), s2End.addingTimeInterval(-60))
                if s2Start >= s2End { s2Start = s2End.addingTimeInterval(-60) }
                let s1 = HKQuantitySample(type: stepT, quantity: HKQuantity(unit: .count(), doubleValue: 4321), start: s1Start, end: now)
                let s2 = HKQuantitySample(type: restT, quantity: HKQuantity(unit: HKUnit.count().unitDivided(by: .minute()), doubleValue: 51), start: s2Start, end: s2End)
                let kickLock = NSLock()
                var kicked = false
                func kick(_ tag: String) {
                    kickLock.lock()
                    let first = !kicked
                    kicked = true
                    kickLock.unlock()
                    guard first else { return }
                    RingSync.plog("hook kick " + tag)
                    RingSync.syncNow { _ in }
                }
                func trySave(_ tag: String) {
                    store.save([s1, s2]) { okSave, err in
                        RingSync.plog("hook save " + tag + " ok=" + (okSave ? "1" : "0") + " err=" + String(describing: err?.localizedDescription))
                        if okSave { kick("save-" + tag) }
                    }
                }
                trySave("t3")
                DispatchQueue.global().asyncAfter(deadline: .now() + 14) { trySave("t14") }
                DispatchQueue.global().asyncAfter(deadline: .now() + 24) { trySave("t24") }
                store.requestAuthorization(toShare: [stepT, restT], read: [stepT, restT]) { ok, _ in
                    RingSync.plog("hook auth ok=" + (ok ? "1" : "0"))
                    if ok { trySave("auth") }
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { AppDel.grabCode() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            if ProcessInfo.processInfo.environment["OTF_WITH_ISLAND"] == "1" {
                LiveTimer.start(name: "Training (football or gym)")
            }
            for (i, delay) in [6.0, 16.0, 26.0, 36.0, 48.0, 60.0].enumerated() {
                let c = UNMutableNotificationContent()
                c.title = "Resting"
                c.body = "Tap the buttons right here, no app needed."
                c.categoryIdentifier = "REST"
                c.sound = .default
                center.add(UNNotificationRequest(identifier: "rest-demo-\(i)", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)))
            }
        }
        return true
    }
}

final class BridgeHolder: ObservableObject {
    static let shared = BridgeHolder()
    let bridge = Bridge()
}

struct MainView: View {
    var body: some View {
        WebHold(bridge: BridgeHolder.shared.bridge).ignoresSafeArea()
    }
}
