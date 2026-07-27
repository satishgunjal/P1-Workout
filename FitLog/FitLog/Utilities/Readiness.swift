import Foundation

// MARK: - Readiness value types + PURE logic layer
//
// This file is the LOGIC layer for the readiness feature (v2 Phase 2 Stage 2).
// It is deliberately FREE of any HealthKit dependency (no `import HealthKit`), so
// the baseline math and missing-data-state selection are unit-testable without a
// live Health store. The FETCH layer (HealthKitManager) reads raw Health samples,
// reduces them to `ReadingSample`s, and calls into these pure functions.
//
// LOCKED (docs/features/healthkit.md): read-only, NOTHING is persisted. These are
// plain in-memory value types for display; no @Model, no SwiftData, no UserDefaults.

/// The nine readiness signals (front triad first, then show-more).
enum ReadinessSignal: String, CaseIterable, Identifiable {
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
    enum Window {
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
        case .restingHeartRate: return "Resting Heart Rate"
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

    /// The one quiet explanatory line for state 4 (no reading found at all). An empty
    /// read is AMBIGUOUS — it can mean the device can't produce the signal, the data
    /// type is off for FitLog in Settings, or a query failed — so the copy must NOT
    /// assert a single hardware cause. It states the requirements and points to
    /// Settings so the user can check. (Sleep/steps can come from iPhone, so they get
    /// their own copy.)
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
}

/// One raw reading reduced to a single value at a point in time. Value type; no
/// HealthKit dependency. For daily-aggregated signals the FETCH layer emits one
/// `ReadingSample` per day (dated at that day).
struct ReadingSample: Equatable {
    let value: Double
    let date: Date
}

/// One asleep segment (start…end) from sleep analysis. The FETCH layer filters to
/// asleep states only and hands the raw segments to `ReadinessLogic` for the
/// midnight-aware "main session" selection.
struct SleepSegment: Equatable {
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
enum ReadinessDataState: Equatable {
    /// (1) value present AND a baseline exists.
    case valueWithBaseline
    /// (2) value present, but < 14 days of history so no baseline yet.
    case valueNoBaseline
    /// (3) no reading in the last-night/today window, but the signal exists in history.
    case noReadingLastNight
    /// (4) the signal is absent entirely across the lookback (device can't produce it).
    case signalUnavailable
}

/// The plain display-state value type produced per signal. DATA ONLY — it carries
/// no arrow/color/good-bad judgment; direction and presentation are Stage 3's job.
struct SignalDisplayState: Identifiable, Equatable {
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

    var id: String { signal.id }
}

// MARK: - Pure logic

enum ReadinessLogic {
    /// Trailing window and minimum-days floor for the baseline (LOCKED).
    static let baselineWindowDays = 60
    static let baselineMinimumDays = 14
    /// Gap that splits sleep segments into separate sessions (a nap vs. the night).
    static let sleepSessionGap: TimeInterval = 60 * 60 // 1 hour
    /// Lookback for the `.lastNight` latest-reading window. Overnight signals (e.g.
    /// wrist temperature) are written during sleep and bucket to the PRIOR calendar
    /// day, so matching only "today" misses last night's sample. 36h covers the prior
    /// overnight period even for a morning-after check.
    static let lastNightLookback: TimeInterval = 36 * 3600

    /// Pick the current-window reading out of daily `history` (PURE — no HealthKit).
    /// - `.lastNight`: the most recent sample within the last `lastNightLookback` (36h),
    ///   so an overnight sample stamped/bucketed to yesterday is still found as "last
    ///   night" (fixes the false "no reading last night"). A truly stale signal (no
    ///   sample in 36h) returns nil → the caller shows "no reading last night".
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
            let cutoff = asOf.addingTimeInterval(-lastNightLookback)
            return history
                .filter { $0.date > cutoff && $0.date <= asOf }
                .max { $0.date < $1.date }
        case .yesterday:
            let startOfToday = calendar.startOfDay(for: asOf)
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday) else { return nil }
            return history.first { calendar.isDate($0.date, inSameDayAs: yesterday) }
        }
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

    /// Baseline over the trailing `baselineWindowDays` of `history` as of `asOf`:
    /// the MEDIAN of in-window values, but only if at least `baselineMinimumDays`
    /// DISTINCT calendar days have data. Under the floor → baseline is nil.
    /// Returns the baseline (or nil) plus the distinct-day count for display.
    static func baseline(
        history: [ReadingSample],
        asOf: Date,
        calendar: Calendar
    ) -> (baseline: Double?, sampleDays: Int) {
        guard let windowStart = calendar.date(byAdding: .day, value: -baselineWindowDays, to: asOf) else {
            return (nil, 0)
        }
        let inWindow = history.filter { $0.date > windowStart && $0.date <= asOf }
        let distinctDays = Set(inWindow.map { calendar.startOfDay(for: $0.date) })
        let sampleDays = distinctDays.count
        guard sampleDays >= baselineMinimumDays else { return (nil, sampleDays) }
        return (median(inWindow.map(\.value)), sampleDays)
    }

    /// Select the display state for a signal from its current-window reading and its
    /// history. PURE — no HealthKit.
    ///
    /// - `latest`: the reading in the last-night/today window, or nil if none. A
    ///   value of 0 is a REAL reading (present), never confused with nil.
    /// - `history`: the readings over the baseline lookback; emptiness across the
    ///   lookback is what distinguishes state 4 (unavailable) from state 3.
    static func displayState(
        signal: ReadinessSignal,
        latest: ReadingSample?,
        history: [ReadingSample],
        asOf: Date,
        calendar: Calendar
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
            lastReadingDate: latest?.date ?? mostRecentHistoryDate
        )
    }

    /// Total asleep HOURS for the main overnight session ending on `asOf`'s morning.
    ///
    /// Window: `[noon of the day before asOf, asOf]` — anchored at noon so a night
    /// that crosses midnight stays in ONE window. Asleep segments are grouped into
    /// sessions split by gaps longer than `sleepSessionGap`; the session with the
    /// greatest total asleep duration is the "main" one (so an afternoon nap loses
    /// to the overnight sleep). Returns nil if there is no asleep segment in-window.
    static func lastNightAsleepHours(
        asleepSegments: [SleepSegment],
        asOf: Date,
        calendar: Calendar
    ) -> Double? {
        let startOfToday = calendar.startOfDay(for: asOf)
        guard let startOfYesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday),
              let windowStart = calendar.date(byAdding: .hour, value: 12, to: startOfYesterday) else {
            return nil
        }

        // Segments overlapping the window, in time order.
        let inWindow = asleepSegments
            .filter { $0.end > windowStart && $0.start <= asOf }
            .sorted { $0.start < $1.start }
        guard !inWindow.isEmpty else { return nil }

        // Group into sessions split by gaps > sleepSessionGap.
        var sessions: [[SleepSegment]] = []
        var current: [SleepSegment] = []
        for segment in inWindow {
            if let last = current.last, segment.start.timeIntervalSince(last.end) > sleepSessionGap {
                sessions.append(current)
                current = []
            }
            current.append(segment)
        }
        if !current.isEmpty { sessions.append(current) }

        func totalDuration(_ session: [SleepSegment]) -> TimeInterval {
            session.reduce(0) { $0 + $1.duration }
        }

        guard let main = sessions.max(by: { totalDuration($0) < totalDuration($1) }) else { return nil }
        return totalDuration(main) / 3600.0
    }
}
