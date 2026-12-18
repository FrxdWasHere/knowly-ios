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
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func openMore(_ app: XCUIApplication, _ title: String) {
        app.tabBars.buttons["More"].tap()
        XCTAssertTrue(app.navigationBars["More"]
            .waitForExistence(timeout: 10))
        // Lower rows sit under the sheet detent and are not
        // hittable; search filters the destination to the top
        // (Phase 2 pattern).
        // Scroll the sheet list first (collection view, not the
        // app: app-level swipes drag the sheet detent instead).
        let row0 = app.staticTexts[title].firstMatch
        var swipes = 0
        while !(row0.exists && row0.isHittable) && swipes < 3 {
            app.collectionViews.firstMatch.swipeUp()
            swipes += 1
        }
        if !(row0.exists && row0.isHittable) {
            let searchField = app.searchFields.firstMatch
            if searchField.waitForExistence(timeout: 5) {
                searchField.tap()
                searchField.typeText(title + "\n")
            }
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
        // Back out of Progress to the tab bar.
        app.navigationBars.buttons.element(boundBy: 0).tap()

        openMore(app, "Prompt Forge")
        XCTAssertTrue(app.navigationBars["Prompt Forge"]
            .waitForExistence(timeout: 10))
        app.swipeUp()
        app.swipeUp()
        XCTAssertTrue(app.buttons["forge.copy"]
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase6-08-prompt-forge")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        openMore(app, "Print Studio")
        XCTAssertTrue(app.navigationBars["Print Studio"]
            .waitForExistence(timeout: 10))
        app.swipeUp()
        XCTAssertTrue(app.buttons["print.exportPDF"]
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase6-09-print-studio")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        openMore(app, "Focus Timer")
        XCTAssertTrue(app.buttons["Start"]
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase6-10-focus")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        openMore(app, "Settings")
        XCTAssertTrue(app.navigationBars["Settings"]
            .waitForExistence(timeout: 10))
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["Potato Mode"]
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase6-11-settings")
    }
}
