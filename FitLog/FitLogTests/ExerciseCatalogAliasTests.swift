import XCTest
@testable import FitLog

/// P18 — the catalog carries the nicknames (feature "coach-finds-things-and-talks", decision 10;
/// docs/features/exercise-catalog.md). A nickname dropped or changed in `exercise-catalog.json`, or a definition without
/// the `aliases` key that fails to decode, turns these RED.
@MainActor
final class ExerciseCatalogAliasTests: XCTestCase {

    /// The bundled six decode with exactly decision 10's nickname lists, in order.
    func testBundledSix_carryDecision10Nicknames_inOrder() {
        let expected: [String: [String]] = [
            "bench_press": ["bench", "benching"],
            "overhead_press": ["ohp", "overhead", "military press", "shoulder press", "strict press"],
            "squat": ["squats", "back squat"],
            "deadlift": ["deads", "dl"],
            "pull_up": ["pullups", "chin-up", "chin-ups", "chins"],
            "dip": ["dips", "parallel bar dips"],
        ]
        XCTAssertEqual(ExerciseCatalog.bundled.count, 6)
        for def in ExerciseCatalog.bundled {
            XCTAssertEqual(def.aliases, expected[def.id], "\(def.id)'s nicknames")
        }
        XCTAssertEqual(Set(ExerciseCatalog.bundled.map(\.id)), Set(expected.keys))
    }

    func testCatalogVersion_staysOne() {
        XCTAssertEqual(ExerciseCatalog.catalogVersion, 1)
    }

    /// A definition with no `aliases` key decodes, with no nicknames.
    func testDefinitionWithoutAliasesKey_decodesWithNone() throws {
        let json = #"{"id":"x","name":"X","category":"lower","dimensions":[],"loadType":"barbell","loadKind":"external","defaultIncrementKg":2.5,"defaultRestSeconds":120,"sortOrder":9}"#
        let def = try JSONDecoder().decode(ExerciseDefinition.self, from: Data(json.utf8))
        XCTAssertEqual(def.aliases, [])
        XCTAssertEqual(def.id, "x")
        XCTAssertEqual(def.sortOrder, 9)
    }

    /// A definition built by the initialiser without nicknames has none.
    func testDefinitionBuiltWithoutAliases_hasNone() {
        let def = ExerciseDefinition(id: "x", name: "X", category: "lower", dimensions: [],
                                     loadType: "barbell", loadKind: "external", defaultIncrementKg: 2.5,
                                     defaultRestSeconds: 120, sortOrder: 9)
        XCTAssertEqual(def.aliases, [])
    }
}
