import Foundation

/// The confirm-class of a write command (Phase 5.3 write-tool safety classification, LOCKED —
/// see docs/features/agent-layer.md "Write-tool safety classification").
///
/// **v1 has NO `safe`/no-confirm class** — every write is `confirmable` unless `blocked`. Slice 2 wires the
/// `blocked` Q6 ops (disable App Lock, restore/replace backup, erase Coach data, undo-restore snapshot, raise
/// spend cap); everything else is `confirmable`.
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
/// view-write families (set / session / note / bodyweight) AND the five Q6 `.blocked` ops. The agent tool
/// schema DERIVES from an explicit subset (`WriteToolExecutor.tools`) — the blocked ops are deliberately NOT
/// in it, so the model can never name them; they exist only to be refused by the gate if it ever does.
///
/// Every command flows through `WriteCommandExecutor.run(_:origin:confirmed:_:)`, which ENFORCES confirm-class
/// on the `.agent` path: `.blocked` → throw + `uiRedirect` (never writes); `.confirmable` → require a token.
enum WriteCommand: String, CaseIterable {
    // Routines
    case createRoutine
    case renameRoutine
    case reorderRoutines
    case deleteRoutine
    case addRoutineEntry
    case removeRoutineEntry
    case reorderRoutineEntries
    /// The routine card: `create_routine` with its exercises — a new routine and all its entries in ONE save.
    case createRoutineWithEntries
    /// The add-exercises card: `add_entries` with two exercises or more — all of them added to one routine in ONE save.
    case addRoutineEntries
    /// A routine's weekdays (v14) — a UI command only: no Coach write tool names it (`WriteToolExecutor.tools`).
    case setRoutineWeekdays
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
    /// The sets card: `log_sets` with two sets or more — every set added to the workout in progress in ONE save.
    case logSets
    case updateSet
    case deleteSet
    case updateSetRIR
    // Session lifecycle (Slice 2)
    case startSession
    case finishSession
    /// The one-card copy of a finished workout, stored as a new finished workout with all its sets in one save.
    case copyWorkout
    // Notes — written text (Slice 2)
    case insertNote
    case updateNoteText
    case deleteNote
    // Bodyweight (Slice 2)
    case logBodyweight
    case deleteBodyweightEntries

    // Blocked — the Q6 never-allowed ops (write-tools Slice 2). These carry NO executor write body: they
    // exist only so `run(_:origin:_:)` can refuse them on the `.agent` path with a redirect. The real user
    // path for each is the dedicated screen/service named in `uiRedirect`, never the command executor.
    /// Lower the app's own protection (`AppLock.setEnabled(false)`) — a security control the agent must not touch.
    case disableAppLock
    /// Whole-dataset replace from a backup (`BackupService.restoreReplace`, local-file OR iCloud).
    case restoreReplaceBackup
    /// Erase all Coach data (`AgentDataEraser.eraseAll`) — the REAL erase, not the hide-only Clear-Conversation cutoff.
    case eraseCoachData
    /// Undo a restore / restore the last pre-restore snapshot (`BackupService.restoreFromLatestPreRestoreSnapshot`).
    /// (`pruneOldPreRestoreSnapshots` is deliberately NOT modelled — internal-only plumbing, no user-facing control.)
    case restorePreRestoreSnapshot
    /// Raise the agent's OWN monthly spend cap — a conflict of interest; the user adjusts the stepper freely.
    case raiseSpendCap

    /// Every command is `confirmable` EXCEPT the five Q6 blocked ops (write-tools Slice 2). There is still no
    /// `safe`/no-confirm class in v1.
    var confirmClass: WriteConfirmClass {
        switch self {
        case .disableAppLock, .restoreReplaceBackup, .eraseCoachData,
             .restorePreRestoreSnapshot, .raiseSpendCap:
            return .blocked
        default:
            return .confirmable
        }
    }

    /// The plain-text "how to do it in the UI" line — used ONLY by `blocked` commands (the locked
    /// BLOCKED-REDIRECT rule: name the general destination, never a pixel-exact path). Confirmable commands
    /// carry none. These strings are USER-FACING — a typo'd screen name misdirects the user.
    var uiRedirect: String? {
        switch self {
        case .disableAppLock:
            return "You can turn App Lock off yourself in Settings → Security → App Lock."
        case .restoreReplaceBackup:
            return "You can restore a backup yourself in Settings → On This Device → Restore from a File."
        case .eraseCoachData:
            return "You can erase all Coach data yourself in Settings → Coach Data → Delete All Coach Data."
        case .restorePreRestoreSnapshot:
            return "You can restore the pre-restore backup yourself in Settings → On This Device → Last pre-restore backup."
        case .raiseSpendCap:
            return "I can't change my own spending limit, but you can adjust it in Settings → Coach Usage → Monthly limit."
        default:
            return nil
        }
    }
}
