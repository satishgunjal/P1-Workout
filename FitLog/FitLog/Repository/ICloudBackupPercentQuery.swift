import Foundation

/// iOS's upload percentage for the iCloud backup package — and nothing else (docs/features/settings-export.md, "iCloud
/// backup and restore" → "Back up"). ONE `NSMetadataQuery` over FitLog's iCloud Documents, for the package's exact name.
/// It runs only while the Backup and Restore screen is watching (`ICloudBackupRowModel.watch()` starts and stops it), so
/// it is never left running after Settings closes. It only reads: it never starts an upload or a download, and never
/// writes, moves or deletes anything. Main-actor (the module's default), so the query lives on the main run loop.
final class ICloudBackupPercentQuery {
    /// The running query; nil when stopped. Built in `start()`, so a stopped object holds no query.
    private var query: NSMetadataQuery?

    /// Starts the query. Does nothing when it already runs.
    func start() {
        guard query == nil else { return }
        let query = NSMetadataQuery()
        query.searchScopes = [NSMetadataQueryUbiquitousDocumentsScope]
        query.predicate = NSPredicate(format: "%K == %@", NSMetadataItemFSNameKey, ICloudBackup.backupPackageName)
        if query.start() { self.query = query }
    }

    /// Stops the query and drops it. Does nothing when it is not running.
    func stop() {
        query?.stop()
        query = nil
    }

    /// The package's upload percentage (`NSMetadataUbiquitousItemPercentUploadedKey` of the first result); nil when the
    /// query is not running, has no result, or iOS gives no percentage.
    var percentUploaded: Double? {
        guard let query else { return nil }
        query.disableUpdates()
        defer { query.enableUpdates() }
        guard query.resultCount > 0, let item = query.result(at: 0) as? NSMetadataItem else { return nil }
        return (item.value(forAttribute: NSMetadataUbiquitousItemPercentUploadedKey) as? NSNumber)?.doubleValue
    }
}
