import Foundation

/// A prepared, not-yet-executed agent write awaiting the user's tap (Phase 5.3 write-tools Slice 1;
/// N-per-turn since Slice 3b-1c). Rides in `CoachModel.Exchange.proposals` — appended on settle, TRANSIENT
/// (never resurrected on reload). Each proposal carries a STABLE `id` and its OWN lifecycle `state`, so one
/// card resolving (which may compact the array) never shifts a sibling's identity — Confirm/Cancel key on
/// `(exchangeID, proposalID)`, never an index.
struct WriteProposal: Equatable, Identifiable {
    /// The durable args the confirm-tap re-resolves, one case per write tool. Extending the idiom (Slice 1's
    /// single `LogSetArgs` field) rather than adding a parallel optional — `command` and `payload` stay in
    /// lockstep, and `CoachModel.confirmWrite` switches this exhaustively.
    enum Payload: Equatable {
        case logSet(LogSetArgs)          // Slice 1 — append a new set to the active session
        case setRIR(SetRIRArgs)          // Slice 3b-1a — change an EXISTING set's RIR (id-only target)
        case editSet(SetEditArgs)        // Slice 3b-1b — edit an EXISTING set's load/reps/setKind (same-mode)
        case deleteSet(SetTargetArgs)    // Slice 3b-1b — delete an EXISTING set (id-only target)
        case startSession(StartSessionArgs)  // Family 2, Build 2a — start today's workout; 5.3c adds an optional copy source
        case finishSession(SessionTargetArgs)  // Family 2, Build 2b — finish an EXISTING session (id-only)
        case discardSession(SessionTargetArgs) // Family 2 (discard) — HARD-delete the ACTIVE session (id-only)
        case writeExerciseNote(NoteWriteArgs)  // Family 3, Build 3a-2 — write/clear a note's text (triple target)
        case logBodyweight(LogBodyweightArgs)  // Family 3, Build 3b — append a weigh-in at now (kg, no backdate)
        case createRoutine(CreateRoutineArgs)      // Family 4, B1 — create an empty routine
        case renameRoutine(RenameRoutineArgs)      // Family 4, B1 — rename a routine (id-only target)
        case deleteRoutine(RoutineTargetArgs)      // Family 4, B1 — delete a routine + its entries (id-only)
        case reorderRoutines(ReorderRoutinesArgs)  // Family 4, B1 — reorder ALL routines (exact-permutation)
        case addEntry(AddEntryArgs)                // Family 4, B2 — add an exercise+variation entry to a routine
        case removeEntry(RemoveEntryArgs)          // Family 4, B2 — remove one entry (id, cross-routine-scoped)
        case reorderEntries(ReorderEntriesArgs)    // Family 4, B2 — reorder ONE routine's entries (exact-permutation)
        case createCustomExercise(CreateCustomExerciseArgs)          // Family 4, B3 — create a custom exercise (full payload)
        case renameCustomExercise(RenameCustomExerciseArgs)          // Family 4, B3 — rename a custom exercise (free)
        case setCustomExerciseDefaults(SetCustomExerciseDefaultsArgs) // Family 4, B3 — set increment/rest defaults (free)
        case setCustomExerciseDimensions(SetCustomExerciseDimensionsArgs) // Family 4, B4 — set variations (FROZEN at ≥1 ref)
        case setCustomExerciseLoadKind(SetCustomExerciseLoadKindArgs)     // Family 4, B4 — set load type (FROZEN at ≥1 ref)
        case deleteCustomExercise(CustomExerciseTargetArgs)              // Family 4, B4 — delete (0 refs only; else refuse)
        case archiveCustomExercise(CustomExerciseTargetArgs)            // Family 4, B4 — archive (any ref count)
        case unarchiveCustomExercise(CustomExerciseTargetArgs)          // Family 4, B4 — unarchive (any ref count)
        case copyWorkout(AgentWorkoutCopyCard)     // one-card copy — a finished workout as a new finished one (its plan)
    }
    /// The per-proposal lifecycle (Slice 3b-1c) — was scalar fields on the exchange. One card = one state.
    enum State: Equatable {
        case pending                 // awaiting the user's Confirm/Cancel — the tappable card
        case confirmed(verb: String) // written; the brief "Logged"/"Updated"/"Deleted" note
        case gone                    // the target set was deleted between propose and tap — nothing written
        case rejected(String)        // could not apply without a mode change (cross-mode) — nothing written
    }
    let id: UUID                     // stable per-card identity (minted at record); NOT the array index
    let command: WriteCommand
    let payload: Payload
    let summary: String              // Swift-built, display-unit — the card's human-readable line
    var state: State
    /// Copy-target validation (follow-up c, continuation): set ONLY when `CoachModel` corrected a copy
    /// continuation's `log_set` args to match the ledger ground truth (the immutable source). Names which
    /// field(s) were corrected and to what, e.g. "RIR corrected to none (source had no RIR)". `nil` for every
    /// non-corrected proposal — the common case renders exactly as before. See `CoachModel.validatedCopyProposals`
    /// and docs/features/coach.md.
    var correctionNote: String? = nil

    /// Which copy, and which of its source sets, a `log_set` card stands for (follow-up y). Set ONLY by `CoachModel`
    /// at settle, from the copy target it captured when the turn began: a copy continuation's card, or a typed-turn
    /// card that exactly matches that target. `nil` = an untied card — every non-copy card, and an extra the user
    /// asked for — which is written as asked and never moves the copy. Never part of `LogSetArgs`: it is copy
    /// bookkeeping, not what gets written. See `CoachModel` "Copy ties" and docs/features/agent-layer.md.
    struct CopyTie: Equatable {
        let copyID: UUID   // the copy's identity, minted when its ledger is built
        let index: Int     // the source set's 0-based position in that ledger
    }
    var copyTie: CopyTie? = nil

    /// The stored-day line (`SessionFormatting.dateLabel(for:)` of `WorkoutDay`, e.g. "Mon · Nov 23") of the FINISHED
    /// workout a set card was offered for — fixed at propose and never recomputed. `nil` for every other
    /// card. A card with it may write only into a finished workout; a card without it never changes one. Set by
    /// change_set_rir, edit_set and delete_set for a set of a finished workout (`AgentPastWorkoutSets`), and by log_set
    /// for a set added to one (`AgentPastWorkoutAdds`); such a log_set card is never tied to or corrected by a copy.
    /// The words are `AgentPastWorkoutWords`. See docs/features/coach.md "Confirmation cards".
    let finishedWorkoutDate: String?

    init(id: UUID = UUID(), command: WriteCommand, payload: Payload, summary: String, state: State = .pending,
         correctionNote: String? = nil, copyTie: CopyTie? = nil, finishedWorkoutDate: String? = nil) {
        self.id = id; self.command = command; self.payload = payload; self.summary = summary; self.state = state
        self.correctionNote = correctionNote; self.copyTie = copyTie; self.finishedWorkoutDate = finishedWorkoutDate
    }
}
