import Foundation
import SwiftData

/// Thin TRANSPORT layer between the existing local 4.0 backup and the app's iCloud Drive (iCloud
/// Documents) container. **WRITE (Build A):** `backUp` REUSES `BackupService.exportContainer(to:)`
/// verbatim to build the container, then writes it as the registered `.fitlogbackup` package (one
/// atomic item to iCloud/NSFileCoordinator/NSMetadataQuery) at a FIXED name in the ubiquity Documents
/// dir — single-latest (each backup OVERWRITES it). **RESTORE (Build B):** `restore` locates that
/// package, DOWNLOAD-GATES it fully local (IC3), then feeds its URL to the existing `restoreReplace`.
/// `BackupService`/`exportContainer`/`restoreReplace`/the seatbelt are UNCHANGED — this is transport only.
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
        case noBackupFound    // (restore) no package in iCloud yet → INFORMATIONAL, not an error
        case downloadFailed   // (restore) the package didn't become fully local (fail/timeout) → actionable alert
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
    /// `service` is a TEST SEAM ((ga)): it receives the export's `BackupService` and returns the one to use, so a test
    /// can isolate it (`.isolated(sandbox)`) from the app's real settings and folders. Production passes nothing → the
    /// service unchanged.
    @MainActor
    static func backUp(context: ModelContext, includeAudio: Bool,
                       service: (BackupService) -> BackupService = { $0 }) async throws {
        guard FileManager.default.ubiquityIdentityToken != nil else { throw CloudError.notSignedIn }

        // 1. Build the container as a `.fitlogbackup` package in a temp dir — REUSE exportContainer verbatim.
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(backupPackageName, isDirectory: true)
        try? FileManager.default.removeItem(at: tmp)
        do {
            try service(BackupService(context: context, includeAudio: includeAudio)).exportContainer(to: tmp)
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

    // MARK: - Restore from iCloud (Build B) — TRANSPORT ONLY

    /// Locate the single-latest package in iCloud, ENSURE IT'S FULLY DOWNLOADED (IC3), then feed its
    /// local URL to the EXISTING `restoreReplace(from:)` — which does refuse-non-4.0 → validate-before-
    /// clear → pre-restore seatbelt → clear → repopulate (+ filename-guarded, `.complete`-reapplied
    /// audio import). Nothing here mutates the store: every transport failure (not signed in, no backup,
    /// download fail/timeout) throws BEFORE `restoreReplace` runs, so the store is never half-mutated.
    /// Throws `CloudError` for transport issues and `BackupService.RestoreError` (propagated) for a
    /// bad/old/corrupt container. Runs on the main actor (SwiftData work inside `restoreReplace`).
    /// `service` is a TEST SEAM ((ga)), as in `backUp`: production passes nothing → the restore's service unchanged.
    @MainActor
    static func restore(context: ModelContext,
                        service: (BackupService) -> BackupService = { $0 }) async throws {
        guard FileManager.default.ubiquityIdentityToken != nil else { throw CloudError.notSignedIn }
        guard let container = await ubiquityContainerURL() else { throw CloudError.unavailable }
        let pkg = container.appendingPathComponent("Documents", isDirectory: true)
                           .appendingPathComponent(backupPackageName, isDirectory: true)

        // Locate: truly absent (not even a placeholder) → informational "no backup found".
        guard isUbiquitousItemPresent(at: pkg) else { throw CloudError.noBackupFound }

        // IC3 download-gate: the package may be a `.icloud` placeholder — restore ONLY once it's fully
        // local, else importAudioFiles' fileExists would skip not-yet-downloaded .m4a (audio silently drops).
        try await awaitDownload(
            status: { try downloadingStatus(of: pkg) },
            startDownload: { try FileManager.default.startDownloadingUbiquitousItem(at: pkg) }
        )

        // Fully local → reuse the existing restore-replace verbatim (seatbelt fires, source-agnostic).
        try service(BackupService(context: context)).restoreReplace(from: pkg)
    }

    /// True iff the ubiquitous item exists — downloaded OR as a not-yet-downloaded `.<name>.icloud`
    /// placeholder. `internal` so the found/not-found decision is testable with LOCAL files (no iCloud).
    static func isUbiquitousItemPresent(at url: URL) -> Bool {
        if FileManager.default.fileExists(atPath: url.path) { return true }
        let placeholder = url.deletingLastPathComponent()
            .appendingPathComponent(".\(url.lastPathComponent).icloud")
        return FileManager.default.fileExists(atPath: placeholder.path)
    }

    /// The item's iCloud download status (nil if the key is unavailable).
    private static func downloadingStatus(of url: URL) throws -> URLUbiquitousItemDownloadingStatus? {
        try url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus
    }

    /// IC3 download-gate, with injectable seams so the wait/trigger/timeout logic is unit-testable
    /// WITHOUT real iCloud. Returns once the item is `.current` (fully local); if it never becomes
    /// current within `maxPolls`, throws `.downloadFailed` (the caller then does NOT touch the store).
    /// Already-current → returns immediately WITHOUT triggering a download.
    static func awaitDownload(
        status: () throws -> URLUbiquitousItemDownloadingStatus?,
        startDownload: () throws -> Void,
        maxPolls: Int = 200,
        poll: (Int) async -> Void = { _ in try? await Task.sleep(nanoseconds: 300_000_000) }
    ) async throws {
        if try status() == .current { return }
        try startDownload()
        for i in 0..<maxPolls {
            await poll(i)
            if try status() == .current { return }
        }
        throw CloudError.downloadFailed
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
