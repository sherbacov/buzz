import XCTest

/// Verifies @mention autocomplete (typing `@`) and tap-to-mention on an author.
final class MentionFlowUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func openEngineering(_ app: XCUIApplication) {
        app.launchArguments = ["-uitestReset"]
        app.launch()
        app.buttons["Create identity"].tap()
        let demo = app.buttons["enterDemo"]
        XCTAssertTrue(demo.waitForExistence(timeout: 5))
        demo.tap()
        let engineering = app.buttons["channel-engineering"]
        XCTAssertTrue(engineering.waitForExistence(timeout: 5))
        engineering.tap()
    }

    func testAtMentionAutocomplete() {
        let app = XCUIApplication()
        openEngineering(app)

        let field = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("@a")

        let alice = app.buttons["mention-Alice"]
        XCTAssertTrue(alice.waitForExistence(timeout: 5))
        alice.tap()

        // The picked mention is inserted into the composer.
        let value = (field.value as? String) ?? ""
        XCTAssertTrue(value.contains("@Alice"), "expected @Alice in the composer, got '\(value)'")
    }

    func testAgentAppearsInMentions() {
        let app = XCUIApplication()
        openEngineering(app)

        let field = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("@h")

        // The seeded agent (helper-bot) is mentionable even though it never posted.
        let bot = app.buttons["mention-helper-bot"]
        XCTAssertTrue(bot.waitForExistence(timeout: 5), "expected the agent in @-suggestions")
        bot.tap()
        let value = (field.value as? String) ?? ""
        XCTAssertTrue(value.contains("@helper-bot"), "expected @helper-bot inserted, got '\(value)'")
    }

    func testTapAuthorInsertsMention() {
        let app = XCUIApplication()
        openEngineering(app)

        // Tap the author name "Bob" in the timeline.
        let bob = app.buttons["Bob"].firstMatch
        XCTAssertTrue(bob.waitForExistence(timeout: 5))
        bob.tap()

        let field = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        let value = (field.value as? String) ?? ""
        XCTAssertTrue(value.contains("@Bob"), "expected @Bob in the composer, got '\(value)'")
    }
}
