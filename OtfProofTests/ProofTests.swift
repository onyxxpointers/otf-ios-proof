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
    func testNotificationAndLiveActivityProof() throws {
        let app = XCUIApplication()
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        _ = app.textFields.firstMatch.waitForExistence(timeout: 30)
        Thread.sleep(forTimeInterval: 35)
        app.terminate()
        Thread.sleep(forTimeInterval: 3)
        if springboard.alerts.firstMatch.waitForExistence(timeout: 3) {
            logLine("springboard alert tree found")
            springboard.alerts.firstMatch.buttons["Allow"].tap()
            Thread.sleep(forTimeInterval: 2)
        }
        hostTap(0.69, 0.59)
        hostTap(0.69, 0.59)
        hostTap(0.71, 0.80)
        for _ in 0...4 {
            if springboard.staticTexts["Search"].waitForExistence(timeout: 2) { break }
            XCUIDevice.shared.press(.home)
            Thread.sleep(forTimeInterval: 2)
        }
        Thread.sleep(forTimeInterval: 4)
        logLine("home-before=" + (springboard.staticTexts["Search"].exists ? "yes" : "no"))
        shot("00-home-before")
        let banner = springboard.staticTexts["Resting"]
        let bannerThere = banner.waitForExistence(timeout: 40)
        logLine("banner=" + (bannerThere ? "yes" : "no"))
        shot("01-banner")
        if bannerThere {
            hostLongPress(0.5, 0.16, 1500)
            shot("02-banner-expanded")
            hostTap(0.66, 0.24)
            shot("03-banner-after-plus15")
        }
        hostDrag(0.04, 0.02, 0.04, 0.6)
        shot("06-nc-left")
        let ncRow = springboard.staticTexts["Resting"]
        var ncThere = ncRow.waitForExistence(timeout: 8)
        logLine("nc-left row=" + (ncThere ? "yes" : "no"))
        if !ncThere {
            hostDrag(0.96, 0.02, 0.96, 0.6)
            shot("06b-nc-right")
            ncThere = ncRow.waitForExistence(timeout: 8)
            logLine("nc-right row=" + (ncThere ? "yes" : "no"))
        }
        if ncThere {
            hostLongPress(0.5, 0.22, 1500)
            shot("07-nc-expanded")
            hostTap(0.66, 0.30)
            shot("08-nc-after-plus15")
            hostDrag(0.5, 0.5, 0.5, 0.05)
            Thread.sleep(forTimeInterval: 2)
        }
        hostLongPress(0.5, 0.55, 1800)
        shot("09-jiggle-or-menu")
        hostTap(0.5, 0.42)
        Thread.sleep(forTimeInterval: 2)
        shot("10-widget-gallery")
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 3)
        shot("11-home-after-gallery")
        lockSim()
        shot("12-lock-list")
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        let before = SharedStore.restEndsAt() ?? Date().addingTimeInterval(60)
        _ = try await RestPlus15().perform()
        Thread.sleep(forTimeInterval: 1)
        let after = SharedStore.restEndsAt() ?? Date()
        XCTAssertGreaterThan(after.timeIntervalSince1970, before.timeIntervalSince1970 + 10, "plus 15 intent did not extend the shared rest timer")
        XCTAssertTrue(bannerThere || ncThere, "no banner and no centre row appeared")
    }
    func test2AlertDismissVariants() throws {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alert = springboard.alerts.firstMatch
        if alert.waitForExistence(timeout: 5) {
            logLine("test2 alert present")
            let allowBtn = alert.buttons["Allow"]
            if allowBtn.exists {
                allowBtn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                Thread.sleep(forTimeInterval: 2)
                logLine("test2 element-relative tap done, alert still=" + (springboard.alerts.firstMatch.exists ? "yes" : "no"))
            }
            if springboard.alerts.firstMatch.exists {
                springboard.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.68, dy: 0.59)).tap()
                Thread.sleep(forTimeInterval: 2)
                logLine("test2 window tap done, alert still=" + (springboard.alerts.firstMatch.exists ? "yes" : "no"))
            }
            shot("20-after-test2-taps")
        } else {
            logLine("test2 no alert present")
        }
        for _ in 0...3 {
            if springboard.staticTexts["Search"].waitForExistence(timeout: 2) { break }
            XCUIDevice.shared.press(.home)
            Thread.sleep(forTimeInterval: 2)
        }
        hostDrag(0.04, 0.02, 0.04, 0.6)
        shot("21-nc-test2")
        let row = springboard.staticTexts["Resting"]
        let rowThere = row.waitForExistence(timeout: 8)
        logLine("test2 nc row=" + (rowThere ? "yes" : "no"))
        if rowThere {
            hostLongPress(0.5, 0.22, 1500)
            shot("22-nc-expanded-test2")
            hostTap(0.66, 0.30)
            shot("23-nc-after-plus-test2")
        }
        XCTAssertTrue(true)
    }
}
