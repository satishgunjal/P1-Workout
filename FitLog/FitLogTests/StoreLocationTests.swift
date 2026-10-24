import XCTest
import SwiftData
@testable import FitLog

/// (dn), DATA SAFETY, operator decisions 2026-10-20 — the recovery guard finds the REAL store file, and a wrong location
/// fails safe. The store's configuration is defined ONCE (`FitLogApp.storeConfiguration`): the launch container is built
/// from it, and the preservation and every later lookup find the store through `RecoveryRecordingsList.storeURL(of:)`.
/// A location whose folder exists but whose store file doesn't reads as unsure / can't tell — never clear — so the
/// sweep, a restore and the delete funnel destroy nothing there. The proof test reads the real launch container (the
/// unit tests run inside the app); every other test uses temp folders only.
@MainActor
final class StoreLocationTests: XCTestCase {

    private func makeTempDir(_ label: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StoreLocationTests-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func makeDefaults() -> UserDefaults {
        let name = "StoreLocationTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        return defaults
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    private func recording(_ id: UUID, _ bytes: String, in dir: URL) throws -> URL {
        let url = dir.appendingPathComponent(VoiceNoteStore.filename(for: id))
        try Data(bytes.utf8).write(to: url)
        return url
    }

    private struct Injected: Error {}

    /// A probe that is NOT user data: a failed, unanswered, unrated turn-log row dated 1 January 1970. The turn log is
    /// diagnostics — excluded from backups; a turn with no answer is in neither the Coach thread nor the model's
    /// history (`ConversationVisibility`); a turn that old is outside the monthly Coach Usage count; and an unrated
    /// turn that old is pruned by retention. So a probe left behind would surface nowhere but the DEBUG diagnostics in
    /// Settings: the feedback export (every turn), and the per-turn spend estimate (only while it is the newest turn).
    private func probe(_ id: UUID) -> AgentTurn {
        AgentTurn(id: id, createdAt: Date(timeIntervalSince1970: 0), userText: "StoreLocationTests probe",
                  responseText: "", status: .failed, errorMessage: "StoreLocationTests probe — not a real turn",
                  modelId: "probe", reasoningEffort: "probe", promptVersion: "probe")
    }

    // MARK: - The proof: the lookups find the file the real container opens

    /// THE PROOF: a probe saved through the REAL launch container is read back through the FILE at the looked-up
    /// location — a separate container opened at exactly that URL — so a lookup naming any other file fails: another
    /// store file doesn't hold the probe (the control below shows the read-back tells files apart), and with no regular
    /// file there the test fails without opening anything (which would create a store at the wrong location). It also
    /// checks the lookup against the shared configuration and `launchRecoveryStore()`, and, after the save, the `-wal`
    /// beside it (the second of the three names `preserveCorruptStore` renames). Renames and deletes no file: every name
    /// in the store's folder before is still there after. The probe's clean-up is registered BEFORE it is inserted,
    /// saves its delete with `try`, and confirms the row is gone. The read-back container is READ-ONLY
    /// (`allowsSave: false`). SIMULATOR ONLY: it writes into the real store it runs against, which on a device is the
    /// user's data — elsewhere it is skipped.
    func testLaunchContainer_opensTheSharedConfigurationsFile_theOneEveryRecoveryLookupUses() throws {
        #if targetEnvironment(simulator)
        let container = try XCTUnwrap(AppDelegate.launchModelContainer,
                                      "the unit tests run inside the app, so the launch container exists")
        let url = try XCTUnwrap(RecoveryRecordingsList.storeURL(of: container.configurations.first))
        XCTAssertEqual(url, FitLogApp.storeConfiguration.url,
                       "the lookup on the real container's configuration is the shared configuration's file")
        XCTAssertEqual(VoiceNoteStore.launchRecoveryStore(), .at(url),
                       "the delete funnel and the re-record look beside the same file")
        let probeID = UUID()
        addTeardownBlock { @MainActor in
            let context = ModelContext(container)
            let matching = FetchDescriptor<AgentTurn>(predicate: #Predicate { $0.id == probeID })
            for turn in try context.fetch(matching) { context.delete(turn) }
            try context.save()
            XCTAssertEqual(try context.fetchCount(matching), 0, "the probe is gone from the launch store")
        }
        let matching = FetchDescriptor<AgentTurn>(predicate: #Predicate { $0.id == probeID })
        let folder = url.deletingLastPathComponent()
        let before = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))

        let context = ModelContext(container)
        context.insert(probe(probeID))
        try context.save()

        // The read-back, through the file at the looked-up location — never through the launch container.
        guard RecoveryRecordingsList.isRegularFile(url) else {
            return XCTFail("no store file at the looked-up location — never open (and so create) a store there")
        }
        let atTheLocation = try ModelContainer(for: FitLogApp.storeSchema, configurations: [
            ModelConfiguration(schema: FitLogApp.storeSchema, url: url, allowsSave: false, cloudKitDatabase: .none)])
        XCTAssertEqual(try ModelContext(atTheLocation).fetchCount(matching), 1,
                       "the probe saved through the launch container is in the file at the looked-up location")

        // The control: the same read-back at ANOTHER real store file finds no probe — so a wrong location fails.
        let elsewhere = try ModelContainer(for: FitLogApp.storeSchema, configurations: [
            ModelConfiguration(schema: FitLogApp.storeSchema,
                               url: try makeTempDir("elsewhere").appendingPathComponent("default.store"),
                               cloudKitDatabase: .none)])
        XCTAssertEqual(try ModelContext(elsewhere).fetchCount(matching), 0,
                       "another store file doesn't hold the probe")

        XCTAssertTrue(exists(folder.appendingPathComponent(url.lastPathComponent + "-wal")),
                      "after a saved change, <store>-wal exists beside it — the files preserveCorruptStore renames")
        let after = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))
        XCTAssertTrue(before.isSubset(of: after), "nothing renamed or deleted: \(before.subtracting(after))")
        #else
        throw XCTSkip("Simulator only: this test writes a probe row into the real store it runs against — on a device, "
                      + "the user's data.")
        #endif
    }

    // MARK: - The preservation sets aside exactly the files the configuration names

    /// `FitLogApp.openStore` — the launch's open-and-preserve step — on a failed open renames exactly the
    /// configuration's three files (`<store>`, `-wal`, `-shm` → `.corrupt-<ts>`, bytes intact) and nothing else
    /// beside them, writes the recovery's list there, sets the recovery flag, and opens a fresh store at the same URL.
    func testOpenStore_aFailedOpen_setsAsideExactlyTheConfigurationsFiles_thenOpensAFreshStore() throws {
        let folder = try makeTempDir("store")
        let url = folder.appendingPathComponent("default.store")
        let originals = ["default.store": "store", "default.store-wal": "wal", "default.store-shm": "shm"]
        let decoys = ["other.store": "decoy", "other.store-wal": "decoy wal", "default.store.backup": "near-miss"]
        for (name, bytes) in originals.merging(decoys, uniquingKeysWith: { a, _ in a }) {
            try Data(bytes.utf8).write(to: folder.appendingPathComponent(name))
        }
        let voiceNotes = try makeTempDir("VoiceNotes")
        let recorded = try recording(UUID(), "take", in: voiceNotes)
        let defaults = makeDefaults()
        let configuration = ModelConfiguration(schema: FitLogApp.storeSchema, url: url, cloudKitDatabase: .none)
        var opens = 0

        let container = try FitLogApp.openStore(configuration, schema: FitLogApp.storeSchema,
                                                voiceNotesDirectory: voiceNotes, defaults: defaults,
                                                open: { config in
            opens += 1
            if opens == 1 { throw Injected() }                         // the store fails to load
            return try ModelContainer(for: FitLogApp.storeSchema, configurations: [config])
        })

        XCTAssertEqual(opens, 2, "a failed open, then the fresh store")
        XCTAssertTrue(defaults.bool(forKey: UserDefaultsKeys.storeRecoveryOccurred), "the one-time recovery flag")
        let names = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))
        let main = try XCTUnwrap(names.first {
            $0.hasPrefix("default.store.corrupt-") && Int($0.dropFirst("default.store.corrupt-".count)) != nil
        }, "the store set aside")
        let ts = String(main.dropFirst("default.store.corrupt-".count))
        for (name, bytes) in originals {
            XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent(name + ".corrupt-" + ts)), Data(bytes.utf8),
                           "\(name) set aside, byte for byte")
        }
        for (name, bytes) in decoys {
            XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent(name)), Data(bytes.utf8),
                           "\(name) untouched")
        }
        XCTAssertEqual(names.filter { $0.contains(".corrupt-") },
                       Set(originals.keys.map { $0 + ".corrupt-" + ts }
                           + ["default.store.corrupt-\(ts).recordings", "default.store.corrupt-\(ts).VoiceNotes"]),
                       "nothing else set aside")
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: url), .clear(listed: [recorded.lastPathComponent]),
                       "the list beside the configuration's store names the recording")
        withExtendedLifetime(container) {
            XCTAssertEqual(container.configurations.first?.url, url, "the fresh store opens at the same URL")
            XCTAssertTrue(RecoveryRecordingsList.isRegularFile(url), "a fresh store file in place")
        }
    }

    /// The HEALTHY launch: the store opens first time — nothing renamed, no list, no copies, the recovery flag NOT set,
    /// and the same store opened (the row saved in it before is there).
    func testOpenStore_aHealthyOpen_setsNothingAside_leavesTheFlagUnset_opensTheSameStore() throws {
        let folder = try makeTempDir("store")
        let url = folder.appendingPathComponent("default.store")
        let configuration = ModelConfiguration(schema: FitLogApp.storeSchema, url: url, cloudKitDatabase: .none)
        let rowID = UUID()
        do {                                                            // an existing store with one row, closed again
            let existing = ModelContext(try ModelContainer(for: FitLogApp.storeSchema, configurations: [configuration]))
            existing.insert(probe(rowID))
            try existing.save()
        }
        let before = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))
        let voiceNotes = try makeTempDir("VoiceNotes")
        let recorded = try recording(UUID(), "take", in: voiceNotes)
        let defaults = makeDefaults()
        var opens = 0

        let container = try FitLogApp.openStore(configuration, schema: FitLogApp.storeSchema,
                                                voiceNotesDirectory: voiceNotes, defaults: defaults,
                                                open: { config in
            opens += 1
            return try ModelContainer(for: FitLogApp.storeSchema, configurations: [config])
        })

        XCTAssertEqual(opens, 1, "opened once")
        XCTAssertNil(defaults.object(forKey: UserDefaultsKeys.storeRecoveryOccurred), "the recovery flag is not set")
        let after = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))
        XCTAssertEqual(after.filter { $0.contains(".corrupt-") }, [], "nothing set aside — no store files, list or copies")
        XCTAssertTrue(before.isSubset(of: after), "nothing renamed: \(before.subtracting(after))")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: voiceNotes.path), [recorded.lastPathComponent],
                       "the recordings untouched")
        withExtendedLifetime(container) {
            XCTAssertEqual(container.configurations.first?.url, url)
            XCTAssertEqual(try? ModelContext(container).fetchCount(
                FetchDescriptor<AgentTurn>(predicate: #Predicate { $0.id == rowID })), 1, "the same store, its row there")
        }
    }

    /// Both opens fail: `openStore` THROWS (the launch then stops, in `sharedModelContainer`'s `fatalError`), after
    /// setting the store aside exactly once and setting the recovery flag; no fresh store is left in place.
    func testOpenStore_bothOpensFail_throws_afterSettingTheStoreAsideOnce() throws {
        let folder = try makeTempDir("store")
        let url = folder.appendingPathComponent("default.store")
        try Data("store".utf8).write(to: url)
        let defaults = makeDefaults()
        let configuration = ModelConfiguration(schema: FitLogApp.storeSchema, url: url, cloudKitDatabase: .none)
        let voiceNotes = try makeTempDir("VoiceNotes")
        var opens = 0

        XCTAssertThrowsError(try FitLogApp.openStore(configuration, schema: FitLogApp.storeSchema,
                                                     voiceNotesDirectory: voiceNotes,
                                                     defaults: defaults,
                                                     open: { _ in opens += 1; throw Injected() }))

        XCTAssertEqual(opens, 2, "a failed open, then a failed fresh open — no third")
        XCTAssertTrue(defaults.bool(forKey: UserDefaultsKeys.storeRecoveryOccurred))
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        let setAside = names.filter {
            $0.hasPrefix("default.store.corrupt-") && Int($0.dropFirst("default.store.corrupt-".count)) != nil
        }
        XCTAssertEqual(setAside.count, 1, "set aside exactly once: \(names)")
        XCTAssertEqual(try setAside.first.map { try Data(contentsOf: folder.appendingPathComponent($0)) },
                       Data("store".utf8), "byte for byte")
        XCTAssertFalse(exists(url), "no fresh store in place")
    }

    /// The first launch: a container opening a store that doesn't exist yet creates the file AS IT OPENS, before any
    /// save — so no check (all of which run after the launch container exists) meets a first launch's missing file.
    func testAFreshContainer_createsItsStoreFileAsItOpens_beforeAnySave() throws {
        let url = try makeTempDir("store").appendingPathComponent("default.store")
        XCTAssertFalse(exists(url), "test setup: no store yet")

        let container = try ModelContainer(for: FitLogApp.storeSchema, configurations: [
            ModelConfiguration(schema: FitLogApp.storeSchema, url: url, cloudKitDatabase: .none)])

        withExtendedLifetime(container) {
            XCTAssertTrue(exists(url), "the store file exists as soon as the container is open")
            XCTAssertEqual(RecoveryRecordingsList.check(storeURL: url), .clear(listed: []))
        }
    }

    // MARK: - A wrong location — its folder exists, the store file doesn't — fails safe

    /// The sweep: unsure → nothing deleted, even a fresh, unowned, unlisted recording. The same folder WITH the store
    /// file reads as clear, so the file alone decides.
    func testSweep_storeFileMissingAtTheLocation_readsAsUnsure_deletesNothing() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let orphan = try recording(UUID(), "an unowned take", in: voiceNotes)
        let wrong = try makeTempDir("wrong").appendingPathComponent("default.store")   // the folder exists; no file
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: wrong), .unsure, "a missing store file is never clear")
        let ctx = ModelContext(try ModelContainer(for: FitLogApp.storeSchema, configurations: [
            ModelConfiguration(schema: FitLogApp.storeSchema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)]))

        let out = VoiceNoteStore.sweepOrphans(in: voiceNotes, context: ctx, storeURL: wrong, defaults: makeDefaults(),
                                              now: Date())

        XCTAssertEqual(out.skipped, .recoveryPending)
        XCTAssertEqual(out.removed, 0)
        XCTAssertTrue(exists(orphan), "nothing deleted at a location with no store file")

        try Data([0x01]).write(to: wrong)
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: wrong), .clear(listed: []),
                       "the same folder with its store file reads as clear")
    }

    /// The delete funnel and the re-record: can't tell → nothing deleted or replaced, and the re-record fails.
    func testDeleteFunnelAndReRecord_storeFileMissingAtTheLocation_cantTell_destroyNothing() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let id = UUID()
        let live = try recording(id, "take", in: voiceNotes)
        let wrong = try makeTempDir("wrong").appendingPathComponent("default.store")   // the folder exists; no file
        XCTAssertTrue(RecoveryRecordingsList.clonePlan(.at(wrong)).cantTell, "a missing store file → can't tell")

        VoiceNoteStore.deleteAudio(forId: id, in: voiceNotes, recoveryStore: .at(wrong))
        XCTAssertEqual(try Data(contentsOf: live), Data("take".utf8), "nothing deleted")

        let temp = try makeTempDir("tmp").appendingPathComponent("new.m4a")
        try Data("new".utf8).write(to: temp)
        XCTAssertThrowsError(try VoiceNoteStore.store(tempURL: temp, as: live.lastPathComponent, in: voiceNotes,
                                                      recoveryStore: .at(wrong)))
        XCTAssertEqual(try Data(contentsOf: live), Data("take".utf8), "nothing replaced")
    }

    /// A FOLDER at the store path isn't the store file: unsure for the sweep, can't tell for the delete funnel —
    /// nothing deleted. The same path holding a regular file reads as clear.
    func testAFolderAtTheStorePath_isNotTheStoreFile_unsure_cantTell_deletesNothing() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let id = UUID()
        let live = try recording(id, "an unowned take", in: voiceNotes)
        let store = try makeTempDir("store").appendingPathComponent("default.store")
        try FileManager.default.createDirectory(at: store, withIntermediateDirectories: false)
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: store), .unsure, "a folder is not the store file")
        XCTAssertTrue(RecoveryRecordingsList.clonePlan(.at(store)).cantTell)
        let ctx = ModelContext(try ModelContainer(for: FitLogApp.storeSchema, configurations: [
            ModelConfiguration(schema: FitLogApp.storeSchema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)]))

        let out = VoiceNoteStore.sweepOrphans(in: voiceNotes, context: ctx, storeURL: store, defaults: makeDefaults(),
                                              now: Date())
        XCTAssertEqual(out.skipped, .recoveryPending)
        XCTAssertEqual(out.removed, 0)
        VoiceNoteStore.deleteAudio(forId: id, in: voiceNotes, recoveryStore: .at(store))
        XCTAssertEqual(try Data(contentsOf: live), Data("an unowned take".utf8), "nothing deleted")

        try FileManager.default.removeItem(at: store)
        try Data([0x01]).write(to: store)
        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: store), .clear(listed: []),
                       "the same path holding a regular file reads as clear")
    }

    /// A SYMLINK at the store path isn't the store file, even one resolving to a regular file: unsure, can't tell,
    /// nothing deleted.
    func testASymlinkAtTheStorePath_isNotTheStoreFile_unsure_cantTell_deletesNothing() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let id = UUID()
        let live = try recording(id, "take", in: voiceNotes)
        let folder = try makeTempDir("store")
        let target = folder.appendingPathComponent("real.store")
        try Data([0x01]).write(to: target)
        let store = folder.appendingPathComponent("default.store")
        try FileManager.default.createSymbolicLink(at: store, withDestinationURL: target)
        XCTAssertTrue(exists(store), "test setup: the link resolves to a regular file")

        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: store), .unsure, "a symlink is not the store file")
        XCTAssertTrue(RecoveryRecordingsList.clonePlan(.at(store)).cantTell)
        VoiceNoteStore.deleteAudio(forId: id, in: voiceNotes, recoveryStore: .at(store))
        XCTAssertEqual(try Data(contentsOf: live), Data("take".utf8), "nothing deleted")
    }

    /// The store FILE is there but its FOLDER can't be listed (made execute-only: the file can be looked at, the folder
    /// not listed) — the "folder can't be listed" branch itself: unsure for the sweep, can't tell for the delete
    /// funnel, nothing deleted.
    func testStoreFolderCantBeListed_storeFilePresent_unsure_cantTell_deletesNothing() throws {
        let voiceNotes = try makeTempDir("VoiceNotes")
        let id = UUID()
        let live = try recording(id, "an unowned take", in: voiceNotes)
        let folder = try makeTempDir("store")
        let store = folder.appendingPathComponent("default.store")
        try Data([0x01]).write(to: store)
        try FileManager.default.setAttributes([.posixPermissions: 0o100], ofItemAtPath: folder.path)
        addTeardownBlock {                                  // runs before the folder's removal (teardown is LIFO)
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        }
        XCTAssertTrue(RecoveryRecordingsList.isRegularFile(store), "test setup: the store file is there")
        XCTAssertThrowsError(try FileManager.default.contentsOfDirectory(atPath: folder.path),
                             "test setup: the folder can't be listed")

        XCTAssertEqual(RecoveryRecordingsList.check(storeURL: store), .unsure)
        XCTAssertTrue(RecoveryRecordingsList.clonePlan(.at(store)).cantTell)
        let ctx = ModelContext(try ModelContainer(for: FitLogApp.storeSchema, configurations: [
            ModelConfiguration(schema: FitLogApp.storeSchema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)]))
        let out = VoiceNoteStore.sweepOrphans(in: voiceNotes, context: ctx, storeURL: store, defaults: makeDefaults(),
                                              now: Date())
        XCTAssertEqual(out.skipped, .recoveryPending)
        XCTAssertEqual(out.removed, 0)
        VoiceNoteStore.deleteAudio(forId: id, in: voiceNotes, recoveryStore: .at(store))
        XCTAssertEqual(try Data(contentsOf: live), Data("an unowned take".utf8), "nothing deleted")
    }
}
