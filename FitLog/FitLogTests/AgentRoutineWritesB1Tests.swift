import XCTest
import SwiftData
@testable import FitLog

/// Deterministic proof for Family 4 B1 — the four routine-level confirmable agent write tools
/// (create / rename / delete / reorder routines). NO API, NO network, in the normal suite (LOCKED #5).
///
/// Shape mirrors `AgentFinishSessionTests`: an in-memory store, the real `WriteCommandExecutor`, and the
/// `ConfirmedAgentWrite.confirm*` mint sites. Effect assertions are BEFORE/AFTER (the finish_session
/// block-flip idiom) so a no-op write fails the AFTER assertion — the plant-and-catch structure.
@MainActor
final class AgentRoutineWritesB1Tests: XCTestCase {

    private func freshStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// Routine names in the repository's stable `sortOrder` order — the observable order for reorder proof.
    private func names(_ ctx: ModelContext) throws -> [String] {
        try WorkoutRepository(context: ctx).allRoutines().map(\.name)
    }

    private func routineExerciseCount(_ ctx: ModelContext) throws -> Int {
        try ctx.fetch(FetchDescriptor<RoutineExercise>()).count
    }

    // MARK: - Token gate (per tool): .agent + confirmable + no token THROWS, writes NOTHING

    func testTokenGate_allFourTools_agentWithoutToken_throwConfirmationRequired() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let a = try repo.createRoutine(name: "A")
        let b = try repo.createRoutine(name: "B")

        func expectGate(_ command: WriteCommand, _ body: () throws -> Void) {
            XCTAssertThrowsError(try body(), "\(command.rawValue) on .agent without a token must throw") { error in
                guard case WriteGateError.confirmationRequired(let cmd) = error else {
                    return XCTFail("expected confirmationRequired, got \(error)")
                }
                XCTAssertEqual(cmd, command)
            }
        }
        expectGate(.createRoutine) { try executor.createRoutine(name: "C", origin: .agent) }
        expectGate(.renameRoutine) { try executor.renameRoutine(a, to: "A2", origin: .agent) }
        expectGate(.reorderRoutines) { try executor.reorderRoutines([b, a], origin: .agent) }
        expectGate(.deleteRoutine) { try executor.deleteRoutine(a, origin: .agent) }

        // Nothing was written by any gated call.
        XCTAssertEqual(try names(ctx), ["A", "B"], "no gated call may write")
    }

    // MARK: - Repo effect (per tool) — BEFORE/AFTER (RED if the write no-ops)

    func testCreate_addsRoutine() throws {
        let ctx = try freshStore()
        let executor = WriteCommandExecutor(context: ctx)
        XCTAssertEqual(try names(ctx), [], "PLANT-BEFORE: no routines")
        XCTAssertEqual(try ConfirmedAgentWrite.confirmCreateRoutine(CreateRoutineArgs(name: "Push Day"),
                                                                    context: ctx, executor: executor), .done)
        XCTAssertEqual(try names(ctx), ["Push Day"], "PLANT-AFTER: the routine exists (RED if create no-ops)")
    }

    func testRename_changesName() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let r = try repo.createRoutine(name: "Old")
        XCTAssertEqual(r.name, "Old", "PLANT-BEFORE")
        XCTAssertEqual(try ConfirmedAgentWrite.confirmRenameRoutine(
            RenameRoutineArgs(routineID: r.id.uuidString, newName: "New"), context: ctx, executor: executor), .done)
        XCTAssertEqual(try names(ctx), ["New"], "PLANT-AFTER: renamed (RED if rename no-ops)")
    }

    func testDelete_removesRoutineAndItsEntries() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let r = try repo.createRoutine(name: "Leg Day")
        _ = try repo.addEntry(to: r, exerciseID: "dip", variationKey: "dip")
        _ = try repo.addEntry(to: r, exerciseID: "dip", variationKey: "dip")
        XCTAssertEqual(try names(ctx), ["Leg Day"], "PLANT-BEFORE: routine exists")
        XCTAssertEqual(try routineExerciseCount(ctx), 2, "PLANT-BEFORE: 2 entries")

        XCTAssertEqual(try ConfirmedAgentWrite.confirmDeleteRoutine(
            RoutineTargetArgs(routineID: r.id.uuidString), context: ctx, executor: executor), .done)

        XCTAssertEqual(try names(ctx), [], "PLANT-AFTER: routine gone (RED if delete no-ops)")
        XCTAssertEqual(try routineExerciseCount(ctx), 0,
                       "PLANT-AFTER: entries loop-deleted too, LOCKED #3 (RED if delete no-ops)")
    }

    func testReorder_yieldsNewSortOrder() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let a = try repo.createRoutine(name: "A")
        let b = try repo.createRoutine(name: "B")
        let c = try repo.createRoutine(name: "C")
        XCTAssertEqual(try names(ctx), ["A", "B", "C"], "PLANT-BEFORE: creation order")

        let newOrder = [c.id.uuidString, a.id.uuidString, b.id.uuidString]
        XCTAssertEqual(try ConfirmedAgentWrite.confirmReorderRoutines(
            ReorderRoutinesArgs(orderedRoutineIDs: newOrder), context: ctx, executor: executor), .done)
        XCTAssertEqual(try names(ctx), ["C", "A", "B"], "PLANT-AFTER: reordered (RED if reorder no-ops)")
    }

    // MARK: - Re-resolve GONE: a since-deleted target writes NOTHING

    func testRename_goneRoutine_noWrite() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let r = try repo.createRoutine(name: "Doomed")
        let staleID = r.id.uuidString
        try repo.deleteRoutine(r)

        XCTAssertEqual(try ConfirmedAgentWrite.confirmRenameRoutine(
            RenameRoutineArgs(routineID: staleID, newName: "Nope"), context: ctx, executor: executor),
                       .gone(ConfirmedAgentWrite.routineGoneMessage))
        XCTAssertEqual(try names(ctx), [], "a gone rename writes nothing")
    }

    func testDelete_goneRoutine_noWrite() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let keep = try repo.createRoutine(name: "Keep")
        let doomed = try repo.createRoutine(name: "Doomed")
        let staleID = doomed.id.uuidString
        try repo.deleteRoutine(doomed)

        XCTAssertEqual(try ConfirmedAgentWrite.confirmDeleteRoutine(
            RoutineTargetArgs(routineID: staleID), context: ctx, executor: executor),
                       .gone(ConfirmedAgentWrite.routineGoneMessage))
        XCTAssertEqual(try names(ctx), ["Keep"], "the surviving routine is untouched")
        XCTAssertEqual(keep.name, "Keep")
    }

    func testReorder_referencingDeletedRoutine_rejectsNoWrite() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let a = try repo.createRoutine(name: "A")
        let b = try repo.createRoutine(name: "B")
        let staleOrder = [a.id.uuidString, b.id.uuidString]   // captured while both exist
        try repo.deleteRoutine(b)                              // now the id set is {A}

        // The stale request now carries an EXTRA (deleted) id → non-permutation → reject, no write.
        XCTAssertEqual(try ConfirmedAgentWrite.confirmReorderRoutines(
            ReorderRoutinesArgs(orderedRoutineIDs: staleOrder), context: ctx, executor: executor),
                       .rejected(ConfirmedAgentWrite.reorderNonPermutationMessage))
        XCTAssertEqual(try names(ctx), ["A"], "a stale reorder writes nothing")
    }

    // MARK: - Reject: empty name / non-permutation reorder — writes NOTHING

    func testCreate_emptyName_rejectsNoWrite() throws {
        let ctx = try freshStore()
        let executor = WriteCommandExecutor(context: ctx)
        XCTAssertEqual(try ConfirmedAgentWrite.confirmCreateRoutine(CreateRoutineArgs(name: "   "),
                                                                    context: ctx, executor: executor),
                       .rejected(ConfirmedAgentWrite.routineEmptyNameMessage))
        XCTAssertEqual(try names(ctx), [], "an empty-name create writes nothing")
    }

    func testRename_emptyName_rejectsNoWrite() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let r = try repo.createRoutine(name: "Keep")
        XCTAssertEqual(try ConfirmedAgentWrite.confirmRenameRoutine(
            RenameRoutineArgs(routineID: r.id.uuidString, newName: "\n  "), context: ctx, executor: executor),
                       .rejected(ConfirmedAgentWrite.routineEmptyNameMessage))
        XCTAssertEqual(try names(ctx), ["Keep"], "an empty-name rename writes nothing")
    }

    /// The permutation guard is THE point of reorder: a MISSING id, an EXTRA/unknown id, and a DUPLICATE id
    /// each reject with NO write. (Removing/weakening the guard makes these go RED — the plant-and-catch.)
    func testReorder_nonPermutation_allThreeCases_rejectNoWrite() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let a = try repo.createRoutine(name: "A")
        let b = try repo.createRoutine(name: "B")
        let c = try repo.createRoutine(name: "C")
        let base = ["A", "B", "C"]

        func expectReject(_ ids: [String], _ label: String) throws {
            let outcome = try ConfirmedAgentWrite.confirmReorderRoutines(
                ReorderRoutinesArgs(orderedRoutineIDs: ids), context: ctx, executor: executor)
            XCTAssertEqual(outcome, .rejected(ConfirmedAgentWrite.reorderNonPermutationMessage), label)
            XCTAssertEqual(try names(ctx), base, "\(label): the order is untouched (no partial write)")
        }
        // (a) missing an id
        try expectReject([a.id.uuidString, b.id.uuidString], "missing id")
        // (b) an extra / unknown id
        try expectReject([a.id.uuidString, b.id.uuidString, c.id.uuidString, UUID().uuidString], "extra/unknown id")
        // (c) a duplicate id (members match, count differs)
        try expectReject([a.id.uuidString, a.id.uuidString, b.id.uuidString, c.id.uuidString], "duplicate id")
    }
}
