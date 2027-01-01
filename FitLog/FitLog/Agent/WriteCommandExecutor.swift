import Foundation
import SwiftData

/// The single write chokepoint (Phase 5.3, components #6 command layer / #9 confirmation, LOCKED —
/// see docs/features/agent-layer.md "Command-layer API shape").
///
/// It holds the SwiftData `ModelContext` and adds the command layer above it: every write flows through one
/// `run(_:origin:_:)` funnel keyed by a `WriteCommand` and tagged with a `WriteOrigin`, so the confirm-class
/// and (later) its enforcement live in ONE place. Both the SwiftUI views and the agent call this executor —
/// the two clients cannot diverge (#6).
///
/// **Two kinds of write live here:**
/// - **Repo-backed (Slice 1):** routines, custom exercises, memory, session/variation deletes — these delegate
///   1:1 to `WorkoutRepository` (which stays the SwiftData boundary, unchanged).
/// - **Inline (Slice 2):** set / session / note / bodyweight writes that used to live inline in views — the
///   command performs the `ModelContext` operation the view did (same insert/delete/property-set + `save`, same
///   order); a set log, edit or delete, an RIR change, a workout's start or finish, and a weigh-in delete, also undo
///   their own change when the save fails, and a set delete or a weigh-in delete first saves the context's other pending
///   changes (see "Sets", "Session lifecycle", "Bodyweight"). View-side concerns (input reading, unit conversion, the rest timer, the error toast,
///   view-dictionary bookkeeping, and voice-note file I/O) stay in the view.
///
/// **Workout notifications live here (follow-up aw, 2026-10-06).** A start, finish, discard, set log and set edit
/// carry their notification side effects with them — permission + the stale-workout alert on start; both alerts
/// cancelled when an ACTIVE workout ends; the stale-workout alert rescheduled on a set write in an active workout —
/// so every caller (Today, the finish sheet, the logger, Coach) gets them, and only after the save succeeded. See
/// docs/features/notifications.md.
///
/// **`origin` is REQUIRED with NO DEFAULT** (`WriteOrigin`): every call site states who originated the write.
/// A missing origin must fail to compile, never silently default to `.userUI` and skip a future agent-write
/// check. **Confirm-class is CARRIED on `WriteCommand` but NOT enforced here** — enforcement (blocked → refuse
/// + `uiRedirect`; confirmable → require prior confirmation; branch on `origin`) lands with the write-tools
/// build, where an agent caller can prove blocked/confirmable behavior by plant-and-catch. A check with no
/// failing caller is inert, so none is added now — `run(_:origin:_:)` is the seam that enforcement will fill.
///
/// No actor isolation, mirroring `WorkoutRepository`: it performs synchronous `ModelContext` writes and is
/// called from `@MainActor` view contexts, exactly as the repository is today.
struct WriteCommandExecutor {
    private let context: ModelContext
    private let notifier: WorkoutNotifying
    /// The recordings folder a session or variation delete removes its owners' `.m4a` files from — a TEST SEAM ((ga)),
    /// handed to the repository's own `audioDirectoryOverride`: unit tests run inside the app, so the default is the
    /// app's real `Application Support/VoiceNotes/` — on a phone, the user's. nil in production → the real folder.
    private let audioDirectoryOverride: URL?
    /// A TEST SEAM: makes `setRoutineWeekdays`' save fail (a real SwiftData save error can't be forced). nil in production.
    var weekdaysSaveFault: (() -> Error?)? = nil
    /// The save `logSet`, `updateSet` and `deleteSet` — and only they — run (a real SwiftData save error can't be
    /// forced). nil → the context's own `save()`. Unit tests pass a throwing one; the logger's simulator-only UI-test
    /// seam (`LoggerSetWriteExecutor`, `Views/ActiveWorkoutSetWrites.swift`) passes one that fails once.
    private let saveSetWrite: (() throws -> Void)?
    /// The one save `copyWorkout` runs (a real SwiftData save error can't be forced). nil → the context's own `save()`.
    /// Unit tests pass a throwing one.
    private let saveCopyWrite: (() throws -> Void)?
    /// The one save `createRoutineWithEntries`, `addRoutineEntries` and `logSets` run, and the delete's own save of
    /// `deleteBodyweightEntries` (a real SwiftData save error can't be forced). nil → the context's own `save()`. Unit
    /// tests pass a throwing one; Coach passes `batchConfirmSaveFault`.
    private let saveBatchWrite: (() throws -> Void)?
    /// The save `startSession`, both `finishSession` overloads and `updateSetRIR` — and only they — run (a real SwiftData
    /// save error can't be forced). nil → the context's own `save()`. Unit tests pass a throwing one; Coach passes
    /// `sessionConfirmSaveFault`; the simulator-only UI-test seam (`WorkoutSessionWriteExecutor`,
    /// `Views/ActiveWorkoutSessionWrites.swift`) passes one that fails once.
    private let saveSessionWrite: (() throws -> Void)?
    private var repository: WorkoutRepository {
        var repository = WorkoutRepository(context: context)
        repository.audioDirectoryOverride = audioDirectoryOverride
        return repository
    }

    /// `notifier` defaults to the live `NotificationService` calls; only a test passes another — or an
    /// `audioDirectoryOverride`, or a `saveSetWrite`, or a `saveCopyWrite`, or a `saveBatchWrite`, or a
    /// `saveSessionWrite`.
    init(context: ModelContext, notifier: WorkoutNotifying = LiveWorkoutNotifier(),
         audioDirectoryOverride: URL? = nil, saveSetWrite: (() throws -> Void)? = nil,
         saveCopyWrite: (() throws -> Void)? = nil, saveBatchWrite: (() throws -> Void)? = nil,
         saveSessionWrite: (() throws -> Void)? = nil) {
        self.context = context
        self.notifier = notifier
        self.audioDirectoryOverride = audioDirectoryOverride
        self.saveSetWrite = saveSetWrite
        self.saveCopyWrite = saveCopyWrite
        self.saveBatchWrite = saveBatchWrite
        self.saveSessionWrite = saveSessionWrite
    }

    // In a debug build, `saveSet`, `saveSetsCard` and `saveSession` — and no other save here — first ask Developer Tools'
    // switch "Fail the next save" (`DebugSaveFault`): armed, it throws in place of the save, once, and the write's own undo
    // runs. Nothing of it is in a Release build.

    /// The save of a set write: the injected one, else the context's own.
    private func saveSet() throws {
        #if DEBUG
        try DebugSaveFault.shared.throwIfArmed()
        #endif
        if let saveSetWrite { try saveSetWrite() } else { try context.save() }
    }

    /// The one save of a routine card's or the sets card's write, or of a weigh-in delete: the injected one, else the
    /// context's own.
    private func saveBatch() throws {
        if let saveBatchWrite { try saveBatchWrite() } else { try context.save() }
    }

    /// The save of the sets card's write (`logSets`): `saveBatch()`, asking the debug switch first — which the routine
    /// cards and the weigh-in delete, saving through `saveBatch()` itself, never do.
    private func saveSetsCard() throws {
        #if DEBUG
        try DebugSaveFault.shared.throwIfArmed()
        #endif
        try saveBatch()
    }

    /// The save of a workout's start, a workout's finish or an RIR change: the injected one, else the context's own.
    private func saveSession() throws {
        #if DEBUG
        try DebugSaveFault.shared.throwIfArmed()
        #endif
        if let saveSessionWrite { try saveSessionWrite() } else { try context.save() }
    }

    /// Follow-up (aw): an ACTIVE workout ended (finish or discard) → cancel both of its alerts. Called only after
    /// the write returned, so a failed save cancels nothing; and only when the workout WAS active before the write,
    /// so deleting a finished workout (History) or a ghost row (launch cleanup) never cancels the current workout's
    /// alerts.
    private func cancelWorkoutAlerts(ifWasActive wasActive: Bool) {
        guard wasActive else { return }
        notifier.cancelStaleWorkoutAlert()
        notifier.cancelRestDoneAlert()
    }

    /// The single funnel every write passes through, keyed by its `WriteCommand`, tagged with `origin`, and —
    /// for the `.agent` path — gated on confirm-class + an unforgeable `ConfirmedAgentWrite` (write-tools Slice 1).
    ///
    /// - `.userUI` / `.system` → write, UNCHANGED (a tap/swipe is its own confirmation; a system task has no
    ///   user). Behavior-preserving for every Slice 1–2 caller.
    /// - `.agent` + `blocked` → REFUSE with the command's `uiRedirect` (never writes). Slice 1 stubs this — no
    ///   command is `.blocked` yet; the real blocked ops + redirects land in write-tools Slice 2.
    /// - `.agent` + `confirmable` + no token → THROW `confirmationRequired` (LOUD — a programmer-error / spoof
    ///   path; a silent no-op would hide a broken gate). NEVER writes.
    /// - `.agent` + `confirmable` + token → write. The token can only come from `ConfirmedAgentWrite.confirmLogSet`
    ///   (private init), so this is the true last-line gate, not a spoofable flag.
    private func run<T>(_ command: WriteCommand, origin: WriteOrigin,
                        confirmed: ConfirmedAgentWrite? = nil, _ body: () throws -> T) throws -> T {
        switch origin {
        case .userUI, .system:
            return try body()
        case .agent:
            switch command.confirmClass {
            case .blocked:
                throw WriteGateError.blocked(uiRedirect: command.uiRedirect ?? "Do this yourself in the app.")
            case .confirmable:
                guard confirmed != nil else { throw WriteGateError.confirmationRequired(command) }
                return try body()
            }
        }
    }

    // MARK: - Blocked ops (Slice 2 — Q6 never-allowed)

    /// The sole entry point for a `.blocked` Q6 op. These have NO write body: the point is that the `.agent`
    /// path is REFUSED. `run` throws `WriteGateError.blocked` with the command's `uiRedirect` BEFORE the closure,
    /// so an agent-origin call never writes and returns the general-Settings redirect. A non-agent origin (no
    /// legitimate caller — the real user path is the dedicated screen/service in `uiRedirect`) passes the gate
    /// and hits the closure, which HARD-FAILS by throwing `BlockedWriteError` — never a silent write/no-op. The
    /// `precondition` keeps a confirmable command from being routed here by mistake.
    func runBlocked(_ command: WriteCommand, origin: WriteOrigin) throws {
        precondition(command.confirmClass == .blocked, "runBlocked requires a .blocked command, got \(command.rawValue)")
        try run(command, origin: origin) {
            throw BlockedWriteError.hasNoExecutorBody(command)
        }
    }

    // MARK: - Routines

    /// `confirmed` is honored ONLY on the `.agent` path (Family 4 B1 routine writes); `.userUI` callers
    /// (`RoutinesView`) omit it (default nil) and are UNCHANGED — a tap/swipe is its own confirmation.
    @discardableResult
    func createRoutine(name: String, origin: WriteOrigin, confirmed: ConfirmedAgentWrite? = nil) throws -> Routine {
        try run(.createRoutine, origin: origin, confirmed: confirmed) { try repository.createRoutine(name: name) }
    }

    func renameRoutine(_ routine: Routine, to name: String, origin: WriteOrigin, confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.renameRoutine, origin: origin, confirmed: confirmed) { try repository.renameRoutine(routine, to: name) }
    }

    func reorderRoutines(_ ordered: [Routine], origin: WriteOrigin, confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.reorderRoutines, origin: origin, confirmed: confirmed) { try repository.reorderRoutines(ordered) }
    }

    func deleteRoutine(_ routine: Routine, origin: WriteOrigin, confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.deleteRoutine, origin: origin, confirmed: confirmed) { try repository.deleteRoutine(routine) }
    }

    /// `confirmed` is honored ONLY on the `.agent` path (Family 4 B2 entry writes); `.userUI` callers
    /// (`RoutinesView`) omit it (default nil) and are UNCHANGED.
    @discardableResult
    func addEntry(to routine: Routine, exerciseID: String, variationKey: String, origin: WriteOrigin,
                  confirmed: ConfirmedAgentWrite? = nil) throws -> RoutineExercise {
        try run(.addRoutineEntry, origin: origin, confirmed: confirmed) {
            try repository.addEntry(to: routine, exerciseID: exerciseID, variationKey: variationKey)
        }
    }

    func removeEntry(_ entry: RoutineExercise, origin: WriteOrigin, confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.removeRoutineEntry, origin: origin, confirmed: confirmed) { try repository.removeEntry(entry) }
    }

    func reorderEntries(_ ordered: [RoutineExercise], origin: WriteOrigin, confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.reorderRoutineEntries, origin: origin, confirmed: confirmed) { try repository.reorderEntries(ordered) }
    }

    /// The routine card (`create_routine` with its exercises): the routine — its `sortOrder` the highest plus 1, as
    /// `WorkoutRepository.createRoutine` gives it — and one entry per item, `orderIndex` 0, 1, 2 … in order, in ONE save
    /// (`saveBatchWrite`). A failed save takes every inserted object back out and rethrows, so nothing is stored.
    @discardableResult
    func createRoutineWithEntries(name: String, entries: [AgentRoutineCardKeyedEntry], origin: WriteOrigin,
                                  confirmed: ConfirmedAgentWrite? = nil) throws -> Routine {
        try run(.createRoutineWithEntries, origin: origin, confirmed: confirmed) {
            try WriteCommandExecutorRoutineCards.createRoutine(name: name, entries: entries, in: context, save: saveBatch)
        }
    }

    /// The add-exercises card (`add_entries`): one entry per item, `orderIndex` continuing after the routine's highest
    /// (0 when it has none), in order, in ONE save (`saveBatchWrite`). A failed save takes every inserted entry back out
    /// and rethrows, so none is stored.
    @discardableResult
    func addRoutineEntries(to routine: Routine, entries: [AgentRoutineCardKeyedEntry], origin: WriteOrigin,
                           confirmed: ConfirmedAgentWrite? = nil) throws -> [RoutineExercise] {
        try run(.addRoutineEntries, origin: origin, confirmed: confirmed) {
            try WriteCommandExecutorRoutineCards.addEntries(to: routine, entries: entries, in: context, save: saveBatch)
        }
    }

    /// Set a routine's weekdays (v14, routines linked to weekdays; routines.md RT14) — from the routine's "Days"
    /// section only: no Coach write tool names `.setRoutineWeekdays`. The stored value comes from
    /// `RoutineWeekdays.storedMask`, so "none" is nil, never 0. A failed save puts the previous value back before
    /// rethrowing, so the editor never shows days that weren't saved; the caller shows the failure toast.
    func setRoutineWeekdays(_ routine: Routine, to weekdays: Set<Int>, origin: WriteOrigin,
                            confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.setRoutineWeekdays, origin: origin, confirmed: confirmed) {
            let previous = routine.weekdayMask
            routine.weekdayMask = RoutineWeekdays.storedMask(weekdays)
            do {
                if let fault = weekdaysSaveFault?() { throw fault }
                try context.save()
            } catch {
                routine.weekdayMask = previous
                throw error
            }
        }
    }

    // MARK: - Custom exercises

    /// `confirmed` is honored ONLY on the `.agent` path (Family 4 B3 custom-exercise FREE edits); `.userUI`
    /// callers (`CustomExerciseEditView`) omit it (default nil) and are UNCHANGED.
    @discardableResult
    func createCustomExercise(
        name: String, dimensions: [Dimension], loadType: String, loadKind: String,
        defaultIncrementKg: Double = 2.5, defaultRestSeconds: Int = 120, origin: WriteOrigin,
        confirmed: ConfirmedAgentWrite? = nil
    ) throws -> CustomExercise {
        try run(.createCustomExercise, origin: origin, confirmed: confirmed) {
            try repository.createCustomExercise(
                name: name, dimensions: dimensions, loadType: loadType, loadKind: loadKind,
                defaultIncrementKg: defaultIncrementKg, defaultRestSeconds: defaultRestSeconds)
        }
    }

    func renameCustomExercise(_ ex: CustomExercise, to name: String, origin: WriteOrigin,
                              confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.renameCustomExercise, origin: origin, confirmed: confirmed) { try repository.renameCustomExercise(ex, to: name) }
    }

    /// `confirmed` is honored ONLY on the `.agent` path (Family 4 B4 FROZEN edits — freeze-checked at
    /// propose+confirm before we get here); `.userUI` callers (`CustomExerciseEditView`) omit it and are UNCHANGED.
    func setCustomExerciseDimensions(_ ex: CustomExercise, to dimensions: [Dimension], origin: WriteOrigin,
                                     confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.setCustomExerciseDimensions, origin: origin, confirmed: confirmed) { try repository.setCustomExerciseDimensions(ex, to: dimensions) }
    }

    func setCustomExerciseLoadKind(_ ex: CustomExercise, to loadKind: String, origin: WriteOrigin,
                                   confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.setCustomExerciseLoadKind, origin: origin, confirmed: confirmed) { try repository.setCustomExerciseLoadKind(ex, to: loadKind) }
    }

    /// The direct `loadType` model-property write, swept into the chokepoint (Slice 2, the Slice-1 carry).
    /// Matches the view's original behavior EXACTLY: it sets `loadType` and does NOT save — the caller's
    /// immediately-following `setCustomExerciseLoadKind` performs the single save that persists both.
    func setCustomExerciseLoadType(_ ex: CustomExercise, to loadType: String, origin: WriteOrigin,
                                   confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.setCustomExerciseLoadKind, origin: origin, confirmed: confirmed) { ex.loadType = loadType }
    }

    func setCustomExerciseDefaults(_ ex: CustomExercise, incrementKg: Double, restSeconds: Int, origin: WriteOrigin,
                                   confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.setCustomExerciseDefaults, origin: origin, confirmed: confirmed) {
            try repository.setCustomExerciseDefaults(ex, incrementKg: incrementKg, restSeconds: restSeconds)
        }
    }

    func archiveCustomExercise(_ ex: CustomExercise, origin: WriteOrigin,
                               confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.archiveCustomExercise, origin: origin, confirmed: confirmed) { try repository.archiveCustomExercise(ex) }
    }

    func unarchiveCustomExercise(_ ex: CustomExercise, origin: WriteOrigin,
                                 confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.unarchiveCustomExercise, origin: origin, confirmed: confirmed) { try repository.unarchiveCustomExercise(ex) }
    }

    func deleteCustomExercise(_ ex: CustomExercise, origin: WriteOrigin,
                              confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.deleteCustomExercise, origin: origin, confirmed: confirmed) { try repository.deleteCustomExercise(ex) }
    }

    // MARK: - Agent memory

    @discardableResult
    func addMemory(text: String, provenance: AgentMemoryProvenance, origin: WriteOrigin) throws -> AgentMemory {
        try run(.addMemory, origin: origin) { try repository.addMemory(text: text, provenance: provenance) }
    }

    func updateMemory(_ memory: AgentMemory, text: String, origin: WriteOrigin) throws {
        try run(.updateMemory, origin: origin) { try repository.updateMemory(memory, text: text) }
    }

    func deleteMemory(_ memory: AgentMemory, origin: WriteOrigin) throws {
        try run(.deleteMemory, origin: origin) { try repository.deleteMemory(memory) }
    }

    // MARK: - Entity deletes

    /// Discard (HARD delete) a session and its cascade. `confirmed` is honored ONLY on the `.agent` path
    /// (discard_session, Family 2; Coach's workout delete card, coach.md C22); `.userUI` callers (the UI discard,
    /// History's workout delete) omit it (default nil) and are unchanged.
    func deleteSession(_ session: WorkoutSession, origin: WriteOrigin,
                       confirmed: ConfirmedAgentWrite? = nil) throws {
        let wasActive = session.status == "active"   // read BEFORE the row is deleted
        try run(.deleteSession, origin: origin, confirmed: confirmed) { try repository.deleteSession(session) }
        cancelWorkoutAlerts(ifWasActive: wasActive)
    }

    /// Delete one variation's sets and notes from a session (and the session with them when no other set remains).
    /// `confirmed` is honored ONLY on the `.agent` path (Coach's exercise delete card, coach.md C22); `.userUI` callers
    /// (History's exercise delete) omit it (default nil) and are unchanged.
    @discardableResult
    func deleteVariation(variationKey vk: String, from session: WorkoutSession, origin: WriteOrigin,
                         confirmed: ConfirmedAgentWrite? = nil) throws -> Bool {
        try run(.deleteVariation, origin: origin, confirmed: confirmed) {
            try repository.deleteVariation(variationKey: vk, from: session)
        }
    }

    // MARK: - Sets (Slice 2 — inline view-writes)
    //
    // A FAILED SET WRITE IS UNDONE, for every origin (the logger's taps and Coach's confirms alike): when the save
    // throws, `logSet`, `updateSet` and `deleteSet` undo their OWN change — and nothing else — before rethrowing, so
    // no later save (another write's, or SwiftData's autosave) stores what the user was told did not save. `logSet`
    // and `updateSet` undo their change by hand and never roll back. `deleteSet` saves the context's other pending
    // changes first, then rolls back its own delete: SwiftData offers no call that takes back one pending delete —
    // `context.insert` of the set does not. Every other pending change survives all three. The notification
    // side effects stay after `run`, so they still run only when the save succeeded. docs/features/agent-layer.md
    // ("Write tools and the command layer").

    /// Log a newly-built set: insert, stamp the session's interaction time only when the session is ACTIVE, save. A
    /// set added to a finished workout leaves the session's times as they are (history.md HI9; its caller builds it
    /// with `FinishedWorkoutEdit.addedSet`). The caller builds the `WorkoutSet` (the view from its inputs, Coach in
    /// `confirmLogSet`); the view runs its own rest timer. A failed save takes the set back out (a new, unsaved model is
    /// discarded by `delete`) and puts back the interaction time it stamped. After the save, a set in an ACTIVE workout
    /// reschedules the stale-workout alert (aw). `confirmed` is honored ONLY on the `.agent` path (see `run`).
    func logSet(_ set: WorkoutSet, in session: WorkoutSession, origin: WriteOrigin,
                confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.logSet, origin: origin, confirmed: confirmed) {
            let stamps = session.status == "active"   // HI9: a finished workout's times never change
            let previousInteraction = session.lastInteractionAt
            context.insert(set)
            if stamps { session.lastInteractionAt = Date() }
            do {
                try saveSet()
            } catch {
                context.delete(set)
                if stamps { session.lastInteractionAt = previousInteraction }
                throw error
            }
        }
        if session.status == "active" { notifier.scheduleStaleWorkoutAlert() }
    }

    /// The sets card (`log_sets` with two sets or more; the sets built in `ConfirmedAgentWrite.confirmLogSets`): insert
    /// every set, stamp the session's interaction time ONCE (an ACTIVE session only, as `logSet`), and save ONCE through
    /// `saveSetsCard()`, which runs the routine cards' injectable save (`saveBatchWrite`). A failed save takes every set
    /// back out, puts the time back and rethrows, so no set of the card is stored, then or by a later save — and no
    /// notifier call is made. After the save, the stale-workout alert is rescheduled ONCE (aw). No rest timer.
    /// `confirmed` is honored ONLY on `.agent`.
    func logSets(_ sets: [WorkoutSet], in session: WorkoutSession, origin: WriteOrigin,
                 confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.logSets, origin: origin, confirmed: confirmed) {
            try WriteCommandExecutorSetsCard.logSets(sets, in: session, context: context, save: saveSetsCard)
        }
        if session.status == "active" { notifier.scheduleStaleWorkoutAlert() }
    }

    /// Apply an edit to an existing set: the field values the caller computed (the view from its inputs, Coach in
    /// `confirmSetEdit`), then — only when the session is ACTIVE — `loggedAt` and the session interaction time, and
    /// save. An edit of a finished workout keeps both as they are (history.md HI9). A failed save puts back what the
    /// write changed — all nine values, or the seven field values for a finished workout — as they were in memory just
    /// before the write. After the save, an edit in an ACTIVE workout reschedules the stale-workout alert (aw).
    func updateSet(_ set: WorkoutSet, loadMode: String, externalLoadKg: Double?, stackPosition: Int?,
                   bandLabel: String?, reps: Int, setKind: String, rir: Int?,
                   in session: WorkoutSession, origin: WriteOrigin,
                   confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.updateSet, origin: origin, confirmed: confirmed) {
            let stamps = session.status == "active"   // HI9: a finished workout's times never change
            let before = (loadMode: set.loadMode, externalLoadKg: set.externalLoadKg, stackPosition: set.stackPosition,
                          bandLabel: set.bandLabel, reps: set.reps, setKind: set.setKind, rir: set.rir,
                          loggedAt: set.loggedAt, interaction: session.lastInteractionAt)
            set.loadMode = loadMode
            set.externalLoadKg = externalLoadKg
            set.stackPosition = stackPosition
            set.bandLabel = bandLabel
            set.reps = reps
            set.setKind = setKind
            set.rir = rir
            if stamps { set.loggedAt = Date(); session.lastInteractionAt = Date() }
            do {
                try saveSet()
            } catch {
                set.loadMode = before.loadMode
                set.externalLoadKg = before.externalLoadKg
                set.stackPosition = before.stackPosition
                set.bandLabel = before.bandLabel
                set.reps = before.reps
                set.setKind = before.setKind
                set.rir = before.rir
                if stamps { set.loggedAt = before.loggedAt; session.lastInteractionAt = before.interaction }
                throw error
            }
        }
        if session.status == "active" { notifier.scheduleStaleWorkoutAlert() }
    }

    /// Delete a set and save. First the context's OWN save stores its other pending changes (if it throws, nothing
    /// was deleted and the error leaves as is), so the delete is the only pending change; then the delete is saved
    /// through `saveSet()` — the injectable save stands for the delete's own save. When that save throws,
    /// `context.rollback()` discards the delete alone (as `WorkoutRepository.commitDeletion` rolls back a failed
    /// delete), so the set stays stored and shown and no later save deletes it.
    func deleteSet(_ set: WorkoutSet, origin: WriteOrigin, confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.deleteSet, origin: origin, confirmed: confirmed) {
            try context.save()
            context.delete(set)
            do {
                try saveSet()
            } catch {
                context.rollback()
                throw error
            }
        }
    }

    /// Toggle/clear a logged set's RIR (the post-log pill). Sets `rir` and saves. `confirmed` is honored ONLY
    /// on the `.agent` path (see `run`); `.userUI` callers omit it (default nil) and are unchanged. The
    /// change_set_rir agent tool (Slice 3b-1a) passes a token minted in `ConfirmedAgentWrite.confirmSetRIR`.
    /// A failed save (`saveSessionWrite`) puts the RIR from before the call back, by hand — never a rollback — and
    /// rethrows, so no later save stores the failed change.
    func updateSetRIR(_ set: WorkoutSet, to rir: Int?, origin: WriteOrigin,
                      confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.updateSetRIR, origin: origin, confirmed: confirmed) {
            let previous = set.rir
            set.rir = rir
            do {
                try saveSession()
            } catch {
                set.rir = previous
                throw error
            }
        }
    }

    // MARK: - Session lifecycle (Slice 2 — inline view-writes)
    //
    // A FAILED START OR FINISH IS UNDONE, for every origin (Today's and the finish sheet's taps and Coach's confirms
    // alike): when the save (`saveSessionWrite`) throws, each method undoes its OWN change by hand — never a rollback, so
    // every other pending change of the context survives — and rethrows, so no later save stores what the user was told
    // did not save, and a second try starts from the same state. No notifier call follows a failed save.

    /// Start a session: insert it and save. A failed save takes the new session back out (a new, unsaved model is
    /// discarded by `delete`, as in `logSet`) and rethrows, so no workout is stored, then or by a later save. After a
    /// save that worked (follow-up aw): ask for notification permission — at WORKOUT START, from Today or Coach alike
    /// (iOS prompts once; repeat calls are no-ops) — and schedule the stale-workout alert.
    func startSession(_ session: WorkoutSession, origin: WriteOrigin,
                      confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.startSession, origin: origin, confirmed: confirmed) {
            context.insert(session)
            do {
                try saveSession()
            } catch {
                context.delete(session)
                throw error
            }
        }
        notifier.requestPermission()
        notifier.scheduleStaleWorkoutAlert()
    }

    /// Finish a session (the Today "Finish" button): mark finished + stamp `finishedAt`, then save. A failed save puts
    /// both back to what they were before the call and rethrows, so the workout goes on. `confirmed` is honored ONLY on
    /// the `.agent` path (finish_session, Build 2b); `.userUI` callers omit it and are unchanged. A finish with a note or
    /// a recording is the overload below.
    func finishSession(_ session: WorkoutSession, origin: WriteOrigin,
                       confirmed: ConfirmedAgentWrite? = nil) throws {
        let wasActive = session.status == "active"
        try run(.finishSession, origin: origin, confirmed: confirmed) {
            let before = (status: session.status, finishedAt: session.finishedAt)
            session.status = "finished"
            session.finishedAt = Date()
            do {
                try saveSession()
            } catch {
                session.status = before.status
                session.finishedAt = before.finishedAt
                throw error
            }
        }
        cancelWorkoutAlerts(ifWasActive: wasActive)
    }

    /// Finish a session from the finish sheet, persisting the session note + session voice-note fields the
    /// sheet already computed. A failed save puts all five fields — `status`, `finishedAt`, `note`, `audioPath` and
    /// `durationSec` — back to what they were before the call and rethrows; the sheet keeps what the user typed and
    /// recorded, so a second Save stores it. `confirmed` is honored ONLY on the `.agent` path (finish_session-with-note,
    /// shape (b)); the `.userUI` sheet caller omits it (default nil) and is unchanged.
    func finishSession(_ session: WorkoutSession, note: String?, audioPath: String?, durationSec: Double?,
                       origin: WriteOrigin, confirmed: ConfirmedAgentWrite? = nil) throws {
        let wasActive = session.status == "active"
        try run(.finishSession, origin: origin, confirmed: confirmed) {
            let before = (status: session.status, finishedAt: session.finishedAt, note: session.note,
                          audioPath: session.audioPath, durationSec: session.durationSec)
            session.finishedAt = Date()
            session.status = "finished"
            session.note = note
            session.audioPath = audioPath
            session.durationSec = durationSec
            do {
                try saveSession()
            } catch {
                session.status = before.status
                session.finishedAt = before.finishedAt
                session.note = before.note
                session.audioPath = before.audioPath
                session.durationSec = before.durationSec
                throw error
            }
        }
        cancelWorkoutAlerts(ifWasActive: wasActive)
    }

    /// Store a one-card copy (built by `AgentWorkoutCopyBuilder`): insert the new finished workout and every set, then
    /// save ONCE. A failed save takes every inserted object back out (a new, unsaved model is discarded by `delete`) and
    /// rethrows, so nothing of the copy is stored. No notifier call: the copy is finished, never active.
    func copyWorkout(session: WorkoutSession, sets: [WorkoutSet], origin: WriteOrigin,
                     confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.copyWorkout, origin: origin, confirmed: confirmed) {
            context.insert(session)
            for set in sets { context.insert(set) }
            do {
                if let saveCopyWrite { try saveCopyWrite() } else { try context.save() }
            } catch {
                for set in sets { context.delete(set) }
                context.delete(session)
                throw error
            }
        }
    }

    // MARK: - Notes — written text (Slice 2 — inline view-writes)

    /// Insert a newly-built text note and save. The view keeps its `noteEntities` bookkeeping. `confirmed` is
    /// honored ONLY on the `.agent` path (write_exercise_note, Build 3a-2 — a NEW note); `.userUI` callers omit
    /// it (default nil) and are unchanged.
    func insertNote(_ note: ExerciseNote, origin: WriteOrigin, confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.insertNote, origin: origin, confirmed: confirmed) {
            context.insert(note)
            try context.save()
        }
    }

    /// Set a note's text and save (covers edit, clear-to-empty on an audio note, transcript apply, replace).
    /// `confirmed` is honored ONLY on the `.agent` path (via `applyNoteText`); `.userUI` callers omit it.
    func updateNoteText(_ note: ExerciseNote, to text: String, origin: WriteOrigin,
                        confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.updateNoteText, origin: origin, confirmed: confirmed) {
            note.text = text
            try context.save()
        }
    }

    func deleteNote(_ note: ExerciseNote, origin: WriteOrigin, confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.deleteNote, origin: origin, confirmed: confirmed) {
            context.delete(note)
            try context.save()
        }
    }

    /// Apply new (already-trimmed) text to an EXISTING note, enforcing the LOCKED audio-aware clear rule in
    /// ONE place so BOTH writers inherit it — the logger view (`ActiveWorkoutView.saveNote`, `.userUI`) and the
    /// agent's Family-3 note-write tool (write_exercise_note, `.agent`, Build 3a-2). The rule
    /// (docs/features/voice-notes.md, decision #5, LOCKED): a note is deleted/cleared ONLY when its text is
    /// empty AND it carries no audio; a voice-only note (audio present, text cleared) is KEPT with empty text.
    /// This is the DECISION layer — it chooses `.updateNoteText` vs `.deleteNote` and adds NO new `WriteCommand`
    /// case.
    ///
    /// It NEVER touches audio files (`VoiceNoteStore`) — audio file I/O stays with the caller (the carve-out).
    /// `confirmed` is threaded to whichever inner write it chooses, so an `.agent` clear passes the token to the
    /// executor's last-line gate; `.userUI` callers omit it. Returns `true` IFF the note ROW was deleted, so the
    /// caller can do its own view-state / audio-funnel bookkeeping around the write.
    @discardableResult
    func applyNoteText(_ note: ExerciseNote, to trimmed: String, origin: WriteOrigin,
                       confirmed: ConfirmedAgentWrite? = nil) throws -> Bool {
        if !trimmed.isEmpty {
            try updateNoteText(note, to: trimmed, origin: origin, confirmed: confirmed)
            return false
        }
        if note.audioPath == nil {
            try deleteNote(note, origin: origin, confirmed: confirmed)
            return true
        }
        // Voice-only note: audio present, text cleared → KEEP the row with empty text.
        try updateNoteText(note, to: "", origin: origin, confirmed: confirmed)
        return false
    }

    // MARK: - Bodyweight (Slice 2 — inline view-writes)

    /// Append a weigh-in. `confirmed` is honored ONLY on the `.agent` path (log_bodyweight, Build 3b);
    /// `.userUI` callers (SettingsView) omit it (default nil) and are unchanged.
    func logBodyweight(_ entry: BodyweightEntry, origin: WriteOrigin, confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.logBodyweight, origin: origin, confirmed: confirmed) {
            context.insert(entry)
            try context.save()
        }
    }

    /// Delete weigh-ins and save — the Analytics weigh-in log's swipe (`.userUI`, no token) and Coach's weigh-in delete
    /// card (`.agent`, with the token minted in `ConfirmedAgentWrite.confirmDeleteWeighIn`; without one `run` throws
    /// `confirmationRequired` and nothing is deleted). A FAILED SAVE DELETES NOTHING, for every origin, as `deleteSet`
    /// does it: first the context's OWN save stores its other pending changes (if it throws, nothing was deleted and the
    /// error leaves as is), so the deletes are the only pending change; then the deletes are saved through `saveBatch()`
    /// — the injectable `saveBatchWrite` (Coach passes its `batchConfirmSaveFault`; nil → the context's own save)
    /// stands for the delete's own save. When that save throws, `context.rollback()` takes the deletes back and the
    /// error is rethrown, so every weigh-in stays stored and no later save deletes it. No workout is touched: a
    /// workout keeps the body weight it stored.
    func deleteBodyweightEntries(_ entries: [BodyweightEntry], origin: WriteOrigin,
                                 confirmed: ConfirmedAgentWrite? = nil) throws {
        try run(.deleteBodyweightEntries, origin: origin, confirmed: confirmed) {
            try context.save()
            for entry in entries { context.delete(entry) }
            do {
                try saveBatch()
            } catch {
                context.rollback()
                throw error
            }
        }
    }
}
