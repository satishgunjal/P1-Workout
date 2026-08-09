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

    /// The sortOrder assigned to every custom exercise (> any bundled sortOrder). Custom exercises
    /// share it, so a stable `sorted { sortOrder }` by a caller keeps them AFTER all bundled ones in
    /// their already-alphabetical relative order (Swift's sort is stable). See `all`.
    private static let customSortOrder = 10_000

    /// Decoded ONCE at first access and cached (a `static let` is lazy + thread-safe). The BUNDLED
    /// JSON is never re-decoded per call.
    private static let decoded: DecodedCatalog = load()

    /// The bundled (read-only JSON) definitions, in file order (sortOrder 1…N).
    static var bundled: [ExerciseDefinition] { decoded.exercises }

    /// The bundled catalog's version stamp. READ-ONLY / informational, added in Build 2. It is NOT
    /// stored on any set, NOT written into the backup payload, and NOT used for any branching — it
    /// exists so a future library revision is identifiable. Do NOT treat it as dead code.
    static var catalogVersion: Int { decoded.catalogVersion }

    // MARK: - Custom exercises (v10) — provider-injected so the catalog stays testable

    /// A provider that returns the user's `CustomExercise` rows (ALL of them, incl. archived). The app
    /// registers one at launch backed by the shared store; tests register their own (or leave it nil
    /// for the bundled-only path). Kept as a closure so `ExerciseCatalog` never imports a live context
    /// and the bundled path needs no store. Fetched LIVE (custom rows change at runtime; not cached —
    /// the custom table is tiny and empty in Build 3a. Caching/invalidation is a Build 3b concern).
    nonisolated(unsafe) private static var customProvider: (() -> [CustomExercise])?

    /// Register (or clear, with nil) the custom-exercise provider. Idempotent.
    static func registerCustomProvider(_ provider: (() -> [CustomExercise])?) {
        customProvider = provider
    }

    private static func customEntries() -> [(def: ExerciseDefinition, archived: Bool)] {
        (customProvider?() ?? []).map { (def: definition(from: $0), archived: $0.isArchived) }
    }

    /// Convert a `CustomExercise` row to the shared `ExerciseDefinition` shape (category = "custom";
    /// sortOrder = `customSortOrder`; dimensions decoded ORDER-PRESERVING).
    private static func definition(from ex: CustomExercise) -> ExerciseDefinition {
        ExerciseDefinition(
            id: ex.id, name: ex.name, category: "custom",
            dimensions: ex.dimensions,
            loadType: ex.loadType, loadKind: ex.loadKind,
            defaultIncrementKg: ex.defaultIncrementKg, defaultRestSeconds: ex.defaultRestSeconds,
            sortOrder: customSortOrder)
    }

    // MARK: - Merged catalog

    /// The PICKABLE list = bundled (by sortOrder) followed by NON-archived custom exercises
    /// (alphabetical by name, case-insensitive). Every existing caller that iterates the catalog for a
    /// picker uses this unchanged. Archived custom exercises are EXCLUDED here (but still resolve via
    /// `exercise(id:)`).
    static var all: [ExerciseDefinition] {
        let customPickable = customEntries()
            .filter { !$0.archived }
            .map(\.def)
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
        return bundled + customPickable
    }

    /// ID lookup across bundled + ALL custom exercises INCLUDING archived — so a set logged against an
    /// archived custom exercise still resolves its name/loadKind (History/Progress/Analytics render it
    /// correctly, never a placeholder). Bundled ids win (they can never collide — custom ids are
    /// `custom_…`).
    static func exercise(id: String) -> ExerciseDefinition? {
        if let b = bundled.first(where: { $0.id == id }) { return b }
        return customEntries().first { $0.def.id == id }?.def
    }

    /// The default STARTING exercise for the logger: the first BUNDLED exercise by `sortOrder`. This is
    /// catalog-derived — NOT a hardcoded id, and NOT a "default exercise" concept in the data or a user
    /// setting. With the current six, sortOrder 1 is bench_press, so the logger's default is unchanged.
    static var defaultExerciseID: String {
        bundled.min { $0.sortOrder < $1.sortOrder }?.id ?? bundled.first?.id ?? ""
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
