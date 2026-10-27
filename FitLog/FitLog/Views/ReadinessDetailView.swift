import SwiftUI

/// The Readiness detail screen (v2 Phase 2 Stage 4), reached by tapping the Today
/// readiness card when access is granted. Shows the front triad + the "show more"
/// signals, each via the shared `ReadinessRow`, plus two clearly-labeled placeholder
/// slots for the FUTURE readiness score and LLM verdict (the "layers above" the raw
/// signals — see the layered principle in docs/features/healthkit.md).
///
/// READ-ONLY: consumes the `@Observable` manager's in-memory `signals`; persists nothing.
struct ReadinessDetailView: View {
    let health: HealthKitManager

    /// The Sleep row's ⓘ opens `SleepCountingExplanation` (operator-approved text, 2026-10-10).
    @State private var showSleepInfo = false

    /// Front triad, LOCKED order.
    private static let triad: [ReadinessSignal] = [.sleep, .hrv, .restingHeartRate]
    /// Show-more signals, in the documented order.
    private static let more: [ReadinessSignal] = [
        .respiratoryRate, .wristTemperature, .activeEnergy, .exerciseTime, .bloodOxygen, .steps
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Future layers ABOVE the raw signals (never replacing them).
                scorePlaceholder
                verdictPlaceholder

                section(title: "Readiness", signals: Self.triad)
                section(title: "More signals", signals: Self.more)
            }
            .padding()
            .padding(.bottom, 24)
        }
        .navigationTitle("Readiness")
        .navigationBarTitleDisplayMode(.inline)
        .task { await refresh() }
        .sheet(isPresented: $showSleepInfo) { SleepCountingExplanation() }
    }

    // MARK: - Placeholders (future layers)

    private var scorePlaceholder: some View {
        placeholderCard(
            title: "Readiness Score",
            message: "A single recovery score is coming later. For now, read the signals below."
        )
    }

    private var verdictPlaceholder: some View {
        placeholderCard(
            title: "Readiness Verdict",
            message: "A plain-language, pre-training read is coming later."
        )
    }

    /// A "coming later" slot — no fake number, no metric glyph that would imply a
    /// shipped feature (CLAUDE.md Icons rule). The neutral hourglass reads honestly
    /// as "coming later".
    private func placeholderCard(title: String, message: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "hourglass")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Spacer()
                Text("Coming later")
                    .font(.caption2)
                    .fontWeight(.semibold)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color(.tertiarySystemBackground))
                    .foregroundStyle(.secondary)
                    .clipShape(Capsule())
            }
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(14)
    }

    // MARK: - Signal sections

    @ViewBuilder
    private func section(title: String, signals: [ReadinessSignal]) -> some View {
        let states = signals.compactMap { signal in
            health.signals.first { $0.signal == signal }
        }
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .accessibilityIdentifier("readiness-section-\(title)")

            VStack(spacing: 10) {
                ForEach(states) { state in
                    if state.signal == .sleep {
                        ReadinessRow(
                            state: state,
                            deviation: health.deviations.first { $0.signal == state.signal },
                            onInfo: { showSleepInfo = true },
                            infoAccessibilityLabel: SleepCountingExplanation.title
                        )
                    } else {
                        ReadinessRow(state: state, deviation: health.deviations.first { $0.signal == state.signal })
                    }
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemBackground))
            .cornerRadius(14)
        }
    }

    // MARK: - Refresh

    private func refresh() async {
        guard health.isHealthDataAvailable, health.hasRequestedAuthorization else { return }
        await health.refresh()
    }
}

/// How FitLog counts sleep — the explanation behind the Readiness detail screen's Sleep ⓘ. The title and the three
/// paragraphs are the operator-approved text, VERBATIM (2026-10-10; `docs/decisions.md`, "Sleep counting: all asleep
/// time in a 6 PM-to-6 PM sleep day"); the rule they describe is LOCKED in `docs/features/healthkit.md`. A short,
/// dismissable sheet, in the app's existing short-sheet form (`RoutineNameSheet`: a NavigationStack, a toolbar
/// button, the `.medium` detent). Read-only.
private struct SleepCountingExplanation: View {
    @Environment(\.dismiss) private var dismiss

    static let title = "How FitLog counts sleep"
    static let paragraphs = [
        "FitLog adds up all the time Apple Health records as asleep — Core, Deep and REM — from 6 PM yesterday to 6 PM today. Awake time isn't counted.",
        "“Usual” is the middle value of your recent nights, counted the same way.",
        "Apple's Health app processes sleep in its own way, so its total can differ from FitLog's by a minute or two."
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(Self.title)
                        .font(.title3)
                        .fontWeight(.semibold)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(Self.paragraphs, id: \.self) { paragraph in
                        Text(paragraph)
                            .font(.body)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium])
    }
}
