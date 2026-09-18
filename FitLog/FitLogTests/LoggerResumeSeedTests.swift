import XCTest
import SwiftData
@testable import FitLog

/// Deterministic proof for the logger resume-seed fix (Bug A): on open/resume the logger seeds its current
/// exercise from the session's MOST-RECENT logged set (the store is the source of truth), so a set logged via
/// the agent to another exercise is shown on Resume — not filtered out because the logger opened on a stale
/// last-selected exercise. NO API, NO network, in the normal suite.
@MainActor
final class LoggerResumeSeedTests: XCTestCase {

    // MARK: - Pure decision

    /// The on-device failure: a session with logged sets seeds on the MOST-RECENT set's exercise, NOT the
    /// stale lastExerciseID. PLANT-AND-CATCH target — plant the seed to keep reading lastExerciseID and this
    /// (== "dip") goes RED.
    func testSeed_hasSets_usesMostRecentSetExercise() {
        let seed = LoggerResumeSeed.exerciseIDToSeed(
            alreadySeeded: false, mostRecentSetExerciseID: "dip", lastExerciseID: "bench_press")
        XCTAssertEqual(seed, "dip", "resume seeds on the agent-logged (most-recent) exercise, not lastExerciseID")
    }

    /// Empty session → fall back to lastExerciseID (unchanged behavior).
    func testSeed_emptySession_fallsBackToLastExercise() {
        let seed = LoggerResumeSeed.exerciseIDToSeed(
            alreadySeeded: false, mostRecentSetExerciseID: nil, lastExerciseID: "squat")
        XCTAssertEqual(seed, "squat")
    }

    /// Empty session + empty lastExerciseID → the catalog default (unchanged behavior).
    func testSeed_emptySession_emptyLast_usesDefault() {
        let seed = LoggerResumeSeed.exerciseIDToSeed(
            alreadySeeded: false, mostRecentSetExerciseID: nil, lastExerciseID: "")
        XCTAssertEqual(seed, ExerciseCatalog.defaultExerciseID)
    }

    /// Already seeded this presentation → nil (do NOT re-seed), so a mid-session tap to another exercise is
    /// preserved on a later re-appear.
    func testSeed_alreadySeeded_returnsNil_midSessionTapPreserved() {
        let seed = LoggerResumeSeed.exerciseIDToSeed(
            alreadySeeded: true, mostRecentSetExerciseID: "dip", lastExerciseID: "bench_press")
        XCTAssertNil(seed, "re-appear must not re-seed — a mid-session exercise switch is preserved")
    }

    // MARK: - Store-backed: the most-recent set drives the seed (the agent-write scenario)

    /// A session where the LAST-logged set (highest orderIndex) is a Dip (as if the agent logged it) seeds the
    /// logger on "dip" even though lastExerciseID is "bench_press".
    func testSeed_fromStore_mostRecentSetWins() throws {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let session = WorkoutSession(dayKey: "2026-09-14")
        ctx.insert(session)
        ctx.insert(WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: "bench_press",
                              externalLoadKg: 60, reps: 5, orderIndex: 1, loadMode: "external"))
        ctx.insert(WorkoutSet(sessionID: session.id, exerciseID: "dip", variationKey: "dip",
                              externalLoadKg: 11.34, reps: 8, orderIndex: 2, loadMode: "added"))  // agent-logged, latest
        try ctx.save()

        let sid = session.id
        let sets = try ctx.fetch(FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.sessionID == sid }, sortBy: [SortDescriptor(\.orderIndex)]))
        let seed = LoggerResumeSeed.exerciseIDToSeed(
            alreadySeeded: false, mostRecentSetExerciseID: sets.last?.exerciseID, lastExerciseID: "bench_press")

        XCTAssertEqual(seed, "dip", "the store's most-recent set (the agent-logged Dip) drives the resume seed")
    }

    // MARK: - Issue 3: the resume seed also derives the current VARIATION from the most-recent set

    private let wideOverhandKey = "pull_up|grip_direction=overhand|grip_width=wide"

    /// Given the seeded exercise's most-recent set is a Wide·Overhand pull-up, the variation seed returns those
    /// attributes (so the selector shows "Wide · Overhand"), NOT the exercise defaults.
    func testVariationSeed_mostRecentSet_drivesTheVariation() {
        let sets = [
            WorkoutSet(sessionID: UUID(), exerciseID: "pull_up", variationKey: wideOverhandKey,
                       attributes: ["grip_width": "Wide", "grip_direction": "Overhand"],
                       reps: 8, orderIndex: 1, loadMode: "added"),
        ]
        let attrs = LoggerResumeSeed.variationAttributesToSeed(seedExerciseID: "pull_up", sessionSets: sets)
        XCTAssertEqual(attrs, ["grip_width": "Wide", "grip_direction": "Overhand"],
                       "the seed derives the most-recent set's variation")
        XCTAssertEqual(VariationKeyGenerator.key(exerciseID: "pull_up", attributes: attrs ?? [:]), wideOverhandKey,
                       "the seeded attributes round-trip to the set's variationKey")
    }

    /// THE OLD-SET CASE: a most-recent set with EMPTY attributes but the correct variationKey still seeds the
    /// right variation — proving the seed derives from the variationKey, not the (empty) attributes dict.
    func testVariationSeed_oldAgentSet_emptyAttributes_stillSeedsFromVariationKey() {
        let old = [
            WorkoutSet(sessionID: UUID(), exerciseID: "pull_up", variationKey: wideOverhandKey,
                       attributes: [:],   // an OLD agent set: empty attributes, correct variationKey
                       reps: 8, orderIndex: 1, loadMode: "added"),
        ]
        let attrs = LoggerResumeSeed.variationAttributesToSeed(seedExerciseID: "pull_up", sessionSets: old)
        XCTAssertEqual(attrs, ["grip_width": "Wide", "grip_direction": "Overhand"],
                       "derives from variationKey even when the set's attributes are empty (no backfill needed)")
    }

    /// No logged set for the seeded exercise → nil (keep selectExercise's exercise defaults; unchanged).
    func testVariationSeed_noSetForExercise_returnsNil() {
        let sets = [
            WorkoutSet(sessionID: UUID(), exerciseID: "bench_press", variationKey: "bench_press",
                       reps: 5, orderIndex: 1, loadMode: "external"),
        ]
        XCTAssertNil(LoggerResumeSeed.variationAttributesToSeed(seedExerciseID: "pull_up", sessionSets: sets))
    }

    /// Uses the seeded exercise's MOST-RECENT set (highest orderIndex), not an earlier variation of it.
    func testVariationSeed_picksMostRecentVariationOfTheExercise() {
        let sets = [
            WorkoutSet(sessionID: UUID(), exerciseID: "pull_up", variationKey: "pull_up|grip_direction=neutral|grip_width=standard",
                       reps: 8, orderIndex: 1, loadMode: "added"),
            WorkoutSet(sessionID: UUID(), exerciseID: "pull_up", variationKey: wideOverhandKey,
                       reps: 8, orderIndex: 2, loadMode: "added"),   // latest
        ]
        let attrs = LoggerResumeSeed.variationAttributesToSeed(seedExerciseID: "pull_up", sessionSets: sets)
        XCTAssertEqual(attrs, ["grip_width": "Wide", "grip_direction": "Overhand"])
    }
}
