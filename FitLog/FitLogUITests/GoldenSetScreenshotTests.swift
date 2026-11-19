import XCTest

/// Screenshot driver for the golden-set comparison screen (agent-layer #19, Build 11). `#if DEBUG` UI, so
/// this runs against the Debug build. `-uitestGoldenSet` seeds a canned run RECORD to disk (via
/// `GoldenRunStore`, the production shape) so the view renders a real known-good-vs-new pair with NO
/// network — the run button is present but never tapped. Shot: `screenshots/golden-set/golden-set-NN-*.png`.
final class GoldenSetScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    @MainActor func testComparisonView() throws {
        app.launchArguments = ["-uitestGoldenSet", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav))

        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsDeveloperToolsRow", title: "Developer Tools", in: app)
        // "Run the golden set" is the Golden Set group's row, the last on Developer Tools — a lazy List, where a row
        // below the fold doesn't exist until scrolled to. So bring the row (identifier `goldenSetRow`) on screen
        // first — the helper fails the test if it never arrives — then check it and tap; it needn't be fully visible
        // to navigate.
        bringOnSettingsScreen(settingsElement("goldenSetRow", in: app), in: app)
        let row = elementContaining("Run the golden set")
        XCTAssertTrue(row.waitForExistence(timeout: UITestWait.element), "the golden-set row")
        row.tap()
        XCTAssertTrue(app.navigationBars["Golden Set"].waitForExistence(timeout: UITestWait.nav))

        // The seeded run's answers render beside their known-good targets. Reveal the first case's PAIR
        // (the run-controls + provenance headers sit above it), then capture.
        XCTAssertTrue(elementContaining("Known-good").waitForExistence(timeout: UITestWait.element),
                      "each case shows its known-good target")
        if !elementContaining("New answer").isHittable { app.swipeUp() }
        XCTAssertTrue(elementContaining("New answer").waitForExistence(timeout: UITestWait.element),
                      "and the new answer from the seeded run")
        shot("golden-set-01-comparison-dark")
    }

    // MARK: - Helpers (mirror CustomExercisesScreenshotTests)

    @MainActor private func elementContaining(_ text: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }
    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name; s.lifetime = .keepAlways; add(s)
    }
}
