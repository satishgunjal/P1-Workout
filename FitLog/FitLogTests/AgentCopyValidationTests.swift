import XCTest
import SwiftData
@testable import FitLog

/// Copy-target validation (follow-up c, continuation). During a copy the LEDGER (code-built from the immutable
/// source) is ground truth; the model's emitted `log_set` args are ADVISORY and can diverge (device: it sent
/// rir:0 where the target is nil — a warmup logged "to failure"). Code compares the emitted args against
/// `copyLedger[copyPointer]`, corrects any divergence to the ledger, and records a `correctionNote` (kept as a
/// diagnostic/test field — it is NO LONGER rendered on the card; a corrected copy is shown silently).
///
/// One-per-turn CAP (2026-09-27): a copy continuation may accumulate several `log_set` proposals across its
/// iterations (device: six identical dips), and confirming them advanced the pointer past later targets — silent
/// wrong data. So a copy continuation now keeps at most the FIRST write proposal, drops the rest, records the drop
/// count, and validates the survivor (the old `proposals.count == 1` exclusion is removed).
///
/// Layers of tests:
/// • PURE (plant-and-catch targets) — `CoachModel.correctedCopyArgs(emitted:against:)`, deterministic field compare.
/// • INTEGRATION (the settle GATE + CAP) — through the real continuation flow.
/// • STRING (NOT a plant target) — the signal's nil-rir wording instructs OMIT, and the drop-and-tell notice.
@MainActor
final class AgentCopyValidationTests: XCTestCase {

    // MARK: - Harness (scripted provider, mirrors AgentCopyContinuationTests)

    @MainActor final class QueueProvider: LLMProvider {
        var scripts: [[LLMEvent]] = []
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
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
    private func startProposal(source: UUID) -> WriteProposal {
        WriteProposal(command: .startSession,
                      payload: .startSession(StartSessionArgs(sourceSessionID: source.uuidString)),
                      summary: "Start workout")
    }
    private func model(_ ctx: ModelContext, _ provider: QueueProvider, start: WriteProposal) -> CoachModel {
        CoachModel(context: ctx, consent: granted(), makeProvider: { provider },
                   phase: .completed, answer: "ok", question: "copy my last workout", pendingWrites: [start])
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

    /// A 2-set FINISHED source: set 0 = a bench WORKING set (proposed by the first, sessionless continuation, left
    /// unlogged), set 1 = a DIP WARMUP with NO RIR — the device case, proposed by the continuation that fires
    /// AFTER set 0 is confirmed (so the active session id is known and can be scripted).
    @discardableResult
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

    /// Drive: start the copy, log + confirm set 0 faithfully, and STOP just before confirming it — returning the
    /// pieces so the caller scripts the set-1 CONTINUATION (fired by its own confirmWrite) as it wishes.
    private func copyThroughFirstSet(_ ctx: ModelContext, _ provider: QueueProvider)
        async throws -> (model: CoachModel, exchangeID: UUID, cardID: UUID, active: UUID) {
        let source = try seedTwoSetSource(ctx)
        let start = startProposal(source: source)
        let m = model(ctx, provider, start: start)
        m.confirmWrite(m.thread.last!.id, start.id)          // builds ledger [2], starts session; C1 = default "ok"
        await wait { m.phase == .completed }
        let active = try activeSessionID(ctx)
        let t0 = m.copyLedger[0]
        // USER turn logs set 0 faithfully (a card that bails), then a text follow-up so the turn appends normally.
        provider.scripts = [[logSetJSON(session: active, exerciseID: t0.exerciseID, variationKey: t0.variationKey,
                                        reps: t0.reps, setKind: t0.setKind, loadKg: t0.loadKg, rir: t0.rir), .completed],
                            [.textDelta("ready"), .completed]]
        m.input = "log set one"; m.sendTapped()
        await wait { m.thread.last?.proposals.contains { $0.command == .logSet && $0.state == .pending } ?? false }
        let ex = try XCTUnwrap(m.thread.last)
        let card = try XCTUnwrap(ex.proposals.first { $0.command == .logSet })
        return (m, ex.id, card.id, active)
    }

    // MARK: - PURE compare — PLANT-AND-CATCH TARGETS (CoachModel.correctedCopyArgs)

    private func target(exerciseID: String = "dip", variationKey: String = "dip", setKind: String = "warmup",
                        reps: Int = 7, rir: Int? = nil, loadKg: Double? = 0) -> CoachModel.CopyTarget {
        CoachModel.CopyTarget(exerciseID: exerciseID, variationKey: variationKey, setKind: setKind, reps: reps,
                              rir: rir, loadKg: loadKg, resolvable: true, unresolvableReason: nil)
    }
    private func args(exerciseID: String = "dip", variationKey: String = "dip", setKind: String = "warmup",
                      reps: Int = 7, rir: Int? = nil, loadKg: Double? = 0) -> LogSetArgs {
        LogSetArgs(sessionID: UUID().uuidString, exerciseID: exerciseID, variationKey: variationKey,
                   reps: reps, rir: rir, setKind: setKind, loadKg: loadKg)
    }

    /// THE DEVICE CASE: rir:0 emitted where the target rir is nil → corrected to nil, note names the RIR fix and
    /// the nil-vs-0 meaning. PLANT: skip the rir branch (or use `??`-coerce) → RED.
    func testCorrect_rirZeroWhereTargetNil_correctedToNil() {
        let out = CoachModel.correctedCopyArgs(emitted: args(rir: 0), against: target(rir: nil))
        let (corrected, note) = try! XCTUnwrap(out)
        XCTAssertNil(corrected.rir, "the nil-RIR ground truth is restored, not left at 0")
        XCTAssertTrue(note.contains("RIR corrected to none"), "note names the RIR fix — got \(note)")
        XCTAssertTrue(note.contains("source had no RIR"), "note explains none≠0 — got \(note)")
    }

    /// Each non-rir field diverging is corrected to the ledger value and named. PLANT: drop any one field's
    /// branch → its assertion RED.
    func testCorrect_eachField_correctedAndNamed() {
        let (ex, exNote) = try! XCTUnwrap(CoachModel.correctedCopyArgs(
            emitted: args(exerciseID: "pull_up", variationKey: "pull_up|grip_width=wide|grip_direction=overhand"),
            against: target(exerciseID: "dip", variationKey: "dip")))
        XCTAssertEqual(ex.exerciseID, "dip"); XCTAssertEqual(ex.variationKey, "dip")
        XCTAssertTrue(exNote.contains("exercise corrected") && exNote.contains("variation corrected"), "got \(exNote)")

        let (sk, skNote) = try! XCTUnwrap(CoachModel.correctedCopyArgs(
            emitted: args(setKind: "working"), against: target(setKind: "warmup")))
        XCTAssertEqual(sk.setKind, "warmup"); XCTAssertTrue(skNote.contains("set type corrected to warmup"), "got \(skNote)")

        let (rp, rpNote) = try! XCTUnwrap(CoachModel.correctedCopyArgs(
            emitted: args(reps: 3), against: target(reps: 7)))
        XCTAssertEqual(rp.reps, 7); XCTAssertTrue(rpNote.contains("reps corrected to 7"), "got \(rpNote)")
    }

    /// A real load divergence is caught; nil-vs-0 (both bodyweight) and an equal value are NOT falsely flagged —
    /// proving the compare is the trimmed-kg/nil==0 rule, not a raw `Double ==`. PLANT: change loadMatches to a
    /// raw `==` → the nil/0 case RED (raw `nil == 0.0` is false, so it would falsely "correct").
    func testCorrect_loadKg_divergenceCaught_floatAndBodyweightNotFlagged() {
        let (ld, ldNote) = try! XCTUnwrap(CoachModel.correctedCopyArgs(
            emitted: args(loadKg: 50), against: target(loadKg: 60)))
        XCTAssertEqual(ld.loadKg, 60); XCTAssertTrue(ldNote.contains("load corrected"), "got \(ldNote)")

        // emitted 0 vs target nil (both bodyweight) → NO correction.
        XCTAssertNil(CoachModel.correctedCopyArgs(emitted: args(loadKg: 0), against: target(loadKg: nil)),
                     "nil and 0 both mean bodyweight — not a divergence")
        // equal value (same representation) → NO correction.
        XCTAssertNil(CoachModel.correctedCopyArgs(emitted: args(loadKg: 62.5), against: target(loadKg: 62.5)),
                     "an equal load is not flagged")
    }

    /// A fully-matching set returns nil — no correction, so the proposal is left exactly as the model emitted it.
    /// PLANT: return a non-nil note for a match → RED.
    func testCorrect_matching_returnsNil() {
        XCTAssertNil(CoachModel.correctedCopyArgs(emitted: args(), against: target()),
                     "matching args need no correction")
    }

    // MARK: - INTEGRATION — the settle GATE

    /// THE DEVICE CASE end-to-end: a CONTINUATION emits rir:0 for the nil-RIR warmup → the attached card carries
    /// the corrected (nil) payload AND a visible correctionNote. PLANT: drop the settle-time validation call → RED.
    func testContinuation_rirZeroWarmup_correctedOnCard() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, exID, cardID, active) = try await copyThroughFirstSet(ctx, provider)
        let before = m.thread.count
        let t1 = m.copyLedger[1]   // dip warmup, rir nil
        // The continuation (fired by confirming set 0) emits set 1 with rir:0 — the device divergence.
        provider.scripts = [[logSetJSON(session: active, exerciseID: t1.exerciseID, variationKey: t1.variationKey,
                                        reps: t1.reps, setKind: t1.setKind, loadKg: t1.loadKg, rir: 0), .completed],
                            [.completed]]
        m.confirmWrite(exID, cardID)
        await wait { m.thread.count > before }
        let cont = try XCTUnwrap(m.thread.last)
        XCTAssertTrue(cont.userText.isEmpty, "a continuation carries no user text (the gate)")
        let logP = try XCTUnwrap(cont.proposals.first { $0.command == .logSet })
        guard case .logSet(let payload) = logP.payload else { return XCTFail("expected a log_set payload") }
        XCTAssertNil(payload.rir, "the emitted rir:0 was corrected to the ledger's nil")
        XCTAssertEqual(logP.correctionNote?.contains("RIR corrected to none"), true,
                       "the card names the correction — got \(String(describing: logP.correctionNote))")
    }

    /// HARD INVARIANT: a MATCHING continuation set is untouched — correctionNote nil, payload = what was emitted.
    func testMatchingContinuation_untouched() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, exID, cardID, active) = try await copyThroughFirstSet(ctx, provider)
        let before = m.thread.count
        let t1 = m.copyLedger[1]
        provider.scripts = [[logSetJSON(session: active, exerciseID: t1.exerciseID, variationKey: t1.variationKey,
                                        reps: t1.reps, setKind: t1.setKind, loadKg: t1.loadKg, rir: t1.rir), .completed],
                            [.completed]]
        m.confirmWrite(exID, cardID)
        await wait { m.thread.count > before }
        let logP = try XCTUnwrap(m.thread.last?.proposals.first { $0.command == .logSet })
        XCTAssertNil(logP.correctionNote, "a faithful copy set carries no correction note")
        guard case .logSet(let payload) = logP.payload else { return XCTFail() }
        XCTAssertNil(payload.rir, "the warmup's nil RIR round-trips untouched")
        XCTAssertEqual(payload.setKind, "warmup")
    }

    /// HARD INVARIANT: a NORMAL (non-copy) log_set is untouched — no ledger, so validation never runs.
    func testNonCopyLog_untouched() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let session = WorkoutSession(dayKey: "2026-09-26", status: "active"); ctx.insert(session); try ctx.save()
        let m = CoachModel(context: ctx, consent: granted(), makeProvider: { provider },
                           phase: .completed, answer: "ok", question: "log a set")
        XCTAssertFalse(m.isCopyActive, "no copy in flight")
        provider.scripts = [[logSetJSON(session: session.id, exerciseID: "dip", variationKey: "dip",
                                        reps: 7, setKind: "warmup", loadKg: 0, rir: 0), .completed],
                            [.textDelta("done"), .completed]]
        m.input = "log a warmup dip 7 rir 0"; m.sendTapped()
        await wait { m.thread.last?.proposals.contains { $0.command == .logSet } ?? false }
        let logP = try XCTUnwrap(m.thread.last?.proposals.first { $0.command == .logSet })
        XCTAssertNil(logP.correctionNote, "a normal log is never validated against a (non-existent) ledger")
        guard case .logSet(let payload) = logP.payload else { return XCTFail() }
        XCTAssertEqual(payload.rir, 0, "the user's own rir:0 is respected verbatim outside a copy")
    }

    /// HARD INVARIANT: a USER-DRIVEN log_set DURING an active copy is untouched (the userText-non-empty gate),
    /// even if it diverges from the current target — the user is steering, not the continuation.
    func testUserDrivenLogDuringCopy_untouched() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, _, _, active) = try await copyThroughFirstSet(ctx, provider)
        XCTAssertTrue(m.isCopyActive, "copy still in flight")
        let t1 = m.copyLedger[1]   // nil-rir warmup target
        let before = m.thread.count
        // A USER turn (non-empty userText) emits a divergent rir:0 for the same target.
        provider.scripts = [[logSetJSON(session: active, exerciseID: t1.exerciseID, variationKey: t1.variationKey,
                                        reps: t1.reps, setKind: t1.setKind, loadKg: t1.loadKg, rir: 0), .completed],
                            [.textDelta("ok"), .completed]]
        m.input = "log it with rir 0"; m.sendTapped()
        await wait { m.thread.count > before && (m.thread.last?.proposals.contains { $0.command == .logSet } ?? false) }
        let logP = try XCTUnwrap(m.thread.last?.proposals.first { $0.command == .logSet })
        XCTAssertFalse(m.thread.last!.userText.isEmpty, "this is a user-driven turn, not a continuation")
        XCTAssertNil(logP.correctionNote, "a user-driven log during a copy is NOT auto-corrected (user is steering)")
        guard case .logSet(let payload) = logP.payload else { return XCTFail() }
        XCTAssertEqual(payload.rir, 0, "the user's emitted rir:0 is left as-is on a user turn")
    }

    // MARK: - The one-per-turn CAP (the device batch)

    /// THE DEVICE CASE: a copy continuation emits SIX log_set proposals (all divergent rir:0 for the nil-RIR
    /// warmup) → exactly ONE survives, it is validated against the current target (rir corrected to nil), and the
    /// drop count is recorded. PLANT: remove the cappedCopyProposals call → RED (six cards through).
    func testCap_sixProposals_yieldOneValidatedSurvivor() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, exID, cardID, active) = try await copyThroughFirstSet(ctx, provider)
        let before = m.thread.count
        let t1 = m.copyLedger[1]   // dip warmup, rir nil
        let six = (0..<6).map { _ in
            logSetJSON(session: active, exerciseID: t1.exerciseID, variationKey: t1.variationKey,
                       reps: t1.reps, setKind: t1.setKind, loadKg: t1.loadKg, rir: 0) }
        provider.scripts = [six + [.completed], [.completed]]
        m.confirmWrite(exID, cardID)
        await wait { m.thread.count > before }
        let logs = try XCTUnwrap(m.thread.last).proposals.filter { $0.command == .logSet }
        XCTAssertEqual(logs.count, 1, "the six-proposal batch is capped to ONE surviving card")
        XCTAssertEqual(m.copyDroppedLastTurn, 5, "five extra proposals were dropped and recorded")
        guard case .logSet(let payload) = logs[0].payload else { return XCTFail() }
        XCTAssertNil(payload.rir, "the survivor is validated: rir:0 corrected to the ledger's nil")
        XCTAssertEqual(logs[0].correctionNote?.contains("RIR corrected to none"), true, "the correction is recorded")
    }

    /// The survivor is the FIRST proposal, not an arbitrary one: the first is FAITHFUL (matches the target) and the
    /// second DIVERGES. If the first survives, its note is nil; a surviving second would carry a correction note.
    func testCap_survivorIsTheFirst() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, exID, cardID, active) = try await copyThroughFirstSet(ctx, provider)
        let before = m.thread.count
        let t1 = m.copyLedger[1]   // dip warmup, rir nil, reps t1.reps
        provider.scripts = [[logSetJSON(session: active, exerciseID: t1.exerciseID, variationKey: t1.variationKey,
                                        reps: t1.reps, setKind: t1.setKind, loadKg: t1.loadKg, rir: t1.rir),   // FIRST: faithful
                             logSetJSON(session: active, exerciseID: t1.exerciseID, variationKey: t1.variationKey,
                                        reps: t1.reps + 3, setKind: t1.setKind, loadKg: t1.loadKg, rir: 0),    // SECOND: divergent
                             .completed], [.completed]]
        m.confirmWrite(exID, cardID)
        await wait { m.thread.count > before }
        let logs = try XCTUnwrap(m.thread.last).proposals.filter { $0.command == .logSet }
        XCTAssertEqual(logs.count, 1, "capped to one")
        XCTAssertNil(logs[0].correctionNote, "the FIRST (faithful) proposal survived — a surviving divergent SECOND would be noted")
        guard case .logSet(let payload) = logs[0].payload else { return XCTFail() }
        XCTAssertEqual(payload.reps, t1.reps, "survivor carries the first proposal's reps, not the second's")
    }

    /// After a drop, the NEXT continuation signal tells the model it over-proposed and to call log_set once per turn.
    func testCap_dropAndTell_nextSignalNamesTheDrop() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, exID, cardID, active) = try await copyThroughFirstSet(ctx, provider)
        let before = m.thread.count
        let t1 = m.copyLedger[1]
        let three = (0..<3).map { _ in
            logSetJSON(session: active, exerciseID: t1.exerciseID, variationKey: t1.variationKey,
                       reps: t1.reps, setKind: t1.setKind, loadKg: t1.loadKg, rir: 0) }
        provider.scripts = [three + [.completed], [.completed]]
        m.confirmWrite(exID, cardID)
        await wait { m.thread.count > before }
        XCTAssertEqual(m.copyDroppedLastTurn, 2, "two dropped (three proposed)")
        let survivor = try XCTUnwrap(m.thread.last?.proposals.first { $0.command == .logSet })
        let signal = m.continuationSignal(forConfirmed: survivor)
        XCTAssertTrue(signal.contains("you proposed 3 sets at once"), "names the over-proposal — got \(signal)")
        XCTAssertTrue(signal.contains("EXACTLY ONCE per turn"), "instructs one call per turn")
    }

    /// The pointer advances by EXACTLY ONE per confirmed set — a six-proposal turn yields one card, so one confirm
    /// advances the pointer by one, never by six.
    func testCap_pointerAdvancesOncePerConfirm() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, exID, cardID, active) = try await copyThroughFirstSet(ctx, provider)
        let before = m.thread.count
        let t1 = m.copyLedger[1]
        let six = (0..<6).map { _ in
            logSetJSON(session: active, exerciseID: t1.exerciseID, variationKey: t1.variationKey,
                       reps: t1.reps, setKind: t1.setKind, loadKg: t1.loadKg, rir: 0) }
        provider.scripts = [six + [.completed], [.completed]]
        m.confirmWrite(exID, cardID)               // this confirm advanced pointer 0→1 (set 0)
        await wait { m.thread.count > before }
        let pointerBefore = m.copyPointer
        let survivor = try XCTUnwrap(m.thread.last?.proposals.first { $0.command == .logSet })
        provider.scripts = [[.completed]]          // quiet the continuation the confirm will fire
        m.confirmWrite(m.thread.last!.id, survivor.id)
        XCTAssertEqual(m.copyPointer, pointerBefore + 1, "the single survivor's confirm advances the pointer by exactly one")
    }

    // MARK: - STRING (Part 2) — NOT a plant target, NOT proof of model behavior (device is)

    /// The signal's nil-rir branch instructs the model in WORDS to OMIT the rir argument, not just print a token.
    func testSignal_nilRir_instructsOmitInWords() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let source = try seedTwoSetSource(ctx)   // set 0 (bench working) is the first target
        let start = startProposal(source: source)
        let m = model(ctx, provider, start: start)
        m.confirmWrite(m.thread.last!.id, start.id)
        await wait { m.phase == .completed }
        // Advance the pointer to the nil-RIR warmup (index 1) by confirming set 0 through the normal path.
        let active = try activeSessionID(ctx)
        let t0 = m.copyLedger[0]
        provider.scripts = [[logSetJSON(session: active, exerciseID: t0.exerciseID, variationKey: t0.variationKey,
                                        reps: t0.reps, setKind: t0.setKind, loadKg: t0.loadKg, rir: t0.rir), .completed],
                            [.textDelta("ready"), .completed]]
        m.input = "log set one"; m.sendTapped()
        await wait { m.thread.last?.proposals.contains { $0.command == .logSet && $0.state == .pending } ?? false }
        let card = try XCTUnwrap(m.thread.last?.proposals.first { $0.command == .logSet })
        m.confirmWrite(m.thread.last!.id, card.id)   // pointer → 1 (nil-RIR warmup)
        let signal = m.continuationSignal(forConfirmed: card)
        XCTAssertTrue(signal.contains("OMIT the rir argument"), "tells the model to omit, not just print a token")
        XCTAssertTrue(signal.contains("taken to failure"), "explains rir 0 is a different, wrong claim — got a signal without it")
    }
}
