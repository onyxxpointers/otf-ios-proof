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
    func logLine(_ s: String) {
        let dir = shotDir()
        let line = (s + "\n").data(using: .utf8) ?? Data()
        if let h = FileHandle(forWritingAtPath: dir + "/shotlog.txt") { h.seekToEndOfFile(); h.write(line); try? h.close() } else { FileManager.default.createFile(atPath: dir + "/shotlog.txt", contents: line) }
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
    func testNotificationAndLiveActivityProof() throws {
        let app = XCUIApplication()
        app.launchEnvironment = ["OTF_SKIP_PERM": "1"]
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        _ = app.textFields.firstMatch.waitForExistence(timeout: 30)
        Thread.sleep(forTimeInterval: 35)
        app.terminate()
        Thread.sleep(forTimeInterval: 3)
        ensureHome(springboard)
        Thread.sleep(forTimeInterval: 4)
        shot("00-home-before")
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
        let leftTop = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.01))
        let leftMid = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.6))
        let rightTop = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.01))
        let rightMid = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.6))
        let ncRow = springboard.staticTexts["Resting"]
        var ncThere = false
        for pair in [("left", leftTop, leftMid), ("right", rightTop, rightMid)] {
            ensureHome(springboard)
            pair.1.press(forDuration: 0.1, thenDragTo: pair.2)
            Thread.sleep(forTimeInterval: 2)
            shot("01-nc-" + pair.0)
            ncThere = ncRow.waitForExistence(timeout: 8)
            logLine("nc-" + pair.0 + " row=" + (ncThere ? "yes" : "no"))
            if ncThere { break }
        }
        var plusThere = false
        if ncThere {
            ncRow.press(forDuration: 1.5)
            Thread.sleep(forTimeInterval: 2)
            shot("02-nc-expanded")
            let plus = springboard.buttons["+15 s"]
            plusThere = plus.waitForExistence(timeout: 4)
            if plusThere {
                plus.tap()
                Thread.sleep(forTimeInterval: 1.5)
                shot("03-nc-after-plus15")
            }
        }
        ensureHome(springboard)
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)).press(forDuration: 1.8)
        Thread.sleep(forTimeInterval: 2)
        let addBtn = springboard.buttons.matching(NSPredicate(format: "label CONTAINS 'Add'")).firstMatch
        if addBtn.waitForExistence(timeout: 4) { addBtn.tap() }
        Thread.sleep(forTimeInterval: 2)
        let searchField = springboard.textFields.firstMatch
        if searchField.waitForExistence(timeout: 5) { searchField.tap(); searchField.typeText("OtfProof") }
        Thread.sleep(forTimeInterval: 3)
        shot("06-widget-gallery")
        let addWidget = springboard.buttons["Add Widget"]
        if addWidget.waitForExistence(timeout: 5) { addWidget.tap() }
        Thread.sleep(forTimeInterval: 3)
        ensureHome(springboard)
        Thread.sleep(forTimeInterval: 3)
        shot("07-home-with-widget")
        lockSim()
        shot("08-lock-island")
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        let before = SharedStore.restEndsAt() ?? Date().addingTimeInterval(60)
        _ = try await RestPlus15().perform()
        Thread.sleep(forTimeInterval: 1)
        let after = SharedStore.restEndsAt() ?? Date()
        XCTAssertGreaterThan(after.timeIntervalSince1970, before.timeIntervalSince1970 + 10, "plus 15 intent did not extend the shared rest timer")
        XCTAssertTrue(ncThere || islandThere, "no rest notification in the centre and no live activity island appeared")
    }
}
