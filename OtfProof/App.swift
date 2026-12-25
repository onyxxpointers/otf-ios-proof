import SwiftUI
import WebKit
import UserNotifications

struct WebHold: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView { Bridge.shared.makeWebView() }
    func updateUIView(_ v: WKWebView, context: Context) {}
}

@main
struct OtfProofApp: App {
    @UIApplicationDelegateAdaptor(AppDel.self) var del
    @Environment(\.scenePhase) private var phase
    @StateObject private var renewal = RenewalPromptModel.shared

    var body: some Scene {
        WindowGroup {
            WebHold().ignoresSafeArea()
                .fullScreenCover(isPresented: $renewal.shown) { RenewalPromptView(model: renewal) }
                .onOpenURL { url in
                    guard PayLink.matches(url) else { return RenewalCenter.handle(url) }
                    if let query = PayLink.query(from: url) { Bridge.shared.openPay(query) }
                }
        }
        // The app delegate's become-active callbacks are not called for scene-based apps.
        .onChange(of: phase, initial: true) { _, new in
            switch new {
            case .active: Bridge.shared.activated()
            case .background:
                OtfFace.gate.enteredBackground()
                RingSync.schedule()
            default: break
            }
        }
    }
}

final class AppDel: NSObject, UIApplicationDelegate {
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let center = UNUserNotificationCenter.current()
        let plus = UNNotificationAction(identifier: "PLUS15", title: "+15 s", options: [])
        let minus = UNNotificationAction(identifier: "MINUS15", title: "-15 s", options: [])
        let file = UNNotificationAction(identifier: "FILE", title: "Say why", options: [])
        let stop = UNNotificationAction(identifier: "STOPTIMER", title: "Stop and log", options: [])
        let pause = UNNotificationAction(identifier: "PAUSETIMER", title: "Pause", options: [])
        let glass = UNNotificationAction(identifier: "LOGWATER", title: "Log a glass", options: [])
        let done = UNNotificationAction(identifier: "DONETASK", title: "Mark done", options: [])
        let renew = UNNotificationAction(identifier: Renewal.renewAction, title: "Renew now", options: [.foreground])
        let later = UNNotificationAction(identifier: Renewal.snoozeAction, title: "Snooze 3 hours", options: [])
        center.setNotificationCategories([UNNotificationCategory(identifier: "REST", actions: [plus, minus], intentIdentifiers: []), UNNotificationCategory(identifier: "MONEY", actions: [file], intentIdentifiers: []), UNNotificationCategory(identifier: "TIMER", actions: [pause, stop], intentIdentifiers: []), UNNotificationCategory(identifier: "WATER", actions: [glass], intentIdentifiers: []), UNNotificationCategory(identifier: "TASK", actions: [done], intentIdentifiers: []), UNNotificationCategory(identifier: Renewal.category, actions: [renew, later], intentIdentifiers: [])])
        #if targetEnvironment(simulator)
        center.requestAuthorization(options: [.provisional, .sound]) { _, _ in Task { @MainActor in Bridge.shared.updateReminderCapability() } }
        #else
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in Task { @MainActor in Bridge.shared.updateReminderCapability() } }
        #endif
        center.delegate = Bridge.shared
        RingSync.register()
        RenewalCenter.install()
        // A workout or timer card always takes priority over the renewal card.
        RenewalCenter.isBusy = { SharedStore.timer().running }
        RenewalCenter.renewed = {
            Task {
                await RenewalPromptModel.shared.update()
                Bridge.shared.sendProfile()
            }
        }
        #if targetEnvironment(simulator)
        SimulatorHooks.run()
        #endif
        Task { await RenewalCenter.refresh() }
        return true
    }
}
