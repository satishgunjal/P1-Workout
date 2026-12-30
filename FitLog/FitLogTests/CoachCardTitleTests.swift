import XCTest
import SwiftData
@testable import FitLog

/// Feature "coach-cards-whole-request", slice 1 — THE TITLES (P6, string-level). `CoachCardTitle.title(for:)` gives, for
/// each card kind that existed before the feature, exactly the title the card always had — each kind built as a
/// `WriteProposal` with its command AND the payload case production records for it. The copy card is made by the REAL
/// tool (`copy_workout` through `WriteToolExecutor`) from a seeded finished workout. NO network.
@MainActor
final class CoachCardTitleTests: XCTestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// A real one-card copy card: a finished workout of 2026-12-21 with one bench set, copied for 30 minutes, no note.
    private func copyCard() async throws -> WriteProposal {
        let ctx = try makeContext()
        let start = Date(timeIntervalSince1970: 1_797_876_000)
        let end = start.addingTimeInterval(1800)
        let session = WorkoutSession(startedAt: start, finishedAt: end, dayKey: "2026-12-21", status: "finished",
                                     lastInteractionAt: end)
        ctx.insert(session)
        ctx.insert(WorkoutSet(sessionID: session.id, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell", externalLoadKg: 60, reps: 5,
                              rir: nil, orderIndex: 0, setKind: "working", loggedAt: start.addingTimeInterval(60),
                              loadMode: "external"))
        try ctx.save()
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))
        let args: [String: Any] = ["sourceSessionId": session.id.uuidString, "durationMinutes": 30, "noteMode": "none"]
        let out = try await exec.execute(name: "copy_workout", argumentsJSON: String(
            decoding: try JSONSerialization.data(withJSONObject: args), as: UTF8.self))
        return try XCTUnwrap(sink.proposals.first, "the real tool offered a copy card — got \(out)")
    }

    /// P6 — every card kind that exists today has exactly today's title (the weigh-in delete card, "Delete this weigh-in?",
    /// among them since feature "coach-figures-from-the-app", slice 8). PLANT: one title that differs by a character,
    /// or two swapped → RED (the message names the command).
    func testTitle_everyExistingCardKind_isTodaysTitle() async throws {
        let id = UUID().uuidString
        let set = SetTargetArgs(setID: id)
        let session = SessionTargetArgs(sessionID: id)
        let note = NoteWriteArgs(sessionID: id, exerciseID: "bench_press",
                                 variationKey: "bench_press|angle=flat|equipment=barbell", text: "Felt strong")
        let clear = NoteWriteArgs(sessionID: id, exerciseID: "bench_press",
                                  variationKey: "bench_press|angle=flat|equipment=barbell", text: "")
        let custom = CustomExerciseTargetArgs(exerciseID: "custom_title_test")
        let copy = try await copyCard()
        XCTAssertEqual(copy.command, .copyWorkout, "sanity: the copy card's command")

        let table: [(WriteCommand, WriteProposal.Payload, String)] = [
            (.logSet, .logSet(LogSetArgs(sessionID: id, exerciseID: "bench_press",
                                         variationKey: "bench_press|angle=flat|equipment=barbell", reps: 5, rir: nil,
                                         setKind: "working", loadKg: 60)), "Log this set?"),
            (.updateSetRIR, .setRIR(SetRIRArgs(target: set, rir: 1)), "Update this set's RIR?"),
            (.updateSet, .editSet(SetEditArgs(target: set, loadKg: 62.5, reps: nil, setKind: nil, loadMode: nil)),
             "Update this set?"),
            (.deleteSet, .deleteSet(set), "Delete this set?"),
            (.startSession, .startSession(StartSessionArgs()), "Start a workout?"),
            (.finishSession, .finishSession(session), "Finish this workout?"),
            (.deleteSession, .discardSession(session), "Discard this workout?"),
            (.insertNote, .writeExerciseNote(note), "Save this note?"),
            (.updateNoteText, .writeExerciseNote(note), "Save this note?"),
            (.deleteNote, .writeExerciseNote(clear), "Clear this note?"),
            (.logBodyweight, .logBodyweight(LogBodyweightArgs(weightKg: 80)), "Log this weigh-in?"),
            (.deleteBodyweightEntries, .deleteWeighIn(DeleteWeighInArgs(entryID: id, confirmedLine: "line")),
             "Delete this weigh-in?"),
            (.createRoutine, .createRoutine(CreateRoutineArgs(name: "Push Day")), "Create this routine?"),
            (.renameRoutine, .renameRoutine(RenameRoutineArgs(routineID: id, newName: "Pull Day")),
             "Rename this routine?"),
            (.deleteRoutine, .deleteRoutine(RoutineTargetArgs(routineID: id)), "Delete this routine?"),
            (.reorderRoutines, .reorderRoutines(ReorderRoutinesArgs(orderedRoutineIDs: [id])), "Reorder routines?"),
            (.addRoutineEntry, .addEntry(AddEntryArgs(routineID: id, exerciseID: "dip", attributes: [:])),
             "Add this exercise?"),
            (.removeRoutineEntry, .removeEntry(RemoveEntryArgs(routineID: id, entryID: id)), "Remove this exercise?"),
            (.reorderRoutineEntries, .reorderEntries(ReorderEntriesArgs(routineID: id, orderedEntryIDs: [id])),
             "Reorder entries?"),
            (.createCustomExercise, .createCustomExercise(CreateCustomExerciseArgs(
                name: "Cable Row", loadKind: "stack", dimensions: [], increment: nil, restSeconds: nil,
                displayUnit: "kg")), "Create this exercise?"),
            (.renameCustomExercise, .renameCustomExercise(RenameCustomExerciseArgs(exerciseID: custom.exerciseID,
                                                                                   newName: "Seated Row")),
             "Rename this exercise?"),
            (.setCustomExerciseDefaults, .setCustomExerciseDefaults(SetCustomExerciseDefaultsArgs(
                exerciseID: custom.exerciseID, increment: 5, restSeconds: 90, displayUnit: "kg")),
             "Update exercise defaults?"),
            (.setCustomExerciseDimensions, .setCustomExerciseDimensions(SetCustomExerciseDimensionsArgs(
                exerciseID: custom.exerciseID, dimensions: [])), "Change these variations?"),
            (.setCustomExerciseLoadKind, .setCustomExerciseLoadKind(SetCustomExerciseLoadKindArgs(
                exerciseID: custom.exerciseID, loadKind: "band")), "Change the load type?"),
            (.deleteCustomExercise, .deleteCustomExercise(custom), "Delete this exercise?"),
            (.archiveCustomExercise, .archiveCustomExercise(custom), "Archive this exercise?"),
            (.unarchiveCustomExercise, .unarchiveCustomExercise(custom), "Unarchive this exercise?"),
            (.copyWorkout, copy.payload, "Copy this workout?"),
        ]
        XCTAssertEqual(table.count, 28, "every card kind is in the table")

        for (command, payload, expected) in table {
            let proposal = WriteProposal(command: command, payload: payload, summary: "summary")
            XCTAssertEqual(CoachCardTitle.title(for: proposal), expected, "the title of \(command.rawValue)")
        }
    }
}
