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
/// carries only value/baseline/state; whether higher or lower is "better" is decided
/// HERE, per signal (sleep & HRV: higher is better; resting HR: lower is better).
struct ReadinessCardView: View {
    let health: HealthKitManager
    /// Opens the permission primer (the existing entry point).
    let onConnect: () -> Void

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
            // TODO(Stage 4): present the dedicated Readiness detail screen here.
            // Until it exists, the tap routes to the existing entry point (the primer),
            // as sanctioned for Stage 3.
            onConnect()
        case .notConnected, .accessOff:
            onConnect()
        case .unavailable, .loading:
            break
        }
    }
}

/// One triad row, rendered per its Stage-2 state. Direction (arrow + subtle cue) is
/// computed here from the per-signal higher/lower-is-better meaning.
private struct ReadinessRow: View {
    let state: SignalDisplayState

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(state.signal.displayName)
                .font(.subheadline)
            Spacer()
            trailing
        }
    }

    @ViewBuilder
    private var trailing: some View {
        switch state.state {
        case .valueWithBaseline:
            HStack(spacing: 6) {
                Text(valueText)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                if let baseline = state.baseline {
                    Text("· usual \(numberText(baseline))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    directionIndicator(value: state.value ?? 0, baseline: baseline)
                }
            }

        case .valueNoBaseline:
            // Value + unit only, no arrow (not enough history for a comparison).
            Text(valueText)
                .font(.subheadline)
                .fontWeight(.semibold)

        case .noReadingLastNight:
            Text("— no reading last night")
                .font(.caption)
                .foregroundStyle(.secondary)

        case .signalUnavailable:
            Text(state.signal.unavailableCopy)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var valueText: String {
        guard let value = state.value else { return "—" }
        return "\(numberText(value)) \(state.unit)"
    }

    /// Sleep shows one decimal (hours); HRV / resting HR are integers.
    private func numberText(_ value: Double) -> String {
        switch state.signal {
        case .sleep: return String(format: "%.1f", value)
        default:     return String(format: "%.0f", value)
        }
    }

    /// Arrow (direction of deviation from usual) with a subtle favorable/unfavorable
    /// tint. Honest: the arrow always reflects up/down vs. usual; only a subtle color
    /// cue encodes whether that direction is good for this signal.
    @ViewBuilder
    private func directionIndicator(value: Double, baseline: Double) -> some View {
        if value == baseline {
            EmptyView()
        } else {
            let isUp = value > baseline
            let favorable = isUp == higherIsBetter
            Image(systemName: isUp ? "arrow.up" : "arrow.down")
                .font(.caption2)
                .fontWeight(.semibold)
                .foregroundStyle(favorable ? Color.green : Color.orange)
                .accessibilityLabel(isUp ? "above usual" : "below usual")
        }
    }

    /// Per-signal direction meaning (PRESENTATION). Sleep & HRV: higher is better.
    /// Resting heart rate: lower is better.
    private var higherIsBetter: Bool {
        switch state.signal {
        case .sleep, .hrv: return true
        case .restingHeartRate: return false
        default: return true
        }
    }
}
