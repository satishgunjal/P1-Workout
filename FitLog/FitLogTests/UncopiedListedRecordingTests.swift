import XCTest
import SwiftData
@testable import FitLog

/// (dm), DATA SAFETY, operator decisions 2026-10-19 — CLONE, NEVER MOVE. Before anything deletes or replaces a
/// recording the set-aside store may own — (a) one a recovery's list names that its copies folder doesn't hold yet, or
/// (b) ANY recording while a set-aside store has no usable list (cloned into the NEWEST set-aside store's copies folder)
/// — it is first CLONED beside the set-aside store. The live recording is never moved: a delete removes it only after
/// its save; a re-record replaces it only after the clone is in place. If the clone can't be made, nothing is deleted
/// or replaced and the operation the user sees fails. No undo: a clone kept after a failed save is simply the copy that
/// recovery should have had. Temp folders only.
@MainActor
final class UncopiedListedRecordingTests: XCTestCase {

    private struct Injected: Error {}
    private let timestamp = 1_797_000_000

    private func makeTempDir(_ label: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("UncopiedListedRecordingTests-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    /// A real recovery over `voiceNotes` whose copy of each name in `uncopied` FAILS; then the fresh store file back.
    /// Returns the store's URL and the recovery's copies folder.
    private func recover(_ voiceNotes: URL, uncopied: Set<String>) throws -> (store: URL, copies: URL) {
        let folder = try makeTempDir("store")
        let store = folder.appendingPathComponent("default.store")
        try Data([0x01]).write(to: store)
        var io = RecoveryRecordingsList.IO.live
        io.copy = { from, to in
            if uncopied.contains(from.lastPathComponent) { throw Injected() }
            try FileManager.default.copyItem(at: from, to: to)
        }
        XCTAssertEqual(FitLogApp.preserveCorruptStore(at: store, voiceNotesDirectory: voiceNotes, timestamp: timestamp,
                                                      listIO: io), timestamp)
        try Data([0x02]).write(to: store)
        return (store, folder.appendingPathComponent("default.store.corrupt-\(timestamp).VoiceNotes", isDirectory: true))
    }

    private func recording(_ id: UUID, _ bytes: String, in dir: URL) throws -> URL {
        let url = dir.appendingPathComponent(VoiceNoteStore.filename(for: id))
        try Data(bytes.utf8).write(to: url)
        return url
    }

    private func failingCopy() -> RecoveryRecordingsList.IO {
        var io = RecoveryRecordingsList.IO.live
        io.copy = { _, _ in throw Injected() }
        return io
    }

    /// A set-aside store with NO list (the recovery's list write failed) — case (b). Returns the store and the copies
    /// folder of that, the newest, set-aside store.
    private func recoverWithoutAList(_ voiceNotes: URL, timestamp ts: Int) throws -> (store: URL, copies: URL) {
        let folder = try makeTempDir("store")
        let store = folder.appendingPathComponent("default.store")
        try Data([0x01]).write(to: store)
        var io = RecoveryRecordingsList.IO.live
        io.write = { _, _ in throw Injected() }
        XCTAssertEqual(FitLogApp.preserveCorruptStore(at: store, voiceNotesDirectory: voiceNotes, timestamp: ts,
                                                      listIO: io), ts)
        try Data([0x02]).write(to: store)
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: store), .unsure, "test setup: no list")
        return (store, folder.appendingPathComponent("default.store.corrupt-\(ts).VoiceNotes", isDirectory: true))
    }

    // MARK: - (a) A listed, uncopied recording — the delete funnel

    func testDeleteFunnel_listedUncopied_isClonedByteForByte_thenTheLiveFileRemoved() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let id = UUID()
        let live = try recording(id, "the set-aside store's take", in: voiceNotes)
        let (store, copies) = try recover(voiceNotes, uncopied: [live.lastPathComponent])
        XCTAssertFalse(exists(copies.appendingPathComponent(live.lastPathComponent)), "test setup: uncopied")

        VoiceNoteStore.deleteAudio(forId: id, in: voiceNotes, recoveryStore: .at(store))

        XCTAssertFalse(exists(live), "the live recording is deleted, as a delete should")
        XCTAssertEqual(try Data(contentsOf: copies.appendingPathComponent(live.lastPathComponent)),
                       Data("the set-aside store's take".utf8), "cloned into the copies folder first, byte for byte")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: copies.path), [live.lastPathComponent],
                       "no .partial left behind")
    }

    func testDeleteFunnel_cloneFails_deletesNothing() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let id = UUID()
        let live = try recording(id, "take", in: voiceNotes)
        let (store, copies) = try recover(voiceNotes, uncopied: [live.lastPathComponent])

        VoiceNoteStore.deleteAudio(forId: id, in: voiceNotes, recoveryStore: .at(store), listIO: failingCopy())

        XCTAssertEqual(try Data(contentsOf: live), Data("take".utf8), "a failed clone deletes nothing")
        XCTAssertFalse(exists(copies.appendingPathComponent(live.lastPathComponent)))
    }

    func testDeleteFunnel_copiedListedRecording_isRemovedAsNormal_itsCopyUntouched() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let id = UUID()
        let live = try recording(id, "take", in: voiceNotes)
        let (store, copies) = try recover(voiceNotes, uncopied: [])
        let copy = copies.appendingPathComponent(live.lastPathComponent)
        XCTAssertEqual(try Data(contentsOf: copy), Data("take".utf8), "test setup: copied at the recovery")
        try Data("a later take".utf8).write(to: live)

        VoiceNoteStore.deleteAudio(forId: id, in: voiceNotes, recoveryStore: .at(store), listIO: failingCopy())

        XCTAssertFalse(exists(live), "removed from VoiceNotes/ as normal — no clone needed, so none attempted")
        XCTAssertEqual(try Data(contentsOf: copy), Data("take".utf8), "the copy is untouched")
    }

    /// The failed copies themselves: the copies folder couldn't even be created at the recovery — every listed
    /// recording is uncopied, and the first delete creates the folder and clones the recording there.
    func testRecovery_copiesFolderCantBeCreated_aLaterDeleteCreatesItAndClonesTheRecording() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let id = UUID()
        let live = try recording(id, "take", in: voiceNotes)
        let folder = try makeTempDir("store")
        let store = folder.appendingPathComponent("default.store")
        try Data([0x01]).write(to: store)
        var io = RecoveryRecordingsList.IO.live
        io.makeFolder = { _ in throw Injected() }
        XCTAssertNotNil(FitLogApp.preserveCorruptStore(at: store, voiceNotesDirectory: voiceNotes, timestamp: timestamp,
                                                       listIO: io))
        try Data([0x02]).write(to: store)                                  // the fresh store
        let copies = folder.appendingPathComponent("default.store.corrupt-\(timestamp).VoiceNotes")
        XCTAssertFalse(exists(copies), "test setup: no copies folder")
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: store).listed, [live.lastPathComponent],
                       "the list is written regardless")

        VoiceNoteStore.deleteAudio(forId: id, in: voiceNotes, recoveryStore: .at(store))

        XCTAssertEqual(try Data(contentsOf: copies.appendingPathComponent(live.lastPathComponent)), Data("take".utf8))
        XCTAssertFalse(exists(live))
    }

    /// With every list in order, an unlisted recording (made after the recovery) is deleted as normal — no clone.
    func testDeleteFunnel_allListsUsable_unlistedRecording_isDeletedWithoutAClone() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let (store, copies) = try recover(voiceNotes, uncopied: [])
        let id = UUID()
        let live = try recording(id, "new", in: voiceNotes)

        VoiceNoteStore.deleteAudio(forId: id, in: voiceNotes, recoveryStore: .at(store))

        XCTAssertFalse(exists(live))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: copies.path), [])
    }

    // MARK: - (a) A listed, uncopied recording — the re-record path

    func testReRecord_listedUncopied_isClonedFirst_thenReplaced() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let id = UUID()
        let live = try recording(id, "the old take", in: voiceNotes)
        let (store, copies) = try recover(voiceNotes, uncopied: [live.lastPathComponent])
        let temp = try makeTempDir("tmp").appendingPathComponent("new.m4a")
        try Data("the new take".utf8).write(to: temp)

        try VoiceNoteStore.store(tempURL: temp, as: live.lastPathComponent, in: voiceNotes, recoveryStore: .at(store))

        XCTAssertEqual(try Data(contentsOf: live), Data("the new take".utf8), "the new take is in place")
        XCTAssertEqual(try Data(contentsOf: copies.appendingPathComponent(live.lastPathComponent)),
                       Data("the old take".utf8), "the old take was cloned first, byte for byte")
    }

    func testReRecord_cloneFails_replacesNothing_andThrows() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let id = UUID()
        let live = try recording(id, "the old take", in: voiceNotes)
        let (store, copies) = try recover(voiceNotes, uncopied: [live.lastPathComponent])
        let temp = try makeTempDir("tmp").appendingPathComponent("new.m4a")
        try Data("the new take".utf8).write(to: temp)

        XCTAssertThrowsError(try VoiceNoteStore.store(tempURL: temp, as: live.lastPathComponent, in: voiceNotes,
                                                      recoveryStore: .at(store), listIO: failingCopy()),
                             "the caller sees the failure (\"Couldn't save\")")

        XCTAssertEqual(try Data(contentsOf: live), Data("the old take".utf8), "nothing replaced")
        XCTAssertFalse(exists(copies.appendingPathComponent(live.lastPathComponent)))
        XCTAssertTrue(exists(temp), "the new take is left in tmp/, never deleted")
    }

    // MARK: - (b) A set-aside store with no usable list — ANY recording is cloned first, into the newest

    func testNoList_deletedRecording_isClonedIntoTheNewestSetAsideStoresCopies_first() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let id = UUID()
        let live = try recording(id, "a take the unlisted store may own", in: voiceNotes)
        let (store, copies) = try recoverWithoutAList(voiceNotes, timestamp: timestamp)
        let olderFolder = store.deletingLastPathComponent()
        try Data([0x03]).write(to: olderFolder.appendingPathComponent("default.store.corrupt-1700000000"))  // older, no list
        try FileManager.default.removeItem(at: copies.appendingPathComponent(live.lastPathComponent))       // not copied

        VoiceNoteStore.deleteAudio(forId: id, in: voiceNotes, recoveryStore: .at(store))

        XCTAssertFalse(exists(live))
        XCTAssertEqual(try Data(contentsOf: copies.appendingPathComponent(live.lastPathComponent)),
                       Data("a take the unlisted store may own".utf8), "cloned into the NEWEST set-aside store's copies")
        XCTAssertFalse(exists(olderFolder.appendingPathComponent("default.store.corrupt-1700000000.VoiceNotes")),
                       "not into an older one")
    }

    func testNoList_evenARecordingMadeAfterTheRecovery_isClonedBeforeItIsDeleted() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let (store, copies) = try recoverWithoutAList(voiceNotes, timestamp: timestamp)
        let id = UUID()
        let live = try recording(id, "made later", in: voiceNotes)

        VoiceNoteStore.deleteAudio(forId: id, in: voiceNotes, recoveryStore: .at(store))

        XCTAssertFalse(exists(live))
        XCTAssertEqual(try Data(contentsOf: copies.appendingPathComponent(live.lastPathComponent)), Data("made later".utf8),
                       "with no usable list, ANY recording is cloned first — the accepted trade-off")
    }

    func testNoList_reRecordedRecording_isClonedFirst_thenReplaced() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let (store, copies) = try recoverWithoutAList(voiceNotes, timestamp: timestamp)
        let live = try recording(UUID(), "the old take", in: voiceNotes)
        let temp = try makeTempDir("tmp").appendingPathComponent("new.m4a")
        try Data("the new take".utf8).write(to: temp)

        try VoiceNoteStore.store(tempURL: temp, as: live.lastPathComponent, in: voiceNotes, recoveryStore: .at(store))

        XCTAssertEqual(try Data(contentsOf: live), Data("the new take".utf8))
        XCTAssertEqual(try Data(contentsOf: copies.appendingPathComponent(live.lastPathComponent)),
                       Data("the old take".utf8))
    }

    func testNoList_cloneFails_deletesNothing_andTheReRecordThrows() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let (store, _) = try recoverWithoutAList(voiceNotes, timestamp: timestamp)
        let id = UUID()
        let live = try recording(id, "take", in: voiceNotes)

        VoiceNoteStore.deleteAudio(forId: id, in: voiceNotes, recoveryStore: .at(store), listIO: failingCopy())
        XCTAssertTrue(exists(live), "a failed clone deletes nothing")

        let temp = try makeTempDir("tmp").appendingPathComponent("new.m4a")
        try Data("new".utf8).write(to: temp)
        XCTAssertThrowsError(try VoiceNoteStore.store(tempURL: temp, as: live.lastPathComponent, in: voiceNotes,
                                                      recoveryStore: .at(store), listIO: failingCopy()))
        XCTAssertEqual(try Data(contentsOf: live), Data("take".utf8), "nothing replaced")
    }

    /// ONE CLONE PER FOLDER: an OLDER set-aside store with no list, and a NEWER one whose list names X, uncopied — the
    /// newer folder is both X's listing recovery's and the no-list target. The delete succeeds first time, X is cloned
    /// there exactly once, and no `.partial` is left.
    func testNewestIsBothListingAndNoListTarget_clonedOnce_deleteSucceeds_noPartialLeft() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let id = UUID()
        let live = try recording(id, "X's take", in: voiceNotes)
        let (store, copies) = try recover(voiceNotes, uncopied: [live.lastPathComponent])   // the newer, with its list
        try Data([0x03]).write(to: store.deletingLastPathComponent()
            .appendingPathComponent("default.store.corrupt-1700000000"))                    // an older one, no list
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: store), .unsure, "test setup: one store has no list")
        nonisolated(unsafe) var copiesMade: [String] = []
        var io = RecoveryRecordingsList.IO.live
        io.copy = { from, to in
            copiesMade.append(to.deletingLastPathComponent().lastPathComponent)
            try FileManager.default.copyItem(at: from, to: to)
        }

        VoiceNoteStore.deleteAudio(forId: id, in: voiceNotes, recoveryStore: .at(store), listIO: io)

        XCTAssertFalse(exists(live), "the delete succeeded first time")
        XCTAssertEqual(copiesMade, [copies.lastPathComponent], "cloned exactly once, into the newer copies folder")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: copies.path), [live.lastPathComponent],
                       "no .partial left")
        XCTAssertEqual(try Data(contentsOf: copies.appendingPathComponent(live.lastPathComponent)), Data("X's take".utf8))
    }

    /// An OLDER recovery whose list names X and whose copies folder HOLDS X, plus a NEWER recovery with NO list →
    /// deleting X clones it into the NEWER folder (the older one already has its copy).
    func testOlderListedRecoveryHoldsX_newerHasNoList_deleteClonesIntoTheNewerFolder() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let id = UUID()
        let x = try recording(id, "X", in: voiceNotes)
        let folder = try makeTempDir("store")
        let store = folder.appendingPathComponent("default.store")
        try Data([0x01]).write(to: store)
        XCTAssertEqual(FitLogApp.preserveCorruptStore(at: store, voiceNotesDirectory: voiceNotes,
                                                      timestamp: 1_700_000_000), 1_700_000_000)   // listed, copied
        try Data([0x02]).write(to: store)
        var failing = RecoveryRecordingsList.IO.live
        failing.write = { _, _ in throw Injected() }      // the newer recovery gets no list…
        failing.copy = { _, _ in throw Injected() }       // …and no copies
        XCTAssertEqual(FitLogApp.preserveCorruptStore(at: store, voiceNotesDirectory: voiceNotes,
                                                      timestamp: 1_797_000_000, listIO: failing), 1_797_000_000)
        try Data([0x03]).write(to: store)
        let older = folder.appendingPathComponent("default.store.corrupt-1700000000.VoiceNotes")
        let newer = folder.appendingPathComponent("default.store.corrupt-1797000000.VoiceNotes")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: older.path), [x.lastPathComponent])
        XCTAssertFalse(exists(newer.appendingPathComponent(x.lastPathComponent)), "test setup: the newer lacks X")

        VoiceNoteStore.deleteAudio(forId: id, in: voiceNotes, recoveryStore: .at(store))

        XCTAssertFalse(exists(x))
        XCTAssertEqual(try Data(contentsOf: newer.appendingPathComponent(x.lastPathComponent)), Data("X".utf8),
                       "cloned into the NEWER (no-list) set-aside store's copies folder")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: older.path), [x.lastPathComponent],
                       "the older folder is untouched")
    }

    /// Two clones under ONE plan: after the first, the shared held map records it — so a second decision about the same
    /// name makes no second clone (which would hit "file exists"), and a different name is still cloned.
    func testTwoClonesUnderOnePlan_theSharedHeldMapIsUpdatedAfterTheFirst() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let a = try recording(UUID(), "A", in: voiceNotes)
        let b = try recording(UUID(), "B", in: voiceNotes)
        let (store, copies) = try recover(voiceNotes, uncopied: [a.lastPathComponent, b.lastPathComponent])
        nonisolated(unsafe) var copiesMade: [String] = []
        var io = RecoveryRecordingsList.IO.live
        io.copy = { from, to in
            copiesMade.append(from.lastPathComponent)
            try FileManager.default.copyItem(at: from, to: to)
        }
        var plan = RecoveryRecordingsList.clonePlan(.at(store))

        try RecoveryRecordingsList.cloneBeforeDestroying(a.lastPathComponent, in: voiceNotes, plan: &plan, io: io)
        XCTAssertEqual(plan.held[copies]?.contains(a.lastPathComponent), true, "the first clone is recorded")
        try RecoveryRecordingsList.cloneBeforeDestroying(a.lastPathComponent, in: voiceNotes, plan: &plan, io: io)
        try RecoveryRecordingsList.cloneBeforeDestroying(b.lastPathComponent, in: voiceNotes, plan: &plan, io: io)

        XCTAssertEqual(copiesMade, [a.lastPathComponent, b.lastPathComponent],
                       "A cloned once — the second decision saw the first clone — and B cloned too")
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: copies.path)),
                       [a.lastPathComponent, b.lastPathComponent])
    }

    /// A copies folder that EXISTS but can't be listed: it can't tell whether the copy is there — never "empty" — so
    /// nothing is deleted or replaced.
    func testCopiesFolderCantBeListed_cantTell_deletesNothing_andTheReRecordThrows() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let id = UUID()
        let live = try recording(id, "take", in: voiceNotes)
        let (store, copies) = try recover(voiceNotes, uncopied: [live.lastPathComponent])
        var io = RecoveryRecordingsList.IO.live
        io.listFolder = { folder in
            if folder.standardizedFileURL == copies.standardizedFileURL {
                throw CocoaError(.fileReadNoPermission)
            }
            return try FileManager.default.contentsOfDirectory(atPath: folder.path)
        }

        VoiceNoteStore.deleteAudio(forId: id, in: voiceNotes, recoveryStore: .at(store), listIO: io)
        XCTAssertEqual(try Data(contentsOf: live), Data("take".utf8), "nothing deleted")
        XCTAssertFalse(exists(copies.appendingPathComponent(live.lastPathComponent)), "and nothing cloned blindly")

        let temp = try makeTempDir("tmp").appendingPathComponent("new.m4a")
        try Data("new".utf8).write(to: temp)
        XCTAssertThrowsError(try VoiceNoteStore.store(tempURL: temp, as: live.lastPathComponent, in: voiceNotes,
                                                      recoveryStore: .at(store), listIO: io))
        XCTAssertEqual(try Data(contentsOf: live), Data("take".utf8), "nothing replaced")
    }

    /// A store folder that doesn't exist (so no store file either): it can't tell what the set-aside store owns —
    /// nothing is deleted or replaced. (A folder that exists but can't be listed: `StoreLocationTests`.)
    func testCantTell_storeFolderMissing_deletesNothing_andTheReRecordThrows() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let id = UUID()
        let live = try recording(id, "take", in: voiceNotes)
        let unreadable = FileManager.default.temporaryDirectory
            .appendingPathComponent("absent-\(UUID().uuidString)", isDirectory: true).appendingPathComponent("default.store")

        VoiceNoteStore.deleteAudio(forId: id, in: voiceNotes, recoveryStore: .at(unreadable))
        XCTAssertTrue(exists(live))

        let temp = try makeTempDir("tmp").appendingPathComponent("new.m4a")
        try Data("new".utf8).write(to: temp)
        XCTAssertThrowsError(try VoiceNoteStore.store(tempURL: temp, as: live.lastPathComponent, in: voiceNotes,
                                                      recoveryStore: .at(unreadable)))
        XCTAssertEqual(try Data(contentsOf: live), Data("take".utf8))
    }

    /// An explicit in-memory store: it has no file, so nothing can have been set aside — deleted as normal.
    func testInMemoryStore_deletesAsNormal() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let id = UUID()
        let live = try recording(id, "take", in: voiceNotes)
        let inMemory = ModelConfiguration(schema: Schema(fitLogModels), isStoredInMemoryOnly: true,
                                          cloudKitDatabase: .none)
        XCTAssertEqual(RecoveryRecordingsList.RecoveryStore.of(inMemory), .inMemory)

        VoiceNoteStore.deleteAudio(forId: id, in: voiceNotes, recoveryStore: .of(inMemory), listIO: failingCopy())

        XCTAssertFalse(exists(live))
    }

    /// No container or configuration to look at: it can't tell — nothing is deleted or replaced, and the re-record fails.
    func testNoConfiguration_cantTell_deletesNothing_andTheReRecordThrows() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let id = UUID()
        let live = try recording(id, "take", in: voiceNotes)
        XCTAssertEqual(RecoveryRecordingsList.RecoveryStore.of(nil), .unknown)

        VoiceNoteStore.deleteAudio(forId: id, in: voiceNotes, recoveryStore: .of(nil))
        XCTAssertTrue(exists(live), "a missing configuration is NOT \"nothing to protect\"")

        let temp = try makeTempDir("tmp").appendingPathComponent("new.m4a")
        try Data("new".utf8).write(to: temp)
        XCTAssertThrowsError(try VoiceNoteStore.store(tempURL: temp, as: live.lastPathComponent, in: voiceNotes,
                                                      recoveryStore: .unknown))
        XCTAssertEqual(try Data(contentsOf: live), Data("take".utf8))
    }

    // MARK: - The delete the user sees (the repository clones BEFORE its save)

    private func storeWithANote() throws -> (ModelContext, WorkoutSession, ExerciseNote) {
        let schema = Schema(fitLogModels)
        let ctx = ModelContext(try ModelContainer(for: schema, configurations: [
            ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)]))
        let session = WorkoutSession(dayKey: "2026-10-19", status: "finished")
        let note = ExerciseNote(sessionID: session.id, exerciseID: "bench_press", text: "",
                                audioPath: VoiceNoteStore.filename(for: UUID()))
        ctx.insert(session)
        ctx.insert(note)
        try ctx.save()
        return (ctx, session, note)
    }

    /// The clone exists BEFORE the save — observed from inside the save itself (`deleteSaveFault`, asked just before
    /// it) — while the live recording is still in place; the live file goes only after the save.
    func testRepositoryDelete_listedUncopied_clonedBeforeTheSave_liveRemovedOnlyAfter() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let (ctx, session, note) = try storeWithANote()
        let owned = try recording(note.id, "take", in: voiceNotes)
        let (store, copies) = try recover(voiceNotes, uncopied: [owned.lastPathComponent])
        let clone = copies.appendingPathComponent(owned.lastPathComponent)
        nonisolated(unsafe) var atTheSave: (clone: Bool, live: Bool)? = nil
        var repo = WorkoutRepository(context: ctx)
        repo.audioDirectoryOverride = voiceNotes
        repo.recoveryStoreURLOverride = store
        repo.deleteSaveFault = {
            atTheSave = (FileManager.default.fileExists(atPath: clone.path),
                         FileManager.default.fileExists(atPath: owned.path))
            return nil   // let the save go ahead
        }

        try repo.deleteSession(session)

        XCTAssertEqual(atTheSave?.clone, true, "the clone is made BEFORE the save")
        XCTAssertEqual(atTheSave?.live, true, "the live recording is still in place at the save — never moved")
        XCTAssertEqual(try ModelContext(ctx.container).fetch(FetchDescriptor<WorkoutSession>()).count, 0)
        XCTAssertFalse(exists(owned), "removed only after the save")
        XCTAssertEqual(try Data(contentsOf: clone), Data("take".utf8))
    }

    func testRepositoryDelete_cloneFails_theDeleteFails_nothingChanges() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let (ctx, session, note) = try storeWithANote()
        let owned = try recording(note.id, "take", in: voiceNotes)
        let (store, copies) = try recover(voiceNotes, uncopied: [owned.lastPathComponent])
        var repo = WorkoutRepository(context: ctx)
        repo.audioDirectoryOverride = voiceNotes
        repo.recoveryStoreURLOverride = store
        repo.recoveryListIO = failingCopy()

        XCTAssertThrowsError(try repo.deleteSession(session), "the user sees \"Couldn't delete\"")

        XCTAssertEqual(try ModelContext(ctx.container).fetch(FetchDescriptor<WorkoutSession>()).count, 1,
                       "rolled back — the workout is still there")
        XCTAssertEqual(try Data(contentsOf: owned), Data("take".utf8), "nothing deleted")
        XCTAssertFalse(exists(copies.appendingPathComponent(owned.lastPathComponent)))
    }

    /// A crash (or failure) between the clone and the save: the live recording AND its clone both exist — no undo.
    func testRepositoryDelete_failureBetweenTheCloneAndTheSave_liveAndCloneBothExist() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let (ctx, session, note) = try storeWithANote()
        let owned = try recording(note.id, "take", in: voiceNotes)
        let (store, copies) = try recover(voiceNotes, uncopied: [owned.lastPathComponent])
        var repo = WorkoutRepository(context: ctx)
        repo.audioDirectoryOverride = voiceNotes
        repo.recoveryStoreURLOverride = store
        repo.deleteSaveFault = { Injected() }

        XCTAssertThrowsError(try repo.deleteSession(session))

        XCTAssertEqual(try Data(contentsOf: owned), Data("take".utf8), "the live recording is untouched")
        XCTAssertEqual(try Data(contentsOf: copies.appendingPathComponent(owned.lastPathComponent)), Data("take".utf8),
                       "the clone stays — the copy that recovery should have made")
    }

    /// The no-list case through the repository: the session's recording is cloned before the save.
    func testRepositoryDelete_noList_clonesBeforeTheSave() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let (ctx, session, note) = try storeWithANote()
        let (store, copies) = try recoverWithoutAList(voiceNotes, timestamp: timestamp)
        let owned = try recording(note.id, "take", in: voiceNotes)
        let clone = copies.appendingPathComponent(owned.lastPathComponent)
        nonisolated(unsafe) var clonedAtTheSave = false
        var repo = WorkoutRepository(context: ctx)
        repo.audioDirectoryOverride = voiceNotes
        repo.recoveryStoreURLOverride = store
        repo.deleteSaveFault = { clonedAtTheSave = FileManager.default.fileExists(atPath: clone.path); return nil }

        try repo.deleteSession(session)

        XCTAssertTrue(clonedAtTheSave)
        XCTAssertFalse(exists(owned))
        XCTAssertEqual(try Data(contentsOf: clone), Data("take".utf8))
    }

    // MARK: - The copies carry .complete

    /// Every copy is given `.complete` protection (the simulator doesn't report the class, so the call is observed),
    /// before it is renamed into place.
    func testRecovery_everyCopyIsGivenCompleteProtection_beforeItIsInPlace() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let names = [try recording(UUID(), "a", in: voiceNotes), try recording(UUID(), "b", in: voiceNotes)]
            .map(\.lastPathComponent)
        let folder = try makeTempDir("store")
        let store = folder.appendingPathComponent("default.store")
        try Data([0x01]).write(to: store)
        nonisolated(unsafe) var protected: [String] = []
        var io = RecoveryRecordingsList.IO.live
        io.protect = { url in protected.append(url.lastPathComponent) }

        FitLogApp.preserveCorruptStore(at: store, voiceNotesDirectory: voiceNotes, timestamp: timestamp, listIO: io)

        XCTAssertEqual(protected.count, 2, "one protection per copy")
        for name in names {
            XCTAssertTrue(protected.contains { $0.hasPrefix("." + name + ".") && $0.hasSuffix(".partial") },
                          "\(name)'s copy protected under its temporary name, before the rename")
        }
        let copies = folder.appendingPathComponent("default.store.corrupt-\(timestamp).VoiceNotes")
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: copies.path)), Set(names))
    }
}
