import UIKit
import ActivityKit

/// Signing reminders, kept apart from every other notification and Live Activity the app
/// uses. Nothing here alerts: the card is started without an alert configuration, and it is
/// never scheduled ahead, because a scheduled Live Activity is required to alert.
@MainActor
enum RenewalCenter {
    /// Replaced by simulator tests, where there is no provisioning profile.
    static var bundledExpiry: () -> Date? = { ProvisionProfile.load()?.expiration }
    static var state: SigningState { SigningState.resolve(bundled: bundledExpiry(), record: .load(), now: Date()) }
    /// What reminders aim at; an estimate when the real date is not known.
    static func expiry() -> Date? { state.reminderDeadline }
    /// Called after a renewal is reported.
    static var renewed: () -> Void = {}
    /// Set by the app: no card and no reminders. What is wrong is said in Settings only.
    static var quiet = false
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
        // Nil cancels whatever an earlier build had scheduled.
        await scheduler.refresh(expiry: quiet ? nil : expiry(), unknownSince: quiet ? nil : state.unknownSince)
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
        guard !quiet, RenewalSchedule.cardDue(expiry: deadline, now: now, snoozedUntil: snoozedUntil, calendar: .current), !isBusy() else {
            return await endCard()
        }
        let windowEnd = Calendar.current.date(bySettingHour: RenewalSchedule.quietFrom, minute: 0, second: 0, of: now)
        let content = ActivityContent(state: RenewalAttrs.ContentState(deadline: state.knownExpiry), staleDate: windowEnd, relevanceScore: 0)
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

    /// Runs in the background, also with the phone locked.
    static func recordShortcutReport() async -> String {
        var record = SigningRecord.load()
        record.shortcutAt = Date()
        record.save()
        UserDefaults.standard.removeObject(forKey: snoozeKey)
        await refresh()
        renewed()
        return state.sentence()
    }

    static func handle(_ url: URL) {
        if url.scheme == RenewalAttrs.renewLink.scheme, url.host == RenewalAttrs.renewLink.host { return requestRenew() }
        guard let record = RenewalReport.apply(url, to: .load(), now: Date()) else { return }
        record.save()
        UserDefaults.standard.removeObject(forKey: snoozeKey)
        whenActive {
            renewed()
            Task { await refresh() }
        }
    }

    /// Only ever on a tap. Opening another app works while active, which may be a moment later.
    static func requestRenew() {
        whenActive {
            UIApplication.shared.open(Renewal.url, options: [:]) { opened in
                guard !opened else { return }
                Task { @MainActor in tell("SideStore is not on this phone", "SideStore is what renews OTF.") }
            }
        }
    }

    private static func whenActive(_ work: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            for _ in 0..<40 {
                if UIApplication.shared.applicationState == .active { return work() }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    private static func topController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.windows.first(where: \.isKeyWindow)?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }

    static func tell(_ title: String, _ message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        topController()?.present(alert, animated: true)
    }
}
