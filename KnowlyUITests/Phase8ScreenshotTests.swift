import XCTest

/// Phase 8 release-hardening screenshots: applied density / font
/// scale / high-contrast / colorblind-safe palettes (forced via
/// DEBUG launch arguments, seeded demo data only), privacy &
/// licences and release-readiness screens, dark-mode walk spot
/// checks. iOS 18.6 SIMULATOR, iPhone 16 geometry — NOT iPhone 8
/// Plus / iOS 16 device validation, which remains outstanding.
final class Phase8ScreenshotTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        Thread.sleep(forTimeInterval: 2.5)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func launchSeeded(extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-knowly-seed-phase3",
                                "-knowly-seed-phase4",
                                "-knowly-seed-phase5",
                                "-knowly-seed-phase6"] + extra
        app.launch()
        _ = app.tabBars.buttons["Home"].waitForExistence(timeout: 15)
        return app
    }

    private func openMore(_ app: XCUIApplication, _ title: String) {
        if !app.searchFields.firstMatch.exists {
            app.tabBars.buttons["More"].tap()
        }
        guard app.searchFields.firstMatch
            .waitForExistence(timeout: 5) else { return }
        let row = app.staticTexts[title].firstMatch
        var swipes = 0
        while !(row.exists && row.isHittable) && swipes < 3 {
            if app.collectionViews.firstMatch.exists {
                app.collectionViews.firstMatch.swipeUp()
            } else {
                app.swipeUp()
            }
            swipes += 1
        }
        if !(row.exists && row.isHittable) {
            let searchField = app.searchFields.firstMatch
            guard searchField.exists else { return }
            searchField.tap()
            if let value = searchField.value as? String,
               !value.isEmpty {
                searchField.typeText(
                    String(repeating: XCUIKeyboardKey.delete.rawValue,
                           count: value.count))
            }
            searchField.typeText(title + "\n")
        }
        if row.waitForExistence(timeout: 5), row.isHittable {
            row.tap()
        }
    }

    private func back(_ app: XCUIApplication) {
        let button = app.navigationBars.buttons.element(boundBy: 0)
        if button.waitForExistence(timeout: 5), button.isHittable {
            button.tap()
            Thread.sleep(forTimeInterval: 1)
        }
    }

    /// Slow swipe scroll: full-velocity swipeUp can jump a 56pt row
    /// from below-fold to under the sheet/tab chrome without ever
    /// being hittable between checks; coordinate drags did not
    /// scroll the sheet reliably in CI.
    private func scrollUpSmall(_ app: XCUIApplication) {
        app.swipeUp(velocity: .slow)
        Thread.sleep(forTimeInterval: 0.4)
    }

    private func openSettingsAboutRow(
        _ app: XCUIApplication, identifier: String) -> Bool {
        openMore(app, "Settings")
        XCTAssertTrue(app.navigationBars["Settings"]
            .waitForExistence(timeout: 10),
            "Settings must open from More")
        let row = app.buttons[identifier].firstMatch
        var swipes = 0
        while !(row.exists && row.isHittable) && swipes < 40 {
            scrollUpSmall(app)
            swipes += 1
        }
        guard row.exists, row.isHittable else { return false }
        row.tap()
        return true
    }

    func testReleaseScreens() throws {
        let app = launchSeeded()
        shot(app, "phase8-01-home")
        app.tabBars.buttons["Library"].tap()
        shot(app, "phase8-02-library-paginated")
        // Back to Home first: Library has its own search field, which
        // openMore would mistake for the More sheet's.
        app.tabBars.buttons["Home"].tap()
        Thread.sleep(forTimeInterval: 1)
        // Required destinations fail the test if they cannot open;
        // a silently skipped capture is not evidence (PR #10).
        XCTAssertTrue(openSettingsAboutRow(
            app, identifier: "settings.privacyLicences"),
            "Privacy & licences row must open")
        XCTAssertTrue(app.staticTexts["Your data"].firstMatch
            .waitForExistence(timeout: 10))
        shot(app, "phase8-03-privacy-licences")
        app.swipeUp()
        shot(app, "phase8-04-privacy-licences-lower")
        back(app)
        let readiness = app.buttons["settings.releaseReadiness"]
            .firstMatch
        var swipes = 0
        while !(readiness.exists && readiness.isHittable)
                && swipes < 40 {
            scrollUpSmall(app)
            swipes += 1
        }
        XCTAssertTrue(readiness.exists && readiness.isHittable,
                      "Release readiness row must open")
        readiness.tap()
        XCTAssertTrue(app.staticTexts["Verified in CI"].firstMatch
            .waitForExistence(timeout: 10))
        shot(app, "phase8-05-release-readiness")
        app.swipeUp()
        shot(app, "phase8-06-release-readiness-lower")
        back(app)
    }

    func testHighContrastAndColorblindPalettes() throws {
        let hc = launchSeeded(extra: ["-knowly-force-highcontrast"])
        shot(hc, "phase8-10-highcontrast-home")
        hc.tabBars.buttons["Library"].tap()
        shot(hc, "phase8-11-highcontrast-library")
        openMore(hc, "Settings")
        shot(hc, "phase8-12-highcontrast-settings")

        let cb = launchSeeded(extra: ["-knowly-force-colorblind"])
        shot(cb, "phase8-13-colorblind-home")
        cb.tabBars.buttons["Library"].tap()
        shot(cb, "phase8-14-colorblind-library")
        cb.tabBars.buttons["Review"].tap()
        shot(cb, "phase8-15-colorblind-review")

        let both = launchSeeded(extra: ["-knowly-force-highcontrast",
                                        "-knowly-force-colorblind",
                                        "-knowly-force-dark"])
        shot(both, "phase8-16-dark-highcontrast-colorblind-home")
        both.tabBars.buttons["Library"].tap()
        shot(both, "phase8-17-dark-highcontrast-colorblind-library")
    }

    func testDensityAndFontScale() throws {
        let compact = launchSeeded(extra: ["-knowly-force-compact"])
        openMore(compact, "Settings")
        shot(compact, "phase8-20-compact-settings")

        let spacious = launchSeeded(extra: ["-knowly-force-spacious",
                                            "-knowly-force-fontscale-large"])
        shot(spacious, "phase8-21-spacious-largefont-home")
        openMore(spacious, "Settings")
        shot(spacious, "phase8-22-spacious-largefont-settings")
        spacious.swipeUp()
        shot(spacious, "phase8-23-spacious-largefont-accessibility")
    }

    func testDarkModeWalk() throws {
        let app = launchSeeded(extra: ["-knowly-force-dark"])
        shot(app, "phase8-30-dark-home")
        app.tabBars.buttons["Review"].tap()
        shot(app, "phase8-31-dark-review")
        app.tabBars.buttons["Library"].tap()
        shot(app, "phase8-32-dark-library")
        app.tabBars.buttons["Chat"].tap()
        shot(app, "phase8-33-dark-chat")
        openMore(app, "Settings")
        shot(app, "phase8-34-dark-settings")
        app.swipeUp()
        shot(app, "phase8-35-dark-settings-accessibility")
    }
}
