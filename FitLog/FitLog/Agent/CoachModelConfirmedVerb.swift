import Foundation

extension CoachModel {
    /// The past-tense confirmed-line verb for a write command (Slice 3b-1b).
    static func confirmedVerb(for command: WriteCommand) -> String {
        switch command {
        case .deleteSet:               return "Deleted"
        case .logSets:                 return "Logged"
        case .updateSet, .updateSetRIR: return "Updated"
        case .startSession:            return "Started"
        case .finishSession:           return "Finished"
        case .copyWorkout:             return "Copied"
        case .deleteSession:           return "Discarded"
        case .insertNote, .updateNoteText: return "Saved"
        case .deleteNote:              return "Cleared"
        case .createRoutine:           return "Created"
        case .renameRoutine:           return "Renamed"
        case .deleteRoutine:           return "Deleted"
        case .reorderRoutines:         return "Reordered"
        case .addRoutineEntry:         return "Added"
        case .removeRoutineEntry:      return "Removed"
        case .reorderRoutineEntries:   return "Reordered"
        case .createRoutineWithEntries: return "Created"
        case .addRoutineEntries:       return "Added"
        case .createCustomExercise:    return "Created"
        case .renameCustomExercise:    return "Renamed"
        case .setCustomExerciseDefaults: return "Updated"
        case .setCustomExerciseDimensions, .setCustomExerciseLoadKind: return "Updated"
        case .deleteCustomExercise:    return "Deleted"
        case .archiveCustomExercise:   return "Archived"
        case .unarchiveCustomExercise: return "Unarchived"
        default:                       return "Logged"
        }
    }
}
