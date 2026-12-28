import Foundation

/// The values of one set as the copy would save it — or, as a CHANGED row's `old`, as the source has it. The load
/// fields follow the stored set: `loadMode` is `WorkoutSet.resolvedLoadMode.rawValue`; `externalLoadKg` is
/// kilograms (signed for bodyweight-plus); `stackPosition` / `bandLabel` belong to stack / band sets only.
struct AgentWorkoutCopySetValues: Equatable {
    let loadMode: String
    let externalLoadKg: Double?
    let stackPosition: Int?
    let bandLabel: String?
    let reps: Int
    let rir: Int?
    let setKind: String
}

/// One row of a copy plan: ONE source set, in the source's `orderIndex` order.
/// - `variationKey` is the canonical key from `VariationKeyValidator` (a formatting variant is tidied); for a NOT
///   COPIED row it is the source's stored key, unchanged — no dimension is ever filled in.
/// - `position` is the set's 1-based place among the source sets sharing its STORED key — the number
///   `get_session_detail`'s setRefs gives.
/// - `values` is what would be saved (the new values for a CHANGED row); `old` holds the source's values and is
///   non-nil ONLY for a CHANGED row.
struct AgentWorkoutCopyRow: Equatable {
    let sourceSetID: UUID
    let exerciseID: String
    let variationKey: String
    let position: Int
    let values: AgentWorkoutCopySetValues
    let old: AgentWorkoutCopySetValues?
    let state: State

    enum State: Equatable {
        case copied
        case changed
        case leftOut
        case notCopied(NotCopiedReason)
    }

    enum NotCopiedReason: Equatable {
        /// `ExerciseCatalog.exercise(id:)` knows no such exercise (built-in or custom, archived included).
        case exerciseMissing
        /// `VariationKeyValidator` refuses the stored key for the exercise.
        case variationRefused
    }

    /// True for the rows the copy would save: COPIED and CHANGED.
    var isSaved: Bool {
        switch state {
        case .copied, .changed:      return true
        case .leftOut, .notCopied:   return false
        }
    }

    /// True for a NOT COPIED row.
    var isNotCopied: Bool {
        if case .notCopied = state { return true }
        return false
    }
}
