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
    func test4RenewalScreenFromThePageAndIconSwitch() throws {
        let app = app(["OTF_SKIP_HEALTH": "1"])
        app.launch()
        let open = app.webViews.buttons["Open renewal"]
        XCTAssertTrue(open.waitForExistence(timeout: 60))
        open.tap()
        XCTAssertTrue(app.staticTexts["Renew OTF"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["Snooze 3 hours"].exists, "nothing is due")
        app.buttons["Close"].tap()
        XCTAssertTrue(app.staticTexts["Renew OTF"].waitForNonExistence(timeout: 10))
        open.tap()
        app.buttons["App icon"].tap()
        XCTAssertTrue(app.buttons["Goal"].waitForExistence(timeout: 20))
        attach("icon-grid")
        app.buttons["Goal"].tap()
        // iOS answers with its own alert, which XCTest cannot query reliably (the lookup
        // timed out). Ending the app dismisses it, and a fresh start proves the choice stuck.
        Thread.sleep(forTimeInterval: 5)
        app.terminate()
        app.launch()
        XCTAssertTrue(open.waitForExistence(timeout: 60))
        open.tap()
        app.buttons["App icon"].tap()
        XCTAssertTrue(app.staticTexts["Current: Goal"].waitForExistence(timeout: 20), "the icon did not change")
        attach("icon-picker")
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
