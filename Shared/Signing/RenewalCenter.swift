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
    /// Called after a renewal is reported or confirmed.
    static var renewed: () -> Void = {}
    private static let pendingKey = "renewalStartedAt"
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
        await scheduler.refresh(expiry: expiry(), unknownSince: state.unknownSince)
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

    private static let askedKey = "askedUnknownSince"

    /// Once for each time the end date gets lost; `again` when the person taps the reminder.
    static func askIfEndUnknown(again: Bool = false) {
        let state = Self.state
        let asked = again ? nil : UserDefaults.standard.object(forKey: askedKey) as? Date
        guard UnknownEnd.shouldAsk(state, askedFor: asked), let top = topController(), !(top is UIAlertController),
              let since = state.unknownSince else { return }
        UserDefaults.standard.set(since, forKey: askedKey)
        let alert = UIAlertController(title: "Did you renew OTF today?",
                                      message: "OTF was renewed at some point but does not know when it stops opening.",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "No or not sure", style: .cancel))
        alert.addAction(UIAlertAction(title: "Yes, today", style: .default) { _ in confirm() })
        top.present(alert, animated: true)
    }

    /// The reminder was tapped; on a cold launch there is no window yet.
    static func askFromReminder() {
        whenActive { askIfEndUnknown(again: true) }
    }

    private static func confirm() {
        var record = SigningRecord.load()
        record.confirmedAt = Date()
        record.save()
        UserDefaults.standard.removeObject(forKey: snoozeKey)
        renewed()
    }

    static func handle(_ url: URL) {
        if url.scheme == RenewalAttrs.renewLink.scheme, url.host == RenewalAttrs.renewLink.host { return requestRenew() }
        guard let record = RenewalReport.apply(url, to: .load(), now: Date()) else { return }
        record.save()
        UserDefaults.standard.removeObject(forKey: pendingKey)
        UserDefaults.standard.removeObject(forKey: snoozeKey)
        whenActive {
            renewed()
            Task { @MainActor in
                // The reminder sheet closes first, or it takes the alert with it.
                try? await Task.sleep(for: .seconds(1))
                tell("OTF is renewed", state.sentence())
            }
        }
    }

    /// Opening another app only works while active, which may be a moment after the tap.
    static func requestRenew() {
        whenActive { start() }
    }

    private static func whenActive(_ work: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            for _ in 0..<40 {
                if UIApplication.shared.applicationState == .active { return work() }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    private static var sideStoreInstalled: Bool { UIApplication.shared.canOpenURL(Renewal.url) }

    private static func start() {
        switch RenewRoute.choose(shortcutSetUp: UserDefaults.standard.bool(forKey: Renewal.useShortcutKey),
                                 sideStoreInstalled: sideStoreInstalled) {
        case .shortcut: launch(Renewal.shortcutURL)
        case .sideStore: launch(Renewal.url)
        case .unavailable: tell("Renewing is not set up", RenewRoute.unavailableLine)
        }
    }

    private static func launch(_ link: URL) {
        UIApplication.shared.open(link, options: [:]) { opened in
            Task { @MainActor in
                if opened {
                    UserDefaults.standard.set(Date(), forKey: pendingKey)
                } else if link != Renewal.url, sideStoreInstalled {
                    launch(Renewal.url)
                } else {
                    tell("Renewing is not set up", RenewRoute.unavailableLine)
                }
            }
        }
    }

    /// SideStore and a plain `siboot refresh` shortcut report nothing back, so after one of
    /// them the person is asked. Not on a shortcut that has reported by itself before.
    static func askAboutStartedRenewal() async {
        guard let started = UserDefaults.standard.object(forKey: pendingKey) as? Date,
              Date().timeIntervalSince(started) > 5 else { return }
        // A report may be arriving with this very activation.
        try? await Task.sleep(for: .seconds(2))
        guard UserDefaults.standard.object(forKey: pendingKey) != nil else { return }
        UserDefaults.standard.removeObject(forKey: pendingKey)
        let record = SigningRecord.load()
        let reportedSince = [record.reportedAt, record.shortcutAt].contains { $0.map { $0 > started } ?? false }
        let reportsByItself = UserDefaults.standard.bool(forKey: Renewal.useShortcutKey) && record.reportedAt != nil
        guard !reportedSince, !reportsByItself else { return }
        let alert = UIAlertController(title: "Did the renewal finish?", message: "Say yes only if it said it refreshed OTF.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "No", style: .cancel))
        alert.addAction(UIAlertAction(title: "Yes, it finished", style: .default) { _ in confirm() })
        topController()?.present(alert, animated: true)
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
