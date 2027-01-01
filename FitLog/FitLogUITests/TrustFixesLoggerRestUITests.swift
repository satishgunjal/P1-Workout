import XCTest

/// The rest and the RIR after a failed Log Set or a failed delete in the logger (feature "trust-fixes", slice 4, P20 and
/// P21; docs/features/logger.md LG7, "Logging, RIR and rest" and "Editing and deleting a set"): a Log Set that stored
/// nothing starts no rest and keeps the chosen RIR, and a delete that did not save leaves the running rest alone. Each
/// launch passes one simulator-only argument that makes the FIRST save of one kind of logger set write fail
/// (`Views/ActiveWorkoutSetWrites.swift`); every later save is the real one. They read the screen only — no picture — on
/// the `-uitestSeedLastTime` history: Flat · Barbell bench, last time 175 × 7 · 175 × 6 · 155 × 6 · 155 × 5, in pounds.
/// Helpers copied (not referenced) from `TrustFixesFailureMessageUITests`, `TrustFixesSessionUITests` and
/// `LoggerDeleteRefillUITests`.
final class TrustFixesLoggerRestUITests: XCTestCase {

    private let app = XCUIApplication()
    private let benchKey = "bench_press|angle=flat|equipment=barbell"
    private let saveText = "Couldn't save the set — please try again"
    private let deleteText = "Couldn't delete the set — please try again"
    /// The input card's RIR chips. A logged row's own choices carry the same labels but are in the tree only when that
    /// row's pill was opened, which these tests never do.
    private let rirChips = ["0", "1", "2", "3", "4+"]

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

    /// P20 — the first Log Set fails: no rest starts and the chosen RIR stays; the second Log Set stores the set with that
    /// RIR, starts the rest and clears the chips. PLANT: a rest started, or an RIR cleared, by the failed Log Set → RED.
    @MainActor
    func testFailedLogSet_startsNoRest_keepsTheRIR_thenRetryStoresBoth() throws {
        openLogger(failing: "-uitestFailFirstSetLog")
        assertInputs(weight: "175", reps: "7", "on opening")
        XCTAssertTrue(app.buttons["Working"].isSelected, "Working is selected on opening")
        XCTAssertFalse(skip.exists, "no rest runs on opening")
        assertSelectedChips([], "no RIR is chosen on opening")
        tapRIRChip("2")
        assertSelectedChips(["2"], "RIR 2 is chosen after the tap on it")

        tapLogSet()

        XCTAssertTrue(message(saveText).appears(within: UITestWait.element), "the failed Log Set's message shows")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(skip.exists, "a Log Set that stored nothing starts no rest: there is no rest card")
        assertSelectedChips(["2"], "RIR 2, and only it, is still chosen after the failed Log Set")
        assertInputs(weight: "175", reps: "7", "after the failed Log Set")
        XCTAssertFalse(locate(row(1)), "there is no row 1: nothing was stored")

        tapLogSet()   // the chip is not touched again

        XCTAssertTrue(skip.appears(within: UITestWait.element), "the saved working set starts the rest")
        XCTAssertTrue(message(saveText).disappears(within: UITestWait.element), "the saved set takes the message away")
        assertRow1Label("175 × 7")
        XCTAssertTrue(locate(pill("RIR 2")), "the stored set carries the RIR chosen before the failed Log Set")
        XCTAssertFalse(locate(row(2)), "there is no row 2: the set was stored once")
        assertSelectedChips([], "no RIR is chosen after the saved Log Set")
    }

    /// P21 — the first delete of the set being rested on fails: the set and the rest stay; the second deletes the set and
    /// ends the rest. PLANT: a rest ended before a delete that did not save → RED.
    @MainActor
    func testFailedDelete_ofTheSetRestedOn_keepsTheRest_thenRetryEndsIt() throws {
        openLogger(failing: "-uitestFailFirstSetDelete")
        assertInputs(weight: "175", reps: "7", "on opening")
        XCTAssertTrue(app.buttons["Working"].isSelected, "Working is selected on opening")
        tapLogSet()
        XCTAssertTrue(skip.appears(within: UITestWait.element), "the saved working set starts the rest")
        assertRow1Label("175 × 7")

        tapRow1Trash()

        XCTAssertTrue(message(deleteText).appears(within: UITestWait.element), "the failed delete's message shows")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertTrue(skip.exists, "the rest goes on after a delete that did not save: its card is still there")
        XCTAssertTrue(locate(row(1)), "the set's row is still there after the failed delete")

        tapRow1Trash()

        XCTAssertTrue(row(1).disappears(within: UITestWait.element), "the second tap on the trash deletes the set")
        XCTAssertTrue(skip.disappears(within: UITestWait.element), "the rest ends with the deleted set")
        XCTAssertTrue(message(deleteText).disappears(within: UITestWait.element), "the saved delete takes the message away")
    }

    // MARK: - Elements

    /// The failure message that reads exactly `text`.
    @MainActor private func message(_ text: String) -> XCUIElement {
        app.buttons.matching(identifier: "failureMessage").matching(NSPredicate(format: "label == %@", text)).firstMatch
    }

    /// The rest card's Skip: there exactly while the rest card is (it stands outside the scroll view).
    @MainActor private var skip: XCUIElement { app.buttons["Skip"] }
    @MainActor private var weightField: XCUIElement { app.textFields["weightValue"] }
    @MainActor private var repsText: XCUIElement { app.staticTexts["repsValue"] }
    @MainActor private func row(_ n: Int) -> XCUIElement { app.staticTexts["loggedSetRow-\(benchKey)-\(n)"] }

    /// The RIR pill of a logged set's row that reads exactly `label`. Only the pill's button carries such a label.
    @MainActor private func pill(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    // MARK: - Opening

    @MainActor
    private func openLogger(failing failArgument: String) {
        app.launchArguments = ["-uitestSeedLastTime", failArgument]
        app.launch()
        let start = app.buttons["Start Workout"]
        let resume = app.buttons["Resume Workout"]
        if start.appears(within: UITestWait.nav) { start.tap() }
        else if resume.appears(within: UITestWait.element) { resume.tap() }
        XCTAssertTrue(app.buttons["Log Set"].appears(within: UITestWait.nav), "the logger opens")
    }

    // MARK: - Checking

    /// The weight and reps read `weight` and `reps`. Polls up to `UITestWait.element`, then checks each exactly.
    @MainActor
    private func assertInputs(weight: String, reps: String, _ when: String,
                              file: StaticString = #filePath, line: UInt = #line) {
        showInputCard(file: file, line: line)
        _ = poll { weightField.value as? String == weight && repsText.label == reps }
        XCTAssertEqual(weightField.value as? String, weight, "the weight \(when)", file: file, line: line)
        XCTAssertEqual(repsText.label, reps, "the reps \(when)", file: file, line: line)
    }

    /// Exactly the RIR chips `expected` read selected, all five being there. Polls up to `UITestWait.element`.
    @MainActor
    private func assertSelectedChips(_ expected: [String], _ what: String,
                                     file: StaticString = #filePath, line: UInt = #line) {
        showInputCard(file: file, line: line)
        for chip in rirChips {
            XCTAssertTrue(app.buttons[chip].appears(within: UITestWait.element), "the RIR chip '\(chip)' is there",
                          file: file, line: line)
        }
        _ = poll { selectedChips() == expected }
        XCTAssertEqual(selectedChips(), expected, what, file: file, line: line)
    }

    @MainActor private func selectedChips() -> [String] { rirChips.filter { app.buttons[$0].isSelected } }

    /// Row 1 of the variation's card reads `label` (the notation). Polls up to `UITestWait.element`.
    @MainActor
    private func assertRow1Label(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(locate(row(1)), "the set's row appears", file: file, line: line)
        _ = poll { row(1).label == label }
        XCTAssertEqual(row(1).label, label, "row 1 shows the stored set", file: file, line: line)
    }

    // MARK: - Acting

    /// Taps the RIR chip `value` ONCE: a second tap would clear it.
    @MainActor
    private func tapRIRChip(_ value: String, file: StaticString = #filePath, line: UInt = #line) {
        showInputCard(file: file, line: line)
        let chip = app.buttons[value]
        revealAtTop(chip, "the RIR chip '\(value)'", file: file, line: line)
        chip.tap()
    }

    @MainActor
    private func tapLogSet(file: StaticString = #filePath, line: UInt = #line) {
        showInputCard(file: file, line: line)
        let log = app.buttons["Log Set"]
        revealAtTop(log, "Log Set", file: file, line: line)
        log.tap()
    }

    /// Row 1's trash button ("Delete set 1"): no dialog.
    @MainActor
    private func tapRow1Trash(file: StaticString = #filePath, line: UInt = #line) {
        let trash = app.buttons["Delete set 1"]
        XCTAssertTrue(locate(trash), "row 1's trash button is there", file: file, line: line)
        showInputCard(file: file, line: line)
        XCTAssertTrue(scrollUntilHittable(trash, in: app), "row 1's trash button can be tapped", file: file, line: line)
        trash.tap()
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

    /// The input card on screen: the weight field can be tapped.
    @MainActor
    private func showInputCard(file: StaticString = #filePath, line: UInt = #line) {
        revealAtTop(weightField, "the input card", file: file, line: line)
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
