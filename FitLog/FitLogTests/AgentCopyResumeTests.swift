import XCTest
import SwiftData
@testable import FitLog

/// Slice 2 (2026-10-04, coach.md LOCKED #13) — the copy "continue" path.
///
/// PART 1 — the copy advances ONLY on its target: since follow-up (y) a confirmed `log_set` moves `copyPointer` only
/// when it is the card TIED to that set (a typed card is tied when it MATCHES the target captured for its turn — the
/// same comparison copy-target validation uses). Any other set confirmed during a copy is SAVED as asked, but the
/// pointer stays — so the copy can never skip a source set. The tie itself is covered by `AgentCopyTieTests`.
/// PART 2 — the "Continue copy" button: a paused copy resumes through a REAL continuation whose signal hands Coach the
/// exact next target (or the finish step), shown only while a copy is active + paused, idle, with no card pending.
///
/// NO live network (LOCKED #5) — a queue-scripted, request-recording provider throughout.
/// CODE-LEVEL tests (plant-and-catch targets) are marked PLANT; the one STRING-level test (the resume signal's
/// opening words) is marked STRING.
@MainActor
final class AgentCopyResumeTests: XCTestCase {

    // MARK: - Harness

    @MainActor final class QueueProvider: LLMProvider {
        var scripts: [[LLMEvent]] = []
        /// When true, the NEXT send streams nothing and hangs (a turn that stays `running`); consumed.
        var stallNext = false
        private(set) var requests: [LLMRequest] = []
        var sendCount: Int { requests.count }
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            if stallNext {
                stallNext = false
                return AsyncThrowingStream<LLMEvent, Error> { c in
                    let t = Task { try? await Task.sleep(nanoseconds: 60_000_000_000); c.finish() }
                    c.onTermination = { _ in t.cancel() }
                }
            }
            let events = scripts.isEmpty ? [LLMEvent.textDelta("ok"), .completed] : scripts.removeFirst()
            return AsyncThrowingStream<LLMEvent, Error> { c in
                let t = Task { for e in events { c.yield(e) }; c.finish() }
                c.onTermination = { _ in t.cancel() }
            }
        }
    }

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
    private func activeSessionID(_ ctx: ModelContext) throws -> UUID {
        try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "active" })).first).id
    }
    private func setsIn(_ ctx: ModelContext, _ session: UUID) throws -> [WorkoutSet] {
        try ctx.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.sessionID == session }))
    }
    private func startProposal(source: UUID) -> WriteProposal {
        WriteProposal(command: .startSession,
                      payload: .startSession(StartSessionArgs(sourceSessionID: source.uuidString)),
                      summary: "Start workout")
    }
    private func logSetJSON(session: UUID, exerciseID: String, variationKey: String, reps: Int,
                            setKind: String, loadKg: Double?, rir: Int?) -> LLMEvent {
        var obj: [String: Any] = ["sessionId": session.uuidString, "exerciseId": exerciseID,
                                  "variationKey": variationKey, "reps": reps, "setKind": setKind]
        if let l = loadKg { obj["loadKg"] = l }
        if let r = rir { obj["rir"] = r }
        let data = try! JSONSerialization.data(withJSONObject: obj)
        return .toolCall(id: "c-\(UUID().uuidString.prefix(4))", name: "log_set",
                         argumentsJSON: String(data: data, encoding: .utf8)!)
    }
    private func target(_ t: CoachModel.CopyTarget, session: UUID, reps: Int? = nil) -> LLMEvent {
        logSetJSON(session: session, exerciseID: t.exerciseID, variationKey: t.variationKey, reps: reps ?? t.reps,
                   setKind: t.setKind, loadKg: t.loadKg, rir: t.rir)
    }
    /// The LAST message of a request — for a continuation, the system signal (it is never a user message).
    private func lastText(_ r: LLMRequest?) -> String {
        guard let m = r?.messages.last, case .text(_, let c) = m.kind else { return "" }
        return c
    }

    /// A 2-set FINISHED source: set 1 = bench WORKING 60 kg × 5 RIR 2; set 2 = dip WARMUP bodyweight × 7, no RIR.
    private func seedTwoSetSource(_ ctx: ModelContext) throws -> UUID {
        let s = WorkoutSession(dayKey: "2026-09-19", status: "finished")
        ctx.insert(s)
        ctx.insert(WorkoutSet(sessionID: s.id, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell",
                              externalLoadKg: 60, reps: 5, rir: 2, orderIndex: 0, setKind: "working", loadMode: "external"))
        ctx.insert(WorkoutSet(sessionID: s.id, exerciseID: "dip", variationKey: "dip",
                              externalLoadKg: 0, reps: 7, rir: nil, orderIndex: 1, setKind: "warmup", loadMode: "bodyweight"))
        try ctx.save()
        return s.id
    }

    /// Start the copy (ledger [2]), then a USER turn proposes set 1 faithfully; returns BEFORE that card is confirmed.
    private func copyWithSetOneCard(_ ctx: ModelContext, _ provider: QueueProvider)
        async throws -> (model: CoachModel, exchangeID: UUID, cardID: UUID, active: UUID) {
        let source = try seedTwoSetSource(ctx)
        let start = startProposal(source: source)
        let m = CoachModel(context: ctx, consent: granted(), makeProvider: { provider },
                           phase: .completed, answer: "ok", question: "copy my last workout", pendingWrites: [start])
        m.confirmWrite(m.thread.last!.id, start.id)          // builds the ledger; its continuation answers "ok"
        await wait { m.phase == .completed }
        let active = try activeSessionID(ctx)
        provider.scripts = [[target(m.copyLedger[0], session: active), .completed], [.textDelta("ready"), .completed]]
        m.input = "log set one"; m.sendTapped()
        await wait { m.thread.last?.proposals.contains { $0.command == .logSet && $0.state == .pending } ?? false }
        let ex = try XCTUnwrap(m.thread.last)
        let card = try XCTUnwrap(ex.proposals.first { $0.command == .logSet })
        return (m, ex.id, card.id, active)
    }

    /// Confirm set 1 (pointer 0 → 1); its continuation produces NOTHING → the copy is PAUSED mid-copy.
    private func pausedAtSetTwo(_ ctx: ModelContext, _ provider: QueueProvider)
        async throws -> (model: CoachModel, active: UUID) {
        let (m, exID, cardID, active) = try await copyWithSetOneCard(ctx, provider)
        provider.scripts = [[.completed]]
        m.confirmWrite(exID, cardID)
        await wait { m.showsCopyPausedLine }
        XCTAssertEqual(m.copyPointer, 1, "precondition: set 1 logged")
        XCTAssertTrue(m.showsContinueCopyButton, "precondition: paused with the button showing")
        return (m, active)
    }

    // MARK: - PART 1 — the pure match rule (PLANT targets)

    private func ledgerTarget(exerciseID: String = "dip", variationKey: String = "dip", setKind: String = "warmup",
                              reps: Int = 7, rir: Int? = nil, loadKg: Double? = 0,
                              resolvable: Bool = true) -> CoachModel.CopyTarget {
        CoachModel.CopyTarget(exerciseID: exerciseID, variationKey: variationKey, setKind: setKind, reps: reps,
                              rir: rir, loadKg: loadKg, resolvable: resolvable,
                              unresolvableReason: resolvable ? nil : "can't be copied")
    }
    private func args(exerciseID: String = "dip", variationKey: String = "dip", setKind: String = "warmup",
                      reps: Int = 7, rir: Int? = nil, loadKg: Double? = 0) -> LogSetArgs {
        LogSetArgs(sessionID: UUID().uuidString, exerciseID: exerciseID, variationKey: variationKey,
                   reps: reps, rir: rir, setKind: setKind, loadKg: loadKg)
    }

    /// A set identical to its target fulfils it — including load nil vs 0 (both = bodyweight).
    func testFulfils_matchingSet_true_andLoadNilEqualsZero() {
        XCTAssertTrue(CoachModel.confirmedSetFulfils(args(), ledgerTarget()))
        XCTAssertTrue(CoachModel.confirmedSetFulfils(args(loadKg: nil), ledgerTarget(loadKg: 0)), "nil load == 0 load")
        XCTAssertTrue(CoachModel.confirmedSetFulfils(
            args(exerciseID: "bench_press", variationKey: "bench_press|angle=flat|equipment=barbell", setKind: "working",
                 reps: 5, rir: 2, loadKg: 60.0),
            ledgerTarget(exerciseID: "bench_press", variationKey: "bench_press|angle=flat|equipment=barbell",
                         setKind: "working", reps: 5, rir: 2, loadKg: 60)))
    }

    /// EVERY compared field, varied one at a time, breaks the match. PLANT: drop any one field from the comparison
    /// (in `correctedCopyArgs`, which `confirmedSetFulfils` uses) → RED on that field's line.
    func testFulfils_eachFieldDiffering_false() {
        let t = ledgerTarget(exerciseID: "pull_up", variationKey: "pull_up|grip_direction=overhand|grip_width=wide",
                             setKind: "working", reps: 8, rir: 1, loadKg: 10)
        let base = args(exerciseID: "pull_up", variationKey: "pull_up|grip_direction=overhand|grip_width=wide",
                        setKind: "working", reps: 8, rir: 1, loadKg: 10)
        XCTAssertTrue(CoachModel.confirmedSetFulfils(base, t), "sanity: the unvaried set matches")
        let cases: [(String, LogSetArgs)] = [
            ("exercise", args(exerciseID: "dip", variationKey: base.variationKey, setKind: "working", reps: 8, rir: 1, loadKg: 10)),
            ("variation", args(exerciseID: "pull_up", variationKey: "pull_up|grip_direction=overhand|grip_width=narrow",
                               setKind: "working", reps: 8, rir: 1, loadKg: 10)),
            ("set kind", args(exerciseID: "pull_up", variationKey: base.variationKey, setKind: "warmup", reps: 8, rir: 1, loadKg: 10)),
            ("reps", args(exerciseID: "pull_up", variationKey: base.variationKey, setKind: "working", reps: 9, rir: 1, loadKg: 10)),
            ("rir value", args(exerciseID: "pull_up", variationKey: base.variationKey, setKind: "working", reps: 8, rir: 2, loadKg: 10)),
            ("rir nil vs set", args(exerciseID: "pull_up", variationKey: base.variationKey, setKind: "working", reps: 8, rir: nil, loadKg: 10)),
            ("load", args(exerciseID: "pull_up", variationKey: base.variationKey, setKind: "working", reps: 8, rir: 1, loadKg: 12.5)),
        ]
        for (field, a) in cases {
            XCTAssertFalse(CoachModel.confirmedSetFulfils(a, t), "a different \(field) must NOT fulfil the target")
        }
        // RIR nil vs 0 is exact: 0 = to failure, nil = none recorded.
        XCTAssertFalse(CoachModel.confirmedSetFulfils(args(rir: 0), ledgerTarget(rir: nil)), "rir 0 ≠ no RIR")
    }

    /// An UNRESOLVABLE target is never fulfilled (D9), even by a set with the same fields — that would be a
    /// substitute. PLANT: drop the `target.resolvable` check → RED.
    func testFulfils_unresolvableTarget_neverFulfilled() {
        XCTAssertFalse(CoachModel.confirmedSetFulfils(args(), ledgerTarget(resolvable: false)))
    }

    // MARK: - PART 1 — through confirmWrite (PLANT targets)

    /// A MATCHING set confirmed on a USER turn advances the pointer (as before). PLANT: never advance → RED.
    func testConfirm_matchingUserTurnSet_advancesThePointer() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, exID, cardID, _) = try await copyWithSetOneCard(ctx, provider)
        XCTAssertEqual(m.copyPointer, 0)
        provider.scripts = [[.completed]]
        m.confirmWrite(exID, cardID)
        XCTAssertEqual(m.copyPointer, 1, "a set that matches its target advances the copy")
    }

    /// THE BUG: during a copy the user asks for a DIFFERENT set on their own turn. It is SAVED (the user asked for
    /// it, and user turns are never validated or corrected), but the pointer does NOT move — and the continuation that
    /// fires re-proposes the SAME target, so the copy cannot skip it. PLANT: restore the unconditional
    /// `copyPointer += 1` → RED.
    func testConfirm_nonMatchingUserTurnSet_isSaved_pointerStays_andTheSameTargetIsReProposed() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await pausedAtSetTwo(ctx, provider)          // pointer 1 → target: dip warmup × 7
        let before = try setsIn(ctx, active).count
        // The user's own turn: "log a bench set of 60 × 8" — NOT the copy's next target.
        provider.scripts = [[logSetJSON(session: active, exerciseID: "bench_press",
                                        variationKey: "bench_press|angle=flat|equipment=barbell",
                                        reps: 8, setKind: "working", loadKg: 60, rir: nil), .completed],
                            [.textDelta("ready"), .completed]]
        m.input = "log a bench set of 60 x 8"; m.sendTapped()
        await wait { m.thread.last?.proposals.contains { $0.command == .logSet && $0.state == .pending } ?? false }
        let ex = try XCTUnwrap(m.thread.last)
        let card = try XCTUnwrap(ex.proposals.first { $0.command == .logSet })
        XCTAssertNil(card.correctionNote, "a user-turn set is NOT corrected to the ledger")
        let sentBefore = provider.sendCount
        provider.scripts = [[.completed]]
        m.confirmWrite(ex.id, card.id)

        XCTAssertEqual(try setsIn(ctx, active).count, before + 1, "the user's set is saved")
        XCTAssertTrue(try setsIn(ctx, active).contains { $0.exerciseID == "bench_press" && $0.reps == 8 })
        XCTAssertEqual(m.copyPointer, 1, "the pointer stays on the target the user's set did not fulfil")
        await wait { provider.sendCount > sentBefore }
        let signal = lastText(provider.requests.last)
        XCTAssertTrue(signal.contains("set 2 of 2: exerciseId=dip, variationKey=dip, setKind=warmup, reps=7"),
                      "the continuation re-proposes the SAME target — got \(signal)")
    }

    /// A VALIDATED continuation set (the model diverged; settle corrected it to the ledger) still advances on
    /// confirm — the copy flows as before. PLANT: drop the copy tie from the rebuilt (corrected) proposal → RED
    /// (since follow-up y the copy advances because of the tie, so a correction that lost it would stall the copy).
    func testConfirm_correctedContinuationSet_stillAdvances() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, exID, cardID, active) = try await copyWithSetOneCard(ctx, provider)
        let t1 = m.copyLedger[1]
        let before = m.thread.count
        // Confirm set 1 → the continuation emits set 2 with rir 0 (diverges from the nil target) → corrected.
        provider.scripts = [[logSetJSON(session: active, exerciseID: t1.exerciseID, variationKey: t1.variationKey,
                                        reps: t1.reps, setKind: t1.setKind, loadKg: t1.loadKg, rir: 0), .completed],
                            [.completed]]
        m.confirmWrite(exID, cardID)
        await wait { m.thread.count > before }
        let cont = try XCTUnwrap(m.thread.last)
        let card = try XCTUnwrap(cont.proposals.first { $0.command == .logSet })
        XCTAssertNotNil(card.correctionNote, "precondition: the continuation's set was corrected")
        provider.scripts = [[.completed]]
        m.confirmWrite(cont.id, card.id)
        XCTAssertEqual(m.copyPointer, 2, "the corrected set fulfils its target and advances")
    }

    // MARK: - PART 2 — the Continue copy button (PLANT targets)

    /// Tapping the button starts a REAL continuation (a system signal, no user message, empty userText) that hands the
    /// EXACT next target. PLANT: start the button's run as a user turn, or with the generic (non-copy) signal → RED.
    func testButton_startsAContinuation_carryingTheExactNextTarget() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, _) = try await pausedAtSetTwo(ctx, provider)
        let sent = provider.sendCount
        provider.scripts = [[.completed]]
        m.continueCopyTapped()
        await wait { provider.sendCount > sent && m.phase != .running }

        XCTAssertEqual(provider.sendCount, sent + 1, "one continuation request")
        let req = try XCTUnwrap(provider.requests.last)
        guard case .text(let role, let signal) = try XCTUnwrap(req.messages.last).kind else { return XCTFail() }
        XCTAssertEqual(role, .system, "a continuation — never a fabricated user message")
        XCTAssertTrue(signal.contains("set 2 of 2: exerciseId=dip, variationKey=dip, setKind=warmup, reps=7, loadKg=0, rir=none (no RIR recorded)."),
                      "the exact next target — got \(signal)")
        let turns = try ctx.fetch(FetchDescriptor<AgentTurn>(sortBy: [SortDescriptor(\.createdAt, order: .forward)]))
        XCTAssertEqual(turns.last?.userText, "", "persisted as a continuation (empty userText)")
    }

    /// Past the last set, the button's continuation hands the FINISH step. PLANT: build the resume signal from the
    /// generic multi-step text → RED.
    func testButton_pastTheLastSet_handsTheFinishStep() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await pausedAtSetTwo(ctx, provider)
        // The user resumes; the continuation proposes set 2 faithfully; the user confirms it; that continuation
        // produces nothing → paused at the end.
        provider.scripts = [[target(m.copyLedger[1], session: active), .completed], [.completed]]
        m.continueCopyTapped()
        await wait { m.thread.last?.proposals.contains { $0.command == .logSet && $0.state == .pending } ?? false }
        let ex = try XCTUnwrap(m.thread.last)
        let card = try XCTUnwrap(ex.proposals.first { $0.command == .logSet })
        provider.scripts = [[.completed]]
        m.confirmWrite(ex.id, card.id)
        await wait { m.showsCopyPausedLine && m.phase != .running }
        XCTAssertEqual(m.copyPointer, 2, "every set is logged")
        XCTAssertTrue(m.showsContinueCopyButton)

        let sent = provider.sendCount
        provider.scripts = [[.completed]]
        m.continueCopyTapped()
        await wait { provider.sendCount > sent }
        let signal = lastText(provider.requests.last)
        XCTAssertTrue(signal.contains("all 2 source sets are now logged"), "the finish step — got \(signal)")
        XCTAssertTrue(signal.contains("CALLING the finish_session tool"))
    }

    /// No copy → no paused line and no button, even when a (non-copy) continuation produced nothing. PLANT (Slice 3):
    /// drop `isCopyActive` from `isCopyPausedState` → RED.
    func testButton_hiddenWithoutACopy() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let start = WriteProposal(command: .startSession, payload: .startSession(StartSessionArgs()), summary: "Start workout")
        let m = CoachModel(context: ctx, consent: granted(), makeProvider: { provider },
                           phase: .completed, answer: "ok", question: "start my workout", pendingWrites: [start])
        provider.scripts = [[.completed]]                    // the (non-copy) continuation produces nothing
        m.confirmWrite(m.thread.last!.id, start.id)
        XCTAssertEqual(m.phase, .running, "precondition: the confirm started a continuation")
        await wait { m.phase != .running }
        XCTAssertFalse(m.isCopyActive)
        XCTAssertFalse(m.showsCopyPausedLine, "no copy, no paused line")
        XCTAssertFalse(m.showsContinueCopyButton, "no copy, no button")
    }

    /// Hidden while a run is in progress. Since Slice 3 ONE guard holds this — `phase != .running` in the derived
    /// `isCopyPausedState` (the `copyPaused` flag that `beginRun` used to clear is gone). PLANT: drop it → RED.
    func testButton_hiddenWhileRunning() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, _) = try await pausedAtSetTwo(ctx, provider)
        provider.stallNext = true
        m.input = "how is it going?"; m.sendTapped()       // a user turn that stays running
        XCTAssertEqual(m.phase, .running)
        XCTAssertFalse(m.showsContinueCopyButton, "hidden while a turn runs")
        m.cancel()
    }

    /// RECONCILED + RENAMED (follow-up y, 2026-10-06) from `testButtons_aStaleCardOnAnOlderExchange_doesNotHideThem`,
    /// whose premise REVERSED: it asserted that card A — an older card for set 1, superseded when set 1 was re-offered
    /// as card B — was still PENDING after B was confirmed. That pending card was the HIGH bug: confirming it logged
    /// set 1 a second time. Card A is now retired with the out-of-date line the moment B attaches, and the buttons
    /// still show. The original coverage — a pending card on an OLDER exchange never hides the buttons — is kept,
    /// unweakened, by `testButtons_aStaleExtraCardOnAnOlderExchange_doesNotHideThem` below.
    func testButtons_aReOfferedSetRetiresTheOlderCard_andTheButtonsShow() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, exA, cardA, active) = try await copyWithSetOneCard(ctx, provider)   // card A for set 1
        // A second user turn proposes set 1 again → card B, which retires card A; confirming B advances and fires a
        // continuation that produces nothing → paused.
        provider.scripts = [[target(m.copyLedger[0], session: active), .completed], [.textDelta("again"), .completed]]
        m.input = "log set one again"; m.sendTapped()
        await wait { (m.thread.last?.id != exA) && (m.thread.last?.proposals.contains { $0.state == .pending } ?? false) }
        let exB = try XCTUnwrap(m.thread.last)
        let cardB = try XCTUnwrap(exB.proposals.first { $0.command == .logSet })
        XCTAssertTrue(m.thread.contains { $0.id == exA && $0.proposals.contains {
            $0.id == cardA && $0.state == .rejected(CoachModel.copyCardOutOfDateLine) } },
                      "card A is retired with the out-of-date line as soon as B is offered for the same set")
        provider.scripts = [[.completed]]
        let sent = provider.sendCount
        m.confirmWrite(exB.id, cardB.id)
        await wait { m.showsCopyPausedLine }
        XCTAssertEqual(provider.sendCount, sent + 1, "the continuation fired")
        XCTAssertEqual(m.copyPointer, 1)
        XCTAssertFalse(m.hasPendingCardInLatestExchange, "the latest exchange has no pending card")
        XCTAssertTrue(m.showsContinueCopyButton, "the buttons show")
    }

    /// The ONE pending-card rule (Slice 3, D4), its original premise kept: a card left PENDING on an OLDER exchange — here
    /// an extra the user asked for and never actioned — neither blocks the continuation nor hides the buttons. PLANT:
    /// scan the whole thread again → RED.
    func testButtons_aStaleExtraCardOnAnOlderExchange_doesNotHideThem() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let source = try seedTwoSetSource(ctx)
        let start = startProposal(source: source)
        let m = CoachModel(context: ctx, consent: granted(), makeProvider: { provider },
                           phase: .completed, answer: "ok", question: "copy my last workout", pendingWrites: [start])
        m.confirmWrite(m.thread.last!.id, start.id)
        await wait { m.phase == .completed }
        let active = try activeSessionID(ctx)
        // Card X: an extra bench set the user asked for — untied, and left pending.
        provider.scripts = [[logSetJSON(session: active, exerciseID: "bench_press",
                                        variationKey: "bench_press|angle=flat|equipment=barbell",
                                        reps: 8, setKind: "working", loadKg: 60, rir: nil), .completed],
                            [.textDelta("extra"), .completed]]
        m.input = "and an extra bench set of 60 x 8"; m.sendTapped()
        await wait { m.phase != .running && (m.thread.last?.proposals.contains { $0.state == .pending } ?? false) }
        let exX = try XCTUnwrap(m.thread.last)
        // Then set 1 on a newer exchange; confirming it fires a continuation that produces nothing → paused.
        provider.scripts = [[target(m.copyLedger[0], session: active), .completed], [.textDelta("set one"), .completed]]
        m.input = "log set one"; m.sendTapped()
        await wait { m.thread.last?.id != exX.id && (m.thread.last?.proposals.contains { $0.state == .pending } ?? false) }
        let exA = try XCTUnwrap(m.thread.last)
        let cardA = try XCTUnwrap(exA.proposals.first { $0.command == .logSet })
        provider.scripts = [[.completed]]
        let sent = provider.sendCount
        m.confirmWrite(exA.id, cardA.id)
        await wait { m.showsCopyPausedLine }
        XCTAssertEqual(provider.sendCount, sent + 1, "the stale card did not block the continuation")
        XCTAssertTrue(m.thread.contains { $0.id == exX.id && $0.proposals.contains { $0.state == .pending } },
                      "precondition: card X is still pending on the OLDER exchange")
        XCTAssertFalse(m.hasPendingCardInLatestExchange, "the latest exchange has no pending card")
        XCTAssertTrue(m.showsContinueCopyButton, "the stale card does not hide the button")
    }

    /// A double tap starts exactly ONE continuation. PLANT: drop the visibility re-check at the top of
    /// `continueCopyTapped` → RED (two sends).
    func testButton_doubleTap_startsOnlyOneContinuation() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, _) = try await pausedAtSetTwo(ctx, provider)
        let sent = provider.sendCount
        provider.stallNext = true                          // the first tap's continuation stays running
        m.continueCopyTapped()
        m.continueCopyTapped()                             // the second tap, same frame
        await wait(1) { provider.sendCount > sent }
        try? await Task.sleep(nanoseconds: 200_000_000)    // give a second run time to appear, if one was started
        XCTAssertEqual(provider.sendCount, sent + 1, "exactly one continuation")
        m.cancel()
    }

    /// The continuation cap (D5) can never block a DELIBERATE resume: three taps in a row, each after a continuation
    /// that produced nothing, each start a continuation; the tap counts as a human action, so the depth stays 1.
    /// PLANT: route the tap through the cap check without the reset (`guard continuationDepth < max`) → RED (the
    /// second tap is refused).
    func testButton_continuationCapNeverBlocksADeliberateResume() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, _) = try await pausedAtSetTwo(ctx, provider)
        for tap in 1...3 {
            let sent = provider.sendCount
            provider.scripts = [[.completed]]               // each resume produces nothing → paused again
            m.continueCopyTapped()
            await wait { provider.sendCount > sent && m.showsCopyPausedLine && m.phase != .running }
            XCTAssertEqual(provider.sendCount, sent + 1, "tap \(tap) started a continuation")
            XCTAssertEqual(m.continuationDepth, 1, "tap \(tap): a human action resets the chain, then counts one")
            XCTAssertTrue(m.showsContinueCopyButton, "tap \(tap): paused again, button back")
        }
    }

    // MARK: - D9 SKIP — the "Skip this set" button (PLANT targets)

    /// A FINISHED source whose SECOND set can't be copied: its stored variation is not one bench press has (a
    /// meaning-invalid key → unresolvable, D9). Set 1 = bench working 60 × 5 RIR 2; set 2 = the bad bench set; and,
    /// unless `unresolvableLast`, set 3 = dip warmup × 7.
    private func seedSourceWithUnresolvableSecondSet(_ ctx: ModelContext, unresolvableLast: Bool) throws -> UUID {
        let s = WorkoutSession(dayKey: "2026-09-19", status: "finished")
        ctx.insert(s)
        ctx.insert(WorkoutSet(sessionID: s.id, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell",
                              externalLoadKg: 60, reps: 5, rir: 2, orderIndex: 0, setKind: "working", loadMode: "external"))
        ctx.insert(WorkoutSet(sessionID: s.id, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=sideways|equipment=barbell",
                              externalLoadKg: 60, reps: 5, rir: nil, orderIndex: 1, setKind: "working", loadMode: "external"))
        if !unresolvableLast {
            ctx.insert(WorkoutSet(sessionID: s.id, exerciseID: "dip", variationKey: "dip",
                                  externalLoadKg: 0, reps: 7, rir: nil, orderIndex: 2, setKind: "warmup", loadMode: "bodyweight"))
        }
        try ctx.save()
        return s.id
    }

    /// Drive a copy to the D9 state: set 1 is logged (a matching user-turn confirm), and the continuation for the
    /// unresolvable set 2 answers with TEXT only (Coach explaining the set can't be copied) — no card, no pause.
    private func atUnresolvableTarget(_ ctx: ModelContext, _ provider: QueueProvider, unresolvableLast: Bool = false)
        async throws -> (model: CoachModel, active: UUID) {
        let source = try seedSourceWithUnresolvableSecondSet(ctx, unresolvableLast: unresolvableLast)
        let start = startProposal(source: source)
        let m = CoachModel(context: ctx, consent: granted(), makeProvider: { provider },
                           phase: .completed, answer: "ok", question: "copy my last workout", pendingWrites: [start])
        m.confirmWrite(m.thread.last!.id, start.id)
        await wait { m.phase == .completed }
        let active = try activeSessionID(ctx)
        provider.scripts = [[target(m.copyLedger[0], session: active), .completed], [.textDelta("ready"), .completed]]
        m.input = "log set one"; m.sendTapped()
        await wait { m.thread.last?.proposals.contains { $0.command == .logSet && $0.state == .pending } ?? false }
        let ex = try XCTUnwrap(m.thread.last)
        let card = try XCTUnwrap(ex.proposals.first { $0.command == .logSet })
        provider.scripts = [[.textDelta("Set 2 can't be copied."), .completed]]
        m.confirmWrite(ex.id, card.id)
        await wait { m.phase == .completed && m.thread.last?.answer == "Set 2 can't be copied." }
        XCTAssertEqual(m.copyPointer, 1, "precondition: at the unresolvable set 2")
        XCTAssertFalse(m.copyLedger[1].resolvable, "precondition: set 2 can't be copied")
        return (m, active)
    }

    /// Skip advances the pointer by EXACTLY ONE (past the unresolvable set, which is NOT logged) and starts a
    /// continuation for the NEXT target; the tap counts as a human action (depth 1). PLANT: advance by 2, or not at
    /// all, or start no continuation → RED.
    func testSkip_advancesByExactlyOne_andContinuesWithTheNextTarget() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await atUnresolvableTarget(ctx, provider)
        XCTAssertTrue(m.showsSkipSetButton, "the Skip button shows at an unresolvable target")
        let setsBefore = try setsIn(ctx, active).count
        let sent = provider.sendCount
        provider.scripts = [[.completed]]
        m.skipSetTapped()
        XCTAssertEqual(m.copyPointer, 2, "exactly one set skipped")
        await wait { provider.sendCount > sent && m.phase != .running }
        XCTAssertEqual(provider.sendCount, sent + 1, "one continuation")
        let signal = lastText(provider.requests.last)
        XCTAssertTrue(signal.contains("Source set 2 could not be copied, and the user tapped \"Skip this set\""), signal)
        XCTAssertTrue(signal.contains("set 3 of 3: exerciseId=dip, variationKey=dip, setKind=warmup, reps=7"),
                      "the continuation hands the NEXT target — got \(signal)")
        XCTAssertEqual(try setsIn(ctx, active).count, setsBefore, "the skipped set is NOT logged")
        XCTAssertEqual(m.continuationDepth, 1, "a tap is a human action: reset, then one")
    }

    /// Skip on the LAST set leads to the finish step. PLANT: build the skip signal without the shared copy block →
    /// RED.
    func testSkip_onTheLastSet_leadsToTheFinishStep() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, _) = try await atUnresolvableTarget(ctx, provider, unresolvableLast: true)
        let sent = provider.sendCount
        provider.scripts = [[.completed]]
        m.skipSetTapped()
        XCTAssertEqual(m.copyPointer, 2, "past the last set")
        await wait { provider.sendCount > sent }
        let signal = lastText(provider.requests.last)
        XCTAssertTrue(signal.contains("CALLING the finish_session tool"), "the finish step — got \(signal)")
    }

    /// The skipped count is exact: 0 for a copy with no skip, 1 after one skip — the number the finish step states.
    /// PLANT: drop `copySkippedCount += 1` from `skipSetTapped` → RED.
    func testSkip_countsTheSkippedSet() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, _) = try await atUnresolvableTarget(ctx, provider)
        XCTAssertEqual(m.copySkippedCount, 0, "nothing skipped yet")
        provider.scripts = [[.completed]]
        m.skipSetTapped()
        XCTAssertEqual(m.copySkippedCount, 1, "one set skipped")
        await wait { m.phase != .running }
    }

    /// Hidden unless the next target is unresolvable — and a tap there NEVER moves the pointer. PLANT: drop the
    /// `!resolvable` condition → RED (the button shows and a tap skips a copyable set).
    func testSkip_hiddenAndInert_whenTheTargetIsResolvable() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, _) = try await pausedAtSetTwo(ctx, provider)          // target 2 is a copyable dip warmup
        XCTAssertTrue(m.copyLedger[m.copyPointer].resolvable)
        XCTAssertFalse(m.showsSkipSetButton, "no Skip for a copyable set")
        let sent = provider.sendCount
        m.skipSetTapped()
        XCTAssertEqual(m.copyPointer, 1, "the pointer never moves for a resolvable target")
        try? await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(provider.sendCount, sent, "and no continuation starts")
    }

    /// Hidden while a run is in progress. PLANT: drop `phase != .running` from `isCopyPausedState` → RED.
    func testSkip_hiddenWhileRunning() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, _) = try await atUnresolvableTarget(ctx, provider)
        provider.stallNext = true
        m.input = "what now?"; m.sendTapped()
        XCTAssertEqual(m.phase, .running)
        XCTAssertFalse(m.showsSkipSetButton, "hidden while a turn runs")
        m.cancel()
    }

    /// Hidden while a confirm card is pending in the latest exchange. PLANT: drop the pending-card check from
    /// `isCopyPausedState` → RED.
    func testSkip_hiddenWhileACardIsPending() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await atUnresolvableTarget(ctx, provider)
        provider.scripts = [[logSetJSON(session: active, exerciseID: "dip", variationKey: "dip",
                                        reps: 10, setKind: "working", loadKg: 0, rir: nil), .completed],
                            [.textDelta("ready"), .completed]]
        m.input = "log a dip set of 10"; m.sendTapped()
        await wait { m.phase != .running && (m.thread.last?.proposals.contains { $0.state == .pending } ?? false) }
        XCTAssertTrue(m.hasPendingCardInLatestExchange, "precondition: a card is pending in the latest exchange")
        XCTAssertFalse(m.showsSkipSetButton, "hidden while a card is pending")
    }

    /// A double tap skips exactly ONE set and starts one continuation. PLANT: drop the visibility re-check at the
    /// top of `skipSetTapped` → RED (two sets skipped).
    func testSkip_doubleTap_skipsOnlyOneSet() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, _) = try await atUnresolvableTarget(ctx, provider)
        let sent = provider.sendCount
        provider.stallNext = true
        m.skipSetTapped()
        m.skipSetTapped()
        XCTAssertEqual(m.copyPointer, 2, "one set skipped, not two")
        await wait(1) { provider.sendCount > sent }
        try? await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(provider.sendCount, sent + 1, "one continuation")
        m.cancel()
    }

    // MARK: - Slice 3 (D1) — the COPY STATUS NOTE on typed messages (PLANT targets)

    /// Send a typed message and return the request it produced. The scripted reply is plain text, so the copy is left
    /// idle afterwards.
    private func sendTyped(_ m: CoachModel, _ provider: QueueProvider, _ text: String,
                           reply: String = "Here you go.") async throws -> LLMRequest {
        let sent = provider.sendCount
        provider.scripts = [[.textDelta(reply), .completed]]
        m.input = text; m.sendTapped()
        await wait { provider.sendCount > sent && m.phase != .running }
        return try XCTUnwrap(provider.requests.last)
    }
    private func role(_ m: LLMMessage) -> LLMMessage.Role? { if case .text(let r, _) = m.kind { return r }; return nil }
    private func content(_ m: LLMMessage) -> String { if case .text(_, let c) = m.kind { return c }; return "" }

    /// MID-COPY: a typed message carries the status note DIRECTLY after the user's message, at the end of the input,
    /// naming progress and the EXACT next set (the same values the continuation names). PLANT: don't pass the note
    /// from `beginRun` (or drop it in assembly) → RED.
    func testStatusNote_midCopy_followsTheUserMessage_withTheExactNextSet() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, _) = try await pausedAtSetTwo(ctx, provider)
        let req = try await sendTyped(m, provider, "how many sets are left?")
        let msgs = req.messages
        XCTAssertGreaterThanOrEqual(msgs.count, 2)
        let user = msgs[msgs.count - 2], note = msgs[msgs.count - 1]
        XCTAssertEqual(role(user), .user); XCTAssertEqual(content(user), "how many sets are left?")
        XCTAssertEqual(role(note), .system, "the note is a SYSTEM message, last in the input")
        let n = content(note)
        XCTAssertTrue(n.hasPrefix("COPY STATUS — a copy of the "), n)
        XCTAssertTrue(n.contains(" workout is in progress: 1 of 2 source sets logged."), n)
        XCTAssertTrue(n.contains("The next source set is set 2 of 2: exerciseId=dip, variationKey=dip, setKind=warmup, reps=7, loadKg=0, rir=none (no RIR recorded)."), n)
        XCTAssertTrue(n.contains("Do NOT propose a source set that is already logged."), n)
        XCTAssertTrue(n.contains("If the user asks for an EXTRA set, log it as an extra — it is saved outside the copy, and the copy stays where it is — and say so plainly."), n)
        XCTAssertTrue(n.contains("If the user asks to continue the copy, propose EXACTLY the next source set named above — nothing else."), n)
        XCTAssertTrue(n.contains("The user can also tap \"Continue copy\" to resume."), n)
        XCTAssertEqual(msgs.filter { content($0).hasPrefix("COPY STATUS") }.count, 1, "exactly one note")
    }

    /// PAST THE END: every source set is logged → the note says only the finish step remains (never a next set).
    /// PLANT: drop the past-the-end branch (fall through to a next-set line) → RED / crash-free index guard.
    func testStatusNote_pastTheEnd_saysOnlyTheFinishStepRemains() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await pausedAtSetTwo(ctx, provider)
        provider.scripts = [[target(m.copyLedger[1], session: active), .completed], [.completed]]
        m.continueCopyTapped()
        await wait { m.thread.last?.proposals.contains { $0.command == .logSet && $0.state == .pending } ?? false }
        let ex = try XCTUnwrap(m.thread.last)
        let card = try XCTUnwrap(ex.proposals.first { $0.command == .logSet })
        provider.scripts = [[.completed]]
        m.confirmWrite(ex.id, card.id)
        await wait { m.showsCopyPausedLine }
        XCTAssertEqual(m.copyPointer, 2)
        let req = try await sendTyped(m, provider, "anything else?")
        let n = content(try XCTUnwrap(req.messages.last))
        XCTAssertTrue(n.contains("2 of 2 source sets logged."), n)
        XCTAssertTrue(n.contains("Every source set is done; only the finish step remains (the finish_session tool, which the user confirms)."), n)
        XCTAssertTrue(n.contains("If the user asks to continue the copy, propose the finish step (finish_session)."), n)
        XCTAssertFalse(n.contains("The next source set is"), "no next set past the end")
    }

    /// WITH A SKIPPED SET: the counts are exact — logged excludes the skipped set, and the skipped count is stated.
    /// PLANT: count logged as `copyPointer` (ignoring skips) → RED.
    func testStatusNote_countsAreCorrect_withASkippedSet() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, _) = try await atUnresolvableTarget(ctx, provider)          // 3 sets; set 2 can't be copied
        provider.scripts = [[.completed]]
        m.skipSetTapped()                                                   // pointer 2, skipped 1
        await wait { m.phase != .running }
        let req = try await sendTyped(m, provider, "where are we?")
        let n = content(try XCTUnwrap(req.messages.last))
        XCTAssertTrue(n.contains("is in progress: 1 of 3 source sets logged, 1 skipped."), n)
        XCTAssertTrue(n.contains("The next source set is set 3 of 3: exerciseId=dip"), n)
    }

    /// AT AN UN-COPYABLE SET (D9): the note says the set can't be copied and points to Skip, not Continue.
    func testStatusNote_atAnUncopyableSet_pointsToSkip() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, _) = try await atUnresolvableTarget(ctx, provider)
        let req = try await sendTyped(m, provider, "continue")
        let n = content(try XCTUnwrap(req.messages.last))
        XCTAssertTrue(n.contains("The next source set (set 2 of 3) can't be copied:"), n)
        XCTAssertTrue(n.contains("they can tap \"Skip this set\" to move on"), n)
        XCTAssertFalse(n.contains("Continue copy"), "Continue is not offered at an un-copyable set")
    }

    /// NEVER SAVED: the turn records only the user's text, and the NEXT request carries no earlier note in its history
    /// (only its own, last). PLANT: persist the note with the text (persistedUserText) → RED.
    func testStatusNote_isNeverSavedToHistory() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, _) = try await pausedAtSetTwo(ctx, provider)
        _ = try await sendTyped(m, provider, "first question")
        let turns = try ctx.fetch(FetchDescriptor<AgentTurn>(sortBy: [SortDescriptor(\.createdAt, order: .forward)]))
        XCTAssertEqual(turns.last?.userText, "first question", "only the user's text is saved")
        XCTAssertFalse(turns.contains { $0.userText.contains("COPY STATUS") || $0.responseText.contains("COPY STATUS") })
        let second = try await sendTyped(m, provider, "second question")
        let notes = second.messages.enumerated().filter { content($0.element).hasPrefix("COPY STATUS") }
        XCTAssertEqual(notes.map(\.offset), [second.messages.count - 1], "only this turn's own note, last — none from history")
    }

    /// NO COPY → NO NOTE: a normal typed message ends with the user's message. PLANT: always build a note → RED.
    func testStatusNote_absentWithoutACopy() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let m = CoachModel(context: ctx, consent: granted(), makeProvider: { provider })
        XCTAssertNil(m.copyStatusNote())
        let req = try await sendTyped(m, provider, "how did my last session go?")
        XCTAssertEqual(role(try XCTUnwrap(req.messages.last)), .user, "the user's message is last — no note")
        XCTAssertFalse(req.messages.contains { content($0).contains("COPY STATUS") })
    }

    // MARK: - Slice 3 (D3/D4) — derived buttons + one pending-card rule (PLANT targets)

    /// THE DEVICE GAP: "Continue copy" vanished for good after any typed message. Now it is derived from state, so it
    /// is back as soon as the typed turn leaves the copy idle (and the paused line with it). PLANT: bring back a
    /// `copyPaused`-style flag that a run clears and only a copy continuation sets → RED.
    func testContinueCopy_reappearsAfterATypedMessage() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, _) = try await pausedAtSetTwo(ctx, provider)
        _ = try await sendTyped(m, provider, "what was my RIR on set one?", reply: "It was 2.")
        XCTAssertEqual(m.phase, .completed)
        XCTAssertTrue(m.showsCopyPausedLine, "the paused line is back after a typed message")
        XCTAssertTrue(m.showsContinueCopyButton, "Continue copy is back after a typed message")
    }

    /// FOLLOW-UP (r): at an un-copyable set only "Skip this set" shows — Continue would re-propose the same set.
    /// PLANT: drop `copyNextStepIsCopyable` from `showsContinueCopyButton` → RED.
    func testContinueCopy_hiddenAtAnUncopyableSet_skipShowsAlone() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, _) = try await atUnresolvableTarget(ctx, provider)
        XCTAssertTrue(m.showsCopyPausedLine, "the copy is paused")
        XCTAssertTrue(m.showsSkipSetButton, "Skip this set shows")
        XCTAssertFalse(m.showsContinueCopyButton, "Continue copy is hidden at an un-copyable set")
    }

    /// ONE RULE, BOTH CONSUMERS: the user confirms card A on an OLDER exchange while card B still waits in the LATEST
    /// exchange. Under the one rule, B blocks BOTH the auto-continuation and the copy buttons/line. (The old
    /// continuation rule looked only at A's own exchange — nothing pending there — so it would have fired a
    /// continuation while B was still waiting.) PLANT: give the continuation its old exchange-scoped check again → RED.
    func testOnePendingRule_aCardPendingInTheLatestExchange_blocksTheContinuationAndTheButtons() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, exA, cardA, active) = try await copyWithSetOneCard(ctx, provider)   // card A: set 1, on exchange A
        // A second user turn proposes card B (an extra dip set) → the LATEST exchange now holds a pending card.
        provider.scripts = [[logSetJSON(session: active, exerciseID: "dip", variationKey: "dip",
                                        reps: 10, setKind: "working", loadKg: 0, rir: nil), .completed],
                            [.textDelta("card B"), .completed]]
        m.input = "and an extra dip set of 10"; m.sendTapped()
        await wait { m.thread.last?.id != exA && (m.thread.last?.proposals.contains { $0.state == .pending } ?? false) }
        XCTAssertTrue(m.hasPendingCardInLatestExchange, "precondition: card B waits in the latest exchange")
        let sent = provider.sendCount
        m.confirmWrite(exA, cardA)                                   // confirm the OLDER card A (a matching set 1)
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(m.copyPointer, 1, "card A fulfilled set 1")
        XCTAssertEqual(provider.sendCount, sent, "card B pending in the latest exchange → no continuation")
        XCTAssertFalse(m.showsCopyPausedLine, "…no paused line")
        XCTAssertFalse(m.showsContinueCopyButton, "…and no Continue copy button")
    }

    // MARK: - STRING-level (not a plant target)

    /// After a skip, the finish step states the TRUE counts instead of "all … logged"; with no skip the wording is
    /// unchanged (pinned by the existing past-the-end tests' "all N source sets are now logged").
    func testFinishSignal_afterASkip_statesLoggedAndSkippedCounts() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, _) = try await atUnresolvableTarget(ctx, provider, unresolvableLast: true)
        let sent = provider.sendCount
        provider.scripts = [[.completed]]
        m.skipSetTapped()
        await wait { provider.sendCount > sent }
        let signal = lastText(provider.requests.last)
        XCTAssertTrue(signal.contains("COPYING A WORKOUT — All 2 source sets are done: 1 logged, 1 skipped because they couldn't be copied."),
                      signal)
        XCTAssertFalse(signal.contains("source sets are now logged"), "never the false 'all logged'")
    }

    /// The D9 instruction points to the Skip button and to stopping by finishing; it no longer asks the user to say
    /// "skip" or "stop".
    func testD9Signal_pointsToTheSkipButton_andToFinishingToStop() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, _) = try await atUnresolvableTarget(ctx, provider)
        let s = m.copyResumeSignal()       // pointer at the unresolvable set → the D9 branch
        XCTAssertTrue(s.contains("can't be copied automatically"), s)
        XCTAssertTrue(s.contains("tap \"Skip this set\" to move on to the next one"), s)
        XCTAssertTrue(s.contains("stop copying by finishing the workout now"), s)
        XCTAssertTrue(s.contains("skipping happens only through that button"), s)
        XCTAssertFalse(s.contains("ask whether to skip it and continue or to stop"), "the old ask-to-type wording is gone")
    }

    /// The resume signal opens by naming the resume (nothing new was applied), then carries the copy block.
    func testResumeSignal_namesTheResume_thenTheCopyBlock() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, _) = try await pausedAtSetTwo(ctx, provider)
        let s = m.copyResumeSignal()
        XCTAssertTrue(s.hasPrefix("CONTINUATION — there is no new user message. The copy was paused, and the user tapped \"Continue copy\""), s)
        XCTAssertTrue(s.contains("COPYING A WORKOUT — log the NEXT source set now"), s)
        XCTAssertFalse(s.lowercased().contains("say continue") || s.contains("say “continue”"), "no typed-continue instruction")
    }
}
