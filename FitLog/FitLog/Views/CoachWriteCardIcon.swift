import SwiftUI

/// The icon beside a confirmation card's title (docs/features/coach.md "Confirmation cards"; C22), shared by the pending
/// card (`CoachView.confirmCard`) and the cancelled one (`CoachWriteCardCancelled`): a destructive card
/// (`CoachCardLook.isDestructive(title:)`) shows the SF Symbol `trash` in red, every other card `square.and.pencil` in
/// the accent colour. The icon carries the identifier — `coachWriteDestructiveIcon` on a destructive card,
/// `coachWriteIcon` on every other; the card container gets none.
struct CoachWriteCardIcon: View {
    let destructive: Bool

    var body: some View {
        Image(systemName: destructive ? "trash" : "square.and.pencil")
            .foregroundStyle(destructive ? Color.red : Color.accentColor)
            .accessibilityIdentifier(destructive ? "coachWriteDestructiveIcon" : "coachWriteIcon")
    }
}
