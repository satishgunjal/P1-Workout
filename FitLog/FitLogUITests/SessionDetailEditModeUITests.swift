import XCTest

/// The session detail's edit mode (`docs/features/history.md` "Session detail", properties P6 and P7 of the feature
/// "history-edit-finished-workout"). The plain view shows "Edit" and no control that changes anything; "Edit" enters
/// edit mode — "Done" in its place, each card's trash button shown — and "Done" brings the plain view back; a card's
/// trash still asks "Delete Exercise?"; the same "Edit" is there from Today's Last Workout card, and edit mode ends
/// when the screen is left.
///
/// Seed (`-uitestSeedHistory`): the workout two days ago — Bench Press, Flat · Barbell 135 × 8, 145 × 6 with a note;
/// Incline · Barbell 95 × 10, 105 × 8 — is also Today's Last Workout (`todayLastWorkoutCard`); a Squat (two sets) and
/// Deadlift (one set) workout four days ago. "Bench Press · Barbell" matches only the first one's History row,
/// "Squat" only the second's.
///
/// These tests never count row buttons in edit mode: set-row buttons and "Add Set" come in later slices and must
/// leave these tests passing unchanged. Patterns copied from `HistoryScreenshotTests` (not referenced).
final class SessionDetailEditModeUITests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - Tests

    /// P6 — opened from a History row, the plain view shows "Edit" and no changing control.
    @MainActor
    func testPlainView_fromHistoryRow_showsEditAndNoChangingControl() throws {
        launch()
        openFromHistory(titleContains: "Bench Press · Barbell")
        for anchor in ["Flat · Barbell", "Incline · Barbell", "135 × 8"] {
            XCTAssertTrue(app.staticTexts[anchor].waitForExistence(timeout: UITestWait.element),
                          "the Bench Press workout's detail shows '\(anchor)'")
        }
        assertPlainView()
        shot("history-10-detail-plain-dark")
    }

    /// P7 — "Edit" becomes "Done" and every card shows its trash; "Done" brings the plain view back.
    @MainActor
    func testEditMode_editBecomesDone_cardsShowTrash_doneReturnsPlainView() throws {
        launch()
        openFromHistory(titleContains: "Bench Press · Barbell")
        assertPlainView()

        editButton.tap()
        XCTAssertTrue(doneButton.waitForExistence(timeout: UITestWait.element), "edit mode shows 'Done'")
        XCTAssertTrue(editButton.waitForNonExistence(timeout: UITestWait.element), "edit mode shows no 'Edit'")
        XCTAssertTrue(poll { self.cardTrash.count == 2 },
                      "edit mode: each of the two cards shows its trash — \(cardTrash.count) found")
        for index in 0..<2 {
            XCTAssertTrue(scrollUntilHittable(cardTrash.element(boundBy: index), in: app),
                          "card \(index + 1)'s trash can be tapped in edit mode")
        }

        doneButton.tap()
        assertPlainView()
    }

    /// P7, P6 — on the Squat and Deadlift workout, a card's trash appears only in edit mode and still asks
    /// "Delete Exercise?". Stops at the dialog: nothing is deleted.
    @MainActor
    func testEditMode_cardTrash_asksDeleteExercise_onSquatAndDeadlift() throws {
        launch()
        openFromHistory(titleContains: "Squat")
        XCTAssertEqual(cardTrash.count, 0, "the plain view shows no card trash")

        editButton.tap()
        XCTAssertTrue(doneButton.waitForExistence(timeout: UITestWait.element), "edit mode shows 'Done'")
        XCTAssertTrue(poll { self.cardTrash.count == 2 },
                      "edit mode: the Squat and the Deadlift card each show their trash — \(cardTrash.count) found")

        let first = cardTrash.element(boundBy: 0)
        XCTAssertTrue(scrollUntilHittable(first, in: app), "the first card's trash can be tapped")
        first.tap()

        XCTAssertTrue(app.staticTexts["Delete Exercise?"].waitForExistence(timeout: UITestWait.element),
                      "a card's trash on a two-exercise workout asks 'Delete Exercise?'")
        XCTAssertEqual(labelled("Delete Workout?").count, 0, "it does not ask 'Delete Workout?'")
        let confirm = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@",
                                                       "Delete", "sessionDetailCardTrash")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: UITestWait.element), "the dialog offers 'Delete'")
    }

    /// P7, decision 3 — the same "Edit" from Today's Last Workout card; edit mode ends when the screen is left.
    @MainActor
    func testEdit_fromTodaysLastWorkoutCard_andEditModeEndsWhenTheScreenIsLeft() throws {
        launch()
        openFromTodayCard()
        assertPlainView()

        editButton.tap()
        XCTAssertTrue(doneButton.waitForExistence(timeout: UITestWait.element), "edit mode shows 'Done'")
        XCTAssertTrue(poll { self.cardTrash.count == 2 },
                      "edit mode: each of the two cards shows its trash — \(cardTrash.count) found")

        let back = app.navigationBars.buttons.element(boundBy: 0)
        XCTAssertTrue(back.waitForExistence(timeout: UITestWait.element), "the Back button is there in edit mode")
        back.tap()
        XCTAssertTrue(lastWorkoutCard.waitForExistence(timeout: UITestWait.nav), "back on Today: the card is there")

        openFromTodayCard()
        assertPlainView()
    }

    // MARK: - Elements

    private var editButton: XCUIElement { app.navigationBars.buttons["Edit"] }
    private var doneButton: XCUIElement { app.navigationBars.buttons["Done"] }
    private var cardTrash: XCUIElementQuery { app.buttons.matching(identifier: "sessionDetailCardTrash") }
    private var lastWorkoutCard: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "todayLastWorkoutCard").firstMatch
    }

    /// Every element, of any type, labelled exactly `label`.
    @MainActor private func labelled(_ label: String) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label))
    }

    // MARK: - Assertions

    /// P6: "Edit" there and tappable; no "Done", no card trash, no "Add Set", nothing named "Edit set 1" or
    /// "Delete set 1".
    @MainActor private func assertPlainView(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(editButton.waitForExistence(timeout: UITestWait.element), "the plain view shows 'Edit'",
                      file: file, line: line)
        XCTAssertTrue(editButton.isHittable, "'Edit' can be tapped", file: file, line: line)
        XCTAssertTrue(doneButton.waitForNonExistence(timeout: UITestWait.element), "the plain view shows no 'Done'",
                      file: file, line: line)
        XCTAssertTrue(poll { self.cardTrash.count == 0 },
                      "the plain view shows no card trash — \(cardTrash.count) found", file: file, line: line)
        XCTAssertFalse(app.buttons["Add Set"].exists, "the plain view shows no 'Add Set'", file: file, line: line)
        for name in ["Edit set 1", "Delete set 1"] {
            XCTAssertEqual(labelled(name).count, 0, "the plain view has no element named '\(name)'",
                           file: file, line: line)
        }
    }

    // MARK: - Opening

    @MainActor private func launch() {
        app.launchArguments = ["-uitestSeedHistory", "-uitestDark"]
        app.launch()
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

    /// Waits for `element`, then swipes up until it exists and can be tapped (a lazy list builds a row only once it
    /// is near the screen). At most eight swipes.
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
