import SwiftUI

/// The label of the main Settings screen's Backup and Restore row (docs/features/settings-export.md, "The Settings
/// screen"): the name, and on the right — always, in every state — the backup's state from `ICloudBackupRowModel`:
/// "iCloud Off" (signed out), "Checking…" (before the first reading), "Unavailable" (no usable answer from iCloud),
/// "Preparing…" while a backup is being built, the date of the last fully uploaded backup (during the tick too: the
/// tick carries the copy's date), "Uploading…", "Waiting to upload", "Not backed up yet" — all in the secondary colour
/// — or an orange "!" after a failure. Words only: no spinner, tick, bar or percentage. It reads `model.state` itself,
/// so `SettingsView`'s body is not redrawn by every reading.
struct SettingsBackupRowLabel: View {
    let model: ICloudBackupRowModel

    var body: some View {
        switch SettingsRowValues.backup(model.state, now: Date(), calendar: .current, locale: .current) {
        case .text(let value):
            LabeledContent("Backup and Restore", value: value)
        case .failed:
            LabeledContent("Backup and Restore") {
                Text(SettingsRowValues.backupFailedMark)
                    .foregroundStyle(Color.orange)
                    .accessibilityLabel(SettingsRowValues.backupFailedLabel)
            }
        }
    }
}
