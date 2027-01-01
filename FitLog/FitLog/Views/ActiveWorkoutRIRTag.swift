import SwiftUI

/// The RIR pill of a logged set's row in the logger (docs/features/logger.md LG9): amber for 0–1, neutral for 2+, a dashed
/// "+ RIR" when unset.
struct ActiveWorkoutRIRTag: View {
    let rir: Int?

    var body: some View {
        if let rir {
            let nearMax = rir <= 1
            Text("RIR \(rir)")
                .font(.caption2).fontWeight(.medium)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background((nearMax ? Color.orange : Color.gray).opacity(0.18))
                .foregroundStyle(nearMax ? Color.orange : Color.secondary)
                .clipShape(Capsule())
        } else {
            Text("+ RIR")
                .font(.caption2)
                .foregroundStyle(Color.secondary.opacity(0.5))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .overlay(Capsule().strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3]))
                    .foregroundStyle(Color.secondary.opacity(0.3)))
        }
    }
}
