import XCTest
@testable import FitLog

/// Pure-logic tests for VariationFormatting: recovering display labels from a stored
/// canonical variationKey (the inverse of VariationKeyGenerator).
final class VariationFormattingTests: XCTestCase {

    func testEntrySubtitle_benchInclineDumbbell() {
        let vk = "bench_press|angle=incline|equipment=dumbbell"
        XCTAssertEqual(
            VariationFormatting.entrySubtitle(exerciseID: "bench_press", variationKey: vk),
            "Incline · Dumbbell")
    }

    func testEntrySubtitle_squatMultiWordValue() {
        // "Low bar" normalizes to "low_bar"; the subtitle must recover the display casing.
        let vk = "squat|bar_position=low_bar"
        XCTAssertEqual(
            VariationFormatting.entrySubtitle(exerciseID: "squat", variationKey: vk),
            "Low bar")
    }

    func testEntrySubtitle_dipIsEmpty() {
        XCTAssertEqual(
            VariationFormatting.entrySubtitle(exerciseID: "dip", variationKey: "dip"), "")
    }

    func testAttributes_roundTripFromGenerator() {
        // Build a key the way the app does, then confirm the parse recovers display attributes.
        let attrs = ["grip_width": "Wide", "grip_direction": "Underhand"]
        let vk = VariationKeyGenerator.key(exerciseID: "pull_up", attributes: attrs)
        let parsed = VariationFormatting.attributes(exerciseID: "pull_up", variationKey: vk)
        XCTAssertEqual(parsed["grip_width"], "Wide")
        XCTAssertEqual(parsed["grip_direction"], "Underhand")
    }

    func testExerciseName() {
        XCTAssertEqual(VariationFormatting.exerciseName("overhead_press"), "Overhead Press")
        XCTAssertEqual(VariationFormatting.exerciseName("unknown_id"), "unknown_id")
    }

    // MARK: - entryLabel (advance-cue label: name + variation)

    func testEntryLabel_includesVariation() {
        let vk = VariationKeyGenerator.key(
            exerciseID: "pull_up",
            attributes: ["grip_width": "Wide", "grip_direction": "Overhand"])
        XCTAssertEqual(
            VariationFormatting.entryLabel(exerciseID: "pull_up", variationKey: vk),
            "Pull-up · Wide · Overhand")
    }

    func testEntryLabel_dipIsBareName_noTrailingSeparator() {
        XCTAssertEqual(
            VariationFormatting.entryLabel(exerciseID: "dip", variationKey: "dip"), "Dip")
    }

    func testEntryLabel_sameExerciseDifferentVariationsAreDistinguishable() {
        let wide = VariationKeyGenerator.key(
            exerciseID: "pull_up",
            attributes: ["grip_width": "Wide", "grip_direction": "Overhand"])
        let narrow = VariationKeyGenerator.key(
            exerciseID: "pull_up",
            attributes: ["grip_width": "Narrow", "grip_direction": "Neutral"])
        let wideLabel = VariationFormatting.entryLabel(exerciseID: "pull_up", variationKey: wide)
        let narrowLabel = VariationFormatting.entryLabel(exerciseID: "pull_up", variationKey: narrow)
        XCTAssertEqual(wideLabel, "Pull-up · Wide · Overhand")
        XCTAssertEqual(narrowLabel, "Pull-up · Narrow · Neutral")
        XCTAssertNotEqual(wideLabel, narrowLabel)
    }
}
