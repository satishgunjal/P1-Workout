import Foundation

/// Display helpers for routine entries (schema v8, Phase 2b). A `RoutineExercise` stores only
/// its resolved `variationKey`; these recover the display labels from the catalog so routines
/// read identically to the logger/History (same `Flat · Barbell` middle-dot convention).
enum VariationFormatting {

    static func exerciseName(_ exerciseID: String) -> String {
        ExerciseCatalog.exercise(id: exerciseID)?.name ?? exerciseID
    }

    /// Parse a canonical `variationKey` back into display-cased attributes using the catalog
    /// (the inverse of `VariationKeyGenerator`, which lowercases + underscores values).
    static func attributes(exerciseID: String, variationKey: String) -> [String: String] {
        guard let exercise = ExerciseCatalog.exercise(id: exerciseID) else { return [:] }
        var raw: [String: String] = [:]
        for segment in variationKey.split(separator: "|").dropFirst() {
            let kv = segment.split(separator: "=", maxSplits: 1)
            guard kv.count == 2 else { continue }
            raw[String(kv[0])] = String(kv[1])
        }
        var result: [String: String] = [:]
        for dim in exercise.dimensions {
            guard let normalized = raw[dim.key] else { continue }
            result[dim.key] = dim.options.first { normalize($0) == normalized } ?? dim.defaultValue
        }
        return result
    }

    /// "Flat · Barbell" (a zero-dimension exercise like dip → ""), matching the app's
    /// variation-subtitle convention (catalog dimension order, middle-dot separator).
    static func entrySubtitle(exerciseID: String, variationKey: String) -> String {
        guard let exercise = ExerciseCatalog.exercise(id: exerciseID) else { return "" }
        let attrs = attributes(exerciseID: exerciseID, variationKey: variationKey)
        return exercise.dimensions
            .compactMap { attrs[$0.key] }
            .joined(separator: " · ")
    }

    /// "Pull-up · Wide · Overhand" — the exercise name plus its resolved variation subtitle, joined
    /// by the same middle-dot separator. A zero-dimension exercise (dip) → just "Dip" (no trailing
    /// separator, no empty variation). Reuses `entrySubtitle`, so entries that share an exercise but
    /// differ by variation render distinguishably.
    static func entryLabel(exerciseID: String, variationKey: String) -> String {
        let name = exerciseName(exerciseID)
        let subtitle = entrySubtitle(exerciseID: exerciseID, variationKey: variationKey)
        return subtitle.isEmpty ? name : "\(name) · \(subtitle)"
    }

    private static func normalize(_ v: String) -> String {
        v.lowercased().replacingOccurrences(of: " ", with: "_")
    }
}
