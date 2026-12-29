import XCTest

/// A finished workout's detail after Coach deletes from it (`docs/features/history.md` "Session detail" and "Deleting"):
/// the screen closes itself, once and with no word, when its workout is no longer stored, and stays while it is.
///
/// Set-up (no new launch argument): `-uitestSeedHistory` with one of Coach's two delete-card states. The Coach model, and
/// so the card — recorded by the real handler — is built when Coach is first opened, over the open detail (the Coach tab
/// slot presents a full-screen cover and keeps the selected tab, so the detail stays under it).
/// - `-uitestCoachDeleteWorkoutCard`: "Delete this workout?" for the newest finished workout with two exercises or more —
///   S2, four days ago, whose History title is the only one holding "Squat"; its cards are "Squat" (Low bar) and
///   "Deadlift" (Standard).
/// - `-uitestCoachDeleteExerciseCard`: "Delete this exercise from the workout?" for the Flat barbell bench of the newest
///   finished workout — S1, two days ago, History title "Bench Press · Barbell", cards "Flat · Barbell" and
///   "Incline · Barbell".
///
/// Dark via `-uitestDark`; `-uitestClearAgentTurns` on every launch, as `CoachCardsUITests` does. Tabs are addressed by
/// label. Helpers copied (not referenced) from `HistoryListAfterDeleteUITests` and `SessionDetailFollowsUITests`.
final class SessionDetailGoneUITests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - P1

    /// P1 — THE WORKOUT SCREEN CLOSES WHEN COACH DELETES ITS WORKOUT. With the detail of the workout the delete card
    /// names open from the History tab: after Confirm is tapped on Coach's workout delete card and Coach is closed, the
    /// History list is on screen, the detail (its "Edit" button, its exercise cards) is not, and the list has no row for
    /// that workout. A detail that does not close itself when its workout is gone — it stays on screen, empty — turns
    /// this test RED at the check that the detail is gone.
    @MainActor
    func testCoachDeletesTheOpenWorkout_detailClosesToHistoryList() throws {
        launch("-uitestCoachDeleteWorkoutCard")
        openHistory()
        let squatTitle = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Squat")).firstMatch
        bringIntoReach(squatTitle)
        XCTAssertTrue(squatTitle.exists && squatTitle.isHittable, "the History row holding 'Squat' can be tapped")
        let row = try XCTUnwrap(historyRows().first { $0.title.contains("Squat") }, "the History row holding 'Squat'")
        squatTitle.tap()

        XCTAssertTrue(editButton.appears(within: UITestWait.nav), "the session detail opens with 'Edit'")
        XCTAssertTrue(staticTexts("Squat").firstMatch.appears(within: UITestWait.element), "the detail's 'Squat' card")
        XCTAssertTrue(staticTexts("Deadlift").firstMatch.appears(within: UITestWait.element),
                      "the detail's 'Deadlift' card")

        confirmInCoach(cardTitle: "Delete this workout?")

        XCTAssertTrue(editButton.disappears(within: UITestWait.nav),
                      "the detail is gone: its 'Edit' button is no longer on screen after Coach deleted its workout")
        XCTAssertEqual(staticTexts("Squat").count, 0, "no 'Squat' card is left")
        XCTAssertEqual(staticTexts("Deadlift").count, 0, "no 'Deadlift' card is left")
        XCTAssertTrue(app.staticTexts["History"].appears(within: UITestWait.nav), "the History list is on screen")
        XCTAssertTrue(poll(timeout: UITestWait.nav) { self.staticTexts(row.date).count == 0 },
                      "no History row '\(row.date)' — nothing on screen reads the deleted workout's date")
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Squat")).count, 0,
                       "no History row holds 'Squat'")
    }

    // MARK: - P2

    /// P2 — THE WORKOUT SCREEN STAYS WHEN ONE EXERCISE IS DELETED. With the detail of the workout the exercise delete
    /// card names open from the History tab: after Confirm on Coach's exercise delete card and Coach closed, the detail
    /// is still on screen, shows the workout's other exercise and no card for the Flat barbell bench. A detail that
    /// closes itself whenever a set of its workout is deleted, though the workout is still stored, turns this test RED
    /// at the check that the detail is still shown.
    @MainActor
    func testCoachDeletesOneExercise_detailStaysWithTheOther() throws {
        launch("-uitestCoachDeleteExerciseCard")
        openHistory()
        let benchTitle = staticTexts("Bench Press · Barbell").firstMatch
        bringIntoReach(benchTitle)
        XCTAssertTrue(benchTitle.exists && benchTitle.isHittable, "the History row 'Bench Press · Barbell' can be tapped")
        benchTitle.tap()

        XCTAssertTrue(editButton.appears(within: UITestWait.nav), "the session detail opens with 'Edit'")
        XCTAssertTrue(staticTexts("Flat · Barbell").firstMatch.appears(within: UITestWait.element),
                      "the detail's 'Flat · Barbell' card")
        XCTAssertTrue(staticTexts("Incline · Barbell").firstMatch.appears(within: UITestWait.element),
                      "the detail's 'Incline · Barbell' card")

        confirmInCoach(cardTitle: "Delete this exercise from the workout?")

        XCTAssertTrue(editButton.appears(within: UITestWait.element),
                      "the detail is still shown: its 'Edit' button is on screen after Coach deleted one exercise")
        XCTAssertFalse(editButton.waitForNonExistence(timeout: 2),
                       "the detail is still shown: its 'Edit' button did not go away within two seconds")
        XCTAssertTrue(editButton.exists, "the detail is still shown after the settle")
        XCTAssertTrue(staticTexts("Incline · Barbell").firstMatch.appears(within: UITestWait.element),
                      "the workout's other exercise, 'Incline · Barbell', is shown")
        XCTAssertTrue(poll { self.staticTexts("Flat · Barbell").count == 0 }, "no card for 'Flat · Barbell' is left")
    }

    // MARK: - Shared steps

    @MainActor private func launch(_ coachState: String) {
        app.launchArguments = ["-uitestSeedHistory", coachState, "-uitestDark", "-uitestClearAgentTurns"]
        app.launch()
    }

    @MainActor private func openHistory(file: StaticString = #filePath, line: UInt = #line) {
        let tab = app.tabBars.buttons["History"]
        XCTAssertTrue(tab.appears(within: UITestWait.nav), "the History tab", file: file, line: line)
        tab.tap()
        XCTAssertTrue(app.staticTexts["History"].appears(within: UITestWait.nav), "History opens", file: file, line: line)
    }

    /// Over the open detail: the Coach tab, the pending card titled `cardTitle`, Confirm, its confirmed line, then Close;
    /// returns once the cover is gone.
    @MainActor private func confirmInCoach(cardTitle: String, file: StaticString = #filePath, line: UInt = #line) {
        app.tabBars.buttons["Coach"].tap()
        let close = app.buttons["coachCloseButton"]
        XCTAssertTrue(close.appears(within: UITestWait.nav), "the Coach cover is presented", file: file, line: line)
        XCTAssertTrue(app.staticTexts[cardTitle].appears(within: UITestWait.element), "the card '\(cardTitle)'",
                      file: file, line: line)
        let confirm = app.buttons["coachWriteConfirm"]
        XCTAssertTrue(confirm.appears(within: UITestWait.element), "Confirm is offered", file: file, line: line)
        XCTAssertTrue(scrollUntilHittable(confirm, in: app), "Confirm can be tapped", file: file, line: line)
        confirm.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "coachWriteLogged").firstMatch
                        .appears(within: UITestWait.element), "the card's confirmed line shows", file: file, line: line)
        XCTAssertTrue(close.isHittable, "Close can be tapped", file: file, line: line)
        close.tap()
        XCTAssertTrue(close.disappears(within: UITestWait.nav), "the Coach cover is gone", file: file, line: line)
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

    // MARK: - Elements

    @MainActor private var editButton: XCUIElement { app.navigationBars.buttons["Edit"] }

    /// The static texts labelled exactly `label`.
    @MainActor private func staticTexts(_ label: String) -> XCUIElementQuery {
        app.staticTexts.matching(NSPredicate(format: "label == %@", label))
    }

    // MARK: - Helpers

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
