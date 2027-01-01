import SwiftUI

/// One SETTLED exchange: the question-and-answer pair plus its rating control, and the cards and lines its live turn left.
///
/// **Every settled exchange carries the control, not just the newest** (Build 3). The ratings worth
/// having are the negative ones, and a bad answer is usually several turns back by the time the user
/// notices it — a control on the latest answer only would collect mostly praise.
///
/// Drawn from the `exchange` VALUE. The model is used ONLY inside button actions: a body that read anything of it that
/// changes per streamed piece or per typed character (`answer`, `streamingDisplay`, `input`) would run every row of the
/// conversation again each time. Guard: `SpeedCoachUITests`, through the redraw probe.
struct CoachSettledRow: View {
    let exchange: CoachModel.Exchange
    let model: CoachModel

    var body: some View {
        let _ = RedrawProbe.count(.coachSettledRow)   // once per run of this body; counts only under its launch argument
        VStack(alignment: .leading, spacing: 10) {
            CoachExchangePair(question: exchange.userText, answer: exchange.answer, streaming: false)
            ratingControl
            // The memory-proposal card (L13/Build 9b): shown only when THIS live turn offered a fact.
            // Transient — it never returns on reopen (see CoachModel). After Remember it is replaced by a
            // brief "saved" line; No thanks removes it silently.
            if let fact = exchange.proposedMemory {
                proposalCard(fact: fact)
            } else if exchange.memoryConfirmed {
                savedNote
            }
            // The write-confirmation cards (write-tools Slice 1; N-per-turn since 3b-1c): shown only when THIS
            // live turn prepared confirmable writes. Transient (never return on reopen). ONE card per proposal,
            // each rendering its OWN state and its own Confirm/Cancel keyed by (exchange.id, proposal.id) — so
            // one card resolving never disturbs a sibling.
            ForEach(exchange.proposals) { proposal in
                switch proposal.state {
                case .pending:              confirmCard(proposal)
                case .confirmed(let verb):
                    // The one-card copy, the sets card, the two workout delete cards and the weigh-in delete card show
                    // their own line; others, the usual one.
                    confirmedNote(AgentWorkoutCopyScreen.confirmedLine(for: proposal)
                                  ?? AgentSetsCardWords.confirmedLine(for: proposal)
                                  ?? AgentWorkoutDeleteWords.confirmedLine(for: proposal)
                                  ?? AgentWeighInDeleteWords.confirmedLine(for: proposal)
                                  ?? AgentPastWorkoutWords.confirmedLine(verb: verb, dateLabel: proposal.finishedWorkoutDate,
                                                                         summary: proposal.summary))
                case .gone:                 setGoneNote
                case .rejected(let reason): rejectNote(reason)
                case .cancelled:
                    // Cancel keeps the card, dimmed, with its title and text, no buttons and its line.
                    CoachWriteCardCancelled(title: CoachCardTitle.title(for: proposal), summary: proposal.summary)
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

    // MARK: - The write cards and their lines

    /// "Log this set?" / "Update this set's RIR?" — the write the model prepared, summarised by SWIFT in the
    /// user's unit (the model does not author the confirm text), with Confirm / Cancel. The title is
    /// `CoachCardTitle.title(for:)` (one place, shared with the older-identical-card rule). Confirm re-resolves +
    /// writes DIRECTLY (no LLM round) and only then dismisses; Cancel writes nothing and keeps the card, cancelled
    /// (`CoachWriteCardCancelled`). Mirrors `proposalCard`. A destructive card (`CoachCardLook`) is red: the trash icon
    /// (`CoachWriteCardIcon`) and a red Confirm; its words, its Cancel and the button order are unchanged.
    private func confirmCard(_ proposal: WriteProposal) -> some View {
        let title = CoachCardTitle.title(for: proposal)
        let destructive = CoachCardLook.isDestructive(title: title)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                CoachWriteCardIcon(destructive: destructive)
                Text(title)
                    .font(.subheadline.weight(.semibold))
            }
            Text(proposal.summary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("coachWriteSummary")
            HStack(spacing: 12) {
                Button("Confirm") { model.confirmWrite(exchange.id, proposal.id) }
                    .buttonStyle(.borderedProminent)
                    .tint(destructive ? Color.red : nil)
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
    /// `AgentWorkoutCopyScreen.confirmedLine`, the sets card's `AgentSetsCardWords.confirmedLine`. Same footnote/secondary
    /// styling and checkmark for every card; the longer text wraps at the container width (no lineLimit).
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

    // MARK: - The memory card

    /// "Remember this?" — the fact the model offered, shown BEFORE the user confirms (it is going into
    /// every subsequent prompt), with Remember / No thanks. Remember writes durable memory with provenance
    /// `confirmedProposal` and only then dismisses; No thanks writes nothing. The wording is not editable
    /// here — decline and add it in Settings if it is off (Build 9a).
    private func proposalCard(fact: String) -> some View {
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

    // MARK: - The rating control

    /// Thumbs up / thumbs down under a settled answer. Two states per button and no third "neutral"
    /// option: an UNRATED exchange renders both buttons OFF, because nil is a distinct retention class
    /// under agent-layer LOCKED #4, not a middle value. Tapping the active one clears it (the logger's
    /// RIR toggle-to-clear idiom); the toggle itself lives in `CoachModel.rate`, not here.
    private var ratingControl: some View {
        HStack(spacing: 18) {
            rateButton(value: 1, symbol: "hand.thumbsup",
                       label: "Good answer", identifier: "coachRateUp")
            rateButton(value: -1, symbol: "hand.thumbsdown",
                       label: "Bad answer", identifier: "coachRateDown")
        }
        .padding(.leading, 2)
    }

    private func rateButton(value: Int, symbol: String, label: String, identifier: String) -> some View {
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
}
