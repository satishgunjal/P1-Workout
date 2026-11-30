import XCTest

/// The finish sheet's exercise chips count warm-ups (docs/features/logger.md, "Finishing and discarding"): each chip
/// counts its OWN exercise's working and warm-up sets through `SetFormatting.setCountText`. A workout is logged through
/// the logger from a clean store — Bench Press one warm-up; Squat one warm-up, then two working sets — and the finish
/// sheet's chips are read by their identifiers. Ends with the committed screenshot
/// `logger-15-finish-sheet-warmup-chips-dark`. A second workout — a Squat warm-up, a Bench Press working set, a Squat
/// working set — checks the chips stand left to right in first-logged order, warm-ups counted, and ends with
/// `logger-16-finish-sheet-first-logged-order-dark`.
///
/// The moves are the ones the passing logger suites make: `LoggerDeleteRefillUITests` / `LoggerFailedSaveUITests` for
/// starting a workout, the Working / Warmup segment, Log Set and Skip (the input card is brought on screen by swiping
/// DOWN until the weight field can be tapped, then the control is tapped); `LoggerScreenshotTests.selectExercise` for
/// the exercise switch; `DiscardWorkoutUITests` for opening the finish sheet. Every assertion names its step.
final class FinishWorkoutChipsUITests: XCTestCase {

    private let app = XCUIApplication()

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

    /// P2 on screen: Squat (1 warm-up, 2 working) reads "2 sets · 1 warmup"; Bench Press (1 warm-up) reads "1 warmup
    /// set", not "0 sets" — each from its own sets only.
    @MainActor
    func testChips_countWarmups_fromEachExercisesOwnSets() throws {
        // STEP 1 — start a workout on a clean store; the logger opens on Bench Press.
        openLogger()
        XCTAssertTrue(app.buttons["Bench Press"].firstMatch.waitForExistence(timeout: UITestWait.element),
                      "step 1: the logger opens on Bench Press (the clean store's default exercise)")

        // STEP 2 — Bench Press: one warm-up.
        selectKind("Warmup", step: "step 2 (Bench Press warm-up)")
        tapLogSet(step: "step 2 (Bench Press warm-up)")
        XCTAssertTrue(locate(app.buttons["Delete set 1"]), "step 2: Bench Press's warm-up is logged as row 1")
        XCTAssertFalse(app.buttons["Skip"].exists, "step 2: a warm-up starts no rest")

        // STEP 3 — switch to Squat.
        selectExercise(to: "Squat", from: "Bench Press", step: "step 3 (switch to Squat)")
        XCTAssertTrue(app.buttons["Delete set 1"].waitForNonExistence(timeout: UITestWait.element),
                      "step 3: the logger shows Squat's sets only — none yet")

        // STEP 4 — Squat: one warm-up.
        selectKind("Warmup", step: "step 4 (Squat warm-up)")
        tapLogSet(step: "step 4 (Squat warm-up)")
        XCTAssertTrue(locate(app.buttons["Delete set 1"]), "step 4: Squat's warm-up is logged as row 1")

        // STEP 5 — Squat: two working sets, each followed by its rest, skipped.
        selectKind("Working", step: "step 5 (Squat working set 1)")
        tapLogSet(step: "step 5 (Squat working set 1)")
        skipRest(step: "step 5 (Squat working set 1)")
        XCTAssertTrue(locate(app.buttons["Delete set 2"]), "step 5: Squat's first working set is row 2")
        selectKind("Working", step: "step 5 (Squat working set 2)")
        tapLogSet(step: "step 5 (Squat working set 2)")
        skipRest(step: "step 5 (Squat working set 2)")
        XCTAssertTrue(locate(app.buttons["Delete set 3"]), "step 5: Squat's second working set is row 3")

        // STEP 6 — open the finish sheet.
        scrollToTop()
        let finish = app.buttons["Finish"]
        XCTAssertTrue(finish.waitForExistence(timeout: UITestWait.element), "step 6: the logger's Finish")
        finish.tap()
        XCTAssertTrue(app.buttons["Save Workout"].waitForExistence(timeout: UITestWait.nav),
                      "step 6: the finish sheet opens")

        // STEP 7 — the chips.
        let squatCount = app.staticTexts["finishChipCount-squat"]
        let benchCount = app.staticTexts["finishChipCount-bench_press"]
        let squatName = app.staticTexts["finishChipName-squat"]
        let benchName = app.staticTexts["finishChipName-bench_press"]
        let chipTexts = [(squatCount, "Squat's count"), (benchCount, "Bench Press's count"),
                         (squatName, "Squat's name"), (benchName, "Bench Press's name")]
        for (text, what) in chipTexts {
            XCTAssertTrue(text.waitForExistence(timeout: UITestWait.element), "step 7: the chip text — \(what)")
        }

        XCTAssertEqual(squatCount.label, "2 sets \u{00B7} 1 warmup",
                       "step 7: Squat's chip counts its own working and warm-up sets")
        XCTAssertEqual(benchCount.label, "1 warmup set", "step 7: Bench Press's warm-up is named, not \"0 sets\"")
        let counts = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH %@", "finishChipCount-"))
        XCTAssertEqual(counts.count, 2, "step 7: one chip per exercise")
        XCTAssertTrue(squatName.label.hasPrefix("Squat"), "step 7: Squat's chip name, got '\(squatName.label)'")
        XCTAssertTrue(benchName.label.hasPrefix("Bench Press"),
                      "step 7: Bench Press's chip name, got '\(benchName.label)'")

        // STEP 8 — both chips lie on screen. The sheet slides up as it opens, so the frames are read once they have
        // settled inside the window (polled); then each is checked exactly.
        let window = stableWindowFrame(in: app)
        _ = poll { chipTexts.allSatisfy { window.contains($0.0.frame) } }
        for (text, what) in chipTexts {
            XCTAssertTrue(window.contains(text.frame),
                          "step 8: \(what) lies on screen — its frame \(text.frame), the window \(window)")
        }

        // STEP 9 — the committed screenshot.
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = "logger-15-finish-sheet-warmup-chips-dark"
        s.lifetime = .keepAlways
        add(s)
    }

    /// P3 on screen: Squat warmed up first, then a Bench Press working set, then a Squat working set — Squat's chip
    /// stands left of Bench Press's (first logged, its warm-up counted), not in name order and not by first working
    /// set. Ends with the committed screenshot `logger-16-finish-sheet-first-logged-order-dark`.
    @MainActor
    func testChips_standInFirstLoggedOrder_warmupsCounted() throws {
        // STEP 1 — start a workout on a clean store; the logger opens on Bench Press.
        openLogger()
        XCTAssertTrue(app.buttons["Bench Press"].firstMatch.waitForExistence(timeout: UITestWait.element),
                      "step 1: the logger opens on Bench Press (the clean store's default exercise)")

        // STEP 2 — switch to Squat.
        selectExercise(to: "Squat", from: "Bench Press", step: "step 2 (switch to Squat)")

        // STEP 3 — Squat: one warm-up, the session's first set.
        selectKind("Warmup", step: "step 3 (Squat warm-up)")
        tapLogSet(step: "step 3 (Squat warm-up)")
        XCTAssertTrue(locate(app.buttons["Delete set 1"]), "step 3: Squat's warm-up is logged as row 1")
        XCTAssertFalse(app.buttons["Skip"].exists, "step 3: a warm-up starts no rest")

        // STEP 4 — switch to Bench Press.
        selectExercise(to: "Bench Press", from: "Squat", step: "step 4 (switch to Bench Press)")
        XCTAssertTrue(app.buttons["Delete set 1"].waitForNonExistence(timeout: UITestWait.element),
                      "step 4: the logger shows Bench Press's sets only — none yet")

        // STEP 5 — Bench Press: one working set, its rest skipped.
        selectKind("Working", step: "step 5 (Bench Press working set)")
        tapLogSet(step: "step 5 (Bench Press working set)")
        skipRest(step: "step 5 (Bench Press working set)")
        XCTAssertTrue(locate(app.buttons["Delete set 1"]), "step 5: Bench Press's working set is logged as row 1")

        // STEP 6 — switch back to Squat.
        selectExercise(to: "Squat", from: "Bench Press", step: "step 6 (switch back to Squat)")
        XCTAssertTrue(locate(app.buttons["Delete set 1"]), "step 6: the logger shows Squat's warm-up as row 1")

        // STEP 7 — Squat: one working set, its rest skipped.
        selectKind("Working", step: "step 7 (Squat working set)")
        tapLogSet(step: "step 7 (Squat working set)")
        skipRest(step: "step 7 (Squat working set)")
        XCTAssertTrue(locate(app.buttons["Delete set 2"]), "step 7: Squat's working set is row 2")

        // STEP 8 — open the finish sheet.
        scrollToTop()
        let finish = app.buttons["Finish"]
        XCTAssertTrue(finish.waitForExistence(timeout: UITestWait.element), "step 8: the logger's Finish")
        finish.tap()
        XCTAssertTrue(app.buttons["Save Workout"].waitForExistence(timeout: UITestWait.nav),
                      "step 8: the finish sheet opens")

        // STEP 9 — the chips' counts.
        let squatCount = app.staticTexts["finishChipCount-squat"]
        let benchCount = app.staticTexts["finishChipCount-bench_press"]
        let squatName = app.staticTexts["finishChipName-squat"]
        let benchName = app.staticTexts["finishChipName-bench_press"]
        let chipTexts = [(squatCount, "Squat's count"), (benchCount, "Bench Press's count"),
                         (squatName, "Squat's name"), (benchName, "Bench Press's name")]
        for (text, what) in chipTexts {
            XCTAssertTrue(text.waitForExistence(timeout: UITestWait.element), "step 9: the chip text — \(what)")
        }
        XCTAssertEqual(squatCount.label, "1 set \u{00B7} 1 warmup",
                       "step 9: Squat's chip counts its own working set and warm-up")
        XCTAssertEqual(benchCount.label, "1 set", "step 9: Bench Press's chip counts its one working set")
        let counts = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH %@", "finishChipCount-"))
        XCTAssertEqual(counts.count, 2, "step 9: one chip per exercise")

        // STEP 10 — the frames settle inside the window (the sheet slides up as it opens; polled), then each is
        // checked exactly, and Squat's chip stands left of Bench Press's.
        let window = stableWindowFrame(in: app)
        _ = poll { chipTexts.allSatisfy { window.contains($0.0.frame) } }
        for (text, what) in chipTexts {
            XCTAssertTrue(window.contains(text.frame),
                          "step 10: \(what) lies on screen — its frame \(text.frame), the window \(window)")
        }
        XCTAssertLessThanOrEqual(squatName.frame.maxX, benchName.frame.minX,
                                 "step 10: Squat's chip name stands left of Bench Press's (first logged) — Squat "
                                 + "\(squatName.frame), Bench Press \(benchName.frame)")
        XCTAssertLessThanOrEqual(squatCount.frame.maxX, benchCount.frame.minX,
                                 "step 10: Squat's chip count stands left of Bench Press's (first logged) — Squat "
                                 + "\(squatCount.frame), Bench Press \(benchCount.frame)")

        // STEP 11 — the committed screenshot.
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = "logger-16-finish-sheet-first-logged-order-dark"
        s.lifetime = .keepAlways
        add(s)
    }

    // MARK: - Opening

    /// Start (or, after an interrupted run, resume) a workout, the way the passing logger suites do.
    @MainActor
    private func openLogger() {
        app.launchArguments = ["-uitestClean", "-uitestDark"]
        app.launch()
        let start = app.buttons["Start Workout"]
        let resume = app.buttons["Resume Workout"]
        if start.waitForExistence(timeout: UITestWait.nav) { start.tap() }
        else if resume.waitForExistence(timeout: UITestWait.element) { resume.tap() }
        XCTAssertTrue(app.buttons["Log Set"].waitForExistence(timeout: UITestWait.nav), "step 1: the logger opens")
    }

    // MARK: - Moving on the logger

    private var weightField: XCUIElement { app.textFields["weightValue"] }

    /// Swipes the logger's scroll view (the shared `scroller(in:)`) down to its top.
    @MainActor
    private func scrollToTop() {
        for _ in 0..<3 { scroller(in: app).swipeDown() }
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
    private func showInputCard(_ step: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(weightField.waitForExistence(timeout: UITestWait.element), "\(step): the input card's weight field",
                      file: file, line: line)
        revealAtTop(weightField, "\(step): the input card", file: file, line: line)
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

    // MARK: - Acting on the input card

    /// Selects the Working / Warmup segment `name` and checks it is selected.
    @MainActor
    private func selectKind(_ name: String, step: String, file: StaticString = #filePath, line: UInt = #line) {
        showInputCard(step, file: file, line: line)
        let segment = app.buttons[name]
        XCTAssertTrue(segment.waitForExistence(timeout: UITestWait.element), "\(step): the '\(name)' choice",
                      file: file, line: line)
        tapChoice(name, among: ["Working", "Warmup"], in: app, limit: UITestWait.element,
                  message: "\(step): '\(name)' is selected after the tap", file: file, line: line)
    }

    @MainActor
    private func tapLogSet(step: String, file: StaticString = #filePath, line: UInt = #line) {
        showInputCard(step, file: file, line: line)
        let log = app.buttons["Log Set"]
        XCTAssertTrue(log.waitForExistence(timeout: UITestWait.element), "\(step): Log Set", file: file, line: line)
        revealAtTop(log, "\(step): Log Set", file: file, line: line)
        log.tap()
    }

    /// A working set starts the rest (the rest card sits above the scroll view): Skip it.
    @MainActor
    private func skipRest(step: String, file: StaticString = #filePath, line: UInt = #line) {
        let skip = app.buttons["Skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: UITestWait.element), "\(step): a working set starts the rest",
                      file: file, line: line)
        skip.tap()
        XCTAssertTrue(skip.waitForNonExistence(timeout: UITestWait.element), "\(step): the rest ended after Skip",
                      file: file, line: line)
    }

    /// Switches the logger's exercise the way `LoggerScreenshotTests.selectExercise` does: the picker row (a button
    /// labelled with the current exercise's name), then the "Select Exercise" dialog's button, scoped to `app.sheets`.
    @MainActor
    private func selectExercise(to target: String, from current: String, step: String,
                                file: StaticString = #filePath, line: UInt = #line) {
        scrollToTop()   // the picker row can be scrolled off after logging
        let row = app.buttons[current].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: UITestWait.element), "\(step): the exercise picker reads '\(current)'",
                      file: file, line: line)
        revealAtTop(row, "\(step): the exercise picker", file: file, line: line)
        row.tap()
        let btn = app.sheets.buttons[target]
        XCTAssertTrue(btn.waitForExistence(timeout: UITestWait.element), "\(step): the dialog offers '\(target)'",
                      file: file, line: line)
        btn.tap()
        XCTAssertTrue(btn.waitForNonExistence(timeout: UITestWait.element), "\(step): the dialog closed",
                      file: file, line: line)
        XCTAssertTrue(app.buttons[target].firstMatch.waitForExistence(timeout: UITestWait.element),
                      "\(step): the exercise picker reads '\(target)'", file: file, line: line)
        XCTAssertTrue(app.buttons["Log Set"].waitForExistence(timeout: UITestWait.element), "\(step): Log Set",
                      file: file, line: line)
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
