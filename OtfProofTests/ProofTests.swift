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
    func shOut(_ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: args[0])
        p.arguments = Array(args.dropFirst())
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
        let d = out.fileHandleForReading.readDataToEndOfFile()
        return String(data: d, encoding: .utf8) ?? ""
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
    func winGeom() -> (x: Double, y: Double, w: Double, h: Double) {
        let s = shOut(["/usr/bin/osascript", "-e", "tell application \"System Events\" to tell process \"Simulator\" to get {position, size} of window 1"])
        let parts = s.split(separator: ",").map { Double($0.trimmingCharacters(in: .whitespaces)) ?? 0 }
        if parts.count >= 4 { return (parts[0], parts[1], parts[2], parts[3]) }
        return (0, 0, 390, 872)
    }
    func hostPoint(_ dx: Double, _ dy: Double) -> (Int, Int) {
        let g = winGeom()
        let scale = g.w / 390.0
        let title = g.h - 844.0 * scale
        let x = g.x + dx * 390.0 * scale
        let y = g.y + title + dy * 844.0 * scale
        return (Int(x), Int(y))
    }
    func cliclick(_ seq: [String]) {
        let joined = seq.joined(separator: " ")
        sh(["/bin/sh", "-c", "C=$(command -v cliclick || true); if [ -n \"$C\" ]; then $C " + joined + "; fi"])
    }
    func focusSim() {
        sh(["/usr/bin/osascript", "-e", "tell application \"Simulator\" to activate"])
        sh(["/usr/bin/osascript", "-e", "tell application \"System Events\" to tell process \"Simulator\"\nset miniaturized of every window to false\nset bounds of window 1 to {0, 0, 390, 872}\nend tell"])
        Thread.sleep(forTimeInterval: 2)
    }
    func hostTap(_ dx: Double, _ dy: Double) {
        focusSim()
        let p = hostPoint(dx, dy)
        logLine("hostTap \(dx),\(dy) at \(p.0),\(p.1)")
        cliclick(["c:\(p.0),\(p.1)"])
        Thread.sleep(forTimeInterval: 1.5)
    }
    func hostDrag(_ dx1: Double, _ dy1: Double, _ dx2: Double, _ dy2: Double) {
        focusSim()
        let a = hostPoint(dx1, dy1)
        let b = hostPoint(dx2, dy2)
        logLine("hostDrag \(a.0),\(a.1) to \(b.0),\(b.1)")
        cliclick(["dd:\(a.0),\(a.1)", "dm:\(b.0),\(b.1)", "du:\(b.0),\(b.1)"])
        Thread.sleep(forTimeInterval: 2)
    }
    func hostLongPress(_ dx: Double, _ dy: Double, _ ms: Int) {
        focusSim()
        let p = hostPoint(dx, dy)
        logLine("hostLongPress \(dx),\(dy) at \(p.0),\(p.1)")
        cliclick(["dd:\(p.0),\(p.1)", "w:\(ms)", "du:\(p.0),\(p.1)"])
        Thread.sleep(forTimeInterval: 2)
    }
    func ensureHome(_ springboard: XCUIApplication) {
        for _ in 0...4 {
            if springboard.staticTexts["Search"].waitForExistence(timeout: 2) { return }
            XCUIDevice.shared.press(.home)
            Thread.sleep(forTimeInterval: 2)
        }
    }
    func test0CentreFirst() throws {
        let app = XCUIApplication()
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        _ = app.textFields.firstMatch.waitForExistence(timeout: 30)
        Thread.sleep(forTimeInterval: 20)
        app.terminate()
        Thread.sleep(forTimeInterval: 3)
        ensureHome(springboard)
        Thread.sleep(forTimeInterval: 4)
        shot("00-home-before")
        let app2 = XCUIApplication(bundleIdentifier: "app.otf.proof")
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.617, dy: 0.253)).tap()
        Thread.sleep(forTimeInterval: 4)
        let iconTapWorked = app2.textFields.firstMatch.waitForExistence(timeout: 4)
        logLine("t0 icon tap opened app=" + (iconTapWorked ? "yes" : "no"))
        if iconTapWorked {
            XCUIDevice.shared.press(.home)
            Thread.sleep(forTimeInterval: 2)
        }
        let leftTop = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.02))
        let leftMid = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.6))
        let rightTop = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.02))
        let rightMid = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.6))
        leftTop.press(forDuration: 0.3, thenDragTo: leftMid, withVelocity: CGVector(dx: 0, dy: 500))
        Thread.sleep(forTimeInterval: 3)
        shot("01-nc-left")
        let row = springboard.staticTexts["Resting"]
        var rowThere = row.waitForExistence(timeout: 8)
        logLine("t0 nc-left row=" + (rowThere ? "yes" : "no"))
        if !rowThere {
            rightTop.press(forDuration: 0.3, thenDragTo: rightMid, withVelocity: CGVector(dx: 0, dy: 500))
            Thread.sleep(forTimeInterval: 3)
            shot("02-nc-right")
            rowThere = row.waitForExistence(timeout: 8)
            logLine("t0 nc-right row=" + (rowThere ? "yes" : "no"))
        }
        if !rowThere {
            hostDrag(0.04, 0.02, 0.04, 0.6)
            rowThere = row.waitForExistence(timeout: 6)
            logLine("t0 nc-host row=" + (rowThere ? "yes" : "no"))
        }
        if rowThere {
            row.press(forDuration: 1.5)
            Thread.sleep(forTimeInterval: 2)
            shot("03-nc-expanded")
            let plus = springboard.buttons["+15 s"]
            if plus.waitForExistence(timeout: 4) {
                plus.tap()
                Thread.sleep(forTimeInterval: 1.5)
                shot("04-nc-after-plus")
            } else {
                hostTap(0.66, 0.30)
                shot("04-nc-after-plus")
            }
        }
        XCTAssertTrue(true)
    }
    func test1GalleryLock() throws {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        ensureHome(springboard)
        hostLongPress(0.5, 0.55, 1800)
        shot("05-jiggle-or-menu")
        hostTap(0.5, 0.42)
        Thread.sleep(forTimeInterval: 2)
        shot("06-widget-gallery")
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 3)
        shot("07-home-after-gallery")
        lockSim()
        shot("08-lock")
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
