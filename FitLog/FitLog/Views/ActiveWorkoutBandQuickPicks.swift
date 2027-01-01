import SwiftUI

/// The logger's band quick-pick chips: one horizontal row of the exercise's earlier band labels; a tap hands the label
/// to `onPick`. The logger shows it only for a band exercise that has earlier labels (docs/features/load-model.md
/// "Entering a load").
struct ActiveWorkoutBandQuickPicks: View {
    let labels: [String]
    let onPick: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(labels, id: \.self) { label in
                    Button { onPick(label) } label: {
                        Text(label)
                            .font(.caption)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(Color(.tertiarySystemBackground))
                            .cornerRadius(14)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
