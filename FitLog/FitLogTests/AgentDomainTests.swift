import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.2 Build 5 — the domain model (agent-layer #4).
///
/// The golden suite (`AgentToolGoldenTests`) proves the emitted JSON did not move. THIS suite proves
/// the two properties that make the layer safe to build Build 7's tools on:
///
///   1. **The types carry no arithmetic.** Every encoder echoes what it was handed — no rounding, no
///      scaling, no conversion. If a figure needs computing it comes from `WorkoutRepository` /
///      `SetFormatting` (R1), and a domain type that started doing its own maths would become a second
///      source of truth for a LOCKED metric.
///   2. **Figures match the repository** for the same input, converted exactly once.
@MainActor
final class AgentDomainTests: XCTestCase {

    // MARK: - 1. The unit type

    func testAgentUnit_namesFieldsForItsUnit() {
        XCTAssertEqual(AgentUnit.kilograms.token, "kg")
        XCTAssertEqual(AgentUnit.kilograms.suffix, "Kg")
        XCTAssertEqual(AgentUnit.kilograms.key("volume"), "volumeKg")
        XCTAssertEqual(AgentUnit.pounds.token, "lbs")
        XCTAssertEqual(AgentUnit.pounds.suffix, "Lbs")
        XCTAssertEqual(AgentUnit.pounds.key("totalVolume"), "totalVolumeLbs")
        // Anything that is not "lbs" is kilograms — the same fallback the registry has always used, so
        // a malformed preference can never silently produce an unsuffixed key.
        XCTAssertEqual(AgentUnit(token: "nonsense").suffix, "Kg")
    }

    // MARK: - 2. No arithmetic anywhere in the types

    /// Deliberately awkward values: a long decimal that ANY rounding would visibly change, and figures
    /// that differ between fields so a copy/paste slip cannot pass.
    func testEncoders_echoTheirInputsExactly_noRoundingNoConversion() {
        let unit = AgentUnit.pounds

        let best = AgentBestSet(exerciseId: "bench_press", name: "Bench Press",
                                variationKey: "bench_press|angle=incline|equipment=dumbbell",
                                label: "Bench Press · Incline · Dumbbell",
                                notation: "132.5 lbs × 8", e1RM: 167.53333333333333)
        let bestJSON = best.jsonObject(unit: unit)
        XCTAssertEqual(bestJSON["e1RMLbs"] as? Double, 167.53333333333333,
                       "the encoder must not round — rounding belongs to the builder, once")
        XCTAssertEqual(bestJSON["bestSet"] as? String, "132.5 lbs × 8")
        XCTAssertEqual(bestJSON["variationKey"] as? String, "bench_press|angle=incline|equipment=dumbbell",
                       "the variation key is echoed as given")
        XCTAssertEqual(bestJSON["label"] as? String, "Bench Press · Incline · Dumbbell", "the label is echoed as given")

        let variation = AgentSessionVariation(
            exerciseId: "bench_press", name: "Bench Press", variationKey: "k",
            loadKind: "external", setNotations: ["132.5 lbs × 8"],
            volume: 1885.4444444444443, e1RM: 167.5)
        let metrics = variation.jsonObject(unit: unit)["metrics"] as? [String: Any]
        XCTAssertEqual(metrics?["volumeLbs"] as? Double, 1885.4444444444443)
        XCTAssertEqual(metrics?["e1RMLbs"] as? Double, 167.5)

        let summary = AgentTrainingSummary(
            sessionCount: 2, from: "2026-08-12", to: "2026-08-14",
            perExerciseSessionCounts: [AgentExerciseSessionCount(exerciseId: "bench_press", name: "Bench Press",
                                                                 sessions: 2, workingSets: 7,
                                                                 volume: 1885.4444444444443, excludedSetCount: 1)],
            totalVolume: 4486.5, volumeIsPartial: true,
            excludedSetCount: 3, excludedVolumeNote: "3 sets not counted (stack/band)",
            sessions: [AgentSessionDate(date: "2026-08-14",
                                        sessionId: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!)],
            sessionsNote: nil,
            period: AgentPeriodDays(name: "custom", from: "2026-08-01", to: "2026-08-17"),
            workingSetCount: 11, trainedMinutes: 97,
            averages: AgentPerWorkoutAverages(workingSets: 5.5, minutes: 48.53333333333333, volume: 2243.3000000000002))
        XCTAssertEqual(summary.jsonObject(unit: unit)["totalVolumeLbs"] as? Double, 4486.5)
        // The period figures are echoed as given — no recount, no re-division, no rounding.
        let encoded = summary.jsonObject(unit: unit)
        XCTAssertEqual(encoded["workingSetCount"] as? Int, 11)
        XCTAssertEqual(encoded["trainedMinutes"] as? Int, 97)
        let period = encoded["period"] as? [String: Any]
        XCTAssertEqual(period?["name"] as? String, "custom")
        XCTAssertEqual(period?["from"] as? String, "2026-08-01")
        XCTAssertEqual(period?["to"] as? String, "2026-08-17")
        let averages = encoded["averagesPerWorkout"] as? [String: Any]
        XCTAssertEqual(averages?["workingSets"] as? Double, 5.5)
        XCTAssertEqual(averages?["minutes"] as? Double, 48.53333333333333, "an average is not rounded by the type")
        XCTAssertEqual(averages?["volumeLbs"] as? Double, 2243.3000000000002)
        let exercise = (encoded["perExerciseSessionCounts"] as? [[String: Any]])?.first
        XCTAssertEqual(exercise?["workingSets"] as? Int, 7)
        XCTAssertEqual(exercise?["volumeLbs"] as? Double, 1885.4444444444443, "the exercise volume is echoed")
        XCTAssertEqual(exercise?["excludedSetCount"] as? Int, 1)
        XCTAssertEqual(summary.jsonObject(unit: unit)["volumeIsPartial"] as? Bool, true)
        XCTAssertEqual(summary.jsonObject(unit: unit)["excludedSetCount"] as? Int, 3, "the count is echoed as given")
        XCTAssertEqual(summary.jsonObject(unit: unit)["excludedVolumeNote"] as? String, "3 sets not counted (stack/band)",
                       "the note is echoed as given")
        // Build 7d: the session date+id list encodes; an absent note omits the truncation fields.
        let encodedSessions = summary.jsonObject(unit: unit)["sessions"] as? [[String: Any]]
        XCTAssertEqual(encodedSessions?.first?["date"] as? String, "2026-08-14")
        XCTAssertEqual(encodedSessions?.first?["sessionId"] as? String, "11111111-1111-1111-1111-111111111111")
        XCTAssertNil(summary.jsonObject(unit: unit)["sessionsTruncated"], "no note → no truncation fields")

        let capped = AgentTrainingSummary(
            sessionCount: 200, from: "d", to: "d", perExerciseSessionCounts: [],
            totalVolume: 0, volumeIsPartial: false, excludedSetCount: 0, excludedVolumeNote: nil, sessions: [],
            sessionsNote: "Showing the 120 most recent of 200 sessions.",
            period: AgentPeriodDays(name: "all", from: nil, to: nil), workingSetCount: 0, trainedMinutes: 0,
            averages: AgentPerWorkoutAverages(workingSets: 0, minutes: 0, volume: nil))
        XCTAssertEqual((capped.jsonObject(unit: unit)["period"] as? [String: Any])?.count, 1,
                       "all has no first or last day: only its name")
        XCTAssertNil((capped.jsonObject(unit: unit)["averagesPerWorkout"] as? [String: Any])?["volumeLbs"],
                     "a nil average volume is absent")
        XCTAssertEqual(capped.jsonObject(unit: unit)["sessionsTruncated"] as? Bool, true)
        XCTAssertNotNil(capped.jsonObject(unit: unit)["sessionsNote"])
        XCTAssertEqual(capped.jsonObject(unit: unit)["excludedSetCount"] as? Int, 0, "a zero count is still present")
        XCTAssertNil(capped.jsonObject(unit: unit)["excludedVolumeNote"], "no note → the key is absent, not null")

        let trend = AgentTrend(exerciseId: "e", variationKey: "k", metric: "volume",
                               points: [AgentTrendPoint(date: "2026-08-14", value: 0.30000000000000004)])
        let series = trend.jsonObject(unit: unit)["series"] as? [[String: Any]]
        XCTAssertEqual(series?.first?["valueLbs"] as? Double, 0.30000000000000004,
                       "a float artifact passes through untouched — the type is a carrier, not a calculator")
    }

    /// The same value encoded under both units differs ONLY in the key name and the `unit` token — the
    /// type does not convert, so the number is whatever the builder put in it.
    func testEncoders_doNotConvertBetweenUnits() {
        let summary = AgentTrainingSummary(sessionCount: 1, from: "d", to: "d",
                                           perExerciseSessionCounts: [AgentExerciseSessionCount(
                                               exerciseId: "bench_press", name: "Bench Press", sessions: 1,
                                               workingSets: 3, volume: 100, excludedSetCount: 0)],
                                           totalVolume: 100,
                                           volumeIsPartial: false, excludedSetCount: 2,
                                           excludedVolumeNote: "2 sets not counted (stack/band)",
                                           sessions: [], sessionsNote: nil,
                                           period: AgentPeriodDays(name: "last_7_days", from: "d", to: "d"),
                                           workingSetCount: 3, trainedMinutes: 40,
                                           averages: AgentPerWorkoutAverages(workingSets: 3, minutes: 40, volume: 100))
        let kg = summary.jsonObject(unit: .kilograms)
        let lbs = summary.jsonObject(unit: .pounds)
        XCTAssertEqual(kg["totalVolumeKg"] as? Double, 100)
        XCTAssertEqual(lbs["totalVolumeLbs"] as? Double, 100,
                       "100 stays 100 — conversion happens in the builder, never here")
        for json in [kg, lbs] {
            XCTAssertEqual(json["excludedSetCount"] as? Int, 2, "a set count is unit-free — the same in both units")
            XCTAssertEqual(json["excludedVolumeNote"] as? String, "2 sets not counted (stack/band)")
            XCTAssertEqual(json["workingSetCount"] as? Int, 3, "unit-free")
            XCTAssertEqual(json["trainedMinutes"] as? Int, 40, "minutes are never converted")
        }
        XCTAssertEqual((kg["averagesPerWorkout"] as? [String: Any])?["volumeKg"] as? Double, 100)
        XCTAssertEqual((lbs["averagesPerWorkout"] as? [String: Any])?["volumeLbs"] as? Double, 100,
                       "the average volume stays 100 in either unit — only its key changes")
        XCTAssertNil((lbs["averagesPerWorkout"] as? [String: Any])?["volumeKg"])
        let lbsExercise = (lbs["perExerciseSessionCounts"] as? [[String: Any]])?.first
        XCTAssertEqual(lbsExercise?["volumeLbs"] as? Double, 100)
        XCTAssertNil(lbsExercise?["volumeKg"], "no stale kg key on an exercise entry")
        XCTAssertNil(lbsExercise?["excludedSetCount"], "a zero exercise count is absent")
        let noNote = AgentTrainingSummary(sessionCount: 1, from: "d", to: "d", perExerciseSessionCounts: [],
                                          totalVolume: 100, volumeIsPartial: false, excludedSetCount: 0,
                                          excludedVolumeNote: nil, sessions: [], sessionsNote: nil,
                                          period: AgentPeriodDays(name: "all", from: nil, to: nil),
                                          workingSetCount: 1, trainedMinutes: 0,
                                          averages: AgentPerWorkoutAverages(workingSets: 1, minutes: 0, volume: 100))
        XCTAssertNil(noNote.jsonObject(unit: .pounds)["excludedVolumeNote"], "nil → absent in either unit")
        XCTAssertEqual(kg["unit"] as? String, "kg")
        XCTAssertEqual(lbs["unit"] as? String, "lbs")
        XCTAssertNil(lbs["totalVolumeKg"], "no stale kg key alongside the lbs one")
    }

    // MARK: - 3. Absent is absent — never null, never zero

    func testSessionSummary_omitsAbsentOptionals() {
        let bare = AgentSessionSummary(
            sessionId: UUID(), date: "2026-08-14", volume: 0, volumeIsPartial: false,
            excludedSetCount: 0, excludedVolumeNote: nil, durationMinutes: nil,
            densityPerMinute: nil, averageRIR: nil, sessionNote: nil, exerciseNotes: [], bestSets: [])
        let json = bare.jsonObject(unit: .kilograms)

        for key in ["durationMinutes", "densityKgPerMin", "averageRIR", "excludedVolumeNote", "sessionNote",
                    "bodyweightKg"] {
            XCTAssertNil(json[key], "\(key) must be ABSENT, not null and not zero — an absent duration "
                         + "and a zero duration are different facts")
        }
        XCTAssertNotNil(json["exerciseNotes"], "an empty note list is still present, as an empty array")
        XCTAssertEqual((json["exerciseNotes"] as? [Any])?.count, 0)
        XCTAssertEqual((json["bestSetsPerVariation"] as? [Any])?.count, 0,
                       "the best sets per variation are present, as an empty array")
        XCTAssertNil(json["topSetsPerExercise"], "the per-exercise key is gone")
    }

    func testBestSet_omitsE1RMWhenItDoesNotApply() {
        let bodyweight = AgentBestSet(exerciseId: "pull_up", name: "Pull-up",
                                      variationKey: "pull_up|grip_direction=overhand|grip_width=wide",
                                      label: "Pull-up · Wide · Overhand", notation: "BW × 8", e1RM: nil)
        let json = bodyweight.jsonObject(unit: .kilograms)
        XCTAssertNil(json["e1RMKg"], "e1RM is UNDEFINED for a bodyweight-added exercise, never 0")
        XCTAssertEqual(json["bestSet"] as? String, "BW × 8")
        XCTAssertEqual(json["variationKey"] as? String, "pull_up|grip_direction=overhand|grip_width=wide")
        XCTAssertEqual(json["label"] as? String, "Pull-up · Wide · Overhand")
    }

    // MARK: - 4. Notes keep their three outcomes

    func testNote_textIsDelimited_voiceIsAStub_andAbsentIsNil() {
        let text = AgentNote(kind: .text, text: "⟦USER_NOTE⟧ Felt strong. ⟦END_USER_NOTE⟧",
                             hasAudio: false, durationSeconds: nil)
        XCTAssertEqual(text.jsonObject["kind"] as? String, "text")
        XCTAssertEqual(text.jsonObject["text"] as? String, "⟦USER_NOTE⟧ Felt strong. ⟦END_USER_NOTE⟧")

        let voice = AgentNote(kind: .voice, text: "voice note, 12s, no transcript",
                              hasAudio: true, durationSeconds: 12)
        XCTAssertEqual(voice.jsonObject["kind"] as? String, "voice")

        // An exercise note encodes FLAT — the note's fields beside the exercise's.
        let flat = AgentExerciseNote(exerciseId: "bench_press", name: "Bench Press", note: text).jsonObject
        XCTAssertEqual(flat["exerciseId"] as? String, "bench_press")
        XCTAssertEqual(flat["name"] as? String, "Bench Press")
        XCTAssertEqual(flat["kind"] as? String, "text")
    }

    /// Build 7a — the audio fields are CARRIED, not computed, and `hasAudio` is independent of `kind`.
    func testNote_audioFieldsAreCarriedThroughUnchanged() {
        let dictated = AgentNote(kind: .text, text: "⟦USER_NOTE⟧ Spoken. ⟦END_USER_NOTE⟧",
                                 hasAudio: true, durationSeconds: 42)
        let json = dictated.jsonObject
        XCTAssertEqual(json["kind"] as? String, "text", "a transcript exists…")
        XCTAssertEqual(json["hasAudio"] as? Bool, true, "…and so does a recording — the two are separate")
        XCTAssertEqual(json["audioSeconds"] as? Int, 42, "seconds pass through untouched, never converted")

        let typed = AgentNote(kind: .text, text: "t", hasAudio: false, durationSeconds: nil)
        XCTAssertEqual(typed.jsonObject["hasAudio"] as? Bool, false)
        XCTAssertNil(typed.jsonObject["audioSeconds"],
                     "absent, not zero — no recording differs from a zero-length one")

        // The flat exercise-note encoding carries them too.
        let flat = AgentExerciseNote(exerciseId: "bench_press", name: "Bench Press", note: dictated).jsonObject
        XCTAssertEqual(flat["hasAudio"] as? Bool, true)
        XCTAssertEqual(flat["audioSeconds"] as? Int, 42)
    }

    // MARK: - 5. The figures are the repository's, converted exactly once

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func decode(_ s: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] ?? [:]
    }

    /// Seed one bench session and compare what the TOOL emits against what the REPOSITORY computes for
    /// the same input. If a domain type ever started adjusting a figure, these would diverge.
    func testToolFigures_matchTheRepository_inBothUnits() async throws {
        let ctx = try makeContext()
        let id = UUID()
        let started = Date().addingTimeInterval(-3 * 86_400)
        ctx.insert(WorkoutSession(id: id, startedAt: started,
                                  finishedAt: started.addingTimeInterval(50 * 60),
                                  dayKey: DateFormatter.localDayKey(from: started), status: "finished",
                                  lastInteractionAt: started, note: "n", bodyweightKg: 80))
        let key = "bench_press|angle=flat|equipment=barbell"
        ctx.insert(WorkoutSet(sessionID: id, exerciseID: "bench_press", variationKey: key,
                              externalLoadKg: 60, reps: 8, rir: 2, orderIndex: 0, setKind: "working",
                              loggedAt: started))
        try ctx.save()

        let repo = WorkoutRepository(context: ctx)
        let volumeKg = try repo.sessionVolume(sessionID: id).volumeKg
        let e1rmKg = try XCTUnwrap(repo.bestE1RM(variationKey: key, sessionID: id))

        for unit in ["kg", "lbs"] {
            let registry = AgentToolRegistry(context: ctx, now: { Date() },
                                             displayUnitProvider: FixedDisplayUnitProvider(unit))
            let out = decode(try await registry.execute(
                name: "get_session_detail", argumentsJSON: "{\"sessionId\":\"\(id.uuidString)\"}"))

            let suffix = unit == "lbs" ? "Lbs" : "Kg"
            let expectedVolume = (UnitConversion.toDisplay(volumeKg, unit: unit) * 10).rounded() / 10
            let expectedE1RM = (UnitConversion.toDisplay(e1rmKg, unit: unit) * 10).rounded() / 10

            XCTAssertEqual(out["volume\(suffix)"] as? Double, expectedVolume,
                           "session volume is the repository's figure, converted once")
            XCTAssertEqual(out["unit"] as? String, unit)

            let variation = try XCTUnwrap((out["variations"] as? [[String: Any]])?.first)
            let metrics = try XCTUnwrap(variation["metrics"] as? [String: Any])
            XCTAssertEqual(metrics["e1RM\(suffix)"] as? Double, expectedE1RM,
                           "e1RM is the repository's figure, converted once")
            XCTAssertEqual(variation["loadKind"] as? String, "external",
                           "the domain value carries loadKind (load semantics) — never loadType")
        }
    }

    /// The whole result is in ONE unit: no kg key survives into an lbs result, and no notation string
    /// carries the other unit's token.
    func testNoMixedUnitsInASingleResult() async throws {
        let ctx = try makeContext()
        let id = UUID()
        let started = Date().addingTimeInterval(-3 * 86_400)
        ctx.insert(WorkoutSession(id: id, startedAt: started,
                                  finishedAt: started.addingTimeInterval(50 * 60),
                                  dayKey: DateFormatter.localDayKey(from: started), status: "finished",
                                  lastInteractionAt: started, note: "n", bodyweightKg: 80))
        ctx.insert(WorkoutSet(sessionID: id, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell",
                              externalLoadKg: 60, reps: 8, orderIndex: 0, setKind: "working",
                              loggedAt: started))
        try ctx.save()

        let registry = AgentToolRegistry(context: ctx, now: { Date() },
                                         displayUnitProvider: FixedDisplayUnitProvider("lbs"))
        let raw = try await registry.execute(name: "get_session_detail",
                                             argumentsJSON: "{\"sessionId\":\"\(id.uuidString)\"}")

        XCTAssertTrue(raw.contains("\"unit\":\"lbs\""))
        XCTAssertFalse(raw.contains("Kg\":"), "no kg-suffixed field survives into an lbs result")
        XCTAssertFalse(raw.contains(" kg "), "no notation string carries a kg token in an lbs result")
    }
}
