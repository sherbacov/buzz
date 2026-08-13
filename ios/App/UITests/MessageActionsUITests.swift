import XCTest

/// Verifies the message long-press context menu (reactions + actions).
final class MessageActionsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testMessageContextMenu() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitestReset"]
        app.launch()
        app.buttons["Create identity"].tap()
        let demo = app.buttons["enterDemo"]
        XCTAssertTrue(demo.waitForExistence(timeout: 5))
        demo.tap()
        let engineering = app.buttons["channel-engineering"]
        XCTAssertTrue(engineering.waitForExistence(timeout: 5))
        engineering.tap()

        let message = app.staticTexts["Standup in 5."]
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        message.press(forDuration: 1.0)

        // The desktop-style actions are present.
        XCTAssertTrue(app.buttons["Copy message"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Copy link"].exists)
        let reply = app.buttons["Reply in thread"]
        XCTAssertTrue(reply.exists)

        // Reply opens the thread panel.
        reply.tap()
        XCTAssertTrue(app.navigationBars["Thread"].waitForExistence(timeout: 5))
    }
}
