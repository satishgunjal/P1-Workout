import XCTest

/// P9, P10 and P11 on screen — the Health data card in Coach (feature "coach-health-readiness", decisions 19–21;
/// coach.md "The Health data card"). Pictures `coach-18`, `coach-19`, `coach-20`.
///
/// `-uitestCoachHealthAsk` scripts the provider with rounds shared by the whole launch: 1) a `request_health_access`
/// call, 2) a text answer, 3) a text answer for the continuation Allow starts. `-uitestReadinessFixture` makes Apple
/// Health connected in memory, so the call records the ask. The workout consent is granted, the Health consent is not;
/// both are held in memory for the launch, as is the provider choice, which starts at the app's default, Anthropic
/// (feature "coach-claude-default", slice 7, P15): the card names Anthropic's Claude API until OpenAI is picked on
/// Developer Tools. Nothing is sent anywhere; no real Health data.
final class CoachHealthCardUITests: XCTestCase {

    let app = XCUIApplication()

    private let question = "Am I ready to train today?"
    private let title = "Send Health data to AI?"
    private let openAISentence = "To answer, Coach sends your readiness and the Apple Health figures behind it — sleep, HRV, heart rate, respiratory rate, wrist temperature, blood oxygen, active energy, exercise time and steps — to the OpenAI API. Nothing is sent until you allow it."
    private let anthropicSentence = "To answer, Coach sends your readiness and the Apple Health figures behind it — sleep, HRV, heart rate, respiratory rate, wrist temperature, blood oxygen, active energy, exercise time and steps — to Anthropic's Claude API. Nothing is sent until you allow it."
    private let allowedLine = "Health data allowed"
    private let declinedLine = "Coach can't read your Health data. You can allow it any time."
    /// A part only round 2's fixture answer holds (`CoachUITestState.healthAskAnswerDoNotCopy`).
    private let askAnswerPart = "so from your training log alone"
    /// A part only round 3's fixture answer holds (`CoachUITestState.healthAllowedAnswerDoNotCopy`).
    private let allowedAnswerPart = "train as planned today"
    private let healthLaunch = ["-uitestDark", "-uitestClearAgentTurns", "-uitestReadinessFixture",
                                "-uitestCoachHealthAsk"]
    private let providers = ["OpenAI", "Anthropic"]

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.appearance = .dark
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.appearance = .light
    }

    // MARK: - P9 + P10

    @MainActor
    func testHealthCard_anthropicSentence_thenAllow_showsTheLineAndANewAnswer_dark() throws {
        launch(healthLaunch)
        openCoach()
        send(question)

        // 1. Round 2's answer, then the card under it with the Anthropic sentence (nothing picked: the app's default).
        XCTAssertTrue(staticText(containing: askAnswerPart, in: app).appears(within: UITestWait.nav),
                      "round 2's answer shows")
        let cardTitle = assertCard(sentence: anthropicSentence, notSentence: openAISentence)

        // 2. The picture: the title, the sentence and both buttons fully in view.
        scrollUntilFullyVisible(cardTitle, in: app)
        let sentence = app.staticTexts["coachHealthCardSentence"]
        scrollUntilFullyVisible(app.buttons["coachHealthAllow"], in: app)
        XCTAssertTrue(isFullyVisible(cardTitle, in: app), "the card's title is fully visible")
        XCTAssertTrue(isFullyVisible(sentence, in: app), "the sentence is fully visible")
        for id in ["coachHealthNotNow", "coachHealthAllow"] {
            XCTAssertTrue(isFullyVisible(app.buttons[id], in: app), "'\(id)' is fully visible")
        }
        shot("coach-18-health-card-dark")

        // 3. Allow: the line, the card gone, and the continuation's answer with no second question bubble.
        app.buttons["coachHealthAllow"].tap()
        let line = app.descendants(matching: .any).matching(identifier: "coachHealthAllowedLine").firstMatch
        XCTAssertTrue(line.appears(within: UITestWait.element), "the allowed line shows")
        XCTAssertEqual(line.label, allowedLine, "the allowed line reads exactly")
        XCTAssertTrue(cardTitle.disappears(within: UITestWait.element), "the card's title is gone")
        let newAnswer = staticText(containing: allowedAnswerPart, in: app)
        XCTAssertTrue(newAnswer.appears(within: UITestWait.nav), "the continuation's answer appears")
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", question)).count, 1,
                       "the question shows exactly once — no second question bubble")

        // 4. The picture: the line and the new answer in view.
        scrollUntilFullyVisible(newAnswer, in: app)
        if !isFullyVisible(line, in: app) { scrollUntilFullyVisible(line, in: app) }
        XCTAssertTrue(isFullyVisible(line, in: app), "the allowed line is fully visible")
        XCTAssertTrue(isFullyVisible(newAnswer, in: app), "the new answer is fully visible")
        shot("coach-19-health-allowed-dark")
    }

    // MARK: - P11 on screen

    @MainActor
    func testHealthCard_notNow_showsTheDeclinedLine_dark() throws {
        launch(healthLaunch)
        openCoach()
        send(question)
        XCTAssertTrue(staticText(containing: askAnswerPart, in: app).appears(within: UITestWait.nav),
                      "round 2's answer shows")
        let cardTitle = assertCard(sentence: anthropicSentence, notSentence: openAISentence)

        app.buttons["coachHealthNotNow"].tap()
        let declined = app.staticTexts["coachHealthDeclinedLine"]
        XCTAssertTrue(declined.appears(within: UITestWait.element), "the declined line shows")
        XCTAssertEqual(declined.label, declinedLine, "the declined line reads exactly")
        XCTAssertTrue(cardTitle.disappears(within: UITestWait.element), "the card is gone")
        XCTAssertFalse(app.buttons["coachHealthAllow"].exists, "no Allow button is left")
        XCTAssertFalse(staticText(containing: allowedAnswerPart, in: app).waitForExistence(timeout: 3),
                       "no continuation answer appears")

        scrollUntilFullyVisible(declined, in: app)
        shot("coach-20-health-declined-dark")
    }

    // MARK: - P9: the sentence follows the chosen provider

    @MainActor
    func testHealthCard_withOpenAIChosen_showsTheOpenAISentence() throws {
        launch(healthLaunch)

        // Today → Settings → Developer Tools: pick OpenAI, then back to Today.
        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsDeveloperToolsRow", title: "Developer Tools", in: app)
        XCTAssertEqual(settingsRowValue("aiProviderPicker", among: providers, in: app), "Anthropic",
                       "before the pick the Provider row reads Anthropic")
        pickSettingsMenuOption("OpenAI", row: "aiProviderPicker", among: providers, in: app)
        XCTAssertEqual(settingsRowValue("aiProviderPicker", among: providers, in: app), "OpenAI",
                       "the Provider row reads OpenAI")
        goBackToSettings(from: "Developer Tools", in: app)
        let done = app.buttons["Done"]
        XCTAssertTrue(done.appears(within: UITestWait.element), "Settings has a Done button")
        done.tap()
        XCTAssertTrue(app.navigationBars["Settings"].disappears(within: UITestWait.nav), "Settings closes")

        openCoach()
        send(question)
        XCTAssertTrue(staticText(containing: askAnswerPart, in: app).appears(within: UITestWait.nav),
                      "round 2's answer shows")
        _ = assertCard(sentence: openAISentence, notSentence: anthropicSentence)
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@",
                                                            "Anthropic's Claude API")).count, 0,
                       "no static text names Anthropic's Claude API")
    }

    // MARK: - P9: no card when the turn calls no tool

    @MainActor
    func testNoHealthCard_whenTheTurnCallsNoTool() throws {
        launch(["-uitestDark", "-uitestClearAgentTurns", "-uitestReadinessFixture", "-uitestCoachEmpty"])
        openCoach()
        send(question)
        XCTAssertTrue(staticText(containing: "Squat", in: app).appears(within: UITestWait.nav), "its answer shows")
        XCTAssertFalse(app.staticTexts["coachHealthCardTitle"].waitForExistence(timeout: 3),
                       "a turn that asked for nothing shows no Health card")
        XCTAssertFalse(app.buttons["coachHealthAllow"].exists)
        XCTAssertFalse(app.buttons["coachHealthNotNow"].exists)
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

    /// The card is showing: its title, exactly one static text reading `sentence` (the card's sentence), none
    /// reading `notSentence`, and both buttons. Returns the title.
    @MainActor private func assertCard(sentence expected: String, notSentence other: String,
                                       file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let cardTitle = app.staticTexts["coachHealthCardTitle"]
        XCTAssertTrue(cardTitle.appears(within: UITestWait.nav), "the Health card appears", file: file, line: line)
        XCTAssertEqual(cardTitle.label, title, "the card's title reads exactly", file: file, line: line)
        let sentence = app.staticTexts["coachHealthCardSentence"]
        XCTAssertTrue(sentence.appears(within: UITestWait.element), "the sentence shows", file: file, line: line)
        XCTAssertEqual(sentence.label, expected, "the sentence reads exactly", file: file, line: line)
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", expected)).count, 1,
                       "exactly one static text reads the sentence", file: file, line: line)
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", other)).count, 0,
                       "no static text reads the other provider's sentence", file: file, line: line)
        let notNow = app.buttons["coachHealthNotNow"]
        XCTAssertTrue(notNow.exists, "Not now exists", file: file, line: line)
        XCTAssertEqual(notNow.label, "Not now", file: file, line: line)
        let allow = app.buttons["coachHealthAllow"]
        XCTAssertTrue(allow.exists, "Allow exists", file: file, line: line)
        XCTAssertEqual(allow.label, "Allow", file: file, line: line)
        return cardTitle
    }

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
