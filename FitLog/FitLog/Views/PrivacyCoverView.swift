import SwiftUI

/// App-switcher privacy cover (Phase 3, Build 2b) — DISTINCT from the lock. Shown the instant
/// the app is non-active (background/inactive) so the app-switcher snapshot leaks nothing, even
/// during the 60s grace window when the return will NOT re-lock. Removed on return to active.
///
/// Opaque (not merely blurred) so nothing of the underlying content shows through in the
/// snapshot. See `docs/features/app-lock.md`.
struct PrivacyCoverView: View {
    var body: some View {
        ZStack {
            Color(.systemBackground).ignoresSafeArea()
            Image(systemName: "lock.fill")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
        }
        .accessibilityHidden(true)
    }
}
