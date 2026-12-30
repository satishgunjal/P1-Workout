import Foundation

/// The ONE place a confirmation card's title comes from (docs/features/coach.md "Confirmation cards", "Titles"): a
/// pure function of the proposal, read by `CoachView` (the pending and the cancelled card) and by the older-identical-
/// card rule (`CoachModelOlderIdenticalCards.swift`), so the screen and the rule can never disagree on a title.
/// DISPLAYED COPY — each title is the approved wording, character for character.
enum CoachCardTitle {
    /// The title of `proposal`'s card, keyed off its write kind — a log is an append ("Log this set?"), an
    /// existing-set RIR change reads as an update ("Update this set's RIR?").
    static func title(for proposal: WriteProposal) -> String {
        switch proposal.command {
        case .logSet:                     return "Log this set?"
        case .logSets:                    return "Log these sets?"
        case .updateSetRIR:               return "Update this set's RIR?"
        case .updateSet:                  return "Update this set?"
        case .deleteSet:                  return "Delete this set?"
        case .startSession:               return "Start a workout?"
        case .finishSession:              return "Finish this workout?"
        case .deleteSession:
            // One command, two cards: the workout delete card (a FINISHED workout, `delete_workout`) by its payload;
            // every other — the discard of the workout in progress — keeps its title.
            if case .deleteWorkout = proposal.payload { return "Delete this workout?" }
            return "Discard this workout?"
        case .deleteVariation:            return "Delete this exercise from the workout?"
        case .insertNote, .updateNoteText: return "Save this note?"
        case .deleteNote:                 return "Clear this note?"
        case .logBodyweight:              return "Log this weigh-in?"
        case .deleteBodyweightEntries:    return "Delete this weigh-in?"   // `delete_weigh_in`, one weigh-in per card
        case .createRoutine:              return "Create this routine?"
        case .renameRoutine:              return "Rename this routine?"
        case .deleteRoutine:              return "Delete this routine?"
        case .reorderRoutines:            return "Reorder routines?"
        case .addRoutineEntry:            return "Add this exercise?"
        case .removeRoutineEntry:         return "Remove this exercise?"
        case .reorderRoutineEntries:      return "Reorder entries?"
        case .createRoutineWithEntries:   return "Create this routine?"
        case .addRoutineEntries:          return "Add these exercises?"
        case .createCustomExercise:       return "Create this exercise?"
        case .renameCustomExercise:       return "Rename this exercise?"
        case .setCustomExerciseDefaults:  return "Update exercise defaults?"
        case .setCustomExerciseDimensions: return "Change these variations?"
        case .setCustomExerciseLoadKind:  return "Change the load type?"
        case .deleteCustomExercise:       return "Delete this exercise?"
        case .archiveCustomExercise:      return "Archive this exercise?"
        case .unarchiveCustomExercise:    return "Unarchive this exercise?"
        case .copyWorkout:                return "Copy this workout?"
        // No card is ever made for these (no Coach write tool names them, or they are blocked); they keep the
        // fallback title the view always gave them.
        case .setRoutineWeekdays, .addMemory, .updateMemory, .deleteMemory,
             .disableAppLock, .restoreReplaceBackup, .eraseCoachData,
             .restorePreRestoreSnapshot, .raiseSpendCap:
            return "Log this set?"
        }
    }
}
