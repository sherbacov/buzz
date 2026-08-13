import XCTest

/// Verifies adding a reaction via the message context menu and seeing the pill.
final class ReactionFlowUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testAddReaction() {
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

        let react = app.buttons["👍  React"]
        XCTAssertTrue(react.waitForExistence(timeout: 5))
        react.tap()

        // The reaction pill (emoji + count) appears under the message.
        XCTAssertTrue(app.staticTexts["👍"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["1"].waitForExistence(timeout: 5))
    }
}
