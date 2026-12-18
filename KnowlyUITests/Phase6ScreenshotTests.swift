import XCTest

/// Phase 6 screenshots on the iOS 18.6 simulator (NOT iPhone 8 Plus /
/// iOS 16 device validation). Labelled demo data seeded through
/// -knowly-seed-phase3 (deck) + -knowly-seed-phase6 (progress,
/// journal, timetable) only when the library is empty.
final class Phase6ScreenshotTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func screenshot(_ app: XCUIApplication, name: String) {
        // Fred: a few seconds between pressing a button and
        // screenshotting, so animations/texture settle.
        Thread.sleep(forTimeInterval: 2.5)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Destinations push inside the More sheet; back once returns
    /// to the sheet root, Done dismisses it to the tab bar.
    private func closeMore(_ app: XCUIApplication) {
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let done = app.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 5) {
            done.tap()
        }
        _ = app.tabBars.buttons["More"].waitForExistence(timeout: 5)
    }

    private func openMore(_ app: XCUIApplication, _ title: String) {
        // Sheet may already be open (search text retained).
        if !app.searchFields.firstMatch.exists {
            app.tabBars.buttons["More"].tap()
        }
        XCTAssertTrue(app.searchFields.firstMatch
            .waitForExistence(timeout: 10), "More sheet missing")
        let row0 = app.staticTexts[title].firstMatch
        var swipes = 0
        while !(row0.exists && row0.isHittable) && swipes < 3 {
            app.collectionViews.firstMatch.swipeUp()
            swipes += 1
        }
        if !(row0.exists && row0.isHittable) {
            let searchField = app.searchFields.firstMatch
            searchField.tap()
            // Clear any retained search text first.
            if let value = searchField.value as? String,
               !value.isEmpty {
                searchField.typeText(
                    String(repeating: XCUIKeyboardKey.delete.rawValue,
                           count: value.count))
            }
            searchField.typeText(title + "\n")
        }
        let row = app.staticTexts[title].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10),
                      "More row \(title) missing")
        row.tap()
    }

    func testPhase6Screenshots() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-knowly-seed-phase3",
                                "-knowly-seed-phase6"]
        app.launch()

        // Dashboard: level/streak/goal hero over real counts.
        XCTAssertTrue(app.staticTexts["Level 3"]
            .waitForExistence(timeout: 15)
            || app.navigationBars["Home"].waitForExistence(timeout: 5))
        screenshot(app, name: "phase6-01-dashboard")

        openMore(app, "Progress")
        XCTAssertTrue(app.staticTexts["Analytics"]
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase6-02-progress")
        app.staticTexts["Analytics"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Cards per day"]
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase6-03-analytics")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.staticTexts["Achievements"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["First Deck"]
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase6-04-achievements")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.staticTexts["Journal and mood"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Cells review (demo seed)"]
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase6-05-journal")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.staticTexts["Timetable"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Add block"]
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase6-06-timetable")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.staticTexts["Gradebook"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Gradebook"]
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase6-07-gradebook")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        closeMore(app)

        openMore(app, "Prompt Forge")
        XCTAssertTrue(app.navigationBars["Prompt Forge"]
            .waitForExistence(timeout: 10))
        app.swipeUp()
        app.swipeUp()
        XCTAssertTrue(app.buttons["forge.copy"]
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase6-08-prompt-forge")
        closeMore(app)

        openMore(app, "Print Studio")
        XCTAssertTrue(app.navigationBars["Print studio"]
            .waitForExistence(timeout: 10))
        app.swipeUp()
        XCTAssertTrue(app.buttons["print.exportPDF"]
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase6-09-print-studio")
        closeMore(app)

        openMore(app, "Focus Timer")
        XCTAssertTrue(app.buttons["Start"]
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase6-10-focus")
        closeMore(app)

        openMore(app, "Settings")
        XCTAssertTrue(app.navigationBars["Settings"]
            .waitForExistence(timeout: 10))
        // LazyVStack (Phase 8): scroll-search until the section
        // materialises instead of assuming one swipe is enough.
        var potatoSwipes = 0
        while !app.staticTexts["Potato Mode"].firstMatch.exists
                && potatoSwipes < 30 {
            // Small drags: a full swipe can jump the section from
            // below-fold to above-fold between existence checks.
            let start = app.coordinate(
                withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
            let end = app.coordinate(
                withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
            start.press(forDuration: 0.05, thenDragTo: end)
            Thread.sleep(forTimeInterval: 0.4)
            potatoSwipes += 1
        }
        XCTAssertTrue(app.staticTexts["Potato Mode"]
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase6-11-settings")
    }
}
