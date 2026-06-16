import Foundation
import SwiftData

/// A text note attached to a (session, exercise) pair. Per-exercise notes in v1.
/// v2 (do not build now): audioPath, durationSec, transcript.
@Model
final class ExerciseNote {
    var id: UUID
    var sessionID: UUID
    var exerciseID: String
    var text: String
    var createdAt: Date

    init(
        id: UUID = UUID(),
        sessionID: UUID,
        exerciseID: String,
        text: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.sessionID = sessionID
        self.exerciseID = exerciseID
        self.text = text
        self.createdAt = createdAt
    }
}
