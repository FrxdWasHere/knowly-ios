import XCTest

/// Phase 7 screenshots on the iOS 18.6 simulator (NOT iPhone 8
/// Plus / iOS 16 device validation). Labelled demo social data via
/// -knowly-seed-phase7: fully offline, no Supabase config, no live
/// user data. Account screen shows the honest unconfigured state.
final class Phase7ScreenshotTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func screenshot(_ app: XCUIApplication, name: String) {
        // Fred: settle wait before every screenshot.
        Thread.sleep(forTimeInterval: 2.5)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func closeMore(_ app: XCUIApplication) {
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let done = app.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 5) {
            done.tap()
        }
        _ = app.tabBars.buttons["More"].waitForExistence(timeout: 5)
    }

    private func openMore(_ app: XCUIApplication, _ title: String) {
        if !app.searchFields.firstMatch.exists {
            app.tabBars.buttons["More"].tap()
        }
        XCTAssertTrue(app.searchFields.firstMatch
            .waitForExistence(timeout: 10), "More sheet missing")
        let searchField = app.searchFields.firstMatch
        searchField.tap()
        if let value = searchField.value as? String, !value.isEmpty {
            searchField.typeText(
                String(repeating: XCUIKeyboardKey.delete.rawValue,
                       count: value.count))
        }
        searchField.typeText(title + "\n")
        let row = app.staticTexts[title].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10),
                      "More row \(title) missing")
        row.tap()
    }

    func testPhase7Screenshots() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-knowly-seed-phase3",
                                "-knowly-seed-phase7"]
        app.launch()

        XCTAssertTrue(app.tabBars.buttons["Chat"]
            .waitForExistence(timeout: 15))

        // Chat tab: friends + chat list (demo, labelled).
        app.tabBars.buttons["Chat"].tap()
        XCTAssertTrue(app.staticTexts["Alex Rivera (demo)"]
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase7-01-friends-chat")

        // Chat thread (demo message, composer disabled offline).
        let chatRow = app.descendants(matching: .any)
            .matching(identifier: "social.chatRow").firstMatch
        if chatRow.waitForExistence(timeout: 5) {
            chatRow.tap()
            XCTAssertTrue(app.staticTexts[
                "Ready for the duel? (demo)"]
                .waitForExistence(timeout: 10))
            screenshot(app, name: "phase7-02-chat-thread")
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }

        // Feed segment.
        app.buttons["Feed"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Bulletin"]
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase7-03-feed")

        // Rooms segment (demo study room + code).
        app.buttons["Rooms"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Biology focus (demo)"]
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase7-04-rooms")

        // Duels segment.
        app.buttons["Duels"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Your turn"]
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase7-05-duels")

        // Leagues segment.
        app.buttons["Leagues"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Weekly league"]
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase7-06-leagues")

        // Privacy sheet from the hub.
        app.buttons["social.privacy"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Show online status"]
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase7-07-privacy")
        app.buttons["Done"].firstMatch.tap()

        // Account via More > Profile: honest unconfigured state,
        // proposed providers labelled, demo entry.
        openMore(app, "Profile")
        XCTAssertTrue(app.staticTexts["Cloud not set up"]
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase7-08-account")
        app.swipeUp()
        screenshot(app, name: "phase7-09-account-proposed")
        closeMore(app)

        // Share links via More.
        openMore(app, "Share Links")
        XCTAssertTrue(app.navigationBars["Share links"]
            .waitForExistence(timeout: 10))
        screenshot(app, name: "phase7-10-share-links")
        closeMore(app)
    }
}
