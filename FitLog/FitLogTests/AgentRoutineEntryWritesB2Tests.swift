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

    /// RENAMED 2026-09-30 from testKey_partialDict_defaultFillsTheOmittedDimension — its premise changed. The LOCKED
    /// rule (exercise-catalog.md, amended 2026-09-30): an agent write path must REFUSE an incomplete set rather than
    /// fill it, because no one sees a silently-filled default. Omitting equipment used to fill Barbell; now it is
    /// refused and the reason names every dimension + option. PLANT: default-fill the missing dimension → RED.
    func testKey_partialDict_missingDimensionRefused_neverDefaultFilled() {
        let result = RoutineEntryKeyBuilder.build(exerciseID: "bench_press", attributes: ["angle": "Incline"])
        XCTAssertNotEqual(result, .built("bench_press|angle=incline|equipment=barbell"),
                          "the omitted equipment is NOT filled with its default")
        guard case .rejected(let message) = result else { return XCTFail("a missing dimension must reject — got \(result)") }
        XCTAssertTrue(message.contains("No Equipment was chosen"), "names the missing dimension — got \(message)")
        for word in ["Angle", "Flat", "Incline", "Decline", "Equipment", "Barbell", "Dumbbell"] {
            XCTAssertTrue(message.contains(word), "names '\(word)' so the model can retry — got \(message)")
        }
    }

    /// RENAMED 2026-09-30 from testKey_zeroDimensionExercise_bareKey_evenWithStrayAttributes — its premise changed.
    /// Dip (no dimensions) still works with an EMPTY set; a stray attribute is now an invalid set and is REFUSED (the
    /// shared VariationKeyValidator rule, same as log_set), not silently ignored. PLANT: ignore strays → RED.
    func testKey_zeroDimensionExercise_emptySetAccepted_strayAttributeRefused() {
        XCTAssertEqual(RoutineEntryKeyBuilder.build(exerciseID: "dip", attributes: [:]), .built("dip"))
        guard case .rejected(let message) = RoutineEntryKeyBuilder.build(exerciseID: "dip", attributes: ["angle": "Flat"]) else {
            return XCTFail("a dip's stray attribute must reject, not be ignored")
        }
        XCTAssertTrue(message.contains("Dip has no variations"), "got \(message)")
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
        // Shared validator (2026-09-30): dimension-key letter case is formatting too, exactly as for log_set.
        XCTAssertEqual(RoutineEntryKeyBuilder.build(exerciseID: "bench_press", attributes: ["Angle": "incline", "EQUIPMENT": "barbell"]),
                       .built("bench_press|angle=incline|equipment=barbell"))
    }

    /// add_entry's MISSING-dimension refusal goes down add_entry's EXISTING rejection path (a `.rejected` card + the
    /// message back to the model) — at PROPOSE (the handler) and again at CONFIRM — and writes nothing.
    /// PLANT: default-fill the missing dimension → RED (a pending card / a written entry).
    func testAddEntry_missingDimension_rejectedCardAndMessage_noWrite() async throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let r = try repo.createRoutine(name: "Pull")
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))

        // Propose: a pull-up with only a grip width.
        let raw = try await exec.execute(name: "add_entry", argumentsJSON:
            "{\"routineId\":\"\(r.id.uuidString)\",\"exerciseId\":\"pull_up\",\"attributes\":{\"grip_width\":\"Wide\"}}")
        let result = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any])
        XCTAssertEqual(result["status"] as? String, "rejected", "got \(raw)")
        let message = try XCTUnwrap(result["message"] as? String)
        XCTAssertTrue(message.contains("No Grip Direction was chosen"), "got \(message)")
        for word in ["Grip Width", "Wide", "Standard", "Narrow", "Grip Direction", "Overhand", "Neutral", "Underhand"] {
            XCTAssertTrue(message.contains(word), "names '\(word)' — got \(message)")
        }
        let card = try XCTUnwrap(sink.proposals.first, "add_entry keeps its existing rejected-card path")
        XCTAssertEqual(card.state, .rejected(message), "the card carries the same reason, no Confirm")

        // Confirm (the re-check) refuses too, and nothing is written.
        let partial = AddEntryArgs(routineID: r.id.uuidString, exerciseID: "pull_up", attributes: ["grip_width": "Wide"])
        XCTAssertEqual(try ConfirmedAgentWrite.confirmAddEntry(partial, context: ctx, executor: WriteCommandExecutor(context: ctx)),
                       .rejected(message))
        XCTAssertEqual(try entries(ctx, r).count, 0, "no entry under a default-filled key")
    }

    /// A COMPLETE valid set still proposes a pending card, and dip still works with an EMPTY set.
    func testAddEntry_completeSet_andDipEmptySet_stillPropose() async throws {
        let ctx = try freshStore()
        let r = try WorkoutRepository(context: ctx).createRoutine(name: "Pull")
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))

        let full = try await exec.execute(name: "add_entry", argumentsJSON:
            "{\"routineId\":\"\(r.id.uuidString)\",\"exerciseId\":\"pull_up\",\"attributes\":{\"grip_width\":\"Wide\",\"grip_direction\":\"Overhand\"}}")
        XCTAssertTrue(full.contains("awaiting_confirmation"), "a complete set proposes — got \(full)")
        let dip = try await exec.execute(name: "add_entry", argumentsJSON:
            "{\"routineId\":\"\(r.id.uuidString)\",\"exerciseId\":\"dip\",\"attributes\":{}}")
        XCTAssertTrue(dip.contains("awaiting_confirmation"), "dip with an empty set proposes — got \(dip)")
        XCTAssertEqual(sink.proposals.map(\.state), [.pending, .pending])
    }

    /// STRING-LEVEL (not a plant target): add_entry's description/schema no longer promise a default for an omitted
    /// dimension — a schema that says "omit for its default" would out-rank the refusing code (the rir lesson).
    func testAddEntrySchema_noLongerPromisesADefault() throws {
        let ctx = try freshStore()
        let exec = WriteToolExecutor(context: ctx, sink: WriteProposalSink(), displayUnitProvider: FixedDisplayUnitProvider("kg"))
        let schema = try XCTUnwrap(exec.schemas.first { $0.name == "add_entry" })
        let text = schema.description + schema.parametersJSON
        XCTAssertFalse(text.contains("Omit a dimension to use its default"), "got \(schema.description)")
        XCTAssertFalse(text.contains("omit a dimension for its default"), "got \(schema.parametersJSON)")
        XCTAssertTrue(schema.description.contains("Every dimension must be chosen"), "got \(schema.description)")
        XCTAssertTrue(schema.parametersJSON.contains("every dimension is required"), "got \(schema.parametersJSON)")
    }

    // MARK: - add_entry — repo effect + duplicates allowed

    func testAddEntry_appendsWithBuiltKey() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let r = try repo.createRoutine(name: "Push")
        XCTAssertEqual(try entries(ctx, r).count, 0, "PLANT-BEFORE: no entries")

        XCTAssertEqual(try ConfirmedAgentWrite.confirmAddEntry(
            AddEntryArgs(routineID: r.id.uuidString, exerciseID: "bench_press",
                         attributes: ["angle": "Incline", "equipment": "Barbell"]),   // COMPLETE — a partial set is refused (2026-09-30)
            context: ctx, executor: executor), .done)

        let after = try entries(ctx, r)
        XCTAssertEqual(after.count, 1, "PLANT-AFTER: one entry (RED if add no-ops)")
        XCTAssertEqual(after.first?.exerciseID, "bench_press")
        XCTAssertEqual(after.first?.variationKey, "bench_press|angle=incline|equipment=barbell",
                       "the built canonical key is stored")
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
