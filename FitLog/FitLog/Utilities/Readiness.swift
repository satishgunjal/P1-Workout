import Foundation

// MARK: - Readiness value types + PURE logic layer
//
// This file is the LOGIC layer for the readiness feature (v2 Phase 2 Stage 2).
// It is deliberately FREE of any HealthKit dependency (no `import HealthKit`), so
// the baseline math, the missing-data-state selection, and each signal's
// DEVIATION from its usual (the robust spread, the signal's polarity, the
// standardized distance — Phase 5.4 slice 1) are unit-testable without a live
// Health store. The FETCH layer (HealthKitManager) reads raw Health samples and
// daily values; `ReadinessEngine` calls these pure functions on them, off the main
// thread — so they and the types they name are `nonisolated` (the app target's
// default isolation is the main actor).
//
// LOCKED (docs/features/healthkit.md HK3, as amended 2026-11-01): read-only, and a raw Health reading is NEVER
// stored. These are plain in-memory value types for display; no @Model, no SwiftData, no UserDefaults here. The one
// stored thing is the card's daily summary (`ReadinessDay`, written by `ReadinessHistoryStore`).

/// The nine readiness signals (front triad first, then show-more).
nonisolated enum ReadinessSignal: String, CaseIterable, Identifiable {
    case sleep
    case hrv
    case restingHeartRate
    case respiratoryRate
    case wristTemperature
    case activeEnergy
    case exerciseTime
    case bloodOxygen
    case steps

    var id: String { rawValue }

    /// The "last night / today" window this signal is read over. Recovery signals
    /// are read for LAST NIGHT; load/activity signals are read for YESTERDAY (the
    /// most recent full day). See docs/features/healthkit.md.
    nonisolated enum Window {
        /// The reading for the night ending on `asOf`'s morning.
        case lastNight
        /// The total for the previous full calendar day.
        case yesterday
    }

    var window: Window {
        switch self {
        case .sleep, .hrv, .restingHeartRate, .respiratoryRate, .wristTemperature, .bloodOxygen:
            return .lastNight
        case .activeEnergy, .exerciseTime, .steps:
            return .yesterday
        }
    }

    var displayName: String {
        switch self {
        case .sleep:            return "Sleep"
        case .hrv:              return "HRV"
        case .restingHeartRate: return "Resting Heart Rate (asleep)"
        case .respiratoryRate:  return "Respiratory Rate"
        case .wristTemperature: return "Wrist Temperature"
        case .activeEnergy:     return "Active Energy"
        case .exerciseTime:     return "Exercise Time"
        case .bloodOxygen:      return "Blood Oxygen"
        case .steps:            return "Steps"
        }
    }

    /// Display unit string. Storage/logic values are already in this unit (the
    /// FETCH layer converts from the HK unit). NOTE: wrist temperature is carried in
    /// °C; any °F display conversion is Stage 3's job, not this layer's.
    var unit: String {
        switch self {
        case .sleep:            return "h"
        case .hrv:              return "ms"
        case .restingHeartRate: return "bpm"
        case .respiratoryRate:  return "br/min"
        case .wristTemperature: return "°C"
        case .activeEnergy:     return "kcal"
        case .exerciseTime:     return "min"
        case .bloodOxygen:      return "%"
        case .steps:            return "steps"
        }
    }

    /// Whether the signal needs an Apple Watch to be produced at all (drives the
    /// state-4 explanatory copy). Sleep and steps can come from iPhone.
    var isWatchDependent: Bool {
        switch self {
        case .sleep, .steps:
            return false
        case .hrv, .restingHeartRate, .respiratoryRate, .wristTemperature, .bloodOxygen, .activeEnergy, .exerciseTime:
            return true
        }
    }

    /// Which way of moving from usual is the WORSE one (docs/features/healthkit.md "Baseline and the four states").
    /// The ONE polarity table: the rows' arrow tint reads it, through `ReadinessArrowTint`, in the view layer.
    var polarity: ReadinessPolarity {
        switch self {
        case .sleep, .hrv, .bloodOxygen:               return .lowerIsWorse
        case .restingHeartRate:                        return .higherIsWorse
        case .respiratoryRate, .wristTemperature:      return .eitherWay
        case .activeEnergy, .exerciseTime, .steps:     return .contextual
        }
    }

    /// The smallest spread the deviation may use, at the signal's measurement resolution, in the signal's unit
    /// (HRV: on the natural-log scale its spread is computed on). It stops a signal whose 60 days barely vary
    /// (a MAD of 0) from turning a one-step change into an endless distance. Resting heart rate's is 2 bpm (raised
    /// from 1 bpm, 2026-11-05, on Apple's whole-bpm daily value, whose spread had fallen to ~1.5 bpm; kept for the
    /// night-time measure, F3). The ONE floor — the single-day deviation and signs of strain both read it through
    /// `spread`.
    var spreadFloor: Double {
        switch self {
        case .sleep:            return 1.0 / 60.0   // 1 minute, in hours
        case .hrv:              return 0.02         // ln units — about 1 ms at a 50 ms usual
        case .restingHeartRate: return 2.0          // bpm
        case .respiratoryRate:  return 0.5          // br/min
        case .wristTemperature: return 0.1          // °C
        case .activeEnergy:     return 1.0          // kcal
        case .exerciseTime:     return 1.0          // min
        case .bloodOxygen:      return 0.5          // %
        case .steps:            return 1.0          // steps
        }
    }

    /// Whether the spread and the distance are computed on ln(value). HRV is right-skewed, so a change is read
    /// as a ratio; its baseline (the median) is the same either way.
    var spreadUsesLogScale: Bool { self == .hrv }

    /// Whether "percent of usual" means anything: not for wrist temperature, whose °C has no true zero.
    var hasMeaningfulPercentOfUsual: Bool { self != .wristTemperature }

    /// The one quiet explanatory line for state 4 (no reading found at all). An empty
    /// read is AMBIGUOUS — it can mean the device can't produce the signal, the data
    /// type is off for FitLog in Settings, or a query failed — so the copy must NOT
    /// assert a single hardware cause. It states the requirements and points to
    /// Settings so the user can check. (Sleep/steps can come from iPhone, so they get
    /// their own copy.) A night signal with readings but no sleep tracked has its own copy instead
    /// (`needsSleepTrackingCopy`, through `SignalDisplayState.unavailableCopy`, which the rows read).
    var unavailableCopy: String {
        switch self {
        case .sleep:
            return "No sleep data yet. Track sleep with Apple Watch or bedtime on iPhone."
        case .steps:
            return "No step data yet."
        default:
            return "No data. Needs Apple Watch and this type on in Settings > Health."
        }
    }

    /// The state-4 copy of a night signal (HRV, respiratory rate, blood oxygen) that HAS readings in its 60-day
    /// history but no sleep tracked in it (operator-approved wording, 2026-10-27): its readings exist, but a night's
    /// value needs a night's sleep (HK14). The same case arises when FitLog's Sleep access is off or the sleep read
    /// fails, so the copy names both.
    static let needsSleepTrackingCopy = "Needs sleep tracking on Apple Watch and Sleep on in Settings"
}

/// One raw reading reduced to a single value at a point in time. Value type; no
/// HealthKit dependency. For daily-aggregated signals the FETCH layer emits one
/// `ReadingSample` per day (dated at that day).
nonisolated struct ReadingSample: Equatable {
    let value: Double
    let date: Date
}

/// One RAW Health reading — a single quantity sample, not a daily statistic — for the night signals (HRV,
/// respiratory rate, blood oxygen). `date` is the sample's START date: the reading is taken to happen then, and it
/// counts toward a night only if that moment lies inside the night's asleep union (`ReadinessLogic.nightValue`).
/// Value type; no HealthKit dependency.
nonisolated struct RawSample: Equatable {
    let value: Double
    let date: Date
}

/// One asleep segment (start…end) from sleep analysis. The FETCH layer filters to
/// asleep states only and hands the raw segments to `ReadinessEngine`; `ReadinessLogic` counts the
/// asleep time in each 6 PM-to-6 PM SLEEP DAY (`ReadinessLogic.sleepDayAsleepHours`).
nonisolated struct SleepSegment: Equatable {
    let start: Date
    let end: Date

    var duration: TimeInterval { end.timeIntervalSince(start) }
}

/// Card-level access state shared by BOTH readiness entry points (the Today card and
/// the Settings "Apple Health" card). Derived once on `HealthKitManager` from the
/// already-fetched signals — there is no second query path. Plain value type (no
/// HealthKit import) so it lives with the other readiness types.
enum ReadinessAccessState: Equatable {
    case unavailable   // device can't provide Health at all
    case notConnected  // never asked → show the Connect prompt (opens the primer)
    case loading       // asked + available, first refresh not yet done
    case accessOff     // asked + refreshed, but every triad signal is empty (likely no read access)
    case connected     // show readiness
}

/// Exactly the four LOCKED missing-data states (docs/features/healthkit.md #7).
/// A missing reading is NEVER 0 — absence is a state, not a zero value.
nonisolated enum ReadinessDataState: Equatable {
    /// (1) value present AND a baseline exists.
    case valueWithBaseline
    /// (2) value present, but < 14 days of history so no baseline yet.
    case valueNoBaseline
    /// (3) no reading in the last-night/today window, but the signal exists in history.
    case noReadingLastNight
    /// (4) the signal is absent entirely across the lookback (device can't produce it).
    case signalUnavailable
}

/// Which way of moving from usual is the worse one (`ReadinessSignal.polarity`).
nonisolated enum ReadinessPolarity: Equatable {
    /// Below usual is the worse way (sleep, HRV, blood oxygen).
    case lowerIsWorse
    /// Above usual is the worse way (resting heart rate).
    case higherIsWorse
    /// A move either way is worth noticing (respiratory rate, wrist temperature).
    case eitherWay
    /// Neither way is worse in itself — it depends on the day (active energy, exercise time, steps).
    case contextual
}

/// The plain display-state value type produced per signal. DATA ONLY — it carries
/// no arrow/color/good-bad judgment; the signal's polarity and its deviation from
/// usual live beside it, in `ReadinessSignal.polarity` and `SignalDeviation`.
nonisolated struct SignalDisplayState: Identifiable, Equatable {
    let signal: ReadinessSignal
    /// The current reading (nil in states 3 and 4). May legitimately be 0.
    let value: Double?
    let unit: String
    /// The 60d median baseline. Non-nil ONLY in state 1 (value + baseline).
    let baseline: Double?
    /// Distinct days of data within the trailing baseline window.
    let sampleDays: Int
    let state: ReadinessDataState
    /// Date of the most recent reading available (nil only when there is no history).
    let lastReadingDate: Date?
    /// True only in state 4, for a night signal with readings but no sleep tracked in its 60-day history
    /// (`ReadinessLogic.needsSleepTracking`).
    var needsSleepTracking = false

    var id: String { signal.id }

    /// The state-4 copy the rows show: `ReadinessSignal.needsSleepTrackingCopy` for a night signal with readings but
    /// no sleep tracked (`needsSleepTracking`); every other case, the signal's own `unavailableCopy`.
    var unavailableCopy: String {
        needsSleepTracking ? ReadinessSignal.needsSleepTrackingCopy : signal.unavailableCopy
    }
}

/// How far a signal's current reading sits from its usual (Phase 5.4 slice 1). Built FROM a
/// `SignalDisplayState` (`ReadinessLogic.deviation(from:history:asOf:calendar:)`), so the two never disagree: a
/// deviation is MEASURED only in display state 1. Every number is nil unless `status == .measured`. No screen
/// reads it yet.
nonisolated struct SignalDeviation: Identifiable, Equatable {
    nonisolated enum Status: Equatable {
        /// State 1, and every number below is finite.
        case measured
        /// State 2: a reading, but fewer than 14 days of history.
        case noBaseline(sampleDays: Int)
        /// State 3: no current reading, though the signal has history.
        case noReading
        /// State 4: no reading and no history.
        case unavailable
        /// State 1, but the spread or the distance isn't a finite number — only a non-finite input reaches it,
        /// since every spread floor is positive.
        case noSpread
    }

    let signal: ReadinessSignal
    let status: Status
    /// The current reading, in the signal's unit (it may be 0 — a real reading, HK12).
    let value: Double?
    /// The 60-day median (HK6) — the same figure `SignalDisplayState.baseline` holds.
    let baseline: Double?
    /// The robust spread over the same days: MAD × 1.4826, never below `ReadinessSignal.spreadFloor`. HRV: on ln.
    let spread: Double?
    /// value − baseline, signed, in the signal's unit.
    let delta: Double?
    /// value ÷ baseline × 100; nil for wrist temperature and for a baseline of 0 or less.
    let percentOfUsual: Double?
    /// (value − baseline) ÷ spread — signed robust standard deviations from usual. HRV: ln(value) − ln(baseline).
    let distance: Double?

    var polarity: ReadinessPolarity { signal.polarity }
    var id: String { signal.id }
}

/// The way a strain signal moves when the body is under strain (HK16): resting heart rate, respiratory rate and wrist
/// temperature UP, HRV DOWN. For strain only — it is not the signal's polarity, which the arrow tint reads, so
/// respiratory rate's and wrist temperature's arrows stay grey.
nonisolated enum StrainDirection: Equatable {
    case up
    case down
}

/// One strain signal's last `ReadinessLogic.strainWindowNights` sleep days against its usual (Phase 5.4 slice 3b,
/// HK16) — built only when the signal can be counted: a baseline and a spread (HK6) and at least
/// `ReadinessLogic.strainMinimumNights` nights with a reading.
nonisolated struct StrainSignalReading: Equatable {
    let signal: ReadinessSignal
    let direction: StrainDirection
    /// The mean of its nights' readings in the window, in the signal's unit.
    let mean: Double
    /// How many sleep days in the window had a reading.
    let nights: Int
    /// The HK6 usual — the 60-day median — and slice 1's spread (HRV: on ln).
    let usual: Double
    let spread: Double
    /// (mean − usual) ÷ spread, signed; HRV: ln(mean) − ln(usual), as the deviation computes it.
    let distance: Double
    /// Beyond `ReadinessLogic.strainBand` in `direction` — the edge is inside the band.
    let isOff: Bool
}

/// The signs-of-strain check over several nights (HK16): every strain signal that could be counted, and which are off.
nonisolated struct ReadinessStrain: Equatable {
    /// Each strain signal that could be counted, in `ReadinessLogic.strainSignals` order.
    let counted: [StrainSignalReading]

    /// The counted signals beyond the band in their strain direction.
    var offSignals: [StrainSignalReading] { counted.filter(\.isOff) }
    /// Signs of strain: `ReadinessLogic.strainMinimumSignals` (two) or more signals off.
    var isStrain: Bool { offSignals.count >= ReadinessLogic.strainMinimumSignals }

    static let none = ReadinessStrain(counted: [])
}

nonisolated extension ReadinessSignal {
    /// The way this signal moves under strain (HK16); nil for a signal the strain check doesn't read.
    var strainDirection: StrainDirection? {
        switch self {
        case .restingHeartRate, .respiratoryRate, .wristTemperature: return .up
        case .hrv:                                                   return .down
        case .sleep, .activeEnergy, .exerciseTime, .bloodOxygen, .steps: return nil
        }
    }
}

// MARK: - Pure logic

nonisolated enum ReadinessLogic {
    /// Trailing window and minimum-days floor for the baseline (LOCKED).
    static let baselineWindowDays = 60
    static let baselineMinimumDays = 14
    /// The hour, in the calendar's time zone, at which one SLEEP DAY ends and the next begins (LOCKED,
    /// amended 2026-10-10): the sleep day for date D runs from 6 PM on D-1 to 6 PM on D.
    static let sleepDayBoundaryHour = 18
    /// How far before the first history sleep day's 6 PM start the sleep FETCH reaches, so a sample that
    /// starts before that 6 PM but runs into it is never missed (the fetch filters on START date).
    static let sleepFetchMargin: TimeInterval = 24 * 3600
    /// Before this hour (local, in the injected calendar), a core signal with no reading yet in today's sleep day
    /// but one in the previous sleep day is WAITING for the Watch to sync, not missing (`isWaiting`).
    static let waitingCutoffHour = 12
    /// The core signals that can be waiting: sleep and HRV. Resting heart rate never waits (F3, 2026-11-08): the
    /// night-time resting heart rate arrives with the sleep stages.
    static let waitingSignals: Set<ReadinessSignal> = [.sleep, .hrv]

    /// Every signal's CURRENT reading out of its `history` — the one selector `ReadinessEngine` uses (PURE): `latest`,
    /// over the signal's window. "Last night" always means the current sleep day, never yesterday's figure (HK14):
    /// - sleep, HRV, respiratory rate, blood oxygen, wrist temperature, resting heart rate: the history point of TODAY's
    ///   sleep day (their histories are per sleep day, dated at the waking day — `sleepHistory`, `nightHistory`,
    ///   `sleepDayHistory`, `ReadinessNightHeartRate.history`); for sleep it equals `lastNightAsleepHours`;
    /// - the three `.yesterday` signals: the previous calendar day's value.
    /// No point for today → nil, never an earlier day's value and never 0.
    static func currentReading(
        for signal: ReadinessSignal,
        history: [ReadingSample],
        asOf: Date,
        calendar: Calendar
    ) -> ReadingSample? {
        latest(from: history, window: signal.window, asOf: asOf, calendar: calendar)
    }

    /// Pick the current-window reading out of a per-day `history` (PURE — no HealthKit), through `currentReading`.
    /// - `.lastNight`: the point dated on `asOf`'s day — today's sleep day (every per-sleep-day history is dated at
    ///   the waking day's start). There is no lookback: a point
    ///   dated yesterday is the PRIOR night, never "last night" → nil, and the caller shows "no reading last night".
    /// - `.yesterday`: the sample bucketed to the previous full calendar day (daily
    ///   totals like steps / active energy / exercise time).
    /// A missing reading returns nil — never fabricated as 0.
    static func latest(
        from history: [ReadingSample],
        window: ReadinessSignal.Window,
        asOf: Date,
        calendar: Calendar
    ) -> ReadingSample? {
        switch window {
        case .lastNight:
            return history.first { calendar.isDate($0.date, inSameDayAs: asOf) && $0.date <= asOf }
        case .yesterday:
            let startOfToday = calendar.startOfDay(for: asOf)
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday) else { return nil }
            return history.first { calendar.isDate($0.date, inSameDayAs: yesterday) }
        }
    }

    /// Whether a core signal (`waitingSignals`) is WAITING for last night's data rather than missing it: it has no
    /// reading in today's sleep day (display state 3), its most recent reading is from the PREVIOUS sleep day, and
    /// `asOf` is before `waitingCutoffHour` (noon) in `calendar`. Otherwise a state-3 signal reads as "no reading
    /// last night". A card-level outcome (Phase 5.4 slice 2b); the four display states (HK7) are unchanged. Every
    /// history point of the core signals is dated at the start of its sleep day, so the previous sleep day is the
    /// calendar day before `asOf`'s.
    static func isWaiting(_ display: SignalDisplayState, asOf: Date, calendar: Calendar) -> Bool {
        guard waitingSignals.contains(display.signal),
              display.state == .noReadingLastNight,
              let lastReading = display.lastReadingDate,
              calendar.component(.hour, from: asOf) < waitingCutoffHour,
              let previousDay = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: asOf)) else {
            return false
        }
        return calendar.isDate(lastReading, inSameDayAs: previousDay)
    }

    /// Median of a value list. nil for an empty list. Even count → mean of the two
    /// middle values; odd count → the middle value.
    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let n = sorted.count
        if n % 2 == 1 { return sorted[n / 2] }
        return (sorted[n / 2 - 1] + sorted[n / 2]) / 2.0
    }

    /// The in-window values behind both the baseline and the spread — ONE filter, so the two always use the same
    /// days: the samples dated after `asOf` − `baselineWindowDays` and at or before `asOf`, plus their DISTINCT
    /// calendar-day count. nil only if the window start can't be computed.
    static func baselineWindow(
        history: [ReadingSample],
        asOf: Date,
        calendar: Calendar
    ) -> (values: [Double], sampleDays: Int)? {
        guard let windowStart = calendar.date(byAdding: .day, value: -baselineWindowDays, to: asOf) else {
            return nil
        }
        let inWindow = history.filter { $0.date > windowStart && $0.date <= asOf }
        let distinctDays = Set(inWindow.map { calendar.startOfDay(for: $0.date) })
        return (inWindow.map(\.value), distinctDays.count)
    }

    /// Baseline over the trailing `baselineWindowDays` of `history` as of `asOf`:
    /// the MEDIAN of in-window values, but only if at least `baselineMinimumDays`
    /// DISTINCT calendar days have data. Under the floor → baseline is nil.
    /// Returns the baseline (or nil) plus the distinct-day count for display.
    static func baseline(
        history: [ReadingSample],
        asOf: Date,
        calendar: Calendar
    ) -> (baseline: Double?, sampleDays: Int) {
        guard let window = baselineWindow(history: history, asOf: asOf, calendar: calendar) else { return (nil, 0) }
        guard window.sampleDays >= baselineMinimumDays else { return (nil, window.sampleDays) }
        return (median(window.values), window.sampleDays)
    }

    // MARK: - Deviation from usual (Phase 5.4 slice 1 — HK6 as amended 2026-10-25)

    /// The factor that turns a median absolute deviation into a robust standard deviation (for normal data).
    static let madToStandardDeviation = 1.4826
    /// The band for a SINGLE day: a reading more than this many robust standard deviations from usual stands out.
    /// The engine returns the continuous distance; nothing reads this yet.
    static let singleDayDeviationBand = 1.0
    /// HRV values below this (ms) are raised to it before the log, so a 0 reading (HK12) has a finite logarithm.
    static let hrvLogInputFloorMs = 1.0

    /// The median absolute deviation: the median of |x − median(x)|. nil for an empty list.
    static func medianAbsoluteDeviation(_ values: [Double]) -> Double? {
        guard let center = median(values) else { return nil }
        return median(values.map { abs($0 - center) })
    }

    /// The scale a signal's spread and distance are computed on: ln for HRV (with `hrvLogInputFloorMs`), else
    /// the value itself.
    static func spreadScale(_ value: Double, for signal: ReadinessSignal) -> Double {
        signal.spreadUsesLogScale ? log(max(value, hrvLogInputFloorMs)) : value
    }

    /// The robust SPREAD of `signal` over the SAME in-window values and 14-day floor as `baseline` — the MAD × 1.4826,
    /// on ln(value) for HRV — never below `signal.spreadFloor`. nil under the floor, or when it isn't finite.
    static func spread(
        signal: ReadinessSignal,
        history: [ReadingSample],
        asOf: Date,
        calendar: Calendar
    ) -> Double? {
        guard let window = baselineWindow(history: history, asOf: asOf, calendar: calendar),
              window.sampleDays >= baselineMinimumDays,
              let mad = medianAbsoluteDeviation(window.values.map { spreadScale($0, for: signal) }) else {
            return nil
        }
        let spread = max(mad * madToStandardDeviation, signal.spreadFloor)
        return spread.isFinite ? spread : nil
    }

    /// The deviation behind a display state, built ON it so the two never disagree: measured only in state 1, with
    /// the state's own value and baseline and the spread of the same `history` the state was built from. A 0 is a
    /// real reading (HK12); today's reading is part of its own baseline, as in `displayState`.
    static func deviation(
        from display: SignalDisplayState,
        history: [ReadingSample],
        asOf: Date,
        calendar: Calendar
    ) -> SignalDeviation {
        let signal = display.signal
        func unmeasured(_ status: SignalDeviation.Status) -> SignalDeviation {
            SignalDeviation(signal: signal, status: status, value: nil, baseline: nil, spread: nil,
                            delta: nil, percentOfUsual: nil, distance: nil)
        }
        switch display.state {
        case .valueNoBaseline:    return unmeasured(.noBaseline(sampleDays: display.sampleDays))
        case .noReadingLastNight: return unmeasured(.noReading)
        case .signalUnavailable:  return unmeasured(.unavailable)
        case .valueWithBaseline:  break
        }
        guard let value = display.value, let baseline = display.baseline,
              let spread = spread(signal: signal, history: history, asOf: asOf, calendar: calendar) else {
            return unmeasured(.noSpread)
        }
        let delta = value - baseline
        let distance = (spreadScale(value, for: signal) - spreadScale(baseline, for: signal)) / spread
        guard delta.isFinite, distance.isFinite else { return unmeasured(.noSpread) }
        let percent = (signal.hasMeaningfulPercentOfUsual && baseline > 0) ? value / baseline * 100 : nil
        return SignalDeviation(signal: signal, status: .measured, value: value, baseline: baseline, spread: spread,
                               delta: delta, percentOfUsual: percent, distance: distance)
    }

    /// Select the display state for a signal from its current-window reading and its
    /// history. PURE — no HealthKit.
    ///
    /// - `latest`: the reading in the last-night/today window, or nil if none. A
    ///   value of 0 is a REAL reading (present), never confused with nil.
    /// - `history`: the readings over the baseline lookback; emptiness across the
    ///   lookback is what distinguishes state 4 (unavailable) from state 3.
    /// - `needsSleepTracking`: `ReadinessLogic.needsSleepTracking` for the signal; kept only in state 4, where it
    ///   picks the state-4 copy (`SignalDisplayState.unavailableCopy`).
    static func displayState(
        signal: ReadinessSignal,
        latest: ReadingSample?,
        history: [ReadingSample],
        asOf: Date,
        calendar: Calendar,
        needsSleepTracking: Bool = false
    ) -> SignalDisplayState {
        let (base, sampleDays) = baseline(history: history, asOf: asOf, calendar: calendar)
        let hasHistory = !history.isEmpty

        let state: ReadinessDataState
        if latest != nil {
            state = (base != nil) ? .valueWithBaseline : .valueNoBaseline
        } else {
            state = hasHistory ? .noReadingLastNight : .signalUnavailable
        }

        let mostRecentHistoryDate = history.max(by: { $0.date < $1.date })?.date

        return SignalDisplayState(
            signal: signal,
            value: latest?.value,
            unit: signal.unit,
            // Baseline is surfaced ONLY when there is a value to compare it to.
            baseline: state == .valueWithBaseline ? base : nil,
            sampleDays: sampleDays,
            state: state,
            lastReadingDate: latest?.date ?? mostRecentHistoryDate,
            needsSleepTracking: state == .signalUnavailable && needsSleepTracking
        )
    }

    // MARK: - Sleep (LOCKED rule, amended 2026-10-10 — docs/features/healthkit.md)

    /// The SLEEP DAY named by `date`'s calendar day: from 6 PM on the day before to 6 PM on that day, in
    /// `calendar`'s time zone (wall-clock 6 PM, so a daylight-saving change cannot shift it). A night that
    /// crosses midnight lies inside ONE sleep day.
    static func sleepDayBounds(forDayOf date: Date, calendar: Calendar) -> DateInterval? {
        let day = calendar.startOfDay(for: date)
        guard let previousDay = calendar.date(byAdding: .day, value: -1, to: day),
              let start = calendar.date(bySettingHour: sleepDayBoundaryHour, minute: 0, second: 0, of: previousDay),
              let end = calendar.date(bySettingHour: sleepDayBoundaryHour, minute: 0, second: 0, of: day),
              start < end else {
            return nil
        }
        return DateInterval(start: start, end: end)
    }

    /// The ASLEEP UNION inside `bounds`: every segment is CLIPPED to the bounds, then the clipped intervals are
    /// MERGED, so overlapping readings (two sources, or overlapping samples) never count twice. Sorted, disjoint
    /// intervals. Nothing is split into sessions and nothing is selected — all asleep time counts.
    static func asleepUnion(_ segments: [SleepSegment], within bounds: DateInterval) -> [DateInterval] {
        let clipped = segments
            .compactMap { segment -> (start: Date, end: Date)? in
                let start = max(segment.start, bounds.start)
                let end = min(segment.end, bounds.end)
                return start < end ? (start, end) : nil
            }
            .sorted { $0.start < $1.start }

        var union: [DateInterval] = []
        var current: (start: Date, end: Date)?
        for interval in clipped {
            if let open = current, interval.start <= open.end {
                current = (open.start, max(open.end, interval.end))       // overlapping or touching → one interval
            } else {
                if let open = current { union.append(DateInterval(start: open.start, end: open.end)) }
                current = interval
            }
        }
        if let open = current { union.append(DateInterval(start: open.start, end: open.end)) }
        return union
    }

    /// Total asleep SECONDS inside `bounds`: the length of the asleep union (`asleepUnion`).
    static func asleepSeconds(_ segments: [SleepSegment], within bounds: DateInterval) -> TimeInterval {
        asleepUnion(segments, within: bounds).reduce(0) { $0 + $1.duration }
    }

    /// The asleep union of the sleep day named by `day`, up to `asOf` (a sleep day still in progress is clipped to
    /// now). Empty when that sleep day hasn't started or holds no asleep time.
    static func sleepDayAsleepUnion(
        _ segments: [SleepSegment],
        day: Date,
        asOf: Date,
        calendar: Calendar
    ) -> [DateInterval] {
        guard let bounds = sleepDayBounds(forDayOf: day, calendar: calendar), bounds.start < asOf else { return [] }
        return asleepUnion(segments, within: DateInterval(start: bounds.start, end: min(bounds.end, asOf)))
    }

    /// Asleep HOURS in the sleep day named by `day`, counted up to `asOf` (a sleep day still in progress is
    /// clipped to now). nil when that sleep day holds no asleep time — never 0.
    static func sleepDayAsleepHours(
        _ segments: [SleepSegment],
        day: Date,
        asOf: Date,
        calendar: Calendar
    ) -> Double? {
        let union = sleepDayAsleepUnion(segments, day: day, asOf: asOf, calendar: calendar)
        let seconds = union.reduce(0) { $0 + $1.duration }
        return seconds > 0 ? seconds / 3600.0 : nil
    }

    /// "Last night": all asleep HOURS in TODAY's sleep day (6 PM yesterday → 6 PM today, in `calendar`'s
    /// time zone), up to `asOf`. A broken night counts in full; a nap yesterday afternoon (before 6 PM) and
    /// sleep that starts after 6 PM today fall outside it; a nap today before 6 PM counts. nil if none.
    static func lastNightAsleepHours(
        asleepSegments: [SleepSegment],
        asOf: Date,
        calendar: Calendar
    ) -> Double? {
        sleepDayAsleepHours(asleepSegments, day: asOf, asOf: asOf, calendar: calendar)
    }

    /// The sleep HISTORY behind "usual": one point per sleep day across the trailing baseline window — the
    /// SAME per-sleep-day figure as "last night" — dated at the start of the day the user WOKE (the sleep
    /// day's own date), so a night that crosses midnight is never split across two days. Days with no
    /// asleep time are skipped. Today's sleep day, counted up to `asOf`, is included, as before 2026-10-10.
    static func sleepHistory(
        asleepSegments: [SleepSegment],
        asOf: Date,
        calendar: Calendar
    ) -> [ReadingSample] {
        historySleepDays(asOf: asOf, calendar: calendar).compactMap { day in
            sleepDayAsleepHours(asleepSegments, day: day, asOf: asOf, calendar: calendar)
                .map { ReadingSample(value: $0, date: day) }
        }
    }

    /// The sleep days behind every per-sleep-day history, oldest first: the start of each calendar day from
    /// `baselineWindowDays` before `asOf`'s day up to and including today.
    static func historySleepDays(asOf: Date, calendar: Calendar) -> [Date] {
        let today = calendar.startOfDay(for: asOf)
        guard var day = calendar.date(byAdding: .day, value: -baselineWindowDays, to: today) else { return [] }
        var days: [Date] = []
        while day <= today {
            days.append(day)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return days
    }

    // MARK: - Night values (Phase 5.4 slice 2a — HRV, respiratory rate, blood oxygen)

    /// A NIGHT's value for HRV, respiratory rate or blood oxygen: the MEAN of the raw samples taken while asleep —
    /// those whose date lies inside the asleep union of the sleep day named by `day` (`sleepDayAsleepUnion`, the
    /// SAME merged intervals sleep counts), at or before `asOf`. A sleep day with no sleep tracked has NO reading,
    /// and so does a night with no sample inside its union: nil, never 0. An interval holds its start, not its end.
    static func nightValue(
        samples: [RawSample],
        asleepSegments: [SleepSegment],
        day: Date,
        asOf: Date,
        calendar: Calendar
    ) -> Double? {
        let union = sleepDayAsleepUnion(asleepSegments, day: day, asOf: asOf, calendar: calendar)
        guard !union.isEmpty else { return nil }
        let asleep = samples.filter { sample in
            sample.date <= asOf && union.contains { $0.start <= sample.date && sample.date < $0.end }
        }
        guard !asleep.isEmpty else { return nil }
        return asleep.map(\.value).reduce(0, +) / Double(asleep.count)
    }

    /// The night HISTORY behind "usual" for HRV, respiratory rate and blood oxygen: one point per sleep day across
    /// the trailing baseline window — the SAME per-night figure as "last night", which is this history's point for
    /// today (`currentReading`) — dated at the start of the day the user woke, as `sleepHistory` dates it. Nights
    /// with no reading are skipped; today's sleep day, up to `asOf`, is included.
    static func nightHistory(
        samples: [RawSample],
        asleepSegments: [SleepSegment],
        asOf: Date,
        calendar: Calendar
    ) -> [ReadingSample] {
        historySleepDays(asOf: asOf, calendar: calendar).compactMap { day in
            nightValue(samples: samples, asleepSegments: asleepSegments, day: day, asOf: asOf, calendar: calendar)
                .map { ReadingSample(value: $0, date: day) }
        }
    }

    /// The night signals: a reading of each is a night's value (HK14), so it needs sleep tracked.
    static let nightSignals: Set<ReadinessSignal> = [.hrv, .respiratoryRate, .bloodOxygen]

    /// Whether a night signal (`nightSignals`) HAS readings — a raw sample dated in the trailing
    /// `baselineWindowDays`, up to `asOf` — but NO sleep tracked in its history (no asleep time in any history sleep
    /// day, `sleepHistory`), so it can have no night's value at all. False for every other signal, and whenever
    /// sleep was tracked or no sample exists. Picks the state-4 copy (`SignalDisplayState.unavailableCopy`).
    static func needsSleepTracking(
        signal: ReadinessSignal,
        samples: [RawSample],
        asleepSegments: [SleepSegment],
        asOf: Date,
        calendar: Calendar
    ) -> Bool {
        guard nightSignals.contains(signal),
              let windowStart = calendar.date(byAdding: .day, value: -baselineWindowDays, to: asOf),
              samples.contains(where: { $0.date > windowStart && $0.date <= asOf }) else {
            return false
        }
        return sleepHistory(asleepSegments: asleepSegments, asOf: asOf, calendar: calendar).isEmpty
    }

    // MARK: - Wrist temperature by sleep day (Phase 5.4 slice 2a)

    /// Wrist temperature's HISTORY: one point per sleep day across the trailing baseline window — the MEAN of the
    /// raw samples whose date (a sample's START) lies in that 6 PM-to-6 PM sleep day (`sleepDayBounds`; it holds its
    /// start, not its end), at or before `asOf` — dated at the start of the day the user woke, as `sleepHistory`
    /// dates it. Apple's sleeping wrist temperature is one sample per sleep session, spanning it (Apple's model of
    /// the type; FitLog's read returns readings on the operator's phone as of 2026-10-29 — probably since slice 2a's
    /// raw-sample query, not yet device-checked — healthkit.md "Known issues"), so a night that
    /// starts before midnight and one that starts after it both land in the sleep day the user woke on. Not limited
    /// to the asleep union: the session can start before the first asleep segment. Sleep days with no sample are
    /// skipped; today's point is "last night" (`currentReading`), and the prior night's never is.
    static func sleepDayHistory(
        samples: [RawSample],
        asOf: Date,
        calendar: Calendar
    ) -> [ReadingSample] {
        historySleepDays(asOf: asOf, calendar: calendar).compactMap { day in
            guard let bounds = sleepDayBounds(forDayOf: day, calendar: calendar) else { return nil }
            let inDay = samples.filter { $0.date >= bounds.start && $0.date < bounds.end && $0.date <= asOf }
            guard !inDay.isEmpty else { return nil }
            return ReadingSample(value: inDay.map(\.value).reduce(0, +) / Double(inDay.count), date: day)
        }
    }

    // MARK: - Signs of strain over several nights (Phase 5.4 slice 3b — HK16)

    /// The strain signals, in the order the card names them.
    static let strainSignals: [ReadinessSignal] = [.restingHeartRate, .hrv, .respiratoryRate, .wristTemperature]
    /// The window: today's sleep day and the six before it.
    static let strainWindowNights = 7
    /// The nights in the window that must have a reading for a signal to be counted. Last night is not required.
    static let strainMinimumNights = 4
    /// A signal is OFF when its window mean lies more than this many robust standard deviations from its usual, in
    /// its strain direction; the edge is inside.
    static let strainBand = 0.5
    /// Signs of strain: this many signals off, or more.
    static let strainMinimumSignals = 2
    /// The smallest 7-night shift from usual, in the signal's own unit and strain direction, for it to count as off —
    /// beside `strainBand` (HK16, amended 2026-11-05): resting heart rate +2 bpm, wrist temperature +0.2 °C (internal
    /// °C, never converted). "At least": the edge counts. nil → the band alone (HRV, respiratory rate).
    static func strainMinimumShift(_ signal: ReadinessSignal) -> Double? {
        switch signal {
        case .restingHeartRate: return 2.0
        case .wristTemperature: return 0.2
        case .sleep, .hrv, .respiratoryRate, .activeEnergy, .exerciseTime, .bloodOxygen, .steps: return nil
        }
    }
    /// The rounding allowance for "at least" on a computed mean, so a shift of exactly +0.2 °C counts even where the
    /// arithmetic falls a hair short (34.9 − 34.7 = 0.19999999999999574).
    static let strainShiftTolerance = 1e-9

    /// One strain signal over the window (PURE): its readings dated on today's sleep day or the six before it (each
    /// per-sleep-day and daily history is dated at the start of its day, so a daylight-saving change can't move the
    /// edge, and the 6 PM boundary is the history's own), at or before `asOf`. Counted only with a baseline and a
    /// spread from the SAME history (HK6, slice 1) and at least `strainMinimumNights` nights with a reading; nil
    /// otherwise — never treated as off. Its mean is the mean of its nights' values (one per night, each night's own
    /// mean if it holds more than one); its distance is computed as the deviation's is — HRV on ln. OFF only when the
    /// distance is beyond `strainBand` AND the shift reaches `strainMinimumShift` where the signal has one.
    static func strainReading(
        signal: ReadinessSignal,
        history: [ReadingSample],
        asOf: Date,
        calendar: Calendar
    ) -> StrainSignalReading? {
        guard let direction = signal.strainDirection,
              let usual = baseline(history: history, asOf: asOf, calendar: calendar).baseline,
              let spread = spread(signal: signal, history: history, asOf: asOf, calendar: calendar) else {
            return nil
        }
        let today = calendar.startOfDay(for: asOf)
        guard let firstNight = calendar.date(byAdding: .day, value: -(strainWindowNights - 1), to: today) else {
            return nil
        }
        let inWindow = history.filter { sample in
            let night = calendar.startOfDay(for: sample.date)
            return night >= firstNight && night <= today && sample.date <= asOf
        }
        let byNight = Dictionary(grouping: inWindow) { calendar.startOfDay(for: $0.date) }
        guard byNight.count >= strainMinimumNights else { return nil }
        let nightValues = byNight.values.map { samples in samples.map(\.value).reduce(0, +) / Double(samples.count) }
        let mean = nightValues.reduce(0, +) / Double(nightValues.count)
        let distance = (spreadScale(mean, for: signal) - spreadScale(usual, for: signal)) / spread
        guard mean.isFinite, distance.isFinite else { return nil }
        let beyondBand = direction == .up ? distance > strainBand : distance < -strainBand
        let shift = direction == .up ? mean - usual : usual - mean
        let shiftEnough = strainMinimumShift(signal).map { shift >= $0 - strainShiftTolerance } ?? true
        let isOff = beyondBand && shiftEnough
        return StrainSignalReading(signal: signal, direction: direction, mean: mean, nights: byNight.count,
                                   usual: usual, spread: spread, distance: distance, isOff: isOff)
    }

    /// The signs-of-strain check (PURE, HK16) over each strain signal's history — the same per-sleep-day and daily
    /// histories a refresh builds. A signal with no history given is not counted.
    static func strain(
        histories: [ReadinessSignal: [ReadingSample]],
        asOf: Date,
        calendar: Calendar
    ) -> ReadinessStrain {
        ReadinessStrain(counted: strainSignals.compactMap { signal in
            histories[signal].flatMap { strainReading(signal: signal, history: $0, asOf: asOf, calendar: calendar) }
        })
    }

    /// The lower bound of the sleep FETCH: the first history sleep day's 6 PM start, less `sleepFetchMargin`.
    static func sleepFetchStart(asOf: Date, calendar: Calendar) -> Date? {
        let today = calendar.startOfDay(for: asOf)
        guard let firstDay = calendar.date(byAdding: .day, value: -baselineWindowDays, to: today),
              let bounds = sleepDayBounds(forDayOf: firstDay, calendar: calendar) else {
            return nil
        }
        return bounds.start.addingTimeInterval(-sleepFetchMargin)
    }
}
