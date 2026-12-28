import Foundation
import SwiftData

/// The delete cards' checks at the tap (feature "coach-cards-whole-request", decision 25; coach.md C22), run before the
/// mint in `ConfirmedAgentWrite.confirmDeleteWorkout` / `confirmDeleteWorkoutExercise`. It only reads: no token, no
/// write. WHY: a delete card deletes only what it showed — a workout that changed since the card was made is refused.
enum AgentWorkoutDeleteCheck {

    /// The answer: the workout, unchanged since the card was made, or the refusal line (nothing is deleted).
    enum Outcome {
        case unchanged(WorkoutSession)
        case refused(String)

        /// The refusal line; nil for an unchanged workout.
        var refusal: String? {
            if case .refused(let line) = self { return line }
            return nil
        }
    }

    /// In order: no workout with `sessionID` → the workout-gone line; the ids of its sets now are not EXACTLY `snapshot`
    /// (a set added or deleted since the card was made — also when an exercise became its only one) → the out-of-date
    /// line; otherwise the workout. Reads strictly: a fetch that fails THROWS (Confirm's generic catch — the toast, the
    /// card left pending), never reads as an unchanged workout.
    static func check(sessionID: String, snapshot: Set<UUID>, in context: ModelContext) throws -> Outcome {
        guard let uuid = UUID(uuidString: sessionID),
              let session = try context.fetch(FetchDescriptor<WorkoutSession>(
                predicate: #Predicate { $0.id == uuid })).first
        else { return .refused(ConfirmedAgentWrite.workoutGoneMessage) }
        let sid = session.id
        let now = try context.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.sessionID == sid }))
        guard Set(now.map(\.id)) == snapshot, now.count == snapshot.count else {
            return .refused(CoachModel.copyCardOutOfDateLine)
        }
        return .unchanged(session)
    }
}
