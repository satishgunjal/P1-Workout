import XCTest

/// P12 on screen — the re-read line under a Health answer (feature "coach-health-readiness", decisions 16 and 24–29;
/// coach.md "The thread"). Pictures `coach-21`, `coach-22`.
///
/// `-uitestCoachHealthRecheck` grants the workout AND the Health consent for the launch (in memory) and scripts the
/// provider with rounds shared by the whole launch: 1) a `get_readiness` call, 2) a text answer, 3) a text answer for
/// any later request. `-uitestReadinessFixture` makes Apple Health connected in memory; Today's first refresh reads the
/// fixture at 08:00 today, so `get_readiness` answers from memory and a re-read is due once the answer settles. With
/// `-uitestReadinessHoldRefresh` every refresh after that first one stays running. Nothing is sent anywhere; no real
/// Health data.
final class CoachHealthRecheckUITests: XCTestCase {

    let app = XCUIApplication()

    private let question = "Am I ready to train today?"
    /// A part only round 2's fixture answer holds (`CoachUITestState.healthRecheckAnswerDoNotCopy`).
    private let answerPart = "keep the session you planned"
    /// A part only round 3's fixture answer holds (`CoachUITestState.healthRecheckLaterAnswerDoNotCopy`).
    private let laterAnswerPart = "Nothing new to add"
    /// The two approved lines, character for character (en_US: a narrow no-break space before AM).
    private let checkingLine = "Checking Apple Health again…"
    private let nothingChangedLine = "Checked again at 8:00\u{202F}AM — nothing changed"
    private let recheckLaunch = ["-uitestDark", "-uitestClearAgentTurns", "-uitestReadinessFixture",
                                 "-uitestCoachHealthRecheck"]

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.appearance = .dark
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.appearance = .light
    }

    // MARK: - P12: nothing changed

    @MainActor
    func testRecheck_withTheFixture_showsNothingChanged_dark() throws {
        launch(recheckLaunch)
        waitForTheFixtureReading()
        openCoach()
        send(question)

        let answer = staticText(containing: answerPart, in: app)
        XCTAssertTrue(answer.appears(within: UITestWait.nav), "round 2's answer shows")
        let line = app.staticTexts["coachHealthRecheckLine"]
        XCTAssertTrue(line.appears(within: UITestWait.nav), "the re-read line shows")
        expectation(for: NSPredicate(format: "label == %@", nothingChangedLine), evaluatedWith: line)
        waitForExpectations(timeout: UITestWait.nav)
        XCTAssertEqual(line.label, nothingChangedLine, "the line reads exactly")
        XCTAssertFalse(staticText(containing: laterAnswerPart, in: app).waitForExistence(timeout: 3),
                       "nothing changed, so no follow-up answer appears")
        XCTAssertEqual(line.label, nothingChangedLine, "the line stays")

        scrollUntilFullyVisible(line, in: app)
        if !isFullyVisible(answer, in: app) { scrollUntilFullyVisible(answer, in: app) }
        XCTAssertTrue(isFullyVisible(line, in: app), "the line is fully visible")
        XCTAssertTrue(isFullyVisible(answer, in: app), "the answer is fully visible")
        shot("coach-22-health-nothing-changed-dark")
    }

    // MARK: - P12: while the refresh runs

    @MainActor
    func testRecheck_whileTheRefreshIsHeld_showsCheckingAgain_dark() throws {
        launch(recheckLaunch + ["-uitestReadinessHoldRefresh"])
        waitForTheFixtureReading()
        openCoach()
        send(question)

        let answer = staticText(containing: answerPart, in: app)
        XCTAssertTrue(answer.appears(within: UITestWait.nav), "round 2's answer shows — it never waits for the refresh")
        let line = app.staticTexts["coachHealthRecheckLine"]
        XCTAssertTrue(line.appears(within: UITestWait.nav), "the re-read line shows")
        XCTAssertEqual(line.label, checkingLine, "the line reads exactly")
        sleep(3)   // the refresh is held: the line must not change
        XCTAssertEqual(line.label, checkingLine, "the line still reads the same a few seconds later")

        scrollUntilFullyVisible(line, in: app)
        if !isFullyVisible(answer, in: app) { scrollUntilFullyVisible(answer, in: app) }
        XCTAssertTrue(isFullyVisible(line, in: app), "the line is fully visible")
        XCTAssertTrue(isFullyVisible(answer, in: app), "the answer is fully visible")
        XCTAssertEqual(line.label, checkingLine, "the line still reads the same when the picture is taken")
        shot("coach-21-health-checking-dark")
    }

    // MARK: - Helpers

    @MainActor private func launch(_ arguments: [String]) {
        app.launchArguments = arguments
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: UITestWait.nav), "Today appears")
    }

    /// Today's readiness card has the fixture's reading — "Read at 8:00 AM" in what it reads — so `get_readiness`
    /// answers from memory.
    @MainActor private func waitForTheFixtureReading(file: StaticString = #filePath, line: UInt = #line) {
        let card = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Readiness"))
            .firstMatch
        XCTAssertTrue(card.appears(within: UITestWait.element), "the readiness card", file: file, line: line)
        expectation(for: NSPredicate(format: "value CONTAINS %@", "Read at 8:00\u{202F}AM"), evaluatedWith: card)
        waitForExpectations(timeout: UITestWait.nav)
    }

    /// Opens Coach from its tab-bar slot; fails the test when the cover doesn't show.
    @MainActor private func openCoach(file: StaticString = #filePath, line: UInt = #line) {
        app.tabBars.buttons["Coach"].tap()
        XCTAssertTrue(app.buttons["coachCloseButton"].appears(within: UITestWait.nav), "the Coach cover is presented",
                      file: file, line: line)
    }

    /// Types `text` into Coach's field and sends it.
    @MainActor private func send(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let send = app.buttons["coachSendButton"]
        XCTAssertTrue(send.appears(within: UITestWait.element), "the send button exists", file: file, line: line)
        let field = app.textFields["coachInputField"].exists
            ? app.textFields["coachInputField"] : app.textViews["coachInputField"]
        XCTAssertTrue(field.appears(within: UITestWait.element), "the input field is reachable", file: file, line: line)
        field.tap()
        field.typeText(text)
        XCTAssertTrue(send.isEnabled, "typed text enables send", file: file, line: line)
        send.tap()
    }

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
