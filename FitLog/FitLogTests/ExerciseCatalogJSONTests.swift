import XCTest
@testable import FitLog

/// Phase 4 Build 2 — the bundled catalog moved from a hardcoded Swift array to a versioned JSON
/// asset (`Resources/exercise-catalog.json`). These tests prove the move is LOSSLESS and that the
/// asset decodes, versions, and orders correctly.
///
/// LOSSLESS-MOVE STRATEGY: `legacyHardcodedCatalog` below is a VERBATIM copy of the six definitions
/// as they existed in `ExerciseCatalog.swift` before the move (test-only, NOT production). The move
/// is proven by `ExerciseDefinition`'s SYNTHESIZED `Equatable` (`==`), which compares every field —
/// including the `dimensions` array IN ORDER and each `Dimension`'s `options` + `defaultValue`. No
/// new Equatable conformance was added (both types were already `Equatable`).
final class ExerciseCatalogJSONTests: XCTestCase {

    // MARK: The legacy hardcoded catalog (verbatim snapshot, test-only)

    private let legacyHardcodedCatalog: [ExerciseDefinition] = [
        ExerciseDefinition(
            id: "bench_press", name: "Bench Press", category: "upper_push",
            dimensions: [
                Dimension(key: "angle", label: "Angle",
                          options: ["Flat", "Incline", "Decline"], defaultValue: "Flat"),
                Dimension(key: "equipment", label: "Equipment",
                          options: ["Barbell", "Dumbbell"], defaultValue: "Barbell"),
            ],
            loadType: "dumbbell-capable", loadKind: "external",
            defaultIncrementKg: 2.5, defaultRestSeconds: 120, sortOrder: 1,
            aliases: ["bench", "benching"]),
        ExerciseDefinition(
            id: "squat", name: "Squat", category: "lower",
            dimensions: [
                Dimension(key: "bar_position", label: "Bar Position",
                          options: ["Low bar", "High bar", "Front"], defaultValue: "Low bar"),
            ],
            loadType: "barbell", loadKind: "external",
            defaultIncrementKg: 2.5, defaultRestSeconds: 180, sortOrder: 2,
            aliases: ["squats", "back squat"]),
        ExerciseDefinition(
            id: "deadlift", name: "Deadlift", category: "lower",
            dimensions: [
                Dimension(key: "bar_type", label: "Bar Type",
                          options: ["Standard", "Trap bar"], defaultValue: "Standard"),
            ],
            loadType: "barbell", loadKind: "external",
            defaultIncrementKg: 2.5, defaultRestSeconds: 180, sortOrder: 3,
            aliases: ["deads", "dl"]),
        ExerciseDefinition(
            id: "overhead_press", name: "Overhead Press", category: "upper_push",
            dimensions: [
                Dimension(key: "position", label: "Position",
                          options: ["Standing", "Seated"], defaultValue: "Standing"),
                Dimension(key: "equipment", label: "Equipment",
                          options: ["Barbell", "Dumbbell"], defaultValue: "Barbell"),
            ],
            loadType: "dumbbell-capable", loadKind: "external",
            defaultIncrementKg: 2.5, defaultRestSeconds: 120, sortOrder: 4,
            aliases: ["ohp", "overhead", "military press", "shoulder press", "strict press"]),
        ExerciseDefinition(
            id: "pull_up", name: "Pull-up", category: "upper_pull",
            dimensions: [
                Dimension(key: "grip_width", label: "Grip Width",
                          options: ["Wide", "Standard", "Narrow"], defaultValue: "Standard"),
                Dimension(key: "grip_direction", label: "Grip Direction",
                          options: ["Overhand", "Neutral", "Underhand"], defaultValue: "Neutral"),
            ],
            loadType: "bodyweight", loadKind: "externalAdded",
            defaultIncrementKg: 2.5, defaultRestSeconds: 120, sortOrder: 5,
            aliases: ["pullups", "chin-up", "chin-ups", "chins"]),
        ExerciseDefinition(
            id: "dip", name: "Dip", category: "upper_push",
            dimensions: [],
            loadType: "bodyweight", loadKind: "externalAdded",
            defaultIncrementKg: 2.5, defaultRestSeconds: 120, sortOrder: 6,
            aliases: ["dips", "parallel bar dips"]),
    ]

    // MARK: Lossless move — decoded JSON == legacy array, exactly

    func testDecodedCatalogEqualsLegacyHardcodedArray_exactly() {
        XCTAssertEqual(ExerciseCatalog.bundled, legacyHardcodedCatalog,
            "The JSON-decoded catalog must equal the pre-move hardcoded array field-for-field "
            + "(every exercise, every Dimension in order, options + defaultValue). If this fails, the "
            + "relocation to exercise-catalog.json was NOT lossless.")
    }

    // MARK: Decode + version

    func testBundledJSONDecodes_sixExercises_versionOne() {
        XCTAssertEqual(ExerciseCatalog.bundled.count, 6)
        XCTAssertEqual(ExerciseCatalog.catalogVersion, 1)
        XCTAssertEqual(Set(ExerciseCatalog.bundled.map(\.id)),
                       ["bench_press", "squat", "deadlift", "overhead_press", "pull_up", "dip"])
    }

    // MARK: Dimension ORDER (semantically load-bearing)

    func testDimensionOrderPreserved() {
        func dims(_ id: String) -> [String] { ExerciseCatalog.exercise(id: id)!.dimensions.map(\.key) }
        XCTAssertEqual(dims("bench_press"), ["angle", "equipment"])
        XCTAssertEqual(dims("overhead_press"), ["position", "equipment"])
        XCTAssertEqual(dims("pull_up"), ["grip_width", "grip_direction"])
        XCTAssertEqual(dims("squat"), ["bar_position"])
        XCTAssertEqual(dims("deadlift"), ["bar_type"])
        XCTAssertEqual(dims("dip"), [], "dip is a zero-dimension exercise (no chip)")
    }

    // MARK: variationKey unchanged by the move (highest-risk regression)

    func testVariationKeysUnchanged_inclBareDip() {
        // Build each exercise's default variationKey from the DECODED catalog; must match the exact
        // keys the generator produced before the move (every logged set matches on variationKey — a
        // shape change would orphan all history). Includes the bare `dip` (zero-dimension) case.
        func defaultKey(_ id: String) -> String {
            let ex = ExerciseCatalog.exercise(id: id)!
            let attrs = Dictionary(uniqueKeysWithValues: ex.dimensions.map { ($0.key, $0.defaultValue) })
            return VariationKeyGenerator.key(exerciseID: id, attributes: attrs)
        }
        XCTAssertEqual(defaultKey("bench_press"), "bench_press|angle=flat|equipment=barbell")
        XCTAssertEqual(defaultKey("squat"), "squat|bar_position=low_bar")
        XCTAssertEqual(defaultKey("deadlift"), "deadlift|bar_type=standard")
        XCTAssertEqual(defaultKey("overhead_press"), "overhead_press|equipment=barbell|position=standing")
        XCTAssertEqual(defaultKey("pull_up"), "pull_up|grip_direction=neutral|grip_width=standard")
        XCTAssertEqual(defaultKey("dip"), "dip")
        // A non-default combo present in the real v8 fixture also reproduces exactly.
        XCTAssertEqual(
            VariationKeyGenerator.key(exerciseID: "pull_up",
                                      attributes: ["grip_width": "Narrow", "grip_direction": "Neutral"]),
            "pull_up|grip_direction=neutral|grip_width=narrow")
    }

    // MARK: Default-selection fold-in (item 6)

    func testDefaultExerciseID_isFirstBySortOrder_isBenchPress() {
        let firstBySort = ExerciseCatalog.all.min { $0.sortOrder < $1.sortOrder }
        XCTAssertEqual(ExerciseCatalog.defaultExerciseID, firstBySort?.id)
        XCTAssertEqual(ExerciseCatalog.defaultExerciseID, "bench_press",
                       "with the current six, sortOrder 1 is bench_press → logger default unchanged")
    }
}
