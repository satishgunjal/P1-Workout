import XCTest

/// Screenshot driver + UI smoke for the Coach memory list and the clear-conversation row (agent-layer
/// #17 + L14, Phase 5.2 Build 9a). Settings → Coach → the Memory row → list / empty. Uses `-uitestDark`
/// (dark-mode-first) plus `-uitestSeedAgentMemory` for the populated list. Shot names match
/// `screenshots/coach-memory/coach-memory-NN-*.png`.
final class AgentMemoryScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    /// The memory list with entries, reached from the Memory group's row on Settings → Coach.
    @MainActor func testMemoryListWithEntries() throws {
        app.launchArguments = ["-uitestSeedAgentMemory", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav))

        openSettings()
        bringOnSettingsScreen(settingsElement("coachMemoryRow", in: app), in: app)
        let rowText = settingsRowText("coachMemoryRow", in: app)
        XCTAssertTrue(rowText.contains("What Coach Remembers"), "the Memory row's name — got '\(rowText)'")
        XCTAssertTrue(rowText.contains("3 facts"), "the seed's three facts are counted — got '\(rowText)'")
        XCTAssertTrue(exactText(memoryFootnote).exists, "the Memory footnote, exactly")
        shot("coach-memory-01-settings-card-dark")

        openSettingsScreen(row: "coachMemoryRow", title: "Coach Memory", in: app)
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
        bringOnSettingsScreen(settingsElement("coachMemoryRow", in: app), in: app)
        let rowText = settingsRowText("coachMemoryRow", in: app)
        XCTAssertTrue(rowText.contains("None"), "an empty store reads None — got '\(rowText)'")
        openSettingsScreen(row: "coachMemoryRow", title: "Coach Memory", in: app)
        XCTAssertTrue(app.navigationBars["Coach Memory"].waitForExistence(timeout: UITestWait.nav))
        XCTAssertTrue(elementContaining("No Memory Yet").waitForExistence(timeout: UITestWait.element),
                      "empty state must show for a user with no stored facts")
        shot("coach-memory-03-empty-dark")

        app.buttons["Add Memory"].firstMatch.tap()
        XCTAssertTrue(app.textFields["agentMemoryField"].waitForExistence(timeout: UITestWait.element))
        shot("coach-memory-04-add-dark")
    }

    /// The Conversation group on Settings → Coach — Clear Conversation and its footnote; the confirmation is not
    /// opened.
    @MainActor func testClearConversationRow() throws {
        app.launchArguments = ["-uitestClean", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav))

        openSettings()
        let button = app.buttons["clearConversationButton"]
        bringOnSettingsScreen(button, in: app)
        let footnote = exactText(conversationFootnote)
        bringOnSettingsScreen(footnote, in: app)
        let header = settingsElement("coachHeaderConversation", in: app)
        XCTAssertTrue(header.exists, "the Conversation header")
        XCTAssertEqual(header.label.lowercased(), "conversation")
        XCTAssertTrue(isOnSettingsScreen(header, in: app), "the Conversation header is on screen")
        XCTAssertTrue(isOnSettingsScreen(button, in: app), "Clear Conversation is on screen")
        XCTAssertTrue(isOnSettingsScreen(footnote, in: app), "the Conversation footnote, exactly, is on screen")
        // The honest "hides, not deletes" footnote is on the Coach screen, before any dialog — so assert the
        // group's own wording here, not the dialog message (which only appears after a tap).
        XCTAssertTrue(elementContaining("Hides your Coach conversation").waitForExistence(timeout: UITestWait.element),
                      "the honest 'hides, not deletes' footnote must be present in the group")
        shot("coach-memory-05-clear-conversation-row-dark")

        // Smoke: the control is present and tappable — WITHOUT opening the confirm. Actually presenting
        // the dialog and dismissing it is deliberately avoided: SwiftUI's confirmationDialog puts its
        // .cancel button in a separate element group the query can't reliably reach, and tapping "Clear"
        // to dismiss would leak a cutoff into UserDefaults.standard and pollute other tests. The clear
        // BEHAVIOUR is covered by ConversationCutoffTests; this suite's job is the capture.
        XCTAssertTrue(app.buttons["clearConversationButton"].isHittable,
                      "the clear-conversation control must be present and tappable")
    }

    // MARK: - Helpers

    private let memoryFootnote = "Coach uses these facts on every question."
    private let conversationFootnote = "Hides your Coach conversation from the screen and from what Coach reads next. "
        + "Your rated answers are kept, and this can't be undone here."

    /// Today → Settings → Coach, every step asserted: the Memory and Conversation groups are on the Coach screen.
    @MainActor private func openSettings() {
        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsCoachRow", title: "Coach", in: app)
    }

    @MainActor private func elementContaining(_ text: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    /// A static text whose label is exactly `text` (an NSPredicate: XCUITest refuses a subscript lookup by a long
    /// string).
    @MainActor private func exactText(_ text: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label == %@", text)).firstMatch
    }

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
