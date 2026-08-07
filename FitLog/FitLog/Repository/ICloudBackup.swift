import Foundation
import SwiftData

/// Thin TRANSPORT layer that backs the existing 4.0 container up to the app's iCloud Drive
/// (iCloud Documents) container. Build A = WRITE only (restore-from-iCloud is Build B).
///
/// It REUSES `BackupService.exportContainer(to:)` verbatim to build the container, then writes it as
/// the registered `.fitlogbackup` package (one atomic item to iCloud/NSFileCoordinator/NSMetadataQuery)
/// at a FIXED name in the ubiquity Documents dir — single-latest (each backup OVERWRITES it). iCloud
/// uploads in the background automatically after the local write. `BackupService`/`exportContainer`
/// are UNCHANGED — this is transport only.
///
/// LOCKED decisions: iCloud Documents NOT CloudKit; manual (button); app-private (NOT Files-visible);
/// keep-both-local-and-iCloud (local export/import/restore untouched). **IC2 — the iCloud-bound copy is
/// NOT `NSFileProtectionComplete`:** a `.complete` file is unreadable while the device is locked, so
/// iCloud's upload daemon could stall until unlock. `copyItem` (used here + inside `exportContainer`)
/// does not carry the source's `.complete` over, so the container copy inherits the container-default
/// class, not `.complete` — the LOCAL originals stay `.complete`; the iCloud copy is account-protected.
enum ICloudBackup {
    /// The app's iCloud Documents ubiquity container (matches the entitlement). `nonisolated` so the
    /// off-main ubiquity-URL resolution can read it (the module defaults to main-actor isolation).
    nonisolated static let containerIdentifier = "iCloud.com.satish.FitLog"
    /// Single-latest fixed name (each backup overwrites it). `.fitlogbackup` is the registered package UTI.
    nonisolated static let backupPackageName = "FitLogBackup.fitlogbackup"

    enum CloudError: Error, Equatable {
        case notSignedIn      // ubiquityIdentityToken == nil → actionable alert
        case unavailable      // signed in but the container URL is nil → actionable alert
        case writeFailed      // build/coordination/copy failure → transient toast
    }

    /// Pure, mockable availability rule: iCloud is usable iff an identity token exists.
    nonisolated static func available(token: Any?) -> Bool { token != nil }

    /// Live availability (cheap, main-safe). nil token = not signed into iCloud / iCloud Drive off.
    nonisolated static var isAvailable: Bool { FileManager.default.ubiquityIdentityToken != nil }

    /// Resolve the ubiquity container URL OFF the main thread — first access can block.
    nonisolated static func ubiquityContainerURL() async -> URL? {
        let id = containerIdentifier
        return await Task.detached(priority: .utility) {
            FileManager.default.url(forUbiquityContainerIdentifier: id)
        }.value
    }

    /// Build the 4.0 container via the EXISTING export, then transport it into iCloud at the fixed
    /// name (single-latest overwrite). Throws `CloudError`. Runs on the main actor (SwiftData fetch).
    @MainActor
    static func backUp(context: ModelContext, includeAudio: Bool) async throws {
        guard FileManager.default.ubiquityIdentityToken != nil else { throw CloudError.notSignedIn }

        // 1. Build the container as a `.fitlogbackup` package in a temp dir — REUSE exportContainer verbatim.
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(backupPackageName, isDirectory: true)
        try? FileManager.default.removeItem(at: tmp)
        do {
            try BackupService(context: context, includeAudio: includeAudio).exportContainer(to: tmp)
        } catch { throw CloudError.writeFailed }

        // 2. Resolve the ubiquity Documents dir (off-main).
        guard let container = await ubiquityContainerURL() else { throw CloudError.unavailable }
        let docs = container.appendingPathComponent("Documents", isDirectory: true)
        let dest = docs.appendingPathComponent(backupPackageName, isDirectory: true)

        // 3. Coordinated single-latest overwrite. copyItem does NOT apply `.complete` (IC2).
        do {
            try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
            try replacePackage(from: tmp, to: dest)
        } catch { throw CloudError.writeFailed }
        try? FileManager.default.removeItem(at: tmp)
    }

    /// Coordinated atomic replace of the destination package with `src` (NSFileCoordinator
    /// `.forReplacing`). `internal` for unit testing the overwrite with local URLs (no iCloud needed).
    static func replacePackage(from src: URL, to dest: URL) throws {
        var coordError: NSError?
        var thrown: Error?
        NSFileCoordinator().coordinate(writingItemAt: dest, options: .forReplacing, error: &coordError) { url in
            do {
                if FileManager.default.fileExists(atPath: url.path) {
                    try FileManager.default.removeItem(at: url)
                }
                try FileManager.default.copyItem(at: src, to: url)   // into iCloud → auto-uploads; no `.complete`
            } catch { thrown = error }
        }
        if let coordError { throw coordError }
        if let thrown { throw thrown }
    }
}
