import Foundation
import WebKit
import os
import UserNotifications
import WidgetKit
import ActivityKit

@MainActor
final class Bridge: NSObject, WKScriptMessageHandler, WKNavigationDelegate, UNUserNotificationCenterDelegate {
    static let shared = Bridge()

    static var startURL: URL {
        #if targetEnvironment(simulator)
        // Simulator builds load the local stub, never the live dashboard.
        return URL(string: ProcessInfo.processInfo.environment["OTF_WEB_URL"] ?? "http://127.0.0.1:8787/")!
        #else
        return URL(string: "https://otf-9q0.pages.dev/")!
        #endif
    }

    let policy = BridgePolicy(url: Bridge.startURL)
    private var web: WKWebView?
    private var loaded = false
    private var observer: NSObjectProtocol?
    private var timerWork: Task<Void, Never>?
    private var payments = WaitingPayments(file: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("pay/waiting.json"))

    override init() {
        super.init()
        observer = NotificationCenter.default.addObserver(forName: Commands.changed, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.commandsChanged() }
        }
    }

    func makeWebView() -> WKWebView {
        if let web { return web }
        let cfg = WKWebViewConfiguration()
        cfg.userContentController.add(self, name: "otfNative")
        addUserScripts(cfg.userContentController)
        // A real size from the start: a page first laid out at nothing can stay unpainted.
        let w = WKWebView(frame: UIScreen.main.bounds, configuration: cfg)
        w.navigationDelegate = self
        // Never the web view's own white or black while there is nothing to show.
        w.isOpaque = false
        w.backgroundColor = UIColor(named: "LaunchBackground")
        w.scrollView.backgroundColor = UIColor(named: "LaunchBackground")
        web = w
        load()
        return w
    }

    // MARK: the first paint

    private var triedCache = false
    /// The document arrived. It may still not have been drawn: that can take many seconds more.
    private var finished = false
    private var attempt = 0

    private func load(cacheOnly: Bool = false) {
        if PageLoad.shared.phase == .failed { PageLoad.shared.phase = .loading }
        var request = URLRequest(url: Bridge.startURL, timeoutInterval: 20)
        if cacheOnly { request.cachePolicy = .returnCacheDataDontLoad }
        finished = false
        web?.load(request)
        Bridge.log.notice("loading the page\(cacheOnly ? " from the kept copy" : "", privacy: .public)")
        attempt += 1
        let mine = attempt
        // Asking for the kept copy when there is none reports nothing at all, so it gets a few seconds only.
        // A page that is merely slow still replaces the plain screen when it arrives.
        Task {
            try? await Task.sleep(for: .seconds(cacheOnly ? 4 : 15))
            if mine == attempt, !finished, PageLoad.shared.phase == .loading {
                Bridge.log.notice("gave up waiting for the page")
                PageLoad.shared.phase = .failed
            }
        }
    }

    func retry() {
        triedCache = false
        load()
    }

    /// No network: the kept copy is tried once, then the plain screen with "Try again".
    private func failedToLoad(_ error: Error) {
        guard (error as NSError).code != NSURLErrorCancelled else { return }
        Bridge.log.notice("page did not load: \((error as NSError).code)")
        if !triedCache {
            triedCache = true
            load(cacheOnly: true)
        } else {
            loaded = false
            PageLoad.shared.phase = .failed
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failedToLoad(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failedToLoad(error)
    }

    private func reveal(_ why: String) {
        guard PageLoad.shared.phase != .shown else { return }
        Bridge.log.notice("page shown: \(why, privacy: .public)")
        PageLoad.shared.phase = .shown
    }

    /// For a page that never says it has drawn: shown only if there is something on it.
    private func revealIfDrawn(after seconds: Double) {
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard PageLoad.shared.phase == .loading else { return }
            evaluate("((document.getElementById('root') || document.body || {}).childElementCount || 0) > 0") { [weak self] value in
                if value as? Bool == true { self?.reveal("has content") }
            }
        }
    }

    private static let log = Logger(subsystem: "app.otf.proof", category: "page")

    /// Says so two frames after the page first has something of a real height.
    private var paintScript: String {
        """
        if (\(originTest)) (function () {
          var tries = 0;
          (function look() {
            var root = document.getElementById('root') || document.body;
            if (root && root.childElementCount && root.getBoundingClientRect().height > 0) {
              requestAnimationFrame(function () { requestAnimationFrame(function () {
                window.webkit.messageHandlers.otfNative.postMessage({ cmd: 'painted', h: window.innerHeight, n: document.getElementsByTagName('*').length });
              }); });
            } else if (tries++ < 200) setTimeout(look, 100);
          })();
        })();
        """
    }

    /// The day as Today shows it, for the widgets: the ring's own words, and the next things
    /// still open. Nothing is sent while Today is not on screen or is filtered to one area.
    private var dayScript: String {
        "if (\(originTest)) " + DayReader.script
    }

    private func addUserScripts(_ controller: WKUserContentController) {
        controller.addUserScript(WKUserScript(source: infoScript(), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        controller.addUserScript(WKUserScript(source: timerWatchScript, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        controller.addUserScript(WKUserScript(source: payWatchScript, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        controller.addUserScript(WKUserScript(source: paintScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        controller.addUserScript(WKUserScript(source: dayScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
    }

    /// JavaScript only ever runs in the dashboard's own page.
    private func evaluate(_ js: String, _ result: (@MainActor (Any?) -> Void)? = nil) {
        guard let web, loaded, policy.allows(web.url) else { return }
        web.evaluateJavaScript(js) { value, _ in
            MainActor.assumeIsolated { result?(value) }
        }
    }

    private func literal(_ value: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]),
              let s = String(data: data, encoding: .utf8) else { return "null" }
        return s
    }

    private var nativeInfo: [String: Any] {
        let line = RenewalCenter.state.settings(now: Date())
        let expiry: Any = line.expires.map { Int($0.timeIntervalSince1970 * 1000) as Any } ?? NSNull()
        return ["profileExpiresAt": expiry, "signing": line.sentence, "canRenew": true,
                "health": HealthAccess.isSigned(Bridge.entitlements),
                "appGroup": OtfGroup.id, "appGroupAvailable": OtfGroup.container != nil]
    }

    private static let entitlements = MachOEntitlements.ofInstalledApp()

    func sendProfile() {
        evaluate("window.otfNativeProfile && window.otfNativeProfile(\(literal(nativeInfo)))")
    }

    private var originTest: String {
        let port = policy.port == 0 ? "" : ":\(policy.port)"
        return "location.origin === \(literal("\(policy.scheme)://\(policy.host)\(port)"))"
    }

    private func infoScript() -> String {
        "if (\(originTest)) { window.otfNativeInfo = \(literal(nativeInfo)); window.otfNativeCaps = \(literal(ReminderCenter.capabilities)); }"
    }

    /// Every way the page's timer changes, including a copy synced from another device,
    /// ends in a write to storage, so that write is what the app listens for.
    private var timerWatchScript: String {
        """
        if (\(originTest)) ['setItem', 'removeItem'].forEach(function (name) {
          var original = Storage.prototype[name];
          Storage.prototype[name] = function (key) {
            original.apply(this, arguments);
            if (key === 'otfTimer' && this === window.localStorage) window.webkit.messageHandlers.otfNative.postMessage({ cmd: 'timerState' });
          };
        });
        """
    }

    /// The page takes a payment off its address once it is unlocked and has read it, which is
    /// what confirms it here. A closed sheet is when the next one may be handed over.
    private var payWatchScript: String {
        """
        if (\(originTest)) (function () {
          var send = function (m) { window.webkit.messageHandlers.otfNative.postMessage(m); };
          var replace = History.prototype.replaceState;
          History.prototype.replaceState = function () {
            var before = location.hash;
            var out = replace.apply(this, arguments);
            if (before.indexOf('#pay?') === 0 && location.hash.indexOf('#pay?') !== 0) send({ cmd: 'payTaken', q: before.slice(5) });
            return out;
          };
          // The document itself is watched: its root element may not be there yet.
          var open = false;
          new MutationObserver(function () {
            var now = !!document.documentElement && document.documentElement.classList.contains('has-overlay');
            if (open && !now) send({ cmd: 'overlayClosed' });
            open = now;
          }).observe(document, { subtree: true, attributes: true, attributeFilter: ['class'] });
        })();
        """
    }

    // MARK: the card follows the page

    private func reconcileTimer() {
        #if targetEnvironment(simulator)
        // This test starts a session natively, which no page knows about.
        if ProcessInfo.processInfo.environment["OTF_RUN_INTENTS"] == "1" { return }
        #endif
        evaluate(PageTimerState.script) { [weak self] answer in
            let page = PageTimerState(answer: answer)
            self?.inOrder { await Bridge.follow(page) }
        }
    }

    private nonisolated static func follow(_ page: PageTimerState) async {
        let timer = SharedStore.timer()
        // A rest that is still counting down has its card without any timer.
        let resting = SharedStore.restEndsAt().map { $0 > Date() } ?? false
        let hasCard = Activity<TimerAttrs>.activities.contains {
            ($0.activityState == .active || $0.activityState == .stale) && !(resting && $0.attributes.taskName == LiveTimer.restName)
        }
        let said = switch page {
        case .unreadable: "unreadable"
        case .stopped: "stopped"
        case .running: "running"
        }
        LiveTimer.log.notice("page timer \(said, privacy: .public), here running=\(timer.running) paused=\(timer.paused)")
        if case .running(let timer) = page {
            let area = AreaKey.of(timer.area)
            if area != WidgetState.str("timerArea") {
                WidgetState.set("timerArea", area)
                await LiveTimer.refresh()
            }
        }
        switch TimerReconcile.action(page: page, running: timer.running, startedAt: timer.startedAt, hasCard: hasCard) {
        case .keep: break
        case .end:
            await LiveTimer.stop()
            RestAlert.cancel()
        case .replace(let other):
            RestAlert.cancel()
            await LiveTimer.start(name: other.title, from: TimerState(running: true, startedAt: other.startedAt,
                                                                      pausedAt: other.pausedAt, pausedTotal: other.pausedTotal))
        }
    }

    // MARK: lifecycle

    func activated() {
        // A load that failed (no network) is tried again, or what waits for the page never gets there.
        if let web, !loaded, !web.isLoading { retry() }
        grabCode()
        openPending()
        Task {
            await RenewalCenter.refresh()
            sendProfile()
            tellAboutHealth()
        }
        unlockIfLocked()
        syncAll(urgent: true)
        updateReminderCapability()
        // The page syncs on focus, which returning from the background does not always fire.
        // Without this a session stopped elsewhere stayed until the page's two-minute timer.
        evaluate("window.dispatchEvent(new Event('focus'))")
        reconcileTimer()
        deliverRestAdjust()
    }

    /// Once, and only when nothing else is on screen.
    private func tellAboutHealth() {
        let key = "healthNoticeShown"
        guard !HealthAccess.isSigned(Bridge.entitlements), !UserDefaults.standard.bool(forKey: key),
              !IconSheet.shared.shown else { return }
        UserDefaults.standard.set(true, forKey: key)
        RenewalCenter.tell(HealthAccess.title, HealthAccess.advice)
    }

    /// Retries queued commands and syncs Health; both work without the page.
    private func syncAll(urgent: Bool = false) {
        Task {
            await Commands.flush(urgent: urgent)
            _ = await RingSync.sync()
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        finished = true
        // Only the page's own word that it has been drawn takes the launch screen away: content that is
        // there and not yet drawn is a black screen. This is the last resort should that word never come.
        revealIfDrawn(after: 60)
        payments.pageReloaded()
        grabCode()
        openPending()
        commandsChanged()
        unlockIfLocked()
        reconcileTimer()
        updateReminderCapability()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loaded = false
        PageLoad.shared.phase = .loading
        payments.pageReloaded()
        webView.reload()
    }

    /// A rest moved on the card is told to the page, which reads this key for its own +15.
    private func deliverRestAdjust() {
        let delta = WidgetState.num("restAdj")
        guard delta != 0 else { return }
        if let end = SharedStore.restEndsAt(), end > Date() { RestAlert.schedule(end: end) }
        guard loaded else { return }
        WidgetState.set("restAdj", nil)
        evaluate("""
        (function (d) {
          var s = JSON.parse(localStorage.getItem('otfSess') || 'null');
          if (!s || !s.restEnd) return false;
          var a = JSON.parse(localStorage.getItem('otfRestAdj') || 'null');
          localStorage.setItem('otfRestAdj', JSON.stringify({ t: Date.now(), d: (a ? a.d : 0) + d }));
          return true;
        })(\(Int(delta)))
        """) { value in
            if value == nil { WidgetState.set("restAdj", WidgetState.num("restAdj") + delta) }
        }
    }

    private func commandsChanged() {
        deliverRestAdjust()
        openPending()
        evaluate("window.otfNativeCmds && window.otfNativeCmds()")
    }

    /// From the otfproof://pay link or the Shortcuts action, also before the page exists.
    func openPay(_ query: String) {
        payments.add(query)
        openPending()
    }

    private func sendPay() {
        guard let web, policy.allows(web.url), let query = payments.handOver() else { return }
        web.evaluateJavaScript(PayLink.script(query)) { [weak self] value, _ in
            guard value as? Bool != true else { return }
            MainActor.assumeIsolated { self?.payments.notDelivered(query) }
        }
    }

    /// Not at once: the form of the one just taken has to open first, and the second tap of a
    /// double tap on Save must not reach the next one.
    private func sendPayShortly(_ seconds: Double) {
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            openPending()
        }
    }

    private func openPending() {
        guard loaded else { return }
        sendPay()
        guard WidgetState.str("pendingOpen") == "file" else { return }
        WidgetState.set("pendingOpen", nil)
        // Navigation, not a command: falls back to the deep link until the page offers a hook.
        evaluate("window.otfNativeOpen ? window.otfNativeOpen('file') : (window.location.href='./?action=file')")
    }

    private func grabCode() {
        SyncCode.migrate(from: OtfGroup.defaults)
        evaluate("(JSON.parse(localStorage.getItem('otfSync')||'null')||{}).code||''") { [self] value in
            guard let code = value as? String, !code.isEmpty else { return }
            // A changed code may be what an earlier 401 was waiting for.
            syncAll(urgent: SyncCode.store(code))
        }
    }

    func unlockIfLocked() {
        // The Face ID sheet would cancel the system's question about a new icon.
        if IconSheet.shared.shown { return }
        evaluate("typeof window.otfNativeUnlock === 'function'") { [weak self] value in
            if value as? Bool == true { self?.unlock() }
        }
    }

    private func unlock() {
        OtfFace.attemptUnlock { [weak self] passcode in
            guard let self else { return }
            self.evaluate("window.otfNativeUnlock && window.otfNativeUnlock(\(self.literal(passcode)))")
        }
    }

    // MARK: messages from the page

    func userContentController(_ uc: WKUserContentController, didReceive m: WKScriptMessage) {
        let origin = m.frameInfo.securityOrigin
        guard policy.allowsMessage(isMainFrame: m.frameInfo.isMainFrame, scheme: origin.protocol, host: origin.host, port: origin.port),
              let dict = m.body as? [String: Any] else { return }
        // These two come from the app's own scripts in the page, not from the page.
        if dict["cmd"] as? String == "painted" {
            Bridge.log.notice("painted: height \((dict["h"] as? Int) ?? -1), elements \((dict["n"] as? Int) ?? -1)")
            return reveal("painted")
        }
        if dict["cmd"] as? String == "day" {
            if let day = DaySummary(message: dict), day.save() {
                Bridge.log.notice("day from page: \(day.done) of \(day.total), \(day.next.count) next")
                WidgetCenter.shared.reloadAllTimelines()
            }
            return
        }
        guard let cmd = PageCommand(message: dict) else { return }
        loaded = true
        switch cmd {
        case .timerState:
            reconcileTimer()
        case .timerStart:
            let title = dict["title"] as? String ?? "Training (football or gym)"
            inOrder { await LiveTimer.start(name: title) }
        case .timerStop:
            inOrder {
                await LiveTimer.stop()
                RestAlert.cancel()
            }
        case .timerPause:
            let at = Date()
            inOrder { await LiveTimer.change { $0.pause(at: at) } }
        case .timerResume:
            let at = Date()
            inOrder { await LiveTimer.change { $0.resume(at: at) } }
        case .waterLog:
            WidgetState.set("waterMl", (dict["ml"] as? Double) ?? 0)
            WidgetCenter.shared.reloadAllTimelines()
        case .taskDone:
            WidgetState.set("topMit", (dict["next"] as? String) ?? "")
            // Empty until the page sends one; the title is used then.
            WidgetState.set("topMitId", (dict["nextId"] as? String) ?? "")
            WidgetCenter.shared.reloadAllTimelines()
        case .moneyLine:
            WidgetState.set("lastMoney", (dict["line"] as? String) ?? "")
            WidgetCenter.shared.reloadAllTimelines()
        case .restStart:
            WidgetState.set("restAdj", nil)
            let end = Date().addingTimeInterval((dict["secs"] as? Double) ?? 90)
            inOrder {
                await LiveTimer.setRest(end)
                RestAlert.schedule(end: end)
            }
        case .restAdjust:
            adjustRest((dict["d"] as? Double) ?? 15)
        case .restSkip:
            inOrder {
                await LiveTimer.setRest(nil)
                RestAlert.cancel()
            }
        case .moneyMoved:
            scheduleMoneyNotification(line: dict["line"] as? String ?? "Money moved")
        case .storePasscode:
            if let p = dict["pw"] as? String, !p.isEmpty {
                OtfFace.savePasscode(p)
                evaluate("(JSON.parse(localStorage.getItem('otfSync')||'null')||{}).code||''") { [weak self] value in
                    if let code = value as? String { SyncCode.store(code) }
                    OtfFace.markInstall()
                    // First login of a new install: ask for Health now, not at the next launch.
                    self?.syncAll(urgent: true)
                }
            }
        case .faceNow:
            unlock()
        case .profileInfo:
            sendProfile()
        case .renew:
            RenewalCenter.requestRenew()
        case .look:
            let style: UIUserInterfaceStyle
            switch LookChoice(message: dict) {
            case .light: style = .light
            case .dark: style = .dark
            case .auto: style = .unspecified
            }
            web?.window?.overrideUserInterfaceStyle = style
        case .icons:
            IconSheet.shared.open()
        case .payTaken:
            guard let q = dict["q"] as? String else { return }
            payments.taken(q)
            sendPayShortly(2)
        case .overlayClosed:
            sendPayShortly(1)
        case .reminders:
            guard let list = ReminderList(message: dict, calendar: Calendar(identifier: .gregorian)) else { return }
            ReminderCenter.replace(list)
        }
    }

    /// The permission can change in Settings at any time, so it is asked again at every opening
    /// and page load, and the page is told when it has.
    func updateReminderCapability() {
        Task {
            let before = ReminderCenter.allowed
            await ReminderCenter.checkAllowed()
            // So that the next page load starts with the right answer.
            if before != ReminderCenter.allowed, let controller = web?.configuration.userContentController {
                controller.removeAllUserScripts()
                addUserScripts(controller)
            }
            let caps = literal(ReminderCenter.capabilities)
            evaluate("if (JSON.stringify(window.otfNativeCaps) !== \(literal(caps))) { window.otfNativeCaps = \(caps); window.dispatchEvent(new Event('otfNativeCaps')); }")
            ReminderCenter.refill()
        }
    }

    /// Nothing happens if the page has no such function, on its lock screen for one; it sends
    /// its list again when it opens, and that is confirmed in turn.
    func remindersScheduled(_ ids: [String]) {
        evaluate("window.otfNativeScheduled && window.otfNativeScheduled(\(literal(["v": ReminderList.version, "ids": ids])))")
    }

    /// A task switch sends stop then start back to back; they must not overlap.
    #if targetEnvironment(simulator)
    /// For the screenshot tests: reads the page itself.
    func probe(_ js: String, _ result: @escaping @MainActor (Any?) -> Void) { evaluate(js, result) }
    #endif

    private func inOrder(_ work: @escaping @Sendable () async -> Void) {
        let previous = timerWork
        timerWork = Task {
            await previous?.value
            await work()
            #if targetEnvironment(simulator)
            await SimulatorHooks.reportCards()
            #endif
        }
    }

    private func adjustRest(_ delta: Double) {
        inOrder {
            let end = max(Date(), (SharedStore.restEndsAt() ?? Date()).addingTimeInterval(delta))
            await LiveTimer.setRest(end)
            RestAlert.schedule(end: end)
        }
    }

    // MARK: notifications

    private func scheduleMoneyNotification(line: String) {
        let c = UNMutableNotificationContent()
        c.title = "Money moved"
        c.body = line
        c.categoryIdentifier = "MONEY"
        c.sound = .default
        let req = UNNotificationRequest(identifier: "money-\(Int(Date().timeIntervalSince1970))", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false))
        UNUserNotificationCenter.current().add(req)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions {
        if n.request.content.categoryIdentifier == ReminderPlan.category {
            return [.banner, .list]
        }
        // A renewal reminder an earlier build left behind stays in the list.
        return [Renewal.category, Renewal.unknownCategory].contains(n.request.content.categoryIdentifier) ? [.list] : [.banner, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        // The system keeps the app running until this returns, so the send happens here.
        if [Renewal.category, Renewal.unknownCategory].contains(r.notification.request.content.categoryIdentifier) {
            if r.actionIdentifier == Renewal.renewAction { await RenewalCenter.requestRenew() }
            return
        }
        switch r.actionIdentifier {
        case "PLUS15": await LiveTimer.setRest((SharedStore.restEndsAt() ?? Date()).addingTimeInterval(15))
        case "MINUS15": await LiveTimer.setRest(max(Date(), (SharedStore.restEndsAt() ?? Date()).addingTimeInterval(-15)))
        case "FILE":
            WidgetState.set("pendingOpen", "file")
            await MainActor.run { self.openPending() }
        case "STOPTIMER":
            await LiveTimer.stop()
            await Commands.issue(.timerStop)
        case "PAUSETIMER":
            await LiveTimer.change { $0.pause(at: Date()) }
            await Commands.issue(.timerPause)
        case "LOGWATER": _ = try? await LogGlass().perform()
        case "DONETASK": await Commands.issue(.markDone)
        default: break
        }
    }
}

/// The one "rest is over" notification: moved or removed with the rest it belongs to.
enum RestAlert {
    static let id = "rest"

    static func schedule(end: Date) {
        let c = UNMutableNotificationContent()
        c.title = "Resting"
        c.body = "Tap the buttons right here, no app needed."
        c.categoryIdentifier = "REST"
        c.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, end.timeIntervalSinceNow), repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: trigger))
    }

    static func cancel() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id])
    }
}
