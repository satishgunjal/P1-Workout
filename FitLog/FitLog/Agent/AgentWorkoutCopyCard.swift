import Foundation

/// The payload of a one-card copy's confirmation card (feature "Coach — copy a workout in one card", slice 4): the
/// plan the card shows and the moment the card was made. `copy_workout` makes it (`AgentWorkoutCopyTool`); Confirm
/// (`ConfirmedAgentWrite.confirmCopyWorkout`) saves exactly this plan — it never reads the source workout again — and
/// refuses a card made on another local day. Pure value.
struct AgentWorkoutCopyCard: Equatable {
    let plan: AgentWorkoutCopyPlan
    /// When `copy_workout` made the card; its local day is the day the copy is "for today".
    let madeAt: Date

    /// True when every row to save still names an exercise in the library (`ExerciseCatalog.exercise(id:)` — built-in
    /// and custom, archived included) and a key `VariationKeyValidator` still accepts. Confirm check (c): false → the
    /// card is out of date and nothing is written.
    var rowsToSaveAreStillValid: Bool {
        plan.rowsToSave.allSatisfy { row in
            guard let exercise = ExerciseCatalog.exercise(id: row.exerciseID) else { return false }
            if case .refused = VariationKeyValidator.validate(row.variationKey, for: exercise) { return false }
            return true
        }
    }
}

/// What `ConfirmedAgentWrite.confirmCopyWorkout` did: stored the copy, or refused it with a USER-FACING line (the
/// out-of-date line or the already-active line) — nothing written.
enum AgentWorkoutCopyConfirmOutcome: Equatable {
    case copied
    case refused(String)
}
