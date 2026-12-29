import XCTest

/// The History list after a workout is deleted (`docs/features/history.md` "The History tab" and "Rules for changing
/// it"): it stays usable, and it keeps its place.
///
/// THE FREEZE. Without the list's own identity (`.id` in `Views/HistoryView.swift`) the lazy list can place its rows
/// again and again after a delete and never settle; the app then answers no query, and the test fails by its waits.
/// Whether it freezes depends on the exact heights in the list, so on the date: without the fix the test does not go
/// red on every date. It runs on the seed with a lone period (`-uitestHistoryLonePeriod`) and walks the list down and
/// up again: in the runs of 2026-12-29 deleting the newest workout froze only on that seed, and with that day's date
/// only on the way back up.
///
/// THE PLACE. A new list alone loses its place far down, by about 45 workouts at row 100 of 3,000. The test on the long
/// history (`-uitestHistoryLong`, `Utilities/UITestSeed+HistoryLong.swift`) does not depend on the date.
///
/// AFTER THE DETAIL CLOSES nothing is read with a single look: the detail, whose title is the deleted workout's date,
/// is still sliding away, and with 3,000 workouts the list shows other rows for about a second before it is put back.
/// Each check there waits, with a time limit.
///
/// Seeds: `-uitestSeedHistory` — the newest workout, two days ago, is "Bench Press · Barbell" with two cards (Flat and
/// Incline); the oldest, "Bench Press · Flat · Barbell", is the list's last row. `-uitestHistoryLong` — 3,000 workouts
/// of one card each; only those at positions 96 to 104 are "Overhead Press · Barbell". Helpers copied (not referenced)
/// from `SessionDetailDeleteSetUITests`.
final class HistoryListAfterDeleteUITests: XCTestCase {

    let app = XCUIApplication()

    /// Where a History row may be tapped on the pinned simulator, by the y of its top: clear of the title bar above and
    /// the tab bar below.
    private let tappable: ClosedRange<CGFloat> = 250...620
    /// How far the list may move after a delete, in points: about two rows. Up to 106 was measured with the scroll-back
    /// (2026-12-29), about 3,510 without it.
    private let tolerance: CGFloat = 200
    /// How long the list may take to be back at its place after a delete.
    private let placeWait: TimeInterval = 10
    /// 3,000 workouts are slow to seed and to open.
    private let longHistoryWait: TimeInterval = 60

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - The freeze

    /// The newest workout is deleted; the list is back and can be walked from its top to its last row and up again, and
    /// the deleted workout's row is found at no step.
    @MainActor
    func testDeleteNewestWorkout_listStaysUsable() throws {
        app.launchArguments = ["-uitestSeedHistory", "-uitestHistoryLonePeriod", "-uitestDark"]
        app.launch()
        openHistory(within: UITestWait.nav)
        let newest = staticTexts("Bench Press · Barbell").firstMatch
        bringIntoReach(newest)
        XCTAssertTrue(newest.exists && newest.isHittable, "the newest workout's row can be tapped")
        let row = try XCTUnwrap(historyRows().first { $0.title == "Bench Press · Barbell" }, "the newest workout's row")
        newest.tap()
        XCTAssertTrue(editButton.appears(within: UITestWait.nav), "the session detail opens with 'Edit'")

        deleteOpenWorkout(cards: 2)

        waitUntilGone(date: row.date)
        walkToTop(neverSeeing: row.date)
        let lastRow = staticTexts("Bench Press · Flat · Barbell").firstMatch
        var swipes = 0
        while !(lastRow.exists && lastRow.isHittable) && swipes < 8 {
            assertNoRow(dated: row.date)
            scroller(in: app).swipeUp()
            swipes += 1
        }
        assertNoRow(dated: row.date)
        XCTAssertTrue(lastRow.exists && lastRow.isHittable,
                      "the list's last row 'Bench Press · Flat · Barbell' was reached")
        walkToTop(neverSeeing: row.date)
    }

    // MARK: - The place

    /// In a history of 3,000 workouts one about 100 rows down is deleted: with no swipe, the row that was directly
    /// below it stands where it stood. Then the list still scrolls and opens a workout.
    @MainActor
    func testDeleteFarDownInLongHistory_listKeepsItsPlace() throws {
        app.launchArguments = ["-uitestSeedHistory", "-uitestHistoryLong", "-uitestDark"]
        app.launch()
        openHistory(within: longHistoryWait)

        var found = try overheadPressRowInReach()
        var swipes = 0
        while found == nil && swipes < 40 {
            scroller(in: app).swipeUp()
            swipes += 1
            found = try overheadPressRowInReach()
        }
        let (deleted, below) = try XCTUnwrap(found, "an Overhead Press row in the middle of the screen")
        openRow(deleted)

        deleteOpenWorkout(cards: 1)

        waitUntilGone(date: deleted.date)
        let moved = try rowOnceAtRest(dated: below.date, within: placeWait)
        assertNoRow(dated: deleted.date)
        XCTAssertEqual(moved.frame.minY, deleted.frame.minY, accuracy: tolerance,
                       "the row below stands where the deleted row stood")

        for _ in 0..<2 { scroller(in: app).swipeDown() }
        for _ in 0..<2 { scroller(in: app).swipeUp() }
        let any = try XCTUnwrap(rowsAtRest().first { tappable.contains($0.frame.minY) }, "a row in the middle")
        openRow(any)
    }

    // MARK: - The rows, from one snapshot

    /// A History row: its card's frame, its date line and its title.
    private struct Row: Equatable {
        let frame: CGRect
        let date: String
        let title: String
    }

    /// Every History row in the accessibility tree, top to bottom, read from ONE snapshot. A row is a button whose
    /// label has the minutes; its texts are the static texts inside its frame — the date line, then the title.
    @MainActor private func historyRows() throws -> [Row] {
        var buttons: [CGRect] = []
        var texts: [(frame: CGRect, label: String)] = []
        func walk(_ element: any XCUIElementSnapshot) {
            if element.elementType == .button, element.label.contains(" min") { buttons.append(element.frame) }
            if element.elementType == .staticText { texts.append((element.frame, element.label)) }
            element.children.forEach(walk)
        }
        walk(try app.snapshot())
        return buttons.sorted { $0.minY < $1.minY }.compactMap { button in
            let lines = texts.filter { button.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
                .sorted { $0.frame.minY < $1.frame.minY }
            guard lines.count >= 2 else { return nil }
            return Row(frame: button, date: lines[0].label, title: lines[1].label)
        }
    }

    /// The rows once two snapshots half a second apart are the same (at most twenty tries).
    @MainActor private func rowsAtRest() throws -> [Row] {
        var rows = try historyRows()
        for _ in 0..<20 {
            Thread.sleep(forTimeInterval: 0.5)
            let now = try historyRows()
            if now == rows && !now.isEmpty { return now }
            rows = now
        }
        return rows
    }

    /// The row dated `date` once it is on screen and at rest: the same y in two snapshots, one after the other. Fails
    /// when that does not happen within `timeout` seconds.
    @MainActor private func rowOnceAtRest(dated date: String, within timeout: TimeInterval,
                                          file: StaticString = #filePath, line: UInt = #line) throws -> Row {
        let screen = app.frame
        let deadline = Date().addingTimeInterval(timeout)
        var rows: [Row] = []
        var last: Row?
        repeat {
            rows = try historyRows()
            let now = rows.first {
                $0.date == date && screen.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY))
            }
            if let now, now.frame.minY == last?.frame.minY { return now }
            last = now
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        return try XCTUnwrap(nil, "the row '\(date)' is on screen and at rest — found \(rows.map(\.date))",
                             file: file, line: line)
    }

    /// An "Overhead Press · Barbell" row that can be tapped, and the row directly below it — nil when there is none.
    /// A pair with a period's title between them is passed over: there the row below lands lower, by that title.
    @MainActor private func overheadPressRowInReach() throws -> (row: Row, below: Row)? {
        let rows = try rowsAtRest()
        for (row, below) in zip(rows, rows.dropFirst()) where row.title == "Overhead Press · Barbell"
            && tappable.contains(row.frame.minY) && below.frame.minY - row.frame.maxY < 20 {
            return (row, below)
        }
        return nil
    }

    // MARK: - Elements

    @MainActor private var editButton: XCUIElement { app.navigationBars.buttons["Edit"] }
    @MainActor private var doneButton: XCUIElement { app.navigationBars.buttons["Done"] }
    @MainActor private var cardTrash: XCUIElementQuery { app.buttons.matching(identifier: "sessionDetailCardTrash") }

    /// The static texts labelled exactly `label`.
    @MainActor private func staticTexts(_ label: String) -> XCUIElementQuery {
        app.staticTexts.matching(NSPredicate(format: "label == %@", label))
    }

    /// A dialog's button: the first hittable button labelled exactly `label` with no identifier (the card trash has
    /// one, so its "Delete" never counts); nil when none.
    @MainActor private func dialogButton(_ label: String) -> XCUIElement? {
        let query = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier == %@", label, ""))
        return query.allElementsBoundByIndex.first { $0.exists && $0.isHittable }
    }

    // MARK: - Acting

    @MainActor private func openHistory(within timeout: TimeInterval, file: StaticString = #filePath,
                                        line: UInt = #line) {
        let tab = app.tabBars.buttons["History"]
        XCTAssertTrue(tab.appears(within: timeout), "the History tab", file: file, line: line)
        tab.tap()
        XCTAssertTrue(app.staticTexts["History"].appears(within: timeout), "History opens", file: file, line: line)
    }

    /// Taps `row` by its date line, which no other row near it has.
    @MainActor private func openRow(_ row: Row, file: StaticString = #filePath, line: UInt = #line) {
        staticTexts(row.date).firstMatch.tap()
        XCTAssertTrue(editButton.appears(within: UITestWait.nav), "the workout of '\(row.date)' opens with 'Edit'",
                      file: file, line: line)
    }

    /// Deletes the whole open workout the way the session detail offers it: "Edit", then each card's trash — "Delete
    /// Exercise?" while another card is left, "Delete Workout?" on the last — and the History list is back.
    @MainActor private func deleteOpenWorkout(cards: Int, file: StaticString = #filePath, line: UInt = #line) {
        editButton.tap()
        XCTAssertTrue(doneButton.appears(within: UITestWait.element), "edit mode shows 'Done'", file: file, line: line)
        XCTAssertTrue(poll { self.cardTrash.count == cards }, "\(cards) card(s) — \(cardTrash.count) found",
                      file: file, line: line)
        for left in stride(from: cards - 1, through: 0, by: -1) {
            XCTAssertTrue(scrollUntilHittable(cardTrash.firstMatch, in: app), "a card's trash can be tapped",
                          file: file, line: line)
            cardTrash.firstMatch.tap()
            let question = left > 0 ? "Delete Exercise?" : "Delete Workout?"
            XCTAssertTrue(app.staticTexts[question].appears(within: UITestWait.element), "the dialog '\(question)'",
                          file: file, line: line)
            confirm(left > 0 ? "Delete" : "Delete Workout", file: file, line: line)
            if left > 0 {
                XCTAssertTrue(poll { self.cardTrash.count == left }, "\(left) card(s) left — \(cardTrash.count) found",
                              file: file, line: line)
            }
        }
        XCTAssertTrue(doneButton.disappears(within: UITestWait.nav), "the session detail closed",
                      file: file, line: line)
        XCTAssertTrue(editButton.disappears(within: UITestWait.nav), "no 'Edit' left", file: file, line: line)
        XCTAssertTrue(app.staticTexts["History"].appears(within: UITestWait.nav), "the History list is back",
                      file: file, line: line)
    }

    /// Taps the dialog's `label` button once it can be tapped.
    @MainActor private func confirm(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(poll { self.dialogButton(label) != nil }, "the dialog offers '\(label)'", file: file, line: line)
        dialogButton(label)?.tap()
    }

    /// Eight swipes down, to the top of the list from anywhere in the ordinary seed; no row dated `date` at any step.
    @MainActor private func walkToTop(neverSeeing date: String, file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<8 {
            scroller(in: app).swipeDown()
            assertNoRow(dated: date, file: file, line: line)
        }
    }

    /// Straight after a delete: waits until nothing on screen reads `date` — the closing detail's title does until it
    /// has slid away. Still there at the limit is the failure.
    @MainActor private func waitUntilGone(date: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(poll(timeout: UITestWait.nav) { self.staticTexts(date).count == 0 },
                      "'\(date)' is gone from the screen", file: file, line: line)
    }

    /// One look: only once the detail has slid away (`waitUntilGone`).
    @MainActor private func assertNoRow(dated date: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(staticTexts(date).count, 0, "no History row '\(date)'", file: file, line: line)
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
