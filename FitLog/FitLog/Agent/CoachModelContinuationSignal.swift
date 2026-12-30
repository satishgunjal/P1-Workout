import Foundation

/// The signal handed to the continuation after a confirmed card (Phase 5.3c, D3; feature "coach-cards-whole-request",
/// decision 11). TASK-SPECIFIC guidance (CLAUDE.md "AGENT GUIDANCE IS LAYERED"), so it rides the continuation only.
extension CoachModel {

    /// The outcome signal for a continuation after `proposal` was confirmed and saved. It names the action — the
    /// Swift-built verb and the card's summary, both already display copy — and tells Coach to propose ALL that the
    /// request still needs (in one card wherever a tool takes several items) or, when it is done, to write nothing at
    /// all — a follow-up with no text, no card and no Health ask shows nothing (`settle`). The loop places it
    /// as a SYSTEM message, never as user text; `beginRun` adds the cards note after it (`CoachModelCardsNote.swift`).
    /// The model reads the workout's state from the ACTIVE WORKOUT SESSION block, rebuilt from the store each turn, and
    /// what was tapped from the cards note. The same signal after every confirmed card (the one-card copy's included).
    func continuationSignal(forConfirmed proposal: WriteProposal) -> String {
        let verb = Self.confirmedVerb(for: proposal)
        return "CONTINUATION — there is no new user message. The user just tapped Confirm on a card and the app saved it:\n"
            + "\(verb): \(proposal.summary)\n"
            + "The user's request is earlier in this conversation. Check the current state in the ACTIVE WORKOUT SESSION "
            + "context and in the CARDS note below, then do exactly ONE of these: if the request still needs something that "
            + "no card shows as SAVED or WAITING, propose ALL of it now — in ONE card wherever a tool takes several items, "
            + "never one card for each item — never proposing again what a card shows as SAVED or WAITING, and never "
            + "starting a new workout while one is active; or, if the request is now fully done, write NOTHING: reply "
            + "with no text at all and propose nothing."
    }
}
