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
    // loadType answers EQUIPMENT questions ONLY (barbell vs dumbbell-capable vs bodyweight-base). Its
    // ONE legitimate consumer is the external-kg total-vs-per-hand (dumbbell) split. NEVER use it to
    // decide how load is expressed, which control/label/metric applies, or whether a lift is
    // bodyweight-style — those are loadKind questions (Build 3e audit; see docs/features/load-model.md).
    let loadType: String                 // "barbell" | "dumbbell-capable" | "bodyweight"
    // loadKind answers HOW LOAD IS EXPRESSED — the source of truth for entry-style, labelling, and
    // metric-applicability decisions. Feeds resolveLoadMode. FOUR values (Build 3b).
    let loadKind: String                 // "external" | "externalAdded" (BW±) | "stack" | "band"
    let defaultIncrementKg: Double       // single scalar in v1 (see D3)
    let defaultRestSeconds: Int
    let sortOrder: Int
}
