import SwiftUI

/// The Coach surface (agent-layer component #10). Shell in Phase 5.2 Build 2a; **turn execution wired
/// in Build 2b**.
///
/// Presented as a full-screen cover from the fifth tab slot (L1). **Build 2b wired execution**: Send
/// drives a real turn through `AgentLoop.perform` (the sole consent-gated entry), text streams in, and
/// every state — idle / consent prompt / running / completed / degraded / failed / cancelled / consent
/// declined — is reachable in production. The `-uitestCoach…` launch arguments still script a provider
/// so screenshots and the gate never hit the live API.
///
/// Two controls total (L8/L16): CLOSE, and a single send/stop button. There is deliberately NO
/// new-conversation button, NO microphone (L18 — the keyboard's dictation key covers it), and NO
/// attachments (L19). Owner doc: docs/features/coach.md.
struct CoachView: View {
    @Environment(\.dismiss) private var dismiss
    /// OBSERVED, not owned (L17). `AppShellModel` retains this, so dismissing the cover does not
    /// cancel a running turn — `@State` here would destroy the model with the view.
    ///
    /// `@Bindable`, deliberately, NOT `@State`: the view needs a two-way binding (`$model.input`) into an
    /// `@Observable` object it does not own. `@State` would take ownership and tie the model's lifetime to
    /// the cover, which is exactly what L17 forbids.
    @Bindable private var model: CoachModel
    @FocusState private var inputFocused: Bool

    init(model: CoachModel) {
        _model = Bindable(model)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        if model.isAskingConsent {
                            consentPrompt
                        } else if model.showsEmptyState {
                            emptyState
                        } else {
                            conversation
                        }
                        // Scroll anchor: the thread grows downward, so the newest content is the
                        // thing to keep in view.
                        Color.clear.frame(height: 1).id(Self.bottomAnchor)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onAppear { scrollToBottom(proxy, animated: false) }
                    .onChange(of: model.thread.count) { scrollToBottom(proxy) }
                    .onChange(of: model.answer) { scrollToBottom(proxy) }
                    .onChange(of: model.phase) { scrollToBottom(proxy) }
                }

                inputRow
            }
            .navigationTitle("Coach")
            .navigationBarTitleDisplayMode(.inline)
            // Resign the keyboard when a turn STARTS. The model already empties `input` synchronously in
            // `startTurn` (it is the single source of truth; there is deliberately no view-local copy of
            // the text) — this only drops first responder so the on-screen keyboard does not sit over a
            // streaming answer.
            //
            // ⚠️ MECHANISM IS INFERRED, NOT MEASURED. The Build 7c investigation could NOT reproduce the
            // "typed text stays in the field after send" symptom in the simulator: tool-injected typing
            // goes through the hardware keyboard and clears correctly. The leading theory is that a real
            // device's on-screen-keyboard editing session re-asserts the typed text over the programmatic
            // clear, and resigning focus ends that session. Resigning focus is correct behaviour on its
            // own terms regardless — but if the device symptom persists after this, the investigation
            // reopens; do not treat the cause as established. See docs/decisions.md 2026-08-23.
            .onChange(of: model.phase) { _, newPhase in
                if newPhase == .running {
                    inputFocused = false
                } else if newPhase == .degraded && !model.input.isEmpty {
                    // The ONLY path that lands on .degraded with the question restored is a cap-BLOCKED
                    // send (`CoachModel.settle` .capReached puts `input` back BEFORE setting the phase, so
                    // it is already non-empty here). Re-focus so the user can edit and retry at once. A
                    // normal .degraded turn settles with an empty field and is not re-focused. This
                    // coupling is why settle's ordering (restore input, then set phase) must not be flipped.
                    // (A FAILED turn also restores its question — Slice 1 — but is deliberately NOT re-focused:
                    // the keyboard would cover the error line the user needs to read; send is one tap away.)
                    inputFocused = true
                }
            }
            .toolbar {
                // LEADING close only — nothing on the trailing side (L8: no new-conversation button).
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("Close")
                    .accessibilityIdentifier("coachCloseButton")
                }
            }
        }
        // Each time the cover appears: a cutoff set since the thread was loaded reloads it (decision 36).
        .onAppear { model.screenAppeared() }
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Ask about your training")
                    .font(.title3.weight(.semibold))
                Text("Coach reads your logged sessions, notes, and progress to answer in plain language.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 8)

            ForEach(CoachStarter.Group.allCases) { group in
                starterGroup(group)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
    }

    private func starterGroup(_ group: CoachStarter.Group) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(group.rawValue)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Text(group.caption)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            ForEach(model.starters(in: group)) { starter in
                starterChip(starter)
            }
        }
    }

    private func starterChip(_ starter: CoachStarter) -> some View {
        Button {
            model.tapStarter(starter)      // fills the input field with the starter's prompt
        } label: {
            Text(starter.prompt)
                .font(.subheadline)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("coachStarter-\(starter.id)")
    }

    // MARK: - The conversation thread (L8) + the in-flight turn

    private static let bottomAnchor = "coachThreadBottom"

    private func scrollToBottom(_ proxy: ScrollViewProxy, animated: Bool = true) {
        guard animated else { proxy.scrollTo(Self.bottomAnchor, anchor: .bottom); return }
        withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(Self.bottomAnchor, anchor: .bottom) }
    }

    /// The whole conversation: every settled exchange oldest-first, then the turn in flight. ONE
    /// permanent thread (L8) — no selection, no per-conversation header.
    ///
    /// The user can scroll back FURTHER than the model receives: the prompt carries the last 10
    /// exchanges (L10a) while this shows all of them. That asymmetry is deliberate — the window is a
    /// cost bound, not a reason to hide the user's own history from them.
    private var conversation: some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(model.thread) { exchange in
                settledExchange(exchange)
            }

            // The IN-FLIGHT turn. It renders through `exchangeView` DIRECTLY, with no rating control —
            // structurally, not by a flag. A `showsRating` boolean here would be one edit away from
            // putting a control under a half-streamed answer; the control lives only in
            // `settledExchange`, which takes an `Exchange`, and an in-flight turn is not one yet.
            // A normal turn shows its question (`pendingUserText`) above the stream; an auto-continuation
            // (Phase 5.3c) has none, so show its streaming answer whenever a turn is running.
            if model.pendingUserText != nil || model.phase == .running {
                // `streamingDisplay` strips any memory-proposal marker so its characters never leak while
                // streaming (Build 9b); the card itself appears only once the turn settles.
                exchangeView(question: model.pendingUserText ?? "",
                             answer: model.streamingDisplay, streaming: model.phase == .running)
            }

            if model.phase == .running {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Thinking…").font(.subheadline).foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("coachRunningIndicator")
            }

            if let reason = model.reason {
                Text(reason)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("coachReasonLine")
            }

            // The second plain line, AFTER the reason (Slice 1): the restored-question hint, or the copy-resume
            // line after a failed continuation. Same style — it continues the reason, it is not a new element.
            if let followUp = model.reasonFollowUp {
                Text(followUp)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("coachReasonFollowUpLine")
            }

            // The paused-copy resume (Slice 2, coach.md LOCKED #13). The model decides visibility and re-checks it on
            // tap, so a double tap starts one continuation.
            // "Copy paused." (Slice 3, D3) — DERIVED from state (copy active, idle, no card pending in the latest
            // exchange), so it survives a typed message. It comes AFTER the reason lines, so a failed continuation
            // still reads error first, then "Copy paused." (Slice 1, E5).
            if model.showsCopyPausedLine {
                Text(CoachModel.copyPausedLine)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("coachCopyPausedLine")
            }

            // The buttons under it: "Continue copy" when the next step can be taken (a copyable set, or the finish
            // step); "Skip this set" ALONE when the next set can't be copied (D9). The model decides each.
            if model.showsContinueCopyButton || model.showsSkipSetButton {
                HStack(spacing: 10) {
                    if model.showsContinueCopyButton {
                        Button("Continue copy") { model.continueCopyTapped() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .accessibilityIdentifier("coachContinueCopyButton")
                    }
                    if model.showsSkipSetButton {
                        Button("Skip this set") { model.skipSetTapped() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .accessibilityIdentifier("coachSkipSetButton")
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// One SETTLED exchange: the question-and-answer pair plus its rating control.
    ///
    /// **Every settled exchange carries the control, not just the newest** (Build 3). The ratings worth
    /// having are the negative ones, and a bad answer is usually several turns back by the time the user
    /// notices it — a control on the latest answer only would collect mostly praise.
    private func settledExchange(_ exchange: CoachModel.Exchange) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            exchangeView(question: exchange.userText, answer: exchange.answer, streaming: false)
            ratingControl(for: exchange)
            // The memory-proposal card (L13/Build 9b): shown only when THIS live turn offered a fact.
            // Transient — it never returns on reopen (see CoachModel). After Remember it is replaced by a
            // brief "saved" line; No thanks removes it silently.
            if let fact = exchange.proposedMemory {
                proposalCard(exchange, fact: fact)
            } else if exchange.memoryConfirmed {
                savedNote
            }
            // The write-confirmation cards (write-tools Slice 1; N-per-turn since 3b-1c): shown only when THIS
            // live turn prepared confirmable writes. Transient (never return on reopen). ONE card per proposal,
            // each rendering its OWN state and its own Confirm/Cancel keyed by (exchange.id, proposal.id) — so
            // one card resolving never disturbs a sibling.
            ForEach(exchange.proposals) { proposal in
                switch proposal.state {
                case .pending:              confirmCard(exchange, proposal: proposal)
                case .confirmed(let verb):
                    // A one-card copy shows its own line (`AgentWorkoutCopyScreen`); every other card, the usual one.
                    confirmedNote(AgentWorkoutCopyScreen.confirmedLine(for: proposal)
                                  ?? AgentPastWorkoutWords.confirmedLine(verb: verb, dateLabel: proposal.finishedWorkoutDate,
                                                                         summary: proposal.summary))
                case .gone:                 setGoneNote
                case .rejected(let reason): rejectNote(reason)
                }
            }
            // The Health data card (feature "coach-health-readiness"): only on an exchange whose live turn asked for the
            // Health consent. In memory only — it never returns on reopen. `Views/CoachHealthCard.swift`.
            if let healthCard = exchange.healthCard {
                CoachHealthCard(state: healthCard,
                                onNotNow: { model.declineHealthTapped(exchange.id) },
                                onAllow: { model.allowHealthTapped(exchange.id) })
            }
            // The re-read line (decisions 24–29): in memory only. `Views/CoachHealthRecheckLine.swift`.
            if let recheck = exchange.healthRecheck { CoachHealthRecheckLine(text: recheck.line) }
        }
    }

    /// The card title, keyed off the write kind — a log is an append ("Log this set?"), an existing-set RIR
    /// change reads as an update ("Update this set's RIR?").
    private func confirmTitle(_ command: WriteCommand) -> String {
        switch command {
        case .updateSetRIR: return "Update this set's RIR?"
        case .updateSet:    return "Update this set?"
        case .deleteSet:    return "Delete this set?"
        case .startSession: return "Start a workout?"
        case .finishSession: return "Finish this workout?"
        case .deleteSession: return "Discard this workout?"
        case .insertNote, .updateNoteText: return "Save this note?"
        case .deleteNote:   return "Clear this note?"
        case .logBodyweight: return "Log this weigh-in?"
        case .createRoutine: return "Create this routine?"
        case .renameRoutine: return "Rename this routine?"
        case .deleteRoutine: return "Delete this routine?"
        case .reorderRoutines: return "Reorder routines?"
        case .addRoutineEntry: return "Add this exercise?"
        case .removeRoutineEntry: return "Remove this exercise?"
        case .reorderRoutineEntries: return "Reorder entries?"
        case .createCustomExercise: return "Create this exercise?"
        case .renameCustomExercise: return "Rename this exercise?"
        case .setCustomExerciseDefaults: return "Update exercise defaults?"
        case .setCustomExerciseDimensions: return "Change these variations?"
        case .setCustomExerciseLoadKind: return "Change the load type?"
        case .deleteCustomExercise: return "Delete this exercise?"
        case .archiveCustomExercise: return "Archive this exercise?"
        case .unarchiveCustomExercise: return "Unarchive this exercise?"
        case .copyWorkout:  return "Copy this workout?"
        default:            return "Log this set?"
        }
    }

    /// "Log this set?" / "Update this set's RIR?" — the write the model prepared, summarised by SWIFT in the
    /// user's unit (the model does not author the confirm text), with Confirm / Cancel. Confirm re-resolves +
    /// writes DIRECTLY (no LLM round) and only then dismisses; Cancel writes nothing. Mirrors `proposalCard`.
    private func confirmCard(_ exchange: CoachModel.Exchange, proposal: WriteProposal) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "square.and.pencil")
                    .foregroundStyle(Color.accentColor)
                Text(confirmTitle(proposal.command))
                    .font(.subheadline.weight(.semibold))
            }
            Text(proposal.summary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("coachWriteSummary")
            // Follow-up (y): a card tied to the copy names its place — "Set N of M" — on its own line. Built in
            // CoachModel (unit-tested); absent on every untied card.
            if let setLine = model.copySetLine(for: proposal) {
                Text(setLine)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("coachWriteCopySetLine")
            }
            // Copy-target correction (follow-up c, continuation): a corrected copy set now renders SILENTLY —
            // a faithful copy is what should appear, and the internal "RIR corrected to none" plumbing should not
            // reach the user. `WriteProposal.correctionNote` is KEPT as a diagnostic/test surface but is no longer
            // rendered on the card.
            HStack(spacing: 12) {
                Button("Confirm") { model.confirmWrite(exchange.id, proposal.id) }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("coachWriteConfirm")
                Button("Cancel") { model.cancelWrite(exchange.id, proposal.id) }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("coachWriteCancel")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
        // Children carry the identifiers; the card container gets none (a container id propagates to and
        // shadows the buttons' ids — the Build 9b lesson).
    }

    /// The confirmed line shown in place of the confirm card after a successful write. The verb
    /// ("Logged"/"Updated"/"Deleted") matches what happened (Slice 3b-1b), and — follow-up (c), confirmed
    /// half — it now KEEPS the proposal's summary inline ("Logged — Dip: BW × 7 · warmup · RIR 0") so a
    /// scrolled-back transcript states WHAT was approved instead of a row of bare checkmarks. The join +
    /// duplicate-verb guard live in `CoachModel.confirmedLine` (one place, unit-tested); a one-card copy's line is
    /// `AgentWorkoutCopyScreen.confirmedLine`. Same footnote/secondary styling and checkmark for every card; the
    /// longer text wraps at the container width (no lineLimit).
    private func confirmedNote(_ line: String) -> some View {
        Label(line, systemImage: "checkmark.circle.fill")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("coachWriteLogged")
    }

    /// Shown in place of the confirm card when the target set was deleted between propose and tap (Slice
    /// 3b-1a). Nothing was written — a graceful dead-end, not an error toast.
    private var setGoneNote: some View {
        Label("That set no longer exists — nothing was changed.", systemImage: "questionmark.circle")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("coachWriteGone")
    }

    /// Shown in place of the confirm card when an edit could not be applied without a mode change (Slice
    /// 3b-1b cross-mode reject). Nothing was written; the reason is plain language from the write layer.
    private func rejectNote(_ reason: String) -> some View {
        Label(reason, systemImage: "exclamationmark.triangle")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("coachWriteRejected")
    }

    /// "Remember this?" — the fact the model offered, shown BEFORE the user confirms (it is going into
    /// every subsequent prompt), with Remember / No thanks. Remember writes durable memory with provenance
    /// `confirmedProposal` and only then dismisses; No thanks writes nothing. The wording is not editable
    /// here — decline and add it in Settings if it is off (Build 9a).
    private func proposalCard(_ exchange: CoachModel.Exchange, fact: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "brain")
                    .foregroundStyle(Color.accentColor)
                Text("Remember this?")
                    .font(.subheadline.weight(.semibold))
            }
            Text(fact)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("coachProposalFact")
            HStack(spacing: 12) {
                Button("Remember") { model.confirmProposal(exchange.id) }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("coachProposalRemember")
                Button("No thanks") { model.dismissProposal(exchange.id) }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("coachProposalDismiss")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
        // NOTE: no identifier on this CONTAINER. In SwiftUI an `.accessibilityIdentifier` on a container
        // PROPAGATES to its descendants, shadowing the buttons' own `coachProposalRemember`/`…Dismiss`
        // ids — which made the two buttons unfindable by identifier (measured, Build 9b). The children
        // carry the identifiers; the card needs none.
    }

    private var savedNote: some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            Text("Saved to Coach Memory").font(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("coachProposalSaved")
    }

    /// Thumbs up / thumbs down under a settled answer. Two states per button and no third "neutral"
    /// option: an UNRATED exchange renders both buttons OFF, because nil is a distinct retention class
    /// under agent-layer LOCKED #4, not a middle value. Tapping the active one clears it (the logger's
    /// RIR toggle-to-clear idiom); the toggle itself lives in `CoachModel.rate`, not here.
    private func ratingControl(for exchange: CoachModel.Exchange) -> some View {
        HStack(spacing: 18) {
            rateButton(exchange, value: 1, symbol: "hand.thumbsup",
                       label: "Good answer", identifier: "coachRateUp")
            rateButton(exchange, value: -1, symbol: "hand.thumbsdown",
                       label: "Bad answer", identifier: "coachRateDown")
        }
        .padding(.leading, 2)
    }

    private func rateButton(_ exchange: CoachModel.Exchange, value: Int, symbol: String,
                            label: String, identifier: String) -> some View {
        let isActive = exchange.rating == value
        return Button {
            model.rate(exchange.id, value)
        } label: {
            Image(systemName: isActive ? "\(symbol).fill" : symbol)
                .font(.footnote)
                .foregroundStyle(isActive ? Color.accentColor : Color.secondary.opacity(0.6))
                .frame(width: 28, height: 24)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        // The SELECTED trait is how the active state is exposed to assistive tech and to a UI test —
        // a filled glyph is a visual cue only.
        .accessibilityAddTraits(isActive ? [.isSelected] : [])
        .accessibilityIdentifier(identifier)
    }

    /// One question-and-answer pair. The answer is PLAIN while streaming and rendered markdown once
    /// settled — the Build J rule, so partial markdown never renders half-parsed. `MarkdownText` is
    /// reused verbatim.
    private func exchangeView(question: String, answer: String, streaming: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            // An auto-continuation turn (Phase 5.3c) has NO question — it was self-driven, not asked — so
            // the question bubble is shown only when there is one, never as an empty box.
            if !question.isEmpty {
                Text(question)
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
            }

            if !answer.isEmpty {
                if streaming {
                    Text(answer).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    MarkdownText(markdown: answer)
                }
            }
        }
    }

    // MARK: - Input row (L16)

    private var inputRow: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Ask about your training", text: $model.input, axis: .vertical)
                .lineLimit(1...5)
                .textFieldStyle(.plain)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 20))
                .focused($inputFocused)
                .accessibilityIdentifier("coachInputField")

            sendButton
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    /// The inline consent ask (L15 / component #7). Stating plainly what leaves the device; "Not now"
    /// records the decline and makes NO provider call.
    private var consentPrompt: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Send workout data to AI?")
                .font(.headline)
            Text(AgentConsentPrompt.sentence(for: AIProviderChoiceSource.live.provider))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Button("Not now") { model.declineConsent() }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("coachConsentDeclineButton")
                Button("Allow") { model.grantConsentAndSend() }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("coachConsentAllowButton")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 16)
    }

    private var sendButton: some View {
        // ONE control, three states — there is no separate Cancel (L16). The square STOPS the turn.
        Button { model.sendTapped() } label: {
            Image(systemName: model.sendButtonState == .stop ? "square.fill" : "arrow.up")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(model.sendButtonState == .disabled ? Color.secondary : Color.white)
                .frame(width: 34, height: 34)
                .background(
                    Circle().fill(model.sendButtonState == .disabled
                                  ? Color.secondary.opacity(0.22)
                                  : Color.accentColor))
        }
        .buttonStyle(.plain)
        .disabled(model.sendButtonState == .disabled)
        .accessibilityLabel(model.sendButtonState == .stop ? "Stop" : "Send")
        .accessibilityIdentifier("coachSendButton")
    }
}
