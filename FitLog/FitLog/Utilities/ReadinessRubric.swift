import Foundation

// MARK: - The readiness rubric (Phase 5.4, 2026-11-08) — PURE, no HealthKit, no SwiftData
//
// LOCKED (docs/features/healthkit.md HK15, as amended 2026-11-08): the core signals — sleep, HRV and resting heart
// rate — are each judged against their usual (the 60-day median, HK6) on the WHOLE NUMBERS the card shows, so what the
// card reads and what decides its colour can never disagree:
// - resting heart rate: Δ = round(last night) − round(usual), whole bpm. ≥ +10 Well up · +5…+9 Up · +3…+4 Slightly up
//   (a note) · −9…+2 Normal · ≤ −10 Unusually low (a note);
// - HRV: P = the whole-percent drop from usual. ≥ 20 Low · 10…19 Slightly low (a note) · ≤ 9 Normal; and the week
//   trend — the mean of the last 7 sleep days' night values (at least 3) — counts when its whole-percent drop is ≥ 10;
// - sleep: M = round(usual minutes) − round(last night's minutes); counts at M ≥ 90, otherwise never a reason or note;
// - resting heart rate rising: a 7-day mean (at least 4 days) ≥ usual + 3 bpm AND a 5-day least-squares slope (at
//   least 4 days) ≥ +0.5 bpm/day, on the exact values — a message only, never the colour.
// Every "half" rounds away from zero (`Double.rounded()`). The verdict that reads these lives in `ReadinessVerdict.swift`;
// the arrow tint reads `countsWorse` (`ReadinessArrowTint`).

/// Resting heart rate's tier for one night, from Δ in whole bpm.
nonisolated enum RestingHeartRateTier: Equatable {
    case wellUp
    case up
    case slightlyUp
    case normal
    case unusuallyLow
}

/// HRV's tier for one night, from P, its whole-percent drop.
nonisolated enum HRVTier: Equatable {
    case low
    case slightlyLow
    case normal
}

/// HRV over the last week against its usual: the mean of the night values of the last
/// `ReadinessRubric.hrvWeekNights` sleep days, ending last night.
nonisolated struct HRVWeekTrend: Equatable {
    /// The mean of the nights with a value, in ms.
    let mean: Double
    /// How many of the sleep days had a value.
    let nights: Int
    /// The usual (the 60-day median), in ms.
    let usual: Double

    /// The whole-percent drop of the mean from usual (a rise gives ≤ 0).
    var dropPercent: Int { ReadinessRubric.dropPercent(value: mean, usual: usual) ?? 0 }
    /// Whether the week counts toward Take it easier.
    var counts: Bool { dropPercent >= ReadinessRubric.hrvWeekDropPercent }
}

/// Resting heart rate over the last days against its usual, on the exact values.
nonisolated struct RestingHeartRateRise: Equatable {
    /// The mean of the night values (F3) over the last `ReadinessRubric.risingMeanDays` sleep days, in bpm.
    let mean: Double
    /// How many of those days had a value.
    let days: Int
    /// The usual (the 60-day median), in bpm.
    let usual: Double
    /// The least-squares slope of the last `ReadinessRubric.risingSlopeDays` days' values, in bpm per day.
    let slope: Double
    /// How many of those days had a value.
    let slopeDays: Int

    /// The message shows: the mean at least 3 bpm above usual AND the slope at least +0.5 bpm a day.
    var isRising: Bool {
        mean >= usual + ReadinessRubric.risingMeanAboveUsual - ReadinessRubric.exactTolerance
            && slope >= ReadinessRubric.risingMinimumSlope - ReadinessRubric.exactTolerance
    }
}

/// What the rubric reads from the HISTORIES rather than last night alone — the HRV week trend and resting heart rate
/// rising. Computed by `ReadinessRubric.trends` from the same histories a refresh builds; nil where it can't be.
nonisolated struct ReadinessTrends: Equatable {
    let hrvWeek: HRVWeekTrend?
    let restingHeartRateRise: RestingHeartRateRise?

    static let none = ReadinessTrends(hrvWeek: nil, restingHeartRateRise: nil)
}

nonisolated enum ReadinessRubric {
    // Resting heart rate, in whole bpm above (+) or below (−) usual.
    static let restingWellUpDelta = 10
    static let restingUpDelta = 5
    static let restingSlightlyUpDelta = 3
    static let restingUnusuallyLowDelta = -10

    // HRV, the whole-percent drop from usual.
    static let hrvLowPercent = 20
    static let hrvSlightlyLowPercent = 10
    static let hrvWeekDropPercent = 10
    static let hrvWeekNights = 7
    static let hrvWeekMinimumNights = 3

    // Sleep, whole minutes under usual.
    static let sleepShortfallMinutes = 90

    // Resting heart rate rising.
    static let risingMeanDays = 7
    static let risingMeanMinimumDays = 4
    static let risingMeanAboveUsual = 3.0
    static let risingSlopeDays = 5
    static let risingSlopeMinimumDays = 4
    static let risingMinimumSlope = 0.5
    /// The allowance on "at least" for the exact comparisons, so a mean of exactly usual + 3 or a slope of exactly 0.5
    /// counts where floating-point arithmetic lands a hair short.
    static let exactTolerance = 1e-9

    // MARK: Whole numbers, as the card shows them

    /// A figure as the card shows it, in whole units — `Double.rounded()`, half away from zero. Never traps: a figure
    /// that isn't finite reads as 0 and one beyond ±1e9 is clamped there (`assess` judges only finite figures, and a
    /// stored record's are finite — JSON can't hold any other).
    static func whole(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        return Int(min(max(value, -1e9), 1e9).rounded())
    }

    /// Whether a figure can be judged: finite.
    static func isJudgeable(_ value: Double) -> Bool { value.isFinite }

    /// Δ: last night's resting heart rate minus its usual, each rounded to whole bpm first.
    static func restingDelta(value: Double, usual: Double) -> Int { whole(value) - whole(usual) }

    /// P: the whole-percent drop of `value` from `usual` — Int(((usual − value) ÷ usual × 100).rounded()). A rise gives
    /// ≤ 0. nil for a usual of 0 or less, or a figure that isn't finite.
    static func dropPercent(value: Double, usual: Double) -> Int? {
        guard usual > 0, value.isFinite, usual.isFinite else { return nil }
        let percent = (usual - value) / usual * 100
        return percent.isFinite ? whole(percent) : nil
    }

    /// M: the usual's minutes minus last night's, each rounded to whole minutes first (sleep is carried in hours).
    static func sleepShortfall(valueHours: Double, usualHours: Double) -> Int {
        whole(usualHours * 60) - whole(valueHours * 60)
    }

    // MARK: Tiers

    static func restingTier(delta: Int) -> RestingHeartRateTier {
        if delta >= restingWellUpDelta { return .wellUp }
        if delta >= restingUpDelta { return .up }
        if delta >= restingSlightlyUpDelta { return .slightlyUp }
        if delta <= restingUnusuallyLowDelta { return .unusuallyLow }
        return .normal
    }

    static func hrvTier(dropPercent: Int) -> HRVTier {
        if dropPercent >= hrvLowPercent { return .low }
        if dropPercent >= hrvSlightlyLowPercent { return .slightlyLow }
        return .normal
    }

    /// Whether last night's sleep counts toward Take it easier: M ≥ 90.
    static func sleepCounts(valueHours: Double, usualHours: Double) -> Bool {
        sleepShortfall(valueHours: valueHours, usualHours: usualHours) >= sleepShortfallMinutes
    }

    /// Whether a core signal's reading COUNTS in its worse direction — resting heart rate Up or Well up, HRV Low, sleep
    /// M ≥ 90 — from a measured deviation's own value and usual. nil for any other signal (its arrow keeps the band
    /// rule) and for a deviation that isn't measured. The HRV week trend never tints the arrow: a row is one night.
    static func countsWorse(_ deviation: SignalDeviation) -> Bool? {
        guard deviation.status == .measured, let value = deviation.value, let usual = deviation.baseline,
              isJudgeable(value), isJudgeable(usual) else {
            return nil
        }
        switch deviation.signal {
        case .restingHeartRate:
            let tier = restingTier(delta: restingDelta(value: value, usual: usual))
            return tier == .up || tier == .wellUp
        case .hrv:
            return dropPercent(value: value, usual: usual).map { hrvTier(dropPercent: $0) == .low } ?? false
        case .sleep:
            return sleepCounts(valueHours: value, usualHours: usual)
        case .respiratoryRate, .wristTemperature, .activeEnergy, .exerciseTime, .bloodOxygen, .steps:
            return nil
        }
    }

    // MARK: Trends, from the histories

    /// The HRV week trend and resting heart rate rising from their histories (PURE) — the per-sleep-day HRV night
    /// history and the night-time resting heart rate history a refresh builds, each dated at the start of its day. Each
    /// is judged against its usual from the SAME history (`ReadinessLogic.baseline`, HK6); without a usual, or with too
    /// few days, it is nil.
    static func trends(hrv: [ReadingSample]?, restingHeartRate: [ReadingSample]?,
                       asOf: Date, calendar: Calendar) -> ReadinessTrends {
        ReadinessTrends(hrvWeek: hrv.flatMap { hrvWeekTrend(history: $0, asOf: asOf, calendar: calendar) },
                        restingHeartRateRise: restingHeartRate.flatMap {
                            restingHeartRateRise(history: $0, asOf: asOf, calendar: calendar)
                        })
    }

    /// HRV's mean over the last `hrvWeekNights` sleep days, ending last night (today's sleep day and the six before),
    /// at or before `asOf`, against its usual. nil without a usual or with fewer than `hrvWeekMinimumNights` nights.
    static func hrvWeekTrend(history: [ReadingSample], asOf: Date, calendar: Calendar) -> HRVWeekTrend? {
        guard let usual = ReadinessLogic.baseline(history: history, asOf: asOf, calendar: calendar).baseline else {
            return nil
        }
        let nights = dailyValues(history, days: hrvWeekNights, asOf: asOf, calendar: calendar)
        guard nights.count >= hrvWeekMinimumNights else { return nil }
        let mean = nights.map(\.value).reduce(0, +) / Double(nights.count)
        guard mean.isFinite else { return nil }
        return HRVWeekTrend(mean: mean, nights: nights.count, usual: usual)
    }

    /// Resting heart rate's mean over the last `risingMeanDays` days (today and the six before) and its least-squares
    /// slope over the last `risingSlopeDays` (today and the four before), on the exact values, against its usual. nil
    /// without a usual, or with fewer than `risingMeanMinimumDays` / `risingSlopeMinimumDays` days with a value.
    static func restingHeartRateRise(history: [ReadingSample], asOf: Date, calendar: Calendar) -> RestingHeartRateRise? {
        guard let usual = ReadinessLogic.baseline(history: history, asOf: asOf, calendar: calendar).baseline else {
            return nil
        }
        let week = dailyValues(history, days: risingMeanDays, asOf: asOf, calendar: calendar)
        let recent = dailyValues(history, days: risingSlopeDays, asOf: asOf, calendar: calendar)
        guard week.count >= risingMeanMinimumDays, recent.count >= risingSlopeMinimumDays,
              let slope = leastSquaresSlope(recent) else {
            return nil
        }
        let mean = week.map(\.value).reduce(0, +) / Double(week.count)
        guard mean.isFinite else { return nil }
        return RestingHeartRateRise(mean: mean, days: week.count, usual: usual, slope: slope, slopeDays: recent.count)
    }

    /// One value per day over the last `days` days ending on `asOf`'s day (each day's own mean if it holds more than
    /// one), at or before `asOf`, with the day's offset from the window's first day — the x of the slope.
    static func dailyValues(_ history: [ReadingSample], days: Int, asOf: Date,
                            calendar: Calendar) -> [(day: Int, value: Double)] {
        let today = calendar.startOfDay(for: asOf)
        guard let first = calendar.date(byAdding: .day, value: -(days - 1), to: today) else { return [] }
        let inWindow = history.filter { sample in
            let day = calendar.startOfDay(for: sample.date)
            return day >= first && day <= today && sample.date <= asOf
        }
        let byDay = Dictionary(grouping: inWindow) { calendar.startOfDay(for: $0.date) }
        return byDay.compactMap { day, samples in
            guard let offset = calendar.dateComponents([.day], from: first, to: day).day else { return nil }
            return (offset, samples.map(\.value).reduce(0, +) / Double(samples.count))
        }
        .sorted { $0.day < $1.day }
    }

    /// The least-squares slope of value on day; nil with fewer than two distinct days.
    static func leastSquaresSlope(_ points: [(day: Int, value: Double)]) -> Double? {
        guard points.count >= 2 else { return nil }
        let n = Double(points.count)
        let meanX = points.map { Double($0.day) }.reduce(0, +) / n
        let meanY = points.map(\.value).reduce(0, +) / n
        let sxx = points.map { pow(Double($0.day) - meanX, 2) }.reduce(0, +)
        guard sxx > 0 else { return nil }
        let sxy = points.map { (Double($0.day) - meanX) * ($0.value - meanY) }.reduce(0, +)
        let slope = sxy / sxx
        return slope.isFinite ? slope : nil
    }
}
