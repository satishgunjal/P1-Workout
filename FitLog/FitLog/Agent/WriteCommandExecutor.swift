import Foundation
import SwiftData

/// The single write chokepoint (Phase 5.3, components #6 command layer / #9 confirmation, LOCKED —
/// see docs/features/agent-layer.md "Command-layer API shape").
///
/// It **WRAPS `WorkoutRepository`** (which stays the SwiftData boundary, unchanged) and adds the command
/// layer above it: every write flows through one `run(_:)` funnel keyed by a `WriteCommand`, so the
/// confirm-class and (later) its enforcement live in ONE place. Both the SwiftUI views and the agent call
/// this executor — the two clients cannot diverge (#6).
///
/// **Slice 1 (repo-backed writes) — behavior-preserving extraction.** Each method delegates 1:1 to the
/// same `WorkoutRepository` method: same args, same order, same side effects, same return, `@discardableResult`
/// mirrored where the repository has it. The repository is untouched.
///
/// **Confirm-class is CARRIED on `WriteCommand` but NOT enforced here.** Enforcement (blocked → refuse +
/// `uiRedirect`; confirmable → require prior confirmation) lands with the write-tools build, where an agent
/// caller can prove blocked/confirmable behavior by plant-and-catch. A check with no failing caller is inert,
/// so none is added now — `run(_:)` is the seam that enforcement will fill.
///
/// No actor isolation, mirroring `WorkoutRepository`: it performs synchronous `ModelContext` writes and is
/// called from `@MainActor` view contexts, exactly as the repository is today.
struct WriteCommandExecutor {
    private let repository: WorkoutRepository

    init(repository: WorkoutRepository) { self.repository = repository }
    init(context: ModelContext) { self.init(repository: WorkoutRepository(context: context)) }

    /// The single funnel every write passes through, keyed by its `WriteCommand`.
    ///
    /// Slice 1: run the write. The write-tools build fills this with confirm-class enforcement — that is why
    /// every method routes through here rather than calling the repository directly. `command` is carried
    /// (not referenced yet) so the enforcement seam already knows which command it is gating.
    private func run<T>(_ command: WriteCommand, _ body: () throws -> T) rethrows -> T {
        try body()
    }

    // MARK: - Routines

    @discardableResult
    func createRoutine(name: String) throws -> Routine {
        try run(.createRoutine) { try repository.createRoutine(name: name) }
    }

    func renameRoutine(_ routine: Routine, to name: String) throws {
        try run(.renameRoutine) { try repository.renameRoutine(routine, to: name) }
    }

    func reorderRoutines(_ ordered: [Routine]) throws {
        try run(.reorderRoutines) { try repository.reorderRoutines(ordered) }
    }

    func deleteRoutine(_ routine: Routine) throws {
        try run(.deleteRoutine) { try repository.deleteRoutine(routine) }
    }

    @discardableResult
    func addEntry(to routine: Routine, exerciseID: String, variationKey: String) throws -> RoutineExercise {
        try run(.addRoutineEntry) {
            try repository.addEntry(to: routine, exerciseID: exerciseID, variationKey: variationKey)
        }
    }

    func removeEntry(_ entry: RoutineExercise) throws {
        try run(.removeRoutineEntry) { try repository.removeEntry(entry) }
    }

    func reorderEntries(_ ordered: [RoutineExercise]) throws {
        try run(.reorderRoutineEntries) { try repository.reorderEntries(ordered) }
    }

    // MARK: - Custom exercises

    @discardableResult
    func createCustomExercise(
        name: String, dimensions: [Dimension], loadType: String, loadKind: String,
        defaultIncrementKg: Double = 2.5, defaultRestSeconds: Int = 120
    ) throws -> CustomExercise {
        try run(.createCustomExercise) {
            try repository.createCustomExercise(
                name: name, dimensions: dimensions, loadType: loadType, loadKind: loadKind,
                defaultIncrementKg: defaultIncrementKg, defaultRestSeconds: defaultRestSeconds)
        }
    }

    func renameCustomExercise(_ ex: CustomExercise, to name: String) throws {
        try run(.renameCustomExercise) { try repository.renameCustomExercise(ex, to: name) }
    }

    func setCustomExerciseDimensions(_ ex: CustomExercise, to dimensions: [Dimension]) throws {
        try run(.setCustomExerciseDimensions) { try repository.setCustomExerciseDimensions(ex, to: dimensions) }
    }

    func setCustomExerciseLoadKind(_ ex: CustomExercise, to loadKind: String) throws {
        try run(.setCustomExerciseLoadKind) { try repository.setCustomExerciseLoadKind(ex, to: loadKind) }
    }

    func setCustomExerciseDefaults(_ ex: CustomExercise, incrementKg: Double, restSeconds: Int) throws {
        try run(.setCustomExerciseDefaults) {
            try repository.setCustomExerciseDefaults(ex, incrementKg: incrementKg, restSeconds: restSeconds)
        }
    }

    func archiveCustomExercise(_ ex: CustomExercise) throws {
        try run(.archiveCustomExercise) { try repository.archiveCustomExercise(ex) }
    }

    func unarchiveCustomExercise(_ ex: CustomExercise) throws {
        try run(.unarchiveCustomExercise) { try repository.unarchiveCustomExercise(ex) }
    }

    func deleteCustomExercise(_ ex: CustomExercise) throws {
        try run(.deleteCustomExercise) { try repository.deleteCustomExercise(ex) }
    }

    // MARK: - Agent memory

    @discardableResult
    func addMemory(text: String, provenance: AgentMemoryProvenance) throws -> AgentMemory {
        try run(.addMemory) { try repository.addMemory(text: text, provenance: provenance) }
    }

    func updateMemory(_ memory: AgentMemory, text: String) throws {
        try run(.updateMemory) { try repository.updateMemory(memory, text: text) }
    }

    func deleteMemory(_ memory: AgentMemory) throws {
        try run(.deleteMemory) { try repository.deleteMemory(memory) }
    }

    // MARK: - Entity deletes

    func deleteSession(_ session: WorkoutSession) throws {
        try run(.deleteSession) { try repository.deleteSession(session) }
    }

    @discardableResult
    func deleteVariation(variationKey vk: String, from session: WorkoutSession) throws -> Bool {
        try run(.deleteVariation) { try repository.deleteVariation(variationKey: vk, from: session) }
    }
}
