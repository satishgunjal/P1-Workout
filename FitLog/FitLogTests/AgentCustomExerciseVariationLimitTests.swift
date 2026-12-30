import XCTest
import SwiftData
@testable import FitLog

/// P7 — TWO VARIATIONS AT MOST, on Coach's path. `create_custom_exercise` and `set_custom_exercise_dimensions`
/// with three dimensions each return `unavailable` with exactly "An exercise can have up to two variations." and
/// record NO card (not even a rejected one); with two they go on as before (a pending card). Driven through the real
/// `WriteToolExecutor`, reading its sink. NO API, NO network (LOCKED #5).
/// PLANT: a third dimension accepted by either tool → RED.
@MainActor
final class AgentCustomExerciseVariationLimitTests: XCTestCase {

    private let limitLine = "An exercise can have up to two variations."

    private func freshStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func parse(_ raw: String) throws -> [String: Any] {
        try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any], "JSON object: \(raw)")
    }

    private let threeDimensions = #"[{"label":"Grip","options":["Wide","Narrow"]},{"label":"Angle","options":["Flat","Incline"]},{"label":"Stance","options":["Split","Square"]}]"#
    private let twoDimensions = #"[{"label":"Grip","options":["Wide","Narrow"]},{"label":"Angle","options":["Flat","Incline"]}]"#

    func testTheLimitIsTwo() {
        XCTAssertEqual(CustomExerciseVariationLimit.maxDimensions, 2)
        XCTAssertEqual(CustomExerciseVariationLimit.message, limitLine)
    }

    // MARK: - create_custom_exercise

    func testCreate_threeDimensions_unavailable_noCard() async throws {
        let ctx = try freshStore()
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))

        let raw = try await exec.execute(name: "create_custom_exercise", argumentsJSON:
            #"{"name":"Cable Row","loadKind":"external","dimensions":"# + threeDimensions + "}")
        let result = try parse(raw)
        XCTAssertEqual(result["status"] as? String, "unavailable", "got \(raw)")
        XCTAssertEqual(result["message"] as? String, limitLine, "got \(raw)")
        XCTAssertTrue(sink.proposals.isEmpty, "no card at all, not even a rejected one — got \(sink.proposals)")
    }

    func testCreate_twoDimensions_awaitsConfirmation_oneCard() async throws {
        let ctx = try freshStore()
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))

        let raw = try await exec.execute(name: "create_custom_exercise", argumentsJSON:
            #"{"name":"Cable Row","loadKind":"external","dimensions":"# + twoDimensions + "}")
        let result = try parse(raw)
        XCTAssertEqual(result["status"] as? String, "awaiting_confirmation", "got \(raw)")
        XCTAssertEqual(sink.proposals.count, 1, "one card recorded")
        XCTAssertEqual(sink.proposals.first?.state, .pending)
    }

    // MARK: - set_custom_exercise_dimensions (a stored custom exercise with no logged sets)

    func testSetDimensions_threeDimensions_unavailable_noCard() async throws {
        let ctx = try freshStore()
        let ex = try WorkoutRepository(context: ctx).createCustomExercise(
            name: "Row", dimensions: [], loadType: "barbell", loadKind: "external")
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))

        let raw = try await exec.execute(name: "set_custom_exercise_dimensions", argumentsJSON:
            "{\"exerciseId\":\"\(ex.id)\",\"dimensions\":" + threeDimensions + "}")
        let result = try parse(raw)
        XCTAssertEqual(result["status"] as? String, "unavailable", "got \(raw)")
        XCTAssertEqual(result["message"] as? String, limitLine, "got \(raw)")
        XCTAssertTrue(sink.proposals.isEmpty, "no card at all, not even a rejected one — got \(sink.proposals)")
        XCTAssertEqual(ex.dimensionsJSON, "[]", "nothing written")
    }

    func testSetDimensions_twoDimensions_awaitsConfirmation_oneCard() async throws {
        let ctx = try freshStore()
        let ex = try WorkoutRepository(context: ctx).createCustomExercise(
            name: "Row", dimensions: [], loadType: "barbell", loadKind: "external")
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))

        let raw = try await exec.execute(name: "set_custom_exercise_dimensions", argumentsJSON:
            "{\"exerciseId\":\"\(ex.id)\",\"dimensions\":" + twoDimensions + "}")
        let result = try parse(raw)
        XCTAssertEqual(result["status"] as? String, "awaiting_confirmation", "got \(raw)")
        XCTAssertEqual(sink.proposals.count, 1, "one card recorded")
        XCTAssertEqual(sink.proposals.first?.state, .pending)
    }
}
