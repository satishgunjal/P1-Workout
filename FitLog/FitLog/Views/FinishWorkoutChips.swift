import Foundation

/// One exercise chip on the finish sheet (`FinishWorkoutSheet`): the exercise's name as the session title names it, and
/// how many working and warm-up sets of THAT exercise the session holds.
struct FinishWorkoutChip: Equatable, Identifiable {
    /// The exercise's catalog id (`WorkoutSet.exerciseID`).
    let id: String
    let name: String
    let workingCount: Int
    let warmupCount: Int

    /// The chip's count line: "3 sets", "1 warmup set", "2 sets · 1 warmup" (`SetFormatting.setCountText`).
    var countText: String { SetFormatting.setCountText(working: workingCount, warmup: warmupCount) }
}

/// The finish sheet's chip list, as a pure function of the session's sets (docs/features/logger.md, "Finishing and
/// discarding").
enum FinishWorkoutChips {

    /// One chip per exercise: its name and the variation parts all its sets share — the session title's rule (HI7,
    /// `VariationFormatting.sessionExerciseEntries`, over ALL the session's sets), the bare catalog name when it has no
    /// entry. The chips stand in the order each exercise was first logged: by the lowest `orderIndex` among ALL that
    /// exercise's sets, warm-ups counted as well as working sets — never by name, never by the input array's order
    /// (ties, which one session's sets never make, fall back to the exercise id so the order is stable). Each chip
    /// counts only its OWN exercise's sets: its working sets and its warm-up sets.
    static func chips(for sets: [WorkoutSet]) -> [FinishWorkoutChip] {
        let grouped = Dictionary(grouping: sets) { $0.exerciseID }
        let labels = Dictionary(
            VariationFormatting.sessionExerciseEntries(sets).map { ($0.exerciseID, $0.label) },
            uniquingKeysWith: { first, _ in first })
        let bareName: (String) -> String = { ExerciseCatalog.exercise(id: $0)?.name ?? $0 }
        let firstLogged: (String) -> Int = { id in grouped[id]?.map(\.orderIndex).min() ?? Int.max }
        let sorted: [(key: String, value: [WorkoutSet])] = grouped.sorted { a, b in
            let (fa, fb) = (firstLogged(a.key), firstLogged(b.key))
            return fa != fb ? fa < fb : a.key < b.key
        }
        return sorted.map { id, ownSets in
            FinishWorkoutChip(
                id: id,
                name: labels[id] ?? bareName(id),
                workingCount: ownSets.filter { $0.setKind == "working" }.count,
                warmupCount: ownSets.filter { $0.setKind == "warmup" }.count
            )
        }
    }
}
