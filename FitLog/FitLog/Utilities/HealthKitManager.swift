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

    /// The HRV week trend and resting heart rate rising (HK15 as amended 2026-11-08), from the same HRV and resting
    /// heart rate night histories as `signals` — `ReadinessRubric.trends`. In memory only; the verdict reads
    /// them, and only the card's summary is recorded.
    private(set) var trends: ReadinessTrends = .none

    /// When `signals` was last recomputed — the card's and the detail screen's "Read at <time>".
    private(set) var lastRefreshed: Date?

    /// Heart rate has never been asked for this user (F3, 2026-11-08): they connected Health before the night-time
    /// resting heart rate needed it. Set by each refresh from iOS's request status, only once Health has been asked
    /// (`ReadinessHeartRatePermission.needsPermission`); cleared for the rest of the app session once the primer is
    /// dismissed by any route (`heartRatePrimerDismissed`). In memory only (HK3) — a later launch starts afresh. While
    /// set, the card shows "Allow heart rate for your morning reading" and its tap opens the primer.
    var needsHeartRatePermission: Bool { heartRatePermission.needsPermission }

    /// This app session's heart-rate permission flag (`ReadinessHeartRatePermissionSession`).
    private(set) var heartRatePermission = ReadinessHeartRatePermissionSession()

    /// The Health primer closed — Continue, Not Now, Cancel or a swipe: the card stops asking for heart rate for the rest
    /// of this app session, so its tap reaches the detail screen again.
    func heartRatePrimerDismissed() {
        heartRatePermission.dismissPrimer()
    }

    /// Lets only one `refresh()` run at a time: Today's appearance and its return to the foreground can ask at
    /// the same moment. A call made during a run is queued and runs once after it, on a fresh clock — never dropped.
    @ObservationIgnored private let refreshGate = RefreshGate()
    /// A refresh is running through the gate, from its start until no queued re-run is left — observable, via the gate.
    var isRefreshing: Bool { refreshGate.isRunning }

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
    /// Front triad (shown first): sleep, HRV (SDNN), resting heart rate — the night-time resting heart rate, worked out
    /// from heart rate (F3; Apple's own daily resting heart rate is no longer read).
    /// Show-more signals: respiratory rate, wrist temperature (sleeping),
    /// active energy + exercise time (yesterday's load), blood oxygen, step count.
    @ObservationIgnored let readTypes: Set<HKObjectType> = HealthKitManager.makeReadTypes()

    static func makeReadTypes() -> Set<HKObjectType> {
        var types = Set<HKObjectType>()

        if let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) {
            types.insert(sleep)
        }
        // Heart rate: not a signal row — the source of the night-time resting heart rate (`ReadinessNightHeartRate`).
        if let heartRate = HKQuantityType.quantityType(forIdentifier: .heartRate) {
            types.insert(heartRate)
        }
        for id in HealthKitManager.quantityIdentifiers.values {
            if let type = HKQuantityType.quantityType(forIdentifier: id) {
                types.insert(type)
            }
        }
        return types
    }

    /// The HK quantity identifier backing each quantity signal read as itself (sleep is a category type, handled
    /// separately; resting heart rate is worked out from heart rate, `fetchHeartRateSamples`).
    @ObservationIgnored static let quantityIdentifiers: [ReadinessSignal: HKQuantityTypeIdentifier] = [
        .hrv:              .heartRateVariabilitySDNN,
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
        case .restingHeartRate: return HKUnit.count().unitDivided(by: .minute()) // bpm (read from heart rate)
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
        // The whole read set has now been asked, heart rate included (iOS shows only the types not asked before).
        heartRatePermission.dismissPrimer()
    }

    /// Whether heart rate still needs asking (F3): iOS's request status for the read set, only once Health has been
    /// asked, and never again this session once the primer was dismissed. A failed status check leaves it unset.
    private func checkHeartRatePermission() async {
        guard hasRequestedAuthorization, !heartRatePermission.primerDismissed else {
            heartRatePermission.update(hasRequested: hasRequestedAuthorization, status: .unknown)
            return
        }
        let status: HealthAuthorizationRequestStatus
        do {
            switch try await store.statusForAuthorizationRequest(toShare: [], read: readTypes) {
            case .shouldRequest: status = .shouldRequest
            case .unnecessary:   status = .unnecessary
            default:             status = .unknown
            }
        } catch {
            print("[FitLog][HealthKit] authorization status error: \(error.localizedDescription)")
            status = .unknown
        }
        heartRatePermission.update(hasRequested: hasRequestedAuthorization, status: status)
    }

    // MARK: - Refresh (orchestration: fetch → pure logic)

    /// Fetch every signal and recompute `signals` and `deviations`. Device-only. Each signal's raw
    /// samples are reduced by the PURE logic — sleep, HRV, respiratory rate, blood oxygen, wrist temperature and
    /// resting heart rate per 6 PM-to-6 PM sleep day (the night signals: the mean of the samples taken while asleep;
    /// resting heart rate: the lowest 30-minute mean within one stretch of sleep), the three load signals as daily
    /// values — and `ReadinessLogic.currentReading` picks each current reading; then `ReadinessLogic.displayState(...)`
    /// selects the baseline and state, and `ReadinessLogic.deviation(from:...)` builds the deviation on that state from
    /// the same history. This persists nothing (the daily readiness history is written after a refresh by the shared
    /// record-writing step, `ReadinessRefresh`, through `ReadinessHistoryStore` — HK10). The clock is the gate's
    /// (`RefreshGate`, `Date()`): a call made while another is still running returns at once, and its refresh runs
    /// once that one ends, as of THEN.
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
            if lastRefreshed != nil, UITestSeed.readinessHoldRefreshActive { await UITestSeed.holdReadinessRefresh() }
            let fixture = UITestSeed.readinessFixture(asOf: asOf, calendar: calendar)
            signals = fixture.signals
            deviations = fixture.deviations
            strain = fixture.strain
            trends = fixture.trends
            // `-uitestHeartRateNotAsked`: an existing user not yet asked for heart rate, in memory only.
            heartRatePermission.update(hasRequested: true,
                                       status: UITestSeed.heartRateNotAskedActive ? .shouldRequest : .unnecessary)
            lastRefreshed = fixture.asOf
            return
        }
        #endif
        guard isHealthDataAvailable else {
            signals = []
            deviations = []
            strain = .none
            trends = .none
            heartRatePermission.update(hasRequested: false, status: .unknown)
            lastRefreshed = asOf
            return
        }
        await checkHeartRatePermission()

        // One sleep read, shared: sleep's own figures, the asleep union each night signal is averaged inside, and the
        // per-night spans the heart-rate read is bounded to.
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
            case .restingHeartRate:
                // The night-time resting heart rate (HK14 as amended 2026-11-08), from heart rate read only while asleep.
                let intervals = ReadinessNightHeartRate.readIntervals(asleepSegments: asleepSegments,
                                                                      asOf: asOf, calendar: calendar)
                let samples = await fetchHeartRateSamples(in: intervals)
                history = ReadinessNightHeartRate.history(samples: samples, asleepSegments: asleepSegments,
                                                          asOf: asOf, calendar: calendar)
            case .activeEnergy, .exerciseTime, .steps:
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

    /// The HEART-RATE samples of each night — ONE `HKSampleQuery` whose predicate is the OR of one `.strictStartDate`
    /// window per sleep day, spanning that sleep day's asleep union from its first start to its last end
    /// (`ReadinessNightHeartRate.readIntervals`, about 61 terms), sorted by start; never an unbounded heart-rate query,
    /// and no fallback. A sample in an awake gap inside a span is read but never counted (the measure assigns samples
    /// to stretches). One `RawSample` per Health sample, in bpm, dated at its start. No sleep → no query. A declined
    /// read returns no samples (iOS hides read grants).
    private func fetchHeartRateSamples(in intervals: [DateInterval]) async -> [RawSample] {
        guard !intervals.isEmpty,
              let heartRateType = HKQuantityType.quantityType(forIdentifier: .heartRate) else {
            return []
        }
        let unit = Self.hkUnit(for: .restingHeartRate)
        let predicate = NSCompoundPredicate(orPredicateWithSubpredicates: intervals.map {
            HKQuery.predicateForSamples(withStart: $0.start, end: $0.end, options: .strictStartDate)
        })

        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: heartRateType,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
            ) { _, samples, error in
                if let error {
                    print("[FitLog][HealthKit] heart-rate query error: \(error.localizedDescription)")
                }
                let raw = (samples as? [HKQuantitySample] ?? []).map {
                    RawSample(value: $0.quantity.doubleValue(for: unit), date: $0.startDate)
                }
                continuation.resume(returning: raw)
            }
            store.execute(query)
        }
    }

    /// One value per day over the trailing baseline window for a quantity signal,
    /// aggregated as sum (load) or average (discrete). Dated at the start of each day. Used for the three load
    /// signals.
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
