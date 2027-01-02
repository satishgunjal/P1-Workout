import Foundation
import SwiftData
import SwiftUI

/// The Backup and Restore screen's four calls that replace or add to the user's data, each followed by the bodyweight
/// load repair and its one report (docs/features/settings-export.md, "The Settings screen"). No view:
/// `SettingsBackupView` makes every one of these calls through this struct, and `SettingsBackupActionsTests` and
/// `WrongNumbersLoadRepairTests` call them directly.
///
/// The repair (`BodyweightLoadRepair.runAfterRestore`, on the service's context): a backup can hold sets of a bodyweight
/// exercise without a load, so each call rewrites them to 0 kilograms before it reports. A failed repair is only logged:
/// the restore succeeded, and the call still reports.
///
/// The report, `onDataReplaced`, tells the Settings main screen that the data — and with it the saved bar weight and
/// unit — was just replaced, so its Bar Weight field reloads and closing Settings never writes the old typed number
/// back over the restored one. Each call reports exactly once, only AFTER its service call returned without throwing;
/// a thrown error is rethrown unchanged, and repairs and reports nothing.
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
    /// The repair after each call — a TEST SEAM: the app passes nothing (`BodyweightLoadRepair.run(context:)`); a test
    /// passes one that throws.
    var loadRepair: @MainActor (ModelContext) throws -> Int = { context in
        try BodyweightLoadRepair.run(context: context)
    }

    /// Add from a Backup File: the add/merge import (`BackupService.importBackup(at:)`), then the repair and the report.
    func addFromBackupFile(at url: URL) throws {
        try service.importBackup(at: url)
        repairThenReport()
    }

    /// Restore from a File: the restore-replace (`BackupService.restoreReplace(from:)`), then the repair and the report.
    func restoreFromFile(at url: URL) throws {
        try service.restoreReplace(from: url)
        repairThenReport()
    }

    /// Undo Last Restore: the restore from the newest safety copy
    /// (`BackupService.restoreFromLatestPreRestoreSnapshot()`), then the repair and the report.
    func undoLastRestore() throws {
        try service.restoreFromLatestPreRestoreSnapshot()
        repairThenReport()
    }

    /// Restore from iCloud: the iCloud restore (`iCloudRestore`, on the service's context), then the repair and the
    /// report.
    @MainActor
    func restoreFromICloud() async throws {
        try await iCloudRestore(service.context)
        repairThenReport()
    }

    /// What follows every call that succeeded, in this order — the ONE place that reports, so no call can report
    /// without the repair.
    private func repairThenReport() {
        BodyweightLoadRepair.runAfterRestore(context: service.context, repair: loadRepair)
        onDataReplaced()
    }

    /// The main screen's answer to the report: the returned closure calls `reload()` on the bound Bar Weight field —
    /// feature 1's one reload — and nothing else.
    static func barWeightReload(for field: Binding<BarWeightField>) -> () -> Void {
        { field.wrappedValue.reload() }
    }
}
