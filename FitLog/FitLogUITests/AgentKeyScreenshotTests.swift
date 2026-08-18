import XCTest

/// Screenshot driver for the DEBUG-only agent API-key section on Settings (Phase 5.1 Build H). Dark
/// theme; `-uitestClearAgentKey` guarantees an empty starting state (the simulator Keychain persists
/// across launches). Captures the empty state, the key-present state (after Save), and the cleared
/// state (after Clear). It never asserts on any key value — the section never renders one.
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

        openSettings()
        // Scroll the WHOLE card into frame by revealing its last line (the caption), not just the header.
        XCTAssertTrue(reveal("server proxy"), "reached the debug key section")

        // 1) Empty state.
        XCTAssertTrue(app.staticTexts["No API key stored"].waitForExistence(timeout: 3))
        shot("settings-04-agent-key-empty-dark")

        // 2) Save a (fake) key → key-present state. Typed into a SecureField; never shown.
        let field = app.secureTextFields["agentKeyField"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        field.typeText("sk-fake-uitest-key-DO-NOT-USE")
        app.buttons["agentKeySave"].tap()
        XCTAssertTrue(app.staticTexts["API key stored on this device"].waitForExistence(timeout: 3))
        _ = reveal("server proxy")
        shot("settings-05-agent-key-present-dark")

        // 3) Clear → back to the empty state.
        app.buttons["agentKeyClear"].tap()
        XCTAssertTrue(app.staticTexts["No API key stored"].waitForExistence(timeout: 3))
        _ = reveal("server proxy")
        shot("settings-06-agent-key-cleared-dark")
    }

    // MARK: - Helpers

    @MainActor private func openSettings() {
        let gear = app.buttons["Settings"]
        if gear.waitForExistence(timeout: 3) { gear.tap() }
        _ = app.staticTexts["Settings"].waitForExistence(timeout: 4)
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
