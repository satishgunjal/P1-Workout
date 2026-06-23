import XCTest

/// Temporary screenshot driver for Phase-2 logger review. Not a behavioral test.
final class LoggerScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    @MainActor
    func testCaptureStates() throws {
        app.launch()

        let start = app.buttons["Start Workout"]
        if start.waitForExistence(timeout: 5) { start.tap() }
        XCTAssertTrue(app.buttons["Log Set"].waitForExistence(timeout: 5))

        // Enter a realistic barbell weight; the keyboard toolbar "Done" commits + dismisses.
        let weight = app.textFields.element(boundBy: 0)
        weight.doubleTap()             // select existing "0"
        weight.typeText("135")         // 135 lbs
        app.buttons["Done"].tap()      // keyboard toolbar Done
        usleep(300_000)

        // 5a) Change Variation sheet for a TWO-dimension lift (bench)
        tapChip()
        shot("logger-05a-sheet-bench-2dim")
        app.buttons["Done"].tap()      // sheet Done
        usleep(300_000)

        // 1) Barbell (bench, Flat · Barbell) with plate-math hint
        shot("logger-01-barbell-platehint")

        // 2) Dumbbell — realistic 60 lb per hand × 8 reps
        tapChip()
        if app.buttons["Dumbbell"].waitForExistence(timeout: 2) { app.buttons["Dumbbell"].tap() }
        app.buttons["Done"].tap()      // sheet Done
        usleep(300_000)
        weight.doubleTap(); weight.typeText("60")
        app.buttons["Done"].tap()      // keyboard toolbar Done
        usleep(300_000)
        let repsAdd = app.buttons.matching(identifier: "plus.circle.fill").element(boundBy: 1)   // reps stepper (load is index 0)
        for _ in 0..<3 { repsAdd.tap() }                       // 5 → 8
        scrollToTop()
        shot("logger-02-dumbbell-perhand")

        // 6) Rest timer + RIR after logging the 60 × 8 dumbbell set (volume = 60×8×2 = 960 lb)
        app.buttons["Log Set"].tap()
        _ = app.staticTexts["Rest"].waitForExistence(timeout: 3)
        if app.buttons["2"].exists { app.buttons["2"].tap() }   // RIR = 2
        shot("logger-06-rest-timer-rir")
        if app.buttons["Skip"].exists { app.buttons["Skip"].tap() }

        // 3) Bodyweight (pull-up): BW → +added → −assisted
        selectExercise(to: "Pull-up", from: "Bench Press")
        shot("logger-03a-bodyweight-BW")
        let add = app.buttons["Add"].firstMatch        // load stepper (first Add)
        for _ in 0..<6 { add.tap() }
        shot("logger-03b-bodyweight-added")
        let remove = app.buttons["Remove"].firstMatch  // load stepper (first Remove)
        for _ in 0..<12 { remove.tap() }
        shot("logger-03c-bodyweight-assisted")

        // 4) Dip — no variation chip, recap inline
        selectExercise(to: "Dip", from: "Pull-up")
        shot("logger-04-dip-no-chip")

        // 5b) Change Variation sheet for a ONE-dimension lift (deadlift)
        selectExercise(to: "Deadlift", from: "Dip")
        tapChip()
        shot("logger-05b-sheet-deadlift-1dim")
        if app.buttons["Done"].exists { app.buttons["Done"].tap() }
    }

    /// Bench-only states with real prior history (so the target line and the variation
    /// recap render with data, not empty placeholders). Seeds a finished bench session
    /// via the real UI, then captures default / variation sheet / rest+RIR.
    @MainActor
    func testBenchStates() throws {
        app.launch()

        // --- Session 1: seed bench history (135 × 8, 135 × 7) + a note, then Save ---
        startOrResume()
        XCTAssertTrue(app.buttons["Log Set"].waitForExistence(timeout: 5))

        setWeight("135")
        bumpReps(by: 3)            // 5 → 8
        app.buttons["Log Set"].tap()
        if app.buttons["Skip"].waitForExistence(timeout: 3) { app.buttons["Skip"].tap() }

        bumpReps(by: -1)           // 8 → 7
        app.buttons["Log Set"].tap()
        if app.buttons["Skip"].waitForExistence(timeout: 3) { app.buttons["Skip"].tap() }

        // Note (now at the bottom) — scroll to reveal, type, dismiss keyboard.
        scrollDown()
        let note = app.textFields.element(boundBy: 1)
        if note.waitForExistence(timeout: 3) {
            note.tap()
            note.typeText("Felt strong — paused reps")
            if app.buttons["Done"].exists { app.buttons["Done"].tap() }
        }

        app.buttons["Finish"].tap()
        if app.buttons["Save Workout"].waitForExistence(timeout: 3) { app.buttons["Save Workout"].tap() }

        // --- Session 2: bench now has history ---
        startOrResume()
        XCTAssertTrue(app.buttons["Log Set"].waitForExistence(timeout: 5))
        scrollToTop()
        shot("logger-bench-default")

        tapChip()
        shot("logger-bench-variation-sheet")
        if app.buttons["Done"].exists { app.buttons["Done"].tap() }

        app.buttons["Log Set"].tap()
        _ = app.staticTexts["Rest"].waitForExistence(timeout: 3)
        if app.buttons["2"].exists { app.buttons["2"].tap() }   // RIR = 2
        shot("logger-bench-rest-rir")
    }

    /// Verification capture across all six exercises with seeded bench history.
    @MainActor
    func testAllExerciseStates() throws {
        app.launchArguments = ["-uitestSeedBench"]
        app.launch()

        startOrResume()
        XCTAssertTrue(app.buttons["Log Set"].waitForExistence(timeout: 5))

        // --- Bench (seeded history) ---
        scrollToTop()
        shot("logger-bench-default")
        openSheet(); shot("logger-bench-variation-sheet"); closeSheet()

        // Bench dumbbell (per-hand)
        openSheet()
        if app.buttons["Dumbbell"].waitForExistence(timeout: 2) { app.buttons["Dumbbell"].tap() }
        closeSheet()
        shot("logger-bench-dumbbell")
        openSheet()
        if app.buttons["Barbell"].waitForExistence(timeout: 2) { app.buttons["Barbell"].tap() }
        closeSheet()

        // Bench rest + RIR
        app.buttons["Log Set"].tap()
        _ = app.staticTexts["Rest"].waitForExistence(timeout: 3)
        if app.buttons["2"].exists { app.buttons["2"].tap() }
        shot("logger-bench-rest-rir")
        if app.buttons["Skip"].exists { app.buttons["Skip"].tap() }

        // --- Squat ---
        selectExercise(to: "Squat", from: "Bench Press")
        scrollToTop(); shot("logger-squat-default")
        openSheet(); shot("logger-squat-variation-sheet"); closeSheet()

        // --- Deadlift ---
        selectExercise(to: "Deadlift", from: "Squat")
        scrollToTop(); shot("logger-deadlift-default")
        openSheet(); shot("logger-deadlift-variation-sheet"); closeSheet()

        // --- Overhead Press ---
        selectExercise(to: "Overhead Press", from: "Deadlift")
        scrollToTop(); shot("logger-ohp-default")
        openSheet(); shot("logger-ohp-variation-sheet"); closeSheet()

        // --- Pull-up (bodyweight: BW / +added / −assisted) ---
        selectExercise(to: "Pull-up", from: "Overhead Press")
        scrollToTop(); shot("logger-pullup-default")
        openSheet(); shot("logger-pullup-variation-sheet"); closeSheet()
        bumpLoad(by: 10)   // +5 lbs (0.5 step)
        shot("logger-pullup-added")
        bumpLoad(by: -20)  // → −5 lbs
        shot("logger-pullup-assisted")

        // --- Dip (no variation chip) ---
        selectExercise(to: "Dip", from: "Pull-up")
        scrollToTop(); shot("logger-dip-default")
    }

    /// Task A: recapture on current HEAD — one clean session, per-exercise volume.
    @MainActor
    func testRecaptureLogger() throws {
        app.launch()   // no -uitestSeedBench
        startOrResume()
        XCTAssertTrue(app.buttons["Log Set"].waitForExistence(timeout: 5))

        // Bench: one working set 145 × 5 with RIR 2 → its own volume (725)
        setWeight("145")
        app.buttons["Log Set"].tap()
        _ = app.staticTexts["Rest"].waitForExistence(timeout: 3)
        app.buttons["2"].tap()
        app.buttons["Skip"].tap()
        scrollToTop(); shot("logger-bench-1set")

        // Switch through the others WITHOUT logging → each must read 0 lbs vol
        selectExercise(to: "Squat", from: "Bench Press"); scrollToTop(); shot("logger-squat-empty")
        selectExercise(to: "Deadlift", from: "Squat"); scrollToTop(); shot("logger-deadlift-empty")
        selectExercise(to: "Overhead Press", from: "Deadlift"); scrollToTop(); shot("logger-ohp-empty")
        selectExercise(to: "Pull-up", from: "Overhead Press"); scrollToTop(); shot("logger-pullup-empty")
        selectExercise(to: "Dip", from: "Pull-up"); scrollToTop(); shot("logger-dip-empty")

        // Edit sheet with RIR visible (set has RIR 2)
        selectExercise(to: "Bench Press", from: "Dip")
        scrollDown(); app.staticTexts["145 × 5"].tap()
        XCTAssertTrue(app.buttons["Update Set #1"].waitForExistence(timeout: 3))
        scrollToTop(); shot("logger-edit-sheet-rir")
        app.buttons["Cancel"].tap()

        // Edit sheet nil state (a set that never got an RIR)
        scrollToTop()
        setWeight("135")
        app.buttons["Log Set"].tap()
        _ = app.staticTexts["Rest"].waitForExistence(timeout: 3)
        app.buttons["Skip"].tap()
        scrollDown(); app.staticTexts["135 × 5"].tap()
        XCTAssertTrue(app.buttons["Update Set #2"].waitForExistence(timeout: 3))
        scrollToTop(); shot("logger-edit-sheet-rir-nil")
    }

    // MARK: - Helpers

    @MainActor private func openSheet() {
        tapChip()
        usleep(600_000)   // let the fitted-height detent settle before capture
    }

    @MainActor private func closeSheet() {
        if app.buttons["Done"].waitForExistence(timeout: 2) { app.buttons["Done"].tap() }
        usleep(300_000)
    }

    @MainActor private func bumpLoad(by delta: Int) {
        let id = delta >= 0 ? "plus.circle.fill" : "minus.circle.fill"
        let stepper = app.buttons.matching(identifier: id).element(boundBy: 0)  // load is the 1st stepper
        for _ in 0..<abs(delta) { stepper.tap() }
    }

    @MainActor private func startOrResume() {
        let start = app.buttons["Start Workout"]
        let resume = app.buttons["Resume Workout"]
        if start.waitForExistence(timeout: 5) { start.tap() }
        else if resume.exists { resume.tap() }
    }

    @MainActor private func setWeight(_ value: String) {
        let weight = app.textFields.element(boundBy: 0)
        weight.doubleTap()
        weight.typeText(value)
        if app.buttons["Done"].exists { app.buttons["Done"].tap() }
        usleep(200_000)
    }

    @MainActor private func bumpReps(by delta: Int) {
        let id = delta >= 0 ? "plus.circle.fill" : "minus.circle.fill"
        let stepper = app.buttons.matching(identifier: id).element(boundBy: 1)  // reps is the 2nd stepper
        for _ in 0..<abs(delta) { stepper.tap() }
    }

    @MainActor private func scrollDown() {
        let sv = app.scrollViews.firstMatch
        for _ in 0..<3 { sv.swipeUp() }
    }

    @MainActor private func tapChip() {
        let chip = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Change'")).firstMatch
        if chip.waitForExistence(timeout: 3) { chip.tap() }
    }

    @MainActor private func selectExercise(to target: String, from current: String) {
        scrollToTop()   // the picker row can be scrolled off after keyboard/log interactions
        let row = app.buttons[current].firstMatch
        if row.waitForExistence(timeout: 3) { row.tap() }
        if app.buttons[target].waitForExistence(timeout: 3) { app.buttons[target].tap() }
        _ = app.buttons["Log Set"].waitForExistence(timeout: 3)
    }

    @MainActor private func scrollToTop() {
        let sv = app.scrollViews.firstMatch
        for _ in 0..<3 { sv.swipeDown() }
    }

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
