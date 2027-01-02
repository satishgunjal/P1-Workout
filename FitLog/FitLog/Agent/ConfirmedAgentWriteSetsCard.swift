import Foundation
import SwiftData

extension ConfirmedAgentWrite {

    /// The sets card's `WorkoutSet`s for `confirmLogSets`, one per set of the card in the card's (given) order, each built
    /// exactly as `confirmLogSet` builds one for the workout in progress: the load fields from `AgentBodyweightLoad`,
    /// `resolveLoadMode(loadKind:externalLoadKg:)` and `normalizedLoadFields`, `attributes` from the canonical key
    /// (`VariationFormatting.attributes`), the exercise, the canonical `variationKey`, reps, RIR and set kind — with
    /// `orderIndex` the workout's highest (as `confirmLogSet` computes it: the max of its sets, 0 when it has none) plus
    /// 1, plus 2, … `keys` and `loadKinds` are the tap's, one per set, in the same order. Builds only: no token, no
    /// insert, no save.
    static func setsCardSets(_ sets: [LogSetArgs], keys: [String], loadKinds: [String], in session: WorkoutSession,
                             context: ModelContext) -> [WorkoutSet] {
        let sid = session.id
        let existing = (try? context.fetch(FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.sessionID == sid }))) ?? []
        let highest = existing.map { $0.orderIndex }.max() ?? 0
        return sets.enumerated().map { index, args -> WorkoutSet in
            let variationKey = keys[index]
            let kg = AgentBodyweightLoad.kilograms(args.loadKg, loadKind: loadKinds[index])
            let mode = resolveLoadMode(loadKind: loadKinds[index], externalLoadKg: kg)
            let fields = mode.normalizedLoadFields(externalLoadKg: kg, stackPosition: nil, bandLabel: nil)
            return WorkoutSet(
                sessionID: sid,
                exerciseID: args.exerciseID,
                variationKey: variationKey,
                attributes: VariationFormatting.attributes(exerciseID: args.exerciseID, variationKey: variationKey),
                externalLoadKg: fields.externalLoadKg,
                reps: args.reps,
                rir: args.rir,
                orderIndex: highest + index + 1,
                setKind: args.setKind,
                loadMode: mode.rawValue,
                stackPosition: fields.stackPosition,
                bandLabel: fields.bandLabel)
        }
    }
}
