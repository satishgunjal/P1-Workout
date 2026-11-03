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
        //    Matched by its title, "Bench Press · Barbell" (HI7: both angles are barbell), so the dumbbell session's
        //    row (step 8) is never the one opened.
        openSession(labelContains: "Bench Press · Barbell")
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

        // 8) Barbell weeks and dumbbell weeks read apart (HI7, amended 2026-11-02): each row names an exercise with
        //    the variation parts all its sets share — the barbell session "Bench Press · Barbell", the dumbbell one
        //    (pull-ups in two grips, then flat and incline dumbbell bench) "Pull-up, Bench Press · Dumbbell".
        scrollToTop()
        scrollDown()
        for title in ["Bench Press · Barbell", "Pull-up, Bench Press · Dumbbell"] {
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == %@", title)).firstMatch
                .waitForExistence(timeout: UITestWait.element), "a History row reads exactly '\(title)'")
        }
        openSession(labelContains: "Pull-up, Bench Press · Dumbbell")
        shot("history-08-dumbbell-bench-title")
        back()
    }

    /// A capped title too long for one line (HI7; `SessionTitleLine`): the names shorten and "· +1 more" stays whole,
    /// on Today's Last Workout card and the History row. Each line is ONE static text reading the whole title, with
    /// the count — what VoiceOver reads. That the marker is never cut off is a layout property accessibility can't
    /// see (a truncated text still reports its full label), so the two screenshots show it.
    @MainActor
    func testCappedTitle_moreMarkerStaysWhole_onTodayAndHistory() throws {
        app.launchArguments = ["-uitestSeedCappedTitle", "-uitestDark"]
        app.launch()
        let full = "Bench Press · Flat · Barbell, Squat · Low bar · +1 more"
        let line = app.staticTexts.matching(NSPredicate(format: "label == %@", full)).firstMatch

        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav), "Today appeared")
        XCTAssertTrue(line.waitForExistence(timeout: UITestWait.element), "Today's Last Workout reads '\(full)'")
        sleep(1)   // let the readiness card settle
        shot("home-08-capped-title-dark")

        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["History"].waitForExistence(timeout: UITestWait.nav))
        // No blind swipe: the ONE seeded row is already on screen, and swiping a list shorter than the screen left
        // an animation that never finished (three 60 s idle timeouts, the shot taken mid-transition). The shared
        // helper swipes only if the row is NOT fully visible, and fails the test if it can't get there.
        XCTAssertTrue(line.waitForExistence(timeout: UITestWait.element), "the History row reads '\(full)'")
        scrollUntilFullyVisible(line, in: app)
        shot("history-09-capped-title")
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
