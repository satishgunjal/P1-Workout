import XCTest

/// Screenshot driver for the History tab (Screens 1 & 2). Not a behavioral test.
/// Launches with `-uitestSeedHistory` for deterministic finished-session data.
final class HistoryScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    @MainActor
    func testHistoryStates() throws {
        app.launchArguments = ["-uitestSeedHistory", "-uitestDark"]
        app.launch()

        // Enter History
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["History"].waitForExistence(timeout: 5))

        // 1) Overview — calendar (current month) + eyebrow at top
        scrollToTop()
        shot("history-01-overview")

        // 2) Session list — scroll down to reveal week-grouped rows
        scrollDown()
        shot("history-02-list")

        // 3) Calendar paging — previous month changes dots + eyebrow, list untouched
        scrollToTop()
        if app.buttons["Previous month"].waitForExistence(timeout: 3) {
            app.buttons["Previous month"].tap()
        }
        shot("history-03-prev-month")
        // return to current month
        if app.buttons["Next month"].exists { app.buttons["Next month"].tap() }

        // 4) Two variations of one exercise (Flat + Incline bench) + the note on the FIRST card
        //    only. ONE shot, deliberately: the session detail fits a single screen, so the former
        //    `history-04b-bench-note-and-incline` was a byte-identical duplicate — `scrollDown()`
        //    had nowhere to scroll. This frame already proves both claims (both variations, and
        //    the note present on Flat / absent on Incline), so 04b was removed rather than renamed.
        openSession(labelContains: "Bench Press")
        assertTitleIsTheDateLine()
        shot("history-04-bench-two-variations")
        back()

        // 5) Squat / Deadlift — subtitles render (not blank) for 1-dimension lifts
        openSession(labelContains: "Squat")
        shot("history-05-squat-deadlift-subtitles")
        back()

        // 6) Pull-up (bodyweight): e1RM omitted, BW/+/− rendering, volume present
        openSession(labelContains: "Pull-up")
        shot("history-06-bodyweight-pullup")
        back()

        // 7) Dip with nil bodyweight → "BW —", no bodyweight-dependent volume
        openSession(labelContains: "Dip")
        shot("history-07-nil-bodyweight-dip")
        back()
    }

    // MARK: - Helpers

    @MainActor private func openSession(labelContains text: String) {
        scrollToTop()
        scrollDown()
        let predicate = NSPredicate(format: "label CONTAINS[c] %@", text)
        let cell = app.staticTexts.matching(predicate).firstMatch
        if cell.waitForExistence(timeout: 3) {
            cell.tap()
        }
        _ = app.navigationBars.firstMatch.waitForExistence(timeout: 3)
    }

    @MainActor private func back() {
        let backButton = app.navigationBars.buttons.firstMatch
        if backButton.exists { backButton.tap() }
        _ = app.staticTexts["History"].waitForExistence(timeout: 3)
    }

    @MainActor private func scrollDown() {
        let sv = app.scrollViews.firstMatch
        for _ in 0..<2 { sv.swipeUp() }
    }

    @MainActor private func scrollToTop() {
        let sv = app.scrollViews.firstMatch
        for _ in 0..<3 { sv.swipeDown() }
    }

    /// (bw) The session detail's title is HI7's date line — "Fri · Oct 16", with ", 2025" only outside the current
    /// year — never a system date style ("Oct 16, 2026").
    @MainActor private func assertTitleIsTheDateLine(file: StaticString = #filePath, line: UInt = #line) {
        let pattern = "^(Mon|Tue|Wed|Thu|Fri|Sat|Sun) · (Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) [0-9]{1,2}(, [0-9]{4})?$"
        let bar = app.navigationBars.firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: UITestWait.element), "the detail's navigation bar", file: file, line: line)
        let titled = bar.identifier.range(of: pattern, options: .regularExpression) != nil
            || bar.staticTexts.matching(NSPredicate(format: "label MATCHES %@", pattern)).firstMatch.exists
        XCTAssertTrue(titled, "the title is the date line, got '\(bar.identifier)'", file: file, line: line)
    }

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
