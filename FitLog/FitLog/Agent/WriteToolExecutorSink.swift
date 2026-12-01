import Foundation

/// The confirm SEAM: each write tool APPENDS its proposal here DURING the turn (order = the order the model
/// proposed); `CoachModel` reads the WHOLE array on settle and attaches it to the new exchange. One sink per
/// turn. **Appends, not last-write-wins** (Slice 3b-1c) — a turn may propose several writes.
@MainActor final class WriteProposalSink {
    private(set) var proposals: [WriteProposal] = []
    func record(_ proposal: WriteProposal) { proposals.append(proposal) }
}
