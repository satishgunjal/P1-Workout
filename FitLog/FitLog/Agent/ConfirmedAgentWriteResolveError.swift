import Foundation

// The set writes' re-resolution error, moved word for word out of `ConfirmedAgentWrite.swift`.

/// Re-resolution failure — names WHAT was missing, never a force-unwrap or crash.
enum WriteResolveError: Error, CustomStringConvertible {
    case sessionNotFound(String)
    /// The target workout exists but is not ACTIVE (it has finished). A set write targets only the active workout.
    case sessionNotActive(String)
    case unknownExercise(String)
    /// The variationKey was refused by `VariationKeyValidator` (Issue 1, step 1); carries its displayed-copy reason.
    case invalidVariation(String)
    /// A finished workout's `delete_set` card whose set is now the only set of its variation (the other was deleted
    /// while the card waited); carries the approved only-set line (`AgentPastWorkoutSets.onlySetLine`).
    case onlySetOfVariation(String)
    /// A finished workout's `log_set` card whose variation has no set left in that workout (every one was deleted
    /// while the card waited); carries the approved add line (`AgentPastWorkoutWords.notInWorkoutLine`).
    case variationNotInWorkout(String)

    /// What the MODEL hears at propose time (an `unavailable` tool result). DISPLAYED COPY where the model may relay
    /// it: `sessionNotActive` is the approved finished-workout line.
    var description: String {
        switch self {
        case .sessionNotFound(let id): return "no workout session with id '\(id)'"
        case .sessionNotActive: return ConfirmedAgentWrite.workoutFinishedMessage
        case .unknownExercise(let id): return "unknown exercise '\(id)'"
        case .invalidVariation(let message), .onlySetOfVariation(let message), .variationNotInWorkout(let message):
            return message
        }
    }

    /// The rejected-card text when this error is thrown at CONFIRM (before any write) — so the card resolves to
    /// `.rejected` instead of staying pending behind a generic "Couldn't save" toast whose retry cannot succeed.
    /// Every case has its approved line; `unknownExercise` (the exercise left the library) is `exerciseGoneMessage`.
    var confirmRejectionMessage: String? {
        switch self {
        case .sessionNotFound: return ConfirmedAgentWrite.workoutGoneMessage
        case .sessionNotActive: return ConfirmedAgentWrite.workoutFinishedMessage
        case .invalidVariation(let message), .onlySetOfVariation(let message), .variationNotInWorkout(let message):
            return message
        case .unknownExercise: return ConfirmedAgentWrite.exerciseGoneMessage
        }
    }
}
