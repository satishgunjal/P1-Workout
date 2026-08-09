import Foundation

/// The bundled exercise catalog. Loaded ONCE (cached) from the versioned JSON asset
/// `Resources/exercise-catalog.json` in the app bundle. Read-only.
///
/// ARCHITECTURE #1 UPHELD (NOT repealed): the bundled catalog is still NOT SwiftData and is NOT part
/// of backup/migration. Build 2 only relocated it from a hardcoded Swift array to a bundled read-only
/// JSON asset, so growing the library is a DATA task (edit the JSON) with no code change and no
/// migration. `ExerciseDefinition` is still a `Codable` struct keyed into by `WorkoutSet.exerciseID`.
/// Owner doc: docs/features/exercise-catalog.md.
enum ExerciseCatalog {

    /// Top-level shape of `exercise-catalog.json`: a version stamp + the ordered exercise list.
    private struct DecodedCatalog: Decodable {
        let catalogVersion: Int
        let exercises: [ExerciseDefinition]
    }

    private static let resourceName = "exercise-catalog"

    /// Decoded ONCE at first access and cached (a `static let` is lazy + thread-safe). Every `all` /
    /// `catalogVersion` / `exercise(id:)` call reads this — the JSON is never re-decoded per call.
    private static let decoded: DecodedCatalog = load()

    /// All exercise definitions, in file order (sortOrder 1…N for the current six).
    static var all: [ExerciseDefinition] { decoded.exercises }

    /// The bundled catalog's version stamp. READ-ONLY / informational, added in Build 2. It is NOT
    /// stored on any set, NOT written into the backup payload, and NOT used for any branching — it
    /// exists so a future library revision is identifiable. Do NOT treat it as dead code.
    static var catalogVersion: Int { decoded.catalogVersion }

    static func exercise(id: String) -> ExerciseDefinition? {
        all.first { $0.id == id }
    }

    /// The default STARTING exercise for the logger: the first exercise by `sortOrder`. This is
    /// catalog-derived — NOT a hardcoded id, and NOT a "default exercise" concept in the data or a
    /// user setting (out of scope for Build 2). With the current six, sortOrder 1 is bench_press, so
    /// the logger's default is unchanged. Folded in to replace ActiveWorkoutView's hardcoded literals.
    static var defaultExerciseID: String {
        all.min { $0.sortOrder < $1.sortOrder }?.id ?? all.first?.id ?? ""
    }

    /// Load + decode the bundled JSON. FAIL LOUD in BOTH Debug AND Release: the catalog is a bundled
    /// asset, so a decode failure is a BUILD defect, never bad user data. An empty/partial catalog
    /// would silently brick the logger — worse than a crash — so there is deliberately NO empty
    /// fallback. See docs/features/exercise-catalog.md + docs/decisions.md.
    private static func load() -> DecodedCatalog {
        guard let url = Bundle(for: CatalogBundleToken.self)
            .url(forResource: resourceName, withExtension: "json") else {
            fatalError("[FitLog] exercise-catalog.json is missing from the app bundle — this is a build "
                + "defect (the JSON asset must be in Copy Bundle Resources).")
        }
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(DecodedCatalog.self, from: data)
        } catch {
            fatalError("[FitLog] Failed to decode exercise-catalog.json: \(error). This is a build "
                + "defect — refusing to run on an empty/partial catalog (it would brick the logger).")
        }
    }
}

/// Marker whose module/bundle locates the app resources. `Bundle(for:)` returns the bundle that
/// contains the FitLog module's compiled code (the app bundle at runtime; the hosted test's app
/// bundle under `xcodebuild test`), where `exercise-catalog.json` is copied — more robust than
/// `Bundle.main`, which differs for a non-hosted test runner.
private final class CatalogBundleToken {}
