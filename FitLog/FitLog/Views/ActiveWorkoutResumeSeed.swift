import Foundation
import SwiftData

/// Which exercise the logger seeds on when it opens/resumes. The STORE is the source of truth on open: an
/// active session with logged sets (from the logger OR the agent) seeds on its MOST-RECENT set's exercise, so
/// a set the agent logged to another exercise is visible on Resume. A session with no sets falls back to the
/// last-selected / default. One-shot per presentation (`alreadySeeded`), so a mid-session tap is never
/// overridden on a later re-appear. Pure + testable — the view holds the lifecycle, this holds the decision.
enum LoggerResumeSeed {
    static func exerciseIDToSeed(alreadySeeded: Bool, mostRecentSetExerciseID: String?,
                                 lastExerciseID: String) -> String? {
        guard !alreadySeeded else { return nil }   // already seeded this presentation → do not re-seed
        if let recent = mostRecentSetExerciseID, !recent.isEmpty { return recent }
        return lastExerciseID.isEmpty ? ExerciseCatalog.defaultExerciseID : lastExerciseID
    }

    /// The current-VARIATION attributes to seed for the just-seeded exercise (Issue 3): the seeded exercise's
    /// MOST-RECENT logged set, mapped `variationKey` → display attributes via `VariationFormatting.attributes`
    /// (the catalog-driven inverse of `VariationKeyGenerator`). Derived from the variationKey — NOT the set's
    /// `attributes` dict — so it is robust for OLD agent sets that stored empty attributes. `nil` = keep the
    /// exercise defaults (no logged set for that exercise, or a zero-dimension exercise like dip). `sessionSets`
    /// is orderIndex-ascending, so `.last(where:)` is the most recent.
    static func variationAttributesToSeed(seedExerciseID: String, sessionSets: [WorkoutSet]) -> [String: String]? {
        guard let recent = sessionSets.last(where: { $0.exerciseID == seedExerciseID }) else { return nil }
        let attrs = VariationFormatting.attributes(exerciseID: seedExerciseID, variationKey: recent.variationKey)
        return attrs.isEmpty ? nil : attrs
    }
}
