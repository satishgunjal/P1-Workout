import Foundation
import SwiftData

/// The new workout and its sets a one-card copy stores — not inserted, not saved.
struct AgentWorkoutCopyObjects {
    let session: WorkoutSession
    let sets: [WorkoutSet]
}

/// Builds the objects of a one-card copy from its plan (feature "Coach — copy a workout in one card", slice 3), for
/// `WriteCommandExecutor.copyWorkout` to store. PURE apart from READING the latest weigh-in: it inserts and saves
/// nothing. `ConfirmedAgentWrite.confirmCopyWorkout` calls it at Confirm.
enum AgentWorkoutCopyBuilder {

    /// A new FINISHED workout that ended at `now` and lasted `plan.durationMinutes`, on the local day of NOW (also when
    /// it started the day before), with the plan's note and the latest weigh-in (never the source's body weight); and
    /// one new set per row of `plan.rowsToSave`, in plan order, `orderIndex` counting from 1, logged at `now`. LEFT OUT
    /// and NOT COPIED rows make nothing.
    static func build(plan: AgentWorkoutCopyPlan, now: Date, in context: ModelContext) -> AgentWorkoutCopyObjects {
        let session = WorkoutSession(
            startedAt: now.addingTimeInterval(-Double(plan.durationMinutes) * 60), finishedAt: now,
            dayKey: DateFormatter.localDayKey(from: now), status: "finished", lastInteractionAt: now,
            note: plan.note, bodyweightKg: SessionFactory.mostRecentBodyweightKg(in: context))
        let sets = plan.rowsToSave.enumerated().map { offset, row in
            WorkoutSet(
                sessionID: session.id, exerciseID: row.exerciseID, variationKey: row.variationKey,
                attributes: VariationFormatting.attributes(exerciseID: row.exerciseID, variationKey: row.variationKey),
                externalLoadKg: row.values.externalLoadKg, reps: row.values.reps, rir: row.values.rir,
                orderIndex: offset + 1, setKind: row.values.setKind, loggedAt: now,
                loadMode: row.values.loadMode, stackPosition: row.values.stackPosition,
                bandLabel: row.values.bandLabel)
        }
        return AgentWorkoutCopyObjects(session: session, sets: sets)
    }
}
