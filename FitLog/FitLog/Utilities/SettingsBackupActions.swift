import Foundation
import SwiftData
import SwiftUI

/// The Backup and Restore screen's four calls that replace or add to the user's data, each with its one report
/// (docs/features/settings-export.md, "The Settings screen"). No view: `SettingsBackupView` makes every one of these
/// calls through this struct, and `SettingsBackupActionsTests` calls them directly.
///
/// The report, `onDataReplaced`, tells the Settings main screen that the data — and with it the saved bar weight and
/// unit — was just replaced, so its Bar Weight field reloads and closing Settings never writes the old typed number
/// back over the restored one. Each call reports exactly once, only AFTER its service call returned without throwing;
/// a thrown error is rethrown unchanged and reports nothing.
struct SettingsBackupActions {
    /// The service every call goes through (the app builds it as `BackupService(context: modelContext)`).
    let service: BackupService
    /// The report to the main screen — `barWeightReload(for:)` in the app.
    let onDataReplaced: () -> Void
    /// The iCloud restore — a TEST SEAM: the app passes nothing (`ICloudBackup.restore(context:)`); a test passes its
    /// own, since the simulator has no signed-in iCloud account.
    var iCloudRestore: @MainActor (ModelContext) async throws -> Void = { context in
        try await ICloudBackup.restore(context: context)
    }

    /// Add from a Backup File: the add/merge import (`BackupService.importBackup(at:)`), then the report.
    func addFromBackupFile(at url: URL) throws {
        try service.importBackup(at: url)
        onDataReplaced()
    }

    /// Restore from a File: the restore-replace (`BackupService.restoreReplace(from:)`), then the report.
    func restoreFromFile(at url: URL) throws {
        try service.restoreReplace(from: url)
        onDataReplaced()
    }

    /// Undo Last Restore: the restore from the newest safety copy
    /// (`BackupService.restoreFromLatestPreRestoreSnapshot()`), then the report.
    func undoLastRestore() throws {
        try service.restoreFromLatestPreRestoreSnapshot()
        onDataReplaced()
    }

    /// Restore from iCloud: the iCloud restore (`iCloudRestore`, on the service's context), then the report.
    @MainActor
    func restoreFromICloud() async throws {
        try await iCloudRestore(service.context)
        onDataReplaced()
    }

    /// The main screen's answer to the report: the returned closure calls `reload()` on the bound Bar Weight field —
    /// feature 1's one reload — and nothing else.
    static func barWeightReload(for field: Binding<BarWeightField>) -> () -> Void {
        { field.wrappedValue.reload() }
    }
}
