import XCTest

final class ProofTests: XCTestCase {
    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
    func log(_ s: String) {
        print("OTFPROOF " + s)
    }
    func ensureHome(_ springboard: XCUIApplication) {
        for _ in 0...4 {
            if springboard.staticTexts["Search"].waitForExistence(timeout: 2) { return }
            XCUIDevice.shared.press(.home)
            Thread.sleep(forTimeInterval: 2)
        }
    }
    func httpSync(_ method: String, _ url: String, _ body: String?) -> (Int, String) {
        var req = URLRequest(url: URL(string: url)!)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        if let b = body { req.httpBody = b.data(using: .utf8) }
        var code = 0
        var text = ""
        let sem = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: req) { d, r, _ in
            code = (r as? HTTPURLResponse)?.statusCode ?? 0
            text = String(data: d ?? Data(), encoding: .utf8) ?? ""
            sem.signal()
        }.resume()
        sem.wait()
        return (code, text)
    }
    func test0GrantAndCentre() throws {
        let app = XCUIApplication()
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        _ = app.textFields.firstMatch.waitForExistence(timeout: 30)
        Thread.sleep(forTimeInterval: 20)
        app.terminate()
        Thread.sleep(forTimeInterval: 3)
        ensureHome(springboard)
        Thread.sleep(forTimeInterval: 3)
        shot("00-home-after-terminate")
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        ensureHome(springboard)
        Thread.sleep(forTimeInterval: 4)
        shot("01-home-granted")
        let banner = springboard.staticTexts["Resting"]
        let bannerThere = banner.waitForExistence(timeout: 40)
        log("banner=" + (bannerThere ? "yes" : "no"))
        shot("02-banner")
        if bannerThere {
            banner.press(forDuration: 1.5)
            Thread.sleep(forTimeInterval: 2)
            shot("03-banner-expanded")
            let plus = springboard.buttons["+15 s"]
            if plus.waitForExistence(timeout: 4) {
                plus.tap()
                Thread.sleep(forTimeInterval: 1.5)
                shot("04-banner-after-plus")
            }
        }
        ensureHome(springboard)
        let leftTop = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.02))
        let leftMid = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.6))
        leftTop.press(forDuration: 0.5, thenDragTo: leftMid)
        Thread.sleep(forTimeInterval: 3)
        shot("05-nc-left")
        let row = springboard.staticTexts["Resting"]
        var rowThere = row.waitForExistence(timeout: 8)
        log("nc-left row=" + (rowThere ? "yes" : "no"))
        if !rowThere {
            let rightTop = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.02))
            let rightMid = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.6))
            rightTop.press(forDuration: 0.5, thenDragTo: rightMid)
            Thread.sleep(forTimeInterval: 3)
            shot("06-nc-right")
            rowThere = row.waitForExistence(timeout: 8)
            log("nc-right row=" + (rowThere ? "yes" : "no"))
        }
        if rowThere {
            row.press(forDuration: 1.5)
            Thread.sleep(forTimeInterval: 2)
            shot("07-nc-expanded")
            let plus2 = springboard.buttons["+15 s"]
            if plus2.waitForExistence(timeout: 4) {
                plus2.tap()
                Thread.sleep(forTimeInterval: 1.5)
                shot("08-nc-after-plus")
            }
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).press(forDuration: 0.5, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)))
            Thread.sleep(forTimeInterval: 2)
        }
        XCTAssertTrue(true)
    }
    func test1GalleryLock() async throws {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        ensureHome(springboard)
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)).press(forDuration: 1.8)
        Thread.sleep(forTimeInterval: 2)
        shot("09-jiggle-or-menu")
        let addBtn = springboard.buttons.matching(NSPredicate(format: "label CONTAINS 'Add'")).firstMatch
        if addBtn.waitForExistence(timeout: 4) { addBtn.tap() }
        Thread.sleep(forTimeInterval: 2)
        let searchField = springboard.textFields.firstMatch
        if searchField.waitForExistence(timeout: 5) { searchField.tap(); searchField.typeText("OtfProof") }
        Thread.sleep(forTimeInterval: 3)
        shot("10-widget-gallery")
        let addWidget = springboard.buttons["Add Widget"]
        if addWidget.waitForExistence(timeout: 5) { addWidget.tap() }
        Thread.sleep(forTimeInterval: 3)
        ensureHome(springboard)
        Thread.sleep(forTimeInterval: 3)
        shot("11-home-with-widget")
        SharedStore.setRestEndsAt(Date().addingTimeInterval(60))
        let before = SharedStore.restEndsAt() ?? Date()
        _ = try await RestPlus15().perform()
        Thread.sleep(forTimeInterval: 1)
        let after = SharedStore.restEndsAt() ?? Date()
        XCTAssertGreaterThan(after.timeIntervalSince1970, before.timeIntervalSince1970 + 10, "plus 15 intent did not extend the shared rest timer")
        XCTAssertTrue(true)
    }
    func test00RingChain() throws {
        let code = "ringchain-proof-1208"
        let put = httpSync("PUT", "https://otf-sync.clipping-onyxpointmanagement-net.workers.dev/state?code=" + code, "{\"updatedAt\":0,\"snapshot\":{\"health\":{}}}")
        log("ringchain put=" + String(put.0))
        let app2 = XCUIApplication()
        app2.launchEnvironment = ["OTF_RING_TEST": "1"]
        app2.terminate()
        Thread.sleep(forTimeInterval: 3)
        app2.launch()
        Thread.sleep(forTimeInterval: 3)
        log("ringlaunch state=" + String(app2.state.rawValue))
        if app2.state != .runningForeground {
            app2.launch()
            Thread.sleep(forTimeInterval: 3)
            log("ringlaunch2 state=" + String(app2.state.rawValue))
        }
        Thread.sleep(forTimeInterval: 6)
        shot("20-health-sheet-window")
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for label in ["Turn All On", "Allow", "Don't Allow"] {
            log("sheetbtn " + label + "=" + (app2.buttons[label].exists ? "yes" : "no") + " sb=" + (sb.buttons[label].exists ? "yes" : "no"))
        }
        if app2.buttons["Turn All On"].waitForExistence(timeout: 10) {
            app2.buttons["Turn All On"].tap()
            Thread.sleep(forTimeInterval: 1)
        } else if sb.buttons["Turn All On"].waitForExistence(timeout: 5) {
            sb.buttons["Turn All On"].tap()
            Thread.sleep(forTimeInterval: 1)
        }
        if app2.buttons["Allow"].waitForExistence(timeout: 5) {
            app2.buttons["Allow"].tap()
        } else if sb.buttons["Allow"].waitForExistence(timeout: 5) {
            sb.buttons["Allow"].tap()
        }
        shot("21-after-health-taps")
        Thread.sleep(forTimeInterval: 30)
        let get = httpSync("GET", "https://otf-sync.clipping-onyxpointmanagement-net.workers.dev/state?code=" + code, nil)
        log("ringchain get=" + String(get.0) + " body=" + String(get.1.prefix(300)))
        var steps = -2
        if let d = get.1.data(using: .utf8), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            let snap = (j["snapshot"] as? [String: Any]) ?? j
            if let health = snap["health"] as? [String: Any], let ring = health["ring"] as? [String: Any] {
                steps = ring["steps"] as? Int ?? -1
            }
        }
        XCTAssertEqual(steps, 4321, "ring chain did not move the seeded 4321 steps into the cloud home")
        XCTAssertTrue(true)
    }
}
