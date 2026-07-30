import XCTest

/// Screenshot suite for the logger — all six exercises, variation sheets, bodyweight load,
/// rest timer, and edit-set-with-RIR. Each test is order-independent: the tearDown
/// launches with -uitestClean to discard any orphaned active session after every run.
final class LoggerScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    override func tearDownWithError() throws {
        // Discard any active session left by the test so subsequent tests start clean.
        let clean = XCUIApplication()
        clean.launchArguments = ["-uitestClean"]
        clean.launch()
        clean.terminate()
    }

    /// All six exercises with seeded bench history: default state, variation sheet,
    /// bodyweight load range (BW / +added / −assisted), rest timer + RIR, dumbbell per-hand.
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

    /// Edit-sheet-with-RIR states not covered by testAllExerciseStates:
    /// the edit sheet showing a set that has RIR logged, and one where RIR is nil.
    /// Also captures per-exercise empty state (0 lbs vol) across all six exercises.
    @MainActor
    func testRecaptureLogger() throws {
        app.launchArguments = ["-uitestClean", "-uitestDark"]   // no orphaned session; dark for committed shots
        app.launch()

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
        XCTAssertTrue(app.buttons["Update"].waitForExistence(timeout: 3))
        scrollToTop(); shot("logger-edit-sheet-rir")
        app.buttons["Cancel"].tap()

        // Edit sheet nil state (a set that never got an RIR)
        scrollToTop()
        setWeight("135")
        app.buttons["Log Set"].tap()
        _ = app.staticTexts["Rest"].waitForExistence(timeout: 3)
        app.buttons["Skip"].tap()
        scrollDown(); app.staticTexts["135 × 5"].tap()
        XCTAssertTrue(app.buttons["Update"].waitForExistence(timeout: 3))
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
        else if resume.waitForExistence(timeout: 3) { resume.tap() }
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
        // Scope to app.sheets so we hit the action-sheet button, not any same-named
        // exercise chip in the background (which is non-hittable behind the dim overlay).
        let btn = app.sheets.buttons[target]
        if btn.waitForExistence(timeout: 5) { btn.tap() }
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
