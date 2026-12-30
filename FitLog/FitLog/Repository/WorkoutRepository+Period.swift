import Foundation
import SwiftData

// MARK: - The period rule's reads (docs/features/progress.md "Which workouts a range holds")

extension WorkoutRepository {

    /// The FINISHED workouts of `range`, by the one period rule (`WorkoutPeriod`): a workout is in when its day lies
    /// from the range's first day to its last, both included; nil = every finished workout. Unsorted. Every range
    /// figure of the repository, the Progress screen and Coach's summary takes its workouts from here.
    func finishedSessions(range: DateInterval?) throws -> [WorkoutSession] {
        try finishedSessions(period: WorkoutPeriod(range))
    }

    /// The FINISHED workouts of `period` — the same rule, for a period built from its days (Coach's periods, whose
    /// first and last day are resolved first: `WorkoutPeriod(first:last:timeZone:)`). Unsorted.
    func finishedSessions(period: WorkoutPeriod) throws -> [WorkoutSession] {
        try context.fetch(
            FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.status == "finished" })
        ).filter { period.contains($0) }
    }

    /// Total working-set volume of exactly `sessions` — every working set of each, whatever its own `loggedAt`:
    /// Σ movedLoad × reps, weighed with its own workout's body weight (`workingSetVolume`). `excludedNonKgSetCount` is
    /// how many of those working sets are stack/band (`!resolvedLoadMode.isKgBearing`, counted in the same pass as the
    /// figure); `usedRepsOnlyFallback` is true ONLY when a kg-bearing working set could not be weighed (a bodyweight
    /// set whose workout stored no body weight) — the meaning it has in `sessionVolume`. A stack or band set never
    /// sets it.
    func workingVolume(of sessions: [WorkoutSession]) throws
        -> (volumeKg: Double, usedRepsOnlyFallback: Bool, excludedNonKgSetCount: Int) {
        guard !sessions.isEmpty else { return (0, false, 0) }
        let byID = Dictionary(sessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let sets = try context.fetch(
            FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.setKind == "working" })
        )
        return workingSetVolume(sets.compactMap { set in
            byID[set.sessionID].map { (set: set, bodyweightKg: $0.bodyweightKg) }
        })
    }

    /// THE volume rule over working sets, each with its own workout's body weight — the one pass `workingVolume` and
    /// Coach's period figures (per week, per exercise, per period) share: Σ movedLoad × reps of the kg-bearing sets;
    /// a stack/band set is counted in `excludedNonKgSetCount` and never sets the fallback; a kg-bearing set that cannot
    /// be weighed (a bodyweight set with no body weight) sets `usedRepsOnlyFallback` and adds nothing. Pure.
    func workingSetVolume(_ sets: [(set: WorkoutSet, bodyweightKg: Double?)])
        -> (volumeKg: Double, usedRepsOnlyFallback: Bool, excludedNonKgSetCount: Int) {
        var volume = 0.0
        var fallback = false
        var excludedNonKg = 0
        for (set, bodyweightKg) in sets {
            if !set.resolvedLoadMode.isKgBearing {
                excludedNonKg += 1                       // stack/band: non-kg, not a fallback
            } else if let moved = movedLoadKg(for: set, bodyweightKg: bodyweightKg) {
                volume += moved * Double(set.reps)
            } else {
                fallback = true                          // kg-bearing but unweighable (no body weight)
            }
        }
        return (volume, fallback, excludedNonKg)
    }

    /// The WORKING sets of exactly `sessions`, by workout id, in one fetch — warm-ups never. A workout with no working
    /// set has no entry. Unsorted within a workout.
    func workingSetsBySession(of sessions: [WorkoutSession]) throws -> [UUID: [WorkoutSet]] {
        guard !sessions.isEmpty else { return [:] }
        let ids = Set(sessions.map(\.id))
        let sets = try context.fetch(
            FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.setKind == "working" })
        )
        return Dictionary(grouping: sets.filter { ids.contains($0.sessionID) }, by: \.sessionID)
    }

    /// The working sets matching `variationKey` of the finished workouts of `range` (`finishedSessions(range:)`) —
    /// each set with its workout, never by its own `loggedAt`. Unsorted.
    func periodWorkingSets(variationKey: String, range: DateInterval?) throws -> [WorkoutSet] {
        try periodWorkingSets(variationKey: variationKey, period: WorkoutPeriod(range))
    }

    /// The working sets matching `variationKey` of the finished workouts of `period` — as the `range:` form.
    func periodWorkingSets(variationKey: String, period: WorkoutPeriod) throws -> [WorkoutSet] {
        let inPeriod = Set(try finishedSessions(period: period).map(\.id))
        let vk = variationKey
        return try context.fetch(
            FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.variationKey == vk && $0.setKind == "working" })
        ).filter { inPeriod.contains($0.sessionID) }
    }

    /// Per-day metric values of `variationKey` over the workouts of `range` (nil: every finished workout) — the
    /// `period:` form (`progressSeries(variationKey:metric:period:)`) with `WorkoutPeriod(range)`.
    func progressSeries(
        variationKey: String,
        metric: ProgressMetric,
        range: DateInterval? = nil
    ) throws -> [(dayKey: String, value: Double)] {
        try progressSeries(variationKey: variationKey, metric: metric, period: WorkoutPeriod(range))
    }
}
