import Foundation

/// The pure pieces of editing a FINISHED workout (docs/features/history.md). No context, no insert, no clock.
enum FinishedWorkoutEdit {
    /// The set to add to a finished workout for `variationKey`, built so the edit never moves the workout in time
    /// (docs/features/history.md HI9). Its identity — `sessionID`, `exerciseID`, `variationKey`, `attributes` — and its
    /// `loggedAt` are copied from that variation's LAST set: the one with the highest `orderIndex` among `sessionSets`
    /// whose `variationKey` matches, whatever the array's order. It goes last in the whole workout: `orderIndex` = the
    /// highest `orderIndex` over ALL of `sessionSets` + 1, also when another variation holds it. The load fields, reps,
    /// kind and RIR are stored as given — the caller has already normalized them; nothing is converted here. A new id.
    /// nil when no set of `sessionSets` has `variationKey` (a set is added only to a variation already in the workout).
    /// The caller logs it through `WriteCommandExecutor.logSet`, which leaves a finished session's times alone.
    static func addedSet(variationKey: String, in sessionSets: [WorkoutSet], loadMode: String,
                         externalLoadKg: Double?, stackPosition: Int?, bandLabel: String?,
                         reps: Int, setKind: String, rir: Int?) -> WorkoutSet? {
        guard let last = sessionSets.filter({ $0.variationKey == variationKey })
            .max(by: { $0.orderIndex < $1.orderIndex }) else { return nil }
        let nextOrder = (sessionSets.map(\.orderIndex).max() ?? 0) + 1
        return WorkoutSet(
            sessionID: last.sessionID,
            exerciseID: last.exerciseID,
            variationKey: last.variationKey,
            attributes: last.attributes,
            externalLoadKg: externalLoadKg,
            reps: reps,
            rir: rir,
            orderIndex: nextOrder,
            setKind: setKind,
            loggedAt: last.loggedAt,
            loadMode: loadMode,
            stackPosition: stackPosition,
            bandLabel: bandLabel)
    }

    /// The set sheet's naming line: the exercise's name and its variation (`SetFormatting.variationSubtitle`), each
    /// only when non-empty, joined by " · " (the middle dot, U+00B7, a space each side), then " · Set n" when a set
    /// number is given — "Bench Press · Flat · Barbell · Set 1", "Dip · Set 2"; with no number,
    /// "Bench Press · Flat · Barbell", "Dip".
    static func namingLine(exerciseName: String, variation: String, setNumber: Int?) -> String {
        var parts = [exerciseName, variation].filter { !$0.isEmpty }
        if let setNumber { parts.append("Set \(setNumber)") }
        return parts.joined(separator: " · ")
    }
}
