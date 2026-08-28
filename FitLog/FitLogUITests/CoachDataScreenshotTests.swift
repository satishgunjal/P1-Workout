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
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))

        openSettings()
        scrollUntilFullyVisible(elementContaining("Delete All Coach Data"), in: app)
        XCTAssertTrue(app.buttons["deleteAllCoachDataButton"].waitForExistence(timeout: 3),
                      "the delete-all control must be present")
        shot("coach-data-01-card-dark")

        app.buttons["deleteAllCoachDataButton"].tap()
        // The confirmation names each category that will be deleted (the point of the itemised copy).
        XCTAssertTrue(elementContaining("conversation history").waitForExistence(timeout: 4),
                      "the confirm must itemise what goes")
        shot("coach-data-02-confirm-dark")

        // Dismiss WITHOUT deleting — the shot is the confirm, and a real wipe would touch UserDefaults.
        let cancel = app.buttons["Cancel"]
        if cancel.waitForExistence(timeout: 3) { cancel.tap() }
    }

    // MARK: - Helpers (mirror AgentMemoryScreenshotTests)

    @MainActor private func openSettings() {
        let gear = app.buttons["Settings"]
        if gear.waitForExistence(timeout: 3) { gear.tap() }
        _ = app.staticTexts["Settings"].waitForExistence(timeout: 4)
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
