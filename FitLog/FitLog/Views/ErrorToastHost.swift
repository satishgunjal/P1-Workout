import SwiftUI

/// Passive, non-blocking toast host for `ErrorReporter` (Phase 3, CRUD-UX gate). Rendered as the
/// top layer of `ContentView`'s root ZStack, above the TabView. A CRUD-save failure surfaces a brief
/// bottom banner that auto-dismisses; it NEVER intercepts touches (`allowsHitTesting(false)`) and is
/// an overlay (no layout shift). Not shown while the app is locked (no CRUD happens there).
struct ErrorToastHost: View {
    let reporter: ErrorReporter

    @State private var shown: String? = nil
    @State private var dismissTask: Task<Void, Never>? = nil

    private static let visibleSeconds: Double = 3

    var body: some View {
        VStack {
            Spacer()
            if let shown {
                Text(shown)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(Color.red.opacity(0.92)))
                    .shadow(radius: 6, y: 2)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 64)   // clear the tab bar
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .accessibilityLabel(shown)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)   // passive — never blocks the UI underneath
        .animation(.easeInOut(duration: 0.25), value: shown)
        .onChange(of: reporter.token) { _, _ in
            guard let message = reporter.message else { return }
            shown = message
            dismissTask?.cancel()
            dismissTask = Task {
                try? await Task.sleep(for: .seconds(Self.visibleSeconds))
                guard !Task.isCancelled else { return }
                shown = nil
                reporter.clear()
            }
        }
    }
}
