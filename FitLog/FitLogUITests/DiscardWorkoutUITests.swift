import XCTest

/// Regression coverage for the "black screen after discard" bug: discarding a workout
/// (empty OR with a logged set) must return cleanly to Today with NO stranded fullScreenCover.
/// Also re-confirms the finish path still returns to Today.
final class DiscardWorkoutUITests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    override func tearDownWithError() throws {
        // Clear any active session left by a mid-test failure so later tests start clean.
        let clean = XCUIApplication()
        clean.launchArguments = ["-uitestClean"]
        clean.launch()
        clean.terminate()
    }

    /// Discard an EMPTY just-started workout → back on Today, no black screen.
    @MainActor
    func testDiscardEmptyWorkout_returnsToToday() throws {
        launchClean()
        startWorkout()
        discardCurrentWorkout()
        assertBackOnToday()
    }

    /// Discard a workout WITH a logged set → back on Today, no black screen.
    @MainActor
    func testDiscardWorkoutWithSet_returnsToToday() throws {
        launchClean()
        startWorkout()
        XCTAssertTrue(app.buttons["Log Set"].waitForExistence(timeout: 5))
        app.buttons["Log Set"].tap()          // log one set so discard has data to clean
        discardCurrentWorkout()
        assertBackOnToday()
    }

    /// Finish (save) still returns to Today — guards against a regression from the fix.
    @MainActor
    func testFinishWorkout_returnsToToday() throws {
        launchClean()
        startWorkout()
        XCTAssertTrue(app.buttons["Log Set"].waitForExistence(timeout: 5))
        app.buttons["Log Set"].tap()
        app.buttons["Finish"].tap()
        let save = app.buttons["Save Workout"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        assertBackOnToday()
    }

    /// Regression: `-uitestClean` must purge Routine/RoutineExercise so a routines-polluted store does NOT
    /// turn "Start Workout" into the routine MENU (which broke this suite on a second back-to-back gate run,
    /// 2026-09-18). Plants the pollution itself — seed routines in one launch, then `-uitestClean` in the next —
    /// and asserts a DIRECT start (the logger's Finish) with NO routine menu. This is the exact scenario that
    /// failed before the purge; with the purge it must be green even without a sim erase.
    @MainActor
    func testCleanPurgesRoutines_startIsDirectNotMenu() throws {
        // 1. Pollute the store with routines (separate launch → persists on-disk, the bleed mechanism).
        let seed = XCUIApplication()
        seed.launchArguments = ["-uitestSeedRoutines"]
        seed.launch()
        seed.terminate()
        // 2. Clean — must now purge the routines too.
        launchClean()
        // 3. Start Workout goes straight to the logger, not the routine menu.
        let start = app.buttons["Start Workout"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        XCTAssertTrue(app.buttons["Finish"].waitForExistence(timeout: 10),
                      "Start Workout must start directly into the logger — a routine menu here means -uitestClean left routines behind.")
        XCTAssertFalse(app.buttons["Empty Workout"].exists,
                       "No routine menu should appear — routines must have been purged by -uitestClean.")
    }

    /// Regression (gate hygiene, 2026-09-18): `-uitestClean` must ALSO purge AgentTurn + AgentMemory so agent
    /// data does not bleed between back-to-back runs (same class as the routines bleed). Plants both — a seeded
    /// Coach thread + a stored memory in one launch — then cleans, and asserts the Coach thread has NO seeded
    /// turn AND the Coach Memory list shows its empty state. `-uitestCoachEmpty` grants + renders the thread from
    /// whatever AgentTurn rows exist (no synthetic exchange of its own), so a bled turn WOULD show.
    @MainActor
    func testCleanPurgesAgentData_threadAndMemoryEmpty() throws {
        // 1. Pollute the store with AgentTurn rows + an AgentMemory row (separate launch persists on-disk).
        let seed = XCUIApplication()
        seed.launchArguments = ["-uitestSeedCoachThread", "-uitestSeedAgentMemory"]
        seed.launch()
        seed.terminate()
        // 2. Clean — must now purge AgentTurn + AgentMemory too.
        app.launchArguments = ["-uitestClean", "-uitestCoachEmpty", "-uitestDark"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav))
        // 3. The Coach thread has NO seeded turn (AgentTurn purged) — "flat for five weeks" is seeded-answer text.
        app.tabBars.buttons["Coach"].tap()
        XCTAssertTrue(app.buttons["coachCloseButton"].waitForExistence(timeout: UITestWait.nav), "the Coach cover is presented")
        XCTAssertFalse(staticText(containing: "flat for five weeks", in: app).exists,
                       "a seeded AgentTurn survived -uitestClean — the thread must be empty after a full clean.")
        app.buttons["coachCloseButton"].tap()
        // 4. Coach Memory shows its empty state (AgentMemory purged).
        let gear = app.buttons["Settings"]
        if gear.waitForExistence(timeout: UITestWait.element) { gear.tap() }
        _ = app.staticTexts["Settings"].waitForExistence(timeout: UITestWait.nav)
        let memory = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", "What Coach Remembers")).firstMatch
        scrollUntilFullyVisible(memory, in: app)
        memory.tap()
        XCTAssertTrue(staticText(containing: "No Memory Yet", in: app).waitForExistence(timeout: UITestWait.element),
                      "a seeded AgentMemory survived -uitestClean — the memory list must be empty after a full clean.")
    }

    // MARK: - Helpers

    @MainActor private func launchClean() {
        app.launchArguments = ["-uitestClean"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))
    }

    @MainActor private func startWorkout() {
        let start = app.buttons["Start Workout"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        XCTAssertTrue(app.buttons["Finish"].waitForExistence(timeout: 5))
    }

    @MainActor private func discardCurrentWorkout() {
        app.buttons["Finish"].tap()
        let sheetDiscard = app.buttons["Discard Workout"]
        XCTAssertTrue(sheetDiscard.waitForExistence(timeout: 5))
        sheetDiscard.tap()
        // The confirmation dialog carries its own destructive "Discard Workout".
        let confirm = app.sheets.buttons["Discard Workout"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
    }

    /// Assert we are back on Today with an interactive, non-black screen: the "FitLog"
    /// title AND the Start Workout FAB are present (the FAB only exists on Today when no
    /// session is active), and the logger's Log Set is gone.
    @MainActor private func assertBackOnToday() {
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5),
                      "Expected Today (FitLog) after ending the workout — a stranded cover would fail here.")
        XCTAssertTrue(app.buttons["Start Workout"].waitForExistence(timeout: 5),
                      "Expected the Start Workout FAB on Today (no active session, no stranded cover).")
        XCTAssertFalse(app.buttons["Log Set"].exists,
                       "The active-workout cover should be gone (no Log Set button).")
    }
}
