import XCTest

/// Screenshot driver for the Analytics tab (bodyweight over time) + the Settings
/// weigh-in log control. Not a behavioral test. Dark mode to show the orange accent.
final class AnalyticsScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
        XCUIDevice.shared.appearance = .dark
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.appearance = .light
    }

    /// Populated chart (progress seed backfills a spread of weigh-ins) + the
    /// Settings log control showing the last-logged confirmation line.
    @MainActor
    func testAnalyticsPopulatedAndSettingsLog() throws {
        app.launchArguments = ["-uitestSeedProgress"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))

        // Analytics tab — populated bodyweight chart (default 3M).
        app.tabBars.buttons["Analytics"].tap()
        XCTAssertTrue(app.staticTexts["Analytics"].waitForExistence(timeout: 5))
        shot("analytics-01-populated-3M")

        // All-time range to show the full ~10-month spread + same-day pair.
        tapSegment(label: "All")
        sleep(1)
        shot("analytics-02-populated-all")

        // Settings weigh-in log control (Today tab → gear).
        app.tabBars.buttons["Today"].tap()
        _ = app.staticTexts["FitLog"].waitForExistence(timeout: 3)
        let gear = app.buttons["Settings"]
        if gear.waitForExistence(timeout: 3) { gear.tap() }
        XCTAssertTrue(app.staticTexts["Settings"].waitForExistence(timeout: 4))
        shot("analytics-03-settings-log-control")
    }

    /// Empty state — clean store, no weigh-ins.
    @MainActor
    func testAnalyticsEmptyState() throws {
        app.launchArguments = ["-uitestClean"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))

        app.tabBars.buttons["Analytics"].tap()
        XCTAssertTrue(app.staticTexts["Analytics"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["No bodyweight data yet. Log it in Settings."].waitForExistence(timeout: 3))
        shot("analytics-04-empty-state")
    }

    // MARK: - Helpers

    @MainActor private func tapSegment(label: String) {
        let seg = app.segmentedControls.firstMatch
        if seg.waitForExistence(timeout: 2) {
            let btn = seg.buttons[label]
            if btn.exists { btn.tap(); return }
        }
        let btn = app.buttons[label]
        if btn.waitForExistence(timeout: 2) { btn.tap() }
    }

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
