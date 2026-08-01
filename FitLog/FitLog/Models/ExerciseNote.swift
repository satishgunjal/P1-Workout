import Foundation
import SwiftData

/// A text note attached to a (session, exercise, variation) triple. Per-variation notes.
///
/// A note may ALSO carry ONE voice recording (schema v6): `audioPath` is the FILENAME
/// (`<id>.m4a`, not a full path) of an .m4a under Application Support/VoiceNotes/, and
/// `durationSec` its length. Resolve the full path at runtime via `VoiceNoteStore`.
/// There is deliberately NO `transcript` field — the transcribed words are written into
/// `text` (the same field a typed note uses); transcript was intentionally dropped.
@Model
final class ExerciseNote {
    var id: UUID
    var sessionID: UUID
    var exerciseID: String
    var variationKey: String = ""
    var text: String
    var createdAt: Date
    // v6: optional voice recording. audioPath = filename only ("<id>.m4a"); nil = text-only.
    var audioPath: String?
    var durationSec: Double?

    init(
        id: UUID = UUID(),
        sessionID: UUID,
        exerciseID: String,
        variationKey: String = "",
        text: String,
        createdAt: Date = Date(),
        audioPath: String? = nil,
        durationSec: Double? = nil
    ) {
        self.id = id
        self.sessionID = sessionID
        self.exerciseID = exerciseID
        self.variationKey = variationKey
        self.text = text
        self.createdAt = createdAt
        self.audioPath = audioPath
        self.durationSec = durationSec
    }
}
