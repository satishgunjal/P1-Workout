import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.2 Build 7c — the two READ-ONLY tools `get_personal_records` and `get_settings`.
///
/// PR coverage is mostly the per-load-mode APPLICABILITY table from `docs/metrics.md` (LOCKED): which of
/// the four PR kinds each load mode even has, asserted as PRESENCE/ABSENCE of a field, not merely a nil
/// that happened to be absent. Exact numbers are pinned byte-for-byte by `AgentToolGoldenTests`.
///
/// No live API (LOCKED #5): everything runs over an in-memory store.
@MainActor
final class AgentPRSettingsToolsTests: XCTestCase {

    private var ctx: ModelContext!
    private var repo: WorkoutRepository!

    override func setUp() {
        super.setUp()
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ctx = ModelContext(try! ModelContainer(for: schema, configurations: [config]))
        repo = WorkoutRepository(context: ctx)
        // Custom stack/band exercises must resolve their loadKind/name for the output's loadKind field.
        let c = ctx!
        ExerciseCatalog.registerCustomProvider { [c] in (try? c.fetch(FetchDescriptor<CustomExercise>())) ?? [] }
    }

    override func tearDown() {
        ExerciseCatalog.registerCustomProvider(nil)   // never leak into another suite
        ctx = nil
        repo = nil
        super.tearDown()
    }

    private func registry(unit: String = "kg", barWeightKg: Double = 20.41) -> AgentToolRegistry {
        AgentToolRegistry(context: ctx, now: { Date() },
                          displayUnitProvider: FixedDisplayUnitProvider(unit),
                          barWeightProvider: FixedBarWeightProvider(barWeightKg))
    }

    private func decode(_ s: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] ?? [:]
    }

    @discardableResult
    private func finishedSession(bodyweightKg: Double? = 80) -> UUID {
        let id = UUID()
        let started = Date().addingTimeInterval(-Double.random(in: 3600...360000))
        ctx.insert(WorkoutSession(id: id, startedAt: started, finishedAt: started.addingTimeInterval(1800),
                                  dayKey: DateFormatter.localDayKey(from: started), status: "finished",
                                  lastInteractionAt: started, bodyweightKg: bodyweightKg))
        return id
    }

    /// A kg-bearing set (external / bodyweight-added), variationKey `<exerciseID>|k`.
    private func kgSet(_ sid: UUID, _ exerciseID: String, kg: Double, reps: Int, order: Int = 0) {
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: exerciseID, variationKey: "\(exerciseID)|k",
                              externalLoadKg: kg, reps: reps, orderIndex: order, setKind: "working",
                              loggedAt: Date()))
    }

    private func records(_ out: [String: Any], _ exerciseID: String) -> [String: Any]? {
        (out["personalRecords"] as? [[String: Any]])?
            .first { $0["exerciseId"] as? String == exerciseID }?["records"] as? [String: Any]
    }

    // MARK: - Loaded lift: all four kinds

    func testPR_loadedLift_allFourKinds() async throws {
        let sid = finishedSession()
        kgSet(sid, "bench_press", kg: 60, reps: 8, order: 0)   // e1RM 76, heaviest 60, vol 480, reps 8
        kgSet(sid, "bench_press", kg: 62.5, reps: 6, order: 1) // heaviest 62.5
        try ctx.save()

        let out = decode(try await registry().execute(name: "get_personal_records", argumentsJSON: "{}"))
        let r = records(out, "bench_press")
        XCTAssertEqual(r?["bestE1RMKg"] as? Double, 76)
        XCTAssertEqual(r?["heaviestLoadKg"] as? Double, 62.5)
        XCTAssertEqual(r?["bestVolumeKg"] as? Double, 480)   // 60×8 beats 62.5×6 (375)
        XCTAssertEqual(r?["mostReps"] as? Int, 8)
    }

    // MARK: - A tie does not inflate a PR (strictly greater)

    func testPR_tie_doesNotRaiseTheRecord() async throws {
        let sid = finishedSession()
        kgSet(sid, "bench_press", kg: 60, reps: 8, order: 0)
        kgSet(sid, "bench_press", kg: 60, reps: 8, order: 1)   // identical — a tie, not a higher PR
        try ctx.save()

        let out = decode(try await registry().execute(name: "get_personal_records", argumentsJSON: "{}"))
        let r = records(out, "bench_press")
        // Values are the single-set maxima; a tie neither doubles nor raises them.
        XCTAssertEqual(r?["bestE1RMKg"] as? Double, 76)
        XCTAssertEqual(r?["heaviestLoadKg"] as? Double, 60)
        XCTAssertEqual(r?["bestVolumeKg"] as? Double, 480)
        XCTAssertEqual(r?["mostReps"] as? Int, 8)
    }

    // MARK: - Bodyweight-added: NO e1RM (asserted absent, not accidentally nil)

    func testPR_pullup_noE1RMButOthers() async throws {
        let sid = finishedSession()
        kgSet(sid, "pull_up", kg: 0, reps: 8, order: 0)    // BW
        kgSet(sid, "pull_up", kg: 10, reps: 6, order: 1)   // +10
        try ctx.save()

        let out = decode(try await registry().execute(name: "get_personal_records", argumentsJSON: "{}"))
        let r = records(out, "pull_up")
        XCTAssertNil(r?["bestE1RMKg"], "e1RM does not apply to a bodyweight-added lift — the key must be absent")
        XCTAssertEqual(r?["heaviestLoadKg"] as? Double, 10, "top added load")
        // PR volume is the best SINGLE working set, not the session total: max((80+0)×8=640, (80+10)×6=540).
        XCTAssertEqual(r?["bestVolumeKg"] as? Double, 640)
        XCTAssertEqual(r?["mostReps"] as? Int, 8)
    }

    func testPR_dip_noE1RM() async throws {
        let sid = finishedSession()
        kgSet(sid, "dip", kg: 5, reps: 10)
        try ctx.save()

        let r = records(decode(try await registry().execute(name: "get_personal_records", argumentsJSON: "{}")), "dip")
        XCTAssertNil(r?["bestE1RMKg"], "dip is bodyweight-added — no e1RM PR")
        XCTAssertEqual(r?["mostReps"] as? Int, 10)
    }

    // MARK: - Stack: heaviest (position) + reps only. Synthetic.

    func testPR_stack_positionAndRepsOnly() async throws {
        let ex = try repo.createCustomExercise(name: "Lat Pulldown", dimensions: [],
                                               loadType: "barbell", loadKind: "stack")
        let sid = finishedSession()
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: ex.id, variationKey: "\(ex.id)|k",
                              reps: 12, orderIndex: 0, setKind: "working", loadMode: "stack", stackPosition: 5))
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: ex.id, variationKey: "\(ex.id)|k",
                              reps: 10, orderIndex: 1, setKind: "working", loadMode: "stack", stackPosition: 7))
        try ctx.save()

        let r = records(decode(try await registry().execute(name: "get_personal_records", argumentsJSON: "{}")), ex.id)
        XCTAssertEqual(r?["heaviestStackPosition"] as? Int, 7, "heaviest = the highest stack position")
        XCTAssertEqual(r?["mostReps"] as? Int, 12)
        XCTAssertNil(r?["bestE1RMKg"], "stack carries no kilograms — no e1RM PR")
        XCTAssertNil(r?["bestVolumeKg"], "stack carries no kilograms — no volume PR")
        XCTAssertNil(r?["heaviestLoadKg"], "a stack heaviest is an ordinal, never a weight")
    }

    // MARK: - Band: most reps ONLY. Synthetic.

    func testPR_band_repsOnly_noHeaviest() async throws {
        let ex = try repo.createCustomExercise(name: "Band Pull-Apart", dimensions: [],
                                               loadType: "barbell", loadKind: "band")
        let sid = finishedSession()
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: ex.id, variationKey: "\(ex.id)|k",
                              reps: 20, orderIndex: 0, setKind: "working", loadMode: "band", bandLabel: "Green"))
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: ex.id, variationKey: "\(ex.id)|k",
                              reps: 15, orderIndex: 1, setKind: "working", loadMode: "band", bandLabel: "Blue"))
        try ctx.save()

        let r = records(decode(try await registry().execute(name: "get_personal_records", argumentsJSON: "{}")), ex.id)
        XCTAssertEqual(r?["mostReps"] as? Int, 20)
        XCTAssertNil(r?["heaviestStackPosition"], "band labels have no order — no heaviest of any kind")
        XCTAssertNil(r?["heaviestLoadKg"])
        XCTAssertNil(r?["bestE1RMKg"])
        XCTAssertNil(r?["bestVolumeKg"])
    }

    // MARK: - Units

    func testPR_bothUnits_noMixedResult() async throws {
        let sid = finishedSession()
        kgSet(sid, "bench_press", kg: 60, reps: 8)
        try ctx.save()

        let kg = records(decode(try await registry(unit: "kg").execute(name: "get_personal_records", argumentsJSON: "{}")), "bench_press")
        XCTAssertNotNil(kg?["bestE1RMKg"]); XCTAssertNil(kg?["bestE1RMLbs"])
        let lbs = records(decode(try await registry(unit: "lbs").execute(name: "get_personal_records", argumentsJSON: "{}")), "bench_press")
        XCTAssertNotNil(lbs?["bestE1RMLbs"]); XCTAssertNil(lbs?["bestE1RMKg"], "no result mixes units")
    }

    // MARK: - Filter + empty

    func testPR_unknownExerciseFilter_unavailable() async throws {
        let out = decode(try await registry().execute(name: "get_personal_records", argumentsJSON: #"{"exerciseId":"nope"}"#))
        XCTAssertEqual(out["status"] as? String, "unavailable")
    }

    func testPR_noSets_empty() async throws {
        let out = decode(try await registry().execute(name: "get_personal_records", argumentsJSON: "{}"))
        XCTAssertEqual(out["status"] as? String, "empty")
    }

    func testPR_variationOrder_isDeterministicAndCatalogFirst() async throws {
        // Seeded OUT of catalog order; the tool must return catalog order (bench=1, squat=2) then exerciseId.
        let s1 = finishedSession(); kgSet(s1, "squat", kg: 100, reps: 5)
        let s2 = finishedSession(); kgSet(s2, "bench_press", kg: 60, reps: 8)
        try ctx.save()

        let out = decode(try await registry().execute(name: "get_personal_records", argumentsJSON: "{}"))
        let ids = (out["personalRecords"] as? [[String: Any]])?.compactMap { $0["exerciseId"] as? String }
        XCTAssertEqual(ids, ["bench_press", "squat"],
                       "catalog order first; the variationKey is unique so the comparator is total and tie-free")
    }

    // MARK: - Settings: narrow, never the debug key

    func testSettings_returnsOnlyUnitAndBarWeight() async throws {
        let out = decode(try await registry(unit: "lbs", barWeightKg: 20.41).execute(name: "get_settings", argumentsJSON: "{}"))
        XCTAssertEqual(out["status"] as? String, "data")
        XCTAssertEqual(out["displayUnit"] as? String, "lbs")
        XCTAssertEqual(out["unit"] as? String, "lbs")
        XCTAssertEqual(out["barWeightLbs"] as? Double, 45)   // 20.41 kg → 45 lb
        // EXACTLY these keys — nothing security-adjacent, and never the debug API key.
        XCTAssertEqual(Set(out.keys), ["status", "displayUnit", "unit", "barWeightLbs"])
        for leak in ["apiKey", "openai", "key", "hasKey", "lock", "lockEnabled", "backup", "iCloud", "appearance", "faceID"] {
            XCTAssertNil(out[leak], "get_settings must never expose \(leak)")
        }
    }

    func testSettings_kgConversion() async throws {
        let out = decode(try await registry(unit: "kg", barWeightKg: 20.41).execute(name: "get_settings", argumentsJSON: "{}"))
        XCTAssertEqual(out["displayUnit"] as? String, "kg")
        XCTAssertEqual(out["barWeightKg"] as? Double, 20.5)   // kg display rounds to the nearest 0.5 (20.41 → 20.5)
        XCTAssertNil(out["barWeightLbs"], "no mixed unit")
    }
}
