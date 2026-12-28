import XCTest
import SwiftData
@testable import FitLog

/// Feature "Coach — copy a workout in one card", slice 1 — THE DURATION, THE NOTE AND THE "ASK" OUTCOME (P5, P6). The
/// source lasted 65 min 59 s unless a test says otherwise. Every user-facing line is asserted as a literal string.
@MainActor
final class AgentWorkoutCopyPlanDurationNoteTests: XCTestCase {

    private typealias F = AgentWorkoutCopyPlanFixture

    private let durationLine = "The duration must be from 1 to 600 minutes."

    /// A finished source with two sets.
    private func makeSource(seconds: Double = 3959, note: String? = nil,
                            audioPath: String? = nil) throws -> (ModelContext, WorkoutSession) {
        let ctx = try F.makeContext()
        let session = F.insertSession(in: ctx, seconds: seconds, note: note, audioPath: audioPath)
        F.insertSet(in: ctx, session, "dip", "dip", kg: 0, reps: 10, rir: 2, order: 1, mode: "bodyweight")
        F.insertSet(in: ctx, session, "bench_press", F.incline, kg: 70, reps: 8, rir: 2, order: 0)
        try ctx.save()
        return (ctx, session)
    }

    private func run(_ source: (ModelContext, WorkoutSession), duration: AgentWorkoutCopyDuration?,
                     note: AgentWorkoutCopyNoteChoice?) -> AgentWorkoutCopyOutcome {
        F.run(source.1, in: source.0, AgentWorkoutCopyRequest(duration: duration, note: note))
    }

    // MARK: - P5 — the duration

    /// P5a — 65 minutes is used as given.
    func testDuration_65_usedAsGiven() throws {
        let source = try makeSource()
        let plan = try XCTUnwrap(F.planOf(run(source, duration: .minutes(65), note: .noNote)))
        XCTAssertEqual(plan.durationMinutes, 65)
    }

    /// P5b — 1 minute is accepted. PLANT: the lower bound moved to 2 → RED.
    func testDuration_1_accepted() throws {
        let source = try makeSource()
        let plan = try XCTUnwrap(F.planOf(run(source, duration: .minutes(1), note: .noNote)))
        XCTAssertEqual(plan.durationMinutes, 1)
    }

    /// P5c — 600 minutes is accepted. PLANT: the upper bound moved to 599 → RED.
    func testDuration_600_accepted() throws {
        let source = try makeSource()
        let plan = try XCTUnwrap(F.planOf(run(source, duration: .minutes(600), note: .noNote)))
        XCTAssertEqual(plan.durationMinutes, 600)
    }

    /// P5d — 0 minutes is refused — before the "ask" for a missing note too (the duration check comes first).
    func testDuration_0_refused() throws {
        let source = try makeSource()
        XCTAssertEqual(run(source, duration: .minutes(0), note: .noNote),
                       .refused("The duration must be from 1 to 600 minutes."))
        XCTAssertEqual(run(source, duration: .minutes(0), note: nil), .refused(durationLine))
        XCTAssertEqual(run(source, duration: .minutes(-5), note: .noNote), .refused(durationLine))
    }

    /// P5e — 601 minutes is refused.
    func testDuration_601_refused() throws {
        let source = try makeSource()
        XCTAssertEqual(run(source, duration: .minutes(601), note: .noNote),
                       .refused("The duration must be from 1 to 600 minutes."))
        XCTAssertEqual(run(source, duration: .minutes(601), note: nil), .refused(durationLine))
    }

    /// P5f — "same as source" gives the source's whole minutes, as `WorkoutRepository.durationMinutes(for:)` counts
    /// them: 65 min 59 s → 65 (truncated, never rounded up).
    func testDuration_sameAsSource_wholeMinutesAsRepositoryCounts() throws {
        let (ctx, session) = try makeSource(seconds: 65 * 60 + 59)
        let plan = try XCTUnwrap(F.planOf(run((ctx, session), duration: .sameAsSource, note: .noNote)))

        XCTAssertEqual(plan.durationMinutes, 65)
        XCTAssertEqual(plan.durationMinutes, WorkoutRepository(context: ctx).durationMinutes(for: session))
    }

    /// P5g — "same as source" for a source of 0 minutes (59 s) is refused with the duration line; so is one over
    /// 600 minutes.
    func testDuration_sameAsSource_zeroMinuteSource_refused() throws {
        let zeroMinutes = try makeSource(seconds: 59)
        XCTAssertEqual(run(zeroMinutes, duration: .sameAsSource, note: .noNote),
                       .refused("The duration must be from 1 to 600 minutes."))
        let overLimit = try makeSource(seconds: 601 * 60)
        XCTAssertEqual(run(overLimit, duration: .sameAsSource, note: .noNote), .refused(durationLine))
    }

    /// P5h — with no duration the outcome is "ask", never a plan. PLANT: a default duration in place of "ask" → RED.
    func testDuration_missing_isAsk_neverAPlan() throws {
        let source = try makeSource()
        let outcome = run(source, duration: nil, note: .noNote)

        XCTAssertNil(F.planOf(outcome))
        let ask = try XCTUnwrap(F.askOf(outcome))
        XCTAssertEqual(ask.missing, [.duration])
    }

    // MARK: - P6 — the note

    /// P6a — keep gives the source's text note, trimmed of whitespace and newlines.
    func testNote_keep_givesSourceTextTrimmed() throws {
        let source = try makeSource(note: "  Shoulder a bit tight.\n")
        let plan = try XCTUnwrap(F.planOf(run(source, duration: .minutes(65), note: .keep)))
        XCTAssertEqual(plan.note, "Shoulder a bit tight.")
    }

    /// P6b — keep for a source with no note (and one with blank text) gives "ask" for the note.
    func testNote_keep_noSourceNote_isAsk() throws {
        for note in [nil, " \n "] as [String?] {
            let source = try makeSource(note: note)
            let outcome = run(source, duration: .minutes(65), note: .keep)
            XCTAssertNil(F.planOf(outcome))
            XCTAssertEqual(F.askOf(outcome), AgentWorkoutCopyAsk(missing: [.note], sourceNote: nil,
                                                                 sourceDurationMinutes: 65))
        }
    }

    /// P6c — keep for a source whose note is only a recording (audio set, text nil or blank) gives "ask".
    func testNote_keep_recordingOnlySourceNote_isAsk() throws {
        for note in [nil, "   "] as [String?] {
            let source = try makeSource(note: note, audioPath: "recording.m4a")
            let outcome = run(source, duration: .minutes(65), note: .keep)
            XCTAssertNil(F.planOf(outcome))
            XCTAssertEqual(F.askOf(outcome), AgentWorkoutCopyAsk(missing: [.note], sourceNote: nil,
                                                                 sourceDurationMinutes: 65))
        }
    }

    /// P6d — replace gives the given text, trimmed.
    func testNote_replace_givesTextTrimmed() throws {
        let source = try makeSource(note: "Shoulder a bit tight.")
        let plan = try XCTUnwrap(F.planOf(run(source, duration: .minutes(65), note: .replace("  Felt strong.\n"))))
        XCTAssertEqual(plan.note, "Felt strong.")
    }

    /// P6e — replace with blank text gives "ask" for the note.
    func testNote_replaceBlank_isAsk() throws {
        let source = try makeSource(note: "Shoulder a bit tight.")
        for text in ["", "  \n\t "] {
            let outcome = run(source, duration: .minutes(65), note: .replace(text))
            XCTAssertNil(F.planOf(outcome))
            XCTAssertEqual(F.askOf(outcome)?.missing, [.note])
        }
    }

    /// P6f — no note gives a plan with no note, even when the source has one.
    func testNote_noNote_givesNilNote() throws {
        let source = try makeSource(note: "Shoulder a bit tight.")
        let plan = try XCTUnwrap(F.planOf(run(source, duration: .minutes(65), note: .noNote)))
        XCTAssertNil(plan.note)
    }

    /// P6g — no note choice gives "ask", even when the source has a note. PLANT: "keep" filled in when no choice
    /// was given → RED.
    func testNote_missing_isAsk() throws {
        let source = try makeSource(note: "Shoulder a bit tight.")
        let outcome = run(source, duration: .minutes(65), note: nil)

        XCTAssertNil(F.planOf(outcome))
        XCTAssertEqual(F.askOf(outcome)?.missing, [.note])
    }

    /// P6h — the "ask" names exactly what is missing — the duration, the note, or both — and carries the source's
    /// trimmed text note and whole minutes; a source over 600 minutes carries no minutes. PLANT: an ask that names
    /// the wrong thing → RED.
    func testAsk_namesExactlyWhatIsMissing_andCarriesSourceNoteAndMinutes() throws {
        let source = try makeSource(note: "  Shoulder a bit tight.\n")

        XCTAssertEqual(run(source, duration: nil, note: .keep),
                       .ask(AgentWorkoutCopyAsk(missing: [.duration], sourceNote: "Shoulder a bit tight.",
                                                sourceDurationMinutes: 65)))
        XCTAssertEqual(run(source, duration: .minutes(65), note: nil),
                       .ask(AgentWorkoutCopyAsk(missing: [.note], sourceNote: "Shoulder a bit tight.",
                                                sourceDurationMinutes: 65)))
        XCTAssertEqual(run(source, duration: nil, note: nil),
                       .ask(AgentWorkoutCopyAsk(missing: [.duration, .note], sourceNote: "Shoulder a bit tight.",
                                                sourceDurationMinutes: 65)))

        let long = try makeSource(seconds: 601 * 60, note: "  Shoulder a bit tight.\n")
        XCTAssertEqual(run(long, duration: nil, note: nil),
                       .ask(AgentWorkoutCopyAsk(missing: [.duration, .note], sourceNote: "Shoulder a bit tight.",
                                                sourceDurationMinutes: nil)))
    }
}
