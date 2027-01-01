import XCTest

/// A failed save of a set is undone (docs/features/logger.md, "Editing and deleting a set", "Logging, RIR and rest" and
/// "Failures"): "Couldn't save the set" means nothing was saved, a retry saves once, and what the screen shows is what
/// is stored. A failed Update or edit-card Delete keeps the edit card open on the set with the typed numbers, its row
/// showing the stored values; a failed Log keeps the typed numbers. The view is not unit-testable, so these three UI
/// tests are the proof. Each launch passes one simulator-only argument that makes the FIRST save of one kind of logger
/// set write fail (`Views/ActiveWorkoutSetWrites.swift`); every later save is the real one. They read the screen only —
/// no screenshot — on the `-uitestSeedLastTime` history: Flat · Barbell bench, last time 175 × 7 · 175 × 6 · 155 × 6 ·
/// 155 × 5, in pounds.
final class LoggerFailedSaveUITests: XCTestCase {

    private let app = XCUIApplication()
    private let benchKey = "bench_press|angle=flat|equipment=barbell"
    private let saveToast = "Couldn't save the set — please try again"
    private let deleteToast = "Couldn't delete the set — please try again"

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

    /// P8 — the first Update fails: the edit card stays open with the typed numbers, the row shows the stored values;
    /// the second Update saves.
    @MainActor
    func testFailedUpdate_keepsEditOpen_rowShowsStoredValues_thenRetrySaves() throws {
        openLogger(failing: "-uitestFailFirstSetUpdate")

        assertInputs(weight: "175", reps: "7", warmup: false, "on opening")
        tapLogSet()
        let skip = app.buttons["Skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: UITestWait.element), "a working set starts the rest")
        skip.tap()
        assertRow1Label("175 × 7")

        openRow1ForEdit()
        assertInputs(weight: "175", reps: "7", warmup: false, "the edit card holds the set")
        typeWeight("180")
        tapRepsPlus(expecting: "8")

        tapUpdate()

        assertToast(saveToast)
        assertEditOpen()
        assertInputs(weight: "180", reps: "8", warmup: false, "after the failed Update: the typed numbers")
        assertRow1Label("175 × 7")

        tapUpdate()

        assertRow1Label("180 × 8")
        assertEditEnded()
        assertNoRow(2)
    }

    /// P9 — the first edit-card Delete fails: the set stays, the edit card stays open with the typed numbers and the
    /// inputs are not refilled; the second Delete deletes it and refills the inputs from the highlighted set.
    @MainActor
    func testFailedDeleteFromEditCard_keepsSetAndEditOpen_noRefill() throws {
        openLogger(failing: "-uitestFailFirstSetDelete")

        assertInputs(weight: "175", reps: "7", warmup: false, "on opening")
        selectKind("Warmup")
        typeWeight("135")
        tapRepsPlus(expecting: "8")
        tapLogSet()
        assertRow1Label("135 × 8")

        openRow1ForEdit()
        assertInputs(weight: "135", reps: "8", warmup: true, "the edit card holds the warm-up")
        tapRepsPlus(expecting: "9")

        try deleteFromEditCard()

        assertToast(deleteToast)
        assertRow1Label("135 × 8")
        assertEditOpen()
        assertInputs(weight: "135", reps: "9", warmup: true, "after the failed delete: the typed numbers, no refill")

        try deleteFromEditCard()

        assertRow1Gone()
        assertEditEnded()
        assertInputs(weight: "175", reps: "7", warmup: false, "after the saved delete: last time's set 1")
    }

    /// P10 — the first Log fails: nothing is stored and the typed numbers stay; the second Log stores the set once.
    @MainActor
    func testFailedLog_keepsTypedNumbers_thenRetryStoresOneSet() throws {
        openLogger(failing: "-uitestFailFirstSetLog")

        assertInputs(weight: "175", reps: "7", warmup: false, "on opening")
        assertNextSet(1)
        typeWeight("180")
        tapRepsPlus(expecting: "8")

        tapLogSet()

        assertToast(saveToast)
        assertNoRow(1)
        assertInputs(weight: "180", reps: "8", warmup: false, "after the failed Log: the typed numbers")
        assertNextSet(1)

        tapLogSet()

        assertRow1Label("180 × 8")
        assertNoRow(2)
        assertNextSet(2)
        assertInputs(weight: "175", reps: "6", warmup: false, "after the saved Log: last time's set 2")
    }

    // MARK: - Opening

    @MainActor
    private func openLogger(failing failArgument: String) {
        app.launchArguments = ["-uitestSeedLastTime", failArgument]
        app.launch()
        let start = app.buttons["Start Workout"]
        let resume = app.buttons["Resume Workout"]
        if start.waitForExistence(timeout: UITestWait.nav) { start.tap() }
        else if resume.waitForExistence(timeout: UITestWait.element) { resume.tap() }
        XCTAssertTrue(app.buttons["Log Set"].waitForExistence(timeout: UITestWait.nav), "the logger opens")
    }

    // MARK: - Reading the screen

    private var weightField: XCUIElement { app.textFields["weightValue"] }
    private var repsText: XCUIElement { app.staticTexts["repsValue"] }
    private var row1: XCUIElement { row(1) }
    private func row(_ n: Int) -> XCUIElement { app.staticTexts["loggedSetRow-\(benchKey)-\(n)"] }

    @MainActor private func readWeight() -> String? { weightField.value as? String }
    @MainActor private func readReps() -> String { repsText.label }

    /// The first element, of any type, whose label is exactly `label`.
    @MainActor
    private func element(labelled label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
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
        if target.exists || target.waitForExistence(timeout: 2) { return true }
        for _ in 0..<6 {
            scroller(in: app).swipeUp()
            if target.exists { return true }
        }
        return target.waitForExistence(timeout: UITestWait.element)
    }

    /// The toast reads exactly `text`. Checked first after the tap: it is on screen for 3 seconds.
    @MainActor
    private func assertToast(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element(labelled: text).waitForExistence(timeout: UITestWait.element),
                      "the toast '\(text)' is shown", file: file, line: line)
    }

    /// The weight and reps read `weight` and `reps`, and the Working / Warmup choice reads `warmup`. Polls up to
    /// `UITestWait.element`, then checks each value exactly.
    @MainActor
    private func assertInputs(weight: String, reps: String, warmup: Bool, _ when: String,
                              file: StaticString = #filePath, line: UInt = #line) {
        showInputCard(file: file, line: line)
        _ = poll {
            readWeight() == weight && readReps() == reps && app.buttons["Warmup"].isSelected == warmup
        }
        XCTAssertEqual(readWeight(), weight, "the weight \(when)", file: file, line: line)
        XCTAssertEqual(readReps(), reps, "the reps \(when)", file: file, line: line)
        XCTAssertEqual(app.buttons["Warmup"].isSelected, warmup, "Warmup selected \(when)", file: file, line: line)
        XCTAssertEqual(app.buttons["Working"].isSelected, !warmup, "Working selected \(when)", file: file, line: line)
    }

    /// Row 1 of the variation's card reads `label` (the notation). Polls up to `UITestWait.element`.
    @MainActor
    private func assertRow1Label(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(locate(row1), "row 1 exists", file: file, line: line)
        _ = poll { row1.exists && row1.label == label }
        XCTAssertTrue(row1.exists, "row 1 exists", file: file, line: line)
        XCTAssertEqual(row1.label, label, "row 1's notation", file: file, line: line)
    }

    /// Row 1 is gone: waits up to `UITestWait.element` and fails when it is still there.
    @MainActor
    private func assertRow1Gone(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(row1.waitForNonExistence(timeout: UITestWait.element), "row 1 is gone",
                      file: file, line: line)
    }

    /// Row `n` does not exist anywhere on the screen: scrolled for, and waited for, it never appears.
    @MainActor
    private func assertNoRow(_ n: Int, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(locate(row(n)), "row \(n) does not exist", file: file, line: line)
    }

    /// The edit is still open: Update is there and Log Set is not.
    @MainActor
    private func assertEditOpen(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.buttons["Update"].waitForExistence(timeout: UITestWait.element), "Update is still there",
                      file: file, line: line)
        XCTAssertFalse(app.buttons["Log Set"].exists, "Log Set is not: the edit is still open", file: file, line: line)
    }

    /// The edit ended: Log Set is back and Update is gone.
    @MainActor
    private func assertEditEnded(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.buttons["Log Set"].waitForExistence(timeout: UITestWait.element), "Log Set is back",
                      file: file, line: line)
        XCTAssertTrue(app.buttons["Update"].waitForNonExistence(timeout: UITestWait.element),
                      "Update is gone: the edit ended", file: file, line: line)
    }

    /// The "Last time" block's label ends "Next: set `n`." — polled up to `UITestWait.element`.
    @MainActor
    private func assertNextSet(_ n: Int, file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<3 { scroller(in: app).swipeDown() }
        let block = app.descendants(matching: .any)["lastTimeBlock"]
        XCTAssertTrue(block.waitForExistence(timeout: UITestWait.element), "the Last time block",
                      file: file, line: line)
        let suffix = "Next: set \(n)."
        let reached = poll { block.label.hasSuffix(suffix) }
        XCTAssertTrue(reached, "the Last time block should end '\(suffix)' — its label reads '\(block.label)'",
                      file: file, line: line)
    }

    // MARK: - Acting on the input card

    @MainActor
    private func selectKind(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        showInputCard(file: file, line: line)
        let segment = app.buttons[name]
        XCTAssertTrue(segment.waitForExistence(timeout: UITestWait.element), "the '\(name)' choice", file: file, line: line)
        tapChoice(name, among: ["Working", "Warmup"], in: app, limit: UITestWait.element,
                  message: "'\(name)' is selected after the tap", file: file, line: line)
    }

    /// The weight field holds no text: it has no value, an empty one, or — an empty field reports its hint as its
    /// value — its placeholder.
    @MainActor
    private func weightFieldIsEmpty() -> Bool {
        guard let text = readWeight(), !text.isEmpty else { return true }
        return text == weightField.placeholderValue
    }

    /// Replaces the weight with `value`: taps the field's trailing edge (the text is centred in a full-width field, so
    /// the cursor lands after the last character), deletes one character per character read — up to 3 passes — and
    /// confirms the field is empty before typing; then types `value` and confirms the field reads it.
    @MainActor
    private func typeWeight(_ value: String, file: StaticString = #filePath, line: UInt = #line) {
        showInputCard(file: file, line: line)
        for _ in 0..<3 {
            weightField.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
            let current = readWeight() ?? ""
            if !current.isEmpty {
                weightField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
            }
            if poll(2, { weightFieldIsEmpty() }) { break }
        }
        XCTAssertTrue(weightFieldIsEmpty(), "the weight field is empty before typing — it reads '\(readWeight() ?? "nil")'",
                      file: file, line: line)
        weightField.typeText(value)
        if app.buttons["Done"].exists { app.buttons["Done"].tap() }
        XCTAssertTrue(poll { readWeight() == value }, "the weight field reads '\(value)' — it reads '\(readWeight() ?? "nil")'",
                      file: file, line: line)
        XCTAssertEqual(readWeight(), value, "the typed weight", file: file, line: line)
    }

    /// Taps the reps "+" (the second plus stepper on the card) once and checks the reps read `expected`.
    @MainActor
    private func tapRepsPlus(expecting expected: String, file: StaticString = #filePath, line: UInt = #line) {
        showInputCard(file: file, line: line)
        let plus = app.buttons.matching(identifier: "plus.circle.fill").element(boundBy: 1)
        XCTAssertTrue(plus.isHittable, "the reps + can be tapped", file: file, line: line)
        plus.tap()
        _ = poll { readReps() == expected }
        XCTAssertEqual(readReps(), expected, "the reps after the + tap", file: file, line: line)
    }

    @MainActor
    private func tapLogSet(file: StaticString = #filePath, line: UInt = #line) {
        showInputCard(file: file, line: line)
        let log = app.buttons["Log Set"]
        revealAtTop(log, "Log Set", file: file, line: line)
        log.tap()
    }

    // MARK: - Editing and deleting

    /// Taps row 1 and waits for the edit card.
    @MainActor
    private func openRow1ForEdit(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(locate(row1), "row 1 exists", file: file, line: line)
        showInputCard(file: file, line: line)
        XCTAssertTrue(scrollUntilHittable(row1, in: app), "row 1 can be tapped", file: file, line: line)
        row1.tap()
        XCTAssertTrue(app.buttons["Update"].waitForExistence(timeout: UITestWait.element), "the edit card shows Update",
                      file: file, line: line)
    }

    /// The edit card's Update.
    @MainActor
    private func tapUpdate(file: StaticString = #filePath, line: UInt = #line) {
        showInputCard(file: file, line: line)
        let update = app.buttons["Update"]
        XCTAssertTrue(update.waitForExistence(timeout: UITestWait.element), "the edit card's Update",
                      file: file, line: line)
        revealAtTop(update, "the edit card's Update", file: file, line: line)
        update.tap()
    }

    /// The edit card's Delete, then the confirmation dialog's Delete. The edit card's button is the one labelled
    /// exactly "Delete" on Update's row (a set row's trash button is labelled "Delete set N").
    @MainActor
    private func deleteFromEditCard(file: StaticString = #filePath, line: UInt = #line) throws {
        let update = app.buttons["Update"]
        revealAtTop(update, "the edit card's Update", file: file, line: line)
        let found = app.buttons.matching(NSPredicate(format: "label == 'Delete'")).allElementsBoundByIndex
            .first { abs($0.frame.midY - update.frame.midY) < 2 }
        let delete = try XCTUnwrap(found, "the edit card shows Delete beside Update")
        XCTAssertTrue(delete.isHittable, "the edit card's Delete can be tapped", file: file, line: line)
        delete.tap()
        let confirm = app.sheets.buttons["Delete"]
        XCTAssertTrue(confirm.waitForExistence(timeout: UITestWait.element), "the confirmation dialog's Delete",
                      file: file, line: line)
        confirm.tap()
    }
}
