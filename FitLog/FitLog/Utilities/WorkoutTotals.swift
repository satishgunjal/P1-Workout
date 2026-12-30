import Foundation

/// The sums of a workout's logged sets — of the whole workout or of one exercise — ONE function for every surface
/// that totals the workout in progress: the logger's totals strip, a variation card's volume, and the totals lines of
/// Coach's ACTIVE WORKOUT SESSION block (`ActiveSessionContext.block(for:)`). docs/features/logger.md (LG10) and
/// docs/features/agent-layer.md ("Messages sent each turn").
///
/// - `workingCount` / `warmupCount`: the sets whose `setKind` is "working" / "warmup".
/// - `volumeKg`: over WORKING sets only, `WorkoutRepository.movedLoadKg(for:bodyweightKg:)` × reps (docs/metrics.md);
///   a warm-up never counts.
/// - `hadUnweighted`: some working set brought no kg (`movedLoadKg` nil — stack/band, or the reps-only fallback of a
///   bodyweight set with no body weight). Drives the "—" of a card and the left-out volume of a totals line.
/// - `excludedCount`: the stack and band working sets (`WorkoutRepository.excludedWorkingSetCount`) — the count the
///   excluded-volume note words; the reps-only fallback is NOT among them.
struct WorkoutTotals: Equatable {
    let workingCount: Int
    let warmupCount: Int
    let volumeKg: Double
    let hadUnweighted: Bool
    let excludedCount: Int

    /// The totals of `sets`, with `bodyweightKg` the workout's stored body weight.
    static func of(_ sets: [WorkoutSet], bodyweightKg: Double?, repo: WorkoutRepository) -> WorkoutTotals {
        let working = sets.filter { $0.setKind == "working" }
        var volumeKg = 0.0
        var hadUnweighted = false
        for set in working {
            if let moved = repo.movedLoadKg(for: set, bodyweightKg: bodyweightKg) {
                volumeKg += moved * Double(set.reps)
            } else {
                hadUnweighted = true
            }
        }
        return WorkoutTotals(workingCount: working.count,
                             warmupCount: sets.filter { $0.setKind == "warmup" }.count,
                             volumeKg: volumeKg, hadUnweighted: hadUnweighted,
                             excludedCount: repo.excludedWorkingSetCount(sets))
    }
}
