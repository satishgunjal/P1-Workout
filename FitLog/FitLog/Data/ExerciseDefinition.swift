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
    // The exercise's NICKNAMES ("ohp", "chins"), from the catalog's optional `aliases` key — matched only by
    // ExerciseMatcher's nickname step (docs/features/exercise-catalog.md). A missing key decodes as none; a custom
    // exercise has none (it has no column for them).
    let aliases: [String]

    private enum CodingKeys: String, CodingKey {
        case id, name, category, dimensions, loadType, loadKind, defaultIncrementKg, defaultRestSeconds, sortOrder
        case aliases
    }

    /// The memberwise initialiser, `aliases` last and empty by default, so a definition built without nicknames
    /// (a custom exercise, a test's) needs no change.
    init(id: String, name: String, category: String, dimensions: [Dimension],
         loadType: String, loadKind: String, defaultIncrementKg: Double, defaultRestSeconds: Int,
         sortOrder: Int, aliases: [String] = []) {
        self.id = id
        self.name = name
        self.category = category
        self.dimensions = dimensions
        self.loadType = loadType
        self.loadKind = loadKind
        self.defaultIncrementKg = defaultIncrementKg
        self.defaultRestSeconds = defaultRestSeconds
        self.sortOrder = sortOrder
        self.aliases = aliases
    }

    /// Every field as before; `aliases` is optional in the JSON — absent means an empty list.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        category = try c.decode(String.self, forKey: .category)
        dimensions = try c.decode([Dimension].self, forKey: .dimensions)
        loadType = try c.decode(String.self, forKey: .loadType)
        loadKind = try c.decode(String.self, forKey: .loadKind)
        defaultIncrementKg = try c.decode(Double.self, forKey: .defaultIncrementKg)
        defaultRestSeconds = try c.decode(Int.self, forKey: .defaultRestSeconds)
        sortOrder = try c.decode(Int.self, forKey: .sortOrder)
        aliases = try c.decodeIfPresent([String].self, forKey: .aliases) ?? []
    }
}
