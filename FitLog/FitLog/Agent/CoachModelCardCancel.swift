import Foundation

/// Cancel on a confirmation card (docs/features/coach.md "Confirmation cards"): the card stays.
extension CoachModel {

    /// The user tapped **Cancel** on ONE proposal, keyed by `(exchangeID, proposalID)`. A PENDING proposal becomes
    /// `.cancelled` and keeps its place in its exchange — the card stays, dimmed, with its title and text, no buttons
    /// and the line "Cancelled — nothing was changed." (`CoachWriteCardCancelled`). A proposal that is not pending
    /// (confirmed, gone, rejected, already cancelled) is left exactly as it is. Siblings are untouched. Cancel writes
    /// nothing, stores nothing (so the card does not return on reopen, like every card), starts no turn and no
    /// continuation. A cancelled card is not pending: Confirm on it does nothing, and the one pending-card rule
    /// (`hasPendingCardInLatestExchange`) does not count it.
    func cancelWrite(_ exchangeID: UUID, _ proposalID: UUID) {
        updateExchange(exchangeID) { exchange in
            guard let index = exchange.proposals.firstIndex(where: { $0.id == proposalID }),
                  exchange.proposals[index].state == .pending else { return }
            exchange.proposals[index].state = .cancelled
        }
    }
}
