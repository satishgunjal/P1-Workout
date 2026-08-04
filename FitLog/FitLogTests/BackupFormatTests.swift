import XCTest
import SwiftData
@testable import FitLog

/// Backup format v4.0 (Phase 3, Backup gate B1): full-restore container round-trip, 3.0 back-compat,
/// audio opt-in, filename-safety, and skip-existing for the new model types. Uses full-schema
/// in-memory stores + temp container dirs + `audioDirectoryOverride` so audio round-trips WITHOUT
/// touching the real `Application Support/VoiceNotes/` (which VoiceNoteStore.directory() is not
/// injectable for — see docs/features/voice-notes.md "Testing limitations").
final class BackupFormatTests: XCTestCase {

    private func makeStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("BackupFormatTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    // The whitelist keys are global UserDefaults — snapshot & restore around each test.
    private let whitelistKeys = [UserDefaultsKeys.displayUnit, UserDefaultsKeys.appearance, UserDefaultsKeys.barWeightKg]
    override func setUp() {
        super.setUp()
        whitelistKeys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
    }
    override func tearDown() {
        whitelistKeys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        super.tearDown()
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
        UserDefaults.standard.set("kg", forKey: UserDefaultsKeys.displayUnit)
        UserDefaults.standard.set("dark", forKey: UserDefaultsKeys.appearance)
        UserDefaults.standard.set(25.0, forKey: UserDefaultsKeys.barWeightKg)

        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try BackupService(context: src, includeAudio: false).exportContainer(to: container)
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: container.appendingPathComponent("payload.json").path), "payload.json present")

        // Mutate settings AFTER export so we can prove the import restores the captured values.
        UserDefaults.standard.set("lbs", forKey: UserDefaultsKeys.displayUnit)
        UserDefaults.standard.set("light", forKey: UserDefaultsKeys.appearance)
        UserDefaults.standard.set(45.0, forKey: UserDefaultsKeys.barWeightKg)

        let dst = try makeStore()
        try BackupService(context: dst).importContainer(at: container)

        let c = try counts(dst)
        XCTAssertEqual(c.0, 1, "session"); XCTAssertEqual(c.1, 1, "set"); XCTAssertEqual(c.2, 1, "note")
        XCTAssertEqual(c.3, 1, "bodyweight"); XCTAssertEqual(c.4, 1, "routine"); XCTAssertEqual(c.5, 1, "routineExercise")

        XCTAssertEqual(UserDefaults.standard.string(forKey: UserDefaultsKeys.displayUnit), "kg")
        XCTAssertEqual(UserDefaults.standard.string(forKey: UserDefaultsKeys.appearance), "dark")
        XCTAssertEqual(UserDefaults.standard.double(forKey: UserDefaultsKeys.barWeightKg), 25.0)
    }

    func testAudioOff_restoresTextOnly_noAudioFields() throws {
        let src = try makeStore()
        let ids = try seedAll(into: src, sessionAudio: "\(UUID().uuidString).m4a")
        let container = try makeTempDir().appendingPathComponent("backup", isDirectory: true)
        try BackupService(context: src, includeAudio: false).exportContainer(to: container)

        // No VoiceNotes/ dir written when audio is off.
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: container.appendingPathComponent("VoiceNotes").path), "no audio dir when off")

        let dst = try makeStore()
        try BackupService(context: dst).importContainer(at: container)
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
        try BackupService(context: src, includeAudio: true, audioDirectoryOverride: srcAudio)
            .exportContainer(to: container)
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: container.appendingPathComponent("VoiceNotes/\(filename)").path), "audio bundled in container")

        let dstAudio = try makeTempDir()
        let dst = try makeStore()
        try BackupService(context: dst, audioDirectoryOverride: dstAudio).importContainer(at: container)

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
        XCTAssertNoThrow(try BackupService(context: dst).importData(from: data))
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
        try BackupService(context: dst, audioDirectoryOverride: dstAudio).importContainer(at: container)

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
        try BackupService(context: src).exportContainer(to: container)

        let dst = try makeStore()
        try BackupService(context: dst).importContainer(at: container)
        try BackupService(context: dst).importContainer(at: container)   // second import must not duplicate

        let c = try counts(dst)
        XCTAssertEqual(c.3, 1, "bodyweight not duplicated"); XCTAssertEqual(c.4, 1, "routine not duplicated")
        XCTAssertEqual(c.5, 1, "routineExercise not duplicated")
    }
}
