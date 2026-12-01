import Foundation
import SwiftData

/// `log_set` on a FINISHED workout: the date its card names, the add refusal, and the set its Confirm adds. No token,
/// no clock, no write — `ConfirmedAgentWrite.confirmLogSet` mints and writes through the executor; this only reads
/// and builds.
///
/// WHY: a card that changes a finished workout must name that workout's date (`WriteProposal.finishedWorkoutDate`),
/// and a set can be added only to an exercise variation already in that workout, exactly as History's Add Set
/// (`FinishedWorkoutEdit.addedSet`): the new set takes its variation's identity and `loggedAt` from that variation's
/// last set, so the workout never moves in time (docs/features/history.md HI8, HI9). The match is by `variationKey`
/// only — never by `exerciseID` (Flat and Incline bench are two variations).
enum AgentPastWorkoutAdds {

    /// The date label of the workout `sessionID` names when it exists and has FINISHED
    /// (`AgentPastWorkoutWords.dateLabel(for:)` of its `startedAt`); nil when it does not exist or is active.
    static func finishedDate(sessionID: String, in context: ModelContext) -> String? {
        guard let uuid = UUID(uuidString: sessionID),
              let session = (try? context.fetch(FetchDescriptor<WorkoutSession>(
                predicate: #Predicate { $0.id == uuid })))?.first,
              session.status != "active"
        else { return nil }
        return AgentPastWorkoutWords.dateLabel(for: session.startedAt)
    }

    /// The add refusal for `variationKey` (canonical) among a workout's sets `sessionSets` (any order): the line naming
    /// the label when no set has that key; nil when at least one has.
    static func notInWorkoutLine(exerciseID: String, variationKey: String, among sessionSets: [WorkoutSet]) -> String? {
        guard !sessionSets.contains(where: { $0.variationKey == variationKey }) else { return nil }
        return AgentPastWorkoutWords.notInWorkoutLine(
            label: AgentPastWorkoutWords.label(exerciseID: exerciseID, variationKey: variationKey))
    }

    /// `notInWorkoutLine(exerciseID:variationKey:among:)` over the workout's sets as stored now. A failed fetch reads
    /// as no set, so the add is refused rather than allowed.
    static func notInWorkoutLine(exerciseID: String, variationKey: String, sessionID: UUID,
                                 in context: ModelContext) -> String? {
        notInWorkoutLine(exerciseID: exerciseID, variationKey: variationKey, among: sets(sessionID, context))
    }

    /// The set a finished workout's add card stores: `FinishedWorkoutEdit.addedSet` over the workout's sets as stored
    /// now — identity, attributes and `loggedAt` from the LAST set of `variationKey` (highest `orderIndex`),
    /// `orderIndex` = the workout's highest over all its sets + 1 — with the load fields the caller worked out and the
    /// card's reps, kind and RIR. No set of that variation left → throws `WriteResolveError.variationNotInWorkout`
    /// with the add line, before anything is built or stored.
    static func addedSet(_ args: LogSetArgs, variationKey: String, sessionID: UUID, loadMode: String,
                         fields: (externalLoadKg: Double?, stackPosition: Int?, bandLabel: String?),
                         in context: ModelContext) throws -> WorkoutSet {
        let sessionSets = sets(sessionID, context)
        guard let set = FinishedWorkoutEdit.addedSet(
            variationKey: variationKey, in: sessionSets, loadMode: loadMode, externalLoadKg: fields.externalLoadKg,
            stackPosition: fields.stackPosition, bandLabel: fields.bandLabel,
            reps: args.reps, setKind: args.setKind, rir: args.rir)
        else {
            throw WriteResolveError.variationNotInWorkout(AgentPastWorkoutWords.notInWorkoutLine(
                label: AgentPastWorkoutWords.label(exerciseID: args.exerciseID, variationKey: variationKey)))
        }
        return set
    }

    private static func sets(_ sessionID: UUID, _ context: ModelContext) -> [WorkoutSet] {
        (try? context.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.sessionID == sessionID }))) ?? []
    }
}
