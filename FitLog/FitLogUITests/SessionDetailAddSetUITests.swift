import XCTest

/// Adding a set to a finished workout (`docs/features/history.md` "Session detail" and "Editing a finished workout",
/// properties P7 — the "Add Set" row —, P15 and P16 of the feature "history-edit-finished-workout"). In edit mode each
/// card shows "Add Set" under its last set row, above its note; none in the plain view. It opens the Add Set sheet,
/// filled from THAT card's last set — its load, reps and kind, no RIR — named without a set number, with "Cancel" and
/// "Add". "Add" stores one new set, last in its card, with no RIR tag; "Cancel" stores nothing; a failed Add shows the
/// toast, keeps the sheet open and stores nothing, and the retry stores exactly one set.
///
/// Seed (`-uitestSeedHistory`), in pounds: two days ago, Bench Press — Flat · Barbell 135 × 8 (RIR 2), 145 × 6 (RIR 1)
/// with the note "Paused reps — felt strong, add weight next time.", Incline · Barbell 95 × 10 (RIR 3), 105 × 8 (RIR
/// 2): 4 working sets of 1 exercise; four days ago, Squat 225 × 5, 245 × 3 and Deadlift 315 × 3.
/// "Bench Press · Barbell" matches only the first one's History row, "Squat" only the second's.
/// `-uitestFailFirstSetLog` makes the first set log of the launch fail (`Views/ActiveWorkoutSetWrites.swift`).
///
/// A row is read through its UI-test identifier, `sessionDetailSetRow-<variationKey>-<n>-<notation>`; a card's "Add
/// Set" through `sessionDetailAddSet-<variationKey>`. Patterns copied (not referenced) from
/// `SessionDetailEditModeUITests`, `SessionDetailEditSetUITests` and `SessionDetailDeleteSetUITests`.
final class SessionDetailAddSetUITests: XCTestCase {

    let app = XCUIApplication()
    private let flat = "bench_press|angle=flat|equipment=barbell"
    private let incline = "bench_press|angle=incline|equipment=barbell"
    private let noteText = "Paused reps — felt strong, add weight next time."
    private let saveToast = "Couldn't save the set — please try again"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - P15

    /// P15 — "Add Set" under Flat · Barbell: the sheet "Add Set" named "Bench Press · Flat · Barbell", filled from the
    /// card's last set (145, 6, Working) with no RIR chip selected, "Cancel" and "Add"; "Add" stores 145 × 6 as the
    /// Flat card's third row with no RIR tag; Incline keeps its two rows; the totals count 5 sets. Saves
    /// `history-15-add-set-sheet-dark`.
    @MainActor
    func testAddSet_flat_sheetFilledFromTheCardsLastSet_addStoresItLast_noRIR_fiveSets() throws {
        launch()
        openBenchInEditMode()
        XCTAssertTrue(poll { self.rowCount(self.flat) == 2 }, "two flat rows — \(rowCount(flat)) found")
        XCTAssertEqual(rowCount(incline), 2, "two incline rows")
        let totals = totalsTexts(containing: "· 4 sets · 1 exercise").firstMatch
        XCTAssertTrue(totals.waitForExistence(timeout: UITestWait.element), "the totals strip counts 4 sets")
        let totalsBefore = totals.label

        openAdd(flat)
        XCTAssertTrue(addSheetBar.exists, "the sheet is titled 'Add Set'")
        XCTAssertFalse(editSheetBar.exists, "not 'Edit Set'")
        let naming = app.staticTexts["editSetNamingLine"]
        XCTAssertTrue(naming.waitForExistence(timeout: UITestWait.element), "the naming line")
        XCTAssertEqual(naming.label, "Bench Press · Flat · Barbell")
        XCTAssertEqual(weightField.value as? String, "145", "the weight of the Flat card's last set (not 105)")
        XCTAssertEqual(repsValue.label, "6", "the reps of the Flat card's last set")
        XCTAssertTrue(app.buttons["Working"].isSelected, "Working is selected")
        XCTAssertFalse(app.buttons["Warmup"].isSelected, "Warmup is not")
        XCTAssertEqual(selectedRIRChips.count, 0, "no RIR chip is selected — the last set's RIR is not copied")
        for value in 0..<5 {
            XCTAssertTrue(app.buttons["editSetRIR-\(value)"].exists, "the RIR chip \(value) is there, not selected")
        }
        assertOnlyCancelAndAdd()
        shot("history-15-add-set-sheet-dark")

        actionButton("Add").tap()
        XCTAssertTrue(addSheetBar.waitForNonExistence(timeout: UITestWait.element), "Add closes the sheet")
        XCTAssertTrue(doneButton.exists, "the screen is still in edit mode")
        XCTAssertTrue(poll { self.rowCount(self.flat) == 3 }, "three flat rows — \(rowCount(flat)) found")
        assertRowText(flat, 1, "135 × 8")
        assertRowText(flat, 2, "145 × 6")
        assertRowText(flat, 3, "145 × 6")
        XCTAssertNil(rowText(flat, 4), "no fourth flat row")
        XCTAssertEqual(rowCount(incline), 2, "the incline card still has two rows")
        assertRowText(incline, 1, "95 × 10")
        assertRowText(incline, 2, "105 × 8")
        XCTAssertTrue(poll { self.totalsTexts(containing: "· 5 sets · 1 exercise").count > 0 },
                      "the totals strip counts 5 sets")
        XCTAssertEqual(totalsTexts(containing: "· 4 sets · 1 exercise").count, 0, "no totals text counts 4 sets")
        let totalsAfter = totalsTexts(containing: "· 5 sets · 1 exercise").firstMatch.label
        XCTAssertNotEqual(totalsAfter, totalsBefore, "the totals line changed")

        doneButton.tap()
        XCTAssertTrue(editButton.waitForExistence(timeout: UITestWait.element), "'Done' brings back 'Edit'")
        let plain145 = app.staticTexts.matching(NSPredicate(format: "label == %@", "145 × 6"))
        XCTAssertTrue(poll { plain145.count == 2 }, "the plain view shows '145 × 6' twice — \(plain145.count) found")
        let rirTags = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "RIR "))
        XCTAssertEqual(rirTags.count, 4, "four RIR tags: the four seeded sets, none for the added one")
        let rows145 = plain145.allElementsBoundByIndex.map { $0.frame }.sorted { $0.minY < $1.minY }
        let tagMids = rirTags.allElementsBoundByIndex.map { $0.frame.midY }
        XCTAssertEqual(rows145.count, 2, "two '145 × 6' rows")
        if rows145.count == 2 {
            XCTAssertTrue(tagMids.contains { abs($0 - rows145[0].midY) <= 12 },
                          "the seeded 145 × 6 (upper) keeps its RIR tag")
            XCTAssertFalse(tagMids.contains { abs($0 - rows145[1].midY) <= 12 },
                           "the added 145 × 6 (lower) has no RIR tag")
        }
        XCTAssertEqual(anyAddSet.count, 0, "the plain view has no 'Add Set'")
    }

    /// P15 — a changed reps count: the new row reads 145 × 7 and is the third of its card.
    @MainActor
    func testAddSet_changedReps_newRowIsTheThirdOfItsCard() throws {
        launch()
        openBenchInEditMode()
        openAdd(flat)
        tapRepsPlus(expecting: "7")
        actionButton("Add").tap()

        XCTAssertTrue(addSheetBar.waitForNonExistence(timeout: UITestWait.element), "Add closes the sheet")
        XCTAssertTrue(poll { self.rowCount(self.flat) == 3 }, "three flat rows — \(rowCount(flat)) found")
        assertRowText(flat, 1, "135 × 8")
        assertRowText(flat, 2, "145 × 6")
        assertRowText(flat, 3, "145 × 7")
        XCTAssertEqual(rowCount(flat), 3, "exactly three flat rows")
        XCTAssertEqual(rowCount(incline), 2, "the incline card still has two rows")
        assertRowText(incline, 1, "95 × 10")
        assertRowText(incline, 2, "105 × 8")
    }

    /// P15 — "Add Set" under Incline · Barbell fills the sheet from the Incline card's own last set (105, 8, no RIR);
    /// Cancel stores nothing.
    @MainActor
    func testAddSet_incline_filledFromItsOwnLastSet_cancelStoresNothing() throws {
        launch()
        openBenchInEditMode()
        openAdd(incline)
        let naming = app.staticTexts["editSetNamingLine"]
        XCTAssertTrue(naming.waitForExistence(timeout: UITestWait.element), "the naming line")
        XCTAssertEqual(naming.label, "Bench Press · Incline · Barbell")
        XCTAssertEqual(weightField.value as? String, "105", "the weight of the Incline card's last set")
        XCTAssertEqual(repsValue.label, "8", "the reps of the Incline card's last set")
        XCTAssertEqual(selectedRIRChips.count, 0, "no RIR chip is selected")

        actionButton("Cancel").tap()
        XCTAssertTrue(addSheetBar.waitForNonExistence(timeout: UITestWait.element), "Cancel closes the sheet")
        XCTAssertTrue(poll { self.rowCount(self.incline) == 2 }, "two incline rows — \(rowCount(incline)) found")
        XCTAssertEqual(rowCount(incline), 2, "Cancel stored no incline set")
        XCTAssertEqual(rowCount(flat), 2, "Cancel stored no flat set")
        XCTAssertTrue(totalsTexts(containing: "· 4 sets ·").count > 0, "the totals still count 4 sets")
        XCTAssertTrue(doneButton.exists, "the screen is still in edit mode")
    }

    // MARK: - P16

    /// P16 — the first Add fails: the toast, the sheet open with its values, still two flat rows; the second Add
    /// stores exactly one set (three rows, never four), also after leaving and reopening the workout.
    @MainActor
    func testFailedAdd_toast_sheetStays_nothingStored_retryStoresExactlyOne() throws {
        launch(failingFirstLog: true)
        openBenchInEditMode()
        openAdd(flat)
        actionButton("Add").tap()

        assertToast(saveToast)
        XCTAssertTrue(addSheetBar.exists, "the sheet stays open")
        XCTAssertEqual(weightField.value as? String, "145", "the weight stays")
        XCTAssertEqual(repsValue.label, "6", "the reps stay")
        XCTAssertEqual(rowCount(flat), 2, "the failed Add stored nothing")
        XCTAssertNil(rowText(flat, 3), "no third flat row")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(rowCount(flat), 2, "still two flat rows a second later")
        XCTAssertNil(rowText(flat, 3), "still no third flat row")
        XCTAssertTrue(totalsTexts(containing: "· 4 sets ·").count > 0, "the totals still count 4 sets")

        actionButton("Add").tap()
        XCTAssertTrue(addSheetBar.waitForNonExistence(timeout: UITestWait.element), "the second Add closes the sheet")
        XCTAssertTrue(poll { self.rowCount(self.flat) == 3 }, "three flat rows — \(rowCount(flat)) found")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(rowCount(flat), 3, "still three flat rows a second later")
        XCTAssertNil(rowText(flat, 4), "no fourth flat row: the retry stored exactly one set")
        assertRowText(flat, 3, "145 × 6")
        XCTAssertEqual(rowCount(incline), 2, "the incline card still has two rows")
        XCTAssertTrue(poll { self.totalsTexts(containing: "· 5 sets ·").count > 0 }, "the totals count 5 sets")
        XCTAssertEqual(totalsTexts(containing: "· 6 sets ·").count, 0, "the totals never count 6 sets")

        goBack()
        openBenchInEditMode()
        XCTAssertTrue(poll { self.rowCount(self.flat) == 3 }, "reopened: three flat rows — \(rowCount(flat)) found")
        XCTAssertEqual(rowCount(incline), 2, "reopened: two incline rows")
    }

    // MARK: - P7 (the "Add Set" row)

    /// P7 — every card shows "Add Set" in edit mode, under its last set row and above the Flat card's note; none in
    /// the plain view or after "Done". Saves `history-11-detail-edit-mode-dark`.
    @MainActor
    func testEditMode_everyCardShowsAddSet_noneInThePlainViewOrAfterDone() throws {
        launch()
        openFromHistory(titleContains: "Bench Press · Barbell")
        XCTAssertTrue(app.staticTexts["135 × 8"].waitForExistence(timeout: UITestWait.element),
                      "the plain view shows '135 × 8'")
        XCTAssertEqual(anyAddSet.count, 0, "the plain view has no 'Add Set'")
        XCTAssertEqual(labelled("Add Set").count, 0, "nothing in the plain view is labelled 'Add Set'")

        enterEditMode()
        XCTAssertTrue(poll { self.anyAddSet.count == 2 }, "each of the two cards shows 'Add Set' — \(anyAddSet.count)")
        let flatAdd = addSet(flat)
        let inclineAdd = addSet(incline)
        XCTAssertTrue(flatAdd.exists, "the Flat card's 'Add Set'")
        XCTAssertTrue(inclineAdd.exists, "the Incline card's 'Add Set'")
        XCTAssertEqual(flatAdd.label, "Add Set", "VoiceOver hears 'Add Set'")
        XCTAssertTrue(flatAdd.isHittable, "the Flat card's 'Add Set' can be tapped without scrolling")

        let flatRow2 = row(flat, 2)
        let note = app.staticTexts[noteText]
        XCTAssertTrue(flatRow2.exists, "Flat row 2")
        XCTAssertTrue(note.exists, "the Flat card's note")
        XCTAssertGreaterThanOrEqual(flatAdd.frame.minY, flatRow2.frame.maxY, "'Add Set' is under Flat's last row")
        XCTAssertLessThanOrEqual(flatAdd.frame.maxY, note.frame.minY, "'Add Set' is above the Flat card's note")
        let inclineRow2 = row(incline, 2)
        XCTAssertTrue(inclineRow2.exists, "Incline row 2")
        XCTAssertGreaterThanOrEqual(inclineAdd.frame.minY, inclineRow2.frame.maxY,
                                    "'Add Set' is under Incline's last row")
        shot("history-11-detail-edit-mode-dark")

        doneButton.tap()
        XCTAssertTrue(poll { self.anyAddSet.count == 0 }, "'Done' removes 'Add Set' — \(anyAddSet.count) found")
        XCTAssertEqual(labelled("Add Set").count, 0, "nothing is labelled 'Add Set' after 'Done'")
        XCTAssertTrue(editButton.waitForExistence(timeout: UITestWait.element), "'Done' brings back 'Edit'")

        goBack()
        openFromHistory(titleContains: "Squat")
        enterEditMode()
        XCTAssertTrue(poll { self.anyAddSet.count == 2 },
                      "the Squat and the Deadlift card each show 'Add Set' — \(anyAddSet.count) found")
    }

    // MARK: - Elements

    @MainActor private var editButton: XCUIElement { app.navigationBars.buttons["Edit"] }
    @MainActor private var doneButton: XCUIElement { app.navigationBars.buttons["Done"] }
    @MainActor private var addSheetBar: XCUIElement { app.navigationBars["Add Set"] }
    @MainActor private var editSheetBar: XCUIElement { app.navigationBars["Edit Set"] }
    @MainActor private var weightField: XCUIElement { app.textFields["editSetWeightField"] }
    @MainActor private var repsValue: XCUIElement { app.staticTexts["editSetRepsValue"] }
    @MainActor private var actions: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "editSetActions").firstMatch
    }
    @MainActor private var selectedRIRChips: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@",
                                         "editSetRIR-", "-selected"))
    }
    /// The card's "Add Set" of `key`.
    @MainActor private func addSet(_ key: String) -> XCUIElement { app.buttons["sessionDetailAddSet-\(key)"] }
    /// Every "Add Set" on screen, of any card.
    @MainActor private var anyAddSet: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "sessionDetailAddSet-"))
    }

    @MainActor private func actionButton(_ label: String) -> XCUIElement { actions.buttons[label] }

    /// The static texts whose label contains `text` — the totals strip's line.
    @MainActor private func totalsTexts(containing text: String) -> XCUIElementQuery {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text))
    }

    /// The number of rows on the card of `key` (edit mode).
    @MainActor private func rowCount(_ key: String) -> Int {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "sessionDetailSetRow-\(key)-")).count
    }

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

    /// The action row holds exactly two buttons, "Cancel" and "Add"; no "Update".
    @MainActor private func assertOnlyCancelAndAdd(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(actions.waitForExistence(timeout: UITestWait.element), "the action row", file: file, line: line)
        XCTAssertEqual(actions.buttons.count, 2, "exactly two buttons in the action row", file: file, line: line)
        XCTAssertTrue(actions.buttons["Cancel"].exists, "'Cancel'", file: file, line: line)
        XCTAssertTrue(actions.buttons["Add"].exists, "'Add'", file: file, line: line)
        XCTAssertFalse(actions.buttons["Update"].exists, "no 'Update'", file: file, line: line)
    }

    /// The toast reads exactly `text`. Checked first after the tap: it is on screen for 3 seconds.
    @MainActor private func assertToast(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(labelled(text).firstMatch.waitForExistence(timeout: UITestWait.element),
                      "the toast '\(text)' is shown", file: file, line: line)
    }

    // MARK: - Acting

    @MainActor private func launch(failingFirstLog: Bool = false) {
        app.launchArguments = ["-uitestSeedHistory", "-uitestDark"]
            + (failingFirstLog ? ["-uitestFailFirstSetLog"] : [])
        app.launch()
    }

    /// The Bench Press workout of two days ago, in edit mode.
    @MainActor private func openBenchInEditMode(file: StaticString = #filePath, line: UInt = #line) {
        openFromHistory(titleContains: "Bench Press · Barbell", file: file, line: line)
        enterEditMode(file: file, line: line)
    }

    @MainActor private func enterEditMode(file: StaticString = #filePath, line: UInt = #line) {
        editButton.tap()
        XCTAssertTrue(doneButton.waitForExistence(timeout: UITestWait.element), "edit mode shows 'Done'",
                      file: file, line: line)
    }

    /// Waits for the "Add Set" of the card of `key`, scrolls until it can be tapped, taps it; the Add Set sheet opens.
    @MainActor private func openAdd(_ key: String, file: StaticString = #filePath, line: UInt = #line) {
        let b = addSet(key)
        XCTAssertTrue(b.waitForExistence(timeout: UITestWait.element), "the card of \(key) shows 'Add Set'",
                      file: file, line: line)
        XCTAssertTrue(scrollUntilHittable(b, in: app), "the 'Add Set' of \(key) can be tapped", file: file, line: line)
        b.tap()
        XCTAssertTrue(addSheetBar.waitForExistence(timeout: UITestWait.nav), "the Add Set sheet opens",
                      file: file, line: line)
    }

    @MainActor private func tapRepsPlus(expecting expected: String, file: StaticString = #filePath, line: UInt = #line) {
        let plus = app.buttons["editSetRepsPlus"]
        XCTAssertTrue(plus.waitForExistence(timeout: UITestWait.element), "the reps +", file: file, line: line)
        plus.tap()
        _ = poll { self.repsValue.label == expected }
        XCTAssertEqual(repsValue.label, expected, "the reps after the + tap", file: file, line: line)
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

    /// Back to History: the bar's first button. The session detail is closed once neither "Edit" nor "Done" is left
    /// (it may be left from edit mode).
    @MainActor private func goBack(file: StaticString = #filePath, line: UInt = #line) {
        let back = app.navigationBars.buttons.element(boundBy: 0)
        XCTAssertTrue(back.waitForExistence(timeout: UITestWait.element), "the Back button", file: file, line: line)
        back.tap()
        XCTAssertTrue(doneButton.waitForNonExistence(timeout: UITestWait.nav), "the session detail closed (no 'Done')",
                      file: file, line: line)
        XCTAssertTrue(editButton.waitForNonExistence(timeout: UITestWait.nav), "the session detail closed (no 'Edit')",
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
