import SwiftUI

// MARK: - Readiness PRESENTATION layer
//
// The arrow tint, formatting, the shared signal row and the verdict's headline (`ReadinessSummaryView`, with each
// verdict's icon and colour) live HERE (the view layer).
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
        "Health access is off. Turn it on in Settings > Privacy & Security > Health > \(AppName.short)."
    /// The Today card's line while heart rate has never been asked (F3, `HealthKitManager.needsHeartRatePermission`);
    /// the card's tap then opens the primer.
    static let allowHeartRate = "Allow heart rate for your morning reading"
}

/// The tint of a row's arrow, a PURE function of the logic layer's polarity and deviation — the view keeps no
/// polarity table of its own. Only a MEASURED reading is tinted. For sleep, HRV and resting heart rate the WORSE tint
/// shows only when that night counts toward the colour (`ReadinessRubric.countsWorse`: resting heart rate 5 bpm or
/// more up, HRV 20% or more below, sleep 90 minutes or more under — HK15 as amended 2026-11-08); every other tint,
/// theirs the better way included, needs the reading beyond the single-day band (`ReadinessLogic.singleDayDeviationBand`,
/// 1.0 robust SD; the edge is inside). A signal whose polarity is either way or contextual stays neutral grey.
enum ReadinessArrowTint: Equatable {
    /// Grey: no judgment.
    case neutral
    /// Beyond the band, the better way (green).
    case better
    /// The worse way (orange): for sleep, HRV and resting heart rate when that night counts; otherwise beyond the band.
    case worse

    static func of(_ deviation: SignalDeviation) -> ReadinessArrowTint {
        // A core signal: worse only when it counts — whatever the band says.
        let counts = ReadinessRubric.countsWorse(deviation)
        if counts == true { return .worse }
        guard deviation.status == .measured, let distance = deviation.distance,
              abs(distance) > ReadinessLogic.singleDayDeviationBand else {
            return .neutral
        }
        let tint: ReadinessArrowTint
        switch deviation.polarity {
        case .lowerIsWorse:            tint = distance < 0 ? .worse : .better
        case .higherIsWorse:           tint = distance > 0 ? .worse : .better
        case .eitherWay, .contextual:  tint = .neutral
        }
        // A core signal beyond the band the worse way that doesn't count stays grey.
        return counts == false && tint == .worse ? .neutral : tint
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
    /// where a plain unit doesn't read well: duration → h/m, %, °C or °F). `value` is in the signal's ENGINE unit
    /// (`ReadinessSignal.unit` — wrist temperature in °C); `locale` (the user's by default) picks only the unit a
    /// temperature is SHOWN in.
    static func text(for signal: ReadinessSignal, value: Double, locale: Locale = .current) -> String {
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
            // Computed in °C (CLAUDE.md rule #4); converted ONCE, here, to the locale's unit for a person's temperature
            // — which follows the user's Temperature setting — and formatted in the unit it converted to.
            let shown = Measurement(value: value, unit: UnitTemperature.celsius)
                .converted(to: UnitTemperature(forLocale: locale, usage: .person))
            return String(format: "%.1f%@", shown.value, shown.unit.symbol)     // "34.8°C", "94.6°F"
        case .activeEnergy, .steps:
            let n = grouping.string(from: NSNumber(value: Int(value.rounded()))) ?? "\(Int(value.rounded()))"
            return "\(n) \(signal.unit)"
        }
    }

    /// A temperature CHANGE (a difference, never a reading) given in °C, shown in the unit `locale` shows a person's
    /// temperature in — the same unit `text` picks — to one decimal: "0.3 °C", "0.6 °F" (operator-approved wording,
    /// 2026-10-29, with its space). A change has no zero point to move, so °F is the °C change × 1.8 with NO offset
    /// (CLAUDE.md rule #4: converted once, here, at display).
    static func temperatureChange(celsius change: Double, locale: Locale = .current) -> String {
        let isFahrenheit = UnitTemperature(forLocale: locale, usage: .person) == UnitTemperature.fahrenheit
        let unit: UnitTemperature = isFahrenheit ? .fahrenheit : .celsius
        return String(format: "%.1f %@", isFahrenheit ? change * 1.8 : change, unit.symbol)
    }

    /// "Read at 7:42 AM" — the last completed refresh (`HealthKitManager.lastRefreshed`) in the locale's short time
    /// style, under the card's rows and the detail screen's verdict (F3). nil without a completed refresh.
    static func readAt(_ date: Date?, locale: Locale = .current, timeZone: TimeZone = .current) -> String? {
        guard let date else { return nil }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return "Read at \(formatter.string(from: date))"
    }

    /// A whole number without its unit — a strain line's usual: "55".
    static func wholeNumber(_ value: Double) -> String { "\(Int(value.rounded()))" }

    /// One decimal without a unit — respiratory rate's strain figures: "14.6".
    static func oneDecimal(_ value: Double) -> String { String(format: "%.1f", value) }

    /// One strain signal's detail line, with the rows' formatting and the user's temperature unit.
    static func strainDetailLine(_ reading: StrainSignalReading, locale: Locale = .current) -> String {
        ReadinessVerdictCopy.strainDetailLine(reading,
                                              format: { text(for: $0, value: $1, locale: locale) },
                                              number: { wholeNumber($0) },
                                              decimal: { oneDecimal($0) },
                                              temperatureChange: { temperatureChange(celsius: $0, locale: locale) })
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
    /// reflects up/down vs. usual; only the colour cue encodes good/bad, for a signal with a worse way
    /// (`ReadinessArrowTint`: sleep, HRV and resting heart rate turn orange only when they count). Either-way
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

// MARK: - The verdict (Phase 5.4 slice 2b)

extension ReadinessVerdict {
    /// The verdict's colour — never alone: it always comes with `icon` and `label`. The system green, orange and red
    /// clear the 4.5:1 contrast ratio on the card's dark background (`secondarySystemBackground`).
    var color: Color {
        switch self {
        case .readyToTrain: return .green
        case .takeItEasier: return .orange
        case .restToday:    return .red
        }
    }

    /// A shape for each verdict, so it reads without its colour: a check, a step down, a pause.
    var icon: String {
        switch self {
        case .readyToTrain: return "checkmark.circle.fill"
        case .takeItEasier: return "arrow.down.circle.fill"
        case .restToday:    return "pause.circle.fill"
        }
    }
}

/// The readiness headline above the raw rows (HK1, HK2, HK15): the verdict — icon, label and colour — with its reasons
/// and suggestion, or the learning, waiting or not-enough-data line. ONE view for the Today card and the detail screen,
/// built from ONE `ReadinessAssessment`, so the two never disagree. The card shows the reasons on one line; the detail screen gives each reason with its figures, "Compared with
/// your last 60 days", the training context, and the "How readiness works" ⓘ beside the headline. Below the
/// suggestion, both show the notes (`cardNotes`, `detailNotes` — resting heart rate rising last), then "Based on…". The card also shows signs
/// of strain (HK16) — its line and the signals off — after the reasons, or after the headline when there is no verdict;
/// the detail screen shows them in their own section (`ReadinessDetailView`).
struct ReadinessSummaryView: View {
    enum Style { case card, detail }

    let assessment: ReadinessAssessment
    let style: Style
    /// The detail screen's ⓘ beside the headline; nil on the card.
    var onInfo: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: style == .card ? 4 : 8) {
            if let line = Self.headline(assessment.outcome) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: line.icon)
                        .font(style == .card ? .subheadline : .headline)
                        .foregroundStyle(line.color)
                        .accessibilityHidden(true)
                    Text(line.text)
                        .font(line.isVerdict ? (style == .card ? .subheadline : .headline) : .subheadline)
                        .fontWeight(line.isVerdict ? .semibold : .regular)
                        .foregroundStyle(line.isVerdict ? line.color : .secondary)
                        .accessibilityIdentifier("readinessHeadline")
                    if let onInfo {
                        Spacer()
                        infoButton(onInfo)
                    }
                }
            }
            if case .verdict(let verdict) = assessment.outcome {
                switch style {
                case .card:   cardBody(verdict)
                case .detail: detailBody(verdict)
                }
            } else if style == .card {
                // Learning, waiting or not enough data: the strain line alone, with no colour (HK16).
                cardStrain
            }
            if style == .detail, let training = ReadinessVerdictCopy.trainingContext(assessment.trainingContext) {
                Text(training)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// The headline line for an outcome; learning, waiting and not enough data are grey lines, never a verdict.
    static func headline(_ outcome: ReadinessOutcome) -> (icon: String, text: String, color: Color, isVerdict: Bool)? {
        switch outcome {
        case .verdict(let verdict):   return (verdict.icon, verdict.label, verdict.color, true)
        case .learning(let nights):   return ("hourglass", ReadinessVerdictCopy.learning(nights: nights), .secondary, false)
        case .waiting:                return ("clock", ReadinessVerdictCopy.waiting, .secondary, false)
        case .notEnoughData:          return ("moon.zzz", ReadinessVerdictCopy.notEnoughData, .secondary, false)
        }
    }

    /// Everything the headline says, in reading order — the card's VoiceOver value (the card is one element).
    static func spokenText(_ assessment: ReadinessAssessment) -> String {
        var parts: [String] = []
        if let line = headline(assessment.outcome) { parts.append(line.text) }
        if case .verdict(let verdict) = assessment.outcome {
            if let reasons = ReadinessVerdictCopy.cardReasons(assessment) { parts.append(reasons) }
            parts += strainParts(assessment)
            parts.append(verdict.suggestion)
            parts += ReadinessVerdictCopy.cardNotes(assessment)
            if let note = ReadinessVerdictCopy.basedOnNote(assessment) { parts.append(note) }
        } else {
            parts += strainParts(assessment)
        }
        return parts.joined(separator: ". ")
    }

    /// The strain line and the signals off, as the card reads them; empty without signs of strain.
    private static func strainParts(_ assessment: ReadinessAssessment) -> [String] {
        guard let signals = ReadinessVerdictCopy.strainCardSignals(assessment) else { return [] }
        return [ReadinessVerdictCopy.strainLine, signals]
    }

    /// The card's signs of strain: the line, and beneath it the signals off, joined by " · ".
    @ViewBuilder
    private var cardStrain: some View {
        if let signals = ReadinessVerdictCopy.strainCardSignals(assessment) {
            VStack(alignment: .leading, spacing: 2) {
                Text(ReadinessVerdictCopy.strainLine)
                    .font(.caption)
                    .fontWeight(.semibold)
                Text(signals)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityIdentifier("readinessStrain")
        }
    }

    @ViewBuilder
    private func cardBody(_ verdict: ReadinessVerdict) -> some View {
        if let reasons = ReadinessVerdictCopy.cardReasons(assessment) {
            Text(reasons)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        cardStrain
        Text(verdict.suggestion)
            .font(.caption)
        // The notes: styled as notes — never reasons, never the colour.
        ForEach(Array(ReadinessVerdictCopy.cardNotes(assessment).enumerated()), id: \.offset) { _, note in
            Text(note)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        if let note = ReadinessVerdictCopy.basedOnNote(assessment) {
            Text(note)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func detailBody(_ verdict: ReadinessVerdict) -> some View {
        Text(ReadinessVerdictCopy.comparedWith)
            .font(.caption)
            .foregroundStyle(.secondary)
        if assessment.allInUsualRange {
            Text(ReadinessVerdictCopy.allInUsualRange)
                .font(.subheadline)
        }
        ForEach(Array(assessment.flags.enumerated()), id: \.offset) { _, flag in
            Text(ReadinessVerdictCopy.detailReason(flag) { ReadinessFormat.text(for: $0, value: $1) })
                .font(.subheadline)
        }
        Text(verdict.suggestion)
            .font(.subheadline)
            .fontWeight(.semibold)
        // The notes, each with its figures, styled as notes.
        ForEach(Array(ReadinessVerdictCopy.detailNotes(assessment, format: { ReadinessFormat.text(for: $0, value: $1) })
                        .enumerated()), id: \.offset) { _, note in
            Text(note)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        if let note = ReadinessVerdictCopy.basedOnNote(assessment) {
            Text(note)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// The ⓘ, as the Sleep row's: a 44 × 44 pt target with a glyph-sized footprint.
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
        .accessibilityLabel(ReadinessVerdictCopy.howItWorksTitle)
        .accessibilityIdentifier("readinessInfoButton-verdict")
    }
}
