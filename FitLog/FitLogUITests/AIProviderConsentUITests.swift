import XCTest

/// P10 on screen — the consent prompt's sentence follows the chosen provider (feature "coach-claude-provider",
/// slice 5, decision 13; the default per feature "coach-claude-default", slice 7, P14). In one launch where consent is
/// not granted and nothing was picked, the first send shows "Send workout data to AI?" with the Anthropic sentence and
/// no text naming OpenAI (picture: `coach-17`, at this first prompt); after OpenAI is picked on Settings → Developer
/// Tools, the next send shows the OpenAI sentence and no text naming Anthropic, with both buttons.
///
/// Nothing is sent anywhere: `-uitestCoachConsentPrompt` scripts the provider and starts with consent not granted, and
/// Allow is never tapped. A UI-test launch keeps the provider choice in memory, starting at the default (Anthropic), so
/// nothing here is left behind.
final class AIProviderConsentUITests: XCTestCase {

    let app = XCUIApplication()

    private let heading = "Send workout data to AI?"
    private let openAISentence =
        "To answer, Coach sends your logged sets, notes, dates, and body weight to the OpenAI API. Nothing is sent until you allow it."
    private let anthropicSentence =
        "To answer, Coach sends your logged sets, notes, dates, and body weight to Anthropic's Claude API. Nothing is sent until you allow it."
    private let declinedLine = "Coach needs to send your workout data to answer. You can allow it any time."
    private let providers = ["OpenAI", "Anthropic"]

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.appearance = .dark
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.appearance = .light
    }

    @MainActor
    func testConsentPrompt_sentenceFollowsTheChosenProvider_dark() throws {
        app.launchArguments = ["-uitestDark", "-uitestClearAgentTurns", "-uitestCoachConsentPrompt"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: UITestWait.nav), "Today appears")

        // 1. Coach, a starter, send.
        openCoach()
        let starter = app.buttons["coachStarter-ask-last-session"]
        XCTAssertTrue(starter.appears(within: UITestWait.element), "the starter is on the empty Coach screen")
        starter.tap()
        app.buttons["coachSendButton"].tap()

        // 2. The prompt, nothing picked: the app's default, Anthropic's sentence — and nothing names OpenAI.
        assertPrompt(shows: anthropicSentence, notShowing: openAISentence, noTextContaining: "OpenAI",
                     "with nothing picked")

        // 3. The picture: the heading, the sentence and both buttons fully in view.
        let headingText = app.staticTexts[heading]
        scrollUntilFullyVisible(headingText, in: app)
        let sentence = app.staticTexts.matching(NSPredicate(format: "label == %@", anthropicSentence)).firstMatch
        XCTAssertTrue(isFullyVisible(sentence, in: app), "the Anthropic sentence is fully visible")
        for id in ["coachConsentDeclineButton", "coachConsentAllowButton"] {
            XCTAssertTrue(isFullyVisible(app.buttons[id], in: app), "'\(id)' is fully visible")
        }
        shot("coach-17-consent-prompt-anthropic-dark")

        // 4. Not now: the line after it, and the prompt is gone.
        app.buttons["coachConsentDeclineButton"].tap()
        let declined = app.staticTexts.matching(NSPredicate(format: "label == %@", declinedLine)).firstMatch
        XCTAssertTrue(declined.appears(within: UITestWait.element), "the line after 'Not now' shows")
        XCTAssertTrue(app.staticTexts[heading].disappears(within: UITestWait.element), "the prompt's heading is gone")

        // 5. Close Coach; Today → Settings → Developer Tools; pick OpenAI.
        app.buttons["coachCloseButton"].tap()
        XCTAssertTrue(app.buttons["coachCloseButton"].disappears(within: UITestWait.nav), "Coach closes")
        let today = app.tabBars.buttons["Today"]
        if today.exists { today.tap() }
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: UITestWait.nav), "back on Today")
        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsDeveloperToolsRow", title: "Developer Tools", in: app)
        XCTAssertEqual(settingsRowValue("aiProviderPicker", among: providers, in: app), "Anthropic",
                       "before the pick the Provider row reads Anthropic")
        pickSettingsMenuOption("OpenAI", row: "aiProviderPicker", among: providers, in: app)
        XCTAssertEqual(settingsRowValue("aiProviderPicker", among: providers, in: app), "OpenAI",
                       "the Provider row reads OpenAI")

        // 6. Back to Settings, Done, and Coach again.
        goBackToSettings(from: "Developer Tools", in: app)
        let done = app.buttons["Done"]
        XCTAssertTrue(done.appears(within: UITestWait.element), "Settings has a Done button")
        done.tap()
        XCTAssertTrue(app.navigationBars["Settings"].disappears(within: UITestWait.nav), "Settings closes")
        openCoach()

        // 7. Send — the question is still in the field, or typed again.
        let send = app.buttons["coachSendButton"]
        XCTAssertTrue(send.appears(within: UITestWait.element), "the send button exists")
        if !send.isEnabled {
            let field = app.textFields["coachInputField"].exists
                ? app.textFields["coachInputField"] : app.textViews["coachInputField"]
            XCTAssertTrue(field.appears(within: UITestWait.element), "the input field is reachable")
            field.tap()
            field.typeText("How did my last session go?")
            XCTAssertTrue(send.isEnabled, "typed text enables send")
        }
        send.tap()

        // 8. The prompt, with OpenAI's sentence — and nothing names Anthropic; both buttons are there.
        assertPrompt(shows: openAISentence, notShowing: anthropicSentence, noTextContaining: "Anthropic",
                     "with OpenAI picked")
    }

    // MARK: - Helpers

    /// Opens Coach from its tab-bar slot; fails the test when the cover doesn't show.
    @MainActor private func openCoach(file: StaticString = #filePath, line: UInt = #line) {
        app.tabBars.buttons["Coach"].tap()
        XCTAssertTrue(app.buttons["coachCloseButton"].appears(within: UITestWait.nav), "the Coach cover is presented",
                      file: file, line: line)
    }

    /// The prompt is showing: its heading, exactly one static text reading `expected`, none reading `other`, none
    /// containing `forbidden`, and both buttons.
    @MainActor private func assertPrompt(shows expected: String, notShowing other: String,
                                         noTextContaining forbidden: String, _ moment: String,
                                         file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.staticTexts[heading].appears(within: UITestWait.element),
                      "\(moment): the consent prompt appears", file: file, line: line)
        let exact = app.staticTexts.matching(NSPredicate(format: "label == %@", expected))
        XCTAssertTrue(exact.firstMatch.appears(within: UITestWait.element),
                      "\(moment): the sentence reads exactly '\(expected)'", file: file, line: line)
        XCTAssertEqual(exact.count, 1, "\(moment): exactly one static text reads the sentence", file: file, line: line)
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", other)).count, 0,
                       "\(moment): no static text reads '\(other)'", file: file, line: line)
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", forbidden)).count, 0,
                       "\(moment): no static text contains '\(forbidden)'", file: file, line: line)
        XCTAssertTrue(app.buttons["coachConsentAllowButton"].exists, "\(moment): Allow exists", file: file, line: line)
        XCTAssertTrue(app.buttons["coachConsentDeclineButton"].exists, "\(moment): Not now exists",
                      file: file, line: line)
    }

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
