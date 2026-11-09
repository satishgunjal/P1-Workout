import Foundation

/// Which of today's routines is DUE (docs/features/routines.md RT15, 2026-11-09) — PURE: no SwiftData writes, and no
/// `Date()` inside; the caller passes the clock and the calendar.
///
/// A finished workout's routine is INFERRED, never stored — sessions still never record their routine (RT6, RT9,
/// RT11). A workout counts as routine X only when its working sets' (exercise, variation) pairs score at least
/// `minimumScore` against X's entries (shared pairs ÷ all pairs of both) AND strictly higher than against every other
/// routine; otherwise it counts as none. Of the routines Today would offer (`RoutineWeekdays.todaysRoutines`, RT14),
/// the due one is the routine never done, else the one done least recently — counting workouts on ANY weekday; a tie
/// keeps the routines' order. Today shows only that one; the + menu lists it first with `dueTodaySubtitle`.
enum RoutineDue {
    /// The + menu's subtitle on the due routine (operator-approved wording, 2026-11-09).
    static let dueTodaySubtitle = "Due today"
    /// The lowest score at which a workout can count as a routine.
    static let minimumScore = 0.5

    /// One (exercise, variation) pair — what a set and a routine entry are compared on.
    nonisolated struct Pair: Hashable, Sendable {
        let exerciseID: String
        let variationKey: String
    }

    /// A finished workout, by its session id and finish time.
    nonisolated struct FinishedWorkout: Sendable {
        let sessionID: UUID
        let finishedAt: Date
    }

    // MARK: - Which routine a finished workout was

    /// The pairs of a session's WORKING sets — warm-ups never count.
    static func workingPairs(_ sets: [WorkoutSet]) -> Set<Pair> {
        Set(sets.filter { $0.setKind == "working" }
            .map { Pair(exerciseID: $0.exerciseID, variationKey: $0.variationKey) })
    }

    /// The pairs of a routine's entries.
    static func entryPairs(_ entries: [RoutineExercise]) -> Set<Pair> {
        Set(entries.map { Pair(exerciseID: $0.exerciseID, variationKey: $0.variationKey) })
    }

    /// Shared pairs ÷ all pairs of both; 0 when both are empty.
    static func score(_ session: Set<Pair>, _ routine: Set<Pair>) -> Double {
        let union = session.union(routine).count
        return union == 0 ? 0 : Double(session.intersection(routine).count) / Double(union)
    }

    /// The routine a session with `sessionPairs` counts as, among `routinePairs` (EVERY routine, by id): the one whose
    /// score is at least `minimumScore` and strictly higher than every other's. nil for a session with no working
    /// sets, a best score under the minimum, or a tie for the best.
    static func matchedRoutine(sessionPairs: Set<Pair>, routinePairs: [UUID: Set<Pair>]) -> UUID? {
        guard !sessionPairs.isEmpty else { return nil }
        var best: (id: UUID, score: Double)?
        var tied = false
        for (id, pairs) in routinePairs {
            let s = score(sessionPairs, pairs)
            if let current = best, s == current.score {
                tied = true
            } else if best.map({ s > $0.score }) ?? true {
                best = (id, s)
                tied = false
            }
        }
        guard let best, !tied, best.score >= minimumScore else { return nil }
        return best.id
    }

    // MARK: - Which routine is due

    /// The due routine among `candidates` (in the routines' order). Scans `finished` newest first and stops once every
    /// candidate has a last-done; `sessionPairs` is asked only for the sessions scanned. A candidate never done is the
    /// most due (the first such, in order); otherwise the one with the oldest last-done (on equal times, the first in
    /// order). nil only when there are no candidates.
    static func dueRoutine(candidates: [Routine], routinePairs: [UUID: Set<Pair>], finished: [FinishedWorkout],
                           sessionPairs: (UUID) -> Set<Pair>) -> Routine? {
        let candidateIDs = Set(candidates.map(\.id))
        var lastDone: [UUID: Date] = [:]
        for workout in finished.sorted(by: { $0.finishedAt > $1.finishedAt }) {
            if lastDone.count == candidateIDs.count { break }
            guard let id = matchedRoutine(sessionPairs: sessionPairs(workout.sessionID), routinePairs: routinePairs),
                  candidateIDs.contains(id), lastDone[id] == nil else { continue }
            lastDone[id] = workout.finishedAt
        }
        if let neverDone = candidates.first(where: { lastDone[$0.id] == nil }) { return neverDone }
        var due: Routine?
        for candidate in candidates {
            guard let done = lastDone[candidate.id] else { continue }
            if due.flatMap({ lastDone[$0.id] }).map({ done < $0 }) ?? true { due = candidate }
        }
        return due
    }

    /// THE one routine Today offers: the due one among the routines `RoutineWeekdays.todaysRoutines` offers on `now`'s
    /// calendar day — so nothing while a workout is active, nothing once a workout finished that day, never an empty
    /// routine. Every routine (not only today's) takes part in deciding which routine a workout was.
    static func todaysOffer(routines: [Routine], entries: [RoutineExercise], hasActiveWorkout: Bool,
                            finished: [FinishedWorkout], sessionPairs: (UUID) -> Set<Pair>,
                            now: Date, calendar: Calendar) -> RoutineWeekdays.TodayOffer? {
        let byRoutine = Dictionary(grouping: entries, by: \.routineID)
        let counts = byRoutine.mapValues(\.count)
        let candidates = RoutineWeekdays.todaysRoutines(routines, exerciseCounts: counts,
                                                        hasActiveWorkout: hasActiveWorkout,
                                                        finishedAt: finished.map(\.finishedAt),
                                                        date: now, calendar: calendar)
        let routinePairs = Dictionary(routines.map { ($0.id, entryPairs(byRoutine[$0.id] ?? [])) },
                                      uniquingKeysWith: { first, _ in first })
        guard let due = dueRoutine(candidates: candidates.map(\.routine), routinePairs: routinePairs,
                                   finished: finished, sessionPairs: sessionPairs) else { return nil }
        return candidates.first { $0.routine.id == due.id }
    }

    // MARK: - The + menu

    /// The + menu's routines: `startable` in its order, with the due routine (when there is one) moved to the front.
    /// (The menu opens upward from the + button, so iOS shows this list bottom-up — the due routine sits just above
    /// "Empty Workout"; operator decision 2026-11-09.)
    static func menuOrder(_ startable: [Routine], dueID: UUID?) -> [Routine] {
        guard let dueID, let due = startable.first(where: { $0.id == dueID }) else { return startable }
        return [due] + startable.filter { $0.id != dueID }
    }

    /// The + menu item's subtitle: `dueTodaySubtitle` on the due routine, nil on every other.
    static func menuSubtitle(_ routine: Routine, dueID: UUID?) -> String? {
        routine.id == dueID ? dueTodaySubtitle : nil
    }
}
