import Foundation

/// The one-card copy on the Coach model (feature "Coach — copy a workout in one card", slice 4): its Confirm, and ONE
/// LIVE COPY CARD (decision 14). Beside the old step-by-step copy, which none of this touches: a copy card has no
/// `copyTie`, never moves the copy ledger, and the old copy's retirement (`retireStaleCopyCards`) never reads it.
extension CoachModel {

    /// Confirm of a one-card copy, from `confirmWrite`: the checks, the mint and the one save are
    /// `ConfirmedAgentWrite.confirmCopyWorkout`'s, at the moment of the tap (`copyConfirmClock`), through an executor
    /// whose copy save is `copyConfirmSaveFault` (nil in production → the context's own save). A thrown save error
    /// reaches `confirmWrite`'s generic catch: the toast, the card left pending, nothing stored.
    func confirmCopyWorkout(_ card: AgentWorkoutCopyCard) throws -> AgentWorkoutCopyConfirmOutcome {
        let executor = WriteCommandExecutor(context: conversationContext, saveCopyWrite: copyConfirmSaveFault)
        return try ConfirmedAgentWrite.confirmCopyWorkout(card, now: copyConfirmClock(), context: conversationContext,
                                                          executor: executor)
    }

    /// ONE LIVE COPY CARD: every PENDING copy card in the whole thread except `keptID` becomes
    /// `.rejected(copyCardOutOfDateLine)` and stays in the thread; nothing is written, and a retired card is no longer
    /// pending, so Confirm on it does nothing. Cards of every other kind are never touched. Called after a confirmed
    /// copy (with that card's id) and at settle (`retireOlderCopyCards(afterAttaching:)`).
    func retirePendingCopyCards(except keptID: UUID) {
        for exchange in thread where exchange.proposals.contains(where: { isRetirable($0, keeping: keptID) }) {
            updateExchange(exchange.id) { changed in
                for index in changed.proposals.indices where isRetirable(changed.proposals[index], keeping: keptID) {
                    changed.proposals[index].state = .rejected(Self.copyCardOutOfDateLine)
                }
            }
        }
    }

    /// At settle, right after the exchange `exchangeID` is attached: when it holds a pending copy card, its LAST one
    /// stays the live card and every other pending copy card — in an earlier exchange, or earlier in this turn — is
    /// retired. An exchange with no copy card changes nothing.
    func retireOlderCopyCards(afterAttaching exchangeID: UUID) {
        guard let exchange = thread.first(where: { $0.id == exchangeID }),
              let live = exchange.proposals.last(where: { $0.command == .copyWorkout && $0.state == .pending })
        else { return }
        retirePendingCopyCards(except: live.id)
    }

    /// A pending copy card other than `keptID`.
    private func isRetirable(_ proposal: WriteProposal, keeping keptID: UUID) -> Bool {
        proposal.command == .copyWorkout && proposal.state == .pending && proposal.id != keptID
    }
}
