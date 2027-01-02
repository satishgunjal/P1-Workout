import XCTest
@testable import FitLog

/// Feature "wrong-numbers", slice 6 (P18): an exercise stored with two variations of one key — by an older build, or from
/// a restored backup — takes the first one's default and stops nothing; docs/features/exercise-catalog.md "Variation
/// keys". All data is invented.
@MainActor
final class WrongNumbersVariationDefaultsTests: XCTestCase {

    private func exercise(_ dimensions: [FitLog.Dimension]) -> ExerciseDefinition {
        ExerciseDefinition(id: "custom_test_row", name: "Test Row", category: "custom", dimensions: dimensions,
                           loadType: "barbell", loadKind: "external", defaultIncrementKg: 2.5,
                           defaultRestSeconds: 120, sortOrder: 1)
    }

    /// Two variations of the key "grip": the first with the default "Wide", the second with "Narrow".
    private var twoOfOneKey: ExerciseDefinition {
        exercise([Dimension(key: "grip", label: "Grip", options: ["Wide", "Close"], defaultValue: "Wide"),
                  Dimension(key: "grip", label: "grip", options: ["Narrow", "Far"], defaultValue: "Narrow")])
    }

    /// P18 — THE FIRST OF TWO: one entry, the first variation's default, and the default variation key built from it; an
    /// ordinary exercise still gives both defaults. PLANT: take the SECOND variation's default (`{ _, second in second }`)
    /// → RED. (Not the old trapping call as the plant: it would stop the test process instead of failing the test.)
    func testDefaults_twoVariationsOfOneKey_takeTheFirst() {
        let pair = twoOfOneKey
        XCTAssertEqual(VariationDefaults.attributes(of: pair.dimensions), ["grip": "Wide"])
        XCTAssertEqual(ProgressUI.defaultAttributes(pair), ["grip": "Wide"])
        XCTAssertEqual(ProgressUI.defaultVariationKey(pair), "custom_test_row|grip=wide")

        let ordinary = exercise([
            Dimension(key: "grip", label: "Grip", options: ["Wide", "Narrow"], defaultValue: "Wide"),
            Dimension(key: "angle", label: "Angle", options: ["Steep", "Flat"], defaultValue: "Steep"),
        ])
        XCTAssertEqual(VariationDefaults.attributes(of: ordinary.dimensions), ["grip": "Wide", "angle": "Steep"])
        XCTAssertEqual(ProgressUI.defaultAttributes(ordinary), ["grip": "Wide", "angle": "Steep"])
    }

    /// P18 — THE ROUTINE'S PICKER: building the sheet for such an exercise does not stop the process. No more than that is
    /// claimed: nothing is drawn, and what the picker then shows is not checked. PLANT: none that fails cleanly — the old
    /// `Dictionary(uniqueKeysWithValues:)` in its init stops the test process here.
    func testRoutinePicker_opensForSuchAnExercise() {
        let sheet = VariationPickerSheet(exercise: twoOfOneKey) { _ in }
        XCTAssertEqual(sheet.exercise.dimensions.count, 2)
    }
}
