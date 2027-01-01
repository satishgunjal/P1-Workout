import XCTest
import SwiftData
@testable import FitLog

/// Feature "trust-fixes", slice 1 — A COACH CARD NAMES ITS ACTION (P3) and THE MEMORY CARD (P4).
/// `CoachModel.failureText(for:)` gives every payload kind the text of its own action, each text typed out here; a
/// failed Remember shows the memory's save text and leaves the offer up. Through `CoachModel` with a failing save, the
/// cards are checked in `AgentRoutineCardConfirmTests`, `AgentSetsCardConfirmTests`, `AgentWorkoutCopyConfirmTests` and
/// `AgentWeighInDeleteTests`. NO network.
@MainActor
final class CoachCardFailureTextTests: XCTestCase {

    private enum WriteFailure: Error { case forced }

    private struct UnusedProvider: LLMProvider {
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            XCTFail("the memory card must not reach the provider")
            throw LLMError.failure(AgentFailure(.unknown, detail: "unreachable"))
        }
    }

    // MARK: - P3 — every card kind

    /// P3 — all 31 payload kinds, each with invented args. PLANT: two kinds swapped, or a delete card answered with a
    /// save text → RED (the message names the kind).
    func testFailureText_everyPayloadKind_namesItsOwnAction() {
        let id = UUID().uuidString
        let benchKey = "bench_press|angle=flat|equipment=barbell"
        let set = SetTargetArgs(setID: id)
        let session = SessionTargetArgs(sessionID: id)
        let custom = CustomExerciseTargetArgs(exerciseID: "custom_failure_text_test")
        let logged = LogSetArgs(sessionID: id, exerciseID: "bench_press", variationKey: benchKey, reps: 5, rir: nil,
                                setKind: "working", loadKg: 60)
        let entry = AgentRoutineCardEntry(exerciseID: "dip", attributes: [:])
        let copy = AgentWorkoutCopyCard(
            plan: AgentWorkoutCopyPlan(sourceSessionID: UUID(), sourceDay: WorkoutDay(year: 2026, month: 12, day: 21),
                                       rows: [], durationMinutes: 30, note: nil),
            madeAt: Date(timeIntervalSince1970: 1_797_876_000))

        let table: [(String, WriteProposal.Payload, String)] = [
            // Sets
            ("logSet", .logSet(logged), "Couldn't save the set — please try again"),
            ("logSets", .logSets(LogSetsArgs(sessionID: id, sets: [logged, logged])),
             "Couldn't save the set — please try again"),
            ("editSet", .editSet(SetEditArgs(target: set, loadKg: 62.5, reps: nil, setKind: nil, loadMode: nil)),
             "Couldn't save the set — please try again"),
            ("deleteSet", .deleteSet(set), "Couldn't delete the set — please try again"),
            ("setRIR", .setRIR(SetRIRArgs(target: set, rir: 1)), "Couldn't save the RIR — please try again"),
            // Workouts
            ("startSession", .startSession(StartSessionArgs()), "Couldn't start the workout — please try again"),
            ("finishSession", .finishSession(session), "Couldn't save the workout — please try again"),
            ("copyWorkout", .copyWorkout(copy), "Couldn't save the workout — please try again"),
            ("discardSession", .discardSession(session), "Couldn't discard the workout — please try again"),
            ("deleteWorkout", .deleteWorkout(DeleteWorkoutArgs(sessionID: id, snapshot: [], confirmedLine: "line")),
             "Couldn't delete the workout — please try again"),
            // Exercises
            ("deleteWorkoutExercise", .deleteWorkoutExercise(DeleteWorkoutExerciseArgs(
                sessionID: id, variationKey: benchKey, snapshot: [], confirmedLine: "line")),
             "Couldn't delete the exercise — please try again"),
            ("deleteCustomExercise", .deleteCustomExercise(custom), "Couldn't delete the exercise — please try again"),
            ("createCustomExercise", .createCustomExercise(CreateCustomExerciseArgs(
                name: "Cable Row", loadKind: "stack", dimensions: [], increment: nil, restSeconds: nil,
                displayUnit: "kg")), "Couldn't save the exercise — please try again"),
            ("renameCustomExercise", .renameCustomExercise(RenameCustomExerciseArgs(
                exerciseID: custom.exerciseID, newName: "Seated Row")),
             "Couldn't save the exercise — please try again"),
            ("setCustomExerciseDefaults", .setCustomExerciseDefaults(SetCustomExerciseDefaultsArgs(
                exerciseID: custom.exerciseID, increment: 5, restSeconds: 90, displayUnit: "kg")),
             "Couldn't save the exercise — please try again"),
            ("setCustomExerciseDimensions", .setCustomExerciseDimensions(SetCustomExerciseDimensionsArgs(
                exerciseID: custom.exerciseID, dimensions: [])), "Couldn't save the exercise — please try again"),
            ("setCustomExerciseLoadKind", .setCustomExerciseLoadKind(SetCustomExerciseLoadKindArgs(
                exerciseID: custom.exerciseID, loadKind: "band")), "Couldn't save the exercise — please try again"),
            ("archiveCustomExercise", .archiveCustomExercise(custom), "Couldn't save the exercise — please try again"),
            ("unarchiveCustomExercise", .unarchiveCustomExercise(custom),
             "Couldn't save the exercise — please try again"),
            // Routines
            ("createRoutine", .createRoutine(CreateRoutineArgs(name: "Push Day")),
             "Couldn't save the routine — please try again"),
            ("renameRoutine", .renameRoutine(RenameRoutineArgs(routineID: id, newName: "Pull Day")),
             "Couldn't save the routine — please try again"),
            ("reorderRoutines", .reorderRoutines(ReorderRoutinesArgs(orderedRoutineIDs: [id])),
             "Couldn't save the routine — please try again"),
            ("addEntry", .addEntry(AddEntryArgs(routineID: id, exerciseID: "dip", attributes: [:])),
             "Couldn't save the routine — please try again"),
            ("removeEntry", .removeEntry(RemoveEntryArgs(routineID: id, entryID: id)),
             "Couldn't save the routine — please try again"),
            ("reorderEntries", .reorderEntries(ReorderEntriesArgs(routineID: id, orderedEntryIDs: [id])),
             "Couldn't save the routine — please try again"),
            ("createRoutineWithEntries", .createRoutineWithEntries(CreateRoutineWithEntriesArgs(
                name: "Push Day", entries: [entry])), "Couldn't save the routine — please try again"),
            ("addRoutineEntries", .addRoutineEntries(AddRoutineEntriesArgs(routineID: id, entries: [entry, entry])),
             "Couldn't save the routine — please try again"),
            ("deleteRoutine", .deleteRoutine(RoutineTargetArgs(routineID: id)),
             "Couldn't delete the routine — please try again"),
            // A note, and the weigh-ins
            ("writeExerciseNote", .writeExerciseNote(NoteWriteArgs(
                sessionID: id, exerciseID: "bench_press", variationKey: benchKey, text: "Felt strong")),
             "Couldn't save the note — please try again"),
            ("logBodyweight", .logBodyweight(LogBodyweightArgs(weightKg: 80)),
             "Couldn't save the weigh-in — please try again"),
            ("deleteWeighIn", .deleteWeighIn(DeleteWeighInArgs(entryID: id, confirmedLine: "line")),
             "Couldn't delete the weigh-in — please try again"),
        ]

        // `WriteProposal.Payload` has 31 cases today; the case names read from the payloads show none stands twice.
        XCTAssertEqual(table.count, 31, "every payload kind is in the table")
        XCTAssertEqual(Set(table.compactMap { Mirror(reflecting: $0.1).children.first?.label }).count, 31,
                       "each row is another kind")

        for (kind, payload, expected) in table {
            XCTAssertEqual(Mirror(reflecting: payload).children.first?.label, kind, "the row's payload is its kind")
            XCTAssertEqual(CoachModel.failureText(for: payload), expected, "the failure text of \(kind)")
        }
    }

    // MARK: - P4 — the memory card

    /// P4 — Remember, the write throwing: exactly the memory's save text, once; the offer stays and nothing reads as
    /// remembered. PLANT: another text, or the offer dismissed → RED.
    func testFailedRemember_saysCouldntSaveTheMemory_andLeavesTheOffer() throws {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let consent = InMemoryAgentConsentStore()
        consent.setDecision(granted: true, scope: .workout)
        let m = CoachModel(context: ctx, consent: consent, makeProvider: { UnusedProvider() },
                           memoryWriter: { _ in throw WriteFailure.forced }, phase: .completed,
                           answer: "Noted. ⟦REMEMBER: Trains in the morning⟧", question: "I train in the morning")
        let id = try XCTUnwrap(m.thread.first?.id)
        let token = ErrorReporter.shared.token

        m.confirmProposal(id)

        XCTAssertEqual(ErrorReporter.shared.message, "Couldn't save the memory — please try again")
        XCTAssertEqual(ErrorReporter.shared.token, token + 1, "one message")
        XCTAssertEqual(m.thread.first?.proposedMemory, "Trains in the morning", "the offer is still up")
        XCTAssertEqual(m.thread.first?.memoryConfirmed, false, "nothing reads as remembered")
    }
}
