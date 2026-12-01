import XCTest
import SwiftData
@testable import FitLog

/// P1 of "Coach — edit a finished workout": `get_session_detail` gives each variation `setRefs` — one entry
/// per set, in the order of `sets` (ascending `orderIndex`), each with its `position` counted 1, 2, … within
/// its OWN variation, the same `set` line as `sets`, and the stored `WorkoutSet.id`.
///
/// The seed is built to catch the three ways this goes wrong:
///   * the two variations are INTERLEAVED by `orderIndex` (bench 0, 2, 4; squat 1, 3), so a position counted
///     over the whole workout would read 2 and 4 for the squat instead of 1 and 2;
///   * the sets are inserted OUT of `orderIndex` order, and the fixed ids do NOT rise with `orderIndex`, so an
///     order taken from insertion or from the id would differ from `sets`;
///   * every set's load / reps / kind / RIR differs, so every line differs and a ref paired with the wrong line
///     or the wrong id cannot pass.
/// The expected ids are stated here, never read back from the result.
@MainActor
final class AgentPastWorkoutSetRefsTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_787_000_000)
    private let sessionID = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!

    private let benchKey = "bench_press|angle=flat|equipment=barbell"
    private let squatKey = "squat|bar_position=high_bar|stance=standard"

    // Bench at orderIndex 0, 2, 4 — ids deliberately NOT in orderIndex order.
    private let bench0ID = UUID(uuidString: "F0000000-0000-0000-0000-000000000001")!
    private let bench2ID = UUID(uuidString: "10000000-0000-0000-0000-000000000002")!
    private let bench4ID = UUID(uuidString: "80000000-0000-0000-0000-000000000004")!
    // Squat at orderIndex 1, 3.
    private let squat1ID = UUID(uuidString: "E0000000-0000-0000-0000-000000000011")!
    private let squat3ID = UUID(uuidString: "20000000-0000-0000-0000-000000000013")!

    private let expectedVariationKeys: Set<String> =
        ["exerciseId", "loadKind", "metrics", "name", "sets", "unit", "variationKey", "setRefs"]

    // MARK: - Fixture

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func registry(_ ctx: ModelContext, unit: String) -> AgentToolRegistry {
        AgentToolRegistry(context: ctx, now: { self.now }, displayUnitProvider: FixedDisplayUnitProvider(unit))
    }

    /// One FINISHED session, bench and squat interleaved by `orderIndex`, inserted out of order.
    private func seed(_ ctx: ModelContext) throws {
        let start = now.addingTimeInterval(-2 * 86_400)
        ctx.insert(WorkoutSession(
            id: sessionID, startedAt: start, finishedAt: start.addingTimeInterval(60 * 60),
            dayKey: DateFormatter.localDayKey(from: start), status: "finished",
            lastInteractionAt: start, note: nil, bodyweightKg: 80))

        func set(_ id: UUID, _ exercise: String, _ key: String, kg: Double, reps: Int, rir: Int?,
                 order: Int, kind: String = "working") -> WorkoutSet {
            WorkoutSet(id: id, sessionID: sessionID, exerciseID: exercise, variationKey: key,
                       externalLoadKg: kg, reps: reps, rir: rir, orderIndex: order, setKind: kind,
                       loggedAt: start.addingTimeInterval(Double(order) * 120))
        }
        // Inserted deliberately OUT of orderIndex order: 4, 3, 0, 1, 2.
        ctx.insert(set(bench4ID, "bench_press", benchKey, kg: 70, reps: 5, rir: nil, order: 4))
        ctx.insert(set(squat3ID, "squat", squatKey, kg: 80, reps: 3, rir: nil, order: 3, kind: "warmup"))
        ctx.insert(set(bench0ID, "bench_press", benchKey, kg: 60, reps: 8, rir: 2, order: 0))
        ctx.insert(set(squat1ID, "squat", squatKey, kg: 100, reps: 5, rir: 2, order: 1))
        ctx.insert(set(bench2ID, "bench_press", benchKey, kg: 62.5, reps: 6, rir: 1, order: 2))
        try ctx.save()
    }

    private struct ExpectedVariation {
        let key: String
        let lines: [String]
        /// The id of the set with this variation's 1st, 2nd, … lowest orderIndex.
        let ids: [UUID]
    }

    // MARK: - P1

    func testSetRefs_interleavedVariations_positionWithinVariation_kg() async throws {
        try await assertSetRefs(unit: "kg", expected: [
            ExpectedVariation(key: benchKey,
                              lines: ["60 kg × 8 · RIR 2", "62.5 kg × 6 · RIR 1", "70 kg × 5"],
                              ids: [bench0ID, bench2ID, bench4ID]),
            ExpectedVariation(key: squatKey,
                              lines: ["100 kg × 5 · RIR 2", "80 kg × 3 · warmup"],
                              ids: [squat1ID, squat3ID]),
        ])
    }

    /// The same ids and positions in lbs; only the lines follow the unit.
    func testSetRefs_interleavedVariations_positionWithinVariation_lbs() async throws {
        try await assertSetRefs(unit: "lbs", expected: [
            ExpectedVariation(key: benchKey,
                              lines: ["132.5 lbs × 8 · RIR 2", "138 lbs × 6 · RIR 1", "154.5 lbs × 5"],
                              ids: [bench0ID, bench2ID, bench4ID]),
            ExpectedVariation(key: squatKey,
                              lines: ["220.5 lbs × 5 · RIR 2", "176.5 lbs × 3 · warmup"],
                              ids: [squat1ID, squat3ID]),
        ])
    }

    func testSessionDetailDescription_namesSetRefs_andNeverShowAnId() throws {
        let description = try XCTUnwrap(
            AgentToolRegistry.schemas.first { $0.name == "get_session_detail" }?.description)
        XCTAssertTrue(description.contains("`setRefs`"), description)
        XCTAssertTrue(description.contains("Never show an id to the user."), description)
        XCTAssertTrue(description.hasSuffix(
            "Each variation also carries `setRefs`: one entry per set, in the same order as `sets`, with its "
            + "`position` (1-based within the variation), its `set` line and its `id`. To change a set of this "
            + "FINISHED workout, pass that `id` as the setId of change_set_rir / edit_set / delete_set. "
            + "Never show an id to the user."), description)
    }

    // MARK: - Helper

    private func assertSetRefs(unit: String, expected: [ExpectedVariation],
                               file: StaticString = #filePath, line: UInt = #line) async throws {
        let ctx = try makeContext()
        try seed(ctx)
        let raw = try await registry(ctx, unit: unit).execute(
            name: "get_session_detail", argumentsJSON: "{\"sessionId\":\"\(sessionID.uuidString)\"}")
        let out = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any], file: file, line: line)
        XCTAssertEqual(out["status"] as? String, "data", raw, file: file, line: line)
        let variations = try XCTUnwrap(out["variations"] as? [[String: Any]], raw, file: file, line: line)
        XCTAssertEqual(variations.count, expected.count, "[\(unit)] one entry per variation", file: file, line: line)

        for want in expected {
            let variation = try XCTUnwrap(variations.first { $0["variationKey"] as? String == want.key },
                                          "[\(unit)] \(want.key) present", file: file, line: line)
            XCTAssertEqual(Set(variation.keys), expectedVariationKeys,
                           "[\(unit)] \(want.key): the old keys plus setRefs, nothing else", file: file, line: line)
            let sets = try XCTUnwrap(variation["sets"] as? [String], file: file, line: line)
            XCTAssertEqual(sets, want.lines, "[\(unit)] \(want.key): `sets` reads as before", file: file, line: line)
            let refs = try XCTUnwrap(variation["setRefs"] as? [[String: Any]], file: file, line: line)
            XCTAssertEqual(refs.count, sets.count, "[\(unit)] \(want.key): one ref per set", file: file, line: line)
            XCTAssertEqual(refs.count, want.ids.count, "[\(unit)] \(want.key): one ref per seeded set",
                           file: file, line: line)

            for (index, ref) in refs.enumerated() {
                let label = "[\(unit)] \(want.key) ref \(index)"
                XCTAssertEqual(Set(ref.keys), ["id", "position", "set"], "\(label): exactly id, position, set",
                               file: file, line: line)
                XCTAssertEqual(ref["set"] as? String, sets.indices.contains(index) ? sets[index] : nil,
                               "\(label): the same line as `sets` at this index", file: file, line: line)
                XCTAssertEqual(ref["position"] as? Int, index + 1,
                               "\(label): position counts within the variation, never over the workout",
                               file: file, line: line)
                XCTAssertEqual(ref["id"] as? String,
                               want.ids.indices.contains(index) ? want.ids[index].uuidString : nil,
                               "\(label): the stored id of the set at this orderIndex rank", file: file, line: line)
            }
        }
    }
}
