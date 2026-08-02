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

        app.tabBars.buttons["Analytics"].tap()
        XCTAssertTrue(app.staticTexts["Analytics"].waitForExistence(timeout: 5))

        // 1) Bodyweight over time, default 3M.
        shot("analytics-01-bodyweight-3M-dark")

        // 4) Tab-icons comparison — capture on the PROGRESS tab so the tab bar shows Progress
        //    SELECTED (line-up icon) beside Analytics UNSELECTED (bar icon): the two distinct
        //    icons side by side. (Previously this was shot on the Analytics tab with no nav, so
        //    it was byte-identical to analytics-01.)
        app.tabBars.buttons["Progress"].tap()
        XCTAssertTrue(app.staticTexts["Progress"].waitForExistence(timeout: 5))
        shot("analytics-04-tab-icons-analytics-vs-progress")
        // Back to Analytics for the remaining section shots (scroll resumes from the top).
        app.tabBars.buttons["Analytics"].tap()
        XCTAssertTrue(app.staticTexts["Analytics"].waitForExistence(timeout: 5))

        // 2) Rest time section (populated: m:ss averages).
        XCTAssertTrue(scrollTo("Rest time"))
        shot("analytics-02-rest-time-populated-dark")

        // 5) Workout duration chart.
        XCTAssertTrue(scrollTo("Workout duration"))
        shot("analytics-05-duration-populated-dark")

        // 6) Workout density chart.
        XCTAssertTrue(scrollTo("Workout density"))
        shot("analytics-06-density-populated-dark")

        // 7) RIR trend chart — scroll to the bottom so the "Lower = closer to failure"
        // caption below the chart is in frame (not hidden behind the tab bar).
        XCTAssertTrue(scrollTo("RIR trend"))
        XCTAssertTrue(scrollTo("Lower = closer to failure"))
        shot("analytics-07-rir-trend-populated-dark")

        // 8) Session notes list (note ↔ performance, populated).
        XCTAssertTrue(scrollTo("Session notes"))
        XCTAssertTrue(scrollTo("Felt strong, everything moved fast."))
        shot("analytics-08-note-performance-populated-dark")
    }

    /// Note ↔ performance empty state — a store whose finished sessions have no notes.
    @MainActor
    func testNotePerformanceEmpty() throws {
        app.launchArguments = ["-uitestSeedRestLowData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Analytics"].tap()
        XCTAssertTrue(app.staticTexts["Analytics"].waitForExistence(timeout: 5))

        XCTAssertTrue(scrollTo("No session notes yet. Add a note when you finish a workout."))
        shot("analytics-09-note-performance-empty-dark")
    }

    /// Swipe up until a static text containing `label` is on screen (hittable), or give up.
    @MainActor private func scrollTo(_ label: String, maxSwipes: Int = 8) -> Bool {
        let match = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", label)).firstMatch
        for _ in 0..<maxSwipes {
            if match.exists && match.isHittable { return true }
            app.swipeUp()
        }
        return match.exists
    }

    /// Rest-time low-data: candidates whose gaps are all clamped out → "Not enough data".
    @MainActor
    func testRestLowData() throws {
        app.launchArguments = ["-uitestSeedRestLowData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))

        app.tabBars.buttons["Analytics"].tap()
        XCTAssertTrue(app.staticTexts["Analytics"].waitForExistence(timeout: 5))

        // Rest is no longer the last section (duration/density/RIR sit below it), so
        // scroll until the "Not enough data" rows are on screen rather than a fixed count.
        XCTAssertTrue(scrollTo("Not enough data"))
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
