import SwiftUI

/// A cancelled confirmation card (docs/features/coach.md "Confirmation cards"): where the pending card stood, the same
/// card stays — its icon, its title (`CoachCardTitle`) and its whole summary text, drawn dimmed — with NO Confirm and
/// NO Cancel button, and under the text the one line "Cancelled — nothing was changed." The pending card itself is
/// drawn by `CoachView.confirmCard` and is unchanged.
///
/// Children carry the identifiers (`coachWriteSummary`, `coachWriteCancelled`, and the icon's own, `CoachWriteCardIcon`:
/// `coachWriteDestructiveIcon` or `coachWriteIcon`); the card container gets none (a
/// container id propagates to and shadows its children's ids — the Build 9b lesson).
struct CoachWriteCardCancelled: View {
    let title: String
    let summary: String

    /// DISPLAYED COPY (approved wording): the spaced em dash, a full stop at the end.
    static let line = "Cancelled — nothing was changed."
    /// How dim the cancelled card's own content (icon, title, text) is drawn.
    static let contentOpacity = 0.5

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    // A destructive card keeps its red trash icon, dimmed with the rest (`CoachCardLook`).
                    CoachWriteCardIcon(destructive: CoachCardLook.isDestructive(title: title))
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                }
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("coachWriteSummary")
            }
            .opacity(Self.contentOpacity)
            Text(Self.line)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("coachWriteCancelled")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
    }
}
