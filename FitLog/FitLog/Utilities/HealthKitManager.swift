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
/// **LOCKED — read-only, no storage, no schema (docs/features/healthkit.md):**
/// FitLog requests READ access only (`toShare: []`), never writes back to HealthKit,
/// and NEVER persists any Health reading. Readings are plain in-memory value types
/// for display — Health owns the data and already keeps its own history, so a second
/// copy would only drift.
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
    /// populated by `refresh()`. Never persisted.
    private(set) var signals: [SignalDisplayState] = []

    /// Each signal's deviation from its usual, built by `refresh()` from the same local history as `signals`
    /// (`ReadinessLogic.deviation(from:…)`, on each display state). In memory only, never persisted; no view reads
    /// it yet (Phase 5.4 slice 1).
    private(set) var deviations: [SignalDeviation] = []

    /// When `signals` was last recomputed.
    private(set) var lastRefreshed: Date?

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
    /// samples are reduced here, then `ReadinessLogic.displayState(...)` (pure)
    /// selects the baseline and state, and `ReadinessLogic.deviation(from:...)` (pure) builds the
    /// deviation on that state from the same history. Nothing is persisted.
    func refresh(asOf: Date = Date(), calendar: Calendar = .current) async {
        #if DEBUG && targetEnvironment(simulator)
        // UI-test fixture (`-uitestReadinessFixture`, simulator-only): fixed, plausible display states instead of a
        // HealthKit read, so the Readiness detail screen can be captured. No HealthKit call is made.
        if UITestSeed.readinessFixtureActive {
            signals = UITestSeed.readinessFixtureSignals(asOf: asOf)
            deviations = []
            lastRefreshed = asOf
            return
        }
        #endif
        guard isHealthDataAvailable else {
            signals = []
            deviations = []
            lastRefreshed = asOf
            return
        }

        var results: [SignalDisplayState] = []
        var deviationResults: [SignalDeviation] = []
        for signal in ReadinessSignal.allCases {
            let history: [ReadingSample]
            let latest: ReadingSample?

            if signal == .sleep {
                (history, latest) = await fetchSleep(asOf: asOf, calendar: calendar)
            } else {
                history = await fetchDailyHistory(for: signal, asOf: asOf, calendar: calendar)
                latest = ReadinessLogic.latest(from: history, window: signal.window, asOf: asOf, calendar: calendar)
            }

            let display = ReadinessLogic.displayState(
                signal: signal,
                latest: latest,
                history: history,
                asOf: asOf,
                calendar: calendar
            )
            results.append(display)
            deviationResults.append(
                ReadinessLogic.deviation(from: display, history: history, asOf: asOf, calendar: calendar)
            )
        }

        signals = results
        deviations = deviationResults
        lastRefreshed = asOf
    }

    // MARK: - FETCH layer (thin, device-only — NO baseline/state logic here)
    //
    // The current-window ("last night" / "yesterday") selection is PURE and lives in
    // `ReadinessLogic.latest(...)` so it is unit-testable without a live Health store.

    /// One value per day over the trailing baseline window for a quantity signal,
    /// aggregated as sum (load) or average (discrete). Dated at the start of each day.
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

    /// Sleep: raw asleep segments over the trailing window → (per-sleep-day asleep-hours
    /// history, last-night hours). Both figures are pure (`ReadinessLogic.sleepHistory` and
    /// `ReadinessLogic.lastNightAsleepHours` — the 6 PM-to-6 PM sleep day, merged into a
    /// union); this method only reads samples.
    private func fetchSleep(
        asOf: Date,
        calendar: Calendar
    ) async -> (history: [ReadingSample], latest: ReadingSample?) {
        // The lower bound reaches `ReadinessLogic.sleepFetchMargin` (24 h) before the first history sleep
        // day's 6 PM start: the query filters on START date, so a sample that starts before that 6 PM but runs
        // into it would otherwise be missed.
        guard let sleepType = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis),
              let fetchStart = ReadinessLogic.sleepFetchStart(asOf: asOf, calendar: calendar) else {
            return ([], nil)
        }

        let asleepValues: Set<Int> = [
            HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue,
            HKCategoryValueSleepAnalysis.asleepCore.rawValue,
            HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
            HKCategoryValueSleepAnalysis.asleepREM.rawValue
        ]
        let predicate = HKQuery.predicateForSamples(withStart: fetchStart, end: asOf, options: .strictStartDate)

        let segments: [SleepSegment] = await withCheckedContinuation { continuation in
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

        let history = ReadinessLogic.sleepHistory(asleepSegments: segments, asOf: asOf, calendar: calendar)
        let lastNightHours = ReadinessLogic.lastNightAsleepHours(
            asleepSegments: segments,
            asOf: asOf,
            calendar: calendar
        )
        let latest = lastNightHours.map { ReadingSample(value: $0, date: calendar.startOfDay(for: asOf)) }

        return (history, latest)
    }
}
