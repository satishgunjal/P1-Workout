import Foundation

/// THE CARDS NOTE (agent-layer.md A50; coach.md "Continuations as the user sees them"): what the user did with every
/// confirmation card Coach can still see. A confirmation comes after Coach's turn has ended, so without this Coach
/// never learns of it — on device it offered the same write twice.
///
/// PURE: no store, no clock, no write. Built fresh on every turn from the cards the app holds in memory (`CoachModel.
/// thread`), handed to the loop as ONE system message (`CoachModelCardsNote.swift`), never stored and never shown. It
/// is not a past tool result (A13): the app writes it, now, from what it holds.
///
/// MODEL-FACING, never displayed: its words are instructions to the model, not copy the user reads.
enum CoachCardsNote {

    /// The line a card whose set was gone at the tap shows (`CoachView`'s gone line), word for word: a `.gone` card
    /// carries no line of its own, so the note restates the one the user saw.
    static let setGoneLine = "That set no longer exists — nothing was changed."

    /// The note's six head lines, word for word (feature "coach-cards-whole-request", decision 9).
    static let headLines: [String] = [
        "CARDS — written by the app just now, not by the user. Each card below was shown to the user in this conversation, with what the user did with it:",
        "WAITING = nothing is saved yet; the user must tap Confirm or Cancel on the card. A typed \"yes\" or \"ok\" is NOT a tap and saves nothing: tell the user to tap Confirm on the card, and do NOT call the tool again for it.",
        "SAVED = the user tapped Confirm and the app saved it. Never propose it again.",
        "CANCELLED = the user tapped Cancel; nothing was saved.",
        "REFUSED = the app refused it at the tap; nothing was saved. The line the user saw follows.",
        "OUT OF DATE = a newer card replaced it, or what it showed has changed; nothing was saved.",
    ]

    /// The note for the LAST `window` exchanges of `thread` (the loop's `historyExchangeLimit`, so the note covers
    /// the exchanges the model is sent), oldest first: every WRITE card of them, in thread order and then in the order
    /// the cards stand in their exchange. The Health data card and the memory card are not cards of this note. nil
    /// when those exchanges hold no write card — no note is sent; never an empty string.
    static func text(for thread: [CoachModel.Exchange], window: Int = 10) -> String? {
        var lines = headLines
        var count = 0
        for exchange in thread.suffix(max(window, 0)) {
            // THE LOST QUESTION: a turn that left a card but no answer text is not in the conversation history (the
            // visibility rule needs an answer), so the model would not see what the user asked for that card.
            let lostQuestion = exchange.answer.isEmpty && !exchange.userText.isEmpty
            for (index, proposal) in exchange.proposals.enumerated() {
                count += 1
                lines.append("")
                if lostQuestion && index == 0 {
                    lines.append("The user's message for this card was: \u{201C}\(exchange.userText)\u{201D}")
                }
                lines.append("Card \(count) — \(CoachCardTitle.title(for: proposal)) — \(stateWord(for: proposal.state))")
                lines.append(proposal.summary)
            }
        }
        return count == 0 ? nil : lines.joined(separator: "\n")
    }

    /// A card's state as the note names it. A refusal with the out-of-date line is OUT OF DATE, not REFUSED.
    static func stateWord(for state: WriteProposal.State) -> String {
        switch state {
        case .pending:   return "WAITING"
        case .confirmed: return "SAVED"
        case .cancelled: return "CANCELLED"
        case .gone:      return "REFUSED: " + setGoneLine
        case .rejected(let line):
            return line == CoachModel.copyCardOutOfDateLine ? "OUT OF DATE" : "REFUSED: " + line
        }
    }
}
