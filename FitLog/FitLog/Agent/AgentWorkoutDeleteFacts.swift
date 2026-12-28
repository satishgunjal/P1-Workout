import Foundation
import SwiftData

/// What a delete card says about a FINISHED workout (feature "coach-cards-whole-request", decisions 22–24; coach.md
/// C22), read from the store at propose: its sets by ascending `orderIndex` and its notes. It builds the two cards —
/// their text (`AgentWorkoutDeleteWords`), their snapshot and their line after Confirm. It only reads: no token, no
/// write.
struct AgentWorkoutDeleteFacts {
    let session: WorkoutSession
    /// Every set of the workout, by ascending `orderIndex`.
    let sets: [WorkoutSet]
    /// Every `ExerciseNote` of the workout.
    let notes: [ExerciseNote]

    /// The workout's sets and notes as the store holds them now, read STRICTLY: a fetch that fails THROWS, and the tool
    /// then records no card. WHY: a failed read must never read as "none" — a card built from no notes would leave out
    /// ", with its notes" / ", with its voice recordings" while Confirm (History's `deleteSession` / `deleteVariation`)
    /// still deletes every note and recording, and the tap's snapshot holds set ids only, so it could not catch that.
    static func read(_ session: WorkoutSession, in context: ModelContext) throws -> AgentWorkoutDeleteFacts {
        let sid = session.id
        let sets = try context.fetch(FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.sessionID == sid }, sortBy: [SortDescriptor(\.orderIndex)]))
        let notes = try context.fetch(FetchDescriptor<ExerciseNote>(
            predicate: #Predicate { $0.sessionID == sid }))
        return AgentWorkoutDeleteFacts(session: session, sets: sets, notes: notes)
    }

    /// {date}: the workout's stored-day line — never the day of its `startedAt`.
    var date: String { AgentPastWorkoutWords.dateLabel(for: session) }

    /// The snapshot: the ids of every set of the workout.
    var snapshot: Set<UUID> { Set(sets.map(\.id)) }

    /// The catalog names of the workout's exercises, each exercise once, in order of first appearance by `orderIndex`.
    var exerciseNames: [String] {
        var seen = Set<String>()
        return sets.compactMap { seen.insert($0.exerciseID).inserted ? VariationFormatting.exerciseName($0.exerciseID) : nil }
    }

    /// A note counts when its text is not blank after trimming.
    static func hasText(_ text: String?) -> Bool {
        !(text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// True when every set of the workout has `variationKey` (and it has a set): its only exercise.
    func isOnlyVariation(_ variationKey: String) -> Bool {
        !sets.isEmpty && sets.allSatisfy { $0.variationKey == variationKey }
    }

    /// The workout card (`delete_workout`): command `deleteSession`, payload `deleteWorkout`. Notes are the session's own
    /// note and its `ExerciseNote`s; recordings, the session's `audioPath` and the notes' `audioPath`s.
    func workoutCard() -> WriteProposal {
        let names = exerciseNames
        let summary = AgentWorkoutDeleteWords.workoutCardText(
            date: date, exercises: names, sets: sets.count,
            hasNotes: Self.hasText(session.note) || notes.contains { Self.hasText($0.text) },
            hasRecordings: session.audioPath != nil || notes.contains { $0.audioPath != nil })
        let args = DeleteWorkoutArgs(
            sessionID: session.id.uuidString, snapshot: snapshot,
            confirmedLine: AgentWorkoutDeleteWords.workoutConfirmedLine(date: date, exercises: names, sets: sets.count))
        return WriteProposal(command: .deleteSession, payload: .deleteWorkout(args), summary: summary,
                             finishedWorkoutDate: date)
    }

    /// The exercise card (`delete_workout_exercise`) for the sets whose stored key is EXACTLY `variationKey`: command
    /// `deleteVariation`, payload `deleteWorkoutExercise`; its note words count only the notes with that key. nil when no
    /// set has that key.
    func exerciseCard(variationKey: String) -> WriteProposal? {
        let own = sets.filter { $0.variationKey == variationKey }
        guard let first = own.first else { return nil }
        let label = AgentPastWorkoutWords.label(exerciseID: first.exerciseID, variationKey: variationKey)
        let ownNotes = notes.filter { $0.variationKey == variationKey }
        let summary = AgentWorkoutDeleteWords.exerciseCardText(
            date: date, label: label, sets: own.count,
            hasNote: ownNotes.contains { Self.hasText($0.text) },
            hasRecording: ownNotes.contains { $0.audioPath != nil })
        let args = DeleteWorkoutExerciseArgs(
            sessionID: session.id.uuidString, variationKey: variationKey, snapshot: snapshot,
            confirmedLine: AgentWorkoutDeleteWords.exerciseConfirmedLine(date: date, label: label, sets: own.count))
        return WriteProposal(command: .deleteVariation, payload: .deleteWorkoutExercise(args), summary: summary,
                             finishedWorkoutDate: date)
    }
}
