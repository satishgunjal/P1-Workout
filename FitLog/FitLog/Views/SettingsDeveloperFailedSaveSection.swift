#if DEBUG
import SwiftUI

/// Developer Tools' last group, "Test a Failed Save" (docs/features/settings-export.md, "The Developer Tools screen"):
/// the switch that arms `DebugSaveFault`, and its footnote, each its own list row. The switch is bound to the fault
/// itself, so it is seen to go off once a save has failed. The WHOLE file is `#if DEBUG`.
struct SettingsDeveloperFailedSaveSection: View {
    @Bindable private var fault = DebugSaveFault.shared

    var body: some View {
        Section {
            Toggle("Fail the next save", isOn: $fault.isArmed)
                .accessibilityIdentifier("failNextSaveSwitch")
            Text("Debug builds only. The next save of a set, an RIR change, a workout start or finish, or a voice recording fails once, on purpose, and this switch turns itself off. Nothing is written by the failed save.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("failNextSaveFootnote")
        } header: {
            Text("Test a Failed Save").accessibilityIdentifier("developerHeaderFailedSave")
        }
    }
}
#endif
