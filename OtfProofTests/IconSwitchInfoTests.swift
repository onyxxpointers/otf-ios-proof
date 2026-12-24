import XCTest

/// Information only, run by ci/icon_info.sh and never part of the verdict: the whole switch
/// through the picker, including answering the system's "you have changed the icon" alert.
final class IconSwitchInfoTests: XCTestCase {
    func testInfoIconSwitchThroughThePicker() {
        let app = XCUIApplication()
        app.launchEnvironment = ["OTF_WEB_URL": "http://127.0.0.1:8787/", "OTF_SYNC_URL": "http://127.0.0.1:8787",
                                 "OTF_SKIP_HEALTH": "1", "OTF_ICON_PICKER": "1"]
        app.launch()
        let open = app.webViews.buttons["Open renewal"]
        XCTAssertTrue(open.waitForExistence(timeout: 90))
        open.tap()
        app.buttons["App icon"].tap()
        XCTAssertTrue(app.buttons["Goal"].waitForExistence(timeout: 20))
        app.buttons["Goal"].tap()
        mark("icon-picker")
        Thread.sleep(forTimeInterval: 10)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let ok = springboard.buttons["OK"]
        if ok.waitForExistence(timeout: 20) {
            ok.tap()
        } else {
            print("SPRINGBOARD has no OK button; app has one: \(app.buttons["OK"].exists)")
            if app.buttons["OK"].exists { app.buttons["OK"].tap() }
        }
        XCTAssertTrue(app.staticTexts["Current: Goal"].waitForExistence(timeout: 20), "the icon did not change")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Renew now"].waitForExistence(timeout: 20), "the app no longer answers")
    }

    private func mark(_ name: String) {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:8787/" + name)!)
        request.httpMethod = "POST"
        let sent = expectation(description: name)
        URLSession.shared.dataTask(with: request) { _, _, _ in sent.fulfill() }.resume()
        wait(for: [sent], timeout: 10)
    }
}
