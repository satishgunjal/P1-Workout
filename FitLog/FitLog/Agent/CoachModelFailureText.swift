import Foundation

extension CoachModel {
    /// The failure message of a CARD whose confirmed write threw: the `FailureText` constant that names the card's own
    /// action, the same one the screens use for it. The payload decides, not the command — a workout delete card shares
    /// the command `deleteSession` with a discard. Exhaustive on purpose (no `default`): a new card kind must choose its
    /// text here.
    static func failureText(for payload: WriteProposal.Payload) -> String {
        switch payload {
        case .logSet, .logSets, .editSet: return FailureText.setSave
        case .deleteSet:                  return FailureText.setDelete
        case .setRIR:                     return FailureText.rirSave
        case .startSession:               return FailureText.workoutStart
        case .finishSession, .copyWorkout: return FailureText.workoutSave
        case .discardSession:             return FailureText.workoutDiscard
        case .deleteWorkout:              return FailureText.workoutDelete
        case .deleteWorkoutExercise, .deleteCustomExercise: return FailureText.exerciseDelete
        case .createCustomExercise, .renameCustomExercise, .setCustomExerciseDefaults, .setCustomExerciseDimensions,
             .setCustomExerciseLoadKind, .archiveCustomExercise, .unarchiveCustomExercise:
            return FailureText.exerciseSave
        case .createRoutine, .renameRoutine, .reorderRoutines, .addEntry, .removeEntry, .reorderEntries,
             .createRoutineWithEntries, .addRoutineEntries:
            return FailureText.routineSave
        case .deleteRoutine:              return FailureText.routineDelete
        case .writeExerciseNote:          return FailureText.noteSave
        case .logBodyweight:              return FailureText.weighInSave
        case .deleteWeighIn:              return FailureText.weighInDelete
        }
    }
}
