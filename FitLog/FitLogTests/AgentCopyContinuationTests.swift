import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.3c orchestration fix — the copy is faithful on device, but the continuation failed at boundaries
/// two ways. Mode 1 (silent stall): `settle()` appended a continuation's exchange + confirm card ONLY when the
/// turn also produced TEXT, so a copy continuation that proposed a `log_set` card but no prose was dropped —
/// no card, and the resume line was suppressed because it only fired when proposals were empty. Mode 2
/// (fires-but-asks): at an exercise / shared-reps boundary the model read the session view and asked the user
/// for the next set, because the base prompt told every continuation to derive the next step from ambient,
/// competing with the copy signal's exact target.
///
/// These tests cover the CODE half (settle() now appends a proposal-bearing continuation regardless of text —
/// the plant-and-catch target) and the STRING half (the continuation SIGNALS carry the right instructions; as of
/// coach-scope-12 the multi-step rule lives in the signals, not the base prompt). **Mode 2's real proof is the
/// Tier-2 device re-run** (whether the MODEL obeys the instructions); a unit test can only assert the strings say
/// the right thing, never that the model follows them.
///
/// NO live network (LOCKED #5) — a queue-scripted provider throughout.
@MainActor
final class AgentCopyContinuationTests: XCTestCase {

    // MARK: - Stubs (same shape as AgentCopyLedgerTests: scripted + request-recording)

    @MainActor final class QueueProvider: LLMProvider {
        var scripts: [[LLMEvent]] = []
        /// Slice 1: when set, the NEXT send yields its script's events and then FAILS with this error (consumed).
        var failNextWith: Error?
        private(set) var requests: [LLMRequest] = []
        var sendCount: Int { requests.count }
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            let events = scripts.isEmpty ? [LLMEvent.textDelta("ok"), .completed] : scripts.removeFirst()
            let failure = failNextWith
            failNextWith = nil
            return AsyncThrowingStream<LLMEvent, Error> { c in
                let t = Task {
                    for e in events { c.yield(e) }
                    if let failure { c.finish(throwing: failure) } else { c.finish() }
                }
                c.onTermination = { _ in t.cancel() }
            }
        }
    }

    // MARK: - Harness

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore(); c.setDecision(granted: true, scope: .workout); return c
    }

    private func wait(_ seconds: Double = 5, until cond: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline { if cond() { return }; try? await Task.sleep(nanoseconds: 20_000_000) }
    }

    private func role(of m: LLMMessage) -> LLMMessage.Role? {
        if case .text(let r, _) = m.kind { return r }; return nil
    }
    private func content(of m: LLMMessage) -> String {
        if case .text(_, let c) = m.kind { return c }; return ""
    }

    /// A FINISHED single-working-set source so the copy has exactly ONE set — after confirming it the pointer
    /// reaches the end and the continuation is the FINISH step, which is a convenient controllable continuation.
    @discardableResult
    private func seedSingleSetSource(_ ctx: ModelContext) throws -> UUID {
        let s = WorkoutSession(dayKey: "2026-09-19", status: "finished")
        ctx.insert(s)
        ctx.insert(WorkoutSet(sessionID: s.id, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell",
                              externalLoadKg: 60, reps: 5, rir: 2, orderIndex: 0,
                              setKind: "working", loadMode: "external"))
        try ctx.save()
        return s.id
    }

    /// A FINISHED multi-grip source (for the copy-signal string test): distinct pull-up grips + a warmup. REAL
    /// canonical keys (both dimensions, sorted) — the ledger now runs each source key through log_set's
    /// validator, so a non-catalog key would (correctly) make the set unresolvable (Issue 1 step 1).
    @discardableResult
    private func seedMultiGripSource(_ ctx: ModelContext) throws -> UUID {
        let s = WorkoutSession(dayKey: "2026-09-19", status: "finished")
        ctx.insert(s)
        func add(_ vk: String, _ reps: Int, _ order: Int, _ rir: Int?, _ kind: String) {
            ctx.insert(WorkoutSet(sessionID: s.id, exerciseID: "pull_up", variationKey: vk,
                                  externalLoadKg: 0, reps: reps, rir: rir, orderIndex: order,
                                  setKind: kind, loadMode: "bodyweight"))
        }
        add("pull_up|grip_direction=overhand|grip_width=wide",   5, 0, nil, "warmup")
        add("pull_up|grip_direction=overhand|grip_width=wide",   8, 1, 2,   "working")
        add("pull_up|grip_direction=overhand|grip_width=narrow", 6, 2, 1,   "working")
        try ctx.save()
        return s.id
    }

    private func startProposal(source: UUID?) -> WriteProposal {
        WriteProposal(command: .startSession,
                      payload: .startSession(StartSessionArgs(sourceSessionID: source?.uuidString)),
                      summary: "Start workout")
    }

    private func model(_ ctx: ModelContext, _ provider: QueueProvider, start: WriteProposal) -> CoachModel {
        CoachModel(context: ctx, consent: granted(), makeProvider: { provider },
                   phase: .completed, answer: "ok", question: "copy my last workout", pendingWrites: [start])
    }

    private func logSetEvent(session: UUID, target: CoachModel.CopyTarget) -> LLMEvent {
        var obj: [String: Any] = ["sessionId": session.uuidString, "exerciseId": target.exerciseID,
                                  "variationKey": target.variationKey, "reps": target.reps, "setKind": target.setKind]
        if let l = target.loadKg { obj["loadKg"] = l }
        if let r = target.rir { obj["rir"] = r }
        let data = try! JSONSerialization.data(withJSONObject: obj)
        return .toolCall(id: "c-\(UUID().uuidString.prefix(4))", name: "log_set",
                         argumentsJSON: String(data: data, encoding: .utf8)!)
    }

    private func finishEvent(session: UUID) -> LLMEvent {
        .toolCall(id: "f-\(UUID().uuidString.prefix(4))", name: "finish_session",
                  argumentsJSON: "{\"sessionId\":\"\(session.uuidString)\"}")
    }

    private func activeSessionID(_ ctx: ModelContext) throws -> UUID {
        try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "active" })).first).id
    }

    /// Shared setup: start a one-set copy, log + confirm that set, and STOP just before the FINISH continuation
    /// fires — returning the exchange id + the confirmed card so the caller can drive the continuation it wants.
    /// The FINISH continuation is fired by the caller's `confirmWrite`, with `provider.scripts` it controls.
    private func copyToLastSetConfirmPoint(_ ctx: ModelContext, _ provider: QueueProvider)
        async throws -> (model: CoachModel, exchangeID: UUID, cardID: UUID, active: UUID) {
        let source = try seedSingleSetSource(ctx)
        let start = startProposal(source: source)
        let m = model(ctx, provider, start: start)
        m.confirmWrite(m.thread.last!.id, start.id)     // C1 (default "ok"): builds ledger, starts session
        await wait { m.phase == .completed }
        let active = try activeSessionID(ctx)

        // A user turn proposes the copied set (toolCall then a follow-up with text so THIS turn appends normally).
        provider.scripts = [[logSetEvent(session: active, target: m.copyLedger[0]), .completed],
                            [.textDelta("ready to confirm"), .completed]]
        m.input = "log it"; m.sendTapped()
        await wait { m.thread.last?.proposals.contains { $0.command == .logSet && $0.state == .pending } ?? false }
        let ex = try XCTUnwrap(m.thread.last)
        let card = try XCTUnwrap(ex.proposals.first { $0.command == .logSet })
        return (m, ex.id, card.id, active)
    }

    // MARK: - Mode 1 (settle render-gap) — pure code, PLANT-AND-CATCH TARGET

    /// THE Mode-1 fix. A continuation that returns a PROPOSAL with EMPTY response text still appends its
    /// exchange + confirm card. Before the fix `settle()` appended only when `!responseText.isEmpty`, so this
    /// card was dropped and the user saw a silent stall.
    func testContinuation_proposalOnlyEmptyText_stillAppendsItsCard() async throws {
        let ctx = try makeContext()
        let provider = QueueProvider()
        let (m, exID, cardID, active) = try await copyToLastSetConfirmPoint(ctx, provider)
        let threadBefore = m.thread.count

        // The FINISH continuation: the model proposes finish_session (records a card) but emits NO prose on the
        // follow-up send — a genuine proposal-only, empty-text continuation.
        provider.scripts = [[finishEvent(session: active), .completed],  // send 1: tool call → bails to a card
                            [.completed]]                                // send 2: no text
        m.confirmWrite(exID, cardID)                                     // advances pointer to end, fires FINISH continuation
        await wait { m.thread.count > threadBefore }

        let cont = try XCTUnwrap(m.thread.last)
        XCTAssertTrue(cont.userText.isEmpty, "a continuation carries no user text")
        XCTAssertTrue(cont.answer.isEmpty, "this continuation produced no prose")
        XCTAssertTrue(cont.proposals.contains { $0.command == .finishSession },
                      "the proposal-bearing continuation appended its confirm card despite empty text (Mode-1 fix)")
        XCTAssertEqual(m.thread.count, threadBefore + 1, "exactly one exchange was appended")
    }

    // MARK: - No double-render — a continuation WITH text AND a proposal appends exactly ONE exchange

    func testContinuation_textAndProposal_appendsExactlyOneExchange() async throws {
        let ctx = try makeContext()
        let provider = QueueProvider()
        let (m, exID, cardID, active) = try await copyToLastSetConfirmPoint(ctx, provider)
        let threadBefore = m.thread.count

        provider.scripts = [[finishEvent(session: active), .completed],
                            [.textDelta("finishing up your copy"), .completed]]   // send 2: text this time
        m.confirmWrite(exID, cardID)
        await wait { m.thread.count > threadBefore }

        XCTAssertEqual(m.thread.count, threadBefore + 1, "text + a card still append exactly ONE exchange, not two")
        let cont = try XCTUnwrap(m.thread.last)
        XCTAssertEqual(cont.answer, "finishing up your copy", "its text renders")
        XCTAssertTrue(cont.proposals.contains { $0.command == .finishSession }, "and its card is on the same exchange")
    }

    // MARK: - No text-only regression — a continuation with text and NO proposal still renders its text

    func testContinuation_textOnly_stillRendersItsText() async throws {
        let ctx = try makeContext()
        let provider = QueueProvider()
        let (m, exID, cardID, _) = try await copyToLastSetConfirmPoint(ctx, provider)
        let threadBefore = m.thread.count

        provider.scripts = [[.textDelta("your copy is complete"), .completed]]   // text, no tool call
        m.confirmWrite(exID, cardID)
        await wait { m.thread.count > threadBefore }

        XCTAssertEqual(m.thread.count, threadBefore + 1, "a text-only continuation appends its exchange as before")
        let cont = try XCTUnwrap(m.thread.last)
        XCTAssertEqual(cont.answer, "your copy is complete")
        XCTAssertTrue(cont.proposals.isEmpty, "no card, just the text")
    }

    // MARK: - Copy-finish fixes (2026-09-30) — past-the-end nudge + the cap never drops a finish

    /// THE DEVICE DEAD-END: past the last target, a finish continuation that produces NEITHER text NOR a proposal
    /// used to show nothing (the resume-line required copyPointer < count). It now pauses visibly, with the
    /// "Continue copy" button, whose signal hands the FINISH step. RECONCILED (Slice 2, 2026-10-04): the line was
    /// "Copy paused — say “continue” to finish the workout."; it is now "Copy paused." plus the button, and the
    /// finish wording moved into the button's signal (asserted below). PLANT: gate the paused state on
    /// `copyPointer < copyLedger.count` → RED (no line, no button past the end).
    func testCopy_pastEnd_emptyContinuation_nudgesToFinish() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, exID, cardID, _) = try await copyToLastSetConfirmPoint(ctx, provider)
        provider.scripts = [[.completed]]   // the finish continuation produces NOTHING — no text, no tool call
        m.confirmWrite(exID, cardID)        // pointer → 1 == count; fires the finish continuation
        await wait { m.showsCopyPausedLine }   // Slice 3: the paused line is derived (was: `m.reason != nil`)
        XCTAssertTrue(m.isCopyActive, "the ledger is not cleared until finish is confirmed")
        XCTAssertEqual(m.copyPointer, m.copyLedger.count, "past the last target")
        // RECONCILED (Slice 3, D3): "Copy paused." is DERIVED from state (`showsCopyPausedLine`), no longer written
        // into `reason` — so `reason` is nil and the line shows on its own.
        XCTAssertTrue(m.showsCopyPausedLine, "a produced-nothing finish continuation pauses visibly (previously: nothing)")
        XCTAssertNil(m.reason, "no error → no reason; the paused line stands ALONE (Slice 1, E5)")
        XCTAssertNil(m.reasonFollowUp)
        XCTAssertEqual(m.phase, .completed, "an empty continuation did not fail")
        XCTAssertTrue(m.showsContinueCopyButton, "the Continue copy button resumes it")
        let resume = m.copyResumeSignal()
        XCTAssertTrue(resume.contains("all 1 source sets are now logged"), "past the end the resume hands FINISH — got \(resume)")
        XCTAssertTrue(resume.contains("CALLING the finish_session tool"), "…by calling finish_session")
    }

    // MARK: - A FAILED continuation during a copy is not disguised as a pause (Slice 1, E5) — PLANT-AND-CATCH

    /// An out-of-credit failure, produced by the REAL HTTP classifier (429 + an insufficient_quota body).
    private func outOfCreditError() -> Error {
        OpenAIResponsesProvider.mapStatus(
            429, body: #"{"error":{"type":"insufficient_quota","code":"insufficient_quota","message":"x"}}"#)
    }

    /// A continuation that FAILS mid-copy shows the ERROR first and the resume line AFTER it — before Slice 1 the
    /// resume line OVERWROTE the reason, so the failure read as an ordinary pause. PLANT: restore the old
    /// `reason = resume` for a failed turn → RED (the error is hidden).
    func testCopy_failedContinuation_showsTheError_thenTheResumeLine() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, exID, cardID, _) = try await copyToLastSetConfirmPoint(ctx, provider)
        provider.scripts = [[]]                       // nothing streamed…
        provider.failNextWith = outOfCreditError()    // …then the account is empty
        m.confirmWrite(exID, cardID)                  // fires the FINISH continuation
        await wait { m.phase == .failed }

        XCTAssertEqual(m.phase, .failed)
        XCTAssertEqual(m.reason, "Coach can't answer right now — the AI service account is out of credit.",
                       "the error is shown FIRST")
        // RECONCILED (Slice 3, D3): the paused line is derived and rendered AFTER the reason lines, so the error
        // still reads first; it is no longer written into `reasonFollowUp`.
        XCTAssertNil(m.reasonFollowUp, "the paused line is no longer a follow-up string")
        XCTAssertTrue(m.showsCopyPausedLine, "then the paused line (rendered after the error)")
        XCTAssertTrue(m.showsContinueCopyButton, "the Continue copy button follows the error")
    }

    /// THE DEVICE SHAPE: the continuation streamed its text ("Done — …"), THEN failed. The text joins the thread,
    /// and the error and the resume line still both show. PLANT: gate the resume follow-up on empty text → RED.
    func testCopy_failedContinuationAfterText_keepsTheText_andShowsErrorThenResume() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, exID, cardID, _) = try await copyToLastSetConfirmPoint(ctx, provider)
        let threadBefore = m.thread.count
        provider.scripts = [[.textDelta("Done — that set is logged.")]]
        provider.failNextWith = outOfCreditError()
        m.confirmWrite(exID, cardID)
        await wait { m.phase == .failed }

        XCTAssertEqual(m.thread.count, threadBefore + 1, "the streamed text is kept in the thread")
        XCTAssertEqual(m.thread.last?.answer, "Done — that set is logged.")
        XCTAssertEqual(m.reason, "Coach can't answer right now — the AI service account is out of credit.")
        XCTAssertNil(m.reasonFollowUp, "Slice 3: the paused line is derived, not a follow-up string")
        XCTAssertTrue(m.showsCopyPausedLine, "the paused line follows the error")
        XCTAssertTrue(m.showsContinueCopyButton, "the Continue copy button follows the error")
    }

    /// THE CAP HAZARD: a finish continuation that over-proposes [log_set, finish_session] must keep the FINISH, not
    /// the stray set (past the end the signal says do NOT log another set). PLANT: revert cappedCopyProposals to
    /// `[proposals[0]]` → RED (the stray set survives, the finish is dropped).
    func testCap_keepsFinishSession_overAStraySet() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, exID, cardID, active) = try await copyToLastSetConfirmPoint(ctx, provider)
        let before = m.thread.count
        provider.scripts = [[logSetEvent(session: active, target: m.copyLedger[0]), finishEvent(session: active), .completed],
                            [.completed]]
        m.confirmWrite(exID, cardID)
        await wait { m.thread.count > before }
        let props = try XCTUnwrap(m.thread.last).proposals
        XCTAssertEqual(props.count, 1, "capped to one")
        XCTAssertEqual(props.first?.command, .finishSession, "the finish survives; a terminal action is never dropped for a set")
    }

    /// HARD INVARIANT (pin the existing correct behaviour so the finish-preference rule does not break it): a LONE
    /// finish_session in a copy continuation survives cap AND validation unchanged, uncorrected.
    func testCap_loneFinishSession_survivesUnchanged() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, exID, cardID, active) = try await copyToLastSetConfirmPoint(ctx, provider)
        let before = m.thread.count
        provider.scripts = [[finishEvent(session: active), .completed], [.completed]]
        m.confirmWrite(exID, cardID)
        await wait { m.thread.count > before }
        let props = try XCTUnwrap(m.thread.last).proposals
        XCTAssertEqual(props.count, 1, "the lone finish survives")
        XCTAssertEqual(props.first?.command, .finishSession)
        XCTAssertNil(props.first?.correctionNote, "a finish is never validated/corrected against a set target")
        XCTAssertEqual(m.copyDroppedLastTurn, 0, "nothing dropped for a single proposal")
    }

    // MARK: - Mode 2 (STRING proof only) — the copy signal owns copy-turn behavior

    /// The copy signal asserts the ledger is authoritative and forbids ambient re-derivation + asking the user.
    /// STRING-level only: this proves the note SAYS the right thing, NOT that the model obeys it (device proof).
    func testCopySignal_assertsLedgerAuthority_forbidsAmbientAndAsking() async throws {
        let ctx = try makeContext()
        let source = try seedMultiGripSource(ctx)
        let provider = QueueProvider()
        let start = startProposal(source: source)
        let m = model(ctx, provider, start: start)
        m.confirmWrite(m.thread.last!.id, start.id)     // build the ledger (pointer 0 = wide-grip warmup)

        let signal = m.continuationSignal(forConfirmed: start)
        XCTAssertTrue(signal.contains("COPYING A WORKOUT"), "copy-aware signal")
        XCTAssertTrue(signal.contains("variationKey=pull_up|grip_direction=overhand|grip_width=wide"), "names the exact next target")
        XCTAssertTrue(signal.contains("Do NOT consult the ACTIVE WORKOUT SESSION context"),
                      "forbids re-deriving the next copy step from ambient (Mode-2 fix)")
        XCTAssertTrue(signal.contains("Do NOT ask the user what the next set is"),
                      "forbids asking the user which set is next")
        XCTAssertTrue(signal.contains("single source of truth"), "states the note is authoritative for a copy")
    }

    // MARK: - coach-scope-12 (2026-09-29): the multi-step rule lives in the SIGNAL, not the base prompt

    /// A NON-copy continuation signal carries the multi-step rule that used to live in the base prompt — so nothing
    /// is lost when the base-prompt paragraph is removed. PLANT: revert the non-copy branch wording → RED.
    func testNonCopyContinuationSignal_carriesMultiStepRule() throws {
        let ctx = try makeContext()
        let m = model(ctx, QueueProvider(), start: startProposal(source: nil))   // no source → no ledger built
        XCTAssertFalse(m.isCopyActive, "no copy in flight → the non-copy branch")
        let p = WriteProposal(command: .logSet,
                              payload: .logSet(LogSetArgs(sessionID: UUID().uuidString, exerciseID: "dip",
                                                          variationKey: "dip", reps: 5, rir: nil, setKind: "working", loadKg: 0)),
                              summary: "Log Dip: BW × 5")
        let sig = m.continuationSignal(forConfirmed: p)
        XCTAssertTrue(sig.contains("ONE step at a time"), "carries the one-step rule — got \(sig)")
        XCTAssertTrue(sig.contains("propose ONLY the immediate next step"), "propose only the next step")
        XCTAssertTrue(sig.contains("never more than one step at once"), "explicit no-batching guard preserved")
        XCTAssertTrue(sig.contains("never starting a new workout while one is active"), "no-new-workout guard preserved")
    }

    /// A COPY continuation signal carries the one-step rule via its directive wording.
    func testCopyContinuationSignal_carriesOneStepRule() throws {
        let ctx = try makeContext()
        let source = try seedMultiGripSource(ctx)
        let start = startProposal(source: source)
        let m = model(ctx, QueueProvider(), start: start)
        m.confirmWrite(m.thread.last!.id, start.id)   // builds the ledger synchronously → isCopyActive
        XCTAssertTrue(m.isCopyActive, "copy in flight → the copy branch")
        let sig = m.continuationSignal(forConfirmed: start)
        XCTAssertTrue(sig.contains("Propose ONLY this one set now"), "one set at a time — got \(sig)")
        XCTAssertTrue(sig.contains("EXACTLY ONCE this turn"), "one tool call per turn")
    }

    // MARK: - Fix 1 trust guard (STRING) — a copy is faithful-only; the model must not claim an override

    /// The copy signal states that CHANGING a source set is unsupported AND forbids claiming a change; since Slice 3 it
    /// also says an EXTRA set is supported (logged outside the copy) and that skipping happens only through the Skip
    /// button. RENAMED (Slice 3, 2026-10-04) from `testCopySignal_statesOverridesUnsupported_andDoNotClaim`: its
    /// premise — "skipping or adding a set is not supported" — became false with Slice 2. STRING-level only — whether
    /// the MODEL declines a change honestly and logs extras correctly is the Tier-2 device proof, not a unit test.
    func testCopySignal_statesChangingASourceSetUnsupported_extrasLoggedOutsideTheCopy() async throws {
        let ctx = try makeContext()
        let source = try seedMultiGripSource(ctx)
        let provider = QueueProvider()
        let start = startProposal(source: source)
        let m = model(ctx, provider, start: start)
        m.confirmWrite(m.thread.last!.id, start.id)

        let signal = m.continuationSignal(forConfirmed: start)
        XCTAssertTrue(signal.contains("reproduces the source workout set-for-set"),
                      "states a copy is a faithful reproduction")
        XCTAssertTrue(signal.contains("CHANGING a source set as it is copied (a different RIR, load, reps, set-type or variation) is NOT supported"),
                      "states changing a source set is not supported during a copy")
        XCTAssertTrue(signal.contains("do NOT claim such a change was made"),
                      "forbids claiming an unapplied change (the device trust bug)")
        XCTAssertTrue(signal.contains("An EXTRA set the user asks for IS supported: log it as an extra — it is saved outside the copy, and the copy stays where it is."),
                      "an extra set is supported and stays outside the copy (Slice 3)")
        XCTAssertTrue(signal.contains("Skipping a source set happens ONLY through the \"Skip this set\" button"),
                      "skipping only via the button (Slice 3)")
        XCTAssertFalse(signal.contains("skipping or adding a set"), "the out-of-date wording is gone")
        // RECONCILED (coach-edit-finished-workout slice 5, decision 12; C19 amended 2026-12-01): a finished workout
        // can now be edited through a dated Coach card, so the post-finish offer is no longer false — the old
        // prohibition is gone and the signal says the change may be made once the copied workout is finished.
        XCTAssertFalse(signal.contains("do NOT offer to apply one after finishing"),
                       "the old post-finish prohibition is gone")
        XCTAssertFalse(signal.contains("a finished workout can't be edited"),
                       "the signal no longer claims a finished workout can't be edited")
        XCTAssertTrue(signal.contains("you MAY add that the set can be changed once the copied workout is finished"),
                      "the signal says the set can be changed once the copied workout is finished")
        // coach-scope note-fix (2026-09-30): the guard now NARROWS to per-set and states a session note IS supported.
        XCTAssertTrue(signal.contains("SESSION-LEVEL note") && signal.contains("IS supported"),
                      "a session-level finish note is explicitly supported on a copy (not a per-set change)")
    }

    /// The start_session tool DESCRIPTION carries the same guard — it is present from the FIRST turn (before any
    /// copy is active / any continuation signal exists), which is where the false promise was made on device.
    /// RENAMED (Slice 3, 2026-10-04) from `testStartSessionDescription_statesCopyIsFaithfulOnly_noOverrides`: an extra
    /// set IS now supported (outside the copy) and skipping exists (the button), so "no adding/skipping" was false.
    func testStartSessionDescription_sourceSetsUnchangeable_extrasAllowed_skipViaButton() throws {
        let ctx = try makeContext()
        let exec = WriteToolExecutor(context: ctx, sink: WriteProposalSink(),
                                     displayUnitProvider: FixedDisplayUnitProvider("kg"))
        let startSchema = try XCTUnwrap(exec.schemas.first { $0.name == "start_session" },
                                        "start_session schema is present")
        XCTAssertTrue(startSchema.description.contains("reproduces the source workout set-for-set"),
                      "the tool description states a copy is faithful — reaches the first copy turn")
        XCTAssertTrue(startSchema.description.contains("CHANGING a source set as it is copied (a different RIR, load, reps, set-type or variation) is NOT supported"),
                      "states changing a source set is unsupported during a copy")
        XCTAssertTrue(startSchema.description.contains("An EXTRA set the user asks for IS supported: log it as an extra — it is saved outside the copy, and the copy stays where it is."),
                      "an extra set is supported (Slice 3)")
        XCTAssertTrue(startSchema.description.contains("Skipping a source set happens ONLY through the \"Skip this set\" button"),
                      "skipping only via the button (Slice 3)")
        XCTAssertFalse(startSchema.description.contains("skipping/adding a set"), "the out-of-date wording is gone")
        XCTAssertTrue(startSchema.description.contains("do NOT claim it was applied"),
                      "forbids claiming the change before the copy even starts")
        // coach-scope note-fix (2026-09-30): turn-1 description also states a session finish note IS supported,
        // so the model can agree to "copy and finish with my note" without the premature over-refusal.
        XCTAssertTrue(startSchema.description.contains("SESSION-LEVEL note") && startSchema.description.contains("IS supported"),
                      "the turn-1 description states a session finish note is supported on a copy")
    }

    // MARK: - (d) Copy start summary — grouping PINNED to the ledger (card and ledger cannot diverge)

    /// PLANT-AND-CATCH: the copy start summary's grouped counts match the ledger `buildCopyLedger` produces
    /// from the SAME source (same fetch, immutable source). For each (variationKey, setKind) group in the
    /// CONFIRMED ledger, the summary states "<count> × <label>[ warmup]". Break the summary's grouping (or
    /// the warmup split, or the count) → RED against the ledger.
    func testCopyStartSummary_groupingMatchesLedger() async throws {
        let ctx = try makeContext()
        // Own source with REAL catalog keys (grip_width / grip_direction) so the grouping labels are meaningful.
        // They are in CATALOG order, not the canonical sorted order — so this also proves the start card groups on
        // the same TIDIED key the ledger holds (Issue 1 step 1), keeping card and ledger consistent by construction.
        let src = WorkoutSession(dayKey: "2026-09-19", status: "finished")
        ctx.insert(src)
        func add(_ vk: String, _ order: Int, _ kind: String) {
            ctx.insert(WorkoutSet(sessionID: src.id, exerciseID: "pull_up", variationKey: vk,
                                  externalLoadKg: 0, reps: 6, rir: nil, orderIndex: order, setKind: kind, loadMode: "bodyweight"))
        }
        add("pull_up|grip_width=wide|grip_direction=overhand", 0, "warmup")
        add("pull_up|grip_width=wide|grip_direction=overhand", 1, "working")
        add("pull_up|grip_width=narrow|grip_direction=underhand", 2, "working")
        try ctx.save()
        let source = src.id
        let provider = QueueProvider()
        let start = startProposal(source: source)
        let m = model(ctx, provider, start: start)
        m.confirmWrite(m.thread.last!.id, start.id)     // buildCopyLedger runs → m.copyLedger populated

        let summary = ConfirmedAgentWrite.summaryForCopyStart(sourceID: source.uuidString, in: ctx)

        XCTAssertFalse(m.copyLedger.isEmpty, "sanity: the ledger was built on the start-with-source confirm")
        var counts: [String: Int] = [:]
        var meta: [String: (exerciseID: String, variationKey: String, isWarmup: Bool)] = [:]
        for t in m.copyLedger {
            let key = "\(t.variationKey)#\(t.setKind)"
            counts[key, default: 0] += 1
            meta[key] = (t.exerciseID, t.variationKey, t.setKind == "warmup")
        }
        for (key, count) in counts {
            let m0 = meta[key]!
            let label = VariationFormatting.entryLabel(exerciseID: m0.exerciseID, variationKey: m0.variationKey)
            let expected = "\(count) × \(label)\(m0.isWarmup ? " warmup" : "")"
            XCTAssertTrue(summary.contains(expected),
                          "summary must contain the ledger group '\(expected)' — got \(summary)")
        }
    }

    // MARK: - Layer placement (STRING) — the multi-step rule lives in the SIGNALS now (coach-scope-12), not the
    //          base prompt; the ambient-default vs copy-override CONTRAST is asserted on the signals themselves.

    /// RENAMED from testBasePrompt_keepsAmbientDefault_andAddsCopyNoteException (2026-09-29): the continuation rule
    /// moved out of the base prompt into the signals, so the ambient-default (non-copy) and the exact-values
    /// override (copy) are now asserted on the SIGNALS. The two base-prompt lines this test also guarded — the
    /// ambient-state-source line and the ask-when-ambiguous line — were NOT moved and are still pinned here.
    func testSignals_nonCopyDerivesFromAmbient_copyOverridesWithExactValues() throws {
        let ctx = try makeContext()
        // NON-COPY continuation default: still derives the next step from the ACTIVE WORKOUT SESSION context.
        let mNonCopy = model(ctx, QueueProvider(), start: startProposal(source: nil))   // no source → no ledger
        XCTAssertFalse(mNonCopy.isCopyActive, "no copy in flight → the non-copy branch")
        let p = WriteProposal(command: .logSet,
                              payload: .logSet(LogSetArgs(sessionID: UUID().uuidString, exerciseID: "dip",
                                                          variationKey: "dip", reps: 5, rir: nil, setKind: "working", loadKg: 0)),
                              summary: "Log Dip: BW × 5")
        XCTAssertTrue(mNonCopy.continuationSignal(forConfirmed: p).contains("ACTIVE WORKOUT SESSION context"),
                      "the non-copy continuation still derives the next step from ambient")
        // COPY continuation exception: overrides ambient with the exact next values, forbidding re-derive + asking.
        let src = try seedMultiGripSource(ctx)
        let start = startProposal(source: src)
        let mCopy = model(ctx, QueueProvider(), start: start)
        mCopy.confirmWrite(mCopy.thread.last!.id, start.id)   // builds the ledger → isCopyActive
        XCTAssertTrue(mCopy.isCopyActive, "copy in flight → the copy branch")
        let copySig = mCopy.continuationSignal(forConfirmed: start)
        XCTAssertTrue(copySig.contains("single source of truth"),
                      "a copy OVERRIDES ambient — the note is authoritative")
        XCTAssertTrue(copySig.contains("Do NOT ask the user what the next set is"),
                      "the exact-values exception forbids asking the user what comes next")
        // The base-prompt lines that were NOT moved still stand (no blast radius).
        let t = CoachSystemPrompt.text
        XCTAssertTrue(t.contains("which IS a valid, current source for this workout's ids and state"),
                      "the ambient-state-source line is untouched")
        XCTAssertTrue(t.contains("ask which one the user means"), "the ask-when-ambiguous line is untouched")
    }

    // Version coverage lives in AgentLayeringTests.testPromptVersion_isCoachScope12 (exact) and
    // AgentLoopBoundsTests (the "coach-scope-" prefix); the old testPromptVersion_isCoachScope11_andKeepsPrefix
    // was removed 2026-09-29 as a stale duplicate.
}
