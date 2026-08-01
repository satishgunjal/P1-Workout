import Foundation
import SwiftData

/// File storage for voice-note audio (schema v6). Audio lives under
/// `Application Support/VoiceNotes/`, filename `"<ExerciseNote.id>.m4a"`.
///
/// `ExerciseNote.audioPath` stores the FILENAME only — the Application Support URL
/// is resolved here at runtime (its absolute path is not stable across installs, so
/// storing a full path would rot). There is no existing app file-I/O resolver; this
/// is it.
///
/// `deleteAudio(for:)` is THE single delete funnel. Every note-removal path calls it
/// (the empty-text delete in `saveNote`, `deleteVariation`, `deleteSession`, and
/// re-record). No other code does audio-file deletion.
enum VoiceNoteStore {

    /// `Application Support/VoiceNotes/`, created on first use.
    static func directory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("VoiceNotes", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    /// The stable filename for a note's recording.
    static func filename(for noteID: UUID) -> String { "\(noteID.uuidString).m4a" }

    /// Full runtime URL for a stored filename (an `audioPath` value).
    static func url(forFilename filename: String) -> URL {
        directory().appendingPathComponent(filename)
    }

    /// THE delete funnel. Removes the note's audio file if it has one. Does NOT touch
    /// the DB row: callers deleting the row don't need the field cleared; callers that
    /// KEEP the note (re-record) clear `audioPath`/`durationSec` themselves after.
    static func deleteAudio(for note: ExerciseNote) {
        guard let name = note.audioPath else { return }
        try? FileManager.default.removeItem(at: url(forFilename: name))
    }

    /// Startup orphan sweep: delete any `.m4a` whose filename is not referenced by any
    /// `ExerciseNote.audioPath`. Cheap and idempotent — safe to run every launch.
    @discardableResult
    static func sweepOrphans(context: ModelContext) -> Int {
        let dir = directory()
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil) else { return 0 }
        let m4a = files.filter { $0.pathExtension == "m4a" }
        guard !m4a.isEmpty else { return 0 }
        let notes = (try? context.fetch(FetchDescriptor<ExerciseNote>())) ?? []
        let owned = Set(notes.compactMap { $0.audioPath })
        var removed = 0
        for f in m4a where !owned.contains(f.lastPathComponent) {
            try? FileManager.default.removeItem(at: f)
            removed += 1
        }
        return removed
    }
}
