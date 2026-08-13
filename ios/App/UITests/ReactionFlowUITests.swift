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

        XCTAssertTrue(app.staticTexts["Standup in 5."].waitForExistence(timeout: 5))

        // Open the horizontal emoji picker and pick 👍.
        let add = app.buttons["addReaction"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()

        let thumb = app.buttons["react-👍"].firstMatch
        XCTAssertTrue(thumb.waitForExistence(timeout: 5))
        thumb.tap()

        // The reaction pill appears under the message.
        XCTAssertTrue(app.buttons["pill-👍"].firstMatch.waitForExistence(timeout: 5))
    }
}
