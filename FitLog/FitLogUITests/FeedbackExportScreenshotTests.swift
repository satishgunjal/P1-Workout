import XCTest

/// Screenshot driver + UI smoke for the DEBUG "Coach Feedback" export card (agent-layer #18, Phase 5.2
/// Build 10). Mirrors `AgentMemoryScreenshotTests`: Settings → scroll to the card → capture. Seeded with
/// `-uitestSeedAgentSpend` (three turns with token counts and empty `toolCallsJSON`), so the card shows a
/// real "N turns · N unrated · N made no tool call" line — the zero-tool-call surfacing is visible before
/// the file is even opened. `-uitestDark` for the dark-mode-first capture.
///
/// The export itself renders as the system SHARE SHEET (a file leaving the device), not as an on-screen
/// view, so the captured evidence is the CARD (the control), per the build prompt.
final class FeedbackExportScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    @MainActor func testFeedbackExportCard() throws {
        app.launchArguments = ["-uitestSeedAgentSpend", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav))

        openSettings()
        scrollUntilFullyVisible(elementContaining("Coach Feedback"), in: app)

        XCTAssertTrue(app.staticTexts["feedbackExportStats"].waitForExistence(timeout: UITestWait.element),
                      "the card must show the turn/unrated/zero-tool-call summary")
        XCTAssertTrue(app.buttons["feedbackExportButton"].exists,
                      "the export control must be present")
        shot("coach-feedback-01-settings-card-dark")
    }

    // MARK: - Helpers (mirror AgentMemoryScreenshotTests)

    @MainActor private func openSettings() {
        let gear = app.buttons["Settings"]
        if gear.waitForExistence(timeout: UITestWait.element) { gear.tap() }
        _ = app.staticTexts["Settings"].waitForExistence(timeout: UITestWait.nav)
    }

    @MainActor private func elementContaining(_ text: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
