import Foundation
import SwiftData

@Model
final class WorkoutSession {
    var id: UUID
    var startedAt: Date
    var finishedAt: Date?
    var dayKey: String
    var status: String
    var lastInteractionAt: Date
    var note: String?
    var bodyweightKg: Double?
    var restEndsAt: Date?
    // v7: optional voice recording for the SESSION-level note. audioPath = filename only
    // ("<session.id>.m4a", in Application Support/VoiceNotes/); nil = text-only session note.
    // Transcribed words go into `note` (no separate transcript field), mirroring ExerciseNote.
    var audioPath: String?
    var durationSec: Double?

    init(
        id: UUID = UUID(),
        startedAt: Date = Date(),
        finishedAt: Date? = nil,
        dayKey: String,
        status: String = "active",
        lastInteractionAt: Date = Date(),
        note: String? = nil,
        bodyweightKg: Double? = nil,
        restEndsAt: Date? = nil,
        audioPath: String? = nil,
        durationSec: Double? = nil
    ) {
        self.id = id
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.dayKey = dayKey
        self.status = status
        self.lastInteractionAt = lastInteractionAt
        self.note = note
        self.bodyweightKg = bodyweightKg
        self.restEndsAt = restEndsAt
        self.audioPath = audioPath
        self.durationSec = durationSec
    }
}
