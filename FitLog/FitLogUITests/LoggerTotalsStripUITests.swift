import XCTest

/// The logger's totals strip line (docs/features/logger.md LG10, amended 2026-11-26; `ActiveWorkoutTotalsLine`): the set
/// count names the warm-ups as the shared count words do, and the line ends after the count when there is no volume
/// to show. On the `-uitestSeedLastTime` history (Flat · Barbell bench, last time 175 × 7 first, in pounds; the custom
/// stack exercise Lat Pulldown, last time Stack 7 × 10 first) a workout is logged through the logger and the strip's
/// line is read by its identifier, `loggerTotalsStripLine`; the excluded-volume note by `loggerTotalsStripNote`. Each
/// test ends with a committed screenshot: `logger-17-strip-warmup-only-dark`, `logger-18-strip-working-and-warmup-dark`,
/// `logger-19-strip-stack-no-volume-dark`. The fourth test runs on an empty store (`-uitestClean`) and takes no
/// picture: `testStrip_warmupOnly_homesEmptyWeekLineUnderTheLogger_isNotCounted` proves the count leaves Home out.
///
/// The moves are the ones the passing logger suites make (`FinishWorkoutChipsUITests`, `LoggerDeleteRefillUITests`,
/// `LoggerScreenshotTests`). The logger is anchored on Log Set, never on the weight field: the stack card has none.
/// No test asserts that "—" is absent from the whole screen — the variation cards still show their own "—".
final class LoggerTotalsStripUITests: XCTestCase {

    private let app = XCUIApplication()
    private let benchKey = "bench_press|angle=flat|equipment=barbell"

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

    /// P5: one Bench Press warm-up → the line reads exactly "Bench Press · 1 warmup set", and nothing in the logger
    /// reads "0 working sets". Goes RED on the old line ("Bench Press · 0 working sets · —"). The count reads only the
    /// logger's main scroll view (`loggerTexts`), never Home's week line under the logger, so it holds on every day.
    @MainActor
    func testStrip_warmupOnly_namesTheWarmup_andEndsAfterTheCount() throws {
        openLogger()
        logWarmup()

        assertLine("Bench Press \u{00B7} 1 warmup set", "step 2: the strip after one warm-up")
        let zeroWorking = loggerTexts(containing: "0 working sets", "step 2")
        XCTAssertEqual(zeroWorking.count, 0, "step 2: no text in the logger reads \"0 working sets\"")

        picture("logger-17-strip-warmup-only-dark")
    }

    /// P2/P3 of the count's scope: on an empty store, with a workout started and one Bench Press warm-up logged, Home's
    /// week line under the logger ("0 working sets · 0 workouts this week" today) is left out of the logger's count,
    /// while a logger reading "0 working sets" is still caught. Step 3 holds that a text containing "0 working sets"
    /// exists in the whole app; step 4 that none is inside the logger's main scroll view — the two can only hold
    /// together when the search leaves Home out. Step 4 stands before the strip's exact line (step 5), so a strip
    /// reading "0 working sets" turns this test RED at the logger's count itself, with Home's line present. A Home that
    /// shows no such text in this state turns it RED at step 3. No picture.
    @MainActor
    func testStrip_warmupOnly_homesEmptyWeekLineUnderTheLogger_isNotCounted() throws {
        // STEP 1 — an empty store; start a workout; the logger opens on Bench Press.
        openLoggerOnEmptyStore()

        // STEP 2 — one warm-up at the load and reps the logger shows.
        let step = "step 2 (Bench Press warm-up)"
        selectKind("Warmup", step: step)
        tapLogSet(step: step)
        XCTAssertTrue(locate(app.buttons["Delete set 1"]), "step 2: Bench Press's warm-up is logged as row 1")
        XCTAssertFalse(app.buttons["Skip"].exists, "step 2: a warm-up starts no rest")

        // STEP 3 — the decoy is there: somewhere in the whole app a text contains "0 working sets".
        let anywhere = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "0 working sets"))
        _ = poll { anywhere.count >= 1 }
        XCTAssertGreaterThanOrEqual(
            anywhere.count, 1,
            "step 3: a text in the whole app contains \"0 working sets\" (today Home's week line under the logger) — "
                + "without it this test proves nothing about Home. The app's texts read: "
                + app.staticTexts.allElementsBoundByIndex.map { "'\($0.label)'" }.joined(separator: ", "))

        // STEP 4 — the logger is clean: no text in its main scroll view contains "0 working sets".
        let zeroWorking = loggerTexts(containing: "0 working sets", "step 4")
        XCTAssertEqual(zeroWorking.count, 0, "step 4: no text in the logger reads \"0 working sets\"")

        // STEP 5 — the strip's line.
        assertLine("Bench Press \u{00B7} 1 warmup set", "step 5: the strip after one warm-up")
    }

    /// P6: the warm-up, then one working set 175 × 7 (rest skipped) → "Bench Press · 1 set · 1 warmup · 1225 lbs".
    /// Goes RED on a line that reads "1 working set" or leaves the warm-up out.
    @MainActor
    func testStrip_workingAndWarmup_countsBoth_thenVolume() throws {
        openLogger()
        logWarmup()
        logWorkingSet()

        let expected = "Bench Press \u{00B7} 1 set \u{00B7} 1 warmup \u{00B7} 1225 lbs"
        assertLine(expected, "step 3: the strip after a warm-up and a working set")
        let line = stripLine.label
        XCTAssertTrue(line.hasPrefix("Bench Press \u{00B7} 1 set \u{00B7} 1 warmup \u{00B7} "),
                      "step 3: the count names the warm-up, then the volume follows — it reads '\(line)'")
        XCTAssertTrue(line.hasSuffix("1225 lbs"), "step 3: the volume of 175 × 7 — it reads '\(line)'")
        XCTAssertFalse(line.contains("1 working set"), "step 3: the mixed count drops \"working\" — it reads '\(line)'")

        picture("logger-18-strip-working-and-warmup-dark")
    }

    /// P7: continuing P6, Lat Pulldown selected and one working stack set logged (rest skipped) → the line reads
    /// exactly "Lat Pulldown · 1 working set" and the note "1 set not counted (stack/band)" is shown. Goes RED on a
    /// line that ends in " · —", or a missing note.
    @MainActor
    func testStrip_stackWorkingSet_endsAfterTheCount_noteShown() throws {
        openLogger()
        logWarmup()
        logWorkingSet()

        // STEP 4 — switch to Lat Pulldown (the seed's custom stack exercise).
        scrollToTop()
        let picker = app.buttons["Bench Press"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: UITestWait.element), "step 4: the exercise picker reads 'Bench Press'")
        revealAtTop(picker, "step 4: the exercise picker")
        picker.tap()
        let latPulldown = app.sheets.buttons["Lat Pulldown"]
        XCTAssertTrue(latPulldown.waitForExistence(timeout: UITestWait.element), "step 4: the dialog offers 'Lat Pulldown'")
        latPulldown.tap()
        XCTAssertTrue(latPulldown.waitForNonExistence(timeout: UITestWait.element), "step 4: the dialog closed")
        XCTAssertTrue(app.buttons["Lat Pulldown"].firstMatch.waitForExistence(timeout: UITestWait.element),
                      "step 4: the exercise picker reads 'Lat Pulldown'")
        XCTAssertTrue(app.buttons["Log Set"].waitForExistence(timeout: UITestWait.element), "step 4: Log Set")

        // STEP 5 — one working stack set, its rest skipped.
        selectKind("Working", step: "step 5 (Lat Pulldown working set)")
        let stack = app.descendants(matching: .any)["Stack position 7"]
        XCTAssertTrue(stack.waitForExistence(timeout: UITestWait.element),
                      "step 5: the stack card opens on last time's position 7")
        tapLogSet(step: "step 5 (Lat Pulldown working set)")
        skipRest(step: "step 5 (Lat Pulldown working set)")

        // STEP 6 — the strip ends after its count; the note names the uncounted set.
        assertLine("Lat Pulldown \u{00B7} 1 working set", "step 6: the strip after one stack working set")
        XCTAssertFalse(stripLine.label.contains("—"), "step 6: the strip shows no \"—\" — it reads '\(stripLine.label)'")
        let note = app.staticTexts["loggerTotalsStripNote"]
        XCTAssertTrue(note.waitForExistence(timeout: UITestWait.element), "step 6: the excluded-volume note is shown")
        XCTAssertEqual(note.label, "1 set not counted (stack/band)", "step 6: the note's words")

        picture("logger-19-strip-stack-no-volume-dark", alsoShowing: note)
    }

    // MARK: - The steps the tests share

    /// STEP 1 — launch on the last-time seed and open the logger (Start, or Resume after an interrupted run).
    @MainActor
    private func openLogger() {
        app.launchArguments = ["-uitestSeedLastTime", "-uitestDark"]
        app.launch()
        let start = app.buttons["Start Workout"]
        let resume = app.buttons["Resume Workout"]
        if start.waitForExistence(timeout: UITestWait.nav) { start.tap() }
        else if resume.waitForExistence(timeout: UITestWait.element) { resume.tap() }
        XCTAssertTrue(app.buttons["Log Set"].waitForExistence(timeout: UITestWait.nav), "step 1: the logger opens")
    }

    /// STEP 1 on an empty store — launch with `-uitestClean` and open the logger (Start, or Resume after an
    /// interrupted run), as `FinishWorkoutChipsUITests` does; the logger opens on Bench Press, the default exercise.
    @MainActor
    private func openLoggerOnEmptyStore() {
        app.launchArguments = ["-uitestClean", "-uitestDark"]
        app.launch()
        let start = app.buttons["Start Workout"]
        let resume = app.buttons["Resume Workout"]
        if start.waitForExistence(timeout: UITestWait.nav) { start.tap() }
        else if resume.waitForExistence(timeout: UITestWait.element) { resume.tap() }
        XCTAssertTrue(app.buttons["Log Set"].waitForExistence(timeout: UITestWait.nav), "step 1: the logger opens")
        XCTAssertTrue(app.buttons["Bench Press"].firstMatch.waitForExistence(timeout: UITestWait.element),
                      "step 1: the logger opens on Bench Press (the empty store's default exercise)")
    }

    /// STEP A — Bench Press: one warm-up at last time's set 1, 175 × 7. A warm-up starts no rest.
    @MainActor
    private func logWarmup() {
        let step = "step A (warm-up)"
        assertInputs(weight: "175", reps: "7", step)
        XCTAssertFalse(stripLine.exists, "\(step): no strip before any set is logged")
        selectKind("Warmup", step: step)
        tapLogSet(step: step)
        let row1 = app.staticTexts["loggedSetRow-\(benchKey)-1"]
        XCTAssertTrue(locate(row1), "\(step): the warm-up's row")
        _ = poll { row1.exists && row1.label == "175 × 7" }
        XCTAssertEqual(row1.label, "175 × 7", "\(step): the row is the warm-up just logged")
        XCTAssertFalse(app.buttons["Skip"].exists, "\(step): a warm-up starts no rest")
    }

    /// STEP B — Bench Press: one working set, still 175 × 7, its rest skipped.
    @MainActor
    private func logWorkingSet() {
        let step = "step B (working set)"
        selectKind("Working", step: step)
        assertInputs(weight: "175", reps: "7", step)
        tapLogSet(step: step)
        skipRest(step: step)
    }

    // MARK: - Reading the screen

    private var stripLine: XCUIElement { app.staticTexts["loggerTotalsStripLine"] }

    /// The strip's line reads exactly `expected` — polled up to `UITestWait.element`, then checked exactly.
    @MainActor
    private func assertLine(_ expected: String, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(stripLine.waitForExistence(timeout: UITestWait.element), "\(what): the strip's line exists",
                      file: file, line: line)
        _ = poll { stripLine.exists && stripLine.label == expected }
        XCTAssertEqual(stripLine.label, expected, what, file: file, line: line)
    }

    /// THE LOGGER'S AREA — the static texts of the logger's main scroll view whose label contains `words`. That scroll
    /// view is the one containing the strip's line (`loggerTotalsStripLine`), so texts outside the logger — Home's week
    /// line under the full-screen logger — are never searched. First waits for the strip's line, then asserts that
    /// exactly one scroll view contains it (the failure names the count found). There is no fallback: the search is
    /// bound to that single scroll view through `.element`, which itself fails on none or several, so it can never
    /// widen to the whole app nor be an empty search that lets a count of 0 pass by accident.
    @MainActor
    private func loggerTexts(containing words: String, _ what: String,
                             file: StaticString = #filePath, line: UInt = #line) -> XCUIElementQuery {
        XCTAssertTrue(stripLine.waitForExistence(timeout: UITestWait.element), "\(what): the strip's line exists",
                      file: file, line: line)
        let loggerScrollViews = app.scrollViews.containing(.staticText, identifier: "loggerTotalsStripLine")
        let found = loggerScrollViews.count
        XCTAssertEqual(found, 1, "\(what): exactly one scroll view contains the strip's line — found \(found)",
                       file: file, line: line)
        return loggerScrollViews.element.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words))
    }

    /// The weight field and the reps read `weight` and `reps` — polled, then checked exactly. Only on the bench card
    /// (the stack card has no weight field).
    @MainActor
    private func assertInputs(weight: String, reps: String, _ step: String,
                              file: StaticString = #filePath, line: UInt = #line) {
        let weightField = app.textFields["weightValue"]
        let repsText = app.staticTexts["repsValue"]
        XCTAssertTrue(weightField.waitForExistence(timeout: UITestWait.element), "\(step): the weight field",
                      file: file, line: line)
        revealAtTop(weightField, "\(step): the weight field", file: file, line: line)
        _ = poll { (weightField.value as? String) == weight && repsText.label == reps }
        XCTAssertEqual(weightField.value as? String, weight, "\(step): the weight", file: file, line: line)
        XCTAssertEqual(repsText.label, reps, "\(step): the reps", file: file, line: line)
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

    // MARK: - Moving on the logger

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
        let segment = app.buttons[name]
        XCTAssertTrue(segment.waitForExistence(timeout: UITestWait.element), "\(step): the '\(name)' choice",
                      file: file, line: line)
        revealAtTop(segment, "\(step): the '\(name)' choice", file: file, line: line)
        tapChoice(name, among: ["Working", "Warmup"], in: app, limit: UITestWait.element,
                  message: "\(step): '\(name)' is selected after the tap", file: file, line: line)
    }

    @MainActor
    private func tapLogSet(step: String, file: StaticString = #filePath, line: UInt = #line) {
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

    // MARK: - The pictures

    /// Scrolls to the top, then makes the strip's line — and `alsoShowing`, when given — fully visible (the shared
    /// helper fails the test when it cannot), then saves the screenshot as an attachment named `name`.
    @MainActor
    private func picture(_ name: String, alsoShowing extra: XCUIElement? = nil) {
        scrollToTop()
        scrollUntilFullyVisible(stripLine, in: app)
        if let extra {
            scrollUntilFullyVisible(extra, in: app)
            XCTAssertTrue(isFullyVisible(stripLine, in: app), "\(name): the strip's line is still fully visible")
        }
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
