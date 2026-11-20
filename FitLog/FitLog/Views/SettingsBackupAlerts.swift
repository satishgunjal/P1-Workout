import SwiftUI

/// The results of the Backup and Restore screen's restores and iCloud backup (docs/features/settings-export.md, "The
/// Settings screen") — the state of the six result alerts. Held by the Settings main screen (`SettingsView`) and handed
/// to the Backup and Restore screen as a binding, like the two in-flight flags, so a result that arrives after the user
/// left that screen is not thrown away: `SettingsBackupOutcomeAlerts` presents it on Settings' NavigationStack, over
/// whichever Settings screen is on top.
struct SettingsBackupOutcome {
    var showRestoreSuccess = false
    var restoreErrorText: String? = nil
    var showRestoreError = false
    /// "Finish Your Workout First" — a restore refused because a workout is in progress (operator decision
    /// 2026-10-16). Raised by every restore entry point BEFORE its confirmation, picker or download.
    var showWorkoutInProgress = false
    var showICloudBackupSuccess = false
    var iCloudBackupErrorText: String? = nil
    var showICloudBackupError = false
    /// "No iCloud Backup Found" — informational, not an error.
    var showICloudNoBackup = false
}

/// The six result alerts of the Backup and Restore screen, attached to Settings' NavigationStack (`SettingsView`) so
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
            .alert("Backed Up to iCloud", isPresented: $outcome.showICloudBackupSuccess) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("A copy of your data was saved to iCloud. It uploads in the background when you're online.")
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
