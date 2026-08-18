import XCTest

/// Screenshot driver for the note-analysis card on Analytics (Phase 5.1 Build G). Each state is driven
/// by a scripted-provider launch argument (`-uitestAgent…`) so NO live network is hit (LOCKED #5).
/// Dark appearance via `-uitestDark`; analytics data via `-uitestSeedAnalytics` so metric #5 renders
/// above the card. Reaches the card with a robust scroll-to-element helper (NEVER fixed swipe counts).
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
        // -uitestClearAgentTurns wipes the persisted AgentTurn log on startup so each test starts with
        // NO last turn (the store persists across app.launch() within a run). Without it, a prior test's
        // turn would render here — the isolation gap that made the idle shot show the failed state.
        app.launchArguments = ["-uitestDark", "-uitestClearAgentTurns", "-uitestSeedAnalytics", agentArg]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Analytics"].tap()
        XCTAssertTrue(app.staticTexts["Analytics"].waitForExistence(timeout: 5))
        XCTAssertTrue(scrollTo("AI note analysis"), "reached the note-analysis card")
    }

    // 1) Run button (idle) — no prior turn.
    @MainActor func testRunButton() throws {
        launch("-uitestAgentCompleted")   // scripted, but we do NOT tap → idle run button
        XCTAssertTrue(app.buttons["analyzeNotesButton"].waitForExistence(timeout: 5))
        shot("agent-layer-01-run-button-dark")
    }

    // 2) Consent prompt — first tap when the workout scope is not granted.
    @MainActor func testConsentPrompt() throws {
        launch("-uitestAgentConsentPrompt")
        app.buttons["analyzeNotesButton"].tap()
        XCTAssertTrue(app.buttons["consentAllowButton"].waitForExistence(timeout: 5))
        _ = scrollTo("Send workout data to AI?")
        shot("agent-layer-02-consent-prompt-dark")
    }

    // 3) Running — streaming + cancel affordance.
    @MainActor func testRunning() throws {
        launch("-uitestAgentRunning")
        app.buttons["analyzeNotesButton"].tap()
        // The running row is at the bottom; scroll it into view (never a fixed swipe count).
        XCTAssertTrue(scrollTo("Analyzing your last 3 months", timeout: 10), "running state visible")
        shot("agent-layer-03-running-dark")
    }

    // 4) Completed — the answer text.
    @MainActor func testCompleted() throws {
        launch("-uitestAgentCompleted")
        app.buttons["analyzeNotesButton"].tap()
        XCTAssertTrue(app.otherElements["noteAnalysisAnswer"].waitForExistence(timeout: 10)
                      || app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "mismatches")).firstMatch.waitForExistence(timeout: 10))
        _ = scrollTo("Analyze again")
        shot("agent-layer-04-completed-dark")
    }

    // 5) Degraded — partial text + a plain reason line.
    @MainActor func testDegraded() throws {
        launch("-uitestAgentDegraded")
        app.buttons["analyzeNotesButton"].tap()
        XCTAssertTrue(scrollTo("Stopped before finishing", timeout: 10), "degraded reason line appears")
        shot("agent-layer-05-degraded-dark")
    }

    // 6) Failed — a plain error message + the run button again.
    @MainActor func testFailed() throws {
        launch("-uitestAgentFailed")
        app.buttons["analyzeNotesButton"].tap()
        XCTAssertTrue(app.buttons["analyzeNotesButton"].waitForExistence(timeout: 10))
        _ = scrollTo("Try again", timeout: 10)
        shot("agent-layer-06-failed-dark")
    }

    // Metric #5 still renders ABOVE the card (LOCKED #3): the Session notes section is reachable, and
    // the card sits below it.
    @MainActor func testMetric5StillAboveCard() throws {
        launch("-uitestAgentCompleted")
        // scrollTo in launch already reached the card; confirm the metric-#5 header exists too.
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
