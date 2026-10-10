import SwiftUI

// MARK: - Readiness PRESENTATION layer
//
// Direction meaning, formatting, and the shared signal row live HERE (the view
// layer) — NOT in `Readiness.swift`, which stays a judgment-free data layer.
// Both `ReadinessCardView` (Today) and `ReadinessDetailView` use this so the card
// and detail render each signal identically.
//
// READ-ONLY: consumes in-memory `SignalDisplayState`s; persists nothing.

/// Copy shared across the readiness entry points (Today card + Settings card) so both
/// say the same thing.
enum HealthCopy {
    /// Shown when Health access appears off. Names the real toggle path so the user can
    /// fix it. Used verbatim by BOTH the Today readiness card and the Settings card.
    static let accessOffGuidance =
        "Health access is off. Turn it on in Settings > Privacy & Security > Health > FitLog."
}

/// Whether a higher or lower value is "better" for readiness — or neither.
/// `contextual` = more/less is not inherently good or bad (Option A: show the
/// value and the direction, but pass NO good/bad judgment via colour).
enum ReadinessDirection {
    case higherBetter
    case lowerBetter
    case contextual
}

extension ReadinessSignal {
    /// PRESENTATION direction. Sleep/HRV/blood-oxygen: higher is better. Resting HR /
    /// respiratory rate: lower is better. Load (active energy, exercise time) and
    /// activity (steps): contextual — shown with a neutral arrow, never green/orange.
    /// Wrist temperature is handled as an absolute (see `isAbsoluteOnly`), so its
    /// direction is not used.
    var direction: ReadinessDirection {
        switch self {
        case .sleep, .hrv, .bloodOxygen:
            return .higherBetter
        case .restingHeartRate, .respiratoryRate:
            return .lowerBetter
        case .activeEnergy, .exerciseTime, .steps, .wristTemperature:
            return .contextual
        }
    }

    /// Time-based signals rendered as "Xh Ym" via the shared duration formatter
    /// (their `unit` string is not appended — the formatted value carries h/m).
    var isDurationSignal: Bool {
        self == .sleep || self == .exerciseTime
    }

    /// Wrist temperature is shown as an ABSOLUTE reading with a clear label and NO
    /// computed baseline/arrow — HealthKit exposes only the absolute sleeping wrist
    /// temperature (°C), not Apple Health's own deviation, so we do not layer a second
    /// 60-day median on top (avoids double-baselining). See docs/features/healthkit.md.
    var isAbsoluteOnly: Bool {
        self == .wristTemperature
    }
}

/// Shared, consistent formatting for readiness values (card + detail).
enum ReadinessFormat {
    private static let grouping: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f
    }()

    /// Whole hours + whole minutes, rounded to the NEAREST minute: "7h 50m".
    /// Omits an empty part ("8h", "45m"). Used for sleep AND any future/other
    /// time-based signal (the ONE shared duration formatter).
    static func duration(minutes: Double) -> String {
        let total = Int(minutes.rounded())
        let h = total / 60
        let m = total % 60
        if h > 0 && m > 0 { return "\(h)h \(m)m" }
        if h > 0 { return "\(h)h" }
        return "\(m)m"
    }

    static func duration(hours: Double) -> String {
        duration(minutes: hours * 60)
    }

    /// The formatted current/baseline value for a signal (value carries its own unit
    /// where a plain unit doesn't read well: duration → h/m, %, °C).
    static func text(for signal: ReadinessSignal, value: Double) -> String {
        switch signal {
        case .sleep:
            return duration(hours: value)
        case .exerciseTime:
            return duration(minutes: value)
        case .hrv, .restingHeartRate, .respiratoryRate:
            return "\(Int(value.rounded())) \(signal.unit)"
        case .bloodOxygen:
            return "\(Int(value.rounded()))\(signal.unit)"          // "98%"
        case .wristTemperature:
            return String(format: "%.1f%@", value, signal.unit)     // "34.8°C"
        case .activeEnergy, .steps:
            let n = grouping.string(from: NSNumber(value: Int(value.rounded()))) ?? "\(Int(value.rounded()))"
            return "\(n) \(signal.unit)"
        }
    }
}

/// One signal row, rendered per its Stage-2 `state`. Direction (arrow + tint) is
/// computed here from the per-signal `direction`. Shared by card and detail.
struct ReadinessRow: View {
    let state: SignalDisplayState
    /// An optional ⓘ beside the label (the Readiness detail screen's Sleep row, 2026-10-10). nil everywhere else —
    /// the Today card passes nothing, so its rows are unchanged.
    var onInfo: (() -> Void)? = nil
    var infoAccessibilityLabel: String = ""

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(state.signal.displayName)
                .font(.subheadline)
            if let onInfo {
                infoButton(onInfo)
            }
            Spacer()
            trailing
        }
        // With an ⓘ the row's parts stay separate, so the button remains its own accessible, tappable element;
        // without one (every Today row) the row reads as ONE element, as before.
        .accessibilityElement(children: onInfo == nil ? .combine : .contain)
    }

    /// The ⓘ: a 44 × 44 pt tap target whose layout footprint stays glyph-sized (the negative padding), so the row
    /// keeps the same height as its neighbours.
    private func infoButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "info.circle")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -14)
        .padding(.horizontal, -12)
        .accessibilityLabel(infoAccessibilityLabel)
        .accessibilityIdentifier("readinessInfoButton-\(state.signal.id)")
    }

    @ViewBuilder
    private var trailing: some View {
        // Wrist temperature: absolute reading, clearly labeled, no usual/arrow.
        if state.signal.isAbsoluteOnly, let value = state.value,
           state.state == .valueWithBaseline || state.state == .valueNoBaseline {
            HStack(spacing: 6) {
                Text(ReadinessFormat.text(for: state.signal, value: value))
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Text("(sleeping)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else {
            switch state.state {
            case .valueWithBaseline:
                HStack(spacing: 6) {
                    Text(valueText)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                    if let baseline = state.baseline {
                        Text("· usual \(ReadinessFormat.text(for: state.signal, value: baseline))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        directionIndicator(value: state.value ?? 0, baseline: baseline)
                    }
                }

            case .valueNoBaseline:
                // Value only, no arrow (not enough history for a comparison).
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
    }

    private var valueText: String {
        guard let value = state.value else { return "—" }
        return ReadinessFormat.text(for: state.signal, value: value)
    }

    /// Arrow (direction vs. usual) with a subtle tint. Honest: the arrow always
    /// reflects up/down vs. usual; only the colour cue encodes good/bad, and ONLY for
    /// signals with a good/bad direction. Contextual signals (load, steps) get a
    /// NEUTRAL tint — showing the change without judging it (Option A).
    @ViewBuilder
    private func directionIndicator(value: Double, baseline: Double) -> some View {
        if value == baseline {
            EmptyView()
        } else {
            let isUp = value > baseline
            Image(systemName: isUp ? "arrow.up" : "arrow.down")
                .font(.caption2)
                .fontWeight(.semibold)
                .foregroundStyle(tint(isUp: isUp))
                .accessibilityLabel(isUp ? "above usual" : "below usual")
        }
    }

    private func tint(isUp: Bool) -> Color {
        switch state.signal.direction {
        case .contextual:
            return .secondary
        case .higherBetter:
            return isUp ? .green : .orange
        case .lowerBetter:
            return isUp ? .orange : .green
        }
    }
}
