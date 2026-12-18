import XCTest

/// Phase 3 screenshots on the iOS 18.6 simulator (NOT iPhone 8 Plus /
/// iOS 16 device validation). A labelled demo deck is seeded through the
/// -knowly-seed-phase3 launch argument only when the library is empty.
final class Phase3ScreenshotTests: XCTestCase {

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

    func testPhase3Screenshots() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-knowly-seed-phase3"]
        app.launch()

        XCTAssertTrue(app.tabBars.buttons["Library"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Library"].tap()
        let deck = app.staticTexts["Biology 101 (demo seed)"].firstMatch
        XCTAssertTrue(deck.waitForExistence(timeout: 10))
        screenshot(app, name: "phase3-01-library")
        deck.tap()

        XCTAssertTrue(app.staticTexts["Questions"].waitForExistence(timeout: 10))
        screenshot(app, name: "phase3-02-deck-detail")
        app.swipeUp()
        screenshot(app, name: "phase3-02b-deck-questions")

        let study = app.buttons["Study"].firstMatch
        XCTAssertTrue(study.waitForExistence(timeout: 5))
        study.tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 10))
        screenshot(app, name: "phase3-03-study")
        app.buttons["Close"].tap()

        let quiz = app.buttons["Quiz"].firstMatch
        XCTAssertTrue(quiz.waitForExistence(timeout: 10))
        quiz.tap()
        XCTAssertTrue(app.navigationBars["Quiz"].waitForExistence(timeout: 10))
        screenshot(app, name: "phase3-04-quiz-setup")
        app.buttons["Cancel"].firstMatch.tap()

        app.tabBars.buttons["Review"].tap()
        XCTAssertTrue(app.staticTexts["9 due"].waitForExistence(timeout: 10))
        screenshot(app, name: "phase3-05-review-queue")
        app.swipeUp()
        let weak = app.buttons["Weak spots"].firstMatch
        if weak.waitForExistence(timeout: 5) {
            weak.tap()
            screenshot(app, name: "phase3-06-weak-spots")
        }
        let leeches = app.buttons["Leeches"].firstMatch
        if leeches.waitForExistence(timeout: 5) {
            leeches.tap()
            screenshot(app, name: "phase3-07-leeches")
        }
    }
}
