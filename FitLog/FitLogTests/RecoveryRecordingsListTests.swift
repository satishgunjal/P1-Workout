import XCTest
import SwiftData
@testable import FitLog

/// (dm), DATA SAFETY — a store recovery writes the name of EVERY entry then in `VoiceNotes/` into a list beside the
/// store it set aside (`<store>.corrupt-<ts>.recordings`), atomically; if the listing or the write fails, NO list is
/// written. The format is strict: anything that isn't exactly a version-1 list is unreadable. Every test runs against
/// its own temporary folders — never the real `Application Support/`.
@MainActor
final class RecoveryRecordingsListTests: XCTestCase {

    private struct Injected: Error {}

    private func makeTempDir(_ label: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("RecoveryRecordingsListTests-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func makeDefaults() -> UserDefaults {
        let name = "RecoveryRecordingsListTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        return defaults
    }

    @discardableResult
    private func file(_ name: String, in dir: URL) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try Data([0x01]).write(to: url)
        return url
    }

    private func names(in dir: URL) throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: dir.path))
    }

    // MARK: - A recovery writes the list

    /// The list holds every entry then in `VoiceNotes/` — recordings, hidden staged copies, other files and folders —
    /// in exactly the version-1 bytes, beside the set-aside store files.
    func testRecovery_writesAListOfEveryNameInVoiceNotes() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let a = VoiceNoteStore.filename(for: UUID()), b = VoiceNoteStore.filename(for: UUID())
        try file(a, in: voiceNotes)
        try file(b, in: voiceNotes)
        let staged = VoiceNoteStore.stagedCopyName()
        try file(staged, in: voiceNotes)
        try file("keep.txt", in: voiceNotes)
        try FileManager.default.createDirectory(at: voiceNotes.appendingPathComponent("sub"),
                                                withIntermediateDirectories: false)
        let storeFolder = try makeTempDir("store")
        let store = try file("default.store", in: storeFolder)
        try file("default.store-wal", in: storeFolder)

        XCTAssertEqual(FitLogApp.preserveCorruptStore(at: store, voiceNotesDirectory: voiceNotes, timestamp: 1_797_000_000),
                       1_797_000_000)

        XCTAssertEqual(try names(in: storeFolder), ["default.store.corrupt-1797000000",
                                                    "default.store-wal.corrupt-1797000000",
                                                    "default.store.corrupt-1797000000.recordings",
                                                    "default.store.corrupt-1797000000.VoiceNotes"],
                       "the set-aside files, their list and the copies — no temporary file left")
        let every = [a, b, staged, "keep.txt", "sub"]
        let bytes = try Data(contentsOf: storeFolder.appendingPathComponent("default.store.corrupt-1797000000.recordings"))
        let expected = (["FitLog recordings list", "version 1", "count 5"] + every.sorted() + ["end"])
            .map { $0 + "\n" }.joined()
        XCTAssertEqual(String(data: bytes, encoding: .utf8), expected, "exactly the version-1 format")
        XCTAssertEqual(RecoveryRecordingsList.decode(bytes), Set(every))
        try file("default.store", in: storeFolder)                       // the fresh store
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: store), .clear(listed: Set(every)))
        XCTAssertEqual(try names(in: voiceNotes), Set(every), "the recordings themselves are untouched")
    }

    /// An empty `VoiceNotes/` gives a well-formed list of no names — the recovery is accounted for.
    func testRecovery_emptyVoiceNotes_writesAnEmptyList() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let storeFolder = try makeTempDir("store")
        let store = try file("default.store", in: storeFolder)

        FitLogApp.preserveCorruptStore(at: store, voiceNotesDirectory: voiceNotes, timestamp: 7)

        let bytes = try Data(contentsOf: storeFolder.appendingPathComponent("default.store.corrupt-7.recordings"))
        XCTAssertEqual(String(data: bytes, encoding: .utf8), "FitLog recordings list\nversion 1\ncount 0\nend\n")
        try file("default.store", in: storeFolder)                       // the fresh store
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: store), .clear(listed: []))
    }

    // MARK: - A failed list write leaves no list

    func testRecovery_voiceNotesCantBeListed_writesNoList() throws {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("absent-\(UUID().uuidString)")
        let storeFolder = try makeTempDir("store")
        let store = try file("default.store", in: storeFolder)

        XCTAssertNotNil(FitLogApp.preserveCorruptStore(at: store, voiceNotesDirectory: missing, timestamp: 9))

        XCTAssertEqual(try names(in: storeFolder), ["default.store.corrupt-9"], "the store is set aside; no list")
        try file("default.store", in: storeFolder)                       // the fresh store
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: store), .unsure)
    }

    func testRecovery_writeFails_writesNoList_noTemporaryFileLeft() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        try file(VoiceNoteStore.filename(for: UUID()), in: voiceNotes)
        let storeFolder = try makeTempDir("store")
        let store = try file("default.store", in: storeFolder)
        var io = RecoveryRecordingsList.IO.live
        io.write = { data, url in
            try data.prefix(10).write(to: url)       // a partial write, then the failure
            throw Injected()
        }

        XCTAssertNotNil(FitLogApp.preserveCorruptStore(at: store, voiceNotesDirectory: voiceNotes, timestamp: 9,
                                                       listIO: io))

        XCTAssertEqual(try names(in: storeFolder), ["default.store.corrupt-9", "default.store.corrupt-9.VoiceNotes"],
                       "no list, and the partial temporary file is removed (the copies are still made)")
        try file("default.store", in: storeFolder)                       // the fresh store
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: store), .unsure)
    }

    /// The list is written under a hidden TEMPORARY name in the store's folder and only then renamed to its final name
    /// — never straight to the final name — and all of it BEFORE the store's files are renamed aside.
    func testRecovery_writesUnderATemporaryName_thenRenames_beforeTheStoreIsSetAside() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        try file(VoiceNoteStore.filename(for: UUID()), in: voiceNotes)
        let storeFolder = try makeTempDir("store")
        let store = try file("default.store", in: storeFolder)
        let finalName = "default.store.corrupt-9.recordings"
        nonisolated(unsafe) var writes: [URL] = []
        nonisolated(unsafe) var moves: [(URL, URL)] = []
        nonisolated(unsafe) var storeInPlaceAtWrite = false
        var io = RecoveryRecordingsList.IO.live
        io.write = { data, url in
            writes.append(url)
            storeInPlaceAtWrite = FileManager.default.fileExists(atPath: store.path)
            try data.write(to: url)
        }
        io.move = { from, to in
            moves.append((from, to))
            try FileManager.default.moveItem(at: from, to: to)
        }

        FitLogApp.preserveCorruptStore(at: store, voiceNotesDirectory: voiceNotes, timestamp: 9, listIO: io)

        XCTAssertEqual(writes.count, 1)
        let temp = try XCTUnwrap(writes.first)
        XCTAssertNotEqual(temp.lastPathComponent, finalName, "never written straight to the final name")
        XCTAssertTrue(temp.lastPathComponent.hasPrefix("." + finalName + ".") && temp.lastPathComponent.hasSuffix(".tmp"),
                      "a hidden temporary name: \(temp.lastPathComponent)")
        XCTAssertEqual(temp.deletingLastPathComponent().standardizedFileURL, storeFolder.standardizedFileURL,
                       "in the store's own folder, so the rename is one step")
        let listMoves = moves.filter { $0.1.lastPathComponent == finalName }   // the copies are renamed into place too
        XCTAssertEqual(listMoves.count, 1)
        XCTAssertEqual(listMoves.first?.0, temp)
        XCTAssertTrue(storeInPlaceAtWrite, "the list is written BEFORE the store's files are renamed aside")
        XCTAssertEqual(try names(in: storeFolder), ["default.store.corrupt-9", finalName,
                                                    "default.store.corrupt-9.VoiceNotes"])
    }

    // MARK: - The recovery keeps a copy of every recording beside the set-aside store

    func testRecovery_copiesEveryRecording_byteForByte() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let a = VoiceNoteStore.filename(for: UUID()), b = VoiceNoteStore.filename(for: UUID())
        try Data("take A".utf8).write(to: voiceNotes.appendingPathComponent(a))
        try Data("take B — longer".utf8).write(to: voiceNotes.appendingPathComponent(b))
        let storeFolder = try makeTempDir("store")
        let store = try file("default.store", in: storeFolder)

        XCTAssertEqual(FitLogApp.preserveCorruptStore(at: store, voiceNotesDirectory: voiceNotes, timestamp: 11), 11)

        let copies = storeFolder.appendingPathComponent("default.store.corrupt-11.VoiceNotes", isDirectory: true)
        XCTAssertEqual(try names(in: copies), [a, b])
        for name in [a, b] {
            XCTAssertEqual(try Data(contentsOf: copies.appendingPathComponent(name)),
                           try Data(contentsOf: voiceNotes.appendingPathComponent(name)), "\(name) byte for byte")
        }
        try file("default.store", in: storeFolder)                       // the fresh store
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: store), .clear(listed: [a, b]),
                       "the copies folder is recognised and casts no doubt")
    }

    /// A copy that fails partway is logged; whatever was copied is kept, and the list — and its protections — stand.
    func testRecovery_partialCopyFailure_keepsWhatWasCopied_andTheList() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let good = VoiceNoteStore.filename(for: UUID()), bad = VoiceNoteStore.filename(for: UUID())
        try Data("good".utf8).write(to: voiceNotes.appendingPathComponent(good))
        try Data("bad".utf8).write(to: voiceNotes.appendingPathComponent(bad))
        let storeFolder = try makeTempDir("store")
        let store = try file("default.store", in: storeFolder)
        var io = RecoveryRecordingsList.IO.live
        io.copy = { from, to in
            if from.lastPathComponent == bad { throw Injected() }
            try FileManager.default.copyItem(at: from, to: to)
        }

        XCTAssertNotNil(FitLogApp.preserveCorruptStore(at: store, voiceNotesDirectory: voiceNotes, timestamp: 12,
                                                       listIO: io))

        let copies = storeFolder.appendingPathComponent("default.store.corrupt-12.VoiceNotes", isDirectory: true)
        XCTAssertEqual(try names(in: copies), [good], "the copy that worked is kept")
        try file("default.store", in: storeFolder)                       // the fresh store
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: store), .clear(listed: [good, bad]),
                       "the list is exactly as without the failure — both names still protected")

        // The protections: the sweep keeps both fresh, unowned, listed recordings.
        let ctx = ModelContext(try ModelContainer(for: Schema(fitLogModels), configurations: [
            ModelConfiguration(schema: Schema(fitLogModels), isStoredInMemoryOnly: true, cloudKitDatabase: .none)]))
        let out = VoiceNoteStore.sweepOrphans(in: voiceNotes, context: ctx, storeURL: store, defaults: makeDefaults(),
                                              now: Date())
        XCTAssertEqual(out.keptListed, 2)
        XCTAssertEqual(try names(in: voiceNotes), [good, bad])
    }

    // MARK: - No timestamp collision

    /// Two recoveries in the same second get different timestamps; the first one's list, copies and store files are
    /// untouched by the second.
    func testRecovery_twoInTheSameSecond_getDifferentTimestamps() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let first = try file(VoiceNoteStore.filename(for: UUID()), in: voiceNotes)
        let storeFolder = try makeTempDir("store")
        let store = try file("default.store", in: storeFolder)
        XCTAssertEqual(FitLogApp.preserveCorruptStore(at: store, voiceNotesDirectory: voiceNotes, timestamp: 20), 20)
        let firstList = try Data(contentsOf: storeFolder.appendingPathComponent("default.store.corrupt-20.recordings"))
        let second = try file(VoiceNoteStore.filename(for: UUID()), in: voiceNotes)
        try file("default.store", in: storeFolder)                      // the fresh store fails to load in turn

        let ts = FitLogApp.preserveCorruptStore(at: store, voiceNotesDirectory: voiceNotes, timestamp: 20)

        XCTAssertEqual(ts, 21, "the next free second")
        XCTAssertEqual(try Data(contentsOf: storeFolder.appendingPathComponent("default.store.corrupt-20.recordings")),
                       firstList, "the first recovery's list is untouched")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: storeFolder.appendingPathComponent("default.store.corrupt-20").path), "and its store")
        XCTAssertEqual(try names(in: storeFolder.appendingPathComponent("default.store.corrupt-20.VoiceNotes")),
                       [first.lastPathComponent], "and its copies")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: storeFolder.appendingPathComponent("default.store.corrupt-21").path), "the second store set aside")
        try file("default.store", in: storeFolder)                       // the fresh store
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: store),
                       .clear(listed: [first.lastPathComponent, second.lastPathComponent]),
                       "each recovery has its own list")
    }

    /// Any one of a recovery's names already present makes that second taken.
    func testFreeTimestamp_skipsASecondWhereAnyRecoveryNameExists() throws {
        for name in RecoveryRecordingsList.recoveryNames(storeName: "default.store", timestamp: 30) {
            let storeFolder = try makeTempDir("store")
            let store = storeFolder.appendingPathComponent("default.store")
            try file(name, in: storeFolder)
            XCTAssertEqual(RecoveryRecordingsList.freeTimestamp(startingAt: 30, besideStoreAt: store), 31, name)
            XCTAssertEqual(RecoveryRecordingsList.freeTimestamp(startingAt: 31, besideStoreAt: store), 31)
        }
        XCTAssertEqual(Set(RecoveryRecordingsList.recoveryNames(storeName: "s", timestamp: 1)),
                       ["s.corrupt-1", "s-wal.corrupt-1", "s-shm.corrupt-1", "s.corrupt-1.recordings",
                        "s.corrupt-1.VoiceNotes"])
        let store = try makeTempDir("store").appendingPathComponent("default.store")
        XCTAssertNil(RecoveryRecordingsList.freeTimestamp(startingAt: 0, besideStoreAt: store, exists: { _ in true }),
                     "no free second → nil, and nothing is set aside")
    }

    // MARK: - A lone list (no set-aside store of its timestamp) is ignored

    /// The app died between writing the list and the renames: the store was never set aside. The lone list protects
    /// nothing and never switches the sweep off — well-formed or not — while a REAL set-aside store still needs its
    /// own list.
    func testCheck_loneList_isIgnored_protectsNothing_neverMakesItUnsure() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let named = try file(VoiceNoteStore.filename(for: UUID()), in: voiceNotes)
        let storeFolder = try makeTempDir("store")
        let store = try file("default.store", in: storeFolder)
        XCTAssertTrue(RecoveryRecordingsList.write(listing: voiceNotes, besideStoreAt: store, timestamp: 9))
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: store), .clear(listed: []),
                       "a well-formed lone list protects nothing")

        try Data("not a list".utf8).write(to: storeFolder.appendingPathComponent("default.store.corrupt-9.recordings"))
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: store), .clear(listed: []),
                       "a malformed lone list never switches the sweep off")

        // The sweep: the lone list's name is an ordinary fresh orphan, deleted as before.
        let ctx = try ModelContext(ModelContainer(for: Schema(fitLogModels), configurations: [
            ModelConfiguration(schema: Schema(fitLogModels), isStoredInMemoryOnly: true, cloudKitDatabase: .none)]))
        let defaults = makeDefaults()
        let out = VoiceNoteStore.sweepOrphans(in: voiceNotes, context: ctx, storeURL: store, defaults: defaults,
                                              now: Date())
        XCTAssertNil(out.skipped)
        XCTAssertFalse(FileManager.default.fileExists(atPath: named.path))

        // A real set-aside store beside it, of ANOTHER timestamp, without its own list → unsure.
        try file("default.store.corrupt-10", in: storeFolder)
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: store), .unsure,
                       "a lone list never stands in for another recovery's list")
    }

    // MARK: - In-memory stores read as unsure, in the sweep and a restore alike

    func testStoreURL_inMemoryOrMissingConfiguration_isNil_soTheCheckIsUnsure() throws {
        let schema = Schema(fitLogModels)
        let inMemory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        XCTAssertNil(RecoveryRecordingsList.storeURL(of: inMemory))
        XCTAssertNil(RecoveryRecordingsList.storeURL(of: nil))
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: RecoveryRecordingsList.storeURL(of: inMemory)), .unsure)
        let onDisk = ModelConfiguration(schema: schema, url: try makeTempDir("disk").appendingPathComponent("x.store"),
                                        cloudKitDatabase: .none)
        XCTAssertEqual(RecoveryRecordingsList.storeURL(of: onDisk), onDisk.url)

        // The sweep reads the in-memory case the same way: recovery pending, nothing deleted.
        let ctx = ModelContext(try ModelContainer(for: schema, configurations: [inMemory]))
        let voiceNotes = try makeTempDir("VoiceNotes")
        let orphan = try file(VoiceNoteStore.filename(for: UUID()), in: voiceNotes)
        let defaults = makeDefaults()
        let out = VoiceNoteStore.sweepOrphans(
            in: voiceNotes, context: ctx, storeURL: RecoveryRecordingsList.storeURL(of: ctx.container.configurations.first),
            defaults: defaults, now: Date())
        XCTAssertEqual(out.skipped, .recoveryPending)
        XCTAssertTrue(FileManager.default.fileExists(atPath: orphan.path))
    }

    func testRecovery_renameFails_writesNoList_noTemporaryFileLeft() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        try file(VoiceNoteStore.filename(for: UUID()), in: voiceNotes)
        let storeFolder = try makeTempDir("store")
        let store = try file("default.store", in: storeFolder)
        var io = RecoveryRecordingsList.IO.live
        io.move = { _, _ in throw Injected() }

        XCTAssertNotNil(FitLogApp.preserveCorruptStore(at: store, voiceNotesDirectory: voiceNotes, timestamp: 9,
                                                       listIO: io))

        XCTAssertEqual(try names(in: storeFolder), ["default.store.corrupt-9", "default.store.corrupt-9.VoiceNotes"])
        try file("default.store", in: storeFolder)                       // the fresh store
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: store), .unsure)
    }

    func testRecovery_aNameThatCantGoOnAList_writesNoList() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        try file("line\nbreak.m4a", in: voiceNotes)
        let storeFolder = try makeTempDir("store")
        let store = try file("default.store", in: storeFolder)

        FitLogApp.preserveCorruptStore(at: store, voiceNotesDirectory: voiceNotes, timestamp: 9)

        XCTAssertEqual(try names(in: storeFolder), ["default.store.corrupt-9", "default.store.corrupt-9.VoiceNotes"])
        try file("default.store", in: storeFolder)                       // the fresh store
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: store), .unsure)
    }

    /// The rename never replaces an existing list: a second write for the same recovery fails, and the first list
    /// stays exactly as it was.
    func testWrite_neverReplacesAnExistingList() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let first = try file(VoiceNoteStore.filename(for: UUID()), in: voiceNotes)
        let storeFolder = try makeTempDir("store")
        let store = storeFolder.appendingPathComponent("default.store")
        XCTAssertTrue(RecoveryRecordingsList.write(listing: voiceNotes, besideStoreAt: store, timestamp: 5))
        let listURL = storeFolder.appendingPathComponent("default.store.corrupt-5.recordings")
        let original = try Data(contentsOf: listURL)
        try FileManager.default.removeItem(at: first)

        XCTAssertFalse(RecoveryRecordingsList.write(listing: voiceNotes, besideStoreAt: store, timestamp: 5))

        XCTAssertEqual(try Data(contentsOf: listURL), original)
        XCTAssertEqual(try names(in: storeFolder), ["default.store.corrupt-5.recordings"])
    }

    // MARK: - The format

    func testFormat_roundTrips_andEncodeRefusesUnlistableNames() throws {
        let names = ["b.m4a", ".X.restoring", "a.m4a"]
        let data = try XCTUnwrap(RecoveryRecordingsList.encode(names))
        XCTAssertEqual(RecoveryRecordingsList.decode(data), Set(names))
        for bad in ["", ".", "..", "a/b", "a\nb", "a\rb", "a\0b"] {
            XCTAssertNil(RecoveryRecordingsList.encode(["ok.m4a", bad]), "\(bad.debugDescription) can't go on a list")
        }
        XCTAssertNil(RecoveryRecordingsList.encode(["a.m4a", "a.m4a"]), "no name twice")
    }

    // MARK: - Reading beside the store

    func testCheck_noSetAsideStoreAndNoList_isClearAndEmpty() throws {
        let storeFolder = try makeTempDir("store")
        let store = try file("default.store", in: storeFolder)
        try file("default.store-wal", in: storeFolder)
        try file("other.store.corrupt-1", in: storeFolder)            // another store's — not this one's
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: store), .clear(listed: []))
    }

    func testCheck_whenItCantTell_isUnsure() throws {
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: nil), .unsure, "no store URL")
        let unlistable = FileManager.default.temporaryDirectory
            .appendingPathComponent("absent-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("default.store")
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: unlistable), .unsure, "a folder that doesn't exist")

        let storeFolder = try makeTempDir("store")
        let store = storeFolder.appendingPathComponent("default.store")
        XCTAssertTrue(RecoveryRecordingsList.write(listing: try makeTempDir("VoiceNotes"), besideStoreAt: store,
                                                   timestamp: 3))
        try file("default.store.corrupt-3", in: storeFolder)
        try file("default.store", in: storeFolder)
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: store, readFile: { _ in throw Injected() }), .unsure,
                       "a list that can't be read")
    }

    /// Every set-aside store file — main, -wal, -shm — needs its recovery's list.
    func testCheck_eachKindOfSetAsideFile_withoutItsList_isUnsure() throws {
        for name in ["default.store.corrupt-4", "default.store-wal.corrupt-4", "default.store-shm.corrupt-4"] {
            let storeFolder = try makeTempDir("store")
            let store = try file("default.store", in: storeFolder)
            try file(name, in: storeFolder)
            XCTAssertEqual(RecoveryRecordingsList.check(storeURL: store), .unsure, "\(name) without a list")
            XCTAssertTrue(RecoveryRecordingsList.write(listing: try makeTempDir("VoiceNotes"), besideStoreAt: store,
                                                       timestamp: 4))
            XCTAssertEqual(RecoveryRecordingsList.check(storeURL: store), .clear(listed: []), "\(name) with its list")
        }
    }
}
