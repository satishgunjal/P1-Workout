import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.3c FIDELITY — the code-built per-set copy ledger. A device Tier-2 run of "copy my workout"
/// collapsed 13 source sets across 3 grips + 3 bench variations to ONE grip, dropped warmup/working, and
/// dropped RIR. The fix: on a `start_session`-WITH-source confirm, CODE reads the source `WorkoutSet`s and
/// builds an ordered per-set ledger; each continuation hands the model the EXACT next target so it renders
/// each source set faithfully instead of re-deriving. Plus read-parity (per-set setKind + rir now visible)
/// and the narrowed pending check (a stale card no longer stalls the task).
///
/// NO live network (LOCKED #5) — a queue-scripted, request-recording provider throughout.
@MainActor
final class AgentCopyLedgerTests: XCTestCase {

    // MARK: - Stubs

    /// Returns a queued script per `send` (fallback = plain text), and RECORDS every request so a
    /// continuation's signal can be inspected. `scripts` is settable so a test can react to state built
    /// during a prior confirm (e.g. the active session created by start_session).
    @MainActor final class QueueProvider: LLMProvider {
        var scripts: [[LLMEvent]] = []
        private(set) var requests: [LLMRequest] = []
        var sendCount: Int { requests.count }
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            let events = scripts.isEmpty ? [LLMEvent.textDelta("ok"), .completed] : scripts.removeFirst()
            return AsyncThrowingStream<LLMEvent, Error> { c in
                let t = Task { for e in events { c.yield(e) }; c.finish() }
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

    /// A FINISHED source session. Multi-grip (3 distinct pull-up variations) + a warmup + mixed RIR — the
    /// shape that collapsed on device. `singleSet` gives a 1-working-set source for the advance/finish loop.
    /// Keys are REAL canonical pull-up keys (both dimensions, sorted): the ledger now runs every source key
    /// through log_set's validator, so a non-catalog key would (correctly) make the set unresolvable.
    @discardableResult
    private func seedSource(_ ctx: ModelContext, singleSet: Bool = false) throws -> UUID {
        let s = WorkoutSession(dayKey: "2026-09-19", status: "finished")
        ctx.insert(s)
        func add(_ ex: String, _ vk: String, _ load: Double?, _ reps: Int, _ order: Int,
                 _ rir: Int?, _ kind: String, _ mode: String) {
            ctx.insert(WorkoutSet(sessionID: s.id, exerciseID: ex, variationKey: vk,
                                  externalLoadKg: load, reps: reps, rir: rir, orderIndex: order,
                                  setKind: kind, loadMode: mode))
        }
        if singleSet {
            add("bench_press", "bench_press|angle=flat|equipment=barbell", 60, 5, 0, 2, "working", "external")
        } else {
            add("pull_up", "pull_up|grip_direction=overhand|grip_width=wide",   0,  5, 0, nil, "warmup",  "bodyweight")
            add("pull_up", "pull_up|grip_direction=overhand|grip_width=wide",   0,  8, 1, 2,   "working", "bodyweight")
            add("pull_up", "pull_up|grip_direction=overhand|grip_width=narrow", 0,  6, 2, 1,   "working", "bodyweight")
            add("pull_up", "pull_up|grip_direction=neutral|grip_width=standard", 10, 5, 3, nil, "working", "added")
        }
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

    private func activeSessionID(_ ctx: ModelContext) throws -> UUID {
        try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "active" })).first).id
    }

    // MARK: - Part 1 hard invariant — a normal start (no source) builds NO ledger

    func testStartWithoutSource_buildsNoLedger_behavesAsBefore() async throws {
        let ctx = try makeContext()
        let provider = QueueProvider()
        let start = startProposal(source: nil)
        let m = model(ctx, provider, start: start)

        m.confirmWrite(m.thread.last!.id, start.id)

        XCTAssertTrue(m.copyLedger.isEmpty, "a normal fresh start builds NO copy ledger")
        XCTAssertFalse(m.isCopyActive)
        XCTAssertEqual(m.copyPointer, 0)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "active" })).count, 1, "the fresh session still started")
    }

    // MARK: - Part 2 anti-collapse — the ledger EXACTLY matches the source, in order

    func testStartWithSource_buildsFaithfulLedger_threeGripsNotOne() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)      // 3 grips, a warmup, mixed RIR
        let provider = QueueProvider()
        let start = startProposal(source: source)
        let m = model(ctx, provider, start: start)

        m.confirmWrite(m.thread.last!.id, start.id)

        XCTAssertEqual(m.copyLedger.count, 4, "one target per source set, in order")
        // THE anti-collapse assertion: three DISTINCT grips survive, not one repeated.
        XCTAssertEqual(m.copyLedger.map(\.variationKey),
                       ["pull_up|grip_direction=overhand|grip_width=wide", "pull_up|grip_direction=overhand|grip_width=wide",
                        "pull_up|grip_direction=overhand|grip_width=narrow", "pull_up|grip_direction=neutral|grip_width=standard"])
        XCTAssertEqual(Set(m.copyLedger.map(\.variationKey)).count, 3, "3 distinct grips, NOT collapsed to 1")
        // set-type, RIR, load, reps all faithful.
        XCTAssertEqual(m.copyLedger.map(\.setKind), ["warmup", "working", "working", "working"])
        XCTAssertEqual(m.copyLedger.map(\.rir), [nil, 2, 1, nil])
        XCTAssertEqual(m.copyLedger.map(\.reps), [5, 8, 6, 5])
        XCTAssertEqual(m.copyLedger.map(\.loadKg), [0, 0, 0, 10])
        XCTAssertTrue(m.copyLedger.allSatisfy { $0.resolvable })
        XCTAssertEqual(m.copyPointer, 0)
    }

    // MARK: - Part 2 D6 — the continuation signal carries the NEXT target explicitly

    func testContinuationSignal_carriesNextTargetVariationSetKindAndRIR() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let provider = QueueProvider()
        let start = startProposal(source: source)
        let m = model(ctx, provider, start: start)
        m.confirmWrite(m.thread.last!.id, start.id)   // pointer 0 = the warmup wide-grip set

        let signal = m.continuationSignal(forConfirmed: start)

        XCTAssertTrue(signal.contains("COPYING A WORKOUT"), "signal is copy-aware")
        XCTAssertTrue(signal.contains("variationKey=pull_up|grip_direction=overhand|grip_width=wide"), "names the exact next variation")
        XCTAssertTrue(signal.contains("setKind=warmup"), "carries the next set's TYPE, not just 'a set was logged'")
        XCTAssertTrue(signal.contains("reps=5"))
        XCTAssertTrue(signal.contains("exerciseId=pull_up"))
    }

    // MARK: - Part 3 read-parity — per-set setKind + rir in the read tool AND the ambient block

    func testReadParity_sessionDetailAndAmbientCarrySetKindAndRIR() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)

        // get_session_detail per-set line now carries the warmup marker and the RIR.
        let json = "{\"sessionId\":\"\(source.uuidString)\"}"
        let raw = try await AgentToolRegistry(context: ctx).execute(name: "get_session_detail", argumentsJSON: json)
        XCTAssertTrue(raw.contains("· warmup"), "read tool exposes the set-type (warmup) per set")
        XCTAssertTrue(raw.contains("· RIR 2"), "read tool exposes per-set RIR")

        // The ambient active-session block does too. Build an ACTIVE session with a warmup + a rir set.
        let active = WorkoutSession(dayKey: "2026-09-21")   // active
        ctx.insert(active)
        ctx.insert(WorkoutSet(sessionID: active.id, exerciseID: "pull_up", variationKey: "pull_up|grip=wide",
                              externalLoadKg: 0, reps: 5, rir: nil, orderIndex: 0, setKind: "warmup", loadMode: "bodyweight"))
        ctx.insert(WorkoutSet(sessionID: active.id, exerciseID: "pull_up", variationKey: "pull_up|grip=wide",
                              externalLoadKg: 0, reps: 8, rir: 1, orderIndex: 1, setKind: "working", loadMode: "bodyweight"))
        try ctx.save()
        let ctxBlock = ActiveSessionContext.block(for:
            StoreActiveSessionContext(context: ctx, displayUnitProvider: FixedDisplayUnitProvider("kg")).current())
        XCTAssertTrue(ctxBlock.contains("· warmup"), "ambient block marks warmups")
        XCTAssertTrue(ctxBlock.contains("· RIR 1"), "ambient block carries per-set RIR")
    }

    // MARK: - Part 2 advance (D3) + finish-after-last (D5) + bail-not-execute safety

    func testCopy_advancesPointerPerConfirm_thenProposesFinish_neverAutoExecuting() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx, singleSet: true)   // one working set
        let before = try ctx.fetchCount(FetchDescriptor<WorkoutSet>())
        let provider = QueueProvider()
        let start = startProposal(source: source)
        let m = model(ctx, provider, start: start)

        m.confirmWrite(m.thread.last!.id, start.id)         // ledger [1], active session created
        XCTAssertEqual(m.copyLedger.count, 1)
        XCTAssertEqual(m.copyPointer, 0)
        await wait { m.phase == .completed }                // the start-continuation settled (returns text)

        // The model logs the handed target as a log_set (which BAILS to a confirm card — no auto-write).
        let active = try activeSessionID(ctx)
        provider.scripts = [[logSetEvent(session: active, target: m.copyLedger[0]), .completed],
                            [.textDelta("ready to confirm"), .completed]]
        m.input = "log it"; m.sendTapped()
        await wait { m.thread.last?.proposals.contains { $0.command == .logSet && $0.state == .pending } ?? false }
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSet>()), before,
                       "the continuation's write BAILED — nothing logged until confirm (safety invariant)")

        let ex = try XCTUnwrap(m.thread.last)
        let logP = try XCTUnwrap(ex.proposals.first { $0.command == .logSet })
        provider.scripts = [[.textDelta("next"), .completed]]
        m.confirmWrite(ex.id, logP.id)                      // confirm the copied set

        XCTAssertEqual(m.copyPointer, 1, "exactly one set-write confirm advances the pointer by one (D3)")
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSet>()), before + 1, "and only now is it written")
        // Past the last target, the copy signal instructs a finish_session TOOL CALL (2026-09-30: the wording was
        // sharpened from "Propose FINISH" to "CALLING the finish_session tool" so the model can't narrate instead).
        let finishSig = m.continuationSignal(forConfirmed: logP)
        XCTAssertTrue(finishSig.contains("CALLING the finish_session tool"),
                      "past the last target, the copy calls finish_session, not another set (D5)")
        XCTAssertTrue(finishSig.contains("do NOT merely SAY"),
                      "the signal forbids a text-only finish (finishing requires the tool call)")
    }

    // MARK: - D10 — a reject clears the ledger and ends the copy task

    func testCancel_clearsTheLedger() async throws {
        let ctx = try makeContext()
        let source = try seedSource(ctx)
        let provider = QueueProvider()
        let start = startProposal(source: source)
        let m = model(ctx, provider, start: start)
        m.confirmWrite(m.thread.last!.id, start.id)
        XCTAssertTrue(m.isCopyActive, "copy is active after the start")
        await wait { m.phase == .completed }

        // The start-continuation returned text (no card). Simulate the user cancelling a pending card by
        // driving a copy log_set bail, then cancelling it — a reject ends the task (D10).
        let active = try activeSessionID(ctx)
        provider.scripts = [[logSetEvent(session: active, target: m.copyLedger[0]), .completed],
                            [.textDelta("confirm?"), .completed]]
        m.input = "log it"; m.sendTapped()
        await wait { m.thread.last?.proposals.contains { $0.command == .logSet && $0.state == .pending } ?? false }
        let ex = try XCTUnwrap(m.thread.last)
        let logP = try XCTUnwrap(ex.proposals.first { $0.command == .logSet })

        m.cancelWrite(ex.id, logP.id)

        XCTAssertFalse(m.isCopyActive, "a user reject clears the copy ledger (D10)")
        XCTAssertEqual(m.copyLedger.count, 0)
    }

    // MARK: - Part 4 stall fix — a stale card OUTSIDE the current task does not block a continuation

    func testStalePendingCardInEarlierExchange_doesNotBlockContinuation() async throws {
        let ctx = try makeContext()
        // Exchange A carries a STALE pending card (a bodyweight proposal the user never actioned).
        let stale = WriteProposal(command: .logBodyweight, payload: .logBodyweight(LogBodyweightArgs(weightKg: 80)),
                                  summary: "Add weigh-in")
        let provider = QueueProvider()
        let m = CoachModel(context: ctx, consent: granted(), makeProvider: { provider },
                           phase: .completed, answer: "old", question: "log my weight", pendingWrites: [stale])
        // A real active session so a fresh log_set bail is valid.
        let active = WorkoutSession(dayKey: "2026-09-21"); ctx.insert(active); try ctx.save()

        // A user turn proposes a log_set (bails) → exchange B with its OWN pending card.
        let logJSON = "{\"sessionId\":\"\(active.id.uuidString)\",\"exerciseId\":\"bench_press\",\"variationKey\":\"bench_press|angle=flat|equipment=barbell\",\"reps\":5,\"loadKg\":60}"
        provider.scripts = [[.toolCall(id: "c1", name: "log_set", argumentsJSON: logJSON), .completed],
                            [.textDelta("confirm this set"), .completed],
                            [.textDelta("continued"), .completed]]   // the continuation after confirming B
        m.input = "log a bench set"; m.sendTapped()
        await wait { m.thread.count == 2 && (m.thread.last?.proposals.contains { $0.state == .pending } ?? false) }

        let exB = try XCTUnwrap(m.thread.last)
        let cardB = try XCTUnwrap(exB.proposals.first { $0.command == .logSet })
        let sendsBefore = provider.sendCount
        m.confirmWrite(exB.id, cardB.id)      // confirm B — A's stale card is on an EARLIER exchange
        await wait { provider.sendCount > sendsBefore }

        // A continuation fired despite exchange A still holding a pending card (the device stall is gone).
        XCTAssertEqual(provider.sendCount, sendsBefore + 1, "the current task's confirm fired its continuation")
        let last = try XCTUnwrap(provider.requests.last).messages
        XCTAssertEqual(role(of: try XCTUnwrap(last.last)), .system)
        XCTAssertTrue(content(of: last.last!).contains("CONTINUATION"), "and it is the continuation turn")
        XCTAssertTrue(m.thread.first?.proposals.contains { $0.state == .pending } ?? false,
                      "exchange A's stale card is still pending — it simply no longer blocks the task")
    }
}
