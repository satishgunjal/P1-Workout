import XCTest
@testable import FitLog

/// The words of a FINISHED workout's Coach card (feature "coach-edit-finished-workout", slice 2): the dated
/// summary, the dated line after the tap, and the two refusal lines — all pure, in `AgentPastWorkoutWords`.
/// Every expected string is a literal, character for character: the em dash " — " (U+2014) joins clauses, the
/// middle dot " · " (U+00B7) joins elements, "→" is U+2192 and "×" is U+00D7. Nothing offers a dated card yet;
/// with no date the line after the tap must be exactly today's `CoachModel.confirmedLine(verb:summary:)`.
@MainActor
final class AgentPastWorkoutWordsTests: XCTestCase {

    private let date = "Mon · Nov 23"

    // Today's four undated set summaries.
    private let editSummary = "Edit Bench Press · Flat · Barbell: 135 lbs × 8 → 135 lbs × 9"
    private let rirSummary = "Bench Press · Flat · Barbell: 135 lbs × 8 · RIR 2 → 1"
    private let deleteSummary = "Delete Bench Press · Flat · Barbell: 135 lbs × 8 · RIR 2 · set 2"
    private let logSummary = "Log Bench Press · Flat · Barbell: 135 lbs × 8"

    // MARK: - P2: the dated summary

    /// The card's summary is exactly "D — S" for each of the four summaries. A dropped date, a middle dot or a
    /// hyphen in place of the em dash, or the date after the summary turns this RED.
    func testDatedSummary_isDateEmDashSummary_forEachOfTheFourSummaries() {
        XCTAssertEqual(AgentPastWorkoutWords.datedSummary(dateLabel: date, summary: editSummary),
                       "Mon · Nov 23 — Edit Bench Press · Flat · Barbell: 135 lbs × 8 → 135 lbs × 9")
        XCTAssertEqual(AgentPastWorkoutWords.datedSummary(dateLabel: date, summary: rirSummary),
                       "Mon · Nov 23 — Bench Press · Flat · Barbell: 135 lbs × 8 · RIR 2 → 1")
        XCTAssertEqual(AgentPastWorkoutWords.datedSummary(dateLabel: date, summary: deleteSummary),
                       "Mon · Nov 23 — Delete Bench Press · Flat · Barbell: 135 lbs × 8 · RIR 2 · set 2")
        XCTAssertEqual(AgentPastWorkoutWords.datedSummary(dateLabel: date, summary: logSummary),
                       "Mon · Nov 23 — Log Bench Press · Flat · Barbell: 135 lbs × 8")
    }

    /// The date label is the app's own stored-day line (`SessionFormatting.dateLabel(for:)` of `WorkoutDay`) of a
    /// workout built here, stored on another day than its `startedAt` — never a literal tied to the year the test
    /// runs, never the day of `startedAt` — and the dated summary begins with it plus " — ".
    func testDateLabel_isSessionFormattingDateLabel_andLeadsTheDatedSummary() throws {
        var components = DateComponents()
        components.year = 2024; components.month = 11; components.day = 25; components.hour = 12
        let startedAt = try XCTUnwrap(Calendar(identifier: .gregorian).date(from: components))
        let session = WorkoutSession(startedAt: startedAt, dayKey: "2024-11-23")
        let label = AgentPastWorkoutWords.dateLabel(for: session)
        XCTAssertEqual(label, SessionFormatting.dateLabel(for: WorkoutDay(session)))
        XCTAssertNotEqual(label, SessionFormatting.dateLabel(startedAt), "never the day of startedAt")
        XCTAssertFalse(label.isEmpty)
        let summary = AgentPastWorkoutWords.datedSummary(dateLabel: label, summary: editSummary)
        XCTAssertTrue(summary.hasPrefix(label + " — "), "the date leads, then the em dash — got \(summary)")
        XCTAssertEqual(summary, label + " — " + editSummary)
        let line = AgentPastWorkoutWords.confirmedLine(verb: "Updated", dateLabel: label, summary: summary)
        XCTAssertEqual(line, "Updated — " + label + " — Bench Press · Flat · Barbell: 135 lbs × 8 → 135 lbs × 9")
    }

    // MARK: - P2: the dated line after the tap

    /// The line after the tap, for each set command's real verb and its DATED summary, is exactly the approved
    /// text. A dropped date, a middle dot or a hyphen in place of either em dash, the date after the summary, or
    /// "Edit" / "Delete" / "Log" left after the date turns this RED.
    func testConfirmedLine_dated_isVerbDateBody_forEachOfTheFourSetCommands() {
        let cases: [(WriteCommand, String, String)] = [
            (.updateSet, editSummary,
             "Updated — Mon · Nov 23 — Bench Press · Flat · Barbell: 135 lbs × 8 → 135 lbs × 9"),
            (.updateSetRIR, rirSummary,
             "Updated — Mon · Nov 23 — Bench Press · Flat · Barbell: 135 lbs × 8 · RIR 2 → 1"),
            (.deleteSet, deleteSummary,
             "Deleted — Mon · Nov 23 — Bench Press · Flat · Barbell: 135 lbs × 8 · RIR 2 · set 2"),
            (.logSet, logSummary,
             "Logged — Mon · Nov 23 — Bench Press · Flat · Barbell: 135 lbs × 8"),
        ]
        for (command, undated, expected) in cases {
            let verb = CoachModel.confirmedVerb(for: command)
            let dated = AgentPastWorkoutWords.datedSummary(dateLabel: date, summary: undated)
            XCTAssertEqual(AgentPastWorkoutWords.confirmedLine(verb: verb, dateLabel: date, summary: dated), expected,
                           "\(command)")
        }
    }

    /// The same four lines from the stored summaries written out as literals (not built by `datedSummary`), so a
    /// fault shared by both functions cannot hide.
    func testConfirmedLine_dated_fromLiteralStoredSummaries() {
        XCTAssertEqual(AgentPastWorkoutWords.confirmedLine(
            verb: "Updated", dateLabel: date,
            summary: "Mon · Nov 23 — Edit Bench Press · Flat · Barbell: 135 lbs × 8 → 135 lbs × 9"),
            "Updated — Mon · Nov 23 — Bench Press · Flat · Barbell: 135 lbs × 8 → 135 lbs × 9")
        XCTAssertEqual(AgentPastWorkoutWords.confirmedLine(
            verb: "Updated", dateLabel: date,
            summary: "Mon · Nov 23 — Bench Press · Flat · Barbell: 135 lbs × 8 · RIR 2 → 1"),
            "Updated — Mon · Nov 23 — Bench Press · Flat · Barbell: 135 lbs × 8 · RIR 2 → 1")
        XCTAssertEqual(AgentPastWorkoutWords.confirmedLine(
            verb: "Deleted", dateLabel: date,
            summary: "Mon · Nov 23 — Delete Bench Press · Flat · Barbell: 135 lbs × 8 · RIR 2 · set 2"),
            "Deleted — Mon · Nov 23 — Bench Press · Flat · Barbell: 135 lbs × 8 · RIR 2 · set 2")
        XCTAssertEqual(AgentPastWorkoutWords.confirmedLine(
            verb: "Logged", dateLabel: date,
            summary: "Mon · Nov 23 — Log Bench Press · Flat · Barbell: 135 lbs × 8"),
            "Logged — Mon · Nov 23 — Bench Press · Flat · Barbell: 135 lbs × 8")
    }

    // MARK: - P2: no date — exactly today's line

    /// With no date the line after the tap is exactly `CoachModel.confirmedLine(verb:summary:)` — for each of
    /// the four set summaries and for a non-set summary. Every card today has no date, so this is every card.
    func testConfirmedLine_noDate_isExactlyTodaysConfirmedLine() {
        let cases: [(String, String)] = [
            (CoachModel.confirmedVerb(for: .updateSet), editSummary),
            (CoachModel.confirmedVerb(for: .updateSetRIR), rirSummary),
            (CoachModel.confirmedVerb(for: .deleteSet), deleteSummary),
            (CoachModel.confirmedVerb(for: .logSet), logSummary),
            ("Started", "Start workout for today (Thu · Sep 25)"),
        ]
        for (verb, summary) in cases {
            XCTAssertEqual(AgentPastWorkoutWords.confirmedLine(verb: verb, dateLabel: nil, summary: summary),
                           CoachModel.confirmedLine(verb: verb, summary: summary), "\(verb) · \(summary)")
        }
        XCTAssertEqual(AgentPastWorkoutWords.confirmedLine(verb: "Updated", dateLabel: nil, summary: editSummary),
                       "Updated — Bench Press · Flat · Barbell: 135 lbs × 8 → 135 lbs × 9")
        XCTAssertEqual(AgentPastWorkoutWords.confirmedLine(
            verb: "Started", dateLabel: nil, summary: "Start workout for today (Thu · Sep 25)"),
            "Started — workout for today (Thu · Sep 25)")
    }

    // MARK: - P3: the two refusal lines and the label

    /// The two refusal lines, exactly, for a label with a variation. A one-character difference or the two
    /// lines swapped turns this RED.
    func testRefusalLines_benchPress_exact() {
        XCTAssertEqual(AgentPastWorkoutWords.onlySetLine(label: "Bench Press · Flat · Barbell"),
                       "That is the only Bench Press · Flat · Barbell set in that workout, so nothing was changed. Ask Coach to delete the exercise instead.")
        XCTAssertEqual(AgentPastWorkoutWords.notInWorkoutLine(label: "Bench Press · Incline · Barbell"),
                       "That workout has no Bench Press · Incline · Barbell set, so nothing was changed. A set can only be added to an exercise already in that workout.")
    }

    /// The label is the exercise and its variation joined by the middle dot.
    func testLabel_benchPress_isNameAndVariation() {
        XCTAssertEqual(AgentPastWorkoutWords.label(exerciseID: "bench_press",
                                                   variationKey: "bench_press|angle=flat|equipment=barbell"),
                       "Bench Press · Flat · Barbell")
    }

    /// An exercise with no variation (Dip — its canonical key from the catalog's own key builder) gives its bare
    /// name, and both refusal lines read with it exactly.
    func testLabel_dip_isBareName_andBothLinesReadWithIt() throws {
        let dip = try XCTUnwrap(ExerciseCatalog.bundled.first { $0.id == "dip" })
        XCTAssertTrue(dip.dimensions.isEmpty, "Dip has no variation in the catalog")
        let dipKey = VariationKeyGenerator.key(exerciseID: dip.id, attributes: [:])
        let label = AgentPastWorkoutWords.label(exerciseID: dip.id, variationKey: dipKey)
        XCTAssertEqual(label, "Dip")
        XCTAssertEqual(AgentPastWorkoutWords.onlySetLine(label: label),
                       "That is the only Dip set in that workout, so nothing was changed. Ask Coach to delete the exercise instead.")
        XCTAssertEqual(AgentPastWorkoutWords.notInWorkoutLine(label: label),
                       "That workout has no Dip set, so nothing was changed. A set can only be added to an exercise already in that workout.")
    }

    // MARK: - WriteProposal.finishedWorkoutDate

    /// A proposal built with the existing init (no new argument) has no finished-workout date — every card today.
    func testWriteProposal_existingInit_hasNoFinishedWorkoutDate() {
        let proposal = WriteProposal(command: .startSession, payload: .startSession(StartSessionArgs()),
                                     summary: "Start workout for today (Thu · Sep 25)")
        XCTAssertNil(proposal.finishedWorkoutDate)
        let dated = WriteProposal(command: .startSession, payload: .startSession(StartSessionArgs()),
                                  summary: "x", finishedWorkoutDate: date)
        XCTAssertEqual(dated.finishedWorkoutDate, "Mon · Nov 23")
    }
}
