import Foundation
import SwiftData

@Model
final class WorkoutSet {
    var id: UUID
    var sessionID: UUID
    var exerciseID: String
    var variationKey: String

    /// Resolved variation dimensions, keyed by the catalog's dimension keys
    /// (e.g. ["angle": "Flat", "equipment": "Barbell"]). Replaces the old
    /// angle/equipment/variation/grip/position columns. Stored natively (D5).
    var attributes: [String: String]

    /// KILOGRAMS AND NOTHING ELSE (LOCKED v9 invariant). For kg-bearing modes:
    /// SIGNED for bodyweight-plus lifts (0 = BW, > 0 = added, < 0 = assisted); for barbell/external
    /// lifts = total bar weight. **`stack` and `band` sets store nil here** — their value lives in
    /// `stackPosition` / `bandLabel`. nil also = future repsOnly. See docs/features/load-model.md.
    var externalLoadKg: Double?
    var reps: Int
    var rir: Int?               // reps in reserve, per set
    var orderIndex: Int
    var setKind: String         // "warmup" | "working"
    var loggedAt: Date

    // MARK: v9 — explicit load mode
    /// The set's EXPLICIT load meaning (`LoadMode.rawValue`: external/bodyweight/added/assisted/
    /// stack/band). OPTIONAL BY DESIGN: nil = "not yet resolved" (a pre-v9 row the backfill hasn't
    /// touched), which is DETECTABLE — a non-optional default would make an un-backfilled row
    /// indistinguishable from a genuinely-external one. Read via `resolvedLoadMode` (resolves nil
    /// on the fly). See docs/features/load-model.md + docs/decisions.md.
    var loadMode: String?
    /// Machine-stack pin/plate position — an ORDINAL, NOT kilograms. Set only for `.stack`.
    var stackPosition: Int?
    /// Resistance-band identifier (e.g. colour) — free text, NOT ordered, NOT numeric. `.band` only.
    var bandLabel: String?

    init(
        id: UUID = UUID(),
        sessionID: UUID,
        exerciseID: String,
        variationKey: String,
        attributes: [String: String] = [:],
        externalLoadKg: Double? = nil,
        reps: Int,
        rir: Int? = nil,
        orderIndex: Int,
        setKind: String = "working",
        loggedAt: Date = Date(),
        loadMode: String? = nil,
        stackPosition: Int? = nil,
        bandLabel: String? = nil
    ) {
        self.id = id
        self.sessionID = sessionID
        self.exerciseID = exerciseID
        self.variationKey = variationKey
        self.attributes = attributes
        self.externalLoadKg = externalLoadKg
        self.reps = reps
        self.rir = rir
        self.orderIndex = orderIndex
        self.setKind = setKind
        self.loggedAt = loggedAt
        self.loadMode = loadMode
        self.stackPosition = stackPosition
        self.bandLabel = bandLabel
    }
}
