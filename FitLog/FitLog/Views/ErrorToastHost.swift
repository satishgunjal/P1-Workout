import SwiftUI

/// Passive, non-blocking toast host for `ErrorReporter` (Phase 3, CRUD-UX gate). Hosted in a
/// UIWindow-level passthrough overlay (`ToastWindowManager`, Build 3) so it renders ABOVE presented
/// `.sheet`/`.fullScreenCover`s. A CRUD-save failure surfaces a brief bottom banner that
/// auto-dismisses; it NEVER intercepts touches (`allowsHitTesting(false)`) and is an overlay (no
/// layout shift). SELF-GATES on the lock: because the window sits above everything, the host itself
/// suppresses the toast while the Face ID lock screen OR the app-switcher privacy cover is up (that
/// gating used to live in ContentView's ZStack).
struct ErrorToastHost: View {
    let reporter: ErrorReporter
    let lock: AppLock

    @State private var shown: String? = nil
    @State private var dismissTask: Task<Void, Never>? = nil

    private static let visibleSeconds: Double = 3

    /// Suppress the toast over the lock screen / privacy cover (no CRUD happens behind them, but an
    /// async save could resolve during the grace window — never draw over those layers).
    private var suppressed: Bool { lock.isLocked || lock.showPrivacyCover }

    var body: some View {
        VStack {
            Spacer()
            if let shown, !suppressed {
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
