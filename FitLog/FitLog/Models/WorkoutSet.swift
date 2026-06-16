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

    /// SIGNED for bodyweight lifts: 0 = BW, > 0 = added, < 0 = assisted.
    /// For barbell lifts = total bar weight (kg). nil reserved for future repsOnly.
    var externalLoadKg: Double?
    var reps: Int
    var rir: Int?               // reps in reserve, per set
    var orderIndex: Int
    var setKind: String         // "warmup" | "working"
    var loggedAt: Date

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
        loggedAt: Date = Date()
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
    }
}

// MARK: - View-layer compatibility bridge (temporary, Phase 2 reconciles views)

/// Read-only accessors mirroring the removed columns, derived from `attributes`.
/// Existing views read these; remove once views consume `attributes` directly.
extension WorkoutSet {
    // TODO: remove in Phase 2 — temporary schema bridge
    var angle: String? { attributes["angle"] }
    // TODO: remove in Phase 2 — temporary schema bridge
    var equipment: String? { attributes["equipment"] }
    // TODO: remove in Phase 2 — temporary schema bridge
    var variation: String? { attributes["variation"] }
    // TODO: remove in Phase 2 — temporary schema bridge
    var grip: String? { attributes["grip"] }
    // TODO: remove in Phase 2 — temporary schema bridge
    var position: String? { attributes["position"] }
}
