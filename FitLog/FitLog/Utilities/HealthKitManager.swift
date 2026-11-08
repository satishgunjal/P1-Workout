import Foundation
import Observation
import HealthKit

/// Central HealthKit access point for the readiness feature — the FETCH layer.
///
/// **Layering (v2 Phase 2 Stage 2):** this type owns the device-only HealthKit
/// queries and is intentionally thin — it returns raw samples / reduced values and
/// hands them to the PURE `ReadinessLogic` (in `Readiness.swift`) for baseline math
/// and missing-data-state selection. No baseline/state logic lives here, so the math
/// stays unit-testable without a live Health store.
///
/// **`@Observable`** (not `ObservableObject`): Stage 2 adds observed state
/// (`signals`, `lastRefreshed`) that Stage 3's UI will read. `@Observable` also
/// avoids the MainActor-isolation conflict `ObservableObject` hit in Stage 1.
///
/// **LOCKED — read-only, never a raw reading stored (docs/features/healthkit.md HK3, as amended 2026-11-01):**
/// FitLog requests READ access only (`toShare: []`), never writes back to HealthKit,
/// and NEVER stores a raw Health reading. Readings are plain in-memory value types
/// for display — Health owns the data and already keeps its own history. This manager
/// persists nothing; the one stored thing, a daily summary of what the Readiness card
/// showed (`ReadinessDay`), is written by `TodayView` through `ReadinessHistoryStore`,
/// never by this fetch layer (HK10).
@MainActor
@Observable
final class HealthKitManager {
    static let shared = HealthKitManager()

    @ObservationIgnored private let store = HKHealthStore()

    private init() {}

    enum HealthKitError: Error {
        /// This device cannot provide Health data at all (e.g. iPad without Health).
        case notAvailable
    }

    // MARK: - Observed state (for Stage 3 UI)

    /// The most recently computed per-signal display states. Read-only to callers;
    /// populated by `refresh()`. In memory only; never persisted.
    private(set) var signals: [SignalDisplayState] = []

    /// Each signal's deviation from its usual, built by `refresh()` from the same local history as `signals`
    /// (`ReadinessLogic.deviation(from:…)`, on each display state). In memory only, never persisted; no view reads
    /// it yet (Phase 5.4 slice 1).
    private(set) var deviations: [SignalDeviation] = []

    /// Signs of strain over the last few nights (HK16, Phase 5.4 slice 3b), from the same histories as `signals` —
    /// `ReadinessLogic.strain`. In memory here; only the card's summary of it is recorded, by `TodayView` (the daily
    /// readiness history, HK3).
    private(set) var strain: ReadinessStrain = .none

    /// The HRV week trend and resting heart rate rising (HK15 as amended 2026-11-08), from the same HRV night history
    /// and daily resting heart rate history as `signals` — `ReadinessRubric.trends`. In memory only; the verdict reads
    /// them, and only the card's summary is recorded.
    private(set) var trends: ReadinessTrends = .none

    /// When `signals` was last recomputed.
    private(set) var lastRefreshed: Date?

    /// Lets only one `refresh()` run at a time: Today's appearance and its return to the foreground can ask at
    /// the same moment. A call made during a run is queued and runs once after it, on a fresh clock — never dropped.
    @ObservationIgnored private let refreshGate = RefreshGate()

    /// Whether we have ever presented the Health authorization sheet. APP UI STATE
    /// (not a Health reading) — it decides whether the Today card shows the "Connect"
    /// prompt or the readiness triad. Persisted because iOS does not expose read-auth
    /// status. Observed so the card updates when the primer completes.
    private(set) var hasRequestedAuthorization: Bool = HealthKitManager.initialHasRequestedAuthorization()

    private static func initialHasRequestedAuthorization() -> Bool {
        #if DEBUG && targetEnvironment(simulator)
        // UI-test fixture (`-uitestReadinessFixture`, simulator-only): behave as connected, IN MEMORY only — nothing is
        // written to UserDefaults, so no later test launch inherits it.
        if UITestSeed.readinessFixtureActive { return true }
        // UI-test primer shot (`-uitestHealthNotAsked`): behave as never asked, IN MEMORY only.
        if UITestSeed.healthNotAskedActive { return false }
        #endif
        return UserDefaults.standard.bool(forKey: UserDefaultsKeys.hasRequestedHealthAuth)
    }

    // MARK: - Availability & read-set

    /// Whether Health data is available on this device at all. Guard every
    /// HealthKit interaction with this — on unsupported devices it is `false`.
    var isHealthDataAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// The card-level access state, derived ONCE here from the already-fetched
    /// `signals` (no new queries). Shared by the Today readiness card and the Settings
    /// "Apple Health" card so both agree. See `ReadinessAccessState`.
    var accessState: ReadinessAccessState {
        if !isHealthDataAvailable { return .unavailable }
        if !hasRequestedAuthorization { return .notConnected }
        if lastRefreshed == nil { return .loading }
        // iOS hides read grants; treat "asked + refreshed + every triad signal empty
        // across the 60-day lookback" as the practical signal of no access.
        let triadSignals: Set<ReadinessSignal> = [.sleep, .hrv, .restingHeartRate]
        let triad = signals.filter { triadSignals.contains($0.signal) }
        if !triad.isEmpty, triad.allSatisfy({ $0.state == .signalUnavailable }) {
            return .accessOff
        }
        return .connected
    }

    /// The full set of read types the readiness feature consumes. Requested
    /// together in ONE authorization prompt (the whole package, not incrementally).
    /// READ-ONLY: there is no matching share/write set anywhere.
    ///
    /// Front triad (shown first): sleep, HRV (SDNN), resting heart rate.
    /// Show-more signals: respiratory rate, wrist temperature (sleeping),
    /// active energy + exercise time (yesterday's load), blood oxygen, step count.
    @ObservationIgnored let readTypes: Set<HKObjectType> = HealthKitManager.makeReadTypes()

    private static func makeReadTypes() -> Set<HKObjectType> {
        var types = Set<HKObjectType>()

        if let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) {
            types.insert(sleep)
        }
        for id in HealthKitManager.quantityIdentifiers.values {
            if let type = HKQuantityType.quantityType(forIdentifier: id) {
                types.insert(type)
            }
        }
        return types
    }

    /// The HK quantity identifier backing each quantity signal (sleep is a category
    /// type and is handled separately).
    @ObservationIgnored static let quantityIdentifiers: [ReadinessSignal: HKQuantityTypeIdentifier] = [
        .hrv:              .heartRateVariabilitySDNN,
        .restingHeartRate: .restingHeartRate,
        .respiratoryRate:  .respiratoryRate,
        .wristTemperature: .appleSleepingWristTemperature,
        .activeEnergy:     .activeEnergyBurned,
        .exerciseTime:     .appleExerciseTime,
        .bloodOxygen:      .oxygenSaturation,
        .steps:            .stepCount
    ]

    /// The HK unit each quantity signal is read in (matches `ReadinessSignal.unit`).
    private static func hkUnit(for signal: ReadinessSignal) -> HKUnit {
        switch signal {
        case .hrv:              return .secondUnit(with: .milli)                 // ms
        case .restingHeartRate: return HKUnit.count().unitDivided(by: .minute()) // bpm
        case .respiratoryRate:  return HKUnit.count().unitDivided(by: .minute()) // br/min
        case .wristTemperature: return .degreeCelsius()                          // °C
        case .activeEnergy:     return .kilocalorie()                            // kcal
        case .exerciseTime:     return .minute()                                 // min
        case .bloodOxygen:      return .percent()                                // fraction → ×100 for %
        case .steps:            return .count()                                  // count
        case .sleep:            return .hour()                                   // (sleep handled separately)
        }
    }

    /// Whether the signal aggregates by SUM over a day (load/activity) vs. AVERAGE
    /// (a discrete overnight measurement).
    private static func isCumulative(_ signal: ReadinessSignal) -> Bool {
        switch signal {
        case .activeEnergy, .exerciseTime, .steps: return true
        default: return false
        }
    }

    // MARK: - Authorization

    /// Present the system Health permission sheet for the full read-set at once.
    /// Read-only (`toShare: []`). iOS never reveals a per-type READ grant/deny, so
    /// callers do NOT treat this as "granted" — a deny surfaces later as absent data.
    func requestAuthorization() async throws {
        guard isHealthDataAvailable else { throw HealthKitError.notAvailable }
        try await store.requestAuthorization(toShare: [], read: readTypes)
        // Mark that we have asked (regardless of the user's hidden read choice) so the
        // Today card switches from the "Connect" prompt to the readiness state.
        hasRequestedAuthorization = true
        UserDefaults.standard.set(true, forKey: UserDefaultsKeys.hasRequestedHealthAuth)
    }

    // MARK: - Refresh (orchestration: fetch → pure logic)

    /// Fetch every signal and recompute `signals` and `deviations`. Device-only. Each signal's raw
    /// samples are reduced by the PURE logic — sleep, HRV, respiratory rate, blood oxygen and wrist temperature per
    /// 6 PM-to-6 PM sleep day (the night signals: the mean of the samples taken while asleep), the rest as daily
    /// values — and `ReadinessLogic.currentReading` picks each current reading; then `ReadinessLogic.displayState(...)`
    /// selects the baseline and state, and `ReadinessLogic.deviation(from:...)` builds the deviation on that state from
    /// the same history. This persists nothing (the daily readiness history is written by `TodayView`, HK10). The clock is the gate's (`RefreshGate`, `Date()`): a call made while
    /// another is still running returns at once, and its refresh runs once that one ends, as of THEN.
    func refresh(calendar: Calendar = .current) async {
        await refreshGate.run { asOf in await self.performRefresh(asOf: asOf, calendar: calendar) }
    }

    private func performRefresh(asOf: Date, calendar: Calendar) async {
        #if DEBUG && targetEnvironment(simulator)
        // UI-test fixture (`-uitestReadinessFixture`, simulator-only): synthetic histories, put through the same
        // pure logic as a real refresh, instead of a HealthKit read, so the Readiness screens can be captured with
        // real arrows and a real verdict. No HealthKit call is made. Its refresh time is the fixture's own clock
        // (08:00 today), so "waiting" and every screenshot are the same whenever the test runs.
        if UITestSeed.readinessFixtureActive {
            let fixture = UITestSeed.readinessFixture(asOf: asOf, calendar: calendar)
            signals = fixture.signals
            deviations = fixture.deviations
            strain = fixture.strain
            trends = fixture.trends
            lastRefreshed = fixture.asOf
            return
        }
        #endif
        guard isHealthDataAvailable else {
            signals = []
            deviations = []
            strain = .none
            trends = .none
            lastRefreshed = asOf
            return
        }

        // One sleep read, shared: sleep's own figures and the asleep union each night signal is averaged inside.
        let asleepSegments = await fetchAsleepSegments(asOf: asOf, calendar: calendar)

        var results: [SignalDisplayState] = []
        var deviationResults: [SignalDeviation] = []
        var strainHistories: [ReadinessSignal: [ReadingSample]] = [:]
        for signal in ReadinessSignal.allCases {
            let history: [ReadingSample]
            var needsSleepTracking = false
            switch signal {
            case .sleep:
                history = ReadinessLogic.sleepHistory(asleepSegments: asleepSegments, asOf: asOf, calendar: calendar)
            case .hrv, .respiratoryRate, .bloodOxygen:
                let samples = await fetchRawSamples(for: signal, asOf: asOf, calendar: calendar)
                history = ReadinessLogic.nightHistory(samples: samples, asleepSegments: asleepSegments,
                                                      asOf: asOf, calendar: calendar)
                needsSleepTracking = ReadinessLogic.needsSleepTracking(signal: signal, samples: samples,
                                                                       asleepSegments: asleepSegments,
                                                                       asOf: asOf, calendar: calendar)
            case .wristTemperature:
                let samples = await fetchRawSamples(for: signal, asOf: asOf, calendar: calendar)
                history = ReadinessLogic.sleepDayHistory(samples: samples, asOf: asOf, calendar: calendar)
            case .restingHeartRate, .activeEnergy, .exerciseTime, .steps:
                history = await fetchDailyHistory(for: signal, asOf: asOf, calendar: calendar)
            }
            if signal.strainDirection != nil { strainHistories[signal] = history }
            let latest = ReadinessLogic.currentReading(for: signal, history: history, asOf: asOf, calendar: calendar)

            let display = ReadinessLogic.displayState(
                signal: signal,
                latest: latest,
                history: history,
                asOf: asOf,
                calendar: calendar,
                needsSleepTracking: needsSleepTracking
            )
            results.append(display)
            deviationResults.append(
                ReadinessLogic.deviation(from: display, history: history, asOf: asOf, calendar: calendar)
            )
        }

        signals = results
        deviations = deviationResults
        strain = ReadinessLogic.strain(histories: strainHistories, asOf: asOf, calendar: calendar)
        trends = ReadinessRubric.trends(hrv: strainHistories[.hrv], restingHeartRate: strainHistories[.restingHeartRate],
                                        asOf: asOf, calendar: calendar)
        lastRefreshed = asOf
    }

    // MARK: - FETCH layer (thin, device-only — NO baseline/state logic here)
    //
    // The current-window ("last night" / "yesterday") selection is PURE and lives in `ReadinessLogic`
    // (`currentReading`) so it is unit-testable without a live Health store.

    /// The RAW quantity samples of a night signal (HRV, respiratory rate, blood oxygen) or of wrist temperature from
    /// the sleep fetch's start to now — one `RawSample` per Health sample, dated at its start, in the signal's unit —
    /// for the pure per-sleep-day mean (`ReadinessLogic.nightHistory`, `sleepDayHistory`). The same window as the
    /// sleep fetch, so every history sleep day is covered. Uses the read types already requested — no new permission.
    private func fetchRawSamples(
        for signal: ReadinessSignal,
        asOf: Date,
        calendar: Calendar
    ) async -> [RawSample] {
        guard let identifier = Self.quantityIdentifiers[signal],
              let quantityType = HKQuantityType.quantityType(forIdentifier: identifier),
              let fetchStart = ReadinessLogic.sleepFetchStart(asOf: asOf, calendar: calendar) else {
            return []
        }
        let unit = Self.hkUnit(for: signal)
        let isPercent = signal == .bloodOxygen
        let predicate = HKQuery.predicateForSamples(withStart: fetchStart, end: asOf, options: .strictStartDate)

        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: quantityType,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
            ) { _, samples, error in
                if let error {
                    print("[FitLog][HealthKit] \(signal.rawValue) raw-sample query error: \(error.localizedDescription)")
                }
                let raw = (samples as? [HKQuantitySample] ?? []).map { sample in
                    let value = sample.quantity.doubleValue(for: unit)
                    return RawSample(value: isPercent ? value * 100 : value, date: sample.startDate) // fraction → %
                }
                continuation.resume(returning: raw)
            }
            store.execute(query)
        }
    }

    /// One value per day over the trailing baseline window for a quantity signal,
    /// aggregated as sum (load) or average (discrete). Dated at the start of each day. Used for resting heart rate
    /// (Apple's daily value) and the three load signals.
    private func fetchDailyHistory(
        for signal: ReadinessSignal,
        asOf: Date,
        calendar: Calendar
    ) async -> [ReadingSample] {
        guard let identifier = Self.quantityIdentifiers[signal],
              let quantityType = HKQuantityType.quantityType(forIdentifier: identifier),
              let windowStart = calendar.date(byAdding: .day, value: -ReadinessLogic.baselineWindowDays, to: asOf) else {
            return []
        }

        let unit = Self.hkUnit(for: signal)
        // Resolve the MainActor-isolated aggregation choice HERE, then capture the
        // plain Bool into the nonisolated HealthKit callback below.
        let cumulative = Self.isCumulative(signal)
        let options: HKStatisticsOptions = cumulative ? .cumulativeSum : .discreteAverage
        let anchor = calendar.startOfDay(for: windowStart)
        let predicate = HKQuery.predicateForSamples(withStart: windowStart, end: asOf, options: .strictStartDate)

        return await withCheckedContinuation { continuation in
            let query = HKStatisticsCollectionQuery(
                quantityType: quantityType,
                quantitySamplePredicate: predicate,
                options: options,
                anchorDate: anchor,
                intervalComponents: DateComponents(day: 1)
            )
            query.initialResultsHandler = { _, collection, error in
                // Surface the error so a failed query is no longer silently
                // indistinguishable from "no data" (state 4). Read-only; log only.
                if let error {
                    print("[FitLog][HealthKit] \(signal.rawValue) daily-history query error: \(error.localizedDescription)")
                }
                var samples: [ReadingSample] = []
                collection?.enumerateStatistics(from: windowStart, to: asOf) { stats, _ in
                    let quantity = cumulative ? stats.sumQuantity() : stats.averageQuantity()
                    guard let quantity else { return }
                    var value = quantity.doubleValue(for: unit)
                    if signal == .bloodOxygen { value *= 100 } // fraction → %
                    samples.append(ReadingSample(value: value, date: stats.startDate))
                }
                continuation.resume(returning: samples)
            }
            store.execute(query)
        }
    }

    /// Sleep: the raw ASLEEP segments over the trailing window. Every figure built from them is pure
    /// (`ReadinessLogic.sleepHistory` and the night signals' `nightHistory` — the 6 PM-to-6 PM sleep day, merged
    /// into a union); this method only reads samples.
    private func fetchAsleepSegments(
        asOf: Date,
        calendar: Calendar
    ) async -> [SleepSegment] {
        // The lower bound reaches `ReadinessLogic.sleepFetchMargin` (24 h) before the first history sleep
        // day's 6 PM start: the query filters on START date, so a sample that starts before that 6 PM but runs
        // into it would otherwise be missed.
        guard let sleepType = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis),
              let fetchStart = ReadinessLogic.sleepFetchStart(asOf: asOf, calendar: calendar) else {
            return []
        }

        let asleepValues: Set<Int> = [
            HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue,
            HKCategoryValueSleepAnalysis.asleepCore.rawValue,
            HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
            HKCategoryValueSleepAnalysis.asleepREM.rawValue
        ]
        let predicate = HKQuery.predicateForSamples(withStart: fetchStart, end: asOf, options: .strictStartDate)

        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: sleepType,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
            ) { _, samples, error in
                if let error {
                    print("[FitLog][HealthKit] sleep query error: \(error.localizedDescription)")
                }
                let segs = (samples as? [HKCategorySample] ?? [])
                    .filter { asleepValues.contains($0.value) }
                    .map { SleepSegment(start: $0.startDate, end: $0.endDate) }
                continuation.resume(returning: segs)
            }
            store.execute(query)
        }
    }
}

/// Runs one async operation at a time, on the main actor, and never drops a newer request: a `run` made while an
/// earlier one is in flight QUEUES its operation and returns at once; when the run in flight ends, the queued
/// operation runs ONCE MORE, with a fresh `now()`. Several calls during one run coalesce into that one re-run (the
/// latest call's operation). So a refresh suspended overnight can't leave yesterday's `asOf` on screen after the
/// morning's foreground refresh arrived during it. Main-actor isolation makes the check-and-set atomic between
/// suspension points.
@MainActor
final class RefreshGate {
    typealias Operation = @MainActor (_ asOf: Date) async -> Void

    private(set) var isRunning = false
    /// The latest call's operation, made while a run was in flight; it runs once that run ends.
    private var pending: Operation?
    private let now: @MainActor () -> Date

    init(now: @escaping @MainActor () -> Date = { Date() }) {
        self.now = now
    }

    /// Runs `operation` with `now()`, then the operation queued meanwhile (if any), with a fresh `now()`, until none
    /// is queued. A call made while a run is in flight queues its operation and returns false at once; otherwise it
    /// returns true once everything has run.
    @discardableResult
    func run(_ operation: @escaping Operation) async -> Bool {
        guard !isRunning else {
            pending = operation
            return false
        }
        isRunning = true
        defer { isRunning = false }
        var next: Operation? = operation
        while let current = next {
            await current(now())
            next = pending
            pending = nil
        }
        return true
    }
}
