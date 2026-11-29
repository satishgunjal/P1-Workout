import SwiftUI

/// One set of a session-detail variation card (docs/features/history.md "Session detail"). In the plain view it is
/// the plain row — its 1-based position (LG4), its notation through `SetFormatting`, the warm-up "W" tag and the RIR
/// tag — with no button and no identifier, so nothing changes. In edit mode the same row, with a pencil after the RIR
/// tag, is ONE button that opens the Edit Set sheet; VoiceOver hears "Edit set n". It is the FIRST child of an outer
/// row, so a later control can stand beside it, never inside the button.
struct SessionDetailSetRow: View {
    let set: WorkoutSet
    /// The 1-based position within its card (LG4).
    let number: Int
    let displayUnit: String
    let isEditing: Bool
    let onEdit: () -> Void

    private var notation: String { SetFormatting.notation(for: set, displayUnit: displayUnit) }

    var body: some View {
        if isEditing {
            HStack(spacing: 10) {
                Button(action: onEdit) {
                    HStack(spacing: 10) {
                        content
                        Image(systemName: "pencil")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit set \(number)")
                // UI tests only — the notation lets them read the row; VoiceOver hears only the label.
                .accessibilityIdentifier("sessionDetailSetRow-\(set.variationKey)-\(number)-\(notation)")
            }
        } else {
            content
        }
    }

    /// The plain row, unchanged from before edit mode existed.
    private var content: some View {
        HStack(spacing: 10) {
            Text("\(number)")
                .font(.caption).foregroundStyle(.secondary)
                .frame(width: 30, alignment: .leading)
            Text(notation)
                .font(.body).fontWeight(.medium)
            if set.setKind == "warmup" { warmupTag }
            Spacer()
            if let rir = set.rir { rirTag(rir) }
        }
    }

    private var warmupTag: some View {
        Text("W")
            .font(.caption2).fontWeight(.semibold)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Color.orange.opacity(0.2))
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    /// RIR 0 or 1 → amber (near-max effort); 2+ → neutral; nil → no tag (handled by the caller).
    private func rirTag(_ rir: Int) -> some View {
        let nearMax = rir <= 1
        return Text("RIR \(rir)")
            .font(.caption2).fontWeight(.medium)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background((nearMax ? Color.orange : Color.gray).opacity(0.18))
            .foregroundStyle(nearMax ? Color.orange : Color.secondary)
            .clipShape(Capsule())
    }
}
