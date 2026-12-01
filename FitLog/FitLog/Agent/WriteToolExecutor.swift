import Foundation
import SwiftData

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

    /// The date label of the FINISHED workout a set card was offered for — `SessionFormatting.dateLabel` of that
    /// session's `startedAt`, e.g. "Mon · Nov 23" — fixed at propose and never recomputed. `nil` for every other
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

/// The agent's WRITE tools (Phase 5.3 write-tools Slice 1) — SEPARATE from the read `AgentToolRegistry`, which
/// is untouched. A write tool does NOT write: it builds `WriteArgs` from the model's JSON, records a
/// `WriteProposal` on the sink, and returns an "awaiting confirmation" result. The write happens only on the
/// user's Confirm tap (bail-and-restart), which re-resolves and runs the executor directly — no new LLM round.
///
/// **Single-sourced tool list** — one descriptor per tool keyed to a `WriteCommand`; no parallel
/// schema-array-plus-switch (the read-registry shape this deliberately does NOT copy).
@MainActor struct WriteToolExecutor: ToolExecutor {
    private let context: ModelContext
    private let sink: WriteProposalSink
    private let displayUnitProvider: DisplayUnitProviding

    init(context: ModelContext, sink: WriteProposalSink,
         displayUnitProvider: DisplayUnitProviding = UserDefaultsDisplayUnitProvider()) {
        self.context = context
        self.sink = sink
        self.displayUnitProvider = displayUnitProvider
    }

    /// One descriptor per write tool — identity + schema, keyed to its `WriteCommand`.
    private struct Descriptor {
        let command: WriteCommand
        let name: String
        let schema: LLMToolSchema
    }

    // `nonisolated` so the `nonisolated` accessors below (`schemas`/`handles`) can read it — mirrors
    // `AgentToolRegistry.schemas` (also a `nonisolated static let`). Pure value types (WriteCommand + String +
    // LLMToolSchema), no main-actor-isolated members, so nonisolated is sound.
    private nonisolated static let tools: [Descriptor] = [
        Descriptor(
            command: .logSet,
            name: "log_set",
            schema: LLMToolSchema(
                name: "log_set",
                description: "Prepare to log ONE set to the user's ACTIVE workout session — or, ONLY when the user asked to add a set to a PAST workout they named, to that FINISHED workout: pass that workout's session id (from get_training_summary or get_session_detail) and a variationKey exactly as get_session_detail shows it for that workout; a set can be added only to an exercise variation already in that workout, and the card names the workout's date. NEVER pick a finished workout because no workout is active: with no active workout and no past workout named, offer start_session. This does NOT write — it shows the user a confirmation card they must tap to apply. Pass the session's id, the exercise id (resolve a spoken name with resolve_exercise first — its match lists the exercise's variation dimensions and their options), the variationKey (format: see the variationKey parameter), reps, and the load in the user's own unit is NOT accepted here — pass loadKg (kilograms, the app's internal unit; positive added load, 0 for bodyweight). CHOOSING THE VARIATION — this applies ONLY when no exact variation was given, by the user or by a CONTINUATION note (a copy's note hands the exact variationKey: use it exactly as given and skip this paragraph): every dimension must be chosen. If the user did not say which option they want for a dimension, ASK before calling this tool — in ONE question that lists EACH dimension separately with its own options (e.g. \"Grip width: wide, standard or narrow? Grip direction: overhand, neutral or underhand?\"); never merge separate dimensions into one list, and never pick an option yourself — the order the options are listed in is not a preference. Do not treat an ordinary word (\"standard\", \"regular\", \"normal\") as a dimension choice unless the user clearly meant that dimension. SAME VARIATION MID-WORKOUT: if the ACTIVE WORKOUT SESSION context shows this exercise logged in EXACTLY ONE variation in this workout and the user named none, use that variation's [variationKey] as is — the confirmation card shows it before anything is saved; if the exercise is logged in two or more variations in this workout, ask. Do not compute orderIndex or load mode; the app does that on confirm.",
                parametersJSON: #"{"type":"object","properties":{"sessionId":{"type":"string","description":"The WorkoutSession id (UUID): the active session's, or the FINISHED workout's the user named."},"exerciseId":{"type":"string"},"variationKey":{"type":"string","description":"Format: exerciseId|dimension=option|… — the exercise id, then one dimension=option pair for EVERY dimension, using the dimension keys and option names from resolve_exercise (e.g. pull_up|grip_direction=overhand|grip_width=wide). Order and letter case do not matter. An exercise with no dimensions (e.g. dip) uses its bare id. When continuing an exercise already logged in this workout, its [variationKey] from the ACTIVE WORKOUT SESSION context can be used as is."},"reps":{"type":"integer"},"rir":{"type":["integer","null"],"description":"Reps in reserve. Omit or send null when no RIR was recorded; 0 is NOT the same as none — 0 means the set was taken to failure, so do NOT send 0 for a set with no RIR."},"setKind":{"type":"string","enum":["working","warmup"],"description":"Defaults to working."},"loadKg":{"type":"number","description":"Load in KILOGRAMS (internal unit). Omit or 0 for bodyweight."}},"required":["sessionId","exerciseId","variationKey","reps"],"additionalProperties":false}"#)),
        Descriptor(
            command: .updateSetRIR,
            name: "change_set_rir",
            schema: LLMToolSchema(
                name: "change_set_rir",
                description: "Prepare to change the reps-in-reserve (RIR) of ONE existing logged set. This does NOT write — it shows the user a confirmation card naming the target set (its exercise, load and reps) which they must tap to apply. Pass the set's id — for the workout in progress, the `id:` shown for that set in the ACTIVE WORKOUT SESSION context (the current-workout block injected each turn); for a FINISHED workout, the `id` of that set in get_session_detail's `setRefs` (read that workout first; never guess an id or reuse one from memory). A FINISHED workout's card names the workout's date. — and the new rir. Send rir as null to CLEAR the RIR. The app re-reads the set when the user confirms, so if it was deleted meanwhile nothing is written.",
                parametersJSON: #"{"type":"object","properties":{"setId":{"type":"string","description":"The existing WorkoutSet id (UUID) — the `id:` shown for the set in the ACTIVE WORKOUT SESSION context, or, for a FINISHED workout, the `id` in get_session_detail's `setRefs`."},"rir":{"type":["integer","null"],"description":"New reps-in-reserve; null clears it."}},"required":["setId","rir"],"additionalProperties":false}"#)),
        Descriptor(
            command: .updateSet,
            name: "edit_set",
            schema: LLMToolSchema(
                name: "edit_set",
                description: "Prepare to edit ONE existing logged set — change any of its load, reps, or set kind (working/warmup). This does NOT write — it shows the user a confirmation card naming the set and the change, which they must tap to apply. Pass the set's id — for the workout in progress, the `id:` shown for that set in the ACTIVE WORKOUT SESSION context (the current-workout block injected each turn); for a FINISHED workout, the `id` of that set in get_session_detail's `setRefs` (read that workout first; never guess an id or reuse one from memory). A FINISHED workout's card names the workout's date. — and ONLY the fields you are changing; omit the rest. Load is loadKg (kilograms, the app's internal unit). It works on any set that carries a kilogram load: a barbell/external lift AND a BODYWEIGHT-ADDED lift (Dip, Pull-up) — a bodyweight-added set's ADDED weight IS a kilogram load you edit the same way. To change a Dip/Pull-up added weight, pass the new loadKg ONLY and do NOT pass a load type/mode. You CANNOT change a set's load TYPE here (barbell ↔ machine-stack ↔ band); leave loadMode off, or pass it equal to the set's current mode. Machine-stack and band sets have no kilogram load, so loadKg does not apply to them. To change RIR use change_set_rir instead. The app re-reads the set on confirm; if it was deleted meanwhile nothing is written.",
                parametersJSON: #"{"type":"object","properties":{"setId":{"type":"string","description":"The existing WorkoutSet id (UUID) — the `id:` shown for the set in the ACTIVE WORKOUT SESSION context, or, for a FINISHED workout, the `id` in get_session_detail's `setRefs`."},"loadKg":{"type":"number","description":"New load in KILOGRAMS; same load type only. Omit to leave the load unchanged."},"reps":{"type":"integer","description":"New rep count. Omit to leave reps unchanged."},"setKind":{"type":"string","enum":["working","warmup"],"description":"New set kind. Omit to leave it unchanged."},"loadMode":{"type":"string","description":"Optional; if given it MUST equal the set's current mode. Changing mode is not supported."}},"required":["setId"],"additionalProperties":false}"#)),
        Descriptor(
            command: .deleteSet,
            name: "delete_set",
            schema: LLMToolSchema(
                name: "delete_set",
                description: "Prepare to DELETE ONE existing logged set. This does NOT write — it shows the user a confirmation card naming the exact set (exercise, load × reps, and its position) which they must tap to apply. Deleting cannot be undone from chat, so the card names the full target. Pass only the set's id — for the workout in progress, the `id:` shown for that set in the ACTIVE WORKOUT SESSION context (the current-workout block injected each turn); for a FINISHED workout, the `id` of that set in get_session_detail's `setRefs` (read that workout first; never guess an id or reuse one from memory). A FINISHED workout's card names the workout's date. In a FINISHED workout the only set of an exercise variation cannot be deleted here; the app refuses it and names History. The app re-reads the set on confirm; if it was already deleted nothing happens.",
                parametersJSON: #"{"type":"object","properties":{"setId":{"type":"string","description":"The existing WorkoutSet id (UUID) to delete — the `id:` shown for the set in the ACTIVE WORKOUT SESSION context, or, for a FINISHED workout, the `id` in get_session_detail's `setRefs`."}},"required":["setId"],"additionalProperties":false}"#)),
        Descriptor(
            command: .startSession,
            name: "start_session",
            schema: LLMToolSchema(
                name: "start_session",
                description: "Prepare to START a new workout session for today. This does NOT write — it shows the user a confirmation card they must tap to apply. The app stamps today's date and snapshots the user's bodyweight. There can be only ONE active session at a time: if one is already active this reports that instead of offering to start another. After the user confirms, later tools (e.g. log_set) can target the now-active session. TO COPY a past workout: FIRST read it with get_session_detail, THEN call start_session with sourceSessionId set to that session's id — the app builds the copy plan from the source's sets and, after each set you log is confirmed, tells you the EXACT next set to log (its variation, set-type, reps, load, and RIR). Just propose each set exactly as instructed; do NOT re-derive, guess, or collapse the plan. A copy reproduces the source workout set-for-set: CHANGING a source set as it is copied (a different RIR, load, reps, set-type or variation) is NOT supported. If the user asks to copy WITH such a change, tell them plainly the copy reproduces each source set exactly and that change can't be part of it — do NOT agree to it, do NOT claim it was applied, and do NOT offer to do it after the copy finishes (a finished workout can't be edited). An EXTRA set the user asks for IS supported: log it as an extra — it is saved outside the copy, and the copy stays where it is. Skipping a source set happens ONLY through the \"Skip this set\" button, shown when a set can't be copied. A SESSION-LEVEL note to save when finishing the copy is DIFFERENT — it is NOT a per-set change and IS supported: if the user asks to add a note, agree, and include it as finish_session's note when you finish the copy. Omit sourceSessionId for a normal fresh workout.",
                parametersJSON: #"{"type":"object","properties":{"sourceSessionId":{"type":"string","description":"OPTIONAL. To COPY a past workout, pass its WorkoutSession id (UUID, e.g. from get_session_detail); omit for a normal fresh start."}},"additionalProperties":false}"#)),
        Descriptor(
            command: .finishSession,
            name: "finish_session",
            schema: LLMToolSchema(
                name: "finish_session",
                description: "Prepare to FINISH (end) a workout session, OPTIONALLY with a session note. This does NOT write — it shows the user a confirmation card naming the session (its date and how many sets are logged), plus the verbatim note if you pass one, which they must tap to apply. Pass the session's id (the active session's id, e.g. from the active-session context). Pass `note` ONLY when the user asked to add a note to this workout (a whole-workout remark like \"felt strong today\"); it is TEXT only — you cannot attach a voice recording. Omit `note` for a plain finish. The app re-reads the session on confirm: if it was deleted or is already finished meanwhile, nothing is written.",
                parametersJSON: #"{"type":"object","properties":{"sessionId":{"type":"string","description":"The WorkoutSession id (UUID) to finish."},"note":{"type":"string","description":"Optional whole-session note TEXT to save when finishing. Omit for a plain finish."}},"required":["sessionId"],"additionalProperties":false}"#)),
        Descriptor(
            command: .deleteSession,
            name: "discard_session",
            schema: LLMToolSchema(
                name: "discard_session",
                description: "Prepare to DISCARD (permanently delete) the user's ACTIVE workout session — its sets, notes, and voice recordings are erased and CANNOT be recovered. This does NOT delete immediately — it shows the user a confirmation card naming the session (its date and how many sets will be deleted) which they must tap to apply. Use this ONLY to THROW AWAY the ACTIVE workout; to KEEP a workout, use finish_session instead. Finished/past workouts cannot be discarded from chat. Pass the active session's id (e.g. from the active-session context). The app re-reads the session on confirm: if it was already deleted or finished, nothing happens.",
                parametersJSON: #"{"type":"object","properties":{"sessionId":{"type":"string","description":"The ACTIVE WorkoutSession id (UUID) to discard."}},"required":["sessionId"],"additionalProperties":false}"#)),
        Descriptor(
            command: .updateNoteText,
            name: "write_exercise_note",
            schema: LLMToolSchema(
                name: "write_exercise_note",
                description: "Prepare to write, replace, or CLEAR the TEXT note on ONE exercise in the user's ACTIVE workout. This does NOT write — it shows the user a confirmation card with the exact text (or the clear), which they must tap to apply. Only the ACTIVE workout's notes can be written (past workouts are read-only). Target the note by the (sessionId, exerciseId, variationKey) triple: pass the active session's id (from the active-session context), the exercise id (resolve a spoken exercise name with resolve_exercise), and its canonical variationKey — the value shown in brackets for that exercise in the ACTIVE WORKOUT SESSION context block (e.g. for `Deadlift [deadlift|bar_type=standard]` pass `deadlift|bar_type=standard`); pass it EXACTLY as shown, since the note is only visible in the app under that exact key. Pass the new note text; pass an EMPTY string to CLEAR the note. If the note also has a voice recording, clearing removes only the TEXT and KEEPS the recording. The app re-reads the note on confirm.",
                parametersJSON: #"{"type":"object","properties":{"sessionId":{"type":"string","description":"The ACTIVE WorkoutSession id (UUID)."},"exerciseId":{"type":"string"},"variationKey":{"type":"string","description":"The canonical variation key for the note — the value shown in brackets for the exercise in the ACTIVE WORKOUT SESSION context, passed EXACTLY as shown."},"text":{"type":"string","description":"The note text to save; an empty string CLEARS the note."}},"required":["sessionId","exerciseId","variationKey","text"],"additionalProperties":false}"#)),
        Descriptor(
            command: .logBodyweight,
            name: "log_bodyweight",
            schema: LLMToolSchema(
                name: "log_bodyweight",
                description: "Prepare to log the user's CURRENT body weight as a new weigh-in, dated NOW. This does NOT write — it shows the user a confirmation card they must tap to apply. Pass `weight` as the number in the USER'S OWN unit (their display unit — kg or lb per Settings; call get_settings if unsure which). The app stamps the time as now — you CANNOT backdate, and you cannot edit or delete a past weigh-in here. There is no note.",
                parametersJSON: #"{"type":"object","properties":{"weight":{"type":"number","description":"Body weight in the user's display unit (kg or lb per Settings)."}},"required":["weight"],"additionalProperties":false}"#)),
        Descriptor(
            command: .createRoutine,
            name: "create_routine",
            schema: LLMToolSchema(
                name: "create_routine",
                description: "Prepare to CREATE a new, empty workout routine (a reusable template). This does NOT write — it shows the user a confirmation card naming the routine, which they must tap to apply. Pass the routine name. Routine names must be UNIQUE (compared ignoring letter case, spaces and punctuation): if a routine with that name already exists this is refused and the reply names it — add exercises to that existing routine (add_entry, using its id from the reply or list_routines) instead of creating another. The routine starts with no exercises; entries are added separately. A routine is a TEMPLATE only — it holds no logged sets and no performance data.",
                parametersJSON: #"{"type":"object","properties":{"name":{"type":"string","description":"The new routine's name."}},"required":["name"],"additionalProperties":false}"#)),
        Descriptor(
            command: .renameRoutine,
            name: "rename_routine",
            schema: LLMToolSchema(
                name: "rename_routine",
                description: "Prepare to RENAME an existing workout routine. This does NOT write — it shows the user a confirmation card naming the old and new name, which they must tap to apply. Pass the routine's id (from list_routines) and the new name. Routine names must be UNIQUE (ignoring letter case, spaces and punctuation): renaming to ANOTHER routine's name is refused and the reply names that routine — offer to add exercises to it instead; changing only the letter case of this routine's own name is fine. The app re-reads the routine on confirm; if it was deleted meanwhile nothing is written.",
                parametersJSON: #"{"type":"object","properties":{"routineId":{"type":"string","description":"The Routine id (UUID), from list_routines."},"newName":{"type":"string","description":"The new routine name."}},"required":["routineId","newName"],"additionalProperties":false}"#)),
        Descriptor(
            command: .deleteRoutine,
            name: "delete_routine",
            schema: LLMToolSchema(
                name: "delete_routine",
                description: "Prepare to DELETE an existing workout routine and all of its entries. This does NOT delete immediately — it shows the user a confirmation card naming the routine and how many entries will be removed, which they must tap to apply. Deleting a routine CANNOT be undone from chat. It removes only the TEMPLATE — it never touches logged workouts or history. Pass the routine's id (from list_routines). The app re-reads the routine on confirm; if it was already deleted nothing happens.",
                parametersJSON: #"{"type":"object","properties":{"routineId":{"type":"string","description":"The Routine id (UUID) to delete, from list_routines."}},"required":["routineId"],"additionalProperties":false}"#)),
        Descriptor(
            command: .reorderRoutines,
            name: "reorder_routines",
            schema: LLMToolSchema(
                name: "reorder_routines",
                description: "Prepare to REORDER the user's saved routines. This does NOT write — it shows the user a confirmation card listing the new order, which they must tap to apply. Pass orderedRoutineIds: the FULL list of every routine id (from list_routines) in the desired order. It MUST list each existing routine EXACTLY ONCE — no missing, extra, unknown, or duplicate ids — otherwise it is rejected and nothing changes. The app re-checks on confirm.",
                parametersJSON: #"{"type":"object","properties":{"orderedRoutineIds":{"type":"array","items":{"type":"string"},"description":"Every routine id (UUID) in the desired order — an exact permutation of the current routines."}},"required":["orderedRoutineIds"],"additionalProperties":false}"#)),
        Descriptor(
            command: .addRoutineEntry,
            name: "add_entry",
            schema: LLMToolSchema(
                name: "add_entry",
                description: "Prepare to ADD an exercise to a routine. This does NOT write — it shows the user a confirmation card naming the entry, which they must tap to apply. Pass the routine's id (from list_routines), the exercise id (resolve a spoken name with resolve_exercise FIRST — never guess an id), and `attributes`: the chosen option value for EVERY variation dimension of the exercise, e.g. {\"angle\":\"Incline\",\"equipment\":\"Barbell\"}. Every dimension must be chosen — an omitted dimension is NOT filled with a default; the entry is refused and the reply names the exercise's dimensions and options. Use the dimension keys and options from resolve_exercise's match. Unless the user (or a CONTINUATION note) gave the exact option for every dimension: If the user did not say which option they want for a dimension, ASK before calling this tool — in ONE question that lists EACH dimension separately with its own options (e.g. \"Grip width: wide, standard or narrow? Grip direction: overhand, neutral or underhand?\"); never merge separate dimensions into one list, and never pick an option yourself — the order the options are listed in is not a preference. Do not treat an ordinary word (\"standard\", \"regular\", \"normal\") as a dimension choice unless the user clearly meant that dimension. A routine has no workout to borrow a variation from, so when an option was not given, always ask. Pass {} (or omit attributes) for an exercise with no variations (e.g. Dip). Duplicate entries (same exercise+variation) are allowed. The app validates your option values against the exercise's real options and builds the canonical variation on confirm.",
                parametersJSON: #"{"type":"object","properties":{"routineId":{"type":"string","description":"The Routine id (UUID), from list_routines."},"exerciseId":{"type":"string","description":"The RESOLVED exercise id (use resolve_exercise first)."},"attributes":{"type":"object","additionalProperties":{"type":"string"},"description":"Chosen option value for EVERY variation dimension (e.g. {\"angle\":\"Incline\",\"equipment\":\"Barbell\"}); every dimension is required — none is defaulted; {} for no-variation exercises."}},"required":["routineId","exerciseId"],"additionalProperties":false}"#)),
        Descriptor(
            command: .removeRoutineEntry,
            name: "remove_entry",
            schema: LLMToolSchema(
                name: "remove_entry",
                description: "Prepare to REMOVE one exercise entry from a routine. This does NOT write — it shows the user a confirmation card naming the entry, which they must tap to apply. Pass BOTH the routine's id and the entry's id (both from list_routines — each entry carries its own id). Removing an entry cannot be undone from chat. The app re-reads the entry on confirm and verifies it belongs to that routine; if it was already removed nothing happens.",
                parametersJSON: #"{"type":"object","properties":{"routineId":{"type":"string","description":"The Routine id (UUID) the entry belongs to."},"entryId":{"type":"string","description":"The entry's id (UUID), from that routine's entries in list_routines."}},"required":["routineId","entryId"],"additionalProperties":false}"#)),
        Descriptor(
            command: .reorderRoutineEntries,
            name: "reorder_entries",
            schema: LLMToolSchema(
                name: "reorder_entries",
                description: "Prepare to REORDER the exercises within ONE routine. This does NOT write — it shows the user a confirmation card listing the new order, which they must tap to apply. Pass the routine's id and orderedEntryIds: the FULL list of THAT routine's entry ids (from list_routines) in the desired order. It MUST list each of the routine's entries EXACTLY ONCE — no missing, extra, duplicate, or foreign (from another routine) ids — otherwise it is rejected and nothing changes. The app re-checks on confirm.",
                parametersJSON: #"{"type":"object","properties":{"routineId":{"type":"string","description":"The Routine id (UUID)."},"orderedEntryIds":{"type":"array","items":{"type":"string"},"description":"Every entry id (UUID) of THIS routine in the desired order — an exact permutation of its current entries."}},"required":["routineId","orderedEntryIds"],"additionalProperties":false}"#)),
        Descriptor(
            command: .createCustomExercise,
            name: "create_custom_exercise",
            schema: LLMToolSchema(
                name: "create_custom_exercise",
                description: "Prepare to CREATE a new custom exercise (a user-defined exercise the logger can then use). This does NOT write — it shows the user a confirmation card, which they must tap to apply. Pass: name; loadKind (how load is expressed — one of: external = barbell/plate weight you log as a total; externalAdded = a bodyweight exercise you can add or assist weight on; stack = a pin-selected machine stack; band = a resistance band); optional dimensions (up to 2 variation axes, each an object with a `label` and an `options` array — the FIRST option is the default; omit dimensions entirely for an exercise with no variations); optional `increment` (the weight step) as the number in the USER'S OWN unit (their display unit — kg or lb per Settings; call get_settings if unsure which) — the app converts it; and optional restSeconds (seconds). The app accepts only what the custom-exercise screen allows: an increment of 1 to 100 lb in whole pounds, or 0.5 to 45 kg in steps of 0.5; a rest of 30 to 600 seconds in steps of 15 — anything else is refused. Names must be UNIQUE (compared ignoring letter case, spaces and punctuation, so \"Pullup\" = \"Pull-up\"): a name already used by another custom exercise — INCLUDING an archived one — or by a built-in exercise (Bench Press, Squat, Deadlift, Overhead Press, Pull-up, Dip) is refused and the reply names that exercise; use the existing exercise instead (unarchive it if it is archived) rather than creating another. A name that only contains a built-in word (e.g. \"Pull-up Assist Band\") is fine. The app validates the loadKind and options and builds the exercise on confirm.",
                parametersJSON: #"{"type":"object","properties":{"name":{"type":"string"},"loadKind":{"type":"string","enum":["external","externalAdded","stack","band"],"description":"external = barbell/plate (log total); externalAdded = bodyweight, can add/assist; stack = machine stack; band = resistance band."},"dimensions":{"type":"array","items":{"type":"object","properties":{"label":{"type":"string"},"options":{"type":"array","items":{"type":"string"}}},"required":["label","options"],"additionalProperties":false},"description":"Up to 2 variation axes; first option is the default. Omit for an exercise with no variations."},"increment":{"type":"number","description":"Optional weight increment in the user's display unit (kg or lb per Settings)."},"restSeconds":{"type":"integer","description":"Optional rest timer in seconds."}},"required":["name","loadKind"],"additionalProperties":false}"#)),
        Descriptor(
            command: .renameCustomExercise,
            name: "rename_custom_exercise",
            schema: LLMToolSchema(
                name: "rename_custom_exercise",
                description: "Prepare to RENAME a custom exercise. This does NOT write — it shows the user a confirmation card naming the old and new name, which they must tap to apply. Pass the exercise's id (resolve the spoken name with resolve_exercise FIRST) and the new name. Only custom (user-created) exercises can be renamed — a built-in exercise resolves to nothing here. Names must be UNIQUE (ignoring letter case, spaces and punctuation): renaming to the name of another custom exercise — including an archived one — or of a built-in exercise is refused and the reply names it; changing only the letter case or punctuation of this exercise's own name is fine. The app re-reads the exercise on confirm.",
                parametersJSON: #"{"type":"object","properties":{"exerciseId":{"type":"string","description":"The custom exercise id (use resolve_exercise first)."},"newName":{"type":"string"}},"required":["exerciseId","newName"],"additionalProperties":false}"#)),
        Descriptor(
            command: .setCustomExerciseDefaults,
            name: "set_custom_exercise_defaults",
            schema: LLMToolSchema(
                name: "set_custom_exercise_defaults",
                description: "Prepare to change a custom exercise's default weight increment and/or rest timer. This does NOT write — it shows the user a confirmation card, which they must tap to apply. Pass the exercise's id (resolve the name with resolve_exercise first) and ONLY the field(s) the user asked to change: `increment` as the number in the USER'S OWN unit (their display unit — kg or lb per Settings; call get_settings if unsure which) — the app converts it — and/or restSeconds (seconds). A field you omit keeps its current value; pass at least one. The app accepts only what the custom-exercise screen allows: an increment of 1 to 100 lb in whole pounds, or 0.5 to 45 kg in steps of 0.5; a rest of 30 to 600 seconds in steps of 15 — anything else is refused. Only custom exercises can be changed. The app re-reads the exercise on confirm.",
                parametersJSON: #"{"type":"object","properties":{"exerciseId":{"type":"string","description":"The custom exercise id (use resolve_exercise first)."},"increment":{"type":"number","description":"Optional weight increment in the user's display unit (kg or lb per Settings). Omit to keep the current one."},"restSeconds":{"type":"integer","description":"Optional rest timer in seconds. Omit to keep the current one."}},"required":["exerciseId"],"additionalProperties":false}"#)),
        Descriptor(
            command: .setCustomExerciseDimensions,
            name: "set_custom_exercise_dimensions",
            schema: LLMToolSchema(
                name: "set_custom_exercise_dimensions",
                description: "Prepare to REPLACE the variation axes (dimensions) of a custom exercise. This does NOT write — it shows the user a confirmation card, which they must tap to apply. Pass the exercise's id (resolve the name with resolve_exercise FIRST) and dimensions: up to 2 axes, each an object with a `label` and an `options` array (the FIRST option is the default); pass an empty array to remove all variations. IMPORTANT: variations can only be changed while the exercise has NO logged sets — once any set uses it, its variations are LOCKED (changing them would orphan that history) and this is refused. Only custom exercises can be changed. The app re-checks on confirm.",
                parametersJSON: #"{"type":"object","properties":{"exerciseId":{"type":"string","description":"The custom exercise id (use resolve_exercise first)."},"dimensions":{"type":"array","items":{"type":"object","properties":{"label":{"type":"string"},"options":{"type":"array","items":{"type":"string"}}},"required":["label","options"],"additionalProperties":false},"description":"Up to 2 variation axes; first option is the default. Empty array removes all variations."}},"required":["exerciseId","dimensions"],"additionalProperties":false}"#)),
        Descriptor(
            command: .setCustomExerciseLoadKind,
            name: "set_custom_exercise_loadKind",
            schema: LLMToolSchema(
                name: "set_custom_exercise_loadKind",
                description: "Prepare to change how a custom exercise's load is expressed (its load type). This does NOT write — it shows the user a confirmation card, which they must tap to apply. Pass the exercise's id (resolve the name with resolve_exercise FIRST) and loadKind (one of: external = barbell/plate weight logged as a total; externalAdded = a bodyweight exercise you can add or assist weight on; stack = a pin-selected machine stack; band = a resistance band). IMPORTANT: the load type can only be changed while the exercise has NO logged sets — once any set uses it, the load type is LOCKED (changing it would reinterpret that history) and this is refused. Only custom exercises can be changed. The app re-checks on confirm.",
                parametersJSON: #"{"type":"object","properties":{"exerciseId":{"type":"string","description":"The custom exercise id (use resolve_exercise first)."},"loadKind":{"type":"string","enum":["external","externalAdded","stack","band"],"description":"external = barbell/plate (log total); externalAdded = bodyweight, can add/assist; stack = machine stack; band = resistance band."}},"required":["exerciseId","loadKind"],"additionalProperties":false}"#)),
        Descriptor(
            command: .deleteCustomExercise,
            name: "delete_custom_exercise",
            schema: LLMToolSchema(
                name: "delete_custom_exercise",
                description: "Prepare to permanently DELETE a custom exercise. This does NOT delete immediately — it shows the user a confirmation card naming the exercise, which they must tap to apply. Deleting cannot be undone. Pass the exercise's id (resolve the name with resolve_exercise FIRST). An exercise can only be deleted while it has NO logged sets; if any set uses it, deletion is refused (to preserve that history) and the user is told to ARCHIVE it instead — call archive_custom_exercise if they want that. Only custom exercises can be deleted. The app re-checks on confirm.",
                parametersJSON: #"{"type":"object","properties":{"exerciseId":{"type":"string","description":"The custom exercise id (use resolve_exercise first)."}},"required":["exerciseId"],"additionalProperties":false}"#)),
        Descriptor(
            command: .archiveCustomExercise,
            name: "archive_custom_exercise",
            schema: LLMToolSchema(
                name: "archive_custom_exercise",
                description: "Prepare to ARCHIVE a custom exercise — hide it from the exercise picker while KEEPING all its logged history. This does NOT write — it shows the user a confirmation card, which they must tap to apply. Archiving is reversible (unarchive to bring it back) and always allowed, whether or not the exercise has logged sets. Use this instead of delete when an exercise has history. Pass the exercise's id (resolve the name with resolve_exercise FIRST). Only custom exercises can be archived. The app re-reads the exercise on confirm.",
                parametersJSON: #"{"type":"object","properties":{"exerciseId":{"type":"string","description":"The custom exercise id (use resolve_exercise first)."}},"required":["exerciseId"],"additionalProperties":false}"#)),
        Descriptor(
            command: .unarchiveCustomExercise,
            name: "unarchive_custom_exercise",
            schema: LLMToolSchema(
                name: "unarchive_custom_exercise",
                description: "Prepare to UNARCHIVE a custom exercise — return a previously archived exercise to the exercise picker. This does NOT write — it shows the user a confirmation card, which they must tap to apply. Pass the exercise's id (resolve the name with resolve_exercise FIRST). Only custom exercises can be unarchived. Names are UNIQUE, and an archived exercise keeps its name: if another exercise now has the same name (ignoring letter case, spaces and punctuation), or it matches a built-in exercise, unarchiving is refused and the reply names it — rename the other custom exercise first (rename_custom_exercise; for a built-in, rename this one instead), then unarchive. The app re-reads the exercise on confirm.",
                parametersJSON: #"{"type":"object","properties":{"exerciseId":{"type":"string","description":"The custom exercise id (use resolve_exercise first)."}},"required":["exerciseId"],"additionalProperties":false}"#))
    ]

    nonisolated var schemas: [LLMToolSchema] { Self.tools.map(\.schema) }

    /// True when this executor owns `name` (the composite uses it to route).
    nonisolated func handles(_ name: String) -> Bool { Self.tools.contains { $0.name == name } }

    func execute(name: String, argumentsJSON: String) async throws -> String {
        let args = (try? JSONSerialization.jsonObject(with: Data(argumentsJSON.utf8))) as? [String: Any] ?? [:]
        switch name {
        case "log_set":        return logSet(args)
        case "change_set_rir": return changeSetRIR(args)
        case "edit_set":       return editSet(args)
        case "delete_set":     return deleteSet(args)
        case "start_session":  return startSession(args)
        case "finish_session": return finishSession(args)
        case "discard_session": return discardSession(args)
        case "write_exercise_note": return writeExerciseNote(args)
        case "log_bodyweight": return logBodyweight(args)
        case "create_routine":  return createRoutine(args)
        case "rename_routine":  return renameRoutine(args)
        case "delete_routine":  return deleteRoutine(args)
        case "reorder_routines": return reorderRoutines(args)
        case "add_entry":       return addEntry(args)
        case "remove_entry":    return removeEntry(args)
        case "reorder_entries": return reorderEntries(args)
        case "create_custom_exercise": return createCustomExercise(args)
        case "rename_custom_exercise": return renameCustomExercise(args)
        case "set_custom_exercise_defaults": return setCustomExerciseDefaults(args)
        case "set_custom_exercise_dimensions": return setCustomExerciseDimensions(args)
        case "set_custom_exercise_loadKind": return setCustomExerciseLoadKind(args)
        case "delete_custom_exercise": return deleteCustomExercise(args)
        case "archive_custom_exercise": return archiveCustomExercise(args)
        case "unarchive_custom_exercise": return unarchiveCustomExercise(args)
        default:               return Self.json(["status": "error", "message": "unknown write tool '\(name)'"])
        }
    }

    /// finish_session (Family 2, Build 2b) — id-only target. Re-resolves NOW: gone → resolved `.rejected`
    /// ("no longer available"); resolved-but-not-active → `.rejected` ("already finished"); active → a pending
    /// confirm card naming the session (date + set count). Re-checked again on confirm.
    private func finishSession(_ args: [String: Any]) -> String {
        guard let sessionID = args["sessionId"] as? String, !sessionID.isEmpty else {
            return Self.json(["status": "error", "message": "finish_session needs sessionId"])
        }
        // OPTIONAL session note (shape (b)): trimmed like write_exercise_note; nil/empty → a plain finish. The
        // finish target carries it so propose + confirm agree; the discard offer never carries a note.
        let rawNote = args["note"] as? String
        let noteText = rawNote?.trimmingCharacters(in: .whitespacesAndNewlines)
        let note: String? = (noteText?.isEmpty == false) ? noteText : nil
        let target = SessionTargetArgs(sessionID: sessionID, note: note)
        guard let session = ConfirmedAgentWrite.resolveSession(target, in: context) else {
            let msg = ConfirmedAgentWrite.sessionGoneMessage
            sink.record(WriteProposal(command: .finishSession, payload: .finishSession(target), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "unavailable", "message": msg])
        }
        guard session.status == "active" else {
            let msg = ConfirmedAgentWrite.alreadyFinishedMessage
            sink.record(WriteProposal(command: .finishSession, payload: .finishSession(target), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "already_finished", "message": msg])
        }
        // SOFT empty-finish rule: a ZERO-set finish is still ALLOWED, but do not finish silently — emit the
        // TWO-card OFFER (finish-anyway + discard, both independent) and let the user choose. The finish-anyway
        // card carries the note (finishes WITH it); the discard card ignores it (a discarded session has no note).
        // A non-empty finish is unchanged (a single finish card). Each card re-checks on its own confirm.
        if WorkoutRepository(context: context).isSessionEmpty(session) {
            let finishSummary = ConfirmedAgentWrite.summaryForFinish(session: session, in: context, note: note)
            sink.record(WriteProposal(command: .finishSession, payload: .finishSession(target), summary: finishSummary))
            let discardTarget = SessionTargetArgs(sessionID: sessionID)   // discard never carries a note
            let discardSummary = ConfirmedAgentWrite.summaryForDiscard(session: session, in: context)
            sink.record(WriteProposal(command: .deleteSession, payload: .discardSession(discardTarget), summary: discardSummary))
            return Self.json(["status": "empty_choice", "message": ConfirmedAgentWrite.emptyFinishMessage])
        }
        let summary = ConfirmedAgentWrite.summaryForFinish(session: session, in: context, note: note)
        sink.record(WriteProposal(command: .finishSession, payload: .finishSession(target), summary: summary))
        return Self.json(["status": "awaiting_confirmation", "summary": summary])
    }

    /// discard_session (Family 2 — hard delete) — id-only target, ACTIVE-only. Re-resolves NOW: gone OR not
    /// active → resolved `.rejected` ("no longer available"); active → a DESTRUCTIVE confirm card naming the
    /// session (date + set count) and its irreversibility. Re-checked again on confirm.
    private func discardSession(_ args: [String: Any]) -> String {
        guard let sessionID = args["sessionId"] as? String, !sessionID.isEmpty else {
            return Self.json(["status": "error", "message": "discard_session needs sessionId"])
        }
        let target = SessionTargetArgs(sessionID: sessionID)
        guard let session = ConfirmedAgentWrite.resolveSession(target, in: context), session.status == "active" else {
            let msg = ConfirmedAgentWrite.sessionGoneMessage
            sink.record(WriteProposal(command: .deleteSession, payload: .discardSession(target), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "unavailable", "message": msg])
        }
        let summary = ConfirmedAgentWrite.summaryForDiscard(session: session, in: context)
        sink.record(WriteProposal(command: .deleteSession, payload: .discardSession(target), summary: summary))
        return Self.json(["status": "awaiting_confirmation", "summary": summary])
    }

    /// start_session (Family 2, Build 2a) — no args. Re-checks the one-active-max guard NOW: if a session is
    /// already active it records a RESOLVED no-write proposal (`.rejected`, "A workout is already active …"),
    /// so the user sees a card rather than a silent nothing. Else it records a pending confirm card naming
    /// today. The guard is re-checked AGAIN on confirm (a session may appear between propose and tap).
    private func startSession(_ args: [String: Any]) -> String {
        // Phase 5.3c: an OPTIONAL sourceSessionId makes this a COPY — carried on the proposal so the confirm
        // handler builds the per-set ledger from that source (D7). Absent = a normal fresh start, unchanged.
        let rawSource = (args["sourceSessionId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let startArgs = StartSessionArgs(sourceSessionID: (rawSource?.isEmpty == false) ? rawSource : nil)
        if let active = ConfirmedAgentWrite.activeSession(in: context) {
            let msg = ConfirmedAgentWrite.alreadyActiveMessage(active)
            sink.record(WriteProposal(command: .startSession, payload: .startSession(startArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "already_active", "message": msg])
        }
        // A COPY (sourceSessionId present) states what it will reproduce, read from the source session's own
        // sets (follow-up d); a normal fresh start keeps its exact prior summary (hard invariant, tested). Both
        // are displayed copy (LOCKED "agent RESULT strings are displayed copy") in the app's weekday-prefixed
        // date label, NOT the raw ISO dayKey.
        let summary: String
        if let source = startArgs.sourceSessionID {
            summary = ConfirmedAgentWrite.summaryForCopyStart(sourceID: source, in: context)
        } else {
            summary = "Start workout for today (\(SessionFormatting.dateLabel(Date())))"
        }
        sink.record(WriteProposal(command: .startSession, payload: .startSession(startArgs), summary: summary))
        return Self.json(["status": "awaiting_confirmation", "summary": summary])
    }

    /// write_exercise_note (Family 3, Build 3a-2) — target a note by the (session, exercise, variation) triple.
    /// Re-resolves NOW: session not an active writable target → resolved `.rejected` ("no longer available");
    /// empty text with no existing note → resolved `.rejected` ("no note to clear"); otherwise a pending confirm
    /// card whose summary shows the VERBATIM text (save) or the clear semantics. The proposal's `command` is a
    /// DISPLAY bucket for the card title/verb — `.deleteNote` for a clear, `.insertNote`/`.updateNoteText` for a
    /// save — while the actual executor op is chosen fresh on confirm by `confirmWriteExerciseNote` (which routes
    /// through the audio-aware `applyNoteText`). Re-checked again on confirm.
    private func writeExerciseNote(_ args: [String: Any]) -> String {
        guard let sessionID = args["sessionId"] as? String, !sessionID.isEmpty,
              let exerciseID = args["exerciseId"] as? String, !exerciseID.isEmpty,
              let variationKey = args["variationKey"] as? String, !variationKey.isEmpty,
              let rawText = args["text"] as? String
        else { return Self.json(["status": "error", "message": "write_exercise_note needs sessionId, exerciseId, variationKey, text"]) }

        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        let noteArgs = NoteWriteArgs(sessionID: sessionID, exerciseID: exerciseID,
                                     variationKey: variationKey, text: trimmed)

        guard let session = ConfirmedAgentWrite.resolveWritableNoteSession(sessionID, in: context) else {
            let msg = ConfirmedAgentWrite.noteSessionUnavailableMessage
            sink.record(WriteProposal(command: .updateNoteText, payload: .writeExerciseNote(noteArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "unavailable", "message": msg])
        }
        // Resolve-and-snap the model-supplied variationKey against the session's logged variations BEFORE the
        // card is built, so the card names the CANONICAL variation the note will land under (never a phantom
        // near-miss key). Ambiguity/none reject here with an actionable card; the same check re-runs at confirm.
        let snappedKey: String
        switch ConfirmedAgentWrite.canonicalNoteVariationKey(supplied: variationKey, sessionID: session.id,
                                                             exerciseID: exerciseID, in: context) {
        case .resolved(let key):
            snappedKey = key
        case .ambiguous(let keys):
            let msg = ConfirmedAgentWrite.noteAmbiguousVariationMessage(exerciseID: exerciseID, loggedKeys: keys)
            sink.record(WriteProposal(command: .updateNoteText, payload: .writeExerciseNote(noteArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "ambiguous", "message": msg])
        case .noneLogged:
            let msg = ConfirmedAgentWrite.noteNoVariationMessage(exerciseID: exerciseID)
            sink.record(WriteProposal(command: .updateNoteText, payload: .writeExerciseNote(noteArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "unavailable", "message": msg])
        }
        // The proposal carries the SNAPPED key so propose and confirm agree on the target.
        let snappedArgs = NoteWriteArgs(sessionID: sessionID, exerciseID: exerciseID,
                                        variationKey: snappedKey, text: trimmed)
        let existing = ConfirmedAgentWrite.resolveNote(sessionID: session.id, exerciseID: exerciseID,
                                                       variationKey: snappedKey, in: context)
        if existing == nil && trimmed.isEmpty {
            let msg = ConfirmedAgentWrite.noNoteToClearMessage
            sink.record(WriteProposal(command: .deleteNote, payload: .writeExerciseNote(snappedArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "empty", "message": msg])
        }
        // Display bucket for the card: a clear reads as .deleteNote (title "Clear this note?"); a save reads as
        // .insertNote (new) or .updateNoteText (existing). The real op is decided fresh on confirm.
        let command: WriteCommand = trimmed.isEmpty ? .deleteNote : (existing == nil ? .insertNote : .updateNoteText)
        let summary = ConfirmedAgentWrite.summaryForNoteWrite(exerciseID: exerciseID, variationKey: snappedKey,
                                                              trimmed: trimmed, existing: existing)
        sink.record(WriteProposal(command: command, payload: .writeExerciseNote(snappedArgs), summary: summary))
        return Self.json(["status": "awaiting_confirmation", "summary": summary])
    }

    /// log_bodyweight (Family 3, Build 3b) — append a weigh-in at now. `weight` arrives in the user's DISPLAY
    /// unit (mirroring the Settings weigh-in field); the tool converts to kg via the EXISTING
    /// `UnitConversion.fromDisplay` and stores kg (LOCKED, like every weight). There is no re-resolve target —
    /// a weigh-in always inserts — so the ONLY `.rejected` path is an INVALID value (`≤ 0` / non-finite, i.e.
    /// not a weight at all); MAGNITUDE is not gated (an unusually low/high value logs, with a caution on the
    /// card — see `summaryForBodyweight`). `loggedAt` is stamped at confirm (always now); never an argument.
    private func logBodyweight(_ args: [String: Any]) -> String {
        let raw: Double?
        if let d = args["weight"] as? Double { raw = d }
        else if let i = args["weight"] as? Int { raw = Double(i) }
        else { raw = nil }
        guard let value = raw else {
            return Self.json(["status": "error", "message": "log_bodyweight needs a numeric weight"])
        }
        let unit = displayUnitProvider.displayUnit
        let kg = UnitConversion.fromDisplay(value, unit: unit)
        guard ConfirmedAgentWrite.isLoggableBodyweightKg(kg) else {
            let msg = ConfirmedAgentWrite.bodyweightInvalidMessage
            sink.record(WriteProposal(command: .logBodyweight, payload: .logBodyweight(LogBodyweightArgs(weightKg: kg)),
                                      summary: msg, state: .rejected(msg)))
            return Self.json(["status": "unavailable", "message": msg])
        }
        let logArgs = LogBodyweightArgs(weightKg: kg)
        let summary = ConfirmedAgentWrite.summaryForBodyweight(weightKg: kg, displayUnit: unit)
        sink.record(WriteProposal(command: .logBodyweight, payload: .logBodyweight(logArgs), summary: summary))
        return Self.json(["status": "awaiting_confirmation", "summary": summary])
    }

    // MARK: - Routines (Family 4, B1)

    /// create_routine (B1) — no target to resolve. Validate the (trimmed) name; empty → a resolved `.rejected`
    /// card; a TAKEN name (`RoutineNameRule`) → refused to the model, NO card. Else a pending confirm card naming the
    /// routine. Re-checked on confirm.
    private func createRoutine(_ args: [String: Any]) -> String {
        guard let rawName = args["name"] as? String else {
            return Self.json(["status": "error", "message": "create_routine needs name"])
        }
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let createArgs = CreateRoutineArgs(name: name)
        guard !NameRule.isBlank(name) else {   // no letter/digit ("", "---") = no name (NameRule, 2026-10-02)
            let msg = ConfirmedAgentWrite.routineEmptyNameMessage
            sink.record(WriteProposal(command: .createRoutine, payload: .createRoutine(createArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "rejected", "message": msg])
        }
        // Unique-name rule (LOCKED 2026-10-01): a taken name is refused BACK TO THE MODEL with NO card (the log_set
        // pattern), carrying the existing routine's id so Coach can offer to add to it. Re-checked on confirm.
        if let existing = RoutineNameRule.conflict(for: name, among: ConfirmedAgentWrite.allRoutines(in: context)) {
            return Self.json(["status": "rejected",
                              "message": RoutineNameRule.agentCreateTakenMessage(existing: existing.name),
                              "existingRoutineId": existing.id.uuidString, "existingRoutineName": existing.name])
        }
        let summary = ConfirmedAgentWrite.summaryForCreateRoutine(name: name)
        sink.record(WriteProposal(command: .createRoutine, payload: .createRoutine(createArgs), summary: summary))
        return Self.json(["status": "awaiting_confirmation", "summary": summary])
    }

    /// rename_routine (B1) — re-resolve the id NOW (gone → `.rejected`), validate the new name (empty →
    /// `.rejected`); else a pending card naming old → new. Re-resolved + re-checked on confirm.
    private func renameRoutine(_ args: [String: Any]) -> String {
        guard let routineID = args["routineId"] as? String, !routineID.isEmpty,
              let rawName = args["newName"] as? String
        else { return Self.json(["status": "error", "message": "rename_routine needs routineId and newName"]) }
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let renameArgs = RenameRoutineArgs(routineID: routineID, newName: name)
        guard let routine = ConfirmedAgentWrite.resolveRoutine(RoutineTargetArgs(routineID: routineID), in: context) else {
            let msg = ConfirmedAgentWrite.routineGoneMessage
            sink.record(WriteProposal(command: .renameRoutine, payload: .renameRoutine(renameArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "unavailable", "message": msg])
        }
        guard !NameRule.isBlank(name) else {   // no letter/digit ("", "---") = no name (NameRule, 2026-10-02)
            let msg = ConfirmedAgentWrite.routineEmptyNameMessage
            sink.record(WriteProposal(command: .renameRoutine, payload: .renameRoutine(renameArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "rejected", "message": msg])
        }
        // Unique-name rule: ANOTHER routine's name is refused back to the model with NO card; this routine's OWN name
        // in a different letter case is not a conflict (excluded by id). Re-checked on confirm.
        if let existing = RoutineNameRule.conflict(for: name, excludingID: routine.id,
                                                   among: ConfirmedAgentWrite.allRoutines(in: context)) {
            return Self.json(["status": "rejected",
                              "message": RoutineNameRule.agentRenameTakenMessage(existing: existing.name),
                              "existingRoutineId": existing.id.uuidString, "existingRoutineName": existing.name])
        }
        let summary = ConfirmedAgentWrite.summaryForRenameRoutine(oldName: routine.name, newName: name)
        sink.record(WriteProposal(command: .renameRoutine, payload: .renameRoutine(renameArgs), summary: summary))
        return Self.json(["status": "awaiting_confirmation", "summary": summary])
    }

    /// delete_routine (B1) — DESTRUCTIVE. Re-resolve NOW (gone → `.rejected`); the card names the routine + its
    /// entry count and states irreversibility. Re-resolved + re-checked on confirm.
    private func deleteRoutine(_ args: [String: Any]) -> String {
        guard let routineID = args["routineId"] as? String, !routineID.isEmpty else {
            return Self.json(["status": "error", "message": "delete_routine needs routineId"])
        }
        let target = RoutineTargetArgs(routineID: routineID)
        guard let routine = ConfirmedAgentWrite.resolveRoutine(target, in: context) else {
            let msg = ConfirmedAgentWrite.routineGoneMessage
            sink.record(WriteProposal(command: .deleteRoutine, payload: .deleteRoutine(target), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "unavailable", "message": msg])
        }
        let summary = ConfirmedAgentWrite.summaryForDeleteRoutine(routine, in: context)
        sink.record(WriteProposal(command: .deleteRoutine, payload: .deleteRoutine(target), summary: summary))
        return Self.json(["status": "awaiting_confirmation", "summary": summary])
    }

    /// reorder_routines (B1) — the permutation guard (`ConfirmedAgentWrite.resolveReorder`) is enforced here up
    /// front so the model hears a reject NOW, and is re-run at confirm. A non-permutation (missing / extra /
    /// unknown / duplicate id) → a resolved `.rejected` card, NO write. Else the card lists the new order by name.
    private func reorderRoutines(_ args: [String: Any]) -> String {
        guard let ids = args["orderedRoutineIds"] as? [String], !ids.isEmpty else {
            return Self.json(["status": "error", "message": "reorder_routines needs orderedRoutineIds"])
        }
        let reorderArgs = ReorderRoutinesArgs(orderedRoutineIDs: ids)
        switch ConfirmedAgentWrite.resolveReorder(reorderArgs, in: context) {
        case .rejected(let msg):
            sink.record(WriteProposal(command: .reorderRoutines, payload: .reorderRoutines(reorderArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "rejected", "message": msg])
        case .ordered(let routines):
            let summary = ConfirmedAgentWrite.summaryForReorderRoutines(routines)
            sink.record(WriteProposal(command: .reorderRoutines, payload: .reorderRoutines(reorderArgs), summary: summary))
            return Self.json(["status": "awaiting_confirmation", "summary": summary])
        }
    }

    // MARK: - Routine entries (Family 4, B2)

    /// add_entry (B2) — re-resolve the parent routine (gone → `.rejected`), run the attributes→key pipeline
    /// (`RoutineEntryKeyBuilder` → the shared `VariationKeyValidator`: unknown exercise / unknown or MISSING
    /// dimension / illegal value → `.rejected` — never default-filled; the model never authors the key), else a
    /// pending confirm card naming the entry. Re-checked on confirm.
    private func addEntry(_ args: [String: Any]) -> String {
        guard let routineID = args["routineId"] as? String, !routineID.isEmpty,
              let exerciseID = args["exerciseId"] as? String, !exerciseID.isEmpty
        else { return Self.json(["status": "error", "message": "add_entry needs routineId and exerciseId"]) }
        let attributes = (args["attributes"] as? [String: String]) ?? [:]
        let addArgs = AddEntryArgs(routineID: routineID, exerciseID: exerciseID, attributes: attributes)
        guard let routine = ConfirmedAgentWrite.resolveRoutine(RoutineTargetArgs(routineID: routineID), in: context) else {
            let msg = ConfirmedAgentWrite.routineGoneMessage
            sink.record(WriteProposal(command: .addRoutineEntry, payload: .addEntry(addArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "unavailable", "message": msg])
        }
        switch RoutineEntryKeyBuilder.build(exerciseID: exerciseID, attributes: attributes) {
        case .rejected(let msg):
            sink.record(WriteProposal(command: .addRoutineEntry, payload: .addEntry(addArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "rejected", "message": msg])
        case .built(let variationKey):
            let summary = ConfirmedAgentWrite.summaryForAddEntry(routine: routine, exerciseID: exerciseID, variationKey: variationKey)
            sink.record(WriteProposal(command: .addRoutineEntry, payload: .addEntry(addArgs), summary: summary))
            return Self.json(["status": "awaiting_confirmation", "summary": summary])
        }
    }

    /// remove_entry (B2) — re-resolve the entry AND enforce the cross-routine scoping guard (the entry must
    /// belong to the named routine). Gone / mismatch → `.rejected` card, no write. Re-checked on confirm.
    private func removeEntry(_ args: [String: Any]) -> String {
        guard let routineID = args["routineId"] as? String, !routineID.isEmpty,
              let entryID = args["entryId"] as? String, !entryID.isEmpty
        else { return Self.json(["status": "error", "message": "remove_entry needs routineId and entryId"]) }
        let rmArgs = RemoveEntryArgs(routineID: routineID, entryID: entryID)
        guard let entry = ConfirmedAgentWrite.resolveRoutineEntry(entryID, in: context),
              let routineUUID = UUID(uuidString: routineID), entry.routineID == routineUUID,
              let routine = ConfirmedAgentWrite.resolveRoutine(RoutineTargetArgs(routineID: routineID), in: context)
        else {
            let msg = ConfirmedAgentWrite.routineEntryGoneMessage
            sink.record(WriteProposal(command: .removeRoutineEntry, payload: .removeEntry(rmArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "unavailable", "message": msg])
        }
        let summary = ConfirmedAgentWrite.summaryForRemoveEntry(routine: routine, entry: entry)
        sink.record(WriteProposal(command: .removeRoutineEntry, payload: .removeEntry(rmArgs), summary: summary))
        return Self.json(["status": "awaiting_confirmation", "summary": summary])
    }

    /// reorder_entries (B2) — the per-routine permutation guard (`ConfirmedAgentWrite.resolveReorderEntries`)
    /// is enforced up front so the model hears a reject NOW, and re-run on confirm. Gone routine / missing /
    /// extra / duplicate / foreign id → `.rejected` card, no write. Else the card lists the new order by label.
    private func reorderEntries(_ args: [String: Any]) -> String {
        guard let routineID = args["routineId"] as? String, !routineID.isEmpty,
              let ids = args["orderedEntryIds"] as? [String], !ids.isEmpty
        else { return Self.json(["status": "error", "message": "reorder_entries needs routineId and orderedEntryIds"]) }
        let reArgs = ReorderEntriesArgs(routineID: routineID, orderedEntryIDs: ids)
        switch ConfirmedAgentWrite.resolveReorderEntries(reArgs, in: context) {
        case .rejected(let msg):
            sink.record(WriteProposal(command: .reorderRoutineEntries, payload: .reorderEntries(reArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "rejected", "message": msg])
        case .ordered(let entries):
            let summary = ConfirmedAgentWrite.summaryForReorderEntries(entries)
            sink.record(WriteProposal(command: .reorderRoutineEntries, payload: .reorderEntries(reArgs), summary: summary))
            return Self.json(["status": "awaiting_confirmation", "summary": summary])
        }
    }

    // MARK: - Custom exercises — FREE edits (Family 4, B3)

    /// create_custom_exercise (B3) — NO resolve (makes a new one). Validates via the pure
    /// `CustomExerciseCreateValidator` (name / loadKind / dimensions / defaults; loadType DERIVED). A validation
    /// failure → a resolved `.rejected` card; else a pending confirm card. Re-validated on confirm.
    private func createCustomExercise(_ args: [String: Any]) -> String {
        guard let name = args["name"] as? String, let loadKind = args["loadKind"] as? String else {
            return Self.json(["status": "error", "message": "create_custom_exercise needs name and loadKind"])
        }
        var dimRows: [CustomExerciseCreateValidator.DimRow] = []
        if let raw = args["dimensions"] as? [[String: Any]] {
            for d in raw {
                let label = (d["label"] as? String) ?? ""
                let options = (d["options"] as? [String]) ?? []
                dimRows.append(CustomExerciseCreateValidator.DimRow(label: label, options: options))
            }
        }
        let unit = displayUnitProvider.displayUnit
        let increment = Self.number(args["increment"])
        let rest = Self.seconds(args["restSeconds"])
        let createArgs = CreateCustomExerciseArgs(name: name, loadKind: loadKind, dimensions: dimRows,
                                                  increment: increment, restSeconds: rest.whole, displayUnit: unit)
        if rest.fractional {
            let msg = CustomExerciseCreateValidator.restRangeMessage
            sink.record(WriteProposal(command: .createCustomExercise, payload: .createCustomExercise(createArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "rejected", "message": msg])
        }
        switch CustomExerciseCreateValidator.validate(name: name, loadKind: loadKind, dimensions: dimRows,
                                                      increment: increment, restSeconds: rest.whole, displayUnit: unit) {
        case .rejected(let msg):
            sink.record(WriteProposal(command: .createCustomExercise, payload: .createCustomExercise(createArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "rejected", "message": msg])
        case .valid(let v):
            // Unique-name rule (2026-10-02): a name held by another custom exercise (active OR archived) or by a
            // built-in is refused BACK TO THE MODEL with NO card, naming what holds it so Coach can use that instead.
            if let holder = CustomExerciseNameRule.clash(for: v.name,
                                                         customs: ConfirmedAgentWrite.allCustomExercises(in: context)) {
                return Self.nameTakenRefusal(CustomExerciseNameRule.agentCreateTakenMessage(holder), holder)
            }
            // The card shows the defaults only when the user gave one (both resulting values, in their unit).
            let summary = ConfirmedAgentWrite.summaryForCreateCustomExercise(
                v, defaultsIn: (increment != nil || rest.whole != nil) ? unit : nil)
            sink.record(WriteProposal(command: .createCustomExercise, payload: .createCustomExercise(createArgs), summary: summary))
            return Self.json(["status": "awaiting_confirmation", "summary": summary])
        }
    }

    /// rename_custom_exercise (B3) — re-resolve the custom exercise (gone / bundled id → `.rejected`), trim the
    /// new name (empty → `.rejected`); else a pending card naming old → new. Re-checked on confirm.
    private func renameCustomExercise(_ args: [String: Any]) -> String {
        guard let exerciseID = args["exerciseId"] as? String, !exerciseID.isEmpty,
              let rawName = args["newName"] as? String
        else { return Self.json(["status": "error", "message": "rename_custom_exercise needs exerciseId and newName"]) }
        let renameArgs = RenameCustomExerciseArgs(exerciseID: exerciseID, newName: rawName)
        guard let ex = ConfirmedAgentWrite.resolveCustomExercise(exerciseID, in: context) else {
            let msg = ConfirmedAgentWrite.customExerciseGoneMessage
            sink.record(WriteProposal(command: .renameCustomExercise, payload: .renameCustomExercise(renameArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "unavailable", "message": msg])
        }
        guard let name = CustomExerciseInput.trimmedName(rawName) else {
            let msg = CustomExerciseCreateValidator.emptyNameMessage
            sink.record(WriteProposal(command: .renameCustomExercise, payload: .renameCustomExercise(renameArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "rejected", "message": msg])
        }
        // Unique-name rule: another exercise's (or a built-in's) name is refused with NO card; this exercise's OWN name
        // in another case or spelling is not a conflict (excluded by id). Re-checked on confirm.
        if let holder = CustomExerciseNameRule.clash(for: name, excludingID: ex.id,
                                                     customs: ConfirmedAgentWrite.allCustomExercises(in: context)) {
            return Self.nameTakenRefusal(CustomExerciseNameRule.agentRenameTakenMessage(holder), holder)
        }
        let summary = ConfirmedAgentWrite.summaryForRenameCustomExercise(oldName: ex.name, newName: name)
        sink.record(WriteProposal(command: .renameCustomExercise, payload: .renameCustomExercise(renameArgs), summary: summary))
        return Self.json(["status": "awaiting_confirmation", "summary": summary])
    }

    /// set_custom_exercise_defaults (B3; follow-up bg) — `increment` (in the user's display unit) and `restSeconds` are
    /// each optional, at least one required (neither → an error, no card). Re-resolve (gone / bundled id → `.rejected`),
    /// check the screen's ranges in the display unit (`.rejected` with the exact line), keep an omitted field at its
    /// STORED value; else a pending card showing both resulting values. Re-checked on confirm.
    private func setCustomExerciseDefaults(_ args: [String: Any]) -> String {
        guard let exerciseID = args["exerciseId"] as? String, !exerciseID.isEmpty else {
            return Self.json(["status": "error", "message": "set_custom_exercise_defaults needs exerciseId"])
        }
        let increment = Self.number(args["increment"])
        let rest = Self.seconds(args["restSeconds"])
        guard increment != nil || rest.given else {
            return Self.json(["status": "error",
                              "message": "set_custom_exercise_defaults needs increment or restSeconds — pass the one the user asked to change"])
        }
        let unit = displayUnitProvider.displayUnit
        let defArgs = SetCustomExerciseDefaultsArgs(exerciseID: exerciseID, increment: increment,
                                                    restSeconds: rest.whole, displayUnit: unit)
        guard let ex = ConfirmedAgentWrite.resolveCustomExercise(exerciseID, in: context) else {
            let msg = ConfirmedAgentWrite.customExerciseGoneMessage
            sink.record(WriteProposal(command: .setCustomExerciseDefaults, payload: .setCustomExerciseDefaults(defArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "unavailable", "message": msg])
        }
        // A fractional rest (e.g. 90.5) is refused with the rest line, never truncated into range.
        let outcome: Result<(incrementKg: Double, restSeconds: Int), ConfirmedAgentWrite.DefaultsRefusal> = rest.fractional
            ? .failure(ConfirmedAgentWrite.DefaultsRefusal(message: CustomExerciseCreateValidator.restRangeMessage))
            : ConfirmedAgentWrite.resultingDefaults(defArgs, keeping: ex)
        let resulting: (incrementKg: Double, restSeconds: Int)
        switch outcome {
        case .failure(let refusal):
            let msg = refusal.message
            sink.record(WriteProposal(command: .setCustomExerciseDefaults, payload: .setCustomExerciseDefaults(defArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "rejected", "message": msg])
        case .success(let r):
            resulting = r
        }
        let summary = ConfirmedAgentWrite.summaryForCustomExerciseDefaults(
            ex, incrementKg: resulting.incrementKg, restSeconds: resulting.restSeconds, displayUnit: unit)
        sink.record(WriteProposal(command: .setCustomExerciseDefaults, payload: .setCustomExerciseDefaults(defArgs), summary: summary))
        return Self.json(["status": "awaiting_confirmation", "summary": summary])
    }

    /// A JSON number argument as a Double (an integer or a decimal), or nil when absent or not a number.
    private static func number(_ value: Any?) -> Double? {
        if let d = value as? Double { return d }
        if let i = value as? Int { return Double(i) }
        return nil
    }

    /// A seconds argument: a whole number, or a FRACTIONAL one (e.g. 90.5), which is refused rather than truncated.
    private static func seconds(_ value: Any?) -> (whole: Int?, fractional: Bool, given: Bool) {
        if let i = value as? Int { return (i, false, true) }
        if let d = value as? Double {
            return d == d.rounded() && abs(d) < Double(Int.max) ? (Int(d), false, true) : (nil, true, true)
        }
        return (nil, false, false)
    }

    // MARK: - Custom exercises — FROZEN edits (Family 4, B4)

    /// set_custom_exercise_dimensions (B4) — FREEZE-FIRST: resolve (gone / bundled id → `.rejected`), then read
    /// the LIVE reference count (≥1 → frozen `.rejected`, NO validation needed), else validate the rows
    /// (label-without-options → `.rejected`); a pending card otherwise. Re-checked on confirm.
    private func setCustomExerciseDimensions(_ args: [String: Any]) -> String {
        guard let exerciseID = args["exerciseId"] as? String, !exerciseID.isEmpty else {
            return Self.json(["status": "error", "message": "set_custom_exercise_dimensions needs exerciseId"])
        }
        var dimRows: [CustomExerciseCreateValidator.DimRow] = []
        if let raw = args["dimensions"] as? [[String: Any]] {
            for d in raw {
                let label = (d["label"] as? String) ?? ""
                let options = (d["options"] as? [String]) ?? []
                dimRows.append(CustomExerciseCreateValidator.DimRow(label: label, options: options))
            }
        }
        let dimArgs = SetCustomExerciseDimensionsArgs(exerciseID: exerciseID, dimensions: dimRows)
        guard let ex = ConfirmedAgentWrite.resolveCustomExercise(exerciseID, in: context) else {
            let msg = ConfirmedAgentWrite.customExerciseGoneMessage
            sink.record(WriteProposal(command: .setCustomExerciseDimensions, payload: .setCustomExerciseDimensions(dimArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "unavailable", "message": msg])
        }
        let refs = (try? ConfirmedAgentWrite.customExerciseReferenceCount(ex, in: context)) ?? 0
        guard refs == 0 else {
            let msg = ConfirmedAgentWrite.dimensionsFrozenMessage(name: ex.name, count: refs)
            sink.record(WriteProposal(command: .setCustomExerciseDimensions, payload: .setCustomExerciseDimensions(dimArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "rejected", "message": msg])
        }
        switch ConfirmedAgentWrite.resolveCustomExerciseDimensions(dimRows) {
        case .rejected(let msg):
            sink.record(WriteProposal(command: .setCustomExerciseDimensions, payload: .setCustomExerciseDimensions(dimArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "rejected", "message": msg])
        case .valid(let dims):
            let summary = ConfirmedAgentWrite.summaryForSetCustomExerciseDimensions(ex, dimensions: dims)
            sink.record(WriteProposal(command: .setCustomExerciseDimensions, payload: .setCustomExerciseDimensions(dimArgs), summary: summary))
            return Self.json(["status": "awaiting_confirmation", "summary": summary])
        }
    }

    /// set_custom_exercise_loadKind (B4) — FREEZE-FIRST: resolve (gone → `.rejected`), validate the kind (illegal →
    /// `.rejected`), read the LIVE reference count (≥1 → frozen `.rejected`), else a pending card. Re-checked on
    /// confirm, where the DERIVED loadType is set alongside loadKind (one save).
    private func setCustomExerciseLoadKind(_ args: [String: Any]) -> String {
        guard let exerciseID = args["exerciseId"] as? String, !exerciseID.isEmpty,
              let loadKind = args["loadKind"] as? String
        else { return Self.json(["status": "error", "message": "set_custom_exercise_loadKind needs exerciseId and loadKind"]) }
        let lkArgs = SetCustomExerciseLoadKindArgs(exerciseID: exerciseID, loadKind: loadKind)
        guard let ex = ConfirmedAgentWrite.resolveCustomExercise(exerciseID, in: context) else {
            let msg = ConfirmedAgentWrite.customExerciseGoneMessage
            sink.record(WriteProposal(command: .setCustomExerciseLoadKind, payload: .setCustomExerciseLoadKind(lkArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "unavailable", "message": msg])
        }
        guard LoadKind.isValid(loadKind) else {
            let msg = ConfirmedAgentWrite.customExerciseInvalidLoadKindMessage
            sink.record(WriteProposal(command: .setCustomExerciseLoadKind, payload: .setCustomExerciseLoadKind(lkArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "rejected", "message": msg])
        }
        let refs = (try? ConfirmedAgentWrite.customExerciseReferenceCount(ex, in: context)) ?? 0
        guard refs == 0 else {
            let msg = ConfirmedAgentWrite.loadKindFrozenMessage(name: ex.name, count: refs)
            sink.record(WriteProposal(command: .setCustomExerciseLoadKind, payload: .setCustomExerciseLoadKind(lkArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "rejected", "message": msg])
        }
        let summary = ConfirmedAgentWrite.summaryForSetCustomExerciseLoadKind(ex, newLoadKind: loadKind)
        sink.record(WriteProposal(command: .setCustomExerciseLoadKind, payload: .setCustomExerciseLoadKind(lkArgs), summary: summary))
        return Self.json(["status": "awaiting_confirmation", "summary": summary])
    }

    /// delete_custom_exercise (B4) — FREEZE-FIRST, REFUSE-AND-OFFER: resolve (gone → `.rejected`), read the LIVE
    /// reference count (≥1 → `.rejected` naming ARCHIVE — never auto-archive), else a DESTRUCTIVE-gravity card.
    /// Re-checked on confirm.
    private func deleteCustomExercise(_ args: [String: Any]) -> String {
        guard let exerciseID = args["exerciseId"] as? String, !exerciseID.isEmpty else {
            return Self.json(["status": "error", "message": "delete_custom_exercise needs exerciseId"])
        }
        let targetArgs = CustomExerciseTargetArgs(exerciseID: exerciseID)
        guard let ex = ConfirmedAgentWrite.resolveCustomExercise(exerciseID, in: context) else {
            let msg = ConfirmedAgentWrite.customExerciseGoneMessage
            sink.record(WriteProposal(command: .deleteCustomExercise, payload: .deleteCustomExercise(targetArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "unavailable", "message": msg])
        }
        let refs = (try? ConfirmedAgentWrite.customExerciseReferenceCount(ex, in: context)) ?? 0
        guard refs == 0 else {
            let msg = ConfirmedAgentWrite.deleteHasReferencesMessage(name: ex.name, count: refs)
            sink.record(WriteProposal(command: .deleteCustomExercise, payload: .deleteCustomExercise(targetArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "rejected", "message": msg])
        }
        let summary = ConfirmedAgentWrite.summaryForDeleteCustomExercise(ex)
        sink.record(WriteProposal(command: .deleteCustomExercise, payload: .deleteCustomExercise(targetArgs), summary: summary))
        return Self.json(["status": "awaiting_confirmation", "summary": summary])
    }

    /// archive_custom_exercise (B4) — NOT ref-gated (always allowed). Resolve (gone → `.rejected`), a normal
    /// confirm card. Re-checked on confirm.
    private func archiveCustomExercise(_ args: [String: Any]) -> String {
        guard let exerciseID = args["exerciseId"] as? String, !exerciseID.isEmpty else {
            return Self.json(["status": "error", "message": "archive_custom_exercise needs exerciseId"])
        }
        let targetArgs = CustomExerciseTargetArgs(exerciseID: exerciseID)
        guard let ex = ConfirmedAgentWrite.resolveCustomExercise(exerciseID, in: context) else {
            let msg = ConfirmedAgentWrite.customExerciseGoneMessage
            sink.record(WriteProposal(command: .archiveCustomExercise, payload: .archiveCustomExercise(targetArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "unavailable", "message": msg])
        }
        let summary = ConfirmedAgentWrite.summaryForArchiveCustomExercise(ex)
        sink.record(WriteProposal(command: .archiveCustomExercise, payload: .archiveCustomExercise(targetArgs), summary: summary))
        return Self.json(["status": "awaiting_confirmation", "summary": summary])
    }

    /// unarchive_custom_exercise (B4) — NOT ref-gated. Resolve (gone → `.rejected`), a normal confirm card.
    /// Re-checked on confirm.
    private func unarchiveCustomExercise(_ args: [String: Any]) -> String {
        guard let exerciseID = args["exerciseId"] as? String, !exerciseID.isEmpty else {
            return Self.json(["status": "error", "message": "unarchive_custom_exercise needs exerciseId"])
        }
        let targetArgs = CustomExerciseTargetArgs(exerciseID: exerciseID)
        guard let ex = ConfirmedAgentWrite.resolveCustomExercise(exerciseID, in: context) else {
            let msg = ConfirmedAgentWrite.customExerciseGoneMessage
            sink.record(WriteProposal(command: .unarchiveCustomExercise, payload: .unarchiveCustomExercise(targetArgs), summary: msg, state: .rejected(msg)))
            return Self.json(["status": "unavailable", "message": msg])
        }
        // Unique-name rule: unarchiving would put a TAKEN name back in the picker → refused with NO card; the message
        // names what holds the name and says to rename it first (never a dead end). Re-checked on confirm.
        if let holder = CustomExerciseNameRule.unarchiveClash(for: ex,
                                                              customs: ConfirmedAgentWrite.allCustomExercises(in: context)) {
            return Self.nameTakenRefusal(
                CustomExerciseNameRule.unarchiveRefusedMessage(exerciseName: ex.name, holder: holder), holder)
        }
        let summary = ConfirmedAgentWrite.summaryForUnarchiveCustomExercise(ex)
        sink.record(WriteProposal(command: .unarchiveCustomExercise, payload: .unarchiveCustomExercise(targetArgs), summary: summary))
        return Self.json(["status": "awaiting_confirmation", "summary": summary])
    }

    /// log_set (Slice 1) — validate ids, build the append args, record a proposal (no write).
    private func logSet(_ args: [String: Any]) -> String {
        guard let sessionID = args["sessionId"] as? String, !sessionID.isEmpty,
              let exerciseID = args["exerciseId"] as? String, !exerciseID.isEmpty,
              let variationKey = args["variationKey"] as? String, !variationKey.isEmpty,
              let reps = args["reps"] as? Int
        else { return Self.json(["status": "error", "message": "log_set needs sessionId, exerciseId, variationKey, reps"]) }

        let suppliedArgs = LogSetArgs(
            sessionID: sessionID, exerciseID: exerciseID, variationKey: variationKey,
            reps: reps, rir: args["rir"] as? Int, setKind: (args["setKind"] as? String) ?? "working",
            loadKg: args["loadKg"] as? Double)

        // Validate the ids up front so the model hears "unavailable" now, not only on the tap (NO card). A FINISHED
        // workout gets a card that names its date (`date`); a missing or active one is resolved exactly as before.
        let date = AgentPastWorkoutAdds.finishedDate(sessionID: sessionID, in: context)
        if case .failure(let error) = ConfirmedAgentWrite.resolve(suppliedArgs, in: context, finishedWorkout: date != nil) {
            return Self.json(["status": "unavailable", "message": String(describing: error)])
        }

        // Issue 1 step 1 — the variationKey, at PROPOSE time and BEFORE any card exists (add_entry's timing): a key
        // that changes MEANING (unknown dimension, invalid value, MISSING dimension — never default-filled) is
        // refused back to the model with every dimension + its options, so it can correct and retry this turn;
        // a key that differs only in FORMATTING (order, letter case) is tidied to the canonical form, which is
        // what gets recorded and stored. Unlike add_entry NO rejected card is recorded — a malformed key is the
        // model's to fix, so the user never sees a card for it. Re-checked on confirm (`confirmLogSet`).
        let canonicalKey: String
        switch VariationKeyValidator.validate(variationKey, exerciseID: exerciseID) {
        case .canonical(let key):
            canonicalKey = key
        case .refused(let refusal):
            return Self.jsonObject([
                "status": "rejected", "message": refusal.message, "exerciseId": exerciseID,
                "dimensions": refusal.dimensions.map { ["key": $0.key, "label": $0.label, "options": $0.options] },
            ])
        }
        let logArgs = LogSetArgs(
            sessionID: sessionID, exerciseID: exerciseID, variationKey: canonicalKey,
            reps: suppliedArgs.reps, rir: suppliedArgs.rir, setKind: suppliedArgs.setKind, loadKg: suppliedArgs.loadKg)
        // A FINISHED workout takes a set only for a variation it already has — matched by the canonical key, never by
        // exerciseID — else NO card and the add line.
        if date != nil, let uuid = UUID(uuidString: sessionID), let line = AgentPastWorkoutAdds.notInWorkoutLine(
            exerciseID: exerciseID, variationKey: canonicalKey, sessionID: uuid, in: context) {
            return Self.json(["status": "unavailable", "message": line])
        }
        let summary = AgentPastWorkoutSets.summary(date, ConfirmedAgentWrite.summary(
            for: logArgs, displayUnit: displayUnitProvider.displayUnit))
        sink.record(WriteProposal(command: .logSet, payload: .logSet(logArgs), summary: summary, finishedWorkoutDate: date))
        return Self.json(["status": "awaiting_confirmation", "summary": summary])
    }

    /// change_set_rir (Slice 3b-1a) — id-only target + new RIR (`rir` null/absent = clear). Re-resolves the
    /// set NOW so the card's summary reads the LIVE exercise/load/reps (never a snapshot); a set that is
    /// already gone at propose time returns `unavailable` rather than recording a doomed card.
    private func changeSetRIR(_ args: [String: Any]) -> String {
        guard let setID = args["setId"] as? String, !setID.isEmpty else {
            return Self.json(["status": "error", "message": "change_set_rir needs setId"])
        }
        let newRIR = args["rir"] as? Int   // null/absent → nil = clear the RIR
        let target = SetTargetArgs(setID: setID)
        let set: WorkoutSet, date: String?
        switch resolveSetForPropose(target) {
        case .found(let s, let d):       set = s; date = d
        case .refused(let result):       return result
        }
        let summary = AgentPastWorkoutSets.summary(date, ConfirmedAgentWrite.summaryForSetRIR(
            set: set, newRIR: newRIR, displayUnit: displayUnitProvider.displayUnit))
        sink.record(WriteProposal(command: .updateSetRIR, payload: .setRIR(SetRIRArgs(target: target, rir: newRIR)),
                                  summary: summary, finishedWorkoutDate: date))
        return Self.json(["status": "awaiting_confirmation", "summary": summary])
    }

    /// edit_set (Slice 3b-1b) — id-only target + a subset of {loadKg, reps, setKind, loadMode}. Re-resolves the
    /// set NOW so the card reads the LIVE state, and rejects a cross-mode change up front (a differing loadMode,
    /// or a kg load on a non-kg set) so the model hears "unavailable" rather than recording a doomed card.
    private func editSet(_ args: [String: Any]) -> String {
        guard let setID = args["setId"] as? String, !setID.isEmpty else {
            return Self.json(["status": "error", "message": "edit_set needs setId"])
        }
        let editArgs = SetEditArgs(
            target: SetTargetArgs(setID: setID),
            loadKg: args["loadKg"] as? Double, reps: args["reps"] as? Int,
            setKind: args["setKind"] as? String, loadMode: args["loadMode"] as? String)
        let set: WorkoutSet, date: String?
        switch resolveSetForPropose(editArgs.target) {
        case .found(let s, let d):       set = s; date = d
        case .refused(let result):       return result
        }
        // Cross-TYPE reject at propose time (mirrors confirmSetEdit): an EXPLICIT loadMode from a DIFFERENT
        // load family (barbell↔stack↔band), or a kg on a stack/band set. A bodyweight-added set's added-weight
        // edit (loadKg only) is SAME-family and is NOT rejected — the mode is derived from the set's family.
        let family = set.resolvedLoadMode.loadKindFamily
        if let requested = editArgs.loadMode, let reqMode = LoadMode(rawValue: requested),
           reqMode.loadKindFamily != family {
            return Self.json(["status": "error", "message": "cannot change load type: this set is \(set.resolvedLoadMode.rawValue)"])
        }
        if let editKg = editArgs.loadKg, !resolveLoadMode(loadKind: family, externalLoadKg: editKg).isKgBearing {
            return Self.json(["status": "error", "message": "this set (\(set.resolvedLoadMode.rawValue)) has no kilogram load to change"])
        }
        let summary = AgentPastWorkoutSets.summary(date, ConfirmedAgentWrite.summaryForSetEdit(
            set: set, args: editArgs, displayUnit: displayUnitProvider.displayUnit))
        sink.record(WriteProposal(command: .updateSet, payload: .editSet(editArgs), summary: summary, finishedWorkoutDate: date))
        return Self.json(["status": "awaiting_confirmation", "summary": summary])
    }

    /// delete_set (Slice 3b-1b) — id-only target. Re-resolves NOW; the card names the full target (exercise, load ×
    /// reps, position) — the safety while undo is deferred. A FINISHED workout's only set of a variation: NO card.
    private func deleteSet(_ args: [String: Any]) -> String {
        guard let setID = args["setId"] as? String, !setID.isEmpty else {
            return Self.json(["status": "error", "message": "delete_set needs setId"])
        }
        let target = SetTargetArgs(setID: setID)
        let set: WorkoutSet, date: String?
        switch resolveSetForPropose(target) {
        case .found(let s, let d):       set = s; date = d
        case .refused(let result):       return result
        }
        if date != nil, let line = AgentPastWorkoutSets.onlySetLine(for: set, in: context) {
            return Self.json(["status": "unavailable", "message": line])
        }
        let position = ConfirmedAgentWrite.setPosition(of: set, in: context)
        let summary = AgentPastWorkoutSets.summary(date, ConfirmedAgentWrite.summaryForSetDelete(
            set: set, position: position, displayUnit: displayUnitProvider.displayUnit))
        sink.record(WriteProposal(command: .deleteSet, payload: .deleteSet(target), summary: summary, finishedWorkoutDate: date))
        return Self.json(["status": "awaiting_confirmation", "summary": summary])
    }

    private enum SetProposeResolution {
        case found(WorkoutSet, String?)   // the set, and its FINISHED workout's date label (nil = the active workout)
        case refused(String)   // the tool result to return — NO card is recorded
    }

    /// The set tools' shared PROPOSE-time resolve (change_set_rir / edit_set / delete_set). A set that no longer
    /// exists → `unavailable` ("no set with id …"), no card. Otherwise the set, with its workout's date label when
    /// that workout has finished — the card then names the date (`WriteProposal.finishedWorkoutDate`).
    private func resolveSetForPropose(_ target: SetTargetArgs) -> SetProposeResolution {
        guard let found = AgentPastWorkoutSets.proposeTarget(target, in: context) else {
            return .refused(Self.json(["status": "unavailable", "message": "no set with id '\(target.setID)'"]))
        }
        return .found(found.set, found.finishedDate)
    }

    /// A tiny status-JSON helper (the write tools return the same three-state shape as the read `ToolResult`,
    /// plus `awaiting_confirmation`; kept local so the read registry stays untouched).
    private static func json(_ payload: [String: String]) -> String {
        (try? String(data: JSONSerialization.data(withJSONObject: payload), encoding: .utf8)) ?? "{}"
    }

    /// A custom-exercise name refusal (create / rename / unarchive): `rejected`, NO card, plus what holds the name — its
    /// id and name, and whether it is built-in or archived — so Coach can use (or unarchive) the existing exercise.
    private static func nameTakenRefusal(_ message: String, _ holder: CustomExerciseNameRule.Holder) -> String {
        jsonObject(["status": "rejected", "message": message,
                    "existingExerciseId": holder.id, "existingExerciseName": holder.name,
                    "existingIsBuiltIn": holder.isBuiltIn, "existingIsArchived": holder.isArchived])
    }

    /// The same envelope for a result that carries structured (non-string) fields — e.g. log_set's variation
    /// refusal, whose `dimensions` array lets the model rebuild the key. Sorted keys, so the bytes are stable.
    private static func jsonObject(_ payload: [String: Any]) -> String {
        (try? String(data: JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]), encoding: .utf8)) ?? "{}"
    }
}
