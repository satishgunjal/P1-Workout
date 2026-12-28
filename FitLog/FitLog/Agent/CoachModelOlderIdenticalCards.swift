import Foundation

/// AN OLDER IDENTICAL CARD GOES OUT OF DATE (docs/features/coach.md "Confirmation cards"): when a new answer offers a
/// card that is the same as one still waiting in an earlier answer, the earlier one is retired, so the thread never
/// holds two live cards for the same write from two different answers.
extension CoachModel {

    /// At settle, right after the exchange `exchangeID` is attached: for each PENDING proposal of that exchange, every
    /// PENDING proposal of an EARLIER exchange with the same title (`CoachCardTitle.title(for:)`) AND the same `summary`
    /// becomes `.rejected(copyCardOutOfDateLine)` — "This card is out of date — nothing was changed." — and stays in
    /// the thread. Proposals of the same exchange are never compared with each other (two identical cards of one
    /// answer both stay pending); a proposal that is not pending is never touched; nothing is written. A retired card
    /// is no longer pending, so Confirm on it does nothing. The one-live-copy-card rule (`CoachModelCopyCard.swift`)
    /// runs beside this one, unchanged.
    func retireOlderIdenticalCards(afterAttaching exchangeID: UUID) {
        guard let newIndex = thread.firstIndex(where: { $0.id == exchangeID }) else { return }
        let fresh = Set(thread[newIndex].proposals.filter { $0.state == .pending }.map(Self.identity(of:)))
        guard !fresh.isEmpty else { return }
        for earlier in thread[..<newIndex] where earlier.proposals.contains(where: { Self.isRetired($0, by: fresh) }) {
            updateExchange(earlier.id) { changed in
                for index in changed.proposals.indices where Self.isRetired(changed.proposals[index], by: fresh) {
                    changed.proposals[index].state = .rejected(Self.copyCardOutOfDateLine)
                }
            }
        }
    }

    /// What makes two cards identical: the title and the summary text, exactly.
    private struct CardIdentity: Hashable {
        let title: String
        let summary: String
    }

    private static func identity(of proposal: WriteProposal) -> CardIdentity {
        CardIdentity(title: CoachCardTitle.title(for: proposal), summary: proposal.summary)
    }

    /// A pending proposal identical to one of `fresh`.
    private static func isRetired(_ proposal: WriteProposal, by fresh: Set<CardIdentity>) -> Bool {
        proposal.state == .pending && fresh.contains(identity(of: proposal))
    }
}
