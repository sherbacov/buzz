import XCTest

/// Verifies the Slack-style thread flow end-to-end on the simulator:
/// create identity → see the "N replies" affordance in the channel → open the
/// thread panel → read the seeded replies → post a new reply.
final class ThreadFlowUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testThreadFlow() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitestReset"]
        app.launch()

        // Onboarding → create identity (keys come from the Rust core).
        let create = app.buttons["Create identity"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.tap()

        // Mode picker → offline demo.
        let demo = app.buttons["enterDemo"]
        XCTAssertTrue(demo.waitForExistence(timeout: 5))
        demo.tap()

        // Channel list → open #engineering.
        let engineering = app.buttons["channel-engineering"]
        XCTAssertTrue(engineering.waitForExistence(timeout: 5))
        engineering.tap()

        // The channel timeline shows the seeded deploy message and its thread
        // affordance — replies are NOT inline (Slack model).
        XCTAssertTrue(app.staticTexts["Deploy to staging is red 🔴"].waitForExistence(timeout: 5))
        let repliesRow = app.staticTexts["3 replies"]
        XCTAssertTrue(repliesRow.waitForExistence(timeout: 5), "expected the Slack-style '3 replies' affordance")
        // A reply's body must not appear in the channel timeline itself.
        XCTAssertFalse(app.staticTexts["It's the migration — fixing."].exists)

        // Open the thread panel.
        repliesRow.tap()
        XCTAssertTrue(app.navigationBars["Thread"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Looking now."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["It's the migration — fixing."].exists)

        // Post a reply — signed by the Rust core, appended to the thread.
        let field = app.textFields["Reply…"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("on it now")
        app.buttons["sendReply"].tap()

        XCTAssertTrue(app.staticTexts["on it now"].waitForExistence(timeout: 5))
    }
}
