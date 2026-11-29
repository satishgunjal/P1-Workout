import SwiftUI

/// A variation card's "Add Set" row in the session detail's EDIT MODE only (docs/features/history.md "Session detail",
/// "Editing a finished workout"): under the card's last set row, above its note. One plain button that opens the Add
/// Set sheet for this card's variation; VoiceOver hears "Add Set". The plain view never shows it.
struct SessionDetailAddSetRow: View {
    let variationKey: String
    let onAdd: () -> Void

    var body: some View {
        Button(action: onAdd) {
            HStack(spacing: 6) {
                Image(systemName: "plus.circle")
                Text("Add Set")
            }
            .foregroundStyle(.blue)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add Set")
        // UI tests only — VoiceOver hears only the label.
        .accessibilityIdentifier("sessionDetailAddSet-\(variationKey)")
    }
}
