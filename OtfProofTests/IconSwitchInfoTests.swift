import XCTest

/// Information only: not part of the verdict. Changing the icon stops the app answering
/// these tests, so the step that runs them records what the processes are doing meanwhile
/// (ci/icon_info.sh). Both tests only make the call and wait.
final class IconSwitchInfoTests: XCTestCase {
    private func launch(_ extra: [String: String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment = ["OTF_WEB_URL": "http://127.0.0.1:8787/", "OTF_SYNC_URL": "http://127.0.0.1:8787",
                                 "OTF_SKIP_HEALTH": "1"].merging(extra) { _, new in new }
        app.launch()
        return app
    }

    private func mark(_ name: String) {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:8787/" + name)!)
        request.httpMethod = "POST"
        let sent = expectation(description: name)
        URLSession.shared.dataTask(with: request) { _, _, _ in sent.fulfill() }.resume()
        wait(for: [sent], timeout: 10)
    }

    /// The call made from the plain web view: nothing presented, nothing tapped.
    func testInfoIconSwitchWithNothingPresented() {
        let app = launch(["OTF_ICON_DIRECT": "1"])
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 60))
        mark("icon-direct")
        Thread.sleep(forTimeInterval: 40)
    }

    /// The call made by the picker, a sheet over the renewal screen.
    func testInfoIconSwitchFromThePicker() {
        let app = launch(["OTF_ICON_PICKER": "1"])
        let open = app.webViews.buttons["Open renewal"]
        XCTAssertTrue(open.waitForExistence(timeout: 60))
        open.tap()
        app.buttons["App icon"].tap()
        XCTAssertTrue(app.buttons["Goal"].waitForExistence(timeout: 20))
        app.buttons["Goal"].tap()
        mark("icon-picker")
        Thread.sleep(forTimeInterval: 40)
    }
}
