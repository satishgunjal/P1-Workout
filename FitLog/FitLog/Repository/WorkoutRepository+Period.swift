import Foundation
import SwiftData

// MARK: - The period rule's reads (docs/features/progress.md "Which workouts a range holds")

extension WorkoutRepository {

    /// The FINISHED workouts of `range`, by the one period rule (`WorkoutPeriod`): a workout is in when its day lies
    /// from the range's first day to its last, both included; nil = every finished workout. Unsorted. Every range
    /// figure of the repository, the Progress screen and Coach's summary takes its workouts from here.
    func finishedSessions(range: DateInterval?) throws -> [WorkoutSession] {
        let period = WorkoutPeriod(range)
        return try context.fetch(
            FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.status == "finished" })
        ).filter { period.contains($0) }
    }

    /// Total working-set volume of exactly `sessions` — every working set of each, whatever its own `loggedAt`:
    /// Σ movedLoad × reps, weighed with its own workout's body weight. `excludedNonKgSetCount` is how many of those
    /// working sets are stack/band (`!resolvedLoadMode.isKgBearing`, counted in the same pass as the figure);
    /// `usedRepsOnlyFallback` is true ONLY when a kg-bearing working set could not be weighed (a bodyweight set whose
    /// workout stored no body weight) — the meaning it has in `sessionVolume`. A stack or band set never sets it.
    func workingVolume(of sessions: [WorkoutSession]) throws
        -> (volumeKg: Double, usedRepsOnlyFallback: Bool, excludedNonKgSetCount: Int) {
        guard !sessions.isEmpty else { return (0, false, 0) }
        let byID = Dictionary(sessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let sets = try context.fetch(
            FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.setKind == "working" })
        )
        var volume = 0.0
        var fallback = false
        var excludedNonKg = 0
        for set in sets {
            guard let session = byID[set.sessionID] else { continue }
            if !set.resolvedLoadMode.isKgBearing {
                excludedNonKg += 1                       // stack/band: non-kg, not a fallback
            } else if let moved = movedLoadKg(for: set, bodyweightKg: session.bodyweightKg) {
                volume += moved * Double(set.reps)
            } else {
                fallback = true                          // kg-bearing but unweighable (no body weight)
            }
        }
        return (volume, fallback, excludedNonKg)
    }

    /// The working sets matching `variationKey` of the finished workouts of `range` (`finishedSessions(range:)`) —
    /// each set with its workout, never by its own `loggedAt`. Unsorted.
    func periodWorkingSets(variationKey: String, range: DateInterval?) throws -> [WorkoutSet] {
        let inPeriod = Set(try finishedSessions(range: range).map(\.id))
        let vk = variationKey
        return try context.fetch(
            FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.variationKey == vk && $0.setKind == "working" })
        ).filter { inPeriod.contains($0.sessionID) }
    }
}
