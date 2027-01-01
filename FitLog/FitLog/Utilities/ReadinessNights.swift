import Foundation

// MARK: - The history's nights, each built once — PURE, no HealthKit
//
// One refresh needs the asleep stretches of the same 61 sleep days for sleep, HRV, respiratory rate, blood oxygen, the
// heart-rate read's spans and resting heart rate (docs/features/healthkit.md "Refresh."). `ReadinessNights` builds them
// once and every one of those reads them; `DateOrderedSamples` finds a night's samples without going through the other
// nights'. The single-night and whole-history functions of `ReadinessLogic` and `ReadinessNightHeartRate` are built on
// these same types, so each rule stands once. Every date decision takes the injected clock and calendar; nothing here
// calls `Date()`.

/// Raw samples in date order: sorted once, so the samples inside an interval are a slice found by binary search.
nonisolated struct DateOrderedSamples: Sendable {
    private let samples: [RawSample]

    /// - Parameter samples: in any order.
    init(_ samples: [RawSample]) {
        self.samples = samples.sorted { $0.date < $1.date }
    }

    /// The samples dated inside `interval`, which holds its start and not its end.
    func inside(_ interval: DateInterval) -> ArraySlice<RawSample> {
        samples[firstIndex(from: interval.start)..<firstIndex(from: interval.end)]
    }

    /// The index of the first sample dated at or after `date`; the count when there is none.
    private func firstIndex(from date: Date) -> Int {
        var low = 0
        var high = samples.count
        while low < high {
            let middle = low + (high - low) / 2
            if samples[middle].date < date {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low
    }
}

/// One sleep day and its asleep stretches.
nonisolated struct ReadinessNight: Sendable {
    /// The waking day's start — the date of the night's point in every history.
    let day: Date
    /// The sleep day's asleep union up to `asOf` (`ReadinessLogic.sleepDayAsleepUnion`): sorted, disjoint intervals.
    /// Empty when no sleep was tracked.
    let stretches: [DateInterval]

    init(day: Date, asleepSegments: [SleepSegment], asOf: Date, calendar: Calendar) {
        self.day = day
        stretches = ReadinessLogic.sleepDayAsleepUnion(asleepSegments, day: day, asOf: asOf, calendar: calendar)
    }

    /// The hours asleep (HK11); nil with no asleep time — never 0.
    var asleepHours: Double? {
        let seconds = ReadinessLogic.asleepSeconds(of: stretches)
        return seconds > 0 ? seconds / 3600.0 : nil
    }

    /// The mean of the samples taken while asleep — inside a stretch (HK14); nil when there is none — never 0.
    func mean(of samples: DateOrderedSamples) -> Double? {
        let asleep = stretches.flatMap { samples.inside($0) }
        guard !asleep.isEmpty else { return nil }
        return asleep.map(\.value).reduce(0, +) / Double(asleep.count)
    }
}

/// Every sleep day behind the per-sleep-day histories (`ReadinessLogic.historySleepDays`, oldest first, today's up to
/// `asOf`), each one's asleep stretches built once. Each history has one point per night with a reading, dated at the
/// waking day; nights without one are skipped.
nonisolated struct ReadinessNights: Sendable {
    let nights: [ReadinessNight]
    /// The spans the heart-rate READ is bounded to: one per sleep day that holds sleep, from its first stretch's start to
    /// its last one's end, oldest first. Stored, so reading them costs nothing. Empty when no sleep was tracked.
    let heartRateReadSpans: [DateInterval]

    init(asleepSegments: [SleepSegment], asOf: Date, calendar: Calendar) {
        let nights = ReadinessLogic.historySleepDays(asOf: asOf, calendar: calendar).map { day in
            ReadinessNight(day: day, asleepSegments: asleepSegments, asOf: asOf, calendar: calendar)
        }
        self.nights = nights
        heartRateReadSpans = nights.compactMap { night -> DateInterval? in
            guard let first = night.stretches.first, let last = night.stretches.last else { return nil }
            return DateInterval(start: first.start, end: last.end)
        }
    }

    /// Whether any of these nights holds asleep time.
    var sleepTracked: Bool { nights.contains { !$0.stretches.isEmpty } }

    /// Sleep's history: each night's hours asleep.
    func sleepHistory() -> [ReadingSample] {
        history { $0.asleepHours }
    }

    /// The history of HRV, respiratory rate or blood oxygen: each night's mean of the samples taken while asleep.
    func meanHistory(of samples: [RawSample]) -> [ReadingSample] {
        let ordered = DateOrderedSamples(samples)
        return history { $0.mean(of: ordered) }
    }

    /// Resting heart rate's history from heart-rate samples: each night's lowest 30-minute mean
    /// (`ReadinessNightHeartRate.lowestWindowMean`).
    func restingHeartRateHistory(of samples: [RawSample]) -> [ReadingSample] {
        let ordered = DateOrderedSamples(samples)
        return history { ReadinessNightHeartRate.lowestWindowMean(of: ordered, stretches: $0.stretches) }
    }

    private func history(_ value: (ReadinessNight) -> Double?) -> [ReadingSample] {
        nights.compactMap { night in
            value(night).map { ReadingSample(value: $0, date: night.day) }
        }
    }
}
