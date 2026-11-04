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

        // 1) Overview at default 3M — each row charts the variation with the most sets in the range (PR1): squat on
        //    High bar with NO delta chip (1 in-window point), pull-up on Narrow · Neutral
        scrollToTop()
        shot("progress-01-overview-3M")

        // 2) Switch to 1Y — summary + sparklines + deltas change (in-window, not all-time); squat's row is Low bar,
        //    trained more often but only before the last 3M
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

        // 6) Pull-up deep view — opens on the row's Narrow · Neutral; Added load / Volume toggle (NO Est. 1RM),
        //    bodyweight PRs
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

    /// PR1: each overview row names the variation it charts — the one with the most sets in the range, not the catalog
    /// default — and its detail opens on that same variation (the segment selected), at 3M and again at 1Y.
    @MainActor
    func testOverviewRow_andDetail_readTheChosenVariation() throws {
        app.launchArguments = ["-uitestSeedProgress", "-uitestDark"]
        app.launch()
        app.tabBars.buttons["Progress"].tap()
        XCTAssertTrue(app.staticTexts["Progress"].waitForExistence(timeout: UITestWait.nav))

        // 3M: squat on High bar, pull-up on Narrow · Neutral — never the defaults (Low bar; Standard · Neutral).
        XCTAssertTrue(app.staticTexts["High bar"].waitForExistence(timeout: UITestWait.element), "squat's row reads High bar")
        XCTAssertTrue(app.staticTexts["Narrow · Neutral"].exists, "pull-up's row reads Narrow · Neutral")
        XCTAssertFalse(app.staticTexts["Low bar"].exists, "squat's row is not on the default")
        XCTAssertFalse(app.staticTexts["Standard · Neutral"].exists, "pull-up's row is not on the default")

        openLift("Squat")
        assertSelected("High bar", notSelected: "Low bar")
        back()
        openLift("Pull-up")
        assertSelected("Narrow", notSelected: "Standard")
        back()

        // 1Y: Low bar, trained more often but only before the last 3M, takes squat's row — and its detail.
        scrollToTop()
        XCTAssertTrue(app.buttons["1Y"].waitForExistence(timeout: UITestWait.element))
        app.buttons["1Y"].tap()
        XCTAssertTrue(app.staticTexts["Low bar"].waitForExistence(timeout: UITestWait.element), "squat's row reads Low bar at 1Y")
        XCTAssertFalse(app.staticTexts["High bar"].exists, "squat's row at 1Y is not High bar")
        openLift("Squat")
        assertSelected("Low bar", notSelected: "High bar")
        back()
    }

    // MARK: - Helpers

    /// The detail's variation picker has `selected` on and `other` off.
    @MainActor private func assertSelected(_ selected: String, notSelected other: String,
                                           file: StaticString = #filePath, line: UInt = #line) {
        let on = app.buttons[selected]
        XCTAssertTrue(on.waitForExistence(timeout: UITestWait.element), "the detail shows '\(selected)'", file: file, line: line)
        XCTAssertTrue(on.isSelected, "the detail opens on '\(selected)'", file: file, line: line)
        XCTAssertFalse(app.buttons[other].isSelected, "the detail does not open on '\(other)'", file: file, line: line)
    }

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
