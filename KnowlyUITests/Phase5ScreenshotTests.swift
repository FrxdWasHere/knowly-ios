import XCTest

/// Phase 5 screenshots on the iOS 18.6 simulator (NOT iPhone 8 Plus /
/// iOS 16 device validation). Labelled demo notebook seeded through
/// -knowly-seed-phase5 only when the library is empty; page 1 carries
/// all seven element variants, page 2 is dark paper, page 3 is a
/// PDF-style background with searchable text.
final class Phase5ScreenshotTests: XCTestCase {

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

    func testPhase5Screenshots() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-knowly-seed-phase5"]
        app.launch()

        XCTAssertTrue(app.tabBars.buttons["More"]
            .waitForExistence(timeout: 10))
        app.tabBars.buttons["More"].tap()
        let notebooks = app.staticTexts["Notebooks"].firstMatch
        XCTAssertTrue(notebooks.waitForExistence(timeout: 10))
        notebooks.tap()

        let notebook = app.staticTexts[
            "🔬 Biology notes (demo seed)"].firstMatch
        XCTAssertTrue(notebook.waitForExistence(timeout: 10))
        screenshot(app, name: "phase5-01-notebooks")
        notebook.tap()

        XCTAssertTrue(app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@",
                        "Section Lab")).firstMatch
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase5-02-sections-pages")

        // Page 1 editor: all seven element variants + tool dock.
        let pageOne = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Page 1")).firstMatch
        XCTAssertTrue(pageOne.waitForExistence(timeout: 10))
        pageOne.tap()
        XCTAssertTrue(app.buttons["Pen, selected"]
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase5-03-page-editor")

        // Highlighter context row (palette + width).
        app.buttons["Highlighter"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Highlighter, selected"]
            .waitForExistence(timeout: 5))
        screenshot(app, name: "phase5-04-highlighter")

        // Paper sheet: templates, paper mode, pattern, size.
        app.buttons["Page options"].firstMatch.tap()
        let paper = app.buttons["Paper…"].firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: 5))
        paper.tap()
        XCTAssertTrue(app.staticTexts["Pattern strength"]
            .waitForExistence(timeout: 5))
        screenshot(app, name: "phase5-05-paper")
        app.buttons["Done"].firstMatch.tap()

        // Objects list (accessible path).
        app.buttons["Page options"].firstMatch.tap()
        let objects = app.buttons["Objects on page…"].firstMatch
        XCTAssertTrue(objects.waitForExistence(timeout: 5))
        objects.tap()
        XCTAssertTrue(app.navigationBars["Objects on page"]
            .waitForExistence(timeout: 5))
        screenshot(app, name: "phase5-06-objects")
        app.buttons["Done"].firstMatch.tap()

        // Back to detail: study text extraction.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["Notebook options"]
            .waitForExistence(timeout: 10))
        app.buttons["Notebook options"].firstMatch.tap()
        let study = app.buttons["Study text…"].firstMatch
        XCTAssertTrue(study.waitForExistence(timeout: 5))
        study.tap()
        XCTAssertTrue(app.navigationBars["Study text"]
            .waitForExistence(timeout: 5))
        screenshot(app, name: "phase5-07-study-text")
        app.buttons["Done"].firstMatch.tap()

        // Search inside notebooks (transcript + PDF text + typed text).
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let searchButton = app.buttons["Search inside notebooks"]
            .firstMatch
        XCTAssertTrue(searchButton.waitForExistence(timeout: 10))
        searchButton.tap()
        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 5))
        searchField.tap()
        searchField.typeText("Photosynthesis")
        let hit = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@",
                        "Biology notes (demo seed)")).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 10))
        screenshot(app, name: "phase5-08-search")
    }
}
