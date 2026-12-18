import SwiftUI

/// The full-screen Lock gate shown INSTEAD of the TabView while the app is locked (Phase 3,
/// Build 2b). Auto-prompts auth on appear; a failed/cancelled auth stays here (never falls
/// through into the app), and the Unlock button re-prompts. See `docs/features/app-lock.md`.
struct LockScreenView: View {
    let lock: AppLock
    @State private var authInFlight = false

    var body: some View {
        ZStack {
            Color(.systemBackground).ignoresSafeArea()
            VStack(spacing: 20) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.secondary)
                Text(AppLockCopy.lockedTitle)
                    .font(.title2)
                    .fontWeight(.semibold)
                    .multilineTextAlignment(.center)
                Text("Unlock with Face ID or your passcode.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button {
                    Task { await attempt() }
                } label: {
                    Label("Unlock", systemImage: "faceid")
                        .font(.headline)
                        .padding(.horizontal, 28)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .disabled(authInFlight)
                .padding(.top, 4)
            }
            .padding()
        }
        // Auto-prompt once when the Lock screen appears (cold launch or a re-lock).
        .task { await attempt() }
    }

    private func attempt() async {
        guard !authInFlight else { return }
        authInFlight = true
        await lock.unlock()
        authInFlight = false
    }
}
