import SwiftUI

/// The results of the Backup and Restore screen's restores, and the iCloud backup's "iCloud Backup Failed" alert
/// (docs/features/settings-export.md, "The Settings screen") — the state of the five result alerts. The iCloud backup's
/// success and its other failures show in its row (`ICloudBackupRowModel`), not here. Held by the Settings main screen
/// (`SettingsView`) and handed to the Backup and Restore screen as a binding, like the iCloud restore's in-flight flag,
/// so a result that arrives after the user left that screen is not thrown away: `SettingsBackupOutcomeAlerts` presents
/// it on Settings' NavigationStack, over whichever Settings screen is on top.
struct SettingsBackupOutcome {
    var showRestoreSuccess = false
    var restoreErrorText: String? = nil
    var showRestoreError = false
    /// "Finish Your Workout First" — a restore refused because a workout is in progress (operator decision
    /// 2026-10-16). Raised by every restore entry point BEFORE its confirmation, picker or download.
    var showWorkoutInProgress = false
    /// "iCloud Backup Failed" — the iCloud backup or restore found iCloud not signed in, or (the backup) unavailable.
    var iCloudBackupErrorText: String? = nil
    var showICloudBackupError = false
    /// "No iCloud Backup Found" — informational, not an error.
    var showICloudNoBackup = false
}

/// The five result alerts of the Backup and Restore screen, attached to Settings' NavigationStack (`SettingsView`) so
/// they present over whichever Settings screen is showing.
struct SettingsBackupOutcomeAlerts: ViewModifier {
    @Binding var outcome: SettingsBackupOutcome

    func body(content: Content) -> some View {
        content
            .alert("Restore Complete", isPresented: $outcome.showRestoreSuccess) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Your data was replaced with the backup. A snapshot of your previous data was saved first.")
            }
            .alert("Restore Failed", isPresented: $outcome.showRestoreError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(outcome.restoreErrorText ?? "Unknown error")
            }
            .alert("Finish Your Workout First", isPresented: $outcome.showWorkoutInProgress) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(BackupService.RestoreError.workoutInProgress.localizedDescription)
            }
            .alert("iCloud Backup Failed", isPresented: $outcome.showICloudBackupError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(outcome.iCloudBackupErrorText ?? "Unknown error")
            }
            .alert("No iCloud Backup Found", isPresented: $outcome.showICloudNoBackup) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Back up to iCloud first, then you can restore here.")
            }
    }
}
