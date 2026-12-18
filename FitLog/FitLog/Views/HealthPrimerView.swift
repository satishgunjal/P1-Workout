import SwiftUI

/// The pre-permission primer for Apple Health. We show OUR explanation of why we
/// ask FIRST, then Continue triggers the system Health permission sheet — never
/// the system sheet cold. Presented as a sheet from the Today readiness card.
///
/// Stage 1: the primer + authorization flow only (no readings are shown yet).
/// Backing out (Cancel / Not Now) returns to Today cleanly with nothing changed.
struct HealthPrimerView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var isRequesting = false
    @State private var showUnavailableAlert = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()

                // Apple Health connection glyph. This screen's sole purpose IS to
                // connect Health, so a heart glyph is honest here (unlike the
                // coming-soon Today card, which stays neutral per the Icons rule).
                Image(systemName: "heart.text.square")
                    .font(.system(size: 56))
                    .foregroundStyle(Color.accentColor)

                Text("Connect Apple Health")
                    .font(.title2)
                    .fontWeight(.bold)
                    .multilineTextAlignment(.center)

                Text("\(AppName.full) reads your sleep, HRV, and heart rate to show how recovered you are before training. It only reads this. It keeps a short daily readiness summary on your iPhone — not your full Health data.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)

                Spacer()

                VStack(spacing: 12) {
                    Button {
                        Task { await requestAndDismiss() }
                    } label: {
                        Text("Continue")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(isRequesting)
                    .accessibilityLabel("Continue")

                    Button("Not Now") { dismiss() }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .disabled(isRequesting)
                        .accessibilityLabel("Not Now")
                }
            }
            .padding()
            .padding(.bottom, 8)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .disabled(isRequesting)
                }
            }
            .alert("Health Unavailable", isPresented: $showUnavailableAlert) {
                Button("OK", role: .cancel) { dismiss() }
            } message: {
                Text("This device can't provide Apple Health data.")
            }
        }
    }

    /// Trigger the system Health permission sheet, then return to Today.
    /// A deny is not surfaced here (iOS hides read grants); it's handled at read
    /// time in Stage 2 by simply having no data — never fabricated values.
    private func requestAndDismiss() async {
        isRequesting = true
        defer { isRequesting = false }
        do {
            try await HealthKitManager.shared.requestAuthorization()
            dismiss()
        } catch HealthKitManager.HealthKitError.notAvailable {
            showUnavailableAlert = true
        } catch {
            // Any other authorization error: fail closed and return to Today
            // cleanly. The failed request stored nothing, so there is no partial state to undo.
            dismiss()
        }
    }
}
