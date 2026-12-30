import XCTest

/// Screenshot driver for the Coach surface. Coach RUNS REAL TURNS since Build 2b; this suite drives it
/// deterministically instead.
///
/// Each state is injected with a `-uitestCoach…` launch argument, which selects a SCRIPTED provider via
/// `CoachComposition` — so no live API is reached (LOCKED #5). That is a wiring guarantee now, not the
/// trivial one the shell had: the loop, the registry, and the consent gate are all real here, only the
/// provider is replaced. Dark via `-uitestDark`.
///
/// Tabs are addressed BY LABEL through `app.tabBars.buttons[…]`, never by index — this build adds a
/// fifth slot, so any index- or position-based tab access would now land on the wrong screen. Content is
/// reached with a scroll-to-element helper, never a fixed swipe count.
final class CoachScreenshotTests: XCTestCase {

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
        XCUIDevice.shared.appearance = .dark
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.appearance = .light
    }

    /// Launch, then open Coach from the fifth slot.
    ///
    /// **`-uitestClearAgentTurns` ON EVERY LAUNCH — this suite must not depend on test order.**
    /// `AgentTurn` rows survive `app.launch()` inside one UI-test run, and a NON-EMPTY thread
    /// suppresses the empty state (`showsEmptyState` requires `thread.isEmpty`), which removes the
    /// starter buttons. XCTest runs tests alphabetically, so the moment a seeding test sorted before
    /// `testStarters_liveFillsField_actDoesNot` its rows leaked forward and that test failed looking for
    /// a starter that was no longer on screen. MEASURED, not hypothetical: adding the Build 3 rating
    /// tests did exactly that and aborted a screenshot regen. The pre-existing seeder
    /// (`testThreadWithSeveralExchanges`) only ever sorted LAST, so the hazard had never fired.
    @MainActor private func openCoach(_ stateArg: String) {
        app.launchArguments = ["-uitestDark", "-uitestClearAgentTurns", stateArg]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav))
        app.tabBars.buttons["Coach"].tap()
        XCTAssertTrue(app.buttons["coachCloseButton"].waitForExistence(timeout: UITestWait.nav),
                      "the Coach cover is presented")
    }

    // 1) Empty state — the three live starter groups. The inert ACT placeholder + "LATER" badge were
    //    removed once write tools shipped (L15 amended 2026-09-21).
    @MainActor func testEmptyState() throws {
        openCoach("-uitestCoachEmpty")
        XCTAssertTrue(app.staticTexts["ASK"].waitForExistence(timeout: UITestWait.element))
        XCTAssertFalse(app.staticTexts["ACT"].exists, "the inert ACT placeholder group was removed")
        XCTAssertFalse(app.staticTexts["LATER"].exists, "no LATER badge — writes have shipped")
        XCTAssertFalse(app.buttons["coachSendButton"].isEnabled, "empty field → send disabled")
        shot("coach-01-empty-state-dark")
    }

    // 2) Running — the single control shows STOP; there is no separate Cancel.
    @MainActor func testRunning() throws {
        openCoach("-uitestCoachRunning")
        XCTAssertTrue(app.otherElements["coachRunningIndicator"].waitForExistence(timeout: UITestWait.element)
                      || app.staticTexts["Thinking…"].waitForExistence(timeout: UITestWait.element),
                      "running state visible")
        XCTAssertEqual(app.buttons["coachSendButton"].label, "Stop",
                       "one control: it becomes Stop while a turn runs")
        XCTAssertFalse(app.buttons["Cancel"].exists, "there is no separate Cancel control")
        shot("coach-02-running-dark")
    }

    // 3) Completed — the RENDERED markdown answer (heading + bold bullets), via the shared renderer.
    @MainActor func testCompletedRendersMarkdown() throws {
        openCoach("-uitestCoachCompleted")
        let answerLine = staticText(containing: "best session of the window", in: app)
        XCTAssertTrue(answerLine.waitForExistence(timeout: 10), "the rendered answer arrives")
        scrollUntilFullyVisible(answerLine, in: app)
        XCTAssertFalse(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "###")).firstMatch.exists,
            "block markdown is rendered, not shown as literal syntax")
        shot("coach-03-completed-dark")
    }

    // 3b) Consent prompt — the highest-value capture: every user who sends a first message sees it.
    @MainActor func testConsentPrompt() throws {
        openCoach("-uitestCoachConsentPrompt")
        app.buttons["coachStarter-ask-last-session"].tap()
        app.buttons["coachSendButton"].tap()
        let heading = staticText(containing: "Send workout data to AI?", in: app)
        XCTAssertTrue(heading.waitForExistence(timeout: UITestWait.element), "the inline consent prompt appears")
        scrollUntilFullyVisible(heading, in: app)
        XCTAssertTrue(app.buttons["coachConsentAllowButton"].exists)
        XCTAssertTrue(app.buttons["coachConsentDeclineButton"].exists)
        shot("coach-04-consent-prompt-dark")
    }

    // 3c) Consent declined — the explanation after "Not now"; NO provider call was made.
    @MainActor func testConsentDeclined() throws {
        openCoach("-uitestCoachConsentDeclined")
        let line = staticText(containing: "Coach needs to send your workout data", in: app)
        XCTAssertTrue(line.waitForExistence(timeout: UITestWait.element))
        scrollUntilFullyVisible(line, in: app)
        shot("coach-05-consent-declined-dark")
    }

    // 3d) Degraded — a partial answer plus a plain one-line reason.
    @MainActor func testDegraded() throws {
        openCoach("-uitestCoachDegraded")
        let reason = staticText(containing: "Stopped before finishing", in: app)
        XCTAssertTrue(reason.waitForExistence(timeout: 10))
        scrollUntilFullyVisible(reason, in: app)
        shot("coach-06-degraded-dark")
    }

    // 3e) Failed — a failed USER turn (Slice 1, 2026-10-04). A REAL send: the scripted provider replays an
    //     out-of-credit stream error through the production decoder → classifier → settle → copy path, so this
    //     capture shows what ships — the approved category copy (never raw provider text), then the hint, with the
    //     question restored in the input. The copy is asserted EXACTLY, so a fixture can never again carry its
    //     own wording (it once showed "Couldn't reach the AI service", which production never produced).
    @MainActor func testFailed() throws {
        openCoach("-uitestCoachFailed")
        let question = "How did my last session go?"
        let field = app.textFields["coachInputField"].exists
            ? app.textFields["coachInputField"] : app.textViews["coachInputField"]
        XCTAssertTrue(field.waitForExistence(timeout: UITestWait.element), "the input field is reachable")
        field.tap()
        field.typeText(question)
        let send = app.buttons["coachSendButton"]
        XCTAssertTrue(send.isEnabled, "typed text enables send")
        send.tap()

        let reason = app.staticTexts["coachReasonLine"]
        XCTAssertTrue(reason.waitForExistence(timeout: UITestWait.element), "the failure shows a reason line")
        XCTAssertEqual(reason.label, "Coach can't answer right now — the AI service account is out of credit.",
                       "the approved out-of-credit copy, verbatim")
        let hint = app.staticTexts["coachReasonFollowUpLine"]
        XCTAssertTrue(hint.waitForExistence(timeout: UITestWait.element), "the restored-question hint shows")
        XCTAssertEqual(hint.label, "Your question is back in the box — tap send to try again.")
        XCTAssertGreaterThan(hint.frame.minY, reason.frame.minY, "the hint comes AFTER the error")
        for raw in ["insufficient_quota", "credit_balance_exhausted", "stream error", "{"] {
            XCTAssertFalse(reason.label.contains(raw) || hint.label.contains(raw), "no raw provider text: '\(raw)'")
        }
        XCTAssertEqual(field.value as? String, question, "the question is back in the box")
        XCTAssertTrue(send.isEnabled, "one tap retries")
        scrollUntilFullyVisible(hint, in: app)
        shot("coach-07-failed-dark")
    }

    // 3e-2) The EMPTY STOP (P12) — a REAL send whose scripted reply has no text and is cut at the reply limit: the
    //       turn ends degraded with nothing to show. Its line, the question-back line and the debug line, in that order;
    //       the question back in the field; nothing in the conversation; and NO keyboard. PLANT: a view that drops the
    //       debug line, or that focuses the field on an empty stop → RED.
    @MainActor func testStoppedEmpty_twoLinesAndDebugLine_questionBack_keyboardDown() throws {
        openCoach("-uitestCoachStoppedEmpty")
        let question = "How did my last session go?"
        let field = app.textFields["coachInputField"].exists
            ? app.textFields["coachInputField"] : app.textViews["coachInputField"]
        XCTAssertTrue(field.waitForExistence(timeout: UITestWait.element), "the input field is reachable")
        field.tap()
        field.typeText(question)
        // PRECONDITION: a software keyboard is up now, so the no-keyboard checks below prove something.
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: UITestWait.element),
                      "a software keyboard is on screen while typing")
        app.buttons["coachSendButton"].tap()

        let reason = app.staticTexts["coachReasonLine"]
        XCTAssertTrue(reason.waitForExistence(timeout: UITestWait.element), "the empty stop shows its line")
        XCTAssertEqual(reason.label, "Coach stopped before it could answer.")
        let followUp = app.staticTexts["coachReasonFollowUpLine"]
        XCTAssertTrue(followUp.waitForExistence(timeout: UITestWait.element), "the question-back line shows")
        XCTAssertEqual(followUp.label, "Your question is back in the box — try asking for less at once.")
        let debugLine = app.staticTexts["coachStopCauseDebugLine"]
        XCTAssertTrue(debugLine.waitForExistence(timeout: UITestWait.element), "the debug line shows")
        XCTAssertEqual(debugLine.label, "Debug: stopped by the reply length limit (16,000).")
        XCTAssertGreaterThan(followUp.frame.minY, reason.frame.minY, "the question-back line comes after the line")
        XCTAssertGreaterThan(debugLine.frame.minY, followUp.frame.minY, "the debug line comes last")

        XCTAssertEqual(field.value as? String, question, "the question is back in the box")
        XCTAssertEqual(app.buttons.matching(identifier: "coachRateUp").count, 0,
                       "no exchange joined the conversation")

        // NO KEYBOARD: it went down on send and nothing raises it again — also not a late refocus.
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: UITestWait.element),
                      "the keyboard is down after the empty stop")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(app.keyboards.firstMatch.exists, "the keyboard stays down — the field was not focused")

        scrollUntilFullyVisible(debugLine, in: app)
        shot("coach-31-stopped-empty-dark")
    }

    // 3e-4) The one-card copy (feature "Coach — copy a workout in one card", slice 5, P25) — a copy card built by the
    //       REAL plan and words (`-uitestCoachCopyCard`) from the seeded history's newest finished workout
    //       (`-uitestSeedHistory`'s S1): its set at orderIndex 2 changed to RIR 0, its last set left out, its note kept.
    @MainActor private func openCoachWithCopyCard() {
        app.launchArguments = ["-uitestDark", "-uitestClearAgentTurns", "-uitestSeedHistory", "-uitestCoachCopyCard"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav))
        app.tabBars.buttons["Coach"].tap()
        XCTAssertTrue(app.buttons["coachCloseButton"].waitForExistence(timeout: UITestWait.nav),
                      "the Coach cover is presented")
    }

    /// P25 (a) — the pending copy card: its own title, the "Copy of …" first line, a "→" line, a "— left out" line and
    /// the note line, with Confirm and Cancel. PLANT: a copy card under "Log this set?" → RED.
    @MainActor func testCopyCard_pending_showsTitleChangeLeftOutAndNote() throws {
        openCoachWithCopyCard()
        let title = app.staticTexts["Copy this workout?"]
        XCTAssertTrue(title.waitForExistence(timeout: UITestWait.element), "the copy card shows its own title")
        XCTAssertFalse(app.staticTexts["Log this set?"].exists, "a copy card never reads as a set log")

        let summary = app.staticTexts["coachWriteSummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: UITestWait.element), "the card's text shows")
        let text = summary.label
        let lines = text.components(separatedBy: "\n")
        XCTAssertTrue(text.hasPrefix("Copy of "), "the first line is the head line: \(text)")
        XCTAssertTrue(lines.contains { $0.contains(" → ") }, "a line shows the changed set: \(text)")
        XCTAssertTrue(lines.contains { $0.hasSuffix(" — left out") }, "a line shows the set left out: \(text)")
        XCTAssertTrue(lines.contains { $0.hasPrefix("Note: “") }, "the note line shows: \(text)")
        XCTAssertTrue(app.buttons["coachWriteConfirm"].exists, "Confirm is offered")
        XCTAssertTrue(app.buttons["coachWriteCancel"].exists, "Cancel is offered")

        // The whole card in frame: its title at the top, its buttons at the bottom.
        scrollUntilFullyVisible(app.buttons["coachWriteCancel"], in: app)
        scrollUntilFullyVisible(title, in: app)
        XCTAssertTrue(isFullyVisible(summary, in: app), "the card's text is wholly in frame")
        XCTAssertTrue(isFullyVisible(app.buttons["coachWriteConfirm"], in: app), "Confirm is wholly in frame")
        XCTAssertTrue(isFullyVisible(app.buttons["coachWriteCancel"], in: app), "Cancel is wholly in frame")
        shot("coach-24-copy-card-dark")
    }

    /// P25 (b) — after Confirm: the line beginning "Copied — " with the list under it, and no saved-as line anywhere.
    /// PLANT: a line that reads "Copied — Copy of …" → RED.
    @MainActor func testCopyCard_afterConfirm_showsCopiedLineWithTheList() throws {
        openCoachWithCopyCard()
        let confirm = app.buttons["coachWriteConfirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: UITestWait.element), "the copy card is offered")
        scrollUntilHittable(confirm, in: app)
        confirm.tap()

        let logged = app.staticTexts["coachWriteLogged"]
        XCTAssertTrue(logged.waitForExistence(timeout: UITestWait.element), "the confirmed line shows")
        // The continuation a confirmed copy starts answers with the fixture text; let it settle before the checks.
        _ = staticText(containing: "the copy is in your history", in: app).waitForExistence(timeout: UITestWait.element)
        let text = logged.label
        XCTAssertTrue(text.contains("Copied — "), "the line begins \"Copied — \": \(text)")
        XCTAssertFalse(text.contains("Copied — Copy of"), "the head line's \"Copy of \" is dropped: \(text)")
        XCTAssertTrue(text.contains(" → "), "the list under the line keeps the changed set: \(text)")
        XCTAssertTrue(text.contains("Note: “"), "the list under the line keeps the note line: \(text)")
        XCTAssertFalse(staticText(containing: "Saved as a finished workout", in: app).exists,
                       "no saved-as line anywhere after Confirm")
        XCTAssertFalse(app.buttons["coachWriteConfirm"].exists, "the confirmed card has no Confirm left")
        scrollUntilFullyVisible(logged, in: app)
        shot("coach-25-copy-confirmed-dark")
    }

    // 3f) Cancelled — partial text the user stopped, and its line (P15). PLANT: a view that shows no line for a
    //     cancelled turn → RED.
    @MainActor func testCancelled() throws {
        openCoach("-uitestCoachCancelled")
        let partial = staticText(containing: "Looking at your squat sessions", in: app)
        XCTAssertTrue(partial.waitForExistence(timeout: 10))
        scrollUntilFullyVisible(partial, in: app)
        let reason = app.staticTexts["coachReasonLine"]
        XCTAssertTrue(reason.waitForExistence(timeout: UITestWait.element), "the stopped partial answer shows its line")
        XCTAssertEqual(reason.label, "Stopped before finishing — this is the partial answer.")
        scrollUntilFullyVisible(reason, in: app)
        shot("coach-08-cancelled-dark")
    }

    // 3f-2) A USER'S STOP before any text (P15) — a REAL send whose scripted reply sends no text and hangs; the test
    //       taps stop while "Thinking…" shows. The line "Stopped — your question is back in the box.", the question back
    //       in the field, no second line, no debug line, nothing in the conversation, and NO keyboard. PLANT: a view
    //       that shows no line for a cancelled turn, or that focuses the field after a stop → RED.
    @MainActor func testStoppedBeforeAnswer_questionBack_keyboardDown() throws {
        openCoach("-uitestCoachStopBeforeAnswer")
        let question = "How did my last session go?"
        let field = app.textFields["coachInputField"].exists
            ? app.textFields["coachInputField"] : app.textViews["coachInputField"]
        XCTAssertTrue(field.waitForExistence(timeout: UITestWait.element), "the input field is reachable")
        field.tap()
        field.typeText(question)
        // PRECONDITION: a software keyboard is up now, so the no-keyboard checks below prove something.
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: UITestWait.element),
                      "a software keyboard is on screen while typing")
        let send = app.buttons["coachSendButton"]
        send.tap()

        XCTAssertTrue(app.otherElements["coachRunningIndicator"].waitForExistence(timeout: UITestWait.element)
                      || app.staticTexts["Thinking…"].waitForExistence(timeout: UITestWait.element),
                      "the turn is running")
        XCTAssertEqual(send.label, "Stop", "the one control is Stop while the turn runs")
        send.tap()   // stop

        let reason = app.staticTexts["coachReasonLine"]
        XCTAssertTrue(reason.waitForExistence(timeout: UITestWait.element), "the stop shows its line")
        XCTAssertEqual(reason.label, "Stopped — your question is back in the box.")
        XCTAssertEqual(field.value as? String, question, "the question is back in the box")
        XCTAssertFalse(app.staticTexts["coachReasonFollowUpLine"].exists, "one line only")
        XCTAssertFalse(app.staticTexts["coachStopCauseDebugLine"].exists, "no limit stopped the turn — no debug line")
        XCTAssertEqual(app.buttons.matching(identifier: "coachRateUp").count, 0,
                       "no exchange joined the conversation")

        // NO KEYBOARD: it went down on send and nothing raises it again — also not a late refocus.
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: UITestWait.element),
                      "the keyboard is down after the stop")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(app.keyboards.firstMatch.exists, "the keyboard stays down — the field was not focused")

        scrollUntilFullyVisible(reason, in: app)
        shot("coach-33-stopped-question-back-dark")
    }

    // 3g) The THREAD — several exchanges, oldest at top, newest at bottom (L8).
    @MainActor func testThreadWithSeveralExchanges() throws {
        app.launchArguments = ["-uitestDark", "-uitestCoachCompleted",
                               "-uitestClearAgentTurns", "-uitestSeedCoachThread"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav))
        app.tabBars.buttons["Coach"].tap()
        XCTAssertTrue(app.buttons["coachCloseButton"].waitForExistence(timeout: UITestWait.nav))
        // The newest exchange must be the one in view when the thread opens.
        let newest = staticText(containing: "Which exercises have stalled", in: app)
        XCTAssertTrue(newest.waitForExistence(timeout: UITestWait.element), "seeded thread rendered")
        scrollUntilFullyVisible(newest, in: app)
        shot("coach-09-thread-dark")
    }

    // 3g-ii) A rendered markdown TABLE (Build 8b) — the common two-column case (the operator's real
    // answer shape). Seeded through an AgentTurn ROW whose responseText is pipe-table markdown, so this is
    // the same render path production uses. Asserts the cells render AND that no literal pipe/delimiter
    // syntax survives.
    @MainActor func testTableRendersInThread() throws {
        app.launchArguments = ["-uitestDark", "-uitestClearAgentTurns", "-uitestSeedCoachTable"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav))
        app.tabBars.buttons["Coach"].tap()
        XCTAssertTrue(app.buttons["coachCloseButton"].waitForExistence(timeout: UITestWait.nav))
        let cell = staticText(containing: "Bench Press", in: app)
        XCTAssertTrue(cell.waitForExistence(timeout: UITestWait.element), "the table's cells rendered")
        scrollUntilFullyVisible(cell, in: app)
        // The delimiter row is consumed, and the header renders as cells — not a literal pipe line.
        XCTAssertFalse(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "---")).firstMatch.exists,
            "the dashes delimiter row is consumed, not shown as literal text")
        XCTAssertFalse(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "| Exercise")).firstMatch.exists,
            "the header renders as table cells, not a literal pipe line")
        shot("coach-12-table-dark")
    }

    // 3g-iii) A WIDE (four-column) table (Build 8b) — proves the narrow-screen decision (cells WRAP, no
    // horizontal scroll) is visible rather than theoretical.
    @MainActor func testWideTableWraps() throws {
        app.launchArguments = ["-uitestDark", "-uitestClearAgentTurns", "-uitestSeedCoachWideTable"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav))
        app.tabBars.buttons["Coach"].tap()
        XCTAssertTrue(app.buttons["coachCloseButton"].waitForExistence(timeout: UITestWait.nav))
        let cell = staticText(containing: "Overhead Press", in: app)
        XCTAssertTrue(cell.waitForExistence(timeout: UITestWait.element), "the wide table's cells rendered")
        scrollUntilFullyVisible(cell, in: app)
        shot("coach-13-wide-table-dark")
    }

    // 3h) The RATING control (Build 3) — all three states in ONE frame: a thumbs-up, a thumbs-down, and
    // an unrated pair. The ratings are seeded ON THE `AgentTurn` ROWS by `-uitestSeedCoachRatings`,
    // which is the shape production writes; seeding them onto the view would capture a state the app
    // cannot actually produce (the Build 2c lesson).
    @MainActor func testRatingStates_upDownAndUnratedInOneFrame() throws {
        openCoachThread(extra: ["-uitestSeedCoachRatings"])

        let ups = app.buttons.matching(identifier: "coachRateUp")
        let downs = app.buttons.matching(identifier: "coachRateDown")
        XCTAssertEqual(ups.count, 3, "three settled exchanges, three rating controls")
        XCTAssertEqual(downs.count, 3)

        let selectedUps = ups.allElementsBoundByIndex.filter(\.isSelected).count
        let selectedDowns = downs.allElementsBoundByIndex.filter(\.isSelected).count
        XCTAssertEqual(selectedUps, 1, "exactly one exchange is rated GOOD")
        XCTAssertEqual(selectedDowns, 1, "exactly one exchange is rated BAD")
        XCTAssertEqual(3 - selectedUps - selectedDowns, 1,
                       "and one exchange is UNRATED — neither control on, because nil is not neutral")

        // The oldest exchange must be in frame too, or the capture cannot show all three states.
        let oldest = staticText(containing: "best volume this month", in: app)
        XCTAssertTrue(oldest.waitForExistence(timeout: UITestWait.element))
        XCTAssertTrue(isFullyVisible(oldest, in: app),
                      "the rated exchange at the top of the thread is in frame — a screenshot that "
                      + "cannot show it is not evidence of three states")
        shot("coach-10-thread-ratings-dark")
    }

    // 3i) EVERY settled exchange carries the control, not only the newest. The ratings that matter are
    // the negative ones, and a bad answer is usually several turns back by the time it is noticed.
    @MainActor func testEveryExchangeCarriesTheControl_notOnlyTheLast() throws {
        openCoachThread()
        XCTAssertEqual(app.buttons.matching(identifier: "coachRateUp").count, 3,
                       "one control per settled exchange — not one for the thread")
        XCTAssertEqual(app.buttons.matching(identifier: "coachRateDown").count, 3)
        // Nothing is rated in this launch, so no control may render as active.
        XCTAssertEqual(app.buttons.matching(identifier: "coachRateUp")
                        .allElementsBoundByIndex.filter(\.isSelected).count, 0,
                       "an unrated thread shows no active rating")
    }

    // 3j) The IN-FLIGHT answer has NO control until it settles. Four question bubbles are on screen
    // (three settled + the one being answered) and only three controls.
    @MainActor func testInFlightAnswerHasNoRatingControl() throws {
        app.launchArguments = ["-uitestDark", "-uitestCoachRunning",
                               "-uitestClearAgentTurns", "-uitestSeedCoachThread"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav))
        app.tabBars.buttons["Coach"].tap()
        XCTAssertTrue(app.buttons["coachCloseButton"].waitForExistence(timeout: UITestWait.nav))

        XCTAssertTrue(app.otherElements["coachRunningIndicator"].waitForExistence(timeout: UITestWait.element)
                      || app.staticTexts["Thinking…"].waitForExistence(timeout: UITestWait.element),
                      "a turn is in flight")
        XCTAssertEqual(app.buttons["coachSendButton"].label, "Stop", "still running")
        XCTAssertEqual(app.buttons.matching(identifier: "coachRateUp").count, 3,
                       "the three SETTLED exchanges are rateable; the streaming one is not")
        XCTAssertEqual(app.buttons.matching(identifier: "coachRateDown").count, 3)
    }

    // 3k) CAP REACHED (Build 4, #14) — the spend ceiling stops the turn before it starts and Coach says
    // plainly why it is silent. The spend is seeded through the TURN ROWS and the cap through the
    // operator's own UserDefaults key, so this exercises the REAL pre-flight gate in `AgentLoop`, not a
    // view-level pretence. `-uitestSeedAgentSpendOverCap` seeds three answered turns priced past a $1
    // cap, so the thread renders and the field (not a starter) is the way in.
    @MainActor func testCapReached_stopsTheTurnAndSaysWhy() throws {
        app.launchArguments = ["-uitestDark", "-uitestCoachEmpty",
                               "-uitestClearAgentTurns", "-uitestSeedAgentSpendOverCap"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav))
        app.tabBars.buttons["Coach"].tap()
        XCTAssertTrue(app.buttons["coachCloseButton"].waitForExistence(timeout: UITestWait.nav))

        // Three seeded exchanges are on screen, so the ratings controls are the count to watch: if a
        // turn had run, there would be four.
        XCTAssertEqual(app.buttons.matching(identifier: "coachRateUp").count, 3,
                       "the seeded thread rendered")

        let field = app.textFields["coachInputField"].exists
            ? app.textFields["coachInputField"] : app.textViews["coachInputField"]
        XCTAssertTrue(field.waitForExistence(timeout: UITestWait.element), "the input field is reachable")
        field.tap()
        field.typeText("What should I do next?")
        app.buttons["coachSendButton"].tap()

        let line = staticText(containing: "Coach limit", in: app)
        XCTAssertTrue(line.waitForExistence(timeout: 10),
                      "the cap message appears — Coach states plainly why it is not answering")
        scrollUntilFullyVisible(line, in: app)
        XCTAssertEqual(app.buttons.matching(identifier: "coachRateUp").count, 3,
                       "NO new exchange was added — the turn never started, so there is nothing to rate")
        shot("coach-11-cap-reached-dark")
    }

    // 4) The fifth slot presents a COVER and does not switch tabs (L1) — asserted, not screenshotted.
    @MainActor func testCoachSlotPresentsCover_andDoesNotSwitchTabs() throws {
        app.launchArguments = ["-uitestDark", "-uitestClearAgentTurns", "-uitestCoachEmpty"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav))

        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.tabBars.buttons["History"].isSelected, "on History before opening Coach")

        app.tabBars.buttons["Coach"].tap()
        XCTAssertTrue(app.buttons["coachCloseButton"].waitForExistence(timeout: UITestWait.nav))
        app.buttons["coachCloseButton"].tap()

        XCTAssertTrue(app.tabBars.buttons["History"].waitForExistence(timeout: UITestWait.nav))
        XCTAssertTrue(app.tabBars.buttons["History"].isSelected,
                      "closing Coach returns to the tab the user came from — the selection never moved")
        XCTAssertFalse(app.tabBars.buttons["Coach"].isSelected, "the Coach slot is never a selected tab")
    }

    // 5) A starter fills the field. (Every starter is live now — the inert ACT placeholder was removed
    //    once write tools shipped, L15 amended 2026-09-21; there is no "Not yet" notice anymore.)
    @MainActor func testStarters_liveFillsField() throws {
        openCoach("-uitestCoachEmpty")

        app.buttons["coachStarter-ask-last-session"].tap()
        XCTAssertTrue(app.buttons["coachSendButton"].isEnabled, "a starter fills the field")
        XCTAssertFalse(app.staticTexts["Not yet"].exists, "no inert-ACT notice — the placeholder was removed")
    }

    // 6) The Analytics tab is DISPLAYED as Stats (L2) and still reaches the same screen.
    @MainActor func testStatsSlotOpensAnalytics() throws {
        app.launchArguments = ["-uitestDark", "-uitestClearAgentTurns"]
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav))
        XCTAssertTrue(app.tabBars.buttons["Stats"].exists, "the fourth slot is displayed as Stats")
        XCTAssertFalse(app.tabBars.buttons["Analytics"].exists, "the old label is gone from the tab bar")
        app.tabBars.buttons["Stats"].tap()
        XCTAssertTrue(app.staticTexts["Analytics"].waitForExistence(timeout: UITestWait.element),
                      "the SCREEN keeps its Analytics title — the rename is the tab label only")
    }

    // MARK: - Helpers

    /// Launch with the seeded three-exchange thread and open Coach. `-uitestCoachEmpty` supplies the
    /// SCRIPTED provider (no live API) while contributing no synthetic exchange of its own, so the
    /// thread on screen is exactly the seeded rows.
    /// **`-uitestClearAgentTurns` IS LOAD-BEARING, not tidiness.** The on-disk store keeps `AgentTurn`
    /// rows across `app.launch()` calls within one UI-test run, so without the clear a second launch
    /// seeds three MORE turns and every count below becomes order-dependent — passing alone and
    /// failing in a full run.
    @MainActor private func openCoachThread(extra: [String] = []) {
        app.launchArguments = ["-uitestDark", "-uitestCoachEmpty",
                               "-uitestClearAgentTurns", "-uitestSeedCoachThread"] + extra
        app.launch()
        XCTAssertTrue(app.staticTexts["FitLog"].waitForExistence(timeout: UITestWait.nav))
        app.tabBars.buttons["Coach"].tap()
        XCTAssertTrue(app.buttons["coachCloseButton"].waitForExistence(timeout: UITestWait.nav),
                      "the Coach cover is presented")
        let newest = staticText(containing: "Overhead Press", in: app)
        XCTAssertTrue(newest.waitForExistence(timeout: UITestWait.element), "the seeded thread rendered")
    }

    // The local `isHittable`-based `scrollTo` was REMOVED here (Build 2c). That predicate is true for a
    // view clipped at the edge of a scroll view, so it produced captures that reported success while
    // showing the wrong thing. Use `ScreenshotVisibility`'s helpers, which test full containment in the
    // safe content area and FAIL the test when they cannot get there.

    /// Every Coach screenshot fails its test if a SYSTEM alert is showing (2026-10-06). WHY: `app.screenshot()` captures
    /// whatever covers the app, and a test that only checks elements exist passes straight through an alert — the
    /// copy-paused test once passed while its picture was entirely the notification-permission prompt. System alerts
    /// belong to SpringBoard, so the app's own alerts and dialogs are not affected.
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
