import XCTest

/// P5 and P6 on screen — the Anthropic key slot (feature "coach-claude-provider", slice 3, decisions 8, 9 and 10).
///
/// A. Developer Tools' API Key group holds two key blocks in order — "OpenAI" then "Anthropic", each with its presence
///    line, its field and placeholder, Save and Clear — and one footnote under both. A save in the Anthropic block
///    changes only the Anthropic presence line; Clear returns it to empty. Picture: `settings-31`.
/// B. `-uitestClearAgentKey` clears BOTH keys: two saved keys survive a relaunch without it and are gone after one
///    with it.
///
/// Every value typed is a fake; no test reads a key back — the screen never shows one. Each test leaves both Keychain
/// items empty.
final class AIProviderKeyUITests: XCTestCase {

    let app = XCUIApplication()

    private let anthropicFake = "fake-anthropic-uitest-key-DO-NOT-USE"
    private let openAIFake = "fake-openai-uitest-key-DO-NOT-USE"
    private let storedText = "API key stored on this device"
    private let emptyText = "No API key stored"

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.appearance = .dark
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.appearance = .light
    }

    // MARK: - A. The two blocks, in order; the Anthropic block's save and clear (dark)

    @MainActor
    func testAPIKeyGroup_twoBlocksInOrder_anthropicSaveAndClear_dark() throws {
        app.launchArguments = ["-uitestSeedAgentSpend", "-uitestDark", "-uitestClearAgentKey"]
        openDeveloperTools()

        // The order, top to bottom; each Clear in its Save's row band.
        let order = ["developerHeaderAPIKey", "agentKeyLabel", "agentKeyStatus", "agentKeyField", "agentKeySave",
                     "anthropicKeyLabel", "anthropicKeyStatus", "anthropicKeyField", "anthropicKeySave"]
        let footnote = footnoteText()
        XCTAssertTrue(footnote.appears(within: UITestWait.element), "the footnote")
        var previous: (name: String, minY: CGFloat)?
        for (name, element) in order.map({ ($0, settingsElement($0, in: app)) }) + [("the footnote", footnote)] {
            XCTAssertTrue(element.appears(within: UITestWait.element), "'\(name)' exists")
            let minY = element.frame.minY
            if let previous {
                XCTAssertLessThan(previous.minY, minY, "'\(previous.name)' sits above '\(name)'")
            }
            previous = (name, minY)
        }
        for (save, clear) in [("agentKeySave", "agentKeyClear"), ("anthropicKeySave", "anthropicKeyClear")] {
            let saveFrame = app.buttons[save].frame
            let clearButton = app.buttons[clear]
            XCTAssertTrue(clearButton.exists, "'\(clear)' exists")
            let clearFrame = clearButton.frame
            XCTAssertTrue(clearFrame.minY < saveFrame.maxY && clearFrame.maxY > saveFrame.minY,
                          "'\(clear)' sits in the row band of '\(save)' — \(clearFrame) vs \(saveFrame)")
        }

        // The labels, the placeholders, one footnote.
        XCTAssertEqual(settingsElement("agentKeyLabel", in: app).label, "OpenAI")
        XCTAssertEqual(settingsElement("anthropicKeyLabel", in: app).label, "Anthropic")
        XCTAssertEqual(placeholder(of: "agentKeyField"), "Paste OpenAI API key")
        XCTAssertEqual(placeholder(of: "anthropicKeyField"), "Paste Anthropic API key")
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "server proxy")).count, 1,
                       "exactly one footnote, under both blocks")

        // Both empty: both read "No API key stored", and no Save or Clear is enabled.
        assertStatus("agentKeyStatus", reads: emptyText, "both empty")
        assertStatus("anthropicKeyStatus", reads: emptyText, "both empty")
        for id in ["agentKeySave", "agentKeyClear", "anthropicKeySave", "anthropicKeyClear"] {
            XCTAssertFalse(app.buttons[id].isEnabled, "both empty: '\(id)' is not enabled")
        }

        // Save a fake key in the Anthropic block — one plain tap.
        typeKey(anthropicFake, block: "anthropicKey")
        let save = app.buttons["anthropicKeySave"]
        XCTAssertTrue(settingsPoll(timeout: UITestWait.element) { save.isEnabled }, "Save is enabled once a key is typed")
        assertCanBeTapped(save, "the Anthropic Save")
        save.tap()

        assertStatus("anthropicKeyStatus", reads: storedText, "after the Anthropic save")
        assertStatus("agentKeyStatus", reads: emptyText, "after the Anthropic save, OpenAI")
        XCTAssertFalse(app.buttons["agentKeyClear"].isEnabled, "the OpenAI Clear stays disabled: its key is not stored")
        XCTAssertTrue(app.buttons["anthropicKeyClear"].isEnabled, "the Anthropic Clear is enabled")
        let field = app.secureTextFields["anthropicKeyField"]
        let fieldValue = (field.value as? String) ?? ""
        XCTAssertFalse(fieldValue.contains(anthropicFake), "the field no longer holds the value")
        XCTAssertTrue(fieldValue.isEmpty || fieldValue == "Paste Anthropic API key",
                      "the field is empty after Save — it reads '\(fieldValue)'")
        XCTAssertFalse(save.isEnabled, "Save is disabled again: the field was emptied")
        assertValueNowhere(anthropicFake)

        // The picture.
        bringOnSettingsScreen(footnote, in: app)
        let header = settingsElement("developerHeaderAPIKey", in: app)
        if !isOnSettingsScreen(header, in: app) { bringOnSettingsScreen(header, in: app) }
        for (name, element) in [("the API Key header", header),
                                ("agentKeyStatus", app.staticTexts["agentKeyStatus"]),
                                ("anthropicKeyStatus", app.staticTexts["anthropicKeyStatus"]),
                                ("anthropicKeyField", field)] {
            XCTAssertTrue(isFullyVisible(element, in: app), "\(name) is fully visible — "
                          + settingsScreenFacts(element, in: app))
        }
        shot("settings-31-agent-key-anthropic-present-dark")

        // Clear the Anthropic block — one plain tap.
        let clear = app.buttons["anthropicKeyClear"]
        raiseBlock(labelID: "anthropicKeyLabel")
        assertCanBeTapped(clear, "the Anthropic Clear")
        clear.tap()
        assertStatus("anthropicKeyStatus", reads: emptyText, "after the Anthropic clear")
        assertStatus("agentKeyStatus", reads: emptyText, "after the Anthropic clear, OpenAI")
    }

    // MARK: - B. `-uitestClearAgentKey` clears both keys

    @MainActor
    func testClearAgentKeyArgument_clearsBothKeys() throws {
        // Whatever happens below, leave both Keychain items empty.
        addTeardownBlock { @MainActor in
            let cleaner = XCUIApplication()
            cleaner.launchArguments = ["-uitestClearAgentKey"]
            cleaner.launch()
            // Not an assertion: lets the launch handling (which clears the keys) finish before the app is closed.
            _ = cleaner.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav)
            cleaner.terminate()
        }

        // Launch 1: cleared, then both keys saved.
        app.launchArguments = ["-uitestSeedAgentSpend", "-uitestClearAgentKey"]
        openDeveloperTools()
        assertStatus("agentKeyStatus", reads: emptyText, "launch 1, cleared")
        assertStatus("anthropicKeyStatus", reads: emptyText, "launch 1, cleared")
        saveKey(openAIFake, block: "agentKey")
        assertStatus("agentKeyStatus", reads: storedText, "launch 1, after the OpenAI save")
        saveKey(anthropicFake, block: "anthropicKey")
        assertStatus("anthropicKeyStatus", reads: storedText, "launch 1, after the Anthropic save")
        assertStatus("agentKeyStatus", reads: storedText, "launch 1, both saved")
        app.terminate()

        // Launch 2: no clear argument — both keys are still stored.
        app.launchArguments = ["-uitestSeedAgentSpend"]
        openDeveloperTools()
        assertStatus("agentKeyStatus", reads: storedText, "launch 2, without the clear argument")
        assertStatus("anthropicKeyStatus", reads: storedText, "launch 2, without the clear argument")
        app.terminate()

        // Launch 3: the clear argument — both keys are gone.
        app.launchArguments = ["-uitestSeedAgentSpend", "-uitestClearAgentKey"]
        openDeveloperTools()
        assertStatus("agentKeyStatus", reads: emptyText, "launch 3, with the clear argument")
        assertStatus("anthropicKeyStatus", reads: emptyText, "launch 3, with the clear argument")
    }

    // MARK: - Helpers

    /// Launches with the arguments already set, and opens Settings → Developer Tools.
    @MainActor private func openDeveloperTools(file: StaticString = #filePath, line: UInt = #line) {
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: UITestWait.nav), "Today appears", file: file, line: line)
        openSettingsFromToday(app, file: file, line: line)
        openSettingsScreen(row: "settingsDeveloperToolsRow", title: "Developer Tools", in: app, file: file, line: line)
    }

    /// The API Key group's footnote: the static text containing "server proxy".
    @MainActor private func footnoteText() -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "server proxy")).firstMatch
    }

    /// A secure field's placeholder: `placeholderValue`, falling back to `value`.
    @MainActor private func placeholder(of id: String) -> String {
        let field = app.secureTextFields[id]
        guard field.exists else { return "no field '\(id)'" }
        if let placeholder = field.placeholderValue, !placeholder.isEmpty { return placeholder }
        return (field.value as? String) ?? ""
    }

    /// Waits until the presence line `id` reads exactly `text` — matched by identifier AND label, since the two lines
    /// can read the same words; fails the test when it doesn't.
    @MainActor private func assertStatus(_ id: String, reads text: String, _ moment: String,
                                         file: StaticString = #filePath, line: UInt = #line) {
        let match = app.staticTexts.matching(NSPredicate(format: "identifier == %@ AND label == %@", id, text)).firstMatch
        let current = app.staticTexts[id]
        XCTAssertTrue(match.appears(within: UITestWait.element),
                      "\(moment): '\(id)' reads '\(text)' — it reads '\(current.exists ? current.label : "nothing")'",
                      file: file, line: line)
    }

    /// Types `value` into the block's secure field (`<prefix>Field`), once it can be tapped — after first raising the
    /// block near the top of the screen (`raiseBlock`), so that its field, Save and Clear sit above the software
    /// keyboard the typing brings up.
    @MainActor private func typeKey(_ value: String, block prefix: String, file: StaticString = #filePath,
                                    line: UInt = #line) {
        let id = prefix + "Field"
        let field = app.secureTextFields[id]
        XCTAssertTrue(field.appears(within: UITestWait.element), "the field '\(id)'", file: file, line: line)
        raiseBlock(labelID: prefix + "Label", file: file, line: line)
        XCTAssertTrue(scrollUntilHittable(field, in: app), "the field '\(id)' can be tapped", file: file, line: line)
        field.tap()
        field.typeText(value)
    }

    /// Types `value` into the block's field and taps its Save once, with a plain tap.
    @MainActor private func saveKey(_ value: String, block prefix: String, file: StaticString = #filePath,
                                    line: UInt = #line) {
        typeKey(value, block: prefix, file: file, line: line)
        let save = app.buttons[prefix + "Save"]
        XCTAssertTrue(settingsPoll(timeout: UITestWait.element) { save.isEnabled }, "'\(prefix)Save' is enabled",
                      file: file, line: line)
        assertCanBeTapped(save, "'\(prefix)Save'", file: file, line: line)
        save.tap()
    }

    /// `button` can be tapped: hittable within a short wait (the keyboard may still be sliding in). Fails the test with
    /// the screen facts when it is not. The caller then taps once.
    @MainActor private func assertCanBeTapped(_ button: XCUIElement, _ name: String,
                                              file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(settingsPoll(timeout: 3) { button.exists && button.isHittable },
                      "\(name) can be tapped — " + settingsScreenFacts(button, in: app), file: file, line: line)
    }

    /// Scrolls the Developer Tools list so the key block whose label is `labelID` sits near the top of the screen:
    /// the label on screen with its top within the upper fifth of the area below the screen's navigation bar. Brought
    /// on screen with the shared `bringOnSettingsScreen`, then moved up in short drags (`shortDrag`, about a tenth of
    /// the window — shorter than the band, so it never jumps past it); stops early when the list can scroll no
    /// further. Fails the test when the label is not on screen at the end.
    ///
    /// WHY: the software keyboard covers the lower part of the screen and does not go away in this List — neither a
    /// tap on the label nor a short drag dismisses it (measured at slice 4's capture, 2026-12-12). With the AI Provider
    /// group above the API Key group, a block left where the list opens has its Save under the keyboard. Raised near
    /// the top, the block's field, Save and Clear sit above it.
    @MainActor private func raiseBlock(labelID: String, file: StaticString = #filePath, line: UInt = #line) {
        let label = settingsElement(labelID, in: app)
        guard bringOnSettingsScreen(label, in: app, file: file, line: line) else { return }
        var lastMinY = CGFloat.nan
        var stalled = 0
        for _ in 0..<20 {
            let window = stableWindowFrame(in: app)
            let top = settingsScreenTop(in: app, window: window)
            let highEnough = top + (window.maxY - top) * 0.2
            guard label.exists else {                      // gone above the top: come back down a little
                shortDrag(contentUp: false)
                continue
            }
            let minY = label.frame.minY
            if minY < top - 1 {                            // partly under the navigation bar
                shortDrag(contentUp: false)
                continue
            }
            if minY <= highEnough { break }
            if minY == lastMinY {
                stalled += 1
                if stalled >= 2 { break }                  // the end of the list: it moves no further
            } else {
                stalled = 0
            }
            lastMinY = minY
            shortDrag(contentUp: true)
        }
        XCTAssertTrue(isOnSettingsScreen(label, in: app), "'\(labelID)' is on screen near the top — "
                      + settingsScreenFacts(label, in: app), file: file, line: line)
    }

    /// A short drag on the list, about a tenth of the window, in the upper half of the screen — above the software
    /// keyboard, so it never presses a key. `contentUp` moves the list's content up (shows what is further down).
    @MainActor private func shortDrag(contentUp: Bool) {
        let upper = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30))
        let lower = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.40))
        let (from, to) = contentUp ? (lower, upper) : (upper, lower)
        from.press(forDuration: 0.05, thenDragTo: to)
    }

    /// No element on screen shows `value` in its label.
    @MainActor private func assertValueNowhere(_ value: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", value)).count, 0,
                       "no static text contains the value", file: file, line: line)
        XCTAssertEqual(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", value)).count, 0,
                       "no element's label contains the value", file: file, line: line)
    }

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
