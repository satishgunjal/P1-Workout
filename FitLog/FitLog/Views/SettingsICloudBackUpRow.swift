import SwiftUI

/// The Back Up to iCloud row on the Backup and Restore screen (docs/features/settings-export.md, "The Settings screen"):
/// the button, and under its name the status line of `ICloudBackupRowModel` — "Preparing…" with a spinner, the upload
/// states with a thin progress bar, the green tick, the copy's date, or a failure in orange. With no status (signed
/// out, before the first reading, or no usable answer from iCloud) the row is the button alone. The status text, the
/// bar and the tick are their own accessibility elements, outside the button's label (a Button merges its label's
/// children into one element), so the button's label is exactly "Back Up to iCloud" in every state.
struct SettingsICloudBackUpRow: View {
    let model: ICloudBackupRowModel
    let iCloudAvailable: Bool
    let onTap: () -> Void

    var body: some View {
        // The status line's ONE gate: the text for the state (nil for `.checking`, `.iCloudOff` and `.unavailable`).
        if let text = ICloudBackupRow.text(for: model.state, now: Date(), calendar: .current, locale: .current) {
            VStack(alignment: .leading, spacing: 6) {
                button
                status(text)
            }
        } else {
            button
        }
    }

    /// The row's button, drawn as a standard list button; disabled when iCloud is not available or while the backup is
    /// being built or written.
    private var button: some View {
        Button(action: onTap) {
            HStack {
                Text("Back Up to iCloud")
                Spacer()
            }
        }
        .disabled(!iCloudAvailable || model.state == .preparing)
        .accessibilityIdentifier("backupICloudBackUpRow")
    }

    @ViewBuilder private func status(_ text: String) -> some View {
        switch model.state {
        case .preparing:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityIdentifier("backupICloudSpinner")
                statusText(text)
            }
        case .backedUp:
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(Color.green)
                    .accessibilityLabel(ICloudBackupRow.tickLabel)
                    .accessibilityIdentifier("backupICloudTick")
                statusText(text)
            }
        case .uploading(let percent):
            VStack(alignment: .leading, spacing: 4) {
                statusText(text)
                progressBar(percent)
            }
        default:
            statusText(text)
        }
    }

    private func statusText(_ text: String) -> some View {
        let isFailure: Bool
        if case .failed = model.state { isFailure = true } else { isFailure = false }
        return Text(text)
            .font(.footnote)
            .foregroundStyle(isFailure ? Color.orange : Color.secondary)
            .accessibilityIdentifier("backupICloudStatus")
    }

    /// The thin progress bar. With a percentage: its value, and the VoiceOver label "Uploading, {percent} percent".
    /// Without one: empty, and hidden from VoiceOver.
    @ViewBuilder private func progressBar(_ percent: Int?) -> some View {
        if let percent {
            ProgressView(value: Double(percent), total: 100)
                .progressViewStyle(.linear)
                .accessibilityLabel(ICloudBackupRow.progressLabel(percent: percent))
                .accessibilityIdentifier("backupICloudProgress")
        } else {
            ProgressView(value: 0, total: 100)
                .progressViewStyle(.linear)
                .accessibilityHidden(true)
                .accessibilityIdentifier("backupICloudProgress")
        }
    }
}
