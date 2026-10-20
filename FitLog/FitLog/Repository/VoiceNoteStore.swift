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
/// paths pass the note id; session paths pass the session id). Every normal audio-removal path
/// calls it (empty-text delete in `saveNote`, `deleteVariation`, `deleteSession`, and session
/// discard). A re-record does NOT: it replaces the old file in one step through `placeRecording`
/// (VN4, amended 2026-10-17).
/// The two file operations that put a recording in place (`VoiceNoteStore.placeRecording`) — a TEST SEAM, so
/// a test can make the replace or the move fail: FileManager's `replaceItemAt` is an extension method and
/// can't be overridden. Production always uses `.live`.
nonisolated struct RecordingPlacementOps: Sendable {
    /// Replace `original` with `replacement` in one step; returns the resulting URL.
    var replace: @Sendable (_ original: URL, _ replacement: URL) throws -> URL?
    /// Move `source` to a destination that doesn't exist yet.
    var move: @Sendable (_ source: URL, _ destination: URL) throws -> Void

    static let live = RecordingPlacementOps(
        replace: { try FileManager.default.replaceItemAt($0, withItemAt: $1) },
        move: { try FileManager.default.moveItem(at: $0, to: $1) })
}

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
    /// the DB: callers deleting the row don't need the field cleared; a caller that KEEPS the
    /// owner clears `audioPath`/`durationSec` itself after.
    static func deleteAudio(forId id: UUID) { deleteAudio(forId: id, in: directory()) }

    /// The store the launch opened — where a store recovery's lists and copies sit, for the funnel and the re-record
    /// path. `.unknown` (it can't tell → nothing is destroyed) before the container exists; `.inMemory` only for an
    /// explicit in-memory configuration.
    static func launchRecoveryStore() -> RecoveryRecordingsList.RecoveryStore {
        .of(AppDelegate.launchModelContainer?.configurations.first)
    }

    /// The same funnel over a named folder — `WorkoutRepository`'s deletes pass theirs, so a test can use a
    /// temp folder. A missing file is the usual no-op; any other failed removal is LOGGED, never thrown: the
    /// callers delete only after their rows are committed, so a file left behind is a rare leak, accepted.
    ///
    /// Before it deletes, a recording the set-aside store may own is first CLONED beside it (operator decisions
    /// 2026-10-19, VN6 — `RecoveryRecordingsList.cloneBeforeDestroying`): one a recovery's list names that has no copy
    /// yet, or any recording while a set-aside store has no usable list. If the clone can't be made, NOTHING is
    /// deleted (logged). `WorkoutRepository`'s deletes clone BEFORE their save, so a failed clone fails the delete the
    /// user sees; this is the funnel's own guard for every caller. `recoveryStore` and `listIO` are test seams. With no
    /// file to delete, no plan is read.
    static func deleteAudio(forId id: UUID, in dir: URL,
                            recoveryStore: RecoveryRecordingsList.RecoveryStore = launchRecoveryStore(),
                            listIO: RecoveryRecordingsList.IO = .live) {
        guard FileManager.default.fileExists(atPath: dir.appendingPathComponent(filename(for: id)).path) else { return }
        var plan = RecoveryRecordingsList.clonePlan(recoveryStore)
        deleteAudio(forId: id, in: dir, plan: &plan, listIO: listIO)
    }

    /// The funnel under a clone plan the caller read once for its whole operation (`WorkoutRepository`'s deletes).
    static func deleteAudio(forId id: UUID, in dir: URL, plan: inout RecoveryRecordingsList.ClonePlan,
                            listIO: RecoveryRecordingsList.IO = .live) {
        let file = dir.appendingPathComponent(filename(for: id))
        do {
            try RecoveryRecordingsList.cloneBeforeDestroying(file.lastPathComponent, in: dir, plan: &plan, io: listIO)
        } catch {
            return   // the clone couldn't be made and was logged — delete nothing
        }
        do {
            try FileManager.default.removeItem(at: file)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return   // nothing was recorded for this owner
        } catch {
            print("[FitLog] ⚠️ Couldn't remove the recording \(file.lastPathComponent) — left in place: \(error)")
        }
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

    /// THE ONE way a recording is put in place — the recorder's temp file (a first take or a re-record,
    /// through `store(tempURL:as:)`) and a restore's staged backup copy (`BackupService.importAudioFiles`).
    /// It NEVER deletes the destination first (DATA SAFETY, (dc)): an existing recording is replaced in ONE
    /// step (`replaceItemAt`), and only a missing destination is a plain move. `.complete` protection then
    /// goes on the URL the replace RETURNS.
    ///
    /// It CONSUMES `source`: on success the source is moved into place; on a failure it is removed only once
    /// the destination holds a recording again — so callers must pass a THROWAWAY copy (the recorder's temp,
    /// a staged copy), never a file they want to keep, and must not delete it themselves after a throw.
    ///
    /// On a REPLACE failure — Apple documents that `replaceItemAt` can fail AFTER moving the original
    /// elsewhere, reporting where in the error's `NSFileOriginalItemLocationKey` — it recovers, in order:
    /// (a) the destination is gone and the original's location is reported → move the original BACK;
    /// (b) still gone (that failed, or no location) → move the NEW source in, so at least one take survives —
    ///     then this RETURNS normally (the destination holds the new take, protected; the original is lost or
    ///     left where reported, logged);
    /// (c) otherwise it throws: the source is removed only if the destination exists again; if not, it is
    ///     KEPT (it may be the only copy) and its path logged. A failed MOVE (no destination yet) follows (c).
    /// `source` must be on the same volume as `dest` (the recorder's `tmp/` and `VoiceNotes/` both live in
    /// the app container). `ops` is a TEST SEAM (a replace or move that fails); production passes none.
    /// The user-info key under which a failed `replaceItemAt` reports where it left the original item —
    /// `"NSFileOriginalItemLocationKey"`, documented in NSFileManager.h only as a string (no Swift constant).
    nonisolated static let originalItemLocationKey = "NSFileOriginalItemLocationKey"

    static func placeRecording(from source: URL, at dest: URL, ops: RecordingPlacementOps = .live) throws {
        let fm = FileManager.default
        let replacing = fm.fileExists(atPath: dest.path)
        let placed: URL
        do {
            if replacing {
                placed = try ops.replace(dest, source) ?? dest
            } else {
                try ops.move(source, dest)
                placed = dest
            }
        } catch {
            if replacing && !fm.fileExists(atPath: dest.path) {
                // (a) The original was moved aside and its location reported → put it back.
                if let original = (error as NSError).userInfo[originalItemLocationKey] as? URL,
                   fm.fileExists(atPath: original.path) {
                    do { try ops.move(original, dest) }
                    catch let backError {
                        print("[FitLog] ⚠️ Recording replace failed; couldn't move the original back from "
                            + "\(original.path): \(backError)")
                    }
                }
                // (b) Still no recording at the destination → the NEW take goes in, so one survives.
                if !fm.fileExists(atPath: dest.path) {
                    do {
                        try ops.move(source, dest)
                        setCompleteProtection(at: dest)
                        print("[FitLog] ⚠️ Recording replace failed and the original couldn't be restored — "
                            + "the new take was put in place instead: \(error)")
                        return
                    } catch let fallbackError {
                        print("[FitLog] ⚠️ Recording replace failed; couldn't put the new take in place "
                            + "either: \(fallbackError)")
                    }
                }
            }
            // (c) Remove the unplaced source only once the destination holds a recording again.
            if fm.fileExists(atPath: dest.path) {
                if fm.fileExists(atPath: source.path) {
                    do { try fm.removeItem(at: source) }
                    catch let removeError {
                        print("[FitLog] ⚠️ Couldn't remove the unplaced recording \(source.lastPathComponent): \(removeError)")
                    }
                }
            } else if fm.fileExists(atPath: source.path) {
                print("[FitLog] ⚠️ Recording not placed; kept — it may be the only copy: \(source.path)")
            }
            throw error
        }
        setCompleteProtection(at: placed)
    }

    /// A recorded take → `VoiceNotes/<filename>`: `placeRecording` with the destination resolved inside
    /// `VoiceNotes/` (its contract above — one-step replace, the source consumed, the failure recovery).
    /// The attach sites (`attachRecording`, `attachSessionRecording`) call this and delete nothing first.
    static func store(tempURL: URL, as filename: String) throws {
        try store(tempURL: tempURL, as: filename, in: directory(), recoveryStore: launchRecoveryStore())
    }

    /// `store` over a named folder. A re-record over a recording the set-aside store may own (operator decisions
    /// 2026-10-19, VN6) first CLONES the old take beside the set-aside store, then places the new one as usual — the old
    /// take is replaced only after its clone is in place. If the clone can't be made it THROWS before anything is
    /// replaced — the caller shows "Couldn't save", the old take stays, and the new take is left in `tmp/` (the launch
    /// temp sweep removes it). `dir`, `recoveryStore` and `listIO` are test seams.
    static func store(tempURL: URL, as filename: String, in dir: URL,
                      recoveryStore: RecoveryRecordingsList.RecoveryStore,
                      listIO: RecoveryRecordingsList.IO = .live) throws {
        let dest = isValidAudioFilename(filename) ? dir.appendingPathComponent(filename)
                                                  : dir.appendingPathComponent("invalid.m4a")
        try RecoveryRecordingsList.cloneBeforeDestroying([dest.lastPathComponent], in: dir, store: recoveryStore,
                                                         io: listIO)
        try placeRecording(from: tempURL, at: dest)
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

    // MARK: - Staged-copy clean-up ((dt), DATA SAFETY + privacy)

    /// The hidden name's two ends — `stagedCopyName()` writes them and `isStagedCopyName` matches them, so the two
    /// can't drift apart.
    nonisolated static let stagedCopyPrefix = "."
    nonisolated static let stagedCopySuffix = ".restoring"

    /// THE name a backup recording is staged under in this folder before it is moved into place:
    /// `"." + UUID().uuidString + ".restoring"` — fresh and random each time, so a staged copy can never be matched
    /// back to the note it was for. `BackupService.stagedCopyURL(in:)` — the one place restore and import stage — calls
    /// this; `isStagedCopyName` matches exactly what it returns.
    nonisolated static func stagedCopyName() -> String {
        stagedCopyPrefix + UUID().uuidString + stagedCopySuffix
    }

    /// True iff `name` is EXACTLY a name `stagedCopyName()` returns: the prefix, a UUID in the canonical form
    /// `uuidString` writes (uppercase, hyphenated, 36 characters), the suffix. Pure string check.
    nonisolated static func isStagedCopyName(_ name: String) -> Bool {
        guard name.hasPrefix(stagedCopyPrefix), name.hasSuffix(stagedCopySuffix),
              name.count == stagedCopyPrefix.count + 36 + stagedCopySuffix.count else { return false }
        let stem = String(name.dropFirst(stagedCopyPrefix.count).dropLast(stagedCopySuffix.count))
        guard let uuid = UUID(uuidString: stem) else { return false }
        return uuid.uuidString == stem
    }

    /// What the clean-up reads about one entry — about the entry ITSELF, never a symbolic link's target.
    /// `changed` is the file's CHANGE time (`attributeModificationDate`, the inode's ctime), which every copy, move
    /// and attribute change resets — unlike the modification date, which a copy keeps from its source.
    nonisolated struct StagedEntryInfo: Sendable, Equatable {
        var isSymbolicLink: Bool
        var isRegularFile: Bool
        var changed: Date?
    }

    /// The real reader: the entry's own resource values (URL resource values never follow a final symlink).
    nonisolated static func stagedEntryInfo(_ url: URL) -> StagedEntryInfo? {
        guard let v = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey,
                                                        .attributeModificationDateKey]) else { return nil }
        return StagedEntryInfo(isSymbolicLink: v.isSymbolicLink == true, isRegularFile: v.isRegularFile == true,
                               changed: v.attributeModificationDate)
    }

    /// The real remover: `unlink(2)`, which removes one directory entry and can never remove a folder or what's in
    /// it (unlike `FileManager.removeItem`, which would recurse). A symlink would lose only the link itself.
    nonisolated static func unlinkEntry(_ url: URL) throws {
        let result = url.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return unlink(path)
        }
        guard result == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    /// Launch clean-up of the staged copies an app death left in `dir` — killed between a restore's or an
    /// import's copy and its move, the copy stays under its hidden name for good (the orphan sweep reads only
    /// `.m4a`) and never gets `.complete` protection.
    ///
    /// Each one carries a fresh random name, so nothing in the app could ever match it back to its note. It is
    /// normally a duplicate of a recording still in the backup or snapshot it came from; if a restore is killed
    /// mid-replace, one may hold the previous recording, which the restore's safety copy also keeps. So removing it
    /// loses nothing the app could recover.
    ///
    /// DATA SAFETY. The PRIMARY protection is the timing: it runs ONCE per launch, at startup, before any screen
    /// exists — so before any restore or import can be staging. On top of that, it removes ONLY regular files
    /// DIRECTLY inside `dir` whose names are exactly a staged copy's (`isStagedCopyName`) and whose CHANGE time is
    /// before `cutoff` (the launch passes its start; a copy made after it carries a later change time even when its
    /// modification date, kept from the source, is old). Never a recording (`<UUID>.m4a`), never a folder, never a
    /// symbolic link — its target is never followed — never anything in a subfolder; an entry it can't read, or
    /// one with no change time, is kept. A folder that can't be listed, or a failed delete, is logged and skipped —
    /// never thrown, so it never blocks a launch. `entryInfo` and `remove` are injectable for tests. Returns what it
    /// removed.
    @discardableResult
    nonisolated static func sweepStagedCopies(in dir: URL, changedBefore cutoff: Date,
                                              entryInfo: (URL) -> StagedEntryInfo? = stagedEntryInfo,
                                              remove: (URL) throws -> Void = unlinkEntry) -> [URL] {
        let entries: [URL]
        do {
            entries = try FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.isSymbolicLinkKey, .isRegularFileKey,
                                                      .attributeModificationDateKey])
        } catch {
            print("[FitLog] ⚠️ Staged-copy clean-up skipped — couldn't list the VoiceNotes folder: \(error)")
            return []
        }
        var removed: [URL] = []
        for entry in entries where isStagedCopyName(entry.lastPathComponent) {
            guard let info = entryInfo(entry), !info.isSymbolicLink, info.isRegularFile,
                  let changed = info.changed, changed < cutoff else { continue }
            do {
                try remove(entry)
                removed.append(entry)
            } catch {
                print("[FitLog] ⚠️ Staged-copy clean-up couldn't delete \(entry.lastPathComponent): \(error)")
            }
        }
        return removed
    }

    /// Startup orphan sweep: delete any `.m4a` whose filename is referenced by NEITHER a live
    /// `ExerciseNote.audioPath` NOR a live `WorkoutSession.audioPath`. A file is live if it is
    /// owned by either source — union both, or the sweep would delete live session-note audio.
    /// It deletes only when it can be SURE (VN6, amended 2026-10-19) — see the core below. Run ONCE per
    /// launch, at app startup (`AppDelegate`, through `LaunchSweepGate`), before any screen can record. The store is
    /// found as a restore finds it (`RecoveryRecordingsList.storeURL(of:)`): an in-memory store reads as unsure.
    @discardableResult
    /// `dir` and `defaults` are test seams only — production passes neither (the real folder, standard defaults).
    static func sweepOrphans(context: ModelContext, in dir: URL? = nil, defaults: UserDefaults = .standard) -> Int {
        sweepOrphans(in: dir ?? directory(), context: context,
                     storeURL: RecoveryRecordingsList.storeURL(of: context.container.configurations.first),
                     defaults: defaults).removed
    }

    /// The sweep over `dir`, reading the owners from `context` and the recovery state from `defaults` and
    /// the files beside `storeURL` (all injectable for tests).
    @discardableResult
    static func sweepOrphans(in dir: URL, context: ModelContext, storeURL: URL?,
                             defaults: UserDefaults = .standard,
                             now: Date = Date()) -> OrphanSweepOutcome {
        let recovery = recoveryState(storeURL: storeURL, defaults: defaults)
        return sweepOrphans(in: dir,
                            noteAudioPaths: { try context.fetch(FetchDescriptor<ExerciseNote>()).map(\.audioPath) },
                            sessionAudioPaths: { try context.fetch(FetchDescriptor<WorkoutSession>()).map(\.audioPath) },
                            isRecoveryPending: recovery.pending,
                            listedNames: recovery.listed,
                            now: now)
    }

    /// Whether a store recovery is unresolved, so the sweep must delete nothing. TRUE when FitLogApp's
    /// `storeRecoveryOccurred` flag is set (until the user taps OK on "Database Recovery"), OR when any
    /// set-aside store from a recovery has no readable, well-formed recordings list — FitLogApp's
    /// `preserveCorruptStore` renames `<store>`, `<store>-wal` and `<store>-shm` to `<name>.corrupt-<timestamp>`
    /// in the store's own folder, those files hold the owners of every recording made before the failure, and
    /// only the list (`RecoveryRecordingsList`) says which recordings those were. The set-aside files are the
    /// DURABLE signal: the flag clears on OK, they stay until someone removes them. Also TRUE when it can't tell
    /// (no store URL, its folder can't be listed, a set-aside name it doesn't recognise) — on doubt, delete nothing.
    static func recoveryPending(storeURL: URL?, defaults: UserDefaults) -> Bool {
        recoveryState(storeURL: storeURL, defaults: defaults).pending
    }

    /// The recovery state the sweep acts on: `pending` (see `recoveryPending`), and the names on every recovery's
    /// list — never deleted; empty when pending, since then nothing is deleted at all.
    static func recoveryState(storeURL: URL?, defaults: UserDefaults) -> (pending: Bool, listed: Set<String>) {
        if defaults.bool(forKey: UserDefaultsKeys.storeRecoveryOccurred) { return (true, []) }
        guard let listed = RecoveryRecordingsList.check(storeURL: storeURL).listed else { return (true, []) }
        return (false, listed)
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
        var keptListed = 0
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
    /// FAIL-SAFE (DATA SAFETY, operator decisions 2026-10-16 and 2026-10-19) — it deletes only when it can be SURE:
    /// 1. While a store recovery is unresolved (`recoveryPending`: the alert awaits acknowledgement, or a
    ///    set-aside store has no readable list), it deletes nothing: the owners sit in the store set aside.
    /// 2. If EITHER owner read throws, it deletes nothing — a failed read must never stand in for "no
    ///    owners", which would make every live recording look orphaned.
    /// 3. A name on any recovery's list (`listedNames`) is never deleted: its owner may be in a store set aside.
    /// 4. An unowned recording is deleted only if it was last modified within `orphanDeleteWindow` of `now`;
    ///    an older one, an undated one, or one dated in the future is kept, and logged.
    /// A folder that can't be listed is logged and nothing is deleted; a failed delete is logged and not
    /// counted as removed. Each skip returns; the next launch tries again.
    static func sweepOrphans(in dir: URL,
                             noteAudioPaths: () throws -> [String?],
                             sessionAudioPaths: () throws -> [String?],
                             isRecoveryPending: Bool,
                             listedNames: Set<String>,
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
                  + "alert is pending, or a set-aside store has no readable recordings list), so the recordings' "
                  + "owners may be in the store set aside; nothing was deleted.")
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
            guard !listedNames.contains(f.lastPathComponent) else { outcome.keptListed += 1; continue }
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
        if outcome.keptListed > 0 {
            print("[FitLog] Voice-note orphan sweep kept \(outcome.keptListed) unowned recording(s) on a store "
                  + "recovery's list — their owners may be in a store set aside.")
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
