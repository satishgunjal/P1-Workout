import XCTest

/// P20 on screen — the Health starter in Coach's empty state (feature "coach-health-readiness", decision 38; coach.md
/// "The empty state and starters"). Picture `coach-23`.
///
/// `-uitestReadinessFixture` makes Apple Health connected in memory, so ASK lists "Am I ready to train today?" after
/// the catalogue's two. `-uitestCoachEmpty` opens Coach on its empty state. Nothing is sent: the chip is tapped, the
/// field fills, and the test stops before Send. No real Health data.
final class CoachHealthStarterUITests: XCTestCase {

    let app = XCUIApplication()

    private let prompt = "Am I ready to train today?"
    private let askChips = ["coachStarter-ask-last-session", "coachStarter-ask-last-week",
                            "coachStarter-ask-ready-today"]

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.appearance = .dark
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.appearance = .light
    }

    @MainActor
    func testEmptyState_showsTheHealthStarter_whenConnected_dark() throws {
        launch(["-uitestDark", "-uitestClearAgentTurns", "-uitestReadinessFixture", "-uitestCoachEmpty"])
        openCoach()

        // 1. The empty state, with the Health starter in ASK.
        XCTAssertTrue(app.staticTexts["ASK"].appears(within: UITestWait.element), "the empty state shows")
        let healthChip = app.buttons["coachStarter-ask-ready-today"]
        XCTAssertTrue(healthChip.appears(within: UITestWait.nav), "the Health starter shows while Health is connected")
        XCTAssertEqual(healthChip.label, prompt, "the Health starter reads exactly")

        // 2. ASK's three chips, top to bottom in order.
        let chips = askChips.map { app.buttons[$0] }
        for (id, chip) in zip(askChips, chips) {
            XCTAssertTrue(chip.exists, "'\(id)' exists")
        }
        XCTAssertLessThan(chips[0].frame.minY, chips[1].frame.minY, "last session stands above last week")
        XCTAssertLessThan(chips[1].frame.minY, chips[2].frame.minY, "last week stands above the Health starter")

        // 3. The picture: all three ASK chips fully in view.
        scrollUntilFullyVisible(healthChip, in: app)
        for (id, chip) in zip(askChips, chips) {
            XCTAssertTrue(isFullyVisible(chip, in: app), "'\(id)' is fully visible")
        }
        shot("coach-23-empty-state-health-starter-dark")

        // 4. Tapping the chip fills the field with exactly its prompt; Send is never tapped.
        healthChip.tap()
        let send = app.buttons["coachSendButton"]
        XCTAssertTrue(send.appears(within: UITestWait.element), "the send button exists")
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: send)
        XCTAssertEqual(XCTWaiter().wait(for: [enabled], timeout: UITestWait.element), .completed,
                       "the filled field enables send")
        let field = app.textFields["coachInputField"].exists
            ? app.textFields["coachInputField"] : app.textViews["coachInputField"]
        XCTAssertTrue(field.appears(within: UITestWait.element), "the input field is reachable")
        XCTAssertEqual(field.value as? String, prompt, "the field holds exactly the starter's prompt")
    }

    // MARK: - Helpers

    @MainActor private func launch(_ arguments: [String]) {
        app.launchArguments = arguments
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: UITestWait.nav), "Today appears")
    }

    /// Opens Coach from its tab-bar slot; fails the test when the cover doesn't show.
    @MainActor private func openCoach(file: StaticString = #filePath, line: UInt = #line) {
        app.tabBars.buttons["Coach"].tap()
        XCTAssertTrue(app.buttons["coachCloseButton"].appears(within: UITestWait.nav), "the Coach cover is presented",
                      file: file, line: line)
    }

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
