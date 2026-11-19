import XCTest

/// Screenshot driver + UI test for the "Coach Data" delete-all card and its confirmation (agent-layer
/// A44). Settings → scroll to the card → capture; then tap Delete All Coach Data → the confirmation is an
/// alert, "Delete all Coach data?", with its full message and exactly two buttons, Cancel and Delete (the
/// shared `assertConfirmationAlert`) → capture → Cancel. Cancel deletes nothing: the Coach Usage detail
/// line ("3 questions · …", from the seed's three turns) reads the same after Settings is closed and
/// reopened. The test never taps Delete. `-uitestDark` for the dark-mode-first capture;
/// `-uitestSeedAgentSpend` seeds three turns so the delete target is real.
final class CoachDataScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    @MainActor func testDeleteAllCard_andConfirm() throws {
        continueAfterFailure = false
        app.launchArguments = ["-uitestSeedAgentSpend", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav), "Today appears")

        openSettings()
        let usageBefore = coachUsageDetail()
        XCTAssertTrue(usageBefore.hasPrefix("3 questions · "),
                      "the seed's three turns are counted — got \(usageBefore)")

        // The delete-all card sits at the BOTTOM of Settings. Scroll until the BUTTON is hittable
        // (tappable) rather than requiring full safe-area containment: in the full suite,
        // `scrollUntilFullyVisible` over-scrolled this bottom-of-list card and its safe-area math returned
        // a non-portrait rect (safeArea width == window height), which oscillated to a 12-swipe failure
        // (2026-09-18 gate flake). First blamed on a mid-transition read under the slower Xcode-27 runner;
        // corrected 2026-10-12 — it was a LANDSCAPE test copy left by the launch test while iPhone still
        // allowed landscape (see `isPlausibleArea`). Hittability is what the tap needs and never reads the
        // safe area. Load-tolerant swipe cap.
        let deleteButton = app.buttons["deleteAllCoachDataButton"]
        XCTAssertTrue(scrollUntilHittable(deleteButton, in: app), "the delete-all control must be reachable")
        shot("coach-data-01-card-dark")

        deleteButton.tap()
        let alert = assertConfirmationAlert(
            "Delete all Coach data?",
            message: "This permanently deletes your Coach conversation history and any saved diagnostic runs. "
                + "Your stored memory facts (delete those in Coach Memory), your consent, and your settings "
                + "are kept. It also resets this month's Coach usage figure, since that's calculated from the "
                + "deleted conversation. This can't be undone.",
            action: "Delete", in: app)
        let cancel = alert.buttons["Cancel"]
        XCTAssertTrue(waitUntilHittable(cancel, timeout: UITestWait.element), "the alert has settled")
        shot("coach-data-02-confirm-dark")

        // Dismiss WITHOUT deleting — never tap Delete here: a real wipe would touch UserDefaults.
        cancel.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: UITestWait.element), "Cancel closes the alert")

        // Nothing was deleted. Read after reopening, not in place: the card is computed when Settings is drawn.
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: UITestWait.element), "Settings has a Done button")
        done.tap()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav), "back on Today")
        openSettings()
        XCTAssertEqual(coachUsageDetail(), usageBefore, "Cancel deleted no Coach turn")
    }

    // MARK: - Helpers

    /// Today → Settings, every step asserted.
    @MainActor private func openSettings() {
        let gear = app.buttons["Settings"]
        XCTAssertTrue(gear.waitForExistence(timeout: UITestWait.nav), "the Settings button is on Today")
        gear.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: UITestWait.nav), "Settings opens")
    }

    /// The Coach Usage card's detail line ("N questions · $X left"); fails the test if it is absent.
    @MainActor private func coachUsageDetail() -> String {
        let detail = app.staticTexts["coachUsageDetail"]
        XCTAssertTrue(detail.waitForExistence(timeout: UITestWait.element), "the Coach Usage detail line is present")
        return detail.label
    }

    // scrollUntilHittable was promoted to the shared ScreenshotVisibility.swift (2026-09-18) so every
    // suite shares one hardened tap-scroll path; this file now calls that shared version.

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
