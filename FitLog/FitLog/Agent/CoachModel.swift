import Foundation
import SwiftUI
import SwiftData

/// The state behind the Coach surface (agent-layer component #10). Phase 5.2 Build 2a built the shell;
/// **Build 2b made it RUN A TURN.**
///
/// It drives a real turn through `AgentLoop.perform(userText:)` — the sole consent-gated entry — with
/// text streamed via `StreamingTapProvider`, exactly as the note-analysis card does. It does NOT own
/// the loop's behaviour: no second entry point, no change to `perform`'s signature, nothing that makes
/// the private core reachable.
///
/// **OWNERSHIP IS ABOVE THE COVER (L17).** This model is retained by `AppShellModel`, not by
/// `CoachView`. Closing the cover mid-answer must NOT cancel the turn: the user can dismiss Coach,
/// visit History, come back, and find the answer still streaming or finished. A `@State` model inside
/// the cover would die with it — which is what Build 2a had, and why L17 was left explicitly unsettled.
///
/// See `docs/features/coach.md`.
@MainActor
@Observable
final class CoachModel {

    /// The render states, reusing the vocabulary the note-analysis card established (Build G) minus the
    /// two consent steps — consent is not reachable from this surface until a turn can actually run.
    enum Phase: Equatable {
        case idle             // nothing asked yet → the empty state with its starters
        case consentPrompt    // first send with the `workout` scope ungranted — the transient ask
        case running          // a turn is in flight (the stop affordance)
        case completed        // a final answer
        case degraded         // a partial answer + a plain one-line reason
        case failed           // a plain error message
        case cancelled        // partial text, if any
        case consentDeclined  // the user said no — a short explanation, and NO provider call was made
    }

    /// One settled exchange in the permanent thread (L8): what the user asked, and the answer they
    /// were shown. There is only ever ONE conversation, so there is no thread id and no selection.
    struct Exchange: Identifiable, Equatable {
        let id: UUID          // the AgentTurn's id
        let userText: String
        let answer: String
        /// The user's rating of this answer: +1, −1, or **nil = UNRATED**.
        ///
        /// **nil is not neutral.** It is a third, distinct state that selects a different retention
        /// class under agent-layer LOCKED #4: rated negatives are kept indefinitely, positives as a
        /// rating plus a short trace, and UNRATED turns are pruned at 90 days or 500 turns. So nil must
        /// never be rendered as a zero, and never as a selected "no opinion" option — the control shows
        /// two states, and neither of them is on when this is nil.
        var rating: Int?

        /// A durable fact the model offered to remember in THIS answer (L13 / #17), or nil for no offer.
        ///
        /// **TRANSIENT — this is the load-bearing invariant.** It is set ONLY on the live settle of the
        /// current turn (parsed from the answer's marker) and is NEVER reconstructed on reload:
        /// `loadThread` strips the marker for display but leaves this nil. So reopening Coach cannot
        /// resurrect an un-actioned offer — nothing stores it. Cleared to nil on Remember (only AFTER the
        /// write succeeds) or on No thanks.
        var proposedMemory: String? = nil

        /// True only after a Remember write SUCCEEDED — shows a brief "saved" line in place of the card.
        /// Also transient (reset on reload); never persisted.
        var memoryConfirmed: Bool = false

        /// The confirmable agent writes this turn prepared (write-tools Slice 1; N-per-turn since 3b-1c), in
        /// the order the model proposed them. Appended ONLY on the live settle (from the turn's
        /// `WriteProposalSink`) — the TRANSIENCE invariant holds: `loadThread` never resurrects them, so a
        /// tap-away offer does not return on reopen. Each proposal owns its own lifecycle `state`
        /// (pending/confirmed/gone/rejected/cancelled) — the former scalar exchange fields (writeConfirmed / verb /
        /// gone / rejected) moved ONTO the proposal so one card resolving never disturbs its siblings.
        var proposals: [WriteProposal] = []

        /// Feature "coach-health-readiness": the Health data card (decision 19, `CoachModelHealth.swift`) and the re-read
        /// line (decisions 24–29, `CoachModelHealthRecheck.swift`), or nil. In memory only, like the cards above.
        var healthCard: HealthCard? = nil
        var healthRecheck: HealthRecheck? = nil
    }

    /// The rendered conversation, OLDEST FIRST. Loaded from `AgentTurn` and appended to as turns
    /// settle. **Deliberately unbounded**: the user may scroll back further than the model receives.
    /// The model gets `historyExchangeLimit` exchanges (10); the screen shows everything. That gap is
    /// intentional — a shorter prompt window is a cost decision, not a reason to hide the user's own
    /// conversation from them.
    private(set) var thread: [Exchange] = []

    /// The question for the turn currently in flight, rendered above the streaming answer so the user
    /// can see what they asked while it is being answered.
    private(set) var pendingUserText: String?

    private(set) var phase: Phase = .idle
    /// The answer text for the non-idle phases. Rendered as markdown once the turn SETTLES and as plain
    /// text while `running`, exactly as the note-analysis card does (Build J) — partial markdown never
    /// renders half-parsed.
    private(set) var answer: String = ""

    /// The in-flight answer AS SHOWN: `answer` with any memory-proposal marker stripped (L13, Build 9b),
    /// so its characters never leak while streaming — even a half-arrived one. The card is created only on
    /// settle, from the complete answer; this only hides the marker. A marker-free answer passes through
    /// byte-identical, so ordinary streaming is unchanged.
    var streamingDisplay: String { AgentMemoryProposal.strip(from: answer) }
    /// A plain one-line reason for `degraded`, or — for `failed` — the approved category copy
    /// (`AgentFailureCopy`, coach.md LOCKED #12). Raw provider/network text NEVER lands here.
    private(set) var reason: String?
    /// A second plain line shown AFTER `reason` (Slice 1), or nil. Two uses: the "question is back in the box" hint
    /// after a failed USER turn whose question was restored (E4), and the empty stop's (`CoachModelStopped.swift`).
    private(set) var reasonFollowUp: String?
    /// Why the turn just settled stopped — read from its loop, set ONLY for a run turn that ended `degraded`, nil for
    /// every other outcome; cleared when the next turn starts and on a resting state. Memory only. Its debug line is
    /// `stopCauseDebugLine` (`CoachModelStopped.swift`).
    private(set) var stopCause: AgentStopCause?
    /// True after an EMPTY STOP (`CoachModelStopped.swift`): `CoachView` never focuses the field for it. Cleared when
    /// the next turn starts.
    private(set) var settledAsEmptyStop = false

    /// What the user has typed. A starter fills this; nothing sends in this build.
    var input: String = ""

    private let context: ModelContext
    private let consent: AgentConsentStore
    private let configuration: AgentConfiguration?
    private let makeProvider: () -> LLMProvider
    private let cutoffStore: ConversationCutoffStore
    /// The cutoff `loadThread` last read the thread under (decision 36; `CoachModelCutoffReload.swift`).
    private(set) var loadedCutoff: Date?
    /// The spend gate handed to `AgentLoop.live`. nil = the production meter (`live` builds the real
    /// `AgentSpendMeter`), so shipping behaviour is unchanged; a test injects a gate to drive the cap-blocked
    /// settle path without touching real UserDefaults.
    private let spendGate: AgentSpendGate?
    /// How a confirmed proposal is written (L13). PRODUCTION resolves to `WorkoutRepository.addMemory`
    /// with provenance `confirmedProposal` — the write path Build 8 stored the provenance for. Injectable
    /// ONLY so a test can drive the failed-write branch (there is no reachable save failure otherwise);
    /// nothing else overrides it, so the shipping write path is exactly the repository call.
    private let memoryWriter: (String) throws -> Void
    /// The recordings folder a confirmed discard's delete removes from — a TEST SEAM ((ga)), handed to the confirm's
    /// `WriteCommandExecutor`: unit tests run inside the app, so the default is the app's real
    /// `Application Support/VoiceNotes/` — on a phone, the user's. nil in production → the real folder.
    private let audioDirectoryOverride: URL?
    /// TEST SEAMS for a one-card copy's Confirm (`CoachModelCopyCard.swift`): the moment of the tap, used as the copy's
    /// `now`, and a fault handed to `WriteCommandExecutor(…, saveCopyWrite:)`. Production: the clock and nil.
    @ObservationIgnored var copyConfirmClock: () -> Date = { Date() }
    @ObservationIgnored var copyConfirmSaveFault: (() throws -> Void)? = nil
    /// TEST SEAM for the routine cards', the sets card's and the weigh-in delete card's Confirm: a fault handed to
    /// `WriteCommandExecutor(…, saveBatchWrite:)`. Production: nil.
    @ObservationIgnored var batchConfirmSaveFault: (() throws -> Void)? = nil
    /// TEST SEAM for the Start, Finish and RIR cards' Confirm: a fault handed to
    /// `WriteCommandExecutor(…, saveSessionWrite:)`. Production: nil.
    @ObservationIgnored var sessionConfirmSaveFault: (() throws -> Void)? = nil
    private var runTask: Task<Void, Never>?
    /// The write-proposal sink for the in-flight turn (write-tools Slice 1); read on settle, then cleared.
    private var pendingSink: WriteProposalSink?
    /// The readiness source every turn's Health seam reads (feature "coach-health-readiness", decision 6). nil =
    /// `HealthKitManager.shared`, resolved by `AgentHealthSeam`'s own init; tests inject a fake.
    let healthReadiness: AgentHealthReadinessSource?
    /// The Health seam of the in-flight turn, kept beside `pendingSink` so `settle` can read its ask for the Health
    /// consent (`accessAsks > 0`) and whether a re-read is due (`recheckBaseline`); cleared on settle.
    private var pendingHealthSeam: AgentHealthSeam?

    /// Phase 5.3c — consecutive auto-continuations since the last HUMAN action (a user message or a
    /// confirm). Both reset it to 0; firing a continuation increments it; a continuation is refused once
    /// it reaches `maxConsecutiveContinuations` (D5). In normal flow the confirm that triggers a
    /// continuation just reset this, so it never climbs past 1 — the cap only ever bounds a hypothetical
    /// continuation-fires-continuation bug. The human tap and the spend cap are the real bounds.
    private(set) var continuationDepth = 0
    /// The continuation cap (D5). Deliberately small — see `continuationDepth`.
    static let maxConsecutiveContinuations = 2

    // THE ONE pending-card rule, `hasPendingCardInLatestExchange`, lives in `CoachModelPendingCardRule.swift`.

    /// The line a one-card copy card shows once it is out of date: its Confirm checks (`ConfirmedAgentWrite.
    /// confirmCopyWorkout`) and the one-live-copy-card rule (`CoachModelCopyCard.swift`). DISPLAYED COPY
    /// (operator-approved 2026-10-06).
    static let copyCardOutOfDateLine = "This card is out of date — nothing was changed."

    init(context: ModelContext,
         consent: AgentConsentStore,
         configuration: AgentConfiguration? = nil,
         makeProvider: @escaping () -> LLMProvider,
         // The clear-conversation cutoff (L14); nil = the production UserDefaults store, resolved in the body (the
         // main-actor default-argument warning, the `AgentLoop` convention). Tests inject one.
         cutoffStore: ConversationCutoffStore? = nil,
         // nil = the production spend meter (resolved inside `AgentLoop.live`). Tests only.
         spendGate: AgentSpendGate? = nil,
         // nil = the production repository write (`addMemory` with `confirmedProposal`). Resolved in the
         // body so the shipped path is the repository; a test injects a throwing writer for the
         // failed-write branch.
         memoryWriter: ((String) throws -> Void)? = nil,
         phase: Phase = .idle,
         answer: String = "",
         reason: String? = nil,
         question: String? = nil,
         // INJECTED write proposals for the `-uitestCoach…Proposal` capture seams (write-tools Slice 1;
         // N-per-turn since 3b-1c): seeds the settled exchange's `proposals` so the REAL cards render in
         // isolation. Empty on every normal launch — no effect unless a launch arg supplies some.
         pendingWrites: [WriteProposal] = [],
         audioDirectoryOverride: URL? = nil,
         // Every turn's Health seam reads it. nil = `HealthKitManager.shared`, resolved by the seam's init. Tests only.
         healthReadiness: AgentHealthReadinessSource? = nil) {
        self.context = context
        self.audioDirectoryOverride = audioDirectoryOverride
        self.healthReadiness = healthReadiness
        self.consent = consent
        self.configuration = configuration
        self.makeProvider = makeProvider
        self.cutoffStore = cutoffStore ?? UserDefaultsConversationCutoff()
        self.spendGate = spendGate
        self.memoryWriter = memoryWriter ?? { [context] fact in
            try WriteCommandExecutor(context: context).addMemory(text: fact, provenance: .confirmedProposal, origin: .userUI)
        }
        self.phase = phase
        self.reason = reason
        loadThread()

        // An INJECTED state must take the same SHAPE production produces, or it renders blank. A
        // settled turn's answer lives in the THREAD (never in `answer`, which is only the in-flight
        // streaming buffer), so a `-uitestCoach…` completed/degraded/cancelled state has to be seeded
        // as a thread entry. Getting this wrong made the completed and cancelled captures render an
        // empty body — caught by the UI tests, which is exactly what they are for.
        if phase == .running {
            self.pendingUserText = question ?? "How did my last session go?"
            self.answer = answer
        } else if !answer.isEmpty {
            // Apply the SAME display rule as production: strip the marker, parse the fact. Existing
            // fixtures carry no marker, so strip is byte-identical and the fact is nil — they are
            // unchanged; an injected marker-bearing state would show a card the same way a live turn does.
            let injected = answer
            thread.append(Exchange(id: UUID(),
                                   userText: question ?? "How did my last session go?",
                                   answer: AgentMemoryProposal.strip(from: injected),
                                   rating: nil,
                                   proposedMemory: AgentMemoryProposal.firstFact(in: injected),
                                   proposals: pendingWrites))   // capture seam; empty on a normal launch
            self.answer = ""
        } else {
            self.answer = ""
        }
    }

    /// Load the thread from the turn log through the history provider's own rule (`ConversationVisibility`: answered
    /// turns strictly after the cutoff, L14), oldest first, recording the cutoff read (`loadedCutoff`).
    func loadThread() {
        loadedCutoff = cutoffStore.cutoff()
        let cutoff = ConversationVisibility.lowerBound(loadedCutoff)
        let descriptor = FetchDescriptor<AgentTurn>(
            predicate: ConversationVisibility.visibleTurns(after: cutoff),
            sortBy: [SortDescriptor(\.createdAt, order: .forward)])
        do {
            thread = try context.fetch(descriptor).map {
                // TRANSIENCE (L13/Build 9b): strip the marker for DISPLAY, but leave `proposedMemory` nil.
                // A reloaded turn never re-offers — an un-actioned proposal is gone once Coach is reopened,
                // because nothing stores it. Only the LIVE settle sets a proposal.
                Exchange(id: $0.id, userText: $0.userText,
                         answer: AgentMemoryProposal.strip(from: $0.responseText), rating: $0.rating)
            }
        } catch {
            // TRANSIENT per the LOCKED CRUD convention: a failed read costs the scrollback, not user
            // data. Log, stay quiet, show what we have.
            print("[FitLog] ⚠️ Coach thread fetch failed: \(error)")
        }
    }

    // MARK: - Intent

    /// Send tapped (or the stop button, when a turn is running). ONE control, three states (L16).
    func sendTapped() {
        switch sendButtonState {
        case .disabled: return
        case .stop:     cancel()
        case .send:
            if consent.isGranted(.workout) { startTurn() } else { phase = .consentPrompt }
        }
    }

    /// The user allowed the `workout` scope in the inline prompt → record it and run.
    func grantConsentAndSend() {
        consent.setDecision(granted: true, scope: .workout)
        startTurn()
    }

    /// The user declined → record the decision and explain. **NO provider call is made.**
    func declineConsent() {
        consent.setDecision(granted: false, scope: .workout)
        answer = ""
        reason = "Coach needs to send your workout data to answer. You can allow it any time."
        reasonFollowUp = nil
        stopCause = nil
        phase = .consentDeclined
    }

    /// Stop a running turn. The loop already supports mid-stream cancellation and still records the
    /// turn with whatever partial text arrived — there is no separate Cancel control (L16).
    func cancel() {
        runTask?.cancel()
    }

    // MARK: - Rating (Phase 5.2 Build 3)

    /// Rate the answer of one settled exchange: `+1` or `-1`. **Tapping the rating that is already
    /// active clears it to nil** — the toggle-to-clear idiom the logger's RIR chip established
    /// (`docs/features/logger.md`), so the only way to undo a misfire is the control the user already
    /// knows.
    ///
    /// The rating is not cosmetic: it selects the turn's RETENTION CLASS under agent-layer LOCKED #4.
    /// That is why it is written to the `AgentTurn` ROW rather than held on the view — and why a failed
    /// write is USER DATA under the LOCKED CRUD convention (a deliberate judgement, not recomputable
    /// state): it logs AND surfaces the passive toast.
    ///
    /// **THE UI IS UPDATED ONLY AFTER THE WRITE SUCCEEDS.** If the write fails, `thread` is left
    /// untouched and the in-memory row is restored, so the screen never shows a rating that is not on
    /// disk. Optimistic ordering here would be the worse bug: the user would see their judgement
    /// recorded, close Coach, and find it gone.
    func rate(_ exchangeID: UUID, _ value: Int) {
        guard let index = thread.firstIndex(where: { $0.id == exchangeID }) else { return }
        let newRating = thread[index].rating == value ? nil : value      // toggle-to-clear
        do {
            let descriptor = FetchDescriptor<AgentTurn>(
                predicate: #Predicate<AgentTurn> { $0.id == exchangeID })
            guard let turn = try context.fetch(descriptor).first else {
                // No row to write to. Reachable for a `-uitestCoach…` INJECTED exchange, which is a
                // synthetic thread entry with no turn behind it. Treated as a failed write rather than
                // ignored: silently accepting the tap would show a rating that nothing stored.
                print("[FitLog] ⚠️ Coach rating: no AgentTurn row for \(exchangeID)")
                ErrorReporter.shared.report(FailureText.ratingSave)
                return
            }
            let previous = turn.rating
            turn.rating = newRating
            do {
                try context.save()
                ErrorReporter.shared.succeeded(FailureText.ratingSave)
            } catch {
                // Restore the in-memory value rather than `rollback()`, which would discard every other
                // pending change in this shared context — including a set the user is mid-way through
                // logging. Targeted undo, no collateral.
                turn.rating = previous
                throw error
            }
            thread[index].rating = newRating
        } catch {
            print("[FitLog] ⚠️ Coach rating save failed: \(error)")
            ErrorReporter.shared.report(FailureText.ratingSave)
        }
    }

    // MARK: - Memory proposal (Phase 5.2 Build 9b, L13)

    /// The user tapped **Remember** on a proposal card. Writes the offered fact as durable memory with
    /// provenance `confirmedProposal` (the distinction Build 8 stored for exactly this), then dismisses
    /// the card and shows a brief "saved" line.
    ///
    /// **The card is dismissed ONLY after the write SUCCEEDS** — the rating-control discipline. A failed
    /// write is USER DATA (log + toast) and the card is LEFT in place, so nothing ever reads as remembered
    /// that is not on disk (optimistic rendering that then loses the write is the worse bug). The fact then
    /// appears in the Settings memory list (Build 9a) — it goes into every subsequent prompt.
    func confirmProposal(_ exchangeID: UUID) {
        guard let index = thread.firstIndex(where: { $0.id == exchangeID }),
              let fact = thread[index].proposedMemory else { return }
        do {
            try memoryWriter(fact)
            ErrorReporter.shared.succeeded(FailureText.memorySave)
            thread[index].proposedMemory = nil
            thread[index].memoryConfirmed = true
        } catch {
            print("[FitLog] ⚠️ Coach memory proposal save failed: \(error)")
            ErrorReporter.shared.report(FailureText.memorySave)
            // Leave the card up: nothing is shown as remembered.
        }
    }

    /// The user tapped **No thanks**. Dismisses the card and writes NOTHING (#17 — memory is written only
    /// on an explicit statement or a CONFIRMED proposal; a declined one is neither). The offer is gone and
    /// does not return on reopen — nothing stored it.
    func dismissProposal(_ exchangeID: UUID) {
        guard let index = thread.firstIndex(where: { $0.id == exchangeID }) else { return }
        thread[index].proposedMemory = nil
    }

    /// The user tapped **Confirm** on a prepared agent write (write-tools Slice 1). Re-resolves the args,
    /// mints the unforgeable `ConfirmedAgentWrite`, and runs the executor DIRECTLY on the `.agent` path — NO
    /// new `perform`, NO LLM round (bail-and-restart). **The card is dismissed ONLY after the write SUCCEEDS**
    /// — the exact rating-control / memory-proposal discipline: a failed write is USER DATA (log + toast) and
    /// the card is LEFT up, so nothing ever reads as logged that is not on disk.
    /// Confirm ONE proposal, keyed by `(exchangeID, proposalID)` (Slice 3b-1c — never an index, so a sibling
    /// resolving cannot mis-target this one). Mutates ONLY that proposal's `state`; siblings are untouched.
    func confirmWrite(_ exchangeID: UUID, _ proposalID: UUID) {
        guard let ei = thread.firstIndex(where: { $0.id == exchangeID }),
              let pi = thread[ei].proposals.firstIndex(where: { $0.id == proposalID }),
              thread[ei].proposals[pi].state == .pending else { return }
        let proposal = thread[ei].proposals[pi]
        do {
            let executor = WriteCommandExecutor(context: context, audioDirectoryOverride: audioDirectoryOverride,
                                                saveBatchWrite: batchConfirmSaveFault,
                                                saveSessionWrite: sessionConfirmSaveFault)
            switch proposal.payload {
            case .logSet(let args):
                // Each refusal throws a `WriteResolveError` BEFORE any write; the catch below maps it to `.rejected`.
                try ConfirmedAgentWrite.confirmLogSet(args, context: context, executor: executor,
                                                      finishedWorkout: proposal.finishedWorkoutDate != nil)
            case .logSets(let args):
                // The sets card: every refusal throws a `WriteResolveError` before ANY set is written (the catch below);
                // else every set in ONE save.
                try ConfirmedAgentWrite.confirmLogSets(args, context: context, executor: executor)
            case .setRIR(let args):
                // Existing-set write (Slice 3b-1a): a nil result = the set is gone (or a dated card's workout is not
                // finished) → this proposal goes to `.gone`, having written NOTHING. Not an error, not a toast.
                if try ConfirmedAgentWrite.confirmSetRIR(args, context: context, executor: executor,
                                                         finishedWorkout: proposal.finishedWorkoutDate != nil) == nil {
                    thread[ei].proposals[pi].state = .gone; return
                }
            case .editSet(let args):
                // Slice 3b-1b: .gone → set-gone; .crossMode → a clear reject; both write NOTHING.
                switch try ConfirmedAgentWrite.confirmSetEdit(args, context: context, executor: executor,
                                                              finishedWorkout: proposal.finishedWorkoutDate != nil) {
                case .gone:             thread[ei].proposals[pi].state = .gone; return
                case .crossMode(let m): thread[ei].proposals[pi].state = .rejected(m); return
                case .wrote:            break
                }
            case .deleteSet(let args):
                if try ConfirmedAgentWrite.confirmSetDelete(args, context: context, executor: executor,
                                                            finishedWorkout: proposal.finishedWorkoutDate != nil) == .gone {
                    thread[ei].proposals[pi].state = .gone; return
                }
            case .startSession:
                // Family 2 (2a): re-check the one-active-max guard on confirm. If one appeared between propose
                // and tap → .rejected ("A workout is already active"), NO write. Always a plain workout, no set.
                if case .alreadyActive(let m) = try ConfirmedAgentWrite.confirmStartSession(context: context, executor: executor) {
                    thread[ei].proposals[pi].state = .rejected(m); return
                }
            case .finishSession(let target):
                // Family 2 (2b): re-resolve + re-check on confirm. gone / already-finished → .rejected, NO write.
                switch try ConfirmedAgentWrite.confirmFinishSession(target, context: context, executor: executor) {
                case .gone(let m):            thread[ei].proposals[pi].state = .rejected(m); return
                case .alreadyFinished(let m): thread[ei].proposals[pi].state = .rejected(m); return
                case .finished:               break
                }
            case .discardSession(let target):
                // Family 2 (discard = HARD delete): re-resolve + re-check ACTIVE on confirm. gone / finished →
                // .rejected, NO delete.
                switch try ConfirmedAgentWrite.confirmDiscardSession(target, context: context, executor: executor) {
                case .unavailable(let m): thread[ei].proposals[pi].state = .rejected(m); return
                case .discarded:          break
                }
            case .writeExerciseNote(let args):
                // Family 3 (3a-2): re-resolve the triple on confirm. Not-a-writable-target / no-note-to-clear →
                // .rejected (message-carrying), NO write. A clear routes through the audio-aware applyNoteText.
                switch try ConfirmedAgentWrite.confirmWriteExerciseNote(args, context: context, executor: executor) {
                case .rejected(let m): thread[ei].proposals[pi].state = .rejected(m); return
                case .wrote:           break
                }
            case .logBodyweight(let args):
                // Family 3 (3b): a weigh-in always inserts (validated at propose) — no re-resolve target.
                try ConfirmedAgentWrite.confirmLogBodyweight(args, context: context, executor: executor)
            case .createRoutine(let args):
                // Family 4 B1: no target to re-resolve; empty name → .rejected, NO write.
                switch try ConfirmedAgentWrite.confirmCreateRoutine(args, context: context, executor: executor) {
                case .gone(let m):     thread[ei].proposals[pi].state = .rejected(m); return
                case .rejected(let m): thread[ei].proposals[pi].state = .rejected(m); return
                case .done:            break
                }
            case .renameRoutine(let args):
                // Family 4 B1: re-resolve on confirm. gone / empty-name → .rejected, NO write.
                switch try ConfirmedAgentWrite.confirmRenameRoutine(args, context: context, executor: executor) {
                case .gone(let m):     thread[ei].proposals[pi].state = .rejected(m); return
                case .rejected(let m): thread[ei].proposals[pi].state = .rejected(m); return
                case .done:            break
                }
            case .deleteRoutine(let args):
                // Family 4 B1 (DESTRUCTIVE): re-resolve on confirm. gone → .rejected, NO delete.
                switch try ConfirmedAgentWrite.confirmDeleteRoutine(args, context: context, executor: executor) {
                case .gone(let m):     thread[ei].proposals[pi].state = .rejected(m); return
                case .rejected(let m): thread[ei].proposals[pi].state = .rejected(m); return
                case .done:            break
                }
            case .reorderRoutines(let args):
                // Family 4 B1: re-run the permutation guard on confirm. non-permutation → .rejected, NO write.
                switch try ConfirmedAgentWrite.confirmReorderRoutines(args, context: context, executor: executor) {
                case .gone(let m):     thread[ei].proposals[pi].state = .rejected(m); return
                case .rejected(let m): thread[ei].proposals[pi].state = .rejected(m); return
                case .done:            break
                }
            case .addEntry(let args):
                // Family 4 B2: re-resolve routine + rebuild/validate the key on confirm. gone / invalid → .rejected, NO write.
                switch try ConfirmedAgentWrite.confirmAddEntry(args, context: context, executor: executor) {
                case .gone(let m):     thread[ei].proposals[pi].state = .rejected(m); return
                case .rejected(let m): thread[ei].proposals[pi].state = .rejected(m); return
                case .done:            break
                }
            case .removeEntry(let args):
                // Family 4 B2: re-resolve entry + cross-routine guard on confirm. gone / mismatch → .rejected, NO write.
                switch try ConfirmedAgentWrite.confirmRemoveEntry(args, context: context, executor: executor) {
                case .gone(let m):     thread[ei].proposals[pi].state = .rejected(m); return
                case .rejected(let m): thread[ei].proposals[pi].state = .rejected(m); return
                case .done:            break
                }
            case .reorderEntries(let args):
                // Family 4 B2: re-run the per-routine permutation guard on confirm. non-permutation → .rejected, NO write.
                switch try ConfirmedAgentWrite.confirmReorderEntries(args, context: context, executor: executor) {
                case .gone(let m):     thread[ei].proposals[pi].state = .rejected(m); return
                case .rejected(let m): thread[ei].proposals[pi].state = .rejected(m); return
                case .done:            break
                }
            case .createRoutineWithEntries(let args):
                // The routine card: a blank or taken name, or an entry no longer valid → .rejected, NO write; else ONE save.
                switch try ConfirmedAgentWrite.confirmCreateRoutineWithEntries(args, context: context, executor: executor) {
                case .gone(let m):     thread[ei].proposals[pi].state = .rejected(m); return
                case .rejected(let m): thread[ei].proposals[pi].state = .rejected(m); return
                case .done:            break
                }
            case .addRoutineEntries(let args):
                // The add-exercises card: the routine gone, or an entry no longer valid → .rejected, NO write; else ONE save.
                switch try ConfirmedAgentWrite.confirmAddRoutineEntries(args, context: context, executor: executor) {
                case .gone(let m):     thread[ei].proposals[pi].state = .rejected(m); return
                case .rejected(let m): thread[ei].proposals[pi].state = .rejected(m); return
                case .done:            break
                }
            case .createCustomExercise(let args):
                // Family 4 B3: re-validate the payload on confirm. invalid → .rejected, NO write.
                switch try ConfirmedAgentWrite.confirmCreateCustomExercise(args, context: context, executor: executor) {
                case .gone(let m):     thread[ei].proposals[pi].state = .rejected(m); return
                case .rejected(let m): thread[ei].proposals[pi].state = .rejected(m); return
                case .done:            break
                }
            case .renameCustomExercise(let args):
                // Family 4 B3: re-resolve on confirm. gone (or bundled id) / empty name → .rejected, NO write.
                switch try ConfirmedAgentWrite.confirmRenameCustomExercise(args, context: context, executor: executor) {
                case .gone(let m):     thread[ei].proposals[pi].state = .rejected(m); return
                case .rejected(let m): thread[ei].proposals[pi].state = .rejected(m); return
                case .done:            break
                }
            case .setCustomExerciseDefaults(let args):
                // Family 4 B3: re-resolve + re-guard defaults on confirm. gone / non-positive → .rejected, NO write.
                switch try ConfirmedAgentWrite.confirmSetCustomExerciseDefaults(args, context: context, executor: executor) {
                case .gone(let m):     thread[ei].proposals[pi].state = .rejected(m); return
                case .rejected(let m): thread[ei].proposals[pi].state = .rejected(m); return
                case .done:            break
                }
            case .setCustomExerciseDimensions(let args):
                // Family 4 B4 (FROZEN): re-resolve + re-read refs LIVE + re-validate on confirm. gone / frozen /
                // invalid → .rejected BEFORE the repo throw, NO write.
                switch try ConfirmedAgentWrite.confirmSetCustomExerciseDimensions(args, context: context, executor: executor) {
                case .gone(let m):     thread[ei].proposals[pi].state = .rejected(m); return
                case .rejected(let m): thread[ei].proposals[pi].state = .rejected(m); return
                case .done:            break
                }
            case .setCustomExerciseLoadKind(let args):
                // Family 4 B4 (FROZEN): re-resolve + validate + re-read refs LIVE on confirm; sets derived loadType
                // alongside loadKind (one save). gone / invalid / frozen → .rejected, NO write.
                switch try ConfirmedAgentWrite.confirmSetCustomExerciseLoadKind(args, context: context, executor: executor) {
                case .gone(let m):     thread[ei].proposals[pi].state = .rejected(m); return
                case .rejected(let m): thread[ei].proposals[pi].state = .rejected(m); return
                case .done:            break
                }
            case .deleteCustomExercise(let args):
                // Family 4 B4 (DESTRUCTIVE, freeze-first): re-resolve + re-read refs LIVE on confirm. gone → reject;
                // ≥1 ref → reject naming archive (never auto-archive), NO delete.
                switch try ConfirmedAgentWrite.confirmDeleteCustomExercise(args, context: context, executor: executor) {
                case .gone(let m):     thread[ei].proposals[pi].state = .rejected(m); return
                case .rejected(let m): thread[ei].proposals[pi].state = .rejected(m); return
                case .done:            break
                }
            case .archiveCustomExercise(let args):
                // Family 4 B4: NOT ref-gated. Re-resolve on confirm. gone → .rejected, NO write.
                switch try ConfirmedAgentWrite.confirmArchiveCustomExercise(args, context: context, executor: executor) {
                case .gone(let m):     thread[ei].proposals[pi].state = .rejected(m); return
                case .rejected(let m): thread[ei].proposals[pi].state = .rejected(m); return
                case .done:            break
                }
            case .unarchiveCustomExercise(let args):
                // Family 4 B4: NOT ref-gated. Re-resolve on confirm. gone → .rejected, NO write.
                switch try ConfirmedAgentWrite.confirmUnarchiveCustomExercise(args, context: context, executor: executor) {
                case .gone(let m):     thread[ei].proposals[pi].state = .rejected(m); return
                case .rejected(let m): thread[ei].proposals[pi].state = .rejected(m); return
                case .done:            break
                }
            case .copyWorkout(let card):
                // The one-card copy (`CoachModelCopyCard.swift`): out of date / already active → .rejected, NO write.
                if case .refused(let m) = try confirmCopyWorkout(card) { thread[ei].proposals[pi].state = .rejected(m); return }
            case .deleteWorkout(let args):
                // The workout delete card (C22): the workout gone, or its sets not the card's snapshot → .rejected, NO delete.
                if let m = try ConfirmedAgentWrite.confirmDeleteWorkout(args, context: context, executor: executor) {
                    thread[ei].proposals[pi].state = .rejected(m); return
                }
            case .deleteWorkoutExercise(let args):
                // The exercise delete card (C22): the same checks → .rejected, NO delete; else that variation only.
                if let m = try ConfirmedAgentWrite.confirmDeleteWorkoutExercise(args, context: context, executor: executor) {
                    thread[ei].proposals[pi].state = .rejected(m); return
                }
            case .deleteWeighIn(let args):
                // The weigh-in delete card: the weigh-in gone → .rejected with its line, NO delete; else that one weigh-in.
                if let m = try ConfirmedAgentWrite.confirmDeleteWeighIn(args, context: context, executor: executor) {
                    thread[ei].proposals[pi].state = .rejected(m); return
                }
            }
            // The card's verb: "Deleted" for a delete card, never "Discarded" (`CoachModelConfirmedVerb.swift`).
            thread[ei].proposals[pi].state = .confirmed(verb: Self.confirmedVerb(for: proposal))
            ErrorReporter.shared.succeeded(Self.failureText(for: proposal.payload))   // the card's action is saved
            if proposal.command == .copyWorkout { retirePendingCopyCards(except: proposal.id) }   // one live copy card
            // Phase 5.3c — a human confirm just landed and the write was APPLIED. Reset the continuation
            // chain (D5), then, if this confirm cleared the LAST pending card (D1), auto-continue so the
            // model proposes the next step or stops. Only the SUCCESS path reaches here — every
            // resolved-no-write branch (.gone/.rejected) returned earlier, so a non-write never continues
            // (D6). It runs one more turn; it never auto-executes a write.
            continuationDepth = 0
            maybeStartContinuation(after: proposal, inExchange: exchangeID)
        } catch let error as WriteResolveError where error.confirmRejectionMessage != nil {
            // A set write whose target failed its confirm-time re-check — thrown BEFORE any write, so NOTHING was
            // written: a refused variationKey (Issue 1 step 1); an UNDATED card whose workout FINISHED since propose
            // (log_set and the set tools); a workout or an exercise that no longer exists (log_set, the sets card); a dated delete_set card whose set
            // is now its variation's only set; or a dated log_set card whose variation has no set left. Each resolves
            // to `.rejected` with its approved line — never the failure message, whose retry can't succeed.
            thread[ei].proposals[pi].state = .rejected(error.confirmRejectionMessage ?? "")
        } catch {
            print("[FitLog] ⚠️ Coach write confirm failed: \(error)")
            // The text names this card's own action (CLAUDE.md "CRUD-failure surfacing"; `CoachModelFailureText.swift`).
            ErrorReporter.shared.report(Self.failureText(for: proposal.payload))
            // Leave the proposal PENDING: nothing is shown as done, and the card stays tappable.
        }
    }

    // MARK: - Auto-continuation (Phase 5.3c)

    /// After a CONFIRMED write, run ONE continuation turn so Coach proposes what the request still needs
    /// — or recognises the task is done and stops — with no user nudge. Fires ONLY when
    /// NO confirm card is left pending anywhere in the thread (D1), so a request that proposes several
    /// cards continues once, after the LAST is confirmed (card-count-agnostic). It routes through
    /// `AgentLoop.performContinuation` (D2), inheriting consent, the spend cap, and one-`AgentTurn`
    /// accounting; the continuation NEVER auto-executes a write — anything it proposes bails to its own
    /// confirm card. Called ONLY from `confirmWrite`'s success tail (D6: not on reject/cancel).
    private func maybeStartContinuation(after proposal: WriteProposal, inExchange exchangeID: UUID) {
        // D1 + Part-4 stall fix, unified in Slice 3 (D4): THE ONE pending-card rule — a card still waiting in the
        // LATEST exchange blocks; a STALE un-actioned card on an EARLIER exchange does not. Scanning the whole thread
        // (the pre-fix behaviour) let one ignored card halt every future continuation (the device stall).
        // `exchangeID` is kept for the call site's readability; the rule reads the thread.
        _ = exchangeID
        guard !hasPendingCardInLatestExchange else { return }
        // Defensive: never stack onto a turn already in flight (a confirm card shows only on a settled turn).
        guard phase != .running else { return }
        // D5 cap: a continuation may never chain into another with no human action between. The confirm
        // that reached here just reset the counter, so in normal flow this is 0 and one continuation runs;
        // the guard exists to bound a bug that fires a continuation with no preceding confirm.
        guard continuationDepth < Self.maxConsecutiveContinuations else {
            print("[FitLog] ⚠️ Coach continuation cap reached — not auto-continuing")
            return
        }
        continuationDepth += 1
        beginRun(.continuation(continuationSignal(forConfirmed: proposal)))   // `CoachModelContinuationSignal.swift`
    }

    // `cancelWrite` (Cancel keeps the card, `.cancelled`) lives in `CoachModelCardCancel.swift`.

    // MARK: - Run

    private func startTurn() {
        let question = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }
        input = ""
        noteTypedSendForHealthRecheck()   // decision 27 (b): a re-read's follow-up never talks over this message
        // A fresh user message is a human action — reset the continuation chain (D5): whatever runs next
        // is user-initiated, not an auto-continuation.
        continuationDepth = 0
        beginRun(.user(question))
    }

    /// Which kind of turn `beginRun` starts: a user send (the question renders above the answer) or an
    /// auto-continuation (Phase 5.3c — no question bubble, driven by an outcome signal).
    private enum RunKind {
        case user(String)          // the user's question text
        case continuation(String)  // the outcome signal passed to `performContinuation`
    }

    /// Start ONE turn — the shared path for a user send AND an auto-continuation. Both stream through the
    /// SAME `AgentLoop.live` composition (the one supported way, so consent, spend cap, history, and the
    /// write sink are all wired), and both settle through `settle`. The ONLY differences are which loop
    /// entry is called and whether a question renders above the streaming answer.
    private func beginRun(_ kind: RunKind) {
        cutConversationIfHealthAnswersLackConsent()   // A49, before any request (`CoachModelHealth.swift`)
        // A50: the cards note, read from the thread as it stands NOW, before this turn joins it; never stored.
        let note = cardsNote(window: configuration?.historyExchangeLimit)   // `CoachModelCardsNote.swift`
        answer = ""
        reason = nil
        reasonFollowUp = nil
        stopCause = nil
        settledAsEmptyStop = false
        switch kind {
        case .user(let question): pendingUserText = question   // shown above the stream
        case .continuation:       pendingUserText = nil        // a continuation has no question to show
        }
        phase = .running

        // A serial channel for streamed deltas, consumed in order on the main actor.
        let (deltas, continuation) = AsyncStream<String>.makeStream()
        let consumer = Task { @MainActor [weak self] in
            for await delta in deltas { self?.answer += delta }
        }

        // The confirm SINK for this turn (write-tools Slice 1): the write tool stashes a proposal here; on
        // settle we read it onto the new exchange. Stored on the model so `settle` (a separate method) sees it.
        // A continuation gets its own sink too — the writes IT proposes still bail to confirm cards.
        let sink = WriteProposalSink()
        pendingSink = sink
        // This turn's Health seam (decision 6), typed or continuation: `live` offers the tools; settle reads it.
        let healthSeam = AgentHealthSeam(readiness: healthReadiness)
        pendingHealthSeam = healthSeam

        // Detached from any view: the task is owned by THIS model, which `AppShellModel` retains, so
        // dismissing the cover cannot cancel it (L17).
        runTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let tapped = StreamingTapProvider(self.makeProvider(), onDelta: { continuation.yield($0) })
            // Through `live()` — the ONE composition point that attaches StoreConversationHistory. The sink
            // makes the write tools available on the `.agent` path (composite executor); read tools untouched.
            let loop = AgentLoop.live(context: self.context,
                                      configuration: self.configuration,
                                      provider: tapped,
                                      consent: self.consent,
                                      spendGate: self.spendGate,
                                      writeSink: sink,
                                      health: healthSeam)
            let outcome: AgentRunOutcome
            switch kind {
            case .user(let question):       outcome = await loop.perform(userText: question, statusNote: note)
            case .continuation(let signal):
                outcome = await loop.performContinuation(signal: Self.continuationMessage(signal: signal, cardsNote: note))
            }
            continuation.finish()
            await consumer.value      // drain buffered deltas before settling
            // The CATEGORY of a failure (Slice 1) — read from the loop that ran it (one loop per turn), so the
            // copy is chosen from the classification, never parsed back out of the recorded text.
            self.settle(outcome, failure: loop.lastFailure, cause: loop.lastStopCause)
        }
    }

    /// Put a failed USER turn's question back in the input (E4) — or an empty stop's, a user's stop's, or a cap-blocked
    /// send's — but NEVER over text the user has already typed: the field stays editable while a turn runs, so a non-blank
    /// `input` here is the user's own newer text and wins. Returns whether the question was restored (the hint is shown
    /// only when it was). Internal, not private: `CoachModelStopped.swift` calls it.
    func restoreQuestionIfInputEmpty(_ question: String) -> Bool {
        guard input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        input = question
        return true
    }

    private func settle(_ outcome: AgentRunOutcome, failure: AgentFailure? = nil, cause: AgentStopCause? = nil) {
        reasonFollowUp = nil
        stopCause = nil   // set below only for a run turn that ended `degraded`
        // This turn's Health seam — its ask (the card) and its re-read (decision 16). Read once, cleared on every outcome.
        let healthSeam = pendingHealthSeam, askedForHealth = (pendingHealthSeam?.accessAsks ?? 0) > 0
        pendingHealthSeam = nil
        switch outcome {
        case .ran(let turn):
            // The proposals are read FIRST (Slice 1): the failed branch below needs to know whether this turn
            // left a card, to decide if anything was lost.
            let settledProposals = pendingSink?.proposals ?? []
            // `AgentTurnStatus` (the stored log status) and `Phase` (this surface's render state) are
            // DISTINCT types — Phase also carries the two consent steps, which no turn can be in. Map
            // explicitly rather than assuming they line up.
            switch turn.statusKind {
            case .completed:
                phase = .completed; reason = nil
            case .degraded:
                stopCause = cause
                if Self.isEmptyStop(turn, proposals: settledProposals, askedForHealth: askedForHealth) {
                    // THE EMPTY STOP (`CoachModelStopped.swift`): its own line; a typed question put back — never over
                    // text typed since send — with the second line only when it was; it does not join the thread
                    // (the rule below needs text, a card or a Health ask); the flag, set BEFORE the phase, keeps
                    // `CoachView` from focusing the field.
                    reason = Self.emptyStopLine
                    settledAsEmptyStop = true
                    if !turn.userText.isEmpty, restoreQuestionIfInputEmpty(turn.userText) {
                        reasonFollowUp = Self.emptyStopQuestionBackLine
                    }
                    phase = .degraded
                } else {
                    phase = .degraded; reason = Self.partialAnswerLine
                }
            case .failed:
                // coach.md LOCKED #12: the approved CATEGORY copy, never the raw text (which stays on
                // `turn.errorMessage`). No failure in hand → the unknown copy.
                reason = AgentFailureCopy.text(for: failure?.category ?? .unknown)
                // E4 — nothing lost: a failed USER turn that left no answer and no card would otherwise lose the
                // question (it is not in the thread — the inclusion rule needs an answer). Put it back, then say so.
                // Restored BEFORE the phase is set, matching the cap path's order.
                if !turn.userText.isEmpty, turn.responseText.isEmpty, settledProposals.isEmpty,
                   restoreQuestionIfInputEmpty(turn.userText) {
                    reasonFollowUp = AgentFailureCopy.questionRestoredHint
                }
                phase = .failed
            case .cancelled:
                // The user's stop (`CoachModelStopped.swift`): its line; a question put back BEFORE the phase is set.
                reason = stoppedTurnLine(turn, proposals: settledProposals, askedForHealth: askedForHealth)
                phase = .cancelled
            case .none:
                phase = .idle; reason = nil
            }
            // A settled turn joins the THREAD when it produced something to render — TEXT, a confirm CARD,
            // or both. Text-only, card-only, and text+card all append EXACTLY ONE Exchange. A proposal-bearing
            // continuation with EMPTY text used to be dropped here (the Mode-1 silent stall: the card never
            // reached the thread) — it now appends its card like any other. Read `pendingSink` BEFORE it is
            // cleared below.
            // Displayed answer = marker stripped; the offered fact (if any) drives the memory card. Detection
            // runs HERE, on settle, from the COMPLETE answer — never mid-stream — so a truncated marker never
            // produces a card (L13/Build 9b); on an empty answer strip/firstFact yield ""/nil (card-only).
            // (`settledProposals` was read above, before the status switch.)
            // A turn that asked for the Health consent joins too, even with no text or card: its card pending (decision 19).
            if !turn.responseText.isEmpty || !settledProposals.isEmpty || askedForHealth {
                thread.append(Exchange(id: turn.id,
                                       userText: turn.userText,
                                       answer: AgentMemoryProposal.strip(from: turn.responseText),
                                       rating: turn.rating,
                                       proposedMemory: Self.proposedMemory(in: turn.responseText,   // A49
                                                                           toolCallsJSON: turn.toolCallsJSON),
                                       proposals: settledProposals,
                                       healthCard: askedForHealth ? .pending : nil))
                retireOlderCopyCards(afterAttaching: turn.id)   // one live copy card (`CoachModelCopyCard.swift`)
                retireOlderIdenticalCards(afterAttaching: turn.id)   // `CoachModelOlderIdenticalCards.swift`
                markHealthAnswer(turn)   // A49: the marker the retention trim cannot erase (`CoachModelHealth.swift`)
                startHealthRecheckIfDue(after: turn, seam: healthSeam)   // decisions 16, 24 (`CoachModelHealthRecheck`)
            }
            // A FAILED continuation keeps its error copy as `reason` (set above), whether or not it streamed text first
            // (the device case: text, then an out-of-credit error); its text, if any, joined the thread above.
            pendingSink = nil   // TRANSIENT: the proposal now lives on the exchange (or nowhere)
            answer = ""
            pendingUserText = nil
        case .consentRequired:
            // Defensive: `startTurn` is only reached with consent present.
            phase = .consentDeclined
            answer = ""
            pendingUserText = nil
        case .capReached(let message):
            // The monthly spend cap (#14) stopped the turn before it started: no provider call, no
            // tokens, no `AgentTurn`. Rendered with the EXISTING `degraded` vocabulary rather than a new
            // phase — component #13 names "cap reached" as a degradation case, and `degraded` already
            // means "Coach cannot fully answer, and here is the plain reason". It is deliberately NOT
            // `failed`: nothing went wrong, a limit was reached, and calling that a failure would send
            // the operator looking for a bug.
            //
            // The question is NOT added to the thread — nothing answered it, and the thread's inclusion
            // rule is a non-empty answer (the same rule the history provider uses).
            //
            // The typed question is PUT BACK in the field. `startTurn` clears `input` before the gate
            // runs, so without this the operator's question would vanish on the one path where they are
            // most likely to want it again — raise the cap, tap send, done, instead of retyping it.
            //
            // ⚠️ ORDER MATTERS (Build 8a): `input` is restored BEFORE `phase` is set, because `CoachView`
            // re-focuses the field on the transition to `.degraded` WHEN `input` is non-empty and the settle was
            // not an empty stop (`settledAsEmptyStop`, false here) — its signal for "this was a cap block, let the
            // user edit and retry". Flip these two lines and the field
            // would still be empty at the phase change, so the re-focus would not fire.
            //
            // The SAME non-blank guard as the failed path (Slice 1): text the user typed since send is never
            // overwritten. The cap path shows no hint either way — the cap message is its only line.
            if let question = pendingUserText { _ = restoreQuestionIfInputEmpty(question) }
            phase = .degraded
            answer = ""
            reason = message
            pendingUserText = nil
        }
    }

    // MARK: - Health hooks: the logic is in `CoachModelHealth*.swift`; these exist because the stores are private here.

    func recordHealthDecision(granted: Bool) { consent.setDecision(granted: granted, scope: .health) }
    var isHealthConsentGranted: Bool { consent.isGranted(.health) }   // the chosen provider's Health consent, now
    var conversationCutoffStore: ConversationCutoffStore { cutoffStore }   // A49: the cutoff and the Health marker
    var conversationContext: ModelContext { context }   // the model's store: the A49 history check, the re-read
    func returnToRestingState() { phase = .idle; answer = ""; reason = nil; reasonFollowUp = nil; stopCause = nil }   // cutoff reload

    /// Changes one exchange in the thread; an exchange not in it is left alone.
    func updateExchange(_ exchangeID: UUID, _ change: (inout Exchange) -> Void) {
        guard let index = thread.firstIndex(where: { $0.id == exchangeID }) else { return }
        change(&thread[index])
    }

    /// Starts ONE Health continuation (Allow, the re-read). A tap is a human action, so `afterTap` resets the depth to
    /// 0 first (as a confirm does); the re-read's start does not. Either counts one. The caller checks when.
    func startHealthContinuation(_ signal: String, afterTap: Bool) {
        if afterTap { continuationDepth = 0 }
        continuationDepth += 1
        beginRun(.continuation(signal))
    }

    // MARK: - Controls

    /// The send/stop button is a SINGLE control with three states (L16) — there is no separate Cancel.
    enum SendButtonState: Equatable {
        case disabled   // empty field: dim, not tappable
        case send       // text entered: accent, up-arrow
        case stop       // turn running: accent, square
    }

    var sendButtonState: SendButtonState {
        if phase == .running { return .stop }
        return input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .disabled : .send
    }

    /// Tapping a starter fills the input field with its prompt; the user then sends it. Every starter is
    /// live. (Through Phase 5.2 the ACT group shipped inert with a "LATER" badge because no write tool
    /// existed; write tools shipped in 5.3, so the inert ACT placeholder and its "arrives later" copy were
    /// removed — L15 amended 2026-09-21. Coach writes flow through the normal conversation + confirm cards.)
    func tapStarter(_ starter: CoachStarter) {
        input = starter.prompt
    }

    /// The empty state shows only while nothing has been asked AND nothing has been typed.
    var showsEmptyState: Bool {
        phase == .idle && input.isEmpty && thread.isEmpty
    }

    /// The inline consent prompt is showing (the transient step between send and running).
    var isAskingConsent: Bool { phase == .consentPrompt }
}

// `CoachStarter` and `CoachStarters` (the empty state's starters) live in `CoachModelStarters.swift`.
// `CoachUITestState` (the `-uitestCoach…` states) lives in `CoachUITestState.swift`.
