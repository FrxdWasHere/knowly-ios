import XCTest

/// Phase 4 screenshots on the iOS 18.6 simulator (NOT iPhone 8 Plus /
/// iOS 16 device validation). Labelled demo course/module/cheat sheet
/// seeded through -knowly-seed-phase4 only when the library is empty;
/// the seed lesson contains every one of the 17 block types.
final class Phase4ScreenshotTests: XCTestCase {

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

    func testPhase4Screenshots() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-knowly-seed-phase4"]
        app.launch()

        XCTAssertTrue(app.tabBars.buttons["Library"]
            .waitForExistence(timeout: 10))
        app.tabBars.buttons["Library"].tap()

        // Courses segment (Library = Deck Library / Modules / Courses).
        let coursesSegment = app.buttons["Courses"].firstMatch
        XCTAssertTrue(coursesSegment.waitForExistence(timeout: 10))
        coursesSegment.tap()
        let course = app.staticTexts["🧬 Biology foundations (demo seed)"]
            .firstMatch
        XCTAssertTrue(course.waitForExistence(timeout: 10))
        screenshot(app, name: "phase4-01-courses")
        course.tap()

        XCTAssertTrue(app.staticTexts["Module 1 · Cells"]
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase4-02-course-detail")

        let lesson = app.staticTexts["Inside the cell"].firstMatch
        XCTAssertTrue(lesson.waitForExistence(timeout: 10))
        lesson.tap()
        XCTAssertTrue(app.staticTexts["Cells"].firstMatch
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase4-03-lesson-blocks")
        app.swipeUp()
        screenshot(app, name: "phase4-04-lesson-blocks-2")
        app.swipeUp()
        screenshot(app, name: "phase4-05-lesson-blocks-3")
        app.swipeUp()
        app.swipeUp()
        screenshot(app, name: "phase4-06-lesson-blocks-4")

        // Contents sheet (Option C toolbar, not a second bar).
        let contents = app.buttons["Course contents"].firstMatch
        if contents.waitForExistence(timeout: 5) {
            contents.tap()
            XCTAssertTrue(app.navigationBars["Course contents"]
                .waitForExistence(timeout: 10))
            screenshot(app, name: "phase4-07-contents-sheet")
            app.buttons["Done"].firstMatch.tap()
        }

        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Modules segment.
        let modulesSegment = app.buttons["Modules"].firstMatch
        XCTAssertTrue(modulesSegment.waitForExistence(timeout: 10))
        modulesSegment.tap()
        let module = app.staticTexts["🔬 Cell structure (demo seed)"]
            .firstMatch
        XCTAssertTrue(module.waitForExistence(timeout: 10))
        screenshot(app, name: "phase4-08-modules")
        module.tap()
        XCTAssertTrue(app.staticTexts["Cells"].firstMatch
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase4-09-module-reader")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Cheat sheets via More sheet.
        app.tabBars.buttons["More"].tap()
        let cheatSheets = app.staticTexts["Cheat Sheets"].firstMatch
        XCTAssertTrue(cheatSheets.waitForExistence(timeout: 10))
        cheatSheets.tap()
        let sheet = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@",
                        "Trig identities (demo seed)")).firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))
        screenshot(app, name: "phase4-10-cheat-sheets")
        sheet.tap()
        XCTAssertTrue(app.staticTexts["Pythagorean"]
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase4-11-cheat-sheet-paper")
    }
}
