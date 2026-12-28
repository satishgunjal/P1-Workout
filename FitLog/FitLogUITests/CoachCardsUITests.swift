import XCTest

/// How a Coach confirmation card ends, on screen (feature "coach-cards-whole-request", slice 1, P3), the routine
/// card (slice 3, P19), the sets card (slice 4, P25) and the red delete cards (slice 5, P34). Each state is
/// injected with a `-uitestCoach…` launch argument, which selects a SCRIPTED provider via `CoachComposition` — no live
/// API is reached. Dark via `-uitestDark`. Tabs are addressed BY LABEL, never by index; content is reached with the
/// shared scroll helpers (`ScreenshotVisibility.swift`), never a fixed swipe count.
final class CoachCardsUITests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
        XCUIDevice.shared.appearance = .dark
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.appearance = .light
    }

    /// Launch with `stateArg` (and any `extraArgs`, e.g. `-uitestSeedHistory`), then open Coach from its slot.
    /// `-uitestClearAgentTurns` on every launch, as `CoachScreenshotTests` does, so the suite never depends on test order.
    @MainActor private func openCoach(_ stateArg: String, _ extraArgs: String...) {
        app.launchArguments = ["-uitestDark", "-uitestClearAgentTurns", stateArg] + extraArgs
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav))
        app.tabBars.buttons["Coach"].tap()
        XCTAssertTrue(app.buttons["coachCloseButton"].waitForExistence(timeout: UITestWait.nav),
                      "the Coach cover is presented")
    }

    /// P3 — after Cancel the card stays: its title and its text are still shown, the line "Cancelled — nothing was
    /// changed." shows under them (`coachWriteCancelled`), and no Confirm and no Cancel button is left. PLANT: a view
    /// that shows nothing for a cancelled card, or that keeps its buttons → RED.
    @MainActor func testCancelledCard_keepsTitleAndText_showsCancelledLine_noButtons() throws {
        openCoach("-uitestCoachWriteProposal")
        let title = app.staticTexts["Log this set?"]
        XCTAssertTrue(title.waitForExistence(timeout: UITestWait.element), "the pending \"Log this set?\" card shows")
        let summary = app.staticTexts["coachWriteSummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: UITestWait.element), "the card's text shows")
        let text = summary.label

        let cancel = app.buttons["coachWriteCancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: UITestWait.element), "Cancel is offered")
        scrollUntilHittable(cancel, in: app)
        cancel.tap()

        let line = app.staticTexts["coachWriteCancelled"]
        XCTAssertTrue(line.waitForExistence(timeout: UITestWait.element), "the cancelled line shows")
        XCTAssertEqual(line.label, "Cancelled — nothing was changed.", "the approved line, verbatim")
        XCTAssertTrue(app.staticTexts["Log this set?"].exists, "the card's title is still shown")
        XCTAssertTrue(summary.exists, "the card's text is still shown")
        XCTAssertEqual(summary.label, text, "the card's whole text, unchanged")
        XCTAssertGreaterThan(line.frame.minY, summary.frame.minY, "the line sits under the card's text")
        XCTAssertFalse(app.buttons["coachWriteConfirm"].exists, "no Confirm button is left")
        XCTAssertFalse(app.buttons["coachWriteCancel"].exists, "no Cancel button is left")

        // The whole card in frame: its title at the top, its line at the bottom.
        scrollUntilFullyVisible(line, in: app)
        scrollUntilFullyVisible(title, in: app)
        XCTAssertTrue(isFullyVisible(summary, in: app), "the card's text is wholly in frame")
        XCTAssertTrue(isFullyVisible(line, in: app), "the cancelled line is wholly in frame")
        shot("coach-26-card-cancelled-dark")
    }

    /// P19 — the pending routine card: the title "Create this routine?", its text beginning "Create routine “Push Day”
    /// with 3 exercises" with lines beginning "1. ", "2. " and "3. ", and Confirm and Cancel. The card is recorded by the
    /// real `create_routine` handler (`-uitestCoachRoutineCard`). PLANT: a routine card whose text lost its numbered
    /// lines → RED.
    @MainActor func testRoutineCard_showsTitle_headLine_numberedLines_confirmAndCancel() throws {
        openCoach("-uitestCoachRoutineCard")
        let title = app.staticTexts["Create this routine?"]
        XCTAssertTrue(title.waitForExistence(timeout: UITestWait.element), "the routine card shows its title")
        let summary = app.staticTexts["coachWriteSummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: UITestWait.element), "the card's text shows")
        let text = summary.label
        XCTAssertTrue(text.hasPrefix("Create routine “Push Day” with 3 exercises"), "the head line: \(text)")
        let lines = text.components(separatedBy: "\n")
        for prefix in ["1. ", "2. ", "3. "] {
            XCTAssertTrue(lines.contains { $0.hasPrefix(prefix) }, "a line begins \"\(prefix)\": \(text)")
        }
        XCTAssertTrue(app.buttons["coachWriteConfirm"].exists, "Confirm is offered")
        XCTAssertTrue(app.buttons["coachWriteCancel"].exists, "Cancel is offered")

        // The whole card in frame: its title at the top, its buttons at the bottom.
        scrollUntilFullyVisible(app.buttons["coachWriteCancel"], in: app)
        scrollUntilFullyVisible(title, in: app)
        XCTAssertTrue(isFullyVisible(title, in: app), "the card's title is wholly in frame")
        XCTAssertTrue(isFullyVisible(summary, in: app), "the card's text is wholly in frame")
        XCTAssertTrue(isFullyVisible(app.buttons["coachWriteConfirm"], in: app), "Confirm is wholly in frame")
        shot("coach-27-routine-card-dark")
    }

    /// P25 — the pending sets card: the title "Log these sets?" (and no "Log this set?"), its text with the two exercise
    /// headings "Bench Press · Flat · Barbell" and "Dip", a line ending " · warmup" and a line holding " · RIR ", and
    /// Confirm and Cancel. The card's text is built by the real words (`-uitestCoachSetsCard`). PLANT: a sets card under
    /// the title "Log this set?" → RED.
    @MainActor func testSetsCard_showsTitle_twoHeadings_warmupAndRIRLines_confirmAndCancel() throws {
        openCoach("-uitestCoachSetsCard")
        let title = app.staticTexts["Log these sets?"]
        XCTAssertTrue(title.waitForExistence(timeout: UITestWait.element), "the sets card shows its title")
        XCTAssertFalse(app.staticTexts["Log this set?"].exists, "never the single card's title")
        let summary = app.staticTexts["coachWriteSummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: UITestWait.element), "the card's text shows")
        let text = summary.label
        let lines = text.components(separatedBy: "\n")
        XCTAssertTrue(lines.contains("Bench Press · Flat · Barbell"), "the bench heading: \(text)")
        XCTAssertTrue(lines.contains("Dip"), "the dip heading: \(text)")
        XCTAssertTrue(lines.contains { $0.hasSuffix(" · warmup") }, "a line ends \" · warmup\": \(text)")
        XCTAssertTrue(lines.contains { $0.contains(" · RIR ") }, "a line holds \" · RIR \": \(text)")
        XCTAssertTrue(app.buttons["coachWriteConfirm"].exists, "Confirm is offered")
        XCTAssertTrue(app.buttons["coachWriteCancel"].exists, "Cancel is offered")

        // The whole card in frame: its title at the top, its buttons at the bottom.
        scrollUntilFullyVisible(app.buttons["coachWriteCancel"], in: app)
        scrollUntilFullyVisible(title, in: app)
        XCTAssertTrue(isFullyVisible(title, in: app), "the card's title is wholly in frame")
        XCTAssertTrue(isFullyVisible(summary, in: app), "the card's text is wholly in frame")
        XCTAssertTrue(isFullyVisible(app.buttons["coachWriteConfirm"], in: app), "Confirm is wholly in frame")
        shot("coach-28-sets-card-dark")
    }

    /// An element of any type with `identifier` — so an SF Symbol image (the card's icon) is found too.
    @MainActor private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// P34a — the workout delete card (`-uitestCoachDeleteWorkoutCard` with `-uitestSeedHistory`, recorded by the real
    /// `delete_workout` handler): the title "Delete this workout?", text that holds "will be permanently deleted" and
    /// "This cannot be undone.", the red trash icon (`coachWriteDestructiveIcon`) and no ordinary icon
    /// (`coachWriteIcon`), Confirm and Cancel. PLANT: a delete card drawn with the ordinary icon → RED.
    @MainActor func testDeleteWorkoutCard_isRed_trashIcon_permanentText_confirmAndCancel() throws {
        openCoach("-uitestCoachDeleteWorkoutCard", "-uitestSeedHistory")
        let title = app.staticTexts["Delete this workout?"]
        XCTAssertTrue(title.waitForExistence(timeout: UITestWait.element), "the workout delete card shows its title")
        let summary = app.staticTexts["coachWriteSummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: UITestWait.element), "the card's text shows")
        let text = summary.label
        XCTAssertTrue(text.contains("will be permanently deleted"), "the card says what goes: \(text)")
        XCTAssertTrue(text.contains("This cannot be undone."), "the card says it cannot be undone: \(text)")
        XCTAssertTrue(element("coachWriteDestructiveIcon").waitForExistence(timeout: UITestWait.element),
                      "the red trash icon shows")
        XCTAssertFalse(element("coachWriteIcon").exists, "no ordinary icon on a delete card")
        XCTAssertTrue(app.buttons["coachWriteConfirm"].exists, "Confirm is offered")
        XCTAssertTrue(app.buttons["coachWriteCancel"].exists, "Cancel is offered")

        // The whole card in frame: its title at the top, its buttons at the bottom.
        scrollUntilFullyVisible(app.buttons["coachWriteCancel"], in: app)
        scrollUntilFullyVisible(title, in: app)
        XCTAssertTrue(isFullyVisible(title, in: app), "the card's title is wholly in frame")
        XCTAssertTrue(isFullyVisible(summary, in: app), "the card's text is wholly in frame")
        XCTAssertTrue(isFullyVisible(app.buttons["coachWriteConfirm"], in: app), "Confirm is wholly in frame")
        shot("coach-29-delete-workout-card-dark")
    }

    /// P34b — the exercise delete card (`-uitestCoachDeleteExerciseCard` with `-uitestSeedHistory`, recorded by the real
    /// `delete_workout_exercise` handler for the Flat barbell bench): the title "Delete this exercise from the
    /// workout?", the red trash icon and no ordinary icon. PLANT: the ordinary icon on a delete card → RED.
    @MainActor func testDeleteExerciseCard_isRed_trashIcon() throws {
        openCoach("-uitestCoachDeleteExerciseCard", "-uitestSeedHistory")
        let title = app.staticTexts["Delete this exercise from the workout?"]
        XCTAssertTrue(title.waitForExistence(timeout: UITestWait.element), "the exercise delete card shows its title")
        let summary = app.staticTexts["coachWriteSummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: UITestWait.element), "the card's text shows")
        XCTAssertTrue(element("coachWriteDestructiveIcon").waitForExistence(timeout: UITestWait.element),
                      "the red trash icon shows")
        XCTAssertFalse(element("coachWriteIcon").exists, "no ordinary icon on a delete card")

        // The whole card in frame: its title at the top, its buttons at the bottom.
        scrollUntilFullyVisible(app.buttons["coachWriteCancel"], in: app)
        scrollUntilFullyVisible(title, in: app)
        XCTAssertTrue(isFullyVisible(title, in: app), "the card's title is wholly in frame")
        XCTAssertTrue(isFullyVisible(summary, in: app), "the card's text is wholly in frame")
        XCTAssertTrue(isFullyVisible(app.buttons["coachWriteConfirm"], in: app), "Confirm is wholly in frame")
        shot("coach-30-delete-exercise-card-dark")
    }

    /// P34c — the "Log this set?" card (`-uitestCoachWriteProposal`) shows the ordinary icon (`coachWriteIcon`) and no
    /// trash (`coachWriteDestructiveIcon`). PLANT: a log card drawn with the trash → RED.
    @MainActor func testLogSetCard_ordinaryIcon_noTrash() throws {
        openCoach("-uitestCoachWriteProposal")
        XCTAssertTrue(app.staticTexts["Log this set?"].waitForExistence(timeout: UITestWait.element),
                      "the pending \"Log this set?\" card shows")
        XCTAssertTrue(element("coachWriteIcon").waitForExistence(timeout: UITestWait.element), "the ordinary icon shows")
        XCTAssertFalse(element("coachWriteDestructiveIcon").exists, "no trash on a log card")
    }

    // MARK: - Helpers

    /// A screenshot is only taken when no SYSTEM alert (SpringBoard's) is on screen, as in `CoachScreenshotTests`.
    @MainActor private func assertNoSystemAlert(before name: String) {
        let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        XCTAssertFalse(alert.exists,
                       "a system alert is on screen, so '\(name)' would show it instead of the app: \(alert.exists ? alert.label : "")")
    }

    @MainActor private func shot(_ name: String) {
        assertNoSystemAlert(before: name)
        let s = XCTAttachment(screenshot: app.screenshot())
        s.name = name
        s.lifetime = .keepAlways
        add(s)
    }
}
