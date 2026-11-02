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
    // v14 — the routine's weekdays (`Routine.weekdayMask`). Optional + defaulted → an older payload decodes nil and
    // restores the routine with no weekdays. Payload format stays "4.0" (an additive optional field).
    var weekdayMask: Int? = nil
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

// MARK: - SnapshotLocation

/// Where pre-restore safety copies live, TOGETHER with the untrusted list that belongs to that folder ((ga)): one value,
/// so a folder is never read, pruned or marked against another folder's list. The list is keyed by folder NAME
/// (`BackupService.untrustedSnapshotsKey`), so pruning the REAL list against a temp folder would drop real untrusted
/// names and trust those safety copies again. The real list (`.standard`) goes only with the real folder, and the real
/// folder only with the real list — the initializer refuses any other pairing. Production uses `.real` only.
struct SnapshotLocation {
    /// The folder the `pre-restore-<ts>` safety copies are written to and read from.
    let folder: URL
    /// The defaults holding this folder's untrusted list.
    let defaults: UserDefaults

    /// The app's own safety copies (`Application Support/PreRestoreSnapshots/`) and their list in `.standard`.
    static var real: SnapshotLocation {
        SnapshotLocation(folder: BackupService.preRestoreSnapshotsDirectory(), defaults: .standard)
    }

    /// A test passes a temp folder with its own suite. Stops the process if the real list is paired with another
    /// folder, or the real folder with another list (`.real` always passes).
    init(folder: URL, defaults: UserDefaults) {
        let isRealFolder = folder.standardizedFileURL.path
            == BackupService.preRestoreSnapshotsDirectory().standardizedFileURL.path
        precondition(isRealFolder == (defaults === UserDefaults.standard),
                     "The real untrusted list belongs to the real safety-copy folder only, and that folder to it only.")
        self.folder = folder
        self.defaults = defaults
    }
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
    /// Where the pre-restore safety copies and their untrusted list live — ONE value ((ga), `SnapshotLocation`). A TEST
    /// SEAM: a test passes a temp folder with its own suite, so it never writes the seatbelt into the real
    /// `Application Support/PreRestoreSnapshots/` nor touches the real list. Production → `.real`.
    var snapshotLocation: SnapshotLocation = .real
    /// Where the backed-up settings (`currentSettings` / `applySettings`) are read and written — a TEST SEAM ((ga)), the
    /// `VoiceNoteStore.sweepOrphans(defaults:)` pattern: unit tests run inside the app, so `.standard` is the app's own
    /// settings — on a phone, the user's. A test passes its own suite. Production passes nothing → `.standard`.
    var defaults: UserDefaults = .standard
    /// The store file beside which a restore looks for a store recovery's set-aside stores and their recordings
    /// lists (`RecoveryRecordingsList`, (dm)) — for tests only. nil in production → the container's own store.
    var storeURLOverride: URL? = nil
    /// TEST SEAM — reads the recovery check for a store URL, so a test can count the reads or supply the answer. nil in
    /// production → `RecoveryRecordingsList.check(storeURL:)`.
    var recoveryCheckReader: ((_ storeURL: URL?) -> RecoveryRecordingsList.Check)? = nil

    /// Which part of the code a fetch belongs to — so a test can fail ONE model's fetch in ONE step.
    enum FetchStep { case preflight, payload, clear, apply }
    /// TEST SEAM — fetch failure, injected rather than forced out of SwiftData (the `CoachDataModel`
    /// `erase` pattern). Asked before every model fetch BackupService makes; a non-nil error is thrown in
    /// place of that fetch. nil in production.
    var fetchFault: ((_ model: any PersistentModel.Type, _ step: FetchStep) -> Error?)? = nil
    /// TEST SEAM — the restore's or the import's ONE save failing (same pattern): asked just before that save;
    /// a non-nil error is thrown in its place. A real SwiftData save error can't be forced in a test. nil in
    /// production.
    var saveFault: (() -> Error?)? = nil
    /// The safety copy's own file steps ((du)) — a failed restore moving its copy aside, deleting it in place, and a
    /// saved restore giving its copy the trusted name.
    enum SafetyCopyStep { case moveAside, deleteInPlace, trust }
    /// TEST SEAM — one of those steps failing (same pattern): asked just before it; a non-nil error is thrown in its
    /// place. A real rename or delete failure can't be forced alone (a read-only folder fails every step). nil in
    /// production.
    var safetyCopyFault: ((_ step: SafetyCopyStep) -> Error?)? = nil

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

    /// Every row of `T`. `strict` → a failed fetch throws. Not strict → a failed fetch reads as no rows:
    /// export's partial-schema leniency (test containers without the newer models), which the restore and
    /// import paths never use.
    private func fetchAll<T: PersistentModel>(_ descriptor: FetchDescriptor<T> = FetchDescriptor<T>(),
                                              step: FetchStep, strict: Bool) throws -> [T] {
        func fetch() throws -> [T] {
            if let fault = fetchFault?(T.self, step) { throw fault }
            return try context.fetch(descriptor)
        }
        return strict ? try fetch() : ((try? fetch()) ?? [])
    }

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
        try writeContainer(to: containerURL, strict: false)
    }

    /// `strict` (the pre-restore safety copy only) → a failed fetch or a failed audio copy throws, so the
    /// snapshot never silently misses data the restore is about to delete. Not strict (export, iCloud) →
    /// a newer model that can't be fetched exports as empty, and an audio copy that fails is skipped.
    private func writeContainer(to containerURL: URL, strict: Bool) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: containerURL, withIntermediateDirectories: true)

        let built = try buildPayload(strict: strict)
        try encoder.encode(built.payload)
            .write(to: containerURL.appendingPathComponent(Self.payloadFilename))

        if includeAudio && !built.audioFilenames.isEmpty {
            let audioDir = containerURL.appendingPathComponent(Self.audioDirName, isDirectory: true)
            try fm.createDirectory(at: audioDir, withIntermediateDirectories: true)
            let srcDir = appAudioDirectory()
            for name in built.audioFilenames where VoiceNoteStore.isValidAudioFilename(name) {
                let src = srcDir.appendingPathComponent(name)
                guard fm.fileExists(atPath: src.path) else { continue }   // missing → skip; text still restores
                let dest = audioDir.appendingPathComponent(name)
                if strict { try fm.copyItem(at: src, to: dest) } else { try? fm.copyItem(at: src, to: dest) }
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
    private func buildPayload(strict: Bool = false) throws -> (payload: BackupPayload, audioFilenames: [String]) {
        let sessions = try fetchAll(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "finished" }
        ), step: .payload, strict: true)
        let finishedIDs = Set(sessions.map { $0.id })
        let sets = try fetchAll(FetchDescriptor<WorkoutSet>(), step: .payload, strict: true)
            .filter { finishedIDs.contains($0.sessionID) }
        let notes = try fetchAll(FetchDescriptor<ExerciseNote>(), step: .payload, strict: true)
            .filter { finishedIDs.contains($0.sessionID) }
        // New models are standalone (not finished-scoped). Not strict → a partial-schema test container
        // (without these models) degrades to empty. The safety copy is strict: a failed fetch throws.
        let bwEntries = try fetchAll(FetchDescriptor<BodyweightEntry>(), step: .payload, strict: strict)
        let routines = try fetchAll(FetchDescriptor<Routine>(), step: .payload, strict: strict)
        let routineEx = try fetchAll(FetchDescriptor<RoutineExercise>(), step: .payload, strict: strict)
        let customEx = try fetchAll(FetchDescriptor<CustomExercise>(), step: .payload, strict: strict)
        let memories = try fetchAll(FetchDescriptor<AgentMemory>(), step: .payload, strict: strict)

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
                RoutineBackup(id: $0.id, name: $0.name, createdAt: $0.createdAt, sortOrder: $0.sortOrder,
                              weekdayMask: $0.weekdayMask)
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
        let d = defaults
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

    /// Import a 4.0 container directory: apply `payload.json` (ONE save, all or nothing), then — only after
    /// that save — write its `VoiceNotes/` audio, then the settings.
    func importContainer(at dir: URL) throws {
        let data = try Data(contentsOf: dir.appendingPathComponent(Self.payloadFilename))
        let payload = try decoder.decode(BackupPayload.self, from: data)
        let referenced = try applyPayload(payload)
        importAudioFiles(from: dir.appendingPathComponent(Self.audioDirName, isDirectory: true),
                         referenced: referenced)
        if let settings = payload.settings { applySettings(settings) }
    }

    /// Import a single JSON payload (3.0 legacy OR a 4.0 payload without its container → no audio): the rows
    /// (ONE save, all or nothing), then — only after that save — the settings.
    func importData(from data: Data) throws {
        let payload = try decoder.decode(BackupPayload.self, from: data)
        _ = try applyPayload(payload)
        if let settings = payload.settings { applySettings(settings) }
    }

    /// An import failure surfaced to the user (LocalizedError → `localizedDescription`, shown by Settings'
    /// "Import Failed" alert). Only a failure that was ROLLED BACK is wrapped, so "Nothing was changed." is
    /// always true: nothing else in the import throws once its one save has succeeded. A payload that can't be
    /// read or decoded throws before anything is touched, with its own system message, unwrapped.
    enum ImportError: LocalizedError {
        case applyFailed(Error)            // the rows or their one save threw → rolled back, nothing changed

        var errorDescription: String? {
            switch self {
            case .applyFailed:
                return "The backup couldn't be imported. Nothing was changed."
            }
        }
    }

    /// IMPORT (add/merge) — ALL OR NOTHING (DATA SAFETY, operator decisions 2026-10-17, the restore's pattern):
    /// insert the model rows (skip-existing-by-id, every "existing" fetch strict — a failed one throws, never
    /// reads as "none exists", which would duplicate rows or overwrite a custom exercise), then ONE save. On ANY
    /// throw, `context.rollback()` drops the pending inserts — so the main context's autosave can't commit them
    /// later — the raw error is logged, and `ImportError.applyFailed` is thrown. The rollback covers the WHOLE
    /// main context, so it also drops any other unsaved edit (rare — FitLog saves almost everything at once;
    /// operator decision 2026-10-18, the restore's and the deletes' choice); "Nothing was changed." refers to
    /// the backup's data. The caller changes the audio and the settings only after this returns. Returns the
    /// VALID audio filenames referenced by NEWLY-inserted owners (for the container to copy).
    @discardableResult
    private func applyPayload(_ payload: BackupPayload) throws -> Set<String> {
        do {
            let referencedAudio = try insertPayload(payload)
            if let fault = saveFault?() { throw fault }
            try context.save()
            return referencedAudio
        } catch {
            context.rollback()   // drop the pending inserts, so autosave can't commit them
            print("[FitLog] ⚠️ Import failed and was rolled back: \(error)")
            throw ImportError.applyFailed(error)
        }
    }

    /// Insert all model rows, skip-existing-by-id — NO save and NO settings (the caller does both). Every
    /// fetch is strict (restore and import alike): a failed one throws. Returns the VALID audio filenames
    /// referenced by the new owners.
    private func insertPayload(_ payload: BackupPayload) throws -> Set<String> {
        var referencedAudio = Set<String>()

        // v10 custom exercises FIRST — inserted independently of the sets that reference them
        // (string-id, no relationship, so order is not a correctness requirement; done first for
        // clarity). Skip-existing by id.
        let customBackups = payload.customExercises ?? []
        if !customBackups.isEmpty {
            let existing = Set(try fetchAll(FetchDescriptor<CustomExercise>(), step: .apply, strict: true).map { $0.id })
            for c in customBackups where !existing.contains(c.id) {
                context.insert(CustomExercise(
                    id: c.id, name: c.name, dimensionsJSON: c.dimensionsJSON,
                    loadType: c.loadType, loadKind: c.loadKind,
                    defaultIncrementKg: c.defaultIncrementKg, defaultRestSeconds: c.defaultRestSeconds,
                    createdAt: c.createdAt, archivedAt: c.archivedAt))
            }
        }

        // v12 agent memory — USER DATA (unlike AgentTurn), so it restores. Inserted independently
        // (UUID id, no relationship), skip-existing by id.
        let memoryBackups = payload.memories ?? []
        if !memoryBackups.isEmpty {
            let existing = Set(try fetchAll(FetchDescriptor<AgentMemory>(), step: .apply, strict: true).map { $0.id })
            for m in memoryBackups where !existing.contains(m.id) {
                context.insert(AgentMemory(id: m.id, text: m.text, createdAt: m.createdAt,
                                           provenance: m.provenance))
            }
        }

        let existingSessionIDs = Set(try fetchAll(FetchDescriptor<WorkoutSession>(), step: .apply, strict: true).map { $0.id })
        for s in payload.sessions where !existingSessionIDs.contains(s.id) {
            let audio = validatedAudio(s.audioFilename, s.audioDurationSec)
            context.insert(WorkoutSession(
                id: s.id, startedAt: s.startedAt, finishedAt: s.finishedAt, dayKey: s.dayKey,
                status: s.status, lastInteractionAt: s.lastInteractionAt, note: s.note,
                bodyweightKg: s.bodyweightKg, audioPath: audio.filename, durationSec: audio.duration
            ))
            if let name = audio.filename { referencedAudio.insert(name) }
        }

        let existingSetIDs = Set(try fetchAll(FetchDescriptor<WorkoutSet>(), step: .apply, strict: true).map { $0.id })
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
        let existingNoteIDs = Set(try fetchAll(FetchDescriptor<ExerciseNote>(), step: .apply, strict: true).map { $0.id })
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
            let existing = Set(try fetchAll(FetchDescriptor<BodyweightEntry>(), step: .apply, strict: true).map { $0.id })
            for b in bwBackups where !existing.contains(b.id) {
                context.insert(BodyweightEntry(id: b.id, weightKg: b.weightKg, loggedAt: b.loggedAt, note: b.note))
            }
        }
        let routineBackups = payload.routines ?? []
        if !routineBackups.isEmpty {
            let existing = Set(try fetchAll(FetchDescriptor<Routine>(), step: .apply, strict: true).map { $0.id })
            // A routine already on the device is skipped whole, so an import keeps the device's weekdays. The mask
            // goes through `storedMask`, so a 0 or a stray bit in the file never lands in the store.
            for r in routineBackups where !existing.contains(r.id) {
                let mask = RoutineWeekdays.storedMask(RoutineWeekdays.weekdays(fromMask: r.weekdayMask))
                context.insert(Routine(id: r.id, name: r.name, createdAt: r.createdAt, sortOrder: r.sortOrder,
                                       weekdayMask: mask))
            }
        }
        let routineExBackups = payload.routineExercises ?? []
        if !routineExBackups.isEmpty {
            let existing = Set(try fetchAll(FetchDescriptor<RoutineExercise>(), step: .apply, strict: true).map { $0.id })
            for e in routineExBackups where !existing.contains(e.id) {
                context.insert(RoutineExercise(id: e.id, routineID: e.routineID, orderIndex: e.orderIndex,
                                               exerciseID: e.exerciseID, variationKey: e.variationKey))
            }
        }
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
        let d = defaults
        if let v = s.displayUnit { d.set(v, forKey: UserDefaultsKeys.displayUnit) }
        if let v = s.appearance { d.set(v, forKey: UserDefaultsKeys.appearance) }
        if let v = s.barWeightKg { d.set(v, forKey: UserDefaultsKeys.barWeightKg) }
    }

    /// Where `importAudioFiles` stages one backup recording: a fresh hidden name in `destDir`, THE staging name
    /// (`VoiceNoteStore.stagedCopyName()`), which the launch staged-copy clean-up matches exactly.
    static func stagedCopyURL(in destDir: URL) -> URL {
        destDir.appendingPathComponent(VoiceNoteStore.stagedCopyName())
    }

    /// Copy the container's `.m4a` files into the app audio dir + apply `.complete` protection — called by
    /// import and restore only AFTER their store save. Every filename is run through `isValidAudioFilename`
    /// (reject traversal/non-UUID), and only a REGULAR file is taken — a symbolic link (or anything else) is
    /// skipped and logged; only files referenced by a newly-inserted owner are written. Each copy is written
    /// under a hidden temporary name in the SAME folder, then put in place in ONE step (then `.complete`), so
    /// a copy that fails never leaves a part-written file under a recording's name.
    /// - `replaceExisting: false` (import): placed by `FileManager.moveItem`, which REFUSES an existing
    ///   destination — so an existing recording is never overwritten, even one that appeared after the rows
    ///   were saved; "already exists" is a skip (skip-existing), not a failure.
    /// - `replaceExisting: true` (restore): the shared `VoiceNoteStore.placeRecording` — `replaceItemAt` over a
    ///   same-name file, a move otherwise — so a copy that fails leaves the old recording where it was. EXCEPT
    ///   (VN4, amended 2026-10-19): a name on any store recovery's list, or ANY name while `recovery` is unsure, is
    ///   placed import-style — `moveItem`, which refuses an existing file — so the device's recording is never
    ///   replaced; its owner may be in a store set aside, and the safety copy doesn't hold it. "Already exists" is
    ///   then a skip: the device's recording stays.
    private func importAudioFiles(from audioDir: URL, referenced: Set<String>, replaceExisting: Bool = false,
                                  recovery: RecoveryRecordingsList.Check = .unsure) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: audioDir.path),
              let files = try? fm.contentsOfDirectory(at: audioDir, includingPropertiesForKeys: nil)
        else { return }
        let destDir = appAudioDirectory()
        for file in files where file.pathExtension == "m4a" {
            let name = file.lastPathComponent
            guard VoiceNoteStore.isValidAudioFilename(name) else { continue }   // reject traversal/non-UUID
            guard referenced.contains(name) else { continue }                   // only referenced-by-new-owner
            // attributesOfItem does not follow a link, so a symlinked entry reads as .typeSymbolicLink.
            let type = (try? fm.attributesOfItem(atPath: file.path))?[.type] as? FileAttributeType
            guard type == .typeRegular else {
                print("[FitLog] ⚠️ Backup audio skipped — \(name) is not a regular file (\(type?.rawValue ?? "unreadable"))")
                continue
            }
            let dest = destDir.appendingPathComponent(name)
            let staged = Self.stagedCopyURL(in: destDir)
            // A restore replaces only a name no recovery lists, and only while every recovery is accounted for.
            let replace = replaceExisting && recovery.listed.map { !$0.contains(name) } == true
            do {
                try fm.copyItem(at: file, to: staged)
                if replace {
                    try VoiceNoteStore.placeRecording(from: staged, at: dest)   // one step; never deletes dest first
                } else {
                    // Import NEVER overwrites: `moveItem` refuses an existing destination, so a recording
                    // already there — even one that appeared a moment ago — is kept, and the backup's copy
                    // skipped. That refusal IS the skip-existing check (no separate look-before).
                    try fm.moveItem(at: staged, to: dest)
                    VoiceNoteStore.setCompleteProtection(at: dest)
                }
            } catch let error as CocoaError where !replace && error.code == .fileWriteFileExists {
                // A recording with this name is already on the device — skip-existing, not a failure (import; or a
                // restore's listed or unsure name, whose device recording is kept).
                if replaceExisting {
                    print("[FitLog] ⚠️ Restore kept the device's \(name) — a store recovery lists it, or a recovery "
                          + "can't be accounted for — so the backup's copy was not put in its place.")
                }
                if fm.fileExists(atPath: staged.path) { try? fm.removeItem(at: staged) }
            } catch {
                print(replaceExisting
                      ? "[FitLog] ⚠️ Restore audio import failed for \(name) — any old copy kept: \(error)"
                      : "[FitLog] ⚠️ Backup audio import failed for \(name): \(error)")
                if fm.fileExists(atPath: staged.path) { try? fm.removeItem(at: staged) }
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
        case applyFailed(Error)            // the clear + apply threw → rolled back, nothing changed
        case workoutInProgress             // a workout is in progress → refused before anything happens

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
            case .applyFailed:
                return "The backup couldn't be applied. Nothing was changed."
            case .workoutInProgress:
                return "Finish or discard your current workout before restoring a backup."
            }
        }
    }

    /// The persistent directory pre-restore snapshots are written to (survives relaunch; NOT tmp).
    static func preRestoreSnapshotsDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("PreRestoreSnapshots", isDirectory: true)
    }

    /// All TRUSTED pre-restore snapshots as `(timestamp, url)`, unsorted. READ-ONLY — enumerates
    /// `PreRestoreSnapshots/` and parses the `pre-restore-<unixTimestamp>` folder names (non-matching
    /// entries ignored); no mutation, does NOT create the directory. Shared by the timestamp reader,
    /// the undo's most-recent-URL lookup, and the pruner so all three see the same set. Trust is by NAME ((du)): a
    /// copy gets `pre-restore-<ts>` only once its restore's save succeeded, so an `incomplete-…` or `pending-…` copy
    /// is never seen. A folder named in the OLD untrusted list (written before (du) by a failed restore whose copy
    /// couldn't be removed) is skipped by all three too.
    private func preRestoreSnapshots() -> [(timestamp: TimeInterval, url: URL)] {
        let base = snapshotLocation.folder
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: base, includingPropertiesForKeys: nil) else { return [] }
        let prefix = Self.trustedSnapshotPrefix
        let untrusted = Self.untrustedSnapshotNames(in: snapshotLocation.defaults)
        return entries.compactMap { url -> (TimeInterval, URL)? in
            let name = url.lastPathComponent
            guard name.hasPrefix(prefix), let ts = TimeInterval(name.dropFirst(prefix.count)),
                  !untrusted.contains(name) else { return nil }
            return (ts, url)
        }
    }

    /// UserDefaults key: names of `pre-restore-<ts>` folders that must never be trusted — a failed
    /// restore's own safety copy (TODAY's data) that could be neither renamed aside nor deleted. Keyed by
    /// folder NAME, not path, because an app's container path can change across updates. THE OLD LIST ((du)): no code
    /// writes a new name to it any more — a failed restore's copy is untrusted by its `pending-…` name — but it is
    /// still READ, so every name on it stays untrusted, and pruned only of names whose folders are gone, until none
    /// is left. Never just drop the key: a listed copy would be trusted again.
    static let untrustedSnapshotsKey = "untrustedPreRestoreSnapshots"

    private static func untrustedSnapshotNames(in defaults: UserDefaults) -> Set<String> {
        Set(defaults.stringArray(forKey: untrustedSnapshotsKey) ?? [])
    }

    private static func setUntrustedSnapshotNames(_ names: Set<String>, in defaults: UserDefaults) {
        if names.isEmpty { defaults.removeObject(forKey: untrustedSnapshotsKey) }
        else { defaults.set(names.sorted(), forKey: untrustedSnapshotsKey) }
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
        // Prune ONLY after the newer one exists AS TRUSTED ((du)): if the saved restore couldn't give its copy the
        // trusted name, that copy is kept, untrusted, so the newest trusted one is the copy just restored from —
        // nothing is pruned.
        guard newSeatbelt.lastPathComponent.hasPrefix(Self.trustedSnapshotPrefix) else { return newSeatbelt }
        // The copy the Undo just wrote is never pruned, whatever the sort order ((du)).
        pruneOldPreRestoreSnapshots(keepLatest: 1, protecting: newSeatbelt)
        return newSeatbelt
    }

    /// Prune STRICTLY-OLDER pre-restore snapshots, keeping the `keepLatest` most-recent. A DELIBERATE
    /// revision of B2's "never hard-delete a snapshot" stance (see docs/decisions.md): superseded
    /// older snapshots may be pruned, but the CURRENT recovery path (the newest) is NEVER deleted.
    /// MUST be called only AFTER a newer snapshot is confirmed written (e.g. after `restoreReplace`
    /// returns) so there is never a zero-snapshot window. `protecting` — the copy the Undo just wrote — is NEVER
    /// deleted either, whatever the sort order ((du)): its name sorts as the newest (`trustSafetyCopy`), and this holds
    /// even if it somehow didn't. A failed removal is logged, not fatal (the snapshot simply lingers — safe). Returns
    /// how many were pruned.
    @discardableResult
    func pruneOldPreRestoreSnapshots(keepLatest: Int = 1, protecting: URL? = nil) -> Int {
        let keep = max(keepLatest, 1)                          // never prune down to zero
        let newestFirst = preRestoreSnapshots().sorted { $0.timestamp > $1.timestamp }
        guard newestFirst.count > keep else { return 0 }
        var pruned = 0
        for snap in newestFirst.dropFirst(keep) where snap.url.lastPathComponent != protecting?.lastPathComponent {
            do { try FileManager.default.removeItem(at: snap.url); pruned += 1 }
            catch { print("[FitLog] ⚠️ pre-restore snapshot prune failed for \(snap.url.lastPathComponent): \(error)") }
        }
        return pruned
    }

    /// RESTORE-REPLACE from a 4.0 container: clear ALL data and rebuild from the backup ("new phone
    /// = my app back"). Distinct from add/merge `importBackup`. ALL-OR-NOTHING (DATA SAFETY): either every
    /// model is cleared and the backup fully applied, or nothing changes and the user is told. ORDERING:
    ///   0. Refuse while a workout is in progress (`refuseIfWorkoutInProgress`) — before anything else.
    ///   1. Refuse anything that isn't a 4.0 container — a 3.0/`.json` source routes the user to Import.
    ///   2. Parse + version-check the payload FULLY *before any mutation* → a bad/old container is
    ///      rejected while the store is still intact (no half-wipe).
    ///   3. SEATBELT: auto-export the current store to a pre-restore snapshot FIRST — STRICT: a failed
    ///      fetch or a failed audio copy fails it. If it fails, ABORT (nothing cleared). No seatbelt → no
    ///      restore. The copy is left under its PENDING name, which nothing trusts ((du)).
    ///   4. Clear all eight backed-up models (explicit, no cascade; every fetch strict) and insert the
    ///      validated payload, then ONE save. On ANY throw here: `context.rollback()` — so the main
    ///      context's autosave has nothing left to commit — then this attempt's OWN safety copy is
    ///      discarded (it holds today's data; trusted, it would become the undo's source),
    ///      then `RestoreError.applyFailed`. Nothing after this step throws.
    ///   4b. Only once that save succeeded: the copy gets its trusted name, `pre-restore-<ts>` (`trustSafetyCopy`).
    ///      A crash before this leaves it pending — untrusted, and kept.
    ///   5. Only after that save: import the container's audio (filename-guarded, regular files only,
    ///      `.complete`), each one replacing a same-name file in ONE step; THEN remove the old `.m4a`
    ///      files no restored owner names; then apply the settings whitelist.
    /// Returns the seatbelt snapshot URL (a successful restore never deletes it — the recovery path): its trusted
    /// `pre-restore-<ts>` name, or its pending name if it couldn't be given the trusted one.
    @discardableResult
    func restoreReplace(from source: URL) throws -> URL {
        // 0. Never while a workout is in progress — refused before ANYTHING (no safety copy, nothing read
        //    from the source, nothing cleared). Defence in depth: every Settings entry point checks first.
        try refuseIfWorkoutInProgress()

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

        // 3. SEATBELT — snapshot the current store first; abort on failure (store untouched). It comes back under its
        //    PENDING name: untrusted until the save below succeeds ((du)).
        let pending: URL
        do { pending = try writePreRestoreSnapshot() }
        catch {
            print("[FitLog] ⚠️ Restore cancelled — the safety copy failed: \(error)")
            throw RestoreError.seatbeltFailed(error)
        }

        // 4. Clear + repopulate from the already-validated payload, committed by ONE save. Pending
        //    deletes are excluded from the apply's skip-existing fetches, so every backup row is inserted.
        let referenced: Set<String>
        do {
            try clearAllData()
            referenced = try insertPayload(payload)
            if let fault = saveFault?() { throw fault }
            try context.save()
        } catch {
            context.rollback()   // drop the pending deletes + inserts, so autosave can't commit them
            print("[FitLog] ⚠️ Restore failed and was rolled back: \(error)")
            discardFailedAttemptSafetyCopy(pending)   // the snapshot folder is left as it was before
            throw RestoreError.applyFailed(error)
        }

        // 4b. The save succeeded: only NOW is the copy trusted ((du)).
        let snapshot = trustSafetyCopy(pending)

        // 5. The store is committed — now the audio and the settings (neither can be rolled back). The
        //    backup's recordings go in FIRST, each replacing a same-name file in one step (a failed copy
        //    keeps the old one); only then are the old files no restored owner names removed.
        //    A store recovery's recordings (their owners in a store set aside) are never replaced or removed: the
        //    recovery check is read ONCE, for both steps.
        let recovery = recoveryCheck()
        importAudioFiles(from: source.appendingPathComponent(Self.audioDirName, isDirectory: true),
                         referenced: referenced, replaceExisting: true, recovery: recovery)
        removeAudioFiles(except: referenced, recovery: recovery)
        if let settings = payload.settings { applySettings(settings) }
        return snapshot
    }

    /// A FAILED restore's own safety copy holds TODAY's data, so it must never be trusted: the undo would
    /// "restore" today's data from it, then prune everything older — the user's only way back. It is still
    /// under its PENDING name, which nothing trusts ((du)). Rename it to `incomplete-pre-restore-<UUID>` first
    /// (one cheap step, so even a crash mid-delete leaves only a name the clean-up removes), then delete it. If the
    /// rename fails, delete it where it is; if that fails too, it stays under its pending name — untrusted by that
    /// name — and its name is recorded in the folder's discard marker (`markForDiscard`), which lets the next
    /// clean-up delete it. The marker only ALLOWS that deletion; it never decides trust. Failures are logged.
    private func discardFailedAttemptSafetyCopy(_ pending: URL) {
        let fm = FileManager.default
        let folder = snapshotLocation.folder
        let aside = folder.appendingPathComponent(Self.incompleteSnapshotPrefix + UUID().uuidString, isDirectory: true)
        do {
            if let fault = safetyCopyFault?(.moveAside) { throw fault }
            try fm.moveItem(at: pending, to: aside)
        } catch {
            print("[FitLog] ⚠️ Restore failed; couldn't move its safety copy aside, deleting it in place: \(error)")
            do {
                if let fault = safetyCopyFault?(.deleteInPlace) { throw fault }
                try fm.removeItem(at: pending)
            } catch let removeError {
                print("[FitLog] ⚠️ Restore failed; couldn't delete its safety copy "
                    + "\(pending.lastPathComponent) — it stays, untrusted by its name: \(removeError)")
                Self.markForDiscard(pending.lastPathComponent, in: folder)
            }
            return
        }
        do { try fm.removeItem(at: aside) }
        catch { print("[FitLog] ⚠️ Restore failed; couldn't delete its set-aside safety copy (the next clean-up retries): \(error)") }
    }

    /// The restore's save succeeded: give its safety copy the trusted name, `pre-restore-<unix seconds>` ((du)). The
    /// seconds are MONOTONIC: the larger of now and the newest trusted copy's seconds + 1 (`preRestoreSnapshots()`),
    /// then the next free second past any name that exists or is on the old untrusted list. So a snapshot is never
    /// overwritten, never takes a listed (untrusted) name, and the new one always sorts as the newest — whatever the
    /// device clock says (set back, or set ahead and then back). If the rename fails, the copy is KEPT under its
    /// pending name — untrusted, never deleted (it holds the user's pre-restore data) — and that URL is returned; the
    /// restore itself has succeeded, so nothing throws.
    private func trustSafetyCopy(_ pending: URL) -> URL {
        let fm = FileManager.default
        let base = snapshotLocation.folder
        var stamp = Int(Date().timeIntervalSince1970)
        // A name's seconds are any Double the folder name parses as; only a finite, Int-safe one can be stepped past.
        if let newest = preRestoreSnapshots().map(\.timestamp).max(), newest.isFinite, newest < 1e15 {
            stamp = max(stamp, Int(newest.rounded(.down)) + 1)
        }
        let untrusted = Self.untrustedSnapshotNames(in: snapshotLocation.defaults)
        func name(_ s: Int) -> String { Self.trustedSnapshotPrefix + "\(s)" }
        while fm.fileExists(atPath: base.appendingPathComponent(name(stamp)).path) || untrusted.contains(name(stamp)) {
            stamp += 1
        }
        let trusted = base.appendingPathComponent(name(stamp), isDirectory: true)
        do {
            if let fault = safetyCopyFault?(.trust) { throw fault }
            try fm.moveItem(at: pending, to: trusted)
            return trusted
        } catch {
            print("[FitLog] ⚠️ Restore: couldn't give the safety copy its trusted name; it is kept, untrusted, as "
                + "\(pending.lastPathComponent): \(error)")
            return pending
        }
    }

    /// Remove, in `location`'s folder ((du)):
    /// - every `incomplete-pre-restore-<UUID>` folder — a safety copy whose write never finished (a crash mid-write)
    ///   or a failed restore's copy set aside;
    /// - every `pending-pre-restore-<UUID>` copy NAMED IN THE DISCARD MARKER — a failed restore's copy that couldn't
    ///   be deleted at the time.
    /// EXACTLY those prefixes followed by a UUID and nothing else. NEVER an unmarked pending copy: it means a crash
    /// between the copy and the restore's save, and it may be the only copy of the user's pre-restore data — it
    /// stays, untrusted. A marker that can't be read or isn't well-formed deletes no pending copy. Never a
    /// `pre-restore-<timestamp>` snapshot. Afterwards the marker keeps only the names still there (removed when none
    /// is), and the OLD untrusted list drops a name whose folder no longer exists — from the list belonging to that
    /// folder (`location.defaults`; (ga): one value, so the pair can't be split; production passes `.real`). A
    /// missing directory is not an error; a failed removal is logged, never fatal. Returns the names removed.
    /// Called at app startup and at the start of every safety-copy write — both on the main actor, like
    /// every restore, so it can never race a write in progress.
    @discardableResult
    static func removeIncompleteSnapshots(at location: SnapshotLocation) -> [String] {
        let fm = FileManager.default
        let directory = location.folder, defaults = location.defaults
        guard fm.fileExists(atPath: directory.path) else { return [] }
        let names: [String]
        do { names = try fm.contentsOfDirectory(atPath: directory.path) }
        catch { print("[FitLog] ⚠️ Incomplete safety-copy clean-up couldn't list the folder: \(error)"); return [] }
        func remove(_ name: String) -> Bool {
            do { try fm.removeItem(at: directory.appendingPathComponent(name)); return true }
            catch { print("[FitLog] ⚠️ Couldn't remove the safety copy \(name): \(error)"); return false }
        }
        var removed: [String] = []
        for name in names where isNamed(name, prefix: incompleteSnapshotPrefix) {
            if remove(name) { removed.append(name) }
        }

        if names.contains(discardMarkerName) {
            if let marked = readDiscardMarker(in: directory) {
                for name in names where marked.contains(name) {
                    if remove(name) { removed.append(name) }
                }
                let left = marked.filter { names.contains($0) && !removed.contains($0) }
                if left != marked { writeDiscardMarker(left, in: directory) }
            } else {
                print("[FitLog] ⚠️ The safety copies' discard marker can't be read or isn't well-formed — no pending "
                    + "copy is removed.")
            }
        }

        let untrusted = untrustedSnapshotNames(in: defaults)
        let stillThere = untrusted.filter { names.contains($0) }
        if stillThere != untrusted { setUntrustedSnapshotNames(stillThere, in: defaults) }
        return removed
    }

    /// `name` is EXACTLY `prefix` followed by a UUID.
    private static func isNamed(_ name: String, prefix: String) -> Bool {
        name.hasPrefix(prefix) && UUID(uuidString: String(name.dropFirst(prefix.count))) != nil
    }

    /// The discard marker ((du)): a small file in the safety-copy folder naming the `pending-pre-restore-<UUID>` copies
    /// of FAILED restores that couldn't be deleted at the time. Its format: a JSON array of those folder names. It only
    /// ALLOWS the clean-up to delete a named copy; it never decides trust (a pending copy is untrusted by its name).
    static let discardMarkerName = "failed-restore-copies-to-discard.json"

    /// The marker's names, or nil if it can't be read or isn't well-formed — not a JSON array of strings, or any name
    /// in it not EXACTLY `pending-pre-restore-<UUID>`. A missing marker reads as no names.
    static func readDiscardMarker(in folder: URL) -> Set<String>? {
        let url = folder.appendingPathComponent(discardMarkerName)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        guard let data = try? Data(contentsOf: url),
              let names = try? JSONDecoder().decode([String].self, from: data),
              names.allSatisfy({ isNamed($0, prefix: pendingSnapshotPrefix) }) else { return nil }
        return Set(names)
    }

    /// Write the marker ATOMICALLY (a reader sees the old file or the new one, never part of one); an empty set removes
    /// it. A failure is logged only: a copy the marker can't name simply stays, untrusted.
    private static func writeDiscardMarker(_ names: Set<String>, in folder: URL) {
        let url = folder.appendingPathComponent(discardMarkerName)
        do {
            if names.isEmpty { try FileManager.default.removeItem(at: url) }
            else { try JSONEncoder().encode(names.sorted()).write(to: url, options: .atomic) }
        } catch {
            print("[FitLog] ⚠️ Couldn't update the safety copies' discard marker: \(error)")
        }
    }

    /// Add `name` to the marker. A marker that isn't well-formed allowed no deletion, so it is replaced.
    private static func markForDiscard(_ name: String, in folder: URL) {
        writeDiscardMarker((readDiscardMarker(in: folder) ?? []).union([name]), in: folder)
    }

    /// A restore is NOT allowed while a workout is in progress (operator decision, 2026-10-16): the safety
    /// copy holds FINISHED workouts only, but a restore deletes EVERY workout — so the in-progress one would
    /// be lost for good, beyond even Undo. Throws `RestoreError.workoutInProgress` ("Finish or discard your
    /// current workout before restoring a backup."). If it can't tell — the fetch fails — it refuses too,
    /// with `RestoreError.applyFailed`. Changes nothing either way. Called first by `restoreReplace`, and by
    /// each restore entry point in Settings before its confirmation, file picker or iCloud download.
    func refuseIfWorkoutInProgress() throws {
        var descriptor = FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.status == "active" })
        descriptor.fetchLimit = 1
        let active: [WorkoutSession]
        do { active = try fetchAll(descriptor, step: .preflight, strict: true) }
        catch {
            print("[FitLog] ⚠️ Restore refused — couldn't check for a workout in progress: \(error)")
            throw RestoreError.applyFailed(error)
        }
        if !active.isEmpty { throw RestoreError.workoutInProgress }
    }

    /// Folder-name prefix of a TRUSTED safety copy — the only name the "Last pre-restore backup" line, the undo and
    /// the pruning read. A copy gets it only once its restore's save has succeeded ((du)).
    static let trustedSnapshotPrefix = "pre-restore-"

    /// Folder-name prefix of a safety copy still being written. Deliberately NOT `pre-restore-`, so
    /// `preRestoreSnapshots()` — and with it the "Last pre-restore backup" line, the undo and the pruning —
    /// never sees an incomplete one.
    static let incompleteSnapshotPrefix = "incomplete-pre-restore-"

    /// Folder-name prefix of a COMPLETE safety copy whose restore hasn't saved yet ((du)). Not `pre-restore-` either, so
    /// nothing trusts it. Left by a crash between the copy and the save, it is KEPT — it may be the only copy of the
    /// user's pre-restore data — and never deleted unless the discard marker names it.
    static let pendingSnapshotPrefix = "pending-pre-restore-"

    /// Export the CURRENT store to a fresh, audio-inclusive snapshot under `PreRestoreSnapshots/` (a COMPLETE
    /// snapshot so recovery is total). A successful restore never deletes it; a FAILED one discards its own
    /// (`discardFailedAttemptSafetyCopy`).
    /// ATOMIC: written under `incomplete-pre-restore-<UUID>/` and renamed to `pending-pre-restore-<UUID>/` only once
    /// COMPLETE (same folder → a rename, never a copy). Neither name is trusted: only the restore's successful save
    /// gives it `pre-restore-<unix seconds>/` (`trustSafetyCopy`, (du)). On any failure the incomplete folder is
    /// deleted. First clears what an earlier crash or failed restore left (`removeIncompleteSnapshots`).
    /// Returns the PENDING copy's URL.
    private func writePreRestoreSnapshot() throws -> URL {
        let fm = FileManager.default
        let base = snapshotLocation.folder
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        Self.removeIncompleteSnapshots(at: snapshotLocation)
        let id = UUID().uuidString
        let incomplete = base.appendingPathComponent(Self.incompleteSnapshotPrefix + id, isDirectory: true)
        var seatbelt = self
        seatbelt.includeAudio = true                 // full snapshot regardless of the export toggle
        do {
            _ = try seatbelt.writeContainer(to: incomplete, strict: true)
            let pending = base.appendingPathComponent(Self.pendingSnapshotPrefix + id, isDirectory: true)
            try fm.moveItem(at: incomplete, to: pending)
            return pending
        } catch {
            if fm.fileExists(atPath: incomplete.path) {
                do { try fm.removeItem(at: incomplete) }
                catch let removeError {
                    print("[FitLog] ⚠️ Restore: couldn't remove the incomplete safety copy: \(removeError)")
                }
            }
            throw error
        }
    }

    /// Mark every row of the eight backed-up models deleted (no cascade — mirrors
    /// `deleteSession`/`deleteVariation`). Every fetch is STRICT: a failed one throws, and the restore
    /// rolls back — it never reads as "nothing to delete". Does NOT save (the restore's one save commits
    /// the clear and the apply together) and touches no audio. Restore's OWN clear path — it does NOT
    /// change the shared delete/sweep funnels.
    private func clearAllData() throws {
        try fetchAll(FetchDescriptor<WorkoutSet>(), step: .clear, strict: true).forEach { context.delete($0) }
        try fetchAll(FetchDescriptor<ExerciseNote>(), step: .clear, strict: true).forEach { context.delete($0) }
        try fetchAll(FetchDescriptor<WorkoutSession>(), step: .clear, strict: true).forEach { context.delete($0) }
        try fetchAll(FetchDescriptor<RoutineExercise>(), step: .clear, strict: true).forEach { context.delete($0) }
        try fetchAll(FetchDescriptor<Routine>(), step: .clear, strict: true).forEach { context.delete($0) }
        try fetchAll(FetchDescriptor<BodyweightEntry>(), step: .clear, strict: true).forEach { context.delete($0) }
        try fetchAll(FetchDescriptor<CustomExercise>(), step: .clear, strict: true).forEach { context.delete($0) }
        // v12 agent memory is USER DATA and IS restored, so restore's clear must also drop it (a stale
        // pre-restore memory must not survive a replace). AgentTurn is NOT cleared here — it is excluded
        // from backup (diagnostics), so restore leaves the turn log alone.
        try fetchAll(FetchDescriptor<AgentMemory>(), step: .clear, strict: true).forEach { context.delete($0) }
    }

    /// Whether a store recovery's recordings are accounted for, beside this context's store: the names on every
    /// recovery's list, or `.unsure`. The store is found exactly as the launch sweep finds it
    /// (`RecoveryRecordingsList.storeURL(of:)`), so an in-memory store, or no configuration, reads as unsure in both.
    private func recoveryCheck() -> RecoveryRecordingsList.Check {
        let storeURL = storeURLOverride ?? RecoveryRecordingsList.storeURL(of: context.container.configurations.first)
        return recoveryCheckReader?(storeURL) ?? RecoveryRecordingsList.check(storeURL: storeURL)
    }

    /// After the restore's save AND its audio import: remove every `.m4a` in the audio dir except `keep`
    /// (the names the restored owners use) and any name on a store recovery's list (VN4, amended 2026-10-19):
    /// the owners of a listed recording are in a store set aside, which the restore never saw. If any set-aside
    /// store has no readable list (`recovery` is unsure), it removes NO old recording at all. A failed
    /// removal is logged, not fatal — the file is left behind, an orphan for the launch sweep.
    private func removeAudioFiles(except keep: Set<String>, recovery: RecoveryRecordingsList.Check) {
        let fm = FileManager.default
        guard let listed = recovery.listed else {
            print("[FitLog] ⚠️ Restore: a store set aside by a recovery has no readable recordings list, so no old "
                  + "recording was removed.")
            return
        }
        guard let files = try? fm.contentsOfDirectory(at: appAudioDirectory(), includingPropertiesForKeys: nil)
        else { return }
        for f in files where f.pathExtension == "m4a" && !keep.contains(f.lastPathComponent)
                          && !listed.contains(f.lastPathComponent) {
            do { try fm.removeItem(at: f) }
            catch { print("[FitLog] ⚠️ Restore: couldn't remove old audio \(f.lastPathComponent): \(error)") }
        }
    }
}
