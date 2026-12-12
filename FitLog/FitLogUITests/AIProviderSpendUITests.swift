import XCTest

/// P4 — the production surfaces price Coach spend at each turn's own model's list price (feature
/// "coach-claude-provider", slice 2, decisions 26 and 28). Seeded with `-uitestSeedAgentSpend`: three gpt-5.6-terra
/// turns (57,400 input, 3,000 output and 9,000 reasoning tokens in all) and the default $10 limit. At gpt-5.6-terra's
/// list price that is $0.26; at the old placeholder price it would read $0.19.
///
/// A. Developer Tools' Coach Spend group: "Last turn" priced by that turn's model, the month total, and the group's
///    last sentence — the new one, exactly, and never the old "Prices are placeholders" one. Picture: `settings-30`.
/// B. The Settings Coach row and the Coach screen's headline read the seeded month at list prices.
final class AIProviderSpendUITests: XCTestCase {

    let app = XCUIApplication()

    /// The Coach Spend group's last sentence, character for character (straight apostrophe, spaced em dash).
    private let spendSentence = "Reasoning tokens are billed and are included above. "
        + "Each turn is priced at its own model's list price \u{2014} an estimate, not a bill."

    /// The seeded turns' token lines ("in/out/reasoning", grouping commas stripped) → that turn's "Last turn" label at
    /// gpt-5.6-terra's list price (2 / 12 / 12 per million). Which turn is last depends on the seed's clamp early in a
    /// month, so any of the three may be the last.
    private let lastTurnLabels = [
        "12200/700/1300": "Last turn · $0.05",
        "26800/1400/5600": "Last turn · $0.14",
        "18400/900/2100": "Last turn · $0.07",
    ]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - A. The Coach Spend group (dark)

    @MainActor
    func testCoachSpendGroup_listPricesAndTheNewSentence_dark() throws {
        app.launchArguments = ["-uitestSeedAgentSpend", "-uitestDark", "-uitestClearAgentKey"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: UITestWait.nav), "Today appears")
        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsDeveloperToolsRow", title: "Developer Tools", in: app)

        let header = settingsElement("developerHeaderCoachSpend", in: app)
        bringOnSettingsScreen(header, in: app)
        XCTAssertTrue(header.appears(within: UITestWait.element), "the Coach Spend header")
        scrollSectionToTop(header, in: app)

        // The token line, and the "Last turn" figure that line's turn costs at its own model's price.
        let tokenLine = app.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "in ", " · out ")).firstMatch
        XCTAssertTrue(tokenLine.appears(within: UITestWait.element), "the last turn's token line")
        let counts = tokenLine.label.replacingOccurrences(of: ",", with: "")
            .components(separatedBy: CharacterSet.decimalDigits.inverted).filter { !$0.isEmpty }
        let key = counts.joined(separator: "/")
        guard let expected = lastTurnLabels[key] else {
            return XCTFail("the token line is not one of the seeded turns — it reads '\(tokenLine.label)'")
        }
        let lastTurn = settingsElement("agentSpendLastTurn", in: app)
        XCTAssertTrue(lastTurn.exists, "the 'Last turn' line")
        XCTAssertEqual(lastTurn.label, expected, "the last turn is priced at gpt-5.6-terra's list price")

        // The month total.
        let monthTotal = app.staticTexts.matching(
            NSPredicate(format: "label MATCHES %@", "^Month total · 69,?400 tokens across 3 turns$")).firstMatch
        XCTAssertTrue(monthTotal.exists, "'Month total · 69,400 tokens across 3 turns'")

        // The group's last sentence: the new one, exactly once; the old one nowhere.
        let sentences = app.staticTexts.matching(NSPredicate(format: "label == %@", spendSentence))
        XCTAssertEqual(sentences.count, 1, "exactly one '\(spendSentence)'")
        let oldSentence = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Prices are placeholders"))
        XCTAssertEqual(oldSentence.count, 0, "the old 'Prices are placeholders' sentence is gone")
        let sentence = sentences.firstMatch
        XCTAssertGreaterThan(sentence.frame.minY, monthTotal.frame.minY, "the sentence sits below the Month total line")
        let feedbackHeader = settingsElement("developerHeaderCoachFeedback", in: app)
        if feedbackHeader.exists {
            XCTAssertLessThan(sentence.frame.minY, feedbackHeader.frame.minY,
                              "the sentence sits above the Coach Feedback header")
        }

        XCTAssertTrue(isFullyVisible(header, in: app), "the Coach Spend header is in frame")
        XCTAssertTrue(isFullyVisible(lastTurn, in: app), "the 'Last turn' line is in frame")
        XCTAssertTrue(isFullyVisible(sentence, in: app), "the sentence is in frame")
        shot("settings-30-developer-tools-coach-spend-dark")
    }

    // MARK: - B. The Coach row and the Coach screen's headline

    @MainActor
    func testSeededSpend_coachRowAndHeadline_atListPrices() throws {
        app.launchArguments = ["-uitestSeedAgentSpend"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: UITestWait.nav), "Today appears")
        openSettingsFromToday(app)

        let row = settingsElement("settingsCoachRow", in: app)
        bringOnSettingsScreen(row, in: app)
        let text = settingsRowText("settingsCoachRow", in: app)
        XCTAssertTrue(text.contains("$0.26 of $10"), "the Coach row at list prices — got '\(text)'")
        XCTAssertFalse(text.contains("$0.19"), "not the placeholder price — got '\(text)'")

        openSettingsScreen(row: "settingsCoachRow", title: "Coach", in: app)
        let headline = app.staticTexts["coachUsageHeadline"]
        XCTAssertTrue(headline.appears(within: UITestWait.element), "the Usage headline")
        XCTAssertEqual(headline.label, "About $0.26 of $10 used this month")
    }

    // MARK: - Helpers

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
