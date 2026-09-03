import XCTest
import SwiftData
@testable import FitLog

/// Deterministic proof for agent write-tools Slice 3b-1a — change the RIR of an EXISTING set. NO API, NO
/// network, in the normal suite. Rules 14+15: the gate is proven to FIRE without a token (plant-and-catch),
/// the set-gone path writes nothing, and the card summary is built from the FRESH re-resolved live set.
@MainActor
final class AgentSetRIRWriteTests: XCTestCase {

    private func freshStore() throws -> (ModelContext, WorkoutSession) {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let context = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let session = WorkoutSession(dayKey: "2026-09-03")
        context.insert(session)
        try context.save()
        return (context, session)
    }

    /// Insert one working bench set (external, 60 kg × 5, rir 2) and return it.
    @discardableResult
    private func insertSet(_ context: ModelContext, _ session: WorkoutSession,
                           reps: Int = 5, rir: Int? = 2, loadKg: Double? = 60) throws -> WorkoutSet {
        let set = WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: "bench_press",
                             externalLoadKg: loadKg, reps: reps, rir: rir, orderIndex: 1,
                             setKind: "working", loadMode: "external")
        context.insert(set)
        try context.save()
        return set
    }

    private func args(_ set: WorkoutSet, rir: Int?) -> SetRIRArgs {
        SetRIRArgs(target: SetTargetArgs(setID: set.id.uuidString), rir: rir)
    }

    // MARK: - 1. Happy path — confirm re-resolves and writes the new RIR through the chokepoint

    func testConfirm_reResolvesAndWritesNewRIR() throws {
        let (context, session) = try freshStore()
        let set = try insertSet(context, session, rir: 2)
        let executor = WriteCommandExecutor(context: context)

        let updated = try ConfirmedAgentWrite.confirmSetRIR(args(set, rir: 1), context: context, executor: executor)

        XCTAssertNotNil(updated, "the set resolved and was written")
        XCTAssertEqual(set.rir, 1, "the live set's RIR changed to the new value")
        // Persisted (re-fetch to be sure it hit the store).
        let sid = set.id
        let fetched = try XCTUnwrap(try context.fetch(FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.id == sid })).first)
        XCTAssertEqual(fetched.rir, 1)
    }

    // MARK: - 2. KEYSTONE — .agent + confirmable RIR change WITHOUT a token THROWS, writes nothing

    /// The unforgeable token is the ONLY agent write path. The confirm-path test above is the plant: the SAME
    /// executor.updateSetRIR(... origin: .agent ...) DOES write once it carries a token (minted only inside
    /// confirmSetRIR), so the throw here is caused by the missing token, not an unrelated failure.
    func testKeystone_agentRIRWithoutToken_throws_andWritesNothing() throws {
        let (context, session) = try freshStore()
        let set = try insertSet(context, session, rir: 2)
        let executor = WriteCommandExecutor(context: context)

        XCTAssertThrowsError(try executor.updateSetRIR(set, to: 1, origin: .agent)) { error in
            guard case WriteGateError.confirmationRequired(let command) = error else {
                return XCTFail("expected WriteGateError.confirmationRequired, got \(error)")
            }
            XCTAssertEqual(command, .updateSetRIR)
        }
        XCTAssertEqual(set.rir, 2, "the RIR is unchanged — a gated agent write never touched it")
    }

    // MARK: - 3. Set-gone — an id that no longer resolves writes NOTHING, returns nil

    func testSetGone_noMintNoWrite() throws {
        let (context, session) = try freshStore()
        let set = try insertSet(context, session, rir: 2)
        let executor = WriteCommandExecutor(context: context)

        // A target id that is not in the store (the set was deleted between propose and tap).
        let goneArgs = SetRIRArgs(target: SetTargetArgs(setID: UUID().uuidString), rir: 0)
        let result = try ConfirmedAgentWrite.confirmSetRIR(goneArgs, context: context, executor: executor)

        XCTAssertNil(result, "an unresolved set returns nil — the set-gone path")
        XCTAssertEqual(set.rir, 2, "the real set is untouched; nothing was written")
    }

    // MARK: - 4. Clear RIR — nil is a valid write, distinct from 'no change'

    func testClearRIR_writesNilCleanly() throws {
        let (context, session) = try freshStore()
        let set = try insertSet(context, session, rir: 3)
        let executor = WriteCommandExecutor(context: context)

        let updated = try ConfirmedAgentWrite.confirmSetRIR(args(set, rir: nil), context: context, executor: executor)

        XCTAssertNotNil(updated)
        XCTAssertNil(set.rir, "RIR cleared to nil")
    }

    // MARK: - 5. Card summary — built from the FRESH re-resolved live set, not the id-only args

    /// The args carry ONLY the set id + new RIR — no load/reps. So a summary showing the exercise, load and
    /// reps can only have read the LIVE set. Changing the live set's reps changes the summary, proving it.
    func testSummary_readsLiveSet_notArgs() throws {
        let (context, session) = try freshStore()
        let set = try insertSet(context, session, reps: 5, rir: 2, loadKg: 60)

        let summary = ConfirmedAgentWrite.summaryForSetRIR(set: set, newRIR: 1, displayUnit: "kg")
        XCTAssertTrue(summary.contains("Bench Press"), "names the exercise from the live set: \(summary)")
        XCTAssertTrue(summary.contains("× 5"), "shows the live reps: \(summary)")
        XCTAssertTrue(summary.contains("60"), "shows the live load: \(summary)")
        XCTAssertTrue(summary.contains("RIR 2 → 1"), "shows the RIR change from the live current RIR: \(summary)")

        // Prove it reads the LIVE set: mutate reps and the summary follows (an args snapshot could not).
        set.reps = 8
        let after = ConfirmedAgentWrite.summaryForSetRIR(set: set, newRIR: 1, displayUnit: "kg")
        XCTAssertTrue(after.contains("× 8"), "summary reflects the live reps, not a snapshot: \(after)")
    }

    /// The one summary branch the happy/clear tests don't reach: a set with NO current RIR getting one set
    /// (`current == nil`, `newRIR != nil`) → "Set RIR to n". Covers the line the force-unwrap fix touched.
    func testSummary_setRIRFromNil_readsSetRIRTo() throws {
        let set = WorkoutSet(sessionID: UUID(), exerciseID: "bench_press", variationKey: "bench_press",
                             externalLoadKg: 60, reps: 5, rir: nil, orderIndex: 1,
                             setKind: "working", loadMode: "external")
        let summary = ConfirmedAgentWrite.summaryForSetRIR(set: set, newRIR: 2, displayUnit: "kg")
        XCTAssertTrue(summary.contains("Set RIR to 2"), "sets a RIR on a set that had none: \(summary)")
    }

    // MARK: - 6. Origin — the gate is governed by origin (.agent needs a token; .userUI passes through)

    func testOrigin_agentIsGated_userUIPassesThrough() throws {
        let (context, session) = try freshStore()
        let set = try insertSet(context, session, rir: 2)
        let executor = WriteCommandExecutor(context: context)

        // .userUI is its own confirmation — writes with NO token.
        try executor.updateSetRIR(set, to: 4, origin: .userUI)
        XCTAssertEqual(set.rir, 4, ".userUI passes through the gate and writes")

        // The SAME write on .agent without a token is refused — proving origin governs the gate.
        XCTAssertThrowsError(try executor.updateSetRIR(set, to: 0, origin: .agent))
        XCTAssertEqual(set.rir, 4, "the agent attempt wrote nothing")

        // And the agent write DOES land through confirmSetRIR (origin .agent + minted token).
        try ConfirmedAgentWrite.confirmSetRIR(args(set, rir: 1), context: context, executor: executor)
        XCTAssertEqual(set.rir, 1, "the agent write lands only via the minted-token .agent path")
    }
}
