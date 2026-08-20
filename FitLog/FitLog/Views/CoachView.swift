import SwiftUI

/// The Coach surface (agent-layer component #10) — Phase 5.2 Build 2a, THE SHELL ONLY.
///
/// Presented as a full-screen cover from the fifth tab slot (L1). **It does not run a turn in this
/// build**: no provider call, no tool call, no consent prompt, no `AgentTurn`. Every non-idle state is
/// reachable only through a `-uitestCoach…` launch argument, for screenshots. Build 2b wires execution.
///
/// Two controls total (L8/L16): CLOSE, and a single send/stop button. There is deliberately NO
/// new-conversation button, NO microphone (L18 — the keyboard's dictation key covers it), and NO
/// attachments (L19). Owner doc: docs/features/coach.md.
struct CoachView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: CoachModel
    @FocusState private var inputFocused: Bool

    init(model: CoachModel? = nil) {
        _model = State(initialValue: model ?? CoachModel.forLaunchEnvironment())
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    if model.showsEmptyState {
                        emptyState
                    } else {
                        answerArea
                    }
                }
                .scrollDismissesKeyboard(.interactively)

                inputRow
            }
            .navigationTitle("Coach")
            .navigationBarTitleDisplayMode(.inline)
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
            .alert("Not yet", isPresented: $model.showActNotice) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(CoachStarters.actNotice)
            }
        }
    }

    // MARK: - Empty state (L15)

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
                if let badge = group.badge {
                    Text(badge)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.18), in: Capsule())
                        .foregroundStyle(.secondary)
                }
            }

            ForEach(CoachStarters.starters(in: group)) { starter in
                starterChip(starter)
            }
        }
    }

    private func starterChip(_ starter: CoachStarter) -> some View {
        Button {
            model.tapStarter(starter)      // the enabled check lives in the MODEL, not here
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
        // Dimming is a HINT. The inertness itself is enforced in `CoachModel.tapStarter`, so the button
        // stays tappable and explains rather than silently doing nothing.
        .foregroundStyle(starter.isEnabled ? Color.primary : Color.secondary)
        .opacity(starter.isEnabled ? 1 : 0.5)
        .accessibilityIdentifier("coachStarter-\(starter.id)")
    }

    // MARK: - Answer area (states)

    private var answerArea: some View {
        VStack(alignment: .leading, spacing: 14) {
            if model.phase == .running {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Thinking…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("coachRunningIndicator")
            }

            if !model.answer.isEmpty {
                // Plain WHILE STREAMING, rendered markdown once the turn SETTLES — the Build J rule, so
                // partial markdown never renders half-parsed. Reuses `MarkdownText` verbatim.
                if model.phase == .running {
                    Text(model.answer)
                        .font(.subheadline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    MarkdownText(markdown: model.answer)
                }
            }

            if let reason = model.reason {
                Text(reason)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("coachReasonLine")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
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

    private var sendButton: some View {
        // ONE control, three states — there is no separate Cancel (L16). Nothing SENDS in this build.
        Button { } label: {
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
