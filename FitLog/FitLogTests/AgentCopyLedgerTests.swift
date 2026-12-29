import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.3c FIDELITY, the parts that outlived the step-by-step copy's ledger (the ledger itself is gone — a copy is
/// one card, coach.md C20; the class keeps its name): read-parity (per-set setKind + rir visible in the read tool and
/// the ambient block) and the narrowed pending check (a stale card on an earlier exchange no longer stalls a
/// continuation).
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
    /// shape that collapsed on device. `singleSet` gives a 1-working-set source.
    /// Keys are REAL canonical pull-up keys (both dimensions, sorted).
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
        let logJSON = "{\"sessionId\":\"\(active.id.uuidString)\",\"exerciseId\":\"bench_press\",\"variationKey\":\"bench_press|angle=flat|equipment=barbell\",\"reps\":5,\"load\":60,\"loadUnit\":\"kg\"}"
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
