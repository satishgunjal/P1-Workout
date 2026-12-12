import XCTest

/// Screenshot driver for the DEBUG-only agent API-key group on Settings → Developer Tools (Phase 5.1 Build H).
/// Dark theme; `-uitestClearAgentKey` guarantees an empty starting state for BOTH key blocks (the simulator Keychain
/// persists across launches). Captures the OpenAI block's three states — empty, key present (after Save), and cleared
/// (after Clear) — while the Anthropic block, below it, stays empty throughout. The group holds two presence lines that
/// can read the same words, so each state is read from `agentKeyStatus` by identifier AND label. It never asserts on
/// any key value — the group never renders one. The Anthropic block's own save and clear: `AIProviderKeyUITests`.
final class AgentKeyScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
        XCUIDevice.shared.appearance = .dark
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.appearance = .light
    }

    @MainActor
    func testAgentKeySectionStates() throws {
        app.launchArguments = ["-uitestSeedHistory", "-uitestDark", "-uitestClearAgentKey"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))

        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsDeveloperToolsRow", title: "Developer Tools", in: app)
        // Scroll the WHOLE group into frame by revealing its last line (the caption), not just the header.
        XCTAssertTrue(reveal("server proxy"), "reached the API Key group")

        // 1) Empty state.
        XCTAssertTrue(status("agentKeyStatus", reads: "No API key stored").waitForExistence(timeout: 3))
        assertAnthropicStillEmpty("empty")
        assertInFrame("empty")
        shot("settings-04-agent-key-empty-dark")

        // 2) Save a (fake) key → key-present state. Typed into a SecureField; never shown.
        let field = app.secureTextFields["agentKeyField"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        field.typeText("sk-fake-uitest-key-DO-NOT-USE")
        app.buttons["agentKeySave"].tap()
        XCTAssertTrue(status("agentKeyStatus", reads: "API key stored on this device").waitForExistence(timeout: 3))
        assertAnthropicStillEmpty("present")
        _ = reveal("server proxy")
        assertInFrame("present")
        shot("settings-05-agent-key-present-dark")

        // 3) Clear → back to the empty state.
        app.buttons["agentKeyClear"].tap()
        XCTAssertTrue(status("agentKeyStatus", reads: "No API key stored").waitForExistence(timeout: 3))
        assertAnthropicStillEmpty("cleared")
        _ = reveal("server proxy")
        assertInFrame("cleared")
        shot("settings-06-agent-key-cleared-dark")
    }

    // MARK: - Helpers

    /// The static text carrying identifier `id` whose label is exactly `text` — both at once, since the OpenAI and
    /// Anthropic presence lines can read the same words.
    @MainActor private func status(_ id: String, reads text: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "identifier == %@ AND label == %@", id, text)).firstMatch
    }

    /// The Anthropic block is untouched by the OpenAI block's save and clear: it reads "No API key stored".
    @MainActor private func assertAnthropicStillEmpty(_ state: String, file: StaticString = #filePath,
                                                      line: UInt = #line) {
        let anthropic = app.staticTexts["anthropicKeyStatus"]
        XCTAssertTrue(status("anthropicKeyStatus", reads: "No API key stored").waitForExistence(timeout: 3),
                      "\(state): the Anthropic block reads 'No API key stored' — it reads "
                      + "'\(anthropic.exists ? anthropic.label : "nothing")'", file: file, line: line)
    }

    /// What every picture shows: the OpenAI presence line and the Anthropic key field, each fully in frame.
    @MainActor private func assertInFrame(_ state: String, file: StaticString = #filePath, line: UInt = #line) {
        let openAIStatus = app.staticTexts["agentKeyStatus"]
        if !isOnSettingsScreen(openAIStatus, in: app) { bringOnSettingsScreen(openAIStatus, in: app, file: file, line: line) }
        for (name, element) in [("agentKeyStatus", openAIStatus),
                                ("anthropicKeyField", app.secureTextFields["anthropicKeyField"])] {
            XCTAssertTrue(isFullyVisible(element, in: app) && isOnSettingsScreen(element, in: app),
                          "\(state): '\(name)' is fully visible — " + settingsScreenFacts(element, in: app),
                          file: file, line: line)
        }
    }

    /// Swipe up until an element whose label CONTAINS `text` is hittable (no fixed swipe count).
    @MainActor private func reveal(_ text: String, maxSwipes: Int = 10) -> Bool {
        let target = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
        var tries = 0
        while !target.isHittable && tries < maxSwipes {
            app.swipeUp()
            tries += 1
        }
        return target.exists
    }

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
