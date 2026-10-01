import XCTest
import SwiftData
@testable import FitLog

/// The logger writes what it displays (2026-10-01). The logger kept TWO representations of the current variation —
/// DISPLAYED (`selectedAttributes[key] ?? default`) and WRITTEN (the raw dictionary). A seed parsed by the lenient
/// `VariationFormatting.attributes` drops a missing dimension, so a stored `pull_up|grip_width=wide` made the pickers
/// show "Wide · Neutral" while `pull_up|grip_width=wide` was saved into a separate history bucket. Every assignment
/// of the logger's choices now goes through `LoggerVariationChoices.completed`, so the dictionary is always complete.
///
/// These test the PURE functions the view routes through. The view's wiring (that every assignment calls
/// `setChoices`) is NOT unit-testable — see docs/features/logger.md "single representation".
@MainActor
final class LoggerVariationChoicesTests: XCTestCase {

    override func tearDown() {
        ExerciseCatalog.registerCustomProvider(nil)   // never leak a custom provider into another suite
        super.tearDown()
    }

    private func pullUp() throws -> ExerciseDefinition { try XCTUnwrap(ExerciseCatalog.exercise(id: "pull_up")) }

    /// What the logger seeds from a stored key: the lenient parse (exactly what the resume seed / routine queue read),
    /// then completion (what `setChoices` does).
    private func seeded(_ key: String, _ exercise: ExerciseDefinition) -> [String: String] {
        LoggerVariationChoices.completed(VariationFormatting.attributes(exerciseID: exercise.id, variationKey: key),
                                         for: exercise)
    }

    /// The key the logger WRITES for a choice set (`currentVariationKey`).
    private func written(_ choices: [String: String], _ exercise: ExerciseDefinition) -> String {
        VariationKeyGenerator.key(exerciseID: exercise.id, attributes: choices)
    }

    // MARK: - Each seed shape from the investigation (PLANT-AND-CATCH TARGETS)

    /// (i) THE BUG SEED — partial "pull_up|grip_width=wide": completed with the DEFAULT direction, keeping Wide, and the
    /// written key is the generator's complete key — never the partial one. PLANT: make `completed` return the input
    /// unchanged (or drop the default-fill) → RED.
    func testSeed_partial_completedWithDefault_keepsSeededValue() throws {
        let p = try pullUp()
        let choices = seeded("pull_up|grip_width=wide", p)
        XCTAssertEqual(choices, ["grip_width": "Wide", "grip_direction": "Neutral"],
                       "the missing grip direction is filled with its default; the seeded Wide is kept")
        XCTAssertEqual(written(choices, p), "pull_up|grip_direction=neutral|grip_width=wide")
        XCTAssertNotEqual(written(choices, p), "pull_up|grip_width=wide", "the partial key is never written")
    }

    /// THE BUG CASE AS AN INVARIANT: for the partial seed, the variation the logger DISPLAYS and the variation the
    /// written key DESCRIBES are the same. (Before the fix the display said Wide · Neutral while the key described
    /// Wide only.) PLANT: make `completed` return the input unchanged → RED (the parse of the partial key lacks the
    /// displayed Neutral).
    func testInvariant_partialSeed_displayedVariationEqualsWrittenKeysVariation() throws {
        let p = try pullUp()
        let choices = seeded("pull_up|grip_width=wide", p)
        let shown = LoggerVariationChoices.displayed(choices, for: p)
        let key = written(choices, p)
        let keyVariation = p.dimensions.map { VariationFormatting.attributes(exerciseID: p.id, variationKey: key)[$0.key] }
        XCTAssertEqual(shown, ["Wide", "Neutral"], "what the pickers/chip show")
        XCTAssertEqual(keyVariation.map { $0 ?? "<missing>" }, shown,
                       "the written key describes EXACTLY the displayed variation — got key \(key)")
    }

    /// (ii) invalid value "…grip_width=shoulder": the lenient parse already substituted the default (Standard); the
    /// completion keeps that and the written key matches the display. Consistent, visible.
    func testSeed_invalidValue_lenientSubstitutionCompletedAndConsistent() throws {
        let p = try pullUp()
        let choices = seeded("pull_up|grip_direction=overhand|grip_width=shoulder", p)
        XCTAssertEqual(choices, ["grip_width": "Standard", "grip_direction": "Overhand"])
        XCTAssertEqual(written(choices, p), "pull_up|grip_direction=overhand|grip_width=standard")
        XCTAssertEqual(LoggerVariationChoices.displayed(choices, for: p), ["Standard", "Overhand"])
    }

    /// (iii) non-canonical order: complete, and the written key is canonical.
    func testSeed_nonCanonicalOrder_complete_canonicalWrite() throws {
        let p = try pullUp()
        let choices = seeded("pull_up|grip_width=wide|grip_direction=overhand", p)
        XCTAssertEqual(choices, ["grip_width": "Wide", "grip_direction": "Overhand"])
        XCTAssertEqual(written(choices, p), "pull_up|grip_direction=overhand|grip_width=wide")
    }

    /// (iv) bare "pull_up": FULL defaults — never the bare id for a dimensioned exercise. PLANT: return the input
    /// unchanged → RED (an empty dict → the bare key).
    func testSeed_bareId_fullDefaults_neverBareKey() throws {
        let p = try pullUp()
        let choices = seeded("pull_up", p)
        XCTAssertEqual(choices, ["grip_width": "Standard", "grip_direction": "Neutral"])
        XCTAssertEqual(written(choices, p), "pull_up|grip_direction=neutral|grip_width=standard")
        XCTAssertNotEqual(written(choices, p), "pull_up", "a dimensioned exercise never writes its bare id")
    }

    /// (v) control — a canonical key comes back unchanged.
    func testSeed_canonical_unchanged() throws {
        let p = try pullUp()
        let key = "pull_up|grip_direction=overhand|grip_width=wide"
        let choices = seeded(key, p)
        XCTAssertEqual(choices, ["grip_width": "Wide", "grip_direction": "Overhand"])
        XCTAssertEqual(written(choices, p), key)
    }

    /// The binding setter's path: one picker change over a complete dictionary stays complete, and a key that is not
    /// one of the exercise's dimensions (e.g. left over from another exercise) is dropped. PLANT: keep unknown keys →
    /// RED (a stale key would leak into the written key).
    func testCompleted_singleChange_staysComplete_dropsForeignKeys() throws {
        let p = try pullUp()
        let changed = LoggerVariationChoices.completed(
            ["grip_width": "Narrow", "grip_direction": "Neutral", "angle": "Flat"], for: p)
        XCTAssertEqual(changed, ["grip_width": "Narrow", "grip_direction": "Neutral"])
        XCTAssertEqual(written(changed, p), "pull_up|grip_direction=neutral|grip_width=narrow")
    }

    // MARK: - Dip + custom exercises

    /// Dip (no dimensions): empty choices → the bare id; a stray choice is dropped (still the bare id). PLANT: fill a
    /// phantom value / keep strays → RED.
    func testDip_emptyChoices_bareId() throws {
        let dip = try XCTUnwrap(ExerciseCatalog.exercise(id: "dip"))
        XCTAssertEqual(LoggerVariationChoices.completed([:], for: dip), [:])
        XCTAssertEqual(written(LoggerVariationChoices.completed([:], for: dip), dip), "dip")
        XCTAssertEqual(written(LoggerVariationChoices.completed(["angle": "Flat"], for: dip), dip), "dip")
    }

    /// A CUSTOM exercise that GAINED a dimension after a routine entry was saved (custom dimensions freeze only on
    /// logged sets, not routine entries): starting the routine seeds the OLD entry key, and the completion fills the
    /// NEW dimension's default against the exercise's CURRENT dimensions — so the logger never writes the stale partial
    /// key. PLANT: complete against a fixed/bundled dimension list instead of the exercise's current one → RED.
    func testCustomExercise_gainedDimension_seedCompletedWithNewDefault() throws {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let repo = WorkoutRepository(context: ctx)
        let custom = try repo.createCustomExercise(
            name: "Cable Row",
            dimensions: [Dimension(key: "stance", label: "Stance", options: ["Narrow", "Wide"], defaultValue: "Narrow")],
            loadType: "barbell", loadKind: "external")
        let staleEntryKey = "\(custom.id)|stance=wide"   // saved while Stance was the only dimension
        // The exercise then gains a Grip dimension (allowed: 0 logged sets, so not frozen).
        try repo.setCustomExerciseDimensions(custom, to: [
            Dimension(key: "stance", label: "Stance", options: ["Narrow", "Wide"], defaultValue: "Narrow"),
            Dimension(key: "grip", label: "Grip", options: ["Pronated", "Supinated"], defaultValue: "Pronated"),
        ])
        ExerciseCatalog.registerCustomProvider { [ctx] in (try? ctx.fetch(FetchDescriptor<CustomExercise>())) ?? [] }

        let parsed = VariationFormatting.attributes(exerciseID: custom.id, variationKey: staleEntryKey)
        XCTAssertEqual(parsed, ["stance": "Wide"], "sanity: the lenient parse of the stale entry is PARTIAL")
        let choices = LoggerVariationChoices.completed(parsed, exerciseID: custom.id)
        XCTAssertEqual(choices, ["stance": "Wide", "grip": "Pronated"], "the NEW dimension gets its default")
        XCTAssertEqual(VariationKeyGenerator.key(exerciseID: custom.id, attributes: choices),
                       "\(custom.id)|grip=pronated|stance=wide", "a complete key, never the stale partial one")
    }

    /// Unknown exercise id → no choices (the view then keys on the id alone, exactly as before for an unknown id).
    func testUnknownExercise_noChoices() {
        XCTAssertEqual(LoggerVariationChoices.completed(["grip_width": "Wide"], exerciseID: "not_an_exercise"), [:])
    }
}
