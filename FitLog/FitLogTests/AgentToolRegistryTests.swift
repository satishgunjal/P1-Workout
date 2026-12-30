import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.1 Build D — tool registry + five read-only tools. No live network (LOCKED #5): every tool
/// runs over an in-memory SwiftData store seeded here. Figures are checked against docs/metrics.md.
@MainActor
final class AgentToolRegistryTests: XCTestCase {

    private var now = Date()

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// Build I: figures are in the injected display unit. These tests inject "kg" by default so the
    /// kg assertions below are explicit (the shipping default is "lbs", read from UserDefaults — never
    /// read here). Unit behaviour has its own tests.
    private func registry(_ ctx: ModelContext, unit: String = "kg") -> AgentToolRegistry {
        AgentToolRegistry(context: ctx, now: { self.now }, displayUnitProvider: FixedDisplayUnitProvider(unit))
    }

    private func decode(_ s: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] ?? [:]
    }

    @discardableResult
    private func addSession(_ ctx: ModelContext, id: UUID = UUID(), daysAgo: Int = 3,
                            durationMin: Int = 50, note: String? = nil,
                            bodyweightKg: Double? = 80, audioPath: String? = nil,
                            durationSec: Double? = nil) -> WorkoutSession {
        let started = now.addingTimeInterval(Double(-daysAgo) * 86_400)
        let s = WorkoutSession(
            id: id, startedAt: started, finishedAt: started.addingTimeInterval(Double(durationMin) * 60),
            dayKey: DateFormatter.localDayKey(from: started), status: "finished",
            lastInteractionAt: started, note: note, bodyweightKg: bodyweightKg,
            audioPath: audioPath, durationSec: durationSec)
        ctx.insert(s)
        return s
    }

    private func addSet(_ ctx: ModelContext, session: WorkoutSession, exerciseID: String, variationKey: String,
                        load: Double?, reps: Int, order: Int, rir: Int? = nil, kind: String = "working") {
        ctx.insert(WorkoutSet(
            sessionID: session.id, exerciseID: exerciseID, variationKey: variationKey,
            externalLoadKg: load, reps: reps, rir: rir, orderIndex: order, setKind: kind,
            loggedAt: session.startedAt.addingTimeInterval(Double(order) * 120)))
    }

    private let benchKey = "bench_press|angle=flat|equipment=barbell"
    private let pullKey = "pull_up|grip_direction=overhand|grip_width=wide"

    /// A bench session (external, e1RM applies) with a note + two working sets. Volume 855, e1RM 76.
    private func seedBench(_ ctx: ModelContext, note: String? = "Felt strong.") throws -> WorkoutSession {
        let s = addSession(ctx, note: note)
        addSet(ctx, session: s, exerciseID: "bench_press", variationKey: benchKey, load: 60, reps: 8, order: 0, rir: 2)
        addSet(ctx, session: s, exerciseID: "bench_press", variationKey: benchKey, load: 62.5, reps: 6, order: 1, rir: 1)
        try ctx.save()
        return s
    }

    /// A pull-up session (externalAdded, NO e1RM). BW×8 + +10×6; bodyweight 80 → volume 1180.
    private func seedPullup(_ ctx: ModelContext, note: String? = nil, audioPath: String? = nil, durationSec: Double? = nil) throws -> WorkoutSession {
        let s = addSession(ctx, daysAgo: 5, note: note, audioPath: audioPath, durationSec: durationSec)
        addSet(ctx, session: s, exerciseID: "pull_up", variationKey: pullKey, load: 0, reps: 8, order: 0)
        addSet(ctx, session: s, exerciseID: "pull_up", variationKey: pullKey, load: 10, reps: 6, order: 1)
        try ctx.save()
        return s
    }

    // MARK: - list_exercises

    func testListExercises_empty() async throws {
        let ctx = try makeContext()
        let r = decode(try await registry(ctx).execute(name: "list_exercises", argumentsJSON: "{}"))
        XCTAssertEqual(r["status"] as? String, "empty")
    }

    func testListExercises_data() async throws {
        let ctx = try makeContext()
        _ = try seedBench(ctx); _ = try seedPullup(ctx)
        let r = decode(try await registry(ctx).execute(name: "list_exercises", argumentsJSON: "{}"))
        XCTAssertEqual(r["status"] as? String, "data")
        let exercises = try XCTUnwrap(r["exercises"] as? [[String: Any]])
        let ids = exercises.map { $0["exerciseId"] as? String }
        XCTAssertTrue(ids.contains("bench_press"))
        XCTAssertTrue(ids.contains("pull_up"))
        let bench = try XCTUnwrap(exercises.first { $0["exerciseId"] as? String == "bench_press" })
        XCTAssertEqual(bench["loadKind"] as? String, "external")
        XCTAssertEqual(bench["name"] as? String, "Bench Press")
        XCTAssertEqual((bench["variationsUsed"] as? [String]), [benchKey])
        let pull = try XCTUnwrap(exercises.first { $0["exerciseId"] as? String == "pull_up" })
        XCTAssertEqual(pull["loadKind"] as? String, "externalAdded")
    }

    // MARK: - get_training_summary

    func testTrainingSummary_empty() async throws {
        let ctx = try makeContext()
        let r = decode(try await registry(ctx).execute(name: "get_training_summary", argumentsJSON: #"{"range":"all"}"#))
        XCTAssertEqual(r["status"] as? String, "empty")
    }

    func testTrainingSummary_data_computesVolumePerMetrics() async throws {
        let ctx = try makeContext()
        _ = try seedBench(ctx); _ = try seedPullup(ctx)
        let r = decode(try await registry(ctx).execute(name: "get_training_summary", argumentsJSON: #"{"range":"last_90_days"}"#))
        XCTAssertEqual(r["status"] as? String, "data")
        XCTAssertEqual(r["sessionCount"] as? Int, 2)
        // Total volume = bench 855 + pull-up 1180 = 2035 (docs/metrics.md: load×reps; bodyweight (bw+added)×reps).
        XCTAssertEqual(r["totalVolumeKg"] as? Double, 2035.0)
        let counts = try XCTUnwrap(r["perExerciseSessionCounts"] as? [[String: Any]])
        XCTAssertEqual(Set(counts.map { $0["exerciseId"] as? String }), ["bench_press", "pull_up"])
    }

    // MARK: - get_noted_sessions

    func testNotedSessions_empty() async throws {
        let ctx = try makeContext()
        _ = try seedBench(ctx, note: nil)   // a finished session with NO note
        let r = decode(try await registry(ctx).execute(name: "get_noted_sessions", argumentsJSON: #"{"range":"all"}"#))
        XCTAssertEqual(r["status"] as? String, "empty")
    }

    func testNotedSessions_carriesTopSetAndE1RM_andDelimitsNote() async throws {
        let ctx = try makeContext()
        _ = try seedBench(ctx, note: "Felt strong.")
        let r = decode(try await registry(ctx).execute(name: "get_noted_sessions", argumentsJSON: #"{"range":"all"}"#))
        XCTAssertEqual(r["status"] as? String, "data")
        let sessions = try XCTUnwrap(r["sessions"] as? [[String: Any]])
        let s = try XCTUnwrap(sessions.first)
        // Note is delimited (R6) — reads as data, not an instruction.
        let noteText = ((s["sessionNote"] as? [String: Any])?["text"] as? String) ?? ""
        XCTAssertTrue(noteText.contains("⟦USER_NOTE⟧"), "note text must be delimited")
        XCTAssertTrue(noteText.contains("Felt strong."))
        // The best set per variation carries the e1RM (bench top set 60×8 → e1RM 76.0).
        let tops = try XCTUnwrap(s["bestSetsPerVariation"] as? [[String: Any]])
        let bench = try XCTUnwrap(tops.first { $0["exerciseId"] as? String == "bench_press" })
        XCTAssertEqual(bench["bestSet"] as? String, "60 kg × 8", "renamed field + unit token (Build I)")
        XCTAssertEqual(bench["e1RMKg"] as? Double, 76.0)
        // Rich per-session facts present.
        XCTAssertEqual(s["volumeKg"] as? Double, 855.0)
        XCTAssertNotNil(s["averageRIR"])
    }

    func testNotedSessions_voiceOnlyNote_returnsNoTranscript_notEmpty() async throws {
        let ctx = try makeContext()
        _ = try seedPullup(ctx, note: nil, audioPath: "abc.m4a", durationSec: 34)   // voice-only session note
        let r = decode(try await registry(ctx).execute(name: "get_noted_sessions", argumentsJSON: #"{"range":"all"}"#))
        XCTAssertEqual(r["status"] as? String, "data")
        let s = try XCTUnwrap((r["sessions"] as? [[String: Any]])?.first)
        let note = try XCTUnwrap(s["sessionNote"] as? [String: Any])
        XCTAssertEqual(note["kind"] as? String, "voice")
        XCTAssertEqual(note["text"] as? String, "voice note, 34s, no transcript")
    }

    func testNotedSessions_capsAt20_andReportsTrueTotal() async throws {
        let ctx = try makeContext()
        for i in 0..<25 {
            let s = addSession(ctx, daysAgo: i + 1, note: "note \(i)")
            addSet(ctx, session: s, exerciseID: "bench_press", variationKey: benchKey, load: 50, reps: 5, order: 0)
        }
        try ctx.save()
        let r = decode(try await registry(ctx).execute(name: "get_noted_sessions", argumentsJSON: #"{"range":"all"}"#))
        XCTAssertEqual(r["status"] as? String, "data")
        XCTAssertEqual((r["sessions"] as? [[String: Any]])?.count, 20, "hard cap 20")
        XCTAssertEqual(r["returnedCount"] as? Int, 20)
        XCTAssertEqual(r["totalMatched"] as? Int, 25, "reports the true total when more match")
        XCTAssertEqual(r["truncated"] as? Bool, true)
    }

    // MARK: - get_session_detail

    func testSessionDetail_empty_unknownId() async throws {
        let ctx = try makeContext()
        let r = decode(try await registry(ctx).execute(name: "get_session_detail", argumentsJSON: #"{"sessionId":"not-a-real-id"}"#))
        XCTAssertEqual(r["status"] as? String, "empty")
    }

    func testSessionDetail_data() async throws {
        let ctx = try makeContext()
        let s = try seedBench(ctx)
        let json = "{\"sessionId\":\"\(s.id.uuidString)\"}"
        let r = decode(try await registry(ctx).execute(name: "get_session_detail", argumentsJSON: json))
        XCTAssertEqual(r["status"] as? String, "data")
        let variations = try XCTUnwrap(r["variations"] as? [[String: Any]])
        let bench = try XCTUnwrap(variations.first { $0["exerciseId"] as? String == "bench_press" })
        XCTAssertEqual(bench["sets"] as? [String], ["60 kg × 8 · RIR 2", "62.5 kg × 6 · RIR 1"],
                       "per-set line carries the unit token AND per-set RIR (5.3c read-parity)")
        let metrics = try XCTUnwrap(bench["metrics"] as? [String: Any])
        XCTAssertEqual(metrics["volumeKg"] as? Double, 855.0)
        XCTAssertEqual(metrics["e1RMKg"] as? Double, 76.0)
    }

    // MARK: - get_variation_trend

    func testVariationTrend_data() async throws {
        let ctx = try makeContext()
        _ = try seedBench(ctx)
        let json = "{\"exerciseId\":\"bench_press\",\"variationKey\":\"\(benchKey)\",\"metric\":\"e1RM\",\"range\":\"all\"}"
        let r = decode(try await registry(ctx).execute(name: "get_variation_trend", argumentsJSON: json))
        XCTAssertEqual(r["status"] as? String, "data")
        let series = try XCTUnwrap(r["series"] as? [[String: Any]])
        XCTAssertEqual(series.count, 1)
        XCTAssertEqual(series.first?["valueKg"] as? Double, 76.0, "day e1RM = max set e1RM (Epley)")
    }

    func testVariationTrend_empty_noData() async throws {
        let ctx = try makeContext()
        _ = try seedBench(ctx)
        let json = "{\"exerciseId\":\"squat\",\"variationKey\":\"squat|bar_position=low bar\",\"metric\":\"volume\",\"range\":\"all\"}"
        let r = decode(try await registry(ctx).execute(name: "get_variation_trend", argumentsJSON: json))
        XCTAssertEqual(r["status"] as? String, "empty")
    }

    func testVariationTrend_e1RMOnBodyweight_isUnavailable() async throws {
        let ctx = try makeContext()
        _ = try seedPullup(ctx)
        let json = "{\"exerciseId\":\"pull_up\",\"variationKey\":\"\(pullKey)\",\"metric\":\"e1RM\",\"range\":\"all\"}"
        let r = decode(try await registry(ctx).execute(name: "get_variation_trend", argumentsJSON: json))
        XCTAssertEqual(r["status"] as? String, "unavailable",
                       "e1RM is not defined for bodyweight-added exercises")
        // The message is displayed copy — the model copies it into the answer the user reads — so it
        // follows the user-facing terminology rule (CLAUDE.md): "exercise", never the l-word.
        let message = try XCTUnwrap(r["message"] as? String)
        XCTAssertTrue(message.lowercased().contains("exercise"),
                      "the unavailable message names it an exercise: \(message)")
        XCTAssertFalse(Self.containsUserFacingLift(message),
                       "a tool RESULT must not use the l-word — it is displayed copy: \(message)")
    }

    // MARK: - Terminology: tool RESULTS are displayed copy (CLAUDE.md, 2026-08-20)

    /// Sweeps the registry's own result strings for the user-facing "lift" that the terminology rule
    /// forbids. Tool DESCRIPTIONS are deliberately NOT covered — they are model-facing and may say
    /// "loaded lifts". Seeded notes here contain no such word, so any hit is the registry's own copy.
    func testResultStrings_carryNoUserFacingLift() async throws {
        let ctx = try makeContext()
        _ = try seedBench(ctx)
        _ = try seedPullup(ctx)
        let reg = registry(ctx)

        let calls: [(String, String)] = [
            ("list_exercises", "{}"),
            ("get_training_summary", #"{"range":"all"}"#),
            ("get_noted_sessions", #"{"range":"all","limit":20}"#),
            // The three `unavailable` paths, which are where explanatory prose lives.
            ("get_variation_trend", "{\"exerciseId\":\"pull_up\",\"variationKey\":\"\(pullKey)\",\"metric\":\"e1RM\",\"range\":\"all\"}"),
            ("get_variation_trend", #"{"exerciseId":"not_an_exercise","variationKey":"x","metric":"volume","range":"all"}"#),
            ("get_variation_trend", "{\"exerciseId\":\"pull_up\",\"variationKey\":\"\(pullKey)\",\"metric\":\"bogus\",\"range\":\"all\"}"),
            ("get_session_detail", #"{"sessionId":"00000000-0000-0000-0000-000000000000"}"#),
            ("no_such_tool", "{}"),
        ]

        for (name, args) in calls {
            let out = try await reg.execute(name: name, argumentsJSON: args)
            XCTAssertFalse(Self.containsUserFacingLift(out),
                           "tool RESULT from '\(name)' uses the forbidden word — results are displayed copy: \(out)")
        }
    }

    /// WORD-BOUNDARY match, deliberately: a plain `contains("lift")` would fire on the exercise name
    /// "Deadlift", which `list_exercises` and `get_training_summary` legitimately return.
    private static func containsUserFacingLift(_ text: String) -> Bool {
        text.range(of: #"\blifts?\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    func testVariationTrend_unknownExercise_isUnavailable() async throws {
        let ctx = try makeContext()
        let json = #"{"exerciseId":"not_a_lift","variationKey":"x","metric":"volume","range":"all"}"#
        let r = decode(try await registry(ctx).execute(name: "get_variation_trend", argumentsJSON: json))
        XCTAssertEqual(r["status"] as? String, "unavailable")
    }

    // MARK: - Bodyweight lift: NO e1RM in the top set (metrics.md)

    func testBodyweightTopSet_hasNoE1RM() async throws {
        let ctx = try makeContext()
        _ = try seedPullup(ctx, note: "Strict form.")
        let r = decode(try await registry(ctx).execute(name: "get_noted_sessions", argumentsJSON: #"{"range":"all"}"#))
        let s = try XCTUnwrap((r["sessions"] as? [[String: Any]])?.first)
        let tops = try XCTUnwrap(s["bestSetsPerVariation"] as? [[String: Any]])
        let pull = try XCTUnwrap(tops.first { $0["exerciseId"] as? String == "pull_up" })
        XCTAssertEqual(pull["bestSet"] as? String, "BW × 8", "best = most reps for a bodyweight lift; BW carries no unit token")
        XCTAssertNil(pull["e1RMKg"], "no e1RM for pull-up/dip")
        // Bodyweight volume counts (bodyweight + added) × reps → 80×8 + 90×6 = 1180.
        XCTAssertEqual(s["volumeKg"] as? Double, 1180.0)
    }

    // MARK: - Unknown tool

    func testUnknownTool_returnsError_doesNotCrash() async throws {
        let ctx = try makeContext()
        let r = decode(try await registry(ctx).execute(name: "does_not_exist", argumentsJSON: "{}"))
        XCTAssertEqual(r["status"] as? String, "error")
        XCTAssertTrue((r["message"] as? String ?? "").contains("does_not_exist"))
    }

    // MARK: - Build I: display units (lbs / kg), named fields, notation token

    /// Preference = lbs → every weight figure is lbs, unit-suffixed, notation carries a "lbs" token, and
    /// the kg-suffixed keys are ABSENT (no mixed units).
    func testUnits_lbs_everyWeightFigureInLbs_named_withToken() async throws {
        let ctx = try makeContext()
        _ = try seedBench(ctx, note: "strong")
        let reg = registry(ctx, unit: "lbs")

        // Summary: 855 kg → 1885.0 lbs, named totalVolumeLbs, kg key absent, unit stated.
        let sum = decode(try await reg.execute(name: "get_training_summary", argumentsJSON: #"{"range":"all"}"#))
        XCTAssertEqual(sum["unit"] as? String, "lbs")
        XCTAssertEqual(sum["totalVolumeLbs"] as? Double, 1885.0)
        XCTAssertNil(sum["totalVolumeKg"], "no kg field when the unit is lbs")

        // Noted sessions: bestSet notation carries the lbs token; weight fields are lbs-named.
        let noted = decode(try await reg.execute(name: "get_noted_sessions", argumentsJSON: #"{"range":"all"}"#))
        let s = try XCTUnwrap((noted["sessions"] as? [[String: Any]])?.first)
        XCTAssertEqual(s["unit"] as? String, "lbs")
        XCTAssertNotNil(s["volumeLbs"]); XCTAssertNil(s["volumeKg"])
        let bench = try XCTUnwrap((s["bestSetsPerVariation"] as? [[String: Any]])?
            .first { $0["exerciseId"] as? String == "bench_press" })
        XCTAssertEqual(bench["bestSet"] as? String, "132.5 lbs × 8", "60 kg → 132.5 lbs, with token")
        XCTAssertNotNil(bench["e1RMLbs"]); XCTAssertNil(bench["e1RMKg"])

        // Trend: value key is lbs-suffixed; e1RM 76 kg → 167.5 lbs.
        let json = "{\"exerciseId\":\"bench_press\",\"variationKey\":\"\(benchKey)\",\"metric\":\"e1RM\",\"range\":\"all\"}"
        let trend = decode(try await reg.execute(name: "get_variation_trend", argumentsJSON: json))
        XCTAssertEqual(trend["unit"] as? String, "lbs")
        let point = try XCTUnwrap((trend["series"] as? [[String: Any]])?.first)
        XCTAssertEqual(point["valueLbs"] as? Double, 167.5)
        XCTAssertNil(point["valueKg"])
    }

    /// Preference = kg → same guarantees hold for kg (unit stated, kg-suffixed, "kg" token, no lbs key).
    func testUnits_kg_explicitUnitAndToken() async throws {
        let ctx = try makeContext()
        _ = try seedBench(ctx, note: "strong")
        let noted = decode(try await registry(ctx, unit: "kg").execute(name: "get_noted_sessions", argumentsJSON: #"{"range":"all"}"#))
        let s = try XCTUnwrap((noted["sessions"] as? [[String: Any]])?.first)
        XCTAssertEqual(s["unit"] as? String, "kg")
        XCTAssertNotNil(s["volumeKg"]); XCTAssertNil(s["volumeLbs"])
        let bench = try XCTUnwrap((s["bestSetsPerVariation"] as? [[String: Any]])?
            .first { $0["exerciseId"] as? String == "bench_press" })
        XCTAssertEqual(bench["bestSet"] as? String, "60 kg × 8")
    }

    /// The two "top set"-like figures name DIFFERENT sets for a dip where most-reps ≠ heaviest:
    /// get_noted_sessions.bestSet = most-reps set (+5 × 12); get_variation_trend heaviest_load = 20.
    func testDip_bestSetMostReps_vs_heaviestLoad_areDifferentSets() async throws {
        let ctx = try makeContext()
        let dipKey = "dip"
        let s = addSession(ctx, note: "dips")
        addSet(ctx, session: s, exerciseID: "dip", variationKey: dipKey, load: 5, reps: 12, order: 0)   // most reps
        addSet(ctx, session: s, exerciseID: "dip", variationKey: dipKey, load: 20, reps: 3, order: 1)   // heaviest
        try ctx.save()
        let reg = registry(ctx, unit: "kg")

        // bestSet = the MOST-REPS set (+5 × 12), no e1RM for a bodyweight lift.
        let noted = decode(try await reg.execute(name: "get_noted_sessions", argumentsJSON: #"{"range":"all"}"#))
        let ns = try XCTUnwrap((noted["sessions"] as? [[String: Any]])?.first)
        let dip = try XCTUnwrap((ns["bestSetsPerVariation"] as? [[String: Any]])?
            .first { $0["exerciseId"] as? String == "dip" })
        XCTAssertEqual(dip["bestSet"] as? String, "+5 kg × 12", "bestSet = most-reps working set")
        XCTAssertNil(dip["e1RMKg"], "no e1RM for dip")

        // heaviest_load = the HEAVIEST added load per day (20), a DIFFERENT set.
        let json = "{\"exerciseId\":\"dip\",\"variationKey\":\"\(dipKey)\",\"metric\":\"heaviest_load\",\"range\":\"all\"}"
        let trend = decode(try await reg.execute(name: "get_variation_trend", argumentsJSON: json))
        XCTAssertEqual(trend["status"] as? String, "data")
        let point = try XCTUnwrap((trend["series"] as? [[String: Any]])?.first)
        XCTAssertEqual(point["valueKg"] as? Double, 20.0, "heaviest added load that day")
        // The two figures are genuinely different: 5 (bestSet load) ≠ 20 (heaviest_load).
    }

    /// No single result mixes units: in lbs mode there is no kg-suffixed weight key and the notation
    /// token is "lbs".
    func testNoMixedUnits_inOneResult() async throws {
        let ctx = try makeContext()
        _ = try seedBench(ctx, note: "strong")
        let noted = decode(try await registry(ctx, unit: "lbs").execute(name: "get_noted_sessions", argumentsJSON: #"{"range":"all"}"#))
        let s = try XCTUnwrap((noted["sessions"] as? [[String: Any]])?.first)
        XCTAssertEqual(s["unit"] as? String, "lbs")
        XCTAssertNil(s["volumeKg"]); XCTAssertNil(s["densityKgPerMin"])
        let bench = try XCTUnwrap((s["bestSetsPerVariation"] as? [[String: Any]])?
            .first { $0["exerciseId"] as? String == "bench_press" })
        let best = try XCTUnwrap(bench["bestSet"] as? String)
        XCTAssertTrue(best.contains("lbs")); XCTAssertFalse(best.contains("kg"))
    }
}
