import XCTest

/// Screenshot driver for the Analytics tab: bodyweight chart, rest-time (populated +
/// low-data), and the tab-icons comparison. Seeds force dark appearance, so these are
/// the canonical -dark shots. Not a behavioral test.
final class AnalyticsScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.appearance = .light
    }

    /// Bodyweight chart (3M) + populated rest-time + the tab-icons comparison shot.
    @MainActor
    func testBodyweightRestPopulatedAndIcons() throws {
        app.launchArguments = ["-uitestSeedAnalytics"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))

        app.tabBars.buttons["Stats"].tap()
        XCTAssertTrue(app.staticTexts["Analytics"].waitForExistence(timeout: 5))

        // 1) Bodyweight over time, default 3M.
        shot("analytics-01-bodyweight-3M-dark")

        // 4) Tab-icons comparison — capture on the PROGRESS tab so the tab bar shows Progress
        //    SELECTED (line-up icon) beside Analytics UNSELECTED (bar icon): the two distinct
        //    icons side by side. (Previously this was shot on the Analytics tab with no nav, so
        //    it was byte-identical to analytics-01.)
        app.tabBars.buttons["Progress"].tap()
        XCTAssertTrue(app.staticTexts["Progress"].waitForExistence(timeout: 5))
        shot("analytics-04-tab-icons-on-progress")
        // Back to Analytics for the remaining section shots (scroll resumes from the top).
        app.tabBars.buttons["Stats"].tap()
        XCTAssertTrue(app.staticTexts["Analytics"].waitForExistence(timeout: 5))

        // Each section shot pins its own HEADER to the top of the safe content area, so the
        // chart/list below it is captured uncut AND each frame is genuinely distinct. The old
        // `scrollTo` returned as soon as a label was "hittable", which meant an already-on-screen
        // header caused NO scroll — that is how 02/05 and 07/08 became one frame under two names.
        // 2) Rest time section (populated: m:ss averages).
        scrollSectionToTop(staticText(containing: "Rest time", in: app), in: app)
        shot("analytics-02-rest-time-populated-dark")

        // 5) Workout duration chart.
        scrollSectionToTop(staticText(containing: "Workout duration", in: app), in: app)
        shot("analytics-05-duration-populated-dark")

        // 6) Workout density chart.
        scrollSectionToTop(staticText(containing: "Workout density", in: app), in: app)
        shot("analytics-06-density-populated-dark")

        // 7) RIR trend + Session notes — ONE capture, deliberately.
        //
        // These were two shots (`-07-rir-trend-populated` / `-08-note-performance-populated`) that came
        // out as the SAME FRAME, differing only in a 9px scrollbar strip. The cause is not a capture
        // bug: `scrollSectionToTop` now relaxes its top-band requirement after half its step budget (the
        // 2026-08-20 oscillation flake fix), and these two sections are adjacent and both fit one screen,
        // so the relaxed pass accepts the first frame for both. That trade was right — a helper that
        // randomly fails a regen is worse than one that frames a section slightly low — and this is its
        // cost. Resolved the way `history-04b` was: the frame already proves both sections, so a second
        // file proves nothing. One shot, named for what it actually shows.
        scrollSectionToTop(staticText(containing: "RIR trend", in: app), in: app)
        XCTAssertTrue(isFullyVisible(staticText(containing: "Lower = closer to failure", in: app), in: app),
                      "the RIR-trend caption must be in frame beneath its header")
        XCTAssertTrue(isFullyVisible(staticText(containing: "Felt strong, everything moved fast.", in: app), in: app),
                      "and the first noted session must be in the same frame — this shot covers both")
        shot("analytics-07-rir-trend-and-session-notes-dark")
    }

    /// Note ↔ performance empty state — a store whose finished sessions have no notes.
    @MainActor
    func testNotePerformanceEmpty() throws {
        app.launchArguments = ["-uitestSeedRestLowData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Stats"].tap()
        XCTAssertTrue(app.staticTexts["Analytics"].waitForExistence(timeout: 5))

        scrollUntilFullyVisible(staticText(containing: "No session notes yet. Add a note when you finish a workout.", in: app), in: app)
        shot("analytics-09-note-performance-empty-dark")
    }

    /// Rest-time low-data: candidates whose gaps are all clamped out → "Not enough data".
    @MainActor
    func testRestLowData() throws {
        app.launchArguments = ["-uitestSeedRestLowData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))

        app.tabBars.buttons["Stats"].tap()
        XCTAssertTrue(app.staticTexts["Analytics"].waitForExistence(timeout: 5))

        // Rest is no longer the last section (duration/density/RIR sit below it), so
        // scroll until the "Not enough data" rows are on screen rather than a fixed count.
        scrollUntilFullyVisible(staticText(containing: "Not enough data", in: app), in: app)
        shot("analytics-03-rest-time-low-data-dark")
    }

    // MARK: - Helper

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
