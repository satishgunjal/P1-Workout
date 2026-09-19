import XCTest
import SwiftData
@testable import FitLog

/// Deterministic proof for Family 4 B4 — the five FROZEN custom-exercise confirmable agent write tools
/// (set_custom_exercise_dimensions / set_custom_exercise_loadKind / delete_custom_exercise /
/// archive_custom_exercise / unarchive_custom_exercise) + the freeze-first reference-count logic. NO API,
/// NO network, normal suite (LOCKED #5).
///
/// The has-refs state is built INLINE (createCustomExercise then insert a WorkoutSet with exerciseID == ex.id,
/// as CustomExerciseTests does). Effect assertions are BEFORE/AFTER; reject/gone assertions assert NO write.
/// Structured for plant-and-catch; live RED is a separate post-gate step.
@MainActor
final class AgentCustomExerciseFrozenWritesB4Tests: XCTestCase {

    private func freshStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func customs(_ ctx: ModelContext) throws -> [CustomExercise] {
        try WorkoutRepository(context: ctx).customExercises(includeArchived: true)
    }

    /// Insert ONE finished WorkoutSet referencing `ex.id`, taking the exercise to `refs == 1`.
    private func addReference(_ ex: CustomExercise, in ctx: ModelContext) throws {
        let sid = UUID()
        ctx.insert(WorkoutSession(id: sid, dayKey: "2026-06-11", status: "finished"))
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: ex.id, variationKey: ex.id,
                              externalLoadKg: 60, reps: 5, orderIndex: 0, loadMode: LoadMode.external.rawValue))
        try ctx.save()
    }

    private func dimRow(_ label: String, _ options: [String]) -> CustomExerciseCreateValidator.DimRow {
        CustomExerciseCreateValidator.DimRow(label: label, options: options)
    }

    private func assertRejected(_ o: ConfirmedAgentWrite.RoutineWriteOutcome, _ label: String) {
        if case .rejected = o { return }
        XCTFail("\(label): expected .rejected, got \(o)")
    }
    private func assertGone(_ o: ConfirmedAgentWrite.RoutineWriteOutcome, _ label: String) {
        if case .gone = o { return }
        XCTFail("\(label): expected .gone, got \(o)")
    }

    // MARK: - set_custom_exercise_dimensions — freeze-first

    func testSetDimensions_atZeroRefs_writes() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let ex = try repo.createCustomExercise(name: "Row", dimensions: [], loadType: "barbell", loadKind: "external")
        XCTAssertEqual(ex.dimensionsJSON, "[]", "PLANT-BEFORE")
        XCTAssertEqual(try ConfirmedAgentWrite.confirmSetCustomExerciseDimensions(
            SetCustomExerciseDimensionsArgs(exerciseID: ex.id, dimensions: [dimRow("Grip", ["Wide", "Narrow"])]),
            context: ctx, executor: executor), .done)
        let after = try XCTUnwrap(try customs(ctx).first)
        XCTAssertEqual(after.dimensions, [Dimension(key: "grip", label: "Grip",
                                                    options: ["Wide", "Narrow"], defaultValue: "Wide")],
                       "PLANT-AFTER: variations set (RED if no-op)")
    }

    func testSetDimensions_atOneOrMoreRefs_frozenRejectNoWrite() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let ex = try repo.createCustomExercise(name: "Row", dimensions: [], loadType: "barbell", loadKind: "external")
        try addReference(ex, in: ctx)
        let before = ex.dimensionsJSON
        assertRejected(try ConfirmedAgentWrite.confirmSetCustomExerciseDimensions(
            SetCustomExerciseDimensionsArgs(exerciseID: ex.id, dimensions: [dimRow("Grip", ["Wide"])]),
            context: ctx, executor: executor), "frozen dimensions")
        XCTAssertEqual(ex.dimensionsJSON, before, "no write while frozen")
    }

    func testSetDimensions_labelWithoutOptions_atZeroRefs_rejectNoWrite() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let ex = try repo.createCustomExercise(name: "Row", dimensions: [], loadType: "barbell", loadKind: "external")
        assertRejected(try ConfirmedAgentWrite.confirmSetCustomExerciseDimensions(
            SetCustomExerciseDimensionsArgs(exerciseID: ex.id, dimensions: [dimRow("Grip", [])]),
            context: ctx, executor: executor), "label without options")
        XCTAssertEqual(ex.dimensionsJSON, "[]", "no write on invalid dimensions")
    }

    /// CONFIRM-TIME BACKSTOP: 0 refs at propose, then a set is logged before confirm → the confirm re-read
    /// catches it and rejects, NO write, NO repo throw reaching the generic catch.
    func testSetDimensions_confirmTimeBackstop_refsAppearBeforeConfirm_rejectNoWrite() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let ex = try repo.createCustomExercise(name: "Row", dimensions: [], loadType: "barbell", loadKind: "external")
        // Propose-time: refs == 0 (an edit would be allowed).
        XCTAssertEqual(try repo.referenceCount(forExerciseID: ex.id), 0)
        // A set is logged between propose and confirm.
        try addReference(ex, in: ctx)
        let before = ex.dimensionsJSON
        assertRejected(try ConfirmedAgentWrite.confirmSetCustomExerciseDimensions(
            SetCustomExerciseDimensionsArgs(exerciseID: ex.id, dimensions: [dimRow("Grip", ["Wide"])]),
            context: ctx, executor: executor), "confirm-time backstop")
        XCTAssertEqual(ex.dimensionsJSON, before, "no write when refs appear before confirm")
    }

    // MARK: - set_custom_exercise_loadKind — freeze-first + loadType pairing

    func testSetLoadKind_atZeroRefs_updatesLoadKindAndDerivedLoadType_external() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let ex = try repo.createCustomExercise(name: "Ex", dimensions: [], loadType: "bodyweight", loadKind: "band")
        XCTAssertEqual(try ConfirmedAgentWrite.confirmSetCustomExerciseLoadKind(
            SetCustomExerciseLoadKindArgs(exerciseID: ex.id, loadKind: "external"),
            context: ctx, executor: executor), .done)
        let after = try XCTUnwrap(try customs(ctx).first)
        XCTAssertEqual(after.loadKind, "external", "PLANT-AFTER: loadKind set (RED if no-op)")
        XCTAssertEqual(after.loadType, "barbell", "derived loadType (external → barbell), not stale")
    }

    func testSetLoadKind_atZeroRefs_bodyweightKind_derivesBodyweightLoadType() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let ex = try repo.createCustomExercise(name: "Ex", dimensions: [], loadType: "barbell", loadKind: "external")
        XCTAssertEqual(try ConfirmedAgentWrite.confirmSetCustomExerciseLoadKind(
            SetCustomExerciseLoadKindArgs(exerciseID: ex.id, loadKind: "stack"),
            context: ctx, executor: executor), .done)
        let after = try XCTUnwrap(try customs(ctx).first)
        XCTAssertEqual(after.loadKind, "stack")
        XCTAssertEqual(after.loadType, "bodyweight", "derived loadType (stack → bodyweight)")
    }

    func testSetLoadKind_atOneOrMoreRefs_frozenRejectNoWrite() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let ex = try repo.createCustomExercise(name: "Ex", dimensions: [], loadType: "barbell", loadKind: "external")
        try addReference(ex, in: ctx)
        assertRejected(try ConfirmedAgentWrite.confirmSetCustomExerciseLoadKind(
            SetCustomExerciseLoadKindArgs(exerciseID: ex.id, loadKind: "band"),
            context: ctx, executor: executor), "frozen loadKind")
        XCTAssertEqual(ex.loadKind, "external", "no write while frozen")
        XCTAssertEqual(ex.loadType, "barbell", "loadType unchanged too")
    }

    func testSetLoadKind_illegalKind_rejectNoWrite() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let ex = try repo.createCustomExercise(name: "Ex", dimensions: [], loadType: "barbell", loadKind: "external")
        assertRejected(try ConfirmedAgentWrite.confirmSetCustomExerciseLoadKind(
            SetCustomExerciseLoadKindArgs(exerciseID: ex.id, loadKind: "cable"),
            context: ctx, executor: executor), "illegal loadKind")
        XCTAssertEqual(ex.loadKind, "external", "no write on illegal kind")
    }

    // MARK: - delete_custom_exercise — freeze-first, refuse-and-offer

    func testDelete_atZeroRefs_removesRow() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let ex = try repo.createCustomExercise(name: "Unused", dimensions: [], loadType: "barbell", loadKind: "external")
        XCTAssertEqual(try customs(ctx).count, 1, "PLANT-BEFORE")
        XCTAssertEqual(try ConfirmedAgentWrite.confirmDeleteCustomExercise(
            CustomExerciseTargetArgs(exerciseID: ex.id), context: ctx, executor: executor), .done)
        XCTAssertEqual(try customs(ctx).count, 0, "PLANT-AFTER: row deleted (RED if no-op)")
    }

    func testDelete_atOneOrMoreRefs_refusesNamingArchive_noWrite() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let ex = try repo.createCustomExercise(name: "Used", dimensions: [], loadType: "barbell", loadKind: "external")
        try addReference(ex, in: ctx)
        let outcome = try ConfirmedAgentWrite.confirmDeleteCustomExercise(
            CustomExerciseTargetArgs(exerciseID: ex.id), context: ctx, executor: executor)
        assertRejected(outcome, "delete with refs")
        if case .rejected(let m) = outcome {
            XCTAssertTrue(m.lowercased().contains("archive"), "reject names archive as the alternative")
        }
        XCTAssertEqual(try customs(ctx).count, 1, "row survives a refused delete")
        XCTAssertFalse(try XCTUnwrap(try customs(ctx).first).isArchived, "refused delete does NOT auto-archive")
    }

    /// CONFIRM-TIME BACKSTOP for delete: 0 refs at propose, a set logged before confirm → reject, row survives.
    func testDelete_confirmTimeBackstop_refsAppearBeforeConfirm_rejectNoWrite() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let ex = try repo.createCustomExercise(name: "Row", dimensions: [], loadType: "barbell", loadKind: "external")
        XCTAssertEqual(try repo.referenceCount(forExerciseID: ex.id), 0)
        try addReference(ex, in: ctx)
        assertRejected(try ConfirmedAgentWrite.confirmDeleteCustomExercise(
            CustomExerciseTargetArgs(exerciseID: ex.id), context: ctx, executor: executor), "delete confirm-time backstop")
        XCTAssertEqual(try customs(ctx).count, 1, "row survives when refs appear before confirm")
    }

    // MARK: - archive / unarchive — NOT ref-gated

    func testArchive_withReferences_succeeds_notGated() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let ex = try repo.createCustomExercise(name: "Used", dimensions: [], loadType: "barbell", loadKind: "external")
        try addReference(ex, in: ctx)   // refs ≥ 1 — would BLOCK a delete, must NOT block archive
        XCTAssertFalse(ex.isArchived, "PLANT-BEFORE")
        XCTAssertEqual(try ConfirmedAgentWrite.confirmArchiveCustomExercise(
            CustomExerciseTargetArgs(exerciseID: ex.id), context: ctx, executor: executor), .done)
        XCTAssertTrue(try XCTUnwrap(try customs(ctx).first).isArchived, "PLANT-AFTER: archived despite references")
    }

    func testUnarchive_clearsArchivedAt() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let ex = try repo.createCustomExercise(name: "Ex", dimensions: [], loadType: "barbell", loadKind: "external")
        try repo.archiveCustomExercise(ex)
        XCTAssertTrue(ex.isArchived, "PLANT-BEFORE")
        XCTAssertEqual(try ConfirmedAgentWrite.confirmUnarchiveCustomExercise(
            CustomExerciseTargetArgs(exerciseID: ex.id), context: ctx, executor: executor), .done)
        XCTAssertFalse(try XCTUnwrap(try customs(ctx).first).isArchived, "PLANT-AFTER: unarchived (RED if no-op)")
    }

    // MARK: - re-resolve gone (bundled + since-deleted), per op

    func testAllOps_bundledId_gone_noWrite() throws {
        let ctx = try freshStore()
        let executor = WriteCommandExecutor(context: ctx)
        assertGone(try ConfirmedAgentWrite.confirmSetCustomExerciseDimensions(
            SetCustomExerciseDimensionsArgs(exerciseID: "bench_press", dimensions: []), context: ctx, executor: executor), "dims bundled")
        assertGone(try ConfirmedAgentWrite.confirmSetCustomExerciseLoadKind(
            SetCustomExerciseLoadKindArgs(exerciseID: "bench_press", loadKind: "stack"), context: ctx, executor: executor), "loadKind bundled")
        assertGone(try ConfirmedAgentWrite.confirmDeleteCustomExercise(
            CustomExerciseTargetArgs(exerciseID: "bench_press"), context: ctx, executor: executor), "delete bundled")
        assertGone(try ConfirmedAgentWrite.confirmArchiveCustomExercise(
            CustomExerciseTargetArgs(exerciseID: "bench_press"), context: ctx, executor: executor), "archive bundled")
        assertGone(try ConfirmedAgentWrite.confirmUnarchiveCustomExercise(
            CustomExerciseTargetArgs(exerciseID: "bench_press"), context: ctx, executor: executor), "unarchive bundled")
        XCTAssertEqual(try customs(ctx).count, 0, "nothing created/changed")
    }

    func testAllOps_sinceDeletedId_gone() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let ex = try repo.createCustomExercise(name: "Doomed", dimensions: [], loadType: "barbell", loadKind: "external")
        let staleID = ex.id
        try repo.deleteCustomExercise(ex)
        assertGone(try ConfirmedAgentWrite.confirmSetCustomExerciseDimensions(
            SetCustomExerciseDimensionsArgs(exerciseID: staleID, dimensions: []), context: ctx, executor: executor), "dims gone")
        assertGone(try ConfirmedAgentWrite.confirmSetCustomExerciseLoadKind(
            SetCustomExerciseLoadKindArgs(exerciseID: staleID, loadKind: "stack"), context: ctx, executor: executor), "loadKind gone")
        assertGone(try ConfirmedAgentWrite.confirmDeleteCustomExercise(
            CustomExerciseTargetArgs(exerciseID: staleID), context: ctx, executor: executor), "delete gone")
        assertGone(try ConfirmedAgentWrite.confirmArchiveCustomExercise(
            CustomExerciseTargetArgs(exerciseID: staleID), context: ctx, executor: executor), "archive gone")
        assertGone(try ConfirmedAgentWrite.confirmUnarchiveCustomExercise(
            CustomExerciseTargetArgs(exerciseID: staleID), context: ctx, executor: executor), "unarchive gone")
    }

    // MARK: - Token gate (per op, all five)

    func testTokenGate_allFiveOps_agentWithoutToken_throw() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let ex = try repo.createCustomExercise(name: "Ex", dimensions: [], loadType: "barbell", loadKind: "external")

        func expectGate(_ command: WriteCommand, _ body: () throws -> Void) {
            XCTAssertThrowsError(try body(), "\(command.rawValue) on .agent without a token must throw") { error in
                guard case WriteGateError.confirmationRequired(let cmd) = error else {
                    return XCTFail("expected confirmationRequired, got \(error)")
                }
                XCTAssertEqual(cmd, command)
            }
        }
        expectGate(.setCustomExerciseDimensions) { try executor.setCustomExerciseDimensions(ex, to: [], origin: .agent) }
        expectGate(.setCustomExerciseLoadKind) { try executor.setCustomExerciseLoadKind(ex, to: "stack", origin: .agent) }
        expectGate(.archiveCustomExercise) { try executor.archiveCustomExercise(ex, origin: .agent) }
        expectGate(.unarchiveCustomExercise) { try executor.unarchiveCustomExercise(ex, origin: .agent) }
        expectGate(.deleteCustomExercise) { try executor.deleteCustomExercise(ex, origin: .agent) }

        XCTAssertEqual(try customs(ctx).count, 1, "no gated call wrote (only the seed exists)")
        XCTAssertEqual(ex.loadKind, "external", "the seed was not mutated by a gated call")
    }
}
