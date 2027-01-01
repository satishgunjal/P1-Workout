import SwiftUI

/// One failure message: a red rounded rectangle with the text, on as many lines as it needs, and a ✕. The whole rectangle
/// is ONE button — a tap anywhere on it closes this message — and one accessibility element; the ✕ is a picture only.
struct FailureMessageRow: View {
    let text: String
    let onClose: () -> Void

    var body: some View {
        Button(action: onClose) {
            HStack(spacing: 12) {
                Text(text)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)   // wraps, never truncated
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "xmark")
                    .accessibilityHidden(true)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.red.opacity(0.92)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(text)
        .accessibilityHint("Double-tap to dismiss.")
        .accessibilityIdentifier("failureMessage")
    }
}
