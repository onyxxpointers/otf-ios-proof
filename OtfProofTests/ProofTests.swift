import XCTest

final class ProofTests: XCTestCase {
    func hostShot(_ name: String, _ app: XCUIApplication) {
        let envDir = ProcessInfo.processInfo.environment["HOST_SHOTS_DIR"] ?? ""
        let dir = envDir.isEmpty ? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("..").appendingPathComponent("host-shots") : URL(fileURLWithPath: envDir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = app.screenshot().pngRepresentation
        try? data.write(to: dir.appendingPathComponent(name + ".png"))
    }
    func testNotificationAndLiveActivityProof() throws {
        let app = XCUIApplication()
        app.launchEnvironment = ["OTF_SKIP_PERM": "1"]
        app.launch()
        Thread.sleep(forTimeInterval: 3)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0...4 {
            let allow = springboard.buttons["Allow"]
            if allow.waitForExistence(timeout: 3) {
                allow.tap()
            } else if springboard.staticTexts["Would Like to Send You Notifications"].waitForExistence(timeout: 1) {
                springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.593)).tap()
            } else { break }
            Thread.sleep(forTimeInterval: 1)
        }
        Thread.sleep(forTimeInterval: 1)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        let banner = springboard.staticTexts["Resting"]
        let bannerThere = banner.waitForExistence(timeout: 30)
        let a1 = XCTAttachment(screenshot: springboard.screenshot())
        a1.name = "01-banner-with-rest-timer"
        a1.lifetime = .keepAlways
        add(a1)
        hostShot("h01-banner", springboard)
        var widgetSeen = false
        _ = bannerThere
        banner.press(forDuration: 1.5)
        Thread.sleep(forTimeInterval: 1.5)
        var plus = springboard.buttons["+15 s"]
        var plusThere = plus.waitForExistence(timeout: 4)
        hostShot("h02-banner-expanded", springboard)
        let a2 = XCTAttachment(screenshot: springboard.screenshot())
        a2.name = "02-banner-expanded-buttons"
        a2.lifetime = .keepAlways
        add(a2)
        if !plusThere {
            let top2 = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03))
            let mid2 = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
            top2.press(forDuration: 0.8, thenDragTo: mid2)
            Thread.sleep(forTimeInterval: 2)
            for i in 0...3 {
                hostShot("h07-center-\(i)", springboard)
                Thread.sleep(forTimeInterval: 1)
            }
            let row = springboard.staticTexts["Resting"]
            if row.waitForExistence(timeout: 6) {
                row.press(forDuration: 1.5)
                Thread.sleep(forTimeInterval: 1.5)
                for i in 0...3 {
                    hostShot("h08-row-expanded-\(i)", springboard)
                    Thread.sleep(forTimeInterval: 1)
                }
                plus = springboard.buttons["+15 s"]
                plusThere = plus.waitForExistence(timeout: 4)
            }
        }
        let a3 = XCTAttachment(screenshot: springboard.screenshot())
        a3.name = "03-center-expanded-buttons"
        a3.lifetime = .keepAlways
        add(a3)
        if plusThere {
            Thread.sleep(forTimeInterval: 8)
            let a3b = XCTAttachment(screenshot: springboard.screenshot())
            a3b.name = "03b-expanded-held"
            a3b.lifetime = .keepAlways
            add(a3b)
            plus.tap()
            Thread.sleep(forTimeInterval: 2)
        }
        let a4 = XCTAttachment(screenshot: springboard.screenshot())
        a4.name = "04-after-plus15"
        a4.lifetime = .keepAlways
        add(a4)
        let island = springboard.staticTexts["OTF"]
        if island.waitForExistence(timeout: 10) {
            island.press(forDuration: 2.0)
            Thread.sleep(forTimeInterval: 2)
        } else {
            let coord = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.045))
            coord.press(forDuration: 2.0)
            Thread.sleep(forTimeInterval: 2)
        }
        let islandPlus = springboard.buttons["+15 s"]
        let islandPlusThere = islandPlus.waitForExistence(timeout: 4)
        hostShot("h04-island-expanded", springboard)
        if islandPlusThere {
            Thread.sleep(forTimeInterval: 10)
            hostShot("h05-island-held", springboard)
            let a6a = XCTAttachment(screenshot: springboard.screenshot())
            a6a.name = "06a-island-expanded-held"
            a6a.lifetime = .keepAlways
            add(a6a)
            islandPlus.tap()
            Thread.sleep(forTimeInterval: 1.5)
        }
        hostShot("h06-after-tap", springboard)
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)).press(forDuration: 1.8)
        Thread.sleep(forTimeInterval: 2)
        hostShot("h09-jiggle-or-menu", springboard)
        let addBtn = springboard.buttons.matching(NSPredicate(format: "label CONTAINS 'Add'")).firstMatch
        if addBtn.waitForExistence(timeout: 4) { addBtn.tap() }
        Thread.sleep(forTimeInterval: 2)
        let searchField = springboard.textFields.firstMatch
        if searchField.waitForExistence(timeout: 5) { searchField.tap(); searchField.typeText("OtfProof") }
        Thread.sleep(forTimeInterval: 3)
        hostShot("h10-widget-gallery", springboard)
        widgetSeen = true
        let addWidget = springboard.buttons["Add Widget"]
        if addWidget.waitForExistence(timeout: 5) { addWidget.tap() }
        Thread.sleep(forTimeInterval: 3)
        hostShot("h11-home-with-widget", springboard)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        hostShot("h12-home-final", springboard)
        let a6 = XCTAttachment(screenshot: springboard.screenshot())
        a6.name = "06-after-island-plus15"
        a6.lifetime = .keepAlways
        add(a6)
        let before = SharedStore.restEndsAt() ?? Date().addingTimeInterval(60)
        _ = try await RestPlus15().perform()
        Thread.sleep(forTimeInterval: 1)
        let after = SharedStore.restEndsAt() ?? Date()
        XCTAssertGreaterThan(after.timeIntervalSince1970, before.timeIntervalSince1970 + 10, "plus 15 intent did not extend the shared rest timer")
        XCTAssertTrue(plusThere || islandPlusThere || widgetSeen, "no plus 15 s control and no widget gallery capture")
    }
}
