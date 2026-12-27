import XCTest

/// P7 on screen — the AI Provider group on Settings → Developer Tools (feature "coach-claude-provider", slice 4,
/// decision 7; Claude's list per feature "coach-claude-default", slice 1, P3). The main Settings screen holds none of
/// the group. On Developer Tools the group comes first, above the API Key group: its header, the Provider menu reading
/// "Anthropic" and the Model menu reading "claude-sonnet-5-6" at launch (the app's default — feature
/// "coach-claude-default", slice 7, P13), and the exact footnote. The Provider menu offers exactly "OpenAI" then
/// "Anthropic"; picking OpenAI shows `gpt-5.6-terra`, and Anthropic again `claude-sonnet-5-6`; the Model menu offers
/// exactly the three Claude ids in order — `claude-sonnet-5-6`, `claude-opus-5-6`, `claude-haiku-5-5` — and no other id.
/// `claude-opus-5-6` picked, then OpenAI, then Anthropic again shows `claude-opus-5-6`; leaving the screen and coming
/// back keeps the choice. Pictures: `settings-32`, `settings-33`.
///
/// A UI-test launch keeps the choice in memory, starting at the default (Anthropic), so nothing here is left behind.
final class AIProviderGroupUITests: XCTestCase {

    let app = XCUIApplication()

    private let footnote = "Debug builds only. Coach uses this provider and model from your next question."
    private let providers = ["OpenAI", "Anthropic"]
    private let claudeIds = ["claude-sonnet-5-6", "claude-opus-5-6", "claude-haiku-5-5"]
    private var modelIds: [String] { ["gpt-5.6-terra"] + claudeIds }

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.appearance = .dark
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.appearance = .light
    }

    @MainActor
    func testAIProviderGroup_menusFollowTheProvider_andRememberTheModel_dark() throws {
        app.launchArguments = ["-uitestSeedAgentSpend", "-uitestDark", "-uitestClearAgentKey"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: UITestWait.nav), "Today appears")
        openSettingsFromToday(app)

        // 1. The main Settings screen holds none of the group.
        for id in ["developerHeaderAIProvider", "aiProviderPicker", "aiModelPicker", "aiProviderFootnote"] {
            XCTAssertFalse(settingsElement(id, in: app).exists, "'\(id)' is not on the main Settings screen")
        }
        XCTAssertEqual(footnoteTexts().count, 0, "the footnote is not on the main Settings screen")

        // 2. Developer Tools, not scrolled: the group comes first, in order, above the API Key header.
        openSettingsScreen(row: "settingsDeveloperToolsRow", title: "Developer Tools", in: app)
        let header = settingsElement("developerHeaderAIProvider", in: app)
        XCTAssertTrue(header.appears(within: UITestWait.element), "the AI Provider header")
        XCTAssertEqual(header.label.lowercased(), "ai provider")
        XCTAssertTrue(isOnSettingsScreen(header, in: app), "the AI Provider header is on screen — "
                      + settingsScreenFacts(header, in: app))
        var previous: (id: String, minY: CGFloat)?
        for id in ["developerHeaderAIProvider", "aiProviderPicker", "aiModelPicker", "aiProviderFootnote",
                   "developerHeaderAPIKey"] {
            let element = settingsElement(id, in: app)
            XCTAssertTrue(element.appears(within: UITestWait.element), "'\(id)' exists")
            let minY = element.frame.minY
            if let previous {
                XCTAssertLessThan(previous.minY, minY, "'\(previous.id)' sits above '\(id)'")
            }
            previous = (id, minY)
        }
        for id in ["developerHeaderAPIKey", "developerHeaderCoachSpend", "developerHeaderCoachFeedback",
                   "developerHeaderGoldenSet"] {
            let other = settingsElement(id, in: app)
            if other.exists {
                XCTAssertGreaterThan(other.frame.minY, header.frame.minY, "'\(id)' sits below the AI Provider header")
            }
        }

        // 3. The two rows at launch, nothing picked: the app's default, Anthropic, with claude-sonnet-5-6.
        let providerText = settingsRowText("aiProviderPicker", in: app)
        XCTAssertTrue(providerText.contains("Provider"), "the Provider row — got '\(providerText)'")
        XCTAssertEqual(settingsRowValue("aiProviderPicker", among: providers, in: app), "Anthropic",
                       "at launch the Provider row reads Anthropic")
        let modelText = settingsRowText("aiModelPicker", in: app)
        XCTAssertTrue(modelText.contains("Model"), "the Model row — got '\(modelText)'")
        XCTAssertEqual(settingsRowValue("aiModelPicker", among: modelIds, in: app), "claude-sonnet-5-6",
                       "at launch the Model row reads claude-sonnet-5-6")

        // 4. The footnote, exactly, once.
        XCTAssertEqual(settingsElement("aiProviderFootnote", in: app).label, footnote, "the footnote, exactly")
        XCTAssertEqual(footnoteTexts().count, 1, "exactly one static text reads the footnote")

        // 5. The Provider menu: exactly OpenAI, then Anthropic — no model id.
        openSettingsMenu(row: "aiProviderPicker", showing: "OpenAI", in: app)
        guard let openAI = lastHittableButton("OpenAI"), let anthropic = lastHittableButton("Anthropic") else {
            return XCTFail("the Provider menu shows a hittable 'OpenAI' and a hittable 'Anthropic'")
        }
        XCTAssertLessThan(openAI.frame.minY, anthropic.frame.minY, "OpenAI sits above Anthropic in the menu")
        for id in modelIds {
            XCTAssertNil(lastHittableButton(id), "the Provider menu offers no model — '\(id)' is not a hittable button")
        }

        // 6. Pick OpenAI from the open menu (never the option the row already shows): the Model row follows, to
        // gpt-5.6-terra. Then Anthropic again: claude-sonnet-5-6, as nothing was picked for it.
        pickSettingsMenuOption("OpenAI", row: "aiProviderPicker", among: providers, in: app)
        XCTAssertEqual(settingsRowValue("aiProviderPicker", among: providers, in: app), "OpenAI",
                       "the Provider row reads OpenAI")
        assertModelRow(reads: "gpt-5.6-terra", "after picking OpenAI")
        pickSettingsMenuOption("Anthropic", row: "aiProviderPicker", among: providers, in: app)
        XCTAssertEqual(settingsRowValue("aiProviderPicker", among: providers, in: app), "Anthropic",
                       "the Provider row reads Anthropic")
        assertModelRow(reads: "claude-sonnet-5-6", "after picking Anthropic")

        // 7. The picture: the menu gone, the group in frame.
        let modelRow = settingsElement("aiModelPicker", in: app)
        XCTAssertTrue(settingsPoll(timeout: UITestWait.element) { lastHittableButton("OpenAI") == nil },
                      "the Provider menu has closed")
        XCTAssertTrue(waitUntilHittable(modelRow, timeout: UITestWait.element), "the Model row can be tapped")
        for id in ["developerHeaderAIProvider", "aiProviderPicker", "aiModelPicker", "aiProviderFootnote"] {
            let element = settingsElement(id, in: app)
            XCTAssertTrue(isFullyVisible(element, in: app), "'\(id)' is fully visible — "
                          + settingsScreenFacts(element, in: app))
        }
        shot("settings-32-ai-provider-anthropic-dark")

        // 8. The Model menu: exactly the three Claude ids, in order.
        openSettingsMenu(row: "aiModelPicker", showing: "claude-sonnet-5-6", in: app)
        var lastMinY: (id: String, minY: CGFloat)?
        for id in claudeIds {
            guard let item = lastHittableButton(id) else {
                return XCTFail("the Model menu shows a hittable '\(id)'")
            }
            if let lastMinY {
                XCTAssertLessThan(lastMinY.minY, item.frame.minY, "'\(lastMinY.id)' sits above '\(id)' in the menu")
            }
            lastMinY = (id, item.frame.minY)
        }
        let offered = Set(app.buttons
            .matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "claude-", "gpt-"))
            .allElementsBoundByIndex.filter { $0.exists && $0.isHittable }.map { $0.label })
        XCTAssertEqual(offered, Set(claudeIds), "the Model menu offers exactly the three Claude ids")
        if let opus = lastHittableButton("claude-opus-5-6") {
            XCTAssertTrue(frameSettles(opus), "the opus item's frame settles before the picture")
        }
        shot("settings-33-ai-provider-model-menu-dark")

        // 9. Pick opus.
        pickSettingsMenuOption("claude-opus-5-6", row: "aiModelPicker", among: modelIds, in: app)
        assertModelRow(reads: "claude-opus-5-6", "after picking opus")

        // 10. OpenAI: its one model.
        pickSettingsMenuOption("OpenAI", row: "aiProviderPicker", among: providers, in: app)
        XCTAssertEqual(settingsRowValue("aiProviderPicker", among: providers, in: app), "OpenAI",
                       "the Provider row reads OpenAI")
        assertModelRow(reads: "gpt-5.6-terra", "after picking OpenAI")

        // 11. Anthropic again: opus is remembered.
        pickSettingsMenuOption("Anthropic", row: "aiProviderPicker", among: providers, in: app)
        assertModelRow(reads: "claude-opus-5-6", "after picking Anthropic again")

        // 12. Leave and come back: the choice is kept.
        goBackToSettings(from: "Developer Tools", in: app)
        openSettingsScreen(row: "settingsDeveloperToolsRow", title: "Developer Tools", in: app)
        XCTAssertTrue(settingsPoll(timeout: UITestWait.element) {
            currentSettingsRowValue("aiProviderPicker", among: providers, in: app) == "Anthropic"
        }, "reopened, the Provider row reads Anthropic — it reads '\(settingsRowText("aiProviderPicker", in: app))'")
        assertModelRow(reads: "claude-opus-5-6", "reopened")
    }

    // MARK: - Helpers

    /// The static texts whose label is exactly the footnote (an NSPredicate: XCUITest refuses a subscript lookup by a
    /// long string).
    @MainActor private func footnoteTexts() -> XCUIElementQuery {
        app.staticTexts.matching(NSPredicate(format: "label == %@", footnote))
    }

    /// The last hittable button labelled exactly `label` — a menu item comes after the rows in the tree — or nil.
    @MainActor private func lastHittableButton(_ label: String) -> XCUIElement? {
        app.buttons.matching(NSPredicate(format: "label == %@", label))
            .allElementsBoundByIndex.filter { $0.exists && $0.isHittable }.last
    }

    /// Waits up to the element wait for the Model row to read `id` among the four ids; fails the test when it doesn't.
    @MainActor private func assertModelRow(reads id: String, _ moment: String,
                                           file: StaticString = #filePath, line: UInt = #line) {
        let reached = settingsPoll(timeout: UITestWait.element) {
            currentSettingsRowValue("aiModelPicker", among: modelIds, in: app) == id
        }
        XCTAssertTrue(reached, "\(moment): the Model row reads '\(id)' — it reads "
                      + "'\(settingsRowText("aiModelPicker", in: app))'", file: file, line: line)
    }

    /// Reads `element`'s frame every 0.25 seconds until three reads in a row are equal and non-empty, for at most 3
    /// seconds; returns whether it settled.
    @MainActor private func frameSettles(_ element: XCUIElement) -> Bool {
        var reads: [CGRect] = []
        let deadline = Date().addingTimeInterval(3)
        while true {
            let frame = element.exists ? element.frame : .zero
            reads.append(frame)
            if reads.count >= 3, !frame.isEmpty, reads.suffix(3).allSatisfy({ $0 == frame }) { return true }
            if Date() >= deadline { return false }
            Thread.sleep(forTimeInterval: 0.25)
        }
    }

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
