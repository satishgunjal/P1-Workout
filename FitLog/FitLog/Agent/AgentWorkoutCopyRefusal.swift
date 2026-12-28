import Foundation

/// The USER-FACING lines a one-card copy is refused with — displayed copy (CLAUDE.md LOCKED: tool results are
/// displayed copy). Character for character as the feature "Coach — copy a workout in one card" gives them.
enum AgentWorkoutCopyRefusal {
    /// The id is not a UUID or names no workout.
    static let sourceGone = "That workout no longer exists, so nothing was copied."
    /// The workout is not finished.
    static let notFinished = "Only a finished workout can be copied."
    /// The workout has no set.
    static let noSets = "That workout has no sets to copy."
    /// A changed or left-out set id is not a UUID or no source set has it.
    static let setNotInWorkout = "That set isn't in the workout you're copying, so nothing was copied."
    /// A kg load was asked for a stack or band set.
    static let noKilogramLoad = "This set has no kilogram load; I can't set a weight on it here."
    /// No COPIED or CHANGED row would remain.
    static let nothingLeft = "Nothing would be left to copy."
    /// The duration given (or the source's, for "same as source") is outside 1...600 minutes.
    static let durationRange = "The duration must be from 1 to 600 minutes."
}
