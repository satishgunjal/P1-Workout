import XCTest

/// P24 on screen — the Golden Set screen's estimate follows the chosen model (feature "coach-claude-provider",
/// slice 10, decision 29; Anthropic's default model per feature "coach-claude-default", slice 1). Launched with
/// `-uitestGoldenSet`, so the runner is inert; Run is never tapped and nothing is sent. With the default choice
/// (OpenAI, `gpt-5.6-terra`) the screen reads "~$1.62" and its footnote "an estimated $1.62 total"; after picking
/// Anthropic on Developer Tools (`claude-sonnet-5-6`), the screen opened again reads "~$1.44" and "an estimated $1.44
/// total". The placeholder figure, $1.24, appears at neither moment. No picture.
///
/// A UI-test launch keeps the choice in memory, starting at the default (OpenAI), so nothing here is left behind.
final class AIProviderGoldenSetUITests: XCTestCase {

    let app = XCUIApplication()

    private let providers = ["OpenAI", "Anthropic"]
    private let modelIds = ["gpt-5.6-terra", "claude-sonnet-5-6", "claude-opus-5-6", "claude-haiku-5-5"]

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.appearance = .dark
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.appearance = .light
    }

    @MainActor
    func testGoldenSetEstimate_followsTheChosenModel() throws {
        app.launchArguments = ["-uitestGoldenSet", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: UITestWait.nav), "Today appears")
        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsDeveloperToolsRow", title: "Developer Tools", in: app)

        // 1. The default choice: terra's figure.
        openGoldenSet()
        assertEstimate(reads: "$1.62", never: ["$1.24"], "OpenAI chosen")
        backToDeveloperTools()

        // Developer Tools came back scrolled to its last group (the Golden Set row), so the AI Provider group at its top
        // is not in the hierarchy. Reopen it from the Settings main screen: a fresh Developer Tools opens at its top.
        goBackToSettings(from: "Developer Tools", in: app)
        openSettingsScreen(row: "settingsDeveloperToolsRow", title: "Developer Tools", in: app)

        // 2. Pick Anthropic: the Model row reads sonnet.
        pickSettingsMenuOption("Anthropic", row: "aiProviderPicker", among: providers, in: app)
        XCTAssertEqual(settingsRowValue("aiProviderPicker", among: providers, in: app), "Anthropic",
                       "the Provider row reads Anthropic")
        XCTAssertTrue(settingsPoll(timeout: UITestWait.element) {
            currentSettingsRowValue("aiModelPicker", among: modelIds, in: app) == "claude-sonnet-5-6"
        }, "the Model row reads claude-sonnet-5-6 — it reads '\(settingsRowText("aiModelPicker", in: app))'")

        // 3. The Golden Set again: sonnet's figure.
        openGoldenSet()
        assertEstimate(reads: "$1.44", never: ["$1.62", "$1.24"], "Anthropic chosen")
    }

    // MARK: - Helpers

    /// From Developer Tools, brings the Golden Set row (the last group's) on screen and opens the screen.
    @MainActor private func openGoldenSet(file: StaticString = #filePath, line: UInt = #line) {
        bringOnSettingsScreen(settingsElement("goldenSetRow", in: app), in: app, file: file, line: line)
        let row = elementContaining("Run the golden set")
        XCTAssertTrue(row.waitForExistence(timeout: UITestWait.element), "the golden-set row", file: file, line: line)
        row.tap()
        XCTAssertTrue(app.navigationBars["Golden Set"].waitForExistence(timeout: UITestWait.nav),
                      "the Golden Set screen opens", file: file, line: line)
    }

    /// From the Golden Set screen back to Developer Tools, by its bar's back button.
    @MainActor private func backToDeveloperTools(file: StaticString = #filePath, line: UInt = #line) {
        let bar = app.navigationBars["Golden Set"]
        XCTAssertTrue(bar.appears(within: UITestWait.nav), "on the Golden Set screen", file: file, line: line)
        let named = bar.buttons["Developer Tools"]
        let back = named.exists ? named : (bar.buttons["Back"].exists ? bar.buttons["Back"] : bar.buttons.element(boundBy: 0))
        XCTAssertTrue(back.exists, "the Golden Set screen has a back button", file: file, line: line)
        back.tap()
        XCTAssertTrue(app.navigationBars["Developer Tools"].appears(within: UITestWait.nav),
                      "back on Developer Tools", file: file, line: line)
    }

    /// The run controls' label reads exactly "~<figure>", the footnote contains "an estimated <figure> total", and no
    /// static text contains any of `never`.
    @MainActor private func assertEstimate(reads figure: String, never: [String], _ moment: String,
                                           file: StaticString = #filePath, line: UInt = #line) {
        let label = app.staticTexts.matching(NSPredicate(format: "label == %@", "~" + figure)).firstMatch
        XCTAssertTrue(label.waitForExistence(timeout: UITestWait.element),
                      "\(moment): a static text reads exactly '~\(figure)'", file: file, line: line)
        let footnote = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "an estimated \(figure) total")).firstMatch
        XCTAssertTrue(footnote.waitForExistence(timeout: UITestWait.element),
                      "\(moment): the footnote says 'an estimated \(figure) total'", file: file, line: line)
        for other in never {
            let found = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", other))
            XCTAssertEqual(found.count, 0, "\(moment): no static text shows '\(other)'", file: file, line: line)
        }
    }

    @MainActor private func elementContaining(_ text: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }
}
