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
        /// (pending/confirmed/gone/rejected) — the former scalar exchange fields (writeConfirmed / verb /
        /// gone / rejected) moved ONTO the proposal so one card resolving never disturbs its siblings.
        var proposals: [WriteProposal] = []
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
    /// A second plain line shown AFTER `reason` (Slice 1), or nil. Two uses only: the "question is back in the
    /// box" hint after a failed USER turn whose question was restored (E4), and the copy-resume line after a
    /// FAILED continuation during a copy (E5) — so the failure is never disguised as a pause.
    private(set) var reasonFollowUp: String?

    /// What the user has typed. A starter fills this; nothing sends in this build.
    var input: String = ""

    private let context: ModelContext
    private let consent: AgentConsentStore
    private let configuration: AgentConfiguration?
    private let makeProvider: () -> LLMProvider
    private let cutoffStore: ConversationCutoffStore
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
    private var runTask: Task<Void, Never>?
    /// The write-proposal sink for the in-flight turn (write-tools Slice 1); read on settle, then cleared.
    private var pendingSink: WriteProposalSink?

    /// Phase 5.3c — consecutive auto-continuations since the last HUMAN action (a user message or a
    /// confirm). Both reset it to 0; firing a continuation increments it; a continuation is refused once
    /// it reaches `maxConsecutiveContinuations` (D5). In normal flow the confirm that triggers a
    /// continuation just reset this, so it never climbs past 1 — the cap only ever bounds a hypothetical
    /// continuation-fires-continuation bug. The human tap and the spend cap are the real bounds.
    private(set) var continuationDepth = 0
    /// The continuation cap (D5). Deliberately small — see `continuationDepth`.
    static let maxConsecutiveContinuations = 2

    // MARK: - Paused copy + the "Continue copy" button (Slice 2, coach.md LOCKED #13)

    /// The paused-copy line. DISPLAYED COPY. Shown as `reason` after a copy continuation that produced nothing,
    /// or as `reasonFollowUp` after the error of a FAILED one (Slice 1); the "Continue copy" button does the rest
    /// — there is no instruction to type anything.
    static let copyPausedLine = "Copy paused."

    /// THE ONE pending-card rule (Slice 3, D4) — used by the copy buttons AND the auto-continuation: a confirm card
    /// still waiting in the LATEST exchange. That exchange is what the user is looking at, so its pending card is the
    /// next step. An un-actioned card on an OLDER exchange is stale: it stops counting once a newer exchange exists,
    /// so it can never hide the buttons (or halt continuations) forever — the same reason the continuation's check
    /// was scoped away from the whole thread (the device stall, Part-4 fix).
    var hasPendingCardInLatestExchange: Bool {
        thread.last?.proposals.contains { $0.state == .pending } ?? false
    }

    /// The copy is PAUSED (Slice 3, D3): a copy is active, no run is in progress, and no card is pending — DERIVED
    /// from state, never a flag a run clears (Slice 2's `copyPaused` vanished after any typed message and never came
    /// back). The "Copy paused." line shows exactly then; one of the two buttons always accompanies it.
    var isCopyPausedState: Bool {
        isCopyActive && phase != .running && !hasPendingCardInLatestExchange
    }

    /// The next copy step CAN be taken by Coach: a copyable next set, or every set done (only the finish step left).
    private var copyNextStepIsCopyable: Bool {
        copyPointer >= copyLedger.count || copyLedger[copyPointer].resolvable
    }

    /// "Copy paused." — shown whenever the copy is paused (`isCopyPausedState`).
    var showsCopyPausedLine: Bool { isCopyPausedState }

    /// "Continue copy" shows whenever the copy is paused AND the next step can be taken — a copyable set, or the
    /// finish step. When the next set CAN'T be copied only "Skip this set" shows (Continue would re-propose the same
    /// un-copyable set). Its action re-checks this, so a second tap after the first started a run does nothing.
    var showsContinueCopyButton: Bool {
        isCopyPausedState && copyNextStepIsCopyable
    }

    /// The user tapped **Continue copy** (Slice 2). Starts a REAL continuation through the existing path
    /// (`beginRun(.continuation)` → `AgentLoop.performContinuation`) whose signal hands Coach the EXACT next target,
    /// or the finish step once every set is logged — the same copy block a confirm-driven continuation carries.
    ///
    /// **Double-tap guard:** the guard re-reads `showsContinueCopyButton`; `beginRun` sets `phase = .running`
    /// synchronously, so a second tap in the same frame is a no-op.
    /// **The continuation cap (D5) cannot block it:** a tap is a deliberate HUMAN action, exactly like a confirm or
    /// a typed message, so it RESETS `continuationDepth` to 0 before counting this continuation as 1 — no check
    /// against `maxConsecutiveContinuations` runs on this path.
    func continueCopyTapped() {
        endCopyIfItsWorkoutEnded()   // follow-up (bk): a copy whose workout ended elsewhere never resumes
        guard showsContinueCopyButton else { return }
        continuationDepth = 0        // a human action, like a confirm or a message (D5)
        continuationDepth += 1       // …and this continuation counts as one, as on the confirm path
        beginRun(.continuation(copyResumeSignal()))
    }

    /// The "Skip this set" button (Slice 2, D9 skip — coach.md LOCKED #13). Shows ONLY when the copy is paused and
    /// its NEXT target is UNRESOLVABLE (a set `log_set` can't express — the D9 halt). Since Slice 3 it shows ALONE
    /// there: Continue copy is hidden at an un-copyable set (follow-up r).
    var showsSkipSetButton: Bool {
        isCopyPausedState && !copyNextStepIsCopyable
    }

    /// The user tapped **Skip this set** (D9 skip). Advances `copyPointer` by EXACTLY ONE — past the unresolvable
    /// set, which is NOT logged — then starts a real continuation for the next target, or the finish step if that was
    /// the last set. **This is the ONLY way the pointer moves without confirming the card for that set** (coach.md C18).
    /// Same guards as Continue copy: the visibility re-check + `beginRun`'s synchronous `.running` make a double tap
    /// skip one set; the tap is a human action, so it resets the continuation depth (D5) before counting one.
    func skipSetTapped() {
        endCopyIfItsWorkoutEnded()   // follow-up (bk)
        guard showsSkipSetButton else { return }
        let skipped = copyPointer + 1                // 1-based, for the signal
        copyPointer += 1
        copySkippedCount += 1
        // Follow-up (y): the skipped set is done with, so any card still waiting for it is out of date. (A tie is
        // only made to a copyable set, so none should exist here — the call keeps the rule in one place.)
        if let copyID { retireStaleCopyCards(copyID: copyID, through: skipped - 1) }
        continuationDepth = 0
        continuationDepth += 1
        beginRun(.continuation(copySkipSignal(skippedSetNumber: skipped)))
    }

    /// PART 1 (Slice 2): does a `log_set` fulfil a copy target? Uses the SAME comparison copy-target validation uses
    /// (`correctedCopyArgs` returns nil only when exercise, variationKey, setKind, reps, RIR — nil vs 0 exact — and
    /// load — trimmed kg, nil == 0 — all agree), plus: an UNRESOLVABLE target is never fulfilled (D9 — a set that
    /// matches its fields would be a substitute, e.g. bodyweight for a stack load).
    /// Since follow-up (y) it no longer moves the pointer at confirm: it decides, at SETTLE, whether a typed-turn card
    /// is tied to the copy target captured when its turn began. Only a tied card advances the copy.
    static func confirmedSetFulfils(_ args: LogSetArgs, _ target: CopyTarget) -> Bool {
        target.resolvable && correctedCopyArgs(emitted: args, against: target) == nil
    }

    // MARK: - Copy ledger (Phase 5.3c fidelity — code-built per-set plan)

    /// ONE source set to reproduce faithfully in a copy. CODE builds these from the source `WorkoutSet`
    /// (ground truth); the model NEVER extracts them — so a multi-grip, warmup-and-RIR-bearing source
    /// copies exactly instead of collapsing to a single variation (the device defect). `resolvable == false`
    /// marks a set `log_set` cannot express (a stack/band load, or an exercise no longer in the catalog):
    /// D9 halts and surfaces it rather than silently skipping.
    struct CopyTarget: Equatable {
        let exerciseID: String
        let variationKey: String
        let setKind: String        // "working" | "warmup"
        let reps: Int
        let rir: Int?
        let loadKg: Double?        // signed external kg (0/nil = bodyweight); nil when unresolvable
        let resolvable: Bool
        let unresolvableReason: String?
    }

    /// The ordered copy plan for the active copy task + the pointer to the next UNLOGGED target. In-memory,
    /// task-scoped, NEVER persisted (D2): built on a start-with-source confirm (D7), advanced when the
    /// card tied to its next set is confirmed (D3, follow-up y), and cleared on finish (D5) or a user cancel (D10).
    private(set) var copyLedger: [CopyTarget] = []
    private(set) var copyPointer = 0
    /// The active copy's identity (follow-up y): minted when its ledger is built, nil when none is. A card is tied to
    /// a copy through this id, so a card from an earlier copy can never advance a later one.
    private(set) var copyID: UUID?
    /// The workout the copy writes into (follow-up bk): the session the copy-start confirm just created. Set in the
    /// copy-start branch of `confirmWrite`, cleared with the ledger. The copy ends when this workout ends ANYWHERE
    /// (`endCopyIfItsWorkoutEnded`), so it can never carry into a later workout.
    private(set) var copySessionID: UUID?
    /// True while a copy task is in flight (a ledger exists).
    var isCopyActive: Bool { !copyLedger.isEmpty }

    // MARK: - Copy ties (follow-up y — a stale copy card can never log a set twice)

    /// The line a copy card shows once it is out of date. DISPLAYED COPY (operator-approved 2026-10-06).
    static let copyCardOutOfDateLine = "This card is out of date — nothing was changed."

    /// Where the copy stood when a turn BEGAN: its identity, the pointer, and the target there (nil past the last set).
    /// Settle ties and validates against THIS, never against the pointer at settle — a card confirmed while the turn
    /// ran may have moved the pointer, and the new card must not be matched to a set it was never offered.
    private struct CopyCapture {
        let copyID: UUID
        let index: Int
        let target: CopyTarget?
    }
    /// The capture for the in-flight turn; set in `beginRun` beside `pendingSink`, read and cleared on settle.
    private var pendingCopyCapture: CopyCapture?

    /// RETIRE: every PENDING card tied to `copyID` at a source index ≤ `index` — except the ids in `keep` — becomes
    /// `.rejected(copyCardOutOfDateLine)`. The card stays in the thread with that line; nothing is written. Called when
    /// a newer card for the same set attaches (settle), when the pointer passes a set (confirm, Skip), and when the
    /// copy ends or is replaced (`clearCopyLedger`, `buildCopyLedger`). Never routed through `cancelWrite`, which
    /// removes a card and ends the whole copy.
    private func retireStaleCopyCards(copyID: UUID, through index: Int, except keep: Set<UUID> = []) {
        for ei in thread.indices {
            for pi in thread[ei].proposals.indices {
                let p = thread[ei].proposals[pi]
                guard p.state == .pending, let tie = p.copyTie, tie.copyID == copyID, tie.index <= index,
                      !keep.contains(p.id) else { continue }
                thread[ei].proposals[pi].state = .rejected(Self.copyCardOutOfDateLine)
            }
        }
    }

    /// The "Set N of M" line on a PENDING card tied to the CURRENT copy: N is its source set's 1-based place, M the
    /// source's own set count (un-copyable and skipped sets included). nil for every other card — an untied extra, a
    /// non-copy card, a resolved card. DISPLAYED COPY, never in the summary, the confirmed line or the model's input.
    func copySetLine(for proposal: WriteProposal) -> String? {
        guard proposal.state == .pending, let tie = proposal.copyTie, tie.copyID == copyID,
              tie.index < copyLedger.count else { return nil }
        return "Set \(tie.index + 1) of \(copyLedger.count)"
    }
    /// How many write proposals were DROPPED by the one-per-turn cap on the last copy continuation (0 = none).
    /// Set at settle; read by `continuationSignal` so the NEXT continuation tells the model it over-proposed.
    /// A behaving turn (≤1 proposal) sets it back to 0, so the notice appears once per offence, not forever.
    private(set) var copyDroppedLastTurn = 0
    /// How many source sets the user SKIPPED with "Skip this set" during the active copy (Slice 2, D9 skip). Read by
    /// the finish step so Coach states the true counts; every other target was logged by confirming its tied card (the only
    /// other way the pointer moves). Reset when a ledger is built or cleared.
    private(set) var copySkippedCount = 0
    /// The SOURCE workout's date label (`SessionFormatting.dateLabel`, e.g. "Tue · Sep 29") for the copy status note
    /// (Slice 3, D1). Set when the ledger is built; cleared with it.
    private(set) var copySourceDateLabel: String?

    /// D7 — CODE builds the ledger from the SOURCE session's `WorkoutSet`s (ground truth, ordered), with
    /// NO model extraction, so the copy is faithful by construction and bypasses the read-notation gap.
    /// Called once, on a successful `start_session`-WITH-source confirm.
    private func buildCopyLedger(fromSourceID sourceID: String) {
        guard let uuid = UUID(uuidString: sourceID) else { return }
        // Follow-up (y): a new copy replaces any earlier one, so a card still waiting for the old copy is out of date.
        if let old = copyID { retireStaleCopyCards(copyID: old, through: .max) }
        copyID = UUID()
        copyDroppedLastTurn = 0
        let source = (try? context.fetch(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.id == uuid })))?.first
        copySourceDateLabel = source.map { SessionFormatting.dateLabel($0.startedAt) }
        let sets = (try? WorkoutRepository(context: context).orderedSets(forSessionID: uuid)) ?? []
        copyLedger = sets.map { set in
            let def = ExerciseCatalog.exercise(id: set.exerciseID)
            let isKg = set.resolvedLoadMode.isKgBearing   // log_set expresses only kg-bearing loads (Slice 1)
            // Issue 1 step 1: the source key goes through the SAME validator log_set uses, so the target, the
            // handler's tidy, copy-target validation's exact compare, and the stored key all agree. An older set
            // stored before log_set validated may hold a FORMATTING variant (tidied here) or a key that no longer
            // MEANS a valid variation — log_set can't express that set, so it is unresolvable (D9: stop and
            // surface, never log a substitute — and never default-fill a missing dimension).
            var variationKey = set.variationKey
            var keyRefused = false
            if let def {
                switch VariationKeyValidator.validate(set.variationKey, for: def) {
                case .canonical(let key): variationKey = key
                case .refused:            keyRefused = true
                }
            }
            let resolvable = def != nil && isKg && !keyRefused
            let reason: String?
            if def == nil { reason = "the exercise is no longer available" }
            else if !isKg { reason = "\(def?.name ?? set.exerciseID) uses a machine-stack or band load that can't be copied here" }
            else if keyRefused {
                let name = def?.name ?? set.exerciseID
                reason = "the variation recorded for this \(name) set isn't one \(name) has, so it can't be copied exactly"
            }
            else { reason = nil }
            return CopyTarget(exerciseID: set.exerciseID, variationKey: variationKey,
                              setKind: set.setKind, reps: set.reps, rir: set.rir,
                              loadKg: isKg ? set.externalLoadKg : nil,
                              resolvable: resolvable, unresolvableReason: reason)
        }
        copyPointer = 0
        copySkippedCount = 0
    }

    private func clearCopyLedger() {
        // Follow-up (y): the copy is over, so every card still waiting for one of its sets is out of date.
        if let old = copyID { retireStaleCopyCards(copyID: old, through: .max) }
        copyLedger = []; copyPointer = 0; copyDroppedLastTurn = 0; copySkippedCount = 0; copySourceDateLabel = nil
        copyID = nil
        copySessionID = nil
    }

    /// END THE COPY IF ITS WORKOUT ENDED (follow-up bk). A copy ends quietly when its workout is finished or discarded
    /// ANYWHERE — on the screens as well as through Coach, whose own finish, discard and cancel already clear it. When
    /// a copy is active and its workout is MISSING (discarded) or no longer "active" (finished), this calls the one
    /// way a copy ends, `clearCopyLedger`, which also retires its pending tied cards with the out-of-date line. A
    /// workout that is still active is never touched, and a failed read changes nothing. No wording is added (operator
    /// decision 2026-10-06). The computed copy-state properties stay pure: this is called at the five entry points —
    /// the cover opening, Continue copy and Skip this set, the auto-continuation, a typed message, and settle.
    func endCopyIfItsWorkoutEnded() {
        guard isCopyActive, let sid = copySessionID else { return }
        let session: WorkoutSession?
        do {
            session = try context.fetch(FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.id == sid })).first
        } catch {
            // TRANSIENT: an unreadable store is not proof the workout ended — leave the copy as it is.
            print("[FitLog] ⚠️ Copy workout check failed: \(error)")
            return
        }
        if let session, session.status == "active" { return }
        clearCopyLedger()
    }

    /// One-proposal-per-copy-turn CAP (enforces the "propose ONLY this one set" contract in CODE, not just the
    /// prompt). A copy continuation turn accumulated N `log_set` proposals across its iterations (device: six
    /// identical dips); confirming them advanced `copyPointer` past later targets, logging the wrong exercise as
    /// silent bad data. Keep the FIRST proposal, drop the rest, and record how many were dropped so the next
    /// continuation can tell the model it over-proposed. A loop-side stop was rejected as unclean: `AgentLoop` is
    /// surface-agnostic and holds neither the ledger (CoachModel-only) nor the sink, and one iteration can still
    /// emit several calls at once — so the cap lives here, where the proposals and the copy state meet. COST: the
    /// model may still burn up to `maxIterations` rounds per copy step and the turn can still end `.degraded`; the
    /// cap fixes the DATA (one validated card), and the drop-and-tell reduces recurrence.
    private func cappedCopyProposals(_ proposals: [WriteProposal]) -> [WriteProposal] {
        guard proposals.count > 1 else { copyDroppedLastTurn = 0; return proposals }
        // Keep exactly ONE (the one-per-turn cap), but a terminal finish_session must NEVER be dropped in favour of
        // a set: past the last target the signal says "do NOT log another set", so if the model over-proposes
        // [log_set, finish_session] the FINISH is the correct survivor. Otherwise keep the FIRST proposal.
        let survivor = proposals.first { $0.command == .finishSession } ?? proposals[0]
        copyDroppedLastTurn = proposals.count - 1
        return [survivor]
    }

    /// Copy-target validation (follow-up c, continuation). During an active copy the LEDGER is ground truth
    /// (built in code from the immutable source) and the model's emitted `log_set` args are ADVISORY: the model
    /// can diverge from what it was handed (device: `rir:0` where the target is `nil`). Compare the emitted args
    /// against the target captured when the turn began and, on any divergence, rebuild the proposal with the LEDGER's values +
    /// a `correctionNote` so the card shows the right set and names the fix BEFORE the user confirms.
    ///
    /// SCOPE — only the single-`log_set` continuation shape the copy signal actually requests is validated. If a
    /// turn carries anything other than exactly one `log_set` proposal (several `log_set`s, or a `log_set` plus
    /// another write), there is no unambiguous 1:1 mapping to the single current target, so the array is returned
    /// UNCHANGED (documented exclusion). The caller gates this on a copy capture and `turn.userText.isEmpty`, so a
    /// normal log and a user-driven log during a copy never reach here.
    ///
    /// Follow-up (y): the target is the one CAPTURED when the turn began (`capture.target`), never the pointer at
    /// settle. A surviving `log_set` aimed at a COPYABLE target is also TIED to it (`copyTie`), which the rebuild
    /// carries; at an un-copyable target it is validated as before but left untied.
    private func validatedCopyProposals(_ proposals: [WriteProposal], against capture: CopyCapture) -> [WriteProposal] {
        // The one-per-turn cap runs FIRST, so a copy continuation reaches here with at most one write. Validate
        // that single survivor against the captured target — the old `proposals.count == 1` EXCLUSION is removed:
        // it was what routed the device's six-card batch AROUND validation. Now the survivor is always validated.
        guard let first = proposals.first, first.command == .logSet,
              let target = capture.target,
              case .logSet(let args) = first.payload
        else { return proposals }
        let tie = target.resolvable ? WriteProposal.CopyTie(copyID: capture.copyID, index: capture.index) : nil
        var fixed = proposals
        if let (corrected, note) = Self.correctedCopyArgs(emitted: args, against: target) {
            fixed[0] = WriteProposal(
                id: first.id, command: .logSet, payload: .logSet(corrected),
                summary: ConfirmedAgentWrite.summary(for: corrected, displayUnit: UserDefaultsDisplayUnitProvider().displayUnit),
                state: first.state, correctionNote: note, copyTie: tie)
        } else {
            fixed[0].copyTie = tie
        }
        return fixed
    }

    /// A TYPED turn during a copy (follow-up y): its cards are NEVER corrected. The first `log_set` that EXACTLY
    /// matches the captured target (`confirmedSetFulfils`) is tied to it and counts as that source set; every other
    /// card — including a second identical one — stays an untied extra. Accepted residual (operator decision
    /// 2026-10-06): an extra the user asks for that exactly matches the next copy set is counted as that set.
    private func tiedTypedTurnProposals(_ proposals: [WriteProposal], against capture: CopyCapture) -> [WriteProposal] {
        guard let target = capture.target else { return proposals }
        var tied = proposals
        if let i = tied.firstIndex(where: {
            guard $0.command == .logSet, case .logSet(let args) = $0.payload else { return false }
            return Self.confirmedSetFulfils(args, target)
        }) {
            tied[i].copyTie = WriteProposal.CopyTie(copyID: capture.copyID, index: capture.index)
        }
        return tied
    }

    /// After a settled exchange is attached (follow-up y): each new PENDING tied card is either BORN DONE — its copy
    /// is no longer the current one, or the pointer already passed its set (a card confirmed while the turn ran) — and
    /// is retired at once, or it is now the card for its set, and every OLDER pending card tied to that set (or an
    /// earlier one) is retired.
    private func settleCopyTies(inExchange exchangeID: UUID) {
        guard let ei = thread.firstIndex(where: { $0.id == exchangeID }) else { return }
        let newIDs = Set(thread[ei].proposals.map(\.id))
        for pi in thread[ei].proposals.indices {
            let p = thread[ei].proposals[pi]
            guard p.state == .pending, let tie = p.copyTie else { continue }
            if tie.copyID != copyID || copyPointer > tie.index {
                thread[ei].proposals[pi].state = .rejected(Self.copyCardOutOfDateLine)
            } else {
                retireStaleCopyCards(copyID: tie.copyID, through: tie.index, except: newIDs)
            }
        }
    }

    /// PURE compare (testable in isolation): the emitted copy `log_set` args vs the ledger target. Returns the
    /// corrected args + a human note naming the field(s) fixed, or `nil` when they already agree (no correction).
    /// The LEDGER is ground truth; every diverging field is overwritten with the target's value. rir compares
    /// nil-vs-0 exactly (the device bug); loadKg via the trimmed-kg/nil==0 rule, never a raw `Double ==`.
    static func correctedCopyArgs(emitted args: LogSetArgs, against target: CopyTarget) -> (LogSetArgs, note: String)? {
        var corrections: [String] = []
        let exerciseID = args.exerciseID != target.exerciseID
            ? { corrections.append("exercise corrected"); return target.exerciseID }() : args.exerciseID
        let variationKey = args.variationKey != target.variationKey
            ? { corrections.append("variation corrected"); return target.variationKey }() : args.variationKey
        let setKind = args.setKind != target.setKind
            ? { corrections.append("set type corrected to \(target.setKind)"); return target.setKind }() : args.setKind
        let reps = args.reps != target.reps
            ? { corrections.append("reps corrected to \(target.reps)"); return target.reps }() : args.reps
        let rir: Int?
        if args.rir != target.rir {
            corrections.append(rirCorrectionPhrase(to: target.rir)); rir = target.rir
        } else { rir = args.rir }
        let loadKg: Double?
        if !loadMatches(args.loadKg, target.loadKg) {
            corrections.append("load corrected"); loadKg = target.loadKg
        } else { loadKg = args.loadKg }

        guard !corrections.isEmpty else { return nil }
        return (LogSetArgs(sessionID: args.sessionID, exerciseID: exerciseID, variationKey: variationKey,
                           reps: reps, rir: rir, setKind: setKind, loadKg: loadKg),
                corrections.joined(separator: "; "))
    }

    /// The correction phrase for a diverging RIR, preserving the nil-vs-0 distinction (the whole point):
    /// nil = no RIR recorded, 0 = taken to failure.
    private static func rirCorrectionPhrase(to ledger: Int?) -> String {
        ledger.map { "RIR corrected to \($0)" } ?? "RIR corrected to none (source had no RIR)"
    }

    /// Load equality for the copy compare: NOT a raw `Double ==`. Compares via the same trimmed-kg string the
    /// signal emits, and treats `nil` and `0` as the same (both = bodyweight / no external load), so a model that
    /// sends `loadKg=0` for a nil-load target is not falsely flagged, and float-representation noise on an equal
    /// value collapses to one string.
    private static func loadMatches(_ a: Double?, _ b: Double?) -> Bool { loadKey(a) == loadKey(b) }
    private static func loadKey(_ kg: Double?) -> String {
        guard let kg, kg != 0 else { return "0" }
        return trimmedKg(kg)
    }

    init(context: ModelContext,
         consent: AgentConsentStore,
         configuration: AgentConfiguration? = nil,
         makeProvider: @escaping () -> LLMProvider,
         // The clear-conversation cutoff (L14). nil = the production UserDefaults store so
         // `CoachComposition` is unchanged; tests inject a fixed cutoff to prove the thread hides the
         // same turns the history provider does. Resolved in the body (not as a default argument) to
         // avoid the main-actor default-argument warning — the `AgentLoop` init convention.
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
         audioDirectoryOverride: URL? = nil) {
        self.context = context
        self.audioDirectoryOverride = audioDirectoryOverride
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

    /// Load the permanent thread from the turn log — the SAME source and the SAME inclusion rule the
    /// history provider uses, now including the clear-conversation cutoff (L14): answered turns created
    /// strictly after the cutoff. Both readers build their predicate from `ConversationVisibility`, so
    /// what the user sees and what the model receives agree on which turns exist. Ordered oldest-first
    /// for rendering.
    private func loadThread() {
        let cutoff = ConversationVisibility.lowerBound(cutoffStore.cutoff())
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
                ErrorReporter.shared.report("Couldn't save — please try again")
                return
            }
            let previous = turn.rating
            turn.rating = newRating
            do {
                try context.save()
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
            ErrorReporter.shared.report("Couldn't save — please try again")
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
            thread[index].proposedMemory = nil
            thread[index].memoryConfirmed = true
        } catch {
            print("[FitLog] ⚠️ Coach memory proposal save failed: \(error)")
            ErrorReporter.shared.report("Couldn't save — please try again")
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
        // Follow-up (y): a card TIED to a copy writes only while it is the card for the copy's next set. One whose copy
        // has ended or been replaced, or whose set the copy has already passed, is refused with the out-of-date line —
        // no write, no continuation — so a source set can never be logged twice.
        if let tie = proposal.copyTie, tie.copyID != copyID || tie.index != copyPointer {
            thread[ei].proposals[pi].state = .rejected(Self.copyCardOutOfDateLine)
            return
        }
        do {
            let executor = WriteCommandExecutor(context: context, audioDirectoryOverride: audioDirectoryOverride)
            switch proposal.payload {
            case .logSet(let args):
                // A refused variationKey, a workout that is no longer ACTIVE, or one that no longer exists all throw a
                // `WriteResolveError` BEFORE any write; the catch below maps each to a `.rejected` card (see there).
                try ConfirmedAgentWrite.confirmLogSet(args, context: context, executor: executor)
            case .setRIR(let args):
                // Existing-set write (Slice 3b-1a): a nil result = the set was deleted between propose and
                // tap → this proposal goes to `.gone`, having written NOTHING. Not an error, not a toast.
                if try ConfirmedAgentWrite.confirmSetRIR(args, context: context, executor: executor) == nil {
                    thread[ei].proposals[pi].state = .gone; return
                }
            case .editSet(let args):
                // Slice 3b-1b: .gone → set-gone; .crossMode → a clear reject; both write NOTHING.
                switch try ConfirmedAgentWrite.confirmSetEdit(args, context: context, executor: executor) {
                case .gone:             thread[ei].proposals[pi].state = .gone; return
                case .crossMode(let m): thread[ei].proposals[pi].state = .rejected(m); return
                case .wrote:            break
                }
            case .deleteSet(let args):
                if try ConfirmedAgentWrite.confirmSetDelete(args, context: context, executor: executor) == .gone {
                    thread[ei].proposals[pi].state = .gone; return
                }
            case .startSession(let startArgs):
                // Family 2 (2a): re-check the one-active-max guard on confirm. If one appeared between propose
                // and tap → .rejected ("A workout is already active"), NO write.
                if case .alreadyActive(let m) = try ConfirmedAgentWrite.confirmStartSession(context: context, executor: executor) {
                    thread[ei].proposals[pi].state = .rejected(m); return
                }
                // Phase 5.3c: a start WITH a source id is a COPY — CODE builds the per-set ledger from the
                // source now (D7), so each continuation hands the model the exact next set. A start with NO
                // source is a normal fresh workout — no ledger, behaviour unchanged.
                if let source = startArgs.sourceSessionID {
                    buildCopyLedger(fromSourceID: source)
                    // Follow-up (bk): the one-active guard was just re-checked, so the active session IS the one this
                    // confirm created — the workout the copy writes into.
                    copySessionID = ConfirmedAgentWrite.activeSession(in: context)?.id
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
            }
            thread[ei].proposals[pi].state = .confirmed(verb: Self.confirmedVerb(for: proposal.command))
            // Phase 5.3c — a human confirm just landed and the write was APPLIED. Reset the continuation
            // chain (D5), then, if this confirm cleared the LAST pending card (D1), auto-continue so the
            // model proposes the next step or stops. Only the SUCCESS path reaches here — every
            // resolved-no-write branch (.gone/.rejected) returned earlier, so a non-write never continues
            // (D6). It runs one more turn; it never auto-executes a write.
            continuationDepth = 0
            // Phase 5.3c copy-ledger bookkeeping (D3/D5): a confirmed log_set that is the card for the copy's next
            // set → advance the pointer; a confirmed finish/discard ends the copy task → clear the ledger.
            //
            // Follow-up (y), C18 as amended 2026-10-06: the copy advances ONLY because of the TIE — the card was offered
            // for this exact set (the check above already refused a stale one). An UNTIED card — an extra the user asked
            // for, never validated or corrected — is SAVED but never moves the pointer, even when its values happen to
            // equal the next set; so the continuation below re-proposes that same target and the copy can never skip
            // or double a source set. Once the pointer passes the set, every other card still waiting for it is retired
            // BEFORE the continuation runs.
            if isCopyActive {
                switch proposal.command {
                case .logSet:
                    if let tie = proposal.copyTie, tie.copyID == copyID, tie.index == copyPointer {
                        copyPointer += 1
                        retireStaleCopyCards(copyID: tie.copyID, through: tie.index)
                    }
                case .finishSession, .deleteSession:
                    clearCopyLedger()
                default:
                    break
                }
            }
            maybeStartContinuation(after: proposal, inExchange: exchangeID)
        } catch let error as WriteResolveError where error.confirmRejectionMessage != nil {
            // A set write whose target failed its confirm-time re-check — thrown BEFORE any write, so NOTHING was
            // written: a refused variationKey (Issue 1 step 1); a workout that has FINISHED since propose (log_set,
            // change_set_rir, edit_set, delete_set — set writes target only the ACTIVE workout); or a workout that
            // no longer exists (log_set). Each resolves the card to `.rejected` with its approved line — never the
            // generic "Couldn't save" toast, whose retry can't succeed and which used to leave the card pending.
            thread[ei].proposals[pi].state = .rejected(error.confirmRejectionMessage ?? "")
        } catch {
            print("[FitLog] ⚠️ Coach write confirm failed: \(error)")
            ErrorReporter.shared.report("Couldn't save — please try again")
            // Leave the proposal PENDING: nothing is shown as done, and the card stays tappable.
        }
    }

    // MARK: - Auto-continuation (Phase 5.3c)

    /// After a CONFIRMED write, run ONE continuation turn so Coach proposes the immediate next step of a
    /// multi-step request — or recognises the task is done and stops — with no user nudge. Fires ONLY when
    /// NO confirm card is left pending anywhere in the thread (D1), so a request that proposes several
    /// cards continues once, after the LAST is confirmed (card-count-agnostic). It routes through
    /// `AgentLoop.performContinuation` (D2), inheriting consent, the spend cap, and one-`AgentTurn`
    /// accounting; the continuation NEVER auto-executes a write — anything it proposes bails to its own
    /// confirm card. Called ONLY from `confirmWrite`'s success tail (D6: not on reject/cancel).
    private func maybeStartContinuation(after proposal: WriteProposal, inExchange exchangeID: UUID) {
        // D1 + Part-4 stall fix, unified in Slice 3 (D4): the SAME pending-card rule as the copy buttons — a card
        // still waiting in the LATEST exchange blocks; a STALE un-actioned card on an EARLIER exchange does not.
        // Scanning the whole thread (the pre-fix behaviour) let one ignored card halt every future continuation (the
        // device stall). `exchangeID` is kept for the call site's readability; the rule reads the thread.
        _ = exchangeID
        // Follow-up (bk): before any signal is built, so a copy whose workout ended on a screen sends no copy block.
        endCopyIfItsWorkoutEnded()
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
        beginRun(.continuation(continuationSignal(forConfirmed: proposal)))
    }

    /// The outcome signal handed to a continuation turn (D3). It (b) names the action just confirmed and
    /// applied — the Swift-built verb + the card summary, both already display copy — and (c) carries the
    /// standing propose-next-step-or-stop instruction. The loop places it as a SYSTEM message, never as
    /// user text (d). The model reads the resulting WORKOUT state from the ambient ACTIVE WORKOUT SESSION
    /// block, which the loop rebuilds from the store each turn and so already reflects this write.
    /// Instance method (Phase 5.3c fidelity): when a COPY is active it reads the ledger and hands the model
    /// the EXACT next target, so the model RENDERS each source set rather than re-deriving it from ambient
    /// (the re-derivation that collapsed 13 sets to one grip on device). Without a copy it is the original
    /// 5.3c generic signal.
    func continuationSignal(forConfirmed proposal: WriteProposal) -> String {
        let verb = Self.confirmedVerb(for: proposal.command)
        let base = """
        CONTINUATION — there is no new user message. You just carried out one step of the user's request on their behalf and the user confirmed it, so it has been APPLIED:
        \(verb): \(proposal.summary)
        """
        guard isCopyActive else {
            return base + "\n" + """
            Work through a multi-step request ONE step at a time. The user's overall request is earlier in this conversation. Check the current state in the ACTIVE WORKOUT SESSION context, then do exactly ONE of these: if the request needs another step, propose ONLY the immediate next step as a SINGLE tool call (the user will confirm it) — never more than one step at once, never repeating a step already applied, and never starting a new workout while one is active; or, if the request is now fully done, tell the user briefly that it is complete and stop without proposing anything further.
            """
        }
        return base + "\n" + copySignalBody()
    }

    /// The signal for a continuation started by the **Continue copy** button (Slice 2). Nothing new was applied —
    /// the copy was paused — so the opening names the resume instead of a confirmed action; the rest is the SAME
    /// copy block a confirm-driven continuation carries (`copySignalBody`), so the model is handed the exact next
    /// target, or the finish step once every set is logged. Only called while a copy is active.
    func copyResumeSignal() -> String {
        let base = """
        CONTINUATION — there is no new user message. The copy was paused, and the user tapped "Continue copy" to resume it; nothing new was applied since the last step.
        """
        return base + "\n" + copySignalBody()
    }

    /// The signal for a continuation started by **Skip this set** (D9 skip). Names the skip — that source set was NOT
    /// logged — so the model never claims it was, then carries the shared copy block for the target AFTER it (already
    /// advanced), or the finish step. Only called while a copy is active.
    func copySkipSignal(skippedSetNumber: Int) -> String {
        let base = """
        CONTINUATION — there is no new user message. Source set \(skippedSetNumber) could not be copied, and the user tapped "Skip this set": it was SKIPPED and NOT logged — do not log it and do not say it was logged.
        """
        return base + "\n" + copySignalBody()
    }

    /// The COPY block of a continuation signal — shared by the confirm-driven continuation and the Continue-copy
    /// resume (Slice 2), so both hand the model the same exact target. Requires an active copy.
    private func copySignalBody() -> String {
        // COPY in progress — hand the EXACT next target so the model renders it, not re-derives (the fix).
        // The copy block fully OWNS copy-turn behavior so it never competes with the base prompt's
        // ambient-derive rule (Mode-2 boundary fix): this note is authoritative and the model must not fall
        // back to the ACTIVE WORKOUT SESSION context to decide a copy step. `noAmbient` carries that override
        // into every copy branch; the base prompt (coach-scope-11) also defers to an exact-values note.
        let noAmbient = "Do NOT consult the ACTIVE WORKOUT SESSION context / session view to decide the next copy step — this note is the single source of truth while a copy is running."
        // Fix 1 (trust guard): a copy is faithful ONLY — it has no per-set override support, so the model must
        // not agree to, apply, or CLAIM a per-set change during a copy. Rides every copy turn (like `noAmbient`);
        // the start_session tool description carries the same rule so it also reaches the FIRST turn, before any
        // continuation exists (where the false promise was made on device).
        let overrideGuard = "A copy reproduces the source workout set-for-set — CHANGING a source set as it is copied (a different RIR, load, reps, set-type or variation) is NOT supported. Do NOT alter these values, do NOT claim such a change was made, and do NOT offer to apply one after finishing (a finished workout can't be edited); if the user asked to change a source set, say plainly the copy reproduces each source set exactly and that change can't be part of it. An EXTRA set the user asks for IS supported: log it as an extra — it is saved outside the copy, and the copy stays where it is. Skipping a source set happens ONLY through the \"Skip this set\" button, shown when a set can't be copied. A SESSION-LEVEL note to save when finishing the copy is NOT a per-set change and IS supported: if the user asked to add a note, agree, and include it as finish_session's note when you finish."
        // Drop-and-tell (one-per-turn cap): if the LAST copy turn over-proposed, the extra proposals were dropped
        // in code before the user saw them. Tell the model plainly so it stops batching — it must call log_set
        // EXACTLY ONCE per turn and then wait for the confirm.
        let dropNotice = copyDroppedLastTurn > 0
            ? " NOTE: on your previous turn you proposed \(copyDroppedLastTurn + 1) sets at once; only the first was kept and the other \(copyDroppedLastTurn) were ignored. Call log_set EXACTLY ONCE per turn, then STOP and wait for the user to confirm before the next set."
            : ""
        let total = copyLedger.count
        if copyPointer >= total {
            // Slice 2: with any set SKIPPED, "all logged" would be false (and Coach could repeat the wrong count), so
            // state both numbers; with none skipped the text is unchanged.
            let done = copySkippedCount == 0
                ? "all \(total) source sets are now logged."
                : "All \(total) source sets are done: \(total - copySkippedCount) logged, \(copySkippedCount) skipped because they couldn't be copied."
            return "COPYING A WORKOUT — \(done)\(dropNotice) \(noAmbient) \(overrideGuard) Close this workout NOW by CALLING the finish_session tool (include the session note the user asked for, if any, as its note) — do NOT log another set. Finishing REQUIRES the finish_session tool call, which the user confirms; do NOT merely SAY in text that the workout is finished — a text-only reply leaves the workout open. The copy is complete only once that finish card is confirmed."
        }
        let t = copyLedger[copyPointer]
        guard t.resolvable else {
            // D9 — NEVER silently skip: STOP the auto-copy and surface the un-copyable set to the user. This
            // is the ONE copy case that legitimately asks the user (skip or stop) — but it still must not
            // re-derive from ambient: the copy plan, not the session view, says this set can't be represented.
            // Slice 2: the skip is the "Skip this set" BUTTON (`skipSetTapped`, the only non-matching pointer move);
            // "stop" = finish the workout now (a finish_session card the user confirms clears the ledger, D5).
            // Task-specific text, so it lives here in the copy block (AGENT GUIDANCE IS LAYERED).
            return "COPYING A WORKOUT — the next source set (set \(copyPointer + 1) of \(total)) can't be copied automatically: \(t.unresolvableReason ?? "it can't be represented here"). \(noAmbient) \(overrideGuard) Tell the user plainly that this one set can't be copied, and that they can tap \"Skip this set\" to move on to the next one, or stop copying by finishing the workout now (the sets already logged are kept). Do NOT log a substitute and do NOT skip it yourself — skipping happens only through that button. Do NOT finish unless the user asks to stop; if they do, propose finish_session (the user confirms it)."
        }
        return """
        COPYING A WORKOUT — log the NEXT source set now by calling log_set with these EXACT values (do not change, re-derive, or collapse them; each source set may use a DIFFERENT variation):
        set \(copyPointer + 1) of \(total): \(Self.targetValues(t)).
        These values ARE the next set.\(dropNotice) \(noAmbient) \(overrideGuard) Do NOT ask the user what the next set is. Propose ONLY this one set now — call log_set EXACTLY ONCE this turn and then STOP. After the user confirms it you'll be told the next one.
        """
    }

    /// The EXACT values of one copy target, as the copy block and the status note both state them (one source, so the
    /// two can't drift): `exerciseId=…, variationKey=…, setKind=…, reps=…, loadKg=…, rir=…`.
    private static func targetValues(_ t: CopyTarget) -> String {
        let load = t.loadKg.map { "loadKg=\(trimmedKg($0))" } ?? "loadKg=0 (bodyweight)"
        // The signal states the target's RIR value; it no longer needs to explain HOW to express "no RIR" — the
        // log_set schema does that (rir is `["integer","null"]` with omit-guidance in its description, the
        // authoritative structure the model sees every turn). The 2026-09-26 per-turn omit instruction was removed
        // 2026-09-29 as redundant once the schema fix (8576f5b) was device-proven. See docs/features/coach.md.
        let rir = t.rir.map { "rir=\($0)" } ?? "rir=none (no RIR recorded)"
        return "exerciseId=\(t.exerciseID), variationKey=\(t.variationKey), setKind=\(t.setKind), reps=\(t.reps), \(load), \(rir)"
    }

    /// The COPY STATUS NOTE (Slice 3, D1) — a TASK-SPECIFIC system note sent with every TYPED message while a copy is
    /// active, placed right after the user's message (where a continuation's signal sits). It is never saved: only
    /// the user's text is persisted. nil when no copy is active, so a normal message carries nothing extra.
    ///
    /// WHY: a typed message used to reach Coach with NO copy state (the ledger lives here; the loop never saw it), so
    /// after the last set it rebuilt a set from its own earlier proposal and the confirm saved a duplicate. The note
    /// states the FACTS from the ledger (progress; the exact next set, the un-copyable set, or the finish step) and
    /// the RULES for this message.
    func copyStatusNote() -> String? {
        guard isCopyActive else { return nil }
        let total = copyLedger.count
        let logged = copyPointer - copySkippedCount
        let source = copySourceDateLabel.map { "a copy of the \($0) workout" } ?? "a copy of an earlier workout"
        let skippedPart = copySkippedCount > 0 ? ", \(copySkippedCount) skipped" : ""
        let progress = "COPY STATUS — \(source) is in progress: \(logged) of \(total) source sets logged\(skippedPart)."
        let next: String
        let continueRule: String
        if copyPointer >= total {
            next = "Every source set is done; only the finish step remains (the finish_session tool, which the user confirms)."
            continueRule = "If the user asks to continue the copy, propose the finish step (finish_session)."
        } else if copyLedger[copyPointer].resolvable {
            next = "The next source set is set \(copyPointer + 1) of \(total): \(Self.targetValues(copyLedger[copyPointer]))."
            continueRule = "If the user asks to continue the copy, propose EXACTLY the next source set named above — nothing else."
        } else {
            let reason = copyLedger[copyPointer].unresolvableReason ?? "it can't be represented here"
            next = "The next source set (set \(copyPointer + 1) of \(total)) can't be copied: \(reason)."
            continueRule = "If the user asks to continue the copy, tell them this set can't be copied: they can tap \"Skip this set\" to move on, or stop by finishing the workout. Do NOT log a substitute."
        }
        let resumeHint = copyPointer < total && !copyLedger[copyPointer].resolvable
            ? ""
            : " The user can also tap \"Continue copy\" to resume."
        return progress + " " + next + " RULES for this message: Do NOT propose a source set that is already logged. If the user asks for an EXTRA set, log it as an extra — it is saved outside the copy, and the copy stays where it is — and say so plainly. " + continueRule + resumeHint
    }

    /// Kg for the machine-precise signal, without a trailing ".0" (log_set takes kg).
    private static func trimmedKg(_ kg: Double) -> String {
        kg == kg.rounded() ? String(Int(kg)) : String(kg)
    }

    /// The user tapped **Cancel** on ONE proposal. Removes just that proposal (its card disappears with no
    /// trace, as before); siblings are untouched. Nothing is written; nothing is stored, so it does not return
    /// on reopen (mirrors `dismissProposal`).
    func cancelWrite(_ exchangeID: UUID, _ proposalID: UUID) {
        guard let ei = thread.firstIndex(where: { $0.id == exchangeID }) else { return }
        thread[ei].proposals.removeAll { $0.id == proposalID }
        // D10 — a user reject ends the copy task's auto-continuation and clears the ledger. The user is
        // steering; this build does NOT re-sync the ledger to manual edits, it simply stops driving.
        if isCopyActive { clearCopyLedger() }
    }

    /// The past-tense confirmed-line verb for a write command (Slice 3b-1b).
    static func confirmedVerb(for command: WriteCommand) -> String {
        switch command {
        case .deleteSet:               return "Deleted"
        case .updateSet, .updateSetRIR: return "Updated"
        case .startSession:            return "Started"
        case .finishSession:           return "Finished"
        case .deleteSession:           return "Discarded"
        case .insertNote, .updateNoteText: return "Saved"
        case .deleteNote:              return "Cleared"
        case .createRoutine:           return "Created"
        case .renameRoutine:           return "Renamed"
        case .deleteRoutine:           return "Deleted"
        case .reorderRoutines:         return "Reordered"
        case .addRoutineEntry:         return "Added"
        case .removeRoutineEntry:      return "Removed"
        case .reorderRoutineEntries:   return "Reordered"
        case .createCustomExercise:    return "Created"
        case .renameCustomExercise:    return "Renamed"
        case .setCustomExerciseDefaults: return "Updated"
        case .setCustomExerciseDimensions, .setCustomExerciseLoadKind: return "Updated"
        case .deleteCustomExercise:    return "Deleted"
        case .archiveCustomExercise:   return "Archived"
        case .unarchiveCustomExercise: return "Unarchived"
        default:                       return "Logged"
        }
    }

    /// The confirmed-row line: the past-tense verb PLUS the same summary the pending card showed, so a
    /// scrolled-back transcript states WHAT was approved instead of a row of bare checkmarks (follow-up c,
    /// confirmed half). Applied at the SINGLE shared render site — every write type benefits, no special-casing.
    ///
    /// **Duplication guard.** Several summaries LEAD with an imperative that is the present tense of `verb`
    /// ("Log …" under "Logged", "Delete …" under "Deleted", "Start workout …" under "Started", "Edit …" under
    /// "Updated"), so a naive "verb — summary" would stutter ("Logged — Log …"). We strip that duplicate
    /// leading imperative; every summary that does NOT lead with the verb ("Copy of …", "Pull-up: … RIR 1 → 2",
    /// "New order: …", "Add weigh-in: …") is appended verbatim.
    ///
    /// **Joiner.** The spaced em-dash `—` (U+2014) — the SAME clause separator the summaries already use
    /// internally ("Copy of Sep 20 — …"). NOT the middle-dot `·`: that is the in-line element separator
    /// (`BW × 8 · +25 × 5`) and between verb and summary it would read as one more set field.
    static func confirmedLine(verb: String, summary: String) -> String {
        let trimmed = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = stripLeadingImperative(matching: verb, from: trimmed)
        return body.isEmpty ? verb : "\(verb) — \(body)"
    }

    /// The present-tense imperative each confirmed verb would duplicate at the FRONT of a summary, keyed by the
    /// exact `confirmedVerb` output. Only these summaries lead with their action word; every other verb has no
    /// entry and its summary is appended unchanged.
    private static let leadingImperativeToStrip: [String: String] = [
        "Logged": "Log", "Deleted": "Delete", "Started": "Start", "Finished": "Finish",
        "Updated": "Edit", "Created": "Create", "Renamed": "Rename", "Added": "Add", "Removed": "Remove"
    ]

    private static func stripLeadingImperative(matching verb: String, from summary: String) -> String {
        guard let imperative = Self.leadingImperativeToStrip[verb] else { return summary }
        let prefix = imperative + " "
        guard summary.lowercased().hasPrefix(prefix.lowercased()) else { return summary }
        return String(summary.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Run

    private func startTurn() {
        let question = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }
        input = ""
        // A fresh user message is a human action — reset the continuation chain (D5): whatever runs next
        // is user-initiated, not an auto-continuation.
        continuationDepth = 0
        // Follow-up (bk): before beginRun builds the status note and the copy capture.
        endCopyIfItsWorkoutEnded()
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
        answer = ""
        reason = nil
        reasonFollowUp = nil
        switch kind {
        case .user(let question): pendingUserText = question   // shown above the stream
        case .continuation:       pendingUserText = nil        // a continuation has no question to show
        }
        // Slice 3 (D1): the copy status note for a TYPED message, built from the ledger NOW (before the run). nil when
        // no copy is active; never used for a continuation (its own signal carries the copy block).
        let statusNote = copyStatusNote()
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
        // Follow-up (y): where the copy stands NOW, as this turn begins — settle ties and validates its cards against
        // this, not against wherever the pointer is when the turn ends (a card confirmed mid-run may have moved it).
        pendingCopyCapture = copyID.map { id in
            CopyCapture(copyID: id, index: copyPointer,
                        target: copyPointer < copyLedger.count ? copyLedger[copyPointer] : nil)
        }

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
                                      writeSink: sink)
            let outcome: AgentRunOutcome
            switch kind {
            case .user(let question):       outcome = await loop.perform(userText: question, statusNote: statusNote)
            case .continuation(let signal): outcome = await loop.performContinuation(signal: signal)
            }
            continuation.finish()
            await consumer.value      // drain buffered deltas before settling
            // The CATEGORY of a failure (Slice 1) — read from the loop that ran it (one loop per turn), so the
            // copy is chosen from the classification, never parsed back out of the recorded text.
            self.settle(outcome, failure: loop.lastFailure)
        }
    }

    /// Put a failed USER turn's question back in the input (E4) — but NEVER over text the user has already
    /// typed: the field stays editable while a turn runs, so a non-blank `input` here is the user's own newer
    /// text and wins. Returns whether the question was restored (the hint is shown only when it was).
    private func restoreQuestionIfInputEmpty(_ question: String) -> Bool {
        guard input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        input = question
        return true
    }

    private func settle(_ outcome: AgentRunOutcome, failure: AgentFailure? = nil) {
        reasonFollowUp = nil
        // Follow-up (y): this turn's copy capture, read once and cleared on every outcome.
        let copyCapture = pendingCopyCapture
        pendingCopyCapture = nil
        switch outcome {
        case .ran(let turn):
            // The proposals are read FIRST (Slice 1): the failed branch below needs to know whether this turn
            // left a card, to decide if anything was lost.
            var settledProposals = pendingSink?.proposals ?? []
            // Copy-target validation (follow-up c, continuation): during a copy, CODE holds the ground truth
            // (the ledger, read from the immutable source) but the MODEL emits its own log_set args and can
            // diverge (device: it sent rir:0 where the target is nil — a warmup logged "to failure"). Correct a
            // continuation-driven copy set to the ledger BEFORE it is attached/rendered, so the user approves the
            // right set. Gated to a CONTINUATION (empty userText) that began during a copy — a normal log and a
            // user-driven log during a copy are never corrected.
            //
            // Follow-up (y): both branches read the copy target CAPTURED when the turn began, never the settle-time
            // pointer, and TIE the card that stands for that target (see `WriteProposal.copyTie`).
            if let copyCapture {
                if turn.userText.isEmpty {
                    // CAP then VALIDATE: at most one write survives a copy continuation (keep first, drop rest), and
                    // the survivor is validated against the captured target. A normal log and a user-driven log
                    // during a copy never reach here (the gate), so multi-card carry on non-copy turns is untouched.
                    settledProposals = validatedCopyProposals(cappedCopyProposals(settledProposals), against: copyCapture)
                } else {
                    // A TYPED turn: nothing is corrected; only an exact match of the captured target is tied.
                    settledProposals = tiedTypedTurnProposals(settledProposals, against: copyCapture)
                }
            }
            // `AgentTurnStatus` (the stored log status) and `Phase` (this surface's render state) are
            // DISTINCT types — Phase also carries the two consent steps, which no turn can be in. Map
            // explicitly rather than assuming they line up.
            switch turn.statusKind {
            case .completed:
                phase = .completed; reason = nil
            case .degraded:
                phase = .degraded; reason = "Stopped before finishing — this is the partial answer."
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
                phase = .cancelled; reason = nil
            case .none:
                phase = .idle; reason = nil
            }
            // A settled turn joins the THREAD when it produced something to render — TEXT, a confirm CARD,
            // or both. Text-only, card-only, and text+card all append EXACTLY ONE Exchange. A proposal-bearing
            // continuation with EMPTY text used to be dropped here (the Mode-1 silent stall: the card never
            // reached the thread and the resume line was suppressed by the non-empty proposals) — it now
            // appends its card like any other. Read `pendingSink` BEFORE it is cleared below.
            // Displayed answer = marker stripped; the offered fact (if any) drives the memory card. Detection
            // runs HERE, on settle, from the COMPLETE answer — never mid-stream — so a truncated marker never
            // produces a card (L13/Build 9b); on an empty answer strip/firstFact yield ""/nil (card-only).
            // (`settledProposals` was read and copy-validated above, before the status switch.)
            if !turn.responseText.isEmpty || !settledProposals.isEmpty {
                thread.append(Exchange(id: turn.id,
                                       userText: turn.userText,
                                       answer: AgentMemoryProposal.strip(from: turn.responseText),
                                       rating: turn.rating,
                                       proposedMemory: AgentMemoryProposal.firstFact(in: turn.responseText),
                                       proposals: settledProposals))
                // Follow-up (y): a new copy card is born done, or retires the older cards for its set.
                settleCopyTies(inExchange: turn.id)
            }
            // Follow-up (bk): a run that began before its copy's workout ended on a screen, and settles after, must not
            // leave a live card for that copy — ending it here retires the new tied card too.
            endCopyIfItsWorkoutEnded()
            // Fired-but-produced-NOTHING: a COPY continuation that yielded NEITHER text NOR a proposal would
            // render as a blank stall. Surface a plain resume line instead so the user is never left staring
            // at nothing mid-copy. Only the no-text-AND-no-proposal case reaches here — a proposal-bearing
            // continuation appended its card above, so it is no longer swallowed.
            //
            // NOT DISGUISED (Slice 1, E5): told apart by the turn's STATUS. A continuation that FAILED keeps its error
            // copy as `reason` (set above) and gets the resume line AFTER it, as `reasonFollowUp` — whether or not it
            // streamed text first (the device case: text, then an out-of-credit error). Only a continuation that did
            // NOT fail and produced nothing shows the resume line ALONE, as before. Either way a card left by the
            // turn suppresses the line (the user's next step is that card).
            //
            // Slice 2: the line is "Copy paused." and the "Continue copy" button resumes it (no typed "continue").
            // The past-the-end case (the device dead-end where a FINISH continuation produced nothing) is covered
            // too: the button's signal hands the finish step when every set is logged.
            //
            // Slice 3 (D3): the line is no longer SET here — it is derived (`showsCopyPausedLine`) and the view renders
            // it after `reason`/`reasonFollowUp`, so a failed continuation still reads error first, then "Copy paused."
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
            // re-focuses the field on the transition to `.degraded` WHEN `input` is non-empty — its signal
            // for "this was a cap block, let the user edit and retry". Flip these two lines and the field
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

/// One tappable prompt starter in the Coach empty state. Every starter is live — tapping it fills the
/// input field with its prompt. (Through Phase 5.2 an ACT group shipped visible-but-inert with a "LATER"
/// badge because no write tool existed; write tools shipped in 5.3/5.3b/5.3c, so the inert ACT placeholder
/// and its "arrives later" copy were removed — L15 amended 2026-09-21. Coach writes flow through the normal
/// conversation: the user asks in plain language and gets a confirm card. Adding a live ACT starter is a
/// deferred, separate feature — not reintroduced here.)
struct CoachStarter: Identifiable, Equatable {
    /// The starter groups — all live.
    enum Group: String, CaseIterable, Identifiable {
        case ask = "ASK"
        case analyse = "ANALYSE"
        case plan = "PLAN"

        var id: String { rawValue }

        /// The one-line subtitle under the group label.
        var caption: String {
            switch self {
            case .ask: return "what happened"
            case .analyse: return "patterns in the data"
            case .plan: return "what to do next"
            }
        }
    }

    let id: String
    let group: Group
    /// The label shown on the chip AND the text placed in the input field when tapped.
    let prompt: String
}

/// The starter catalogue — ONE place, as data, never scattered through the view body.
enum CoachStarters {
    static let all: [CoachStarter] = [
        CoachStarter(id: "ask-last-session", group: .ask,
                     prompt: "How did my last session go?"),
        CoachStarter(id: "ask-last-week", group: .ask,
                     prompt: "What did I train last week?"),

        CoachStarter(id: "analyse-squat-trend", group: .analyse,
                     prompt: "Is my squat getting stronger over the last 3 months?"),
        CoachStarter(id: "analyse-notes", group: .analyse,
                     prompt: "Do my session notes match how I actually performed?"),

        CoachStarter(id: "plan-next-session", group: .plan,
                     prompt: "What should I focus on in my next session?"),
        CoachStarter(id: "plan-stalled", group: .plan,
                     prompt: "Which exercises have stalled, and what would you change?"),
    ]

    static func starters(in group: CoachStarter.Group) -> [CoachStarter] {
        all.filter { $0.group == group }
    }
}

// SIMULATOR-ONLY (data safety, 2026-10-04): every `-uitest…` launch argument has effect only in DEBUG simulator
// builds. This type existed in EVERY build, Release included, and `-uitestCoachCopyPaused` offers a copy card that
// starts a REAL workout if confirmed — so on a physical device, or in Release, the type is compiled out and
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
    /// Follow-up (y) (`-uitestCoachCopySetCard`): seed a copy mid-way, with an older card for set 2 retired as out of
    /// date and the newer card for the same set showing "Set 2 of 7" (`CoachModel.seedCopySetCardScene`). False for
    /// every other state.
    var copySetCardScene = false
    /// Write proposals to seed onto the settled exchange (capture seams; N-per-turn since 3b-1c). Non-empty
    /// ONLY for the `-uitestCoach…Proposal` seams; every other state leaves it empty (the default), so no card
    /// appears. `var` (not `let`) so the synthesized memberwise init exposes a defaulted `pendingWrites:`
    /// parameter — a `let` with an inline default is excluded from that init.
    var pendingWrites: [WriteProposal] = []
    /// Slice 2 (`-uitestCoachCopyPaused`): seed a COPY-START card whose source is the newest finished session in the
    /// store — resolved by `CoachComposition`, which has the context. False for every other state.
    var copySourceFromStore = false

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
        if args.contains("-uitestCoachCopyPaused") {
            // Slice 2: a REAL paused copy, through the production path. Paired with `-uitestSeedBench` (a finished
            // bench session, no active one): the composition seeds a copy-start card for that session; the test taps
            // Confirm, which builds the ledger and fires the continuation; the `.silent` provider produces NOTHING,
            // so settle shows "Copy paused." and the "Continue copy" button — no injected reason, no injected ledger.
            var s = state(.completed, "Copying your last workout — confirm to start.", nil, .silent,
                          question: "Copy my last workout")
            s.copySourceFromStore = true
            return s
        }
        if args.contains("-uitestCoachCopySetCard") {
            // Follow-up (y): idle with an empty thread; the composition then seeds the copy scene on the model, through
            // the REAL settle-time retire (`seedCopySetCardScene`). Confirm is not tapped in the capture.
            var s = state(.idle, "", nil, .silent, question: "continue")
            s.copySetCardScene = true
            return s
        }
        if args.contains("-uitestCoachCancelled") {
            // A partial answer the user stopped. `.cancelled` was previously unreachable for capture.
            return state(.cancelled, "Looking at your squat sessions over the last three months,", nil,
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

extension CoachModel {
    /// ⚠️ FIXTURE ONLY (follow-up y, `-uitestCoachCopySetCard`). A seven-set copy with set 1 logged (pointer 1). An
    /// older continuation card for set 2 waits; the user then typed "continue" and Coach re-offered set 2. The newer
    /// card is attached through the SAME settle-time step production uses (`settleCopyTies`), which retires the older
    /// one — so the capture shows the real out-of-date line beside the real "Set 2 of 7" line. The ledger is built
    /// here rather than read from a source session; Confirm is never tapped, so the placeholder session id is inert.
    func seedCopySetCardScene() {
        let flat = "bench_press|angle=flat|equipment=barbell"
        func target(_ ex: String, _ key: String, _ kind: String, _ reps: Int, _ rir: Int?, _ kg: Double) -> CopyTarget {
            CopyTarget(exerciseID: ex, variationKey: key, setKind: kind, reps: reps, rir: rir, loadKg: kg,
                       resolvable: true, unresolvableReason: nil)
        }
        copyLedger = [
            target("bench_press", flat, "working", 5, 2, 60), target("bench_press", flat, "working", 5, 2, 60),
            target("bench_press", flat, "working", 5, 1, 60), target("dip", "dip", "warmup", 7, nil, 0),
            target("dip", "dip", "working", 8, 2, 0), target("dip", "dip", "working", 8, 1, 0),
            target("dip", "dip", "working", 6, 0, 0),
        ]
        copyPointer = 1
        let id = UUID()
        copyID = id
        let next = copyLedger[1]
        let args = LogSetArgs(sessionID: UUID().uuidString, exerciseID: next.exerciseID, variationKey: next.variationKey,
                              reps: next.reps, rir: next.rir, setKind: next.setKind, loadKg: next.loadKg)
        let summary = ConfirmedAgentWrite.summary(for: args, displayUnit: UserDefaultsDisplayUnitProvider().displayUnit)
        let tie = WriteProposal.CopyTie(copyID: id, index: 1)
        let older = WriteProposal(command: .logSet, payload: .logSet(args), summary: summary, copyTie: tie)
        let newer = WriteProposal(command: .logSet, payload: .logSet(args), summary: summary, copyTie: tie)
        thread.append(Exchange(id: UUID(), userText: "", answer: "Set 1 is logged. Here's set 2 — confirm below.",
                               rating: nil, proposals: [older]))
        let latest = Exchange(id: UUID(), userText: "continue", answer: "Here's set 2 again — confirm below.",
                              rating: nil, proposals: [newer])
        thread.append(latest)
        settleCopyTies(inExchange: latest.id)
        phase = .completed
    }
}
#endif
