import SwiftUI

/// The label of the main Settings screen's Backup and Restore row (docs/features/settings-export.md, "The Settings
/// screen"): the name, and on the right — always, in every state — the backup's state from `ICloudBackupRowModel`:
/// "iCloud Off" (signed out), "Checking…" (before the first reading), "Unavailable" (no usable answer from iCloud),
/// "Preparing…" while a backup is being built, the date of the last fully uploaded backup (during the tick too: the
/// tick carries the copy's date), "Uploading…", "Waiting to upload", "Not backed up yet" — all in the secondary colour
/// — or, after a failure, in orange: "iCloud Full" for the iCloud-full failure (no VoiceOver label of its own, so
/// VoiceOver reads the row's name then "iCloud Full"), otherwise the "!" with the VoiceOver label "Last backup failed".
/// Words only: no spinner, tick, bar or percentage. It reads `model.state` itself, so `SettingsView`'s body is not
/// redrawn by every reading.
struct SettingsBackupRowLabel: View {
    let model: ICloudBackupRowModel

    var body: some View {
        switch SettingsRowValues.backup(model.state, now: Date(), calendar: .current, locale: .current) {
        case .text(let value):
            LabeledContent("Backup and Restore", value: value)
        case .warning(let text):
            LabeledContent("Backup and Restore") {
                Text(text)
                    .foregroundStyle(Color.orange)
            }
        case .failed:
            LabeledContent("Backup and Restore") {
                Text(SettingsRowValues.backupFailedMark)
                    .foregroundStyle(Color.orange)
                    .accessibilityLabel(SettingsRowValues.backupFailedLabel)
            }
        }
    }
}
