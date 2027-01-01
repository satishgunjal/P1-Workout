import XCTest

/// Editing one set of a finished workout (`docs/features/history.md` "Editing a finished workout", properties P7 —
/// the row part —, P9, P10 and P11 of the feature "history-edit-finished-workout"). In edit mode every set row is one
/// button, "Edit set n"; it opens the Edit Set sheet — the naming line, Working / Warmup, the load, the reps, the RIR
/// chips, and Cancel / Update, no Delete. Update saves and closes the sheet with the screen still in edit mode; Cancel
/// saves nothing; on a pull-up the sheet chooses BW / Added / Assisted itself, the sign from the mode; a failed save
/// keeps the sheet open with the typed values while the row behind it shows what is stored.
///
/// Seed (`-uitestSeedHistory`), in pounds: two days ago, Bench Press — Flat · Barbell 135 × 8 (RIR 2), 145 × 6 (RIR 1)
/// with a note, Incline · Barbell 95 × 10, 105 × 8; four days ago, Squat 225 × 5, 245 × 3 and Deadlift 315 × 3; nine
/// days ago, Pull-up · Standard · Neutral BW × 8, +25 × 5, −20 × 6 (the History row "Pull-up" matches first).
/// `-uitestFailFirstSetUpdate` makes the first set Update of the launch fail (`Views/ActiveWorkoutSetWrites.swift`).
///
/// A row is read through its UI-test identifier, `sessionDetailSetRow-<variationKey>-<n>-<notation>`; VoiceOver
/// hears only "Edit set n". Patterns copied (not referenced) from `SessionDetailEditModeUITests` and
/// `LoggerFailedSaveUITests`.
final class SessionDetailEditSetUITests: XCTestCase {

    let app = XCUIApplication()
    private let flat = "bench_press|angle=flat|equipment=barbell"
    private let pullUp = "pull_up|grip_direction=neutral|grip_width=standard"
    private let saveToast = "Couldn't save the set — please try again"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - P7 (rows)

    /// P7 — in edit mode every set row answers to "Edit set n" (n its position in its card); "Done" removes them.
    @MainActor
    func testEditMode_everySetRowAnswersToEditSet_doneRemovesThem() throws {
        launch()
        openFromHistory(titleContains: "Bench Press · Barbell")
        XCTAssertEqual(buttons(labelled: "Edit set 1").count, 0, "the plain view has no 'Edit set 1'")

        editButton.tap()
        XCTAssertTrue(doneButton.waitForExistence(timeout: UITestWait.element), "edit mode shows 'Done'")
        XCTAssertTrue(poll { self.buttons(labelled: "Edit set 1").count == 2 },
                      "each card's set 1 is 'Edit set 1' — \(buttons(labelled: "Edit set 1").count) found")
        XCTAssertEqual(buttons(labelled: "Edit set 2").count, 2, "each card's set 2 is 'Edit set 2'")
        XCTAssertEqual(buttons(labelled: "Edit set 3").count, 0, "no card has a set 3")

        doneButton.tap()
        XCTAssertTrue(editButton.waitForExistence(timeout: UITestWait.element), "'Done' brings back 'Edit'")
        XCTAssertTrue(poll { self.buttons(labelled: "Edit set 1").count == 0 }, "'Done' removes the row buttons")
        XCTAssertTrue(app.staticTexts["135 × 8"].waitForExistence(timeout: UITestWait.element),
                      "the plain row reads '135 × 8' again")

        goBack()
        openFromHistory(titleContains: "Squat")
        editButton.tap()
        XCTAssertTrue(doneButton.waitForExistence(timeout: UITestWait.element), "edit mode shows 'Done'")
        XCTAssertTrue(poll { self.buttons(labelled: "Edit set 1").count == 2 },
                      "Squat and Deadlift each have a set 1 — \(buttons(labelled: "Edit set 1").count) found")
        XCTAssertEqual(buttons(labelled: "Edit set 2").count, 1, "only the Squat card has a set 2")
    }

    // MARK: - P9

    /// P9 — the sheet for Flat · Barbell set 1 shows the set; one reps + and Update saves 135 × 9, closes the sheet,
    /// and the screen stays in edit mode. Saves `history-12-edit-set-sheet-barbell-dark`.
    @MainActor
    func testEditSetSheet_barbell_showsTheSet_updateSaves_staysInEditMode() throws {
        launch()
        openBenchSet1()

        let naming = app.staticTexts["editSetNamingLine"]
        XCTAssertTrue(naming.waitForExistence(timeout: UITestWait.element), "the naming line")
        XCTAssertEqual(naming.label, "Bench Press · Flat · Barbell · Set 1")
        XCTAssertTrue(app.buttons["Working"].isSelected, "Working is selected")
        XCTAssertFalse(app.buttons["Warmup"].isSelected, "Warmup is not")
        XCTAssertEqual(weightField.value as? String, "135", "the weight")
        XCTAssertEqual(repsValue.label, "8", "the reps")
        XCTAssertTrue(app.buttons["editSetRIR-2-selected"].exists, "RIR 2 is selected")
        XCTAssertEqual(selectedRIRChips.count, 1, "no other RIR chip is selected")
        assertOnlyCancelAndUpdate()
        shot("history-12-edit-set-sheet-barbell-dark")

        tapRepsPlus(expecting: "9")
        actionButton("Update").tap()

        XCTAssertTrue(sheetBar.waitForNonExistence(timeout: UITestWait.element), "Update closes the sheet")
        assertRowText(flat, 1, "135 × 9")
        assertRowText(flat, 2, "145 × 6")
        XCTAssertTrue(doneButton.waitForExistence(timeout: UITestWait.element), "the screen is still in edit mode")
    }

    /// P9 — the same change ended with Cancel saves nothing.
    @MainActor
    func testEditSetSheet_cancel_savesNothing() throws {
        launch()
        openBenchSet1()
        tapRepsPlus(expecting: "9")
        actionButton("Cancel").tap()

        XCTAssertTrue(sheetBar.waitForNonExistence(timeout: UITestWait.element), "Cancel closes the sheet")
        assertRowText(flat, 1, "135 × 8")
        XCTAssertTrue(doneButton.waitForExistence(timeout: UITestWait.element), "the screen is still in edit mode")

        openRow(flat, 1)
        XCTAssertTrue(poll { self.repsValue.label == "8" }, "reopened: the reps are still 8 — \(repsValue.label)")
    }

    // MARK: - P10

    /// P10 — the pull-up's −20 × 6: Assisted and 20 in the same sheet; Added + 10 → +10 × 6; Assisted with no typing
    /// → −10 × 6; BW → BW × 6. Never a second sheet. Saves `history-13-edit-set-sheet-bodyweight-dark`.
    @MainActor
    func testEditSetSheet_bodyweight_assistedAddedBW_inTheSameSheet() throws {
        launch()
        openFromHistory(titleContains: "Pull-up")
        XCTAssertTrue(app.staticTexts["−20 × 6"].waitForExistence(timeout: UITestWait.element),
                      "the plain view shows '−20 × 6' (the real minus)")
        editButton.tap()
        XCTAssertTrue(doneButton.waitForExistence(timeout: UITestWait.element), "edit mode shows 'Done'")
        assertRowText(pullUp, 3, "−20 × 6")

        let barsBefore = app.navigationBars.count
        openRow(pullUp, 3)
        let barsWithSheet = app.navigationBars.count
        XCTAssertTrue(app.buttons["Assisted"].isSelected, "Assisted is selected")
        XCTAssertFalse(app.buttons["BW"].isSelected, "BW is not")
        XCTAssertFalse(app.buttons["Added"].isSelected, "Added is not")
        XCTAssertEqual(magnitudeField.value as? String, "20", "the magnitude")
        XCTAssertEqual(labelled("Edit load").count, 0, "no 'Edit load' button")
        shot("history-13-edit-set-sheet-bodyweight-dark")

        tapChoice("Added", among: ["BW", "Added", "Assisted"], in: app, limit: UITestWait.element,
                  message: "Added is selected after the tap")
        XCTAssertTrue(sheetBar.exists, "still the Edit Set sheet")
        XCTAssertEqual(app.navigationBars.count, barsWithSheet, "no other sheet or bar appeared")
        XCTAssertFalse(app.navigationBars["Load"].exists, "no load sheet")
        XCTAssertTrue(magnitudeField.exists, "the magnitude field is still there")
        replaceText(in: magnitudeField, with: "10")
        actionButton("Update").tap()
        XCTAssertTrue(sheetBar.waitForNonExistence(timeout: UITestWait.element), "Update closes the sheet")
        assertRowText(pullUp, 3, "+10 × 6")
        XCTAssertEqual(app.navigationBars.count, barsBefore, "back to the session detail alone")

        openRow(pullUp, 3)
        XCTAssertTrue(app.buttons["Added"].isSelected, "reopened: Added is selected")
        XCTAssertEqual(magnitudeField.value as? String, "10", "reopened: 10")
        tapChoice("Assisted", among: ["BW", "Added", "Assisted"], in: app, limit: UITestWait.element,
                  message: "Assisted is selected after the tap")
        actionButton("Update").tap()
        XCTAssertTrue(sheetBar.waitForNonExistence(timeout: UITestWait.element), "Update closes the sheet")
        assertRowText(pullUp, 3, "−10 × 6")

        openRow(pullUp, 3)
        tapChoice("BW", among: ["BW", "Added", "Assisted"], in: app, limit: UITestWait.element,
                  message: "BW is selected after the tap")
        XCTAssertTrue(magnitudeField.waitForNonExistence(timeout: UITestWait.element), "BW has no magnitude field")
        actionButton("Update").tap()
        XCTAssertTrue(sheetBar.waitForNonExistence(timeout: UITestWait.element), "Update closes the sheet")
        assertRowText(pullUp, 3, "BW × 6")
        assertRowText(pullUp, 1, "BW × 8")
        assertRowText(pullUp, 2, "+25 × 5")
    }

    // MARK: - P11

    /// P11 — the first Update fails: the toast, the sheet open with the typed values, the row behind it the stored
    /// values; the second Update saves and closes the sheet.
    @MainActor
    func testFailedUpdate_keepsTheSheetOpen_rowShowsStoredValues_retrySaves() throws {
        launch(failingFirstUpdate: true)
        openBenchSet1()
        tapRepsPlus(expecting: "9")
        actionButton("Update").tap()

        assertToast(saveToast)
        XCTAssertTrue(sheetBar.exists, "the sheet stays open")
        XCTAssertEqual(repsValue.label, "9", "the typed reps stay")
        XCTAssertEqual(weightField.value as? String, "135", "the weight stays")
        XCTAssertTrue(app.buttons["sessionDetailSetRow-\(flat)-1-135 × 8"].exists,
                      "the row behind the sheet shows the stored 135 × 8")

        actionButton("Update").tap()
        XCTAssertTrue(sheetBar.waitForNonExistence(timeout: UITestWait.element), "the second Update closes the sheet")
        assertRowText(flat, 1, "135 × 9")
        XCTAssertTrue(doneButton.waitForExistence(timeout: UITestWait.element), "the screen is still in edit mode")
    }

    /// P11 — a failed Update then Cancel: the row keeps the stored values. Nothing was saved, so the message is still on
    /// screen, over the bar; a tap on it takes it away and "Done" ends edit mode.
    @MainActor
    func testFailedUpdate_thenCancel_rowKeepsTheStoredValues() throws {
        launch(failingFirstUpdate: true)
        openBenchSet1()
        tapRepsPlus(expecting: "9")
        actionButton("Update").tap()

        assertToast(saveToast)
        actionButton("Cancel").tap()
        XCTAssertTrue(sheetBar.waitForNonExistence(timeout: UITestWait.element), "Cancel closes the sheet")
        assertRowText(flat, 1, "135 × 8")

        let message = app.buttons["failureMessage"]
        XCTAssertTrue(message.exists, "the message is still on screen")
        XCTAssertEqual(message.label, saveToast)
        message.tap()
        XCTAssertTrue(message.disappears(within: UITestWait.element), "a tap takes the message away")
        doneButton.tap()
        XCTAssertTrue(editButton.appears(within: UITestWait.element), "'Done' brings back 'Edit'")
    }

    // MARK: - Elements

    @MainActor private var editButton: XCUIElement { app.navigationBars.buttons["Edit"] }
    @MainActor private var doneButton: XCUIElement { app.navigationBars.buttons["Done"] }
    @MainActor private var sheetBar: XCUIElement { app.navigationBars["Edit Set"] }
    @MainActor private var weightField: XCUIElement { app.textFields["editSetWeightField"] }
    @MainActor private var magnitudeField: XCUIElement { app.textFields["editSetMagnitudeField"] }
    @MainActor private var repsValue: XCUIElement { app.staticTexts["editSetRepsValue"] }
    @MainActor private var actions: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "editSetActions").firstMatch
    }
    @MainActor private var selectedRIRChips: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@",
                                         "editSetRIR-", "-selected"))
    }

    @MainActor private func actionButton(_ label: String) -> XCUIElement { actions.buttons[label] }

    private func rowPrefix(_ key: String, _ n: Int) -> String { "sessionDetailSetRow-\(key)-\(n)-" }

    /// Row `n` of the card of `key`, in edit mode: the first button whose identifier begins with its prefix.
    @MainActor private func row(_ key: String, _ n: Int) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", rowPrefix(key, n))).firstMatch
    }

    /// The row's notation, read from its identifier; nil when the row is not there.
    @MainActor private func rowText(_ key: String, _ n: Int) -> String? {
        let r = row(key, n)
        guard r.exists else { return nil }
        return String(r.identifier.dropFirst(rowPrefix(key, n).count))
    }

    @MainActor private func buttons(labelled label: String) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "label == %@", label))
    }

    /// Every element, of any type, labelled exactly `label`.
    @MainActor private func labelled(_ label: String) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label))
    }

    // MARK: - Assertions

    /// The row reads `expected`. Polls up to `UITestWait.element`, then checks it exactly.
    @MainActor private func assertRowText(_ key: String, _ n: Int, _ expected: String,
                                          file: StaticString = #filePath, line: UInt = #line) {
        _ = poll { self.rowText(key, n) == expected }
        XCTAssertEqual(rowText(key, n), expected, "row \(n) of \(key)", file: file, line: line)
    }

    /// The action row holds exactly two buttons, "Cancel" and "Update"; no "Delete" button on screen besides the
    /// cards' trash behind the sheet.
    @MainActor private func assertOnlyCancelAndUpdate(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(actions.waitForExistence(timeout: UITestWait.element), "the action row", file: file, line: line)
        XCTAssertEqual(actions.buttons.count, 2, "exactly two buttons in the action row", file: file, line: line)
        XCTAssertTrue(actions.buttons["Cancel"].exists, "'Cancel'", file: file, line: line)
        XCTAssertTrue(actions.buttons["Update"].exists, "'Update'", file: file, line: line)
        let delete = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@",
                                                      "Delete", "sessionDetailCardTrash"))
        XCTAssertEqual(delete.count, 0, "no 'Delete' in the sheet", file: file, line: line)
    }

    /// The failure message reads exactly `text`. It stays on screen until it is tapped or the same kind of action succeeds.
    @MainActor private func assertToast(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(labelled(text).firstMatch.waitForExistence(timeout: UITestWait.element),
                      "the toast '\(text)' is shown", file: file, line: line)
    }

    // MARK: - Acting

    @MainActor private func launch(failingFirstUpdate: Bool = false) {
        app.launchArguments = ["-uitestSeedHistory", "-uitestDark"]
            + (failingFirstUpdate ? ["-uitestFailFirstSetUpdate"] : [])
        app.launch()
    }

    /// The Bench Press workout, edit mode, the Flat · Barbell set 1's sheet.
    @MainActor private func openBenchSet1(file: StaticString = #filePath, line: UInt = #line) {
        openFromHistory(titleContains: "Bench Press · Barbell", file: file, line: line)
        editButton.tap()
        XCTAssertTrue(doneButton.waitForExistence(timeout: UITestWait.element), "edit mode shows 'Done'",
                      file: file, line: line)
        openRow(flat, 1, file: file, line: line)
    }

    /// Taps row `n` of the card of `key`; the Edit Set sheet opens.
    @MainActor private func openRow(_ key: String, _ n: Int, file: StaticString = #filePath, line: UInt = #line) {
        let r = row(key, n)
        XCTAssertTrue(r.waitForExistence(timeout: UITestWait.element), "row \(n) of \(key) is a button",
                      file: file, line: line)
        XCTAssertTrue(scrollUntilHittable(r, in: app), "row \(n) of \(key) can be tapped", file: file, line: line)
        r.tap()
        XCTAssertTrue(sheetBar.waitForExistence(timeout: UITestWait.nav), "the Edit Set sheet opens",
                      file: file, line: line)
    }

    @MainActor private func tapRepsPlus(expecting expected: String, file: StaticString = #filePath, line: UInt = #line) {
        let plus = app.buttons["editSetRepsPlus"]
        XCTAssertTrue(plus.waitForExistence(timeout: UITestWait.element), "the reps +", file: file, line: line)
        plus.tap()
        _ = poll { self.repsValue.label == expected }
        XCTAssertEqual(repsValue.label, expected, "the reps after the + tap", file: file, line: line)
    }

    /// The field holds no text: no value, an empty one, or — an empty field reports its hint as its value — its hint.
    @MainActor private func isEmpty(_ field: XCUIElement) -> Bool {
        guard let text = field.value as? String, !text.isEmpty else { return true }
        return text == field.placeholderValue
    }

    /// Replaces the field's text with `value`: taps its trailing edge, deletes one character per character read — up
    /// to 3 passes — and confirms it is empty; then types `value` and confirms the field reads it. The keyboard stays
    /// up: Update sits above it.
    @MainActor private func replaceText(in field: XCUIElement, with value: String,
                                        file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<3 {
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
            if !isEmpty(field), let current = field.value as? String {
                field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
            }
            if poll(timeout: 2, { self.isEmpty(field) }) { break }
        }
        XCTAssertTrue(isEmpty(field), "the field is empty before typing — it reads '\(field.value as? String ?? "nil")'",
                      file: file, line: line)
        field.typeText(value)
        XCTAssertTrue(poll { field.value as? String == value },
                      "the field reads '\(value)' — it reads '\(field.value as? String ?? "nil")'", file: file, line: line)
    }

    /// History tab → the row whose title contains `text` → the session detail (its "Edit" appears).
    @MainActor private func openFromHistory(titleContains text: String,
                                            file: StaticString = #filePath, line: UInt = #line) {
        let tab = app.tabBars.buttons["History"]
        XCTAssertTrue(tab.waitForExistence(timeout: UITestWait.nav), "the History tab", file: file, line: line)
        tab.tap()
        XCTAssertTrue(app.staticTexts["History"].waitForExistence(timeout: UITestWait.nav), "History opens",
                      file: file, line: line)
        let row = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
        bringIntoReach(row)
        XCTAssertTrue(row.exists && row.isHittable, "the History row containing '\(text)' can be tapped",
                      file: file, line: line)
        row.tap()
        XCTAssertTrue(editButton.waitForExistence(timeout: UITestWait.nav), "the session detail opens with 'Edit'",
                      file: file, line: line)
    }

    /// Back to History: the bar's first button.
    @MainActor private func goBack(file: StaticString = #filePath, line: UInt = #line) {
        let back = app.navigationBars.buttons.element(boundBy: 0)
        XCTAssertTrue(back.waitForExistence(timeout: UITestWait.element), "the Back button", file: file, line: line)
        back.tap()
        XCTAssertTrue(editButton.waitForNonExistence(timeout: UITestWait.nav), "the session detail closed",
                      file: file, line: line)
    }

    /// Waits for `element`, then swipes up until it exists and can be tapped. At most eight swipes.
    @MainActor private func bringIntoReach(_ element: XCUIElement) {
        _ = element.waitForExistence(timeout: UITestWait.element)
        var swipes = 0
        while !(element.exists && element.isHittable) && swipes < 8 {
            scroller(in: app).swipeUp()
            swipes += 1
        }
    }

    // MARK: - Helpers

    /// Polls `condition` every quarter second until it holds; returns whether it did within `timeout` seconds.
    @MainActor private func poll(timeout: TimeInterval = UITestWait.element, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() >= deadline { return false }
            Thread.sleep(forTimeInterval: 0.25)
        }
        return true
    }

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
