import SwiftUI

/// The input row (L16): the field and the single send/stop button. ONLY this view's body reads `input` and
/// `sendButtonState`, so a typed character runs this body and nothing of the conversation above it.
///
/// The model is observed, not owned (L17) — `@Bindable` for the field's two-way binding. The focus state belongs to
/// `CoachView`, whose phase handler sets it; it is handed in as a binding.
struct CoachInputRow: View {
    @Bindable var model: CoachModel
    let focus: FocusState<Bool>.Binding
    /// The user is sending a question: called BEFORE the model is told, and never for the stop.
    let onSend: () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Ask about your training", text: $model.input, axis: .vertical)
                .lineLimit(1...5)
                .textFieldStyle(.plain)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 20))
                .focused(focus)
                .accessibilityIdentifier("coachInputField")

            sendButton
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var sendButton: some View {
        // ONE control, three states — there is no separate Cancel (L16). The square STOPS the turn.
        Button {
            if model.sendButtonState == .send { onSend() }
            model.sendTapped()
        } label: {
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
