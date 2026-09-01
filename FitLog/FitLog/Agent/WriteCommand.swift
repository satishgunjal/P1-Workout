import Foundation

/// The confirm-class of a write command (Phase 5.3 write-tool safety classification, LOCKED —
/// see docs/features/agent-layer.md "Write-tool safety classification").
///
/// **v1 has NO `safe`/no-confirm class** — every write is `confirmable` unless `blocked`. Slices 1–2
/// model only `confirmable`; the `blocked` Q6 ops (erase conversation history, disable App Lock, restore
/// backup, raise spend cap) arrive with the write-tools build.
enum WriteConfirmClass {
    /// Agent proposes → user confirms → the write happens.
    case confirmable
    /// The agent NEVER performs this; it refuses and redirects the user to the UI (`uiRedirect`).
    case blocked
}

/// WHO originated a write (Phase 5.3, Slice 2 — the enforcement seam).
///
/// A RUN PARAMETER on `WriteCommandExecutor.run(_:origin:_:)`, **not** a field on `WriteCommand`: the same
/// command has different origins (a `deleteSession` is `.userUI` on a swipe, `.system` at ghost-cleanup, and
/// will be `.agent` once the write-tools build adds an agent write path). REQUIRED with NO DEFAULT at every
/// call site — a missing origin must fail to compile, never silently default to `.userUI` and skip a future
/// agent-write check. Enforcement branches on this when confirm-class gating lands (write-tools build); it is
/// carried, not branched, in Slice 2. See `docs/decisions.md` 2026-09-01 (write origin as enforcement scope).
enum WriteOrigin {
    /// An agent-proposed write (no agent write path exists yet — reserved for the write-tools build).
    case agent
    /// A user-initiated UI action (a tap/swipe is itself the confirmation).
    case userUI
    /// A system task with no user present (e.g. launch-time ghost-cleanup) — never gated.
    case system
}

/// The single-sourced list of every write the command layer performs (Phase 5.3, LOCKED —
/// see docs/features/agent-layer.md "Command-layer API shape").
///
/// **This enum is the SOLE SOURCE of command identity + confirm-class.** Slice 1 (repo-backed writes) added
/// the routines / custom-exercise / memory / entity-delete families; Slice 2 EXTENDS it with the inline
/// view-write families (set / session / note / bodyweight). The agent tool schema (write-tools build) will
/// DERIVE from it — so dispatch, classification, and schema cannot drift into parallel arrays.
///
/// Every command flows through `WriteCommandExecutor.run(_:origin:_:)`, which is where confirm-class
/// ENFORCEMENT lands with the write-tools build. In Slices 1–2 the class is CARRIED but not enforced.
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
    // Sets (Slice 2 — inline view-writes)
    case logSet
    case updateSet
    case deleteSet
    case updateSetRIR
    // Session lifecycle (Slice 2)
    case startSession
    case finishSession
    // Notes — written text (Slice 2)
    case insertNote
    case updateNoteText
    case deleteNote
    // Bodyweight (Slice 2)
    case logBodyweight
    case deleteBodyweightEntries

    /// v1: every command is `confirmable` — there are no `safe` or `blocked` commands yet. Blocked commands
    /// are not modelled until the write-tools build.
    var confirmClass: WriteConfirmClass { .confirmable }

    /// The plain-text "how to do it in the UI" line — used ONLY by `blocked` commands (the blocked-redirect
    /// rule: a general destination, not a pixel path). Confirmable commands carry none.
    var uiRedirect: String? { nil }
}
