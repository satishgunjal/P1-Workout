import XCTest

/// P16 — Settings → Coach's Permissions group on screen (feature "coach-health-readiness", decisions 31 to 35;
/// docs/features/settings-export.md "The Coach screen").
///
/// In a UI-test launch on a clean store (the consent store is the launch's in-memory one, so no real record is read or
/// written): the first header is Permissions, above Usage; the Workout Data and Health Data switches, both off; with
/// nothing picked, the Anthropic footnote exactly (the app's default — feature "coach-claude-default", slice 7, P16).
/// Each switch turned on shows its alert — its Anthropic sentence, exactly Cancel and Allow — and only Allow turns it
/// on; Workout Data off goes off with no alert; Health Data off shows "Turn Off Health Data?" with exactly Cancel and
/// Turn Off, and Cancel leaves it on. With OpenAI picked on Developer Tools, the footnote and the Health alert name
/// OpenAI. Pictures `settings-34`, `settings-35`, `settings-36`.
///
/// It NEVER taps "Turn Off" or "Clear": the conversation cutoff lives in the simulator's real UserDefaults and would
/// leak into other tests.
final class SettingsCoachPermissionsUITests: XCTestCase {

    let app = XCUIApplication()
    private let providers = ["OpenAI", "Anthropic"]

    private let openAIFootnote = "What Coach may send to the OpenAI API to answer your questions. Turning Health Data off also clears your Coach conversation."
    private let anthropicFootnote = "What Coach may send to Anthropic's Claude API to answer your questions. Turning Health Data off also clears your Coach conversation."
    private let anthropicWorkout = "To answer, Coach sends your logged sets, notes, dates, and body weight to Anthropic's Claude API. Nothing is sent until you allow it."
    private let openAIHealth = "To answer, Coach sends your readiness and the Apple Health figures behind it — sleep, HRV, heart rate, respiratory rate, wrist temperature, blood oxygen, active energy, exercise time and steps — to the OpenAI API. Nothing is sent until you allow it."
    private let anthropicHealth = "To answer, Coach sends your readiness and the Apple Health figures behind it — sleep, HRV, heart rate, respiratory rate, wrist temperature, blood oxygen, active energy, exercise time and steps — to Anthropic's Claude API. Nothing is sent until you allow it."
    private let turnOffMessage = "Coach stops reading your Health data. Your Coach conversation is cleared too, because earlier answers may hold Health figures — nothing is deleted, and this can't be undone here."

    private let workoutID = "coachWorkoutDataToggle"
    private let healthID = "coachHealthDataToggle"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testPermissionsGroup_switchesAndAlerts_dark() throws {
        app.launchArguments = ["-uitestClean", "-uitestDark"]
        app.launch()
        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsCoachRow", title: "Coach", in: app)

        // The first header is Permissions, above Usage and every other Coach header on screen.
        let header = settingsElement("coachHeaderPermissions", in: app)
        XCTAssertTrue(header.appears(within: UITestWait.element), "the Permissions header")
        XCTAssertEqual(header.label.lowercased(), "permissions")
        let usageHeader = settingsElement("coachHeaderUsage", in: app)
        XCTAssertTrue(usageHeader.appears(within: UITestWait.element), "the Usage header")
        XCTAssertLessThan(header.frame.minY, usageHeader.frame.minY, "Permissions sits above Usage")
        for id in ["coachHeaderMemory", "coachHeaderConversation", "coachHeaderData"] {
            let other = settingsElement(id, in: app)
            if other.exists {
                XCTAssertLessThan(header.frame.minY, other.frame.minY, "Permissions sits above '\(id)'")
            }
        }

        // Both switches, labelled and off; nothing picked, so the Anthropic footnote, exactly.
        for (id, label) in [(workoutID, "Workout Data"), (healthID, "Health Data")] {
            let toggle = settingsSwitch(id, in: app)
            XCTAssertTrue(toggle.appears(within: UITestWait.element), "the '\(id)' switch")
            XCTAssertEqual(toggle.label, label, "the '\(id)' switch's label")
            XCTAssertEqual(readSettingsSwitch(id, in: app), false, "'\(label)' reads off on a clean launch")
        }
        let footnote = settingsElement("coachPermissionsFootnote", in: app)
        XCTAssertTrue(footnote.appears(within: UITestWait.element), "the Permissions footnote")
        XCTAssertEqual(footnote.label, anthropicFootnote, "the Anthropic footnote, exactly")

        for (name, element) in [("the Permissions header", header), ("Workout Data", settingsSwitch(workoutID, in: app)),
                                ("Health Data", settingsSwitch(healthID, in: app)), ("the footnote", footnote)] {
            XCTAssertTrue(isOnSettingsScreen(element, in: app), "\(name) is on screen — "
                          + settingsScreenFacts(element, in: app))
        }
        shot("settings-34-coach-permissions-dark")

        // Health Data on → its alert; the picture; Cancel → still off.
        tapSwitchForAlert(healthID, alert: "Send Health data to AI?")
        var alert = assertConfirmationAlert("Send Health data to AI?", message: anthropicHealth, action: "Allow",
                                            in: app)
        assertAlertSettled(alert, action: "Allow")
        shot("settings-35-coach-health-allow-alert-dark")
        answer(alert, "Cancel")
        assertSwitch(healthID, reads: false, "Cancel leaves Health Data off")

        // Health Data on again → Allow → on.
        tapSwitchForAlert(healthID, alert: "Send Health data to AI?")
        alert = assertConfirmationAlert("Send Health data to AI?", message: anthropicHealth, action: "Allow", in: app)
        answer(alert, "Allow")
        assertSwitch(healthID, reads: true, "Allow turns Health Data on")

        // Workout Data on → its alert → Allow → on.
        tapSwitchForAlert(workoutID, alert: "Send workout data to AI?")
        alert = assertConfirmationAlert("Send workout data to AI?", message: anthropicWorkout, action: "Allow",
                                        in: app)
        answer(alert, "Allow")
        assertSwitch(workoutID, reads: true, "Allow turns Workout Data on")

        // Workout Data off → off, with no alert.
        setSettingsSwitch(workoutID, on: false, in: app)
        XCTAssertEqual(readSettingsSwitch(workoutID, in: app), false, "Workout Data reads off")
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 3), "Workout Data off shows no alert")
        XCTAssertEqual(app.alerts.count, 0, "no alert")
        XCTAssertEqual(readSettingsSwitch(healthID, in: app), true, "Health Data is still on")

        // Health Data off → "Turn Off Health Data?"; the picture; Cancel → still on. Never Turn Off.
        tapSwitchForAlert(healthID, alert: "Turn Off Health Data?")
        alert = assertConfirmationAlert("Turn Off Health Data?", message: turnOffMessage, action: "Turn Off", in: app)
        assertAlertSettled(alert, action: "Turn Off")
        shot("settings-36-coach-health-off-alert-dark")
        answer(alert, "Cancel")
        assertSwitch(healthID, reads: true, "Cancel leaves Health Data on")
    }

    @MainActor
    func testPermissionsGroup_withOpenAIChosen_namesOpenAI() throws {
        app.launchArguments = ["-uitestClean"]
        app.launch()

        // Settings → Developer Tools: pick OpenAI, then back to Settings → Coach.
        openSettingsFromToday(app)
        openSettingsScreen(row: "settingsDeveloperToolsRow", title: "Developer Tools", in: app)
        XCTAssertEqual(settingsRowValue("aiProviderPicker", among: providers, in: app), "Anthropic",
                       "before the pick the Provider row reads Anthropic")
        pickSettingsMenuOption("OpenAI", row: "aiProviderPicker", among: providers, in: app)
        XCTAssertEqual(settingsRowValue("aiProviderPicker", among: providers, in: app), "OpenAI",
                       "the Provider row reads OpenAI")
        goBackToSettings(from: "Developer Tools", in: app)
        openSettingsScreen(row: "settingsCoachRow", title: "Coach", in: app)

        let footnote = settingsElement("coachPermissionsFootnote", in: app)
        XCTAssertTrue(footnote.appears(within: UITestWait.element), "the Permissions footnote")
        XCTAssertEqual(footnote.label, openAIFootnote, "the OpenAI footnote, exactly")

        tapSwitchForAlert(healthID, alert: "Send Health data to AI?")
        let alert = assertConfirmationAlert("Send Health data to AI?", message: openAIHealth, action: "Allow",
                                            in: app)
        answer(alert, "Cancel")
        assertSwitch(healthID, reads: false, "Cancel leaves Health Data off")
    }

    // MARK: - Helpers

    /// Taps the switch `id` ONCE — its inner switch when it has one — for the alert titled `title`. The tap is sent
    /// again only while the screen shows no change (the same switch value, no alert), so a slow first tap is never
    /// followed by a second one that lands.
    @MainActor private func tapSwitchForAlert(_ id: String, alert title: String,
                                              file: StaticString = #filePath, line: UInt = #line) {
        let toggle = settingsSwitch(id, in: app)
        XCTAssertTrue(toggle.appears(within: UITestWait.element), "the '\(id)' switch exists", file: file, line: line)
        guard bringOnSettingsScreen(toggle, in: app, file: file, line: line) else { return }
        let inner = toggle.switches.firstMatch
        let target = inner.exists ? inner : toggle
        XCTAssertTrue(waitUntilHittable(target, timeout: UITestWait.element), "the '\(id)' switch can be tapped",
                      file: file, line: line)
        tapUntilTaken(target, limit: UITestWait.element, message: "'\(id)' shows '\(title)'",
                      reading: {
                          let value = toggle.exists ? "\(toggle.value ?? "nil")" : "no switch"
                          return "switch value \(value); alerts \(app.alerts.count)"
                      },
                      taken: { app.alerts[title].exists },
                      file: file, line: line)
    }

    /// Before an alert's picture: the alert is there and both its buttons can be tapped (it has finished appearing),
    /// each wholly inside the window.
    @MainActor private func assertAlertSettled(_ alert: XCUIElement, action: String,
                                               file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(alert.exists, "the alert is showing", file: file, line: line)
        let window = stableWindowFrame(in: app)
        for name in ["Cancel", action] {
            let button = alert.buttons[name]
            XCTAssertTrue(waitUntilHittable(button, timeout: UITestWait.element), "'\(name)' can be tapped",
                          file: file, line: line)
            XCTAssertTrue(window.contains(button.frame), "'\(name)' is wholly on screen — frame \(button.frame), "
                          + "window \(window)", file: file, line: line)
        }
    }

    /// Taps `button` on `alert` and checks the alert goes.
    @MainActor private func answer(_ alert: XCUIElement, _ button: String,
                                   file: StaticString = #filePath, line: UInt = #line) {
        let target = alert.buttons[button]
        XCTAssertTrue(waitUntilHittable(target, timeout: UITestWait.element), "'\(button)' can be tapped",
                      file: file, line: line)
        target.tap()
        XCTAssertTrue(alert.disappears(within: UITestWait.element), "'\(button)' closes the alert",
                      file: file, line: line)
    }

    /// Waits up to 4 s for the switch `id` to read `wanted`, then reads it.
    @MainActor private func assertSwitch(_ id: String, reads wanted: Bool, _ message: String,
                                         file: StaticString = #filePath, line: UInt = #line) {
        let toggle = settingsSwitch(id, in: app)
        _ = settingsPoll(timeout: 4) { (toggle.value as? String) == (wanted ? "1" : "0") }
        XCTAssertEqual(readSettingsSwitch(id, in: app, file: file, line: line), wanted, message, file: file, line: line)
    }

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
