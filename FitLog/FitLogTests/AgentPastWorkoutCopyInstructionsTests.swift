import XCTest
import SwiftData
@testable import FitLog

/// The copy instructions follow C19 as amended (feature "coach-edit-finished-workout", slice 5, P15): a finished
/// workout can now be edited through a Coach card that names its date, so neither the copy signal of a running copy
/// nor `start_session`'s description may still say "a finished workout can't be edited" or forbid offering the change
/// afterwards. Both still forbid agreeing to or claiming a change DURING the copy. String-level only: these are
/// model-facing instructions, and whether the model follows them is the device proof.
///
/// NO live network (LOCKED #5) — a scripted provider that never reaches a server.
@MainActor
final class AgentPastWorkoutCopyInstructionsTests: XCTestCase {

    // MARK: - Stubs and harness (re-declared from AgentCopyContinuationTests, whose helpers are private)

    @MainActor final class OkProvider: LLMProvider {
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            AsyncThrowingStream<LLMEvent, Error> { c in
                c.yield(.textDelta("ok")); c.yield(.completed); c.finish()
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

    /// A FINISHED two-set source with real canonical keys, so every ledger target is resolvable.
    private func seedSource(_ ctx: ModelContext) throws -> UUID {
        let s = WorkoutSession(dayKey: "2026-11-23", status: "finished")
        ctx.insert(s)
        ctx.insert(WorkoutSet(sessionID: s.id, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell",
                              externalLoadKg: 60, reps: 8, rir: 2, orderIndex: 0,
                              setKind: "working", loadMode: "external"))
        ctx.insert(WorkoutSet(sessionID: s.id, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell",
                              externalLoadKg: 60, reps: 7, rir: 1, orderIndex: 1,
                              setKind: "working", loadMode: "external"))
        try ctx.save()
        return s.id
    }

    /// Starts a copy of the seeded source (the confirm builds the ledger synchronously) and returns the model.
    private func runningCopy(_ ctx: ModelContext) throws -> (model: CoachModel, start: WriteProposal) {
        let source = try seedSource(ctx)
        let start = WriteProposal(command: .startSession,
                                  payload: .startSession(StartSessionArgs(sourceSessionID: source.uuidString)),
                                  summary: "Start workout")
        let provider = OkProvider()
        let m = CoachModel(context: ctx, consent: granted(), makeProvider: { provider },
                           phase: .completed, answer: "ok", question: "copy my last workout", pendingWrites: [start])
        m.confirmWrite(m.thread.last!.id, start.id)
        XCTAssertTrue(m.isCopyActive, "sanity: the copy is running")
        return (m, start)
    }

    // MARK: - P15 — the copy signal of a running copy

    /// PLANT: put the old sentence back in the copy guard, or drop "never during the copy" from it → RED.
    func testCopySignal_noFinishedWorkoutClaim_mayOfferTheChangeOnlyAfterTheCopy() throws {
        let ctx = try makeContext()
        let (m, start) = try runningCopy(ctx)
        let signals = [m.continuationSignal(forConfirmed: start), m.copyResumeSignal()]
        for signal in signals {
            XCTAssertTrue(signal.contains("COPYING A WORKOUT"), "sanity: a copy signal — got \(signal)")
            XCTAssertFalse(signal.contains("a finished workout can't be edited"), signal)
            XCTAssertFalse(signal.contains("do NOT offer"), signal)
            XCTAssertTrue(signal.contains(
                "you MAY add that the set can be changed once the copied workout is finished, and you make that change ONLY then, never during the copy"),
                signal)
            XCTAssertTrue(signal.contains("do NOT claim such a change was made"), signal)
        }
    }

    // MARK: - P15 — start_session's description

    /// PLANT: put the old sentence back in `start_session`'s description → RED.
    func testStartSessionDescription_noFinishedWorkoutClaim_maySayTheSetCanBeChangedAfterwards() throws {
        let ctx = try makeContext()
        let exec = WriteToolExecutor(context: ctx, sink: WriteProposalSink(),
                                     displayUnitProvider: FixedDisplayUnitProvider("kg"))
        let description = try XCTUnwrap(exec.schemas.first { $0.name == "start_session" }?.description,
                                        "start_session schema is present")
        XCTAssertFalse(description.contains("a finished workout can't be edited"), description)
        XCTAssertFalse(description.contains("do NOT offer"), description)
        XCTAssertTrue(description.contains(
            "you MAY say that the set can be changed once the copied workout is finished"), description)
        XCTAssertTrue(description.contains("do NOT claim it was applied"), description)
    }
}
