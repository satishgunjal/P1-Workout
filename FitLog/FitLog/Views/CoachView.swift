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
///
/// The parts that change while the user reads or types are view types of their own, so that a streamed piece or a typed
/// character runs no settled row's code: `CoachSettledList` / `CoachSettledRow`, `CoachTurnInFlight`, `CoachInputRow`.
/// This body must read neither `answer` nor, in a conversation, `input`.
struct CoachView: View {
    @Environment(\.dismiss) private var dismiss
    /// OBSERVED, not owned (L17). `AppShellModel` retains this, so dismissing the cover does not
    /// cancel a running turn — `@State` here would destroy the model with the view.
    ///
    /// `@Bindable`, deliberately, NOT `@State`: the input row needs a two-way binding (`$model.input`) into an
    /// `@Observable` object no view here owns. `@State` would take ownership and tie the model's lifetime to
    /// the cover, which is exactly what L17 forbids.
    @Bindable private var model: CoachModel
    @FocusState private var inputFocused: Bool
    /// Whether the list keeps the newest text in view (the follow rule). View state, so each opening of Coach follows.
    @State private var follow = CoachScrollFollow()
    /// Which settled exchanges are built. View state, so each opening of Coach starts with the newest 20 again.
    @State private var window = CoachThreadWindow()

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
                        } else if model.thread.isEmpty && model.showsEmptyState {
                            // The thread first: `showsEmptyState` reads `input`, so asked in a conversation it would
                            // run this body for every typed character. Same result — it needs an empty thread anyway.
                            emptyState
                        } else {
                            conversation(onAnswerGrew: { scrollToEnd(proxy, animated: false) })
                        }
                        // Scroll anchor: the thread grows downward, so the newest content is the
                        // thing to keep in view.
                        Color.clear.frame(height: 1).id(Self.bottomAnchor)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .modifier(CoachScrollReports(
                        byUser: { distance in tellFollow { $0.userScrolled(distanceFromEnd: distance) } },
                        byApp: { distance in tellFollow { $0.appScrolled(distanceFromEnd: distance) } }))
                    .modifier(CoachEarlierExchanges(onMove: { distance in tellWindow(distanceFromTop: distance) }))
                    .onAppear {
                        // At once, so that Coach does not open at its oldest exchange, and again after the layout.
                        moveToEnd(proxy, animated: false)
                        scrollToEnd(proxy, animated: false)
                    }
                    .onChange(of: model.thread.count) { scrollToEnd(proxy, animated: true) }
                    .onChange(of: model.phase) { scrollToEnd(proxy, animated: true) }
                }

                CoachInputRow(model: model, focus: $inputFocused,
                              onSend: { tellFollow { $0.userSentQuestion() } })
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
            .onChange(of: model.phase) { oldPhase, newPhase in
                // An EMPTY STOP keeps the keyboard down. One that started and settled between two renders never
                // showed `.running` here, so the start's resign is done on its settle instead. A user's STOP
                // (`.cancelled`) resigns too and never focuses the field, even with its question put back.
                if newPhase == .running || newPhase == .cancelled
                    || (newPhase == .degraded && model.settledAsEmptyStop && oldPhase != .running) {
                    inputFocused = false
                } else if newPhase == .degraded && !model.input.isEmpty && !model.settledAsEmptyStop {
                    // A cap-BLOCKED send (`CoachModel.settle` .capReached puts `input` back BEFORE setting the
                    // phase, so it is already non-empty here). Re-focus so the user can edit and retry at once.
                    // A .degraded turn with something to show settles with an empty field and is not re-focused;
                    // an EMPTY STOP also puts its question back but keeps the keyboard down (`settledAsEmptyStop`).
                    // This coupling is why settle's ordering (restore input, then set phase) must not be flipped.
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
        .redrawProbeElement()   // UI tests only (`-uitestRedrawProbe`); otherwise the screen unchanged
        // Each time the cover appears: a cutoff set since the thread was loaded reloads it (decision 36).
        // Only then the first built exchange is fixed: the reload may have left a shorter thread. Asked here and not in
        // `init`, which runs inside the shell's body and would make the shell observe the thread.
        .onAppear {
            model.screenAppeared()
            window.opened(count: model.thread.count)
        }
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

    // MARK: - Following the newest text (`CoachScrollFollow`)

    private static let bottomAnchor = "coachThreadBottom"

    /// One event for the follow rule. The state is written only when the answer really changes, so scrolling does not run
    /// this body at every frame.
    private func tellFollow(_ event: (inout CoachScrollFollow) -> Void) {
        var next = follow
        event(&next)
        if next != follow { follow = next }
    }

    /// Brings the list to its end while Coach follows — AFTER the layout of the change that asks for it. The observers
    /// fire inside the update that brings the new content, before the list has laid it out, so a move made right there
    /// could end one piece behind; the task runs once that update is done.
    private func scrollToEnd(_ proxy: ScrollViewProxy, animated: Bool) {
        guard follow.follows else { return }
        Task { @MainActor in moveToEnd(proxy, animated: animated) }
    }

    /// The move itself; nothing moves while Coach does not follow — asked again here, since the user may have scrolled
    /// away in between.
    private func moveToEnd(_ proxy: ScrollViewProxy, animated: Bool) {
        guard follow.follows else { return }
        guard animated else { proxy.scrollTo(Self.bottomAnchor, anchor: .bottom); return }
        withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(Self.bottomAnchor, anchor: .bottom) }
    }

    // MARK: - Earlier exchanges (`CoachThreadWindow`)

    /// One move of the list for the window rule; returns whether earlier exchanges are added for it. Written only when the
    /// window really changes, like `tellFollow`.
    private func tellWindow(distanceFromTop: CGFloat) -> Bool {
        var next = window
        let added = next.listMoved(distanceFromTop: distanceFromTop)
        if next != window { window = next }
        return added
    }

    // MARK: - The conversation thread (L8) + the in-flight turn

    /// The conversation: the built settled exchanges oldest-first, then the turn in flight. ONE
    /// permanent thread (L8) — no selection, no per-conversation header. A plain stack, never a lazy one; its two parts
    /// have no stack of their own, so its spacing holds between all their rows.
    ///
    /// The user can scroll back FURTHER than the model receives: the prompt carries the last 10
    /// exchanges (L10a), while this opens with the newest 20 and adds the earlier ones, 20 at a time, as the user
    /// arrives at the top — back to the first. That asymmetry is deliberate — the prompt's window is a
    /// cost bound, not a reason to hide the user's own history from them.
    private func conversation(onAnswerGrew: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            CoachSettledList(model: model, window: window)
            CoachTurnInFlight(model: model, onAnswerGrew: onAnswerGrew)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - The consent prompt

    /// The inline consent ask (L15 / component #7). Stating plainly what leaves the device; "Not now"
    /// records the decline and makes NO provider call. Allow SENDS the waiting question, so it is a send for the follow
    /// rule too.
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
                Button("Allow") {
                    tellFollow { $0.userSentQuestion() }
                    model.grantConsentAndSend()
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("coachConsentAllowButton")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 16)
    }
}
