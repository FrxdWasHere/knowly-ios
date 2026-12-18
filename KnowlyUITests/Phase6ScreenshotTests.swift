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
        // Scope the row query to the sheet's list: titles such as
        // "Focus Timer" also appear on the dashboard behind the
        // sheet, and an unscoped firstMatch can resolve to that
        // covered element, so the tap never pushes the destination.
        let list = app.collectionViews.firstMatch
        let row0 = list.staticTexts[title].firstMatch
        var swipes = 0
        while !(row0.exists && row0.isHittable) && swipes < 3 {
            list.swipeUp()
            Thread.sleep(forTimeInterval: 0.6)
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
        let row = list.staticTexts[title].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10),
                      "More row \(title) missing")
        var hittableWaits = 0
        while !row.isHittable && hittableWaits < 10 {
            Thread.sleep(forTimeInterval: 0.5)
            hittableWaits += 1
        }
        // Diagnostic run: "Focus Timer" is the last visible row,
        // clipped at the sheet's bottom edge; isHittable is true
        // but the tap point lands on the clipped edge and never
        // pushes. Scroll it clear of the bottom before tapping.
        var edgeSwipes = 0
        while row.exists
                && row.frame.maxY > app.frame.height - 160
                && edgeSwipes < 5 {
            list.swipeUp(velocity: .slow)
            Thread.sleep(forTimeInterval: 0.6)
            edgeSwipes += 1
        }
        row.tap()
    }

    /// Scroll-search with slow swipes: LazyVStack rows below the
    /// fold do not exist until scrolled near, and full-velocity
    /// swipes can jump them past the fold between checks.
    @discardableResult
    private func scrollSearch(_ app: XCUIApplication,
                              _ element: XCUIElement,
                              maxSwipes: Int = 25) -> Bool {
        var swipes = 0
        while !element.exists && swipes < maxSwipes {
            app.swipeUp(velocity: .slow)
            Thread.sleep(forTimeInterval: 0.4)
            swipes += 1
        }
        return element.exists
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
            .waitForExistence(timeout: 10), "Progress Analytics row")
        screenshot(app, name: "phase6-02-progress")
        app.staticTexts["Analytics"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Cards per day"]
            .waitForExistence(timeout: 10), "Analytics cards per day")
        screenshot(app, name: "phase6-03-analytics")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        XCTAssertTrue(scrollSearch(
            app, app.staticTexts["Achievements"].firstMatch),
            "Progress Achievements row")
        app.staticTexts["Achievements"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["First Deck"]
            .waitForExistence(timeout: 10), "Achievements First Deck")
        screenshot(app, name: "phase6-04-achievements")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        XCTAssertTrue(scrollSearch(
            app, app.staticTexts["Journal and mood"].firstMatch),
            "Progress Journal row")
        app.staticTexts["Journal and mood"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Cells review (demo seed)"]
            .waitForExistence(timeout: 10), "Journal seed entry")
        screenshot(app, name: "phase6-05-journal")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        XCTAssertTrue(scrollSearch(
            app, app.staticTexts["Timetable"].firstMatch),
            "Progress Timetable row")
        app.staticTexts["Timetable"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Add block"]
            .waitForExistence(timeout: 10), "Timetable Add block")
        screenshot(app, name: "phase6-06-timetable")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        XCTAssertTrue(scrollSearch(
            app, app.staticTexts["Gradebook"].firstMatch),
            "Progress Gradebook row")
        app.staticTexts["Gradebook"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Gradebook"]
            .waitForExistence(timeout: 10), "Gradebook screen")
        screenshot(app, name: "phase6-07-gradebook")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        closeMore(app)

        openMore(app, "Prompt Forge")
        XCTAssertTrue(app.navigationBars["Prompt Forge"]
            .waitForExistence(timeout: 10), "Prompt Forge screen")
        XCTAssertTrue(scrollSearch(app, app.buttons["forge.copy"]
            .firstMatch), "Prompt Forge copy button")
        screenshot(app, name: "phase6-08-prompt-forge")
        closeMore(app)

        openMore(app, "Print Studio")
        XCTAssertTrue(app.navigationBars["Print studio"]
            .waitForExistence(timeout: 10), "Print Studio screen")
        XCTAssertTrue(scrollSearch(app, app.buttons["print.exportPDF"]
            .firstMatch), "Print Studio export button")
        screenshot(app, name: "phase6-09-print-studio")
        closeMore(app)

        // Return to Home first so openMore cannot mistake another
        // screen's search field for the More sheet's, and retry the
        // navigation once if the push did not land.
        app.tabBars.buttons["Home"].tap()
        Thread.sleep(forTimeInterval: 1)
        openMore(app, "Focus Timer")
        if !app.navigationBars["Focus timer"]
            .waitForExistence(timeout: 5) {
            openMore(app, "Focus Timer")
        }
        let focusNav = app.navigationBars["Focus timer"]
            .waitForExistence(timeout: 10)
        XCTAssertTrue(focusNav,
            "Focus Timer screen navbars="
            + app.navigationBars.allElementsBoundByIndex
                .map(\.label).joined(separator: "|")
            + " texts="
            + app.staticTexts.allElementsBoundByIndex.prefix(25)
                .map(\.label).joined(separator: "|"))
        XCTAssertTrue(scrollSearch(app, app.buttons["focus.toggle"]
            .firstMatch), "Focus Timer Start")
        screenshot(app, name: "phase6-10-focus")
        closeMore(app)

        openMore(app, "Settings")
        XCTAssertTrue(app.navigationBars["Settings"]
            .waitForExistence(timeout: 10), "Settings screen")
        // LazyVStack (Phase 8): scroll-search until the section
        // materialises instead of assuming one swipe is enough.
        var potatoSwipes = 0
        while !app.staticTexts["Potato Mode"].firstMatch.exists
                && potatoSwipes < 30 {
            // Slow swipes: full velocity can jump the section from
            // below-fold to above-fold between existence checks.
            app.swipeUp(velocity: .slow)
            Thread.sleep(forTimeInterval: 0.4)
            potatoSwipes += 1
        }
        XCTAssertTrue(app.staticTexts["Potato Mode"]
            .waitForExistence(timeout: 10), "Settings Potato Mode")
        screenshot(app, name: "phase6-11-settings")
    }
}
