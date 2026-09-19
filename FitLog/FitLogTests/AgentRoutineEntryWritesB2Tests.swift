import XCTest
import SwiftData
@testable import FitLog

/// Deterministic proof for Family 4 B2 — the three routine-ENTRY confirmable agent write tools
/// (add_entry / remove_entry / reorder_entries) + the attributes→variationKey pipeline
/// (`RoutineEntryKeyBuilder`). NO API, NO network, normal suite (LOCKED #5).
///
/// Effect assertions are BEFORE/AFTER (the finish_session block-flip idiom) so a no-op write fails the
/// AFTER assertion; reject/gone assertions assert NO write. Structured for plant-and-catch; the live RED is
/// observed in a separate post-gate prompt.
@MainActor
final class AgentRoutineEntryWritesB2Tests: XCTestCase {

    private func freshStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func entries(_ ctx: ModelContext, _ routine: Routine) throws -> [RoutineExercise] {
        try WorkoutRepository(context: ctx).entries(for: routine)
    }

    // MARK: - Key pipeline (RoutineEntryKeyBuilder) — the new surface

    func testKey_fullValidAttributes_matchesGeneratorOnTheCompleteDict() {
        let attrs = ["angle": "Flat", "equipment": "Barbell"]
        let expected = VariationKeyGenerator.key(exerciseID: "bench_press", attributes: attrs)
        XCTAssertEqual(RoutineEntryKeyBuilder.build(exerciseID: "bench_press", attributes: attrs),
                       .built(expected))
        XCTAssertEqual(expected, "bench_press|angle=flat|equipment=barbell", "byte-stable canonical key")
    }

    func testKey_partialDict_defaultFillsTheOmittedDimension() {
        // Omit equipment → it must be filled with its default (Barbell) so the key shape matches the UI's.
        XCTAssertEqual(RoutineEntryKeyBuilder.build(exerciseID: "bench_press", attributes: ["angle": "Incline"]),
                       .built("bench_press|angle=incline|equipment=barbell"))
    }

    func testKey_zeroDimensionExercise_bareKey_evenWithStrayAttributes() {
        XCTAssertEqual(RoutineEntryKeyBuilder.build(exerciseID: "dip", attributes: [:]), .built("dip"))
        XCTAssertEqual(RoutineEntryKeyBuilder.build(exerciseID: "dip", attributes: ["angle": "Flat"]), .built("dip"),
                       "a dip's stray attributes are ignored → bare key")
    }

    func testKey_illegalValue_rejects() {
        if case .rejected = RoutineEntryKeyBuilder.build(exerciseID: "bench_press", attributes: ["angle": "Sideways"]) {
            // ok
        } else { XCTFail("an illegal option value must reject") }
    }

    func testKey_unknownDimensionKey_rejects() {
        if case .rejected = RoutineEntryKeyBuilder.build(exerciseID: "bench_press", attributes: ["color": "red"]) {
            // ok
        } else { XCTFail("an unknown dimension key must reject") }
    }

    func testKey_unknownExercise_rejects() {
        if case .rejected = RoutineEntryKeyBuilder.build(exerciseID: "not_an_exercise", attributes: [:]) {
            // ok
        } else { XCTFail("an unknown exercise must reject") }
    }

    func testKey_normalization_displayValueWithSpaceAndCase_acceptedAndNormalized() {
        // squat bar_position "Low bar" is a legal display option → accepted; key stores the normalized form.
        XCTAssertEqual(RoutineEntryKeyBuilder.build(exerciseID: "squat", attributes: ["bar_position": "low BAR"]),
                       .built("squat|bar_position=low_bar"))
    }

    // MARK: - add_entry — repo effect + duplicates allowed

    func testAddEntry_appendsWithBuiltKey() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let r = try repo.createRoutine(name: "Push")
        XCTAssertEqual(try entries(ctx, r).count, 0, "PLANT-BEFORE: no entries")

        XCTAssertEqual(try ConfirmedAgentWrite.confirmAddEntry(
            AddEntryArgs(routineID: r.id.uuidString, exerciseID: "bench_press", attributes: ["angle": "Incline"]),
            context: ctx, executor: executor), .done)

        let after = try entries(ctx, r)
        XCTAssertEqual(after.count, 1, "PLANT-AFTER: one entry (RED if add no-ops)")
        XCTAssertEqual(after.first?.exerciseID, "bench_press")
        XCTAssertEqual(after.first?.variationKey, "bench_press|angle=incline|equipment=barbell",
                       "the built + default-filled canonical key is stored")
        XCTAssertEqual(after.first?.orderIndex, 0)
    }

    func testAddEntry_duplicate_bothInserted_distinctIds() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let r = try repo.createRoutine(name: "Push")
        let args = AddEntryArgs(routineID: r.id.uuidString, exerciseID: "dip", attributes: [:])
        XCTAssertEqual(try ConfirmedAgentWrite.confirmAddEntry(args, context: ctx, executor: executor), .done)
        XCTAssertEqual(try ConfirmedAgentWrite.confirmAddEntry(args, context: ctx, executor: executor), .done)

        let after = try entries(ctx, r)
        XCTAssertEqual(after.count, 2, "duplicates are ALLOWED (LOCKED routines #4)")
        XCTAssertEqual(Set(after.map { $0.id }).count, 2, "each entry has its own id")
        XCTAssertEqual(Set(after.map { $0.variationKey }), ["dip"], "same variation")
    }

    // MARK: - remove_entry — repo effect + cross-routine scoping

    func testRemoveEntry_removesTheEntry() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let r = try repo.createRoutine(name: "Push")
        let entry = try repo.addEntry(to: r, exerciseID: "dip", variationKey: "dip")
        XCTAssertEqual(try entries(ctx, r).count, 1, "PLANT-BEFORE")

        XCTAssertEqual(try ConfirmedAgentWrite.confirmRemoveEntry(
            RemoveEntryArgs(routineID: r.id.uuidString, entryID: entry.id.uuidString),
            context: ctx, executor: executor), .done)
        XCTAssertEqual(try entries(ctx, r).count, 0, "PLANT-AFTER: entry gone (RED if remove no-ops)")
    }

    func testRemoveEntry_crossRoutineMismatch_noWrite() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let a = try repo.createRoutine(name: "A")
        let b = try repo.createRoutine(name: "B")
        let entryInA = try repo.addEntry(to: a, exerciseID: "dip", variationKey: "dip")

        // Name routine B but pass A's entry id → the scoping guard must refuse (no write).
        XCTAssertEqual(try ConfirmedAgentWrite.confirmRemoveEntry(
            RemoveEntryArgs(routineID: b.id.uuidString, entryID: entryInA.id.uuidString),
            context: ctx, executor: executor), .gone(ConfirmedAgentWrite.routineEntryGoneMessage))
        XCTAssertEqual(try entries(ctx, a).count, 1, "A's entry is untouched by a cross-routine remove")
    }

    // MARK: - reorder_entries — repo effect + per-routine permutation guard

    func testReorderEntries_appliesNewOrder() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let r = try repo.createRoutine(name: "Push")
        let e0 = try repo.addEntry(to: r, exerciseID: "bench_press", variationKey: "bench_press|angle=flat|equipment=barbell")
        let e1 = try repo.addEntry(to: r, exerciseID: "dip", variationKey: "dip")
        let e2 = try repo.addEntry(to: r, exerciseID: "squat", variationKey: "squat|bar_position=low_bar")
        XCTAssertEqual(try entries(ctx, r).map { $0.exerciseID }, ["bench_press", "dip", "squat"], "PLANT-BEFORE")

        XCTAssertEqual(try ConfirmedAgentWrite.confirmReorderEntries(
            ReorderEntriesArgs(routineID: r.id.uuidString,
                               orderedEntryIDs: [e2.id.uuidString, e0.id.uuidString, e1.id.uuidString]),
            context: ctx, executor: executor), .done)
        XCTAssertEqual(try entries(ctx, r).map { $0.exerciseID }, ["squat", "bench_press", "dip"],
                       "PLANT-AFTER: new order (RED if reorder no-ops)")
    }

    func testReorderEntries_nonPermutation_missingExtraDuplicateForeign_rejectNoWrite() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let a = try repo.createRoutine(name: "A")
        let e0 = try repo.addEntry(to: a, exerciseID: "dip", variationKey: "dip")
        let e1 = try repo.addEntry(to: a, exerciseID: "squat", variationKey: "squat|bar_position=low_bar")
        let b = try repo.createRoutine(name: "B")
        let foreign = try repo.addEntry(to: b, exerciseID: "dip", variationKey: "dip")
        let base = ["dip", "squat"]

        func expectReject(_ ids: [String], _ label: String) throws {
            let outcome = try ConfirmedAgentWrite.confirmReorderEntries(
                ReorderEntriesArgs(routineID: a.id.uuidString, orderedEntryIDs: ids),
                context: ctx, executor: executor)
            XCTAssertEqual(outcome, .rejected(ConfirmedAgentWrite.reorderEntriesNonPermutationMessage), label)
            XCTAssertEqual(try entries(ctx, a).map { $0.exerciseID }, base, "\(label): A's order is untouched")
        }
        try expectReject([e0.id.uuidString], "missing id")
        try expectReject([e0.id.uuidString, e1.id.uuidString, UUID().uuidString], "extra/unknown id")
        try expectReject([e0.id.uuidString, e0.id.uuidString, e1.id.uuidString], "duplicate id")
        // FOREIGN: an entry id from routine B must not slip into A's reorder.
        try expectReject([e0.id.uuidString, e1.id.uuidString, foreign.id.uuidString], "foreign (cross-routine) id")
        XCTAssertEqual(try entries(ctx, b).count, 1, "routine B is untouched by A's reorder attempts")
    }

    // MARK: - Token gate (per tool): .agent + confirmable + no token THROWS

    func testTokenGate_allThreeEntryTools_agentWithoutToken_throw() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let r = try repo.createRoutine(name: "Push")
        let entry = try repo.addEntry(to: r, exerciseID: "dip", variationKey: "dip")

        func expectGate(_ command: WriteCommand, _ body: () throws -> Void) {
            XCTAssertThrowsError(try body(), "\(command.rawValue) on .agent without a token must throw") { error in
                guard case WriteGateError.confirmationRequired(let cmd) = error else {
                    return XCTFail("expected confirmationRequired, got \(error)")
                }
                XCTAssertEqual(cmd, command)
            }
        }
        expectGate(.addRoutineEntry) { try executor.addEntry(to: r, exerciseID: "dip", variationKey: "dip", origin: .agent) }
        expectGate(.removeRoutineEntry) { try executor.removeEntry(entry, origin: .agent) }
        expectGate(.reorderRoutineEntries) { try executor.reorderEntries([entry], origin: .agent) }
        XCTAssertEqual(try entries(ctx, r).count, 1, "no gated call wrote (the seed entry is the only one)")
    }

    // MARK: - Re-resolve GONE: a since-deleted routine/entry writes NOTHING

    func testAddEntry_goneRoutine_noWrite() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let r = try repo.createRoutine(name: "Doomed")
        let staleID = r.id.uuidString
        try repo.deleteRoutine(r)
        XCTAssertEqual(try ConfirmedAgentWrite.confirmAddEntry(
            AddEntryArgs(routineID: staleID, exerciseID: "dip", attributes: [:]),
            context: ctx, executor: executor), .gone(ConfirmedAgentWrite.routineGoneMessage))
    }

    func testRemoveEntry_goneEntry_noWrite() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let r = try repo.createRoutine(name: "Push")
        let entry = try repo.addEntry(to: r, exerciseID: "dip", variationKey: "dip")
        let staleEntryID = entry.id.uuidString
        try repo.removeEntry(entry)
        XCTAssertEqual(try ConfirmedAgentWrite.confirmRemoveEntry(
            RemoveEntryArgs(routineID: r.id.uuidString, entryID: staleEntryID),
            context: ctx, executor: executor), .gone(ConfirmedAgentWrite.routineEntryGoneMessage))
        XCTAssertEqual(try entries(ctx, r).count, 0)
    }

    func testReorderEntries_goneRoutine_rejectNoWrite() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let r = try repo.createRoutine(name: "Doomed")
        let e0 = try repo.addEntry(to: r, exerciseID: "dip", variationKey: "dip")
        let e1 = try repo.addEntry(to: r, exerciseID: "squat", variationKey: "squat|bar_position=low_bar")
        let staleOrder = [e1.id.uuidString, e0.id.uuidString]
        let staleRoutineID = r.id.uuidString
        try repo.deleteRoutine(r)
        XCTAssertEqual(try ConfirmedAgentWrite.confirmReorderEntries(
            ReorderEntriesArgs(routineID: staleRoutineID, orderedEntryIDs: staleOrder),
            context: ctx, executor: executor), .rejected(ConfirmedAgentWrite.routineGoneMessage))
    }
}
