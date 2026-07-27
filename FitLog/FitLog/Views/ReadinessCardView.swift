import SwiftUI

/// The readiness card on Today (v2 Phase 2 Stage 3). Replaces the old "Connect
/// Apple Health" placeholder with the real front-triad card — **sleep last night,
/// HRV, resting heart rate** — driven by the `@Observable` `HealthKitManager`.
///
/// READ-ONLY: consumes the in-memory `SignalDisplayState`s from Stage 2 and persists
/// nothing. This card shows HEALTH signals (not set/load notation), so `SetFormatting`
/// deliberately does not apply here.
///
/// **Direction is PRESENTATION, not stored data.** The judgment-free `SignalDisplayState`
/// carries only value/baseline/state; the per-signal direction + formatting + row live in
/// `ReadinessPresentation.swift` (shared with `ReadinessDetailView`).
struct ReadinessCardView: View {
    let health: HealthKitManager
    /// What tapping the card should do, resolved from the access state. The host
    /// (`TodayView`) owns the actual navigation/primer/Settings actions.
    let onTap: (ReadinessCardTapIntent) -> Void

    /// Front triad, in LOCKED order.
    private static let triadOrder: [ReadinessSignal] = [.sleep, .hrv, .restingHeartRate]

    private enum CardState {
        case unavailable    // device can't provide Health at all (e.g. some iPads)
        case notConnected   // never asked → Connect prompt
        case loading        // asked + available, first refresh not yet done
        case accessOff      // asked, but every triad signal is empty across history
        case connected      // show the triad
    }

    private var cardState: CardState {
        if !health.isHealthDataAvailable { return .unavailable }
        if !health.hasRequestedAuthorization { return .notConnected }
        if health.lastRefreshed == nil { return .loading }
        let triad = triadStates
        // iOS hides read-authorization status, so we can't ask "did the user deny?".
        // Practical heuristic (see docs/features/healthkit.md): if we've asked and,
        // after a refresh, EVERY triad signal is unavailable across the 60-day
        // lookback, treat it as no access and guide the user to Settings — rather
        // than showing three empty rows.
        if !triad.isEmpty, triad.allSatisfy({ $0.state == .signalUnavailable }) {
            return .accessOff
        }
        return .connected
    }

    /// The triad display states, in LOCKED order, filtered from the manager's signals.
    private var triadStates: [SignalDisplayState] {
        Self.triadOrder.compactMap { signal in
            health.signals.first { $0.signal == signal }
        }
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
            // Parked Stage 3 denied-state item: guide the user, do NOT silently bounce.
            Text("Health access is off. Turn it on in Settings > Privacy > Health > FitLog.")
                .font(.caption)
                .foregroundStyle(.secondary)

        case .connected:
            VStack(spacing: 8) {
                ForEach(triadStates) { state in
                    ReadinessRow(state: state)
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
