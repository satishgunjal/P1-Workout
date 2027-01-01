import XCTest

/// A failed Start, Finish or RIR change is undone and the screen stays where it is (feature "trust-fixes", slice 3, P15 to
/// P18; docs/features/logger.md, "Finishing and discarding" and "Failures"): the message that names the action shows, and
/// a second tap does the whole action and takes the message away. Each launch passes one simulator-only argument that
/// makes the FIRST save of one kind fail (`Views/ActiveWorkoutSessionWrites.swift`); every later save is the real one.
/// They read the screen only — no picture. Helpers copied (not referenced) from `TrustFixesFailureMessageUITests`,
/// `DiscardWorkoutUITests` and `TodayActiveCardUITests`.
final class TrustFixesSessionUITests: XCTestCase {

    private let app = XCUIApplication()
    private let benchKey = "bench_press|angle=flat|equipment=barbell"
    private let startText = "Couldn't start the workout — please try again"
    private let finishText = "Couldn't save the workout — please try again"
    private let rirText = "Couldn't save the RIR — please try again"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        // Discard the active session this test leaves, so later tests start clean.
        let clean = XCUIApplication()
        clean.launchArguments = ["-uitestClean"]
        clean.launch()
        clean.terminate()
    }

    // MARK: - The tests

    /// P16 — the first Save Workout fails: the finish screen stays with the typed note; the second saves and closes it.
    /// PLANT: a finish screen that closes after the failed save → RED at the check that it is still shown.
    @MainActor
    func testFailedSaveWorkout_finishScreenStaysWithTheNote_thenRetryClosesIt() throws {
        let note = "Good steady session"
        launchToday(["-uitestClean", "-uitestFailFirstFinish"])
        startButton.tap()
        XCTAssertTrue(app.buttons["Log Set"].appears(within: UITestWait.nav), "the logger opens")
        logWarmUp()

        app.buttons["Finish"].tap()
        XCTAssertTrue(finishBar.appears(within: UITestWait.nav), "the finish screen opens")
        typeNote(note)
        saveWorkout.tap()

        assertFinishScreenShown("right after the failed save")
        Thread.sleep(forTimeInterval: 2)
        assertFinishScreenShown("2 seconds after the failed save")
        XCTAssertEqual(noteField.value as? String, note, "the typed note is still in its field")
        XCTAssertTrue(message(finishText).appears(within: UITestWait.element), "the message shows")

        saveWorkout.tap()

        XCTAssertTrue(finishBar.disappears(within: UITestWait.nav), "the finish screen closes")
        assertTodayWithNoWorkout()
        XCTAssertTrue(message(finishText).disappears(within: UITestWait.element),
                      "the saved finish takes the message away, with no tap on it")
    }

    /// P17 — the first Start fails: no logger opens and no workout is in progress; the second Start opens the logger.
    /// PLANT: a logger opened after the failed start → RED.
    @MainActor
    func testFailedStart_opensNoLogger_thenRetryOpensIt() throws {
        launchToday(["-uitestClean", "-uitestFailFirstStart"])

        startButton.tap()

        XCTAssertTrue(message(startText).appears(within: UITestWait.element), "the message shows")
        XCTAssertFalse(app.buttons["Log Set"].exists, "the logger is not on screen")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(app.buttons["Log Set"].exists, "nor 2 seconds later")
        assertTodayWithNoWorkout()
        XCTAssertTrue(startButton.isHittable, "Start Workout can be tapped: nothing lies over Today")
        XCTAssertTrue(message(startText).exists, "the message is still there")

        startButton.tap()

        XCTAssertTrue(app.buttons["Log Set"].appears(within: UITestWait.nav), "the second Start opens the logger")
        XCTAssertTrue(message(startText).disappears(within: UITestWait.element), "and takes the message away")
    }

    /// P18 — Today's one-tap Finish (on the card of a workout that has gone stale, the only card that has it) fails: the
    /// card stays; the second Finish ends the workout. PLANT: a card that goes after the failed finish → RED.
    @MainActor
    func testFailedFinishOnToday_cardStays_thenRetryFinishes() throws {
        app.launchArguments = ["-uitestSeedStaleHome", "-uitestFailFirstFinish"]
        app.launch()
        XCTAssertTrue(staleCardTitle.appears(within: UITestWait.nav), "Today shows the stale workout's card")

        cardFinish.tap()

        assertStaleCardShown("right after the failed finish")
        XCTAssertFalse(app.buttons["Finish anyway"].exists, "no empty-workout question: the seeded workout has sets")
        Thread.sleep(forTimeInterval: 2)
        assertStaleCardShown("2 seconds after the failed finish")
        XCTAssertTrue(message(finishText).appears(within: UITestWait.element), "the message shows")

        cardFinish.tap()

        XCTAssertTrue(staleCardTitle.disappears(within: UITestWait.nav), "the card goes")
        assertTodayWithNoWorkout()
        XCTAssertTrue(message(finishText).disappears(within: UITestWait.element), "the saved finish takes the message away")
    }

    /// P15 on screen — the first RIR change fails: the pill still shows no RIR; the same choice again sets it.
    /// PLANT: the RIR left at the new value, which the second tap then clears → RED.
    @MainActor
    func testFailedRIRChange_pillShowsTheOldValue_thenTheSameChoiceSetsIt() throws {
        app.launchArguments = ["-uitestSeedLastTime", "-uitestFailFirstRIRChange"]
        app.launch()
        XCTAssertTrue(startButton.appears(within: UITestWait.nav), "Today shows Start Workout")
        startButton.tap()
        XCTAssertTrue(app.buttons["Log Set"].appears(within: UITestWait.nav), "the logger opens")
        logWarmUp()
        XCTAssertTrue(locate(pill("+ RIR")), "the logged set has no RIR")

        chooseRowRIR("3", pillReads: "+ RIR")

        XCTAssertTrue(message(rirText).appears(within: UITestWait.element), "the message shows")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(pill("+ RIR").exists, "the pill still shows no RIR")
        XCTAssertFalse(pill("RIR 3").exists, "and not the choice that was not saved")

        chooseRowRIR("3", pillReads: "+ RIR")

        XCTAssertTrue(pill("RIR 3").appears(within: UITestWait.element), "the same choice again is set, not cleared")
        XCTAssertFalse(pill("+ RIR").exists, "the pill no longer reads '+ RIR'")
        XCTAssertTrue(message(rirText).disappears(within: UITestWait.element), "the saved change takes the message away")
    }

    // MARK: - Elements

    /// The failure message that reads exactly `text`.
    @MainActor private func message(_ text: String) -> XCUIElement {
        app.buttons.matching(identifier: "failureMessage").matching(NSPredicate(format: "label == %@", text)).firstMatch
    }

    @MainActor private var startButton: XCUIElement { app.buttons["Start Workout"] }
    @MainActor private var finishBar: XCUIElement { app.navigationBars["Finish Workout"] }
    @MainActor private var saveWorkout: XCUIElement { app.buttons["Save Workout"] }
    @MainActor private var staleCardTitle: XCUIElement { app.staticTexts["Workout Still Active"] }
    /// The stale card's Finish, by its accessibility label.
    @MainActor private var cardFinish: XCUIElement { app.buttons["Finish Workout"] }
    @MainActor private var weightField: XCUIElement { app.textFields["weightValue"] }
    @MainActor private var row1: XCUIElement { app.staticTexts["loggedSetRow-\(benchKey)-1"] }

    /// The finish screen's note field: a vertical-axis TextField, which XCUITest may show as a text field or a text view.
    @MainActor private var noteField: XCUIElement {
        let asField = app.textFields["finishNoteField"]
        return asField.exists ? asField : app.textViews["finishNoteField"]
    }

    /// The RIR pill of a logged set's row that reads exactly `label`. Only the pill's button carries such a label.
    @MainActor private func pill(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// The choice `value` of row 1's open RIR choices, or nil when they are closed. The input card's RIR chips carry the
    /// same labels but stand ABOVE the row; the row's own choices stand directly under it.
    @MainActor private func rowRIRChoice(_ value: String) -> XCUIElement? {
        guard row1.exists else { return nil }
        let rowBottom = row1.frame.maxY
        return app.buttons.matching(NSPredicate(format: "label == %@", value)).allElementsBoundByIndex.first {
            let top = $0.frame.minY
            return top >= rowBottom && top < rowBottom + 60
        }
    }

    // MARK: - Checking

    @MainActor
    private func assertFinishScreenShown(_ when: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(finishBar.exists, "the finish screen is still on screen \(when)", file: file, line: line)
        XCTAssertTrue(saveWorkout.exists, "with its Save Workout \(when)", file: file, line: line)
    }

    @MainActor
    private func assertStaleCardShown(_ when: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(staleCardTitle.exists, "the workout's card is still shown \(when)", file: file, line: line)
        XCTAssertTrue(cardFinish.exists, "with its Finish \(when)", file: file, line: line)
    }

    /// Today is on screen with no workout in progress, and the logger is gone. It first WAITS for the logger to go: after a
    /// saved finish its cover is still sliding away while Today's elements are already in the tree beneath it. A logger
    /// still there after the wait fails the test.
    @MainActor
    private func assertTodayWithNoWorkout(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.buttons["Log Set"].disappears(within: UITestWait.nav), "the logger goes", file: file, line: line)
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: UITestWait.nav), "Today is on screen", file: file, line: line)
        XCTAssertTrue(startButton.appears(within: UITestWait.element), "Today offers Start Workout", file: file, line: line)
        XCTAssertFalse(app.buttons["Resume Workout"].exists, "and no Resume Workout", file: file, line: line)
        XCTAssertFalse(app.buttons["Log Set"].exists, "the logger is not on screen", file: file, line: line)
    }

    // MARK: - Acting

    /// Launches with `arguments` and waits for Today's Start Workout.
    @MainActor
    private func launchToday(_ arguments: [String], file: StaticString = #filePath, line: UInt = #line) {
        app.launchArguments = arguments
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].appears(within: UITestWait.nav), "Today opens", file: file, line: line)
        XCTAssertTrue(startButton.appears(within: UITestWait.element), "with Start Workout", file: file, line: line)
    }

    /// Types `text` into the finish screen's note field and closes the keyboard.
    @MainActor
    private func typeNote(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(settingsElement("finishNoteField", in: app).appears(within: UITestWait.element), "the note field",
                      file: file, line: line)
        noteField.tap()
        noteField.typeText(text)
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.appears(within: UITestWait.element), "the keyboard's Done", file: file, line: line)
        done.tap()
        XCTAssertTrue(app.keyboards.firstMatch.disappears(within: UITestWait.element), "the keyboard closes",
                      file: file, line: line)
        XCTAssertEqual(noteField.value as? String, text, "the field holds the typed note", file: file, line: line)
    }

    /// Logs one warm-up, with no RIR: a working set would start the rest card.
    @MainActor
    private func logWarmUp(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(weightField.appears(within: UITestWait.element), "the input card's weight field", file: file, line: line)
        revealAtTop(weightField, "the input card", file: file, line: line)
        tapChoice("Warmup", among: ["Working", "Warmup"], in: app, limit: UITestWait.element,
                  message: "'Warmup' is selected after the tap", file: file, line: line)
        let log = app.buttons["Log Set"]
        revealAtTop(log, "Log Set", file: file, line: line)
        log.tap()
        XCTAssertTrue(locate(row1), "the warm-up is logged", file: file, line: line)
    }

    /// Opens row 1's RIR choices from its pill, which reads `pillReads`, and taps the choice `value`.
    @MainActor
    private func chooseRowRIR(_ value: String, pillReads: String, file: StaticString = #filePath, line: UInt = #line) {
        let rirPill = pill(pillReads)
        XCTAssertTrue(rirPill.appears(within: UITestWait.element), "the row's pill reads '\(pillReads)'",
                      file: file, line: line)
        if !rirPill.isHittable { revealAtTop(weightField, "the input card", file: file, line: line) }   // then down to it
        XCTAssertTrue(scrollUntilHittable(rirPill, in: app), "the row's pill can be tapped", file: file, line: line)
        rirPill.tap()
        XCTAssertTrue(poll { rowRIRChoice(value) != nil }, "the row's RIR choices open", file: file, line: line)

        // The choices open under the row, perhaps below the fold: small steps until this one can be tapped.
        var steps = 0
        while rowRIRChoice(value)?.isHittable != true && steps < 6 {
            nudge(scroller(in: app), down: false)
            steps += 1
        }
        guard let choice = rowRIRChoice(value), choice.isHittable else {
            return XCTFail("the row's RIR choice '\(value)' can be tapped", file: file, line: line)
        }
        choice.tap()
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

    /// Brings `target` into the screen's element tree — it may be below the fold. True when it exists.
    @MainActor
    private func locate(_ target: XCUIElement) -> Bool {
        if target.appears(within: 2) { return true }
        for _ in 0..<6 {
            scroller(in: app).swipeUp()
            if target.exists { return true }
        }
        return target.appears(within: UITestWait.element)
    }

    /// Polls `condition` until it holds; returns whether it did within `timeout` seconds.
    @MainActor
    private func poll(_ timeout: TimeInterval = UITestWait.element, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() >= deadline { return false }
            Thread.sleep(forTimeInterval: 0.25)
        }
        return true
    }
}
