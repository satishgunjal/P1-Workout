import Foundation

/// Removes the on-disk network cache the system's shared `URLCache` left behind (roadmap (db), 2026-10-12).
/// Before the no-store session (`NoStoreNetworkSession`), Coach's requests — the OpenAI key in their
/// `Authorization` header, in DEBUG builds — and very likely its responses were stored in
/// `Library/Caches/<bundle id>/Cache.db`. Coach no longer writes there; this deletes what is already on
/// disk, at every launch. See docs/security.md "Coach's network flow".
///
/// DATA SAFETY: this deletes ONLY four entries DIRECTLY inside the given directory — the regular files
/// `Cache.db`, `Cache.db-wal` and `Cache.db-shm`, and the directory `fsCachedData/` — and nothing else:
/// never another file or folder there (iOS keeps its own data in `Library/Caches`, such as app-switcher
/// snapshots), never a near-miss name, never anything outside that directory. It never follows a symlink:
/// a symlinked entry is skipped, and a symlinked directory is not entered. A failed delete is logged and
/// skipped — never thrown, so it can never block a launch.
nonisolated enum NetworkCacheSweeper {

    /// The cache's regular files — the SQLite database and its two companions.
    static let fileNames: Set<String> = ["Cache.db", "Cache.db-wal", "Cache.db-shm"]
    /// The cache's directory of large response bodies.
    static let directoryName = "fsCachedData"

    typealias Remover = (URL) throws -> Void
    static let defaultRemover: Remover = { try FileManager.default.removeItem(at: $0) }

    /// `Library/Caches/<bundle id>/`, where the shared `URLCache` keeps its files — or nil when there is no
    /// usable bundle id (a sweep must never be pointed at `Library/Caches` itself).
    static func cacheDirectory(cachesDirectory: URL, bundleIdentifier: String?) -> URL? {
        guard let id = bundleIdentifier, !id.isEmpty, !id.contains("/"), id != ".", id != ".." else {
            return nil
        }
        return cachesDirectory.appendingPathComponent(id, isDirectory: true)
    }

    /// Delete the network-cache entries directly inside `directory` and return what was removed.
    /// A missing directory removes nothing. `remove` is injectable for tests; a throw is logged and skipped.
    @discardableResult
    static func sweep(directory: URL, remove: Remover = defaultRemover) -> [URL] {
        // Never enter a symlinked directory: its listing would be the TARGET's contents.
        guard (try? directory.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true,
              let entries = try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey],
                options: []) else { return [] }

        var removed: [URL] = []
        for entry in entries where isCacheEntry(entry) {
            do {
                try remove(entry)
                removed.append(entry)
            } catch {
                print("[FitLog] ⚠️ Network-cache sweep couldn't delete \(entry.lastPathComponent): \(error)")
            }
        }
        return removed
    }

    // MARK: - Private

    /// Whether `entry` is one of the four cache entries, judged on the entry ITSELF (never its symlink
    /// target): a symlink is never a match; a name must match exactly AND have the right type.
    private static func isCacheEntry(_ entry: URL) -> Bool {
        guard let values = try? entry.resourceValues(
                forKeys: [.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey]),
              values.isSymbolicLink != true else { return false }
        let name = entry.lastPathComponent
        if values.isRegularFile == true { return fileNames.contains(name) }
        if values.isDirectory == true { return name == directoryName }
        return false
    }
}
