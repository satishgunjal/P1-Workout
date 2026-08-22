import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.2 Build 7a — audio presence on the note-bearing tools.
///
/// **THE DEFECT THIS FIXES, found on a real device.** Asked how many sessions and exercises carry a
/// voice note, Coach answered "0 sessions and 0 exercises" against a store holding **6 session notes and
/// 5 exercise notes**. The model was not wrong — the tools were blind. The only audio signal in tool
/// output was the voice-only fallback string, which fires only when a note has audio AND NO text; and
/// on-device transcription writes the spoken words INTO `text`, so every dictated note has both. The
/// fallback never fired and audio was invisible.
///
/// The distinction these tests protect: **`kind` and `hasAudio` answer different questions.** `kind`
/// says whether there is a transcript; `hasAudio` says whether there is a recording. A dictated note is
/// `kind: "text"` WITH `hasAudio: true`, and that combination is precisely what used to be unreachable.
@MainActor
final class AgentNoteAudioTests: XCTestCase {

    private let benchKey = "bench_press|angle=flat|equipment=barbell"

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func registry(_ ctx: ModelContext, unit: String = "kg") -> AgentToolRegistry {
        AgentToolRegistry(context: ctx, now: { Date() },
                          displayUnitProvider: FixedDisplayUnitProvider(unit))
    }

    private func decode(_ s: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] ?? [:]
    }

    /// One finished session whose SESSION note and EXERCISE note can each be given any combination of
    /// text and audio — the three shapes the app can actually produce.
    @discardableResult
    private func seed(_ ctx: ModelContext,
                      sessionText: String?, sessionAudio: String?, sessionSecs: Double?,
                      exerciseText: String, exerciseAudio: String?, exerciseSecs: Double?) throws -> UUID {
        let id = UUID()
        let started = Date().addingTimeInterval(-3600)
        ctx.insert(WorkoutSession(id: id, startedAt: started,
                                  finishedAt: started.addingTimeInterval(1800),
                                  dayKey: DateFormatter.localDayKey(from: started), status: "finished",
                                  lastInteractionAt: started, note: sessionText, bodyweightKg: 80,
                                  audioPath: sessionAudio, durationSec: sessionSecs))
        ctx.insert(WorkoutSet(sessionID: id, exerciseID: "bench_press", variationKey: benchKey,
                              externalLoadKg: 60, reps: 8, orderIndex: 0, setKind: "working",
                              loggedAt: started))
        ctx.insert(ExerciseNote(sessionID: id, exerciseID: "bench_press", variationKey: benchKey,
                                text: exerciseText, audioPath: exerciseAudio, durationSec: exerciseSecs))
        try ctx.save()
        return id
    }

    private func detail(_ ctx: ModelContext, _ id: UUID, unit: String = "kg") async throws -> [String: Any] {
        decode(try await registry(ctx, unit: unit).execute(
            name: "get_session_detail", argumentsJSON: "{\"sessionId\":\"\(id.uuidString)\"}"))
    }

    // MARK: - 1. The case that was invisible: text AND audio

    func testDictatedNote_reportsBothTextAndAudio() async throws {
        let ctx = try makeContext()
        let id = try seed(ctx,
                          sessionText: "Felt strong today.", sessionAudio: "voice/s.m4a", sessionSecs: 42,
                          exerciseText: "Elbows tucked.", exerciseAudio: "voice/e.m4a", exerciseSecs: 7)

        let out = try await detail(ctx, id)

        let sessionNote = try XCTUnwrap(out["sessionNote"] as? [String: Any])
        XCTAssertEqual(sessionNote["kind"] as? String, "text", "a transcript exists, so the KIND is text…")
        XCTAssertEqual(sessionNote["hasAudio"] as? Bool, true, "…and a recording exists too")
        XCTAssertEqual(sessionNote["audioSeconds"] as? Int, 42)
        XCTAssertTrue((sessionNote["text"] as? String ?? "").contains("Felt strong today."))

        let exerciseNote = try XCTUnwrap((out["exerciseNotes"] as? [[String: Any]])?.first)
        XCTAssertEqual(exerciseNote["kind"] as? String, "text")
        XCTAssertEqual(exerciseNote["hasAudio"] as? Bool, true, "per-exercise audio surfaces too (v6)")
        XCTAssertEqual(exerciseNote["audioSeconds"] as? Int, 7)
    }

    /// The whole point of the build, as one assertion: a note WITH audio must be distinguishable from a
    /// note with text alone. Before `hasAudio` these two produced identical payloads.
    func testAudioNoteIsDistinguishableFromTextOnlyNote() async throws {
        let withAudio = try makeContext()
        let a = try seed(withAudio, sessionText: "Same words.", sessionAudio: "voice/s.m4a", sessionSecs: 30,
                         exerciseText: "Same words.", exerciseAudio: "voice/e.m4a", exerciseSecs: 5)
        let textOnly = try makeContext()
        let b = try seed(textOnly, sessionText: "Same words.", sessionAudio: nil, sessionSecs: nil,
                         exerciseText: "Same words.", exerciseAudio: nil, exerciseSecs: nil)

        // The `await` is hoisted: `XCTUnwrap` takes an AUTOCLOSURE, which cannot contain one.
        let audioDetail = try await detail(withAudio, a)
        let plainDetail = try await detail(textOnly, b)
        let audioNote = try XCTUnwrap(audioDetail["sessionNote"] as? [String: Any])
        let plainNote = try XCTUnwrap(plainDetail["sessionNote"] as? [String: Any])

        XCTAssertEqual(audioNote["text"] as? String, plainNote["text"] as? String,
                       "precondition: identical text, so text alone cannot tell them apart")
        XCTAssertEqual(audioNote["kind"] as? String, plainNote["kind"] as? String,
                       "precondition: identical kind, which is why `kind` was never the audio signal")
        XCTAssertNotEqual(audioNote["hasAudio"] as? Bool, plainNote["hasAudio"] as? Bool,
                          "…and `hasAudio` is what finally separates them")
    }

    // MARK: - 2. Text-only reports NO audio, and no zero duration

    func testTextOnlyNote_reportsNoAudio_andOmitsDuration() async throws {
        let ctx = try makeContext()
        let id = try seed(ctx, sessionText: "Typed only.", sessionAudio: nil, sessionSecs: nil,
                          exerciseText: "Typed only.", exerciseAudio: nil, exerciseSecs: nil)

        let out = try await detail(ctx, id)
        let sessionNote = try XCTUnwrap(out["sessionNote"] as? [String: Any])

        XCTAssertEqual(sessionNote["hasAudio"] as? Bool, false)
        XCTAssertNil(sessionNote["audioSeconds"],
                     "absent, not zero — 'no recording' and 'a zero-second recording' are different facts")
    }

    // MARK: - 3. The voice-only fallback SURVIVES

    /// `hasAudio` did not replace it. It solves a different problem: a note that is ONLY a recording must
    /// never read as no note at all, and an empty `text` is exactly what "the user wrote nothing" looks
    /// like to the model.
    func testVoiceOnlyNote_keepsItsFallbackString_andAlsoReportsAudio() async throws {
        let ctx = try makeContext()
        let id = try seed(ctx, sessionText: nil, sessionAudio: "voice/s.m4a", sessionSecs: 12,
                          exerciseText: "", exerciseAudio: "voice/e.m4a", exerciseSecs: 9)

        let out = try await detail(ctx, id)

        let sessionNote = try XCTUnwrap(out["sessionNote"] as? [String: Any])
        XCTAssertEqual(sessionNote["kind"] as? String, "voice")
        XCTAssertEqual(sessionNote["text"] as? String, "voice note, 12s, no transcript",
                       "the fallback is unchanged")
        XCTAssertEqual(sessionNote["hasAudio"] as? Bool, true)
        XCTAssertEqual(sessionNote["audioSeconds"] as? Int, 12)

        let exerciseNote = try XCTUnwrap((out["exerciseNotes"] as? [[String: Any]])?.first)
        XCTAssertEqual(exerciseNote["kind"] as? String, "voice")
        XCTAssertEqual(exerciseNote["audioSeconds"] as? Int, 9)
    }

    // MARK: - 4. A duration is not a weight

    /// `docs/metrics.md`'s rule for rest time and RIR: seconds are never unit-converted. 42 seconds is 42
    /// seconds whether the user reads kilograms or pounds.
    func testAudioSecondsAreNeverUnitConverted() async throws {
        let ctx = try makeContext()
        let id = try seed(ctx, sessionText: "Dictated.", sessionAudio: "voice/s.m4a", sessionSecs: 42,
                          exerciseText: "Dictated.", exerciseAudio: "voice/e.m4a", exerciseSecs: 7)

        for unit in ["kg", "lbs"] {
            let out = try await detail(ctx, id, unit: unit)
            let sessionNote = try XCTUnwrap(out["sessionNote"] as? [String: Any])
            let exerciseNote = try XCTUnwrap((out["exerciseNotes"] as? [[String: Any]])?.first)
            XCTAssertEqual(sessionNote["audioSeconds"] as? Int, 42, "unchanged under \(unit)")
            XCTAssertEqual(exerciseNote["audioSeconds"] as? Int, 7, "unchanged under \(unit)")
            XCTAssertEqual(out["unit"] as? String, unit, "precondition: the unit really did change")
        }
    }

    // MARK: - 5. The other note-bearing tool carries it too

    func testGetNotedSessions_alsoCarriesAudio() async throws {
        let ctx = try makeContext()
        try seed(ctx, sessionText: "Dictated.", sessionAudio: "voice/s.m4a", sessionSecs: 15,
                 exerciseText: "Also dictated.", exerciseAudio: "voice/e.m4a", exerciseSecs: 3)

        let out = decode(try await registry(ctx).execute(
            name: "get_noted_sessions", argumentsJSON: #"{"range":"last_3_months"}"#))
        let session = try XCTUnwrap((out["sessions"] as? [[String: Any]])?.first)
        let sessionNote = try XCTUnwrap(session["sessionNote"] as? [String: Any])
        let exerciseNote = try XCTUnwrap((session["exerciseNotes"] as? [[String: Any]])?.first)

        XCTAssertEqual(sessionNote["hasAudio"] as? Bool, true)
        XCTAssertEqual(sessionNote["audioSeconds"] as? Int, 15)
        XCTAssertEqual(exerciseNote["hasAudio"] as? Bool, true)
        XCTAssertEqual(exerciseNote["audioSeconds"] as? Int, 3)
    }

    /// The device question that started this: "how many notes are voice?" is now answerable by counting
    /// `hasAudio`, across a store where every note ALSO has a transcript — the exact shape that used to
    /// return zero.
    func testCountingDictatedNotesAcrossSessions_nowReturnsTheTruth() async throws {
        let ctx = try makeContext()
        for i in 0..<3 {
            let id = UUID()
            let started = Date().addingTimeInterval(-Double(i + 1) * 86_400)
            let dictated = i < 2       // two of the three were dictated
            ctx.insert(WorkoutSession(id: id, startedAt: started,
                                      finishedAt: started.addingTimeInterval(1800),
                                      dayKey: DateFormatter.localDayKey(from: started), status: "finished",
                                      lastInteractionAt: started, note: "Note \(i).", bodyweightKg: 80,
                                      audioPath: dictated ? "voice/\(i).m4a" : nil,
                                      durationSec: dictated ? 20 : nil))
            ctx.insert(WorkoutSet(sessionID: id, exerciseID: "bench_press", variationKey: benchKey,
                                  externalLoadKg: 60, reps: 8, orderIndex: 0, setKind: "working",
                                  loggedAt: started))
        }
        try ctx.save()

        let out = decode(try await registry(ctx).execute(
            name: "get_noted_sessions", argumentsJSON: #"{"range":"last_3_months"}"#))
        let sessions = try XCTUnwrap(out["sessions"] as? [[String: Any]])
        let withAudio = sessions.filter { ($0["sessionNote"] as? [String: Any])?["hasAudio"] as? Bool == true }

        XCTAssertEqual(sessions.count, 3, "all three are noted")
        XCTAssertEqual(withAudio.count, 2, "and two of them were dictated — the answer used to be 0")
    }
}
