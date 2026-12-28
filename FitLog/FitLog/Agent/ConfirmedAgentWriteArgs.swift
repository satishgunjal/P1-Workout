import Foundation

/// The serializable arguments for a `log_set` agent write (Phase 5.3 write-tools Slice 1).
///
/// **IDs and VALUES only — never live model objects, never normalized load fields, never `orderIndex`.**
/// A tool call carries JSON; the confirm-tap re-resolves these to live objects exactly as the read tools do
/// (`UUID(uuidString:)` + a `#Predicate` fetch). `PersistentIdentifier` never crosses the tool boundary.
/// Load NORMALIZATION (`loadMode`/`stackPosition`/`bandLabel`) and `orderIndex` are Swift's job at write-time,
/// from `loadKg` + the exercise's `loadKind` — the model never emits them.
struct LogSetArgs: Codable, Equatable {
    let sessionID: String      // WorkoutSession.id as a UUID string
    let exerciseID: String     // catalog id
    let variationKey: String   // canonical match key
    let reps: Int
    let rir: Int?
    let setKind: String        // "working" | "warmup"
    /// The signed kg load descriptor (Slice 1: external / externalAdded lifts). nil = no external load.
    /// Stack/band descriptors are a Slice-3 refinement.
    let loadKg: Double?
}

/// Durable args that TARGET AN EXISTING set (Phase 5.3 write-tools Slice 3b-1a). **The set's id ONLY — no
/// expected-state snapshot.** The confirm card is built from a FRESH re-resolve of the live set, never from a
/// snapshot the model sent (a snapshot lies if the set changed between propose and tap; a fresh resolve tells
/// the truth). Reused by set edit/delete (3b-1b) via the shared `ConfirmedAgentWrite.resolveSet`. See
/// docs/decisions.md 2026-09-03.
struct SetTargetArgs: Codable, Equatable {
    let setID: String   // WorkoutSet.id as a UUID string
}

/// A `change_set_rir` proposal: the target set + its NEW RIR (`nil` = clear the RIR, distinct from "no
/// change"). Id-only target — the card's exercise/load/reps come from the re-resolved live set.
struct SetRIRArgs: Codable, Equatable {
    let target: SetTargetArgs
    let rir: Int?
}

/// Durable args that TARGET AN EXISTING session by its id (Phase 5.3 Family 2, Build 2b). Id ONLY — the
/// finish card is built from a FRESH re-resolve (session date + live set count), and both propose and confirm
/// re-resolve, so a session deleted or finished between the two is caught. Parallels `SetTargetArgs`.
struct SessionTargetArgs: Codable, Equatable {
    let sessionID: String   // WorkoutSession.id as a UUID string
    /// FINISH-ONLY: the optional session-note TEXT to write when finishing (shape (b), 2026-09-16). `nil`/empty
    /// → a plain finish (status + finishedAt only); non-empty → the bundled finish overload writes it TEXT-ONLY
    /// (audioPath/durationSec stay nil — the voice carve-out). Ignored by discard_session (never set there). A
    /// `var` with a default so `SessionTargetArgs(sessionID:)` still compiles at every existing call site.
    var note: String? = nil
}

/// Durable args for `start_session` (Phase 5.3c). An OPTIONAL `sourceSessionID`: when present, the start
/// is a COPY — on confirm, `CoachModel` reads that source session's sets and builds the per-set copy
/// ledger (D7). Absent (the default) is a normal fresh workout, behaviourally identical to before. Carried
/// on the proposal so propose and confirm agree; the value is only READ at confirm (start itself ignores it).
struct StartSessionArgs: Codable, Equatable {
    var sourceSessionID: String? = nil
}

/// An `edit_set` proposal (Slice 3b-1b): the target set + a SUBSET of field changes — `nil` = leave unchanged.
/// SAME-MODE ONLY: `loadKg` is a new kg load for a kg-bearing set; `loadMode`, if the model supplies it, must
/// MATCH the set's current mode (a differing mode is a cross-mode edit and is REJECTED, never coerced). RIR is
/// not here — `change_set_rir` owns it.
struct SetEditArgs: Codable, Equatable {
    let target: SetTargetArgs
    let loadKg: Double?      // new SAME-MODE kg load; nil = unchanged
    let reps: Int?           // nil = unchanged
    let setKind: String?     // "working" | "warmup"; nil = unchanged
    let loadMode: String?    // must equal the set's current mode; a mismatch → cross-mode reject
}

/// Durable args for a `write_exercise_note` agent write (Phase 5.3 Family 3, Build 3a-2). Targets a note by
/// the (session, exercise, variation) TRIPLE — there is no note-id read path (`AgentExerciseNote` surfaces
/// the exercise, not an id), so the note is re-resolved from the triple at both propose and confirm. `text`
/// is ALREADY TRIMMED (whitespace/newlines) the same way `ActiveWorkoutView.saveNote` trims, so agent and UI
/// branch identically; an EMPTY `text` is a CLEAR (delete if no audio, keep the voice-only note otherwise).
struct NoteWriteArgs: Codable, Equatable {
    let sessionID: String      // WorkoutSession.id as a UUID string — the ACTIVE session (notes are edited live)
    let exerciseID: String     // catalog id
    let variationKey: String   // canonical variation key
    let text: String           // already trimmed; "" = clear
}

/// Durable args for a `log_bodyweight` agent write (Family 3, Build 3b). Append-only weigh-in: `loggedAt` is
/// ALWAYS now (never an arg — no backdating, symmetry rule #6) and there is NO note (the UI's log path writes
/// none). `weightKg` is resolved at PROPOSE time from the user's display-unit input via
/// `UnitConversion.fromDisplay`, so the confirm just inserts — matching `LogSetArgs` carrying kg.
struct LogBodyweightArgs: Codable, Equatable {
    let weightKg: Double
}
