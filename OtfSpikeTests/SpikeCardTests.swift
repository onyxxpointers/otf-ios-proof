import XCTest

/// Shows the real renewal Live Activity on the simulator's Lock Screen and uses its buttons.
final class SpikeCardTests: XCTestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() { continueAfterFailure = false }

    private func attach(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func element(_ label: String) -> XCUIElement {
        springboard.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    private func showCardOnLockScreen() -> XCUIApplication {
        let app = XCUIApplication()
        app.launch()
        let show = app.buttons["Show renewal card"]
        for _ in 0..<6 where !show.isHittable { app.swipeUp() }
        show.tap()
        let allowNotifications = springboard.alerts.buttons["Allow"]
        if allowNotifications.waitForExistence(timeout: 5) { allowNotifications.tap() }
        XCTAssertTrue(app.staticTexts["Card: shown"].waitForExistence(timeout: 20), "the Live Activity could not start")
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        attach("card-home-screen")
        // Lock, then wake to the Lock Screen.
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        Thread.sleep(forTimeInterval: 2)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 3)
        // The first Live Activity of an app asks to be kept.
        let keep = element("Allow")
        if keep.exists { keep.tap() }
        attach("card-lock-screen")
        if !element("Snooze 3h").waitForExistence(timeout: 20) {
            print("SPRINGBOARD-TREE\n" + springboard.debugDescription)
            XCTFail("card buttons not found on the Lock Screen")
        }
        XCTAssertTrue(element("Renew now").exists)
        return app
    }

    func test1SnoozeHidesTheCard() {
        _ = showCardOnLockScreen()
        element("Snooze 3h").tap()
        XCTAssertTrue(element("Renew now").waitForNonExistence(timeout: 30), "Snooze did not remove the card")
        attach("card-after-snooze")
    }

    func test2RenewNowOpensTheAppWhichSaysSideStoreIsMissing() {
        let app = showCardOnLockScreen()
        element("Renew now").tap()
        Thread.sleep(forTimeInterval: 3)
        // A simulator without a passcode still wants a swipe before it opens the app.
        if app.state != .runningForeground { XCUIDevice.shared.press(.home) }
        attach("after-renew-tap")
        XCTAssertTrue(app.alerts["SideStore is not on this phone"].waitForExistence(timeout: 40), "Renew now did not reach the app")
        attach("sidestore-missing")
    }
}
