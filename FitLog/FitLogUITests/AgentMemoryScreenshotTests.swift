import XCTest

/// Screenshot driver + UI smoke for the Coach memory list and the clear-conversation row (agent-layer
/// #17 + L14, Phase 5.2 Build 9a). Mirrors `CustomExercisesScreenshotTests`: Settings → the card →
/// list / empty. Uses `-uitestDark` (dark-mode-first) plus `-uitestSeedAgentMemory` for the populated
/// list. Shot names match `screenshots/coach-memory/coach-memory-NN-*.png`.
final class AgentMemoryScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    /// The memory list with entries, reached from its Settings card.
    @MainActor func testMemoryListWithEntries() throws {
        app.launchArguments = ["-uitestSeedAgentMemory", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav))

        openSettings()
        scrollUntilFullyVisible(elementContaining("What Coach Remembers"), in: app)
        shot("coach-memory-01-settings-card-dark")

        elementContaining("What Coach Remembers").tap()
        XCTAssertTrue(app.navigationBars["Coach Memory"].waitForExistence(timeout: UITestWait.nav))
        XCTAssertTrue(elementContaining("avoid overhead press").waitForExistence(timeout: UITestWait.element),
                      "the seeded facts must render in the list")
        shot("coach-memory-02-list-dark")
    }

    /// The empty state (the normal case for most users) and the add sheet.
    @MainActor func testEmptyStateAndAdd() throws {
        app.launchArguments = ["-uitestClean", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav))

        openSettings()
        scrollUntilFullyVisible(elementContaining("What Coach Remembers"), in: app)
        elementContaining("What Coach Remembers").tap()
        XCTAssertTrue(app.navigationBars["Coach Memory"].waitForExistence(timeout: UITestWait.nav))
        XCTAssertTrue(elementContaining("No Memory Yet").waitForExistence(timeout: UITestWait.element),
                      "empty state must show for a user with no stored facts")
        shot("coach-memory-03-empty-dark")

        app.buttons["Add Memory"].firstMatch.tap()
        XCTAssertTrue(app.textFields["agentMemoryField"].waitForExistence(timeout: UITestWait.element))
        shot("coach-memory-04-add-dark")
    }

    /// The clear-conversation row on Settings, and its confirmation.
    @MainActor func testClearConversationRow() throws {
        app.launchArguments = ["-uitestClean", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav))

        openSettings()
        scrollUntilFullyVisible(elementContaining("Clear Conversation"), in: app)
        // The honest "hides, not deletes" caption lives ON THE CARD (Settings), before any dialog — so
        // assert the card's own wording here, not the dialog message (which only appears after a tap).
        XCTAssertTrue(elementContaining("Hides your Coach conversation").waitForExistence(timeout: UITestWait.element),
                      "the honest 'hides, not deletes' caption must be present on the card")
        shot("coach-memory-05-clear-conversation-row-dark")

        // Smoke: the control is present and tappable — WITHOUT opening the confirm. Actually presenting
        // the dialog and dismissing it is deliberately avoided: SwiftUI's confirmationDialog puts its
        // .cancel button in a separate element group the query can't reliably reach, and tapping "Clear"
        // to dismiss would leak a cutoff into UserDefaults.standard and pollute other tests. The clear
        // BEHAVIOUR is covered by ConversationCutoffTests; this suite's job is the capture.
        XCTAssertTrue(app.buttons["clearConversationButton"].isHittable,
                      "the clear-conversation control must be present and tappable")
    }

    // MARK: - Helpers (mirror CustomExercisesScreenshotTests)

    @MainActor private func openSettings() {
        let gear = app.buttons["Settings"]
        if gear.waitForExistence(timeout: UITestWait.element) { gear.tap() }
        _ = app.staticTexts["Settings"].waitForExistence(timeout: UITestWait.nav)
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
