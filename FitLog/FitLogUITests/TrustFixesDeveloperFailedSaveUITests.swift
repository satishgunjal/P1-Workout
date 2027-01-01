import XCTest

/// The switch "Fail the next save" on Settings → Developer Tools (feature "trust-fixes", slice 8, P32;
/// docs/features/settings-export.md, "The Developer Tools screen"): its group is the last one, the switch off, with its
/// footnote; turned on, it makes one Start fail and is off again. No launch argument makes the save fail here: the switch
/// does. Dark via `-uitestDark`. Helpers copied (not referenced) from `TrustFixesSessionUITests` and
/// `TrustFixesBandReasonUITests`.
final class TrustFixesDeveloperFailedSaveUITests: XCTestCase {

    private let app = XCUIApplication()
    private let headerID = "developerHeaderFailedSave"
    private let switchID = "failNextSaveSwitch"
    private let footnoteID = "failNextSaveFootnote"
    private let footnote = "Debug builds only. The next save of a set, an RIR change, a workout start or finish, or a voice "
        + "recording fails once, on purpose, and this switch turns itself off. Nothing is written by the failed save."
    private let startText = "Couldn't start the workout — please try again"

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.appearance = .dark
    }

    override func tearDownWithError() throws {
        // Discard the active session a test leaves, so later tests start clean.
        let clean = XCUIApplication()
        clean.launchArguments = ["-uitestClean"]
        clean.launch()
        clean.terminate()
        XCUIDevice.shared.appearance = .light
    }

    // MARK: - The tests

    /// P32 — the group stands under the Golden Set row: its header, its switch, off, and its footnote, word for word.
    /// Saves `trust-fixes-07-developer-tools-failed-save-dark`. PLANT: the group placed above Golden Set → RED.
    @MainActor
    func testDeveloperTools_failedSaveGroup_isLast_switchOff_withItsFootnote() throws {
        launchToday()
        openDeveloperTools()
        bringOnSettingsScreen(settingsElement("developerHeaderGoldenSet", in: app), in: app)
        walkSettingsList(["developerHeaderGoldenSet", "goldenSetRow", headerID, switchID, footnoteID], in: app)
        scrollToTheEnd()

        let goldenRow = settingsElement("goldenSetRow", in: app)
        let header = settingsElement(headerID, in: app)
        XCTAssertTrue(goldenRow.exists, "the Golden Set row is still there at the end of the list")
        XCTAssertTrue(header.exists, "the group's header")
        XCTAssertGreaterThanOrEqual(header.frame.minY, goldenRow.frame.maxY,
                                    "the header \(header.frame) lies under the Golden Set row \(goldenRow.frame)")
        XCTAssertEqual(header.label, "Test a Failed Save", "the header, exactly")

        let toggle = settingsSwitch(switchID, in: app)
        XCTAssertTrue(toggle.exists, "the switch")
        XCTAssertEqual(toggle.label, "Fail the next save", "the switch's label, exactly")
        XCTAssertEqual(toggle.value as? String, "0", "the switch is off")
        let footnotes = app.staticTexts.matching(NSPredicate(format: "label == %@", footnote))
        XCTAssertEqual(footnotes.count, 1, "one static text reads the footnote, word for word")

        for id in [headerID, switchID, footnoteID] {
            let element = settingsElement(id, in: app)
            XCTAssertTrue(isOnSettingsScreen(element, in: app), "'\(id)' is fully visible — "
                          + settingsScreenFacts(element, in: app))
        }
        settleForPicture()
        shot("trust-fixes-07-developer-tools-failed-save-dark")
    }

    /// P32 — with the switch on, Start Workout fails once: the message shows and no logger opens; the switch is then off,
    /// and the next Start opens the logger. PLANT: a switch that stays on after it fired → RED.
    @MainActor
    func testSwitchOn_startFailsOnce_opensNoLogger_andTheSwitchIsOffAgain() throws {
        launchToday()
        openDeveloperTools()
        // The last group of a lazy List: the switch is not in the tree until the list is scrolled to it.
        bringOnSettingsScreen(settingsElement(switchID, in: app), in: app)
        setSettingsSwitch(switchID, on: true, in: app)
        XCTAssertEqual(settingsSwitch(switchID, in: app).value as? String, "1", "the switch is on")
        closeSettings()

        tapStart()

        XCTAssertTrue(message(startText).appears(within: UITestWait.element), "the message shows")
        XCTAssertFalse(app.buttons["Log Set"].exists, "the logger is not on screen")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(app.buttons["Log Set"].exists, "nor 2 seconds later")

        // The message lies over Today's gear button: tap it away first.
        message(startText).tap()
        XCTAssertTrue(message(startText).disappears(within: UITestWait.element), "the tapped message goes")

        openDeveloperTools()
        bringOnSettingsScreen(settingsElement(switchID, in: app), in: app)
        XCTAssertEqual(settingsSwitch(switchID, in: app).value as? String, "0", "the switch is off again")
        closeSettings()

        tapStart()
        XCTAssertTrue(app.buttons["Log Set"].appears(within: UITestWait.nav), "the next Start opens the logger")
        XCTAssertFalse(message(startText).exists, "with no message")
    }

    // MARK: - Elements

    /// The failure message that reads exactly `text`.
    @MainActor private func message(_ text: String) -> XCUIElement {
        app.buttons.matching(identifier: "failureMessage").matching(NSPredicate(format: "label == %@", text)).firstMatch
    }

    @MainActor private var startButton: XCUIElement { app.buttons["Start Workout"] }

    // MARK: - Acting

    /// Launches on an empty store and waits for Today's Start Workout.
    @MainActor
    private func launchToday(file: StaticString = #filePath, line: UInt = #line) {
        app.launchArguments = ["-uitestClean", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: UITestWait.nav), "Today opens", file: file, line: line)
        XCTAssertTrue(startButton.appears(within: UITestWait.element), "with Start Workout", file: file, line: line)
    }

    /// Today → Settings → Developer Tools.
    @MainActor
    private func openDeveloperTools(file: StaticString = #filePath, line: UInt = #line) {
        openSettingsFromToday(app, file: file, line: line)
        openSettingsScreen(row: "settingsDeveloperToolsRow", title: "Developer Tools", in: app, file: file, line: line)
    }

    /// Developer Tools → Settings → Done → Today.
    @MainActor
    private func closeSettings(file: StaticString = #filePath, line: UInt = #line) {
        goBackToSettings(from: "Developer Tools", in: app, file: file, line: line)
        let done = app.buttons["Done"]
        XCTAssertTrue(done.appears(within: UITestWait.element), "Settings has a Done button", file: file, line: line)
        done.tap()
        XCTAssertTrue(app.navigationBars["Settings"].disappears(within: UITestWait.nav), "Settings closes",
                      file: file, line: line)
    }

    @MainActor
    private func tapStart(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(startButton.appears(within: UITestWait.element), "Today offers Start Workout", file: file, line: line)
        XCTAssertTrue(waitUntilHittable(startButton, timeout: UITestWait.element), "Start Workout can be tapped",
                      file: file, line: line)
        startButton.tap()
    }

    /// Steps down until the footnote stops moving: the end of the list, the whole last group in frame.
    @MainActor
    private func scrollToTheEnd() {
        let last = settingsElement(footnoteID, in: app)
        var lastY = last.frame.minY
        for _ in 0..<8 {
            nudge(app, down: false)
            let y = last.frame.minY
            if y == lastY { break }
            lastY = y
        }
    }

    // MARK: - Pictures

    /// No keyboard, and the screen has come to rest.
    @MainActor
    private func settleForPicture(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(app.keyboards.count, 0, "no keyboard in the picture", file: file, line: line)
        Thread.sleep(forTimeInterval: 1)
    }

    /// A screenshot is only taken when no SYSTEM alert (SpringBoard's) is on screen, as in `CoachScreenshotTests`.
    @MainActor private func assertNoSystemAlert(before name: String) {
        let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        XCTAssertFalse(alert.exists,
                       "a system alert is on screen, so '\(name)' would show it instead of the app: \(alert.exists ? alert.label : "")")
    }

    @MainActor private func shot(_ name: String) {
        assertNoSystemAlert(before: name)
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
