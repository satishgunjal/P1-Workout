import XCTest
@testable import FitLog

/// Follow-up (c), CONFIRMED half: a confirmed proposal keeps its summary inline on the confirmed row
/// ("Logged — Dip: BW × 7 · warmup · RIR 0") instead of a bare verb, so a scrolled-back transcript states
/// WHAT was approved rather than showing a row of identical checkmarks. The join + duplicate-leading-imperative
/// guard live in `CoachModel.confirmedLine`, applied at the SINGLE shared render site (`confirmedNote`), so
/// these are code-level render-string tests — they ARE plant-and-catch targets.
@MainActor
final class AgentConfirmedRowTests: XCTestCase {

    // MARK: - Both parts present (the whole point of the change)

    /// The confirmed line carries the past-tense verb AND the summary's descriptive content — not a bare verb.
    /// PLANT: revert `confirmedNote` to render `verb` only → RED (no summary detail).
    func testConfirmedLine_carriesVerbAndSummary() {
        let line = CoachModel.confirmedLine(verb: "Logged", summary: "Log Dip: BW × 7 · warmup · RIR 0")
        XCTAssertTrue(line.hasPrefix("Logged — "), "leads with the past-tense verb + em-dash joiner — got \(line)")
        XCTAssertTrue(line.contains("Dip: BW × 7 · warmup · RIR 0"), "keeps the summary's detail — got \(line)")
    }

    /// Holds for a DIFFERENT write type (a copy start), proving the single shared site serves every command,
    /// not just log_set. A copy summary does NOT lead with "Start", so nothing is stripped — it is appended
    /// verbatim after the verb. PLANT: special-case only log_set → this RED.
    func testConfirmedLine_copyStart_verbPlusFullSummary() {
        let summary = "Copy of Sun · Sep 20 — 3 × Dip warmup, 4 × Squat · High bar. Note: duplicate workout"
        let line = CoachModel.confirmedLine(verb: "Started", summary: summary)
        XCTAssertEqual(line, "Started — \(summary)", "a non-duplicating summary is appended verbatim — got \(line)")
    }

    // MARK: - The duplicate leading imperative is stripped (THE real risk called out in the build prompt)

    /// "Logged — Log …" would stutter; the leading "Log " is removed so the line reads clean.
    /// PLANT: drop the strip (naive `"\(verb) — \(summary)"`) → RED (contains "Log Dip").
    func testConfirmedLine_stripsDuplicateLeadingImperative_logSet() {
        let line = CoachModel.confirmedLine(verb: "Logged", summary: "Log Dip: BW × 7 · warmup")
        XCTAssertEqual(line, "Logged — Dip: BW × 7 · warmup")
        XCTAssertFalse(line.contains("Log Dip"), "the duplicate 'Log' is gone — got \(line)")
    }

    /// The strip covers every verb whose summary leads with its present tense:
    /// Delete/Start/Finish/Edit(→Updated)/Create/Rename/Add/Remove.
    func testConfirmedLine_stripsDuplicate_acrossVerbs() {
        XCTAssertEqual(CoachModel.confirmedLine(verb: "Deleted", summary: "Delete Bench: 60 kg × 5 · set 2"),
                       "Deleted — Bench: 60 kg × 5 · set 2")
        XCTAssertEqual(CoachModel.confirmedLine(verb: "Started", summary: "Start workout for today (Thu · Sep 25)"),
                       "Started — workout for today (Thu · Sep 25)")
        XCTAssertEqual(CoachModel.confirmedLine(verb: "Finished", summary: "Finish workout for Fri · Sep 4 · 6 sets logged"),
                       "Finished — workout for Fri · Sep 4 · 6 sets logged")
        XCTAssertEqual(CoachModel.confirmedLine(verb: "Updated", summary: "Edit Bench: 60 kg × 5"),
                       "Updated — Bench: 60 kg × 5")
        XCTAssertEqual(CoachModel.confirmedLine(verb: "Created", summary: "Create routine “Push Day”"),
                       "Created — routine “Push Day”")
        XCTAssertEqual(CoachModel.confirmedLine(verb: "Renamed", summary: "Rename “A” → “B”"),
                       "Renamed — “A” → “B”")
        XCTAssertEqual(CoachModel.confirmedLine(verb: "Added", summary: "Add to “Push Day”: Bench Press · Flat"),
                       "Added — to “Push Day”: Bench Press · Flat")
        XCTAssertEqual(CoachModel.confirmedLine(verb: "Removed", summary: "Remove Bench Press · Flat from “Push Day”"),
                       "Removed — Bench Press · Flat from “Push Day”")
    }

    /// The strip is FIRST-WORD-scoped, never a substring cut. A summary that does NOT lead with the verb's
    /// imperative keeps its leading token — RIR ("Pull-up: …"), reorder ("New order: …"), a weigh-in
    /// ("Add weigh-in: …" under "Logged" — "Add" ≠ "Log"), and discard ("Fri · Sep 4 — …").
    /// PLANT: change the guard to a `contains`/substring strip → this RED.
    func testConfirmedLine_nonLeadingImperative_notStripped() {
        XCTAssertEqual(CoachModel.confirmedLine(verb: "Updated", summary: "Pull-up: BW × 6 · RIR 1 → 2"),
                       "Updated — Pull-up: BW × 6 · RIR 1 → 2")
        XCTAssertEqual(CoachModel.confirmedLine(verb: "Reordered", summary: "New order: 1. A  2. B"),
                       "Reordered — New order: 1. A  2. B")
        XCTAssertEqual(CoachModel.confirmedLine(verb: "Logged", summary: "Add weigh-in: 80 kg · now"),
                       "Logged — Add weigh-in: 80 kg · now",
                       "'Add' is not 'Log', so the weigh-in line keeps its leading word")
        XCTAssertEqual(CoachModel.confirmedLine(verb: "Discarded",
                                                summary: "Fri · Sep 4 — 3 sets will be permanently deleted. This cannot be undone."),
                       "Discarded — Fri · Sep 4 — 3 sets will be permanently deleted. This cannot be undone.")
    }

    // MARK: - End-to-end via the REAL verb map + a REAL summary

    /// Proves the shared site works with the ACTUAL `confirmedVerb(for:)` map and a REAL `summary(for:)` output,
    /// not just hand-written strings: a log_set command's verb + a real log summary reads without a stutter.
    func testConfirmedLine_usesRealConfirmedVerbMapAndRealSummary() {
        let verb = CoachModel.confirmedVerb(for: .logSet)   // "Logged"
        let summary = ConfirmedAgentWrite.summary(
            for: LogSetArgs(sessionID: UUID().uuidString, exerciseID: "dip", variationKey: "dip",
                            reps: 7, rir: 0, setKind: "warmup", loadKg: 0),
            displayUnit: "kg")
        let line = CoachModel.confirmedLine(verb: verb, summary: summary)
        XCTAssertTrue(line.hasPrefix("Logged — "), "real verb + real summary — got \(line)")
        XCTAssertFalse(line.contains("Logged — Log"), "no stutter with the real summary — got \(line)")
        XCTAssertTrue(line.contains("Dip"), "the exercise the user confirmed is still named — got \(line)")
    }
}
