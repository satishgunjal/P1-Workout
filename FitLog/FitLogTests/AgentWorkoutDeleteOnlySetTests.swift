import XCTest
import SwiftData
@testable import FitLog

/// Feature "coach-cards-whole-request", slice 5 — the only set (P31): the line `delete_set` answers for the only set of
/// a variation in a FINISHED workout now names Coach's exercise delete, not History, and `delete_set`'s behaviour is
/// unchanged — still NO card. "No card" means the sink holds no proposal at all.
@MainActor
final class AgentWorkoutDeleteOnlySetTests: XCTestCase {

    private let flatKey = "bench_press|angle=flat|equipment=barbell"
    private let inclineKey = "bench_press|angle=incline|equipment=barbell"
    private let flatOnlySetLine = "That is the only Bench Press · Flat · Barbell set in that workout, so nothing was "
        + "changed. Ask Coach to delete the exercise instead."

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// P31a — `onlySetLine(label:)` is exactly "That is the only {label} set in that workout, so nothing was changed. Ask
    /// Coach to delete the exercise instead." and holds no "History". PLANT: a line that still names History → RED.
    func testOnlySetLine_exact_namesCoachNotHistory() {
        let line = AgentPastWorkoutWords.onlySetLine(label: "Bench Press · Flat · Barbell")
        XCTAssertEqual(line, flatOnlySetLine)
        XCTAssertFalse(line.contains("History"), "the line no longer names History")
    }

    /// P31b — `delete_set` for the only flat set of a finished workout that also has an incline set → NO card,
    /// `unavailable`, exactly the only-set line; nothing deleted. PLANT: a delete card for the only set → RED.
    func testDeleteSet_onlySetOfVariationInFinishedWorkout_noCard_unavailable_onlySetLine() async throws {
        let ctx = try makeContext()
        let start = Date(timeIntervalSince1970: 1_766_300_000)
        let s = WorkoutSession(startedAt: start, finishedAt: start.addingTimeInterval(3600),
                               dayKey: DateFormatter.localDayKey(from: start), status: "finished",
                               lastInteractionAt: start.addingTimeInterval(3500))
        ctx.insert(s)
        let flat = WorkoutSet(sessionID: s.id, exerciseID: "bench_press", variationKey: flatKey, externalLoadKg: 60,
                              reps: 5, orderIndex: 1, loadMode: LoadMode.external.rawValue)
        ctx.insert(flat)
        ctx.insert(WorkoutSet(sessionID: s.id, exerciseID: "bench_press", variationKey: inclineKey, externalLoadKg: 40,
                              reps: 8, orderIndex: 2, loadMode: LoadMode.external.rawValue))
        try ctx.save()

        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("lbs"))
        let raw = try await exec.execute(name: "delete_set", argumentsJSON: #"{"setId":"\#(flat.id.uuidString)"}"#)
        let result = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any], raw)

        XCTAssertEqual(result["status"] as? String, "unavailable")
        XCTAssertEqual(result["message"] as? String, flatOnlySetLine)
        XCTAssertTrue(sink.proposals.isEmpty, "no card at all")
        XCTAssertEqual(try ModelContext(ctx.container).fetchCount(FetchDescriptor<WorkoutSet>()), 2, "nothing deleted")
    }
}
