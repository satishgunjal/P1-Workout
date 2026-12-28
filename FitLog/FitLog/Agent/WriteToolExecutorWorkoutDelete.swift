import Foundation
import SwiftData

/// The delete cards' tools, `delete_workout` and `delete_workout_exercise` (feature "coach-cards-whole-request",
/// decisions 22–23; docs/features/coach.md C22). Their descriptors and dispatch lines stay in the single tool list in
/// `WriteToolExecutor.swift`. A write tool never writes: it records ONE proposal on the turn's sink and answers the
/// model; nothing is deleted at propose. The card's facts and words are `AgentWorkoutDeleteFacts` and
/// `AgentWorkoutDeleteWords`; Confirm's checks are `AgentWorkoutDeleteCheck`.
extension WriteToolExecutor {

    /// The answer for the workout in progress — DISPLAYED COPY (the model may relay it).
    static let deleteWorkoutInProgressMessage =
        "That workout is still in progress. Coach can discard it, or delete its sets one at a time."
    /// The answer for a key no set of that workout has — DISPLAYED COPY.
    static let deleteExerciseNotInWorkoutMessage = "That exercise isn't in that workout, so nothing was changed."
    /// The model-facing `error` message when the workout's sets or notes cannot be read at propose (no card is recorded).
    static let deleteWorkoutUnreadableMessage = "The app could not read that workout, so no card was shown. Try again."
    /// The `note` beside the workout card `delete_workout_exercise` records for a workout's only exercise.
    static let deleteExerciseOnlyExerciseNote =
        "This is that workout's only exercise, so the card deletes the whole workout."

    /// delete_workout (decision 22). In order, NO card recorded for any answer but the last: a missing or empty
    /// `sessionId` → `error`; no workout with that id → `unavailable` with the workout-gone line; the workout in progress
    /// → `unavailable` with the in-progress line; the workout's sets or notes unreadable (`AgentWorkoutDeleteFacts.read`
    /// throws) → `error`; otherwise ONE pending workout card and `awaiting_confirmation`.
    func deleteWorkout(_ args: [String: Any]) -> String {
        guard let sessionID = args["sessionId"] as? String, !sessionID.isEmpty else {
            return Self.json(["status": "error", "message": "delete_workout needs sessionId"])
        }
        switch finishedWorkoutToDelete(sessionID) {
        case .refused(let result):
            return result
        case .found(let session):
            // Read strictly: a failed read gives NO card, never one whose words could leave out notes or recordings.
            let facts: AgentWorkoutDeleteFacts
            do { facts = try AgentWorkoutDeleteFacts.read(session, in: context) } catch {
                return Self.json(["status": "error", "message": Self.deleteWorkoutUnreadableMessage])
            }
            let card = facts.workoutCard()
            sink.record(card)
            return Self.json(["status": "awaiting_confirmation", "summary": card.summary])
        }
    }

    /// delete_workout_exercise (decision 23). The key is matched EXACTLY against the stored `variationKey` of the
    /// workout's sets — never by exercise id. In order, NO card recorded for any refusal: a missing parameter → `error`;
    /// no such workout → the workout-gone line; in progress → the in-progress line; no set with that key →
    /// `unavailable` with the not-in-that-workout line; EVERY set with that key → exactly `delete_workout`'s card for
    /// that workout, and `awaiting_confirmation` with its `note`; otherwise ONE pending exercise card. The facts are read
    /// before the key is matched; an unreadable workout → `error`, no card (as `delete_workout`).
    func deleteWorkoutExercise(_ args: [String: Any]) -> String {
        guard let sessionID = args["sessionId"] as? String, !sessionID.isEmpty,
              let variationKey = args["variationKey"] as? String, !variationKey.isEmpty
        else { return Self.json(["status": "error", "message": "delete_workout_exercise needs sessionId and variationKey"]) }
        let session: WorkoutSession
        switch finishedWorkoutToDelete(sessionID) {
        case .refused(let result): return result
        case .found(let found):    session = found
        }
        // Read strictly: a failed read gives NO card, never one whose words could leave out notes or recordings.
        let facts: AgentWorkoutDeleteFacts
        do { facts = try AgentWorkoutDeleteFacts.read(session, in: context) } catch {
            return Self.json(["status": "error", "message": Self.deleteWorkoutUnreadableMessage])
        }
        if facts.isOnlyVariation(variationKey) {
            let card = facts.workoutCard()
            sink.record(card)
            return Self.json(["status": "awaiting_confirmation", "summary": card.summary,
                              "note": Self.deleteExerciseOnlyExerciseNote])
        }
        guard let card = facts.exerciseCard(variationKey: variationKey) else {
            return Self.json(["status": "unavailable", "message": Self.deleteExerciseNotInWorkoutMessage])
        }
        sink.record(card)
        return Self.json(["status": "awaiting_confirmation", "summary": card.summary])
    }
}

/// The delete tools' PROPOSE-time workout: found and finished, or the tool result to return (NO card).
private enum WorkoutToDelete {
    case found(WorkoutSession)
    case refused(String)
}

private extension WriteToolExecutor {
    /// No workout with `sessionID` → `unavailable` with the workout-gone line; the workout in progress → `unavailable`
    /// with the in-progress line; otherwise the finished workout.
    func finishedWorkoutToDelete(_ sessionID: String) -> WorkoutToDelete {
        guard let session = ConfirmedAgentWrite.resolveSession(SessionTargetArgs(sessionID: sessionID), in: context) else {
            return .refused(Self.json(["status": "unavailable", "message": ConfirmedAgentWrite.workoutGoneMessage]))
        }
        guard session.status != "active" else {
            return .refused(Self.json(["status": "unavailable", "message": Self.deleteWorkoutInProgressMessage]))
        }
        return .found(session)
    }
}
