import Foundation

/// A copy CONTINUATION turn never offers a card for a FINISHED workout. Pure — no context, no clock, no store.
///
/// WHY: on a continuation turn the user typed nothing, so a card that changes a finished workout there is never
/// something the user asked for. During a copy the model has the copy's SOURCE workout id in the conversation and
/// may aim a `log_set` (or a set tool) at it; such a dated card is outside the copy's safety net (never tied, never
/// corrected), so a quick Confirm would store a duplicate of the source's set in the past workout while the copy asks
/// for the same set again (review finding R4-1:F1, operator decision q2). A typed request still gets its dated card
/// (decision 7). See docs/features/agent-layer.md "Continuations and copy machinery".
enum AgentPastWorkoutCopyTurn {

    /// `proposals` without every card that carries `finishedWorkoutDate` (a dated `log_set`, `change_set_rir`,
    /// `edit_set` or `delete_set`); every other card kept, in order. Called only where a copy continuation's
    /// proposals are settled, BEFORE the one-per-turn cap, so a dropped card never takes the one write's place.
    static func droppingFinishedWorkoutCards(_ proposals: [WriteProposal]) -> [WriteProposal] {
        proposals.filter { $0.finishedWorkoutDate == nil }
    }
}
