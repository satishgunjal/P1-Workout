import SwiftUI

/// The readiness card on Today (v2 Phase 2 Stage 3). Replaces the old "Connect
/// Apple Health" placeholder with the real front-triad card — **sleep last night,
/// HRV, resting heart rate** — driven by the `@Observable` `HealthKitManager`.
///
/// READ-ONLY: consumes the in-memory `SignalDisplayState`s from Stage 2 and writes
/// nothing itself (`TodayView` records what it shows in the daily readiness history). This card shows HEALTH signals (not set/load notation), so `SetFormatting`
/// deliberately does not apply here.
///
/// **Direction is PRESENTATION, not stored data.** The judgment-free `SignalDisplayState`
/// carries only value/baseline/state; the per-signal direction + formatting + row live in
/// `ReadinessPresentation.swift` (shared with `ReadinessDetailView`).
///
/// **The verdict (Phase 5.4 slice 2b, HK1 as amended, HK15)** heads the connected card — its icon, label and colour,
/// the reasons, any signs of strain (HK16) and the suggestion, or the learning / waiting line (`ReadinessSummaryView`,
/// `.card`) — with the three raw rows kept beneath it (HK2). It is the pure `ReadinessVerdictLogic.assess` of the
/// manager's signals, deviations and strain, as of their refresh. `TodayView` records the same assessment as the
/// day's `ReadinessDay` (the daily readiness history) — never a raw reading.
struct ReadinessCardView: View {
    let health: HealthKitManager
    /// The training load from FitLog's own sets (`TrainingLoadLogic.summary`), passed in by `TodayView`. It only fills
    /// the training context — it never changes the verdict (HK15).
    var trainingLoad: TrainingLoadSummary? = nil
    /// What tapping the card should do, resolved from the access state. The host
    /// (`TodayView`) owns the actual navigation/primer/Settings actions.
    let onTap: (ReadinessCardTapIntent) -> Void

    /// Front triad, in LOCKED order.
    private static let triadOrder: [ReadinessSignal] = [.sleep, .hrv, .restingHeartRate]

    /// The shared access state, derived once on the manager (also used by the Settings
    /// "Apple Health" card) — no duplicated query logic here.
    private var cardState: ReadinessAccessState { health.accessState }

    /// The triad display states, in LOCKED order, filtered from the manager's signals.
    private var triadStates: [SignalDisplayState] {
        Self.triadOrder.compactMap { signal in
            health.signals.first { $0.signal == signal }
        }
    }

    /// The verdict, from the same signals and deviations the rows show, as of their refresh.
    private var assessment: ReadinessAssessment {
        ReadinessVerdictLogic.assess(signals: health.signals, deviations: health.deviations, strain: health.strain,
                                     trends: health.trends, trainingLoad: trainingLoad, asOf: health.lastRefreshed ?? Date(), calendar: .current)
    }

    var body: some View {
        Button(action: handleTap) {
            VStack(alignment: .leading, spacing: 12) {
                header
                content
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemBackground))
            .cornerRadius(14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Readiness")
        // VoiceOver reads the verdict's label, reasons, suggestion and note (the card is one element).
        .accessibilityValue(cardState == .connected ? ReadinessSummaryView.spokenText(assessment) : "")
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            // The feature is real now (we read Health), so a heart glyph is honest
            // here — this is the sanctioned transition away from the Stage 1 neutral
            // hourglass, which existed only while the feature was a placeholder.
            Image(systemName: "heart.text.square")
                .font(.subheadline)
                .foregroundStyle(Color.accentColor)
            Text("Readiness")
                .font(.subheadline)
                .fontWeight(.semibold)
            Spacer()
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var showsChevron: Bool {
        switch cardState {
        case .unavailable, .loading: return false
        case .notConnected, .accessOff, .connected: return true
        }
    }

    // MARK: - Content per state

    @ViewBuilder
    private var content: some View {
        switch cardState {
        case .unavailable:
            Text("Apple Health isn't available on this device.")
                .font(.caption)
                .foregroundStyle(.secondary)

        case .notConnected:
            Text("Connect Apple Health to see how recovered you are before training.")
                .font(.caption)
                .foregroundStyle(.secondary)

        case .loading:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Reading Health…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case .accessOff:
            // Guide the user, do NOT silently bounce. Shared copy with the Settings card.
            Text(HealthCopy.accessOffGuidance)
                .font(.caption)
                .foregroundStyle(.secondary)

        case .connected:
            ReadinessSummaryView(assessment: assessment, style: .card)
            VStack(spacing: 8) {
                ForEach(triadStates) { state in
                    ReadinessRow(state: state, deviation: health.deviations.first { $0.signal == state.signal })
                }
            }
        }
    }

    // MARK: - Tap

    private func handleTap() {
        switch cardState {
        case .connected:
            // Access granted → open the Readiness detail screen (Stage 4). NO primer.
            onTap(.openDetail)
        case .notConnected:
            // First connect only → the primer. This is the ONLY path that opens it.
            onTap(.connect)
        case .accessOff:
            // Guidance line is already shown; route to iOS Settings, never the primer.
            onTap(.openSettings)
        case .unavailable, .loading:
            onTap(.none)
        }
    }
}

/// What a tap on the readiness card should do, resolved from its access state.
enum ReadinessCardTapIntent {
    case connect       // never asked → open the primer (first connect only)
    case openDetail    // granted → navigate to the Readiness detail screen
    case openSettings  // access off → deep-link to iOS Settings (not the primer)
    case none          // unavailable / still loading → do nothing
}
