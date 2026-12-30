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
    @StateObject private var icons = IconSheet.shared
    @StateObject private var page = PageLoad.shared

    var body: some Scene {
        WindowGroup {
            WebHold().ignoresSafeArea()
                .overlay {
                    if page.phase != .shown {
                        StartScreen(failed: page.phase == .failed) { Bridge.shared.retry() }
                    }
                }
                .sheet(isPresented: $icons.shown, onDismiss: { Bridge.shared.unlockIfLocked() }) { IconPicker(redraw: icons.redraw) }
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

/// The "Change app icon" entry under a long press on the Home Screen icon.
final class SceneDel: NSObject, UIWindowSceneDelegate {
    private static let icons = "app.otf.proof.icons"

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if options.shortcutItem?.type == Self.icons { IconSheet.shared.open() }
    }

    func windowScene(_ scene: UIWindowScene, performActionFor item: UIApplicationShortcutItem) async -> Bool {
        guard item.type == Self.icons else { return false }
        IconSheet.shared.open()
        return true
    }
}

final class AppDel: NSObject, UIApplicationDelegate {
    func application(_ a: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SceneDel.self
        return configuration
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
        let renew = UNNotificationAction(identifier: Renewal.renewAction, title: "Renew now", options: [.foreground])
        let later = UNNotificationAction(identifier: Renewal.snoozeAction, title: "Snooze 3 hours", options: [])
        center.setNotificationCategories([UNNotificationCategory(identifier: "REST", actions: [plus, minus], intentIdentifiers: []), UNNotificationCategory(identifier: "MONEY", actions: [file], intentIdentifiers: []), UNNotificationCategory(identifier: "TIMER", actions: [pause, stop], intentIdentifiers: []), UNNotificationCategory(identifier: "WATER", actions: [glass], intentIdentifiers: []), UNNotificationCategory(identifier: "TASK", actions: [done], intentIdentifiers: []), UNNotificationCategory(identifier: Renewal.category, actions: [renew, later], intentIdentifiers: [])])
        #if targetEnvironment(simulator)
        // Quiet by default, so no test meets the system's question. The screenshot run asks properly.
        let full = ProcessInfo.processInfo.environment["OTF_TEST_FULL_NOTIFICATIONS"] == "1"
        center.requestAuthorization(options: full ? [.alert, .sound] : [.provisional, .sound]) { _, _ in Task { @MainActor in Bridge.shared.updateReminderCapability() } }
        #else
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in Task { @MainActor in Bridge.shared.updateReminderCapability() } }
        #endif
        center.delegate = Bridge.shared
        RingSync.register()
        // Renewing is SideStore's job: nothing here pops up, rings or puts a card up for it.
        RenewalCenter.quiet = true
        // A workout or timer card always takes priority over the renewal card.
        RenewalCenter.isBusy = { SharedStore.timer().running }
        RenewalCenter.renewed = { Bridge.shared.sendProfile() }
        #if targetEnvironment(simulator)
        SimulatorHooks.run()
        #endif
        Task { await RenewalCenter.refresh() }
        return true
    }
}
