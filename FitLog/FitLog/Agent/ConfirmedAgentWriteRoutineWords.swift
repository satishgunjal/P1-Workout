import Foundation
import SwiftData

/// The routine-entry lookup, refusal lines, summaries and reorder check of `ConfirmedAgentWrite`, moved word for word
/// out of `ConfirmedAgentWrite.swift` to make room there for the routine cards' mint functions. Nothing here mints:
/// the `confirm…` functions that use these stay in `ConfirmedAgentWrite.swift`, the only file whose code can mint.
extension ConfirmedAgentWrite {

    // MARK: - Routine entries (Family 4, B2)

    /// Re-resolve a routine entry by id (mirrors `resolveRoutine`). `nil` = the entry no longer exists.
    static func resolveRoutineEntry(_ entryID: String, in context: ModelContext) -> RoutineExercise? {
        guard let uuid = UUID(uuidString: entryID) else { return nil }
        return (try? context.fetch(FetchDescriptor<RoutineExercise>(predicate: #Predicate { $0.id == uuid })))?.first
    }

    /// No-write card text: the target entry no longer exists, or it does not belong to the named routine.
    static let routineEntryGoneMessage = "That routine entry is no longer available."
    /// No-write card text: a reorder-entries input was not an exact permutation of the routine's own entries.
    static let reorderEntriesNonPermutationMessage =
        "I can only reorder this routine's own entries — the new order must list each of its entries exactly once."

    // Summaries (display copy) ------------------------------------------------

    static func summaryForAddEntry(routine: Routine, exerciseID: String, variationKey: String) -> String {
        "Add to “\(routine.name)”: \(VariationFormatting.entryLabel(exerciseID: exerciseID, variationKey: variationKey))"
    }
    /// Grave wording (no literal red — the B1/discard convention); remove is a delete, so name the target.
    static func summaryForRemoveEntry(routine: Routine, entry: RoutineExercise) -> String {
        "Remove \(VariationFormatting.entryLabel(exerciseID: entry.exerciseID, variationKey: entry.variationKey)) from “\(routine.name)”"
    }
    static func summaryForReorderEntries(_ ordered: [RoutineExercise]) -> String {
        let lines = ordered.enumerated().map {
            "\($0.offset + 1). \(VariationFormatting.entryLabel(exerciseID: $0.element.exerciseID, variationKey: $0.element.variationKey))"
        }
        return "New order: " + lines.joined(separator: "  ")
    }

    /// The reorder-ENTRIES permutation check, scoped to ONE routine and single-sourced so propose + confirm
    /// cannot diverge. `.ordered` = an EXACT permutation of THIS routine's entry ids; `.rejected` = a gone
    /// routine, a duplicate, a missing, or a FOREIGN (cross-routine / unknown) id → never a partial order.
    enum ReorderEntriesResolution {
        case ordered([RoutineExercise])
        case rejected(String)
    }
    static func resolveReorderEntries(_ args: ReorderEntriesArgs, in context: ModelContext) -> ReorderEntriesResolution {
        guard let routine = resolveRoutine(RoutineTargetArgs(routineID: args.routineID), in: context) else {
            return .rejected(routineGoneMessage)
        }
        let current = (try? WorkoutRepository(context: context).entries(for: routine)) ?? []
        let byID = Dictionary(current.map { ($0.id.uuidString, $0) }, uniquingKeysWith: { first, _ in first })
        let requested = args.orderedEntryIDs
        guard Set(requested).count == requested.count else { return .rejected(reorderEntriesNonPermutationMessage) }
        // Exact same-members vs THIS routine's entry ids — rejects missing, extra/unknown, AND foreign ids.
        guard Set(requested) == Set(byID.keys) else { return .rejected(reorderEntriesNonPermutationMessage) }
        var ordered: [RoutineExercise] = []
        ordered.reserveCapacity(requested.count)
        for id in requested {
            guard let entry = byID[id] else { return .rejected(reorderEntriesNonPermutationMessage) } // unreachable given the set check
            ordered.append(entry)
        }
        return .ordered(ordered)
    }
}
