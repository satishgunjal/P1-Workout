import XCTest
import SwiftData
@testable import FitLog

/// Follow-up (bg), 2026-10-06 — custom-exercise defaults through Coach are GIVEN and SHOWN in the user's unit, converted
/// by the app; Coach changes only what the user mentions; and Coach can store only values the custom-exercise screen
/// allows. `create_custom_exercise` and `set_custom_exercise_defaults` take `increment` in the display unit and convert
/// it with `UnitConversion.fromDisplay` — the screen's own conversion — mirroring `log_bodyweight`. An omitted field
/// keeps its stored value. Ranges (1–100 lb whole; 0.5–45 kg in 0.5s; rest 30–600 s in 15s) are checked in the display
/// unit at propose AND at confirm, each with its exact refusal line.
///
/// Through the real tool handler (`WriteToolExecutor`, with a fixed display unit) and the real confirm path. No live
/// network. Every test is CODE-level; the PLANT line names the change that turns it red.
@MainActor
final class AgentCustomExerciseDefaultsUnitTests: XCTestCase {

    // MARK: - Harness

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }
    private func custom(_ ctx: ModelContext, incrementKg: Double = 2.5, rest: Int = 120) throws -> CustomExercise {
        try WorkoutRepository(context: ctx).createCustomExercise(name: "Cable Row", dimensions: [], loadType: "barbell",
                                                                 loadKind: "stack", defaultIncrementKg: incrementKg,
                                                                 defaultRestSeconds: rest)
    }
    /// Run one tool call in `unit`; returns the decoded result and the card it recorded (nil = no card).
    private func call(_ ctx: ModelContext, _ unit: String, _ tool: String, _ json: String) async throws
        -> (result: [String: Any], card: WriteProposal?) {
        let sink = WriteProposalSink()
        let raw = try await WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider(unit))
            .execute(name: tool, argumentsJSON: json)
        let result = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any])
        XCTAssertLessThanOrEqual(sink.proposals.count, 1)
        return (result, sink.proposals.first)
    }
    private func setDefaults(_ ctx: ModelContext, _ unit: String, _ ex: CustomExercise, increment: String? = nil,
                             rest: String? = nil) async throws -> (result: [String: Any], card: WriteProposal?) {
        var fields = ["\"exerciseId\":\"\(ex.id)\""]
        if let increment { fields.append("\"increment\":\(increment)") }
        if let rest { fields.append("\"restSeconds\":\(rest)") }
        return try await call(ctx, unit, "set_custom_exercise_defaults", "{\(fields.joined(separator: ","))}")
    }
    /// Confirm a pending defaults card through the real confirm path.
    private func confirm(_ ctx: ModelContext, _ card: WriteProposal?) throws -> ConfirmedAgentWrite.RoutineWriteOutcome {
        guard case .setCustomExerciseDefaults(let args) = try XCTUnwrap(card).payload else {
            XCTFail("expected a defaults card"); return .done
        }
        return try ConfirmedAgentWrite.confirmSetCustomExerciseDefaults(args, context: ctx, executor: WriteCommandExecutor(context: ctx))
    }

    // MARK: - The unit (PLANT P1: store the display value as kg → RED; P5: print a fixed "kg" → RED)

    /// A lbs user's "5" is stored as fromDisplay(5, "lbs") kg, and the card reads "+5 lbs".
    func testLbsUser_five_storedConverted_cardReadsFiveLbs() async throws {
        let ctx = try makeContext(); let ex = try custom(ctx, rest: 90)
        let r = try await setDefaults(ctx, "lbs", ex, increment: "5")
        XCTAssertEqual(r.result["status"] as? String, "awaiting_confirmation")
        XCTAssertEqual(r.card?.summary, "Set “Cable Row” defaults: +5 lbs, 90 s rest")
        XCTAssertEqual(try confirm(ctx, r.card), .done)
        XCTAssertEqual(ex.defaultIncrementKg, UnitConversion.fromDisplay(5, unit: "lbs"), "converted exactly as the screen does")
        XCTAssertEqual(UnitConversion.formatWeight(ex.defaultIncrementKg, unit: "lbs"), "5 lbs", "the screen will show 5 lbs")
    }

    /// A kg user's "2.5" is stored as 2.5 kg, and the card reads "+2.5 kg".
    func testKgUser_twoPointFive_storedAsIs_cardReadsTwoPointFiveKg() async throws {
        let ctx = try makeContext(); let ex = try custom(ctx, incrementKg: 5, rest: 90)
        let r = try await setDefaults(ctx, "kg", ex, increment: "2.5")
        XCTAssertEqual(r.card?.summary, "Set “Cable Row” defaults: +2.5 kg, 90 s rest")
        XCTAssertEqual(try confirm(ctx, r.card), .done)
        XCTAssertEqual(ex.defaultIncrementKg, 2.5)
    }

    // MARK: - Only what the user mentions (PLANT P2: fill an omitted rest with a default → RED)

    /// Changing ONLY the increment keeps the stored rest — and the card shows that kept rest.
    func testIncrementOnly_keepsTheStoredRest_andTheCardShowsIt() async throws {
        let ctx = try makeContext(); let ex = try custom(ctx, rest: 90)
        let r = try await setDefaults(ctx, "lbs", ex, increment: "10")
        XCTAssertEqual(r.card?.summary, "Set “Cable Row” defaults: +10 lbs, 90 s rest", "the kept rest is shown")
        XCTAssertEqual(try confirm(ctx, r.card), .done)
        XCTAssertEqual(ex.defaultRestSeconds, 90, "the rest was not touched")
        XCTAssertEqual(ex.defaultIncrementKg, UnitConversion.fromDisplay(10, unit: "lbs"))
    }

    /// Changing ONLY the rest keeps the stored increment — and the card shows it, in the user's unit.
    func testRestOnly_keepsTheStoredIncrement_andTheCardShowsIt() async throws {
        let ctx = try makeContext(); let ex = try custom(ctx, incrementKg: UnitConversion.fromDisplay(5, unit: "lbs"))
        let stored = ex.defaultIncrementKg
        let r = try await setDefaults(ctx, "lbs", ex, rest: "150")
        XCTAssertEqual(r.card?.summary, "Set “Cable Row” defaults: +5 lbs, 150 s rest", "the kept increment is shown")
        XCTAssertEqual(try confirm(ctx, r.card), .done)
        XCTAssertEqual(ex.defaultIncrementKg, stored, "the increment was not touched")
        XCTAssertEqual(ex.defaultRestSeconds, 150)
    }

    /// An omitted field keeps the value stored AT CONFIRM — never a default, never a guess — even if the screen changed
    /// it after the card appeared.
    func testOmittedField_atConfirm_keepsTheCurrentStoredValue() async throws {
        let ctx = try makeContext(); let ex = try custom(ctx, rest: 90)
        let r = try await setDefaults(ctx, "kg", ex, increment: "5")
        ex.defaultRestSeconds = 75; try ctx.save()            // changed on the screen while the card waited
        XCTAssertEqual(try confirm(ctx, r.card), .done)
        XCTAssertEqual(ex.defaultRestSeconds, 75, "the rest stored at confirm is kept")
        XCTAssertEqual(ex.defaultIncrementKg, 5)
    }

    /// Neither field given → an error back to the model, and no card.
    func testNeitherField_isAnError_noCard() async throws {
        let ctx = try makeContext(); let ex = try custom(ctx)
        let r = try await setDefaults(ctx, "lbs", ex)
        XCTAssertEqual(r.result["status"] as? String, "error")
        XCTAssertNil(r.card, "no card")
        XCTAssertEqual(ex.defaultIncrementKg, 2.5); XCTAssertEqual(ex.defaultRestSeconds, 120)
    }

    // MARK: - The screen's ranges (PLANT P3: remove the range check → RED; P4: drop the rest step check → RED)

    private func assertAccepted(_ ctx: ModelContext, _ ex: CustomExercise, _ unit: String,
                                increment: String? = nil, rest: String? = nil,
                                file: StaticString = #filePath, line: UInt = #line) async throws {
        let r = try await setDefaults(ctx, unit, ex, increment: increment, rest: rest)
        XCTAssertEqual(r.result["status"] as? String, "awaiting_confirmation",
                       "\(unit) increment \(increment ?? "-") rest \(rest ?? "-") is allowed", file: file, line: line)
        XCTAssertEqual(r.card?.state, .pending, file: file, line: line)
    }
    private func assertRefused(_ ctx: ModelContext, _ ex: CustomExercise, _ unit: String,
                               increment: String? = nil, rest: String? = nil, line expected: String,
                               file: StaticString = #filePath, line: UInt = #line) async throws {
        let r = try await setDefaults(ctx, unit, ex, increment: increment, rest: rest)
        XCTAssertEqual(r.result["status"] as? String, "rejected", file: file, line: line)
        XCTAssertEqual(r.result["message"] as? String, expected, file: file, line: line)
        XCTAssertEqual(r.card?.state, .rejected(expected), "a rejected card with the exact line", file: file, line: line)
    }

    func testLbsIncrement_boundaries() async throws {
        let ctx = try makeContext(); let ex = try custom(ctx)
        let lbs = CustomExerciseCreateValidator.lbsIncrementRangeMessage
        XCTAssertEqual(lbs, "The weight increment must be a whole number from 1 to 100 lbs.")
        try await assertAccepted(ctx, ex, "lbs", increment: "1")
        try await assertAccepted(ctx, ex, "lbs", increment: "100")
        try await assertRefused(ctx, ex, "lbs", increment: "0", line: lbs)
        try await assertRefused(ctx, ex, "lbs", increment: "101", line: lbs)
        try await assertRefused(ctx, ex, "lbs", increment: "5.5", line: lbs)
    }

    func testKgIncrement_boundaries() async throws {
        let ctx = try makeContext(); let ex = try custom(ctx)
        let kg = CustomExerciseCreateValidator.kgIncrementRangeMessage
        XCTAssertEqual(kg, "The weight increment must be from 0.5 to 45 kg, in steps of 0.5.")
        try await assertAccepted(ctx, ex, "kg", increment: "0.5")
        try await assertAccepted(ctx, ex, "kg", increment: "45")
        try await assertRefused(ctx, ex, "kg", increment: "0.25", line: kg)
        try await assertRefused(ctx, ex, "kg", increment: "45.5", line: kg)
        try await assertRefused(ctx, ex, "kg", increment: "0.3", line: kg)
    }

    func testRest_boundaries() async throws {
        let ctx = try makeContext(); let ex = try custom(ctx)
        let rest = CustomExerciseCreateValidator.restRangeMessage
        XCTAssertEqual(rest, "The rest timer must be 30 to 600 seconds, in steps of 15.")
        try await assertAccepted(ctx, ex, "kg", rest: "30")
        try await assertAccepted(ctx, ex, "kg", rest: "90")
        try await assertAccepted(ctx, ex, "kg", rest: "600")
        try await assertRefused(ctx, ex, "kg", rest: "29", line: rest)
        try await assertRefused(ctx, ex, "kg", rest: "601", line: rest)
        try await assertRefused(ctx, ex, "kg", rest: "100", line: rest)
        try await assertRefused(ctx, ex, "kg", rest: "90.5", line: rest)   // a fractional rest is refused, never truncated
        XCTAssertEqual(ex.defaultRestSeconds, 120, "nothing stored")
    }

    /// The create tool takes the same ranges: an out-of-range value is a rejected card with the exact line.
    func testCreate_outOfRange_isRefusedWithTheExactLine() async throws {
        let ctx = try makeContext()
        let r = try await call(ctx, "lbs", "create_custom_exercise",
                               "{\"name\":\"Hip Thrust\",\"loadKind\":\"external\",\"increment\":5.5}")
        XCTAssertEqual(r.result["status"] as? String, "rejected")
        XCTAssertEqual(r.card?.state, .rejected(CustomExerciseCreateValidator.lbsIncrementRangeMessage))
        let r2 = try await call(ctx, "kg", "create_custom_exercise",
                                "{\"name\":\"Hip Thrust\",\"loadKind\":\"external\",\"restSeconds\":100}")
        XCTAssertEqual(r2.card?.state, .rejected(CustomExerciseCreateValidator.restRangeMessage))
        XCTAssertTrue(try WorkoutRepository(context: ctx).customExercises(includeArchived: true).isEmpty)
    }

    // MARK: - The create card

    /// The create card shows both resulting defaults, in the user's unit, when one is given — and is stored converted.
    func testCreateCard_showsTheDefaults_whenGiven() async throws {
        let ctx = try makeContext()
        let r = try await call(ctx, "lbs", "create_custom_exercise",
                               "{\"name\":\"Hip Thrust\",\"loadKind\":\"external\",\"increment\":5,\"restSeconds\":90}")
        let card = try XCTUnwrap(r.card)
        XCTAssertEqual(card.summary, "Create exercise “Hip Thrust” (\(LoadKindOption.external.label)) · +5 lbs, 90 s rest")
        guard case .createCustomExercise(let args) = card.payload else { return XCTFail() }
        XCTAssertEqual(try ConfirmedAgentWrite.confirmCreateCustomExercise(args, context: ctx, executor: WriteCommandExecutor(context: ctx)), .done)
        let ex = try XCTUnwrap(try WorkoutRepository(context: ctx).customExercises(includeArchived: true).first)
        XCTAssertEqual(ex.defaultIncrementKg, UnitConversion.fromDisplay(5, unit: "lbs"))
        XCTAssertEqual(ex.defaultRestSeconds, 90)
        // Only a rest given: the increment shown is the resulting (default) one, in the user's unit.
        let r2 = try await call(ctx, "kg", "create_custom_exercise",
                                "{\"name\":\"Lat Pulldown\",\"loadKind\":\"stack\",\"restSeconds\":60}")
        XCTAssertEqual(r2.card?.summary, "Create exercise “Lat Pulldown” (\(LoadKindOption.stack.label)) · +2.5 kg, 60 s rest")
    }

    /// …and shows no defaults when neither is given.
    func testCreateCard_showsNoDefaults_whenNoneGiven() async throws {
        let ctx = try makeContext()
        let r = try await call(ctx, "lbs", "create_custom_exercise", "{\"name\":\"Hip Thrust\",\"loadKind\":\"external\"}")
        XCTAssertEqual(r.card?.summary, "Create exercise “Hip Thrust” (\(LoadKindOption.external.label))")
    }

    // MARK: - The confirm re-check

    /// An out-of-range value that reaches confirm (a card built outside the handler) stores NOTHING — the confirm path
    /// re-checks the same ranges.
    func testOutOfRangeAtConfirm_storesNothing() throws {
        let ctx = try makeContext(); let ex = try custom(ctx, rest: 90)
        let executor = WriteCommandExecutor(context: ctx)
        XCTAssertEqual(try ConfirmedAgentWrite.confirmSetCustomExerciseDefaults(
            SetCustomExerciseDefaultsArgs(exerciseID: ex.id, increment: 101, restSeconds: nil, displayUnit: "lbs"),
            context: ctx, executor: executor), .rejected(CustomExerciseCreateValidator.lbsIncrementRangeMessage))
        XCTAssertEqual(try ConfirmedAgentWrite.confirmSetCustomExerciseDefaults(
            SetCustomExerciseDefaultsArgs(exerciseID: ex.id, increment: nil, restSeconds: 100, displayUnit: "kg"),
            context: ctx, executor: executor), .rejected(CustomExerciseCreateValidator.restRangeMessage))
        XCTAssertEqual(try ConfirmedAgentWrite.confirmCreateCustomExercise(
            CreateCustomExerciseArgs(name: "Odd", loadKind: "external", dimensions: [], increment: 0.3, restSeconds: nil,
                                     displayUnit: "kg"),
            context: ctx, executor: executor), .rejected(CustomExerciseCreateValidator.kgIncrementRangeMessage))
        XCTAssertEqual(ex.defaultIncrementKg, 2.5); XCTAssertEqual(ex.defaultRestSeconds, 90)
        XCTAssertEqual(try WorkoutRepository(context: ctx).customExercises(includeArchived: true).count, 1, "nothing created")
    }
}
