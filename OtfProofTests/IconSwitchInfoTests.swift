import XCTest

/// Information only, run by ci/icon_info.sh and never part of the verdict. XCTest's lookups
/// time out while the system's "you have changed the icon" alert is up, so this answers the
/// alert by position, without looking it up, and only then asks the app what it shows.
final class IconSwitchInfoTests: XCTestCase {
    func testInfoIconSwitchAnsweringTheAlertByPosition() {
        let app = XCUIApplication()
        app.launchEnvironment = ["OTF_WEB_URL": "http://127.0.0.1:8787/", "OTF_SYNC_URL": "http://127.0.0.1:8787",
                                 "OTF_SKIP_HEALTH": "1", "OTF_ICON_PICKER": "1"]
        app.launch()
        let open = app.webViews.buttons["Open renewal"]
        XCTAssertTrue(open.waitForExistence(timeout: 60))
        open.tap()
        app.buttons["App icon"].tap()
        XCTAssertTrue(app.buttons["Goal"].waitForExistence(timeout: 20))
        // Worked out before the alert exists: the OK button sits just below the middle.
        let ok = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.575))
        app.buttons["Goal"].tap()
        Thread.sleep(forTimeInterval: 8)
        ok.tap()
        Thread.sleep(forTimeInterval: 3)
        XCTAssertTrue(app.staticTexts["Current: Goal"].waitForExistence(timeout: 20), "the icon did not change")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Renew now"].waitForExistence(timeout: 20), "the app no longer answers")
    }
}
