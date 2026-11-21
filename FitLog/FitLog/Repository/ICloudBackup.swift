import Foundation
import SwiftData

/// The iCloud copy of the backup, as the upload-status seam reads it (`ICloudBackup.copyState`;
/// docs/features/settings-export.md, "iCloud backup and restore" → "Back up").
nonisolated enum ICloudCopy: Equatable, Sendable {
    /// Signed out, no container, or iOS gave no usable answer (the reading threw, or had no date).
    case unavailable
    /// No copy in FitLog's iCloud folder — not even a not-yet-downloaded placeholder.
    case absent
    /// A copy is there, with its upload status.
    case present(ICloudUploadStatus)
}

/// A present iCloud copy's upload status. `madeAt` is the copy's own date (the time that backup was made) — the app
/// stores no backup date of its own.
nonisolated struct ICloudUploadStatus: Equatable, Sendable {
    var isUploaded: Bool
    var isUploading: Bool
    /// iOS's upload percentage, 0…100, when it gives one.
    var percentUploaded: Double?
    var failure: ICloudBackupFailure?
    var madeAt: Date
}

/// A failure the Back Up to iCloud row shows. The seam only ever reports `iCloudFull` or `upload`; `couldNotBackUp`
/// is the row's own (the backup could not be built or written). The raw value is what the row remembers.
nonisolated enum ICloudBackupFailure: String, Equatable, Sendable {
    case iCloudFull, upload, couldNotBackUp
}

/// Thin TRANSPORT layer between the existing local 4.0 backup and the app's iCloud Drive (iCloud
/// Documents) container. **WRITE (Build A):** `backUp` REUSES `BackupService.exportContainer(to:)`
/// verbatim to build the container, then writes it as the registered `.fitlogbackup` package (one
/// atomic item to iCloud/NSFileCoordinator/NSMetadataQuery) at a FIXED name in the ubiquity Documents
/// dir — single-latest (each backup OVERWRITES it). **RESTORE (Build B):** `restore` locates that
/// package, DOWNLOAD-GATES it fully local (IC3), then feeds its URL to the existing `restoreReplace`.
/// `BackupService`/`exportContainer`/`restoreReplace`/the seatbelt are UNCHANGED — this is transport only.
///
/// LOCKED decisions: iCloud Documents NOT CloudKit; app-private (NOT Files-visible);
/// keep-both-local-and-iCloud (local export/import/restore untouched). The backup runs on the user's tap, or on the
/// automatic schedule the user turned on — both through the app's one backup model (no doc locks "manual").
/// **IC2 — the iCloud-bound copy is NOT `NSFileProtectionComplete`:** a `.complete` file is unreadable while the device is locked, so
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
        case writeFailed      // build/coordination/copy failure → the row's "Couldn't back up" failure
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

    // MARK: - The upload-status seam — READ ONLY

    /// What iOS gave for the iCloud copy, raw (each nil when iOS didn't say).
    nonisolated struct UploadReading {
        var isUploaded: Bool?
        var isUploading: Bool?
        var uploadingError: Error?
        var percentUploaded: Double?
        /// The date the copy was made (its modification date).
        var madeAt: Date?
    }

    /// The upload-status seam, injectable in the style of `awaitDownload`, so every rule is unit-tested without
    /// iCloud. In order: not available → `.unavailable`; not present → `.absent`; a reading that throws or has no
    /// date → `.unavailable` (a date is never invented); otherwise `.present` with the reading's values — a missing
    /// flag reads as false, a percentage is kept only when finite (limited to 0…100), and the upload error goes
    /// through `uploadFailure(from:)`.
    nonisolated static func copyState(available: () -> Bool, present: () -> Bool,
                                      read: () throws -> UploadReading) -> ICloudCopy {
        guard available() else { return .unavailable }
        guard present() else { return .absent }
        guard let reading = try? read(), let madeAt = reading.madeAt else { return .unavailable }
        let percent = reading.percentUploaded.flatMap { $0.isFinite ? min(max($0, 0), 100) : nil }
        return .present(ICloudUploadStatus(isUploaded: reading.isUploaded ?? false,
                                           isUploading: reading.isUploading ?? false,
                                           percentUploaded: percent,
                                           failure: uploadFailure(from: reading.uploadingError),
                                           madeAt: madeAt))
    }

    /// The row's failure for iOS's upload error, in this order: none → nil; the error ITSELF is iCloud full (the quota
    /// error) → `.iCloudFull` — checked first, so a quota error that wraps a network error is still iCloud full; an
    /// offline or network error, or one that wraps one at any depth (`isOfflineOrNetwork`) → nil, because no internet
    /// is not an error (the row then waits or shows the upload from the copy's flags); any other error → `.upload`.
    nonisolated static func uploadFailure(from error: Error?) -> ICloudBackupFailure? {
        guard let error else { return nil }
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain && ns.code == NSUbiquitousFileNotUploadedDueToQuotaError { return .iCloudFull }
        if isOfflineOrNetwork(ns) { return nil }
        return .upload
    }

    /// True when `error` is one of the seven offline or network errors below, or wraps one anywhere inside — its
    /// `underlyingErrors` (both `NSUnderlyingErrorKey` and `NSMultipleUnderlyingErrorsKey`), followed recursively.
    /// CloudKit and FileProvider are not imported: their domains are string literals and their codes integer literals.
    nonisolated private static func isOfflineOrNetwork(_ error: NSError) -> Bool {
        let code = error.code
        switch error.domain {
        case NSURLErrorDomain:
            if code == NSURLErrorNotConnectedToInternet || code == NSURLErrorNetworkConnectionLost
                || code == NSURLErrorTimedOut { return true }
        case NSCocoaErrorDomain:
            if code == NSUbiquitousFileUbiquityServerNotAvailable { return true }
        case "NSFileProviderErrorDomain":   // NSFileProviderErrorDomain
            if code == -1004 { return true }   // NSFileProviderErrorServerUnreachable ("Connecting to the servers failed")
        case "CKErrorDomain":   // CKErrorDomain
            if code == 3 || code == 4 { return true }   // CKErrorNetworkUnavailable (3), CKErrorNetworkFailure (4)
        default:
            break
        }
        return error.underlyingErrors.contains { isOfflineOrNetwork($0 as NSError) }
    }

    /// The live reading of the iCloud copy, through `copyState`. Signed out → `.unavailable` at once; the container
    /// is resolved off the main thread (`ubiquityContainerURL()`, nil → `.unavailable`); the package URL is built
    /// FRESH on every call, because a URL caches its resource values; the presence check and the resource values are
    /// read OFF the main thread and never inside an `NSFileCoordinator` block. It only reads: it never starts an
    /// upload or a download, and never writes, moves or deletes anything. `percentUploaded` is the percent query's
    /// (`ICloudBackupPercentQuery`).
    static func liveCopyState(percentUploaded: Double?) async -> ICloudCopy {
        guard isAvailable else { return .unavailable }
        guard let container = await ubiquityContainerURL() else { return .unavailable }
        let package = container.appendingPathComponent("Documents", isDirectory: true)
            .appendingPathComponent(backupPackageName, isDirectory: true)
        return await Task.detached(priority: .utility) {
            ICloudBackup.copyState(available: { ICloudBackup.isAvailable },
                                   present: { ICloudBackup.isUbiquitousItemPresent(at: package) },
                                   read: { try ICloudBackup.readUpload(at: package, percentUploaded: percentUploaded) })
        }.value
    }

    /// The package's upload resource values, read once (no coordination, no download).
    nonisolated private static func readUpload(at url: URL, percentUploaded: Double?) throws -> UploadReading {
        let values = try url.resourceValues(forKeys: [.ubiquitousItemIsUploadedKey, .ubiquitousItemIsUploadingKey,
                                                      .ubiquitousItemUploadingErrorKey, .contentModificationDateKey])
        return UploadReading(isUploaded: values.ubiquitousItemIsUploaded,
                             isUploading: values.ubiquitousItemIsUploading,
                             uploadingError: values.ubiquitousItemUploadingError,
                             percentUploaded: percentUploaded,
                             madeAt: values.contentModificationDate)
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
    /// `nonisolated` so the upload-status reading can run it off the main thread.
    nonisolated static func isUbiquitousItemPresent(at url: URL) -> Bool {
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
