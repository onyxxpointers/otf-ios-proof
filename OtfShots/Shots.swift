import XCTest

/// Screenshots of the real page build inside the app, with invented data from
/// ci/proof/server.py. Each test stands alone, so one that cannot do its part does not take
/// the others with it.
final class Shots: XCTestCase {
    private let server = "http://127.0.0.1:8787"
    private let passcode = "Proof-pass-2027!"
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: helpers

    @discardableResult
    private func post(_ path: String, _ body: [String: Any]) -> [String: Any] {
        var request = URLRequest(url: URL(string: server + path)!)
        request.httpMethod = "POST"
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        var out: [String: Any] = [:]
        let done = expectation(description: path)
        URLSession.shared.dataTask(with: request) { data, _, _ in
            out = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 60)
        return out
    }

    private func pause(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

    private func shot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        post("/_shot", ["name": name, "png": screenshot.pngRepresentation.base64EncodedString()])
        print("SHOT-TAKEN \(name)")
    }

    /// Taken by the simulator itself, which also draws what is in the Dynamic Island.
    private func simShot(_ name: String) {
        post("/_simshot", ["name": name])
        print("SHOT-TAKEN \(name)")
    }

    /// What is on screen, for working out why something was not found.
    private func dump(_ what: String, _ host: XCUIApplication) {
        let lines = host.debugDescription.split(separator: "\n").filter {
            $0.contains("Button") || $0.contains("Icon") || $0.contains("Field") || $0.contains("label:")
        }
        print("DUMP \(what)\n" + lines.prefix(120).map { String($0.prefix(220)) }.joined(separator: "\n"))
    }

    private func find(_ element: XCUIElement, _ what: String, _ seconds: Double = 30, in host: XCUIApplication? = nil) -> XCUIElement {
        if !element.waitForExistence(timeout: seconds) {
            shot("failed-" + what)
            dump(what, host ?? app)
            XCTFail("not found: \(what)")
        }
        return element
    }

    private func web(_ label: String) -> XCUIElement { app.webViews.buttons[label].firstMatch }

    private func tapWeb(_ label: String) { find(web(label), label.replacingOccurrences(of: " ", with: "-")).tap() }

    private func launch(_ extra: [String: String] = [:]) {
        app = XCUIApplication()
        app.launchEnvironment = ["OTF_WEB_URL": server + "/", "OTF_SYNC_URL": server, "OTF_SKIP_HEALTH": "1",
                                 "OTF_TEST_FULL_NOTIFICATIONS": "1", "OTF_TEST_PAGE_PROBE": "1"].merging(extra) { _, new in new }
        app.launch()
        allow()
    }

    /// The system's own questions: notifications, Face ID.
    private func allow() {
        for _ in 0..<3 {
            let button = springboard.alerts.buttons.matching(NSPredicate(format: "label IN {'Allow', 'OK'}")).firstMatch
            guard button.waitForExistence(timeout: 3) else { return }
            button.tap()
        }
    }

    private var signedIn: XCUIElement { web("Settings") }

    /// Signs in with the passcode the first time, and with Face ID after that.
    private func unlock() {
        let locked = app.webViews.buttons["Unlock with Face ID"]
        let field = app.webViews.secureTextFields.firstMatch
        let minimise = web("Minimise, the workout keeps running")
        for _ in 0..<60 where !signedIn.exists && !field.exists && !locked.exists && !minimise.exists { pause(1) }
        if minimise.exists && !locked.exists { minimise.tap() }
        if signedIn.exists { return }
        if locked.exists {
            // Whatever screen the page was left on comes back, so only the lock going counts.
            for _ in 0..<3 {
                pause(2)
                allow()
                post("/_face", [:])
                if locked.waitForNonExistence(timeout: 10) {
                    pause(1)
                    if minimise.exists { minimise.tap() }
                    return
                }
                if locked.exists { locked.tap() }
            }
            XCTFail("Face ID did not unlock")
        } else {
            find(field, "passcode-field").tap()
            field.typeText(passcode)
            tapWeb("Open OTF")
            let later = springboard.buttons["Not Now"]
            if later.waitForExistence(timeout: 4) { later.tap() }
            if app.buttons["Not Now"].exists { app.buttons["Not Now"].tap() }
        }
        _ = find(signedIn, "signed-in", 40)
    }

    /// What the page itself holds, read by the app once a second while it is in front.
    private func page() -> [String: Any] { post("/_pageget", [:]) }

    private func waitForPage(_ what: String, _ seconds: Int = 40, _ ok: ([String: Any]) -> Bool) -> Bool {
        var last: [String: Any] = [:]
        for _ in 0..<seconds {
            last = page()
            if ok(last) {
                print("PAGE \(what): \(last)")
                return true
            }
            pause(1)
        }
        print("PAGE NOT \(what): \(last)")
        return false
    }

    /// iOS asks once, under the first card, and takes no tap on it before the answer.
    private func allowCard() {
        for label in ["Always Allow", "Allow"] where tapIfThere(springboard, label, 3) {
            print("CARD answered \(label)")
            pause(1)
            return
        }
    }

    private func openIsland() {
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.035)).press(forDuration: 1.5)
        pause(2)
    }

    private func islandTap(_ label: String, _ x: CGFloat) {
        if tapIfThere(springboard, label, 3) { return }
        print("ISLAND by place: \(label)")
        springboard.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.092)).tap()
    }

    private func home() {
        XCUIDevice.shared.press(.home)
        pause(1.5)
    }

    /// The app's icon, on whichever Home Screen page it is.
    private func homeIcon() -> XCUIElement {
        home()
        home()
        let icon = springboard.icons["OTF"].firstMatch
        for _ in 0..<4 {
            if icon.exists && icon.isHittable { return icon }
            springboard.swipeLeft()
            pause(1)
        }
        return find(icon, "home-icon", 5, in: springboard)
    }

    private func lock() {
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        pause(2)
        XCUIDevice.shared.press(.home)
        pause(2)
    }

    private func unlockDevice() {
        XCUIDevice.shared.press(.home)
        pause(1)
        XCUIDevice.shared.press(.home)
        pause(1)
    }

    private func tapIfThere(_ host: XCUIApplication, _ label: String, _ seconds: Double = 3) -> Bool {
        let button = host.buttons[label].firstMatch
        guard button.waitForExistence(timeout: seconds) else { return false }
        button.tap()
        return true
    }

    // MARK: tests

    func test01SignInAndFaceID() {
        post("/_face", ["enrol": true])
        launch()
        _ = find(app.webViews.secureTextFields.firstMatch, "passcode-screen", 90)
        for _ in 0..<30 where !web("Open OTF").isHittable { pause(1) }
        pause(6)
        simShot("01-first-open-passcode")
        unlock()
        pause(4)
        shot("02-dashboard")
        app.terminate()
        launch()
        _ = find(app.webViews.buttons["Unlock with Face ID"], "locked-screen", 60)
        shot("03-locked-face-id")
        unlock()
        pause(2)
        shot("04-unlocked-by-face-id")
    }

    func test02HomeScreenAndIcons() {
        launch()
        _ = homeIcon()
        shot("05-home-default-icon")
        var number = 6
        for design in ["Blue", "Goal", "Floodlights"] {
            homeIcon().press(forDuration: 1.3)
            let entry = springboard.buttons["Change app icon"].firstMatch
            _ = find(entry, "quick-action", 10, in: springboard)
            if design == "Blue" { shot("06-long-press-menu") }
            entry.tap()
            // The app asks for Face ID when it comes back; answer before touching the grid.
            pause(2)
            post("/_face", [:])
            pause(2)
            let choice = find(app.buttons[design].firstMatch, "icon-grid")
            if design == "Blue" { shot("07-icon-picker") }
            choice.tap()
            let ok = springboard.buttons["OK"].firstMatch
            if ok.waitForExistence(timeout: 15) { ok.tap() } else { _ = tapIfThere(app, "OK") }
            _ = find(app.staticTexts["Current: \(design)"], "icon-current")
            app.buttons["Done"].tap()
            _ = homeIcon()
            number += 2
            shot(String(format: "%02d-home-icon-%@", number, design))
        }
        homeIcon().press(forDuration: 1.3)
        springboard.buttons["Change app icon"].firstMatch.tap()
        pause(2)
        post("/_face", [:])
        pause(2)
        find(app.buttons["Centre circle"].firstMatch, "icon-grid").tap()
        _ = tapIfThere(springboard, "OK", 15)
    }

    func test03HealthStepsReachThePage() {
        app = XCUIApplication()
        app.launchEnvironment = ["OTF_WEB_URL": server + "/", "OTF_SYNC_URL": server, "OTF_RING_TEST": "1",
                                 "OTF_SEED_STEPS": "8746"]
        app.launch()
        let all = app.descendants(matching: .any)["UIA.Health.AuthSheet.AllCategoryButton"].firstMatch
        let turnOn = app.staticTexts["Turn On All"].firstMatch
        for _ in 0..<60 where !all.exists && !turnOn.exists { pause(1) }
        post("/_face", [:])
        pause(3)
        shot("20-health-permission")
        if all.exists { all.tap() } else { find(turnOn, "health-sheet").tap() }
        pause(1)
        shot("21-health-permission-all-on")
        let allowButton = app.descendants(matching: .any)["UIA.Health.Allow.Button"].firstMatch
        if allowButton.waitForExistence(timeout: 20) { allowButton.tap() } else { _ = tapIfThere(app, "Allow") }
        pause(8)
        unlock()
        let steps = app.webViews.buttons.matching(NSPredicate(format: "label CONTAINS '8,746' OR label CONTAINS '8746'")).firstMatch
        for _ in 0..<4 where !steps.waitForExistence(timeout: 10) {
            home()
            app.activate()
            unlock()
        }
        shot("22-steps-in-the-page")
        XCTAssertTrue(steps.exists, "the steps did not show")
    }

    func test04CardPaymentFromTheAction() {
        launch(["OTF_RUN_PAY_INTENT": "1", "OTF_TEST_CLEAR_PAY": "1", "OTF_PAY_AMOUNT": "23,90",
                "OTF_PAY_SHOP": "Corner Market", "OTF_PAY_CARD": "Bank card"])
        unlock()
        _ = find(web("Save expense"), "payment-form", 40)
        pause(2)
        shot("30-payment-from-action")
        tapWeb("Save expense")
        pause(3)
        shot("31-payment-saved")
    }

    func test05Export() {
        launch()
        unlock()
        tapWeb("Settings")
        pause(1)
        let row = app.webViews.staticTexts["Backup and sync"].firstMatch
        if row.exists { row.tap() } else { app.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Backup and sync'")).firstMatch.tap() }
        _ = find(web("Export data"), "export-button")
        shot("32-backup-screen")
        tapWeb("Export data")
        _ = find(app.otherElements["ActivityListView"], "share-sheet")
        pause(3)
        shot("33-export-share-sheet")
    }

    func test06SettingsIPhoneScreen() {
        launch(["OTF_TEST_EXPIRY_HOURS": "140"])
        unlock()
        tapWeb("Settings")
        pause(1)
        let row = app.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH 'iPhone app'")).firstMatch
        find(row, "iphone-row").tap()
        pause(2)
        shot("34-settings-renewal-fine")
    }

    func test07TimerLiveActivity() {
        launch()
        unlock()
        tapWeb("Log something")
        tapWeb("Start timer on Deep work")
        pause(4)
        home()
        pause(2)
        simShot("40-island-timer")
        openIsland()
        simShot("41-island-timer-open")
        islandTap("Pause", 0.425)
        pause(3)
        simShot("41b-island-after-pause")
        home()
        app.activate()
        unlock()
        let islandPaused = waitForPage("paused from the island") { $0["paused"] as? Bool == true }
        shot("41c-page-paused-from-island")
        home()
        lock()
        allowCard()
        pause(2)
        shot("42-lock-screen-timer-paused")
        post("/_face", [:])
        pause(2)
        if !tapIfThere(springboard, "Resume", 8) {
            dump("lock-timer", springboard)
            XCTFail("no Resume button on the Lock Screen")
        }
        let resumed = springboard.buttons["Pause"].firstMatch.waitForExistence(timeout: 20)
        pause(3)
        shot("43-lock-screen-timer-resumed")
        if !tapIfThere(springboard, "Stop", 5) { _ = tapIfThere(springboard, "Stop and log", 3) }
        pause(3)
        shot("44-lock-screen-timer-stopped")
        unlockDevice()
        app.activate()
        unlock()
        let stopped = waitForPage("stopped from the Lock Screen") { $0["timer"] as? Bool == false }
        shot("44b-page-after-stop")
        XCTAssertTrue(islandPaused, "the page did not show the pause made in the island")
        XCTAssertTrue(resumed, "the card did not show the resume")
        XCTAssertTrue(stopped, "the page's timer still runs after Stop on the Lock Screen")
    }

    func test08RestLiveActivity() {
        launch()
        unlock()
        tapWeb("Log something")
        tapWeb("Workout")
        tapWeb("Start Full body A")
        find(app.webViews.switches["Tick set 1 of Squat (Barbell)"].firstMatch, "tick-set").tap()
        XCTAssertTrue(waitForPage("resting", 20) { ($0["restEnd"] as? Double ?? 0) > 0 }, "no rest started")
        // A longer rest, with the page's own button: on a slow machine 90 s can run out before the end.
        let longer = app.webViews.buttons.matching(NSPredicate(format: "label == '+15' OR label CONTAINS[c] 'add 15'")).firstMatch
        for _ in 0..<8 {
            if longer.exists { longer.tap() } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.918)).tap() }
        }
        pause(3)
        let first = page()["restEnd"] as? Double ?? 0
        pause(2)
        shot("45a-page-rest-before")
        home()
        pause(1)
        simShot("45-island-rest")
        openIsland()
        simShot("46-island-rest-open")
        islandTap("Add 15 seconds", 0.575)
        pause(5)
        simShot("46b-island-rest-plus-15")
        home()
        lock()
        allowCard()
        post("/_face", [:])
        pause(2)
        shot("47-lock-screen-rest")
        let plus = springboard.buttons["Add 15 seconds"].firstMatch
        if plus.waitForExistence(timeout: 8) {
            plus.tap()
            pause(4)
            shot("48-lock-screen-rest-plus-15")
        } else {
            dump("lock-rest", springboard)
            XCTFail("no Add 15 seconds button on the Lock Screen")
        }
        unlockDevice()
        app.activate()
        unlock()
        // Both taps: the rest in the page ends 30 seconds later than it did.
        let moved = waitForPage("rest 30 s later") { abs(($0["restEnd"] as? Double ?? 0) - first - 30000) < 1500 }
        shot("49-page-rest-after-plus-30")
        print("PAGE rest end moved by \((page()["restEnd"] as? Double ?? 0) - first) ms after +15 on the island and +15 on the Lock Screen")
        XCTAssertTrue(moved, "the rest in the page did not move by 30 seconds")
    }

    func test09SilentReminder() {
        launch()
        unlock()
        let at = post("/_event", ["minutes": 2, "title": "Football training"])["time"] as? String ?? ""
        print("REMINDER at \(at)")
        home()
        app.activate()
        unlock()
        pause(20)
        lock()
        let note = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Starts at'")).firstMatch
        let arrived = note.waitForExistence(timeout: 180)
        pause(1)
        shot("50-silent-reminder")
        unlockDevice()
        XCTAssertTrue(arrived, "no reminder arrived")
    }

    /// Shown by the widgets until the page sends its own day.
    private let seededDay = #"{"done":1,"total":5,"areas":[{"k":"fin","d":0,"t":1},{"k":"soc","d":0,"t":1},{"k":"phy","d":0,"t":2},{"k":"men","d":1,"t":1}],"next":[{"title":"Send the invoice to Nordwind","k":"fin","h":""},{"title":"Book physio","k":"phy","h":""},{"title":"Stretch","k":"phy","h":""}]}"#

    private func editHome() {
        home()
        home()
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 2)
        pause(1)
        find(springboard.buttons["Edit"].firstMatch, "edit-home", 10, in: springboard).tap()
    }

    private func addWidget(_ page: Int) {
        editHome()
        find(springboard.buttons["Add Widget"].firstMatch, "add-widget", 10, in: springboard).tap()
        let search = find(springboard.searchFields.firstMatch, "widget-search", 20, in: springboard)
        search.tap()
        search.typeText("OTF")
        pause(2)
        let result = springboard.cells.matching(NSPredicate(format: "label CONTAINS 'OTF'")).firstMatch
        if result.waitForExistence(timeout: 10) {
            result.tap()
        } else {
            find(springboard.staticTexts["OTF"].firstMatch, "widget-result", 5, in: springboard).tap()
        }
        pause(2)
        for _ in 0..<page {
            springboard.swipeLeft()
            pause(1)
        }
        shot("61-widget-gallery-\(page + 1)")
        find(springboard.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).firstMatch,
             "add-this-widget", 10, in: springboard).tap()
        pause(2)
        _ = tapIfThere(springboard, "Done", 8)
        pause(3)
    }

    func test10HomeScreenWidgets() {
        launch(["OTF_SEED_DAY": seededDay])
        unlock()
        pause(5)
        let water = page()["water"] as? Int ?? -1
        addWidget(0)
        addWidget(1)
        pause(4)
        XCUIDevice.shared.appearance = .dark
        pause(4)
        shot("62-home-widgets-dark")
        XCUIDevice.shared.appearance = .light
        pause(4)
        shot("62-home-widgets-light")
        for look in ["Tinted", "Clear"] {
            editHome()
            if tapIfThere(springboard, "Customize", 8) {
                pause(1)
                if !tapIfThere(springboard, look, 5) { dump("customise-\(look)", springboard) }
                pause(3)
                springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.4)).tap()
                pause(2)
            } else {
                dump("edit-menu", springboard)
            }
            home()
            pause(3)
            shot("62-home-widgets-\(look.lowercased())")
        }
        editHome()
        if tapIfThere(springboard, "Customize", 8) {
            pause(1)
            _ = tapIfThere(springboard, "Default", 5) || tapIfThere(springboard, "Automatic", 2)
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.4)).tap()
        }
        home()
        pause(2)
        app.activate()
        unlock()
        pause(3)
        let before = Set(page()["done"] as? [String] ?? [])
        home()
        pause(2)
        if !tapIfThere(springboard, "Log a glass", 8) { dump("widgets", springboard) }
        pause(4)
        _ = tapIfThere(springboard, "Done: Send the invoice to Nordwind", 8)
        pause(5)
        shot("62b-home-widgets-after-two-taps")
        app.activate()
        unlock()
        let watered = waitForPage("water from the widget") { $0["water"] as? Int == water + 250 }
        let ticked = waitForPage("tick from the widget") { ($0["done"] as? [String] ?? []).contains("Send the invoice to Nordwind") }
        shot("62c-page-after-widget-taps")
        let after = Set(page()["done"] as? [String] ?? [])
        print("PAGE water \(water) then \(page()["water"] as? Int ?? -1); done before \(before.sorted()) after \(after.sorted())")
        XCTAssertEqual(after, before.union(["Send the invoice to Nordwind"]), "one tap ticks one thing")
        XCTAssertTrue(watered, "the water button did not reach the page")
        XCTAssertTrue(ticked, "the tick did not reach the page")
    }

    func test11LockScreenWidget() {
        launch(["OTF_SEED_DAY": seededDay])
        unlock()
        pause(3)
        home()
        lock()
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).press(forDuration: 2.5)
        pause(3)
        shot("63-lock-customise")
        find(springboard.buttons["Customize"].firstMatch, "customise", 10, in: springboard).tap()
        pause(3)
        if springboard.buttons["Lock Screen"].exists { springboard.buttons["Lock Screen"].tap() }
        pause(2)
        shot("64-lock-editor")
        // "ADD WIDGETS" is drawn but not offered to tests, so by place.
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.79)).tap()
        pause(3)
        let entry = springboard.descendants(matching: .any).matching(NSPredicate(format: "label == 'OTF'")).firstMatch
        for _ in 0..<6 where !(entry.exists && entry.isHittable) {
            springboard.swipeUp()
            pause(1)
        }
        find(entry, "lock-widget-otf", 5, in: springboard).tap()
        pause(3)
        shot("66-lock-widget-choices")
        // The round one and the wide one, side by side.
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.28, dy: 0.74)).tap()
        pause(3)
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.74)).tap()
        pause(3)
        shot("66b-lock-widgets-placed")
        dump("lock-widgets-placed", springboard)
        if !tapIfThere(springboard, "close", 2) && !tapIfThere(springboard, "Close", 2) {
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.49)).tap()
        }
        pause(3)
        shot("66c-lock-sheet-closed")
        dump("lock-sheet-closed", springboard)
        // Saved once the gallery and its "Customize" are back. The list of widgets can still be in front:
        // then there is no Done to find until it has been pulled down.
        let gallery = springboard.buttons["Customize"].firstMatch
        let done = springboard.buttons["editing-done"].firstMatch
        let list = springboard.staticTexts["Add Widgets"].firstMatch
        for turn in 0..<6 where !gallery.exists {
            if list.exists && list.isHittable {
                springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
                    .press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)))
            } else if done.exists && done.isHittable && turn % 2 == 0 {
                done.tap()
            } else {
                springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.038)).tap()
            }
            pause(4)
        }
        let saved = gallery.waitForExistence(timeout: 5)
        print("LOCK widgets saved: \(saved)")
        shot("66d-lock-after-done")
        dump("lock-after-done", springboard)
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        pause(3)
        unlockDevice()
        lock()
        pause(2)
        shot("67-lock-screen-widgets")
        XCTAssertTrue(saved, "the Lock Screen editor did not close")
    }

    /// The only thing said about renewing: one line, on the last day.
    func test12SettingsOnTheLastDay() {
        launch(["OTF_TEST_EXPIRY_HOURS": "20"])
        unlock()
        shot("70-last-day-app-opens-as-usual")
        tapWeb("Settings")
        pause(1)
        let row = app.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH 'iPhone app'")).firstMatch
        find(row, "iphone-row").tap()
        pause(2)
        shot("71-settings-renewal-last-day")
    }

    /// No page at all: the plain screen, and its button brings the page back.
    func test13NoNetworkAndTryAgain() {
        post("/_down", ["on": true])
        launch()
        let again = app.buttons["Try again"]
        let shown = again.waitForExistence(timeout: 60)
        pause(1)
        shot("75-no-network-try-again")
        post("/_down", ["on": false])
        XCTAssertTrue(shown, "no Try again button")
        again.tap()
        let back = app.webViews.buttons["Unlock with Face ID"].waitForExistence(timeout: 40)
            || signedIn.exists || app.webViews.secureTextFields.firstMatch.exists
        pause(3)
        shot("76-back-after-try-again")
        XCTAssertTrue(back, "the page did not come back")
    }
}
