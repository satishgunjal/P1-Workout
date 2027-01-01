import XCTest

/// The line under a gray Log Set, Update or Add that says a band label is missing (feature "trust-fixes", slice 5, P23
/// and P24; docs/features/load-model.md "Entering a load"): on screen only while the button is disabled for that reason,
/// with the text of its own button. On the `-uitestSeedBand` history — the custom band exercise "Band Pull-Apart", one
/// finished workout of yesterday with two working sets, each Green × 15. Dark via `-uitestDark`.
///
/// The exercise's id, and so its variation key, is made afresh at every launch: rows and "Add Set" are found by the
/// beginning and the end of their identifiers. Helpers copied (not referenced) from `TrustFixesFailureMessageUITests`,
/// `LoggerTotalsStripUITests`, `LoggerDeleteRefillUITests` and `SessionDetailAddSetUITests`.
///
/// That the button's VoiceOver hint is the same text is not tested: XCUITest cannot read a hint.
final class TrustFixesBandReasonUITests: XCTestCase {

    private let app = XCUIApplication()
    private let exerciseName = "Band Pull-Apart"
    private let logText = "Enter a band label to log this set"
    private let updateText = "Enter a band label to update this set"
    private let addText = "Enter a band label to add this set"

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.appearance = .dark
    }

    override func tearDownWithError() throws {
        // Discard the active session a logger test leaves, so later tests start clean.
        let clean = XCUIApplication()
        clean.launchArguments = ["-uitestClean"]
        clean.launch()
        clean.terminate()
        XCUIDevice.shared.appearance = .light
    }

    // MARK: - The logger (P23)

    /// P23 — Log Set with its label cleared is gray and the line under it says why; a typed label, and a tapped
    /// quick-pick chip, each take the line away. Saves `trust-fixes-04-logger-band-reason-dark`. PLANT: no line, a line
    /// that stays after a label is there, or another button's text → RED.
    @MainActor
    func testLogger_logSetSaysWhy_untilALabelIsThere() throws {
        openLoggerOnTheBandExercise()
        let log = app.buttons["Log Set"]
        assertFree(log, "Log Set on opening, pre-filled 'Green'")

        clear(loggerField)
        assertBlocked(log, saying: logText, "Log Set with no label")
        closeKeyboard(loggerField)
        assertLine(logText, isUnder: log, centredOn: { log.frame })
        scrollUntilFullyVisible(reason(logText), in: app)
        XCTAssertTrue(isFullyVisible(log, in: app), "Log Set is fully visible: \(log.frame)")
        XCTAssertTrue(isFullyVisible(reason(logText), in: app), "the line is fully visible")
        XCTAssertFalse(log.isEnabled, "Log Set is still gray in the picture")
        settleForPicture()
        shot("trust-fixes-04-logger-band-reason-dark")

        typeLabel("Red", into:loggerField)
        assertFree(log, "Log Set after a label was typed")

        clear(loggerField)
        assertBlocked(log, saying: logText, "Log Set with the label cleared again")
        closeKeyboard(loggerField)
        let chip = app.buttons["Green"].firstMatch
        XCTAssertTrue(chip.appears(within: UITestWait.element), "the quick-pick chip 'Green'")
        revealAtTop(chip, "the quick-pick chip 'Green'")
        chip.tap()
        XCTAssertTrue(poll { (self.loggerField.value as? String) == "Green" }, "the chip fills the label")
        assertFree(log, "Log Set after the chip was tapped")
    }

    /// P23 — the edit card's Update with its label cleared is gray and the line under the row of Cancel · Delete ·
    /// Update says why; a typed label takes it away. PLANT: no line, a line that stays, or Log Set's text → RED.
    @MainActor
    func testLoggerEditCard_updateSaysWhy_untilALabelIsTyped() throws {
        openLoggerOnTheBandExercise()
        logWarmUp()
        openRow1ForEdit()
        let update = app.buttons["Update"]
        XCTAssertTrue(poll { (self.loggerField.value as? String) == "Green" }, "the edit card holds the set's label")
        assertFree(update, "Update on opening the edit")

        clear(loggerField)
        assertBlocked(update, saying: updateText, "Update with no label")
        closeKeyboard(loggerField)
        let cancel = try onTheRow(of: update, "Cancel")
        let delete = try onTheRow(of: update, "Delete")
        XCTAssertTrue(delete.isEnabled, "Delete is not gray")
        assertLine(updateText, isUnder: update, centredOn: { cancel.frame.union(update.frame) })

        typeLabel("Red", into:loggerField)
        assertFree(update, "Update after a label was typed")
    }

    // MARK: - History (P24)

    /// P24 — the Edit Set sheet's Update. Saves `trust-fixes-05-history-edit-set-band-reason-dark`. PLANT: no line, a
    /// line that stays, or Add's text on this sheet → RED.
    @MainActor
    func testHistoryEditSet_updateSaysWhy_untilALabelIsTyped() throws {
        openTheWorkoutInEditMode()
        let row1 = greenRows(ending: "-1-Green × 15").firstMatch
        XCTAssertTrue(row1.appears(within: UITestWait.element), "row 1 reads 'Green × 15'")
        XCTAssertTrue(scrollUntilHittable(row1, in: app), "row 1 can be tapped")
        row1.tap()
        let sheetBar = app.navigationBars["Edit Set"]
        XCTAssertTrue(sheetBar.appears(within: UITestWait.nav), "the Edit Set sheet opens")

        checkSheet(button: "Update", says: updateText, picture: "trust-fixes-05-history-edit-set-band-reason-dark")
        cancelSheet(sheetBar)
    }

    /// P24 — the Add Set sheet's Add. Saves `trust-fixes-06-history-add-set-band-reason-dark`. PLANT: no line, a line
    /// that stays, or Update's text on this sheet → RED.
    @MainActor
    func testHistoryAddSet_addSaysWhy_untilALabelIsTyped() throws {
        openTheWorkoutInEditMode()
        let addSet = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "sessionDetailAddSet-"))
            .firstMatch
        XCTAssertTrue(addSet.appears(within: UITestWait.element), "the card's 'Add Set'")
        XCTAssertTrue(scrollUntilHittable(addSet, in: app), "'Add Set' can be tapped")
        addSet.tap()
        let sheetBar = app.navigationBars["Add Set"]
        XCTAssertTrue(sheetBar.appears(within: UITestWait.nav), "the Add Set sheet opens")

        checkSheet(button: "Add", says: addText, picture: "trust-fixes-06-history-add-set-band-reason-dark")
        cancelSheet(sheetBar)
    }

    /// The steps both sheets share: enabled with no line, cleared → gray with the line (the picture), typed → enabled
    /// with no line.
    @MainActor
    private func checkSheet(button label: String, says text: String, picture: String,
                            file: StaticString = #filePath, line: UInt = #line) {
        let button = actions.buttons[label]
        XCTAssertTrue(button.appears(within: UITestWait.element), "the sheet's '\(label)'", file: file, line: line)
        XCTAssertEqual(sheetField.value as? String, "Green", "the sheet holds the label", file: file, line: line)
        assertFree(button, "\(label) on opening the sheet", file: file, line: line)

        clear(sheetField, file: file, line: line)
        assertBlocked(button, saying: text, "\(label) with no label", file: file, line: line)
        closeKeyboard(sheetField, file: file, line: line)
        let cancel = actions.buttons["Cancel"]
        XCTAssertTrue(cancel.exists, "the sheet's 'Cancel'", file: file, line: line)
        assertLine(text, isUnder: button, centredOn: { cancel.frame.union(button.frame) }, file: file, line: line)
        // `isFullyVisible` subtracts the tab bar behind the sheet, so the whole screen is the measure here.
        XCTAssertTrue(app.frame.contains(button.frame), "\(label) is on screen: \(button.frame)", file: file, line: line)
        XCTAssertTrue(app.frame.contains(reason(text).frame), "the line is on screen: \(reason(text).frame)",
                      file: file, line: line)
        XCTAssertEqual(actions.buttons.count, 2, "the bar still holds two buttons", file: file, line: line)
        settleForPicture(file: file, line: line)
        shot(picture)

        typeLabel("Red", into:sheetField, file: file, line: line)
        assertFree(button, "\(label) after a label was typed", file: file, line: line)
    }

    // MARK: - Elements

    @MainActor private var loggerField: XCUIElement { app.textFields["Band label"] }
    @MainActor private var sheetField: XCUIElement { app.textFields["editSetBandField"] }
    @MainActor private var actions: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "editSetActions").firstMatch
    }

    /// The static text that reads exactly `text`.
    @MainActor private func reason(_ text: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label == %@", text)).firstMatch
    }

    /// Row 1 of the logger's only card (one set is logged).
    @MainActor private var loggerRow1: XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@",
                                             "loggedSetRow-", "-1")).firstMatch
    }

    /// The session detail's set rows, in edit mode, whose identifier ends with `suffix`.
    @MainActor private func greenRows(ending suffix: String) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@",
                                         "sessionDetailSetRow-", suffix))
    }

    /// The button labelled exactly `label` on the same row as `button`.
    @MainActor
    private func onTheRow(of button: XCUIElement, _ label: String) throws -> XCUIElement {
        let midY = button.frame.midY
        let found = app.buttons.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex
            .first { abs($0.frame.midY - midY) < 2 }
        return try XCTUnwrap(found, "the edit card shows '\(label)' beside '\(button.label)'")
    }

    // MARK: - Assertions

    /// `button` is enabled and none of the three texts is on screen. Waits, then checks exactly.
    @MainActor
    private func assertFree(_ button: XCUIElement, _ what: String,
                            file: StaticString = #filePath, line: UInt = #line) {
        _ = poll { button.exists && button.isEnabled }
        XCTAssertTrue(button.exists, "\(what): the button exists", file: file, line: line)
        XCTAssertTrue(button.isEnabled, "\(what): enabled", file: file, line: line)
        for text in [logText, updateText, addText] {
            XCTAssertTrue(reason(text).disappears(within: UITestWait.element), "\(what): no '\(text)'",
                          file: file, line: line)
        }
    }

    /// `button` is gray and, of the three texts, exactly `text` is on screen. Waits, then checks exactly.
    @MainActor
    private func assertBlocked(_ button: XCUIElement, saying text: String, _ what: String,
                               file: StaticString = #filePath, line: UInt = #line) {
        _ = poll { button.exists && !button.isEnabled }
        XCTAssertTrue(button.exists, "\(what): the button exists", file: file, line: line)
        XCTAssertFalse(button.isEnabled, "\(what): not enabled", file: file, line: line)
        XCTAssertTrue(reason(text).appears(within: UITestWait.element), "\(what): '\(text)'", file: file, line: line)
        for other in [logText, updateText, addText] where other != text {
            XCTAssertFalse(reason(other).exists, "\(what): not '\(other)'", file: file, line: line)
        }
    }

    /// The line stands under `button`, no more than 30 points below it, its middle on the middle of `row`. The frames
    /// are read again until they settle, then checked.
    @MainActor
    private func assertLine(_ text: String, isUnder button: XCUIElement, centredOn row: () -> CGRect,
                            file: StaticString = #filePath, line: UInt = #line) {
        let element = reason(text)
        _ = poll {
            let gap = element.frame.minY - button.frame.maxY
            return gap >= 0 && gap <= 30 && abs(element.frame.midX - row().midX) <= 2
        }
        let lineFrame = element.frame
        let buttonFrame = button.frame
        XCTAssertGreaterThanOrEqual(lineFrame.minY, buttonFrame.maxY, "the line is under the button", file: file, line: line)
        XCTAssertLessThanOrEqual(lineFrame.minY - buttonFrame.maxY, 30, "directly under it", file: file, line: line)
        XCTAssertEqual(lineFrame.midX, row().midX, accuracy: 2, "the line is centred", file: file, line: line)
    }

    // MARK: - The band field

    /// The field holds no text: no value, an empty one, or its placeholder (an empty field reports it as its value).
    @MainActor
    private func isEmpty(_ field: XCUIElement) -> Bool {
        guard let text = field.value as? String, !text.isEmpty else { return true }
        return text == "e.g. Green"
    }

    /// Empties the field: taps its trailing edge (the text is centred in a full-width field, so the cursor lands after
    /// the last character) and deletes one character per character read — up to 3 passes. Leaves the field focused.
    @MainActor
    private func clear(_ field: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(field.appears(within: UITestWait.element), "the band field", file: file, line: line)
        revealAtTop(field, "the band field", file: file, line: line)
        for _ in 0..<3 {
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
            if !isEmpty(field), let current = field.value as? String {
                field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
            }
            if poll(2, { self.isEmpty(field) }) { break }
        }
        XCTAssertTrue(isEmpty(field), "the band field is empty — it reads '\(field.value as? String ?? "nil")'",
                      file: file, line: line)
    }

    /// Types `label` into the empty field and closes the keyboard.
    @MainActor
    private func typeLabel(_ label: String, into field: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        field.typeText(label)
        XCTAssertTrue(poll { (field.value as? String) == label },
                      "the band field reads '\(label)' — it reads '\(field.value as? String ?? "nil")'",
                      file: file, line: line)
        closeKeyboard(field, file: file, line: line)
    }

    /// A return typed into the focused one-line field closes the keyboard.
    @MainActor
    private func closeKeyboard(_ field: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        field.typeText("\n")
        XCTAssertTrue(app.keyboards.firstMatch.disappears(within: UITestWait.element), "the keyboard closes",
                      file: file, line: line)
    }

    // MARK: - The logger

    /// Starts a workout (the logger opens on Bench Press) and chooses the band exercise.
    @MainActor
    private func openLoggerOnTheBandExercise(file: StaticString = #filePath, line: UInt = #line) {
        launch()
        let start = app.buttons["Start Workout"]
        XCTAssertTrue(start.appears(within: UITestWait.nav), "Start Workout", file: file, line: line)
        start.tap()
        XCTAssertTrue(app.buttons["Log Set"].appears(within: UITestWait.nav), "the logger opens", file: file, line: line)

        let picker = app.buttons["Bench Press"].firstMatch
        XCTAssertTrue(picker.appears(within: UITestWait.element), "the exercise picker reads 'Bench Press'",
                      file: file, line: line)
        revealAtTop(picker, "the exercise picker", file: file, line: line)
        picker.tap()
        let choice = app.sheets.buttons[exerciseName]
        XCTAssertTrue(choice.appears(within: UITestWait.element), "the dialog offers '\(exerciseName)'",
                      file: file, line: line)
        choice.tap()
        XCTAssertTrue(choice.disappears(within: UITestWait.element), "the dialog closed", file: file, line: line)
        XCTAssertTrue(app.buttons[exerciseName].firstMatch.appears(within: UITestWait.element),
                      "the exercise picker reads '\(exerciseName)'", file: file, line: line)
        XCTAssertTrue(loggerField.appears(within: UITestWait.element), "the band field", file: file, line: line)
        _ = poll { (self.loggerField.value as? String) == "Green" }
        XCTAssertEqual(loggerField.value as? String, "Green", "last time's label is pre-filled", file: file, line: line)
    }

    /// Logs one warm-up with the pre-filled label and reps: a working set would start the rest card.
    @MainActor
    private func logWarmUp(file: StaticString = #filePath, line: UInt = #line) {
        tapChoice("Warmup", among: ["Working", "Warmup"], in: app, limit: UITestWait.element,
                  message: "'Warmup' is selected after the tap", file: file, line: line)
        let log = app.buttons["Log Set"]
        revealAtTop(log, "Log Set", file: file, line: line)
        log.tap()
        XCTAssertTrue(loggerRow1.appears(within: UITestWait.element), "the warm-up is logged", file: file, line: line)
        XCTAssertEqual(loggerRow1.label, "Green × 15", "row 1's notation", file: file, line: line)
    }

    @MainActor
    private func openRow1ForEdit(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(scrollUntilHittable(loggerRow1, in: app), "row 1 can be tapped", file: file, line: line)
        loggerRow1.tap()
        XCTAssertTrue(app.buttons["Update"].appears(within: UITestWait.element), "the edit card shows Update",
                      file: file, line: line)
    }

    // MARK: - History

    /// History tab → the seeded workout's row → "Edit"; its card shows two rows that read "Green × 15".
    @MainActor
    private func openTheWorkoutInEditMode(file: StaticString = #filePath, line: UInt = #line) {
        launch()
        let tab = app.tabBars.buttons["History"]
        XCTAssertTrue(tab.appears(within: UITestWait.nav), "the History tab", file: file, line: line)
        tab.tap()
        XCTAssertTrue(app.staticTexts["History"].appears(within: UITestWait.nav), "History opens", file: file, line: line)
        let row = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", exerciseName)).firstMatch
        _ = row.appears(within: UITestWait.element)
        var swipes = 0
        while !(row.exists && row.isHittable) && swipes < 8 {
            scroller(in: app).swipeUp()
            swipes += 1
        }
        XCTAssertTrue(row.exists && row.isHittable, "the History row of '\(exerciseName)' can be tapped",
                      file: file, line: line)
        row.tap()
        let edit = app.navigationBars.buttons["Edit"]
        XCTAssertTrue(edit.appears(within: UITestWait.nav), "the session detail opens with 'Edit'", file: file, line: line)
        edit.tap()
        XCTAssertTrue(app.navigationBars.buttons["Done"].appears(within: UITestWait.element), "edit mode shows 'Done'",
                      file: file, line: line)
        assertTwoGreenRows(file: file, line: line)
    }

    @MainActor
    private func assertTwoGreenRows(file: StaticString = #filePath, line: UInt = #line) {
        _ = poll { self.greenRows(ending: "-Green × 15").count == 2 }
        XCTAssertEqual(greenRows(ending: "-Green × 15").count, 2, "two rows read 'Green × 15'", file: file, line: line)
    }

    /// The sheet's Cancel: the sheet closes and nothing was stored.
    @MainActor
    private func cancelSheet(_ bar: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        actions.buttons["Cancel"].tap()
        XCTAssertTrue(bar.disappears(within: UITestWait.element), "Cancel closes the sheet", file: file, line: line)
        assertTwoGreenRows(file: file, line: line)
    }

    // MARK: - Helpers

    @MainActor
    private func launch() {
        app.launchArguments = ["-uitestSeedBand", "-uitestDark"]
        app.launch()
    }

    /// Polls `condition` every quarter second until it holds; returns whether it did within `timeout` seconds.
    @MainActor
    private func poll(_ timeout: TimeInterval = UITestWait.element, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() >= deadline { return false }
            Thread.sleep(forTimeInterval: 0.25)
        }
        return true
    }

    /// Swipes the screen down until `target` can be tapped; fails the test when it never can.
    @MainActor
    private func revealAtTop(_ target: XCUIElement, _ what: String,
                             file: StaticString = #filePath, line: UInt = #line) {
        var swipes = 0
        while !target.isHittable && swipes < 6 {
            scroller(in: app).swipeDown()
            swipes += 1
        }
        XCTAssertTrue(target.isHittable, "\(what) is on screen and can be tapped", file: file, line: line)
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
