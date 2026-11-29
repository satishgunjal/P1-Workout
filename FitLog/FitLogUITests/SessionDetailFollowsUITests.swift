import XCTest

/// The History row and Today's Last Workout card follow an edit of a finished workout with no relaunch
/// (`docs/features/history.md` "The History tab" and "The session title on Today", properties P17 and P18 of the feature
/// "history-edit-finished-workout"). A set edit or delete changes no `WorkoutSession` (HI9), so a surface that read its
/// figures once would keep the old ones: `SessionRow` reads its sets through a live per-session query, and the Last
/// Workout card through Today's working-set query.
///
/// Seed (`-uitestSeedHistory`), in pounds: two days ago, 62 minutes — Bench Press, Flat · Barbell 135 × 8, 145 × 6 with
/// a note, Incline · Barbell 95 × 10, 105 × 8: 4 working sets, 1080 + 870 + 950 + 840 = 3740 lbs. It is Today's Last
/// Workout (`todayLastWorkoutCard`) and the only History row of 62 minutes; "Bench Press · Barbell" matches only its
/// title. Set 1's reps 8 → 9 adds 135: 3875 lbs. Then deleting Flat set 2 (145 × 6) takes 870 off: 3 sets, 3005 lbs.
///
/// LAZY-LIST RULE: between Back and the check the History list is never swiped and no tab is switched — a lazy row
/// scrolled away and back is rebuilt, which would hide a row that never followed the edit.
///
/// Patterns copied (not referenced) from `SessionDetailEditSetUITests`, `SessionDetailDeleteSetUITests`,
/// `SessionDetailEditModeUITests` and `TodayActiveCardUITests`.
final class SessionDetailFollowsUITests: XCTestCase {

    let app = XCUIApplication()
    private let flat = "bench_press|angle=flat|equipment=barbell"
    private let before = "4 sets · 3740 lbs · 62 min"
    private let afterEdit = "4 sets · 3875 lbs · 62 min"
    private let afterDelete = "3 sets · 3005 lbs · 62 min"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - P17

    /// P17 — from History: set 1's reps 8 → 9, Back → the row's stat line shows the edited volume, not the old one;
    /// then Flat set 2 deleted, Back → "3 sets" and the volume without it. No relaunch, no scroll, no tab switch.
    @MainActor
    func testHistoryRow_followsARepsEditAndASetDelete_noRelaunch() throws {
        launch()
        let tab = app.tabBars.buttons["History"]
        XCTAssertTrue(tab.waitForExistence(timeout: UITestWait.nav), "the History tab")
        tab.tap()
        XCTAssertTrue(app.staticTexts["History"].waitForExistence(timeout: UITestWait.nav), "History opens")
        let title = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Bench Press · Barbell"))
            .firstMatch
        bringIntoReach(title)
        XCTAssertTrue(title.exists && title.isHittable, "the History row 'Bench Press · Barbell' can be tapped")

        XCTAssertTrue(historyStatLine.waitForExistence(timeout: UITestWait.element), "the row's stat line")
        let shownBefore = historyStatLine.label
        XCTAssertEqual(shownBefore, before, "the row before any edit")

        title.tap()
        XCTAssertTrue(editButton.waitForExistence(timeout: UITestWait.nav), "the session detail opens with 'Edit'")
        editSet1RepsTo9()
        goBack()

        _ = poll { self.historyStatLine.exists && self.historyStatLine.label == self.afterEdit }
        XCTAssertEqual(historyStatLine.label, afterEdit, "after the reps edit the row shows the edited volume")
        XCTAssertNotEqual(historyStatLine.label, shownBefore, "the row no longer shows what it showed before the edit")
        XCTAssertEqual(staticTexts(labelled: before).count, 0, "no static text still reads '\(before)'")

        XCTAssertTrue(title.waitForExistence(timeout: UITestWait.element) && title.isHittable,
                      "the row can be tapped again")
        title.tap()
        XCTAssertTrue(editButton.waitForExistence(timeout: UITestWait.nav), "the session detail opens with 'Edit'")
        deleteFlatSet2()
        goBack()

        _ = poll { self.historyStatLine.exists && self.historyStatLine.label == self.afterDelete }
        let shownAfterDelete = historyStatLine.label
        XCTAssertEqual(shownAfterDelete, afterDelete, "after the set delete the row shows the new count and volume")
        XCTAssertTrue(shownAfterDelete.hasPrefix("3 sets · "), "the row reads '3 sets' — it reads '\(shownAfterDelete)'")
        XCTAssertEqual(staticTexts(labelled: afterEdit).count, 0, "no static text still reads '\(afterEdit)'")
    }

    // MARK: - P18

    /// P18 — from Today's Last Workout card: set 1's reps 8 → 9, Back → the card shows the edited volume, not the old
    /// one; then Flat set 2 deleted, Back → "3 sets" and the volume without it. No relaunch, no scroll, no tab switch.
    @MainActor
    func testTodayLastWorkoutCard_followsARepsEditAndASetDelete_noRelaunch() throws {
        launch()
        XCTAssertTrue(lastWorkoutCard.waitForExistence(timeout: UITestWait.nav), "Today shows the Last Workout card")
        bringIntoReach(lastWorkoutCard)
        _ = poll { self.lastWorkoutCardText().contains(self.before) }
        let shownBefore = lastWorkoutCardText()
        XCTAssertTrue(shownBefore.contains(before), "the card before any edit — it reads '\(shownBefore)'")

        openFromTodayCard()
        editSet1RepsTo9()
        backToToday()

        _ = poll { self.lastWorkoutCardText().contains(self.afterEdit) }
        let shownAfterEdit = lastWorkoutCardText()
        XCTAssertTrue(shownAfterEdit.contains(afterEdit),
                      "after the reps edit the card shows the edited volume — it reads '\(shownAfterEdit)'")
        XCTAssertFalse(shownAfterEdit.contains("3740 lbs"), "the card no longer shows the old volume — '\(shownAfterEdit)'")
        XCTAssertNotEqual(shownAfterEdit, shownBefore, "the card no longer reads what it read before the edit")

        openFromTodayCard()
        deleteFlatSet2()
        backToToday()

        _ = poll { self.lastWorkoutCardText().contains(self.afterDelete) }
        let shownAfterDelete = lastWorkoutCardText()
        XCTAssertTrue(shownAfterDelete.contains(afterDelete),
                      "after the set delete the card shows the new count and volume — it reads '\(shownAfterDelete)'")
        XCTAssertFalse(shownAfterDelete.contains("4 sets"), "the card no longer reads '4 sets' — '\(shownAfterDelete)'")
    }

    // MARK: - Shared steps

    /// In the open session detail: Edit, Flat set 1's sheet, reps + → 9, "Update"; the row reads 135 × 9; Done.
    @MainActor private func editSet1RepsTo9(file: StaticString = #filePath, line: UInt = #line) {
        enterEditMode(file: file, line: line)
        openRow(flat, 1, file: file, line: line)
        tapRepsPlus(expecting: "9", file: file, line: line)
        actionButton("Update").tap()
        XCTAssertTrue(sheetBar.waitForNonExistence(timeout: UITestWait.element), "Update closes the sheet",
                      file: file, line: line)
        assertRowText(flat, 1, "135 × 9", file: file, line: line)
        leaveEditMode(file: file, line: line)
    }

    /// In the open session detail: Edit, Flat set 2's trash, "Delete Set?", "Delete"; one flat row left; Done.
    @MainActor private func deleteFlatSet2(file: StaticString = #filePath, line: UInt = #line) {
        enterEditMode(file: file, line: line)
        tapTrash(flat, 2, file: file, line: line)
        XCTAssertTrue(setDialogTitle.waitForExistence(timeout: UITestWait.element), "the dialog 'Delete Set?'",
                      file: file, line: line)
        confirm("Delete", file: file, line: line)
        XCTAssertTrue(poll { self.rowCount(self.flat) == 1 }, "one flat row left — \(rowCount(flat)) found",
                      file: file, line: line)
        leaveEditMode(file: file, line: line)
    }

    // MARK: - Elements

    @MainActor private var editButton: XCUIElement { app.navigationBars.buttons["Edit"] }
    @MainActor private var doneButton: XCUIElement { app.navigationBars.buttons["Done"] }
    @MainActor private var sheetBar: XCUIElement { app.navigationBars["Edit Set"] }
    @MainActor private var repsValue: XCUIElement { app.staticTexts["editSetRepsValue"] }
    @MainActor private var setDialogTitle: XCUIElement { app.staticTexts["Delete Set?"] }
    @MainActor private var actions: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "editSetActions").firstMatch
    }
    @MainActor private var lastWorkoutCard: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "todayLastWorkoutCard").firstMatch
    }

    /// The seeded workout's History stat line: the only static text that reads "<n> set(s) · <volume> · 62 min".
    @MainActor private var historyStatLine: XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+ sets? · [^·]+ · 62 min")).firstMatch
    }

    @MainActor private func actionButton(_ label: String) -> XCUIElement { actions.buttons[label] }

    @MainActor private func staticTexts(labelled label: String) -> XCUIElementQuery {
        app.staticTexts.matching(NSPredicate(format: "label == %@", label))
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

    /// The number of rows on the card of `key` (edit mode).
    @MainActor private func rowCount(_ key: String) -> Int {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "sessionDetailSetRow-\(key)-")).count
    }

    /// Set `n`'s trash on the card of `key`.
    @MainActor private func trash(_ key: String, _ n: Int) -> XCUIElement {
        app.buttons["sessionDetailSetTrash-\(key)-\(n)"]
    }

    /// A dialog's button: the first hittable button labelled exactly `label` with no identifier (the card trash has
    /// one, so its "Delete" never counts); nil when none.
    @MainActor private func dialogButton(_ label: String) -> XCUIElement? {
        let query = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier == %@", label, ""))
        return query.allElementsBoundByIndex.first { $0.exists && $0.isHittable }
    }

    /// The Last Workout card's text: the label of every element carrying `todayLastWorkoutCard`, and of every static
    /// text inside them — whichever way SwiftUI exposes the card's NavigationLink.
    @MainActor private func lastWorkoutCardText() -> String {
        var parts: [String] = []
        let elements = app.descendants(matching: .any).matching(identifier: "todayLastWorkoutCard")
        for element in elements.allElementsBoundByIndex where element.exists {
            if !element.label.isEmpty { parts.append(element.label) }
            for text in element.staticTexts.allElementsBoundByIndex where text.exists && !text.label.isEmpty {
                parts.append(text.label)
            }
        }
        return parts.joined(separator: " | ")
    }

    // MARK: - Assertions

    /// The row reads `expected`. Polls up to `UITestWait.element`, then checks it exactly.
    @MainActor private func assertRowText(_ key: String, _ n: Int, _ expected: String,
                                          file: StaticString = #filePath, line: UInt = #line) {
        _ = poll { self.rowText(key, n) == expected }
        XCTAssertEqual(rowText(key, n), expected, "row \(n) of \(key)", file: file, line: line)
    }

    // MARK: - Acting

    @MainActor private func launch() {
        app.launchArguments = ["-uitestSeedHistory", "-uitestDark"]
        app.launch()
    }

    @MainActor private func enterEditMode(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(editButton.waitForExistence(timeout: UITestWait.element), "the plain view shows 'Edit'",
                      file: file, line: line)
        editButton.tap()
        XCTAssertTrue(doneButton.waitForExistence(timeout: UITestWait.element), "edit mode shows 'Done'",
                      file: file, line: line)
    }

    @MainActor private func leaveEditMode(file: StaticString = #filePath, line: UInt = #line) {
        doneButton.tap()
        XCTAssertTrue(editButton.waitForExistence(timeout: UITestWait.element), "'Done' brings back 'Edit'",
                      file: file, line: line)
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

    /// Today's Last Workout card → the session detail (its "Edit" appears).
    @MainActor private func openFromTodayCard(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(lastWorkoutCard.waitForExistence(timeout: UITestWait.nav), "Today shows the Last Workout card",
                      file: file, line: line)
        bringIntoReach(lastWorkoutCard)
        XCTAssertTrue(lastWorkoutCard.isHittable, "the Last Workout card can be tapped", file: file, line: line)
        lastWorkoutCard.tap()
        XCTAssertTrue(editButton.waitForExistence(timeout: UITestWait.nav), "the session detail opens with 'Edit'",
                      file: file, line: line)
    }

    /// Back: the bar's first button; the session detail closes.
    @MainActor private func goBack(file: StaticString = #filePath, line: UInt = #line) {
        let back = app.navigationBars.buttons.element(boundBy: 0)
        XCTAssertTrue(back.waitForExistence(timeout: UITestWait.element), "the Back button", file: file, line: line)
        back.tap()
        XCTAssertTrue(editButton.waitForNonExistence(timeout: UITestWait.nav), "the session detail closed",
                      file: file, line: line)
    }

    /// Back to Today: the session detail closes and the Last Workout card is there again.
    @MainActor private func backToToday(file: StaticString = #filePath, line: UInt = #line) {
        goBack(file: file, line: line)
        XCTAssertTrue(lastWorkoutCard.waitForExistence(timeout: UITestWait.nav), "back on Today: the card is there",
                      file: file, line: line)
    }

    /// Waits for `element`, then swipes up until it exists and can be tapped (a lazy list builds a row only once it
    /// is near the screen). At most eight swipes. Used only BEFORE a workout is opened, never between Back and a check.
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
}
