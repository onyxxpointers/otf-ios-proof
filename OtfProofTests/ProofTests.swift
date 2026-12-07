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
    func keyReturn() {
        sh(["/usr/bin/osascript", "-e", "tell application \"System Events\" to keystroke return"])
        Thread.sleep(forTimeInterval: 2)
    }
    func axClick(_ dx: Double, _ dy: Double) {
        let script = "tell application \"System Events\" to tell process \"Simulator\"\nset {w, h} to size of window 1\nclick at {(w * " + String(format: "%.3f", dx) + "), (28 + (h - 28) * " + String(format: "%.3f", dy) + ")}\nend tell"
        sh(["/usr/bin/osascript", "-e", script])
        Thread.sleep(forTimeInterval: 2)
    }
    func clearIfAny(_ springboard: XCUIApplication, _ app: XCUIApplication) {
        for _ in 0...3 {
            var tapped = false
            if springboard.buttons["Allow"].waitForExistence(timeout: 1) {
                logLine("allow via springboard button")
                springboard.buttons["Allow"].tap()
                tapped = true
            } else if app.alerts.firstMatch.buttons["Allow"].waitForExistence(timeout: 1) {
                logLine("allow via app alert")
                app.alerts.firstMatch.buttons["Allow"].tap()
                tapped = true
            } else if springboard.staticTexts["Would Like to Send You Notifications"].exists {
                logLine("allow via coordinate 0.68/0.59")
                springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.68, dy: 0.59)).tap()
                tapped = true
            } else if springboard.staticTexts["Allow Live Activities from OtfProof?"].exists {
                logLine("allow via coordinate 0.71/0.80")
                springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.71, dy: 0.80)).tap()
                tapped = true
            }
            if tapped { Thread.sleep(forTimeInterval: 1); continue }
            break
        }
    }
    func ensureHome(_ springboard: XCUIApplication, _ app: XCUIApplication) {
        for _ in 0...4 {
            clearIfAny(springboard, app)
            if springboard.staticTexts["Search"].waitForExistence(timeout: 2) { return }
            XCUIDevice.shared.press(.home)
            Thread.sleep(forTimeInterval: 2)
        }
    }
    func testNotificationAndLiveActivityProof() throws {
        let app = XCUIApplication()
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        _ = app.textFields.firstMatch.waitForExistence(timeout: 30)
        Thread.sleep(forTimeInterval: 35)
        app.terminate()
        Thread.sleep(forTimeInterval: 3)
        axClick(0.68, 0.59)
        axClick(0.68, 0.59)
        keyReturn()
        clearIfAny(springboard, app)
        ensureHome(springboard, app)
        Thread.sleep(forTimeInterval: 4)
        clearIfAny(springboard, app)
        let prefs = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        sh(["/usr/bin/xcrun", "simctl", "openurl", "booted", "App-Prefs:root=NOTIFICATIONS"])
        Thread.sleep(forTimeInterval: 3)
        var sawRow = prefs.staticTexts["OtfProof"].waitForExistence(timeout: 6)
        if !sawRow {
            prefs.launch()
            Thread.sleep(forTimeInterval: 4)
            if prefs.staticTexts["Notifications"].waitForExistence(timeout: 6) {
                prefs.staticTexts["Notifications"].tap()
                Thread.sleep(forTimeInterval: 2)
                sawRow = prefs.staticTexts["OtfProof"].waitForExistence(timeout: 6)
            }
        }
        if sawRow {
            prefs.staticTexts["OtfProof"].tap()
            Thread.sleep(forTimeInterval: 2)
            let sw = prefs.switches.firstMatch
            if sw.waitForExistence(timeout: 5) {
                if (sw.value as? String) == "0" { sw.tap(); logLine("settings switch turned on") } else { logLine("settings switch already on") }
            } else { logLine("settings switch missing") }
        } else { logLine("settings otfproof row missing") }
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        ensureHome(springboard, app)
        logLine("home-before=" + (springboard.staticTexts["Search"].exists ? "yes" : "no"))
        shot("00-home-before")
        let banner = springboard.staticTexts["Resting"]
        let bannerThere = banner.waitForExistence(timeout: 30)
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
            clearIfAny(springboard, app)
        }
        ensureHome(springboard, app)
        let leftTop = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.02))
        let leftMid = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.6))
        let rightTop = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.02))
        let rightMid = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.6))
        let ncRow = springboard.staticTexts["Resting"]
        var ncThere = false
        for pair in [("left", leftTop, leftMid), ("right", rightTop, rightMid)] {
            ensureHome(springboard, app)
            pair.1.press(forDuration: 0.1, thenDragTo: pair.2)
            Thread.sleep(forTimeInterval: 2)
            shot("06-nc-" + pair.0)
            ncThere = ncRow.waitForExistence(timeout: 8)
            logLine("nc-" + pair.0 + " row=" + (ncThere ? "yes" : "no"))
            if ncThere { break }
        }
        if ncThere {
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.28)).press(forDuration: 1.5)
            Thread.sleep(forTimeInterval: 2)
            shot("07-nc-expanded")
            let plus2 = springboard.buttons["+15 s"]
            if plus2.waitForExistence(timeout: 4) {
                plus2.tap()
                Thread.sleep(forTimeInterval: 1.5)
                shot("08-nc-after-plus15")
            }
        }
        ensureHome(springboard, app)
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
        ensureHome(springboard, app)
        Thread.sleep(forTimeInterval: 3)
        shot("10-home-with-widget")
        lockSim()
        shot("11-lock-list")
        let lockRow = springboard.staticTexts["Resting"]
        let lockThere = lockRow.waitForExistence(timeout: 6)
        logLine("lock row=" + (lockThere ? "yes" : "no"))
        if lockThere {
            lockRow.press(forDuration: 1.5)
            Thread.sleep(forTimeInterval: 2)
            shot("12-lock-expanded")
            let plus3 = springboard.buttons["+15 s"]
            if plus3.waitForExistence(timeout: 4) {
                plus3.tap()
                Thread.sleep(forTimeInterval: 1.5)
                shot("13-lock-after-plus15")
            }
        }
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        let before = SharedStore.restEndsAt() ?? Date().addingTimeInterval(60)
        _ = try await RestPlus15().perform()
        Thread.sleep(forTimeInterval: 1)
        let after = SharedStore.restEndsAt() ?? Date()
        XCTAssertGreaterThan(after.timeIntervalSince1970, before.timeIntervalSince1970 + 10, "plus 15 intent did not extend the shared rest timer")
        XCTAssertTrue(bannerThere || ncThere || lockThere, "no banner, no centre row and no lock row appeared")
    }
}
