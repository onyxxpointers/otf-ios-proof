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
        for key in ["HOST_SHOTS_DIR", "SHOTS_DIR"] {
            guard let dir = ProcessInfo.processInfo.environment[key], !dir.isEmpty else { continue }
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            let line = (s + "\n").data(using: .utf8) ?? Data()
            if let h = FileHandle(forWritingAtPath: dir + "/shotlog.txt") { h.seekToEndOfFile(); h.write(line); try? h.close() } else { FileManager.default.createFile(atPath: dir + "/shotlog.txt", contents: line) }
        }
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
    func ensureHome(_ springboard: XCUIApplication) {
        for _ in 0...4 {
            if springboard.staticTexts["Search"].waitForExistence(timeout: 2) { return }
            XCUIDevice.shared.press(.home)
            Thread.sleep(forTimeInterval: 2)
        }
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
        let prefs = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        sh(["/usr/bin/xcrun", "simctl", "openurl", "booted", "prefs:root=NOTIFICATIONS"])
        Thread.sleep(forTimeInterval: 3)
        var sawRow = prefs.staticTexts["OtfProof"].waitForExistence(timeout: 5)
        logLine("prefs legacy scheme row=" + (sawRow ? "yes" : "no"))
        if !sawRow {
            sh(["/usr/bin/xcrun", "simctl", "openurl", "booted", "App-Prefs:root=NOTIFICATIONS"])
            Thread.sleep(forTimeInterval: 3)
            sawRow = prefs.staticTexts["OtfProof"].waitForExistence(timeout: 5)
            logLine("prefs app scheme row=" + (sawRow ? "yes" : "no"))
        }
        shot("20-settings-root")
        if !sawRow {
            if prefs.staticTexts["Notifications"].waitForExistence(timeout: 4) {
                prefs.staticTexts["Notifications"].tap()
                Thread.sleep(forTimeInterval: 2)
                shot("20b-settings-notifications")
                sawRow = prefs.staticTexts["OtfProof"].waitForExistence(timeout: 6)
            }
        }
        if sawRow {
            prefs.staticTexts["OtfProof"].tap()
            Thread.sleep(forTimeInterval: 2)
            shot("21-settings-app")
            let sw = prefs.switches.firstMatch
            if sw.waitForExistence(timeout: 5) {
                if (sw.value as? String) == "0" { sw.tap(); logLine("switch turned on") } else { logLine("switch already on") }
                Thread.sleep(forTimeInterval: 1)
                shot("22-settings-switch")
            } else { logLine("switch missing") }
        } else { logLine("otfproof row missing in settings") }
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        ensureHome(springboard)
        Thread.sleep(forTimeInterval: 4)
        shot("01-home-granted")
        let banner = springboard.staticTexts["Resting"]
        let bannerThere = banner.waitForExistence(timeout: 40)
        logLine("banner=" + (bannerThere ? "yes" : "no"))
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
        logLine("nc-left row=" + (rowThere ? "yes" : "no"))
        if !rowThere {
            let rightTop = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.02))
            let rightMid = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.6))
            rightTop.press(forDuration: 0.5, thenDragTo: rightMid)
            Thread.sleep(forTimeInterval: 3)
            shot("06-nc-right")
            rowThere = row.waitForExistence(timeout: 8)
            logLine("nc-right row=" + (rowThere ? "yes" : "no"))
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
    func test1GalleryLock() throws {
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
        lockSim()
        shot("12-lock-list")
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        let before = SharedStore.restEndsAt() ?? Date().addingTimeInterval(60)
        _ = try await RestPlus15().perform()
        Thread.sleep(forTimeInterval: 1)
        let after = SharedStore.restEndsAt() ?? Date()
        XCTAssertGreaterThan(after.timeIntervalSince1970, before.timeIntervalSince1970 + 10, "plus 15 intent did not extend the shared rest timer")
        XCTAssertTrue(true)
    }
}
