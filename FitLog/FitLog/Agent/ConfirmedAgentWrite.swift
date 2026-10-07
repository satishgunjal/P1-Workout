import Foundation
import SwiftData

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

/// Durable args for the routine-level agent writes (Family 4, B1). IDs + values only, never live objects —
/// the confirm-tap re-resolves an id to a live `Routine` exactly as the session/set tools do. None of these
/// touches an exercise or a variation (that is a later slice).
struct CreateRoutineArgs: Codable, Equatable {
    let name: String            // the new routine's name (trimmed at propose)
}
struct RoutineTargetArgs: Codable, Equatable {
    let routineID: String       // Routine.id as a UUID string — re-resolved fresh
}
struct RenameRoutineArgs: Codable, Equatable {
    let routineID: String
    let newName: String
}
struct ReorderRoutinesArgs: Codable, Equatable {
    let orderedRoutineIDs: [String]   // MUST be an EXACT permutation of the current routine id set
}

/// Durable args for the routine-ENTRY agent writes (Family 4, B2). IDs + option VALUES only — the model
/// supplies a RESOLVED exerciseID (via resolve_exercise) + chosen option values; Swift builds the
/// canonical variationKey (`RoutineEntryKeyBuilder`). The model never authors a key.
struct AddEntryArgs: Codable, Equatable {
    let routineID: String       // parent Routine.id
    let exerciseID: String      // RESOLVED catalog/custom id (never a raw spoken name)
    let attributes: [String: String]   // chosen option value for EVERY dimension; a missing one is REFUSED (never default-filled)
}
struct RemoveEntryArgs: Codable, Equatable {
    let routineID: String       // the routine the entry must belong to (cross-routine scoping guard)
    let entryID: String         // RoutineExercise.id
}
struct ReorderEntriesArgs: Codable, Equatable {
    let routineID: String
    let orderedEntryIDs: [String]   // MUST be an EXACT permutation of THIS routine's entry id set
}

/// Durable args for the custom-exercise "FREE" agent writes (Family 4, B3). The model supplies loadKind as
/// the enum rawValue + (label, options) dimension rows; Swift derives loadType + builds dimension keys (never
/// the model). rename/defaults target a RESOLVED custom id (via resolve_exercise).
struct CreateCustomExerciseArgs: Codable, Equatable {
    let name: String
    let loadKind: String        // enum rawValue: external | externalAdded | stack | band
    let dimensions: [CustomExerciseCreateValidator.DimRow]
    let increment: Double?      // in `displayUnit` (follow-up bg); omitted → repo default 2.5 kg
    let restSeconds: Int?       // omitted → repo default 120
    let displayUnit: String     // the user's display unit at propose — the unit `increment` is in
}
struct RenameCustomExerciseArgs: Codable, Equatable {
    let exerciseID: String      // CustomExercise.id ("custom_<uuid>"); a bundled id resolves to nil → gone
    let newName: String
}
struct SetCustomExerciseDefaultsArgs: Codable, Equatable {
    let exerciseID: String
    let increment: Double?      // in `displayUnit` (follow-up bg); nil = keep the stored increment
    let restSeconds: Int?       // nil = keep the stored rest
    let displayUnit: String     // the user's display unit at propose — the unit `increment` is in
}

/// Durable args for the custom-exercise FROZEN agent writes (Family 4, B4). All target a RESOLVED custom id
/// (via resolve_exercise); a bundled id resolves to nil → gone. set-dimensions carries (label, options) rows
/// (Swift builds the keys); set-loadKind carries the enum rawValue (Swift derives loadType). The
/// reference-count freeze is re-read LIVE at propose AND confirm — never from a model-supplied count.
struct SetCustomExerciseDimensionsArgs: Codable, Equatable {
    let exerciseID: String
    let dimensions: [CustomExerciseCreateValidator.DimRow]
}
struct SetCustomExerciseLoadKindArgs: Codable, Equatable {
    let exerciseID: String
    let loadKind: String        // enum rawValue: external | externalAdded | stack | band
}
/// Shared id-only target for delete / archive / unarchive (no other args).
struct CustomExerciseTargetArgs: Codable, Equatable {
    let exerciseID: String
}

/// Re-resolution failure — names WHAT was missing, never a force-unwrap or crash.
enum WriteResolveError: Error, CustomStringConvertible {
    case sessionNotFound(String)
    /// The target workout exists but is not ACTIVE (it has finished). A set write targets only the active workout.
    case sessionNotActive(String)
    case unknownExercise(String)
    /// The variationKey was refused by `VariationKeyValidator` (Issue 1, step 1); carries its displayed-copy reason.
    case invalidVariation(String)

    /// What the MODEL hears at propose time (an `unavailable` tool result). DISPLAYED COPY where the model may relay
    /// it: `sessionNotActive` is the approved finished-workout line.
    var description: String {
        switch self {
        case .sessionNotFound(let id): return "no workout session with id '\(id)'"
        case .sessionNotActive: return ConfirmedAgentWrite.workoutFinishedMessage
        case .unknownExercise(let id): return "unknown exercise '\(id)'"
        case .invalidVariation(let message): return message
        }
    }

    /// The rejected-card text when this error is thrown at CONFIRM (before any write) — so the card resolves to
    /// `.rejected` instead of staying pending behind a generic "Couldn't save" toast whose retry cannot succeed.
    /// nil = no approved user-facing line exists (`unknownExercise`), so the caller keeps its generic failure path.
    var confirmRejectionMessage: String? {
        switch self {
        case .sessionNotFound: return ConfirmedAgentWrite.workoutGoneMessage
        case .sessionNotActive: return ConfirmedAgentWrite.workoutFinishedMessage
        case .invalidVariation(let message): return message
        case .unknownExercise: return nil
        }
    }
}

/// **The unforgeable confirmation capability (Phase 5.3 write-tools Slice 1).**
///
/// `run(_:origin:confirmed:_:)` refuses an `.agent` + confirmable write unless it receives one of these. The
/// initializer is `private`, so the ONLY code that can mint a token is this type's own `confirmLogSet` — which
/// runs the real re-resolution first. No other code path — present or future, in any file — can construct one,
/// which is what makes `run()` the true last-line gate rather than a spoofable boolean flag. The confirm-tap
/// (`CoachModel.confirmWrite`) and the deterministic proof both go THROUGH `confirmLogSet`; neither mints
/// directly. See `docs/decisions.md` 2026-09-01 (Agent write tools Slice 1).
struct ConfirmedAgentWrite {
    private init() {}

    /// Approved refusal lines (operator, 2026-10-05) for a set write whose workout is not active — DISPLAYED COPY.
    static let workoutFinishedMessage = "That workout has finished, so nothing was changed."
    static let workoutGoneMessage = "That workout no longer exists, so nothing was changed."

    /// Re-resolve a `LogSetArgs` to live objects, mirroring the read-tool lookup (id → `#Predicate` fetch).
    ///
    /// **ACTIVE ONLY.** A `log_set` may append only to the ACTIVE workout: a session that is not active (it has
    /// finished) → `.sessionNotActive`; a missing one → `.sessionNotFound`. Checked at propose AND confirm (both
    /// call this). WHY: symmetry — no screen can add a set to a finished workout, and the read tools hand out
    /// finished-session ids, so without this check a finished workout could change through Coach with a card that
    /// names no workout. "Edit finished workouts" will open this deliberately, for History and Coach together, later.
    static func resolve(_ args: LogSetArgs, in context: ModelContext)
        -> Result<(session: WorkoutSession, loadKind: String), WriteResolveError> {
        guard let uuid = UUID(uuidString: args.sessionID),
              let session = (try? context.fetch(FetchDescriptor<WorkoutSession>(
                predicate: #Predicate { $0.id == uuid })))?.first
        else { return .failure(.sessionNotFound(args.sessionID)) }
        guard session.status == "active" else { return .failure(.sessionNotActive(args.sessionID)) }
        guard let def = ExerciseCatalog.exercise(id: args.exerciseID) else {
            return .failure(.unknownExercise(args.exerciseID))
        }
        return .success((session, def.loadKind))
    }

    /// The SOLE mint site. Re-resolves, normalizes the load and computes `orderIndex` at write-time (the same
    /// `resolveLoadMode(...).normalizedLoadFields(...)` path the logger view uses), mints the token, and writes
    /// through the executor on the `.agent` path. Throws `WriteResolveError` on a bad/stale id (no write) and
    /// `WriteGateError` if the executor gate rejects (it will not, given a real token). Returns the created set
    /// so a caller/test can assert its fields.
    @discardableResult
    static func confirmLogSet(_ args: LogSetArgs, context: ModelContext,
                              executor: WriteCommandExecutor) throws -> WorkoutSet {
        let resolved = try resolve(args, in: context).get()

        // Issue 1 step 1 — the variationKey is RE-CHECKED on confirm (the add_entry / note-snap pattern). The
        // propose-time handler already canonicalized it, but a key can also reach here without passing that check
        // (the copy path rebuilds args from the ledger at settle), so it is canonicalized or refused HERE too:
        // log_set can never STORE a non-canonical or invalid key. Idempotent on an already-canonical key.
        let variationKey: String
        switch VariationKeyValidator.validate(args.variationKey, exerciseID: args.exerciseID) {
        case .canonical(let key):   variationKey = key
        case .refused(let refusal): throw WriteResolveError.invalidVariation(refusal.message)
        }

        // Load normalization — Swift-owned at write-time, identical to ActiveWorkoutView.logSet.
        let mode = resolveLoadMode(loadKind: resolved.loadKind, externalLoadKg: args.loadKg)
        let fields = mode.normalizedLoadFields(externalLoadKg: args.loadKg, stackPosition: nil, bandLabel: nil)

        // orderIndex — next index for THIS session (mirrors the view's `nextOrderIndex`).
        let sid = resolved.session.id
        let existing = (try? context.fetch(FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.sessionID == sid }))) ?? []
        let nextOrder = (existing.map { $0.orderIndex }.max() ?? 0) + 1

        // Populate `attributes` from the variationKey (the catalog-driven inverse the routine path uses) so an
        // agent-logged set matches a UI-logged set — the per-variation card subtitle reads `set.attributes`, which
        // was BLANK when the agent left it `[:]`. variationKey is the source of truth the agent always writes.
        let attributes = VariationFormatting.attributes(exerciseID: args.exerciseID, variationKey: variationKey)

        let set = WorkoutSet(
            sessionID: sid,
            exerciseID: args.exerciseID,
            variationKey: variationKey,
            attributes: attributes,
            externalLoadKg: fields.externalLoadKg,
            reps: args.reps,
            rir: args.rir,
            orderIndex: nextOrder,
            setKind: args.setKind,
            loadMode: mode.rawValue,
            stackPosition: fields.stackPosition,
            bandLabel: fields.bandLabel)

        let token = ConfirmedAgentWrite()   // ← the ONLY construction site (private init reachable only here)
        try executor.logSet(set, in: resolved.session, origin: .agent, confirmed: token)
        return set
    }

    /// **The reusable EXISTING-SET resolver (Slice 3b-1a)**, used by change_set_rir, edit_set and delete_set at
    /// propose AND confirm. Returns `nil` when the set no longer exists (deleted between propose and tap), or its
    /// workout no longer exists — the graceful set-gone path: no mint, no write.
    ///
    /// **ACTIVE ONLY.** A set whose workout is not active (it has finished) THROWS
    /// `WriteResolveError.sessionNotActive`: a set write may change only the ACTIVE workout. WHY: symmetry — no
    /// screen can edit a finished workout, and nothing on the card names one. "Edit finished workouts" will open
    /// this deliberately, for History and Coach together, later.
    static func resolveSet(_ target: SetTargetArgs, in context: ModelContext) throws -> WorkoutSet? {
        guard let uuid = UUID(uuidString: target.setID),
              let set = (try? context.fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.id == uuid })))?.first
        else { return nil }
        let sid = set.sessionID
        guard let session = (try? context.fetch(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.id == sid })))?.first else { return nil }
        guard session.status == "active" else { throw WriteResolveError.sessionNotActive(sid.uuidString) }
        return set
    }

    /// SOLE mint site for a set-RIR change (Slice 3b-1a). Re-resolves the target: `nil` → set-gone, returns
    /// `nil` and writes NOTHING (no mint). Present → mint the unforgeable token and write via the EXISTING
    /// `WriteCommand.updateSetRIR` chokepoint on the `.agent` path. Returns the updated set (or `nil` if gone)
    /// so a caller/test can assert. `newRIR == nil` clears the RIR — a valid write, not a no-op.
    @discardableResult
    static func confirmSetRIR(_ args: SetRIRArgs, context: ModelContext,
                              executor: WriteCommandExecutor) throws -> WorkoutSet? {
        guard let set = try resolveSet(args.target, in: context) else { return nil }   // set-gone: no mint, no write
        let token = ConfirmedAgentWrite()   // ← private init reachable only here
        try executor.updateSetRIR(set, to: args.rir, origin: .agent, confirmed: token)
        return set
    }

    /// Confirm-card summary for a set-RIR change — Swift-built from the FRESH re-resolved LIVE set (never a
    /// stale snapshot; the id-only args carry no load/reps). Names the target so the user sees what they change
    /// before tapping: exercise + `load × reps` (via the LOCKED `SetFormatting.notation`, all six load modes,
    /// display-unit) + the RIR change. `newRIR == nil` reads as clearing.
    static func summaryForSetRIR(set: WorkoutSet, newRIR: Int?, displayUnit: String) -> String {
        // Follow-up (b): name → variation label (which set?) + a warmup marker. RIR is the SUBJECT of this
        // change (shown as the "RIR x → y" clause), so it is NOT also appended via agentSetLine — no duplicate.
        let exerciseLabel = VariationFormatting.entryLabel(exerciseID: set.exerciseID, variationKey: set.variationKey)
        var notation = SetFormatting.notationWithUnit(for: set, displayUnit: displayUnit)   // unified: +unit token
        if set.setKind == "warmup" { notation += " · warmup" }
        let change: String
        if let current = set.rir {
            change = "RIR \(current) → \(newRIR.map(String.init) ?? "cleared")"
        } else {
            change = newRIR == nil ? "Clear RIR" : "Set RIR to \(newRIR.map(String.init) ?? "")"
        }
        return "\(exerciseLabel): \(notation) · \(change)"
    }

    /// The human-readable confirm-card summary — Swift-built, in the user's display unit (displayed numbers
    /// are Swift-owned; the model must not author the confirm text). Slice 1 covers external/added loads.
    ///
    /// The LOAD is rendered through the LOCKED shared formatter `SetFormatting.loadLabel(kg:isBodyweight:…)`
    /// — keyed off `loadKind` exactly as `SetFormatting.loadLabel(for:)` is — so a bodyweight-added lift shows
    /// "+N", an assist "−N", bodyweight "BW", and an external lift the bare magnitude, all in the display unit.
    /// Hand-rolling this dropped the "+" for externalAdded (Slice-1 fix); this obeys the BW/+N/−N convention
    /// like every other screen. The unit token is appended the same way `AgentToolRegistry.notationWithUnit` does.
    static func summary(for args: LogSetArgs, displayUnit: String) -> String {
        // Full detail so the user can tell which set they're confirming (follow-up b): the variation subtitle
        // (via VariationFormatting.entryLabel — "Pull-up · Wide · Overhand"), then load × reps, then the warmup
        // marker and RIR in the SAME convention SetFormatting.agentSetLine uses (`· warmup`, `· RIR n`; rir==0
        // shows "RIR 0", nil omits — the load-bearing distinction).
        let exerciseLabel = VariationFormatting.entryLabel(exerciseID: args.exerciseID, variationKey: args.variationKey)
        let isBodyweight = ExerciseCatalog.exercise(id: args.exerciseID)?.loadKind == "externalAdded"
        let label = SetFormatting.loadLabel(kg: args.loadKg, isBodyweight: isBodyweight, displayUnit: displayUnit)
        let load = SetFormatting.unitized(label, displayUnit: displayUnit)   // unified token rule (Slice 3b-1b)
        var line = "Log \(exerciseLabel): \(load) × \(args.reps)"
        if args.setKind == "warmup" { line += " · warmup" }
        if let rir = args.rir { line += " · RIR \(rir)" }
        return line
    }

    // MARK: - Set edit (Slice 3b-1b)

    /// The outcome of an edit/delete confirm: it WROTE, the set was GONE (deleted between propose and tap → no
    /// write, graceful state), or the model asked for a CROSS-MODE change (a load/mode that does not fit the
    /// set's existing mode → rejected, no silent coercion, no write).
    enum SetWriteOutcome: Equatable {
        case wrote
        case gone
        case crossMode(String)   // a plain-language reason for the reject state
    }

    /// SOLE mint site for a set EDIT (Slice 3b-1b). Re-resolves the target (`nil` → `.gone`). Rejects a
    /// CROSS-MODE change with no write: an explicit `loadMode` that differs from the set's current mode, or a
    /// `loadKg` on a non-kg-bearing (stack/band) set. Otherwise applies the SUBSET of {load, reps, setKind}
    /// supplied (unsupplied fields unchanged; RIR is untouched — `change_set_rir` owns it), mints the token,
    /// and writes via the EXISTING `WriteCommand.updateSet` chokepoint on the `.agent` path.
    static func confirmSetEdit(_ args: SetEditArgs, context: ModelContext,
                               executor: WriteCommandExecutor) throws -> SetWriteOutcome {
        guard let set = try resolveSet(args.target, in: context) else { return .gone }
        // The set's own load FAMILY is the ground truth (in production its stored mode == the exercise's
        // loadKind; `resolvedLoadMode` honors the stored mode). A kg edit stays in this family.
        let family = set.resolvedLoadMode.loadKindFamily

        // Genuine cross-TYPE reject: an EXPLICIT loadMode from a DIFFERENT family (barbell↔stack↔band). An
        // added/assisted/BW value on a bodyweight-added set is the SAME family — never a cross-mode reject.
        if let requested = args.loadMode, let reqMode = LoadMode(rawValue: requested),
           reqMode.loadKindFamily != family {
            return .crossMode("This set is \(set.resolvedLoadMode.rawValue); I can't change its load type here.")
        }

        // Resolve the load fields. A kg edit DERIVES the mode from the family + the new signed kg (exactly as
        // the UI edit path does), so a Dip/Pull-up added-weight change is same-family and never rejected; a kg
        // on a stack/band set has no kilogram slot → reject.
        let writeMode: String, writeKg: Double?, writeStack: Int?, writeBand: String?
        if let editKg = args.loadKg {
            let derived = resolveLoadMode(loadKind: family, externalLoadKg: editKg)
            guard derived.isKgBearing else {
                return .crossMode("This set has no kilogram load; I can't set a weight on it here.")
            }
            let fields = derived.normalizedLoadFields(
                externalLoadKg: editKg, stackPosition: set.stackPosition, bandLabel: set.bandLabel)
            writeMode = derived.rawValue
            writeKg = fields.externalLoadKg; writeStack = fields.stackPosition; writeBand = fields.bandLabel
        } else {
            writeMode = set.loadMode ?? set.resolvedLoadMode.rawValue
            writeKg = set.externalLoadKg; writeStack = set.stackPosition; writeBand = set.bandLabel
        }

        // The session is stamped by updateSet (lastInteractionAt) — fetch it; its absence is set-gone-equivalent.
        let sid = set.sessionID
        guard let session = (try? context.fetch(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.id == sid })))?.first else { return .gone }

        let token = ConfirmedAgentWrite()   // ← private init reachable only here
        try executor.updateSet(
            set,
            loadMode: writeMode,
            externalLoadKg: writeKg,
            stackPosition: writeStack, bandLabel: writeBand,
            reps: args.reps ?? set.reps,
            setKind: args.setKind ?? set.setKind,
            rir: set.rir,                       // RIR is NOT edited here
            in: session, origin: .agent, confirmed: token)
        return .wrote
    }

    /// Confirm-card summary for an edit — FRESH re-resolved live set → hypothetical post-edit set, showing only
    /// what changes. Load/reps changes read as "old → new" notation (with unit token); a set-kind-only change
    /// appends "· now <kind>" (the notation is identical, so an arrow would read "X → X").
    static func summaryForSetEdit(set: WorkoutSet, args: SetEditArgs, displayUnit: String) -> String {
        // Follow-up (b): name → variation label (which set?). A set-type CHANGE is already surfaced by the
        // "· now <kind>" clause below, and RIR is not an edit field, so nothing else is appended here.
        let name = VariationFormatting.entryLabel(exerciseID: set.exerciseID, variationKey: set.variationKey)
        let old = SetFormatting.notationWithUnit(for: set, displayUnit: displayUnit)
        let preview = WorkoutSet(
            sessionID: set.sessionID, exerciseID: set.exerciseID, variationKey: set.variationKey,
            externalLoadKg: args.loadKg ?? set.externalLoadKg, reps: args.reps ?? set.reps,
            orderIndex: set.orderIndex, setKind: args.setKind ?? set.setKind,
            loadMode: set.loadMode, stackPosition: set.stackPosition, bandLabel: set.bandLabel)
        let new = SetFormatting.notationWithUnit(for: preview, displayUnit: displayUnit)
        var body = (old == new) ? old : "\(old) → \(new)"
        if let kind = args.setKind, kind != set.setKind { body += " · now \(kind)" }
        return "Edit \(name): \(body)"
    }

    // MARK: - Set delete (Slice 3b-1b)

    /// SOLE mint site for a set DELETE (Slice 3b-1b). Re-resolves the target (`nil` → `.gone`); present → mint
    /// the token and remove the set via the EXISTING `WriteCommand.deleteSet` chokepoint on the `.agent` path.
    static func confirmSetDelete(_ args: SetTargetArgs, context: ModelContext,
                                 executor: WriteCommandExecutor) throws -> SetWriteOutcome {
        guard let set = try resolveSet(args, in: context) else { return .gone }
        let token = ConfirmedAgentWrite()   // ← private init reachable only here
        try executor.deleteSet(set, origin: .agent, confirmed: token)
        return .wrote
    }

    /// The 1-based position of `set` among its variation's sets in the session (orderIndex-derived) — the number
    /// the app shows on the set row, so a delete card's "set N" matches what the user sees.
    static func setPosition(of set: WorkoutSet, in context: ModelContext) -> Int {
        let sid = set.sessionID, vk = set.variationKey
        let peers = (try? context.fetch(FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.sessionID == sid && $0.variationKey == vk },
            sortBy: [SortDescriptor(\.orderIndex)]))) ?? []
        return (peers.firstIndex(where: { $0.id == set.id }).map { $0 + 1 }) ?? 1
    }

    /// Confirm-card summary for a delete — names the FULL target from the fresh resolve: exercise +
    /// `load × reps` (unit token) + the 1-based set position. That specificity IS the safety (undo is deferred).
    static func summaryForSetDelete(set: WorkoutSet, position: Int, displayUnit: String) -> String {
        // Follow-up (b): a destructive confirm gets MAX disambiguation — variation label + the full per-set
        // line (notation + warmup + RIR, via agentSetLine) + the 1-based position.
        let name = VariationFormatting.entryLabel(exerciseID: set.exerciseID, variationKey: set.variationKey)
        let notation = SetFormatting.agentSetLine(for: set, displayUnit: displayUnit)
        return "Delete \(name): \(notation) · set \(position)"
    }

    // MARK: - Session lifecycle: start (Family 2, Build 2a)

    /// The current active session, if any — the SAME predicate the 3a active-session block and TodayView's
    /// @Query use (`status == "active"`). The one-active-max guard for start_session re-checks THIS at both
    /// propose and confirm (mirrors the Family 1 re-resolve idiom; the guard is NOT in the executor yet).
    static func activeSession(in context: ModelContext) -> WorkoutSession? {
        (try? context.fetch(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "active" })))?.first
    }

    /// The no-write card text when a session is already active — names the existing session by its start time, in the
    /// user's local time (follow-up bh): "A workout is already active (started 6:42 PM)." today, or "(started Mon · Oct 5
    /// · 6:42 PM)." for an earlier day. DISPLAYED COPY — also returned to the model as the tool result. `now`,
    /// `timeZone` and `locale` are injectable for tests; production passes none.
    static func alreadyActiveMessage(_ session: WorkoutSession, now: Date = Date(),
                                     timeZone: TimeZone = .autoupdatingCurrent,
                                     locale: Locale = .autoupdatingCurrent) -> String {
        "A workout is already active (started \(SessionFormatting.startTimeLabel(session.startedAt, now: now, timeZone: timeZone, locale: locale)))."
    }

    /// The outcome of a start_session confirm: it STARTED a new session, or one was ALREADY active (no write,
    /// a plain-language reason for the resolved-no-write card).
    enum StartOutcome: Equatable {
        case started
        case alreadyActive(String)
    }

    /// SOLE mint site for start_session (Build 2a). Re-checks the one-active-max guard: if a session is already
    /// active → `.alreadyActive` (no mint, no write). Else builds a fresh session via the SHARED `SessionFactory`
    /// (identical to the UI start), mints the unforgeable token, and inserts it via `WriteCommand.startSession`
    /// on the `.agent` path. status defaults `"active"`, so the NEXT turn's 3a block re-derives to show it — no
    /// extra wiring.
    @discardableResult
    static func confirmStartSession(context: ModelContext, executor: WriteCommandExecutor) throws -> StartOutcome {
        if let active = activeSession(in: context) { return .alreadyActive(alreadyActiveMessage(active)) }
        let session = SessionFactory.newSession(in: context)
        let token = ConfirmedAgentWrite()   // ← private init reachable only here
        try executor.startSession(session, origin: .agent, confirmed: token)
        return .started
    }

    // MARK: - Session lifecycle: finish (Family 2, Build 2b)

    /// Re-resolve a session id to the LIVE `WorkoutSession` — a pure id fetch (no status filter), `nil` when
    /// gone. Parallels `resolveSet`; used by finish_session at both propose and confirm.
    static func resolveSession(_ target: SessionTargetArgs, in context: ModelContext) -> WorkoutSession? {
        guard let uuid = UUID(uuidString: target.sessionID) else { return nil }
        return (try? context.fetch(FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.id == uuid })))?.first
    }

    /// No-write card text: the target session no longer exists (deleted between propose and tap).
    static let sessionGoneMessage = "That workout is no longer available."
    /// No-write card text: the target session is not active (already finished).
    static let alreadyFinishedMessage = "That workout is already finished."

    /// The finish confirm-card summary — names the target: the session date (the app's weekday-prefixed label,
    /// byte-identical to the Today/History session cards — NOT the raw ISO dayKey) + the ALL-sets count (matching
    /// `get_session_detail` / the 3a block), so a ZERO-set finish is visible before the tap.
    static func summaryForFinish(session: WorkoutSession, in context: ModelContext, note: String? = nil) -> String {
        let count = WorkoutRepository(context: context).loggedSetCount(forSessionID: session.id)
        let base = "Finish workout for \(SessionFormatting.dateLabel(session.startedAt)) · \(count) set\(count == 1 ? "" : "s") logged"
        // When a session note is supplied, the card shows it VERBATIM (LOCKED "agent RESULT strings are displayed
        // copy" + the write_exercise_note verbatim-text rule), so the user reads exactly what will be saved.
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let text = trimmed, !text.isEmpty { return "\(base) — with note: “\(text)”" }
        return base
    }

    /// The agent's empty-finish OFFER message (SOFT rule): an empty finish is still ALLOWED, but the model must
    /// present the CHOICE — the two independent cards (finish-anyway + discard) accompany this line.
    static let emptyFinishMessage =
        "This workout is empty — nothing was logged. Finish it anyway, or discard it?"

    /// The outcome of a finish_session confirm: FINISHED it; the session was GONE; or it was ALREADY finished
    /// (not active). The last two carry the plain-language reason for the resolved-no-write `.rejected` card.
    enum FinishOutcome: Equatable {
        case finished
        case gone(String)
        case alreadyFinished(String)
    }

    /// SOLE mint site for finish_session (Build 2b). Re-resolves the target: `nil` → `.gone`; resolved but not
    /// active → `.alreadyFinished`; both write NOTHING. Else mints the unforgeable token and runs the PLAIN
    /// `WriteCommand.finishSession` (status → "finished", stamps `finishedAt`) on the `.agent` path. Because the
    /// 3a block keys on `status == "active"`, the NEXT turn's block clears with no extra wiring.
    @discardableResult
    static func confirmFinishSession(_ target: SessionTargetArgs, context: ModelContext,
                                     executor: WriteCommandExecutor) throws -> FinishOutcome {
        guard let session = resolveSession(target, in: context) else { return .gone(sessionGoneMessage) }
        guard session.status == "active" else { return .alreadyFinished(alreadyFinishedMessage) }
        let token = ConfirmedAgentWrite()   // ← private init reachable only here
        // Shape (b): a non-empty note routes through the BUNDLED overload TEXT-ONLY (audioPath/durationSec nil —
        // at finish there is no session audio to preserve). No note → the PLAIN finish, EXACTLY as before.
        let noteText = target.note?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let text = noteText, !text.isEmpty {
            try executor.finishSession(session, note: text, audioPath: nil, durationSec: nil,
                                       origin: .agent, confirmed: token)
        } else {
            try executor.finishSession(session, origin: .agent, confirmed: token)
        }
        return .finished
    }

    // MARK: - Session lifecycle: discard (Family 2 — hard delete of the ACTIVE session)

    /// The DESTRUCTIVE discard confirm-card summary — names the target (the app's weekday-prefixed session date,
    /// NOT the raw ISO dayKey) + the ALL-sets count that will be permanently deleted, and states the
    /// irreversibility (matching the UI discard's gravity). The count is computed exactly as `summaryForFinish`
    /// does. The card TITLE ("Discard this workout?") is added by the view.
    static func summaryForDiscard(session: WorkoutSession, in context: ModelContext) -> String {
        let count = WorkoutRepository(context: context).loggedSetCount(forSessionID: session.id)
        return "\(SessionFormatting.dateLabel(session.startedAt)) — \(count) set\(count == 1 ? "" : "s") will be permanently deleted. This cannot be undone."
    }

    /// The COPY start-card summary (follow-up d): states this is a copy of the SOURCE session and what it
    /// contains — the source's own sets grouped by (variation, set-type) with counts, in first-appearance
    /// order — plus the source's date and text note. Read from the store at PROPOSE time via the SAME
    /// `orderedSets(forSessionID:)` fetch `CoachModel.buildCopyLedger` uses on confirm; because a finished
    /// session is immutable, the two reads agree by construction, so the card and the ledger cannot diverge
    /// and there is NO regeneration on confirm. A missing source or a source with no sets still identifies
    /// itself as a copy (never crashes, never renders as a fresh start).
    static func summaryForCopyStart(sourceID: String, in context: ModelContext) -> String {
        guard let uuid = UUID(uuidString: sourceID),
              let session = (try? context.fetch(FetchDescriptor<WorkoutSession>(
                  predicate: #Predicate { $0.id == uuid })))?.first else {
            return "Copy of an earlier workout"
        }
        let dateLabel = SessionFormatting.dateLabel(session.startedAt)
        let sets = (try? WorkoutRepository(context: context).orderedSets(forSessionID: uuid)) ?? []
        guard !sets.isEmpty else {
            return appendCopyNote("Copy of \(dateLabel) — no sets to copy", session.note)
        }
        // Group by (variationKey, setKind) in first-appearance order, counting — one group per distinct
        // variation+type, mirroring the per-set ledger buildCopyLedger produces from the same fetch. A single
        // ordered array of a typed group (with an index map for O(1) lookup) keeps every value NON-OPTIONAL —
        // no force-unwrap (CLAUDE.md "no force-unwraps in production").
        struct SetGroup { let exerciseID: String; let variationKey: String; let isWarmup: Bool; var count: Int }
        var groups: [SetGroup] = []
        var indexByKey: [String: Int] = [:]
        for set in sets {
            // Group on the SAME canonical key the ledger uses (Issue 1 step 1), so two source keys that differ only
            // in formatting stay ONE group here exactly as they become one target there — consistency by
            // construction. A refused key keeps its raw form (the ledger marks that set unresolvable).
            let vk: String
            if case .canonical(let canonical) = VariationKeyValidator.validate(set.variationKey, exerciseID: set.exerciseID) {
                vk = canonical
            } else {
                vk = set.variationKey
            }
            let key = "\(vk)#\(set.setKind)"
            if let i = indexByKey[key] {
                groups[i].count += 1
            } else {
                indexByKey[key] = groups.count
                groups.append(SetGroup(exerciseID: set.exerciseID, variationKey: vk,
                                       isWarmup: set.setKind == "warmup", count: 1))
            }
        }
        let parts = groups.map { g -> String in
            let label = VariationFormatting.entryLabel(exerciseID: g.exerciseID, variationKey: g.variationKey)
            return "\(g.count) × \(label)\(g.isWarmup ? " warmup" : "")"
        }
        return appendCopyNote("Copy of \(dateLabel) — \(parts.joined(separator: ", "))", session.note)
    }

    /// Appends the source session's TEXT note to a copy summary when it has a non-empty one (a voice-only note
    /// has `note == nil`, so nothing is appended — the summary stays about the sets).
    private static func appendCopyNote(_ base: String, _ note: String?) -> String {
        guard let note = note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty else { return base }
        return "\(base). Note: \(note)"
    }

    /// The outcome of a discard_session confirm: DISCARDED it (hard delete), or the target is no longer a
    /// discardable ACTIVE session (gone or already finished) — the message-carrying resolved-no-write card.
    enum DiscardOutcome: Equatable {
        case discarded
        case unavailable(String)
    }

    /// SOLE mint site for discard_session (Family 2). Re-resolves the target and requires it to still be ACTIVE
    /// (gone OR finished → `.unavailable`, writes NOTHING). Else mints the unforgeable token and HARD-deletes via
    /// `WriteCommand.deleteSession` on the `.agent` path (the same cascade the UI discard uses). Active-only by
    /// design — the UI's history-delete of finished sessions is NOT exposed to the agent.
    @discardableResult
    static func confirmDiscardSession(_ target: SessionTargetArgs, context: ModelContext,
                                      executor: WriteCommandExecutor) throws -> DiscardOutcome {
        guard let session = resolveSession(target, in: context), session.status == "active" else {
            return .unavailable(sessionGoneMessage)
        }
        let token = ConfirmedAgentWrite()   // ← private init reachable only here
        try executor.deleteSession(session, origin: .agent, confirmed: token)
        return .discarded
    }

    // MARK: - Exercise note text (Family 3, Build 3a-2)

    /// No-write card text: the target workout is not a WRITABLE note target — it does not exist, or it is not
    /// the ACTIVE session. Notes are only editable during the active workout (the logger is the sole note-write
    /// surface; History detail is listen/read-only), so per the write-safety symmetry rule (the agent gets no
    /// capability the UI lacks) a non-active session is not writable. Both cases share this message per spec.
    static let noteSessionUnavailableMessage = "That workout is no longer available."
    /// No-write card text: an empty (clear) write with no existing note for the triple — nothing to clear.
    static let noNoteToClearMessage = "There is no note to clear."

    /// Re-resolve the note-write target session: it must EXIST and be ACTIVE (the only writable note target).
    /// `nil` → not a writable target (gone or finished). Parallels `resolveSession`, plus the status gate.
    static func resolveWritableNoteSession(_ sessionID: String, in context: ModelContext) -> WorkoutSession? {
        guard let uuid = UUID(uuidString: sessionID),
              let session = (try? context.fetch(FetchDescriptor<WorkoutSession>(
                predicate: #Predicate { $0.id == uuid })))?.first,
              session.status == "active"
        else { return nil }
        return session
    }

    /// Re-resolve the existing note for a (session, exercise, variation) triple — `nil` when none exists yet
    /// (an INSERT for non-empty text; a no-op reject for empty text). Fresh at both propose and confirm.
    static func resolveNote(sessionID: UUID, exerciseID: String, variationKey: String,
                            in context: ModelContext) -> ExerciseNote? {
        (try? context.fetch(FetchDescriptor<ExerciseNote>(predicate: #Predicate {
            $0.sessionID == sessionID && $0.exerciseID == exerciseID && $0.variationKey == variationKey
        })))?.first
    }

    // MARK: - variationKey resolve-and-snap (Bug-D root-class fix, 2026-09-16)

    /// The outcome of canonicalizing a model-supplied note `variationKey` against the session's LOGGED
    /// variations. The note write stores the model's string verbatim, so a NEAR-MISS (bare `deadlift` vs the
    /// canonical `deadlift|bar_type=standard`) would insert an invisible note under the wrong key (Bug D). We
    /// snap it to the sole logged variation when unambiguous, accept an exact match, and refuse to GUESS
    /// otherwise. See docs/decisions.md 2026-09-16.
    enum NoteVariationResolution: Equatable {
        case resolved(String)      // the canonical key to use (an exact match, or a snapped sole logged variation)
        case ambiguous([String])   // >1 logged variation for the exercise and the supplied key isn't one of them
        case noneLogged            // 0 logged variations for the exercise this session — nothing to key against
    }

    /// The DISTINCT logged `variationKey`s for (session, exercise), in first-appearance (orderIndex) order —
    /// the same grouping `StoreActiveSessionContext` uses. `WorkoutSet` is the ground truth for "what's logged";
    /// the `exerciseID` predicate already restricts to this exercise, so every key's exercise-part matches.
    static func loggedVariationKeys(sessionID: UUID, exerciseID: String, in context: ModelContext) -> [String] {
        let sets = (try? context.fetch(FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.sessionID == sessionID && $0.exerciseID == exerciseID },
            sortBy: [SortDescriptor(\.orderIndex)]))) ?? []
        var seen = Set<String>(); var order: [String] = []
        for s in sets where seen.insert(s.variationKey).inserted { order.append(s.variationKey) }
        return order
    }

    /// Canonicalize a model-supplied note `variationKey`: accept it when it exactly matches a logged variation
    /// (already canonical — the common post-Bug-D case, so no regression); SNAP a near-miss to the sole logged
    /// variation; otherwise report ambiguity (>1) or none (0). NEVER guesses among ≥2 variations.
    static func canonicalNoteVariationKey(supplied: String, sessionID: UUID, exerciseID: String,
                                          in context: ModelContext) -> NoteVariationResolution {
        let logged = loggedVariationKeys(sessionID: sessionID, exerciseID: exerciseID, in: context)
        if logged.contains(supplied) { return .resolved(supplied) }   // exact / already canonical
        switch logged.count {
        case 0:  return .noneLogged
        case 1:  return .resolved(logged[0])                          // snap the near-miss to the sole variation
        default: return .ambiguous(logged)
        }
    }

    /// Reject card text when ≥2 variations of the exercise are logged and the supplied key isn't one of them —
    /// asks WHICH, naming the logged variations (human-readable, via the shared `VariationFormatting.entryLabel`).
    static func noteAmbiguousVariationMessage(exerciseID: String, loggedKeys: [String]) -> String {
        let name = ExerciseCatalog.exercise(id: exerciseID)?.name ?? exerciseID
        let list = loggedKeys
            .map { VariationFormatting.entryLabel(exerciseID: exerciseID, variationKey: $0) }
            .joined(separator: ", ")
        return "You have more than one \(name) variation logged in this workout — which one? \(list)"
    }

    /// Reject card text when the exercise has NO logged set this session — there is no variation to key against.
    static func noteNoVariationMessage(exerciseID: String) -> String {
        let name = ExerciseCatalog.exercise(id: exerciseID)?.name ?? exerciseID
        return "No \(name) is logged in this workout yet — log a set first, then I can add the note."
    }

    /// Confirm-card summary — shows the VERBATIM text to be saved (LOCKED, the memory-write rule), or the
    /// clear semantics. Names the exercise + variation via the shared `VariationFormatting.entryLabel` (dip →
    /// "Dip"). Called at propose from the freshly-resolved `existing` note (its audio decides the clear wording).
    static func summaryForNoteWrite(exerciseID: String, variationKey: String, trimmed: String,
                                    existing: ExerciseNote?) -> String {
        let label = VariationFormatting.entryLabel(exerciseID: exerciseID, variationKey: variationKey)
        if !trimmed.isEmpty {
            return "\(label): “\(trimmed)”"
        }
        // Empty text = clear. (An empty write with no existing note is rejected before reaching this.)
        if existing?.audioPath != nil {
            return "\(label): clear the note text · the voice recording will be kept"
        }
        return "\(label): remove this note"
    }

    /// The outcome of a write_exercise_note confirm: it WROTE (insert / update / clear), or it was REJECTED with
    /// a message (session not a writable target, or an empty write with no note to clear) — the message-carrying
    /// `.rejected` card, NO write.
    enum NoteWriteOutcome: Equatable {
        case wrote
        case rejected(String)
    }

    /// SOLE mint site for write_exercise_note (Build 3a-2). Re-resolves the triple FRESH: session must be the
    /// active writable target (else `.rejected`); then upsert — an existing note routes through the executor's
    /// `applyNoteText` (the 3a-1 audio-aware decision: non-empty updates; empty deletes a text-only note but
    /// KEEPS a voice-only one with empty text); no existing note + non-empty text inserts a new one; no existing
    /// note + empty text is a no-op `.rejected`. Mints ONE unforgeable token per write and routes it through the
    /// executor's `.agent` gate. NEVER touches `VoiceNoteStore` (the audio carve-out is intact).
    static func confirmWriteExerciseNote(_ args: NoteWriteArgs, context: ModelContext,
                                         executor: WriteCommandExecutor) throws -> NoteWriteOutcome {
        guard let session = resolveWritableNoteSession(args.sessionID, in: context) else {
            return .rejected(noteSessionUnavailableMessage)
        }
        // Canonicalize the model-supplied variationKey FRESH (re-checked at confirm, per the snap contract):
        // snap a near-miss to the sole logged variation, reject on ambiguity/none. The SNAPPED key flows into
        // BOTH the resolveNote lookup AND the ExerciseNote insert below — widening only the lookup would still
        // store a new note under the raw key (the half-fix trap). See docs/decisions.md 2026-09-16.
        let variationKey: String
        switch canonicalNoteVariationKey(supplied: args.variationKey, sessionID: session.id,
                                         exerciseID: args.exerciseID, in: context) {
        case .resolved(let key):    variationKey = key
        case .ambiguous(let keys):  return .rejected(noteAmbiguousVariationMessage(exerciseID: args.exerciseID, loggedKeys: keys))
        case .noneLogged:           return .rejected(noteNoVariationMessage(exerciseID: args.exerciseID))
        }
        let existing = resolveNote(sessionID: session.id, exerciseID: args.exerciseID,
                                   variationKey: variationKey, in: context)
        if let existing {
            let token = ConfirmedAgentWrite()   // ← private init reachable only here
            try executor.applyNoteText(existing, to: args.text, origin: .agent, confirmed: token)
            return .wrote
        }
        // No existing note.
        if args.text.isEmpty { return .rejected(noNoteToClearMessage) }
        let note = ExerciseNote(sessionID: session.id, exerciseID: args.exerciseID,
                                variationKey: variationKey, text: args.text)
        let token = ConfirmedAgentWrite()   // ← private init reachable only here
        try executor.insertNote(note, origin: .agent, confirmed: token)
        return .wrote
    }

    // MARK: - Bodyweight weigh-in (Family 3, Build 3b; soft caution 2026-09-13)

    /// The ONLY hard reject for a weigh-in: the value must be a real POSITIVE, FINITE number — a non-weight,
    /// not a magnitude. MAGNITUDE IS NOT GATED (operator decision 2026-09-13): a hard ceiling both wrongly
    /// blocked and, at `≤ 500 kg`, still let an obviously-wrong 900 lb slip. Any positive weight logs; an
    /// unusually low/high one carries an informational caution on the confirm card (see `bodyweightCaution`).
    static func isLoggableBodyweightKg(_ kg: Double) -> Bool { kg > 0 && kg.isFinite }
    /// No-write card text for the ONLY reject — a value that isn't a weight at all (`≤ 0` / non-finite).
    static let bodyweightInvalidMessage = "That isn't a weight I can log."

    /// Soft-caution thresholds in KG. OUTSIDE `[LOW, HIGH]` the confirm card adds ONE caution line; the value
    /// still logs on the single confirm tap. Informational bounds, NEVER a gate.
    static let bodyweightCautionLowKg = 20.0
    static let bodyweightCautionHighKg = 120.0

    /// The caution line for an unusually low/high weight, or `nil` inside `[LOW, HIGH]`. Evaluated in kg; the
    /// card renders the value itself in the user's display unit, so an lb user sees the caution beside lb.
    static func bodyweightCaution(forKg kg: Double) -> String? {
        if kg < bodyweightCautionLowKg { return "This looks unusually low — are you sure?" }
        if kg > bodyweightCautionHighKg { return "This looks unusually high — are you sure?" }
        return nil
    }

    /// Confirm-card summary — the weight in the user's DISPLAY unit (via the same `UnitConversion.formatWeight`
    /// the Settings weigh-in list uses) + "now", PLUS one caution line when the value is unusually low/high.
    /// The caution is part of the SAME card (one confirm tap); it never blocks the write.
    static func summaryForBodyweight(weightKg: Double, displayUnit: String) -> String {
        let base = "Add weigh-in: \(UnitConversion.formatWeight(weightKg, unit: displayUnit)) · now"
        if let caution = bodyweightCaution(forKg: weightKg) { return base + "\n" + caution }
        return base
    }

    /// SOLE mint site for log_bodyweight (Build 3b). No re-resolve target — a weigh-in always INSERTS a new
    /// entry at now (validation happened at propose; the args already carry a sane kg). Mints the unforgeable
    /// token and inserts via the EXISTING `WriteCommand.logBodyweight` chokepoint on the `.agent` path. Returns
    /// the created entry so a caller/test can assert.
    @discardableResult
    static func confirmLogBodyweight(_ args: LogBodyweightArgs, context: ModelContext,
                                     executor: WriteCommandExecutor) throws -> BodyweightEntry {
        let entry = BodyweightEntry(weightKg: args.weightKg, loggedAt: Date())
        let token = ConfirmedAgentWrite()   // ← private init reachable only here
        try executor.logBodyweight(entry, origin: .agent, confirmed: token)
        return entry
    }

    // MARK: - Routines (Family 4, B1)

    /// Re-resolve a routine by id (UUID parse → `#Predicate` fetch → first). `nil` = the routine no longer
    /// exists (deleted between propose and tap) — the graceful gone path: no mint, no write. Mirrors
    /// `resolveSession`/`resolveSet`.
    static func resolveRoutine(_ target: RoutineTargetArgs, in context: ModelContext) -> Routine? {
        guard let uuid = UUID(uuidString: target.routineID) else { return nil }
        return (try? context.fetch(FetchDescriptor<Routine>(predicate: #Predicate { $0.id == uuid })))?.first
    }

    /// The B1 routine-write outcome. `.done` wrote; `.gone` = the target routine vanished (no write); `.rejected`
    /// carries the plain reason for a resolved-no-write card (empty name, non-permutation reorder). NO
    /// freeze/references cases — custom-exercise freezes are a later slice; routines have none.
    enum RoutineWriteOutcome: Equatable {
        case done
        case gone(String)
        case rejected(String)
    }

    /// No-write card text: the target routine no longer exists.
    static let routineGoneMessage = "That routine is no longer available."
    /// No-write card text: a routine name was empty after trimming.
    static let routineEmptyNameMessage = "A routine needs a name."
    /// Every routine, for the unique-name check (`RoutineNameRule`). An unreadable store reads as no routines — the
    /// repository write that follows would then surface the real error through the usual confirm catch.
    static func allRoutines(in context: ModelContext) -> [Routine] {
        (try? WorkoutRepository(context: context).allRoutines()) ?? []
    }
    /// No-write card text: a reorder input was not an exact permutation of the current routines.
    static let reorderNonPermutationMessage =
        "I can only reorder the routines you already have — the new order must list each routine exactly once."

    // Summaries (display copy — the model does not author the card text) --------

    static func summaryForCreateRoutine(name: String) -> String {
        "Create routine “\(name)”"
    }
    static func summaryForRenameRoutine(oldName: String, newName: String) -> String {
        "Rename “\(oldName)” → “\(newName)”"
    }
    /// DESTRUCTIVE — names the routine + the entry count that will be removed, and states irreversibility
    /// (matching discard_session's gravity-in-wording treatment). LOCKED #3: the repo loop-deletes the entries
    /// then the routine and touches NO workout history; the count is informational.
    static func summaryForDeleteRoutine(_ routine: Routine, in context: ModelContext) -> String {
        let count = (try? WorkoutRepository(context: context).entries(for: routine).count) ?? 0
        return "Delete routine “\(routine.name)” and its \(count) entr\(count == 1 ? "y" : "ies"). This cannot be undone."
    }
    static func summaryForReorderRoutines(_ ordered: [Routine]) -> String {
        let lines = ordered.enumerated().map { "\($0.offset + 1). \($0.element.name)" }
        return "New order: " + lines.joined(separator: "  ")
    }

    /// The reorder PERMUTATION check, single-sourced so propose (builds the card / early reject) and confirm
    /// (the enforcing guard) cannot diverge. `.ordered` = an EXACT permutation → the routines in the requested
    /// order; `.rejected` = a duplicate id, a missing id, OR an extra/unknown id → the plain reason. It NEVER
    /// returns a partial order — a dropped id would silently orphan/misorder the routines.
    enum ReorderResolution {
        case ordered([Routine])
        case rejected(String)
    }
    static func resolveReorder(_ args: ReorderRoutinesArgs, in context: ModelContext) -> ReorderResolution {
        let current = (try? WorkoutRepository(context: context).allRoutines()) ?? []
        // uuidString is unique per row, so the closure never needs to merge — but use the merging initializer
        // (keep-first) so a hypothetical collision can never trap.
        let byID = Dictionary(current.map { ($0.id.uuidString, $0) }, uniquingKeysWith: { first, _ in first })
        let requested = args.orderedRoutineIDs
        // (a) no duplicate ids in the request.
        guard Set(requested).count == requested.count else { return .rejected(reorderNonPermutationMessage) }
        // (b) exact same members — one comparison rejects BOTH a missing id and an extra/unknown id.
        guard Set(requested) == Set(byID.keys) else { return .rejected(reorderNonPermutationMessage) }
        var ordered: [Routine] = []
        ordered.reserveCapacity(requested.count)
        for id in requested {
            guard let routine = byID[id] else { return .rejected(reorderNonPermutationMessage) } // unreachable given (b)
            ordered.append(routine)
        }
        return .ordered(ordered)
    }

    /// SOLE mint site — create_routine. Validates the (trimmed) name, re-checks the unique-name rule
    /// (`RoutineNameRule` — a taken name → `.rejected`, no write), mints the token, delegates on the `.agent` path. No
    /// target to re-resolve (a create has none).
    @discardableResult
    static func confirmCreateRoutine(_ args: CreateRoutineArgs, context: ModelContext,
                                     executor: WriteCommandExecutor) throws -> RoutineWriteOutcome {
        let name = args.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !NameRule.isBlank(name) else { return .rejected(routineEmptyNameMessage) }   // "" / "---" = no name
        // Unique-name rule (LOCKED 2026-10-01), RE-CHECKED on confirm: a routine with this name may have appeared
        // since propose (e.g. created on the routines screen) → a rejected card, NO write.
        if let existing = RoutineNameRule.conflict(for: name, among: allRoutines(in: context)) {
            return .rejected(RoutineNameRule.agentCreateTakenMessage(existing: existing.name))
        }
        let token = ConfirmedAgentWrite()   // ← private init reachable only here
        try executor.createRoutine(name: name, origin: .agent, confirmed: token)
        return .done
    }

    /// SOLE mint site — rename_routine. Re-resolves the target (gone → no write), validates the new name, re-checks the
    /// unique-name rule against OTHER routines (→ `.rejected`, no write), mints, delegates.
    @discardableResult
    static func confirmRenameRoutine(_ args: RenameRoutineArgs, context: ModelContext,
                                     executor: WriteCommandExecutor) throws -> RoutineWriteOutcome {
        guard let routine = resolveRoutine(RoutineTargetArgs(routineID: args.routineID), in: context) else {
            return .gone(routineGoneMessage)
        }
        let name = args.newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !NameRule.isBlank(name) else { return .rejected(routineEmptyNameMessage) }   // "" / "---" = no name
        // Unique-name rule, RE-CHECKED on confirm against OTHER routines (a case-only rename of its own name passes).
        if let existing = RoutineNameRule.conflict(for: name, excludingID: routine.id, among: allRoutines(in: context)) {
            return .rejected(RoutineNameRule.agentRenameTakenMessage(existing: existing.name))
        }
        let token = ConfirmedAgentWrite()   // ← private init reachable only here
        try executor.renameRoutine(routine, to: name, origin: .agent, confirmed: token)
        return .done
    }

    /// SOLE mint site — delete_routine. Re-resolves (gone → no write), mints, delegates. LOCKED #3: the repo
    /// loop-deletes the entries then the routine and touches NO workout history — no cleanup here.
    @discardableResult
    static func confirmDeleteRoutine(_ args: RoutineTargetArgs, context: ModelContext,
                                     executor: WriteCommandExecutor) throws -> RoutineWriteOutcome {
        guard let routine = resolveRoutine(args, in: context) else { return .gone(routineGoneMessage) }
        let token = ConfirmedAgentWrite()   // ← private init reachable only here
        try executor.deleteRoutine(routine, origin: .agent, confirmed: token)
        return .done
    }

    /// SOLE mint site — reorder_routines. The permutation guard (`resolveReorder`) is THE point: a
    /// non-permutation → `.rejected`, NO write. On an exact permutation it builds the ordered `[Routine]`, mints,
    /// delegates.
    @discardableResult
    static func confirmReorderRoutines(_ args: ReorderRoutinesArgs, context: ModelContext,
                                       executor: WriteCommandExecutor) throws -> RoutineWriteOutcome {
        switch resolveReorder(args, in: context) {
        case .rejected(let message):
            return .rejected(message)
        case .ordered(let ordered):
            let token = ConfirmedAgentWrite()   // ← private init reachable only here
            try executor.reorderRoutines(ordered, origin: .agent, confirmed: token)
            return .done
        }
    }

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

    /// SOLE mint site — add_entry. Re-resolves the parent routine (gone → no write), builds + validates the
    /// canonical variationKey via `RoutineEntryKeyBuilder` (invalid option / unknown or MISSING dimension →
    /// `.rejected`, no write — never default-filled), mints, delegates. Duplicates are allowed (LOCKED routines #4) — nothing here rejects one.
    @discardableResult
    static func confirmAddEntry(_ args: AddEntryArgs, context: ModelContext,
                                executor: WriteCommandExecutor) throws -> RoutineWriteOutcome {
        guard let routine = resolveRoutine(RoutineTargetArgs(routineID: args.routineID), in: context) else {
            return .gone(routineGoneMessage)
        }
        switch RoutineEntryKeyBuilder.build(exerciseID: args.exerciseID, attributes: args.attributes) {
        case .rejected(let message):
            return .rejected(message)
        case .built(let variationKey):
            let token = ConfirmedAgentWrite()   // ← private init reachable only here
            try executor.addEntry(to: routine, exerciseID: args.exerciseID, variationKey: variationKey,
                                  origin: .agent, confirmed: token)
            return .done
        }
    }

    /// SOLE mint site — remove_entry. Re-resolves the entry (gone → no write) AND enforces the cross-routine
    /// scoping guard: the entry must belong to the NAMED routine (a mismatch → gone, no write — the agent
    /// must not remove an entry from a routine it didn't name). Mints, delegates.
    @discardableResult
    static func confirmRemoveEntry(_ args: RemoveEntryArgs, context: ModelContext,
                                   executor: WriteCommandExecutor) throws -> RoutineWriteOutcome {
        guard let entry = resolveRoutineEntry(args.entryID, in: context),
              let routineUUID = UUID(uuidString: args.routineID), entry.routineID == routineUUID else {
            return .gone(routineEntryGoneMessage)
        }
        let token = ConfirmedAgentWrite()   // ← private init reachable only here
        try executor.removeEntry(entry, origin: .agent, confirmed: token)
        return .done
    }

    /// SOLE mint site — reorder_entries. The per-routine permutation guard (`resolveReorderEntries`) is THE
    /// point: a non-permutation (gone routine / missing / extra / foreign / duplicate id) → `.rejected`, NO
    /// write. On an exact permutation it builds the ordered `[RoutineExercise]`, mints, delegates.
    @discardableResult
    static func confirmReorderEntries(_ args: ReorderEntriesArgs, context: ModelContext,
                                      executor: WriteCommandExecutor) throws -> RoutineWriteOutcome {
        switch resolveReorderEntries(args, in: context) {
        case .rejected(let message):
            return .rejected(message)
        case .ordered(let ordered):
            let token = ConfirmedAgentWrite()   // ← private init reachable only here
            try executor.reorderEntries(ordered, origin: .agent, confirmed: token)
            return .done
        }
    }

    // MARK: - Custom exercises — FREE edits (Family 4, B3)

    /// Re-resolve a CUSTOM exercise by id. NOTE: `CustomExercise.id` is a STRING ("custom_<uuid>"), NOT a
    /// UUID — so no UUID parse (unlike resolveRoutine/resolveRoutineEntry). A BUNDLED id (e.g. "bench_press")
    /// resolves to nil (no CustomExercise row), which correctly refuses renaming/defaulting a built-in.
    static func resolveCustomExercise(_ id: String, in context: ModelContext) -> CustomExercise? {
        (try? context.fetch(FetchDescriptor<CustomExercise>(predicate: #Predicate { $0.id == id })))?.first
    }

    /// Every custom exercise, active AND archived, for the unique-name check (`CustomExerciseNameRule`). An unreadable
    /// store reads as none — the repository write that follows would then surface the real error.
    static func allCustomExercises(in context: ModelContext) -> [CustomExercise] {
        (try? WorkoutRepository(context: context).customExercises(includeArchived: true)) ?? []
    }

    /// No-write card text: the target custom exercise no longer exists (or the id was a built-in).
    static let customExerciseGoneMessage = "That custom exercise is no longer available."

    // Summaries (display copy) ------------------------------------------------

    /// `defaultsIn`: the user's display unit when an increment or a rest was GIVEN — the card then appends both
    /// resulting values (" · +<increment>, <n> s rest"); nil when neither was given, so no defaults are shown.
    static func summaryForCreateCustomExercise(_ v: CustomExerciseCreateValidator.ValidatedCreate,
                                               defaultsIn displayUnit: String?) -> String {
        let kindLabel = LoadKindOption(rawValue: v.loadKind)?.label ?? v.loadKind
        var s = "Create exercise “\(v.name)” (\(kindLabel))"
        if !v.dimensions.isEmpty {
            let vs = v.dimensions.map { "\($0.label) (\($0.options.joined(separator: "/")))" }.joined(separator: ", ")
            s += " · Variations: \(vs)"
        }
        if let unit = displayUnit {
            s += " · " + defaultsPhrase(incrementKg: v.incrementKg, restSeconds: v.restSeconds, displayUnit: unit)
        }
        return s
    }
    /// "+<increment>, <n> s rest" — the increment in the user's unit, formatted as the custom-exercise screen shows it.
    private static func defaultsPhrase(incrementKg: Double, restSeconds: Int, displayUnit: String) -> String {
        "+\(UnitConversion.formatWeight(incrementKg, unit: displayUnit)), \(restSeconds) s rest"
    }
    static func summaryForRenameCustomExercise(oldName: String, newName: String) -> String {
        "Rename “\(oldName)” → “\(newName)”"
    }
    /// The defaults card ALWAYS shows both RESULTING values — the new one and the one kept — so it confirms what is
    /// left untouched (follow-up bg): "Set “Cable Row” defaults: +5 lbs, 90 s rest".
    static func summaryForCustomExerciseDefaults(_ ex: CustomExercise, incrementKg: Double, restSeconds: Int,
                                                 displayUnit: String) -> String {
        "Set “\(ex.name)” defaults: " + defaultsPhrase(incrementKg: incrementKg, restSeconds: restSeconds, displayUnit: displayUnit)
    }

    /// The defaults a set_custom_exercise_defaults write RESULTS in: a given field converted (increment, from the display
    /// unit to kg with `UnitConversion.fromDisplay`), an omitted one KEPT at its stored value — never a default, never a
    /// guess. nil + the refusal line when a given value is outside the screen's range.
    static func resultingDefaults(_ args: SetCustomExerciseDefaultsArgs, keeping ex: CustomExercise)
        -> Result<(incrementKg: Double, restSeconds: Int), DefaultsRefusal> {
        if let inc = args.increment,
           let refusal = CustomExerciseCreateValidator.incrementRefusal(inc, displayUnit: args.displayUnit) {
            return .failure(DefaultsRefusal(message: refusal))
        }
        if let rest = args.restSeconds, let refusal = CustomExerciseCreateValidator.restRefusal(rest) {
            return .failure(DefaultsRefusal(message: refusal))
        }
        let kg = args.increment.map { UnitConversion.fromDisplay($0, unit: args.displayUnit) } ?? ex.defaultIncrementKg
        return .success((kg, args.restSeconds ?? ex.defaultRestSeconds))
    }
    struct DefaultsRefusal: Error { let message: String }

    /// SOLE mint site — create_custom_exercise. Validates + assembles via the pure `CustomExerciseCreateValidator`
    /// (name / loadKind / dimensions / defaults; loadType DERIVED), rejecting on any invalid input; RE-CHECKS the
    /// unique-name rule (`CustomExerciseNameRule` — a name held by another custom exercise, active or archived, or by a
    /// built-in → `.rejected`, no write); else mints and inserts. NO reference-count gate (a fresh exercise has none).
    /// (Names are UNIQUE — operator decision 2026-10-02, REVERSING the B3 rule that allowed duplicates "because the
    /// id is the collision-proof key": that reason is about ids, not names.)
    @discardableResult
    static func confirmCreateCustomExercise(_ args: CreateCustomExerciseArgs, context: ModelContext,
                                            executor: WriteCommandExecutor) throws -> RoutineWriteOutcome {
        switch CustomExerciseCreateValidator.validate(name: args.name, loadKind: args.loadKind,
                                                      dimensions: args.dimensions, increment: args.increment,
                                                      restSeconds: args.restSeconds, displayUnit: args.displayUnit) {
        case .rejected(let message):
            return .rejected(message)
        case .valid(let v):
            // Unique-name rule (2026-10-02), RE-CHECKED on confirm: the name may have been taken since propose (e.g. on
            // the custom-exercise screen) → a rejected card, NO write.
            if let holder = CustomExerciseNameRule.clash(for: v.name, customs: allCustomExercises(in: context)) {
                return .rejected(CustomExerciseNameRule.agentCreateTakenMessage(holder))
            }
            let token = ConfirmedAgentWrite()   // ← private init reachable only here
            try executor.createCustomExercise(name: v.name, dimensions: v.dimensions, loadType: v.loadType,
                                               loadKind: v.loadKind, defaultIncrementKg: v.incrementKg,
                                               defaultRestSeconds: v.restSeconds, origin: .agent, confirmed: token)
            return .done
        }
    }

    /// SOLE mint site — rename_custom_exercise. Re-resolves the custom exercise (gone / bundled id → no write),
    /// trims the new name (empty → reject), re-checks the unique-name rule against OTHER exercises + the built-ins
    /// (→ `.rejected`, no write; its own name in another case/spelling passes), mints, delegates.
    @discardableResult
    static func confirmRenameCustomExercise(_ args: RenameCustomExerciseArgs, context: ModelContext,
                                            executor: WriteCommandExecutor) throws -> RoutineWriteOutcome {
        guard let ex = resolveCustomExercise(args.exerciseID, in: context) else { return .gone(customExerciseGoneMessage) }
        guard let name = CustomExerciseInput.trimmedName(args.newName) else {
            return .rejected(CustomExerciseCreateValidator.emptyNameMessage)
        }
        if let holder = CustomExerciseNameRule.clash(for: name, excludingID: ex.id, customs: allCustomExercises(in: context)) {
            return .rejected(CustomExerciseNameRule.agentRenameTakenMessage(holder))
        }
        let token = ConfirmedAgentWrite()   // ← private init reachable only here
        try executor.renameCustomExercise(ex, to: name, origin: .agent, confirmed: token)
        return .done
    }

    /// SOLE mint site — set_custom_exercise_defaults. Re-resolves (gone / bundled id → no write), RE-CHECKS the screen's
    /// ranges (the repo does NOT sanity-check — an out-of-range value → `.rejected`, no write), keeps each omitted field
    /// at its CURRENT stored value, converts a given increment from the display unit to kg, mints, delegates.
    @discardableResult
    static func confirmSetCustomExerciseDefaults(_ args: SetCustomExerciseDefaultsArgs, context: ModelContext,
                                                 executor: WriteCommandExecutor) throws -> RoutineWriteOutcome {
        guard let ex = resolveCustomExercise(args.exerciseID, in: context) else { return .gone(customExerciseGoneMessage) }
        switch resultingDefaults(args, keeping: ex) {
        case .failure(let refusal):
            return .rejected(refusal.message)
        case .success(let result):
            let token = ConfirmedAgentWrite()   // ← private init reachable only here
            try executor.setCustomExerciseDefaults(ex, incrementKg: result.incrementKg, restSeconds: result.restSeconds,
                                                   origin: .agent, confirmed: token)
            return .done
        }
    }

    // MARK: - Custom exercises — FROZEN edits (Family 4, B4)

    /// Freeze-first live reference count — the SAME `WorkoutRepository.referenceCount` the repo's freeze/delete
    /// gate uses (counts `WorkoutSet` rows only). Read at BOTH propose and confirm; never a model-supplied number.
    static func customExerciseReferenceCount(_ ex: CustomExercise, in context: ModelContext) throws -> Int {
        try WorkoutRepository(context: context).referenceCount(forExerciseID: ex.id)
    }

    // No-write card text (count-carrying, so the card says WHY — not the generic "Couldn't save" toast).
    static func dimensionsFrozenMessage(name: String, count: Int) -> String {
        "“\(name)” is used in \(count) set\(count == 1 ? "" : "s") — its variations can't be changed."
    }
    static func loadKindFrozenMessage(name: String, count: Int) -> String {
        "“\(name)” is used in \(count) set\(count == 1 ? "" : "s") — its load type can't be changed."
    }
    static func deleteHasReferencesMessage(name: String, count: Int) -> String {
        "“\(name)” is used in \(count) set\(count == 1 ? "" : "s") and can't be deleted — archive it instead to keep the history."
    }
    static let customExerciseInvalidLoadKindMessage =
        "That isn't a valid load type — use one of: external, externalAdded, stack, band."

    // Summaries (display copy) ------------------------------------------------

    static func summaryForSetCustomExerciseDimensions(_ ex: CustomExercise, dimensions: [Dimension]) -> String {
        guard !dimensions.isEmpty else { return "Clear all variations on “\(ex.name)”" }
        let vs = dimensions.map { "\($0.label) (\($0.options.joined(separator: "/")))" }.joined(separator: ", ")
        return "Set “\(ex.name)” variations: \(vs)"
    }
    static func summaryForSetCustomExerciseLoadKind(_ ex: CustomExercise, newLoadKind: String) -> String {
        let oldLabel = LoadKindOption(rawValue: ex.loadKind)?.label ?? ex.loadKind
        let newLabel = LoadKindOption(rawValue: newLoadKind)?.label ?? newLoadKind
        return "Change “\(ex.name)” load type: \(oldLabel) → \(newLabel)"
    }
    static func summaryForDeleteCustomExercise(_ ex: CustomExercise) -> String {
        "This permanently deletes “\(ex.name)”. No sets use it, so no history is affected."
    }
    static func summaryForArchiveCustomExercise(_ ex: CustomExercise) -> String {
        "Hides “\(ex.name)” from the picker; your history is kept."
    }
    static func summaryForUnarchiveCustomExercise(_ ex: CustomExercise) -> String {
        "“\(ex.name)” will appear in the picker again."
    }

    /// SOLE mint site — set_custom_exercise_dimensions. Re-resolve (gone / bundled id → no write), re-read the
    /// LIVE reference count (≥1 → frozen reject BEFORE the repo throw), re-validate the rows into `[Dimension]`
    /// (label-without-options → reject), mint, delegate.
    @discardableResult
    static func confirmSetCustomExerciseDimensions(_ args: SetCustomExerciseDimensionsArgs, context: ModelContext,
                                                   executor: WriteCommandExecutor) throws -> RoutineWriteOutcome {
        guard let ex = resolveCustomExercise(args.exerciseID, in: context) else { return .gone(customExerciseGoneMessage) }
        let refs = try customExerciseReferenceCount(ex, in: context)
        guard refs == 0 else { return .rejected(dimensionsFrozenMessage(name: ex.name, count: refs)) }
        switch resolveCustomExerciseDimensions(args.dimensions) {
        case .rejected(let message):
            return .rejected(message)
        case .valid(let dims):
            let token = ConfirmedAgentWrite()   // ← private init reachable only here
            try executor.setCustomExerciseDimensions(ex, to: dims, origin: .agent, confirmed: token)
            return .done
        }
    }

    /// SOLE mint site — set_custom_exercise_loadKind. Re-resolve (gone → no write), validate the kind (illegal →
    /// reject), re-read the LIVE reference count (≥1 → frozen reject), then set the DERIVED `loadType` AND the
    /// `loadKind` through the executor's pairing so exactly ONE save persists both (the loadKind call saves).
    @discardableResult
    static func confirmSetCustomExerciseLoadKind(_ args: SetCustomExerciseLoadKindArgs, context: ModelContext,
                                                 executor: WriteCommandExecutor) throws -> RoutineWriteOutcome {
        guard let ex = resolveCustomExercise(args.exerciseID, in: context) else { return .gone(customExerciseGoneMessage) }
        guard LoadKind.isValid(args.loadKind), let option = LoadKindOption(rawValue: args.loadKind) else {
            return .rejected(customExerciseInvalidLoadKindMessage)
        }
        let refs = try customExerciseReferenceCount(ex, in: context)
        guard refs == 0 else { return .rejected(loadKindFrozenMessage(name: ex.name, count: refs)) }
        let token = ConfirmedAgentWrite()   // ← private init reachable only here
        try executor.setCustomExerciseLoadType(ex, to: option.loadType, origin: .agent, confirmed: token) // sets, no save
        try executor.setCustomExerciseLoadKind(ex, to: args.loadKind, origin: .agent, confirmed: token)   // sets + single save
        return .done
    }

    /// SOLE mint site — delete_custom_exercise. Re-resolve (gone → no write), re-read the LIVE reference count
    /// (≥1 → REFUSE + name archive, NEVER auto-archive), mint, delegate. Flat single-row delete at 0 refs.
    @discardableResult
    static func confirmDeleteCustomExercise(_ args: CustomExerciseTargetArgs, context: ModelContext,
                                            executor: WriteCommandExecutor) throws -> RoutineWriteOutcome {
        guard let ex = resolveCustomExercise(args.exerciseID, in: context) else { return .gone(customExerciseGoneMessage) }
        let refs = try customExerciseReferenceCount(ex, in: context)
        guard refs == 0 else { return .rejected(deleteHasReferencesMessage(name: ex.name, count: refs)) }
        let token = ConfirmedAgentWrite()   // ← private init reachable only here
        try executor.deleteCustomExercise(ex, origin: .agent, confirmed: token)
        return .done
    }

    /// SOLE mint site — archive_custom_exercise. NOT reference-gated (always succeeds at any ref count — it only
    /// sets `archivedAt`). Re-resolve (gone → no write), mint, delegate.
    @discardableResult
    static func confirmArchiveCustomExercise(_ args: CustomExerciseTargetArgs, context: ModelContext,
                                             executor: WriteCommandExecutor) throws -> RoutineWriteOutcome {
        guard let ex = resolveCustomExercise(args.exerciseID, in: context) else { return .gone(customExerciseGoneMessage) }
        let token = ConfirmedAgentWrite()   // ← private init reachable only here
        try executor.archiveCustomExercise(ex, origin: .agent, confirmed: token)
        return .done
    }

    /// SOLE mint site — unarchive_custom_exercise. NOT reference-gated. Re-resolve (gone → no write), re-check the
    /// unique-name rule (its name now held by another exercise or a built-in → `.rejected`, no write), mint, delegate.
    @discardableResult
    static func confirmUnarchiveCustomExercise(_ args: CustomExerciseTargetArgs, context: ModelContext,
                                               executor: WriteCommandExecutor) throws -> RoutineWriteOutcome {
        guard let ex = resolveCustomExercise(args.exerciseID, in: context) else { return .gone(customExerciseGoneMessage) }
        if let holder = CustomExerciseNameRule.unarchiveClash(for: ex, customs: allCustomExercises(in: context)) {
            return .rejected(CustomExerciseNameRule.unarchiveRefusedMessage(exerciseName: ex.name, holder: holder))
        }
        let token = ConfirmedAgentWrite()   // ← private init reachable only here
        try executor.unarchiveCustomExercise(ex, origin: .agent, confirmed: token)
        return .done
    }

    /// Resolve (label, options) rows into ordered `[Dimension]`, REUSING the UI's `CustomExerciseInput.resolveDimensions`
    /// (same label→key slug + first-option-default + label-without-options reject the picker uses, so agent-built
    /// dimension keys are byte-identical). Zero rows = zero dimensions (valid, mirrors dip).
    static func resolveCustomExerciseDimensions(_ rows: [CustomExerciseCreateValidator.DimRow])
        -> CustomExerciseDimensionsOutcome {
        let inputRows = rows.map { (label: $0.label, optionsRaw: $0.options.joined(separator: "\n")) }
        switch CustomExerciseInput.resolveDimensions(inputRows) {
        case .success(let dims):
            return .valid(dims)
        case .failure(.labelWithoutOptions(let row)):
            return .rejected("Variation \(row + 1) has a name but no options — give it at least one option, or remove it.")
        }
    }

    /// Result of `resolveCustomExerciseDimensions` — built `[Dimension]` or a display reject reason.
    enum CustomExerciseDimensionsOutcome: Equatable {
        case valid([Dimension])
        case rejected(String)
    }
}

/// The `.agent`-path gate error thrown by `WriteCommandExecutor.run` (Phase 5.3 write-tools Slice 1).
enum WriteGateError: Error, CustomStringConvertible {
    /// `.agent` + confirmable with NO `ConfirmedAgentWrite` — a programmer error / spoof path. Loud on purpose:
    /// a silent no-op would hide a broken gate.
    case confirmationRequired(WriteCommand)
    /// `.agent` + blocked — refuse and redirect to the UI. Reachable as of write-tools Slice 2 (the five Q6 ops).
    case blocked(uiRedirect: String)

    var description: String {
        switch self {
        case .confirmationRequired(let c): return "agent write '\(c.rawValue)' requires confirmation (no token)"
        case .blocked(let redirect): return "agent may not perform this write — \(redirect)"
        }
    }
}

/// The body-unreachable sentinel for a `.blocked` command (write-tools Slice 2). A blocked op has NO executor
/// write body — it exists only to be refused on the `.agent` path, where `run(_:origin:_:)` throws
/// `WriteGateError.blocked` BEFORE any closure runs. `.userUI`/`.system` are not legitimate callers (the real
/// user path is the dedicated screen/service named in the command's `uiRedirect`), so if one ever reaches the
/// closure it HARD-FAILS by throwing this — never a silent write, never a silent no-op. Distinct from
/// `WriteGateError` on purpose: this is NOT the gate; it is the deliberately-unbuilt body.
enum BlockedWriteError: Error, CustomStringConvertible {
    case hasNoExecutorBody(WriteCommand)

    var description: String {
        switch self {
        case .hasNoExecutorBody(let c): return "blocked write '\(c.rawValue)' has no executor body — it is refused, never performed"
        }
    }
}
