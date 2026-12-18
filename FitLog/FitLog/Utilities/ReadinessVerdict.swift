import Foundation

// MARK: - The readiness verdict (Phase 5.4 slice 2b; the rubric, 2026-11-08) — PURE logic, no HealthKit, no SwiftData
//
// LOCKED (docs/features/healthkit.md HK1 as amended 2026-10-28, HK15 as amended 2026-11-08): FitLog shows a readiness
// verdict — one of three colours, with a label, its reasons and a suggestion — worked out on the phone from the CORE
// signals, sleep, HRV and resting heart rate. No numeric score; the raw signals always stay visible beneath it (HK2).
// Each core signal is judged against its usual on the whole numbers the card shows (`ReadinessRubric`): resting heart
// rate COUNTS at 5 bpm or more above usual; HRV at 20% or more below usual, or when its 7-night average is 10% or more
// below; sleep at 90 minutes or more under usual. Smaller changes — resting heart rate 3–4 up or 10 or more below, HRV
// 10–19% below — are NOTES, never the colour; resting heart rate rising over the last 5 nights is a message only. Rest
// today: resting heart rate 10 or more up, or 5 or more up together with HRV 20% or more below; any other counting
// signal → Take it easier; none → Ready to train. Before the verdict: fewer than two core signals with a baseline →
// learning; sleep or HRV waiting (slice 2a's `ReadinessLogic.isWaiting`) → waiting; fewer than two core signals
// MEASURED against their usual last night → not enough data. The verdict uses only the core signals measured against a
// baseline; the one signal missing or still being learned is named in the note — with resting heart rate not used, Rest
// today is impossible. Resting heart rate is the night-time measure (F3, `ReadinessNightHeartRate`) and never waits. Training load is a plain fact beside the verdict and NEVER changes its colour.
//
// Signs of strain over several nights (HK16, slice 3b; `ReadinessLogic.strain`): two or more of resting heart rate,
// HRV, respiratory rate and wrist temperature off their usual over the last 7 sleep days add their own line, and raise
// the verdict to AT LEAST Take it easier — never lowering it. During learning, waiting or not enough data the line
// shows alone, with no colour.
//
// Built from the engine's display states, deviations, strain and trends (`ReadinessRubric.trends`) as they are — this
// file stores nothing; `TodayView` records each day's assessment as a `ReadinessDay` (HK3, as amended 2026-11-01). The
// copy is the operator-approved wording (2026-10-26/27; the rubric's, 2026-11-08), in `ReadinessVerdictCopy`. Records
// written under rule versions 1 and 2 carry the earlier reasons ("well below / well above your usual", "Sleep under 6
// hours") and the short-sleep note; they still decode and redraw with their own strings, but `assess` never produces them.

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
    /// (F3): it arrives with the sleep stages.
    case waiting
    case verdict(ReadinessVerdict)
    /// Fewer than two core signals have a `.measured` deviation last night — a reading compared with its usual. No
    /// verdict: a grey "Not enough data from last night", the raw rows beneath it (HK2).
    case notEnoughData
}

/// One reason a core signal counts toward the colour (`ReadinessAssessment.flags`), or one note beside the verdict that
/// never changes it (`ReadinessAssessment.notes`) — the same shape, so both are recorded and redrawn alike.
struct ReadinessFlag: Equatable {
    enum Reason: Equatable {
        // Rule versions 1 and 2 only — a record written then still decodes and redraws with these; `assess` never
        // produces them now.
        /// Beyond the band, below usual — the worse way for sleep and HRV (rule versions 1–2).
        case wellBelowUsual
        /// Beyond the band, above usual — the worse way for resting heart rate (rule versions 1–2).
        case wellAboveUsual
        /// Sleep beyond the band below its usual AND under 6 hours (rule versions 1–2).
        case sleepUnderSixHours

        // The rubric (rule version 3, 2026-11-08) — REASONS: they count toward the colour.
        /// Resting heart rate +5 to +9 bpm above usual (Take it easier; Rest today with HRV Low).
        case restingHeartRateUp
        /// Resting heart rate +10 bpm or more above usual (Rest today).
        case restingHeartRateWellUp
        /// HRV 20% or more below usual.
        case hrvLow
        /// HRV's 7-night average 10% or more below usual; `value` is that average, `nights` its night count.
        case hrvWeekLow
        /// Sleep 90 minutes or more under usual.
        case sleepUnderUsual

        // The rubric — NOTES: they never change the colour.
        /// Resting heart rate +3 or +4 bpm above usual.
        case restingHeartRateSlightlyUp
        /// Resting heart rate 10 bpm or more below usual.
        case restingHeartRateUnusuallyLow
        /// HRV 10–19% below usual.
        case hrvSlightlyLow
        /// Resting heart rate rising over the last 5 nights, its 7-night mean 3 bpm or more above usual; `value` is
        /// that mean, `nights` its night count. A message only.
        case restingHeartRateRising

        /// Whether a stored flag of this reason must carry its usual (every rubric reason does).
        var needsUsual: Bool {
            switch self {
            case .wellBelowUsual, .wellAboveUsual, .sleepUnderSixHours: return false
            default: return true
            }
        }

        /// Whether a stored flag of this reason must carry its night (or day) count.
        var needsNights: Bool { self == .hrvWeekLow || self == .restingHeartRateRising }
    }

    let signal: ReadinessSignal
    let reason: Reason
    /// Last night's reading, in the signal's unit — or, for `hrvWeekLow` and `restingHeartRateRising`, the window's mean.
    let value: Double
    /// The usual (the 60-day median) it is judged against; nil only for the old `sleepUnderSixHours`.
    let usual: Double?
    /// The nights (or days) behind a window's mean — `hrvWeekLow` and `restingHeartRateRising` only; nil otherwise.
    var nights: Int? = nil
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
    /// The reasons behind a verdict — each counts toward the colour — in the front-triad order (HK5; HRV's own night
    /// before its week trend); empty unless `outcome` is a verdict.
    let flags: [ReadinessFlag]
    /// The core signals the verdict used — each measured against its baseline (display state 1); empty unless
    /// `outcome` is a verdict.
    let usedSignals: [ReadinessSignal]
    /// The core signals with no reading last night; empty unless a verdict.
    let missingSignals: [ReadinessSignal]
    /// The core signals with a reading last night but no baseline yet (display state 2) — not used, and named in the
    /// note as still being learned. Empty unless a verdict.
    let learningSignals: [ReadinessSignal]
    /// The old short-sleep note (rule versions 1–2): last night's sleep, in hours, when it was under 6 hours and did
    /// not flag. A record written then still redraws it ("Sleep under 6 hours"); `assess` now always gives nil.
    let shortSleepNoteHours: Double?
    /// Resting heart rate was waiting for Apple's daily value (rule versions 1–3 only): a record written then still
    /// redraws "resting heart rate not in yet"; `assess` now always gives false — the night-time resting heart rate
    /// never waits (F3, rule version 4).
    let restingHeartRateNotInYet: Bool
    /// True when all three core signals have a deviation that is `.measured` (a real comparison with their usual), none
    /// counts, none carries a one-night note (slightly up, unusually low, slightly low), and there are no signs of
    /// strain — the green reason, "in your normal range or better", which never shows under a colour strain raised.
    let allInUsualRange: Bool
    let trainingContext: ReadinessTrainingContext?
    /// The strain signals off their usual over the last few nights, when there are signs of strain (two or more,
    /// HK16) — in every outcome, the verdict's or not; empty otherwise.
    let strainSignals: [StrainSignalReading]
    /// The notes beside a verdict — never changing the colour — in the front-triad order, resting heart rate rising
    /// last; empty unless `outcome` is a verdict (and in every record written before rule version 3).
    var notes: [ReadinessFlag] = []
}

enum ReadinessVerdictLogic {
    /// The core signals, in the front-triad order (HK5).
    static let coreSignals: [ReadinessSignal] = [.sleep, .hrv, .restingHeartRate]
    /// The core signals with a baseline needed before a verdict.
    static let minimumBaselines = 2
    /// The core signals measured against their usual LAST NIGHT (a `.measured` deviation) needed for a verdict.
    static let minimumMeasured = 2

    /// The assessment from the engine's display states and deviations (`HealthKitManager.signals`, `.deviations`) as
    /// of `asOf` (the refresh they were computed at) in `calendar`. `strain` (`HealthKitManager.strain`) adds its line
    /// and raises a verdict to at least Take it easier (HK16); `trends` (`HealthKitManager.trends`) gives the HRV week
    /// trend and resting heart rate rising (`ReadinessRubric.trends`); `trainingLoad` only fills the training context.
    static func assess(
        signals: [SignalDisplayState],
        deviations: [SignalDeviation],
        strain: ReadinessStrain = .none,
        trends: ReadinessTrends = .none,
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
        //    days of HISTORY; this counts last night's comparisons.
        func isMeasured(_ signal: ReadinessSignal) -> Bool {
            deviations.first { $0.signal == signal }?.status == .measured
        }
        if coreSignals.filter(isMeasured).count < minimumMeasured {
            return headline(.notEnoughData)
        }

        // 4. The verdict, from the core signals measured against a baseline. A reading with no baseline is not judged
        //    against a usual; the note names it as still being learned. With two of three measured, at most ONE core
        //    signal is left out.
        //    Resting heart rate never waits (F3): with no reading last night it is missing, like any core signal.
        let learningSignals = coreSignals.filter { display($0)?.value != nil && display($0)?.state == .valueNoBaseline }
        let used = coreSignals.filter { display($0)?.value != nil && display($0)?.state == .valueWithBaseline }
        let missing = coreSignals.filter { display($0)?.value == nil }

        /// A used signal's reading and usual, as the row shows them — only when both can be judged.
        func reading(_ signal: ReadinessSignal) -> (value: Double, usual: Double)? {
            guard used.contains(signal), let value = display(signal)?.value, let usual = display(signal)?.baseline,
                  ReadinessRubric.isJudgeable(value), ReadinessRubric.isJudgeable(usual) else { return nil }
            return (value, usual)
        }

        var flags: [ReadinessFlag] = []
        var notes: [ReadinessFlag] = []
        // Sleep: counts at 90 minutes or more under usual — otherwise neither a reason nor a note.
        if let sleep = reading(.sleep), ReadinessRubric.sleepCounts(valueHours: sleep.value, usualHours: sleep.usual) {
            flags.append(ReadinessFlag(signal: .sleep, reason: .sleepUnderUsual, value: sleep.value, usual: sleep.usual))
        }
        // HRV: last night's tier, then the week trend.
        var hrvTier: HRVTier?
        if let hrv = reading(.hrv), let drop = ReadinessRubric.dropPercent(value: hrv.value, usual: hrv.usual) {
            let tier = ReadinessRubric.hrvTier(dropPercent: drop)
            hrvTier = tier
            switch tier {
            case .low:
                flags.append(ReadinessFlag(signal: .hrv, reason: .hrvLow, value: hrv.value, usual: hrv.usual))
            case .slightlyLow:
                notes.append(ReadinessFlag(signal: .hrv, reason: .hrvSlightlyLow, value: hrv.value, usual: hrv.usual))
            case .normal:
                break
            }
        }
        // The week trend counts only while HRV is itself used — the verdict never judges a signal it says it left out.
        if used.contains(.hrv), let week = trends.hrvWeek, week.counts {
            flags.append(ReadinessFlag(signal: .hrv, reason: .hrvWeekLow, value: week.mean, usual: week.usual,
                                       nights: week.nights))
        }
        // Resting heart rate: last night's tier.
        var restingTier: RestingHeartRateTier?
        if let resting = reading(.restingHeartRate) {
            let tier = ReadinessRubric.restingTier(delta: ReadinessRubric.restingDelta(value: resting.value,
                                                                                       usual: resting.usual))
            restingTier = tier
            let reason: ReadinessFlag.Reason?
            switch tier {
            case .wellUp:       reason = .restingHeartRateWellUp
            case .up:           reason = .restingHeartRateUp
            case .slightlyUp:   reason = .restingHeartRateSlightlyUp
            case .unusuallyLow: reason = .restingHeartRateUnusuallyLow
            case .normal:       reason = nil
            }
            if let reason {
                let flag = ReadinessFlag(signal: .restingHeartRate, reason: reason, value: resting.value,
                                         usual: resting.usual)
                if tier == .wellUp || tier == .up { flags.append(flag) } else { notes.append(flag) }
            }
        }
        // The one-night notes withhold the green reason; the rising message, last, does not.
        let hasNightNote = !notes.isEmpty
        // Resting heart rate rising: a message only — never a reason, never the colour.
        if let rise = trends.restingHeartRateRise, rise.isRising {
            notes.append(ReadinessFlag(signal: .restingHeartRate, reason: .restingHeartRateRising, value: rise.mean,
                                       usual: rise.usual, nights: rise.days))
        }

        let verdict: ReadinessVerdict
        if restingTier == .wellUp || (restingTier == .up && hrvTier == .low) {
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
                                   learningSignals: learningSignals, shortSleepNoteHours: nil,
                                   restingHeartRateNotInYet: false,
                                   allInUsualRange: flags.isEmpty && !hasNightNote && allMeasured
                                       && strainSignals.isEmpty,
                                   trainingContext: context, strainSignals: strainSignals, notes: notes)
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

    /// The card's reason (or note) for one flag. The rubric's (rule version 3, operator-approved 2026-11-08): "Resting
    /// heart rate up 6 bpm", "Resting heart rate well up — 11 bpm", "HRV 21% below your usual", "HRV down over the last
    /// week", "Sleep 1h 40m under your usual"; its notes "Resting heart rate slightly up — 3 bpm", "Resting heart rate
    /// unusually low — 11 bpm under", "HRV slightly below your usual — 12%", "Resting heart rate rising over the last 5
    /// nights · worth watching" (F3: "nights", 2026-11-08). A record of rule version 1 or 2 keeps its own: "HRV well below your usual", "Resting heart
    /// rate well above your usual", "Sleep well below your usual", "Sleep under 6 hours". Every figure is the whole
    /// number the rubric judged (`ReadinessRubric`), so the words match the colour.
    static func cardReason(_ flag: ReadinessFlag) -> String {
        switch flag.reason {
        case .wellBelowUsual:     return "\(leadingName(flag.signal)) well below your usual"
        case .wellAboveUsual:     return "\(leadingName(flag.signal)) well above your usual"
        case .sleepUnderSixHours: return "Sleep under 6 hours"
        case .restingHeartRateUp:
            return "Resting heart rate up \(restingDelta(flag)) bpm"
        case .restingHeartRateWellUp:
            return "Resting heart rate well up — \(restingDelta(flag)) bpm"
        case .hrvLow:
            return "HRV \(drop(flag))% below your usual"
        case .hrvWeekLow:
            return "HRV down over the last week"
        case .sleepUnderUsual:
            return "Sleep \(ReadinessFormat.duration(minutes: Double(sleepShortfall(flag)))) under your usual"
        case .restingHeartRateSlightlyUp:
            return "Resting heart rate slightly up — \(restingDelta(flag)) bpm"
        case .restingHeartRateUnusuallyLow:
            return "Resting heart rate unusually low — \(abs(restingDelta(flag))) bpm under"
        case .hrvSlightlyLow:
            return "HRV slightly below your usual — \(drop(flag))%"
        case .restingHeartRateRising:
            return "Resting heart rate rising over the last \(ReadinessRubric.risingSlopeDays) nights\(separator)worth watching"
        }
    }

    /// The detail screen's reason (or note) for one flag, with its figures. The rubric's: "Resting heart rate 61 bpm —
    /// up 6 from your usual 55", "HRV 46 ms — 21% below your usual 58 ms", "HRV — averaging 51 ms over 6 nights, 12%
    /// below your usual 58 ms", "Sleep 4h 3m — 1h 40m under your usual 5h 43m", "Resting heart rate 58 bpm — slightly up
    /// from your usual 55", "Resting heart rate 44 bpm — 11 under your usual 55", "Resting heart rate — averaging 59 bpm
    /// over 7 nights, usual 55, rising over the last 5 nights". A record of rule version 1 or 2 keeps its own: "HRV 38 ms —
    /// well below your usual 52 ms", "Sleep 5h 40m — under 6 hours". `format` is the presentation layer's value
    /// formatter; a resting heart rate's usual is the whole number Δ was taken from, without its unit.
    static func detailReason(_ flag: ReadinessFlag, format: (ReadinessSignal, Double) -> String) -> String {
        let reading = "\(leadingName(flag.signal)) \(format(flag.signal, flag.value))"
        let usual = flag.usual ?? flag.value
        let wholeUsual = ReadinessRubric.whole(usual)
        let nights = flag.nights ?? 0
        switch flag.reason {
        case .wellBelowUsual, .wellAboveUsual:
            let way = flag.reason == .wellBelowUsual ? "below" : "above"
            guard let usual = flag.usual else { return "\(reading) — well \(way) your usual" }
            return "\(reading) — well \(way) your usual \(format(flag.signal, usual))"
        case .sleepUnderSixHours:
            return "\(reading) — under 6 hours"
        case .restingHeartRateUp, .restingHeartRateWellUp:
            return "\(reading) — up \(restingDelta(flag)) from your usual \(wholeUsual)"
        case .hrvLow, .hrvSlightlyLow:
            return "\(reading) — \(drop(flag))% below your usual \(format(flag.signal, usual))"
        case .hrvWeekLow:
            return "HRV — averaging \(format(.hrv, flag.value)) over \(nights) nights, \(drop(flag))% below your usual "
                + format(.hrv, usual)
        case .sleepUnderUsual:
            return "\(reading) — \(ReadinessFormat.duration(minutes: Double(sleepShortfall(flag)))) under your usual "
                + format(.sleep, usual)
        case .restingHeartRateSlightlyUp:
            return "\(reading) — slightly up from your usual \(wholeUsual)"
        case .restingHeartRateUnusuallyLow:
            return "\(reading) — \(abs(restingDelta(flag))) under your usual \(wholeUsual)"
        case .restingHeartRateRising:
            return "Resting heart rate — averaging \(format(.restingHeartRate, flag.value)) over \(nights) nights, usual "
                + "\(wholeUsual), rising over the last \(ReadinessRubric.risingSlopeDays) nights"
        }
    }

    /// Δ, P and M from a flag's own figures — the same whole numbers the rubric judged.
    private static func restingDelta(_ flag: ReadinessFlag) -> Int {
        ReadinessRubric.restingDelta(value: flag.value, usual: flag.usual ?? flag.value)
    }

    private static func drop(_ flag: ReadinessFlag) -> Int {
        ReadinessRubric.dropPercent(value: flag.value, usual: flag.usual ?? flag.value) ?? 0
    }

    private static func sleepShortfall(_ flag: ReadinessFlag) -> Int {
        ReadinessRubric.sleepShortfall(valueHours: flag.value, usualHours: flag.usual ?? flag.value)
    }

    /// The card's reasons line: the green reason, or each flag's reason, joined by the middle dot. nil when there is
    /// none to show (no verdict, or a verdict with no reason and no green reason).
    static func cardReasons(_ assessment: ReadinessAssessment) -> String? {
        guard case .verdict = assessment.outcome else { return nil }
        if assessment.allInUsualRange { return allInUsualRange }
        let reasons = assessment.flags.map { cardReason($0) }
        return reasons.isEmpty ? nil : reasons.joined(separator: separator)
    }

    /// The card's notes, one line each, below the suggestion and before "Based on…": a record's old short-sleep note
    /// (rule versions 1–2), then the rubric's notes in their order (resting heart rate rising last). Empty without a
    /// verdict.
    static func cardNotes(_ assessment: ReadinessAssessment) -> [String] {
        guard case .verdict = assessment.outcome else { return [] }
        return [cardShortSleepNote(assessment)].compactMap { $0 } + assessment.notes.map { cardReason($0) }
    }

    /// The detail screen's notes, with their figures, in the card's order. Empty without a verdict.
    static func detailNotes(_ assessment: ReadinessAssessment, format: (ReadinessSignal, Double) -> String) -> [String] {
        guard case .verdict = assessment.outcome else { return [] }
        return [detailShortSleepNote(assessment, format: format)].compactMap { $0 }
            + assessment.notes.map { detailReason($0, format: format) }
    }

    /// The card's old short-sleep note (rule versions 1–2) — "Sleep under 6 hours"; a note, never a reason. nil
    /// without one (`ReadinessAssessment.shortSleepNoteHours`; `assess` never sets it now).
    static func cardShortSleepNote(_ assessment: ReadinessAssessment) -> String? {
        shortSleepNoteFlag(assessment).map { cardReason($0) }
    }

    /// The detail screen's old short-sleep note (rule versions 1–2), with its figure — "Sleep 4h 19m — under 6 hours".
    /// nil without one.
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

    /// "How readiness works" — the detail screen's ⓘ, beside the verdict: nine paragraphs, operator-approved
    /// 2026-11-08 (the rubric; paragraphs 1 and 6 again for F3, the night-time resting heart rate); paragraph 7, signs
    /// of strain, is the one approved 2026-10-29, unchanged.
    static let howItWorksTitle = "How readiness works"
    static let howItWorksParagraphs = [
        "Readiness compares last night's sleep, HRV and resting heart rate with your own usual — the middle value of your last 60 days. Resting heart rate is your calmest 30 minutes while asleep.",
        "Resting heart rate: within 2 bpm of your usual is normal. 3–4 bpm up is noted. 5–9 bpm up suggests taking it easier. 10 or more up — common when you're getting ill — suggests rest.",
        "HRV is the small variation in time between heartbeats; higher than your usual means you've recovered well. Up to 9% below usual is normal. 10–19% below is noted. 20% or more below, or a week averaging 10% or more below, suggests taking it easier.",
        "Sleep counts only when you slept 90 minutes or more under your usual.",
        "Ready to train: nothing past those limits. Take it easier: one thing past them. Rest today: resting heart rate 10 or more up, or 5 or more up together with HRV 20% or more below.",
        "Trends: when your resting heart rate has been rising over the last 5 nights and averages 3 bpm or more above usual, \(AppName.full) tells you. It's worth watching, but it doesn't change the colour.",
        "Signs of strain: when two or more of resting heart rate, HRV, respiratory rate and wrist temperature stay off your usual for several nights, \(AppName.full) says so — and the card is at least Take it easier.",
        "\(AppName.full) needs 14 days of data to learn your normal. Everything is worked out on your iPhone.",
        "These are signs, not a diagnosis. If you feel unwell, rest. Chest pain, fainting, or a resting heart rate above 100 at rest — see a doctor."
    ]

    /// "a", "a and b", "a, b and c".
    private static func list(_ items: [String]) -> String {
        guard items.count > 1 else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " and " + (items.last ?? "")
    }
}
