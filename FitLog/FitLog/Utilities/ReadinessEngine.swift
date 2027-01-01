import Foundation

// MARK: - The readiness engine — one refresh's calculation, off the main thread (no HealthKit, no SwiftData)
//
// The FETCH layer (`HealthKitManager`) makes a refresh's Health reads, hands them over as one `ReadinessReads`, and
// sets its observed state from the `ReadinessResults` it gets back (docs/features/healthkit.md "Reading Health"). The
// engine only puts the pure functions in order — `ReadinessLogic`, `ReadinessNightHeartRate`, `ReadinessRubric`; every
// rule and every figure is theirs. Both entry points are `@concurrent`: the app target's default isolation is the main
// actor, and without it an async function runs on its caller's. Every date decision takes the injected clock and
// calendar; nothing here calls `Date()`.

/// What one refresh read from Health, in each signal's unit. In memory only (HK3).
nonisolated struct ReadinessReads: Sendable {
    /// The asleep segments — sleep's own figures, and the stretches the night signals and heart rate are read inside.
    let asleepSegments: [SleepSegment]
    /// The raw samples of the three night signals and of wrist temperature.
    let hrv: [RawSample]
    let respiratoryRate: [RawSample]
    let bloodOxygen: [RawSample]
    let wristTemperature: [RawSample]
    /// The heart-rate samples inside `ReadinessEngine.heartRateReadSpans` — resting heart rate's source.
    let heartRate: [RawSample]
    /// The three load signals: one value per day, dated at the day's start.
    let activeEnergy: [ReadingSample]
    let exerciseTime: [ReadingSample]
    let steps: [ReadingSample]
}

/// What one refresh shows, worked out from one `ReadinessReads`.
nonisolated struct ReadinessResults: Sendable {
    /// One per signal, in `ReadinessSignal.allCases` order.
    let signals: [SignalDisplayState]
    /// One per signal, in `ReadinessSignal.allCases` order, each built on its display state from the same history.
    let deviations: [SignalDeviation]
    /// Signs of strain (HK16) and the rubric's trends (HK15), from the same histories.
    let strain: ReadinessStrain
    let trends: ReadinessTrends
}

nonisolated enum ReadinessEngine {
    /// The whole calculation of a refresh: each signal's history, its current reading, display state and deviation, then
    /// signs of strain and the trends from those same histories.
    /// - Parameter onCalculate: called once, from inside the calculation, so a test can see which thread it runs on. The
    ///   app never passes it.
    @concurrent
    static func results(
        from reads: ReadinessReads,
        asOf: Date,
        calendar: Calendar,
        onCalculate: (@Sendable () -> Void)? = nil
    ) async -> ReadinessResults {
        onCalculate?()
        var signals: [SignalDisplayState] = []
        var deviations: [SignalDeviation] = []
        var strainHistories: [ReadinessSignal: [ReadingSample]] = [:]
        for signal in ReadinessSignal.allCases {
            let (history, needsSleepTracking) = signalHistory(signal, from: reads, asOf: asOf, calendar: calendar)
            if signal.strainDirection != nil { strainHistories[signal] = history }
            let latest = ReadinessLogic.currentReading(for: signal, history: history, asOf: asOf, calendar: calendar)
            let display = ReadinessLogic.displayState(signal: signal, latest: latest, history: history, asOf: asOf,
                                                      calendar: calendar, needsSleepTracking: needsSleepTracking)
            signals.append(display)
            deviations.append(ReadinessLogic.deviation(from: display, history: history, asOf: asOf, calendar: calendar))
        }
        return ReadinessResults(
            signals: signals,
            deviations: deviations,
            strain: ReadinessLogic.strain(histories: strainHistories, asOf: asOf, calendar: calendar),
            trends: ReadinessRubric.trends(hrv: strainHistories[.hrv],
                                           restingHeartRate: strainHistories[.restingHeartRate],
                                           asOf: asOf, calendar: calendar)
        )
    }

    /// The spans a refresh's heart-rate read is bounded to (`ReadinessNightHeartRate.readIntervals`). Empty with no
    /// sleep tracked: then nothing is read.
    @concurrent
    static func heartRateReadSpans(
        asleepSegments: [SleepSegment],
        asOf: Date,
        calendar: Calendar
    ) async -> [DateInterval] {
        ReadinessNightHeartRate.readIntervals(asleepSegments: asleepSegments, asOf: asOf, calendar: calendar)
    }

    /// One signal's history from its own read, and — for a night signal — whether it has readings but no sleep tracked
    /// (`ReadinessLogic.needsSleepTracking`).
    private static func signalHistory(
        _ signal: ReadinessSignal,
        from reads: ReadinessReads,
        asOf: Date,
        calendar: Calendar
    ) -> (history: [ReadingSample], needsSleepTracking: Bool) {
        /// A night signal: the mean of its samples taken while asleep, per sleep day (HK14).
        func night(_ samples: [RawSample]) -> (history: [ReadingSample], needsSleepTracking: Bool) {
            (ReadinessLogic.nightHistory(samples: samples, asleepSegments: reads.asleepSegments,
                                         asOf: asOf, calendar: calendar),
             ReadinessLogic.needsSleepTracking(signal: signal, samples: samples, asleepSegments: reads.asleepSegments,
                                               asOf: asOf, calendar: calendar))
        }
        switch signal {
        case .sleep:
            return (ReadinessLogic.sleepHistory(asleepSegments: reads.asleepSegments, asOf: asOf, calendar: calendar), false)
        case .hrv:
            return night(reads.hrv)
        case .respiratoryRate:
            return night(reads.respiratoryRate)
        case .bloodOxygen:
            return night(reads.bloodOxygen)
        case .wristTemperature:
            return (ReadinessLogic.sleepDayHistory(samples: reads.wristTemperature, asOf: asOf, calendar: calendar), false)
        case .restingHeartRate:
            // The night-time resting heart rate (HK14 as amended 2026-11-08), from heart rate read only while asleep.
            return (ReadinessNightHeartRate.history(samples: reads.heartRate, asleepSegments: reads.asleepSegments,
                                                    asOf: asOf, calendar: calendar), false)
        case .activeEnergy:
            return (reads.activeEnergy, false)
        case .exerciseTime:
            return (reads.exerciseTime, false)
        case .steps:
            return (reads.steps, false)
        }
    }
}
