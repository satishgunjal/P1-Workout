import XCTest

/// Screenshot driver + UI smoke for the DEBUG "Coach Feedback" export group (agent-layer #18, Phase 5.2
/// Build 10). Settings → Developer Tools → bring the Coach Feedback group into view → capture. Seeded with
/// `-uitestSeedAgentSpend` (three turns with token counts and empty `toolCallsJSON`), so the group shows a
/// real "N turns · N unrated · N made no tool call" line — the zero-tool-call surfacing is visible before
/// the file is even opened. `-uitestDark` for the dark-mode-first capture.
///
/// The export itself renders as the system SHARE SHEET (a file leaving the device), not as an on-screen
/// view, so the captured evidence is the group (the control), per the build prompt.
final class FeedbackExportScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    @MainActor func testFeedbackExportCard() throws {
        app.launchArguments = ["-uitestSeedAgentSpend", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav))

        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsDeveloperToolsRow", title: "Developer Tools", in: app)
        let header = settingsElement("developerHeaderCoachFeedback", in: app)
        // Developer Tools is a lazy List: a header below the fold doesn't exist until scrolled to, so bring it on
        // screen first (the helper fails the test if it never arrives), then check it.
        bringOnSettingsScreen(header, in: app)
        XCTAssertTrue(header.waitForExistence(timeout: UITestWait.element), "the Coach Feedback header")
        scrollUntilFullyVisible(header, in: app)

        XCTAssertTrue(app.staticTexts["feedbackExportStats"].waitForExistence(timeout: UITestWait.element),
                      "the group must show the turn/unrated/zero-tool-call summary")
        XCTAssertTrue(app.buttons["feedbackExportButton"].exists,
                      "the export control must be present")
        shot("coach-feedback-01-settings-card-dark")
    }

    // MARK: - Helpers

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
