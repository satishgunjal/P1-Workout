import Foundation

// MARK: - The night-time resting heart rate (Phase 5.4 slice 2, F3, 2026-11-08) — PURE, no HealthKit
//
// docs/features/healthkit.md HK14 (as amended 2026-11-08): resting heart rate for a sleep day is the LOWEST 30-minute
// average of that night's heart-rate readings within one stretch of sleep, needing at least 5 readings; a night with no
// sleep tracked has no reading. It replaces Apple's daily resting heart rate, which is no longer read: Apple writes that
// value after the next midnight on most days, so the morning card almost never had it (docs/decisions.md 2026-11-08,
// "F3 designed"). The `.restingHeartRate` signal keeps its case, its record code and every use; only its history comes
// from here, with its own 60-day usual (the same baseline rules, spread floor and strain minimum shift).
//
// The FETCH layer (`HealthKitManager`) reads heart-rate samples ONLY inside the asleep stretches this file lists
// (`readIntervals`) — never an unbounded 61-day heart-rate query (HK10). `ReadinessEngine` calls both halves, the spans
// and the history, off the main thread, so the measure is `nonisolated`. Every date decision takes the injected clock
// and calendar; nothing here calls `Date()`.

nonisolated enum ReadinessNightHeartRate {
    /// The length of the window a reading is averaged over: 30 minutes.
    static let windowLength: TimeInterval = 30 * 60
    /// The heart-rate readings a window needs before its average counts.
    static let minimumSamples = 5

    /// The lowest average over every VALID window in the asleep `stretches` (the intervals of one sleep day's asleep
    /// union, `ReadinessLogic.sleepDayAsleepUnion`). Only samples whose START lies inside a stretch count — a stretch
    /// holds its start, not its end. A window starts at a counted sample's start t and covers [t, t + 30 min); it is
    /// valid only when t + 30 min is at or before the end of the SAME stretch (so it never crosses an awake gap) and it
    /// holds at least `minimumSamples` counted samples. Its value is the mean of the samples whose start lies in it.
    /// nil when no window is valid — never 0.
    static func lowestWindowMean(samples: [RawSample], stretches: [DateInterval]) -> Double? {
        var lowest: Double?
        for stretch in stretches {
            let counted = samples
                .filter { $0.date >= stretch.start && $0.date < stretch.end }
                .sorted { $0.date < $1.date }
            var endIndex = 0
            var sum = 0.0
            for startIndex in counted.indices {
                let windowStart = counted[startIndex].date
                let windowEnd = windowStart.addingTimeInterval(windowLength)
                if endIndex < startIndex { endIndex = startIndex; sum = 0 }
                while endIndex < counted.count, counted[endIndex].date < windowEnd {
                    sum += counted[endIndex].value
                    endIndex += 1
                }
                let count = endIndex - startIndex
                if windowEnd <= stretch.end, count >= minimumSamples {
                    let mean = sum / Double(count)
                    if lowest.map({ mean < $0 }) ?? true { lowest = mean }
                }
                sum -= counted[startIndex].value
            }
        }
        return lowest
    }

    /// The night-time resting heart rate of the sleep day named by `day`: `lowestWindowMean` over that sleep day's
    /// asleep union up to `asOf` (`ReadinessLogic.sleepDayAsleepUnion`, the SAME stretches sleep counts). No sleep
    /// tracked, or no valid window → nil.
    static func nightValue(
        samples: [RawSample],
        asleepSegments: [SleepSegment],
        day: Date,
        asOf: Date,
        calendar: Calendar
    ) -> Double? {
        let stretches = ReadinessLogic.sleepDayAsleepUnion(asleepSegments, day: day, asOf: asOf, calendar: calendar)
        guard !stretches.isEmpty else { return nil }
        return lowestWindowMean(samples: samples, stretches: stretches)
    }

    /// Resting heart rate's HISTORY: one point per sleep day across the trailing baseline window, dated at the start of
    /// the day the user WOKE (as `sleepHistory` and `nightHistory` date it, so a daylight-saving change can't shift it),
    /// skipping nights with no reading; today's sleep day, up to `asOf`, is included and is "last night".
    static func history(
        samples: [RawSample],
        asleepSegments: [SleepSegment],
        asOf: Date,
        calendar: Calendar
    ) -> [ReadingSample] {
        ReadinessLogic.historySleepDays(asOf: asOf, calendar: calendar).compactMap { day in
            nightValue(samples: samples, asleepSegments: asleepSegments, day: day, asOf: asOf, calendar: calendar)
                .map { ReadingSample(value: $0, date: day) }
        }
    }

    /// The spans the heart-rate READ is bounded to: ONE per sleep day of the history window (the 61 sleep days of
    /// `ReadinessLogic.historySleepDays`, today's up to `asOf`) that holds sleep — from the first start to the last end
    /// of that sleep day's asleep union — oldest first, so the read's predicate has about 61 terms however often brief
    /// awakenings split a night. A span may hold an awake gap; the measure still assigns each sample to its stretch
    /// (`nightValue`), so a reading in a gap never counts. Sleep days don't overlap, so neither do the spans. Empty when
    /// no sleep was tracked: then nothing is read.
    static func readIntervals(asleepSegments: [SleepSegment], asOf: Date, calendar: Calendar) -> [DateInterval] {
        ReadinessLogic.historySleepDays(asOf: asOf, calendar: calendar).compactMap { day in
            let union = ReadinessLogic.sleepDayAsleepUnion(asleepSegments, day: day, asOf: asOf, calendar: calendar)
            guard let first = union.first, let last = union.last else { return nil }
            return DateInterval(start: first.start, end: last.end)
        }
    }
}

// MARK: - The heart-rate permission (F3) — PURE

/// What iOS says about asking for the read set again (HealthKit's `HKAuthorizationRequestStatus`, mapped by the fetch
/// layer so this stays free of HealthKit).
enum HealthAuthorizationRequestStatus: Equatable {
    /// Some type in the read set has never been asked — the heart rate F3 added, for a user who connected before it.
    case shouldRequest
    /// Every type has been asked.
    case unnecessary
    /// iOS couldn't say.
    case unknown
}

enum ReadinessHeartRatePermission {
    /// Whether the card should ask for heart rate (`HealthKitManager.needsHeartRatePermission`): only for a user who
    /// has ALREADY been asked for Health once (`hasRequestedHealthAuth`) and whom iOS says should be asked again. A user
    /// never asked gets the normal first connect, never this line.
    static func needsPermission(hasRequested: Bool, status: HealthAuthorizationRequestStatus) -> Bool {
        hasRequested && status == .shouldRequest
    }
}

/// The heart-rate permission flag for ONE app session, in memory only (HK3) — `HealthKitManager` holds one, so a fresh
/// launch starts a fresh one. Each refresh updates it from iOS's request status (`ReadinessHeartRatePermission`); once
/// the primer has been dismissed by ANY route — Continue, Not Now, Cancel or a swipe — it stays clear for the rest of
/// the session, so the card always reaches the detail screen again. A later launch sets it again while iOS still says
/// heart rate should be asked.
struct ReadinessHeartRatePermissionSession: Equatable {
    /// Whether the card shows "Allow heart rate for your morning reading" and routes its tap to the primer.
    private(set) var needsPermission = false
    /// The primer was dismissed in this session.
    private(set) var primerDismissed = false

    /// A refresh's update: the request status, unless the primer was already dismissed this session.
    mutating func update(hasRequested: Bool, status: HealthAuthorizationRequestStatus) {
        needsPermission = !primerDismissed
            && ReadinessHeartRatePermission.needsPermission(hasRequested: hasRequested, status: status)
    }

    /// The primer closed, by any route: clear for the rest of the session.
    mutating func dismissPrimer() {
        primerDismissed = true
        needsPermission = false
    }
}
