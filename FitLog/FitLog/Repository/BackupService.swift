import Foundation
import SwiftData

// MARK: - Codable transfer structs (parallel to @Model classes)

struct SessionBackup: Codable {
    let id: UUID
    let startedAt: Date
    let finishedAt: Date?
    let dayKey: String
    let status: String
    let lastInteractionAt: Date
    let note: String?
    let bodyweightKg: Double?
    // v4.0 audio (optional + defaulted → 3.0 constructions/decodes stay valid).
    var audioFilename: String? = nil    // "<session.id>.m4a"; nil when audio not included / text-only
    var audioDurationSec: Double? = nil
}

struct SetBackup: Codable {
    let id: UUID
    let sessionID: UUID
    let exerciseID: String
    let variationKey: String
    let attributes: [String: String]
    let externalLoadKg: Double?
    let reps: Int
    let rir: Int?
    let orderIndex: Int
    let setKind: String
    let loggedAt: Date
    // v9 explicit load mode. Optional + defaulted → pre-v9 (3.0/4.0) payloads decode these as nil;
    // on restore an absent loadMode is RESOLVED via `resolveLoadMode` (NOT defaulted). Payload
    // format stays "4.0" (additive optional fields).
    var loadMode: String? = nil
    var stackPosition: Int? = nil
    var bandLabel: String? = nil
}

struct NoteBackup: Codable {
    let id: UUID
    let sessionID: UUID
    let exerciseID: String
    let variationKey: String?   // nil in schema 2.x backups; those notes are skipped on import
    let text: String
    let createdAt: Date
    // v4.0 audio (optional + defaulted → 3.0 constructions/decodes stay valid).
    var audioFilename: String? = nil    // "<note.id>.m4a"; nil when audio not included / text-only
    var audioDurationSec: Double? = nil
}

// v4.0 — new model payloads (all standalone; NOT scoped to finished sessions).

struct BodyweightEntryBackup: Codable {
    let id: UUID
    let weightKg: Double
    let loggedAt: Date
    let note: String?
}

struct RoutineBackup: Codable {
    let id: UUID
    let name: String
    let createdAt: Date
    let sortOrder: Int
}

struct RoutineExerciseBackup: Codable {
    let id: UUID
    let routineID: UUID
    let orderIndex: Int
    let exerciseID: String
    let variationKey: String
}

/// v10 custom exercise. `dimensionsJSON` is the ORDER-PRESERVING encoded `[Dimension]` (round-trips
/// verbatim). `archivedAt` non-nil = archived.
struct CustomExerciseBackup: Codable {
    let id: String
    let name: String
    let dimensionsJSON: String
    let loadType: String
    let loadKind: String
    let defaultIncrementKg: Double
    let defaultRestSeconds: Int
    let createdAt: Date
    let archivedAt: Date?
}

/// v12 — durable agent memory (agent-layer #17). Memory is USER DATA, so unlike `AgentTurn` (a
/// diagnostic log, excluded) it GOES IN the backup. Additive optional array (the `customExercises`
/// precedent); restore inserts these independently (string/UUID id, no relationship).
struct AgentMemoryBackup: Codable {
    let id: UUID
    let text: String
    let createdAt: Date
    let provenance: String
}

/// v4.0 settings whitelist — the ONLY settings a backup carries. Deliberately excludes
/// `lockEnabled`, transient/one-time flags, `lastSelectedExerciseID`, and `hasRequestedHealthAuth`.
struct SettingsBackup: Codable {
    let displayUnit: String?
    let appearance: String?
    let barWeightKg: Double?
}

struct BackupPayload: Codable {
    let schemaVersion: String
    let exportedAt: Date
    let sessions: [SessionBackup]
    let sets: [SetBackup]
    /// Optional so older backups (schema 2.0, no notes key) decode cleanly as nil.
    let notes: [NoteBackup]?
    // v4.0 additions — all optional so 3.0 (and older) files decode cleanly as nil.
    let bodyweightEntries: [BodyweightEntryBackup]?
    let routines: [RoutineBackup]?
    let routineExercises: [RoutineExerciseBackup]?
    let settings: SettingsBackup?
    /// v10 — user-defined exercises. Optional + defaulted + additive (pre-v10 backups decode as nil;
    /// existing call sites omit it). Restore inserts these INDEPENDENTLY of the sets that reference
    /// them (string-id, no relationship — order-independent).
    var customExercises: [CustomExerciseBackup]? = nil
    /// v12 — durable agent memory (agent-layer #17), USER DATA so it is backed up (unlike AgentTurn).
    /// Optional + defaulted + additive (pre-v12 backups decode as nil; existing call sites omit it).
    /// Restore inserts independently, skip-existing by id.
    var memories: [AgentMemoryBackup]? = nil
    /// INFORMATIONAL store schema version at export time (e.g. 8). Additive + OPTIONAL: older
    /// payloads (3.0, or 4.0 predating this field) decode as nil; older code ignores it as an
    /// unknown key. This does NOT bump `schemaVersion` (still "4.0") — no format change occurred.
    /// Restore READS + LOGS it for diagnostics but NEVER gates/branches on it. See docs/decisions.md.
    var storeSchemaVersion: Int? = nil
}

// MARK: - BackupService
//
// **Payload format v4.0** (distinct from the store schema version, currently v8). A 4.0 backup is
// a CONTAINER — a directory holding `payload.json` + an optional `VoiceNotes/` dir of `.m4a` files
// — because JSON alone can't carry the audio binaries. (Folder, not zip: there is no dependency-free
// unzip in Foundation and this build ships zero networking / zero third-party deps; a directory
// round-trips cleanly in tests and shares via the folder-capable share sheet / `.folder` importer.)
//
// Back-compat: `importData(from:)` still reads a single 3.0 `.json` (history only). `export()` returns
// the 4.0 payload JSON (no audio) for the Data path; `exportContainer(...)` writes the full container.
// This build is ADD/MERGE, skip-existing-by-id — NOT replace (that's B2). No networking (that's B3).
struct BackupService {
    let context: ModelContext
    /// From the "Include voice recordings in backup" toggle (default off).
    var includeAudio: Bool = false
    /// App audio directory override — for tests only (avoids polluting the real
    /// `Application Support/VoiceNotes/`, which `VoiceNoteStore.directory()` is not injectable for).
    /// nil in production → the real store directory.
    var audioDirectoryOverride: URL? = nil
    /// Pre-restore snapshot base directory override — for tests only (avoids writing the seatbelt
    /// into the real `Application Support/PreRestoreSnapshots/`). nil in production.
    var preRestoreDirectoryOverride: URL? = nil

    static let currentFormatVersion = "4.0"
    static let payloadFilename = "payload.json"
    static let audioDirName = "VoiceNotes"

    private var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = .prettyPrinted
        return e
    }
    private var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    private func appAudioDirectory() -> URL { audioDirectoryOverride ?? VoiceNoteStore.directory() }

    // MARK: - Export

    /// The 4.0 payload JSON (no audio files — audio needs the container). Kept as the Data path
    /// (share of a plain JSON, and the migration/round-trip tests).
    func export() throws -> Data {
        try encoder.encode(try buildPayload().payload)
    }

    /// Write a 4.0 CONTAINER into `containerURL` (a directory, created if needed): `payload.json`
    /// plus, when `includeAudio`, a `VoiceNotes/` dir with each finished session's/note's `.m4a`.
    @discardableResult
    func exportContainer(to containerURL: URL) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: containerURL, withIntermediateDirectories: true)

        let built = try buildPayload()
        try encoder.encode(built.payload)
            .write(to: containerURL.appendingPathComponent(Self.payloadFilename))

        if includeAudio && !built.audioFilenames.isEmpty {
            let audioDir = containerURL.appendingPathComponent(Self.audioDirName, isDirectory: true)
            try fm.createDirectory(at: audioDir, withIntermediateDirectories: true)
            let srcDir = appAudioDirectory()
            for name in built.audioFilenames where VoiceNoteStore.isValidAudioFilename(name) {
                let src = srcDir.appendingPathComponent(name)
                guard fm.fileExists(atPath: src.path) else { continue }   // missing → skip; text still restores
                try? fm.copyItem(at: src, to: audioDir.appendingPathComponent(name))
            }
        }
        return containerURL
    }

    /// Build the container in a fresh temp directory (for the share sheet). Returns the dir URL.
    /// First sweeps EARLIER export copies (containers + older JSON exports) out of `temporaryDirectory`
    /// — a backstop for a share whose completion never reported (see `TempFileSweeper`). Injectable for tests.
    func exportContainer(temporaryDirectory: URL = FileManager.default.temporaryDirectory) throws -> URL {
        TempFileSweeper.sweep(directory: temporaryDirectory, kinds: TempFileSweeper.exportKinds)
        let stamp = DateFormatter.localDayKey(from: Date())
        let dir = temporaryDirectory
            .appendingPathComponent("fitlog-backup-\(stamp)", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)   // clear a stale same-day container
        return try exportContainer(to: dir)
    }

    /// Assemble the 4.0 payload + the list of audio filenames to bundle (empty when `!includeAudio`).
    private func buildPayload() throws -> (payload: BackupPayload, audioFilenames: [String]) {
        let sessions = try context.fetch(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "finished" }
        ))
        let finishedIDs = Set(sessions.map { $0.id })
        let sets = try context.fetch(FetchDescriptor<WorkoutSet>())
            .filter { finishedIDs.contains($0.sessionID) }
        let notes = try context.fetch(FetchDescriptor<ExerciseNote>())
            .filter { finishedIDs.contains($0.sessionID) }
        // New models are standalone (not finished-scoped). Guarded so a partial-schema test
        // container (without these models) degrades to empty rather than throwing.
        let bwEntries = (try? context.fetch(FetchDescriptor<BodyweightEntry>())) ?? []
        let routines = (try? context.fetch(FetchDescriptor<Routine>())) ?? []
        let routineEx = (try? context.fetch(FetchDescriptor<RoutineExercise>())) ?? []
        let customEx = (try? context.fetch(FetchDescriptor<CustomExercise>())) ?? []
        let memories = (try? context.fetch(FetchDescriptor<AgentMemory>())) ?? []

        var audioFilenames: [String] = []

        let sessionBackups = sessions.map { s -> SessionBackup in
            let audio = (includeAudio ? s.audioPath : nil)
            if let a = audio { audioFilenames.append(a) }
            return SessionBackup(
                id: s.id, startedAt: s.startedAt, finishedAt: s.finishedAt, dayKey: s.dayKey,
                status: s.status, lastInteractionAt: s.lastInteractionAt, note: s.note,
                bodyweightKg: s.bodyweightKg,
                audioFilename: audio, audioDurationSec: (includeAudio ? s.durationSec : nil)
            )
        }
        let noteBackups = notes.map { n -> NoteBackup in
            let audio = (includeAudio ? n.audioPath : nil)
            if let a = audio { audioFilenames.append(a) }
            return NoteBackup(
                id: n.id, sessionID: n.sessionID, exerciseID: n.exerciseID,
                variationKey: n.variationKey, text: n.text, createdAt: n.createdAt,
                audioFilename: audio, audioDurationSec: (includeAudio ? n.durationSec : nil)
            )
        }

        let payload = BackupPayload(
            schemaVersion: Self.currentFormatVersion,
            exportedAt: Date(),
            sessions: sessionBackups,
            sets: sets.map {
                SetBackup(id: $0.id, sessionID: $0.sessionID, exerciseID: $0.exerciseID,
                          variationKey: $0.variationKey, attributes: $0.attributes,
                          externalLoadKg: $0.externalLoadKg, reps: $0.reps, rir: $0.rir,
                          orderIndex: $0.orderIndex, setKind: $0.setKind, loggedAt: $0.loggedAt,
                          loadMode: $0.loadMode, stackPosition: $0.stackPosition, bandLabel: $0.bandLabel)
            },
            notes: noteBackups,
            bodyweightEntries: bwEntries.map {
                BodyweightEntryBackup(id: $0.id, weightKg: $0.weightKg, loggedAt: $0.loggedAt, note: $0.note)
            },
            routines: routines.map {
                RoutineBackup(id: $0.id, name: $0.name, createdAt: $0.createdAt, sortOrder: $0.sortOrder)
            },
            routineExercises: routineEx.map {
                RoutineExerciseBackup(id: $0.id, routineID: $0.routineID, orderIndex: $0.orderIndex,
                                      exerciseID: $0.exerciseID, variationKey: $0.variationKey)
            },
            settings: currentSettings(),
            customExercises: customEx.map {
                CustomExerciseBackup(
                    id: $0.id, name: $0.name, dimensionsJSON: $0.dimensionsJSON,
                    loadType: $0.loadType, loadKind: $0.loadKind,
                    defaultIncrementKg: $0.defaultIncrementKg, defaultRestSeconds: $0.defaultRestSeconds,
                    createdAt: $0.createdAt, archivedAt: $0.archivedAt)
            },
            memories: memories.map {
                AgentMemoryBackup(id: $0.id, text: $0.text, createdAt: $0.createdAt,
                                  provenance: $0.provenance)
            },
            storeSchemaVersion: fitLogStoreSchemaVersion   // informational stamp (see StoreSchemaVersion.swift)
        )
        return (payload, audioFilenames)
    }

    private func currentSettings() -> SettingsBackup {
        let d = UserDefaults.standard
        return SettingsBackup(
            displayUnit: d.string(forKey: UserDefaultsKeys.displayUnit),
            appearance: d.string(forKey: UserDefaultsKeys.appearance),
            barWeightKg: d.object(forKey: UserDefaultsKeys.barWeightKg) as? Double
        )
    }

    // MARK: - Import

    /// Import a backup by URL — auto-detects a 4.0 CONTAINER directory vs. a single `.json` (3.0/4.0
    /// payload-only). Add/merge, skip-existing-by-id.
    func importBackup(at url: URL) throws {
        let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
        if isDir {
            try importContainer(at: url)
        } else {
            try importData(from: Data(contentsOf: url))
        }
    }

    /// Import a 4.0 container directory: apply `payload.json`, then write its `VoiceNotes/` audio.
    func importContainer(at dir: URL) throws {
        let data = try Data(contentsOf: dir.appendingPathComponent(Self.payloadFilename))
        let payload = try decoder.decode(BackupPayload.self, from: data)
        let referenced = try applyPayload(payload)
        importAudioFiles(from: dir.appendingPathComponent(Self.audioDirName, isDirectory: true),
                         referenced: referenced)
    }

    /// Import a single JSON payload (3.0 legacy OR a 4.0 payload without its container → no audio).
    func importData(from data: Data) throws {
        let payload = try decoder.decode(BackupPayload.self, from: data)
        _ = try applyPayload(payload)
    }

    /// Insert all model rows (skip-existing-by-id) + apply the settings whitelist. Returns the set of
    /// VALID audio filenames referenced by NEWLY-inserted owners (for the container to copy).
    @discardableResult
    private func applyPayload(_ payload: BackupPayload) throws -> Set<String> {
        var referencedAudio = Set<String>()

        // v10 custom exercises FIRST — inserted independently of the sets that reference them
        // (string-id, no relationship, so order is not a correctness requirement; done first for
        // clarity). Skip-existing by id; guarded so a partial-schema test container degrades to empty.
        let customBackups = payload.customExercises ?? []
        if !customBackups.isEmpty {
            let existing = Set(((try? context.fetch(FetchDescriptor<CustomExercise>())) ?? []).map { $0.id })
            for c in customBackups where !existing.contains(c.id) {
                context.insert(CustomExercise(
                    id: c.id, name: c.name, dimensionsJSON: c.dimensionsJSON,
                    loadType: c.loadType, loadKind: c.loadKind,
                    defaultIncrementKg: c.defaultIncrementKg, defaultRestSeconds: c.defaultRestSeconds,
                    createdAt: c.createdAt, archivedAt: c.archivedAt))
            }
        }

        // v12 agent memory — USER DATA (unlike AgentTurn), so it restores. Inserted independently
        // (UUID id, no relationship), skip-existing by id; guarded for partial-schema test containers.
        let memoryBackups = payload.memories ?? []
        if !memoryBackups.isEmpty {
            let existing = Set(((try? context.fetch(FetchDescriptor<AgentMemory>())) ?? []).map { $0.id })
            for m in memoryBackups where !existing.contains(m.id) {
                context.insert(AgentMemory(id: m.id, text: m.text, createdAt: m.createdAt,
                                           provenance: m.provenance))
            }
        }

        let existingSessionIDs = Set(try context.fetch(FetchDescriptor<WorkoutSession>()).map { $0.id })
        for s in payload.sessions where !existingSessionIDs.contains(s.id) {
            let audio = validatedAudio(s.audioFilename, s.audioDurationSec)
            context.insert(WorkoutSession(
                id: s.id, startedAt: s.startedAt, finishedAt: s.finishedAt, dayKey: s.dayKey,
                status: s.status, lastInteractionAt: s.lastInteractionAt, note: s.note,
                bodyweightKg: s.bodyweightKg, audioPath: audio.filename, durationSec: audio.duration
            ))
            if let name = audio.filename { referencedAudio.insert(name) }
        }

        let existingSetIDs = Set(try context.fetch(FetchDescriptor<WorkoutSet>()).map { $0.id })
        for s in payload.sets where !existingSetIDs.contains(s.id) {
            // An ABSENT loadMode (any pre-v9 backup) is RESOLVED via the shared `resolveLoadMode`,
            // NOT defaulted — so a restored assisted set comes back as .assisted, never as external
            // with a negative weight. A present loadMode (v9 backup, incl. stack/band) is kept as-is.
            let loadKind = ExerciseCatalog.exercise(id: s.exerciseID)?.loadKind ?? "external"
            let mode = s.loadMode ?? resolveLoadMode(loadKind: loadKind, externalLoadKg: s.externalLoadKg).rawValue
            context.insert(WorkoutSet(
                id: s.id, sessionID: s.sessionID, exerciseID: s.exerciseID, variationKey: s.variationKey,
                attributes: s.attributes, externalLoadKg: s.externalLoadKg, reps: s.reps, rir: s.rir,
                orderIndex: s.orderIndex, setKind: s.setKind, loggedAt: s.loggedAt,
                loadMode: mode, stackPosition: s.stackPosition, bandLabel: s.bandLabel
            ))
        }

        // Older backups (schema 2.x) have no variationKey → skip those notes entirely.
        let existingNoteIDs = Set(try context.fetch(FetchDescriptor<ExerciseNote>()).map { $0.id })
        for n in (payload.notes ?? []) where !existingNoteIDs.contains(n.id) {
            guard let vk = n.variationKey else { continue }
            let audio = validatedAudio(n.audioFilename, n.audioDurationSec)
            context.insert(ExerciseNote(
                id: n.id, sessionID: n.sessionID, exerciseID: n.exerciseID, variationKey: vk,
                text: n.text, createdAt: n.createdAt, audioPath: audio.filename, durationSec: audio.duration
            ))
            if let name = audio.filename { referencedAudio.insert(name) }
        }

        // v4.0 new models — only fetch/insert when the payload carries them (3.0 → nil → skipped).
        let bwBackups = payload.bodyweightEntries ?? []
        if !bwBackups.isEmpty {
            let existing = Set(((try? context.fetch(FetchDescriptor<BodyweightEntry>())) ?? []).map { $0.id })
            for b in bwBackups where !existing.contains(b.id) {
                context.insert(BodyweightEntry(id: b.id, weightKg: b.weightKg, loggedAt: b.loggedAt, note: b.note))
            }
        }
        let routineBackups = payload.routines ?? []
        if !routineBackups.isEmpty {
            let existing = Set(((try? context.fetch(FetchDescriptor<Routine>())) ?? []).map { $0.id })
            for r in routineBackups where !existing.contains(r.id) {
                context.insert(Routine(id: r.id, name: r.name, createdAt: r.createdAt, sortOrder: r.sortOrder))
            }
        }
        let routineExBackups = payload.routineExercises ?? []
        if !routineExBackups.isEmpty {
            let existing = Set(((try? context.fetch(FetchDescriptor<RoutineExercise>())) ?? []).map { $0.id })
            for e in routineExBackups where !existing.contains(e.id) {
                context.insert(RoutineExercise(id: e.id, routineID: e.routineID, orderIndex: e.orderIndex,
                                               exerciseID: e.exerciseID, variationKey: e.variationKey))
            }
        }

        if let settings = payload.settings { applySettings(settings) }

        try context.save()
        return referencedAudio
    }

    /// Accept an audio reference ONLY if it is the exact `<UUID>.m4a` shape (Security review #5 guard).
    /// A malformed/traversing name resolves to (nil, nil) → the note stays text-only (graceful).
    private func validatedAudio(_ filename: String?, _ duration: Double?) -> (filename: String?, duration: Double?) {
        guard let filename, VoiceNoteStore.isValidAudioFilename(filename) else { return (nil, nil) }
        return (filename, duration)
    }

    /// Settings whitelist import = OVERWRITE the present values (add/merge semantics: a backup's
    /// settings replace the current ones for the three whitelisted keys; absent values are left as-is).
    private func applySettings(_ s: SettingsBackup) {
        let d = UserDefaults.standard
        if let v = s.displayUnit { d.set(v, forKey: UserDefaultsKeys.displayUnit) }
        if let v = s.appearance { d.set(v, forKey: UserDefaultsKeys.appearance) }
        if let v = s.barWeightKg { d.set(v, forKey: UserDefaultsKeys.barWeightKg) }
    }

    /// Copy the container's `.m4a` files into the app audio dir + apply `.complete` protection.
    /// Every filename is run through `isValidAudioFilename` (reject traversal/non-UUID); only files
    /// referenced by a newly-inserted owner are written; existing destinations are left untouched.
    private func importAudioFiles(from audioDir: URL, referenced: Set<String>) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: audioDir.path),
              let files = try? fm.contentsOfDirectory(at: audioDir, includingPropertiesForKeys: nil)
        else { return }
        let destDir = appAudioDirectory()
        for file in files where file.pathExtension == "m4a" {
            let name = file.lastPathComponent
            guard VoiceNoteStore.isValidAudioFilename(name) else { continue }   // reject traversal/non-UUID
            guard referenced.contains(name) else { continue }                   // only referenced-by-new-owner
            let dest = destDir.appendingPathComponent(name)
            guard !fm.fileExists(atPath: dest.path) else { continue }           // skip-existing parity
            do {
                try fm.copyItem(at: file, to: dest)
                VoiceNoteStore.setCompleteProtection(at: dest)                  // reuse Build 1 protection
            } catch {
                print("[FitLog] ⚠️ Backup audio import failed for \(name): \(error)")
            }
        }
    }

    // MARK: - Restore-replace (Build B2) — DISTINCT from add/merge import

    /// A restore failure surfaced to the user (LocalizedError → `localizedDescription`).
    enum RestoreError: LocalizedError {
        case notAContainer                 // a single .json (3.0 / payload-only) offered to Restore
        case unsupportedVersion(String)    // a container whose payload isn't 4.0
        case unreadableContainer           // payload.json missing / undecodable
        case seatbeltFailed(Error)         // the pre-restore safety export failed → aborted, no clear
        case noSnapshot                    // undo requested but no pre-restore snapshot exists (race guard)

        var errorDescription: String? {
            switch self {
            case .notAContainer:
                return "This looks like an older single-file backup. Full restore needs a 4.0 backup "
                    + "folder — use Import to merge its history instead. Your current data was not changed."
            case .unsupportedVersion(let v):
                let major = Int(v.split(separator: ".").first ?? "") ?? 0
                if (1...3).contains(major) {
                    return "This backup (format \(v)) predates full restore. Use Import to merge its "
                        + "history instead. Your current data was not changed."
                }
                return "This backup format (\(v)) isn't supported for restore. Your current data was not changed."
            case .unreadableContainer:
                return "This backup couldn't be read — it may be incomplete or corrupted. "
                    + "Your current data was not changed."
            case .seatbeltFailed:
                return "Couldn't create a safety backup of your current data, so the restore was "
                    + "cancelled. Nothing was changed."
            case .noSnapshot:
                return "There's no pre-restore backup to restore from. Your current data was not changed."
            }
        }
    }

    /// The persistent directory pre-restore snapshots are written to (survives relaunch; NOT tmp).
    static func preRestoreSnapshotsDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("PreRestoreSnapshots", isDirectory: true)
    }

    /// All pre-restore snapshots as `(timestamp, url)`, unsorted. READ-ONLY — enumerates
    /// `PreRestoreSnapshots/` and parses the `pre-restore-<unixTimestamp>` folder names (non-matching
    /// entries ignored); no mutation, does NOT create the directory. Shared by the timestamp reader,
    /// the undo's most-recent-URL lookup, and the pruner so all three see the same set.
    private func preRestoreSnapshots() -> [(timestamp: TimeInterval, url: URL)] {
        let base = preRestoreDirectoryOverride ?? Self.preRestoreSnapshotsDirectory()
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: base, includingPropertiesForKeys: nil) else { return [] }
        let prefix = "pre-restore-"
        return entries.compactMap { url -> (TimeInterval, URL)? in
            let name = url.lastPathComponent
            guard name.hasPrefix(prefix), let ts = TimeInterval(name.dropFirst(prefix.count)) else { return nil }
            return (ts, url)
        }
    }

    /// Timestamp of the MOST RECENT pre-restore snapshot, or nil if none exists yet. Surfaced in
    /// Settings so the seatbelt is confirmable on device (the app container isn't user-browsable).
    func latestPreRestoreSnapshotDate() -> Date? {
        guard let latest = preRestoreSnapshots().map(\.timestamp).max() else { return nil }
        return Date(timeIntervalSince1970: latest)
    }

    /// URL of the MOST RECENT pre-restore snapshot container, or nil if none. The undo source (U2 —
    /// most-recent only; older snapshots are never offered and are pruned once superseded).
    func latestPreRestoreSnapshotURL() -> URL? {
        preRestoreSnapshots().max(by: { $0.timestamp < $1.timestamp })?.url
    }

    /// UNDO (U1–U7): restore from the MOST-RECENT pre-restore snapshot — the safety net B2.1 only
    /// displayed. Reuses `restoreReplace` VERBATIM (U4): it writes its OWN pre-restore seatbelt FIRST
    /// (so the user can undo the undo), validates-before-clear, then rebuilds (audio included). ONLY
    /// after `restoreReplace` returns successfully — i.e. the new seatbelt is confirmed written — are
    /// strictly-older snapshots pruned (U3), so the current recovery path is never deleted and there is
    /// never a zero-snapshot window. Throws `RestoreError.noSnapshot` if none exists (UI keeps the row
    /// non-tappable; this guards the read→tap race). Returns the NEW seatbelt URL. See docs/decisions.md.
    @discardableResult
    func restoreFromLatestPreRestoreSnapshot() throws -> URL {
        guard let snapshot = latestPreRestoreSnapshotURL() else { throw RestoreError.noSnapshot }
        let newSeatbelt = try restoreReplace(from: snapshot)   // writes a NEW snapshot before clearing
        pruneOldPreRestoreSnapshots(keepLatest: 1)             // prune ONLY after the newer one exists
        return newSeatbelt
    }

    /// Prune STRICTLY-OLDER pre-restore snapshots, keeping the `keepLatest` most-recent. A DELIBERATE
    /// revision of B2's "never hard-delete a snapshot" stance (see docs/decisions.md): superseded
    /// older snapshots may be pruned, but the CURRENT recovery path (the newest) is NEVER deleted.
    /// MUST be called only AFTER a newer snapshot is confirmed written (e.g. after `restoreReplace`
    /// returns) so there is never a zero-snapshot window. A failed removal is logged, not fatal (the
    /// snapshot simply lingers — safe). Returns how many were pruned.
    @discardableResult
    func pruneOldPreRestoreSnapshots(keepLatest: Int = 1) -> Int {
        let keep = max(keepLatest, 1)                          // never prune down to zero
        let newestFirst = preRestoreSnapshots().sorted { $0.timestamp > $1.timestamp }
        guard newestFirst.count > keep else { return 0 }
        var pruned = 0
        for snap in newestFirst.dropFirst(keep) {
            do { try FileManager.default.removeItem(at: snap.url); pruned += 1 }
            catch { print("[FitLog] ⚠️ pre-restore snapshot prune failed for \(snap.url.lastPathComponent): \(error)") }
        }
        return pruned
    }

    /// RESTORE-REPLACE from a 4.0 container: clear ALL data and rebuild from the backup ("new phone
    /// = my app back"). Distinct from add/merge `importBackup`. ORDERING (validate-before-clear):
    ///   1. Refuse anything that isn't a 4.0 container — a 3.0/`.json` source routes the user to Import.
    ///   2. Parse + version-check the payload FULLY *before any mutation* → a bad/old container is
    ///      rejected while the store is still intact (no half-wipe).
    ///   3. SEATBELT: auto-export the current store to a pre-restore snapshot FIRST. If that fails,
    ///      ABORT (nothing cleared). No seatbelt → no restore.
    ///   4. Clear all 6 tables + the audio dir (explicit, no cascade), then repopulate from the
    ///      validated payload (+ container audio, filename-guarded, `.complete`).
    /// Returns the seatbelt snapshot URL (never hard-deleted here — the recovery path).
    @discardableResult
    func restoreReplace(from source: URL) throws -> URL {
        // 1. Must be a container directory, not a single file.
        let isDir = (try? source.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
        guard isDir else { throw RestoreError.notAContainer }

        // 2. Validate the payload BEFORE touching the store.
        let payloadURL = source.appendingPathComponent(Self.payloadFilename)
        guard let data = try? Data(contentsOf: payloadURL),
              let payload = try? decoder.decode(BackupPayload.self, from: data)
        else { throw RestoreError.unreadableContainer }
        guard payload.schemaVersion == Self.currentFormatVersion else {
            throw RestoreError.unsupportedVersion(payload.schemaVersion)
        }
        // Read + LOG the informational store-schema stamp. Diagnostics only — NEVER gate/branch/fail
        // on it (a future value or a nil is fine; the payload FORMAT check above is the only gate).
        print("[FitLog] ℹ️ Restore: backup store schema "
            + "v\(payload.storeSchemaVersion.map(String.init) ?? "unknown") "
            + "(current v\(fitLogStoreSchemaVersion), payload format \(payload.schemaVersion))")

        // 3. SEATBELT — snapshot the current store first; abort on failure (store untouched).
        let snapshot: URL
        do { snapshot = try writePreRestoreSnapshot() }
        catch { throw RestoreError.seatbeltFailed(error) }

        // 4. Clear, then repopulate from the already-validated payload.
        try clearAllData()
        let referenced = try applyPayload(payload)   // store empty → inserts everything
        importAudioFiles(from: source.appendingPathComponent(Self.audioDirName, isDirectory: true),
                         referenced: referenced)
        return snapshot
    }

    /// Export the CURRENT store to a fresh, timestamped, audio-inclusive snapshot under
    /// `PreRestoreSnapshots/` (a COMPLETE snapshot so recovery is total). Never deleted by restore.
    private func writePreRestoreSnapshot() throws -> URL {
        let base = preRestoreDirectoryOverride ?? Self.preRestoreSnapshotsDirectory()
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let snap = base.appendingPathComponent("pre-restore-\(Int(Date().timeIntervalSince1970))",
                                               isDirectory: true)
        var seatbelt = self
        seatbelt.includeAudio = true                 // full snapshot regardless of the export toggle
        return try seatbelt.exportContainer(to: snap)
    }

    /// Explicitly delete all rows of every model (no cascade — mirrors `deleteSession`/`deleteVariation`)
    /// and wipe the audio dir of `.m4a` (the backup's audio replaces it). Restore's OWN clear path —
    /// it does NOT change the shared delete/sweep funnels.
    private func clearAllData() throws {
        try context.fetch(FetchDescriptor<WorkoutSet>()).forEach { context.delete($0) }
        try context.fetch(FetchDescriptor<ExerciseNote>()).forEach { context.delete($0) }
        try context.fetch(FetchDescriptor<WorkoutSession>()).forEach { context.delete($0) }
        // New models — guarded for partial-schema parity with export/apply.
        ((try? context.fetch(FetchDescriptor<RoutineExercise>())) ?? []).forEach { context.delete($0) }
        ((try? context.fetch(FetchDescriptor<Routine>())) ?? []).forEach { context.delete($0) }
        ((try? context.fetch(FetchDescriptor<BodyweightEntry>())) ?? []).forEach { context.delete($0) }
        ((try? context.fetch(FetchDescriptor<CustomExercise>())) ?? []).forEach { context.delete($0) }
        // v12 agent memory is USER DATA and IS restored, so restore's clear must also drop it (a stale
        // pre-restore memory must not survive a replace). AgentTurn is NOT cleared here — it is excluded
        // from backup (diagnostics), so restore leaves the turn log alone.
        ((try? context.fetch(FetchDescriptor<AgentMemory>())) ?? []).forEach { context.delete($0) }
        try context.save()

        let audioDir = appAudioDirectory()
        if let files = try? FileManager.default.contentsOfDirectory(at: audioDir, includingPropertiesForKeys: nil) {
            for f in files where f.pathExtension == "m4a" { try? FileManager.default.removeItem(at: f) }
        }
    }
}
