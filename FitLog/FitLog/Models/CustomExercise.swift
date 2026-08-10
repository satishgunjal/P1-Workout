import Foundation
import SwiftData

/// A user-defined exercise (schema v10, Phase 4 Build 3a) — USER DATA, so it lives in the store like
/// every other user data model. This SCOPES Architecture #1 (it does not repeal it): the BUNDLED
/// catalog stays a read-only JSON asset; only user-created exercises are persisted here. The two are
/// merged into one list by `ExerciseCatalog`. Owner doc: docs/features/exercise-catalog.md.
///
/// `id` is ALWAYS `"custom_<uuid>"` (see `makeID`), so it can never collide with a bundled id (which
/// is bare, e.g. `bench_press`) — collision is structurally impossible, not runtime-checked.
///
/// Dimensions are stored ORDER-PRESERVING as a JSON-encoded `[Dimension]` string (`dimensionsJSON`):
/// `Dimension` is already `Codable` and JSON arrays preserve order, which is load-bearing for
/// `variationKey`. (SwiftData can store an array directly but its element-order guarantee across
/// migrations is not something we want to depend on for a data-integrity invariant, so an explicit
/// encoded String is the safe choice — see docs/decisions.md.)
@Model
final class CustomExercise {
    /// `"custom_<uuid>"`. Unique.
    @Attribute(.unique) var id: String
    var name: String
    /// JSON-encoded `[Dimension]`, ORDER-PRESERVING. Decode via `dimensions`.
    var dimensionsJSON: String
    // EQUIPMENT only (see ExerciseDefinition.loadType). Derived from loadKind at create time; never
    // read to make a load-semantics decision — that is always loadKind (Build 3e audit).
    var loadType: String        // mirrors ExerciseDefinition: "barbell" | "dumbbell-capable" | "bodyweight"
    // HOW LOAD IS EXPRESSED — source of truth for entry-style/labelling/metrics. Feeds resolveLoadMode.
    var loadKind: String        // REQUIRED: "external" | "externalAdded" | "stack" | "band" (FOUR, Build 3b)
    var defaultIncrementKg: Double
    var defaultRestSeconds: Int
    var createdAt: Date
    /// Non-nil = archived: excluded from the pickable list, but still resolvable by id so past sets
    /// render the correct name. nil = active. See delete-vs-archive in docs/features/exercise-catalog.md.
    var archivedAt: Date?

    init(
        id: String = CustomExercise.makeID(),
        name: String,
        dimensionsJSON: String,
        loadType: String,
        loadKind: String,
        defaultIncrementKg: Double = 2.5,
        defaultRestSeconds: Int = 120,
        createdAt: Date = Date(),
        archivedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.dimensionsJSON = dimensionsJSON
        self.loadType = loadType
        self.loadKind = loadKind
        self.defaultIncrementKg = defaultIncrementKg
        self.defaultRestSeconds = defaultRestSeconds
        self.createdAt = createdAt
        self.archivedAt = archivedAt
    }

    /// The collision-proof id prefix. A bundled catalog id NEVER starts with this (asserted by test).
    static let idPrefix = "custom_"

    /// Generate a fresh collision-proof id.
    static func makeID() -> String { idPrefix + UUID().uuidString }

    var isArchived: Bool { archivedAt != nil }

    /// Decode the ORDERED dimensions. Falls back to `[]` on a malformed string — this is USER DATA, so
    /// (unlike the bundled catalog's fail-loud policy) a corrupt encoding degrades to zero dimensions
    /// rather than crashing. In practice the string is always our own `encodeDimensions` output.
    var dimensions: [Dimension] {
        (try? JSONDecoder().decode([Dimension].self, from: Data(dimensionsJSON.utf8))) ?? []
    }

    /// Encode `[Dimension]` to the ORDER-PRESERVING JSON string stored in `dimensionsJSON`.
    static func encodeDimensions(_ dimensions: [Dimension]) -> String {
        guard let data = try? JSONEncoder().encode(dimensions),
              let json = String(data: data, encoding: .utf8) else { return "[]" }
        return json
    }
}
