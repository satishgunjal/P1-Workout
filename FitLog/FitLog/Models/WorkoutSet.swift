import Foundation
import SwiftData

@Model
final class WorkoutSet {
    var id: UUID
    var sessionID: UUID
    var exerciseID: String
    var variationKey: String
    var angle: String?
    var equipment: String?
    var variation: String?
    var grip: String?
    var position: String?
    var externalLoadKg: Double?
    var reps: Int
    var orderIndex: Int
    var setKind: String
    var loggedAt: Date

    init(
        id: UUID = UUID(),
        sessionID: UUID,
        exerciseID: String,
        variationKey: String,
        angle: String? = nil,
        equipment: String? = nil,
        variation: String? = nil,
        grip: String? = nil,
        position: String? = nil,
        externalLoadKg: Double? = nil,
        reps: Int,
        orderIndex: Int,
        setKind: String = "working",
        loggedAt: Date = Date()
    ) {
        self.id = id
        self.sessionID = sessionID
        self.exerciseID = exerciseID
        self.variationKey = variationKey
        self.angle = angle
        self.equipment = equipment
        self.variation = variation
        self.grip = grip
        self.position = position
        self.externalLoadKg = externalLoadKg
        self.reps = reps
        self.orderIndex = orderIndex
        self.setKind = setKind
        self.loggedAt = loggedAt
    }
}
