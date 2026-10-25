import XCTest
import SwiftData
@testable import FitLog

/// (dk), DATA SAFETY — a restore is ALL-OR-NOTHING: either every model is cleared and the backup fully
/// applied, or the store, the voice-note audio and the settings are EXACTLY as before and the user is
/// told. Every test seeds data in EVERY model (the eight backed-up ones plus the turn log). A failure is
/// injected through `BackupService.fetchFault` for ONE model in ONE step, for each of the eight models
/// in turn. "Unchanged" is checked on the restoring context AND on a fresh context over the same
/// container (what is committed), then again after an extra `save()` standing in for the main
/// context's autosave. In-memory stores + temp audio/snapshot dirs (`audioDirectoryOverride`) and the test's own
/// settings suite — every service is `.isolated(sandbox)` ((ga)) — so the real `Application Support/` and the real
/// settings are never touched.
///
/// (dy), DATA SAFETY — IMPORT-MERGE is all-or-nothing too (the "Import-merge" section below): every
/// "existing" fetch is strict, ONE save, a rollback on any throw, and the audio and the settings change
/// only after that save. Same seeds, same seams, same "unchanged" check.
@MainActor
final class BackupRestoreAllOrNothingTests: XCTestCase {

    private struct InjectedFault: Error {}

    /// The eight models a backup carries and a restore clears (`AgentTurn` is neither).
    private let backedUpModels: [any PersistentModel.Type] = [
        WorkoutSession.self, WorkoutSet.self, ExerciseNote.self, BodyweightEntry.self,
        Routine.self, RoutineExercise.self, CustomExercise.self, AgentMemory.self,
    ]

    /// Fixed ids, so the device's data and the backup can share them (the harder, same-id case).
    private struct IDs {
        let session = UUID(), set = UUID(), note = UUID(), weighIn = UUID()
        let routine = UUID(), routineEntry = UUID(), memory = UUID(), turn = UUID()
        let custom = CustomExercise.makeID()
        var sessionAudio: String { "\(session.uuidString).m4a" }
        var noteAudio: String { "\(note.uuidString).m4a" }
    }

    private struct Settings: Equatable { let unit: String?; let appearance: String?; let bar: Double? }
    private let deviceSettings = Settings(unit: "lbs", appearance: "light", bar: 20.0)
    private let backupSettings = Settings(unit: "kg", appearance: "dark", bar: 15.0)

    /// This test's own settings suite (the whitelist AND the untrusted-snapshot list) and recordings and safety-copy
    /// folders ((ga)) — every `BackupService` here is `.isolated(sandbox)`, so a test never reads or writes the app's
    /// real settings or folders (on a phone, the user's). The suite starts empty, as the removed keys did.
    private var sandbox: TestSandbox!
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
    }

    // MARK: - Helpers

    private func makeStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("BackupRestoreAllOrNothingTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    /// A store folder with no recovery in it — what a restore on a healthy device sees. Tests whose restore must
    /// REPLACE or REMOVE old recordings pass it as `storeURLOverride`: an in-memory store reads as an unsure recovery
    /// ((dm)), under which a restore never replaces or removes an old recording.
    private func cleanStoreURL() throws -> URL {
        let store = try makeTempDir().appendingPathComponent("default.store")
        try Data([0x01]).write(to: store)
        return store
    }

    private func write(_ s: Settings) {
        let d = sandbox.defaults
        d.set(s.unit, forKey: UserDefaultsKeys.displayUnit)
        d.set(s.appearance, forKey: UserDefaultsKeys.appearance)
        d.set(s.bar, forKey: UserDefaultsKeys.barWeightKg)
    }

    private func readSettings() -> Settings {
        let d = sandbox.defaults
        return Settings(unit: d.string(forKey: UserDefaultsKeys.displayUnit),
                        appearance: d.string(forKey: UserDefaultsKeys.appearance),
                        bar: d.object(forKey: UserDefaultsKeys.barWeightKg) as? Double)
    }

    /// One row in every model, its content tagged, plus the session's and the note's audio files.
    private func seed(_ ctx: ModelContext, ids: IDs, tag: String, audioDir: URL) throws {
        ctx.insert(WorkoutSession(id: ids.session, finishedAt: Date(timeIntervalSince1970: 1_800_000_000),
                                  dayKey: "2026-06-01", status: "finished", note: "session \(tag)",
                                  bodyweightKg: 80, audioPath: ids.sessionAudio, durationSec: 4))
        ctx.insert(WorkoutSet(id: ids.set, sessionID: ids.session, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell",
                              attributes: ["angle": "Flat", "equipment": "Barbell"],
                              externalLoadKg: tag == "A" ? 100 : 110, reps: 5, orderIndex: 1))
        ctx.insert(ExerciseNote(id: ids.note, sessionID: ids.session, exerciseID: "bench_press",
                                variationKey: "bench_press|angle=flat|equipment=barbell",
                                text: "note \(tag)", audioPath: ids.noteAudio, durationSec: 3))
        ctx.insert(BodyweightEntry(id: ids.weighIn, weightKg: tag == "A" ? 79.5 : 81.0,
                                   loggedAt: Date(timeIntervalSince1970: 1_799_000_000)))
        ctx.insert(Routine(id: ids.routine, name: "routine \(tag)", sortOrder: 0))
        ctx.insert(RoutineExercise(id: ids.routineEntry, routineID: ids.routine, orderIndex: 0,
                                   exerciseID: tag == "A" ? "pull_up" : "dip", variationKey: "v-\(tag)"))
        ctx.insert(CustomExercise(id: ids.custom, name: "custom \(tag)", dimensionsJSON: "[]",
                                  loadType: "barbell", loadKind: "external"))
        ctx.insert(AgentMemory(id: ids.memory, text: "memory \(tag)", provenance: "userStated"))
        ctx.insert(AgentTurn(id: ids.turn, userText: "turn \(tag)", responseText: "r", status: .completed,
                             modelId: "m", reasoningEffort: "low", promptVersion: "v1"))
        try ctx.save()
        try Data("audio session \(tag)".utf8).write(to: audioDir.appendingPathComponent(ids.sessionAudio))
        try Data("audio note \(tag)".utf8).write(to: audioDir.appendingPathComponent(ids.noteAudio))
    }

    /// Every model's rows, as sorted content strings — so equal fingerprints mean equal counts AND content.
    private func fingerprint(_ ctx: ModelContext) throws -> [String: [String]] {
        func rows<T: PersistentModel>(_ t: T.Type, _ describe: (T) -> String) throws -> [String] {
            try ctx.fetch(FetchDescriptor<T>()).map(describe).sorted()
        }
        return [
            "WorkoutSession": try rows(WorkoutSession.self) {
                "\($0.id)|\($0.dayKey)|\($0.status)|\($0.note ?? "-")|\($0.audioPath ?? "-")" },
            "WorkoutSet": try rows(WorkoutSet.self) {
                "\($0.id)|\($0.sessionID)|\($0.exerciseID)|\($0.externalLoadKg ?? -1)|\($0.reps)" },
            "ExerciseNote": try rows(ExerciseNote.self) { "\($0.id)|\($0.text)|\($0.audioPath ?? "-")" },
            "BodyweightEntry": try rows(BodyweightEntry.self) { "\($0.id)|\($0.weightKg)" },
            "Routine": try rows(Routine.self) { "\($0.id)|\($0.name)" },
            "RoutineExercise": try rows(RoutineExercise.self) { "\($0.id)|\($0.routineID)|\($0.exerciseID)" },
            "CustomExercise": try rows(CustomExercise.self) { "\($0.id)|\($0.name)" },
            "AgentMemory": try rows(AgentMemory.self) { "\($0.id)|\($0.text)" },
            "AgentTurn": try rows(AgentTurn.self) { "\($0.id)|\($0.userText)" },
        ]
    }

    /// Every file in the audio dir, by name → bytes.
    private func audioFingerprint(_ dir: URL) throws -> [String: Data] {
        var out: [String: Data] = [:]
        for name in try FileManager.default.contentsOfDirectory(atPath: dir.path) {
            out[name] = try Data(contentsOf: dir.appendingPathComponent(name))
        }
        return out
    }

    /// The device side ("A", in `audio`) and a backup container of the same ids with different content
    /// ("B", also returned as `source`), whose settings differ from the device's. Leaves the DEVICE's
    /// settings in UserDefaults.
    private func makeDeviceAndBackup(ids: IDs)
        throws -> (device: ModelContext, audio: URL, container: URL, source: ModelContext) {
        let b = try makeStore()
        let bAudio = try makeTempDir()
        try seed(b, ids: ids, tag: "B", audioDir: bAudio)
        write(backupSettings)                       // the export reads the settings from UserDefaults
        let container = try makeTempDir().appendingPathComponent("container", isDirectory: true)
        try BackupService(context: b, includeAudio: true,
                          audioDirectoryOverride: bAudio).isolated(sandbox).exportContainer(to: container)

        let a = try makeStore()
        let aAudio = try makeTempDir()
        try seed(a, ids: ids, tag: "A", audioDir: aAudio)
        write(deviceSettings)
        return (a, aAudio, container, b)
    }

    private func fault(_ target: any PersistentModel.Type, in step: BackupService.FetchStep)
        -> (any PersistentModel.Type, BackupService.FetchStep) -> Error? {
        { model, s in (ObjectIdentifier(model) == ObjectIdentifier(target) && s == step) ? InjectedFault() : nil }
    }

    /// The store (restoring context AND a fresh one over its container), the audio and the settings are
    /// exactly as before — then the same after an extra save, standing in for autosave.
    private func assertNothingChanged(_ a: ModelContext, audio: URL, store: [String: [String]],
                                      files: [String: Data], _ label: String,
                                      file: StaticString = #filePath, line: UInt = #line) throws {
        for pass in ["after the throw", "after an extra save()"] {
            if pass == "after an extra save()" { try a.save() }
            XCTAssertEqual(try fingerprint(a), store, "\(label): store changed (\(pass))", file: file, line: line)
            XCTAssertEqual(try fingerprint(ModelContext(a.container)), store,
                           "\(label): committed store changed (\(pass))", file: file, line: line)
            XCTAssertEqual(try audioFingerprint(audio), files, "\(label): audio changed (\(pass))", file: file, line: line)
            XCTAssertEqual(readSettings(), deviceSettings, "\(label): settings changed (\(pass))", file: file, line: line)
        }
    }

    private func assertApplyFailed(_ error: Error, _ label: String,
                                   file: StaticString = #filePath, line: UInt = #line) {
        guard case BackupService.RestoreError.applyFailed = error else {
            return XCTFail("\(label): expected applyFailed, got \(error)", file: file, line: line)
        }
        XCTAssertEqual(error.localizedDescription, "The backup couldn't be applied. Nothing was changed.",
                       "\(label): the alert's message", file: file, line: line)
    }

    // MARK: - A fetch fails during the clear → nothing changes

    func testRestore_clearFetchFails_forEachModel_throws_andNothingChanges() throws {
        for model in backedUpModels {
            let label = "clear fetch of \(model)"
            let ids = IDs()
            let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
            let store = try fingerprint(a), files = try audioFingerprint(aAudio)
            var svc = BackupService(context: a, audioDirectoryOverride: aAudio,
                                    snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir())).isolated(sandbox)
            svc.fetchFault = fault(model, in: .clear)

            XCTAssertThrowsError(try svc.restoreReplace(from: container), label) { assertApplyFailed($0, label) }
            try assertNothingChanged(a, audio: aAudio, store: store, files: files, label)
        }
    }

    // MARK: - A fetch fails during the apply → nothing changes

    func testRestore_applyFetchFails_forEachModel_throws_andNothingChanges() throws {
        for model in backedUpModels {
            let label = "apply fetch of \(model)"
            let ids = IDs()
            let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
            let store = try fingerprint(a), files = try audioFingerprint(aAudio)
            var svc = BackupService(context: a, audioDirectoryOverride: aAudio,
                                    snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir())).isolated(sandbox)
            svc.fetchFault = fault(model, in: .apply)

            XCTAssertThrowsError(try svc.restoreReplace(from: container), label) { assertApplyFailed($0, label) }
            try assertNothingChanged(a, audio: aAudio, store: store, files: files, label)
        }
    }

    // MARK: - The safety copy is strict

    func testRestore_safetyCopyFetchFails_forEachModel_abortsWithSeatbeltFailed_andNothingChanges() throws {
        for model in backedUpModels {
            let label = "safety-copy fetch of \(model)"
            let ids = IDs()
            let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
            let store = try fingerprint(a), files = try audioFingerprint(aAudio)
            let snapshots = try makeTempDir()
            var svc = BackupService(context: a, audioDirectoryOverride: aAudio,
                                    snapshotLocation: sandbox.snapshotLocation(at: snapshots)).isolated(sandbox)
            svc.fetchFault = fault(model, in: .payload)

            XCTAssertThrowsError(try svc.restoreReplace(from: container), label) { error in
                guard case BackupService.RestoreError.seatbeltFailed = error else {
                    return XCTFail("\(label): expected seatbeltFailed, got \(error)")
                }
            }
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: snapshots.path), [],
                           "\(label): no snapshot folder and no incomplete folder left behind")
            try assertNothingChanged(a, audio: aAudio, store: store, files: files, label)
        }
    }

    func testRestore_safetyCopyAudioCopyFails_abortsWithSeatbeltFailed_andNothingChanges() throws {
        let ids = IDs()
        let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
        let store = try fingerprint(a), files = try audioFingerprint(aAudio)

        // Make the session's recording unreadable, so the safety copy's audio copy fails.
        let unreadable = aAudio.appendingPathComponent(ids.sessionAudio)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: unreadable.path)
        addTeardownBlock {
            try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: unreadable.path)
        }
        XCTAssertFalse(FileManager.default.isReadableFile(atPath: unreadable.path),
                       "test setup: the recording must be unreadable for the copy to fail")

        XCTAssertThrowsError(try BackupService(context: a, audioDirectoryOverride: aAudio,
                                               snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir())).isolated(sandbox)
            .restoreReplace(from: container)) { error in
            guard case BackupService.RestoreError.seatbeltFailed = error else {
                return XCTFail("expected seatbeltFailed, got \(error)")
            }
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: unreadable.path)
        try assertNothingChanged(a, audio: aAudio, store: store, files: files, "safety-copy audio copy")
    }

    /// The safety copy is ATOMIC. An audio copy fails AFTER `payload.json` is written (the payload goes
    /// first, then the audio), so a non-atomic write would leave a `pre-restore-<ts>` folder that reads as
    /// the latest snapshot and becomes the undo's source. Here: no new snapshot folder, no incomplete
    /// folder, and the line and the undo still point at the previous COMPLETE snapshot.
    func testRestore_safetyCopyFailsPartway_leavesNoFolder_lineAndUndoKeepThePreviousSnapshot() throws {
        let ids = IDs()
        let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
        let store = try fingerprint(a), files = try audioFingerprint(aAudio)

        // The previous, complete snapshot.
        let snapshots = try makeTempDir()
        let previousName = "pre-restore-1000000000"
        try BackupService(context: a, includeAudio: true, audioDirectoryOverride: aAudio).isolated(sandbox)
            .exportContainer(to: snapshots.appendingPathComponent(previousName, isDirectory: true))

        let unreadable = aAudio.appendingPathComponent(ids.sessionAudio)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: unreadable.path)
        addTeardownBlock {
            try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: unreadable.path)
        }
        XCTAssertFalse(FileManager.default.isReadableFile(atPath: unreadable.path),
                       "test setup: the recording must be unreadable for the copy to fail")

        let svc = BackupService(context: a, audioDirectoryOverride: aAudio,
                                snapshotLocation: sandbox.snapshotLocation(at: snapshots)).isolated(sandbox)
        XCTAssertThrowsError(try svc.restoreReplace(from: container)) { error in
            guard case BackupService.RestoreError.seatbeltFailed = error else {
                return XCTFail("expected seatbeltFailed, got \(error)")
            }
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: unreadable.path)

        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: snapshots.path), [previousName],
                       "no new pre-restore folder and no incomplete folder — only the previous snapshot")
        XCTAssertEqual(svc.latestPreRestoreSnapshotDate(), Date(timeIntervalSince1970: 1_000_000_000),
                       "the 'Last pre-restore backup' line still reads the previous snapshot")
        XCTAssertEqual(svc.latestPreRestoreSnapshotURL()?.lastPathComponent, previousName,
                       "the undo's source is still the previous complete snapshot")
        try assertNothingChanged(a, audio: aAudio, store: store, files: files, "safety copy failed partway")
    }

    // MARK: - Success: every model really replaced, same ids included, in ONE save

    func testRestore_success_replacesEveryModel_sameIDsAndUniqueCustomID_inOneSave() throws {
        let ids = IDs()
        let (a, aAudio, container, source) = try makeDeviceAndBackup(ids: ids)
        // Device-only extras that must be gone: a routine the backup doesn't have, and an unowned recording.
        a.insert(Routine(name: "device-only routine", sortOrder: 1))
        try a.save()
        let orphan = "\(UUID().uuidString).m4a"
        try Data("orphan".utf8).write(to: aAudio.appendingPathComponent(orphan))

        // Expected: the backup's source store, except the turn log — not in a backup, so the device's stays.
        var expectedStore = try fingerprint(source)
        expectedStore["AgentTurn"] = try fingerprint(a)["AgentTurn"]

        nonisolated(unsafe) var saves = 0
        let observer = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil,
                                                              queue: nil) { _ in saves += 1 }
        let snapshots = try makeTempDir()
        let snapshot = try BackupService(context: a, audioDirectoryOverride: aAudio,
                                         snapshotLocation: sandbox.snapshotLocation(at: snapshots),
                                         storeURLOverride: try cleanStoreURL()).isolated(sandbox).restoreReplace(from: container)
        NotificationCenter.default.removeObserver(observer)

        XCTAssertEqual(saves, 1, "the clear and the apply are committed by ONE save")
        XCTAssertEqual(try fingerprint(a), expectedStore, "every model replaced by the backup's rows")
        XCTAssertEqual(try fingerprint(ModelContext(a.container)), expectedStore, "and that is what is committed")

        // Same-id rows carry the BACKUP's content, and the unique CustomExercise.id holds exactly one row.
        let customs = try a.fetch(FetchDescriptor<CustomExercise>())
        XCTAssertEqual(customs.map(\.id), [ids.custom], "one row for the unique custom-exercise id")
        XCTAssertEqual(customs.first?.name, "custom B")
        XCTAssertEqual(try a.fetch(FetchDescriptor<WorkoutSession>()).map { $0.note }, ["session B"])
        XCTAssertEqual(try a.fetch(FetchDescriptor<Routine>()).map(\.name), ["routine B"],
                       "the device-only routine is gone")

        // Audio: the backup's copies replaced the same-named old ones; the unowned recording is gone.
        XCTAssertEqual(try audioFingerprint(aAudio), [
            ids.sessionAudio: Data("audio session B".utf8),
            ids.noteAudio: Data("audio note B".utf8),
        ])
        XCTAssertEqual(readSettings(), backupSettings, "the backup's settings applied")

        // The safety copy was renamed into place, complete; nothing incomplete is left.
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: snapshots.path),
                       [snapshot.lastPathComponent])
        XCTAssertTrue(snapshot.lastPathComponent.hasPrefix("pre-restore-"))
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: snapshot.appendingPathComponent("VoiceNotes/\(ids.sessionAudio)").path),
            "the snapshot holds the device's audio")
    }

    // MARK: - A failed restore removes its OWN safety copy

    private let previousSnapshotName = "pre-restore-1000000000"

    /// A snapshots folder holding one previous, COMPLETE snapshot of `ctx`.
    private func snapshotsWithPreviousCopy(of ctx: ModelContext, audio: URL) throws -> URL {
        let snapshots = try makeTempDir()
        try BackupService(context: ctx, includeAudio: true, audioDirectoryOverride: audio).isolated(sandbox)
            .exportContainer(to: snapshots.appendingPathComponent(previousSnapshotName, isDirectory: true))
        return snapshots
    }

    private func names(in dir: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
    }

    func testRestore_applyFails_removesItsOwnSafetyCopy_snapshotFolderAsBefore() throws {
        let ids = IDs()
        let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
        let store = try fingerprint(a), files = try audioFingerprint(aAudio)
        let snapshots = try snapshotsWithPreviousCopy(of: a, audio: aAudio)

        var svc = BackupService(context: a, audioDirectoryOverride: aAudio,
                                snapshotLocation: sandbox.snapshotLocation(at: snapshots)).isolated(sandbox)
        svc.fetchFault = fault(WorkoutSet.self, in: .clear)
        XCTAssertThrowsError(try svc.restoreReplace(from: container)) { assertApplyFailed($0, "apply") }

        XCTAssertEqual(try names(in: snapshots), [previousSnapshotName],
                       "exactly the snapshots held before — the failed attempt's own copy is gone")
        XCTAssertEqual(svc.latestPreRestoreSnapshotDate(), Date(timeIntervalSince1970: 1_000_000_000))
        XCTAssertEqual(svc.latestPreRestoreSnapshotURL()?.lastPathComponent, previousSnapshotName)
        XCTAssertNil(sandbox.defaults.array(forKey: BackupService.untrustedSnapshotsKey),
                     "nothing had to be marked untrusted")
        try assertNothingChanged(a, audio: aAudio, store: store, files: files, "apply failed")
    }

    /// The failed attempt's copy can be neither moved aside nor deleted — nor marked, since the discard marker lives in
    /// the same folder (the snapshots folder is made read-only after the copy is written, from inside the injected
    /// fault): it stays under its PENDING name, untrusted by that name ((du)), so the line, the undo and the pruning
    /// still see only the previous snapshot. Nothing is written to the old untrusted list, and — unmarked — the
    /// clean-up keeps it.
    func testRestore_applyFails_safetyCopyCantBeRemovedNorMarked_staysPending_isNeverTrusted() throws {
        let ids = IDs()
        let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
        let snapshots = try snapshotsWithPreviousCopy(of: a, audio: aAudio)
        addTeardownBlock {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: snapshots.path)
        }

        var svc = BackupService(context: a, audioDirectoryOverride: aAudio,
                                snapshotLocation: sandbox.snapshotLocation(at: snapshots)).isolated(sandbox)
        svc.fetchFault = { model, step in
            guard ObjectIdentifier(model) == ObjectIdentifier(WorkoutSet.self), step == .clear else { return nil }
            try? FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: snapshots.path)
            return InjectedFault()
        }
        XCTAssertThrowsError(try svc.restoreReplace(from: container)) { assertApplyFailed($0, "apply") }
        XCTAssertFalse(FileManager.default.isWritableFile(atPath: snapshots.path),
                       "test setup: the snapshots folder must be read-only for the removal to fail")

        let leftover = try names(in: snapshots).filter { $0 != previousSnapshotName }
        XCTAssertEqual(leftover.count, 1, "the failed attempt's copy is still there (it couldn't be removed), and no marker")
        XCTAssertTrue(leftover.allSatisfy { $0.hasPrefix(BackupService.pendingSnapshotPrefix) },
                      "it is still under its pending name, untrusted by that name: \(leftover)")
        XCTAssertNil(sandbox.defaults.array(forKey: BackupService.untrustedSnapshotsKey),
                     "nothing is written to the old untrusted list")
        XCTAssertEqual(svc.latestPreRestoreSnapshotDate(), Date(timeIntervalSince1970: 1_000_000_000),
                       "the 'Last pre-restore backup' line still reads the previous snapshot")
        XCTAssertEqual(svc.latestPreRestoreSnapshotURL()?.lastPathComponent, previousSnapshotName,
                       "the undo's source is still the previous snapshot")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: snapshots.path)
        XCTAssertEqual(svc.pruneOldPreRestoreSnapshots(keepLatest: 1), 0, "an untrusted copy never prunes the previous one")
        XCTAssertEqual(BackupService.removeIncompleteSnapshots(at: sandbox.snapshotLocation(at: snapshots)), [],
                       "unmarked, the clean-up keeps it")
        XCTAssertEqual(try names(in: snapshots), ([previousSnapshotName] + leftover).sorted())
    }

    /// The reviewer's scenario: a restore, then an undo that FAILS, then a second undo. The failed undo's
    /// own safety copy (today's data) must not become the newest, or the second undo would "restore" today's
    /// data and prune the original pre-restore copy. Here the second undo restores the ORIGINAL data.
    func testUndo_failsThenUndoAgain_restoresTheOriginalPreRestoreCopy() throws {
        let ids = IDs()
        let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
        let original = try fingerprint(a), originalFiles = try audioFingerprint(aAudio)
        let snapshots = try makeTempDir()
        let svc = BackupService(context: a, audioDirectoryOverride: aAudio, snapshotLocation: sandbox.snapshotLocation(at: snapshots),
                                storeURLOverride: try cleanStoreURL()).isolated(sandbox)

        let firstCopy = try svc.restoreReplace(from: container)              // the original data's copy
        XCTAssertNotEqual(try fingerprint(a), original, "test setup: the restore changed the data")
        let restoredData = try fingerprint(a)

        var failing = svc
        failing.fetchFault = fault(WorkoutSession.self, in: .apply)
        XCTAssertThrowsError(try failing.restoreFromLatestPreRestoreSnapshot()) { assertApplyFailed($0, "undo") }
        XCTAssertEqual(try fingerprint(a), restoredData, "the failed undo changed nothing")
        XCTAssertEqual(try names(in: snapshots), [firstCopy.lastPathComponent],
                       "the failed undo's own copy (today's data) is gone; the original copy is the newest")

        try svc.restoreFromLatestPreRestoreSnapshot()                       // the second undo
        XCTAssertEqual(try fingerprint(a), original, "the second undo restored the ORIGINAL data")
        XCTAssertEqual(try audioFingerprint(aAudio), originalFiles, "and the original recordings")
        XCTAssertEqual(readSettings(), deviceSettings, "and the original settings")
    }

    // MARK: - After the save, the backup's audio goes in FIRST

    func testRestore_afterSave_audioCopyFails_oldSameNameRecordingKept() throws {
        let ids = IDs()
        let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
        // The backup's copy of the note's recording can't be read, so its copy fails AFTER the save.
        let unreadable = container.appendingPathComponent("VoiceNotes/\(ids.noteAudio)")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: unreadable.path)
        addTeardownBlock {
            try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: unreadable.path)
        }
        XCTAssertFalse(FileManager.default.isReadableFile(atPath: unreadable.path),
                       "test setup: the backup's recording must be unreadable for the copy to fail")

        try BackupService(context: a, audioDirectoryOverride: aAudio, snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir()),
                          storeURLOverride: try cleanStoreURL()).isolated(sandbox)
            .restoreReplace(from: container)

        XCTAssertEqual(try audioFingerprint(aAudio), [
            ids.sessionAudio: Data("audio session B".utf8),   // copied: replaced in one step
            ids.noteAudio: Data("audio note A".utf8),         // copy failed: the old recording is still there
        ], "nothing else in the folder — no staged temporary file left behind")
        XCTAssertEqual(try a.fetch(FetchDescriptor<ExerciseNote>()).first?.audioPath, ids.noteAudio)
    }

    // MARK: - The incomplete-copy clean-up

    func testIncompleteCleanup_removesOnlyIncompleteUUIDFolders_keepsSnapshotsAndNearMisses() throws {
        let dir = try makeTempDir()
        let uuid = UUID().uuidString
        let incomplete = "incomplete-pre-restore-\(uuid)"
        let kept = [
            "pre-restore-1000000000",                      // a complete snapshot
            "incomplete-pre-restore-not-a-uuid",           // near misses
            "incomplete-pre-restore-\(uuid)-extra",
            "incomplete-pre-restore-",
            "xincomplete-pre-restore-\(UUID().uuidString)",
            "pre-restore-incomplete-\(UUID().uuidString)",
            "Incomplete-pre-restore-\(UUID().uuidString)",
            "pending-pre-restore-\(UUID().uuidString)",    // an UNMARKED pending copy ((du)): kept
            "pending-pre-restore-\(uuid)",                 // the same UUID, pending: kept
        ]
        for name in [incomplete] + kept {
            let folder = dir.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data("x".utf8).write(to: folder.appendingPathComponent("payload.json"))
        }

        XCTAssertEqual(BackupService.removeIncompleteSnapshots(at: sandbox.snapshotLocation(at: dir)), [incomplete])
        XCTAssertEqual(try names(in: dir), kept.sorted(), "everything else is kept")
        XCTAssertEqual(BackupService.removeIncompleteSnapshots(
            at: sandbox.snapshotLocation(at: dir.appendingPathComponent("missing"))), [],
                       "a missing folder is not an error")
    }

    func testRestore_safetyCopyWrite_firstRemovesALeftoverIncompleteCopy() throws {
        let ids = IDs()
        let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
        let snapshots = try makeTempDir()
        let leftover = snapshots.appendingPathComponent("incomplete-pre-restore-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: leftover, withIntermediateDirectories: true)
        try Data("partial".utf8).write(to: leftover.appendingPathComponent("payload.json"))

        let snapshot = try BackupService(context: a, audioDirectoryOverride: aAudio,
                                         snapshotLocation: sandbox.snapshotLocation(at: snapshots)).isolated(sandbox).restoreReplace(from: container)
        XCTAssertEqual(try names(in: snapshots), [snapshot.lastPathComponent], "the crash leftover is gone")
    }

    /// (ga), DATA SAFETY — the untrusted list is pruned only against the folder it belongs to: a restore's safety-copy
    /// write prunes the list in ITS OWN defaults against ITS OWN folder. A listed name whose folder is gone is dropped;
    /// a listed name whose folder is still there stays. Pruned in the real defaults instead, this list would keep both
    /// — and the real list would lose its names against a temp folder, so real untrusted copies would be trusted again.
    func testRestore_safetyCopyWrite_prunesTheUntrustedListInItsOwnDefaults_againstItsOwnFolder() throws {
        let ids = IDs()
        let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
        let snapshots = try makeTempDir()
        let stillThere = "pre-restore-1000000000", gone = "pre-restore-999999999"
        try FileManager.default.createDirectory(at: snapshots.appendingPathComponent(stillThere, isDirectory: true),
                                                withIntermediateDirectories: true)
        sandbox.defaults.set([stillThere, gone], forKey: BackupService.untrustedSnapshotsKey)

        try BackupService(context: a, audioDirectoryOverride: aAudio,
                          snapshotLocation: sandbox.snapshotLocation(at: snapshots)).isolated(sandbox).restoreReplace(from: container)
        XCTAssertEqual(sandbox.defaults.stringArray(forKey: BackupService.untrustedSnapshotsKey), [stillThere],
                       "the list in the service's own defaults was pruned against its own folder")
    }

    // MARK: - (du) Trust by name: a safety copy is trusted only once its restore's save has succeeded

    private let olderSnapshotName = "pre-restore-900000000"

    private func pendingNames(in dir: URL) throws -> [String] {
        try names(in: dir).filter { $0.hasPrefix(BackupService.pendingSnapshotPrefix) }
    }

    /// A folder holding `payload.json` with `text` — a stand-in copy whose bytes a test can check.
    private func makeCopy(_ name: String, in dir: URL, text: String = "copy") throws {
        let folder = dir.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: folder.appendingPathComponent(BackupService.payloadFilename))
    }

    private func writeMarker(_ text: String, in dir: URL) throws {
        try Data(text.utf8).write(to: dir.appendingPathComponent(BackupService.discardMarkerName))
    }

    /// THE CRASH: the safety-copy folder exactly as a crash just before the restore's save would leave it — copied
    /// from inside the save seam, the moment before the save. The new copy is there, complete, under its PENDING
    /// name: the "Last pre-restore backup" line and the undo's source still read the previous snapshot, and neither
    /// the clean-up nor the undo's pruning deletes it (it may be the only copy of the user's pre-restore data).
    /// Before (du) it was already `pre-restore-<ts>` here — trusted, newest, today's data.
    func testRestore_crashAfterTheCopyBeforeTheSave_copyIsPending_untrusted_andKept() throws {
        let ids = IDs()
        let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
        let snapshots = try snapshotsWithPreviousCopy(of: a, audio: aAudio)
        let crashed = try makeTempDir().appendingPathComponent("crashed", isDirectory: true)

        var svc = BackupService(context: a, audioDirectoryOverride: aAudio,
                                snapshotLocation: sandbox.snapshotLocation(at: snapshots),
                                storeURLOverride: try cleanStoreURL()).isolated(sandbox)
        svc.saveFault = { try? FileManager.default.copyItem(at: snapshots, to: crashed); return nil }
        try svc.restoreReplace(from: container)

        let leftAtCrash = try names(in: crashed)
        let pending = try pendingNames(in: crashed)
        XCTAssertEqual(pending.count, 1, "the complete copy is under its pending name at the save: \(leftAtCrash)")
        XCTAssertEqual(leftAtCrash, ([previousSnapshotName] + pending).sorted(),
                       "and no other copy — nothing trusted was added before the save")
        XCTAssertTrue(FileManager.default.fileExists(atPath: crashed.appendingPathComponent(
            "\(pending.first ?? "-")/VoiceNotes/\(ids.sessionAudio)").path), "the pending copy is complete, audio included")

        let afterCrash = BackupService(context: a, snapshotLocation: sandbox.snapshotLocation(at: crashed)).isolated(sandbox)
        XCTAssertEqual(afterCrash.latestPreRestoreSnapshotDate(), Date(timeIntervalSince1970: 1_000_000_000),
                       "the 'Last pre-restore backup' line ignores the pending copy")
        XCTAssertEqual(afterCrash.latestPreRestoreSnapshotURL()?.lastPathComponent, previousSnapshotName,
                       "the undo's source ignores the pending copy")
        XCTAssertEqual(BackupService.removeIncompleteSnapshots(at: sandbox.snapshotLocation(at: crashed)), [],
                       "the clean-up does not delete it")
        XCTAssertEqual(afterCrash.pruneOldPreRestoreSnapshots(keepLatest: 1), 0, "nor does the undo's pruning")
        XCTAssertEqual(try names(in: crashed), leftAtCrash, "the pending copy is kept")
    }

    /// A SUCCESSFUL restore: its copy is trusted, named `pre-restore-<unix seconds>` — a name given only after the save
    /// (no trusted copy but the previous one existed at the save, and its second is not before the save's). It is the
    /// line's and the undo's newest; no pending copy and no marker are left.
    func testRestore_success_copyIsTrusted_namedPreRestoreSeconds_onlyAfterTheSave() throws {
        let ids = IDs()
        let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
        let snapshots = try snapshotsWithPreviousCopy(of: a, audio: aAudio)
        var atSave: [String] = [], secondAtSave = Int.max
        var svc = BackupService(context: a, audioDirectoryOverride: aAudio,
                                snapshotLocation: sandbox.snapshotLocation(at: snapshots),
                                storeURLOverride: try cleanStoreURL()).isolated(sandbox)
        svc.saveFault = {
            atSave = ((try? FileManager.default.contentsOfDirectory(atPath: snapshots.path)) ?? []).sorted()
            secondAtSave = Int(Date().timeIntervalSince1970)
            return nil
        }
        let snapshot = try svc.restoreReplace(from: container)

        let name = snapshot.lastPathComponent
        let seconds = Int(name.dropFirst(BackupService.trustedSnapshotPrefix.count))
        XCTAssertTrue(name.hasPrefix(BackupService.trustedSnapshotPrefix), "trusted: \(name)")
        XCTAssertNotNil(seconds, "named pre-restore-<unix seconds>: \(name)")
        XCTAssertGreaterThanOrEqual(seconds ?? 0, secondAtSave, "its second is not before the save's")
        XCTAssertEqual(atSave.filter { $0.hasPrefix(BackupService.trustedSnapshotPrefix) }, [previousSnapshotName],
                       "at the save, no new trusted copy existed yet: \(atSave)")
        XCTAssertEqual(try names(in: snapshots), [previousSnapshotName, name].sorted(), "no pending copy, no marker left")
        XCTAssertEqual(svc.latestPreRestoreSnapshotURL()?.lastPathComponent, name, "the undo's source is the new copy")
        XCTAssertEqual(svc.latestPreRestoreSnapshotDate(), seconds.map { Date(timeIntervalSince1970: TimeInterval($0)) })
    }

    /// A FAILED restore deletes its pending copy: the name it had at the save is gone, nothing incomplete or marked is
    /// left, and nothing is written to the old list.
    func testRestore_failed_deletesItsPendingCopy() throws {
        let ids = IDs()
        let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
        let snapshots = try snapshotsWithPreviousCopy(of: a, audio: aAudio)
        var pendingAtSave: [String] = []
        var svc = BackupService(context: a, audioDirectoryOverride: aAudio,
                                snapshotLocation: sandbox.snapshotLocation(at: snapshots)).isolated(sandbox)
        svc.saveFault = {
            pendingAtSave = ((try? FileManager.default.contentsOfDirectory(atPath: snapshots.path)) ?? [])
                .filter { $0.hasPrefix(BackupService.pendingSnapshotPrefix) }
            return InjectedFault()
        }
        XCTAssertThrowsError(try svc.restoreReplace(from: container)) { assertApplyFailed($0, "save") }

        XCTAssertEqual(pendingAtSave.count, 1, "test setup: the copy was pending at the save")
        XCTAssertEqual(try names(in: snapshots), [previousSnapshotName], "its pending copy is deleted; nothing else left")
        XCTAssertNil(sandbox.defaults.array(forKey: BackupService.untrustedSnapshotsKey), "nothing on the old list")
    }

    /// A FAILED restore whose copy can be neither moved aside nor deleted: it stays under its pending name, the marker
    /// names it, the line and the undo ignore it — and the NEXT clean-up deletes it, and the marker with it.
    func testRestore_failed_copyCantBeDeleted_staysPending_markerNamesIt_nextCleanUpDeletesIt() throws {
        let ids = IDs()
        let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
        let snapshots = try snapshotsWithPreviousCopy(of: a, audio: aAudio)
        var svc = BackupService(context: a, audioDirectoryOverride: aAudio,
                                snapshotLocation: sandbox.snapshotLocation(at: snapshots)).isolated(sandbox)
        svc.saveFault = { InjectedFault() }
        svc.safetyCopyFault = { $0 == .trust ? nil : InjectedFault() }   // the move aside and the delete fail
        XCTAssertThrowsError(try svc.restoreReplace(from: container)) { assertApplyFailed($0, "save") }

        let pending = try pendingNames(in: snapshots)
        XCTAssertEqual(pending.count, 1, "the copy stays under its pending name")
        XCTAssertEqual(try names(in: snapshots), ([previousSnapshotName, BackupService.discardMarkerName] + pending).sorted())
        XCTAssertEqual(BackupService.readDiscardMarker(in: snapshots), Set(pending), "the marker names it")
        XCTAssertNil(sandbox.defaults.array(forKey: BackupService.untrustedSnapshotsKey), "nothing on the old list")
        XCTAssertEqual(svc.latestPreRestoreSnapshotURL()?.lastPathComponent, previousSnapshotName,
                       "the undo's source ignores it")

        XCTAssertEqual(BackupService.removeIncompleteSnapshots(at: sandbox.snapshotLocation(at: snapshots)), pending,
                       "the next clean-up deletes the marked copy")
        XCTAssertEqual(try names(in: snapshots), [previousSnapshotName], "and the emptied marker is removed")
    }

    /// An UNMARKED pending copy — a crash before a restore's save — is never deleted: not by the clean-up (which does
    /// delete a MARKED one beside it), and not by an undo, whose own write runs the clean-up again and whose pruning
    /// does delete the strictly-older trusted copy. Its bytes are untouched.
    func testUnmarkedPendingCopy_isNeverDeleted_byTheCleanUpOrTheUndosPruning() throws {
        let ids = IDs()
        let (a, aAudio, _, _) = try makeDeviceAndBackup(ids: ids)
        let snapshots = try snapshotsWithPreviousCopy(of: a, audio: aAudio)
        let unmarked = BackupService.pendingSnapshotPrefix + UUID().uuidString
        let marked = BackupService.pendingSnapshotPrefix + UUID().uuidString
        try makeCopy(unmarked, in: snapshots, text: "the user's only pre-restore data")
        try makeCopy(marked, in: snapshots)
        try makeCopy(olderSnapshotName, in: snapshots)
        try writeMarker("[\"\(marked)\"]", in: snapshots)
        let unmarkedPayload = snapshots.appendingPathComponent("\(unmarked)/\(BackupService.payloadFilename)")

        XCTAssertEqual(BackupService.removeIncompleteSnapshots(at: sandbox.snapshotLocation(at: snapshots)), [marked],
                       "the clean-up deletes only the marked pending copy")
        XCTAssertEqual(try names(in: snapshots), [olderSnapshotName, previousSnapshotName, unmarked].sorted())

        let svc = BackupService(context: a, audioDirectoryOverride: aAudio,
                                snapshotLocation: sandbox.snapshotLocation(at: snapshots),
                                storeURLOverride: try cleanStoreURL()).isolated(sandbox)
        let newCopy = try svc.restoreFromLatestPreRestoreSnapshot()
        XCTAssertEqual(try names(in: snapshots), [newCopy.lastPathComponent, unmarked].sorted(),
                       "the undo pruned every strictly-older trusted copy — and kept the unmarked pending one")
        XCTAssertEqual(try Data(contentsOf: unmarkedPayload), Data("the user's only pre-restore data".utf8),
                       "byte for byte")
    }

    /// THE OLD LIST: a name on `untrustedPreRestoreSnapshots` (written before (du)) stays untrusted — though its folder
    /// sorts as the newest, the line, the undo's source and the pruning skip it — and the clean-up keeps the name while
    /// its folder is there. A restore writes no new name to the list.
    func testOldUntrustedList_aListedCopyStaysUntrusted_andNoNewNameIsWritten() throws {
        let ids = IDs()
        let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
        let snapshots = try snapshotsWithPreviousCopy(of: a, audio: aAudio)
        let listed = "pre-restore-2000000000"                     // newer than any copy written today
        try makeCopy(listed, in: snapshots)
        sandbox.defaults.set([listed], forKey: BackupService.untrustedSnapshotsKey)

        let svc = BackupService(context: a, audioDirectoryOverride: aAudio,
                                snapshotLocation: sandbox.snapshotLocation(at: snapshots),
                                storeURLOverride: try cleanStoreURL()).isolated(sandbox)
        XCTAssertEqual(svc.latestPreRestoreSnapshotDate(), Date(timeIntervalSince1970: 1_000_000_000),
                       "the line skips the listed copy")
        XCTAssertEqual(svc.latestPreRestoreSnapshotURL()?.lastPathComponent, previousSnapshotName,
                       "the undo's source skips it")
        XCTAssertEqual(svc.pruneOldPreRestoreSnapshots(keepLatest: 1), 0, "and it never makes the previous one prunable")
        BackupService.removeIncompleteSnapshots(at: sandbox.snapshotLocation(at: snapshots))
        XCTAssertEqual(sandbox.defaults.stringArray(forKey: BackupService.untrustedSnapshotsKey), [listed],
                       "the clean-up keeps the name while its folder is there")

        let snapshot = try svc.restoreReplace(from: container)
        XCTAssertEqual(svc.latestPreRestoreSnapshotURL()?.lastPathComponent, snapshot.lastPathComponent,
                       "after a restore, its own copy — not the listed one — is the undo's source")
        XCTAssertEqual(sandbox.defaults.stringArray(forKey: BackupService.untrustedSnapshotsKey), [listed],
                       "the restore wrote no new name to the old list")
        XCTAssertTrue(try names(in: snapshots).contains(listed), "and the listed copy is still there")
    }

    /// A discard marker that can't be trusted deletes NOTHING — not the pending copy it seems to name, not anything
    /// else — and is left as it was: not JSON, not an array of strings, or any name in it not EXACTLY
    /// `pending-pre-restore-<UUID>` (one such name spoils the whole marker).
    func testCleanUp_malformedMarker_deletesNothing() throws {
        let pending = BackupService.pendingSnapshotPrefix + UUID().uuidString
        let markers = [
            "not json \(pending)",
            "{\"names\": [\"\(pending)\"]}",
            "[1]",
            "[\"\(pending)\", \"\(previousSnapshotName)\"]",
            "[\"\(pending)\", \"pending-pre-restore-not-a-uuid\"]",
            "[\"\(pending)\", \"../\(pending)\"]",
            "[\"\(pending)\"",
        ]
        for marker in markers {
            let dir = try makeTempDir()
            try makeCopy(pending, in: dir)
            try makeCopy(previousSnapshotName, in: dir)
            try writeMarker(marker, in: dir)
            let before = try names(in: dir)

            XCTAssertNil(BackupService.readDiscardMarker(in: dir), "malformed: \(marker)")
            XCTAssertEqual(BackupService.removeIncompleteSnapshots(at: sandbox.snapshotLocation(at: dir)), [],
                           "a malformed marker deletes nothing: \(marker)")
            XCTAssertEqual(try names(in: dir), before, "everything kept: \(marker)")
            XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent(BackupService.discardMarkerName)),
                           Data(marker.utf8), "the marker is left as it was: \(marker)")
        }
    }

    /// The restore SAVED, but its copy couldn't be given the trusted name: the restore still succeeds (nothing after
    /// the save throws), the copy is KEPT under its pending name — the user's pre-restore data — and an undo then
    /// prunes nothing, since no newer trusted copy exists.
    func testUndo_savedButItsCopyCantBeTrusted_copyKeptPending_andNothingIsPruned() throws {
        let ids = IDs()
        let (a, aAudio, _, _) = try makeDeviceAndBackup(ids: ids)
        let snapshots = try snapshotsWithPreviousCopy(of: a, audio: aAudio)
        try makeCopy(olderSnapshotName, in: snapshots)
        var svc = BackupService(context: a, audioDirectoryOverride: aAudio,
                                snapshotLocation: sandbox.snapshotLocation(at: snapshots),
                                storeURLOverride: try cleanStoreURL()).isolated(sandbox)
        svc.safetyCopyFault = { $0 == .trust ? InjectedFault() : nil }

        let copy = try svc.restoreFromLatestPreRestoreSnapshot()
        XCTAssertTrue(copy.lastPathComponent.hasPrefix(BackupService.pendingSnapshotPrefix),
                      "the copy is kept under its pending name: \(copy.lastPathComponent)")
        XCTAssertEqual(try names(in: snapshots), [olderSnapshotName, previousSnapshotName, copy.lastPathComponent].sorted(),
                       "nothing pruned, nothing deleted, no marker")
        XCTAssertEqual(svc.latestPreRestoreSnapshotURL()?.lastPathComponent, previousSnapshotName,
                       "the pending copy is not trusted")
    }

    /// THE CLOCK ((du), the review's finding 1): a trusted copy is dated a day AHEAD of now — the device clock was set
    /// ahead for a restore, then put back. A restore then an Undo: the restore's own copy (the device's data from
    /// before it) still sorts as the newest, so it is the line's and the Undo's source — not the future-dated copy —
    /// and the Undo's own new copy survives its pruning. Named `pre-restore-<now>`, the restore's copy would sort older:
    /// the Undo would restore the future-dated copy and prune the restore's own copy, the user's data, for good.
    func testRestoreThenUndo_afterAFutureDatedCopy_undoRestoresTheRestoresOwnCopy_andItsOwnCopySurvives() throws {
        let ids = IDs()
        let (a, aAudio, container, source) = try makeDeviceAndBackup(ids: ids)
        let original = try fingerprint(a)
        let snapshots = try makeTempDir()
        let future = Int(Date().timeIntervalSince1970) + 86_400
        let futureName = BackupService.trustedSnapshotPrefix + "\(future)"
        try BackupService(context: source, includeAudio: true).isolated(sandbox)
            .exportContainer(to: snapshots.appendingPathComponent(futureName, isDirectory: true))
        let svc = BackupService(context: a, audioDirectoryOverride: aAudio,
                                snapshotLocation: sandbox.snapshotLocation(at: snapshots),
                                storeURLOverride: try cleanStoreURL()).isolated(sandbox)

        let restoresCopy = try svc.restoreReplace(from: container)
        XCTAssertGreaterThan(Int(restoresCopy.lastPathComponent.dropFirst(BackupService.trustedSnapshotPrefix.count)) ?? 0,
                             future, "the restore's copy sorts after the future-dated one: \(restoresCopy.lastPathComponent)")
        XCTAssertEqual(svc.latestPreRestoreSnapshotURL()?.lastPathComponent, restoresCopy.lastPathComponent,
                       "the Undo's source is the restore's own copy, not the future-dated one")

        let undosCopy = try svc.restoreFromLatestPreRestoreSnapshot()
        XCTAssertEqual(try fingerprint(a), original, "the Undo restored the device's data from before the restore")
        XCTAssertEqual(try names(in: snapshots), [undosCopy.lastPathComponent],
                       "the Undo's own copy survives its pruning; the older ones are pruned")
        XCTAssertEqual(svc.latestPreRestoreSnapshotURL()?.lastPathComponent, undosCopy.lastPathComponent)
    }

    /// The pruning never deletes the copy it is told to protect — the copy the Undo just wrote — whatever the sort
    /// order: here it is the OLDEST trusted copy, yet it survives `keepLatest: 1`, beside the newest.
    func testPrune_neverDeletesTheUndosOwnCopy_whateverTheSortOrder() throws {
        let snapshots = try makeTempDir()
        let undosOwn = "pre-restore-1000000100", middle = "pre-restore-1000000200", newest = "pre-restore-1000000300"
        for name in [undosOwn, middle, newest] { try makeCopy(name, in: snapshots) }
        let svc = BackupService(context: try makeStore(), snapshotLocation: sandbox.snapshotLocation(at: snapshots))
            .isolated(sandbox)

        XCTAssertEqual(svc.pruneOldPreRestoreSnapshots(keepLatest: 1,
                                                       protecting: snapshots.appendingPathComponent(undosOwn)), 1)
        XCTAssertEqual(try names(in: snapshots), [undosOwn, newest].sorted(),
                       "the Undo's own copy is kept though it sorts oldest; only the strictly-older other one is pruned")
    }

    // MARK: - A symlinked recording in a backup is never imported

    func testImportAndRestore_symlinkedAudioEntry_isSkipped_targetUntouched() throws {
        let ids = IDs()
        let (_, _, container, _) = try makeDeviceAndBackup(ids: ids)
        let target = try makeTempDir().appendingPathComponent("target.m4a")
        try Data("TARGET".utf8).write(to: target)
        let entry = container.appendingPathComponent("VoiceNotes/\(ids.noteAudio)")
        try FileManager.default.removeItem(at: entry)
        try FileManager.default.createSymbolicLink(at: entry, withDestinationURL: target)

        // Import (merge) into an empty device.
        let importAudio = try makeTempDir()
        try BackupService(context: try makeStore(),
                          audioDirectoryOverride: importAudio).isolated(sandbox).importContainer(at: container)
        XCTAssertEqual(try names(in: importAudio), [ids.sessionAudio], "import: the symlinked entry is skipped")

        // Restore into an empty device.
        let restoreAudio = try makeTempDir()
        try BackupService(context: try makeStore(), audioDirectoryOverride: restoreAudio,
                          snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir())).isolated(sandbox).restoreReplace(from: container)
        XCTAssertEqual(try names(in: restoreAudio), [ids.sessionAudio], "restore: the symlinked entry is skipped")

        XCTAssertEqual(try Data(contentsOf: target), Data("TARGET".utf8), "the link's target is untouched")
    }

    // MARK: - The single save itself fails

    func testRestore_saveFails_throws_andNothingChanges() throws {
        let ids = IDs()
        let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
        let store = try fingerprint(a), files = try audioFingerprint(aAudio)
        let snapshots = try makeTempDir()
        var svc = BackupService(context: a, audioDirectoryOverride: aAudio,
                                snapshotLocation: sandbox.snapshotLocation(at: snapshots)).isolated(sandbox)
        svc.saveFault = { InjectedFault() }

        XCTAssertThrowsError(try svc.restoreReplace(from: container)) { assertApplyFailed($0, "save") }
        XCTAssertEqual(try names(in: snapshots), [], "the failed attempt's safety copy is gone")
        try assertNothingChanged(a, audio: aAudio, store: store, files: files, "save failed")
    }

    // MARK: - Import-merge is all or nothing ((dy))

    /// The device ("A", ids `old`) and a backup container holding the SAME ids with other content ("B") plus
    /// NEW ids ("N") in every model — so an import must skip the first and add the second. The backup's
    /// settings differ from the device's; leaves the DEVICE's settings in UserDefaults.
    private func makeDeviceAndMergeBackup(old: IDs, new: IDs) throws -> (device: ModelContext, audio: URL, container: URL) {
        let b = try makeStore()
        let bAudio = try makeTempDir()
        try seed(b, ids: old, tag: "B", audioDir: bAudio)
        try seed(b, ids: new, tag: "N", audioDir: bAudio)
        write(backupSettings)
        let container = try makeTempDir().appendingPathComponent("container", isDirectory: true)
        try BackupService(context: b, includeAudio: true,
                          audioDirectoryOverride: bAudio).isolated(sandbox).exportContainer(to: container)

        let a = try makeStore()
        let aAudio = try makeTempDir()
        try seed(a, ids: old, tag: "A", audioDir: aAudio)
        write(deviceSettings)
        return (a, aAudio, container)
    }

    /// The import threw `ImportError.applyFailed` — the rolled-back failure — with the approved alert message.
    private func assertImportFailed(_ error: Error, _ label: String,
                                    file: StaticString = #filePath, line: UInt = #line) {
        guard case BackupService.ImportError.applyFailed = error else {
            return XCTFail("\(label): expected ImportError.applyFailed, got \(error)", file: file, line: line)
        }
        XCTAssertEqual(error.localizedDescription, "The backup couldn't be imported. Nothing was changed.",
                       "\(label): the alert's message", file: file, line: line)
    }

    /// One "existing" fetch fails, for each of the eight models in turn → the import throws, and every model's
    /// rows (count AND content), the audio and the settings are unchanged — also after an extra save(). Under
    /// the old `try?`, the failed fetch read as "none exists": every backup row was inserted (same-id
    /// duplicates, and the custom exercise overwritten), the settings were already written, and autosave could
    /// commit the inserts after "Import Failed".
    func testImport_existingFetchFails_forEachModel_throws_andNothingChanges() throws {
        for model in backedUpModels {
            let label = "import's existing fetch of \(model)"
            let (a, aAudio, container) = try makeDeviceAndMergeBackup(old: IDs(), new: IDs())
            let store = try fingerprint(a), files = try audioFingerprint(aAudio)
            var svc = BackupService(context: a, audioDirectoryOverride: aAudio).isolated(sandbox)
            svc.fetchFault = fault(model, in: .apply)

            XCTAssertThrowsError(try svc.importContainer(at: container), "\(label): the import stops") {
                assertImportFailed($0, label)
            }
            try assertNothingChanged(a, audio: aAudio, store: store, files: files, label)
        }
    }

    /// The custom exercise's id is UNIQUE, so a same-id insert is an UPSERT: a failed "existing" fetch must
    /// never let the backup's version replace the user's current one.
    func testImport_customExerciseFetchFails_neverOverwritesTheUsersCustomExercise() throws {
        let old = IDs()
        let (a, aAudio, container) = try makeDeviceAndMergeBackup(old: old, new: IDs())
        var svc = BackupService(context: a, audioDirectoryOverride: aAudio).isolated(sandbox)
        svc.fetchFault = fault(CustomExercise.self, in: .apply)

        XCTAssertThrowsError(try svc.importContainer(at: container)) { assertImportFailed($0, "custom fetch") }
        try a.save()   // what autosave would do next
        let customs = try ModelContext(a.container).fetch(FetchDescriptor<CustomExercise>())
        XCTAssertEqual(customs.map(\.id), [old.custom], "still exactly the user's one custom exercise")
        XCTAssertEqual(customs.first?.name, "custom A", "the user's version, not the backup's")
    }

    /// The ONE save fails → nothing changes: the rows, the audio and the settings — for a container AND for a
    /// single `.json` payload (whose settings used to be written before the save).
    func testImport_saveFails_throws_andNothingChanges_containerAndJSON() throws {
        for form in ["container", "json"] {
            let (a, aAudio, container) = try makeDeviceAndMergeBackup(old: IDs(), new: IDs())
            let store = try fingerprint(a), files = try audioFingerprint(aAudio)
            var svc = BackupService(context: a, audioDirectoryOverride: aAudio).isolated(sandbox)
            svc.saveFault = { InjectedFault() }

            if form == "container" {
                XCTAssertThrowsError(try svc.importContainer(at: container), "\(form): the import stops") {
                    assertImportFailed($0, form)
                }
            } else {
                let json = try Data(contentsOf: container.appendingPathComponent(BackupService.payloadFilename))
                XCTAssertThrowsError(try svc.importData(from: json), "\(form): the import stops") {
                    assertImportFailed($0, form)
                }
            }
            try assertNothingChanged(a, audio: aAudio, store: store, files: files, "\(form) import, save failed")
        }
    }

    /// A successful import adds exactly what it always did: the backup's NEW rows in every model (not the turn
    /// log, which a backup doesn't carry), never a same-id row — the user's versions stay — in ONE save; the
    /// new owners' recordings (the existing same-name ones untouched); and the backup's settings.
    func testImport_success_addsExactlyTheNewRows_inOneSave_thenAudioAndSettings() throws {
        let old = IDs(), new = IDs()
        let (a, aAudio, container) = try makeDeviceAndMergeBackup(old: old, new: new)

        // Expected: the device's rows, plus the NEW ids' rows as a store holding only them reads them.
        let onlyNew = try makeStore()
        try seed(onlyNew, ids: new, tag: "N", audioDir: try makeTempDir())
        var expected = try fingerprint(a)
        for (model, rows) in try fingerprint(onlyNew) where model != "AgentTurn" {
            expected[model] = ((expected[model] ?? []) + rows).sorted()
        }
        var expectedFiles = try audioFingerprint(aAudio)
        expectedFiles[new.sessionAudio] = Data("audio session N".utf8)
        expectedFiles[new.noteAudio] = Data("audio note N".utf8)
        write(deviceSettings)   // the seed above doesn't touch settings; keep the device's before the import

        nonisolated(unsafe) var saves = 0
        let observer = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil,
                                                              queue: nil) { _ in saves += 1 }
        try BackupService(context: a, audioDirectoryOverride: aAudio).isolated(sandbox).importContainer(at: container)
        NotificationCenter.default.removeObserver(observer)

        XCTAssertEqual(saves, 1, "the import's rows are committed by ONE save")
        XCTAssertEqual(try fingerprint(a), expected, "every model: the device's rows plus exactly the new ones")
        XCTAssertEqual(try fingerprint(ModelContext(a.container)), expected, "and that is what is committed")
        XCTAssertEqual(try a.fetch(FetchDescriptor<CustomExercise>()).first { $0.id == old.custom }?.name,
                       "custom A", "a same-id custom exercise keeps the user's version")
        XCTAssertEqual(try audioFingerprint(aAudio), expectedFiles,
                       "the new owners' recordings added; the existing same-name ones untouched")
        XCTAssertEqual(readSettings(), backupSettings, "the backup's settings, after the save")
    }

    /// Import NEVER overwrites a recording: the device already has a file named like the backup's NEW note's
    /// recording (`<note id>.m4a`), with different bytes and no owner row yet. The import adds the note's row,
    /// keeps the device's bytes exactly, and still adds the other new recording. The placement itself refuses
    /// an existing destination — there is no separate look-before — so placing with replace (as restore does)
    /// would overwrite it.
    func testImport_existingSameNameRecording_isNeverOverwritten() throws {
        let new = IDs()
        let (a, aAudio, container) = try makeDeviceAndMergeBackup(old: IDs(), new: new)
        let deviceBytes = Data("the device's own recording".utf8)
        try deviceBytes.write(to: aAudio.appendingPathComponent(new.noteAudio))

        try BackupService(context: a, audioDirectoryOverride: aAudio).isolated(sandbox).importContainer(at: container)

        XCTAssertEqual(try Data(contentsOf: aAudio.appendingPathComponent(new.noteAudio)), deviceBytes,
                       "the existing same-name recording's bytes are untouched")
        XCTAssertEqual(try Data(contentsOf: aAudio.appendingPathComponent(new.sessionAudio)),
                       Data("audio session N".utf8), "the other new recording is still added")
        let noteID = new.note
        XCTAssertEqual(try a.fetch(FetchDescriptor<ExerciseNote>(predicate: #Predicate { $0.id == noteID })).count,
                       1, "the note's row is imported")
        XCTAssertEqual(try names(in: aAudio).filter { $0.hasPrefix(".") }, [], "no staged copy is left behind")
    }

    /// The "Import Failed" alert's messages: a rolled-back failure says nothing changed; a payload that can't be
    /// decoded throws before anything is touched and keeps its own (system) message — never wrapped.
    func testImportFailedAlert_messages() throws {
        XCTAssertEqual(BackupService.ImportError.applyFailed(InjectedFault()).localizedDescription,
                       "The backup couldn't be imported. Nothing was changed.")
        let a = try makeStore()
        XCTAssertThrowsError(try BackupService(context: a).isolated(sandbox)
            .importData(from: Data("not a backup".utf8))) { error in
            XCTAssertFalse(error is BackupService.ImportError, "an undecodable payload is not wrapped: \(error)")
            XCTAssertNotEqual(error.localizedDescription, "The backup couldn't be imported. Nothing was changed.")
        }
    }

    // MARK: - Refused while a workout is in progress

    /// Add an in-progress workout, with one logged set, to `ctx`.
    private func startWorkout(in ctx: ModelContext) throws {
        let sid = UUID()
        ctx.insert(WorkoutSession(id: sid, dayKey: "2026-10-16", status: "active"))
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: "squat", variationKey: "squat|v-active",
                              externalLoadKg: 120, reps: 3, orderIndex: 1))
        try ctx.save()
    }

    private func assertWorkoutInProgress(_ error: Error, _ label: String,
                                         file: StaticString = #filePath, line: UInt = #line) {
        guard case BackupService.RestoreError.workoutInProgress = error else {
            return XCTFail("\(label): expected workoutInProgress, got \(error)", file: file, line: line)
        }
        XCTAssertEqual(error.localizedDescription,
                       "Finish or discard your current workout before restoring a backup.",
                       "\(label): the approved message", file: file, line: line)
    }

    func testRestore_workoutInProgress_isRefused_andNothingChanges() throws {
        let ids = IDs()
        let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
        try startWorkout(in: a)
        let store = try fingerprint(a), files = try audioFingerprint(aAudio)
        let snapshots = try makeTempDir()

        XCTAssertThrowsError(try BackupService(context: a, audioDirectoryOverride: aAudio,
                                               snapshotLocation: sandbox.snapshotLocation(at: snapshots)).isolated(sandbox)
            .restoreReplace(from: container)) { assertWorkoutInProgress($0, "restore") }
        XCTAssertEqual(try names(in: snapshots), [], "no safety copy was written")
        XCTAssertEqual(try a.fetch(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "active" })).count, 1, "the workout in progress is still there")
        try assertNothingChanged(a, audio: aAudio, store: store, files: files, "workout in progress")
    }

    func testUndo_workoutInProgress_isRefused_andNothingChanges() throws {
        let ids = IDs()
        let (a, aAudio, _, _) = try makeDeviceAndBackup(ids: ids)
        let snapshots = try snapshotsWithPreviousCopy(of: a, audio: aAudio)
        try startWorkout(in: a)
        let store = try fingerprint(a), files = try audioFingerprint(aAudio)

        let svc = BackupService(context: a, audioDirectoryOverride: aAudio,
                                snapshotLocation: sandbox.snapshotLocation(at: snapshots)).isolated(sandbox)
        XCTAssertThrowsError(try svc.restoreFromLatestPreRestoreSnapshot()) { assertWorkoutInProgress($0, "undo") }
        XCTAssertEqual(try names(in: snapshots), [previousSnapshotName], "no new copy, nothing pruned")
        try assertNothingChanged(a, audio: aAudio, store: store, files: files, "undo, workout in progress")
    }

    /// The check every Settings entry point makes before its confirmation, file picker or iCloud download
    /// (`SettingsView.restoreAllowed()` calls exactly this; the buttons' wiring itself is view code).
    func testEntryPointCheck_refusesOnlyWhileAWorkoutIsInProgress() throws {
        let ctx = try makeStore()
        XCTAssertNoThrow(try BackupService(context: ctx).isolated(sandbox).refuseIfWorkoutInProgress(), "an empty store")
        try seed(ctx, ids: IDs(), tag: "A", audioDir: try makeTempDir())
        XCTAssertNoThrow(try BackupService(context: ctx).isolated(sandbox).refuseIfWorkoutInProgress(), "finished workouts only")

        try startWorkout(in: ctx)
        XCTAssertThrowsError(try BackupService(context: ctx).isolated(sandbox).refuseIfWorkoutInProgress()) {
            assertWorkoutInProgress($0, "entry point")
        }

        // Can't tell (the check's own fetch fails) → refused too, never let through.
        var failing = BackupService(context: try makeStore()).isolated(sandbox)
        failing.fetchFault = fault(WorkoutSession.self, in: .preflight)
        XCTAssertThrowsError(try failing.refuseIfWorkoutInProgress()) { error in
            guard case BackupService.RestoreError.applyFailed = error else {
                return XCTFail("expected applyFailed, got \(error)")
            }
        }
    }

    func testRestore_noWorkoutInProgress_restoresAsBefore() throws {
        let ids = IDs()
        let (a, aAudio, container, source) = try makeDeviceAndBackup(ids: ids)
        var expected = try fingerprint(source)
        expected["AgentTurn"] = try fingerprint(a)["AgentTurn"]

        XCTAssertNoThrow(try BackupService(context: a, audioDirectoryOverride: aAudio,
                                           snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir())).isolated(sandbox)
            .restoreReplace(from: container))
        XCTAssertEqual(try fingerprint(a), expected, "the backup replaced the data, as before")
    }

    // MARK: - After a store recovery, a restore keeps every listed recording ((dm), VN4 amended 2026-10-19)

    /// A store folder whose store a real recovery set aside, listing `voiceNotes` as it was then; the fresh store
    /// file is back in place. Returns the store's URL, for `storeURLOverride`.
    private func recoveredStoreFolder(listing voiceNotes: URL, timestamp: Int = 1_797_000_000) throws -> URL {
        let folder = try makeTempDir()
        let store = folder.appendingPathComponent("default.store")
        try Data([0x01]).write(to: store)
        XCTAssertEqual(FitLogApp.preserveCorruptStore(at: store, voiceNotesDirectory: voiceNotes, timestamp: timestamp),
                       timestamp)
        try Data([0x02]).write(to: store)
        return store
    }

    /// The side finding: after a recovery, a restore keeps a LISTED recording the backup doesn't name, and still
    /// removes an UNLISTED one, as before.
    func testRestore_afterRecovery_keepsAListedRecording_removesAnUnlistedOne() throws {
        let ids = IDs()
        let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
        let listed = "\(UUID().uuidString).m4a"                  // its owner is in the store set aside
        try Data("listed".utf8).write(to: aAudio.appendingPathComponent(listed))
        let store = try recoveredStoreFolder(listing: aAudio)
        let unlisted = "\(UUID().uuidString).m4a"                // made after the recovery, owned by nothing
        try Data("unlisted".utf8).write(to: aAudio.appendingPathComponent(unlisted))

        try BackupService(context: a, audioDirectoryOverride: aAudio, snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir()),
                          storeURLOverride: store).isolated(sandbox).restoreReplace(from: container)

        XCTAssertEqual(try audioFingerprint(aAudio), [
            ids.sessionAudio: Data("audio session A".utf8),   // on the list: never replaced by the backup's copy
            ids.noteAudio: Data("audio note A".utf8),         // on the list: never replaced
            listed: Data("listed".utf8),
        ], "every listed recording kept as it was; the unlisted one removed")
    }

    /// A set-aside store with no list → the restore removes NO old recording and replaces none; the store is restored.
    func testRestore_afterRecovery_setAsideStoreWithoutAList_removesNoOldRecording() throws {
        let ids = IDs()
        let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
        let store = try recoveredStoreFolder(listing: aAudio)
        let folder = store.deletingLastPathComponent()
        try Data([0x03]).write(to: folder.appendingPathComponent("default.store.corrupt-1798000000"))   // no list
        let unowned = "\(UUID().uuidString).m4a"
        try Data("unowned".utf8).write(to: aAudio.appendingPathComponent(unowned))

        try BackupService(context: a, audioDirectoryOverride: aAudio, snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir()),
                          storeURLOverride: store).isolated(sandbox).restoreReplace(from: container)

        XCTAssertEqual(try audioFingerprint(aAudio), [
            ids.sessionAudio: Data("audio session A".utf8),
            ids.noteAudio: Data("audio note A".utf8),
            unowned: Data("unowned".utf8),
        ], "nothing old removed or replaced while a set-aside store has no list")
        XCTAssertEqual(try a.fetch(FetchDescriptor<WorkoutSession>()).map { $0.note }, ["session B"],
                       "the store itself is still restored")
    }

    /// A malformed list counts as no list → nothing old removed.
    func testRestore_afterRecovery_malformedList_removesNoOldRecording() throws {
        let ids = IDs()
        let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
        let store = try recoveredStoreFolder(listing: aAudio)
        try Data("FitLog recordings list\nversion 1\ncount 9\nend\n".utf8).write(
            to: store.deletingLastPathComponent().appendingPathComponent("default.store.corrupt-1797000000.recordings"))
        let unowned = "\(UUID().uuidString).m4a"
        try Data("unowned".utf8).write(to: aAudio.appendingPathComponent(unowned))

        try BackupService(context: a, audioDirectoryOverride: aAudio, snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir()),
                          storeURLOverride: store).isolated(sandbox).restoreReplace(from: container)

        XCTAssertTrue(FileManager.default.fileExists(atPath: aAudio.appendingPathComponent(unowned).path))
    }

    /// THE REVIEW'S CASE: the device's take of a listed recording is NEWER than the backup's — a re-record after the
    /// backup, then a store failure, then a restore of the older backup. The device's take is kept, byte for byte;
    /// an unlisted same-name recording is still replaced, as before.
    func testRestore_afterRecovery_keepsTheDevicesNewerListedRecording_byteForByte() throws {
        let ids = IDs()
        let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
        let newer = Data("audio note NEWER — re-recorded after the backup".utf8)
        try newer.write(to: aAudio.appendingPathComponent(ids.noteAudio))
        // The recovery lists the note's recording only; the session's recording appears after it.
        let sessionTake = try Data(contentsOf: aAudio.appendingPathComponent(ids.sessionAudio))
        try FileManager.default.removeItem(at: aAudio.appendingPathComponent(ids.sessionAudio))
        let store = try recoveredStoreFolder(listing: aAudio)
        try sessionTake.write(to: aAudio.appendingPathComponent(ids.sessionAudio))

        try BackupService(context: a, audioDirectoryOverride: aAudio, snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir()),
                          storeURLOverride: store).isolated(sandbox).restoreReplace(from: container)

        XCTAssertEqual(try audioFingerprint(aAudio), [
            ids.noteAudio: newer,                                   // listed: the device's newer take kept
            ids.sessionAudio: Data("audio session B".utf8),         // unlisted: replaced by the backup's, as before
        ], "the listed recording is never replaced; nothing staged is left")
        XCTAssertEqual(try a.fetch(FetchDescriptor<ExerciseNote>()).first?.audioPath, ids.noteAudio,
                       "the restored note still names its recording")
    }

    /// The same while a recovery is UNSURE (a set-aside store without a list): no recording is replaced at all.
    func testRestore_afterRecovery_unsure_keepsTheDevicesNewerRecording_byteForByte() throws {
        let ids = IDs()
        let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
        let newer = Data("audio note NEWER — re-recorded after the backup".utf8)
        try newer.write(to: aAudio.appendingPathComponent(ids.noteAudio))
        let folder = try makeTempDir()
        let store = folder.appendingPathComponent("default.store")
        try Data([0x01]).write(to: store)
        try Data([0x02]).write(to: folder.appendingPathComponent("default.store.corrupt-1798000000"))   // no list
        let deviceFiles = try audioFingerprint(aAudio)

        try BackupService(context: a, audioDirectoryOverride: aAudio, snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir()),
                          storeURLOverride: store).isolated(sandbox).restoreReplace(from: container)

        XCTAssertEqual(try audioFingerprint(aAudio), deviceFiles,
                       "unsure: every device recording kept byte for byte — none replaced, none removed")
        XCTAssertEqual(try a.fetch(FetchDescriptor<WorkoutSession>()).map { $0.note }, ["session B"],
                       "the store itself is still restored")
    }

    /// After a restore brings back a listed owner, deleting it (the funnel) or re-recording it (the one-step replace)
    /// changes the live recording — but the recovery's copy beside the set-aside store keeps the set-aside store's take.
    func testAfterRestore_deleteOrReRecordAListedOwner_leavesTheSetAsideCopyUntouched() throws {
        let ids = IDs()
        let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
        let setAsideTake = try Data(contentsOf: aAudio.appendingPathComponent(ids.noteAudio))      // "audio note A"
        let store = try recoveredStoreFolder(listing: aAudio)
        let copy = store.deletingLastPathComponent()
            .appendingPathComponent("default.store.corrupt-1797000000.VoiceNotes/\(ids.noteAudio)")
        XCTAssertEqual(try Data(contentsOf: copy), setAsideTake, "test setup: the recovery copied the take")

        try BackupService(context: a, audioDirectoryOverride: aAudio, snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir()),
                          storeURLOverride: store).isolated(sandbox).restoreReplace(from: container)   // the note's owner is back

        // Re-record: the new take replaces the live file in one step.
        let temp = try makeTempDir().appendingPathComponent("take.m4a")
        try Data("a new take".utf8).write(to: temp)
        try VoiceNoteStore.placeRecording(from: temp, at: aAudio.appendingPathComponent(ids.noteAudio))
        XCTAssertEqual(try Data(contentsOf: aAudio.appendingPathComponent(ids.noteAudio)), Data("a new take".utf8))
        XCTAssertEqual(try Data(contentsOf: copy), setAsideTake, "a re-record never touches the set-aside copy")

        // Delete: the funnel removes the live file — looking beside this test's own store, never the real one.
        VoiceNoteStore.deleteAudio(forId: ids.note, in: aAudio, recoveryStore: .at(store))
        XCTAssertFalse(FileManager.default.fileExists(atPath: aAudio.appendingPathComponent(ids.noteAudio).path))
        XCTAssertEqual(try Data(contentsOf: copy), setAsideTake, "a delete never touches the set-aside copy")
    }

    /// One restore reads the recovery check exactly ONCE, and both the placement and the removal act on that answer.
    func testRestore_readsTheRecoveryCheckExactlyOnce_andBothStepsUseIt() throws {
        let ids = IDs()
        let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
        let orphan = "\(UUID().uuidString).m4a"
        try Data("orphan".utf8).write(to: aAudio.appendingPathComponent(orphan))
        nonisolated(unsafe) var reads = 0
        var svc = BackupService(context: a, audioDirectoryOverride: aAudio, snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir()),
                                storeURLOverride: try cleanStoreURL()).isolated(sandbox)
        svc.recoveryCheckReader = { _ in
            reads += 1
            return .clear(listed: [ids.noteAudio, orphan])   // as if a recovery had listed these two
        }

        try svc.restoreReplace(from: container)

        XCTAssertEqual(reads, 1, "the recovery check is read exactly once per restore")
        XCTAssertEqual(try audioFingerprint(aAudio), [
            ids.noteAudio: Data("audio note A".utf8),         // listed: the placement didn't replace it
            ids.sessionAudio: Data("audio session B".utf8),   // unlisted: replaced as before
            orphan: Data("orphan".utf8),                      // listed: the removal kept it
        ])
    }

    /// While unsure, a backup recording with NO same-name file on the device still goes in — only replacing is refused.
    func testRestore_afterRecovery_unsure_aBackupRecordingWithNoSameNameFile_stillGoesIn() throws {
        let ids = IDs()
        let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
        try FileManager.default.removeItem(at: aAudio.appendingPathComponent(ids.sessionAudio))
        let folder = try makeTempDir()
        let store = folder.appendingPathComponent("default.store")
        try Data([0x01]).write(to: store)
        try Data([0x02]).write(to: folder.appendingPathComponent("default.store.corrupt-1798000000"))   // no list

        try BackupService(context: a, audioDirectoryOverride: aAudio, snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir()),
                          storeURLOverride: store).isolated(sandbox).restoreReplace(from: container)

        XCTAssertEqual(try audioFingerprint(aAudio), [
            ids.sessionAudio: Data("audio session B".utf8),   // no file of that name: the backup's copy goes in
            ids.noteAudio: Data("audio note A".utf8),         // one exists: kept
        ])
    }

    /// A WRONG store location ((dn), operator decisions 2026-10-20) — its folder exists, the store file doesn't — reads
    /// as UNSURE, never clear: the restore replaces and removes no old recording (read as clear, it would replace the
    /// device's newer take and remove the orphan); the store itself is still restored.
    func testRestore_storeFileMissingAtTheLocation_readsAsUnsure_replacesAndRemovesNothing() throws {
        let ids = IDs()
        let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
        try Data("audio note NEWER — re-recorded after the backup".utf8)
            .write(to: aAudio.appendingPathComponent(ids.noteAudio))
        let orphan = "\(UUID().uuidString).m4a"
        try Data("orphan".utf8).write(to: aAudio.appendingPathComponent(orphan))
        let wrong = try makeTempDir().appendingPathComponent("default.store")   // the folder exists; no store file
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: wrong), .unsure, "a missing store file is never clear")
        let deviceFiles = try audioFingerprint(aAudio)

        try BackupService(context: a, audioDirectoryOverride: aAudio, snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir()),
                          storeURLOverride: wrong).isolated(sandbox).restoreReplace(from: container)

        XCTAssertEqual(try audioFingerprint(aAudio), deviceFiles,
                       "every device recording kept byte for byte — none replaced, none removed")
        XCTAssertEqual(try a.fetch(FetchDescriptor<WorkoutSession>()).map { $0.note }, ["session B"],
                       "the store itself is still restored")
    }

    /// An in-memory store reads as UNSURE ((dm), the same as the sweep): with no store folder to look in, a restore
    /// replaces and removes nothing.
    func testRestore_inMemoryStore_noOverride_readsAsUnsure_replacesAndRemovesNothing() throws {
        let ids = IDs()
        let (a, aAudio, container, _) = try makeDeviceAndBackup(ids: ids)
        XCTAssertNil(RecoveryRecordingsList.storeURL(of: a.container.configurations.first),
                     "an in-memory store has no store file to look beside")
        let orphan = "\(UUID().uuidString).m4a"
        try Data("orphan".utf8).write(to: aAudio.appendingPathComponent(orphan))
        let deviceFiles = try audioFingerprint(aAudio)

        try BackupService(context: a, audioDirectoryOverride: aAudio,
                          snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir())).isolated(sandbox)
            .restoreReplace(from: container)

        XCTAssertEqual(try audioFingerprint(aAudio), deviceFiles)
    }

    // MARK: - The Restore Failed alert's messages

    func testRestoreFailedAlert_messages() {
        XCTAssertEqual(BackupService.RestoreError.applyFailed(InjectedFault()).localizedDescription,
                       "The backup couldn't be applied. Nothing was changed.")
        XCTAssertEqual(BackupService.RestoreError.workoutInProgress.localizedDescription,
                       "Finish or discard your current workout before restoring a backup.",
                       "the 'Finish Your Workout First' alert's message")
        // The existing messages stay as they are.
        XCTAssertEqual(BackupService.RestoreError.seatbeltFailed(InjectedFault()).localizedDescription,
                       "Couldn't create a safety backup of your current data, so the restore was cancelled. "
                       + "Nothing was changed.")
        XCTAssertEqual(BackupService.RestoreError.unreadableContainer.localizedDescription,
                       "This backup couldn't be read — it may be incomplete or corrupted. "
                       + "Your current data was not changed.")
        XCTAssertEqual(BackupService.RestoreError.unsupportedVersion("3.0").localizedDescription,
                       "This backup (format 3.0) predates full restore. Use Import to merge its "
                       + "history instead. Your current data was not changed.")
        XCTAssertEqual(BackupService.RestoreError.unsupportedVersion("9.0").localizedDescription,
                       "This backup format (9.0) isn't supported for restore. Your current data was not changed.")
    }
}
