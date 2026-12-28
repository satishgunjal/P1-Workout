import Foundation
import SwiftData

/// `change_set_rir`, `edit_set` and `delete_set` on a set of a FINISHED workout: which workout a set belongs to, the
/// date its card names, and the only-set refusal. No token, no clock, no write — the confirm functions in
/// `ConfirmedAgentWrite` mint and write; this only reads.
///
/// WHY: a card that changes a finished workout must name that workout's date (`WriteProposal.finishedWorkoutDate`),
/// and a set card never deletes an exercise or a whole finished workout — only the red delete cards do
/// (`delete_workout_exercise`, `delete_workout`; docs/features/coach.md C22) — so the only set of a variation is refused
/// and the exercise delete named instead (docs/features/coach.md "Confirmation cards"; docs/features/history.md HI8).
enum AgentPastWorkoutSets {

    /// The set by its id and the workout it belongs to; nil when either no longer exists. No status check — each
    /// caller decides what an active or a finished workout means for it.
    static func setAndWorkout(_ target: SetTargetArgs,
                              in context: ModelContext) -> (set: WorkoutSet, session: WorkoutSession)? {
        guard let uuid = UUID(uuidString: target.setID),
              let set = (try? context.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.id == uuid })))?.first
        else { return nil }
        let sid = set.sessionID
        guard let session = (try? context.fetch(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.id == sid })))?.first else { return nil }
        return (set, session)
    }

    /// The set tools' PROPOSE-time target: the set and, when its workout is not active (it has finished), that
    /// workout's date label (`AgentPastWorkoutWords.dateLabel(for:)` — its stored-day line); nil for the active workout.
    /// nil when the set or its workout no longer exists.
    static func proposeTarget(_ target: SetTargetArgs,
                              in context: ModelContext) -> (set: WorkoutSet, finishedDate: String?)? {
        guard let found = setAndWorkout(target, in: context) else { return nil }
        guard found.session.status != "active" else { return (found.set, nil) }
        return (found.set, AgentPastWorkoutWords.dateLabel(for: found.session))
    }

    /// The card's summary: the tool's own summary, with "{date} — " before it for a finished workout's card.
    static func summary(_ finishedDate: String?, _ summary: String) -> String {
        guard let finishedDate else { return summary }
        return AgentPastWorkoutWords.datedSummary(dateLabel: finishedDate, summary: summary)
    }

    /// The only-set refusal for deleting `set` from a finished workout whose sets are `sessionSets` (any order): the
    /// line naming the set's label when no other set of its `variationKey` remains
    /// (`FinishedWorkoutEdit.deleteQuestion` answers `.exercise` or `.workout`); nil when another set remains.
    static func onlySetLine(for set: WorkoutSet, among sessionSets: [WorkoutSet]) -> String? {
        guard FinishedWorkoutEdit.deleteQuestion(for: set, in: sessionSets) != .set else { return nil }
        return AgentPastWorkoutWords.onlySetLine(
            label: AgentPastWorkoutWords.label(exerciseID: set.exerciseID, variationKey: set.variationKey))
    }

    /// `onlySetLine(for:among:)` over the set's workout as stored now. A failed fetch reads as no other set, so the
    /// delete is refused rather than allowed.
    static func onlySetLine(for set: WorkoutSet, in context: ModelContext) -> String? {
        let sid = set.sessionID
        let sessionSets = (try? context.fetch(FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.sessionID == sid }))) ?? []
        return onlySetLine(for: set, among: sessionSets)
    }
}
