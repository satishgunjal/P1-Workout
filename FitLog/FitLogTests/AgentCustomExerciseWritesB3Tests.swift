import XCTest
import SwiftData
@testable import FitLog

/// Deterministic proof for Family 4 B3 — the three custom-exercise "FREE" confirmable agent write tools
/// (create_custom_exercise / rename_custom_exercise / set_custom_exercise_defaults) + the create-validation
/// pipeline (CustomExerciseCreateValidator). NO API, NO network, normal suite (LOCKED #5).
///
/// Effect assertions are BEFORE/AFTER (the block-flip idiom) so a no-op write fails the AFTER assertion;
/// reject/gone assertions assert NO write. Structured for plant-and-catch; live RED is a separate post-gate step.
@MainActor
final class AgentCustomExerciseWritesB3Tests: XCTestCase {

    private func freshStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func customs(_ ctx: ModelContext) throws -> [CustomExercise] {
        try WorkoutRepository(context: ctx).customExercises(includeArchived: true)
    }

    private func assertRejected(_ o: ConfirmedAgentWrite.RoutineWriteOutcome, _ label: String) {
        if case .rejected = o { return }
        XCTFail("\(label): expected .rejected, got \(o)")
    }
    private func assertGone(_ o: ConfirmedAgentWrite.RoutineWriteOutcome, _ label: String) {
        if case .gone = o { return }
        XCTFail("\(label): expected .gone, got \(o)")
    }

    private func dimRow(_ label: String, _ options: [String]) -> CustomExerciseCreateValidator.DimRow {
        CustomExerciseCreateValidator.DimRow(label: label, options: options)
    }

    // MARK: - create — payload + derived loadType

    func testCreate_external_persistsWithDerivedBarbellLoadType() throws {
        let ctx = try freshStore()
        let executor = WriteCommandExecutor(context: ctx)
        XCTAssertEqual(try customs(ctx).count, 0, "PLANT-BEFORE")
        XCTAssertEqual(try ConfirmedAgentWrite.confirmCreateCustomExercise(
            CreateCustomExerciseArgs(name: "Barbell Row", loadKind: "external",
                                     dimensions: [dimRow("Grip", ["Overhand", "Underhand"])],
                                     increment: 5, restSeconds: 90, displayUnit: "kg"),
            context: ctx, executor: executor), .done)
        let all = try customs(ctx)
        XCTAssertEqual(all.count, 1, "PLANT-AFTER: created (RED if create no-ops)")
        let ex = try XCTUnwrap(all.first)
        XCTAssertEqual(ex.name, "Barbell Row")
        XCTAssertEqual(ex.loadKind, "external")
        XCTAssertEqual(ex.loadType, "barbell", "loadType DERIVED from loadKind (external → barbell)")
        XCTAssertEqual(ex.defaultIncrementKg, 5)
        XCTAssertEqual(ex.defaultRestSeconds, 90)
        XCTAssertTrue(ex.id.hasPrefix("custom_"))
    }

    func testCreate_bodyweightKinds_deriveBodyweightLoadType() throws {
        let ctx = try freshStore()
        let executor = WriteCommandExecutor(context: ctx)
        for kind in ["externalAdded", "stack", "band"] {
            XCTAssertEqual(try ConfirmedAgentWrite.confirmCreateCustomExercise(
                CreateCustomExerciseArgs(name: "Ex-\(kind)", loadKind: kind, dimensions: [],
                                         increment: nil, restSeconds: nil, displayUnit: "kg"),
                context: ctx, executor: executor), .done)
        }
        let byName = Dictionary(uniqueKeysWithValues: try customs(ctx).map { ($0.name, $0) })
        XCTAssertEqual(byName["Ex-externalAdded"]?.loadType, "bodyweight")
        XCTAssertEqual(byName["Ex-stack"]?.loadType, "bodyweight")
        XCTAssertEqual(byName["Ex-band"]?.loadType, "bodyweight")
        // Omitted defaults fall back to the repo defaults.
        XCTAssertEqual(byName["Ex-stack"]?.defaultIncrementKg, 2.5)
        XCTAssertEqual(byName["Ex-stack"]?.defaultRestSeconds, 120)
    }

    func testCreate_dimensionKeySlug_spaceToUnderscore_firstOptionDefault() throws {
        let ctx = try freshStore()
        let executor = WriteCommandExecutor(context: ctx)
        XCTAssertEqual(try ConfirmedAgentWrite.confirmCreateCustomExercise(
            CreateCustomExerciseArgs(name: "Hack Squat", loadKind: "external",
                                     dimensions: [dimRow("Bar Position", ["Low bar", "High bar"])],
                                     increment: nil, restSeconds: nil, displayUnit: "kg"),
            context: ctx, executor: executor), .done)
        let dims = try XCTUnwrap(try customs(ctx).first).dimensions
        // Load-bearing: a wrong slug would orphan future variationKeys.
        XCTAssertEqual(dims, [Dimension(key: "bar_position", label: "Bar Position",
                                        options: ["Low bar", "High bar"], defaultValue: "Low bar")])
    }

    func testCreate_zeroDimensions_emptyJSON() throws {
        let ctx = try freshStore()
        let executor = WriteCommandExecutor(context: ctx)
        XCTAssertEqual(try ConfirmedAgentWrite.confirmCreateCustomExercise(
            CreateCustomExerciseArgs(name: "Plank", loadKind: "externalAdded", dimensions: [],
                                     increment: nil, restSeconds: nil, displayUnit: "kg"),
            context: ctx, executor: executor), .done)
        let ex = try XCTUnwrap(try customs(ctx).first)
        XCTAssertEqual(ex.dimensionsJSON, "[]")
        XCTAssertEqual(ex.dimensions, [])
    }

    func testCreate_illegalLoadKind_rejectNoWrite() throws {
        let ctx = try freshStore()
        let executor = WriteCommandExecutor(context: ctx)
        assertRejected(try ConfirmedAgentWrite.confirmCreateCustomExercise(
            CreateCustomExerciseArgs(name: "X", loadKind: "cable", dimensions: [],
                                     increment: nil, restSeconds: nil, displayUnit: "kg"),
            context: ctx, executor: executor), "illegal loadKind")
        XCTAssertEqual(try customs(ctx).count, 0, "no write on illegal loadKind")
    }

    func testCreate_labelWithoutOptions_rejectNoWrite() throws {
        let ctx = try freshStore()
        let executor = WriteCommandExecutor(context: ctx)
        assertRejected(try ConfirmedAgentWrite.confirmCreateCustomExercise(
            CreateCustomExerciseArgs(name: "X", loadKind: "external",
                                     dimensions: [dimRow("Angle", [])], increment: nil, restSeconds: nil, displayUnit: "kg"),
            context: ctx, executor: executor), "label without options")
        XCTAssertEqual(try customs(ctx).count, 0, "no write")
    }

    func testCreate_emptyName_rejectNoWrite() throws {
        let ctx = try freshStore()
        let executor = WriteCommandExecutor(context: ctx)
        assertRejected(try ConfirmedAgentWrite.confirmCreateCustomExercise(
            CreateCustomExerciseArgs(name: "   ", loadKind: "external", dimensions: [],
                                     increment: nil, restSeconds: nil, displayUnit: "kg"),
            context: ctx, executor: executor), "empty name")
        XCTAssertEqual(try customs(ctx).count, 0, "no write")
    }

    func testCreate_nonPositiveDefaults_rejectNoWrite() throws {
        let ctx = try freshStore()
        let executor = WriteCommandExecutor(context: ctx)
        assertRejected(try ConfirmedAgentWrite.confirmCreateCustomExercise(
            CreateCustomExerciseArgs(name: "X", loadKind: "external", dimensions: [],
                                     increment: 0, restSeconds: nil, displayUnit: "kg"),
            context: ctx, executor: executor), "zero increment")
        assertRejected(try ConfirmedAgentWrite.confirmCreateCustomExercise(
            CreateCustomExerciseArgs(name: "X", loadKind: "external", dimensions: [],
                                     increment: nil, restSeconds: 0, displayUnit: "kg"),
            context: ctx, executor: executor), "zero rest")
        XCTAssertEqual(try customs(ctx).count, 0, "no write on non-positive defaults")
    }

    /// RECONCILED 2026-10-02. This test was written for B3 (29bdf0e) to pin "duplicate names are allowed (no
    /// uniqueness)" — the B3 decision that copied the screen's missing check. The operator REVERSED it (custom-exercise
    /// names are unique), so the premise is now the opposite: a second create with the same name is REFUSED at confirm
    /// and writes nothing. Full coverage of the rule: `AgentCustomExerciseUniqueNameTests` + `CustomExerciseNameRuleTests`.
    func testCreate_duplicateName_secondRefused_noSecondRow() throws {
        let ctx = try freshStore()
        let executor = WriteCommandExecutor(context: ctx)
        let args = CreateCustomExerciseArgs(name: "Row", loadKind: "external", dimensions: [],
                                            increment: nil, restSeconds: nil, displayUnit: "kg")
        XCTAssertEqual(try ConfirmedAgentWrite.confirmCreateCustomExercise(args, context: ctx, executor: executor), .done)
        let first = try XCTUnwrap(try customs(ctx).first)
        XCTAssertEqual(try ConfirmedAgentWrite.confirmCreateCustomExercise(args, context: ctx, executor: executor),
                       .rejected(CustomExerciseNameRule.agentCreateTakenMessage(
                           .custom(id: first.id, name: "Row", isArchived: false))))
        XCTAssertEqual(try customs(ctx).count, 1, "the duplicate is refused — still exactly one “Row”")
    }

    // MARK: - rename

    func testRename_changesName() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let ex = try repo.createCustomExercise(name: "Old", dimensions: [], loadType: "barbell", loadKind: "external")
        XCTAssertEqual(try ConfirmedAgentWrite.confirmRenameCustomExercise(
            RenameCustomExerciseArgs(exerciseID: ex.id, newName: "New"), context: ctx, executor: executor), .done)
        XCTAssertEqual(try XCTUnwrap(try customs(ctx).first).name, "New", "PLANT-AFTER: renamed (RED if no-op)")
    }

    func testRename_emptyName_noWrite() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let ex = try repo.createCustomExercise(name: "Keep", dimensions: [], loadType: "barbell", loadKind: "external")
        assertRejected(try ConfirmedAgentWrite.confirmRenameCustomExercise(
            RenameCustomExerciseArgs(exerciseID: ex.id, newName: "  \n"), context: ctx, executor: executor), "empty rename")
        XCTAssertEqual(ex.name, "Keep", "name unchanged")
    }

    func testRename_bundledId_gone_noWrite() throws {
        let ctx = try freshStore()
        let executor = WriteCommandExecutor(context: ctx)
        // A built-in exercise id has no CustomExercise row → gone; can't rename a built-in.
        assertGone(try ConfirmedAgentWrite.confirmRenameCustomExercise(
            RenameCustomExerciseArgs(exerciseID: "bench_press", newName: "Nope"), context: ctx, executor: executor),
                   "bundled id rename")
        XCTAssertEqual(try customs(ctx).count, 0, "nothing created/changed")
    }

    func testRename_goneExercise_noWrite() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let ex = try repo.createCustomExercise(name: "Doomed", dimensions: [], loadType: "barbell", loadKind: "external")
        let staleID = ex.id
        try repo.deleteCustomExercise(ex)
        assertGone(try ConfirmedAgentWrite.confirmRenameCustomExercise(
            RenameCustomExerciseArgs(exerciseID: staleID, newName: "Nope"), context: ctx, executor: executor),
                   "gone rename")
    }

    // MARK: - set defaults

    /// RECONCILED + RENAMED (follow-up bg, 2026-10-06) from `testSetDefaults_changesBoth`, which pinned an increment
    /// "stored exactly as passed" in kg. The premise reversed: the increment is now passed in the user's DISPLAY unit
    /// and the app converts it with `UnitConversion.fromDisplay` (the screen's own conversion). Both fields still change,
    /// asserted for a kg user (10 → 10 kg) AND a lbs user (22 lbs → fromDisplay(22, "lbs") kg) — never weaker.
    func testSetDefaults_changesBoth_incrementStoredInKgFromTheDisplayUnit() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let ex = try repo.createCustomExercise(name: "Ex", dimensions: [], loadType: "barbell", loadKind: "external")
        XCTAssertEqual(ex.defaultIncrementKg, 2.5); XCTAssertEqual(ex.defaultRestSeconds, 120)
        XCTAssertEqual(try ConfirmedAgentWrite.confirmSetCustomExerciseDefaults(
            SetCustomExerciseDefaultsArgs(exerciseID: ex.id, increment: 10, restSeconds: 180, displayUnit: "kg"),
            context: ctx, executor: executor), .done)
        let after = try XCTUnwrap(try customs(ctx).first)
        XCTAssertEqual(after.defaultIncrementKg, 10, "PLANT-AFTER (RED if no-op): a kg user's 10 is 10 kg")
        XCTAssertEqual(after.defaultRestSeconds, 180)
        XCTAssertEqual(try ConfirmedAgentWrite.confirmSetCustomExerciseDefaults(
            SetCustomExerciseDefaultsArgs(exerciseID: ex.id, increment: 22, restSeconds: 150, displayUnit: "lbs"),
            context: ctx, executor: executor), .done)
        XCTAssertEqual(after.defaultIncrementKg, UnitConversion.fromDisplay(22, unit: "lbs"),
                       "a lbs user's 22 is converted to kg, exactly as the screen converts it")
        XCTAssertEqual(after.defaultRestSeconds, 150)
    }

    func testSetDefaults_nonPositive_noWrite() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let ex = try repo.createCustomExercise(name: "Ex", dimensions: [], loadType: "barbell", loadKind: "external")
        assertRejected(try ConfirmedAgentWrite.confirmSetCustomExerciseDefaults(
            SetCustomExerciseDefaultsArgs(exerciseID: ex.id, increment: 0, restSeconds: 180, displayUnit: "kg"),
            context: ctx, executor: executor), "zero increment")
        assertRejected(try ConfirmedAgentWrite.confirmSetCustomExerciseDefaults(
            SetCustomExerciseDefaultsArgs(exerciseID: ex.id, increment: 5, restSeconds: -1, displayUnit: "kg"),
            context: ctx, executor: executor), "negative rest")
        XCTAssertEqual(ex.defaultIncrementKg, 2.5, "unchanged"); XCTAssertEqual(ex.defaultRestSeconds, 120)
    }

    func testSetDefaults_bundledId_gone_noWrite() throws {
        let ctx = try freshStore()
        let executor = WriteCommandExecutor(context: ctx)
        assertGone(try ConfirmedAgentWrite.confirmSetCustomExerciseDefaults(
            SetCustomExerciseDefaultsArgs(exerciseID: "squat", increment: 5, restSeconds: 90, displayUnit: "kg"),
            context: ctx, executor: executor), "bundled id defaults")
    }

    func testSetDefaults_goneExercise_noWrite() throws {
        let ctx = try freshStore()
        let repo = WorkoutRepository(context: ctx)
        let executor = WriteCommandExecutor(context: ctx)
        let ex = try repo.createCustomExercise(name: "Doomed", dimensions: [], loadType: "barbell", loadKind: "external")
        let staleID = ex.id
        try repo.deleteCustomExercise(ex)
        assertGone(try ConfirmedAgentWrite.confirmSetCustomExerciseDefaults(
            SetCustomExerciseDefaultsArgs(exerciseID: staleID, increment: 5, restSeconds: 90, displayUnit: "kg"),
            context: ctx, executor: executor), "gone defaults")
    }

    // MARK: - Token gate (per tool)

    func testTokenGate_allThreeTools_agentWithoutToken_throw() throws {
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
        expectGate(.createCustomExercise) {
            try executor.createCustomExercise(name: "Y", dimensions: [], loadType: "barbell", loadKind: "external", origin: .agent)
        }
        expectGate(.renameCustomExercise) { try executor.renameCustomExercise(ex, to: "Z", origin: .agent) }
        expectGate(.setCustomExerciseDefaults) { try executor.setCustomExerciseDefaults(ex, incrementKg: 5, restSeconds: 90, origin: .agent) }

        XCTAssertEqual(try customs(ctx).count, 1, "no gated call wrote (only the seed exists)")
        XCTAssertEqual(ex.name, "Ex", "the seed was not renamed by the gated call")
    }
}
