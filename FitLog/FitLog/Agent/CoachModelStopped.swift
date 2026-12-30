import Foundation

/// Coach's screen for a stopped answer (`docs/features/coach.md` "The screen: states, streaming and markdown").
///
/// **THE EMPTY STOP.** A turn that ran and ended `degraded` with nothing to show — no answer text, no card, no ask for
/// Health access. `settle` gives it its own line (`emptyStopLine`) instead of the partial-answer line, puts a typed
/// question back into a blank field with a second line (`emptyStopQuestionBackLine`) only when it did, leaves it out of
/// the thread, and sets `settledAsEmptyStop` so `CoachView` keeps the keyboard down. A stop with something to show
/// keeps "Stopped before finishing — this is the partial answer." (`partialAnswerLine`) and joins the thread as before.
///
/// **THE USER'S STOP.** A turn the user stopped ends `cancelled`; `settle` takes its line from `stoppedTurnLine`, called
/// BEFORE the phase is set. A typed turn that left no text, no card and no Health ask gets its question back — only into
/// a blank field, never over text typed since send — with `stoppedQuestionBackLine`, or `stoppedLine` when newer text
/// kept it out; it does not join the thread. A stop that left text keeps `partialAnswerLine`; one that left only a card
/// or a Health ask, and a follow-up the app started that left nothing, show no line. No second line, no debug line;
/// `CoachView` keeps the keyboard down after every stop.
///
/// **THE DEBUG LINE** (`stopCauseDebugLine`, DEBUG builds only): which limit stopped the turn just settled, from
/// `stopCause`. Fixed literals, not built from the constants; a Release build holds neither the texts nor the view.
extension CoachModel {

    /// The empty stop's line. DISPLAYED COPY.
    static let emptyStopLine = "Coach stopped before it could answer."
    /// The empty stop's second line, shown only when the question was put back. DISPLAYED COPY.
    static let emptyStopQuestionBackLine = "Your question is back in the box — try asking for less at once."

    /// Whether a `degraded` turn left nothing to show: no answer text, no settled card and no ask for Health access.
    static func isEmptyStop(_ turn: AgentTurn, proposals: [WriteProposal], askedForHealth: Bool) -> Bool {
        turn.responseText.isEmpty && proposals.isEmpty && !askedForHealth
    }

    /// The line of a stop with something to show: a `degraded` turn's, and a stopped turn's that left text. DISPLAYED COPY.
    static let partialAnswerLine = "Stopped before finishing — this is the partial answer."
    /// The user's stop of a typed turn that left nothing, its question put back. DISPLAYED COPY.
    static let stoppedQuestionBackLine = "Stopped — your question is back in the box."
    /// The user's stop of a typed turn that left nothing, newer text in the field kept. DISPLAYED COPY.
    static let stoppedLine = "Stopped."

    /// The line for a turn the user stopped (`cancelled`), or nil for none. Puts a typed question that left nothing to
    /// show back into a blank field (`restoreQuestionIfInputEmpty`) — so `settle` calls it before it sets the phase.
    func stoppedTurnLine(_ turn: AgentTurn, proposals: [WriteProposal], askedForHealth: Bool) -> String? {
        guard Self.isEmptyStop(turn, proposals: proposals, askedForHealth: askedForHealth) else {
            return turn.responseText.isEmpty ? nil : Self.partialAnswerLine   // a card or a Health ask alone: no line
        }
        guard !turn.userText.isEmpty else { return nil }   // a follow-up the app started: nothing to put back
        return restoreQuestionIfInputEmpty(turn.userText) ? Self.stoppedQuestionBackLine : Self.stoppedLine
    }

    #if DEBUG
    /// The debug-build line naming which limit stopped the turn just settled, or nil when no cause is held.
    var stopCauseDebugLine: String? {
        switch stopCause {
        case .steps?:       return "Debug: stopped by the step limit (10)."
        case .budget?:      return "Debug: stopped by the token budget (300,000)."
        case .replyLength?: return "Debug: stopped by the reply length limit (16,000)."
        case nil:           return nil
        }
    }
    #endif
}
