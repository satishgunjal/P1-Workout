import Foundation

/// The confirm-class of a write command (Phase 5.3 write-tool safety classification, LOCKED —
/// see docs/features/agent-layer.md "Write-tool safety classification").
///
/// **v1 has NO `safe`/no-confirm class** — every write is `confirmable` unless `blocked`. Slice 1
/// (repo-backed writes) models only `confirmable`; the `blocked` Q6 ops (erase conversation history,
/// disable App Lock, restore backup, raise spend cap) arrive with the write-tools build.
enum WriteConfirmClass {
    /// Agent proposes → user confirms → the write happens.
    case confirmable
    /// The agent NEVER performs this; it refuses and redirects the user to the UI (`uiRedirect`).
    case blocked
}

/// The single-sourced list of every write the command layer performs (Phase 5.3, LOCKED —
/// see docs/features/agent-layer.md "Command-layer API shape").
///
/// **This enum is the SOLE SOURCE of command identity + confirm-class.** Slice 1 (repo-backed writes)
/// populates the routines / custom-exercise / memory / entity-delete families below. Slice 2 (inline
/// view-writes: set / session / note / bodyweight) EXTENDS this same enum, and the agent tool schema
/// (write-tools build) DERIVES from it — so dispatch, classification, and schema cannot drift into
/// parallel arrays.
///
/// Every command flows through `WriteCommandExecutor.run(_:)`, which is where confirm-class ENFORCEMENT
/// lands with the write-tools build. In Slice 1 the class is CARRIED but not enforced.
enum WriteCommand: String, CaseIterable {
    // Routines
    case createRoutine
    case renameRoutine
    case reorderRoutines
    case deleteRoutine
    case addRoutineEntry
    case removeRoutineEntry
    case reorderRoutineEntries
    // Custom exercises
    case createCustomExercise
    case renameCustomExercise
    case setCustomExerciseDimensions
    case setCustomExerciseLoadKind
    case setCustomExerciseDefaults
    case archiveCustomExercise
    case unarchiveCustomExercise
    case deleteCustomExercise
    // Agent memory
    case addMemory
    case updateMemory
    case deleteMemory
    // Entity deletes
    case deleteSession
    case deleteVariation

    /// v1: every Slice-1 command is `confirmable` — there are no `safe` or `blocked` commands in this
    /// slice. Blocked commands are not modelled until the write-tools build.
    var confirmClass: WriteConfirmClass { .confirmable }

    /// The plain-text "how to do it in the UI" line — used ONLY by `blocked` commands (the blocked-redirect
    /// rule: a general destination, not a pixel path). Confirmable commands carry none.
    var uiRedirect: String? { nil }
}
