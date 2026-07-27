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

    /// When `signals` was last recomputed.
    private(set) var lastRefreshed: Date?

    /// Whether we have ever presented the Health authorization sheet. APP UI STATE
    /// (not a Health reading) — it decides whether the Today card shows the "Connect"
    /// prompt or the readiness triad. Persisted because iOS does not expose read-auth
    /// status. Observed so the card updates when the primer completes.
    private(set) var hasRequestedAuthorization: Bool =
        UserDefaults.standard.bool(forKey: UserDefaultsKeys.hasRequestedHealthAuth)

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

    /// Fetch every signal and recompute `signals`. Device-only. Each signal's raw
    /// samples are reduced here, then `ReadinessLogic.displayState(...)` (pure)
    /// selects the baseline and state. Nothing is persisted.
    func refresh(asOf: Date = Date(), calendar: Calendar = .current) async {
        guard isHealthDataAvailable else {
            signals = []
            lastRefreshed = asOf
            return
        }

        var results: [SignalDisplayState] = []
        for signal in ReadinessSignal.allCases {
            let history: [ReadingSample]
            let latest: ReadingSample?

            if signal == .sleep {
                (history, latest) = await fetchSleep(asOf: asOf, calendar: calendar)
            } else {
                history = await fetchDailyHistory(for: signal, asOf: asOf, calendar: calendar)
                latest = ReadinessLogic.latest(from: history, window: signal.window, asOf: asOf, calendar: calendar)
            }

            results.append(
                ReadinessLogic.displayState(
                    signal: signal,
                    latest: latest,
                    history: history,
                    asOf: asOf,
                    calendar: calendar
                )
            )
        }

        signals = results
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

    /// Sleep: raw asleep segments over the trailing window → (daily asleep-hours
    /// history, last-night hours). The midnight-aware "main session" selection is
    /// pure (`ReadinessLogic.lastNightAsleepHours`); this method only reads samples.
    private func fetchSleep(
        asOf: Date,
        calendar: Calendar
    ) async -> (history: [ReadingSample], latest: ReadingSample?) {
        guard let sleepType = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis),
              let windowStart = calendar.date(byAdding: .day, value: -ReadinessLogic.baselineWindowDays, to: asOf) else {
            return ([], nil)
        }

        let asleepValues: Set<Int> = [
            HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue,
            HKCategoryValueSleepAnalysis.asleepCore.rawValue,
            HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
            HKCategoryValueSleepAnalysis.asleepREM.rawValue
        ]
        let predicate = HKQuery.predicateForSamples(withStart: windowStart, end: asOf, options: .strictStartDate)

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

        // Daily asleep-hours history: one point per night (attributed to the morning
        // it ended), summing asleep segments that ended that day.
        var byDay: [Date: TimeInterval] = [:]
        for segment in segments {
            let day = calendar.startOfDay(for: segment.end)
            byDay[day, default: 0] += segment.duration
        }
        let history = byDay
            .map { ReadingSample(value: $0.value / 3600.0, date: $0.key) }
            .sorted { $0.date < $1.date }

        let lastNightHours = ReadinessLogic.lastNightAsleepHours(
            asleepSegments: segments,
            asOf: asOf,
            calendar: calendar
        )
        let latest = lastNightHours.map { ReadingSample(value: $0, date: calendar.startOfDay(for: asOf)) }

        return (history, latest)
    }

#if DEBUG
    // MARK: - TEMPORARY wrist-temperature diagnostic (DEBUG only)
    //
    // Logs FACTS to the Xcode console (via `print`, guaranteed to appear — os_log/Logger
    // showed nothing in Console.app) to find why wrist temperature reads empty while the
    // data is visible in Apple Health and the read toggle is ON. READ-ONLY, nothing
    // stored. REMOVE once the cause is identified (tracked in docs/decisions.md).

    /// Run the full wrist-temp probe. Safe to call on the readiness refresh.
    func runWristTempDiagnostic(asOf: Date = Date(), calendar: Calendar = .current) async {
        // (1) Always-fires entry line — confirms the code path is reached at all.
        print("DIAG wristTemp fetch entered")

        // (2) Authorization status for wrist temp + resting HR (control).
        // NOTE: for READ types iOS returns `.sharingDenied` even when the user GRANTED
        // read access (a privacy design), so only `.notDetermined` is conclusive
        // (= never effectively requested). A `.sharingDenied` here does NOT prove denial.
        if let wt = HKObjectType.quantityType(forIdentifier: .appleSleepingWristTemperature) {
            let s = store.authorizationStatus(for: wt)
            print("DIAG authStatus wristTemp = \(s.rawValue) (\(Self.authName(s)))")
        }
        if let rhr = HKObjectType.quantityType(forIdentifier: .restingHeartRate) {
            let s = store.authorizationStatus(for: rhr)
            print("DIAG authStatus restingHR = \(s.rawValue) (\(Self.authName(s)))")
        }

        // (3) Direct sample query (bypasses HKStatisticsCollectionQuery), last 90 days,
        // no strict predicate — for wrist temp AND resting HR (the control that works).
        await directSampleProbe(.appleSleepingWristTemperature,
                                unit: .degreeCelsius(),
                                label: "wristTemp",
                                asOf: asOf, calendar: calendar)
        await directSampleProbe(.restingHeartRate,
                                unit: HKUnit.count().unitDivided(by: .minute()),
                                label: "restingHR (control)",
                                asOf: asOf, calendar: calendar)

        // (4) Production statistics-path count for wrist temp — compare to the direct count.
        let stats = await fetchDailyHistory(for: .wristTemperature, asOf: asOf, calendar: calendar)
        let recent = stats.max(by: { $0.date < $1.date })
        print("DIAG statistics wristTemp buckets = \(stats.count); mostRecent = "
              + (recent.map { "\($0.date) = \($0.value)" } ?? "none"))
    }

    private static func authName(_ s: HKAuthorizationStatus) -> String {
        switch s {
        case .notDetermined:     return "notDetermined"
        case .sharingDenied:     return "sharingDenied"
        case .sharingAuthorized: return "sharingAuthorized"
        @unknown default:        return "unknown"
        }
    }

    /// Plain `HKSampleQuery` over the last 90 days (no strict predicate); prints the raw
    /// sample count and the most-recent sample's date + value.
    private func directSampleProbe(
        _ id: HKQuantityTypeIdentifier,
        unit: HKUnit,
        label: String,
        asOf: Date,
        calendar: Calendar
    ) async {
        guard let type = HKQuantityType.quantityType(forIdentifier: id),
              let start = calendar.date(byAdding: .day, value: -90, to: asOf) else {
            print("DIAG \(label): type unavailable")
            return
        }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: asOf, options: [])
        let sort = [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            let q = HKSampleQuery(sampleType: type, predicate: predicate,
                                  limit: HKObjectQueryNoLimit, sortDescriptors: sort) { _, samples, error in
                if let error {
                    print("DIAG \(label) sample query error: \(error.localizedDescription)")
                }
                let qs = (samples as? [HKQuantitySample]) ?? []
                if let recent = qs.first {
                    print("DIAG \(label): count=\(qs.count), mostRecent=\(recent.endDate) value=\(recent.quantity.doubleValue(for: unit))")
                } else {
                    print("DIAG \(label): count=0, no samples in last 90 days")
                }
                cont.resume()
            }
            store.execute(q)
        }
    }
#endif
}
