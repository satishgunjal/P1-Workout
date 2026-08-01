import Foundation
import SwiftData

/// File storage for voice-note audio (schema v6 per-variation notes; v7 session note).
/// Audio lives under `Application Support/VoiceNotes/`, filename `"<owner.id>.m4a"` where
/// the owner is an `ExerciseNote` (per-variation) OR a `WorkoutSession` (session-level).
///
/// The `audioPath` field on each owner stores the FILENAME only — the Application Support
/// URL is resolved here at runtime (its absolute path is not stable across installs, so
/// storing a full path would rot). There is no other app file-I/O resolver; this is it.
///
/// `deleteAudio(forId:)` is THE single, id-based delete funnel used by BOTH owners (note
/// paths pass the note id; session paths pass the session id). Every audio-removal path
/// calls it (empty-text delete in `saveNote`, `deleteVariation`, `deleteSession`,
/// re-record, and session discard). No other code does audio-file deletion.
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

    /// The stable filename for an owner's recording (note id OR session id).
    static func filename(for ownerID: UUID) -> String { "\(ownerID.uuidString).m4a" }

    /// Full runtime URL for a stored filename (an `audioPath` value).
    static func url(forFilename filename: String) -> URL {
        directory().appendingPathComponent(filename)
    }

    /// THE single, id-based delete funnel — used by BOTH owners (pass the note id or the
    /// session id). Removes `"<id>.m4a"` if it exists (safe no-op otherwise). Does NOT touch
    /// the DB: callers deleting the row don't need the field cleared; callers that KEEP the
    /// owner (re-record) clear `audioPath`/`durationSec` themselves after.
    static func deleteAudio(forId id: UUID) {
        try? FileManager.default.removeItem(at: url(forFilename: filename(for: id)))
    }

    /// Startup orphan sweep: delete any `.m4a` whose filename is referenced by NEITHER a live
    /// `ExerciseNote.audioPath` NOR a live `WorkoutSession.audioPath`. A file is live if it is
    /// owned by either source — union both, or the sweep would delete live session-note audio.
    /// Cheap and idempotent — safe to run every launch.
    @discardableResult
    static func sweepOrphans(context: ModelContext) -> Int {
        let dir = directory()
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil) else { return 0 }
        let m4a = files.filter { $0.pathExtension == "m4a" }
        guard !m4a.isEmpty else { return 0 }
        let notes = (try? context.fetch(FetchDescriptor<ExerciseNote>())) ?? []
        let sessions = (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? []
        let owned = Set(notes.compactMap { $0.audioPath })
            .union(sessions.compactMap { $0.audioPath })
        var removed = 0
        for f in m4a where !owned.contains(f.lastPathComponent) {
            try? FileManager.default.removeItem(at: f)
            removed += 1
        }
        return removed
    }
}
