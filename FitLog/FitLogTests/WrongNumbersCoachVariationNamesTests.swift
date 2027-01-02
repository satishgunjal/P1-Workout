import XCTest
import SwiftData
@testable import FitLog

/// Feature "wrong-numbers", slice 6 (P17): `create_custom_exercise` and `set_custom_exercise_dimensions` refuse two
/// variations with the same name, at propose (a rejected card) and at confirm, and write nothing;
/// docs/features/agent-layer.md "Write tools and the command layer". Driven through the real `WriteToolExecutor` on an
/// in-memory store. NO live network. The sentences are typed out here on purpose: they are what the user reads.
@MainActor
final class WrongNumbersCoachVariationNamesTests: XCTestCase {

    private let sameNameLine = "Variations 1 and 2 have the same name — give each its own name."
    private let noOptionsLine = "Variation 1 has a name but no options — give it at least one option, or remove it."

    private let twoOfOneNameJSON = #"[{"label":"Grip","options":["Wide","Narrow"]},{"label":"grip","options":["High","Low"]}]"#
    private let noOptionsJSON = #"[{"label":"Grip","options":[]}]"#
    private var twoOfOneName: [CustomExerciseCreateValidator.DimRow] {
        [CustomExerciseCreateValidator.DimRow(label: "Grip", options: ["Wide", "Narrow"]),
         CustomExerciseCreateValidator.DimRow(label: "grip", options: ["High", "Low"])]
    }
    private var noOptions: [CustomExerciseCreateValidator.DimRow] {
        [CustomExerciseCreateValidator.DimRow(label: "Grip", options: [])]
    }

    /// The one variation the stored exercise has before each set-variations call.
    private var storedVariation: FitLog.Dimension {
        Dimension(key: "angle", label: "Angle", options: ["Steep", "Flat"], defaultValue: "Steep")
    }

    // MARK: - Fixture

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func customs(_ ctx: ModelContext) throws -> [CustomExercise] {
        try WorkoutRepository(context: ctx).customExercises(includeArchived: true)
    }

    /// A stored custom exercise with one variation and no sets.
    private func storeExercise(_ ctx: ModelContext) throws -> CustomExercise {
        try WorkoutRepository(context: ctx).createCustomExercise(
            name: "Test Row", dimensions: [storedVariation], loadType: "barbell", loadKind: "external")
    }

    /// Calls `tool` and checks that the answer is "rejected" with exactly `line`, and that exactly one card is recorded,
    /// rejected with the same text.
    private func assertProposeRefuses(_ tool: String, _ arguments: String, with line: String, _ ctx: ModelContext,
                                      file: StaticString = #filePath, testLine: UInt = #line) async throws {
        let sink = WriteProposalSink()
        let executor = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))
        let raw = try await executor.execute(name: tool, argumentsJSON: arguments)
        let answer = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
                                   "a JSON object: \(raw)", file: file, line: testLine)
        XCTAssertEqual(answer["status"] as? String, "rejected", "\(tool) — got \(raw)", file: file, line: testLine)
        XCTAssertEqual(answer["message"] as? String, line, "\(tool)", file: file, line: testLine)
        XCTAssertEqual(sink.proposals.map(\.state), [.rejected(line)], "\(tool): one card, rejected",
                       file: file, line: testLine)
    }

    private func confirmCreate(_ rows: [CustomExerciseCreateValidator.DimRow],
                               _ ctx: ModelContext) throws -> ConfirmedAgentWrite.RoutineWriteOutcome {
        try ConfirmedAgentWrite.confirmCreateCustomExercise(
            CreateCustomExerciseArgs(name: "Test Row", loadKind: "external", dimensions: rows,
                                     increment: nil, restSeconds: nil, displayUnit: "kg"),
            context: ctx, executor: WriteCommandExecutor(context: ctx))
    }

    private func confirmSetVariations(_ id: String, _ rows: [CustomExerciseCreateValidator.DimRow],
                                      _ ctx: ModelContext) throws -> ConfirmedAgentWrite.RoutineWriteOutcome {
        try ConfirmedAgentWrite.confirmSetCustomExerciseDimensions(
            SetCustomExerciseDimensionsArgs(exerciseID: id, dimensions: rows),
            context: ctx, executor: WriteCommandExecutor(context: ctx))
    }

    // MARK: - P17

    /// P17 — CREATE: "Grip" and "grip" are refused with the shared-name sentence at propose and at confirm; no exercise
    /// is stored after either. PLANT: leave the same-name check out on Coach's path, or change a word of the sentence →
    /// RED.
    func testCreate_twoVariationsOfOneName_refusedAtProposeAndAtConfirm_nothingWritten() async throws {
        let ctx = try makeContext()
        try await assertProposeRefuses(
            "create_custom_exercise",
            #"{"name":"Test Row","loadKind":"external","dimensions":"# + twoOfOneNameJSON + "}", with: sameNameLine, ctx)
        XCTAssertTrue(try customs(ctx).isEmpty, "nothing stored at propose")

        XCTAssertEqual(try confirmCreate(twoOfOneName, ctx), .rejected(sameNameLine))
        XCTAssertTrue(try customs(ctx).isEmpty, "nothing stored at confirm")
    }

    /// P17 — SET VARIATIONS: the same refusal on a stored exercise with no sets; its stored variation is unchanged after
    /// both. PLANT: leave the same-name check out on Coach's path → RED.
    func testSetVariations_twoOfOneName_refusedAtProposeAndAtConfirm_nothingWritten() async throws {
        let ctx = try makeContext()
        let exercise = try storeExercise(ctx)
        try await assertProposeRefuses(
            "set_custom_exercise_dimensions",
            "{\"exerciseId\":\"\(exercise.id)\",\"dimensions\":" + twoOfOneNameJSON + "}", with: sameNameLine, ctx)
        XCTAssertEqual(try customs(ctx).map(\.dimensions), [[storedVariation]], "unchanged at propose")

        XCTAssertEqual(try confirmSetVariations(exercise.id, twoOfOneName, ctx), .rejected(sameNameLine))
        XCTAssertEqual(try customs(ctx).map(\.dimensions), [[storedVariation]], "unchanged at confirm")
    }

    /// P17 — THE NO-OPTIONS SENTENCE IS KEPT, word for word, on both tools, at propose and at confirm. PLANT: change a
    /// word of it, or count the rows from 0 → RED.
    func testNameWithoutOptions_keepsItsSentence_onBothTools() async throws {
        let ctx = try makeContext()
        try await assertProposeRefuses(
            "create_custom_exercise",
            #"{"name":"Test Row","loadKind":"external","dimensions":"# + noOptionsJSON + "}", with: noOptionsLine, ctx)
        XCTAssertEqual(try confirmCreate(noOptions, ctx), .rejected(noOptionsLine))
        XCTAssertTrue(try customs(ctx).isEmpty, "nothing stored")

        let exercise = try storeExercise(ctx)
        try await assertProposeRefuses(
            "set_custom_exercise_dimensions",
            "{\"exerciseId\":\"\(exercise.id)\",\"dimensions\":" + noOptionsJSON + "}", with: noOptionsLine, ctx)
        XCTAssertEqual(try confirmSetVariations(exercise.id, noOptions, ctx), .rejected(noOptionsLine))
        XCTAssertEqual(try customs(ctx).map(\.dimensions), [[storedVariation]], "unchanged")
    }
}
