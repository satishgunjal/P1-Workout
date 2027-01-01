import XCTest

/// Deleting one set of a finished workout (`docs/features/history.md` "Editing a finished workout" and "Deleting",
/// properties P7 — the trash part —, P13 and P14 of the feature "history-edit-finished-workout"). In edit mode every set
/// row has a trash beside it, "Delete set n", whose tap never opens the Edit Set sheet. A set whose variation keeps
/// another set asks "Delete Set?" ("This removes set n (notation) from this workout.", "Delete" / "Cancel"): "Delete"
/// removes that one set and nothing else — the note stays, the other card is untouched, the screen stays in edit mode;
/// a failed delete shows the toast and leaves both rows. The last set of an exercise asks today's "Delete Exercise?";
/// the last set of the workout today's "Delete Workout?", which closes the screen and takes the row off History.
///
/// Seed (`-uitestSeedHistory`), in pounds: two days ago, Bench Press — Flat · Barbell 135 × 8, 145 × 6 with the note
/// "Paused reps — felt strong, add weight next time.", Incline · Barbell 95 × 10, 105 × 8; four days ago, Squat 225 ×
/// 5, 245 × 3 and Deadlift 315 × 3; twelve days ago, Dip BW × 10, +45 × 6 (the History row "Dip"); forty days ago,
/// Bench Press · Flat · Barbell 125 × 8 — the History list's last row. `-uitestFailFirstSetDelete` makes the first set
/// delete of the launch fail (`Views/ActiveWorkoutSetWrites.swift`).
///
/// A row is read through its UI-test identifier, `sessionDetailSetRow-<variationKey>-<n>-<notation>`; a set's trash
/// through `sessionDetailSetTrash-<variationKey>-<n>`. On the pinned simulator a confirmation dialog may be a popover
/// with no "Cancel" drawn; `dismissDialog()` then taps the window at a fixed point outside it, on no button. Patterns
/// copied (not referenced) from `SessionDetailEditSetUITests`.
final class SessionDetailDeleteSetUITests: XCTestCase {

    let app = XCUIApplication()
    private let flat = "bench_press|angle=flat|equipment=barbell"
    private let incline = "bench_press|angle=incline|equipment=barbell"
    private let squat = "squat|bar_position=low_bar"
    private let deadlift = "deadlift|bar_type=standard"
    private let dip = "dip"
    private let noteText = "Paused reps — felt strong, add weight next time."
    private let deleteToast = "Couldn't delete the set — please try again"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - P13

    /// P13 — the trash on Flat · Barbell set 2 asks "Delete Set?" with the exact message, "Delete" and no other
    /// question; the Edit Set sheet does not open; dismissing it keeps both rows. Saves
    /// `history-14-delete-set-dialog-dark`.
    @MainActor
    func testDeleteSet_dialogWording_cancelKeepsBothRows() throws {
        launch()
        openBenchInEditMode()
        assertRowText(flat, 1, "135 × 8")
        assertRowText(flat, 2, "145 × 6")

        tapTrash(flat, 2)
        XCTAssertTrue(setDialogTitle.waitForExistence(timeout: UITestWait.element), "the dialog 'Delete Set?'")
        XCTAssertTrue(message.waitForExistence(timeout: UITestWait.element), "the dialog's message")
        XCTAssertEqual(message.label, "This removes set 2 (145 × 6) from this workout.")
        XCTAssertEqual(labelled("Delete Exercise?").count, 0, "not 'Delete Exercise?'")
        XCTAssertEqual(labelled("Delete Workout?").count, 0, "not 'Delete Workout?'")
        XCTAssertTrue(poll { self.dialogButton("Delete") != nil }, "the dialog offers 'Delete'")
        XCTAssertFalse(sheetBar.exists, "the Edit Set sheet did not open")
        XCTAssertEqual(rowCount(flat), 2, "nothing is deleted while the dialog shows")
        shot("history-14-delete-set-dialog-dark")

        dismissDialog()
        assertRowText(flat, 1, "135 × 8")
        assertRowText(flat, 2, "145 × 6")
        XCTAssertEqual(rowCount(flat), 2, "both flat rows stay")
        XCTAssertEqual(rowCount(incline), 2, "both incline rows stay")
        XCTAssertTrue(doneButton.waitForExistence(timeout: UITestWait.element), "the screen is still in edit mode")
    }

    /// P13 — "Delete" removes only Flat set 2: Flat keeps 135 × 8 and its note, Incline keeps both rows, both cards
    /// stay, and the screen stays in edit mode.
    @MainActor
    func testDeleteSet_delete_removesOnlyThatSet_noteStays_otherCardUntouched() throws {
        launch()
        openBenchInEditMode()
        tapTrash(flat, 2)
        XCTAssertTrue(setDialogTitle.waitForExistence(timeout: UITestWait.element), "the dialog 'Delete Set?'")
        confirm("Delete")

        XCTAssertTrue(poll { self.rowCount(self.flat) == 1 }, "one flat row left — \(rowCount(flat)) found")
        assertRowText(flat, 1, "135 × 8")
        XCTAssertTrue(app.staticTexts[noteText].waitForExistence(timeout: UITestWait.element), "the note stays")
        assertRowText(incline, 1, "95 × 10")
        assertRowText(incline, 2, "105 × 8")
        XCTAssertEqual(rowCount(incline), 2, "the incline card keeps both rows")
        XCTAssertEqual(cardTrash.count, 2, "both cards are still there")
        XCTAssertTrue(doneButton.waitForExistence(timeout: UITestWait.element), "the screen is still in edit mode")
    }

    // MARK: - P14

    /// P14 — the trash on Deadlift's only set asks today's "Delete Exercise?"; confirming removes the Deadlift card
    /// and keeps Squat's two rows.
    @MainActor
    func testLastSetOfExercise_asksDeleteExercise_confirmRemovesDeadliftKeepsSquat() throws {
        launch()
        openFromHistory(row: titleContaining("Squat"), named: "Squat")
        enterEditMode()

        tapTrash(deadlift, 1)
        XCTAssertTrue(app.staticTexts["Delete Exercise?"].waitForExistence(timeout: UITestWait.element),
                      "the last set of an exercise asks 'Delete Exercise?'")
        XCTAssertEqual(labelled("Delete Set?").count, 0, "not 'Delete Set?'")
        XCTAssertEqual(labelled("Delete Workout?").count, 0, "not 'Delete Workout?'")
        XCTAssertEqual(rowCount(deadlift), 1, "nothing is deleted while the dialog shows")
        confirm("Delete")

        XCTAssertTrue(poll { self.rowCount(self.deadlift) == 0 }, "the Deadlift card is gone — \(rowCount(deadlift))")
        XCTAssertTrue(poll { self.cardTrash.count == 1 }, "one card left — \(cardTrash.count) found")
        assertRowText(squat, 1, "225 × 5")
        assertRowText(squat, 2, "245 × 3")
        XCTAssertTrue(doneButton.waitForExistence(timeout: UITestWait.element), "the screen is still in edit mode")
    }

    /// P14 — on the Dip workout, set 2 goes through "Delete Set?"; then the trash on the remaining set asks "Delete
    /// Workout?", and confirming closes the screen and takes the row off History.
    @MainActor
    func testLastSetOfWorkout_dip_setQuestionThenWorkoutQuestion_closesAndRowIsGone() throws {
        launch(lonePeriod: true)
        openFromHistory(row: dipRowTitle, named: "Dip")
        enterEditMode()

        tapTrash(dip, 2)
        XCTAssertTrue(setDialogTitle.waitForExistence(timeout: UITestWait.element), "set 2 asks 'Delete Set?'")
        XCTAssertTrue(message.waitForExistence(timeout: UITestWait.element), "the dialog's message")
        XCTAssertEqual(message.label, "This removes set 2 (+45 × 6) from this workout.")
        confirm("Delete")
        XCTAssertTrue(poll { self.rowCount(self.dip) == 1 }, "one dip row left — \(rowCount(dip)) found")
        assertRowText(dip, 1, "BW × 10")

        tapTrash(dip, 1)
        XCTAssertTrue(app.staticTexts["Delete Workout?"].waitForExistence(timeout: UITestWait.element),
                      "the workout's last set asks 'Delete Workout?'")
        XCTAssertEqual(labelled("Delete Set?").count, 0, "not 'Delete Set?'")
        XCTAssertEqual(rowCount(dip), 1, "nothing is deleted while the dialog shows")
        confirm("Delete Workout")

        XCTAssertTrue(doneButton.waitForNonExistence(timeout: UITestWait.nav), "the session detail closed")
        XCTAssertTrue(editButton.waitForNonExistence(timeout: UITestWait.nav), "no 'Edit' left")
        XCTAssertTrue(app.staticTexts["History"].waitForExistence(timeout: UITestWait.nav), "the History list is back")

        // Walk the whole lazy list — to the top, then down to its last row — and find no "Dip" row at any step.
        for _ in 0..<8 {
            XCTAssertEqual(dipRowTitle.count, 0, "no History row 'Dip'")
            scroller(in: app).swipeDown()
        }
        let lastRow = app.staticTexts.matching(NSPredicate(format: "label == %@", "Bench Press · Flat · Barbell"))
            .firstMatch
        var swipes = 0
        while !(lastRow.exists && lastRow.isHittable) && swipes < 8 {
            XCTAssertEqual(dipRowTitle.count, 0, "no History row 'Dip'")
            scroller(in: app).swipeUp()
            swipes += 1
        }
        XCTAssertEqual(dipRowTitle.count, 0, "no History row 'Dip'")
        XCTAssertTrue(lastRow.exists && lastRow.isHittable,
                      "the list's last row 'Bench Press · Flat · Barbell' was reached")
    }

    // MARK: - P7 (the trash)

    /// P7 — in edit mode every set row has its "Delete set n" trash (n its position in its card), none in the plain
    /// view or after "Done"; the trash's tap opens "Delete Set?", never the Edit Set sheet.
    @MainActor
    func testEditMode_everySetRowAnswersToDeleteSet_doneRemovesThem_trashNeverOpensTheSheet() throws {
        launch()
        openFromHistory(row: titleContaining("Bench Press · Barbell"), named: "Bench Press · Barbell")
        XCTAssertEqual(buttons(labelled: "Delete set 1").count, 0, "the plain view has no 'Delete set 1'")

        enterEditMode()
        XCTAssertTrue(poll { self.buttons(labelled: "Delete set 1").count == 2 },
                      "each card's set 1 has 'Delete set 1' — \(buttons(labelled: "Delete set 1").count) found")
        XCTAssertEqual(buttons(labelled: "Delete set 2").count, 2, "each card's set 2 has 'Delete set 2'")
        XCTAssertEqual(buttons(labelled: "Delete set 3").count, 0, "no card has a set 3")
        XCTAssertEqual(buttons(labelled: "Edit set 1").count, 2, "the rows are still 'Edit set 1'")

        tapTrash(flat, 1)
        XCTAssertTrue(setDialogTitle.waitForExistence(timeout: UITestWait.element), "the trash opens 'Delete Set?'")
        XCTAssertFalse(sheetBar.waitForExistence(timeout: 2), "the trash never opens the Edit Set sheet")
        dismissDialog()

        doneButton.tap()
        XCTAssertTrue(editButton.waitForExistence(timeout: UITestWait.element), "'Done' brings back 'Edit'")
        XCTAssertTrue(poll { self.buttons(labelled: "Delete set 1").count == 0 }, "'Done' removes the trash buttons")
        XCTAssertTrue(poll { self.anyTrash.count == 0 }, "no set trash after 'Done' — \(anyTrash.count) found")

        goBack()
        openFromHistory(row: titleContaining("Squat"), named: "Squat")
        enterEditMode()
        XCTAssertTrue(poll { self.buttons(labelled: "Delete set 1").count == 2 },
                      "Squat and Deadlift each have 'Delete set 1' — \(buttons(labelled: "Delete set 1").count) found")
        XCTAssertEqual(buttons(labelled: "Delete set 2").count, 1, "only the Squat card has 'Delete set 2'")
    }

    // MARK: - The failed delete

    /// The first delete fails: the toast, both rows and the note still there, the screen in edit mode; the second
    /// delete removes the set.
    @MainActor
    func testFailedDelete_showsTheToast_bothRowsStay_retryDeletes() throws {
        launch(failingFirstDelete: true)
        openBenchInEditMode()
        tapTrash(flat, 2)
        XCTAssertTrue(setDialogTitle.waitForExistence(timeout: UITestWait.element), "the dialog 'Delete Set?'")
        confirm("Delete")

        assertToast(deleteToast)
        assertRowText(flat, 1, "135 × 8")
        assertRowText(flat, 2, "145 × 6")
        XCTAssertEqual(rowCount(flat), 2, "both flat rows stay")
        XCTAssertTrue(app.staticTexts[noteText].exists, "the note stays")
        XCTAssertTrue(doneButton.exists, "the screen is still in edit mode")

        tapTrash(flat, 2)
        XCTAssertTrue(setDialogTitle.waitForExistence(timeout: UITestWait.element), "the dialog 'Delete Set?' again")
        confirm("Delete")
        XCTAssertTrue(poll { self.rowCount(self.flat) == 1 }, "the retry deletes the set — \(rowCount(flat)) found")
    }

    // MARK: - Elements

    @MainActor private var editButton: XCUIElement { app.navigationBars.buttons["Edit"] }
    @MainActor private var doneButton: XCUIElement { app.navigationBars.buttons["Done"] }
    @MainActor private var sheetBar: XCUIElement { app.navigationBars["Edit Set"] }
    @MainActor private var setDialogTitle: XCUIElement { app.staticTexts["Delete Set?"] }
    @MainActor private var cardTrash: XCUIElementQuery { app.buttons.matching(identifier: "sessionDetailCardTrash") }
    /// Every set trash on screen, of any card.
    @MainActor private var anyTrash: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "sessionDetailSetTrash-"))
    }
    /// The "Delete Set?" message: the first static text that begins "This removes set".
    @MainActor private var message: XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "This removes set")).firstMatch
    }
    /// The Dip workout's History title: a static text labelled exactly "Dip".
    @MainActor private var dipRowTitle: XCUIElementQuery {
        app.staticTexts.matching(NSPredicate(format: "label == %@", "Dip"))
    }

    @MainActor private func titleContaining(_ text: String) -> XCUIElementQuery {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", text))
    }

    /// Set `n`'s trash on the card of `key`.
    @MainActor private func trash(_ key: String, _ n: Int) -> XCUIElement {
        app.buttons["sessionDetailSetTrash-\(key)-\(n)"]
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

    /// A dialog's button: the first hittable button labelled exactly `label` with no identifier (the card trash has
    /// one, so its "Delete" never counts); nil when none.
    @MainActor private func dialogButton(_ label: String) -> XCUIElement? {
        let query = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier == %@", label, ""))
        return query.allElementsBoundByIndex.first { $0.exists && $0.isHittable }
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

    /// The toast reads exactly `text`. Checked first after the tap: it is on screen for 3 seconds.
    @MainActor private func assertToast(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(labelled(text).firstMatch.waitForExistence(timeout: UITestWait.element),
                      "the toast '\(text)' is shown", file: file, line: line)
    }

    // MARK: - Acting

    /// `lonePeriod`: the Dip workout alone in its period, below the fold, on every date (`-uitestHistoryLonePeriod`).
    @MainActor private func launch(failingFirstDelete: Bool = false, lonePeriod: Bool = false) {
        app.launchArguments = ["-uitestSeedHistory", "-uitestDark"]
            + (failingFirstDelete ? ["-uitestFailFirstSetDelete"] : [])
            + (lonePeriod ? ["-uitestHistoryLonePeriod"] : [])
        app.launch()
    }

    /// The Bench Press workout of two days ago, in edit mode.
    @MainActor private func openBenchInEditMode(file: StaticString = #filePath, line: UInt = #line) {
        openFromHistory(row: titleContaining("Bench Press · Barbell"), named: "Bench Press · Barbell",
                        file: file, line: line)
        enterEditMode(file: file, line: line)
    }

    @MainActor private func enterEditMode(file: StaticString = #filePath, line: UInt = #line) {
        editButton.tap()
        XCTAssertTrue(doneButton.waitForExistence(timeout: UITestWait.element), "edit mode shows 'Done'",
                      file: file, line: line)
    }

    /// Waits for set `n`'s trash on the card of `key`, scrolls until it can be tapped, and taps it.
    @MainActor private func tapTrash(_ key: String, _ n: Int, file: StaticString = #filePath, line: UInt = #line) {
        let t = trash(key, n)
        XCTAssertTrue(t.waitForExistence(timeout: UITestWait.element), "set \(n) of \(key) has its trash",
                      file: file, line: line)
        XCTAssertTrue(scrollUntilHittable(t, in: app), "set \(n) of \(key)'s trash can be tapped",
                      file: file, line: line)
        t.tap()
    }

    /// Taps the dialog's `label` button once it can be tapped.
    @MainActor private func confirm(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(poll { self.dialogButton(label) != nil }, "the dialog offers '\(label)'", file: file, line: line)
        dialogButton(label)?.tap()
    }

    /// The three confirmation-dialog titles of the session detail.
    private let dialogTitles = ["Delete Set?", "Delete Exercise?", "Delete Workout?"]

    /// The frame the open dialog covers: the union of its title, its message and its buttons (labelled "Delete",
    /// "Delete Workout" or "Cancel" with no identifier — the card and set trash buttons have one), and of the enclosing
    /// popover or action sheet when the accessibility tree has one. `.null` when none of them is there.
    @MainActor private func dialogFrame() -> CGRect {
        var parts: [XCUIElement] = dialogTitles.map { app.staticTexts[$0] } + [message]
        for label in ["Delete", "Delete Workout", "Cancel"] {
            parts += app.buttons.matching(NSPredicate(format: "label == %@ AND identifier == %@", label, ""))
                .allElementsBoundByIndex
        }
        parts += [app.popovers.firstMatch, app.sheets.firstMatch]
        return parts.filter { $0.exists }.reduce(CGRect.null) { $0.union($1.frame) }
    }

    /// Closes the open confirmation dialog without deleting anything. A tappable "Cancel" first, when iOS draws one.
    /// Otherwise — on the pinned simulator the dialog is a popover with no Cancel drawn — one tap on the WINDOW at a
    /// point outside the dialog, which closes a popover the way a tap outside it does. The point is chosen
    /// deterministically and can never land on a button:
    /// - x is 8 points from the window's left edge. The screen's content is padded 16 points and every card another 16
    ///   inside it, so that strip holds only the scroll view's background — never a card, a set row, a trash, the note
    ///   or its playback control; the bar's buttons stay out because y is below the navigation bar.
    /// - y is tried in a fixed order, the first one outside the dialog's frame (grown by 8 points) wins: 24 points
    ///   under the navigation bar (the header — its exercise line and date title); else 24 points above the tab bar
    ///   (the bottom of the content); else the window's middle. Neither y touches the navigation or tab bar.
    /// Then waits for every dialog title to go and asserts it did.
    @MainActor private func dismissDialog(file: StaticString = #filePath, line: UInt = #line) {
        if let cancel = dialogButton("Cancel") {
            cancel.tap()
        } else {
            let window = app.windows.firstMatch
            XCTAssertTrue(window.exists, "the app's window", file: file, line: line)
            let w = window.frame
            let covered = dialogFrame().insetBy(dx: -8, dy: -8)
            let navBar = app.navigationBars.firstMatch
            let tabBar = app.tabBars.firstMatch
            let top = (navBar.exists ? navBar.frame.maxY : w.minY + 100) + 24
            let bottom = (tabBar.exists ? tabBar.frame.minY : w.maxY - 100) - 24
            let x = w.minX + 8
            let point = [top, bottom, w.midY]
                .map { CGPoint(x: x, y: $0) }
                .first { !covered.contains($0) }
            XCTAssertNotNil(point, "a point of the window outside the dialog — the dialog covers \(covered)",
                            file: file, line: line)
            if let point {
                window.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: point.x - w.minX, dy: point.y - w.minY))
                    .tap()
            }
        }
        for title in dialogTitles {
            XCTAssertTrue(app.staticTexts[title].waitForNonExistence(timeout: UITestWait.element),
                          "the dialog '\(title)' is closed", file: file, line: line)
        }
    }

    /// History tab → the row whose title is the first of `rowTitles` → the session detail (its "Edit" appears).
    @MainActor private func openFromHistory(row rowTitles: XCUIElementQuery, named name: String,
                                            file: StaticString = #filePath, line: UInt = #line) {
        let tab = app.tabBars.buttons["History"]
        XCTAssertTrue(tab.waitForExistence(timeout: UITestWait.nav), "the History tab", file: file, line: line)
        tab.tap()
        XCTAssertTrue(app.staticTexts["History"].waitForExistence(timeout: UITestWait.nav), "History opens",
                      file: file, line: line)
        let row = rowTitles.firstMatch
        bringIntoReach(row)
        XCTAssertTrue(row.exists && row.isHittable, "the History row '\(name)' can be tapped", file: file, line: line)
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
