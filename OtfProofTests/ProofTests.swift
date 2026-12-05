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
    func shot(_ name: String) {
        let dir = shotDir()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "xcrun simctl io booted screenshot '" + dir + "/" + name + ".png'"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        var code: Int32 = -1
        do { try p.run(); p.waitUntilExit(); code = p.terminationStatus } catch { code = -2 }
        let line = (name + " exit=" + String(code) + "\n").data(using: .utf8) ?? Data()
        if let h = FileHandle(forWritingAtPath: dir + "/shotlog.txt") { h.seekToEndOfFile(); h.write(line); try? h.close() } else { FileManager.default.createFile(atPath: dir + "/shotlog.txt", contents: line) }
        Thread.sleep(forTimeInterval: 0.6)
    }
    func clearAlert(_ springboard: XCUIApplication, _ seconds: Double) {
        let deadline = Date().addingTimeInterval(seconds)
        var misses = 0
        while Date() < deadline && misses < 4 {
            let allow = springboard.buttons["Allow"]
            if allow.waitForExistence(timeout: 1) {
                allow.tap()
                misses = 0
                Thread.sleep(forTimeInterval: 1)
                continue
            }
            if springboard.staticTexts["Would Like to Send You Notifications"].waitForExistence(timeout: 1) {
                springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.68, dy: 0.59)).tap()
                misses = 0
                Thread.sleep(forTimeInterval: 1)
                continue
            }
            misses += 1
        }
    }
    func lockSim() {
        sh(["/usr/bin/osascript", "-e", "tell application \"System Events\" to tell process \"Simulator\" to click menu item \"Lock\" of menu \"Device\" of menu bar 1"])
        Thread.sleep(forTimeInterval: 4)
    }
    func testNotificationAndLiveActivityProof() throws {
        let app = XCUIApplication()
        app.launchEnvironment = ["OTF_SKIP_PERM": "1"]
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        clearAlert(springboard, 12)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        clearAlert(springboard, 6)
        shot("00-home-before")
        let banner = springboard.staticTexts["Resting"]
        let bannerThere = banner.waitForExistence(timeout: 40)
        shot("01-banner")
        var plusThere = false
        if bannerThere {
            banner.press(forDuration: 1.5)
            Thread.sleep(forTimeInterval: 2)
            shot("02-banner-expanded")
            let plus = springboard.buttons["+15 s"]
            plusThere = plus.waitForExistence(timeout: 4)
            if plusThere {
                plus.tap()
                Thread.sleep(forTimeInterval: 1.5)
                shot("03-banner-after-plus15")
            }
            clearAlert(springboard, 4)
        }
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
            XCUIDevice.shared.press(.home)
            Thread.sleep(forTimeInterval: 2)
        }
        clearAlert(springboard, 4)
        lockSim()
        shot("06-lock-list")
        let lockRow = springboard.staticTexts["Resting"]
        if lockRow.waitForExistence(timeout: 6) {
            lockRow.press(forDuration: 1.5)
            Thread.sleep(forTimeInterval: 2)
            shot("07-lock-expanded")
            let minus = springboard.buttons["-15 s"]
            if minus.waitForExistence(timeout: 4) {
                minus.tap()
                Thread.sleep(forTimeInterval: 1.5)
                shot("08-lock-after-minus15")
            }
        }
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        clearAlert(springboard, 4)
        let top = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.005))
        let mid = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        top.press(forDuration: 0.1, thenDragTo: mid)
        Thread.sleep(forTimeInterval: 2)
        shot("09-nc")
        let ncRow = springboard.staticTexts["Resting"]
        if ncRow.waitForExistence(timeout: 6) {
            ncRow.press(forDuration: 1.5)
            Thread.sleep(forTimeInterval: 2)
            shot("10-nc-expanded")
            let plus2 = springboard.buttons["+15 s"]
            if plus2.waitForExistence(timeout: 4) {
                plus2.tap()
                Thread.sleep(forTimeInterval: 1.5)
                shot("11-nc-after-plus15")
            }
        }
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        clearAlert(springboard, 4)
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)).press(forDuration: 1.8)
        Thread.sleep(forTimeInterval: 2)
        let addBtn = springboard.buttons.matching(NSPredicate(format: "label CONTAINS 'Add'")).firstMatch
        if addBtn.waitForExistence(timeout: 4) { addBtn.tap() }
        Thread.sleep(forTimeInterval: 2)
        let searchField = springboard.textFields.firstMatch
        if searchField.waitForExistence(timeout: 5) { searchField.tap(); searchField.typeText("OtfProof") }
        Thread.sleep(forTimeInterval: 3)
        shot("12-widget-gallery")
        let addWidget = springboard.buttons["Add Widget"]
        if addWidget.waitForExistence(timeout: 5) { addWidget.tap() }
        Thread.sleep(forTimeInterval: 3)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 3)
        shot("13-home-with-widget")
        let before = SharedStore.restEndsAt() ?? Date().addingTimeInterval(60)
        _ = try await RestPlus15().perform()
        Thread.sleep(forTimeInterval: 1)
        let after = SharedStore.restEndsAt() ?? Date()
        XCTAssertGreaterThan(after.timeIntervalSince1970, before.timeIntervalSince1970 + 10, "plus 15 intent did not extend the shared rest timer")
        XCTAssertTrue(bannerThere || islandThere, "no rest banner and no live activity island appeared")
    }
}
