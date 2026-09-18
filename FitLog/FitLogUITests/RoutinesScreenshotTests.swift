import XCTest

/// Screenshot driver for the Routines screens (schema v8, Phase 2b) — list + detail, and the
/// start-from-routine FAB menu. Uses the `-uitestSeedRoutines` seed (Pull Day: three pull-up grips
/// + a dip; Push Day) + `-uitestDark`. Shot names match `screenshots/routines/routines-NN-*.png`.
final class RoutinesScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
        app.launchArguments = ["-uitestSeedRoutines", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 10))
    }

    /// Settings → Routines list, then a routine's detail (shows distinct variation labels + bare dip).
    /// Waits are load-tolerant (10s nav-bar / 8s row): the Xcode-27 runner is ~2x slower under the full
    /// suite, so the former 4s waits timed out mid-navigation and cascaded to row-not-found / tap failures
    /// (2026-09-18 gate flake). The elements are present; only the waits were too tight.
    @MainActor func testRoutinesListAndDetail() throws {
        openRoutines()
        XCTAssertTrue(app.navigationBars["Routines"].waitForExistence(timeout: 10))
        shot("routines-01-list")

        let pull = elementContaining("Pull Day")
        XCTAssertTrue(pull.waitForExistence(timeout: 8), "Pull Day routine row not found")
        pull.tap()
        XCTAssertTrue(app.navigationBars["Pull Day"].waitForExistence(timeout: 10))
        shot("routines-02-detail")
    }

    /// The Today FAB is a menu when a startable routine exists ("Empty Workout" + per-routine items).
    @MainActor func testStartFromRoutineMenu() throws {
        let fab = app.buttons["Start Workout"]
        XCTAssertTrue(fab.waitForExistence(timeout: 4))
        fab.tap()
        // The menu content ("Empty Workout" / the routine names) appears as an overlay.
        _ = elementContaining("Empty Workout").waitForExistence(timeout: 3)
        shot("routines-03-start-menu")
    }

    // MARK: - Helpers

    /// Open the gear → scroll the "Manage Routines" card into view (robust, no fixed swipe count)
    /// → tap it to push RoutinesView.
    @MainActor private func openRoutines() {
        let gear = app.buttons["Settings"]
        if gear.waitForExistence(timeout: 8) { gear.tap() }
        _ = app.staticTexts["Settings"].waitForExistence(timeout: 8)
        let manage = elementContaining("Manage Routines")
        var tries = 0
        while !manage.isHittable && tries < 12 {   // load-tolerant cap (was 6) for the slower Xcode-27 runner
            app.swipeUp()
            tries += 1
        }
        manage.tap()
    }

    /// First element whose accessibility label contains `text` (robust to merged NavigationLink labels).
    @MainActor private func elementContaining(_ text: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
