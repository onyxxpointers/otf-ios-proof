import XCTest

final class ProofTests: XCTestCase {
    func testNotificationAndLiveActivityProof() throws {
        let app = XCUIApplication()
        app.launch()
        Thread.sleep(forTimeInterval: 3)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        Thread.sleep(forTimeInterval: 2)
        let banner = springboard.staticTexts["Resting"]
        let bannerThere = banner.waitForExistence(timeout: 25)
        let a1 = XCTAttachment(screenshot: springboard.screenshot())
        a1.name = "01-banner-over-app"
        a1.lifetime = .keepAlways
        add(a1)
        XCTAssertTrue(bannerThere, "rest notification banner never appeared")
        banner.press(forDuration: 1.5)
        Thread.sleep(forTimeInterval: 2)
        let plus = springboard.buttons["+15 s"]
        let plusThere = plus.waitForExistence(timeout: 6)
        let a2 = XCTAttachment(screenshot: springboard.screenshot())
        a2.name = "02-expanded-with-buttons"
        a2.lifetime = .keepAlways
        add(a2)
        XCTAssertTrue(plusThere, "plus 15 s action button missing on expanded notification")
        plus.tap()
        Thread.sleep(forTimeInterval: 2)
        let a3 = XCTAttachment(screenshot: springboard.screenshot())
        a3.name = "03-after-plus15-tap"
        a3.lifetime = .keepAlways
        add(a3)
        let minus = springboard.buttons["-15 s"]
        if minus.waitForExistence(timeout: 4) {
            minus.tap()
            Thread.sleep(forTimeInterval: 2)
        }
        let a4 = XCTAttachment(screenshot: springboard.screenshot())
        a4.name = "04-after-minus15-tap"
        a4.lifetime = .keepAlways
        add(a4)
        app.activate()
        Thread.sleep(forTimeInterval: 2)
        let a5 = XCTAttachment(screenshot: app.screenshot())
        a5.name = "05-app-after-actions"
        a5.lifetime = .keepAlways
        add(a5)
    }
}
