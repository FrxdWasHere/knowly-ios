import XCTest

/// Fred's all-screens gallery (18 Dec 2026): every built screen,
/// including signed-out landing/onboarding and sign-in, with a few
/// seconds' settle after each tap before the screenshot so
/// animations and the dot-grid texture finish. iOS 18.6 SIMULATOR,
/// iPhone 16 geometry — NOT iPhone 8 Plus / iOS 16 device
/// validation. Class name sorts last so quiz submission here cannot
/// disturb the Phase 3 queue counts earlier tests assert.
/// Demo data is the labelled seed data only.
final class ZAllScreensScreenshotTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    /// Tap, then wait a few seconds, then capture (Fred's rule).
    private func shot(_ app: XCUIApplication, _ name: String) {
        Thread.sleep(forTimeInterval: 2.5)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @discardableResult
    private func tapButton(_ app: XCUIApplication, _ label: String,
                           timeout: TimeInterval = 3) -> Bool {
        let button = app.buttons[label].firstMatch
        guard button.waitForExistence(timeout: timeout) else {
            return false
        }
        if !button.isHittable {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
        }
        guard button.isHittable else { return false }
        button.tap()
        return true
    }

    @discardableResult
    private func tapText(_ app: XCUIApplication, _ label: String,
                         timeout: TimeInterval = 3) -> Bool {
        let text = app.staticTexts[label].firstMatch
        guard text.waitForExistence(timeout: timeout) else {
            return false
        }
        if !text.isHittable {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
        }
        guard text.isHittable else { return false }
        text.tap()
        return true
    }

    private func back(_ app: XCUIApplication) {
        let button = app.navigationBars.buttons.element(boundBy: 0)
        if button.waitForExistence(timeout: 5), button.isHittable {
            button.tap()
            Thread.sleep(forTimeInterval: 1)
        }
    }

    private func closeMore(_ app: XCUIApplication) {
        back(app)
        let done = app.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 5), done.isHittable {
            done.tap()
        }
        _ = app.tabBars.buttons["More"].waitForExistence(timeout: 5)
    }

    /// Open a More destination by search (proven in Phase 6 tests).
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

    // MARK: Onboarding / sign-in / account

    func testOnboardingAndSignIn() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-knowly-show-landing"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Knowly"].firstMatch
            .waitForExistence(timeout: 10))
        shot(app, "all-01-landing-onboarding")
        app.swipeUp()
        shot(app, "all-02-landing-lower")
        if tapButton(app, "Sign in") || tapText(app, "Sign in") {
            _ = app.staticTexts["Optional. Studying never needs an account."]
                .waitForExistence(timeout: 10)
            shot(app, "all-03-sign-in")
            app.swipeUp()
            shot(app, "all-04-account-sync")
        }
    }

    // MARK: Tabs, social, chat

    func testATabsAndSocial() throws {
        let app = launchSeeded()
        shot(app, "all-10-home")
        app.swipeUp()
        shot(app, "all-11-home-lower")
        app.tabBars.buttons["Review"].tap()
        shot(app, "all-12-review")
        app.tabBars.buttons["Library"].tap()
        shot(app, "all-13-library-decks")
        app.tabBars.buttons["Chat"].tap()
        shot(app, "all-14-chat-friends")
        for (label, name) in [("Feed", "all-15-social-feed"),
                              ("Rooms", "all-16-social-rooms"),
                              ("Duels", "all-17-social-duels"),
                              ("Leagues", "all-18-social-leagues"),
                              ("Friends", "all-19-social-friends")] {
            if tapButton(app, label) { shot(app, name) }
        }
        if tapText(app, "Alex (demo)") {
            shot(app, "all-20-chat-thread")
            back(app)
        }
        // More sheet: grouped, scrolled, searched.
        app.tabBars.buttons["More"].tap()
        _ = app.navigationBars["More"].waitForExistence(timeout: 10)
        shot(app, "all-21-more-grouped")
        app.collectionViews.firstMatch.swipeUp()
        shot(app, "all-22-more-account-group")
        let searchField = app.searchFields.firstMatch
        if searchField.waitForExistence(timeout: 5) {
            searchField.tap()
            searchField.typeText("note")
            shot(app, "all-23-more-search")
        }
        if app.buttons["Done"].firstMatch.exists {
            app.buttons["Done"].firstMatch.tap()
        }
    }

    // MARK: Learning: deck, editor, study, quiz, review

    func testLearningScreens() throws {
        let app = launchSeeded()
        app.tabBars.buttons["Library"].tap()
        let deck = app.staticTexts["Biology 101 (demo seed)"].firstMatch
        XCTAssertTrue(deck.waitForExistence(timeout: 10))
        // New-deck editor sheet.
        if tapButton(app, "Add to library") {
            shot(app, "all-30-deck-editor-new")
            _ = tapButton(app, "Cancel")
        }
        deck.tap()
        _ = app.staticTexts["Questions"].waitForExistence(timeout: 10)
        shot(app, "all-31-deck-detail")
        app.swipeUp()
        shot(app, "all-32-deck-questions")
        // Add-question editor (scroll until reachable).
        var tries = 0
        while !app.buttons["Add question"].firstMatch.isHittable
                && tries < 4 {
            app.swipeUp()
            tries += 1
        }
        if tapButton(app, "Add question") {
            shot(app, "all-33-question-editor")
            _ = tapButton(app, "Cancel")
        }
        // Study session + revealed answer.
        app.swipeDown()
        app.swipeDown()
        if tapButton(app, "Study") {
            shot(app, "all-34-study")
            if tapButton(app, "Show answer") {
                shot(app, "all-35-study-answer")
            }
            _ = tapButton(app, "Close")
            _ = tapButton(app, "End session")
        }
        // Quiz setup, session, grid, review, results.
        if tapButton(app, "Quiz") {
            shot(app, "all-36-quiz-setup")
            var swipes = 0
            while !app.buttons["Start quiz"].firstMatch.isHittable
                    && swipes < 5 {
                app.swipeUp()
                swipes += 1
            }
            if tapButton(app, "Start quiz") {
                shot(app, "all-37-quiz-session")
                if tapButton(app, "Questions") {
                    shot(app, "all-38-quiz-grid")
                    _ = tapButton(app, "Done")
                }
                var guardCount = 0
                while app.buttons["Next"].firstMatch.exists
                        && app.buttons["Next"].firstMatch.isHittable
                        && guardCount < 15 {
                    app.buttons["Next"].firstMatch.tap()
                    Thread.sleep(forTimeInterval: 0.6)
                    guardCount += 1
                }
                if tapButton(app, "Review answers") {
                    shot(app, "all-39-quiz-review")
                    if tapButton(app, "Submit quiz") {
                        Thread.sleep(forTimeInterval: 1)
                        // Confirmation dialog reuses the label.
                        let confirms = app.buttons.matching(
                            NSPredicate(format: "label == %@",
                                        "Submit quiz"))
                        let confirm = confirms.element(
                            boundBy: max(0, confirms.count - 1))
                        if confirm.exists, confirm.isHittable {
                            confirm.tap()
                        }
                        shot(app, "all-40-quiz-results")
                        app.swipeUp()
                        shot(app, "all-41-quiz-results-lower")
                        _ = tapButton(app, "Done")
                    }
                }
            } else {
                _ = tapButton(app, "Cancel")
            }
        }
        // Review queue, weak spots, leeches, cram.
        app.tabBars.buttons["Review"].tap()
        shot(app, "all-42-review-queue")
        app.swipeUp()
        if tapButton(app, "Weak spots") {
            shot(app, "all-43-weak-spots")
        }
        if tapButton(app, "Leeches") {
            shot(app, "all-44-leeches")
        }
        app.swipeDown()
        app.swipeDown()
        if tapButton(app, "Cram mode") {
            shot(app, "all-45-cram")
            _ = tapButton(app, "Cancel")
            _ = tapButton(app, "Close")
        }
    }

    // MARK: Courses, modules, cheat sheets, notebooks

    func testCoursesAndNotebooks() throws {
        let app = launchSeeded()
        openMore(app, "Courses")
        shot(app, "all-50-courses")
        if tapText(app, "🧬 Biology foundations (demo seed)") {
            shot(app, "all-51-course-detail")
            if tapText(app, "Inside the cell") {
                shot(app, "all-52-lesson-blocks")
                for index in 2...5 {
                    app.swipeUp()
                    shot(app, "all-5\(index + 1)-lesson-blocks-\(index)")
                }
                if tapButton(app, "Course contents") {
                    shot(app, "all-58-contents-sheet")
                    _ = tapButton(app, "Done")
                }
                back(app)
            }
            back(app)
        }
        closeMore(app)

        openMore(app, "Modules")
        shot(app, "all-60-modules")
        if tapText(app, "🔬 Cell structure (demo seed)") {
            shot(app, "all-61-module-reader")
            app.swipeUp()
            shot(app, "all-62-module-reader-lower")
            back(app)
        }
        closeMore(app)

        openMore(app, "Cheat Sheets")
        shot(app, "all-63-cheat-sheets")
        let sheet = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@",
                        "Trig identities (demo seed)")).firstMatch
        if sheet.waitForExistence(timeout: 10), sheet.isHittable {
            sheet.tap()
            shot(app, "all-64-cheat-sheet-paper")
            back(app)
        }
        closeMore(app)

        openMore(app, "Notebooks")
        shot(app, "all-65-notebooks")
        if tapText(app, "🔬 Biology notes (demo seed)") {
            shot(app, "all-66-notebook-sections-pages")
            let pageOne = app.buttons.matching(
                NSPredicate(format: "label BEGINSWITH %@",
                            "Page 1")).firstMatch
            if pageOne.waitForExistence(timeout: 10),
               pageOne.isHittable {
                pageOne.tap()
                shot(app, "all-67-page-editor")
                if tapButton(app, "Highlighter") {
                    shot(app, "all-68-editor-highlighter")
                }
                if tapButton(app, "Eraser") {
                    shot(app, "all-69-editor-eraser")
                }
                if tapButton(app, "Insert element") {
                    shot(app, "all-70-editor-insert-menu")
                    app.tap()
                }
                if tapButton(app, "Page options") {
                    if tapButton(app, "Paper…") {
                        shot(app, "all-71-notebook-paper")
                        _ = tapButton(app, "Done")
                    }
                }
                if tapButton(app, "Page options") {
                    if tapButton(app, "Objects on page…") {
                        shot(app, "all-72-notebook-objects")
                        _ = tapButton(app, "Done")
                    }
                }
                back(app)
            }
            if tapButton(app, "Notebook options") {
                if tapButton(app, "Study text…") {
                    shot(app, "all-73-notebook-study-text")
                    _ = tapButton(app, "Done")
                }
            }
            back(app)
        }
        if tapButton(app, "Search inside notebooks") {
            let field = app.searchFields.firstMatch
            if field.waitForExistence(timeout: 5) {
                field.tap()
                field.typeText("Photosynthesis")
            }
            shot(app, "all-74-notebook-search")
        }
        closeMore(app)
    }

    // MARK: Productivity, forge, print, settings, account

    func testProductivityAndSettings() throws {
        let app = launchSeeded()
        openMore(app, "Progress")
        shot(app, "all-80-progress")
        for (title, name) in [
            ("Analytics", "all-81-analytics"),
            ("Achievements", "all-82-achievements"),
            ("Study history", "all-83-history"),
            ("Journal and mood", "all-84-journal"),
            ("Timetable", "all-85-timetable"),
            ("Goals", "all-86-goals"),
            ("Gradebook", "all-87-gradebook"),
            ("Question bank", "all-88-question-bank"),
            ("Bookmarks and notes", "all-89-bookmarks"),
        ] {
            let row = app.buttons["progress.\(title)"].firstMatch
            var swipes = 0
            while !(row.exists && row.isHittable) && swipes < 3 {
                app.swipeUp()
                swipes += 1
            }
            if row.exists, row.isHittable {
                row.tap()
                shot(app, name)
                back(app)
            }
        }
        closeMore(app)

        openMore(app, "Focus Timer")
        shot(app, "all-90-focus")
        if tapButton(app, "Start") {
            shot(app, "all-91-focus-running")
            _ = tapButton(app, "Pause")
        }
        closeMore(app)

        openMore(app, "Prompt Forge")
        shot(app, "all-92-prompt-forge")
        app.swipeUp()
        shot(app, "all-93-prompt-forge-lower")
        app.swipeUp()
        shot(app, "all-94-prompt-forge-import")
        closeMore(app)

        openMore(app, "Print Studio")
        shot(app, "all-95-print-studio")
        app.swipeUp()
        shot(app, "all-96-print-studio-lower")
        app.swipeUp()
        shot(app, "all-97-print-studio-options")
        closeMore(app)

        openMore(app, "Friends")
        shot(app, "all-98-friends")
        closeMore(app)
        openMore(app, "Study Rooms")
        shot(app, "all-99-study-rooms")
        closeMore(app)
        openMore(app, "Profile")
        shot(app, "all-100-profile-sign-in")
        app.swipeUp()
        shot(app, "all-101-profile-sync")
        closeMore(app)
        openMore(app, "Achievements")
        shot(app, "all-102-achievements-more")
        closeMore(app)

        openMore(app, "Settings")
        shot(app, "all-103-settings")
        app.swipeUp()
        shot(app, "all-104-settings-accessibility")
        app.swipeUp()
        shot(app, "all-105-settings-study")
        let backup = app.buttons["settings.backup"].firstMatch
        var swipes = 0
        while !(backup.exists && backup.isHittable) && swipes < 12 {
            app.swipeUp()
            swipes += 1
        }
        if backup.exists, backup.isHittable {
            backup.tap()
            shot(app, "all-106-backup")
            app.swipeUp()
            shot(app, "all-107-backup-recovery")
            back(app)
        }
        let restore = app.buttons["settings.restorePoints"].firstMatch
        if restore.exists, restore.isHittable {
            restore.tap()
            shot(app, "all-108-restore-points")
            back(app)
        }
        app.swipeUp()
        shot(app, "all-109-settings-account-about")
        closeMore(app)
    }

    // MARK: Dark mode + Potato variants

    func testDarkModeScreens() throws {
        let app = launchSeeded(extra: ["-knowly-force-dark"])
        shot(app, "all-110-dark-home")
        app.tabBars.buttons["Review"].tap()
        shot(app, "all-111-dark-review")
        app.tabBars.buttons["Library"].tap()
        shot(app, "all-112-dark-library")
        app.tabBars.buttons["Chat"].tap()
        shot(app, "all-113-dark-chat")
        openMore(app, "Cheat Sheets")
        let sheet = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@",
                        "Trig identities (demo seed)")).firstMatch
        if sheet.waitForExistence(timeout: 10), sheet.isHittable {
            sheet.tap()
            // Papers render light paper regardless of mode.
            shot(app, "all-114-dark-cheat-paper-light")
            back(app)
        }
        closeMore(app)
        openMore(app, "Settings")
        shot(app, "all-115-dark-settings")
        closeMore(app)
        openMore(app, "Profile")
        shot(app, "all-116-dark-sign-in")
        closeMore(app)
    }

    func testPotatoModeScreens() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-knowly-show-landing",
                                "-knowly-force-potato"]
        app.launch()
        _ = app.staticTexts["Knowly"].firstMatch
            .waitForExistence(timeout: 10)
        shot(app, "all-120-potato-landing")

        let seeded = launchSeeded(extra: ["-knowly-force-potato"])
        shot(seeded, "all-121-potato-home")
        seeded.tabBars.buttons["Library"].tap()
        shot(seeded, "all-122-potato-library")
        openMore(seeded, "Settings")
        shot(seeded, "all-123-potato-settings")
        closeMore(seeded)
    }
}
