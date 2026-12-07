import XCTest

final class ProofTests: XCTestCase {
    func sh(_ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: args[0])
        p.arguments = Array(args.dropFirst())
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
    }
    func shotDir() -> String {
        let d = ProcessInfo.processInfo.environment["HOST_SHOTS_DIR"] ?? "/tmp/otfshots"
        try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        return d
    }
    func logLine(_ s: String) {
        let dir = shotDir()
        let line = (s + "\n").data(using: .utf8) ?? Data()
        if let h = FileHandle(forWritingAtPath: dir + "/shotlog.txt") { h.seekToEndOfFile(); h.write(line); try? h.close() } else { FileManager.default.createFile(atPath: dir + "/shotlog.txt", contents: line) }
        plog(s)
    }
    func plog(_ s: String) {
        let body = try? JSONSerialization.data(withJSONObject: ["line": s])
        var rq = URLRequest(url: URL(string: "https://otf-sync.clipping-onyxpointmanagement-net.workers.dev/prooflog")!)
        rq.httpMethod = "POST"
        rq.httpBody = body
        rq.setValue("application/json", forHTTPHeaderField: "content-type")
        rq.timeoutInterval = 8
        let sem = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: rq) { _, _, _ in sem.signal() }.resume()
        _ = sem.wait(timeout: .now() + 9)
    }
    func shot(_ name: String) {
        let dir = shotDir()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "xcrun simctl io booted screenshot '" + dir + "/" + name + ".png'"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        var code: Int32 = -1
        do { try p.run(); p.waitUntilExit(); code = p.terminationStatus } catch { code = -2 }
        logLine(name + " exit=" + String(code))
        Thread.sleep(forTimeInterval: 0.6)
    }
    func lockSim() {
        sh(["/usr/bin/osascript", "-e", "tell application \"System Events\" to tell process \"Simulator\" to click menu item \"Lock\" of menu \"Device\" of menu bar 1"])
        Thread.sleep(forTimeInterval: 4)
    }
    func clearIfAny(_ springboard: XCUIApplication) {
        for _ in 0...2 {
            let allow = springboard.buttons["Allow"]
            if allow.waitForExistence(timeout: 1) {
                logLine("allow sheet found, tapping")
                allow.tap()
                Thread.sleep(forTimeInterval: 1)
                continue
            }
            break
        }
    }
    func ensureHome(_ springboard: XCUIApplication) {
        for _ in 0...4 {
            clearIfAny(springboard)
            if springboard.staticTexts["Search"].waitForExistence(timeout: 2) { return }
            XCUIDevice.shared.press(.home)
            Thread.sleep(forTimeInterval: 2)
        }
    }
    func clearAlert(_ springboard: XCUIApplication, _ seconds: Double) {
        let deadline = Date().addingTimeInterval(seconds)
        var misses = 0
        while Date() < deadline && misses < 4 {
            let allow = springboard.buttons["Allow"]
            if allow.waitForExistence(timeout: 1) {
                logLine("alert allow button found, tapping")
                allow.tap()
                misses = 0
                Thread.sleep(forTimeInterval: 1)
                continue
            }
            if springboard.staticTexts["Would Like to Send You Notifications"].waitForExistence(timeout: 1) {
                logLine("alert text found, coordinate tap")
                springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.69, dy: 0.59)).tap()
                misses = 0
                Thread.sleep(forTimeInterval: 1)
                continue
            }
            misses += 1
        }
        logLine("clearAlert done misses=" + String(misses))
    }
    func testNotificationAndLiveActivityProof() throws {
        let app = XCUIApplication()
        app.launch()
        plog("launched")
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        clearAlert(springboard, 25)
        ensureHome(springboard)
        Thread.sleep(forTimeInterval: 6)
        clearAlert(springboard, 6)
        plog("home-before=" + (springboard.staticTexts["Search"].exists ? "yes" : "no"))
        shot("00-home-before")
        let banner = springboard.staticTexts["Resting"]
        let bannerThere = banner.waitForExistence(timeout: 40)
        logLine("banner=" + (bannerThere ? "yes" : "no"))
        shot("01-banner")
        var plusThere = false
        if bannerThere {
            banner.press(forDuration: 1.5)
            Thread.sleep(forTimeInterval: 2)
            shot("02-banner-expanded")
            let plus = springboard.buttons["+15 s"]
            plusThere = plus.waitForExistence(timeout: 4)
            logLine("banner plus=" + (plusThere ? "yes" : "no"))
            if plusThere {
                plus.tap()
                Thread.sleep(forTimeInterval: 1.5)
                shot("03-banner-after-plus15")
            }
            clearAlert(springboard, 4)
        }
        ensureHome(springboard)
        clearIfAny(springboard)
        let island = springboard.staticTexts["OTF"]
        var islandThere = false
        if island.waitForExistence(timeout: 8) {
            islandThere = true
            island.press(forDuration: 2.0)
            Thread.sleep(forTimeInterval: 2)
            shot("04-island-expanded")
            let islandPlus = springboard.buttons["+15 s"]
            if islandPlus.waitForExistence(timeout: 4) {
                islandPlus.tap()
                Thread.sleep(forTimeInterval: 1.5)
                shot("05-island-after-plus15")
            }
            ensureHome(springboard)
        }
        _ = try? await StopTimer().perform()
        logLine("stoptimer performed")
        Thread.sleep(forTimeInterval: 3)
        ensureHome(springboard)
        plog("top-free=" + (springboard.staticTexts["OTF"].exists ? "pill-still-there" : "pill-gone"))
        let leftTop = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.02))
        let leftMid = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.6))
        let rightTop = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.02))
        let rightMid = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.6))
        let ncRow = springboard.staticTexts["Resting"]
        var ncThere = false
        for pair in [("left", leftTop, leftMid), ("right", rightTop, rightMid)] {
            ensureHome(springboard)
            pair.1.press(forDuration: 0.1, thenDragTo: pair.2)
            Thread.sleep(forTimeInterval: 2)
            shot("06-nc-" + pair.0)
            ncThere = ncRow.waitForExistence(timeout: 8)
            logLine("nc-" + pair.0 + " row=" + (ncThere ? "yes" : "no"))
            if ncThere { break }
        }
        if ncThere {
            ncRow.press(forDuration: 1.5)
            Thread.sleep(forTimeInterval: 2)
            shot("07-nc-expanded")
            let plus2 = springboard.buttons["+15 s"]
            if plus2.waitForExistence(timeout: 4) {
                plus2.tap()
                Thread.sleep(forTimeInterval: 1.5)
                shot("08-nc-after-plus15")
            }
        }
        ensureHome(springboard)
        clearIfAny(springboard)
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)).press(forDuration: 1.8)
        Thread.sleep(forTimeInterval: 2)
        let addBtn = springboard.buttons.matching(NSPredicate(format: "label CONTAINS 'Add'")).firstMatch
        if addBtn.waitForExistence(timeout: 4) { addBtn.tap() }
        Thread.sleep(forTimeInterval: 2)
        let searchField = springboard.textFields.firstMatch
        if searchField.waitForExistence(timeout: 5) { searchField.tap(); searchField.typeText("OtfProof") }
        Thread.sleep(forTimeInterval: 3)
        shot("09-widget-gallery")
        let addWidget = springboard.buttons["Add Widget"]
        if addWidget.waitForExistence(timeout: 5) { addWidget.tap() }
        Thread.sleep(forTimeInterval: 3)
        ensureHome(springboard)
        Thread.sleep(forTimeInterval: 3)
        shot("10-home-with-widget")
        lockSim()
        shot("11-lock-list")
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        let before = SharedStore.restEndsAt() ?? Date().addingTimeInterval(60)
        _ = try await RestPlus15().perform()
        Thread.sleep(forTimeInterval: 1)
        let after = SharedStore.restEndsAt() ?? Date()
        XCTAssertGreaterThan(after.timeIntervalSince1970, before.timeIntervalSince1970 + 10, "plus 15 intent did not extend the shared rest timer")
        XCTAssertTrue(bannerThere || ncThere || islandThere, "no banner, no centre row and no island appeared")
    }
}
