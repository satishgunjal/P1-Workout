import XCTest
import SwiftData
@testable import FitLog

/// Backup format v4.0 (Phase 3, Backup gate B1): full-restore container round-trip, 3.0 back-compat,
/// audio opt-in, filename-safety, and skip-existing for the new model types. Uses full-schema
/// in-memory stores + temp container dirs + `audioDirectoryOverride` so audio round-trips WITHOUT
/// touching the real `Application Support/VoiceNotes/` — every service is `.isolated(sandbox)` ((ga)).
/// `@MainActor` (added 2026-08-22, Build 6b): the types this exercises are main-actor-isolated,
/// so their `Equatable`/`Codable` conformances cannot be used from a nonisolated context — an
/// ERROR under the Swift 6 language mode. Running the tests on the actor that owns the code under
/// test is the correct isolation, not a suppression, and matches every test class written since.
@MainActor
final class BackupFormatTests: XCTestCase {

    private func makeStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("BackupFormatTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    /// This test's own settings suite and recordings and safety-copy folders ((ga)) — every `BackupService` here is
    /// `.isolated(sandbox)`, so a test never reads or writes the app's real settings or folders (on a phone, the
    /// user's). The suite starts empty, as the removed whitelist keys did.
    private var sandbox: TestSandbox!
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
    }

    /// Seed a finished session + set + note + bodyweight + routine + routine-exercise.
    @discardableResult
    private func seedAll(into ctx: ModelContext, sessionAudio: String? = nil) throws -> (session: UUID, note: UUID) {
        let sid = UUID()
        let session = WorkoutSession(id: sid, dayKey: "2026-06-01", status: "finished", bodyweightKg: 80)
        session.finishedAt = Date(timeIntervalSince1970: 1_800_000_000)
        session.audioPath = sessionAudio
        session.durationSec = (sessionAudio != nil) ? 12.5 : nil
        ctx.insert(session)
        ctx.insert(WorkoutSet(sessionID: sid, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell",
                              attributes: ["angle": "Flat", "equipment": "Barbell"],
                              externalLoadKg: 100, reps: 5, orderIndex: 1))
        let nid = UUID()
        ctx.insert(ExerciseNote(id: nid, sessionID: sid, exerciseID: "bench_press",
                                variationKey: "bench_press|angle=flat|equipment=barbell",
                                text: "Paused reps felt strong"))
        ctx.insert(BodyweightEntry(weightKg: 79.5, loggedAt: Date(timeIntervalSince1970: 1_799_000_000)))
        let routine = Routine(name: "Pull Day", sortOrder: 0)
        ctx.insert(routine)
        ctx.insert(RoutineExercise(routineID: routine.id, orderIndex: 0, exerciseID: "pull_up",
                                   variationKey: "pull_up|grip_direction=overhand|grip_width=wide"))
        try ctx.save()
        return (sid, nid)
    }

    private func counts(_ ctx: ModelContext) throws -> (Int, Int, Int, Int, Int, Int) {
        (try ctx.fetch(FetchDescriptor<WorkoutSession>()).count,
         try ctx.fetch(FetchDescriptor<WorkoutSet>()).count,
         try ctx.fetch(FetchDescriptor<ExerciseNote>()).count,
         try ctx.fetch(FetchDescriptor<BodyweightEntry>()).count,
         try ctx.fetch(FetchDescriptor<Routine>()).count,
         try ctx.fetch(FetchDescriptor<RoutineExercise>()).count)
    }

    // MARK: - Round-trip (audio off): all six models + settings

    func testRoundTrip_allSixModelsAndSettings_audioOff() throws {
        let src = try makeStore()
        try seedAll(into: src)
        // Settings to capture at export time.
        sandbox.defaults.set("kg", forKey: UserDefaultsKeys.displayUnit)
        sandbox.defaults.set("dark", forKey: UserDefaultsKeys.appearance)
        sandbox.defaults.set(25.0, forKey: UserDefaultsKeys.barWeightKg)

        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try BackupService(context: src, includeAudio: false).isolated(sandbox).exportContainer(to: container)
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: container.appendingPathComponent("payload.json").path), "payload.json present")

        // Mutate settings AFTER export so we can prove the import restores the captured values.
        sandbox.defaults.set("lbs", forKey: UserDefaultsKeys.displayUnit)
        sandbox.defaults.set("light", forKey: UserDefaultsKeys.appearance)
        sandbox.defaults.set(45.0, forKey: UserDefaultsKeys.barWeightKg)

        let dst = try makeStore()
        try BackupService(context: dst).isolated(sandbox).importContainer(at: container)

        let c = try counts(dst)
        XCTAssertEqual(c.0, 1, "session"); XCTAssertEqual(c.1, 1, "set"); XCTAssertEqual(c.2, 1, "note")
        XCTAssertEqual(c.3, 1, "bodyweight"); XCTAssertEqual(c.4, 1, "routine"); XCTAssertEqual(c.5, 1, "routineExercise")

        XCTAssertEqual(sandbox.defaults.string(forKey: UserDefaultsKeys.displayUnit), "kg")
        XCTAssertEqual(sandbox.defaults.string(forKey: UserDefaultsKeys.appearance), "dark")
        XCTAssertEqual(sandbox.defaults.double(forKey: UserDefaultsKeys.barWeightKg), 25.0)
    }

    func testAudioOff_restoresTextOnly_noAudioFields() throws {
        let src = try makeStore()
        let ids = try seedAll(into: src, sessionAudio: "\(UUID().uuidString).m4a")
        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try BackupService(context: src, includeAudio: false).isolated(sandbox).exportContainer(to: container)

        // No VoiceNotes/ dir written when audio is off.
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: container.appendingPathComponent("VoiceNotes").path), "no audio dir when off")

        let dst = try makeStore()
        try BackupService(context: dst).isolated(sandbox).importContainer(at: container)
        let session = try dst.fetch(FetchDescriptor<WorkoutSession>()).first
        XCTAssertNil(session?.audioPath, "audio-off → restored session has no audioPath")
        _ = ids
        XCTAssertEqual(try dst.fetch(FetchDescriptor<ExerciseNote>()).first?.text, "Paused reps felt strong",
                       "text/transcript still restore")
    }

    // MARK: - Round-trip (audio on): bundles + restores the file (injected audio dir)

    func testAudioOn_bundlesAndRestoresFile() throws {
        let src = try makeStore()
        let sid = UUID()
        let filename = "\(sid.uuidString).m4a"     // valid <UUID>.m4a for a session
        let session = WorkoutSession(id: sid, dayKey: "2026-06-02", status: "finished")
        session.finishedAt = Date(); session.audioPath = filename; session.durationSec = 9
        src.insert(session)
        try src.save()

        // A fake "recorded" file in the injected source audio dir.
        let srcAudio = try makeTempDir()
        try Data([0x00, 0x01]).write(to: srcAudio.appendingPathComponent(filename))

        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try BackupService(context: src, includeAudio: true, audioDirectoryOverride: srcAudio).isolated(sandbox)
            .exportContainer(to: container)
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: container.appendingPathComponent("VoiceNotes/\(filename)").path), "audio bundled in container")

        let dstAudio = try makeTempDir()
        let dst = try makeStore()
        try BackupService(context: dst, audioDirectoryOverride: dstAudio).isolated(sandbox).importContainer(at: container)

        XCTAssertEqual(try dst.fetch(FetchDescriptor<WorkoutSession>()).first?.audioPath, filename,
                       "restored session carries its audioPath")
        XCTAssertTrue(FileManager.default.fileExists(atPath: dstAudio.appendingPathComponent(filename).path),
                      "audio file restored into the (injected) app audio dir")
    }

    // MARK: - 3.0 back-compat

    func testBackCompat_3_0_json_imports() throws {
        // A 3.0-shaped payload: sessions/sets/notes, NO new-model arrays, single .json (no container).
        let sid = UUID()
        let payload = BackupPayload(
            schemaVersion: "3.0", exportedAt: Date(),
            sessions: [SessionBackup(id: sid, startedAt: Date(), finishedAt: Date(), dayKey: "2026-05-01",
                                     status: "finished", lastInteractionAt: Date(), note: nil, bodyweightKg: 75)],
            sets: [SetBackup(id: UUID(), sessionID: sid, exerciseID: "squat",
                             variationKey: "squat|bar_position=low_bar", attributes: ["bar_position": "Low bar"],
                             externalLoadKg: 140, reps: 3, rir: 1, orderIndex: 1, setKind: "working", loggedAt: Date())],
            notes: [NoteBackup(id: UUID(), sessionID: sid, exerciseID: "squat",
                               variationKey: "squat|bar_position=low_bar", text: "beltless", createdAt: Date())],
            bodyweightEntries: nil, routines: nil, routineExercises: nil, settings: nil)
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(payload)

        let dst = try makeStore()
        XCTAssertNoThrow(try BackupService(context: dst).isolated(sandbox).importData(from: data))
        let c = try counts(dst)
        XCTAssertEqual(c.0, 1); XCTAssertEqual(c.1, 1); XCTAssertEqual(c.2, 1)
        XCTAssertEqual(c.3, 0, "no bodyweight in a 3.0 backup"); XCTAssertEqual(c.4, 0, "no routines")
    }

    // MARK: - Filename safety (Security review #5 guard)

    func testFilenameSafety_nonUUIDAudioSkipped_textKept_noFileWritten() throws {
        // Container whose note references a NON-UUID audio filename, with a matching file present.
        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try FileManager.default.createDirectory(
            at: container.appendingPathComponent("VoiceNotes"), withIntermediateDirectories: true)
        let sid = UUID(); let nid = UUID()
        let badName = "evil.m4a"   // not "<UUID>.m4a" → must be rejected
        let payload = BackupPayload(
            schemaVersion: "4.0", exportedAt: Date(),
            sessions: [SessionBackup(id: sid, startedAt: Date(), finishedAt: Date(), dayKey: "2026-07-01",
                                     status: "finished", lastInteractionAt: Date(), note: nil, bodyweightKg: nil)],
            sets: [],
            notes: [NoteBackup(id: nid, sessionID: sid, exerciseID: "bench_press",
                               variationKey: "bench_press|angle=flat|equipment=barbell", text: "kept",
                               createdAt: Date(), audioFilename: badName, audioDurationSec: 5)],
            bodyweightEntries: nil, routines: nil, routineExercises: nil, settings: nil)
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(payload).write(to: container.appendingPathComponent("payload.json"))
        try Data([0xFF]).write(to: container.appendingPathComponent("VoiceNotes/\(badName)"))

        let dstAudio = try makeTempDir()
        let dst = try makeStore()
        try BackupService(context: dst, audioDirectoryOverride: dstAudio).isolated(sandbox).importContainer(at: container)

        let note = try dst.fetch(FetchDescriptor<ExerciseNote>()).first
        XCTAssertEqual(note?.text, "kept", "text note is kept")
        XCTAssertNil(note?.audioPath, "the non-UUID audio reference is rejected")
        let written = (try? FileManager.default.contentsOfDirectory(atPath: dstAudio.path)) ?? []
        XCTAssertTrue(written.isEmpty, "no audio file written for a rejected filename")
    }

    // MARK: - Skip-existing for the new model types

    func testSkipExisting_newModels_noDuplicates() throws {
        let src = try makeStore()
        try seedAll(into: src)
        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try BackupService(context: src).isolated(sandbox).exportContainer(to: container)

        let dst = try makeStore()
        try BackupService(context: dst).isolated(sandbox).importContainer(at: container)
        try BackupService(context: dst).isolated(sandbox).importContainer(at: container)   // second import must not duplicate

        let c = try counts(dst)
        XCTAssertEqual(c.3, 1, "bodyweight not duplicated"); XCTAssertEqual(c.4, 1, "routine not duplicated")
        XCTAssertEqual(c.5, 1, "routineExercise not duplicated")
        XCTAssertEqual(c.0, 1, "workout not duplicated"); XCTAssertEqual(c.1, 1, "set not duplicated")
    }

    // MARK: - Restore-replace (Build B2)

    private func buildContainer(from ctx: ModelContext, includeAudio: Bool = false, audioDir: URL? = nil) throws -> URL {
        let dir = try makeTempDir().appendingPathComponent("container", isDirectory: true)
        try BackupService(context: ctx, includeAudio: includeAudio, audioDirectoryOverride: audioDir).isolated(sandbox)
            .exportContainer(to: dir)
        return dir
    }

    func testRestoreReplace_replacesAllData_andSeatbeltCapturesPrevious() throws {
        // Store A has its OWN (different) data that must be wiped.
        let a = try makeStore()
        let aSess = UUID()
        a.insert(WorkoutSession(id: aSess, dayKey: "2020-01-01", status: "finished", bodyweightKg: 70))
        a.insert(Routine(name: "Old Routine"))
        try a.save()

        // Container B from a fully-seeded store (all six models).
        let b = try makeStore()
        try seedAll(into: b)
        let container = try buildContainer(from: b)

        let snapshot = try BackupService(context: a, snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir())).isolated(sandbox)
            .restoreReplace(from: container)

        // A now equals B.
        let c = try counts(a)
        XCTAssertEqual([c.0, c.1, c.2, c.3, c.4, c.5], [1, 1, 1, 1, 1, 1], "all six models restored")
        let routines = try a.fetch(FetchDescriptor<Routine>())
        XCTAssertEqual(routines.count, 1)
        XCTAssertEqual(routines.first?.name, "Pull Day", "A's 'Old Routine' is replaced by B's routine")
        XCTAssertNil(try a.fetch(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.id == aSess })).first, "A's original session is gone")

        // Seatbelt: the pre-restore snapshot exists AND captured A's PRE-restore data.
        let snapPayload = snapshot.appendingPathComponent("payload.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: snapPayload.path), "seatbelt snapshot written")
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let captured = try decoder.decode(BackupPayload.self, from: Data(contentsOf: snapPayload))
        XCTAssertTrue(captured.sessions.contains { $0.id == aSess }, "snapshot captured A's data before clear")
    }

    func testRestore_seatbeltExportFails_abortsUnchanged() throws {
        let a = try makeStore()
        let aSess = UUID()
        a.insert(WorkoutSession(id: aSess, dayKey: "2020-01-01", status: "finished"))
        try a.save()
        let b = try makeStore(); try seedAll(into: b)
        let container = try buildContainer(from: b)

        // Force the seatbelt export to fail: its base dir's parent is a regular FILE → createDirectory throws.
        let blockerParent = try makeTempDir()
        let blockerFile = blockerParent.appendingPathComponent("blocker")
        try Data([0x00]).write(to: blockerFile)
        let badSnapBase = blockerFile.appendingPathComponent("snapshots")

        XCTAssertThrowsError(
            try BackupService(context: a,
                              snapshotLocation: sandbox.snapshotLocation(at: badSnapBase)).isolated(sandbox).restoreReplace(from: container)
        ) { error in
            guard case BackupService.RestoreError.seatbeltFailed = error else {
                return XCTFail("expected seatbeltFailed, got \(error)")
            }
        }
        // Store A is UNCHANGED — nothing cleared, B's data not inserted.
        XCTAssertEqual(try a.fetch(FetchDescriptor<WorkoutSession>()).count, 1)
        XCTAssertEqual(try a.fetch(FetchDescriptor<WorkoutSession>()).first?.id, aSess)
        XCTAssertEqual(try a.fetch(FetchDescriptor<BodyweightEntry>()).count, 0, "B's data not inserted")
    }

    func testRestore_corruptContainer_refusedBeforeClear() throws {
        let a = try makeStore()
        let aSess = UUID()
        a.insert(WorkoutSession(id: aSess, dayKey: "2020", status: "finished"))
        try a.save()

        let container = try makeTempDir().appendingPathComponent("c", isDirectory: true)
        try FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)
        try Data("not valid json".utf8).write(to: container.appendingPathComponent("payload.json"))

        XCTAssertThrowsError(
            try BackupService(context: a,
                              snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir())).isolated(sandbox).restoreReplace(from: container)
        ) { error in
            guard case BackupService.RestoreError.unreadableContainer = error else {
                return XCTFail("expected unreadableContainer, got \(error)")
            }
        }
        XCTAssertEqual(try a.fetch(FetchDescriptor<WorkoutSession>()).count, 1, "no half-wipe — store intact")
    }

    func testRestore_3_0_refusedForReplace_butImportStillMerges() throws {
        let jsonURL = try makeTempDir().appendingPathComponent("backup.json")
        let sid = UUID()
        let payload = BackupPayload(
            schemaVersion: "3.0", exportedAt: Date(),
            sessions: [SessionBackup(id: sid, startedAt: Date(), finishedAt: Date(), dayKey: "2026-05-01",
                                     status: "finished", lastInteractionAt: Date(), note: nil, bodyweightKg: 75)],
            sets: [], notes: [], bodyweightEntries: nil, routines: nil, routineExercises: nil, settings: nil)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        try enc.encode(payload).write(to: jsonURL)

        let a = try makeStore()
        XCTAssertThrowsError(
            try BackupService(context: a,
                              snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir())).isolated(sandbox).restoreReplace(from: jsonURL)
        ) { error in
            guard case BackupService.RestoreError.notAContainer = error else {
                return XCTFail("expected notAContainer, got \(error)")
            }
        }
        XCTAssertEqual(try a.fetch(FetchDescriptor<WorkoutSession>()).count, 0, "restore refused; nothing added")

        // The SAME 3.0 file still imports via add/merge.
        try BackupService(context: a).isolated(sandbox).importBackup(at: jsonURL)
        XCTAssertEqual(try a.fetch(FetchDescriptor<WorkoutSession>()).count, 1, "add/merge Import still handles 3.0")
    }

    func testRestore_audioOn_restoresFiles() throws {
        let b = try makeStore()
        let sid = UUID()
        let filename = "\(sid.uuidString).m4a"
        let sess = WorkoutSession(id: sid, dayKey: "2026", status: "finished")
        sess.finishedAt = Date(); sess.audioPath = filename; sess.durationSec = 8
        b.insert(sess); try b.save()
        let bAudio = try makeTempDir()
        try Data([0x01, 0x02]).write(to: bAudio.appendingPathComponent(filename))
        let container = try buildContainer(from: b, includeAudio: true, audioDir: bAudio)

        let aAudio = try makeTempDir()
        let a = try makeStore()
        try BackupService(context: a, audioDirectoryOverride: aAudio,
                          snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir())).isolated(sandbox)
            .restoreReplace(from: container)

        XCTAssertEqual(try a.fetch(FetchDescriptor<WorkoutSession>()).first?.audioPath, filename)
        XCTAssertTrue(FileManager.default.fileExists(atPath: aAudio.appendingPathComponent(filename).path),
                      "restored audio file present in the (injected) app audio dir")
    }

    func testRestore_traversingAudioSkipped_textKept() throws {
        let container = try makeTempDir().appendingPathComponent("c", isDirectory: true)
        try FileManager.default.createDirectory(
            at: container.appendingPathComponent("VoiceNotes"), withIntermediateDirectories: true)
        let sid = UUID(); let nid = UUID(); let bad = "evil.m4a"
        let payload = BackupPayload(
            schemaVersion: "4.0", exportedAt: Date(),
            sessions: [SessionBackup(id: sid, startedAt: Date(), finishedAt: Date(), dayKey: "2026",
                                     status: "finished", lastInteractionAt: Date(), note: nil, bodyweightKg: nil)],
            sets: [],
            notes: [NoteBackup(id: nid, sessionID: sid, exerciseID: "bench_press",
                               variationKey: "bench_press|angle=flat|equipment=barbell", text: "kept",
                               createdAt: Date(), audioFilename: bad, audioDurationSec: 5)],
            bodyweightEntries: [], routines: [], routineExercises: [], settings: nil)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        try enc.encode(payload).write(to: container.appendingPathComponent("payload.json"))
        try Data([0xFF]).write(to: container.appendingPathComponent("VoiceNotes/\(bad)"))

        let aAudio = try makeTempDir()
        let a = try makeStore()
        try BackupService(context: a, audioDirectoryOverride: aAudio,
                          snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir())).isolated(sandbox)
            .restoreReplace(from: container)

        let note = try a.fetch(FetchDescriptor<ExerciseNote>()).first
        XCTAssertEqual(note?.text, "kept", "text kept")
        XCTAssertNil(note?.audioPath, "non-UUID audio reference rejected")
        XCTAssertTrue((((try? FileManager.default.contentsOfDirectory(atPath: aAudio.path)) ?? []).isEmpty),
                      "no audio file written for a rejected filename")
    }

    // MARK: - Last pre-restore snapshot timestamp (Build B2.1, read-only display)

    private func seedSnapshotFolder(in base: URL, timestamp: TimeInterval) throws {
        try FileManager.default.createDirectory(
            at: base.appendingPathComponent("pre-restore-\(Int(timestamp))", isDirectory: true),
            withIntermediateDirectories: true)
    }

    func testLatestSnapshot_none_returnsNil() throws {
        let base = try makeTempDir()   // empty
        let svc = BackupService(context: try makeStore(), snapshotLocation: sandbox.snapshotLocation(at: base)).isolated(sandbox)
        XCTAssertNil(svc.latestPreRestoreSnapshotDate(), "no snapshots → nil")
    }

    func testLatestSnapshot_single_returnsItsTimestamp() throws {
        let base = try makeTempDir()
        try seedSnapshotFolder(in: base, timestamp: 1_800_000_000)
        let svc = BackupService(context: try makeStore(), snapshotLocation: sandbox.snapshotLocation(at: base)).isolated(sandbox)
        XCTAssertEqual(svc.latestPreRestoreSnapshotDate(), Date(timeIntervalSince1970: 1_800_000_000))
    }

    func testLatestSnapshot_multiple_returnsMostRecent() throws {
        let base = try makeTempDir()
        try seedSnapshotFolder(in: base, timestamp: 1_800_000_000)
        try seedSnapshotFolder(in: base, timestamp: 1_800_009_999)   // newest
        try seedSnapshotFolder(in: base, timestamp: 1_800_005_000)
        // A non-snapshot folder must be ignored.
        try FileManager.default.createDirectory(
            at: base.appendingPathComponent("something-else"), withIntermediateDirectories: true)
        let svc = BackupService(context: try makeStore(), snapshotLocation: sandbox.snapshotLocation(at: base)).isolated(sandbox)
        XCTAssertEqual(svc.latestPreRestoreSnapshotDate(), Date(timeIntervalSince1970: 1_800_009_999))
    }

    func testLatestSnapshot_writtenByRestore_isReadable() throws {
        // A real restore writes a snapshot whose timestamp the reader then finds.
        let snapBase = try makeTempDir()
        let b = try makeStore(); try seedAll(into: b)
        let container = try buildContainer(from: b)
        let a = try makeStore()
        a.insert(WorkoutSession(dayKey: "2020", status: "finished")); try a.save()

        let svc = BackupService(context: a, snapshotLocation: sandbox.snapshotLocation(at: snapBase)).isolated(sandbox)
        XCTAssertNil(svc.latestPreRestoreSnapshotDate(), "none before restore")
        try svc.restoreReplace(from: container)
        XCTAssertNotNil(svc.latestPreRestoreSnapshotDate(), "restore wrote a snapshot the reader finds")
    }

    // MARK: - Undo: restore from the most-recent pre-restore snapshot (Phase 3 cleanup, U1–U7)

    func testLatestSnapshotURL_returnsMostRecentFolder() throws {
        let base = try makeTempDir()
        try seedSnapshotFolder(in: base, timestamp: 1_800_000_000)
        try seedSnapshotFolder(in: base, timestamp: 1_800_009_999)   // newest
        try seedSnapshotFolder(in: base, timestamp: 1_800_005_000)
        let svc = BackupService(context: try makeStore(), snapshotLocation: sandbox.snapshotLocation(at: base)).isolated(sandbox)
        XCTAssertEqual(svc.latestPreRestoreSnapshotURL()?.lastPathComponent, "pre-restore-1800009999")
    }

    func testLatestSnapshotURL_none_returnsNil() throws {
        let svc = BackupService(context: try makeStore(), snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir())).isolated(sandbox)
        XCTAssertNil(svc.latestPreRestoreSnapshotURL())
    }

    /// The core undo: tapping the row (with a snapshot present) restores the MOST-RECENT snapshot via
    /// `restoreReplace` (reuse, not a reimplementation) — data is replaced with the snapshot's content,
    /// `restoreReplace`'s own seatbelt writes a NEW snapshot (so the user can undo the undo), and
    /// strictly-older snapshots are pruned to the current recovery path only.
    func testUndo_restoresMostRecentSnapshot_viaRestoreReplace_writesNewSeatbelt() throws {
        let snapBase = try makeTempDir()

        // Seed a REAL 4.0 container as the most-recent pre-restore snapshot (the "before last restore"
        // data): a single session dated 2001-01-01. Named with an OLD timestamp so it's distinguishable
        // from the fresh seatbelt the undo will write.
        let before = try makeStore()
        before.insert(WorkoutSession(dayKey: "2001-01-01", status: "finished")); try before.save()
        let seededSnap = snapBase.appendingPathComponent("pre-restore-1700000000", isDirectory: true)
        try BackupService(context: before, audioDirectoryOverride: try makeTempDir()).isolated(sandbox)
            .exportContainer(to: seededSnap)

        // Store A currently holds the post-restore data the user wants to undo (seedAll → 2026-06-01 +
        // set + note + bodyweight + routine + routineExercise).
        let a = try makeStore(); try seedAll(into: a)
        XCTAssertEqual(try a.fetch(FetchDescriptor<WorkoutSession>()).first?.dayKey, "2026-06-01")

        let svc = BackupService(context: a, audioDirectoryOverride: try makeTempDir(),
                                snapshotLocation: sandbox.snapshotLocation(at: snapBase)).isolated(sandbox)

        try svc.restoreFromLatestPreRestoreSnapshot()

        // Data is back to the snapshot's content → proves it routed through restoreReplace(from: snapshot).
        let sessions = try a.fetch(FetchDescriptor<WorkoutSession>())
        XCTAssertEqual(sessions.count, 1)
        XCTAssertEqual(sessions.first?.dayKey, "2001-01-01", "undo restored the pre-restore snapshot")

        // restoreReplace wrote its OWN fresh seatbelt (a new folder), and pruning kept exactly ONE.
        let remaining = try FileManager.default.contentsOfDirectory(at: snapBase, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("pre-restore-") }
        XCTAssertEqual(remaining.count, 1, "strictly-older pruned; only the current recovery path remains")
        XCTAssertNotEqual(remaining[0].lastPathComponent, "pre-restore-1700000000",
                          "the seeded (now-superseded) snapshot was pruned; the kept one is the fresh seatbelt")

        // The fresh seatbelt captured the PRE-UNDO data (2026-06-01) → undo-the-undo is possible.
        let verify = try makeStore()
        try BackupService(context: verify, audioDirectoryOverride: try makeTempDir()).isolated(sandbox)
            .importContainer(at: remaining[0])
        XCTAssertEqual(try verify.fetch(FetchDescriptor<WorkoutSession>()).first?.dayKey, "2026-06-01",
                       "the undo's seatbelt captured the pre-undo state")
    }

    func testUndo_noSnapshot_throwsNoSnapshot_storeUntouched() throws {
        let a = try makeStore(); try seedAll(into: a)
        let svc = BackupService(context: a, audioDirectoryOverride: try makeTempDir(),
                                snapshotLocation: sandbox.snapshotLocation(at: try makeTempDir())).isolated(sandbox)   // empty snapshot dir
        XCTAssertThrowsError(try svc.restoreFromLatestPreRestoreSnapshot()) { err in
            guard case BackupService.RestoreError.noSnapshot = err else {
                return XCTFail("expected .noSnapshot, got \(err)")
            }
        }
        XCTAssertEqual(try a.fetch(FetchDescriptor<WorkoutSession>()).count, 1, "store untouched")
    }

    /// A corrupt most-recent snapshot is refused by restoreReplace's validate-before-clear — the store
    /// is untouched AND the corrupt snapshot is NOT pruned (pruning runs only after a SUCCESSFUL restore,
    /// so we never wipe the last snapshot on a failed undo).
    func testUndo_corruptSnapshot_refused_storeIntact_notPruned() throws {
        let snapBase = try makeTempDir()
        try seedSnapshotFolder(in: snapBase, timestamp: 1_800_009_999)   // dir with NO payload.json
        let a = try makeStore(); try seedAll(into: a)
        let svc = BackupService(context: a, audioDirectoryOverride: try makeTempDir(),
                                snapshotLocation: sandbox.snapshotLocation(at: snapBase)).isolated(sandbox)

        XCTAssertThrowsError(try svc.restoreFromLatestPreRestoreSnapshot()) { err in
            guard case BackupService.RestoreError.unreadableContainer = err else {
                return XCTFail("expected .unreadableContainer, got \(err)")
            }
        }
        XCTAssertEqual(try a.fetch(FetchDescriptor<WorkoutSession>()).count, 1, "store untouched")
        let remaining = try FileManager.default.contentsOfDirectory(at: snapBase, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("pre-restore-") }
        XCTAssertEqual(remaining.count, 1, "failed undo pruned nothing; the (corrupt) snapshot survives")
    }

    func testPrune_keepsMostRecentOnly_neverDeletesRecoveryPath() throws {
        let base = try makeTempDir()
        try seedSnapshotFolder(in: base, timestamp: 1_800_000_000)
        try seedSnapshotFolder(in: base, timestamp: 1_800_009_999)   // newest
        try seedSnapshotFolder(in: base, timestamp: 1_800_005_000)
        let svc = BackupService(context: try makeStore(), snapshotLocation: sandbox.snapshotLocation(at: base)).isolated(sandbox)

        XCTAssertEqual(svc.pruneOldPreRestoreSnapshots(keepLatest: 1), 2, "two strictly-older pruned")
        let remaining = try FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("pre-restore-") }
        XCTAssertEqual(remaining.count, 1, "only the most-recent kept")
        XCTAssertEqual(svc.latestPreRestoreSnapshotDate(), Date(timeIntervalSince1970: 1_800_009_999),
                       "the kept snapshot is the newest — the recovery path is never deleted")
    }

    func testPrune_singleSnapshot_isNoOp() throws {
        let base = try makeTempDir()
        try seedSnapshotFolder(in: base, timestamp: 1_800_000_000)
        let svc = BackupService(context: try makeStore(), snapshotLocation: sandbox.snapshotLocation(at: base)).isolated(sandbox)
        XCTAssertEqual(svc.pruneOldPreRestoreSnapshots(keepLatest: 1), 0, "nothing older to prune")
        XCTAssertNotNil(svc.latestPreRestoreSnapshotDate())
    }

    func testPrune_keepLatestZero_flooredToOne_neverZeroWindow() throws {
        let base = try makeTempDir()
        try seedSnapshotFolder(in: base, timestamp: 1_800_000_000)
        try seedSnapshotFolder(in: base, timestamp: 1_800_009_999)
        let svc = BackupService(context: try makeStore(), snapshotLocation: sandbox.snapshotLocation(at: base)).isolated(sandbox)
        // Even asked to keep zero, the guard floors at 1 → the current recovery path is never deleted.
        XCTAssertEqual(svc.pruneOldPreRestoreSnapshots(keepLatest: 0), 1)
        XCTAssertEqual(svc.latestPreRestoreSnapshotDate(), Date(timeIntervalSince1970: 1_800_009_999))
    }
}
