import Foundation
import SwiftData

// SIMULATOR-ONLY (data safety, 2026-10-04), like `CoachUITestState`: compiled out on a device and in Release.
#if DEBUG && targetEnvironment(simulator)
/// The delete cards' UI-test states (feature "coach-cards-whole-request", slice 5, `-uitestCoachDeleteWorkoutCard` and
/// `-uitestCoachDeleteExerciseCard`, each used WITH `-uitestSeedHistory`): their fixture answer and the card each seeds.
/// The card is recorded by the REAL `delete_workout` / `delete_workout_exercise` handler (with real arguments and a sink)
/// for a seeded FINISHED workout — never a literal summary. The test never taps Confirm. Nothing seeded → no card.
extension CoachUITestState {

    /// ⚠️ FIXTURE ONLY. The settled answer a delete card sits under. No figure, no unit.
    static let deleteCardAnswerDoNotCopy = "Here is what would be deleted — confirm below."

    /// The Flat barbell bench's key — the variation the exercise card deletes (S1 of `-uitestSeedHistory`).
    static let deleteExerciseCardVariationKey = "bench_press|angle=flat|equipment=barbell"

    /// The finished workouts in `context`, newest first (by start).
    private static func finishedWorkoutsNewestFirst(in context: ModelContext) -> [WorkoutSession] {
        (try? context.fetch(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "finished" },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]))) ?? []
    }

    /// The workout card `delete_workout` records for the NEWEST finished workout with two exercises or more — with
    /// `-uitestSeedHistory`, S2 (Squat and Deadlift); nil when there is none or the handler records no pending card.
    @MainActor
    static func deleteWorkoutCardProposal(in context: ModelContext) -> WriteProposal? {
        guard let workout = finishedWorkoutsNewestFirst(in: context).first(where: {
            Set(((try? AgentWorkoutDeleteFacts.read($0, in: context))?.sets ?? []).map(\.exerciseID)).count >= 2
        }) else { return nil }
        let sink = WriteProposalSink()
        _ = WriteToolExecutor(context: context, sink: sink).deleteWorkout(["sessionId": workout.id.uuidString])
        return sink.proposals.first { $0.state == .pending }
    }

    /// The exercise card `delete_workout_exercise` records for the Flat barbell bench of the NEWEST finished workout —
    /// with `-uitestSeedHistory`, S1, which also has the incline bench; nil when there is none or no pending card.
    @MainActor
    static func deleteExerciseCardProposal(in context: ModelContext) -> WriteProposal? {
        guard let workout = finishedWorkoutsNewestFirst(in: context).first else { return nil }
        let sink = WriteProposalSink()
        _ = WriteToolExecutor(context: context, sink: sink).deleteWorkoutExercise(
            ["sessionId": workout.id.uuidString, "variationKey": deleteExerciseCardVariationKey])
        return sink.proposals.first { $0.state == .pending }
    }
}
#endif
