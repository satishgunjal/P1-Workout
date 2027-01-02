import XCTest
import SwiftData
@testable import FitLog

/// A workout's figures in Coach's session summary (`get_noted_sessions`, `get_session_detail`) come from the app's
/// one definition of each (decisions 19–21):
///   * P17 — density is the Analytics chart's figure: `sessionDensityKgPerMinute` (volume ÷ EXACT minutes), shown
///     through `UnitConversion.toDisplay` only. PLANT: divide by whole minutes → 111.1 kg/min where the chart plots
///     109 → RED.
///   * P18 — average RIR is the one shared function, `WorkoutRepository.averageRIR(of:)`, rounded to one decimal.
///     PLANT: count a missing RIR as 0 → RED.
///   * P19 — one best set per VARIATION (`bestSetsPerVariation`), never per exercise. PLANT: group by exercise →
///     one Bench Press entry → RED.
///   * P34 — `get_noted_sessions`' description says per VARIATION. PLANT: change a word, or leave the old words → RED.
@MainActor
final class AgentToolSessionFiguresTests: XCTestCase {

    /// A fixed instant so the workouts' days are stable across runs.
    private let now = Date(timeIntervalSince1970: 1_787_000_000)   // 2026-08-17T…Z

    private let flatKey = "bench_press|angle=flat|equipment=barbell"
    /// The catalog's own key for Bench Press · Incline · Dumbbell (dimensions angle, equipment — sorted, lowercased).
    private let inclineKey = "bench_press|angle=incline|equipment=dumbbell"

    // MARK: - Fixture

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func registry(_ ctx: ModelContext, unit: String) -> AgentToolRegistry {
        AgentToolRegistry(context: ctx, now: { self.now }, displayUnitProvider: FixedDisplayUnitProvider(unit))
    }

    private func decode(_ s: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] ?? [:]
    }

    /// A finished workout three days before `now`, exactly `seconds` long, with a note (so get_noted_sessions holds it).
    private func workout(_ ctx: ModelContext, seconds: TimeInterval) -> WorkoutSession {
        let start = now.addingTimeInterval(-3 * 86_400)
        let session = WorkoutSession(startedAt: start, finishedAt: start.addingTimeInterval(seconds),
                                     dayKey: DateFormatter.localDayKey(from: start), status: "finished",
                                     lastInteractionAt: start, note: "A note.", bodyweightKg: 80)
        ctx.insert(session)
        return session
    }

    @discardableResult
    private func addSet(_ ctx: ModelContext, _ session: WorkoutSession, key: String, load: Double, reps: Int,
                        order: Int, rir: Int? = nil, kind: String = "working") -> WorkoutSet {
        let set = WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: key,
                             externalLoadKg: load, reps: reps, rir: rir, orderIndex: order, setKind: kind,
                             loggedAt: session.startedAt.addingTimeInterval(Double(order) * 60))
        ctx.insert(set)
        return set
    }

    private func detailRaw(_ ctx: ModelContext, _ session: WorkoutSession, unit: String) async throws -> String {
        try await registry(ctx, unit: unit).execute(
            name: "get_session_detail", argumentsJSON: "{\"sessionId\":\"\(session.id.uuidString)\"}")
    }

    private func notedRaw(_ ctx: ModelContext, unit: String) async throws -> String {
        try await registry(ctx, unit: unit).execute(name: "get_noted_sessions", argumentsJSON: #"{"range":"all"}"#)
    }

    /// The one session summary a get_noted_sessions result holds.
    private func notedSummary(_ raw: String) throws -> [String: Any] {
        let sessions = try XCTUnwrap(decode(raw)["sessions"] as? [[String: Any]], "noted sessions: \(raw)")
        XCTAssertEqual(sessions.count, 1)
        return try XCTUnwrap(sessions.first)
    }

    /// The workout's sets, every kind.
    private func sets(_ ctx: ModelContext, of session: WorkoutSession) throws -> [WorkoutSet] {
        try ctx.fetch(FetchDescriptor<WorkoutSet>()).filter { $0.sessionID == session.id }
    }

    // MARK: - P17 density

    /// 5,000 kg over exactly 2,750 s: the chart plots 5000 / (2750 / 60) = 109.09…; Coach says
    /// `UnitConversion.toDisplay` of that — 109 kg/min, 240.5 lbs/min — in both tools. Whole minutes (45) would
    /// give 111.1.
    func testDensity_isTheAnalyticsFigure_inKgAndLbs() async throws {
        let ctx = try makeContext()
        let session = workout(ctx, seconds: 2750)
        for order in 0..<5 { addSet(ctx, session, key: flatKey, load: 100, reps: 10, order: order) }
        try ctx.save()

        let repo = WorkoutRepository(context: ctx)
        XCTAssertEqual(try repo.sessionVolume(sessionID: session.id).volumeKg, 5000, "the fixture's volume")
        let seriesValue = try XCTUnwrap(try repo.sessionDensitySeries().first { $0.id == session.id }?.value,
                                        "the Analytics chart has a point for the workout")
        XCTAssertEqual(seriesValue, 5000 / (2750 / 60.0), accuracy: 1e-9)

        let kgDetail = try await detailRaw(ctx, session, unit: "kg")
        let kgNoted = try await notedRaw(ctx, unit: "kg")
        let kgNotedOne = try notedSummary(kgNoted)
        let kg = [("get_session_detail", decode(kgDetail)), ("get_noted_sessions", kgNotedOne)]
        for (tool, summary) in kg {
            let density = try XCTUnwrap(summary["densityKgPerMin"] as? Double, "\(tool): density in kg")
            XCTAssertEqual(density, UnitConversion.toDisplay(seriesValue, unit: "kg"),
                           "\(tool): the chart's figure, through toDisplay and nothing else")
            XCTAssertEqual(density, 109.0, "\(tool): never the whole-minute 111.1")
        }

        let lbsDetail = try await detailRaw(ctx, session, unit: "lbs")
        let lbsNoted = try await notedRaw(ctx, unit: "lbs")
        let lbsNotedOne = try notedSummary(lbsNoted)
        let lbs = [("get_session_detail", decode(lbsDetail)), ("get_noted_sessions", lbsNotedOne)]
        for (tool, summary) in lbs {
            let density = try XCTUnwrap(summary["densityLbsPerMin"] as? Double, "\(tool): density in lbs")
            XCTAssertEqual(density, UnitConversion.toDisplay(seriesValue, unit: "lbs"),
                           "\(tool): the chart's figure, through toDisplay and nothing else")
            XCTAssertEqual(density, 240.5, tool)
            XCTAssertNil(summary["densityKgPerMin"], "\(tool): no kg density in an lbs result")
        }
    }

    /// A finished workout of 59 seconds with volume above 0 has no density — in Coach (either unit) or on the chart.
    func testDensity_shorterThan60Seconds_isAbsent() async throws {
        let ctx = try makeContext()
        let session = workout(ctx, seconds: 59)
        addSet(ctx, session, key: flatKey, load: 100, reps: 5, order: 0)
        try ctx.save()

        let repo = WorkoutRepository(context: ctx)
        XCTAssertGreaterThan(try repo.sessionVolume(sessionID: session.id).volumeKg, 0, "the workout has volume")
        for unit in ["kg", "lbs"] {
            let detail = decode(try await detailRaw(ctx, session, unit: unit))
            XCTAssertEqual(detail["status"] as? String, "data", unit)
            XCTAssertNil(detail["densityKgPerMin"], "\(unit): under 60 s → no density")
            XCTAssertNil(detail["densityLbsPerMin"], "\(unit): under 60 s → no density")
        }
        XCTAssertNil(try repo.sessionDensitySeries().first { $0.id == session.id },
                     "the chart has no point for a workout under 60 s")
    }

    // MARK: - P18 average RIR

    /// Working sets RIR 1, 2, 2 and one with none (plus a warm-up with RIR 0, which never counts): the shared
    /// function gives 5/3 and Coach says 1.7. A missing RIR counted as 0 would give 1.25 (1.3); a counted warm-up 1.0.
    func testAverageRIR_leavesOutMissing() async throws {
        let ctx = try makeContext()
        let session = workout(ctx, seconds: 3000)
        addSet(ctx, session, key: flatKey, load: 60, reps: 5, order: 0, rir: 0, kind: "warmup")
        addSet(ctx, session, key: flatKey, load: 100, reps: 5, order: 1, rir: 1)
        addSet(ctx, session, key: flatKey, load: 100, reps: 5, order: 2, rir: 2)
        addSet(ctx, session, key: flatKey, load: 100, reps: 5, order: 3, rir: 2)
        addSet(ctx, session, key: flatKey, load: 100, reps: 5, order: 4, rir: nil)
        try ctx.save()

        let detail = decode(try await detailRaw(ctx, session, unit: "kg"))
        XCTAssertEqual(detail["averageRIR"] as? Double, 1.7)
        let shared = try XCTUnwrap(WorkoutRepository.averageRIR(of: try sets(ctx, of: session)))
        XCTAssertEqual(shared, 5.0 / 3.0, accuracy: 1e-9)
    }

    /// Working sets with no RIR at all: no `averageRIR` key, and the shared function returns nil.
    func testAverageRIR_noRIR_isAbsent() async throws {
        let ctx = try makeContext()
        let session = workout(ctx, seconds: 3000)
        addSet(ctx, session, key: flatKey, load: 100, reps: 5, order: 0, rir: nil)
        addSet(ctx, session, key: flatKey, load: 100, reps: 5, order: 1, rir: nil)
        try ctx.save()

        let detail = decode(try await detailRaw(ctx, session, unit: "kg"))
        XCTAssertEqual(detail["status"] as? String, "data")
        XCTAssertNil(detail["averageRIR"], "no RIR on any working set → absent, never 0")
        XCTAssertNil(WorkoutRepository.averageRIR(of: try sets(ctx, of: session)))
    }

    // MARK: - P19 one best set per variation

    /// Bench Press flat barbell 100 kg × 5 and incline dumbbell 40 kg × 8: two entries, one per variation, each with
    /// its own key, label, best set and e1RM (116.75 and 50.75, the screens' quarter steps), in label order — never one
    /// Bench Press entry.
    func testBestSets_onePerVariation_notPerExercise() async throws {
        let ctx = try makeContext()
        let session = workout(ctx, seconds: 3000)
        let flat = addSet(ctx, session, key: flatKey, load: 100, reps: 5, order: 0)
        let incline = addSet(ctx, session, key: inclineKey, load: 40, reps: 8, order: 1)
        try ctx.save()

        let repo = WorkoutRepository(context: ctx)
        let detail = try await detailRaw(ctx, session, unit: "kg")
        let noted = try await notedRaw(ctx, unit: "kg")
        let notedOne = try notedSummary(noted)
        let results = [("get_session_detail", detail, decode(detail)), ("get_noted_sessions", noted, notedOne)]
        // "Flat" sorts before "Incline", so the flat barbell entry comes first.
        let expected = [(set: flat, key: flatKey, e1RMKg: 116.75), (set: incline, key: inclineKey, e1RMKg: 50.75)]

        for (tool, raw, summary) in results {
            XCTAssertFalse(raw.contains("topSetsPerExercise"), "\(tool): the per-exercise key is gone")
            let entries = try XCTUnwrap(summary["bestSetsPerVariation"] as? [[String: Any]], tool)
            XCTAssertEqual(entries.count, 2, "\(tool): one entry per variation, not one per exercise")
            for (entry, want) in zip(entries, expected) {
                XCTAssertEqual(entry["exerciseId"] as? String, "bench_press", tool)
                XCTAssertEqual(entry["name"] as? String, "Bench Press", tool)
                XCTAssertEqual(entry["variationKey"] as? String, want.key, tool)
                XCTAssertEqual(entry["label"] as? String,
                               VariationFormatting.entryLabel(exerciseID: "bench_press", variationKey: want.key), tool)
                XCTAssertEqual(entry["bestSet"] as? String,
                               SetFormatting.notationWithUnit(for: want.set, displayUnit: "kg"), tool)
                let e1RM = try XCTUnwrap(repo.e1RM(for: want.set), "\(tool): e1RM applies to a loaded lift")
                XCTAssertEqual(entry["e1RMKg"] as? Double, UnitConversion.toDisplay(e1RM, unit: "kg"),
                               "\(tool): the repository's e1RM, through toDisplay and nothing else")
                XCTAssertEqual(entry["e1RMKg"] as? Double, want.e1RMKg, "\(tool): \(want.key)")
            }
            let keys = entries.compactMap { $0["variationKey"] as? String }
            let labels = entries.compactMap { $0["label"] as? String }
            XCTAssertEqual(Set(keys).count, 2, "\(tool): two distinct variation keys")
            XCTAssertEqual(Set(labels).count, 2, "\(tool): two distinct labels")
            XCTAssertEqual(labels, labels.sorted(), "\(tool): entries in label order")
        }
    }

    // MARK: - P34 the description

    func testNotedSessionsDescription_bestSetPerVariation() throws {
        let description = try XCTUnwrap(AgentToolRegistry.schemas.first { $0.name == "get_noted_sessions" },
                                        "get_noted_sessions schema present").description
        XCTAssertTrue(description.contains("AND `bestSet` per VARIATION (`bestSetsPerVariation`, each with its "
                                           + "variation's `label` and its e1RM for loaded lifts)"), description)
        XCTAssertTrue(description.contains("`bestSet` is that VARIATION's BEST working set THIS session"), description)
        XCTAssertFalse(description.contains("AND `bestSet` per exercise"), description)
        XCTAssertFalse(description.contains("that exercise's BEST working set"), description)
    }
}
