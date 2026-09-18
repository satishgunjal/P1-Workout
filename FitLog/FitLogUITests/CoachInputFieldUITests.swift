import XCTest

/// Phase 5.2 Build 8a — the VIEW-LEVEL guard that sending empties the rendered input field.
///
/// **What this test IS for.** The model-only `CoachTurnTests.testSend_emptiesTheModelInputProperty…`
/// asserts `CoachModel.input == ""` after send, but never touches the SwiftUI binding. This one types
/// into the real `coachInputField`, sends, and asserts the RENDERED field no longer shows the text — so a
/// future model-to-view binding regression (e.g. a stray view-local `@State` mirror of the input) would
/// fail here where the model test would still pass.
///
/// **⚠️ What this test CANNOT prove — say it plainly.** It does NOT reproduce the reported device symptom.
/// The Build 7c investigation measured that the simulator clears the field correctly today (tool-injected
/// typing goes through the hardware keyboard, which bypasses the on-screen editing session implicated on a
/// real device). So this test PASSES on the pre-Build-8a "broken" build too. A test that is green before
/// and after the fix does not verify the fix — the fix is verified only by the Tier-2 device sign-off in
/// docs/device-signoff.md. This guards the binding; it does not stand in for the device.
final class CoachInputFieldUITests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    /// `-uitestCoachEmpty` grants consent and wires a scripted provider that returns a canned answer, so
    /// a real turn runs end-to-end through `AgentLoop` with no live API (LOCKED #5). `-uitestClearAgentTurns`
    /// keeps the suite order-independent (a non-empty thread would suppress the empty state).
    @MainActor func testSend_emptiesTheRenderedField() throws {
        app.launchArguments = ["-uitestDark", "-uitestClearAgentTurns", "-uitestCoachEmpty"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav))
        app.tabBars.buttons["Coach"].tap()
        XCTAssertTrue(app.buttons["coachCloseButton"].waitForExistence(timeout: UITestWait.nav), "Coach cover presented")

        // axis:.vertical may back the field with a text view; accept either.
        let field = app.textFields["coachInputField"].exists
            ? app.textFields["coachInputField"] : app.textViews["coachInputField"]
        XCTAssertTrue(field.waitForExistence(timeout: UITestWait.element), "the input field is reachable")

        let question = "How did my last session go?"
        field.tap()
        field.typeText(question)
        XCTAssertTrue(app.buttons["coachSendButton"].isEnabled, "typed text enables send")

        app.buttons["coachSendButton"].tap()

        // The turn runs (send → Stop) and settles (→ empty field → send disabled again). Waiting on the
        // button returning to disabled is a reliable proxy for "input is empty and no turn is running".
        let sendDisabled = NSPredicate(format: "isEnabled == false")
        expectation(for: sendDisabled, evaluatedWith: app.buttons["coachSendButton"])
        waitForExpectations(timeout: 15)

        let value = (field.value as? String) ?? ""
        XCTAssertFalse(value.contains(question), "the typed question must leave the field on send")
        XCTAssertTrue(value.isEmpty || value == "Ask about your training",
                      "the field is empty (showing its placeholder) after the turn starts")
    }
}
