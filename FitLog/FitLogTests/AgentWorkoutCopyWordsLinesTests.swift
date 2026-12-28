import XCTest
@testable import FitLog

/// Feature "Coach — copy a workout in one card", slice 2 — THE NOTE LINE, THE "NOT COPIED" LINES, THE LINE AFTER
/// CONFIRM AND THE SIX REFUSAL LINES (P10, P11, P12). Pure plans from `AgentWorkoutCopyWordsFixture`. Every expected
/// date line comes from `SessionFormatting` for the fixture's fixed dates; everything else is a literal, typed
/// character for character.
@MainActor
final class AgentWorkoutCopyWordsLinesTests: XCTestCase {

    private typealias F = AgentWorkoutCopyWordsFixture

    private func cardLines(_ plan: AgentWorkoutCopyPlan) -> [String] {
        F.lines(AgentWorkoutCopyWords.cardText(for: plan, today: F.today, displayUnit: "lbs"))
    }

    // MARK: - P10 — the note line and the "Not copied" lines

    /// P10a — a note reads "Note: “{note}”" with the curly quotes, right after the empty line that follows the last
    /// block. PLANT: straight quotes → RED.
    func testNoteLine_withNote_curlyQuotes() {
        let card = AgentWorkoutCopyWords.cardText(for: F.sectionThreePlan(), today: F.today, displayUnit: "lbs")
        let lines = F.lines(card)
        XCTAssertEqual(Array(lines.suffix(3)), ["3. +45 lbs × 4 — left out", "", "Note: “Shoulder a bit tight.”"])
        XCTAssertFalse(card.contains("\"Shoulder a bit tight.\""), card)
        XCTAssertFalse(card.contains("Note: \""), card)
    }

    /// P10b — no note reads exactly "No note.", the card's last line, after an empty line.
    func testNoteLine_noNote_readsNoNote() {
        let lines = cardLines(F.plan([F.copied("dip", F.dip, position: 1, F.bw(reps: 10))], note: nil))
        XCTAssertEqual(lines.last, "No note.")
        XCTAssertEqual(lines.dropLast().last, "")
    }

    /// P10c — one set of a missing exercise: the card's last line is "Not copied: 1 set of an exercise that no longer
    /// exists.". PLANT: a missing "Not copied" line → RED.
    func testNotCopied_oneMissingExerciseSet() {
        let lines = cardLines(F.plan([
            F.copied("dip", F.dip, position: 1, F.bw(reps: 10)),
            F.notCopied(.exerciseMissing, "no_such_exercise", "no_such_exercise", position: 1,
                        F.external(100, reps: 5, rir: nil)),
        ]))
        XCTAssertEqual(lines.last, "Not copied: 1 set of an exercise that no longer exists.")
        XCTAssertFalse(lines.contains { $0.contains("100 lbs") }, lines.joined(separator: "\n"))
    }

    /// P10d — three sets of two different missing exercises: ONE line, "Not copied: 3 sets of an exercise that no
    /// longer exists.", last.
    func testNotCopied_threeMissingExerciseSets() {
        let lines = cardLines(F.plan([
            F.copied("dip", F.dip, position: 1, F.bw(reps: 10)),
            F.notCopied(.exerciseMissing, "no_such_exercise", "no_such_exercise", position: 1,
                        F.external(100, reps: 5, rir: nil)),
            F.notCopied(.exerciseMissing, "gone_exercise", "gone_exercise", position: 1,
                        F.external(60, reps: 8, rir: nil)),
            F.notCopied(.exerciseMissing, "no_such_exercise", "no_such_exercise", position: 2,
                        F.external(100, reps: 5, rir: nil)),
        ]))
        XCTAssertEqual(lines.filter { $0.hasPrefix("Not copied") }.count, 1, lines.joined(separator: "\n"))
        XCTAssertEqual(lines.last, "Not copied: 3 sets of an exercise that no longer exists.")
    }

    /// P10e — one bench set whose key is refused: "Not copied: 1 Bench Press set whose variation is no longer valid.",
    /// last.
    func testNotCopied_oneRefusedKeySet_namesExercise() {
        let lines = cardLines(F.plan([
            F.copied("dip", F.dip, position: 1, F.bw(reps: 10)),
            F.notCopied(.variationRefused, "bench_press", "bench_press|angle=flat", position: 1,
                        F.external(135, reps: 5, rir: nil)),
        ]))
        XCTAssertEqual(lines.last, "Not copied: 1 Bench Press set whose variation is no longer valid.")
    }

    /// P10f — two such bench sets: "Not copied: 2 Bench Press sets whose variation is no longer valid.", last.
    func testNotCopied_twoRefusedKeySets_plural() {
        let lines = cardLines(F.plan([
            F.copied("dip", F.dip, position: 1, F.bw(reps: 10)),
            F.notCopied(.variationRefused, "bench_press", "bench_press|angle=flat", position: 1,
                        F.external(135, reps: 5, rir: nil)),
            F.notCopied(.variationRefused, "bench_press", "bench_press|angle=flat", position: 2,
                        F.external(135, reps: 5, rir: nil)),
        ]))
        XCTAssertEqual(lines.last, "Not copied: 2 Bench Press sets whose variation is no longer valid.")
    }

    /// P10g — both kinds, with a note: the last four lines are the note line, the missing-exercise line, then one
    /// line per refused exercise in first-appearance order. PLANT: a "Not copied" line before the note → RED.
    func testNotCopied_bothKinds_missingFirst_afterNote_last() {
        let lines = cardLines(F.plan([
            F.notCopied(.variationRefused, "bench_press", "bench_press|angle=flat", position: 1,
                        F.external(135, reps: 5, rir: nil)),
            F.copied("dip", F.dip, position: 1, F.bw(reps: 10)),
            F.notCopied(.exerciseMissing, "no_such_exercise", "no_such_exercise", position: 1,
                        F.external(100, reps: 5, rir: nil)),
            F.notCopied(.variationRefused, "pull_up", "pull_up|grip_width=wide", position: 1,
                        F.bw(reps: 6)),
        ], note: "Shoulder a bit tight."))
        XCTAssertEqual(Array(lines.suffix(4)), [
            "Note: “Shoulder a bit tight.”",
            "Not copied: 1 set of an exercise that no longer exists.",
            "Not copied: 1 Bench Press set whose variation is no longer valid.",
            "Not copied: 1 Pull-up set whose variation is no longer valid.",
        ])
    }

    // MARK: - P11 — the line after Confirm

    /// P11a — section 3's example: "Copied — {date} — 5 sets · 65 min", an empty line, then the example's text from
    /// "Bench Press · Incline · Barbell" to its end. PLANT: "Copied — Copy of …" → RED.
    func testConfirmedText_sectionThreeExample_exact() {
        let text = AgentWorkoutCopyWords.confirmedText(for: F.sectionThreePlan(), today: F.today, displayUnit: "lbs")
        let expected = "Copied — \(F.sourceDateLine) — 5 sets · 65 min\n\n"
            + "Bench Press · Incline · Barbell\n1. 135 lbs × 8 · warmup\n2. 155 lbs × 8 · RIR 2\n"
            + "3. 155 lbs × 7 · RIR 2 → 155 lbs × 7 · RIR 0\n\nDip\n1. BW × 10\n2. +45 lbs × 5\n"
            + "3. +45 lbs × 4 — left out\n\nNote: “Shoulder a bit tight.”"
        XCTAssertEqual(text, expected)
    }

    /// P11b — a one-row plan: the first line says "1 set", the second is empty, and there is no saved-as line and
    /// no "Copy of". PLANT: the saved-as line kept → RED.
    func testConfirmedText_oneRow_noSavedAsLine_saysOneSet() {
        let plan = F.plan([F.copied("dip", F.dip, position: 1, F.bw(reps: 10))], minutes: 30)
        let text = AgentWorkoutCopyWords.confirmedText(for: plan, today: F.today, displayUnit: "lbs")
        let lines = F.lines(text)
        XCTAssertEqual(lines.first, "Copied — \(F.sourceDateLine) — 1 set · 30 min")
        XCTAssertEqual(lines.dropFirst().first, "")
        XCTAssertFalse(text.contains("Saved as a finished workout"), text)
        XCTAssertFalse(text.contains("Copy of"), text)
    }

    // MARK: - P12 — the six refusal lines

    /// P12a — the source is gone.
    func testRefusal_sourceGone_exact() {
        XCTAssertEqual(AgentWorkoutCopyRefusal.sourceGone, "That workout no longer exists, so nothing was copied.")
    }

    /// P12b — the source is not finished.
    func testRefusal_notFinished_exact() {
        XCTAssertEqual(AgentWorkoutCopyRefusal.notFinished, "Only a finished workout can be copied.")
    }

    /// P12c — the source has no sets.
    func testRefusal_noSets_exact() {
        XCTAssertEqual(AgentWorkoutCopyRefusal.noSets, "That workout has no sets to copy.")
    }

    /// P12d — a named set is not in the source.
    func testRefusal_setNotInWorkout_exact() {
        XCTAssertEqual(AgentWorkoutCopyRefusal.setNotInWorkout,
                       "That set isn't in the workout you're copying, so nothing was copied.")
    }

    /// P12e — nothing would be left to copy.
    func testRefusal_nothingLeft_exact() {
        XCTAssertEqual(AgentWorkoutCopyRefusal.nothingLeft, "Nothing would be left to copy.")
    }

    /// P12f — the duration is out of range.
    func testRefusal_durationRange_exact() {
        XCTAssertEqual(AgentWorkoutCopyRefusal.durationRange, "The duration must be from 1 to 600 minutes.")
    }
}
