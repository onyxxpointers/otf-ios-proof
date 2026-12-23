import UIKit
import ActivityKit

/// Signing reminders, kept apart from every other notification and Live Activity the app
/// uses. Nothing here alerts: the card is started without an alert configuration, and it is
/// never scheduled ahead, because a scheduled Live Activity is required to alert.
@MainActor
enum RenewalCenter {
    /// Replaced by simulator tests, where there is no provisioning profile.
    static var expiry: () -> Date? = { ProvisionProfile.load()?.expiration }
    /// Set by an app that has other Live Activities which must take priority.
    static var isBusy: () -> Bool = { false }
    static let snoozeKey = "renewalSnoozedUntil"

    static let scheduler = RenewalScheduler(store: .standard, backend: SigningNotifications())

    static var snoozedUntil: Date? { UserDefaults.standard.object(forKey: snoozeKey) as? Date }

    /// Call once at launch.
    static func install() {
        SigningActions.snooze = { await snooze() }
    }

    static func refresh() async {
        await scheduler.refresh(expiry: expiry())
        await updateCard()
    }

    static func snooze() async {
        let until = RenewalSchedule.promptSnoozeUntil(expiry: expiry(), now: Date())
        UserDefaults.standard.set(until, forKey: snoozeKey)
        await endCard()
        await scheduler.snooze(expiry: expiry())
    }

    private static var cards: [Activity<RenewalAttrs>] { Activity<RenewalAttrs>.activities }

    static func endCard() async {
        for card in cards { await card.end(nil, dismissalPolicy: .immediate) }
    }

    private static func updateCard() async {
        let deadline = expiry()
        let now = Date()
        guard RenewalSchedule.cardDue(expiry: deadline, now: now, snoozedUntil: snoozedUntil, calendar: .current), !isBusy() else {
            return await endCard()
        }
        let windowEnd = Calendar.current.date(bySettingHour: RenewalSchedule.quietFrom, minute: 0, second: 0, of: now)
        let content = ActivityContent(state: RenewalAttrs.ContentState(deadline: deadline), staleDate: windowEnd, relevanceScore: 0)
        if let card = cards.first(where: { $0.activityState == .active || $0.activityState == .stale }) {
            await card.update(content)
        } else {
            // Ended after the system's eight hour limit but still on the Lock Screen: replace it.
            await endCard()
            showCard(content)
        }
    }

    /// Starting needs the app in the foreground; otherwise the next activation does it.
    static func showCard(_ content: ActivityContent<RenewalAttrs.ContentState>) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        _ = try? Activity<RenewalAttrs>.request(attributes: RenewalAttrs(), content: content, pushType: nil)
    }

    static func handle(_ url: URL) {
        if url.scheme == RenewalAttrs.renewLink.scheme { requestRenew() }
    }

    /// Opening another app only works while active, which may be a moment after the tap.
    static func requestRenew() {
        Task { @MainActor in
            for _ in 0..<40 {
                if UIApplication.shared.applicationState == .active { return openSideStore() }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    private static func openSideStore() {
        launch(Renewal.link(useShortcut: UserDefaults.standard.bool(forKey: Renewal.useShortcutKey)))
    }

    private static func launch(_ link: URL) {
        UIApplication.shared.open(link, options: [:]) { opened in
            guard !opened else { return }
            // Without the Shortcuts app, fall back to opening SideStore directly.
            Task { @MainActor in link == Renewal.url ? showMissingSideStore() : launch(Renewal.url) }
        }
    }

    private static func topController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.windows.first(where: \.isKeyWindow)?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }

    private static func showMissingSideStore() {
        let alert = UIAlertController(title: "SideStore is not installed",
                                      message: "This app could not open SideStore. Install SideStore on this iPhone, or renew with the tool you installed this app with, before it expires.",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        topController()?.present(alert, animated: true)
    }
}
