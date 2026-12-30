import Foundation

// SIMULATOR-ONLY (data safety, 2026-10-04): every `-uitest…` launch argument has effect only in DEBUG simulator
// builds. This type existed in EVERY build, Release included, and a seeded card (e.g. `-uitestCoachCopyCard`'s copy
// card) writes for REAL if confirmed — so on a physical device, or in Release, the type is compiled out and
// `CoachComposition` always wires production. Nothing in the app depends on it outside that one launch path.
#if DEBUG && targetEnvironment(simulator)
/// A UI-test wiring for the Coach surface: a launch argument selects a starting phase, its text, and a
/// scripted provider, so each state can be screenshotted deterministically. INERT unless its argument is
/// present (mirrors `UITestSeed`). No live network (LOCKED #5).
struct CoachUITestState {
    let phase: CoachModel.Phase
    let answer: String
    let reason: String?
    let provider: LLMProvider
    let granted: Bool
    /// The question the injected state is an answer TO — needed because a settled state renders as a
    /// question-and-answer pair in the thread, not as a bare answer.
    let question: String
    /// Write proposals to seed onto the settled exchange (capture seams; N-per-turn since 3b-1c). Non-empty
    /// ONLY for the `-uitestCoach…Proposal` seams; every other state leaves it empty (the default), so no card
    /// appears. `var` (not `let`) so the synthesized memberwise init exposes a defaulted `pendingWrites:`
    /// parameter — a `let` with an inline default is excluded from that init.
    var pendingWrites: [WriteProposal] = []
    /// Feature "Coach — copy a workout in one card", slice 5 (`-uitestCoachCopyCard`): seed ONE one-card copy card for
    /// the newest finished session in the store, built by the real plan and words (`copyCardProposal(in:displayUnit:now:)`,
    /// `Agent/CoachUITestStateCopyCard.swift`) — resolved by `CoachComposition`, which has the context. False for every
    /// other state.
    var copyCardFromStore = false
    /// Feature "coach-cards-whole-request", slice 3 (`-uitestCoachRoutineCard`): seed ONE pending routine card, recorded
    /// by the real `create_routine` handler (`routineCardProposal(in:)`, `Agent/CoachUITestStateRoutineCard.swift`) —
    /// resolved by `CoachComposition`, which has the context. False for every other state.
    var routineCardFromStore = false
    /// Feature "coach-cards-whole-request", slice 4 (`-uitestCoachSetsCard`): seed ONE pending sets card, its text built
    /// by the real words in the app's display unit (`setsCardProposal(displayUnit:)`, `Agent/CoachUITestStateSetsCard.swift`)
    /// — resolved by `CoachComposition`, which reads the unit. False for every other state.
    var setsCard = false
    /// Feature "coach-cards-whole-request", slice 5 (`-uitestCoachDeleteWorkoutCard`, `-uitestCoachDeleteExerciseCard`,
    /// each with `-uitestSeedHistory`): seed ONE pending delete card, recorded by the real `delete_workout` /
    /// `delete_workout_exercise` handler for a seeded finished workout (`Agent/CoachUITestStateDeleteCards.swift`) —
    /// resolved by `CoachComposition`, which has the context. False for every other state.
    var deleteWorkoutCardFromStore = false
    var deleteExerciseCardFromStore = false
    /// Feature "coach-figures-from-the-app", slice 8 (`-uitestCoachDeleteWeighInCard`): store ONE weigh-in and seed ONE
    /// pending weigh-in delete card for it, recorded by the real `delete_weigh_in` handler
    /// (`Agent/CoachUITestStateWeighInDeleteCard.swift`) — resolved by `CoachComposition`, which has the context. False
    /// for every other state.
    var deleteWeighInCardFromStore = false
    /// Decision 3: whether the scripted path also grants the `health` scope on the launch's consent store
    /// (`CoachComposition`). True only for `-uitestCoachHealthRecheck`; false for every other state, which reaches the
    /// Health consent only through the Health data card's Allow.
    var healthGranted = false

    // MARK: - FIXTURE TEXT — READ THIS BEFORE COPYING IT

    /// ⚠️ **FIXTURE ONLY. NOT A TEMPLATE FOR REAL OUTPUT.** The unit in this canned answer is
    /// HARDCODED — `lbs`, matching the app's default display unit, so a capture reads ONE unit
    /// throughout. (It said `kg` until 2026-08-21, which put two units in a single frame across three
    /// committed captures.) Aligning it did NOT make it unit-correct: it is still wrong for a user whose
    /// display unit is kg. That is acceptable *here* only because this string never comes from the
    /// agent — it is replayed by a scripted provider under a `-uitestCoach…` launch argument.
    ///
    /// **REAL answers must never hardcode a unit.** Every figure the model sees comes from
    /// `AgentToolRegistry`, which converts through the injectable `DisplayUnitProviding` seam and
    /// suffixes each key with the unit (Phase 5.1 Build I, CLAUDE.md rule #4). If you are writing code
    /// that emits a weight, that is the path to follow — not this string.
    static let fixtureAnswerDoNotCopy = """
    ### Squat · last 3 months

    - **Jul 22** — Your best session of the window: **225 lbs × 5** (e1RM **262.5 lbs**), even though the note said *"felt weak."*
    - **Jun 17** — Volume was **3,100 lbs**, among the lowest in the period, not the "big session" the note describes.
    - **May 18** — A drop to **185 lbs × 3** lines up with the *"tweaked knee"* note from that day.
    """

    /// ⚠️ FIXTURE ONLY (Build 9b). A scripted proposal answer whose LAST line is the ⟦REMEMBER: …⟧ marker,
    /// so a live scripted send settles into a proposal card via the REAL detect-on-settle path (a card
    /// cannot be seeded through a turn ROW — `loadThread` strips the marker and leaves the proposal nil by
    /// design, the transience invariant). The hardcoded lbs-free prose is do-not-copy fixture text; a real
    /// answer's every figure comes from the tools, never a literal.
    static let fixtureProposalAnswerDoNotCopy = """
    Noted — a left shoulder that flares up on overhead work is worth planning around. When it does, lean \
    on incline and landmine pressing and keep the bar out of the painful range.

    ⟦REMEMBER: Bad left shoulder — avoid overhead pressing when it flares up.⟧
    """

    static func fromLaunchArguments() -> CoachUITestState? {
        let args = ProcessInfo.processInfo.arguments
        func state(_ phase: CoachModel.Phase, _ answer: String, _ reason: String?,
                   _ script: ScriptedAgentProvider.Script, granted: Bool = true,
                   question: String = "Do my session notes match how I actually performed?") -> CoachUITestState {
            CoachUITestState(phase: phase, answer: answer, reason: reason,
                             provider: ScriptedAgentProvider(script), granted: granted,
                             question: question)
        }
        if args.contains("-uitestCoachRunning") {
            return state(.running, "Looking at your squat sessions", nil, .stall(fixtureAnswerDoNotCopy))
        }
        if args.contains("-uitestCoachCompleted") {
            return state(.completed, fixtureAnswerDoNotCopy, nil, .text(fixtureAnswerDoNotCopy))
        }
        if args.contains("-uitestCoachDegraded") {
            return state(.degraded, fixtureAnswerDoNotCopy,
                         // MUST match production `settle()` verbatim (line ~204). A screenshot exists
                         // to show what SHIPS; a fixture with its own wording documents copy no user
                         // ever sees. Change the fixture to follow production, never the reverse.
                         "Stopped before finishing — this is the partial answer.",
                         .degraded(fixtureAnswerDoNotCopy))
        }
        if args.contains("-uitestCoachFailed") {
            // Slice 1: NO injected reason. Idle + granted; the test types a question and sends, and the scripted
            // `.fail` replays an out-of-credit stream error through the REAL decoder → classifier → settle → copy
            // path. The fixture can no longer carry its own wording (it once showed "Couldn't reach the AI
            // service", which production never produced), and the capture also shows the restored question + hint.
            return state(.idle, "", nil, .fail)
        }
        if args.contains("-uitestCoachStoppedEmpty") {
            // An EMPTY STOP: idle + granted; the test types the question and sends, and the scripted reply has no text,
            // ordinary usage and ends cut at the reply limit → degraded, cause reply length, nothing to show.
            return state(.idle, "", nil, .degraded(""), question: "How did my last session go?")
        }
        if args.contains("-uitestCoachStopBeforeAnswer") {
            // A USER'S STOP before any text: idle + granted; the test types the question, sends, and taps stop while
            // "Thinking…" shows. The scripted reply sends no text at all and hangs until cancelled → cancelled, the
            // question back in the box.
            return state(.idle, "", nil, .stall(""), question: "How did my last session go?")
        }
        if args.contains("-uitestCoachCopyCard") {
            // Slice 5 (one-card copy): paired with `-uitestSeedHistory`; the composition seeds ONE copy card for the
            // newest finished session, built by the real plan and words. The `.text` provider answers the one
            // continuation a confirmed copy starts.
            var s = state(.completed, copyCardAnswerDoNotCopy, nil, .text(copyCardContinuationAnswerDoNotCopy),
                          question: "Copy my last workout")
            s.copyCardFromStore = true
            return s
        }
        if args.contains("-uitestCoachRoutineCard") {
            // Slice 3 (routine cards): the composition seeds ONE pending routine card for "Push Day" with three exercises,
            // recorded by the real `create_routine` handler. Confirm is not tapped in the test; `.text("")` as the seams.
            var s = state(.completed, routineCardAnswerDoNotCopy, nil, .text(""), question: "Make a Push Day routine")
            s.routineCardFromStore = true
            return s
        }
        if args.contains("-uitestCoachSetsCard") {
            // Slice 4 (the sets card): the composition seeds ONE pending sets card with two blocks (Bench Press, Dip), its
            // text built by the real words. Confirm is not tapped in the test; `.text("")` as the seams.
            var s = state(.completed, setsCardAnswerDoNotCopy, nil, .text(""), question: "Log my bench and dip sets")
            s.setsCard = true
            return s
        }
        if args.contains("-uitestCoachDeleteWorkoutCard") {
            // Slice 5 (the delete cards): paired with `-uitestSeedHistory`; the composition seeds ONE pending workout delete
            // card, recorded by the real `delete_workout` handler. Confirm is not tapped in the test; `.text("")` as the seams.
            var s = state(.completed, deleteCardAnswerDoNotCopy, nil, .text(""), question: "Delete my squat and deadlift workout")
            s.deleteWorkoutCardFromStore = true
            return s
        }
        if args.contains("-uitestCoachDeleteExerciseCard") {
            // Slice 5: paired with `-uitestSeedHistory`; ONE pending exercise delete card (the Flat barbell bench of the
            // newest seeded workout), recorded by the real `delete_workout_exercise` handler.
            var s = state(.completed, deleteCardAnswerDoNotCopy, nil, .text(""), question: "Delete the flat bench from my last workout")
            s.deleteExerciseCardFromStore = true
            return s
        }
        if args.contains("-uitestCoachDeleteWeighInCard") {
            // Slice 8 (the weigh-in delete card): the composition stores ONE weigh-in and seeds ONE pending weigh-in
            // delete card for it, recorded by the real `delete_weigh_in` handler. Confirm is not tapped in the test.
            var s = state(.completed, deleteCardAnswerDoNotCopy, nil, .text(""), question: "Delete this morning's weigh-in")
            s.deleteWeighInCardFromStore = true
            return s
        }
        if args.contains("-uitestCoachCancelled") {
            // A partial answer the user stopped, with the line production's `settle` gives it (`CoachModelStopped.swift`).
            return state(.cancelled, "Looking at your squat sessions over the last three months,",
                         "Stopped before finishing — this is the partial answer.",
                         .stall(fixtureAnswerDoNotCopy))
        }
        if args.contains("-uitestCoachConsentDeclined") {
            return state(.consentDeclined, "",
                         "Coach needs to send your workout data to answer. You can allow it any time.",
                         .fail, granted: false)
        }
        if args.contains("-uitestCoachConsentPrompt") {
            // Not granted → the first send shows the inline prompt; the provider is never reached.
            return state(.idle, "", nil, .fail, granted: false)
        }
        if args.contains("-uitestCoachEmpty") {
            return state(.idle, "", nil, .text(fixtureAnswerDoNotCopy))
        }
        if args.contains("-uitestCoachProposal") {
            // Idle + granted; a live SEND drives the scripted answer, which carries the marker, so the
            // loop settles into a real proposal card (the production detect-on-settle path, not an
            // injected card). The test types the question and taps send.
            return state(.idle, "", nil, .text(fixtureProposalAnswerDoNotCopy), granted: true,
                         question: "I've got a bad left shoulder that flares up on overhead press")
        }
        if args.contains("-uitestCoachWriteProposal") {
            // Write-tools Slice 1: seed a SETTLED exchange with a real `log_set` WriteProposal so the
            // production `confirmCard` renders in isolation for Tier-1 capture. Unlike the memory card there
            // is NO text-marker path (proposals come from the sink, not the answer), so the proposal is
            // injected directly onto the exchange. The summary is built by the SAME Swift path production
            // uses (`ConfirmedAgentWrite.summary`, display-unit aware), so the captured line is the true
            // output. `bench_press` + 60 kg renders as the user's display unit (e.g. "132.5 lbs × 5"). The key is
            // the CANONICAL one (Issue 1 step 1) — a seam must never carry a key log_set would refuse.
            let logArgs = LogSetArgs(sessionID: UUID().uuidString, exerciseID: "bench_press",
                                     variationKey: "bench_press|angle=flat|equipment=barbell", reps: 5, rir: nil, setKind: "working",
                                     loadKg: 60)
            let summary = ConfirmedAgentWrite.summary(
                for: logArgs, displayUnit: UserDefaultsDisplayUnitProvider().displayUnit)
            let proposal = WriteProposal(command: .logSet, payload: .logSet(logArgs), summary: summary)
            return CoachUITestState(phase: .completed, answer: "Ready to log this set — confirm below.",
                                    reason: nil, provider: ScriptedAgentProvider(.text("")), granted: true,
                                    question: "Log a set of bench press", pendingWrites: [proposal])
        }
        if args.contains("-uitestCoachRIRProposal") {
            // Write-tools Slice 3b-1a: seed a SETTLED exchange with a real change_set_rir proposal so the
            // production `confirmCard` renders the EXISTING-SET target line in isolation for Tier-1 capture.
            // The summary is a representative Swift-built line (the card only renders `proposal.summary`); no
            // live store is needed for the capture. The `setID` is a placeholder — Confirm is not tapped here.
            let rirArgs = SetRIRArgs(target: SetTargetArgs(setID: UUID().uuidString), rir: 1)
            let proposal = WriteProposal(command: .updateSetRIR, payload: .setRIR(rirArgs),
                                         summary: "Bench Press: 132.5 lbs × 5 · RIR 2 → 1")
            return CoachUITestState(phase: .completed, answer: "Update this set's RIR — confirm below.",
                                    reason: nil, provider: ScriptedAgentProvider(.text("")), granted: true,
                                    question: "Change the RIR on my last bench set", pendingWrites: [proposal])
        }
        if args.contains("-uitestCoachEditProposal") {
            // Write-tools Slice 3b-1b: seed an edit_set proposal so the production confirmCard renders the
            // "old → new" target line for Tier-1 capture. The summary is a representative Swift-built line.
            let editArgs = SetEditArgs(target: SetTargetArgs(setID: UUID().uuidString),
                                       loadKg: 62.5, reps: nil, setKind: nil, loadMode: nil)
            let proposal = WriteProposal(command: .updateSet, payload: .editSet(editArgs),
                                         summary: "Edit Bench Press: 132.5 lbs × 5 → 137.5 lbs × 5")
            return CoachUITestState(phase: .completed, answer: "Update this set — confirm below.",
                                    reason: nil, provider: ScriptedAgentProvider(.text("")), granted: true,
                                    question: "Change my last bench set to 137.5", pendingWrites: [proposal])
        }
        if args.contains("-uitestCoachDeleteProposal") {
            // Write-tools Slice 3b-1b: seed a delete_set proposal so the confirmCard renders the FULL named
            // target (exercise · load × reps · position) for Tier-1 capture — the naming is the safety.
            let target = SetTargetArgs(setID: UUID().uuidString)
            let proposal = WriteProposal(command: .deleteSet, payload: .deleteSet(target),
                                         summary: "Delete Bench Press: 132.5 lbs × 5 · set 2")
            return CoachUITestState(phase: .completed, answer: "Delete this set — confirm below.",
                                    reason: nil, provider: ScriptedAgentProvider(.text("")), granted: true,
                                    question: "Delete my second bench set", pendingWrites: [proposal])
        }
        if args.contains("-uitestCoachStartProposal") {
            // Family 2, Build 2a: seed a start_session confirm card for Tier-1 capture (the normal, no-active case).
            let proposal = WriteProposal(command: .startSession, payload: .startSession(StartSessionArgs()),
                                         summary: "Start workout for today (Wed · Sep 3)")
            return CoachUITestState(phase: .completed, answer: "Start a workout — confirm below.",
                                    reason: nil, provider: ScriptedAgentProvider(.text("")), granted: true,
                                    question: "Start my workout", pendingWrites: [proposal])
        }
        if args.contains("-uitestCoachAlreadyActive") {
            // Family 2, Build 2a: seed the RESOLVED no-write "already active" card (state .rejected, no buttons).
            // The new form (follow-up bh): the start time of day, local — what `alreadyActiveMessage` gives for a start today.
            let msg = "A workout is already active (started 6:12 PM)."
            let proposal = WriteProposal(command: .startSession, payload: .startSession(StartSessionArgs()), summary: msg, state: .rejected(msg))
            return CoachUITestState(phase: .completed, answer: "You already have a workout going.",
                                    reason: nil, provider: ScriptedAgentProvider(.text("")), granted: true,
                                    question: "Start my workout", pendingWrites: [proposal])
        }
        if args.contains("-uitestCoachFinishProposal") {
            // Family 2, Build 2b: seed a finish_session confirm card (dayKey + set count) for Tier-1 capture.
            let target = SessionTargetArgs(sessionID: UUID().uuidString)
            let proposal = WriteProposal(command: .finishSession, payload: .finishSession(target),
                                         summary: "Finish workout for Fri · Sep 4 · 6 sets logged")
            return CoachUITestState(phase: .completed, answer: "Finish this workout — confirm below.",
                                    reason: nil, provider: ScriptedAgentProvider(.text("")), granted: true,
                                    question: "Finish my workout", pendingWrites: [proposal])
        }
        if args.contains("-uitestCoachFinishNoteProposal") {
            // Phase 5.3 Slice 3 (finish-with-note, 2026-09-18): seed a finish_session confirm card that CARRIES a
            // session note, so the production confirmCard renders the finish-with-note summary — app-formatted date +
            // set count + the VERBATIM note in curly quotes — in isolation for Tier-1 capture. Representative
            // Swift-shaped summary byte-identical to `summaryForFinish(note:)` line 391 (the card renders only
            // `.summary`); a non-empty set count keeps this the NORMAL finish form, NOT the empty-offer.
            let target = SessionTargetArgs(sessionID: UUID().uuidString, note: "Felt strong, good session")
            let proposal = WriteProposal(command: .finishSession, payload: .finishSession(target),
                                         summary: "Finish workout for Fri · Sep 4 · 6 sets logged — with note: “Felt strong, good session”")
            return CoachUITestState(phase: .completed, answer: "Finish this workout — confirm below.",
                                    reason: nil, provider: ScriptedAgentProvider(.text("")), granted: true,
                                    question: "Finish my workout with a note", pendingWrites: [proposal])
        }
        if args.contains("-uitestCoachFinishGone") {
            // Family 2, Build 2b: the RESOLVED no-write "no longer available" card (state .rejected).
            let target = SessionTargetArgs(sessionID: UUID().uuidString)
            let msg = ConfirmedAgentWrite.sessionGoneMessage
            let proposal = WriteProposal(command: .finishSession, payload: .finishSession(target), summary: msg, state: .rejected(msg))
            return CoachUITestState(phase: .completed, answer: "That workout is gone.",
                                    reason: nil, provider: ScriptedAgentProvider(.text("")), granted: true,
                                    question: "Finish my workout", pendingWrites: [proposal])
        }
        if args.contains("-uitestCoachFinishAlreadyDone") {
            // Family 2, Build 2b: the RESOLVED no-write "already finished" card (state .rejected).
            let target = SessionTargetArgs(sessionID: UUID().uuidString)
            let msg = ConfirmedAgentWrite.alreadyFinishedMessage
            let proposal = WriteProposal(command: .finishSession, payload: .finishSession(target), summary: msg, state: .rejected(msg))
            return CoachUITestState(phase: .completed, answer: "That workout is already finished.",
                                    reason: nil, provider: ScriptedAgentProvider(.text("")), granted: true,
                                    question: "Finish my workout", pendingWrites: [proposal])
        }
        if args.contains("-uitestCoachMultiProposal") {
            // Write-tools Slice 3b-1c: seed TWO proposals on ONE exchange so the cards render STACKED and
            // resolve INDEPENDENTLY — the whole point of the multi-card carry. The Tier-1 capture confirms the
            // first and shows one resolved note beside the second's still-pending Confirm/Cancel.
            let edit = WriteProposal(command: .updateSet,
                                     payload: .editSet(SetEditArgs(target: SetTargetArgs(setID: UUID().uuidString),
                                                                   loadKg: 62.5, reps: nil, setKind: nil, loadMode: nil)),
                                     summary: "Edit Bench Press: 132.5 lbs × 5 → 137.5 lbs × 5")
            let del = WriteProposal(command: .deleteSet,
                                    payload: .deleteSet(SetTargetArgs(setID: UUID().uuidString)),
                                    summary: "Delete Bench Press: 115 lbs × 8 · set 3")
            return CoachUITestState(phase: .completed, answer: "Two changes — confirm each below.",
                                    reason: nil, provider: ScriptedAgentProvider(.text("")), granted: true,
                                    question: "Bump my first bench set and delete the third",
                                    pendingWrites: [edit, del])
        }
        if args.contains("-uitestCoachNoteProposal") {
            // Family 3, Build 3a-2: seed a write_exercise_note (save) confirm card showing the VERBATIM text.
            let noteArgs = NoteWriteArgs(sessionID: UUID().uuidString, exerciseID: "bench_press",
                                         variationKey: "bench_press|angle=flat|equipment=barbell",
                                         text: "Felt strong — easy triples, elbows tucked")
            let proposal = WriteProposal(command: .updateNoteText, payload: .writeExerciseNote(noteArgs),
                                         summary: "Bench Press · Flat · Barbell: “Felt strong — easy triples, elbows tucked”")
            return CoachUITestState(phase: .completed, answer: "Save this note — confirm below.",
                                    reason: nil, provider: ScriptedAgentProvider(.text("")), granted: true,
                                    question: "Add a note to my bench press", pendingWrites: [proposal])
        }
        if args.contains("-uitestCoachNoteClearAudio") {
            // Family 3, Build 3a-2: seed a CLEAR on a note WITH audio — the card states the text is cleared and
            // the voice recording is KEPT, so the user is not misled into thinking the recording is deleted.
            let noteArgs = NoteWriteArgs(sessionID: UUID().uuidString, exerciseID: "bench_press",
                                         variationKey: "bench_press|angle=flat|equipment=barbell", text: "")
            let proposal = WriteProposal(command: .deleteNote, payload: .writeExerciseNote(noteArgs),
                                         summary: "Bench Press · Flat · Barbell: clear the note text · the voice recording will be kept")
            return CoachUITestState(phase: .completed, answer: "Clear this note — confirm below.",
                                    reason: nil, provider: ScriptedAgentProvider(.text("")), granted: true,
                                    question: "Clear the text on my bench note", pendingWrites: [proposal])
        }
        if args.contains("-uitestCoachNoteNothingToClear") {
            // Family 3, Build 3a-2: the RESOLVED no-write "no note to clear" card (state .rejected, no buttons).
            let noteArgs = NoteWriteArgs(sessionID: UUID().uuidString, exerciseID: "squat",
                                         variationKey: "squat|bar=high|stance=medium", text: "")
            let msg = ConfirmedAgentWrite.noNoteToClearMessage
            let proposal = WriteProposal(command: .deleteNote, payload: .writeExerciseNote(noteArgs), summary: msg, state: .rejected(msg))
            return CoachUITestState(phase: .completed, answer: "There is nothing to clear.",
                                    reason: nil, provider: ScriptedAgentProvider(.text("")), granted: true,
                                    question: "Clear my squat note", pendingWrites: [proposal])
        }
        if args.contains("-uitestCoachBodyweightProposal") {
            // Family 3, Build 3b: an IN-RANGE log_bodyweight confirm card (weight in the display unit + "now",
            // NO caution — 185 lb ≈ 83.9 kg is inside [20, 120]).
            let kg = UnitConversion.fromDisplay(185, unit: "lbs")   // representative lb input → kg
            let logArgs = LogBodyweightArgs(weightKg: kg)
            let proposal = WriteProposal(command: .logBodyweight, payload: .logBodyweight(logArgs),
                                         summary: ConfirmedAgentWrite.summaryForBodyweight(weightKg: kg, displayUnit: "lbs"))
            return CoachUITestState(phase: .completed, answer: "Log this weigh-in — confirm below.",
                                    reason: nil, provider: ScriptedAgentProvider(.text("")), granted: true,
                                    question: "Log my weight, 185", pendingWrites: [proposal])
        }
        if args.contains("-uitestCoachDiscardProposal") {
            // Family 2 (discard, 2026-09-16): seed a discard_session DESTRUCTIVE confirm card so the production
            // confirmCard renders the "Discard this workout?" title + the set-count / irreversibility summary in
            // isolation for Tier-1 capture. Representative Swift-shaped summary (the card renders only .summary).
            let target = SessionTargetArgs(sessionID: UUID().uuidString)
            let proposal = WriteProposal(command: .deleteSession, payload: .discardSession(target),
                                         summary: "Wed · Sep 16 — 5 sets will be permanently deleted. This cannot be undone.")
            return CoachUITestState(phase: .completed, answer: "Discard this workout — confirm below.",
                                    reason: nil, provider: ScriptedAgentProvider(.text("")), granted: true,
                                    question: "Discard my workout", pendingWrites: [proposal])
        }
        if args.contains("-uitestCoachDiscardGone") {
            // Family 2 (discard): the RESOLVED no-write "no longer available" card (state .rejected, no buttons).
            let target = SessionTargetArgs(sessionID: UUID().uuidString)
            let msg = ConfirmedAgentWrite.sessionGoneMessage
            let proposal = WriteProposal(command: .deleteSession, payload: .discardSession(target), summary: msg, state: .rejected(msg))
            return CoachUITestState(phase: .completed, answer: "That workout is gone.",
                                    reason: nil, provider: ScriptedAgentProvider(.text("")), granted: true,
                                    question: "Discard my workout", pendingWrites: [proposal])
        }
        if args.contains("-uitestCoachEmptyFinishOffer") {
            // Empty-finish rule (2026-09-16): a zero-set finish emits the TWO-card OFFER — a "finish anyway"
            // finish card + a "discard" card — under the "This workout is empty…" message. Seed both proposals
            // on ONE exchange so they render STACKED and resolve independently (the multi-card carry).
            let target = SessionTargetArgs(sessionID: UUID().uuidString)
            let finish = WriteProposal(command: .finishSession, payload: .finishSession(target),
                                       summary: "Finish workout for Wed · Sep 16 · 0 sets logged")
            let discard = WriteProposal(command: .deleteSession, payload: .discardSession(target),
                                        summary: "Wed · Sep 16 — 0 sets will be permanently deleted. This cannot be undone.")
            return CoachUITestState(phase: .completed, answer: ConfirmedAgentWrite.emptyFinishMessage,
                                    reason: nil, provider: ScriptedAgentProvider(.text("")), granted: true,
                                    question: "Finish my workout", pendingWrites: [finish, discard])
        }
        if args.contains("-uitestCoachBodyweightHighCaution") {
            // Bodyweight soft caution (2026-09-13): a HIGH-caution confirm card — the on-device 900 lb case now
            // LOGS WITH A WARNING (state .pending, still confirmable), it is NOT rejected. The summary carries
            // the caution line as a second line via summaryForBodyweight.
            let kg = UnitConversion.fromDisplay(900, unit: "lbs")   // ≈ 408 kg → HIGH caution
            let logArgs = LogBodyweightArgs(weightKg: kg)
            let proposal = WriteProposal(command: .logBodyweight, payload: .logBodyweight(logArgs),
                                         summary: ConfirmedAgentWrite.summaryForBodyweight(weightKg: kg, displayUnit: "lbs"))
            return CoachUITestState(phase: .completed, answer: "Log this weigh-in — confirm below.",
                                    reason: nil, provider: ScriptedAgentProvider(.text("")), granted: true,
                                    question: "Log my weight, 900", pendingWrites: [proposal])
        }
        return nil
    }
}

// MARK: - The Health data card's states (feature "coach-health-readiness", slice 3)

extension CoachUITestState {
    /// ⚠️ FIXTURE ONLY (`-uitestCoachHealthAsk`, round 2): the answer after the scripted `request_health_access` call —
    /// an answer from the training log that says, in one sentence, that Coach can't read Health data yet and Priority One
    /// Workout is asking for permission. No Health figure and no unit: it never comes from the agent.
    static let healthAskAnswerDoNotCopy =
        "Coach can't read your Health data yet and \(AppName.full) is asking for your permission now, so from your training log alone: a normal session today looks fine."

    /// ⚠️ FIXTURE ONLY (`-uitestCoachHealthAsk`, round 3): the continuation's answer after Allow — short, and unlike
    /// round 2, so a test can find it. No Health figure and no unit.
    static let healthAllowedAnswerDoNotCopy = "Thanks — going by your readiness and your training log, train as planned today."

    /// ⚠️ FIXTURE ONLY (`-uitestCoachHealthRecheck`, round 2): the answer after the scripted `get_readiness` call —
    /// short, with words no other fixture holds, so a test can find it. No Health figure and no unit.
    static let healthRecheckAnswerDoNotCopy = "Your readiness looks steady this morning, so keep the session you planned."

    /// ⚠️ FIXTURE ONLY (`-uitestCoachHealthRecheck`, round 3): the answer to any later round. No figure, no unit.
    static let healthRecheckLaterAnswerDoNotCopy = "Nothing new to add from the readiness check."

    /// The `-uitestCoach…` states of the Health data card and the re-read line, after the states above. nil without
    /// their argument.
    static func healthStateFromLaunchArguments() -> CoachUITestState? {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-uitestCoachHealthRecheck") {
            // Idle, workout AND Health consent granted at launch. The test types the question and sends: round 1 calls
            // `get_readiness` (with `-uitestReadinessFixture` Today has already read the fixture at 08:00 today, so it
            // answers from memory and a re-read is due), round 2 answers, so the turn settles and Coach reads Apple
            // Health again; round 3 answers any later request. One queue for the launch.
            let rounds = ScriptedAgentProvider.RoundQueue([
                .toolCall(id: "call_health_recheck_1", name: "get_readiness", argumentsJSON: "{}"),
                .text(healthRecheckAnswerDoNotCopy),
                .text(healthRecheckLaterAnswerDoNotCopy),
            ])
            return CoachUITestState(phase: .idle, answer: "", reason: nil,
                                    provider: ScriptedAgentProvider(.rounds(rounds)), granted: true,
                                    question: "Am I ready to train today?", healthGranted: true)
        }
        if args.contains("-uitestCoachHealthAsk") {
            // Idle, workout granted, Health not granted. The test types the question and sends: round 1 calls
            // `request_health_access` (the readiness fixture makes Apple Health connected, so the ask is recorded),
            // round 2 answers, so the turn settles with the Health data card; round 3 answers the one continuation
            // Allow starts. The rounds are one queue for the whole launch (`ScriptedAgentProvider.RoundQueue`).
            let rounds = ScriptedAgentProvider.RoundQueue([
                .toolCall(id: "call_health_ask_1", name: "request_health_access", argumentsJSON: "{}"),
                .text(healthAskAnswerDoNotCopy),
                .text(healthAllowedAnswerDoNotCopy),
            ])
            return CoachUITestState(phase: .idle, answer: "", reason: nil,
                                    provider: ScriptedAgentProvider(.rounds(rounds)), granted: true,
                                    question: "Am I ready to train today?")
        }
        return nil
    }
}
#endif
