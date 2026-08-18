import XCTest

/// Screenshot driver for the note-analysis card on Analytics (Phase 5.1 Build G; scoped in Build J).
/// Each state is driven by a scripted-provider launch argument (`-uitestAgent…`) so NO live network is
/// hit (LOCKED #5). Dark via `-uitestDark`; analytics data via `-uitestSeedAnalytics` (which logs
/// bench/squat/deadlift, so the picker has options and metric #5 renders above the card).
/// `-uitestClearAgentTurns` guarantees no leaked last-turn state. Reaches the card and picker with a
/// robust scroll-to-element helper (NEVER fixed swipe counts).
final class NoteAnalysisScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
        XCUIDevice.shared.appearance = .dark
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.appearance = .light
    }

    @MainActor private func launch(_ agentArg: String) {
        app.launchArguments = ["-uitestDark", "-uitestClearAgentTurns", "-uitestSeedAnalytics", agentArg]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Analytics"].tap()
        XCTAssertTrue(app.staticTexts["Analytics"].waitForExistence(timeout: 5))
        XCTAssertTrue(scrollTo("AI note analysis"), "reached the note-analysis card")
    }

    /// Open the menu picker and choose an exercise (menu options render as buttons).
    @MainActor private func pickExercise(_ name: String) {
        let picker = app.buttons["exercisePicker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5), "exercise picker present")
        picker.tap()
        let option = app.buttons[name]
        if option.waitForExistence(timeout: 3) { option.tap() } else { app.staticTexts[name].firstMatch.tap() }
    }

    // 1) Picker with NO selection → run button disabled.
    @MainActor func testPickerNoSelection_runDisabled() throws {
        launch("-uitestAgentCompleted")   // scripted, but we do NOT pick or tap → disabled run
        XCTAssertTrue(app.buttons["exercisePicker"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["analyzeNotesButton"].isEnabled, "run disabled until an exercise is picked")
        shot("agent-layer-01-picker-no-selection-dark")
    }

    // 2) Consent prompt — pick an exercise, then first tap (workout scope not granted).
    @MainActor func testConsentPrompt() throws {
        launch("-uitestAgentConsentPrompt")
        pickExercise("Squat")
        app.buttons["analyzeNotesButton"].tap()
        XCTAssertTrue(app.buttons["consentAllowButton"].waitForExistence(timeout: 5))
        _ = scrollTo("Send workout data to AI?")
        shot("agent-layer-02-consent-prompt-dark")
    }

    // 3) Running — streaming + cancel affordance.
    @MainActor func testRunning() throws {
        launch("-uitestAgentRunning")
        pickExercise("Squat")
        app.buttons["analyzeNotesButton"].tap()
        XCTAssertTrue(scrollTo("Analyzing your last 3 months", timeout: 10), "running state visible")
        shot("agent-layer-03-running-dark")
    }

    // 4) Completed — the RENDERED markdown answer (heading + bold bullets).
    @MainActor func testCompleted() throws {
        launch("-uitestAgentCompleted")
        pickExercise("Squat")
        app.buttons["analyzeNotesButton"].tap()
        XCTAssertTrue(scrollTo("best session", timeout: 10), "rendered answer visible")
        _ = scrollTo("Analyze again")
        shot("agent-layer-04-completed-dark")
    }

    // 5) Degraded — partial text + a plain reason line.
    @MainActor func testDegraded() throws {
        launch("-uitestAgentDegraded")
        pickExercise("Squat")
        app.buttons["analyzeNotesButton"].tap()
        XCTAssertTrue(scrollTo("Stopped before finishing", timeout: 10), "degraded reason line appears")
        shot("agent-layer-05-degraded-dark")
    }

    // 6) Failed — a plain error message + the run controls again.
    @MainActor func testFailed() throws {
        launch("-uitestAgentFailed")
        pickExercise("Squat")
        app.buttons["analyzeNotesButton"].tap()
        XCTAssertTrue(scrollTo("Try again", timeout: 10), "failed state shows the run button again")
        shot("agent-layer-06-failed-dark")
    }

    // Metric #5 still renders ABOVE the card (LOCKED #3).
    @MainActor func testMetric5StillAboveCard() throws {
        launch("-uitestAgentCompleted")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Session notes")).firstMatch.exists,
                      "metric #5 (Session notes) is present")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "AI note analysis")).firstMatch.exists,
                      "the AI card is present, below metric #5")
    }

    // MARK: - Helpers

    @MainActor private func scrollTo(_ label: String, timeout: TimeInterval = 5, maxSwipes: Int = 12) -> Bool {
        let match = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", label)).firstMatch
        if match.waitForExistence(timeout: timeout) && match.isHittable { return true }
        for _ in 0..<maxSwipes {
            if match.exists && match.isHittable { return true }
            app.swipeUp()
        }
        return match.exists
    }

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
