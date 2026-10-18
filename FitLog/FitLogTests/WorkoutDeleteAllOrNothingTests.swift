import XCTest
import SwiftData
@testable import FitLog

/// (dz), DATA SAFETY (operator decisions 2026-10-17): deleting a workout or an exercise is ALL OR NOTHING, and the
/// recording files are removed only AFTER the deletion is saved. `WorkoutRepository.deleteSession` and
/// `deleteVariation` mark every row deleted and make ONE save — for `deleteVariation`, one save covering the
/// variation AND, when no sets remain, the whole session; on any throw they `rollback()` before rethrowing, so a
/// later save (the main context's autosave) has nothing left to commit; the files go only after the save.
///
/// The seams: `audioDirectoryOverride` (a temp recordings folder), `deleteSaveFault` (the one save failing —
/// a real SwiftData save error can't be forced) and `deleteFetchFault` (one of the delete's fetches failing).
/// Every test seeds notes AND recordings — each note's and the session's own.
@MainActor
final class WorkoutDeleteAllOrNothingTests: XCTestCase {

    private struct InjectedFault: Error {}

    private let flat = "bench_press|angle=flat|equipment=barbell"
    private let incline = "bench_press|angle=incline|equipment=barbell"

    // MARK: - Helpers

    private func makeStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WorkoutDeleteAllOrNothingTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func repository(_ ctx: ModelContext, audio: URL, failSave: Bool = false,
                            failFetchOf failing: (any PersistentModel.Type)? = nil) -> WorkoutRepository {
        var repo = WorkoutRepository(context: ctx)
        repo.audioDirectoryOverride = audio
        if failSave { repo.deleteSaveFault = { InjectedFault() } }
        if let failing {
            repo.deleteFetchFault = { ObjectIdentifier($0) == ObjectIdentifier(failing) ? InjectedFault() : nil }
        }
        return repo
    }

    /// Writes the recording an owner (note or session) names.
    private func record(_ owner: UUID, in audio: URL) throws {
        try Data("audio \(owner)".utf8).write(to: audio.appendingPathComponent(VoiceNoteStore.filename(for: owner)))
    }

    /// A session with a voice note of its own, and one set + one recorded note per variation in `variations`;
    /// plus, when `orphanNote`, a recorded note whose variation has no sets (the cascade removes it too).
    /// Returns the session, every note's id, and the variation → note id map.
    @discardableResult
    private func seedSession(_ ctx: ModelContext, audio: URL, dayKey: String, variations: [String],
                             orphanNote: Bool = false) throws -> (session: WorkoutSession, notes: [String: UUID]) {
        let sid = UUID()
        let session = WorkoutSession(id: sid, dayKey: dayKey, status: "finished",
                                     audioPath: VoiceNoteStore.filename(for: sid), durationSec: 4)
        ctx.insert(session)
        try record(session.id, in: audio)
        var notes: [String: UUID] = [:]
        for (i, vk) in variations.enumerated() {
            ctx.insert(WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: vk,
                                  externalLoadKg: 60, reps: 5, orderIndex: i + 1))
            let nid = UUID()
            let note = ExerciseNote(id: nid, sessionID: session.id, exerciseID: "bench_press", variationKey: vk,
                                    text: "note \(vk)", audioPath: VoiceNoteStore.filename(for: nid), durationSec: 3)
            ctx.insert(note)
            try record(note.id, in: audio)
            notes[vk] = note.id
        }
        if orphanNote {
            let vk = "dip"
            let nid = UUID()
            let note = ExerciseNote(id: nid, sessionID: session.id, exerciseID: "dip", variationKey: vk,
                                    text: "orphan", audioPath: VoiceNoteStore.filename(for: nid), durationSec: 2)
            ctx.insert(note)
            try record(note.id, in: audio)
            notes[vk] = note.id
        }
        try ctx.save()
        return (session, notes)
    }

    /// Every session, set and note, as sorted content strings.
    private func rows(_ ctx: ModelContext) throws -> [String: [String]] {
        [
            "WorkoutSession": try ctx.fetch(FetchDescriptor<WorkoutSession>())
                .map { "\($0.id)|\($0.dayKey)|\($0.audioPath ?? "-")" }.sorted(),
            "WorkoutSet": try ctx.fetch(FetchDescriptor<WorkoutSet>())
                .map { "\($0.id)|\($0.sessionID)|\($0.variationKey)" }.sorted(),
            "ExerciseNote": try ctx.fetch(FetchDescriptor<ExerciseNote>())
                .map { "\($0.id)|\($0.sessionID)|\($0.text)|\($0.audioPath ?? "-")" }.sorted(),
        ]
    }

    /// Every file in the recordings folder, by name → bytes.
    private func files(_ dir: URL) throws -> [String: Data] {
        var out: [String: Data] = [:]
        for name in try FileManager.default.contentsOfDirectory(atPath: dir.path) {
            out[name] = try Data(contentsOf: dir.appendingPathComponent(name))
        }
        return out
    }

    /// The failure contract: right after the throw, AND after one more save (standing in for autosave), the
    /// context and a fresh one on the same store hold exactly the rows from before, and every file is unchanged.
    private func assertNothingChanged(_ ctx: ModelContext, audio: URL, rowsBefore: [String: [String]],
                                      filesBefore: [String: Data], file: StaticString = #filePath,
                                      line: UInt = #line) throws {
        XCTAssertEqual(try rows(ctx), rowsBefore, "every row is still there", file: file, line: line)
        XCTAssertEqual(try files(audio), filesBefore, "every recording is still there", file: file, line: line)
        try ctx.save()   // what the main context's autosave would do next
        XCTAssertEqual(try rows(ModelContext(ctx.container)), rowsBefore,
                       "and a later save commits no delete", file: file, line: line)
        XCTAssertEqual(try files(audio), filesBefore, "and no recording is removed later", file: file, line: line)
    }

    /// Runs `body`, counting `ModelContext.didSave` and recording — AT each save — whether every one of
    /// `watched` still exists (the `BackupRestoreAllOrNothingTests` save-count pattern).
    private func watchingSaves(of watched: [URL], _ body: () throws -> Void) throws
        -> (saves: Int, allFilesPresentAtEachSave: [Bool]) {
        nonisolated(unsafe) var saves = 0
        nonisolated(unsafe) var present: [Bool] = []
        let observer = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil,
                                                              queue: nil) { _ in
            saves += 1
            present.append(watched.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        try body()
        return (saves, present)
    }

    // MARK: - A failed save changes nothing — rows AND files

    func testDeleteSession_saveFails_everyRowAndRecordingKept_evenAfterAnotherSave() throws {
        let ctx = try makeStore()
        let audio = try makeTempDir()
        let (session, _) = try seedSession(ctx, audio: audio, dayKey: "2026-10-01", variations: [flat, incline])
        try seedSession(ctx, audio: audio, dayKey: "2026-10-02", variations: [flat])   // a bystander workout
        let rowsBefore = try rows(ctx)
        let filesBefore = try files(audio)
        XCTAssertEqual(filesBefore.count, 5, "precondition: two sessions' and three notes' recordings")

        XCTAssertThrowsError(try repository(ctx, audio: audio, failSave: true).deleteSession(session))

        try assertNothingChanged(ctx, audio: audio, rowsBefore: rowsBefore, filesBefore: filesBefore)
    }

    /// A FETCH failing part-way: `deleteSession` marks the sets deleted, THEN its note fetch fails. The rollback
    /// must cover the marks made before the failure too — not only the save — or a later save commits the sets'
    /// deletion with the notes and session left behind.
    func testDeleteSession_noteFetchFailsAfterSetsMarked_everyRowAndRecordingKept_evenAfterAnotherSave() throws {
        let ctx = try makeStore()
        let audio = try makeTempDir()
        let (session, _) = try seedSession(ctx, audio: audio, dayKey: "2026-10-01", variations: [flat, incline])
        let rowsBefore = try rows(ctx)
        let filesBefore = try files(audio)

        XCTAssertThrowsError(try repository(ctx, audio: audio, failFetchOf: ExerciseNote.self).deleteSession(session))

        try assertNothingChanged(ctx, audio: audio, rowsBefore: rowsBefore, filesBefore: filesBefore)
    }

    func testDeleteVariation_setsRemain_saveFails_everyRowAndRecordingKept_evenAfterAnotherSave() throws {
        let ctx = try makeStore()
        let audio = try makeTempDir()
        let (session, _) = try seedSession(ctx, audio: audio, dayKey: "2026-10-01", variations: [flat, incline])
        let rowsBefore = try rows(ctx)
        let filesBefore = try files(audio)

        XCTAssertThrowsError(try repository(ctx, audio: audio, failSave: true)
            .deleteVariation(variationKey: flat, from: session))

        try assertNothingChanged(ctx, audio: audio, rowsBefore: rowsBefore, filesBefore: filesBefore)
    }

    /// The last variation's delete would remove the whole session. A failure must leave the variation too —
    /// never the variation gone with an empty session left behind.
    func testDeleteVariation_lastVariation_saveFails_sessionAndEveryRecordingKept_evenAfterAnotherSave() throws {
        let ctx = try makeStore()
        let audio = try makeTempDir()
        let (session, _) = try seedSession(ctx, audio: audio, dayKey: "2026-10-01", variations: [flat],
                                           orphanNote: true)
        let rowsBefore = try rows(ctx)
        let filesBefore = try files(audio)
        XCTAssertEqual(filesBefore.count, 3, "precondition: the session's, the note's and the orphan note's")

        XCTAssertThrowsError(try repository(ctx, audio: audio, failSave: true)
            .deleteVariation(variationKey: flat, from: session))

        try assertNothingChanged(ctx, audio: audio, rowsBefore: rowsBefore, filesBefore: filesBefore)
    }

    // MARK: - A successful delete: ONE save, the rows first, then the files

    func testDeleteVariation_lastVariation_exactlyOneSave_thenRecordingsRemoved() throws {
        let ctx = try makeStore()
        let audio = try makeTempDir()
        let (session, notes) = try seedSession(ctx, audio: audio, dayKey: "2026-10-01", variations: [flat],
                                               orphanNote: true)
        let (bystander, bystanderNotes) = try seedSession(ctx, audio: audio, dayKey: "2026-10-02",
                                                          variations: [flat])
        let ownedFiles = ([session.id] + notes.values).map { audio.appendingPathComponent(VoiceNoteStore.filename(for: $0)) }
        let keptNames = Set(([bystander.id] + bystanderNotes.values).map(VoiceNoteStore.filename(for:)))

        var gone = false
        let watch = try watchingSaves(of: ownedFiles) {
            gone = try repository(ctx, audio: audio).deleteVariation(variationKey: flat, from: session)
        }

        XCTAssertTrue(gone, "the last variation's delete removes the session")
        XCTAssertEqual(watch.saves, 1, "the variation AND the session are committed by ONE save")
        XCTAssertEqual(watch.allFilesPresentAtEachSave, [true], "no recording is removed before the save")
        let committed = try rows(ModelContext(ctx.container))
        XCTAssertEqual(committed["WorkoutSession"]?.count, 1, "only the bystander workout is left")
        XCTAssertEqual(committed["WorkoutSet"]?.count, 1)
        XCTAssertEqual(committed["ExerciseNote"]?.count, 1, "the variation's note and the orphan note are gone")
        XCTAssertEqual(Set(try files(audio).keys), keptNames,
                       "after the save: the session's, the note's and the orphan's recordings are gone; the bystander's stay")
    }

    func testDeleteSession_success_rowsCommittedFirst_thenRecordingsRemoved() throws {
        let ctx = try makeStore()
        let audio = try makeTempDir()
        let (session, notes) = try seedSession(ctx, audio: audio, dayKey: "2026-10-01", variations: [flat, incline])
        let (bystander, bystanderNotes) = try seedSession(ctx, audio: audio, dayKey: "2026-10-02",
                                                          variations: [flat])
        let ownedFiles = ([session.id] + notes.values)
            .map { audio.appendingPathComponent(VoiceNoteStore.filename(for: $0)) }
        let keptNames = Set(([bystander.id] + bystanderNotes.values).map(VoiceNoteStore.filename(for:)))

        let watch = try watchingSaves(of: ownedFiles) {
            try repository(ctx, audio: audio).deleteSession(session)
        }

        XCTAssertEqual(watch.saves, 1, "the sets, the notes and the session are committed by ONE save")
        XCTAssertEqual(watch.allFilesPresentAtEachSave, [true], "no recording is removed before the save")
        let committed = try rows(ModelContext(ctx.container))
        XCTAssertEqual(committed["WorkoutSession"]?.count, 1, "only the bystander workout is left")
        XCTAssertEqual(committed["WorkoutSet"]?.count, 1)
        XCTAssertEqual(committed["ExerciseNote"]?.count, 1)
        XCTAssertEqual(Set(try files(audio).keys), keptNames,
                       "after the save: every recording of the workout is gone; the bystander's stay")
    }

    /// Sets remain: only the variation's rows and its note's recording go — the session, the sibling and both
    /// of their recordings stay — in ONE save, with the file removed after it.
    func testDeleteVariation_setsRemain_oneSave_onlyItsRecordingRemovedAfter() throws {
        let ctx = try makeStore()
        let audio = try makeTempDir()
        let (session, notes) = try seedSession(ctx, audio: audio, dayKey: "2026-10-01", variations: [flat, incline])
        let flatNote = try XCTUnwrap(notes[flat])
        let flatFile = audio.appendingPathComponent(VoiceNoteStore.filename(for: flatNote))
        let keptNames = Set(try files(audio).keys).subtracting([flatFile.lastPathComponent])

        var gone = true
        let watch = try watchingSaves(of: [flatFile]) {
            gone = try repository(ctx, audio: audio).deleteVariation(variationKey: flat, from: session)
        }

        XCTAssertFalse(gone, "another variation remains, so the session stays")
        XCTAssertEqual(watch.saves, 1)
        XCTAssertEqual(watch.allFilesPresentAtEachSave, [true], "the note's recording outlives the save")
        let committed = try rows(ModelContext(ctx.container))
        XCTAssertEqual(committed["WorkoutSession"]?.count, 1)
        XCTAssertEqual(try ModelContext(ctx.container).fetch(FetchDescriptor<WorkoutSet>()).map(\.variationKey),
                       [incline])
        XCTAssertEqual(try ModelContext(ctx.container).fetch(FetchDescriptor<ExerciseNote>()).map(\.variationKey),
                       [incline])
        XCTAssertEqual(Set(try files(audio).keys), keptNames,
                       "only the deleted note's recording is removed — the session's and the sibling's stay")
    }
}
