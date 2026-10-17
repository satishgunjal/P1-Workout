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

    /// True iff `filename` is the EXACT expected shape — "<UUID>.m4a", no path separators, no
    /// traversal. Every filename we WRITE is `filename(for:)` = "<uuid>.m4a"; `UUID(uuidString:)`
    /// only accepts the canonical 36-char form, so "../x.m4a", "/abs/p.m4a", "..", and non-UUID
    /// stems all fail. Pure string validation — no filesystem I/O.
    static func isValidAudioFilename(_ filename: String) -> Bool {
        guard filename.hasSuffix(".m4a") else { return false }
        let stem = String(filename.dropLast(4))   // strip ".m4a"
        return UUID(uuidString: stem) != nil
    }

    /// Full runtime URL for a stored filename (an `audioPath` value).
    ///
    /// FILENAME-SAFETY GUARD (security review #5, finding #2): only the exact "<UUID>.m4a" shape
    /// is resolved to its real path. A malformed / traversing `audioPath` (e.g. "../x.m4a" from a
    /// corrupted store) resolves to a NON-EXISTENT path INSIDE `VoiceNotes/`, so the callers'
    /// existing missing-file degradation ("Audio unavailable") applies — a traversing path is
    /// NEVER constructed. Writes/deletes always pass a UUID-derived name and are unaffected.
    static func url(forFilename filename: String) -> URL {
        guard isValidAudioFilename(filename) else {
            return directory().appendingPathComponent("invalid.m4a")
        }
        return directory().appendingPathComponent(filename)
    }

    /// THE single, id-based delete funnel — used by BOTH owners (pass the note id or the
    /// session id). Removes `"<id>.m4a"` if it exists (safe no-op otherwise). Does NOT touch
    /// the DB: callers deleting the row don't need the field cleared; callers that KEEP the
    /// owner (re-record) clear `audioPath`/`durationSec` themselves after.
    static func deleteAudio(forId id: UUID) {
        try? FileManager.default.removeItem(at: url(forFilename: filename(for: id)))
    }

    // MARK: - File protection (security review #5, finding #3)

    /// Raise a stored audio file to `.complete` file protection — unreadable/unwritable while
    /// the device is locked. Safe no-op if the file is missing. This is the ONE place the
    /// protection class is applied, shared by the write funnel and the launch re-protect pass;
    /// callers never set `.protectionKey` themselves. Confirmed safe because no audio path holds
    /// a `VoiceNotes/` file open across a lock (record writes to `tmp/`; playback is stopped on
    /// backgrounding) and the app declares no `audio` background mode — see docs/security.md #5.
    static func setCompleteProtection(at url: URL) {
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
    }

    /// THE single write path for stored audio: replace any file at `dest`, move the recorded
    /// temp file in, and apply `.complete` protection to the result. Throws only if the move
    /// fails (the caller drops its temp file). The pre-clear + protection live here so neither
    /// attach site (`attachRecording`, `attachSessionRecording`) duplicates them.
    static func store(tempURL: URL, at dest: URL) throws {
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: tempURL, to: dest)
        setCompleteProtection(at: dest)
    }

    /// Filename convenience over `store(tempURL:at:)` — resolves `filename` inside `VoiceNotes/`.
    static func store(tempURL: URL, as filename: String) throws {
        try store(tempURL: tempURL, at: url(forFilename: filename))
    }

    /// Re-apply `.complete` to every `.m4a` in `dir`. Idempotent (setting `.complete` on an
    /// already-`.complete` file is a no-op), so it is safe to run every launch. Returns the
    /// count of `.m4a` files it touched. Does its OWN enumeration so the orphan-sweep DELETE
    /// logic (`sweepOrphans`) is left untouched.
    @discardableResult
    static func reprotectAll(in dir: URL) -> Int {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil) else { return 0 }
        var count = 0
        for f in files where f.pathExtension == "m4a" {
            setCompleteProtection(at: f)
            count += 1
        }
        return count
    }

    /// Launch re-protect pass over the live `VoiceNotes/` directory.
    @discardableResult
    static func reprotectAll() -> Int { reprotectAll(in: directory()) }

    /// Startup orphan sweep: delete any `.m4a` whose filename is referenced by NEITHER a live
    /// `ExerciseNote.audioPath` NOR a live `WorkoutSession.audioPath`. A file is live if it is
    /// owned by either source — union both, or the sweep would delete live session-note audio.
    /// It deletes only when it can be SURE (VN6, amended 2026-10-16) — see the core below. Run ONCE per
    /// launch, at app startup (`AppDelegate`, through `LaunchSweepGate`), before any screen can record.
    @discardableResult
    static func sweepOrphans(context: ModelContext) -> Int {
        sweepOrphans(in: directory(), context: context,
                     storeURL: context.container.configurations.first?.url).removed
    }

    /// The sweep over `dir`, reading the owners from `context` and the recovery state from `defaults` and
    /// the files beside `storeURL` (all injectable for tests).
    @discardableResult
    static func sweepOrphans(in dir: URL, context: ModelContext, storeURL: URL?,
                             defaults: UserDefaults = .standard,
                             now: Date = Date()) -> OrphanSweepOutcome {
        sweepOrphans(in: dir,
                     noteAudioPaths: { try context.fetch(FetchDescriptor<ExerciseNote>()).map(\.audioPath) },
                     sessionAudioPaths: { try context.fetch(FetchDescriptor<WorkoutSession>()).map(\.audioPath) },
                     isRecoveryPending: recoveryPending(storeURL: storeURL, defaults: defaults),
                     now: now)
    }

    /// Whether a store recovery is unresolved, so the sweep must delete nothing. TRUE when FitLogApp's
    /// `storeRecoveryOccurred` flag is set (until the user taps OK on "Database Recovery"), OR while ANY
    /// set-aside store file from a recovery exists beside the store — FitLogApp's `preserveCorruptStore`
    /// renames `<store>`, `<store>-wal` and `<store>-shm` to `<name>.corrupt-<timestamp>` in the store's own
    /// folder, and those files hold the owners of every recording made before the failure. The set-aside
    /// files are the DURABLE signal: the flag clears on OK, they stay until someone removes them. Also TRUE
    /// when it can't tell (no store URL, or its folder can't be listed) — on doubt, delete nothing.
    static func recoveryPending(storeURL: URL?, defaults: UserDefaults) -> Bool {
        if defaults.bool(forKey: UserDefaultsKeys.storeRecoveryOccurred) { return true }
        guard let storeURL else { return true }
        let base = storeURL.lastPathComponent
        guard let names = try? FileManager.default.contentsOfDirectory(
            atPath: storeURL.deletingLastPathComponent().path) else { return true }
        return names.contains { $0.hasPrefix(base) && $0.contains(".corrupt-") }
    }

    /// An unowned recording is deleted only if it was last modified within this window (7 days); an older one
    /// is kept. Every legitimate orphan is fresh — a recording whose save never happened (a crash, a cancelled
    /// session-note recording) is swept at the next launch — so an OLD unowned file is a sign its owner is
    /// missing for another reason (a store set aside, a bad read), and it is kept.
    static let orphanDeleteWindow: TimeInterval = 7 * 24 * 60 * 60

    /// What one sweep did — for the log, and so tests can assert each guard.
    struct OrphanSweepOutcome: Equatable {
        enum Skipped: Equatable { case folderUnreadable, recoveryPending, ownersUnreadable }
        var skipped: Skipped? = nil
        var removed = 0
        var failedDeletes = 0
        var keptOld = 0
        var keptUndated = 0
        var keptFutureDated = 0
    }

    static let defaultModificationDate: (URL) -> Date? = {
        (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }
    static let defaultRemover: (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }

    /// The sweep's core. The owner reads, the recovery state, the clock, the file-date reader and the remover
    /// are injected so a test can drive every guard.
    ///
    /// FAIL-SAFE (DATA SAFETY, operator decisions 2026-10-16) — it deletes only when it can be SURE:
    /// 1. While a store recovery is unresolved (`recoveryPending`), it deletes nothing: the owners of every
    ///    recording sit in the store that was set aside.
    /// 2. If EITHER owner read throws, it deletes nothing — a failed read must never stand in for "no
    ///    owners", which would make every live recording look orphaned.
    /// 3. An unowned recording is deleted only if it was last modified within `orphanDeleteWindow` of `now`;
    ///    an older one, an undated one, or one dated in the future is kept, and logged.
    /// A folder that can't be listed is logged and nothing is deleted; a failed delete is logged and not
    /// counted as removed. Each skip returns; the next launch tries again.
    static func sweepOrphans(in dir: URL,
                             noteAudioPaths: () throws -> [String?],
                             sessionAudioPaths: () throws -> [String?],
                             isRecoveryPending: Bool,
                             now: Date,
                             modificationDate: (URL) -> Date? = defaultModificationDate,
                             remove: (URL) throws -> Void = defaultRemover) -> OrphanSweepOutcome {
        var outcome = OrphanSweepOutcome()
        let files: [URL]
        do {
            files = try FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.contentModificationDateKey])
        } catch {
            print("[FitLog] ⚠️ Voice-note orphan sweep skipped — couldn't list the VoiceNotes folder, so nothing "
                  + "was deleted. Error: \(error)")
            outcome.skipped = .folderUnreadable
            return outcome
        }
        let m4a = files.filter { $0.pathExtension == "m4a" }
        guard !m4a.isEmpty else { return outcome }
        guard !isRecoveryPending else {
            print("[FitLog] ⚠️ Voice-note orphan sweep skipped — a store recovery is unresolved (the recovery "
                  + "alert is pending, or a set-aside store file is present), so the recordings' owners may be in "
                  + "the store set aside; nothing was deleted.")
            outcome.skipped = .recoveryPending
            return outcome
        }
        let notes: [String?]
        let sessions: [String?]
        do {
            notes = try noteAudioPaths()
            sessions = try sessionAudioPaths()
        } catch {
            print("[FitLog] ⚠️ Voice-note orphan sweep skipped — couldn't read the audio owners, so nothing was "
                  + "deleted; it runs again at the next launch. Error: \(error)")
            outcome.skipped = .ownersUnreadable
            return outcome
        }
        let owned = Set(notes.compactMap { $0 })
            .union(sessions.compactMap { $0 })
        for f in m4a where !owned.contains(f.lastPathComponent) {
            guard let modified = modificationDate(f) else { outcome.keptUndated += 1; continue }
            guard modified <= now else { outcome.keptFutureDated += 1; continue }
            guard now.timeIntervalSince(modified) < orphanDeleteWindow else { outcome.keptOld += 1; continue }
            do {
                try remove(f)
                outcome.removed += 1
            } catch {
                print("[FitLog] ⚠️ Voice-note orphan sweep couldn't delete \(f.lastPathComponent): \(error)")
                outcome.failedDeletes += 1
            }
        }
        let kept = outcome.keptOld + outcome.keptUndated + outcome.keptFutureDated
        if kept > 0 {
            print("[FitLog] ⚠️ Voice-note orphan sweep kept \(kept) unowned recording(s) — \(outcome.keptOld) older "
                  + "than 7 days, \(outcome.keptUndated) undated, \(outcome.keptFutureDated) dated in the future; "
                  + "an unowned file it can't be sure about may have an owner the store can't see, so it is not deleted.")
        }
        return outcome
    }
}

/// Runs the launch orphan sweep at most ONCE per process (VN6, amended 2026-10-16). The sweep reads the store
/// through a fresh context, which can't see another context's unsaved changes, so a second run mid-session could
/// delete a just-attached recording; the gate makes any extra call a no-op.
@MainActor
final class LaunchSweepGate {
    static let shared = LaunchSweepGate()
    private(set) var hasRun = false

    /// Runs `sweep` the first time only; returns its result, or nil when the sweep already ran this launch.
    func runOnce(_ sweep: () -> Int) -> Int? {
        guard !hasRun else { return nil }
        hasRun = true
        return sweep()
    }
}
