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

        // 4) Tab-icons comparison — full screen shows the tab bar (Analytics vs Progress).
        shot("analytics-04-tab-icons-analytics-vs-progress")

        // 2) Scroll down to the Rest time section (populated: m:ss averages).
        for _ in 0..<3 { app.swipeUp() }
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "Rest time")).firstMatch.waitForExistence(timeout: 3))
        shot("analytics-02-rest-time-populated-dark")
    }

    /// Rest-time low-data: candidates whose gaps are all clamped out → "Not enough data".
    @MainActor
    func testRestLowData() throws {
        app.launchArguments = ["-uitestSeedRestLowData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))

        app.tabBars.buttons["Analytics"].tap()
        XCTAssertTrue(app.staticTexts["Analytics"].waitForExistence(timeout: 5))

        for _ in 0..<3 { app.swipeUp() }
        XCTAssertTrue(app.staticTexts["Not enough data"].firstMatch.waitForExistence(timeout: 3))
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
