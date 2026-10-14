import XCTest
@testable import FitLog

/// The launch clean-up of the old network cache (roadmap (db), 2026-10-12): the sweep deletes EXACTLY the
/// four cache entries — `Cache.db`, `Cache.db-wal`, `Cache.db-shm` and `fsCachedData/` — directly inside
/// the given directory, and nothing else; it never follows a symlink, tolerates a missing folder, and a
/// failed delete is skipped, never thrown. Every test runs against its own temporary folder — never the
/// app's real `Library/Caches`.
@MainActor
final class NetworkCacheSweeperTests: XCTestCase {

    private let fm = FileManager.default

    private func makeTempDir(_ label: String = "NetworkCacheSweeperTests") throws -> URL {
        let dir = fm.temporaryDirectory
            .appendingPathComponent("\(label)-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    @discardableResult
    private func file(_ name: String, in dir: URL) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try Data([0x01, 0x02]).write(to: url)
        return url
    }

    @discardableResult
    private func folder(_ name: String, in dir: URL) throws -> URL {
        let url = dir.appendingPathComponent(name, isDirectory: true)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        try file("body-\(UUID().uuidString)", in: url)
        return url
    }

    private func exists(_ url: URL) -> Bool { fm.fileExists(atPath: url.path) }

    // MARK: - Exactly the four entries

    func testSweep_deletesExactlyTheFourCacheEntries() throws {
        let dir = try makeTempDir()
        let db = try file("Cache.db", in: dir)
        let wal = try file("Cache.db-wal", in: dir)
        let shm = try file("Cache.db-shm", in: dir)
        let bodies = try folder("fsCachedData", in: dir)

        let removed = NetworkCacheSweeper.sweep(directory: dir)

        XCTAssertEqual(Set(removed.map(\.lastPathComponent)),
                       ["Cache.db", "Cache.db-wal", "Cache.db-shm", "fsCachedData"])
        for url in [db, wal, shm, bodies] { XCTAssertFalse(exists(url), "\(url.lastPathComponent) must be gone") }
    }

    func testSweep_leavesEverythingElse_includingNearMisses() throws {
        let dir = try makeTempDir()
        try file("Cache.db", in: dir)
        let keep = [
            try file("other.txt", in: dir),
            try folder("Snapshots", in: dir),           // iOS keeps app-switcher snapshots in Library/Caches
            try file("Cache.db.bak", in: dir),
            try file("Cache.db-journal", in: dir),
            // (No case-only variant such as "cache.db": the simulator's disk is case-insensitive, so it
            // would be the same file as "Cache.db".)
            try file("Cache.db-wal.old", in: dir),
            try folder("fsCachedData-old", in: dir),
            try folder("com.apple.SomethingElse", in: dir),
        ]

        let removed = NetworkCacheSweeper.sweep(directory: dir)

        XCTAssertEqual(removed.map(\.lastPathComponent), ["Cache.db"])
        for url in keep { XCTAssertTrue(exists(url), "\(url.lastPathComponent) must survive") }
    }

    func testSweep_wrongType_isNotAMatch() throws {
        let dir = try makeTempDir()
        let dbFolder = try folder("Cache.db", in: dir)          // a FOLDER named like the database file
        let bodiesFile = try file("fsCachedData", in: dir)      // a FILE named like the bodies folder

        XCTAssertEqual(NetworkCacheSweeper.sweep(directory: dir), [])
        XCTAssertTrue(exists(dbFolder))
        XCTAssertTrue(exists(bodiesFile))
    }

    // MARK: - Symlinks

    func testSweep_neverFollowsASymlink_targetSurvives() throws {
        let dir = try makeTempDir()
        let elsewhere = try makeTempDir("NetworkCacheSweeperTests-elsewhere")
        let realFile = try file("real-store.sqlite", in: elsewhere)
        let realFolder = try folder("VoiceNotes", in: elsewhere)
        // Symlinks whose NAMES match the cache entries, pointing at real data elsewhere.
        let fileLink = dir.appendingPathComponent("Cache.db")
        try fm.createSymbolicLink(at: fileLink, withDestinationURL: realFile)
        let folderLink = dir.appendingPathComponent("fsCachedData")
        try fm.createSymbolicLink(at: folderLink, withDestinationURL: realFolder)

        let removed = NetworkCacheSweeper.sweep(directory: dir)

        XCTAssertEqual(removed, [], "a symlink is never a match")
        XCTAssertTrue(exists(realFile), "a symlink's target file must survive")
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: realFolder.path).count, 1,
                       "a symlink's target folder and its contents must survive")
        XCTAssertNotNil(try? fm.destinationOfSymbolicLink(atPath: fileLink.path), "the link itself is left alone")
    }

    func testSweep_symlinkedDirectory_isNotEntered() throws {
        let real = try makeTempDir("NetworkCacheSweeperTests-real")
        let realDB = try file("Cache.db", in: real)
        let parent = try makeTempDir("NetworkCacheSweeperTests-parent")
        let link = parent.appendingPathComponent("com.example.linked", isDirectory: true)
        try fm.createSymbolicLink(at: link, withDestinationURL: real)

        XCTAssertEqual(NetworkCacheSweeper.sweep(directory: link), [])
        XCTAssertTrue(exists(realDB), "the target of a symlinked cache folder must survive")
    }

    // MARK: - Failure tolerance

    func testSweep_missingDirectory_returnsEmpty() {
        let missing = fm.temporaryDirectory.appendingPathComponent("absent-\(UUID().uuidString)")
        XCTAssertEqual(NetworkCacheSweeper.sweep(directory: missing), [])
    }

    func testSweep_failedDelete_isSkippedNotThrown() throws {
        let dir = try makeTempDir()
        let stuck = try file("Cache.db", in: dir)
        let other = try file("Cache.db-wal", in: dir)
        struct Boom: Error {}

        let removed = NetworkCacheSweeper.sweep(directory: dir) { url in
            if url.lastPathComponent == stuck.lastPathComponent { throw Boom() }
            try FileManager.default.removeItem(at: url)
        }

        XCTAssertTrue(exists(stuck), "the failed delete leaves the file")
        XCTAssertFalse(exists(other), "a failed delete must not stop the rest of the sweep")
        XCTAssertEqual(removed.map(\.lastPathComponent), [other.lastPathComponent])
    }

    // MARK: - The directory it is pointed at

    func testCacheDirectory_isTheBundleFolderInsideCaches() {
        let caches = URL(fileURLWithPath: "/tmp/Library/Caches", isDirectory: true)
        XCTAssertEqual(NetworkCacheSweeper.cacheDirectory(cachesDirectory: caches, bundleIdentifier: "com.satish.FitLog"),
                       caches.appendingPathComponent("com.satish.FitLog", isDirectory: true))
        for bad in [nil, "", "..", ".", "a/b"] as [String?] {
            XCTAssertNil(NetworkCacheSweeper.cacheDirectory(cachesDirectory: caches, bundleIdentifier: bad),
                         "never Library/Caches itself or a path outside it (\(bad ?? "nil"))")
        }
    }
}
