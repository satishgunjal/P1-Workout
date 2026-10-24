import XCTest
import SwiftData
@testable import FitLog

/// The launch orphan sweep deletes an unowned recording only when it can be SURE (VN6, amended 2026-10-16; DATA
/// SAFETY, operator decisions 2026-10-16): never while a store recovery is unresolved — the flag set, OR a set-aside
/// store without a readable, well-formed recordings list ((dm), 2026-10-19); never a name on any recovery's list;
/// never when either owner read fails; never a recording older than `orphanDeleteWindow`
/// (7 days), undated, or dated in the future. It runs once per launch. When every check passes, the fresh true
/// orphans still go and owned files stay. Every test runs against its own temporary folders and its own UserDefaults
/// suite — never the real `Application Support/` or the app's defaults.
@MainActor
final class VoiceNoteOrphanSweepTests: XCTestCase {

    private struct FetchFailed: Error {}
    private struct RemoveFailed: Error {}

    private let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 24 * 60 * 60

    private func makeTempDir(_ label: String = "VoiceNoteOrphanSweepTests") throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func makeDefaults() -> UserDefaults {
        let name = "VoiceNoteOrphanSweepTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        return defaults
    }

    @discardableResult
    private func file(_ name: String, in dir: URL) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try Data([0x01, 0x02]).write(to: url)
        return url
    }

    private func setModified(_ url: URL, _ date: Date) throws {
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    /// A note-owned recording, a session-owned recording, and a true orphan — all modified "now" (fresh).
    private func threeRecordings(in dir: URL) throws -> (note: URL, session: URL, orphan: URL) {
        (try file(VoiceNoteStore.filename(for: UUID()), in: dir),
         try file(VoiceNoteStore.filename(for: UUID()), in: dir),
         try file(VoiceNoteStore.filename(for: UUID()), in: dir))
    }

    private func sweep(_ dir: URL, notes: @escaping () throws -> [String?] = { [] },
                       sessions: @escaping () throws -> [String?] = { [] },
                       recoveryPending: Bool = false, listed: Set<String> = [], now: Date? = nil,
                       modificationDate: ((URL) -> Date?)? = nil,
                       remove: ((URL) throws -> Void)? = nil)
        -> VoiceNoteStore.OrphanSweepOutcome {
        // The real date reader and remover are resolved here, on the main actor, not in a default argument.
        VoiceNoteStore.sweepOrphans(in: dir, noteAudioPaths: notes, sessionAudioPaths: sessions,
                                    isRecoveryPending: recoveryPending, listedNames: listed, now: now ?? Date(),
                                    modificationDate: modificationDate ?? VoiceNoteStore.defaultModificationDate,
                                    remove: remove ?? VoiceNoteStore.defaultRemover)
    }

    private func emptyStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    // MARK: - A failed owner read deletes nothing

    func testSweep_notesFetchFails_deletesNothing() throws {
        let dir = try makeTempDir()
        let f = try threeRecordings(in: dir)

        let out = sweep(dir, notes: { throw FetchFailed() }, sessions: { [f.session.lastPathComponent] })

        XCTAssertEqual(out.skipped, .ownersUnreadable)
        XCTAssertEqual(out.removed, 0, "a failed notes read must delete nothing")
        XCTAssertTrue(exists(f.note), "a note's recording must survive a failed notes read")
        XCTAssertTrue(exists(f.session))
        XCTAssertTrue(exists(f.orphan), "on any doubt, even a true orphan is kept until a clean read")
    }

    func testSweep_sessionsFetchFails_deletesNothing() throws {
        let dir = try makeTempDir()
        let f = try threeRecordings(in: dir)

        let out = sweep(dir, notes: { [f.note.lastPathComponent] }, sessions: { throw FetchFailed() })

        XCTAssertEqual(out.skipped, .ownersUnreadable)
        XCTAssertEqual(out.removed, 0, "a failed sessions read must delete nothing")
        for url in [f.note, f.session, f.orphan] { XCTAssertTrue(exists(url)) }
    }

    func testSweep_bothFetchesFail_deletesNothing() throws {
        let dir = try makeTempDir()
        let f = try threeRecordings(in: dir)

        let out = sweep(dir, notes: { throw FetchFailed() }, sessions: { throw FetchFailed() })

        XCTAssertEqual(out.removed, 0)
        for url in [f.note, f.session, f.orphan] { XCTAssertTrue(exists(url)) }
    }

    // MARK: - Every check passes → the fresh true orphans go

    func testSweep_bothFetchesSucceed_deletesOnlyTrueOrphans() throws {
        let dir = try makeTempDir()
        let f = try threeRecordings(in: dir)
        let notAudio = try file("keep.txt", in: dir)

        let out = sweep(dir, notes: { [f.note.lastPathComponent, nil] },          // a note without audio is nil
                        sessions: { [nil, f.session.lastPathComponent] })

        XCTAssertNil(out.skipped)
        XCTAssertEqual(out.removed, 1, "exactly the one unowned recording")
        XCTAssertFalse(exists(f.orphan), "a fresh true orphan is still deleted")
        XCTAssertTrue(exists(f.note), "a note-owned recording is kept")
        XCTAssertTrue(exists(f.session), "a session-owned recording is kept (the union of both owners)")
        XCTAssertTrue(exists(notAudio), "only .m4a files are considered")
    }

    /// The real launch path's owner reads, from a real (in-memory) store, with no recovery pending.
    func testSweep_realStoreOwners_keepsBothOwners_deletesTheOrphan() throws {
        let dir = try makeTempDir()
        let storeDir = try makeTempDir("VoiceNoteOrphanSweepTests-store")
        let f = try threeRecordings(in: dir)
        let ctx = try emptyStore()
        let session = WorkoutSession(dayKey: "2026-10-16", status: "finished", audioPath: f.session.lastPathComponent)
        ctx.insert(session)
        ctx.insert(ExerciseNote(sessionID: session.id, exerciseID: "bench_press", text: "",
                                audioPath: f.note.lastPathComponent))
        ctx.insert(ExerciseNote(sessionID: session.id, exerciseID: "squat", text: "text only"))
        try ctx.save()

        let store = try file("default.store", in: storeDir)               // the live store file
        let out = VoiceNoteStore.sweepOrphans(in: dir, context: ctx, storeURL: store,
                                              defaults: makeDefaults(), now: Date())

        XCTAssertEqual(out.removed, 1)
        XCTAssertFalse(exists(f.orphan))
        XCTAssertTrue(exists(f.note))
        XCTAssertTrue(exists(f.session))
    }

    // MARK: - An unresolved store recovery deletes nothing

    func testSweep_recoveryPending_deletesNothing() throws {
        let dir = try makeTempDir()
        let f = try threeRecordings(in: dir)

        let out = sweep(dir, recoveryPending: true)

        XCTAssertEqual(out.skipped, .recoveryPending)
        XCTAssertEqual(out.removed, 0, "the owners may be in the store that was set aside — delete nothing")
        for url in [f.note, f.session, f.orphan] { XCTAssertTrue(exists(url)) }
    }

    /// THE REVIEW'S CASE: a recovery set the store aside; the user tapped OK (the flag is cleared); recordings
    /// from just before the failure are only 2 days old, so the age guard alone would not save them.
    func testSweep_setAsideStore_flagSetThenCleared_twoDayOldRecordings_deletesNothing() throws {
        let dir = try makeTempDir()
        let storeDir = try makeTempDir("VoiceNoteOrphanSweepTests-store")
        let storeURL = storeDir.appendingPathComponent("default.store")
        try file("default.store.corrupt-1797000000", in: storeDir)        // the set-aside store
        try file("default.store-wal.corrupt-1797000000", in: storeDir)
        try file("default.store", in: storeDir)                            // the fresh, empty store
        let f = try threeRecordings(in: dir)
        for url in [f.note, f.session, f.orphan] { try setModified(url, fixedNow.addingTimeInterval(-2 * day)) }
        let ctx = try emptyStore()                                         // a fresh store: no owners at all
        let defaults = makeDefaults()

        // The recovery launch: the flag is set.
        defaults.set(true, forKey: UserDefaultsKeys.storeRecoveryOccurred)
        let onRecovery = VoiceNoteStore.sweepOrphans(in: dir, context: ctx, storeURL: storeURL,
                                                     defaults: defaults, now: fixedNow)
        XCTAssertEqual(onRecovery.skipped, .recoveryPending)

        // A later launch: the user tapped OK, so the flag is cleared — the set-aside files are still there.
        defaults.set(false, forKey: UserDefaultsKeys.storeRecoveryOccurred)
        let later = VoiceNoteStore.sweepOrphans(in: dir, context: ctx, storeURL: storeURL,
                                                defaults: defaults, now: fixedNow)
        XCTAssertEqual(later.skipped, .recoveryPending, "the set-aside store is the durable signal")
        XCTAssertEqual(later.removed, 0)
        for url in [f.note, f.session, f.orphan] {
            XCTAssertTrue(exists(url), "a 2-day-old recording whose owner is in the set-aside store must survive")
        }
    }

    /// A recovered empty store with OLD recordings deletes nothing, that launch or later — even after the
    /// set-aside files are gone and the flag is cleared, the age guard keeps them.
    func testSweep_recoveredEmptyStore_oldRecordings_deletesNothing_thatLaunchOrLater() throws {
        let dir = try makeTempDir()
        let old = try threeRecordings(in: dir)
        for url in [old.note, old.session, old.orphan] { try setModified(url, fixedNow.addingTimeInterval(-30 * day)) }

        XCTAssertEqual(sweep(dir, recoveryPending: true, now: fixedNow).removed, 0)

        let newRecording = try file(VoiceNoteStore.filename(for: UUID()), in: dir)
        try setModified(newRecording, fixedNow.addingTimeInterval(day))
        let later = sweep(dir, notes: { [newRecording.lastPathComponent] }, recoveryPending: false,
                          now: fixedNow.addingTimeInterval(2 * day))

        XCTAssertEqual(later.removed, 0, "every old recording is older than 7 days — kept")
        XCTAssertEqual(later.keptOld, 3)
        for url in [old.note, old.session, old.orphan, newRecording] { XCTAssertTrue(exists(url)) }
    }

    // MARK: - The real launch path's reading of the recovery state (fix 4)

    func testRecoveryPending_readsTheFlagAndTheSetAsideStoreFiles() throws {
        let storeDir = try makeTempDir("VoiceNoteOrphanSweepTests-store")
        let storeURL = storeDir.appendingPathComponent("default.store")
        try file("default.store", in: storeDir)
        try file("default.store-wal", in: storeDir)
        try file("default.store.backup", in: storeDir)                     // a near-miss: no ".corrupt-"
        try file("other.store.corrupt-1", in: storeDir)                    // a near-miss: another store's name
        let defaults = makeDefaults()

        XCTAssertFalse(VoiceNoteStore.recoveryPending(storeURL: storeURL, defaults: defaults),
                       "no flag, no set-aside file → nothing pending")

        defaults.set(true, forKey: UserDefaultsKeys.storeRecoveryOccurred)
        XCTAssertTrue(VoiceNoteStore.recoveryPending(storeURL: storeURL, defaults: defaults), "the flag alone")
        defaults.set(false, forKey: UserDefaultsKeys.storeRecoveryOccurred)

        for name in ["default.store.corrupt-1797000000", "default.store-wal.corrupt-1797000000",
                     "default.store-shm.corrupt-1797000000"] {
            let setAside = try file(name, in: storeDir)
            XCTAssertTrue(VoiceNoteStore.recoveryPending(storeURL: storeURL, defaults: defaults),
                          "a set-aside file alone (\(name)) → pending")
            try FileManager.default.removeItem(at: setAside)
        }
        XCTAssertFalse(VoiceNoteStore.recoveryPending(storeURL: storeURL, defaults: defaults))
    }

    func testRecoveryPending_whenItCantTell_isPending() {
        let defaults = makeDefaults()
        XCTAssertTrue(VoiceNoteStore.recoveryPending(storeURL: nil, defaults: defaults), "no store URL → doubt")
        let unlistable = FileManager.default.temporaryDirectory
            .appendingPathComponent("absent-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("default.store")
        XCTAssertTrue(VoiceNoteStore.recoveryPending(storeURL: unlistable, defaults: defaults),
                      "a store folder that doesn't exist → doubt")
    }

    // MARK: - A recovery's recordings list ((dm), operator decisions 2026-10-19)

    /// A store folder holding a live store file, ready for a real `preserveCorruptStore`.
    private func makeStoreFolder() throws -> (folder: URL, store: URL) {
        let folder = try makeTempDir("VoiceNoteOrphanSweepTests-store")
        let store = try file("default.store", in: folder)
        return (folder, store)
    }

    /// A real recovery: the store's files set aside and the list of `voiceNotes` written; then the fresh store file
    /// a relaunch would open in its place.
    private func recover(_ store: URL, voiceNotes: URL, timestamp: Int) throws {
        XCTAssertEqual(FitLogApp.preserveCorruptStore(at: store, voiceNotesDirectory: voiceNotes, timestamp: timestamp),
                       timestamp)
        try file(store.lastPathComponent, in: store.deletingLastPathComponent())
    }

    private func listURL(_ store: URL, timestamp: Int) -> URL {
        store.deletingLastPathComponent().appendingPathComponent(
            RecoveryRecordingsList.listName(storeName: store.lastPathComponent, timestamp: timestamp))
    }

    /// With a list: a LISTED unowned recording under 7 days old is kept; an UNLISTED unowned one under 7 days old is
    /// deleted; owned ones are kept. The recovery's alert has been acknowledged (the flag is cleared).
    func testSweep_withAList_keepsAListedUnownedRecording_deletesAnUnlistedOne_keepsOwned() throws {
        let dir = try makeTempDir()
        let (_, store) = try makeStoreFolder()
        let listed = try file(VoiceNoteStore.filename(for: UUID()), in: dir)   // its owner is in the store set aside
        try recover(store, voiceNotes: dir, timestamp: 1_797_000_000)
        let ctx = try emptyStore()                                         // the fresh store
        let f = try threeRecordings(in: dir)                               // made after the recovery
        let session = WorkoutSession(dayKey: "2026-10-19", status: "finished", audioPath: f.session.lastPathComponent)
        ctx.insert(session)
        ctx.insert(ExerciseNote(sessionID: session.id, exerciseID: "bench_press", text: "",
                                audioPath: f.note.lastPathComponent))
        try ctx.save()
        for url in [listed, f.note, f.session, f.orphan] { try setModified(url, fixedNow.addingTimeInterval(-day)) }

        let out = VoiceNoteStore.sweepOrphans(in: dir, context: ctx, storeURL: store, defaults: makeDefaults(),
                                              now: fixedNow)

        XCTAssertNil(out.skipped, "every set-aside store has its list — the sweep runs")
        XCTAssertTrue(exists(listed), "a recording on the recovery's list is never deleted, even when fresh and unowned")
        XCTAssertEqual(out.keptListed, 1)
        XCTAssertFalse(exists(f.orphan), "an unlisted, unowned recording under 7 days old is still deleted")
        XCTAssertEqual(out.removed, 1)
        XCTAssertTrue(exists(f.note), "a note-owned recording is kept")
        XCTAssertTrue(exists(f.session), "a session-owned recording is kept")
    }

    /// The list never protects an OLD orphan less than before: an unlisted unowned recording over 7 days old is
    /// still kept by the age rule.
    func testSweep_withAList_unlistedOldOrphan_isStillKept() throws {
        let dir = try makeTempDir()
        let (_, store) = try makeStoreFolder()
        try recover(store, voiceNotes: dir, timestamp: 1_797_000_000)
        let old = try file(VoiceNoteStore.filename(for: UUID()), in: dir)
        try setModified(old, fixedNow.addingTimeInterval(-30 * day))

        let out = VoiceNoteStore.sweepOrphans(in: dir, context: try emptyStore(), storeURL: store,
                                              defaults: makeDefaults(), now: fixedNow)

        XCTAssertEqual(out.removed, 0)
        XCTAssertEqual(out.keptOld, 1)
        XCTAssertTrue(exists(old))
    }

    /// A failed list write leaves no list — and then the sweep deletes nothing, even a fresh unlisted orphan.
    func testSweep_listWriteFailed_noList_deletesNothing() throws {
        let dir = try makeTempDir()
        let (folder, store) = try makeStoreFolder()
        let before = try file(VoiceNoteStore.filename(for: UUID()), in: dir)
        var io = RecoveryRecordingsList.IO.live
        io.write = { _, _ in throw RemoveFailed() }
        XCTAssertNotNil(FitLogApp.preserveCorruptStore(at: store, voiceNotesDirectory: dir, timestamp: 1_797_000_000,
                                                       listIO: io))
        try file("default.store", in: folder)
        XCTAssertFalse(exists(listURL(store, timestamp: 1_797_000_000)), "a failed write leaves no list")
        let after = try file(VoiceNoteStore.filename(for: UUID()), in: dir)

        let out = VoiceNoteStore.sweepOrphans(in: dir, context: try emptyStore(), storeURL: store,
                                              defaults: makeDefaults(), now: Date())

        XCTAssertEqual(out.skipped, .recoveryPending, "a set-aside store without a list — the guard stays fully on")
        XCTAssertEqual(out.removed, 0)
        XCTAssertTrue(exists(before))
        XCTAssertTrue(exists(after), "even a recording made after the recovery is kept while a list is missing")
    }

    /// Two set-aside stores, one without a list → nothing deleted, not even what the other list leaves unprotected.
    func testSweep_twoSetAsideStores_oneWithoutAList_deletesNothing() throws {
        let dir = try makeTempDir()
        let (folder, store) = try makeStoreFolder()
        try recover(store, voiceNotes: dir, timestamp: 1_797_000_000)       // a recovery WITH its list
        try file("default.store.corrupt-1798000000", in: folder)          // an older-style recovery: no list
        try file("default.store-wal.corrupt-1798000000", in: folder)
        let orphan = try file(VoiceNoteStore.filename(for: UUID()), in: dir)

        let out = VoiceNoteStore.sweepOrphans(in: dir, context: try emptyStore(), storeURL: store,
                                              defaults: makeDefaults(), now: Date())

        XCTAssertEqual(out.skipped, .recoveryPending)
        XCTAssertEqual(out.removed, 0)
        XCTAssertTrue(exists(orphan), "one set-aside store has no list — its recordings can't be told apart")
    }

    /// A malformed list → nothing deleted. Each malformation in turn replaces the recovery's real list.
    func testSweep_malformedList_deletesNothing() throws {
        let valid = try XCTUnwrap(RecoveryRecordingsList.encode(["A.m4a", "B.m4a"]))
        let text = try XCTUnwrap(String(data: valid, encoding: .utf8))
        var invalidByte = valid                                   // one name's first byte made invalid UTF-8
        invalidByte[try XCTUnwrap(invalidByte.firstIndex(of: UInt8(ascii: "B")))] = 0xFF
        let malformed: [String: Data] = [
            "an empty file": Data(),
            "another header": Data(text.replacingOccurrences(of: "FitLog recordings list", with: "FitLog recording list").utf8),
            "another version": Data(text.replacingOccurrences(of: "version 1", with: "version 2").utf8),
            "a count too high": Data(text.replacingOccurrences(of: "count 2", with: "count 3").utf8),
            "a count too low": Data(text.replacingOccurrences(of: "count 2", with: "count 1").utf8),
            "a leading zero": Data(text.replacingOccurrences(of: "count 2", with: "count 02").utf8),
            "no end line": Data(text.replacingOccurrences(of: "end\n", with: "").utf8),
            "no final line feed": Data(valid.dropLast()),
            "a line after end": Data((text + "C.m4a\n").utf8),
            "carriage returns": Data(text.replacingOccurrences(of: "\n", with: "\r\n").utf8),
            "a byte-order mark": Data([0xEF, 0xBB, 0xBF]) + valid,
            "an invalid byte": invalidByte,
            "a duplicate name": Data(text.replacingOccurrences(of: "B.m4a", with: "A.m4a").utf8),
            "an empty name": Data(text.replacingOccurrences(of: "B.m4a", with: "").utf8),
            "a path": Data(text.replacingOccurrences(of: "B.m4a", with: "x/B.m4a").utf8),
        ]
        for (label, bytes) in malformed {
            let dir = try makeTempDir()
            let (_, store) = try makeStoreFolder()
            try recover(store, voiceNotes: dir, timestamp: 1_797_000_000)
            try bytes.write(to: listURL(store, timestamp: 1_797_000_000))
            let orphan = try file(VoiceNoteStore.filename(for: UUID()), in: dir)

            XCTAssertEqual(RecoveryRecordingsList.check(storeURL: store), .unsure, "\(label) → unreadable")
            let out = VoiceNoteStore.sweepOrphans(in: dir, context: try emptyStore(), storeURL: store,
                                                  defaults: makeDefaults(), now: Date())
            XCTAssertEqual(out.skipped, .recoveryPending, "\(label): the guard stays fully on")
            XCTAssertEqual(out.removed, 0, "\(label): nothing deleted")
            XCTAssertTrue(exists(orphan), "\(label)")
        }
    }

    /// A recovery awaiting acknowledgement → nothing deleted, even with a good list.
    func testSweep_recoveryAwaitingAcknowledgement_withAList_deletesNothing() throws {
        let dir = try makeTempDir()
        let (_, store) = try makeStoreFolder()
        try recover(store, voiceNotes: dir, timestamp: 1_797_000_000)
        let orphan = try file(VoiceNoteStore.filename(for: UUID()), in: dir)
        let defaults = makeDefaults()
        defaults.set(true, forKey: UserDefaultsKeys.storeRecoveryOccurred)

        let out = VoiceNoteStore.sweepOrphans(in: dir, context: try emptyStore(), storeURL: store, defaults: defaults,
                                              now: Date())

        XCTAssertEqual(out.skipped, .recoveryPending)
        XCTAssertEqual(out.removed, 0)
        XCTAssertTrue(exists(orphan))
    }

    /// A set-aside name this code doesn't recognise → it can't be sure → nothing deleted.
    func testSweep_unrecognisedSetAsideName_deletesNothing() throws {
        let dir = try makeTempDir()
        let (folder, store) = try makeStoreFolder()
        try recover(store, voiceNotes: dir, timestamp: 1_797_000_000)
        try file("default.store.corrupt-1797000000.old", in: folder)
        let orphan = try file(VoiceNoteStore.filename(for: UUID()), in: dir)

        let out = VoiceNoteStore.sweepOrphans(in: dir, context: try emptyStore(), storeURL: store,
                                              defaults: makeDefaults(), now: Date())

        XCTAssertEqual(out.skipped, .recoveryPending)
        XCTAssertTrue(exists(orphan))
    }

    /// Two recoveries, each with its list: a name on EITHER list is kept.
    func testSweep_twoRecoveriesWithLists_keepsTheNamesOnEitherList() throws {
        let dir = try makeTempDir()
        let (_, store) = try makeStoreFolder()
        let first = try file(VoiceNoteStore.filename(for: UUID()), in: dir)
        try recover(store, voiceNotes: dir, timestamp: 1_797_000_000)
        try FileManager.default.removeItem(at: first)          // gone again — the first list still names it
        let second = try file(VoiceNoteStore.filename(for: UUID()), in: dir)
        try recover(store, voiceNotes: dir, timestamp: 1_798_000_000)
        try file(first.lastPathComponent, in: dir)              // back (say, restored) — still on the first list
        let orphan = try file(VoiceNoteStore.filename(for: UUID()), in: dir)

        let out = VoiceNoteStore.sweepOrphans(in: dir, context: try emptyStore(), storeURL: store,
                                              defaults: makeDefaults(), now: Date())

        XCTAssertNil(out.skipped)
        XCTAssertTrue(exists(first), "on the first recovery's list")
        XCTAssertTrue(exists(second), "on the second recovery's list")
        XCTAssertFalse(exists(orphan))
        XCTAssertEqual(out.keptListed, 2)
    }

    // MARK: - The age window (fix 5)

    func testSweep_orphanOlderThanSevenDays_isKept_sixDaysOld_isDeleted() throws {
        XCTAssertEqual(VoiceNoteStore.orphanDeleteWindow, 7 * 24 * 60 * 60, "the window is 7 days")
        let dir = try makeTempDir()
        let owned = try file(VoiceNoteStore.filename(for: UUID()), in: dir)
        let eightDaysOld = try file(VoiceNoteStore.filename(for: UUID()), in: dir)
        let sixDaysOld = try file(VoiceNoteStore.filename(for: UUID()), in: dir)
        try setModified(owned, fixedNow.addingTimeInterval(-30 * day))
        try setModified(eightDaysOld, fixedNow.addingTimeInterval(-8 * day))
        try setModified(sixDaysOld, fixedNow.addingTimeInterval(-6 * day))

        let out = sweep(dir, notes: { [owned.lastPathComponent] }, now: fixedNow)

        XCTAssertEqual(out.removed, 1)
        XCTAssertEqual(out.keptOld, 1)
        XCTAssertTrue(exists(eightDaysOld), "an unowned recording older than 7 days is kept")
        XCTAssertFalse(exists(sixDaysOld), "an unowned recording within 7 days is still deleted")
        XCTAssertTrue(exists(owned), "an owned recording is kept, however old")
    }

    func testSweep_exactlySevenDaysOld_isKept_oneSecondYounger_isDeleted() throws {
        let dir = try makeTempDir()
        let atBoundary = try file(VoiceNoteStore.filename(for: UUID()), in: dir)
        let justUnder = try file(VoiceNoteStore.filename(for: UUID()), in: dir)
        try setModified(atBoundary, fixedNow.addingTimeInterval(-VoiceNoteStore.orphanDeleteWindow))
        try setModified(justUnder, fixedNow.addingTimeInterval(-VoiceNoteStore.orphanDeleteWindow + 1))

        let out = sweep(dir, now: fixedNow)

        XCTAssertTrue(exists(atBoundary), "exactly 7 days old is NOT under 7 days — kept (VN6: \"under 7 days old\")")
        XCTAssertFalse(exists(justUnder), "one second under 7 days is deleted")
        XCTAssertEqual(out.removed, 1)
        XCTAssertEqual(out.keptOld, 1)
    }

    func testSweep_undatedOrphan_isKept() throws {
        let dir = try makeTempDir()
        let undated = try file(VoiceNoteStore.filename(for: UUID()), in: dir)

        let out = sweep(dir, now: fixedNow, modificationDate: { _ in nil })

        XCTAssertEqual(out.removed, 0, "a file whose date can't be read is a doubt — keep it")
        XCTAssertEqual(out.keptUndated, 1)
        XCTAssertTrue(exists(undated))
    }

    func testSweep_futureDatedOrphan_isKept() throws {
        let dir = try makeTempDir()
        let futureDated = try file(VoiceNoteStore.filename(for: UUID()), in: dir)
        try setModified(futureDated, fixedNow.addingTimeInterval(day))

        let out = sweep(dir, now: fixedNow)

        XCTAssertEqual(out.removed, 0, "a modification date in the future is a doubt — keep the file")
        XCTAssertEqual(out.keptFutureDated, 1)
        XCTAssertTrue(exists(futureDated))
    }

    // MARK: - A failed delete; an unreadable folder (fixes 6, 7)

    func testSweep_failedDelete_isNotCountedAsRemoved() throws {
        let dir = try makeTempDir()
        let stuck = try file(VoiceNoteStore.filename(for: UUID()), in: dir)
        let other = try file(VoiceNoteStore.filename(for: UUID()), in: dir)

        let out = sweep(dir, remove: { url in
            if url.lastPathComponent == stuck.lastPathComponent { throw RemoveFailed() }
            try FileManager.default.removeItem(at: url)
        })

        XCTAssertEqual(out.removed, 1, "only the delete that succeeded counts")
        XCTAssertEqual(out.failedDeletes, 1)
        XCTAssertTrue(exists(stuck))
        XCTAssertFalse(exists(other), "a failed delete doesn't stop the rest")
    }

    func testSweep_unreadableFolder_isReported_deletesNothing() {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("absent-\(UUID().uuidString)")

        let out = sweep(missing)

        XCTAssertEqual(out.skipped, .folderUnreadable)
        XCTAssertEqual(out.removed, 0)
    }

    // MARK: - The PRODUCTION entry, sweepOrphans(context:), with an injected folder

    /// An on-disk store with no recovery beside it: the production entry finds the store from the container, as at
    /// launch, and sweeps — the fresh orphan goes, both owners' files stay.
    func testProductionEntry_onDiskStore_noRecovery_deletesTheOrphan_keepsOwners() throws {
        let dir = try makeTempDir()
        let storeFolder = try makeTempDir("VoiceNoteOrphanSweepTests-store")
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, url: storeFolder.appendingPathComponent("default.store"),
                                        cloudKitDatabase: .none)
        let ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let f = try threeRecordings(in: dir)
        let session = WorkoutSession(dayKey: "2026-10-19", status: "finished", audioPath: f.session.lastPathComponent)
        ctx.insert(session)
        ctx.insert(ExerciseNote(sessionID: session.id, exerciseID: "bench_press", text: "",
                                audioPath: f.note.lastPathComponent))
        try ctx.save()

        let removed = VoiceNoteStore.sweepOrphans(context: ctx, in: dir, defaults: makeDefaults())

        XCTAssertEqual(removed, 1)
        XCTAssertFalse(exists(f.orphan))
        XCTAssertTrue(exists(f.note))
        XCTAssertTrue(exists(f.session))
    }

    /// The same store after a recovery with its list: the production entry keeps the listed recording.
    func testProductionEntry_onDiskStore_afterARecovery_keepsTheListedRecording() throws {
        let dir = try makeTempDir()
        let storeFolder = try makeTempDir("VoiceNoteOrphanSweepTests-store")
        let storeURL = storeFolder.appendingPathComponent("default.store")
        try file("default.store", in: storeFolder)
        let listed = try file(VoiceNoteStore.filename(for: UUID()), in: dir)
        XCTAssertNotNil(FitLogApp.preserveCorruptStore(at: storeURL, voiceNotesDirectory: dir, timestamp: 1_797_000_000))
        let schema = Schema(fitLogModels)
        let ctx = ModelContext(try ModelContainer(for: schema, configurations: [
            ModelConfiguration(schema: schema, url: storeURL, cloudKitDatabase: .none)]))   // the fresh store
        let orphan = try file(VoiceNoteStore.filename(for: UUID()), in: dir)

        let removed = VoiceNoteStore.sweepOrphans(context: ctx, in: dir, defaults: makeDefaults())

        XCTAssertEqual(removed, 1)
        XCTAssertTrue(exists(listed), "on the recovery's list")
        XCTAssertFalse(exists(orphan))
    }

    /// An in-memory store through the production entry reads as unsure: nothing is deleted.
    func testProductionEntry_inMemoryStore_readsAsUnsure_deletesNothing() throws {
        let dir = try makeTempDir()
        let orphan = try file(VoiceNoteStore.filename(for: UUID()), in: dir)

        XCTAssertEqual(VoiceNoteStore.sweepOrphans(context: try emptyStore(), in: dir, defaults: makeDefaults()), 0)
        XCTAssertTrue(exists(orphan))
    }

    // MARK: - Once per launch

    func testLaunchSweepGate_runsTheSweepOncePerLaunch() {
        let gate = LaunchSweepGate()
        var runs = 0

        let first = gate.runOnce { runs += 1; return 2 }
        let second = gate.runOnce { runs += 1; return 5 }

        XCTAssertEqual(first, 2)
        XCTAssertNil(second, "a second call in the same launch is a no-op")
        XCTAssertEqual(runs, 1)
        XCTAssertTrue(gate.hasRun)
    }
}
