import XCTest

final class ProofTests: XCTestCase {
    func testNotificationAndLiveActivityProof() throws {
        let app = XCUIApplication()
        app.launch()
        Thread.sleep(forTimeInterval: 7)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let home = XCUIDevice.shared
        home.press(.home)
        Thread.sleep(forTimeInterval: 3)
        let island = springboard.screenshot()
        let a1 = XCTAttachment(screenshot: island)
        a1.name = "01-home-with-live-activity"
        a1.lifetime = .keepAlways
        add(a1)
        let top = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01))
        let mid = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
        top.press(forDuration: 0.1, thenDragTo: mid)
        Thread.sleep(forTimeInterval: 2)
        let center = springboard.screenshot()
        let a2 = XCTAttachment(screenshot: center)
        a2.name = "02-notification-center"
        a2.lifetime = .keepAlways
        add(a2)
        let notif = springboard.staticTexts["Resting"]
        if notif.waitForExistence(timeout: 5) {
            notif.press(forDuration: 1.2)
            Thread.sleep(forTimeInterval: 1.5)
            let expanded = springboard.screenshot()
            let a3 = XCTAttachment(screenshot: expanded)
            a3.name = "03-notification-with-buttons"
            a3.lifetime = .keepAlways
            add(a3)
            let plus = springboard.buttons["+15 s"]
            if plus.waitForExistence(timeout: 4) {
                plus.tap()
                Thread.sleep(forTimeInterval: 2)
                let after = springboard.screenshot()
                let a4 = XCTAttachment(screenshot: after)
                a4.name = "04-after-plus15-tap"
                a4.lifetime = .keepAlways
                add(a4)
            }
        }
        app.activate()
        Thread.sleep(forTimeInterval: 2)
        let backIn = app.screenshot()
        let a5 = XCTAttachment(screenshot: backIn)
        a5.name = "05-app-after-action"
        a5.lifetime = .keepAlways
        add(a5)
    }
}
