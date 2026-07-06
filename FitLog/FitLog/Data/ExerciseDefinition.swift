import Foundation

/// One variation dimension declared by an exercise (e.g. angle, equipment, grip_width).
/// Ordered in `ExerciseDefinition.dimensions`; the `key` participates in the variationKey.
struct Dimension: Codable, Equatable, Identifiable {
    let key: String          // canonical key, lowercase (e.g. "bar_position")
    let label: String        // UI label (e.g. "Bar Position")
    let options: [String]    // selectable values (display-cased)
    let defaultValue: String // must be one of `options`

    var id: String { key }
}

struct ExerciseDefinition: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let category: String                 // upper_push, upper_pull, lower
    let dimensions: [Dimension]          // ORDERED; empty = no variation chip/sheet
    let loadType: String                 // "barbell" | "dumbbell-capable" | "bodyweight"
    let loadKind: String                 // "external" (total bar wt) | "externalAdded" (BW ±)
    let defaultIncrementKg: Double       // single scalar in v1 (see D3)
    let defaultRestSeconds: Int
    let sortOrder: Int
}
