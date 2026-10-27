import SwiftUI

// MARK: - Readiness PRESENTATION layer
//
// The arrow tint, formatting, and the shared signal row live HERE (the view layer).
// The tint has no polarity table of its own: it reads the logic layer's
// `ReadinessSignal.polarity` and `SignalDeviation` (`ReadinessArrowTint`). Both
// `ReadinessCardView` (Today) and `ReadinessDetailView` use this so the card and
// detail render each signal identically.
//
// READ-ONLY: consumes in-memory `SignalDisplayState`s and `SignalDeviation`s; persists nothing.

/// Copy shared across the readiness entry points (Today card + Settings card) so both
/// say the same thing.
enum HealthCopy {
    /// Shown when Health access appears off. Names the real toggle path so the user can
    /// fix it. Used verbatim by BOTH the Today readiness card and the Settings card.
    static let accessOffGuidance =
        "Health access is off. Turn it on in Settings > Privacy & Security > Health > FitLog."
}

/// The tint of a row's arrow, a PURE function of the logic layer's polarity and deviation — the view keeps no
/// polarity table of its own. Tinted ONLY when the reading is MEASURED and lies beyond the single-day band
/// (`ReadinessLogic.singleDayDeviationBand`, 1.0 robust SD); within the band, or for a signal whose polarity is
/// either way or contextual, the arrow stays neutral grey.
enum ReadinessArrowTint: Equatable {
    /// Grey: no judgment.
    case neutral
    /// Beyond the band, the better way (green).
    case better
    /// Beyond the band, the worse way (orange).
    case worse

    static func of(_ deviation: SignalDeviation) -> ReadinessArrowTint {
        guard deviation.status == .measured, let distance = deviation.distance,
              abs(distance) > ReadinessLogic.singleDayDeviationBand else {
            return .neutral
        }
        switch deviation.polarity {
        case .lowerIsWorse:            return distance < 0 ? .worse : .better
        case .higherIsWorse:           return distance > 0 ? .worse : .better
        case .eitherWay, .contextual:  return .neutral
        }
    }

    var color: Color {
        switch self {
        case .neutral: return .secondary
        case .better:  return .green
        case .worse:   return .orange
        }
    }
}

extension ReadinessSignal {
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

/// One signal row, rendered per its Stage-2 `state`. The arrow's direction is the reading against "usual"; its
/// tint is `ReadinessArrowTint.of(deviation)`. Shared by card and detail.
struct ReadinessRow: View {
    let state: SignalDisplayState
    /// The signal's deviation from usual, built by the logic layer on `state` (`HealthKitManager.deviations`).
    /// nil → a neutral arrow.
    let deviation: SignalDeviation?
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
                Text(state.unavailableCopy)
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
    /// reflects up/down vs. usual; only the colour cue encodes good/bad, and ONLY beyond
    /// the single-day band for a signal with a worse way (`ReadinessArrowTint`). Either-way
    /// and contextual signals stay NEUTRAL — showing the change without judging it (Option A).
    @ViewBuilder
    private func directionIndicator(value: Double, baseline: Double) -> some View {
        if value == baseline {
            EmptyView()
        } else {
            let isUp = value > baseline
            Image(systemName: isUp ? "arrow.up" : "arrow.down")
                .font(.caption2)
                .fontWeight(.semibold)
                .foregroundStyle(deviation.map { ReadinessArrowTint.of($0) }?.color ?? ReadinessArrowTint.neutral.color)
                .accessibilityLabel(isUp ? "above usual" : "below usual")
        }
    }
}
