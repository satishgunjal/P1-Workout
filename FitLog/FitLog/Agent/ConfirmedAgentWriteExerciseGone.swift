import Foundation

extension ConfirmedAgentWrite {
    /// Approved refusal line for a set card whose exercise is no longer in the library at the tap (a custom exercise
    /// deleted while the card waited) — DISPLAYED COPY, the rejected card's line (`WriteResolveError.unknownExercise`'s
    /// `confirmRejectionMessage`). What the model hears at propose for an unknown exercise is unchanged (`description`).
    static let exerciseGoneMessage = "That exercise no longer exists, so nothing was changed."
}
