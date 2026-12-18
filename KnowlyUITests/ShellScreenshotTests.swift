import XCTest

/// UI preview screenshots (Fred chose CI simulator screenshots as the UI
/// preview method, 18 Dec 2026; no HTML prototype).
///
/// HONESTY LABEL: these run on an iOS 18.6 SIMULATOR (oldest runtime on the
/// CI image), iPhone 16 geometry. They are NOT physical iPhone 8 Plus /
/// iOS 16.7 validation, which remains outstanding until borrowed-Mac
/// device testing (docs/phase1/04-device-validation-checklist.md).
final class ShellScreenshotTests: XCTestCase {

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

    func testShellScreenshots() throws {
        let app = XCUIApplication()
        app.launch()

        // Home tab (Dashboard destination).
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 10))
        screenshot(app, name: "01-home-dashboard")

        for tab in ["Review", "Library", "Chat"] {
            app.tabBars.buttons[tab].tap()
            screenshot(app, name: "tab-\(tab.lowercased())")
        }

        // More presents the searchable grouped sheet (Option C).
        app.tabBars.buttons["More"].tap()
        XCTAssertTrue(app.navigationBars["More"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Courses"].waitForExistence(timeout: 5))
        screenshot(app, name: "05-more-sheet-grouped")
        app.collectionViews.firstMatch.swipeUp()
        _ = app.staticTexts["Achievements"].waitForExistence(timeout: 5)
        screenshot(app, name: "05b-more-sheet-account")

        // Search filters the grouped destinations.
        let searchField = app.searchFields.firstMatch
        if searchField.waitForExistence(timeout: 5) {
            searchField.tap()
            searchField.typeText("note")
            screenshot(app, name: "06-more-sheet-search-note")
        }
    }

    /// Phase 2: real backup-v2 screen (Settings > Backup and restore).
    func testBackupSettingsScreenshot() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["More"].waitForExistence(timeout: 10))
        app.tabBars.buttons["More"].tap()
        XCTAssertTrue(app.navigationBars["More"].waitForExistence(timeout: 10))
        let searchField = app.searchFields.firstMatch
        if searchField.waitForExistence(timeout: 5) {
            searchField.tap()
            searchField.typeText("settings")
        }
        let settings = app.staticTexts["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        // Identifier, not text: the section heading shares the title and
        // tapping it goes nowhere (Phase 2 screenshot failure).
        let backup = app.buttons["settings.backup"].firstMatch
        // LazyVStack (Phase 8): below-fold rows do not exist until
        // scrolled near, so scroll-search instead of one swipe.
        var swipes = 0
        while !(backup.exists && backup.isHittable) && swipes < 12 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(backup.exists && backup.isHittable)
        backup.tap()
        XCTAssertTrue(app.navigationBars["Backup and restore"].waitForExistence(timeout: 5))
        screenshot(app, name: "07-backup-settings")
        app.swipeUp()
        screenshot(app, name: "07b-backup-settings-recovery")
    }
}
