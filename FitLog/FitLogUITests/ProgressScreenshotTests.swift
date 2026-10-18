import XCTest

/// Screenshot driver for the Progress tab (Screens 1 & 2). Not a behavioral test.
/// Launches with `-uitestSeedProgress` (sessions spread across ~10 months).
final class ProgressScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    @MainActor
    func testProgressStates() throws {
        app.launchArguments = ["-uitestSeedProgress", "-uitestDark"]
        app.launch()

        app.tabBars.buttons["Progress"].tap()
        XCTAssertTrue(app.staticTexts["Progress"].waitForExistence(timeout: 5))

        // 1) Overview at default 3M — squat should show NO delta chip (1 in-window point)
        scrollToTop()
        shot("progress-01-overview-3M")

        // 2) Switch to 1Y — summary + sparklines + deltas change (in-window, not all-time)
        if app.buttons["1Y"].waitForExistence(timeout: 3) { app.buttons["1Y"].tap() }
        usleep(400_000)
        shot("progress-02-overview-1Y")
        // back to 3M for the deep views
        if app.buttons["3M"].exists { app.buttons["3M"].tap() }
        usleep(300_000)

        // 3) Bench deep view — Est. 1RM / Volume toggle, chart, PRs, history
        openLift("Bench Press")
        scrollToTop()
        shot("progress-03-bench-deep-e1rm")
        scrollDown()
        shot("progress-03b-bench-prs-history")

        // 4) Volume metric toggle
        scrollToTop()
        if app.buttons["Volume"].waitForExistence(timeout: 3) { app.buttons["Volume"].tap() }
        usleep(400_000)
        shot("progress-04-bench-deep-volume")

        // 5) Variation chip Flat → Incline rescopes chart + PRs + history
        if app.buttons["Est. 1RM"].exists { app.buttons["Est. 1RM"].tap() }  // back to e1RM
        if app.buttons["Incline"].waitForExistence(timeout: 3) { app.buttons["Incline"].tap() }
        usleep(400_000)
        scrollToTop()
        shot("progress-05-bench-incline")
        scrollDown()
        shot("progress-05b-bench-incline-prs")
        back()

        // 6) Pull-up deep view — Added load / Volume toggle (NO Est. 1RM), bodyweight PRs
        openLift("Pull-up")
        scrollToTop()
        // (ch) The Added-load readout reads in the LOCKED notation — "BW", or a signed "+N" / "−N" (U+2212) with its
        // unit — never an unsigned weight such as "30 lbs".
        let readout = app.staticTexts["progressReadout"]
        XCTAssertTrue(readout.waitForExistence(timeout: UITestWait.element), "the pull-up deep view's readout")
        let readoutText = readout.label
        XCTAssertTrue(readoutText == "BW" || readoutText.hasPrefix("+") || readoutText.hasPrefix("\u{2212}"),
                      "Added load reads BW / +N / −N, got '\(readoutText)'")
        shot("progress-06-pullup-deep")
        scrollDown()
        shot("progress-06b-pullup-prs-history")
        back()
    }

    // MARK: - Helpers

    @MainActor private func openLift(_ name: String) {
        scrollToTop()
        scrollDown()
        let cell = app.staticTexts.matching(NSPredicate(format: "label == %@", name)).firstMatch
        if cell.waitForExistence(timeout: 3) { cell.tap() }
        _ = app.navigationBars.firstMatch.waitForExistence(timeout: 3)
    }

    @MainActor private func back() {
        let b = app.navigationBars.buttons.firstMatch
        if b.exists { b.tap() }
        _ = app.staticTexts["Progress"].waitForExistence(timeout: 3)
    }

    @MainActor private func scrollDown() {
        let sv = app.scrollViews.firstMatch
        for _ in 0..<3 { sv.swipeUp() }
    }

    @MainActor private func scrollToTop() {
        let sv = app.scrollViews.firstMatch
        for _ in 0..<4 { sv.swipeDown() }
    }

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
