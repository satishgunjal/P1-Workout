import Foundation

// MARK: - The readiness verdict (Phase 5.4 slice 2b) — PURE logic, no HealthKit, no SwiftData
//
// LOCKED (docs/features/healthkit.md HK1 as amended 2026-10-28, HK15): FitLog shows a readiness verdict — one of
// three colours, with a label, its reasons and a suggestion — worked out on the phone from the CORE signals, sleep,
// HRV and resting heart rate. No numeric score; the raw signals always stay visible beneath it (HK2). A signal FLAGS
// when it is measured and beyond the single-day band (1.0 robust SD) in its WORSE direction — sleep too, like every
// other signal. Sleep under 6 hours is shown as a NOTE, and changes the colour only when sleep also flags (its one
// reason is then "Sleep under 6 hours"). HRV and resting heart rate flagged together → Rest today; any other flag →
// Take it easier; none → Ready to train. Before the verdict: fewer than two core signals with a baseline → learning;
// sleep or HRV waiting (slice 2a's `ReadinessLogic.isWaiting`) → waiting; fewer than two core signals MEASURED against
// their usual last night → not enough data. The verdict uses only the core signals measured against a baseline; the
// one signal missing, not in yet or still being learned is named in the note — with resting heart rate not used, Rest
// today is impossible. Training load is a plain fact beside the verdict and NEVER changes its colour.
//
// Signs of strain over several nights (HK16, slice 3b; `ReadinessLogic.strain`): two or more of resting heart rate,
// HRV, respiratory rate and wrist temperature off their usual over the last 7 sleep days add their own line, and raise
// the verdict to AT LEAST Take it easier — never lowering it. During learning, waiting or not enough data the line
// shows alone, with no colour.
//
// Built from the engine's display states and deviations as they are — this file computes no new figure and stores
// nothing; `TodayView` records each day's assessment as a `ReadinessDay` (HK3, as amended 2026-11-01). The copy is the operator-approved wording (2026-10-26/27), in `ReadinessVerdictCopy`.

/// The three verdicts.
enum ReadinessVerdict: Equatable, CaseIterable {
    case readyToTrain
    case takeItEasier
    case restToday

    var label: String {
        switch self {
        case .readyToTrain: return "Ready to train"
        case .takeItEasier: return "Take it easier"
        case .restToday:    return "Rest today"
        }
    }

    var suggestion: String {
        switch self {
        case .readyToTrain: return "Train as planned"
        case .takeItEasier: return "Keep your top set — cut the back-off sets"
        case .restToday:    return "Rest, or keep it to a short walk"
        }
    }
}

/// What the readiness headline shows, in the order the states are checked (after the card's access states).
enum ReadinessOutcome: Equatable {
    /// Fewer than two core signals have a baseline (`ReadinessLogic.baselineMinimumDays` days of data). `nights` is
    /// the progress shown: the second-highest day count among the core signals — learning ends when two reach 14.
    case learning(nights: Int)
    /// Sleep or HRV is waiting for last night's data (`ReadinessLogic.isWaiting`). Resting heart rate never waits
    /// the verdict: it is used without it.
    case waiting
    case verdict(ReadinessVerdict)
    /// Fewer than two core signals have a `.measured` deviation last night — a reading compared with its usual.
    /// Sleep under 6 hours is only a note, so it never counts toward the two. No verdict: a grey "Not enough data from
    /// last night", the raw rows beneath it (HK2).
    case notEnoughData
}

/// One reason a core signal flags.
struct ReadinessFlag: Equatable {
    enum Reason: Equatable {
        /// Beyond the band, below usual — the worse way for sleep and HRV.
        case wellBelowUsual
        /// Beyond the band, above usual — the worse way for resting heart rate.
        case wellAboveUsual
        /// Sleep beyond the band below its usual AND under `ReadinessVerdictLogic.sleepFloorHours` — the one sleep
        /// reason shown then, in place of "well below your usual".
        case sleepUnderSixHours
    }

    let signal: ReadinessSignal
    let reason: Reason
    /// Last night's reading, in the signal's unit.
    let value: Double
    /// The usual (the 60-day median) the band compares with; nil for `sleepUnderSixHours`.
    let usual: Double?
}

/// The training context beside the verdict: a plain fact, no judgement. Present only with a chronic baseline.
struct ReadinessTrainingContext: Equatable {
    /// Working sets in the last 7 days (`TrainingLoadSummary.acute.workingSets`).
    let workingSets: Int
    /// The usual — the mean working sets per 7 days over the 4 weeks before (`ChronicLoad.workingSetsPerWeek`).
    let usualWorkingSets: Double
}

/// Everything the card and the detail screen show above the raw rows — one assessment, so the two never disagree.
struct ReadinessAssessment: Equatable {
    let outcome: ReadinessOutcome
    /// The flags behind a verdict, in the front-triad order (HK5); empty unless `outcome` is a verdict.
    let flags: [ReadinessFlag]
    /// The core signals the verdict used — each measured against its baseline (display state 1); empty unless
    /// `outcome` is a verdict.
    let usedSignals: [ReadinessSignal]
    /// The core signals with no reading last night, other than resting heart rate not in yet; empty unless a verdict.
    let missingSignals: [ReadinessSignal]
    /// The core signals with a reading last night but no baseline yet (display state 2) — not used, and named in the
    /// note as still being learned. Empty unless a verdict.
    let learningSignals: [ReadinessSignal]
    /// Last night's sleep, in hours, when it is under `ReadinessVerdictLogic.sleepFloorHours` but did NOT flag —
    /// shown as a note, never a reason, never changing the colour. nil when sleep flagged (its one reason is then
    /// "Sleep under 6 hours"), read 6 hours or more, or has no reading; nil unless a verdict.
    let shortSleepNoteHours: Double?
    /// Resting heart rate is waiting (Apple hasn't written the waking day's value yet); only with a verdict.
    let restingHeartRateNotInYet: Bool
    /// True when all three core signals have a deviation that is `.measured` (a real comparison with their usual), none
    /// flags, and there are no signs of strain — the green reason, "in your normal range or better", which never shows
    /// under a colour strain raised.
    let allInUsualRange: Bool
    let trainingContext: ReadinessTrainingContext?
    /// The strain signals off their usual over the last few nights, when there are signs of strain (two or more,
    /// HK16) — in every outcome, the verdict's or not; empty otherwise.
    let strainSignals: [StrainSignalReading]
}

enum ReadinessVerdictLogic {
    /// The core signals, in the front-triad order (HK5).
    static let coreSignals: [ReadinessSignal] = [.sleep, .hrv, .restingHeartRate]
    /// Sleep under this many hours is noted, whatever its usual; it changes the colour only when sleep also flags.
    static let sleepFloorHours = 6.0
    /// The core signals with a baseline needed before a verdict.
    static let minimumBaselines = 2
    /// The core signals measured against their usual LAST NIGHT (a `.measured` deviation) needed for a verdict.
    static let minimumMeasured = 2

    /// Whether a deviation lies beyond the single-day band in its signal's WORSE direction. The band's edge is inside
    /// it (as for the arrow tint, `ReadinessArrowTint`); an either-way or contextual signal never flags.
    static func isWorseBeyondBand(_ deviation: SignalDeviation) -> Bool {
        guard deviation.status == .measured, let distance = deviation.distance,
              abs(distance) > ReadinessLogic.singleDayDeviationBand else {
            return false
        }
        switch deviation.polarity {
        case .lowerIsWorse:           return distance < 0
        case .higherIsWorse:          return distance > 0
        case .eitherWay, .contextual: return false
        }
    }

    /// The assessment from the engine's display states and deviations (`HealthKitManager.signals`, `.deviations`) as
    /// of `asOf` (the refresh they were computed at) in `calendar`. `strain` (`HealthKitManager.strain`) adds its line
    /// and raises a verdict to at least Take it easier (HK16); `trainingLoad` only fills the training context.
    static func assess(
        signals: [SignalDisplayState],
        deviations: [SignalDeviation],
        strain: ReadinessStrain = .none,
        trainingLoad: TrainingLoadSummary?,
        asOf: Date,
        calendar: Calendar
    ) -> ReadinessAssessment {
        let context = trainingLoad.flatMap { load in
            load.chronic.map { ReadinessTrainingContext(workingSets: load.acute.workingSets,
                                                        usualWorkingSets: $0.workingSetsPerWeek) }
        }
        // Signs of strain show in every outcome — the line alone, with no colour, before a verdict.
        let strainSignals = strain.isStrain ? strain.offSignals : []
        func display(_ signal: ReadinessSignal) -> SignalDisplayState? { signals.first { $0.signal == signal } }
        func headline(_ outcome: ReadinessOutcome) -> ReadinessAssessment {
            ReadinessAssessment(outcome: outcome, flags: [], usedSignals: [], missingSignals: [], learningSignals: [],
                                shortSleepNoteHours: nil, restingHeartRateNotInYet: false, allInUsualRange: false,
                                trainingContext: context, strainSignals: strainSignals)
        }

        // 1. Learning: fewer than two core signals with a baseline's worth of days.
        let days = coreSignals.map { display($0)?.sampleDays ?? 0 }
        if days.filter({ $0 >= ReadinessLogic.baselineMinimumDays }).count < minimumBaselines {
            let progress = days.sorted(by: >).dropFirst().first ?? 0
            return headline(.learning(nights: progress))
        }

        // 2. Waiting: sleep or HRV not in yet. Resting heart rate never holds the verdict back.
        func isWaiting(_ signal: ReadinessSignal) -> Bool {
            display(signal).map { ReadinessLogic.isWaiting($0, asOf: asOf, calendar: calendar) } ?? false
        }
        if isWaiting(.sleep) || isWaiting(.hrv) {
            return headline(.waiting)
        }

        // 3. Not enough data: fewer than two core signals measured against their usual last night. Learning counts
        //    days of HISTORY; this counts last night's comparisons. Sleep under 6 hours is a note, so it never counts.
        func isMeasured(_ signal: ReadinessSignal) -> Bool {
            deviations.first { $0.signal == signal }?.status == .measured
        }
        if coreSignals.filter(isMeasured).count < minimumMeasured {
            return headline(.notEnoughData)
        }

        // 4. The verdict, from the core signals measured against a baseline. A reading with no baseline is not judged
        //    against a usual; the note names it as still being learned. With two of three measured, at most ONE core
        //    signal is left out.
        let restingNotInYet = isWaiting(.restingHeartRate)
        let learningSignals = coreSignals.filter { display($0)?.value != nil && display($0)?.state == .valueNoBaseline }
        let used = coreSignals.filter { display($0)?.value != nil && display($0)?.state == .valueWithBaseline }
        let missing = coreSignals.filter { display($0)?.value == nil && !($0 == .restingHeartRate && restingNotInYet) }

        var flags: [ReadinessFlag] = []
        for signal in used {
            guard let value = display(signal)?.value,
                  let deviation = deviations.first(where: { $0.signal == signal }), isWorseBeyondBand(deviation) else {
                continue
            }
            // Sleep that flags AND is under 6 hours shows ONE reason, "Sleep under 6 hours".
            if signal == .sleep, value < sleepFloorHours {
                flags.append(ReadinessFlag(signal: signal, reason: .sleepUnderSixHours, value: value, usual: nil))
            } else {
                flags.append(ReadinessFlag(signal: signal,
                                           reason: signal.polarity == .higherIsWorse ? .wellAboveUsual : .wellBelowUsual,
                                           value: value, usual: deviation.baseline))
            }
        }
        // Sleep under 6 hours that did NOT flag: a note beside the verdict — never a flag, so never the colour.
        let shortSleepNote = display(.sleep)?.value.flatMap { hours in
            hours < sleepFloorHours && !flags.contains { $0.signal == .sleep } ? hours : nil
        }

        let flagged = Set(flags.map(\.signal))
        let verdict: ReadinessVerdict
        if flagged.contains(.hrv) && flagged.contains(.restingHeartRate) {
            verdict = .restToday
        } else if !flags.isEmpty || !strainSignals.isEmpty {
            // Signs of strain raise the verdict to AT LEAST Take it easier — never lowering Rest today (HK16).
            verdict = .takeItEasier
        } else {
            verdict = .readyToTrain
        }
        // The green reason claims a real comparison for all three: each deviation must be `.measured` — display
        // state 1 alone is not enough (a `.noSpread` deviation compared nothing).
        let allMeasured = coreSignals.allSatisfy(isMeasured)
        return ReadinessAssessment(outcome: .verdict(verdict), flags: flags, usedSignals: used, missingSignals: missing,
                                   learningSignals: learningSignals, shortSleepNoteHours: shortSleepNote,
                                   restingHeartRateNotInYet: restingNotInYet,
                                   allInUsualRange: flags.isEmpty && allMeasured && strainSignals.isEmpty,
                                   trainingContext: context, strainSignals: strainSignals)
    }
}

/// The verdict's copy — the operator-approved wording (2026-10-26/27), exactly. Figures are formatted by the
/// presentation layer (`ReadinessFormat.text`), passed in where a string carries one.
enum ReadinessVerdictCopy {
    static let waiting = "Waiting for last night's data"
    static let notEnoughData = "Not enough data from last night"
    static let allInUsualRange = "Sleep, HRV and resting heart rate in your normal range or better"
    static let comparedWith = "Compared with your last 60 days"
    /// The card's reasons and the training context join their parts with the middle dot.
    static let separator = " · "

    static func learning(nights: Int) -> String {
        "Learning your normal · \(nights) of \(ReadinessLogic.baselineMinimumDays) nights"
    }

    /// A signal's name at the start of a reason: "Sleep", "HRV", "Resting heart rate".
    static func leadingName(_ signal: ReadinessSignal) -> String {
        switch signal {
        case .sleep:            return "Sleep"
        case .hrv:              return "HRV"
        case .restingHeartRate: return "Resting heart rate"
        case .respiratoryRate:  return "Respiratory rate"
        case .wristTemperature: return "Wrist temperature"
        default:                return signal.displayName
        }
    }

    /// A signal's name inside a sentence: "sleep", "HRV", "resting heart rate".
    static func inlineName(_ signal: ReadinessSignal) -> String {
        signal == .hrv ? "HRV" : leadingName(signal).lowercased()
    }

    /// The card's reason for one flag: "HRV well below your usual", "Sleep under 6 hours".
    static func cardReason(_ flag: ReadinessFlag) -> String {
        switch flag.reason {
        case .wellBelowUsual:     return "\(leadingName(flag.signal)) well below your usual"
        case .wellAboveUsual:     return "\(leadingName(flag.signal)) well above your usual"
        case .sleepUnderSixHours: return "Sleep under 6 hours"
        }
    }

    /// The detail screen's reason for one flag, with its figures: "HRV 38 ms — well below your usual 52 ms",
    /// "Sleep 5h 40m — under 6 hours". `format` is the presentation layer's value formatter.
    static func detailReason(_ flag: ReadinessFlag, format: (ReadinessSignal, Double) -> String) -> String {
        let reading = "\(leadingName(flag.signal)) \(format(flag.signal, flag.value))"
        switch flag.reason {
        case .wellBelowUsual, .wellAboveUsual:
            let way = flag.reason == .wellBelowUsual ? "below" : "above"
            guard let usual = flag.usual else { return "\(reading) — well \(way) your usual" }
            return "\(reading) — well \(way) your usual \(format(flag.signal, usual))"
        case .sleepUnderSixHours:
            return "\(reading) — under 6 hours"
        }
    }

    /// The card's reasons line: the green reason, or each flag's reason, joined by the middle dot. nil when there is
    /// none to show (no verdict, or a verdict built without all three core signals and no flag).
    static func cardReasons(_ assessment: ReadinessAssessment) -> String? {
        guard case .verdict = assessment.outcome else { return nil }
        if assessment.allInUsualRange { return allInUsualRange }
        let reasons = assessment.flags.map { cardReason($0) }
        return reasons.isEmpty ? nil : reasons.joined(separator: separator)
    }

    /// The card's note for sleep under 6 hours that didn't flag — the existing string, "Sleep under 6 hours"; a note,
    /// never a reason. nil without one (`ReadinessAssessment.shortSleepNoteHours`).
    static func cardShortSleepNote(_ assessment: ReadinessAssessment) -> String? {
        shortSleepNoteFlag(assessment).map { cardReason($0) }
    }

    /// The detail screen's note for sleep under 6 hours that didn't flag — the existing detail line with its figure,
    /// "Sleep 4h 19m — under 6 hours". nil without one.
    static func detailShortSleepNote(_ assessment: ReadinessAssessment,
                                     format: (ReadinessSignal, Double) -> String) -> String? {
        shortSleepNoteFlag(assessment).map { detailReason($0, format: format) }
    }

    /// The note's wording comes from the under-6-hours reason, so the two always read the same.
    private static func shortSleepNoteFlag(_ assessment: ReadinessAssessment) -> ReadinessFlag? {
        guard case .verdict = assessment.outcome, let hours = assessment.shortSleepNoteHours else { return nil }
        return ReadinessFlag(signal: .sleep, reason: .sleepUnderSixHours, value: hours, usual: nil)
    }

    /// The note naming what the verdict was based on, when a core signal is missing, not in yet or still being
    /// learned — "Based on sleep and HRV — no resting heart rate last night", "Based on sleep and HRV — resting heart
    /// rate not in yet", "Based on sleep and HRV — still learning your normal resting heart rate". nil when all three
    /// were measured against their usual. ONE clause: a verdict needs two of the three measured, so at most one core
    /// signal is left out (`ReadinessVerdictLogic.minimumMeasured`).
    static func basedOnNote(_ assessment: ReadinessAssessment) -> String? {
        guard case .verdict = assessment.outcome else { return nil }
        let clause: String
        if let missing = assessment.missingSignals.first {
            clause = "no \(inlineName(missing)) last night"
        } else if let learning = assessment.learningSignals.first {
            clause = "still learning your normal \(inlineName(learning))"
        } else if assessment.restingHeartRateNotInYet {
            clause = "\(inlineName(.restingHeartRate)) not in yet"
        } else {
            return nil
        }
        return "Based on \(list(assessment.usedSignals.map { inlineName($0) })) — \(clause)"
    }

    /// "Last 7 days · 42 working sets · usual 38" — a plain fact; nil without a chronic baseline.
    static func trainingContext(_ context: ReadinessTrainingContext?) -> String? {
        guard let context else { return nil }
        let sets = context.workingSets == 1 ? "1 working set" : "\(context.workingSets) working sets"
        return ["Last 7 days", sets, "usual \(Int(context.usualWorkingSets.rounded()))"].joined(separator: separator)
    }

    // MARK: Signs of strain (HK16) — operator-approved wording, 2026-10-29

    /// The strain line, on the card and heading the detail screen's strain section.
    static let strainLine = "Signs of strain over the last few nights"
    /// Beneath the detail screen's strain lines.
    static let strainDisclaimer =
        "These are signs, not a diagnosis — they can come from illness, poor sleep, stress, alcohol or travel."

    /// One off signal on the card: "Resting heart rate up", "HRV down", "Respiratory rate up", "Wrist temperature up".
    static func strainCardSignal(_ reading: StrainSignalReading) -> String {
        "\(leadingName(reading.signal)) \(reading.direction == .up ? "up" : "down")"
    }

    /// The card's off signals beneath the strain line, joined by the middle dot; nil without signs of strain.
    static func strainCardSignals(_ assessment: ReadinessAssessment) -> String? {
        assessment.strainSignals.isEmpty ? nil
            : assessment.strainSignals.map { strainCardSignal($0) }.joined(separator: separator)
    }

    /// One off signal on the detail screen, with its figures: "Resting heart rate — averaging 59 bpm over 5 nights,
    /// usual 55"; "HRV — averaging 52 ms over 5 nights, usual 61"; "Respiratory rate — averaging 14.6 over 5 nights,
    /// usual 13.8"; "Wrist temperature — averaging 0.6 °F above your usual over 5 nights". `format` is the rows'
    /// value formatter, `number` a usual without its unit, `decimal` a one-decimal figure without its unit and
    /// `temperatureChange` a °C change in the user's unit — all from the presentation layer.
    static func strainDetailLine(
        _ reading: StrainSignalReading,
        format: (ReadinessSignal, Double) -> String,
        number: (Double) -> String,
        decimal: (Double) -> String,
        temperatureChange: (Double) -> String
    ) -> String {
        let name = leadingName(reading.signal)
        let nights = "over \(reading.nights) nights"
        switch reading.signal {
        case .wristTemperature:
            return "\(name) — averaging \(temperatureChange(reading.mean - reading.usual)) above your usual \(nights)"
        case .respiratoryRate:
            return "\(name) — averaging \(decimal(reading.mean)) \(nights), usual \(decimal(reading.usual))"
        default:
            return "\(name) — averaging \(format(reading.signal, reading.mean)) \(nights), usual \(number(reading.usual))"
        }
    }

    /// "How readiness works" — the detail screen's ⓘ, beside the verdict (paragraph 3 operator-approved 2026-10-29;
    /// paragraph 4, signs of strain, operator-approved 2026-10-29).
    static let howItWorksTitle = "How readiness works"
    static let howItWorksParagraphs = [
        "Readiness compares last night's sleep, HRV and resting heart rate with your own usual — the middle value of your last 60 days.",
        "A change counts only when it's bigger than your normal night-to-night swing. Small wobbles are ignored.",
        "Ready to train: all three are in your normal range or better. Take it easier: one or two are well off your usual. Rest today: HRV is down and resting heart rate is up together — a sign of strain. A night under 6 hours is always noted, but on its own doesn't change the colour.",
        "Signs of strain: when two or more of resting heart rate, HRV, respiratory rate and wrist temperature stay off your usual for several nights, FitLog says so — and the card is at least Take it easier.",
        "FitLog needs 14 days of data to learn your normal. Everything is worked out on your iPhone.",
        "These are signs, not a diagnosis. If you feel unwell, rest."
    ]

    /// "a", "a and b", "a, b and c".
    private static func list(_ items: [String]) -> String {
        guard items.count > 1 else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " and " + (items.last ?? "")
    }
}
