import SwiftUI

/// The label of the main Settings screen's Backup and Restore row (docs/features/settings-export.md, "The Settings
/// screen"): the name, and on the right the backup's state from `ICloudBackupRowModel` — the date of the last fully
/// uploaded backup, "Uploading…", "Waiting to upload", "Not backed up yet", or an orange "!" after a failure — or
/// nothing but the chevron (signed out, a backup being built, the tick). It reads `model.state` itself, so
/// `SettingsView`'s body is not redrawn by every reading.
struct SettingsBackupRowLabel: View {
    let model: ICloudBackupRowModel

    var body: some View {
        switch SettingsRowValues.backup(model.state, now: Date(), calendar: .current, locale: .current) {
        case nil:
            Text("Backup and Restore")
        case .text(let value)?:
            LabeledContent("Backup and Restore", value: value)
        case .failed?:
            LabeledContent("Backup and Restore") {
                Text(SettingsRowValues.backupFailedMark)
                    .foregroundStyle(Color.orange)
                    .accessibilityLabel(SettingsRowValues.backupFailedLabel)
            }
        }
    }
}
