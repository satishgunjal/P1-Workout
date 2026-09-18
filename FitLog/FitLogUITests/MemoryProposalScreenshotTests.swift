import XCTest

/// Screenshot driver for the memory-proposal card (agent-layer #17 / L13, Phase 5.2 Build 9b).
///
/// **A LIVE scripted send, not an injected resting state — this is forced by the design.** A proposal
/// card CANNOT be seeded through a turn ROW: `CoachModel.loadThread` strips the marker for display and
/// leaves the proposal nil by design (the transience invariant — an un-actioned offer never returns on
/// reopen). So the only way the card appears is a live settle. `-uitestCoachProposal` wires a SCRIPTED
/// provider (no live API, LOCKED #5) whose answer's last line is the ⟦REMEMBER: …⟧ marker; the test types
/// a message and sends, the loop runs and settles, Swift strips the marker and renders the card. That is
/// the real detect-on-settle path, which is exactly what the Build 2c "seed the production shape" lesson
/// asks for. `-uitestClearAgentTurns` on launch keeps the suite order-independent.
final class MemoryProposalScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true   // so a diagnostic shot + tree dump still fire if an assertion fails
        XCUIDevice.shared.appearance = .dark
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.appearance = .light
    }

    @MainActor func testProposalCardUnderAnswer() throws {
        app.launchArguments = ["-uitestDark", "-uitestClearAgentTurns", "-uitestCoachProposal"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav))
        app.tabBars.buttons["Coach"].tap()
        XCTAssertTrue(app.buttons["coachCloseButton"].waitForExistence(timeout: UITestWait.nav),
                      "the Coach cover is presented")

        // A real send. The scripted provider ignores the text and returns the marker-bearing answer.
        // axis:.vertical may back the field with a text view; accept either (the CoachInputFieldUITests
        // pattern).
        let field = app.textFields["coachInputField"].exists
            ? app.textFields["coachInputField"] : app.textViews["coachInputField"]
        XCTAssertTrue(field.waitForExistence(timeout: UITestWait.element), "the input field is reachable")
        field.tap()
        field.typeText("I've got a bad left shoulder that flares up on overhead press")

        // The send button must be ENABLED before tapping — this assertion also synchronizes the typed
        // text into the model binding. Tapping a still-disabled button is a silent no-op (the bug that
        // made the first capture attempt run no turn at all).
        let send = app.buttons["coachSendButton"]
        XCTAssertTrue(send.isEnabled, "typed text enables send")
        send.tap()

        // Wait for the turn to settle — send returns to disabled once `input` is empty and no turn runs.
        let settled = NSPredicate(format: "isEnabled == false")
        expectation(for: settled, evaluatedWith: send)
        waitForExpectations(timeout: 20)

        // The card is under the settled answer.
        XCTAssertTrue(app.buttons["coachProposalRemember"].waitForExistence(timeout: UITestWait.element),
                      "the proposal card appears under the settled answer")
        XCTAssertTrue(app.buttons["coachProposalDismiss"].exists, "both actions are present")
        XCTAssertTrue(staticText(containing: "avoid overhead pressing", in: app).exists,
                      "the fact the user is confirming is shown before they tap")
        // The marker must NEVER render as text.
        XCTAssertFalse(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "REMEMBER")).firstMatch.exists,
            "the ⟦REMEMBER⟧ marker must never be shown on screen")

        scrollUntilFullyVisible(app.buttons["coachProposalRemember"], in: app)
        shot("coach-proposal-01-card-dark")
    }

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
