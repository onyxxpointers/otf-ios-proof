import XCTest

/// Runs against ci/stub.py on the host; nothing here reaches the live backend.
final class ProofTests: XCTestCase {
    private let stub = "http://127.0.0.1:8787"
    private var code: String { ProcessInfo.processInfo.environment["OTF_TEST_SYNC_CODE"] ?? "" }

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCTAssertFalse(code.isEmpty, "OTF_TEST_SYNC_CODE must be provided by the test run")
    }

    private func http(_ path: String, _ body: [String: Any]? = nil) -> Any? {
        var req = URLRequest(url: URL(string: stub + path)!)
        if let body {
            req.httpMethod = "POST"
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        var out: Any?
        let done = expectation(description: path)
        URLSession.shared.dataTask(with: req) { data, _, _ in
            out = data.flatMap { try? JSONSerialization.jsonObject(with: $0) }
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 10)
        return out
    }

    private func requests(_ path: String) -> [[String: Any]] {
        (http("/_log") as? [[String: Any]] ?? []).filter { $0["path"] as? String == path }
    }

    private func poll(_ seconds: Double, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        repeat {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 1)
        } while Date() < end
        return false
    }

    private func app(_ extra: [String: String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment = ["OTF_WEB_URL": stub + "/", "OTF_SYNC_URL": stub, "OTF_TEST_SYNC_CODE": code].merging(extra) { _, new in new }
        return app
    }

    private func attach(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func commandIds(_ request: [String: Any]?) -> [String] {
        ((request?["body"] as? [String: Any])?["cmds"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
    }

    func test1BridgeAndCommandQueueSurvivesNotFound() throws {
        _ = http("/_mode", ["cmd": 404])
        let first = app(["OTF_RUN_INTENTS": "1", "OTF_SKIP_HEALTH": "1"])
        first.launch()
        XCTAssertTrue(first.webViews.staticTexts["info: bridge-ok"].waitForExistence(timeout: 60), "bridge round trip failed")
        var queued: [String] = []
        XCTAssertTrue(poll(60) {
            queued = commandIds(requests("/cmd").last)
            return queued.count == 3
        }, "expected three commands to be attempted, got \(queued.count)")
        let types = ((requests("/cmd").last?["body"] as? [String: Any])?["cmds"] as? [[String: Any]] ?? []).compactMap { $0["type"] as? String }
        XCTAssertEqual(types, ["timerPause", "logWater", "markDone"])
        XCTAssertTrue(requests("/cmd").allSatisfy { $0["code"] as? String == code }, "every call carries the sync code")
        XCTAssertTrue(first.webViews.staticTexts["pulls: some"].waitForExistence(timeout: 20), "web view was not told to pull")
        attach("bridge")
        first.terminate()

        _ = http("/_mode", ["cmd": 200])
        let second = app(["OTF_SKIP_HEALTH": "1"])
        second.launch()
        var resent: [String] = []
        XCTAssertTrue(poll(60) {
            resent = commandIds(requests("/cmd").first)
            return !resent.isEmpty
        }, "queue was not retried on the next activation")
        XCTAssertEqual(resent, queued, "same commands with the same ids")
        second.terminate()

        _ = http("/_mode", ["cmd": 200])
        let third = app(["OTF_SKIP_HEALTH": "1"])
        third.launch()
        XCTAssertTrue(third.webViews.staticTexts["info: bridge-ok"].waitForExistence(timeout: 60))
        Thread.sleep(forTimeInterval: 5)
        XCTAssertTrue(requests("/cmd").isEmpty, "accepted commands must not be sent again")
    }

    private func signingApp(_ extra: [String: String]) -> XCUIApplication {
        app(["OTF_SKIP_HEALTH": "1", "OTF_TEST_EXPIRY_HOURS": "48"].merging(extra) { _, new in new })
    }

    func test3RenewalSheetOffersRenewOrSnooze() throws {
        _ = http("/_mode", ["cmd": 200])
        let first = signingApp(["OTF_TEST_RESET_REMINDERS": "1"])
        first.launch()
        XCTAssertTrue(first.staticTexts["Renew OTF"].waitForExistence(timeout: 60), "sheet did not appear with 48 hours left")
        XCTAssertTrue(first.buttons["Renew now"].exists)
        XCTAssertTrue(first.buttons["Snooze 3 hours"].exists)
        let status = first.staticTexts.matching(NSPredicate(format: "label CONTAINS 'silent reminders set'")).firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 30), "backup reminders were not scheduled")
        attach("renewal-sheet")
        first.swipeDown(velocity: .fast)
        XCTAssertTrue(first.staticTexts["Renew OTF"].exists, "the sheet cannot be swiped away")
        first.buttons["Renew now"].tap()
        XCTAssertTrue(first.alerts["Renewing is not set up"].waitForExistence(timeout: 20))
        attach("sidestore-missing")
        first.alerts.buttons["OK"].tap()
        first.buttons["Snooze 3 hours"].tap()
        XCTAssertTrue(first.staticTexts["Renew OTF"].waitForNonExistence(timeout: 10))
        first.terminate()

        let second = signingApp([:])
        second.launch()
        XCTAssertTrue(second.webViews.firstMatch.waitForExistence(timeout: 60))
        Thread.sleep(forTimeInterval: 5)
        XCTAssertFalse(second.staticTexts["Renew OTF"].exists, "snooze must hold across launches")
    }

    /// Answers the real Health permission sheet, then checks what reaches the backend.
    /// The renewal screen opens any time from the page, and an alternate icon can be set.
    func test4RenewalScreenFromThePage() throws {
        let app = app(["OTF_SKIP_HEALTH": "1"])
        app.launch()
        let open = app.webViews.buttons["Open renewal"]
        XCTAssertTrue(open.waitForExistence(timeout: 60))
        open.tap()
        XCTAssertTrue(app.staticTexts["Renew OTF"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Renew now"].exists)
        XCTAssertFalse(app.buttons["Snooze 3 hours"].exists, "nothing is due")
        XCTAssertTrue(app.buttons["App icon"].exists)
        attach("renewal-screen")
        app.buttons["Close"].tap()
        XCTAssertTrue(app.staticTexts["Renew OTF"].waitForNonExistence(timeout: 10))
    }

    /// Whether the app's main thread is still running: it sends a beat twice a second. Asked
    /// this way because XCTest's own lookups take minutes to give up on a blocked app.
    private func alive(_ app: XCUIApplication) -> Bool {
        let before = requests("/beat").count
        if poll(8, { requests("/beat").count >= before + 3 }) { return true }
        app.terminate()
        return false
    }

    private func builds() -> Int {
        (requests("/beat").last?["body"] as? [String: Any])?["builds"] as? Int ?? 0
    }

    func test6IconSwitchSurvivesARedrawUnderTheAlert() throws {
        continueAfterFailure = false
        _ = http("/_mode", ["cmd": 200])
        let app = app(["OTF_SKIP_HEALTH": "1", "OTF_HEARTBEAT": "1"])
        app.launch()
        let open = app.webViews.buttons["Open renewal"]
        XCTAssertTrue(open.waitForExistence(timeout: 60))
        open.tap()
        // The count of reminders arrives a moment later and moves the buttons; a tap during
        // that lands beside them.
        let status = app.staticTexts.matching(NSPredicate(format: "identifier == 'renewal-status' AND label CONTAINS 'reminders'"))
        XCTAssertTrue(status.firstMatch.waitForExistence(timeout: 20))
        app.buttons["App icon"].tap()
        let grid = app.buttons["Goal"].waitForExistence(timeout: 20)
        // What was on screen instead goes into the log, which is all that can be read afterwards.
        if !grid { print("ICONGRID missing\n\(app.debugDescription)") }
        XCTAssertTrue(grid, "the icon grid did not open")
        attach("icon-grid")
        app.buttons["Goal"].tap()
        XCTAssertTrue(alive(app), "the main thread froze after the tap")
        let before = builds()
        Thread.sleep(forTimeInterval: 4)
        XCTAssertTrue(alive(app), "the main thread froze while the alert was up")
        XCTAssertGreaterThan(builds(), before, "the picker was not rebuilt, so this proves nothing")
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ok = springboard.buttons["OK"]
        if ok.waitForExistence(timeout: 20) { ok.tap() } else if app.buttons["OK"].exists { app.buttons["OK"].tap() }
        XCTAssertTrue(app.staticTexts["Current: Goal"].waitForExistence(timeout: 20), "the icon did not change")
        attach("icon-picker")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Renew now"].waitForExistence(timeout: 20), "the app no longer answers")
    }

    private func pending() -> [[String: Any]] {
        (requests("/pending").last?["body"] as? [String: Any])?["pending"] as? [[String: Any]] ?? []
    }

    private func confirmed() -> [String] {
        (requests("/scheduled").last?["body"] as? [String: Any])?["ids"] as? [String] ?? []
    }

    func test7RemindersFollowThePagesList() throws {
        _ = http("/_mode", ["cmd": 200])
        let app = app(["OTF_SKIP_HEALTH": "1"])
        app.launch()
        let two = app.webViews.buttons["Two reminders"]
        XCTAssertTrue(two.waitForExistence(timeout: 60))
        two.tap()
        XCTAssertTrue(poll(20) { pending().count == 2 }, "not scheduled: \(pending())")
        XCTAssertTrue(poll(20) { confirmed() == ["otf.rem.a", "otf.rem.b"] }, "not confirmed to the page: \(confirmed())")
        for row in pending() {
            XCTAssertEqual(row["body"] as? String, "Starts at 18:00.")
            XCTAssertEqual(row["silent"] as? Bool, true)
            XCTAssertEqual(row["quiet"] as? Bool, true)
        }
        app.webViews.buttons["One reminder"].tap()
        XCTAssertTrue(poll(20) { pending().count == 1 }, "the deleted one stayed: \(pending())")
        XCTAssertEqual(pending().first?["id"] as? String, "otf.rem.b")
        XCTAssertTrue(poll(20) { confirmed() == ["otf.rem.b"] }, "the page was not told of the removal: \(confirmed())")
    }

    private func exports() -> [[String: Any]] {
        requests("/export").compactMap { $0["body"] as? [String: Any] }
    }

    func test8ThePageCanHandOverAFile() throws {
        continueAfterFailure = false
        _ = http("/_mode", ["cmd": 200])
        let app = app(["OTF_SKIP_HEALTH": "1"])
        app.launch()
        let copy = app.webViews.buttons["Copy text"]
        XCTAssertTrue(copy.waitForExistence(timeout: 60))
        copy.tap()
        XCTAssertTrue(poll(20) { exports().contains { $0["how"] != nil } }, "the clipboard never answered")
        XCTAssertEqual(exports().compactMap { $0["how"] as? String }, ["copied"])
        app.webViews.buttons["Share a file"].tap()
        XCTAssertTrue(poll(20) { exports().contains { $0["can"] != nil } })
        XCTAssertEqual(exports().compactMap { $0["can"] as? Bool }, [true], "the web view will not share a file: \(exports())")
        let sheet = app.otherElements["ActivityListView"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 30), "no share sheet: \(exports())")
        Thread.sleep(forTimeInterval: 3)
        attach("share-sheet")
        let save = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Save to Files")).firstMatch
        print("EXPORT save-to-files offered: \(save.exists)")
        // Closing it must come back to the page as a refusal by the person, not as a failure.
        let close = app.buttons["header.closeButton"].exists ? app.buttons["header.closeButton"] : app.buttons["Close"]
        if close.exists { close.tap() } else { sheet.swipeDown(velocity: .fast) }
        XCTAssertTrue(poll(20) { exports().contains { $0["how"] as? String == "AbortError" } }, "closing was not reported: \(exports())")
        XCTAssertTrue(app.webViews.buttons["Share a file"].isHittable, "the page did not come back")
    }

    private func queries(_ path: String) -> [String] {
        requests(path).compactMap { ($0["body"] as? [String: Any])?["q"] as? String }
    }

    func test9ACardPaymentSurvivesUntilThePageTakesIt() throws {
        continueAfterFailure = false
        let one = "amount=12%2C50%20z%C5%82&shop=%22A%3C%2Fscript%3E%0Ab&t=2026-12-25T18%3A05%3A00"
        let two = "amount=3&shop=Second&t=2026-12-25T19%3A00%3A00"
        func link(_ q: String) throws -> URL { try XCTUnwrap(URL(string: "otfproof://pay?" + q)) }

        // A cold start with the link while the page is locked, and the app is closed again.
        _ = http("/_mode", ["cmd": 200, "locked": true])
        let first = app(["OTF_SKIP_HEALTH": "1", "OTF_TEST_CLEAR_PAY": "1"])
        first.open(try link(one))
        XCTAssertTrue(poll(60) { !queries("/open").isEmpty }, "the page never got the payment")
        first.terminate()

        // A second payment arrives. The first is still there and goes first, by itself.
        _ = http("/_mode", ["cmd": 200, "locked": true])
        let second = app(["OTF_SKIP_HEALTH": "1"])
        second.open(try link(two))
        XCTAssertTrue(second.webViews.buttons["Unlock"].waitForExistence(timeout: 60))
        XCTAssertTrue(poll(30) { !queries("/open").isEmpty }, "lost when the app was closed")
        Thread.sleep(forTimeInterval: 4)
        XCTAssertEqual(queries("/open"), [one])
        XCTAssertEqual(queries("/taken"), [], "taken while locked")
        second.webViews.buttons["Unlock"].tap()
        XCTAssertTrue(poll(20) { queries("/taken").count == 1 })
        Thread.sleep(forTimeInterval: 5)
        XCTAssertEqual(queries("/open"), [one], "the second must wait for the open form")
        second.webViews.buttons["Close form"].tap()
        XCTAssertTrue(poll(20) { queries("/taken").count == 2 }, "the second never opened: \(queries("/open"))")
        XCTAssertEqual(queries("/open"), [one, two])
        second.webViews.buttons["Close form"].tap()
        second.terminate()

        // Taken ones are gone.
        _ = http("/_mode", ["cmd": 200])
        let third = app(["OTF_SKIP_HEALTH": "1"])
        third.launch()
        XCTAssertTrue(third.webViews.buttons["Open renewal"].waitForExistence(timeout: 60))
        Thread.sleep(forTimeInterval: 6)
        XCTAssertEqual(queries("/open"), [], "handed over again")
        third.terminate()

        // The Shortcuts action, with the fields as the phone would give them.
        _ = http("/_mode", ["cmd": 200])
        let fourth = app(["OTF_SKIP_HEALTH": "1", "OTF_RUN_PAY_INTENT": "1", "OTF_TEST_CLEAR_PAY": "1"])
        fourth.launch()
        XCTAssertTrue(poll(60) { !queries("/taken").isEmpty }, "nothing from the action")
        let sent = queries("/open").first ?? ""
        XCTAssertTrue(sent.hasPrefix("amount=12%2C50%20z%C5%82&shop=Stub%20shop%20%26%20co&card=Stub%20card&t="), sent)
    }

    private func cards() -> [String]? {
        (requests("/cards").last?["body"] as? [String: Any])?["cards"] as? [String]
    }

    func test5TimerCardNeverOutlivesItsTimer() throws {
        _ = http("/_mode", ["cmd": 200])
        let app = app(["OTF_SKIP_HEALTH": "1"])
        app.launch()
        let start = app.webViews.buttons["Start timer"]
        XCTAssertTrue(start.waitForExistence(timeout: 60))
        start.tap()
        XCTAssertTrue(poll(20) { cards() == ["Stub session"] }, "no card: \(String(describing: cards()))")

        // Another device switches the session while the app is in the background.
        XCUIDevice.shared.press(.home)
        _ = http("/_mode", ["cmd": 200, "timer": "other"])
        app.activate()
        XCTAssertTrue(poll(30) { cards() == ["Second session"] }, "old card stayed: \(String(describing: cards()))")

        // Then it discards it.
        XCUIDevice.shared.press(.home)
        _ = http("/_mode", ["cmd": 200, "timer": "none"])
        app.activate()
        XCTAssertTrue(poll(30) { cards() == [] }, "the card outlived its timer: \(String(describing: cards()))")
    }

    func test2RingChain() throws {
        _ = http("/_mode", ["cmd": 200])
        let app = app(["OTF_RING_TEST": "1"])
        app.launch()

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func element(_ identifier: String, _ label: String) -> XCUIElement? {
            for host in [app, springboard] {
                let byID = host.descendants(matching: .any)[identifier].firstMatch
                if byID.exists { return byID }
                for query in [host.buttons[label], host.switches[label], host.staticTexts[label]] where query.firstMatch.exists {
                    return query.firstMatch
                }
            }
            return nil
        }
        let appeared = poll(90) { element("UIA.Health.AuthSheet.AllCategoryButton", "Turn On All") != nil }
        if !appeared { print("APP-TREE\n\(app.debugDescription)\nSPRINGBOARD-TREE\n\(springboard.debugDescription)") }
        XCTAssertTrue(appeared, "Health sheet did not appear")
        attach("health-sheet")
        element("UIA.Health.AuthSheet.AllCategoryButton", "Turn On All")?.tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(poll(20) { element("UIA.Health.Allow.Button", "Allow") != nil }, "Allow button missing")
        element("UIA.Health.Allow.Button", "Allow")?.tap()

        XCTAssertTrue(poll(90) { !requests("/ingest-history").isEmpty }, "nothing was uploaded")
        let ingest = try XCTUnwrap(requests("/ingest").last, "today was not reported")
        let body = try XCTUnwrap(ingest["body"] as? [String: Any])
        XCTAssertEqual(body["steps"] as? Int, 4321)
        XCTAssertEqual(body["hr"] as? Int, 51)
        let sleep = try XCTUnwrap(body["sleep"] as? Int)
        // The samples are clipped to today, so just after midnight there is less than an hour.
        let sinceMidnight = Date().timeIntervalSince(Calendar.current.startOfDay(for: Date())) / 60
        XCTAssertEqual(Double(sleep), min(59, sinceMidnight - 1), accuracy: sinceMidnight < 65 ? 4 : 1,
                       "overlapping sleep must be counted once")
        XCTAssertEqual(ingest["code"] as? String, code)
        XCTAssertEqual(requests("/ingest-history").last?["code"] as? String, code)
    }
}
