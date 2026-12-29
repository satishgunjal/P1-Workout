import Foundation

/// Coach's screen for a stopped answer (`docs/features/coach.md` "The screen: states, streaming and markdown").
///
/// **THE EMPTY STOP.** A turn that ran and ended `degraded` with nothing to show — no answer text, no card, no ask for
/// Health access. `settle` gives it its own line (`emptyStopLine`) instead of the partial-answer line, puts a typed
/// question back into a blank field with a second line (`emptyStopQuestionBackLine`) only when it did, leaves it out of
/// the thread, and sets `settledAsEmptyStop` so `CoachView` keeps the keyboard down. A stop with something to show
/// keeps "Stopped before finishing — this is the partial answer." and joins the thread as before.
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
