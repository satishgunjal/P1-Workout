import Foundation
import SwiftData

/// A text note attached to a (session, exercise, variation) triple. Per-variation notes.
/// v2 (do not build now): audioPath, durationSec, transcript.
@Model
final class ExerciseNote {
    var id: UUID
    var sessionID: UUID
    var exerciseID: String
    var variationKey: String = ""
    var text: String
    var createdAt: Date

    init(
        id: UUID = UUID(),
        sessionID: UUID,
        exerciseID: String,
        variationKey: String = "",
        text: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.sessionID = sessionID
        self.exerciseID = exerciseID
        self.variationKey = variationKey
        self.text = text
        self.createdAt = createdAt
    }
}
