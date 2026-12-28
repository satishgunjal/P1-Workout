import Foundation

/// How long the copy lasts. `minutes(m)` is used as given when 1 ≤ m ≤ 600; `sameAsSource` takes the source's
/// whole minutes as `WorkoutRepository.durationMinutes(for:)` counts them. There is NO default: a request without
/// a duration gives the "ask" outcome.
enum AgentWorkoutCopyDuration: Equatable {
    case minutes(Int)
    case sameAsSource
}

/// What the copy's note is. `keep` takes the source's text note (trimmed); `replace` takes the given text
/// (trimmed); `noNote` saves the copy with no note. A `keep` with no source text, or a blank `replace`, gives the
/// "ask" outcome, as does no choice at all. (No case is named `none`: it would clash with `Optional.none`.)
enum AgentWorkoutCopyNoteChoice: Equatable {
    case keep
    case replace(String)
    case noNote
}

/// Everything the user asked for when copying one finished workout in one card: the changes (by source set id),
/// the sets left out (by source set id), the duration and the note choice. A nil duration or note means "not
/// given" — the planner asks, it never fills one in. Pure value; `copy_workout` builds it from its arguments.
struct AgentWorkoutCopyRequest: Equatable {
    var changes: [AgentWorkoutCopyChange] = []
    var leaveOut: [String] = []
    var duration: AgentWorkoutCopyDuration? = nil
    var note: AgentWorkoutCopyNoteChoice? = nil
}
