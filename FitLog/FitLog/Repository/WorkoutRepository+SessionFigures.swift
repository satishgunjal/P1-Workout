import Foundation
import SwiftData

// MARK: - A workout's figures, one definition each (docs/metrics.md; agent-layer.md "Read tools")

extension WorkoutRepository {

    /// THE density of one workout, in kilograms per minute: its working-set volume (`sessionVolume(sessionID:)`'s
    /// `volumeKg`, incl. its bodyweight-nil → reps-only fallback, so such a workout is understated, never zeroed) divided
    /// by its EXACT length in minutes — the seconds from `startedAt` to `finishedAt`, divided by 60. Nil for a workout
    /// with no `finishedAt`, one shorter than 60 seconds (no divide-by-tiny), or one whose volume is 0 (never a 0
    /// density). The ONE function that computes it: the Analytics density chart (`sessionDensitySeries`) plots it and
    /// Coach's session summary shows it (converted with `UnitConversion.toDisplay` only), so the two never differ.
    func sessionDensityKgPerMinute(for session: WorkoutSession) throws -> Double? {
        guard let end = session.finishedAt else { return nil }
        let seconds = end.timeIntervalSince(session.startedAt)
        guard seconds >= 60 else { return nil }                 // 60s floor
        let volumeKg = try sessionVolume(sessionID: session.id).volumeKg
        guard volumeKg > 0 else { return nil }                  // never a 0 density
        return volumeKg / (seconds / 60.0)
    }

    /// THE average RIR of a workout: the mean RIR of the WORKING sets (`setKind == "working"`) among `sets` that have
    /// one. A set with no RIR is left out (nil = "not logged" ≠ 0 = "max effort"); a logged 0 is kept; a warm-up never
    /// counts. Nil when no working set has an RIR. The ONE piece of code that computes it: the Analytics RIR chart
    /// (`sessionAverageRIRSeries`) plots it and Coach's session summary shows it rounded to one decimal.
    static func averageRIR(of sets: [WorkoutSet]) -> Double? {
        let rirs = sets.filter { $0.setKind == "working" }.compactMap { $0.rir }
        guard !rirs.isEmpty else { return nil }
        return Double(rirs.reduce(0, +)) / Double(rirs.count)
    }
}
