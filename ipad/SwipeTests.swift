import XCTest

final class SwipeTests: XCTestCase {
    func testSidebarThumbnails() {
        let app = XCUIApplication(bundleIdentifier: "org.crexx.crxview.ipadtest")
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["--preview-pages.pdf"]
        app.launch()
        let chapter = app.staticTexts["Next chapter"]
        XCTAssertTrue(chapter.waitForExistence(timeout: 10))
        chapter.tap()
        let range = app.staticTexts["pageRange"]
        XCTAssertEqual(range.label, "2 / 2")
        app.buttons["Thumbnails"].tap()
        let first = app.descendants(matching: .any)["thumbnail-0"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        first.tap()
        XCTAssertEqual(range.label, "1 / 2")
        app.buttons["Contents"].tap()
        XCTAssertTrue(chapter.waitForExistence(timeout: 5))

        app.launchArguments = ["--preview-single.djv"]
        app.launch()
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Contents"].exists)
        XCTAssertFalse(app.buttons["Thumbnails"].exists)
    }

    func testDjVuStart() {
        let app = XCUIApplication(bundleIdentifier: "org.crexx.crxview.ipadtest")
        let device = XCUIDevice.shared
        defer { device.orientation = .portrait }
        app.launchArguments = ["--preview-bundle.djvu"]
        app.launch()
        let range = app.staticTexts["pageRange"]
        XCTAssertTrue(range.waitForExistence(timeout: 8))
        app.buttons["Settings"].tap()
        app.buttons["Open DjVu on Page 2"].tap()
        app.launch()
        XCTAssertTrue(range.waitForExistence(timeout: 8))
        XCTAssertEqual(range.label, "2 / 2")
        device.orientation = .landscapeLeft
        XCTAssertEqual(range.label, "2 / 2")
        app.buttons["Previous"].tap()
        XCTAssertEqual(range.label, "1 / 2")
        app.buttons["Next"].tap()
        XCTAssertEqual(range.label, "2 / 2")
        app.launchArguments = ["--preview-single.djv"]
        app.launch()
        XCTAssertTrue(range.waitForExistence(timeout: 8))
        XCTAssertEqual(range.label, "1 / 1")
        app.buttons["Settings"].tap()
        app.buttons["Open DjVu on Page 2"].tap()
    }

    func testSpreads() {
        let app = XCUIApplication(bundleIdentifier: "org.crexx.crxview.ipadtest")
        let device = XCUIDevice.shared
        defer { device.orientation = .portrait }
        for file in ["pages.pdf", "bundle.djvu"] {
            device.orientation = .portrait
            app.launchArguments = ["--preview-" + file, "-pageAppearance", "Dark", "-pageCurl", "YES"]
            app.launch()
            let range = app.staticTexts["pageRange"]
            XCTAssertTrue(range.waitForExistence(timeout: 8))
            XCTAssertEqual(range.label, "1 / 2")
            let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.55))
            let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.55))
            right.tap()
            XCTAssertEqual(range.label, "2 / 2")
            left.tap()
            XCTAssertEqual(range.label, "1 / 2")
            app.buttons["Next"].tap()
            XCTAssertEqual(range.label, "2 / 2")
            device.orientation = .landscapeLeft
            XCTAssertEqual(range.label, "1–2 / 2")
            XCTAssertFalse(app.buttons["Next"].isEnabled)
            XCTAssertFalse(app.buttons["Previous"].isEnabled)
            let spread = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            spread.name = file + "-landscape"
            spread.lifetime = .keepAlways
            add(spread)
            let format = file.hasSuffix("pdf") ? "PDF" : "DjVu"
            app.buttons["Settings"].tap()
            app.buttons[format].tap()
            XCTAssertEqual(range.label, "2 / 2")
            app.buttons["Settings"].tap()
            app.buttons[format].tap()
            XCTAssertEqual(range.label, "1–2 / 2")
            device.orientation = .portrait
            XCTAssertEqual(range.label, "2 / 2")
        }
    }

    func testAppearance() {
        let app = XCUIApplication(bundleIdentifier: "org.crexx.crxview.ipadtest")
        app.launch()
        let menu = app.buttons["Settings"]
        for mode in ["Dark", "Dark Interface, Light Pages", "Light", "Automatic"] {
            XCTAssertTrue(menu.waitForExistence(timeout: 8))
            menu.tap()
            app.buttons[mode].tap()
            app.launch()
            XCTAssertTrue(menu.waitForExistence(timeout: 8))
            menu.tap()
            XCTAssertTrue(app.buttons[mode].isSelected)
            app.buttons[mode].tap()
        }
    }

    func testScrollBeforeTurn() {
        let app = XCUIApplication(bundleIdentifier: "org.crexx.crxview.ipadtest")
        app.launch()
        let first = app.staticTexts["TOPIC 1 OF 11"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        for _ in 0..<4 {
            app.buttons["Size"].tap()
            app.buttons["Larger"].tap()
        }
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.25))
        let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.8))
        bottom.press(forDuration: 0.01, thenDragTo: top, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(first.exists)
        XCTAssertFalse(first.isHittable)
        bottom.press(forDuration: 0.01, thenDragTo: top, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(app.staticTexts["TOPIC 2 OF 11"].waitForExistence(timeout: 4))
    }

    func testSidebarAfterTurn() {
        let app = XCUIApplication(bundleIdentifier: "org.crexx.crxview.ipadtest")
        app.launch()
        XCTAssertTrue(app.staticTexts["TOPIC 1 OF 11"].waitForExistence(timeout: 10))
        app.buttons["Next"].tap()
        XCTAssertTrue(app.staticTexts["TOPIC 2 OF 11"].waitForExistence(timeout: 4))
        app.staticTexts["PDF and DjVu scans"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["TOPIC 3 OF 11"].waitForExistence(timeout: 4))
        app.buttons["Previous"].tap()
        XCTAssertTrue(app.staticTexts["TOPIC 2 OF 11"].waitForExistence(timeout: 4))
    }

    func testTurns() {
        let app = XCUIApplication(bundleIdentifier: "org.crexx.crxview.ipadtest")
        app.launch()
        let first = app.staticTexts["TOPIC 1 OF 11"]
        let second = app.staticTexts["TOPIC 2 OF 11"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.48, dy: 0.45))
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.45))
        left.tap()
        XCTAssertTrue(first.exists)
        right.tap()
        XCTAssertTrue(second.waitForExistence(timeout: 4))
        left.tap()
        XCTAssertTrue(first.waitForExistence(timeout: 4))
        left.press(forDuration: 0.01, thenDragTo: right, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(first.exists)
        right.press(forDuration: 0.01, thenDragTo: left, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(second.waitForExistence(timeout: 4))
        left.press(forDuration: 0.01, thenDragTo: right, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(first.waitForExistence(timeout: 4))
        let lower = right.withOffset(CGVector(dx: 0, dy: 300))
        lower.press(forDuration: 0.01, thenDragTo: right, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(second.waitForExistence(timeout: 4))
        right.press(forDuration: 0.01, thenDragTo: lower, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(first.waitForExistence(timeout: 4))
    }
}
