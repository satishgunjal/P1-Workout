import Foundation

/// Shared formatting for how a logged set reads everywhere it appears
/// (logger, recap, History, Progress). Encodes the signed bodyweight load model:
/// `0` = "BW", `> 0` = "+N", `< 0` = "−N"; loaded lifts show the converted weight.
enum SetFormatting {

    /// Full notation for one set, e.g. "70 × 5", "BW × 8", "+25 × 5", "−20 × 6".
    static func notation(for set: WorkoutSet, displayUnit: String) -> String {
        "\(loadLabel(for: set, displayUnit: displayUnit)) × \(set.reps)"
    }

    /// The load portion only: "70", "BW", "+25", "−20", or "—" when no load.
    static func loadLabel(for set: WorkoutSet, displayUnit: String) -> String {
        let isBodyweight = ExerciseCatalog.exercise(id: set.exerciseID)?.loadType == "bodyweight"
        return loadLabel(kg: set.externalLoadKg, isBodyweight: isBodyweight, displayUnit: displayUnit)
    }

    /// Load label for a raw signed kg value (used by the logger input + target banner
    /// where there is no `WorkoutSet` yet).
    static func loadLabel(kg: Double?, isBodyweight: Bool, displayUnit: String) -> String {
        guard let kg = kg else { return "—" }
        if isBodyweight {
            if kg == 0 { return "BW" }
            let magnitude = UnitConversion.formatValue(UnitConversion.toDisplay(abs(kg), unit: displayUnit))
            return kg > 0 ? "+\(magnitude)" : "−\(magnitude)"
        }
        return UnitConversion.formatValue(UnitConversion.toDisplay(kg, unit: displayUnit))
    }

    /// A joined recap line: "BW × 8 · +25 × 5 · −20 × 6".
    static func recap(_ sets: [WorkoutSet], displayUnit: String) -> String {
        sets.map { notation(for: $0, displayUnit: displayUnit) }.joined(separator: " · ")
    }

    /// Variation subtitle built generically from `set.attributes`, ordered by the
    /// exercise's catalog dimensions — e.g. "Flat · Barbell", "Low bar",
    /// "Standard · Neutral". Empty for zero-dimension exercises (dip). This is the
    /// generic replacement for the removed `.angle/.equipment/.grip/.position` reads,
    /// so it renders correctly for squat, deadlift, and pull-up. The " · " separator
    /// matches the logger's `variationSummary` so the two screens read the same.
    static func variationSubtitle(for set: WorkoutSet) -> String {
        guard let exercise = ExerciseCatalog.exercise(id: set.exerciseID) else { return "" }
        return exercise.dimensions
            .compactMap { set.attributes[$0.key] }
            .joined(separator: " · ")
    }
}
