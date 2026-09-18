import XCTest

/// Screenshot driver + UI smoke for the "Coach Data" delete-all card and its itemised confirm (agent-layer
/// #17, Phase 5.2 Build 9d). Mirrors `AgentMemoryScreenshotTests`: Settings → scroll to the card → capture,
/// then tap Delete → capture the confirmation (which NAMES what goes), then Cancel (the shot is the confirm;
/// it does not actually wipe). `-uitestDark` for the dark-mode-first capture; `-uitestSeedAgentSpend` seeds
/// a few turns so the wipe target is real.
final class CoachDataScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    @MainActor func testDeleteAllCard_andConfirm() throws {
        app.launchArguments = ["-uitestSeedAgentSpend", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 10))

        openSettings()
        // The delete-all card sits at the BOTTOM of Settings. Scroll until the BUTTON is hittable
        // (tappable) rather than requiring full safe-area containment: under the slower Xcode-27 runner
        // in the full suite, `scrollUntilFullyVisible` over-scrolled this bottom-of-list card and its
        // safe-area math returned a bogus rect mid-transition (safeArea width == window height), which
        // oscillated to a 12-swipe failure (2026-09-18 gate flake). Hittability is what the tap needs and
        // is immune to the transient-frame bug. Load-tolerant swipe cap.
        let deleteButton = app.buttons["deleteAllCoachDataButton"]
        scrollUntilHittable(deleteButton)
        XCTAssertTrue(deleteButton.isHittable, "the delete-all control must be reachable")
        shot("coach-data-01-card-dark")

        deleteButton.tap()
        // The confirmation names each category that will be deleted (the point of the itemised copy).
        XCTAssertTrue(elementContaining("conversation history").waitForExistence(timeout: 8),
                      "the confirm must itemise what goes")
        shot("coach-data-02-confirm-dark")

        // Dismiss WITHOUT deleting — the shot is the confirm, and a real wipe would touch UserDefaults.
        let cancel = app.buttons["Cancel"]
        if cancel.waitForExistence(timeout: 5) { cancel.tap() }
    }

    // MARK: - Helpers (mirror AgentMemoryScreenshotTests)

    @MainActor private func openSettings() {
        let gear = app.buttons["Settings"]
        if gear.waitForExistence(timeout: 8) { gear.tap() }
        _ = app.staticTexts["Settings"].waitForExistence(timeout: 8)
    }

    /// Scroll the current scroll view until `element` is HITTABLE (tappable), tolerant of the slower
    /// Xcode-27 runner under full-suite load. Deliberately hittable-based (not the shared
    /// `scrollUntilFullyVisible` safe-area containment) so a transient bogus safe-area rect can't
    /// oscillate the scroll — see the testDeleteAllCard note. Only swipes UP (the target is below);
    /// the card is the last item in Settings so there is nothing to overshoot past.
    @MainActor private func scrollUntilHittable(_ element: XCUIElement, maxSwipes: Int = 20) {
        let sv = app.scrollViews.firstMatch.exists ? app.scrollViews.firstMatch : app
        var tries = 0
        while !element.isHittable && tries < maxSwipes {
            sv.swipeUp()
            tries += 1
        }
    }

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
