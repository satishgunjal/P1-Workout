import Foundation

/// The one home of the failure message's texts (docs/features/settings-export.md "Error surfacing", SE2): each names the
/// action that failed, and a screen and Coach's card for the same action pass the same constant to
/// `ErrorReporter.shared.report(_:)`. Coach's cards choose theirs in `CoachModel.failureText(for:)`.
/// `nonisolated`: `String` constants only, like `AppName`.
nonisolated enum FailureText {
    static let setSave = "Couldn't save the set — please try again"
    static let setDelete = "Couldn't delete the set — please try again"
    static let rirSave = "Couldn't save the RIR — please try again"
    static let noteSave = "Couldn't save the note — please try again"
    static let recordingSave = "Couldn't save the recording — please try again"
    static let recordingStart = "Couldn't start the recording — please try again"
    static let workoutStart = "Couldn't start the workout — please try again"
    static let workoutSave = "Couldn't save the workout — please try again"
    static let workoutDiscard = "Couldn't discard the workout — please try again"
    static let workoutDelete = "Couldn't delete the workout — please try again"
    static let exerciseDelete = "Couldn't delete the exercise — please try again"
    static let exerciseSave = "Couldn't save the exercise — please try again"
    static let routineSave = "Couldn't save the routine — please try again"
    static let routineDelete = "Couldn't delete the routine — please try again"
    static let weighInSave = "Couldn't save the weigh-in — please try again"
    static let weighInDelete = "Couldn't delete the weigh-in — please try again"
    static let memorySave = "Couldn't save the memory — please try again"
    static let memoryDelete = "Couldn't delete the memory — please try again"
    static let ratingSave = "Couldn't save your rating — please try again"
    static let coachDataDelete = "Couldn't delete the Coach data — please try again"

    /// Every text, in the order above.
    static let all: [String] = [
        setSave, setDelete, rirSave, noteSave, recordingSave, recordingStart,
        workoutStart, workoutSave, workoutDiscard, workoutDelete,
        exerciseDelete, exerciseSave, routineSave, routineDelete,
        weighInSave, weighInDelete, memorySave, memoryDelete, ratingSave, coachDataDelete,
    ]
}
