import SwiftUI

/// The line directly under a disabled Log Set, Update or Add that says a band label is missing — shared by the logger's
/// input card (`ActiveWorkoutView`) and History's set sheet (`SessionDetailSetSheet`). The text comes from
/// `LoadEntryText.bandLabelReason`. With no reason the body holds no view at all, so a stack gives it neither room nor
/// spacing: put no modifier on this view where it is used. docs/features/load-model.md "Entering a load".
struct BandLabelReasonLine: View {
    let reason: String?

    var body: some View {
        if let reason {
            Text(reason)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
        }
    }
}

extension View {
    /// The disabled button's VoiceOver hint: the line's own text while the line shows, no hint at all otherwise.
    func bandLabelReasonHint(_ reason: String?) -> some View {
        accessibilityHint(Text(verbatim: reason ?? ""), isEnabled: reason != nil)
    }
}
