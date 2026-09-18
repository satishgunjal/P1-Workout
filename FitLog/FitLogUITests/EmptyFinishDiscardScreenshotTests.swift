import XCTest

/// Tier-1 screenshot driver for the discard + empty-workout-finish surfaces (2026-09-16). Dark-mode.
///
/// The three Coach cards are INJECTED settled states via `-uitestCoach…` launch args (scripted provider,
/// no live API, LOCKED #5) — the same seam pattern the other write-proposal captures use. The two UI
/// dialogs are reached LIVE: a clean launch, Start a workout (empty), then drive to the finish surface and
/// tap Finish/Save on the zero-set session so the "This workout is empty" confirmationDialog appears.
final class EmptyFinishDiscardScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
        XCUIDevice.shared.appearance = .dark
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.appearance = .light
    }

    // MARK: - Coach cards (injected settled states)

    @MainActor private func openCoach(_ stateArg: String) {
        app.launchArguments = ["-uitestDark", "-uitestClearAgentTurns", stateArg]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Coach"].tap()
        XCTAssertTrue(app.buttons["coachCloseButton"].waitForExistence(timeout: 5), "the Coach cover is presented")
    }

    /// The DESTRUCTIVE discard confirm card: title "Discard this workout?" + set count + "cannot be undone".
    @MainActor func testDiscardCard() throws {
        openCoach("-uitestCoachDiscardProposal")
        let confirm = app.buttons["coachWriteConfirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "the discard confirm card renders")
        XCTAssertTrue(staticText(containing: "cannot be undone", in: app).exists, "the card states irreversibility")
        XCTAssertTrue(staticText(containing: "Discard this workout?", in: app).exists, "destructive title present")
        scrollUntilFullyVisible(confirm, in: app)
        shot("coach-proposal-02-discard-card-dark")
    }

    /// The resolved no-write "no longer available" discard card (rejected, no buttons).
    @MainActor func testDiscardUnavailable() throws {
        openCoach("-uitestCoachDiscardGone")
        XCTAssertTrue(app.staticTexts["coachWriteRejected"].waitForExistence(timeout: 5)
                      || staticText(containing: "no longer available", in: app).waitForExistence(timeout: 5),
                      "the rejected discard card renders")
        shot("coach-proposal-03-discard-unavailable-dark")
    }

    /// The empty-finish TWO-card offer: a finish-anyway card + a discard card under the "empty" message.
    @MainActor func testEmptyFinishOffer() throws {
        openCoach("-uitestCoachEmptyFinishOffer")
        XCTAssertTrue(staticText(containing: "This workout is empty", in: app).waitForExistence(timeout: 5),
                      "the empty-finish message is shown")
        XCTAssertEqual(app.buttons.matching(identifier: "coachWriteConfirm").count, 2,
                       "both offer cards render (finish-anyway + discard)")
        XCTAssertTrue(staticText(containing: "0 sets logged", in: app).exists, "the finish card names 0 sets")
        XCTAssertTrue(staticText(containing: "cannot be undone", in: app).exists, "the discard card states irreversibility")
        shot("coach-proposal-04-empty-finish-offer-dark")
    }

    /// The finish-WITH-NOTE confirm card: title/finish line + app-formatted date + set count + the VERBATIM
    /// note text (Phase 5.3 Slice 3, finish-note Tier-1 capture). Non-empty set count → the NORMAL finish
    /// form, NOT the empty-offer.
    @MainActor func testFinishWithNoteCard() throws {
        openCoach("-uitestCoachFinishNoteProposal")
        let confirm = app.buttons["coachWriteConfirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "the finish-with-note confirm card renders")
        XCTAssertTrue(staticText(containing: "Finish workout for", in: app).exists, "the finish line is present")
        XCTAssertTrue(staticText(containing: "Fri · Sep 4", in: app).exists, "the app-formatted date is shown (not raw ISO)")
        XCTAssertTrue(staticText(containing: "6 sets logged", in: app).exists, "the set count is shown")
        XCTAssertTrue(staticText(containing: "Felt strong, good session", in: app).exists, "the verbatim note text is shown")
        scrollUntilFullyVisible(confirm, in: app)
        shot("coach-proposal-05-finish-with-note-dark")
    }

    // MARK: - UI dialogs (live: clean launch → empty session → Finish/Save)

    @MainActor private func launchCleanDark() {
        app.launchArguments = ["-uitestDark", "-uitestClean"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))
    }

    @MainActor private func startEmptyWorkout() {
        let start = app.buttons["Start Workout"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        XCTAssertTrue(app.buttons["Finish"].waitForExistence(timeout: 5), "the logger presents")
    }

    /// TodayView one-tap "Finish" on a zero-set session → the "This workout is empty" dialog. The one-tap
    /// Finish button lives on the STALE session card, so this seeds a stale + EMPTY active session.
    @MainActor func testTodayEmptyFinishDialog() throws {
        app.launchArguments = ["-uitestDark", "-uitestSeedStaleEmptyHome"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: 5))
        let cardFinish = app.buttons["Finish Workout"]   // the stale card's Finish (accessibilityLabel)
        XCTAssertTrue(cardFinish.waitForExistence(timeout: 5), "the stale-session card's Finish is present")
        cardFinish.tap()
        XCTAssertTrue(app.staticTexts["This workout is empty"].waitForExistence(timeout: 5)
                      || app.buttons["Finish anyway"].waitForExistence(timeout: 5),
                      "the empty-finish dialog is presented")
        shot("home-05-empty-finish-dialog-dark")
    }

    /// FinishWorkoutSheet "Save Workout" on a zero-set session → the same "This workout is empty" dialog.
    @MainActor func testSheetEmptySaveDialog() throws {
        launchCleanDark()
        startEmptyWorkout()
        app.buttons["Finish"].tap()                       // opens the finish sheet
        let save = app.buttons["Save Workout"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        XCTAssertTrue(app.staticTexts["This workout is empty"].waitForExistence(timeout: 5)
                      || app.buttons["Finish anyway"].waitForExistence(timeout: 5),
                      "the empty-save dialog is presented")
        shot("logger-10-empty-save-dialog-dark")
    }

    // MARK: -

    @MainActor private func shot(_ name: String) {
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
