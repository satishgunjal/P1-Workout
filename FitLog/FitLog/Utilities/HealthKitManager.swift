import Foundation
import HealthKit

/// Central HealthKit access point for the readiness feature.
///
/// **Stage 1 scope (this file):** define the full read-set and perform the
/// authorization request only. There are deliberately NO read/query methods and
/// NO baseline logic yet — those are Stage 2.
///
/// **LOCKED — read-only, no storage (see docs/features/healthkit.md):**
/// FitLog requests READ access only (`toShare: []`), never writes back to
/// HealthKit, and never persists any Health reading in SwiftData or UserDefaults.
/// Health owns the data and already keeps its own history; a second copy would
/// only drift.
@MainActor
final class HealthKitManager {
    static let shared = HealthKitManager()

    private let store = HKHealthStore()

    private init() {}

    enum HealthKitError: Error {
        /// This device cannot provide Health data at all (e.g. iPad without Health).
        case notAvailable
    }

    /// Whether Health data is available on this device at all. Guard every
    /// HealthKit interaction with this — on unsupported devices it is `false`.
    var isHealthDataAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// The full set of read types the readiness feature consumes. Requested
    /// together in ONE authorization prompt (the whole package, not incrementally).
    /// READ-ONLY: there is no matching share/write set anywhere.
    ///
    /// Front triad (shown first in Stage 2): sleep, HRV (SDNN), resting heart rate.
    /// Show-more signals: respiratory rate, wrist temperature (sleeping),
    /// active energy + exercise time (yesterday's load), blood oxygen, step count.
    let readTypes: Set<HKObjectType> = HealthKitManager.makeReadTypes()

    private static func makeReadTypes() -> Set<HKObjectType> {
        var types = Set<HKObjectType>()

        // Sleep is a category type; the rest are quantity types.
        if let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) {
            types.insert(sleep)
        }

        let quantityIdentifiers: [HKQuantityTypeIdentifier] = [
            .heartRateVariabilitySDNN,       // HRV (SDNN)
            .restingHeartRate,               // resting heart rate
            .respiratoryRate,                // respiratory rate
            .appleSleepingWristTemperature,  // wrist temperature (sleeping)
            .activeEnergyBurned,             // yesterday's load — active energy
            .appleExerciseTime,              // yesterday's load — exercise minutes
            .oxygenSaturation,               // blood oxygen
            .stepCount                       // activity / steps
        ]
        for id in quantityIdentifiers {
            if let type = HKQuantityType.quantityType(forIdentifier: id) {
                types.insert(type)
            }
        }

        return types
    }

    /// Present the system Health permission sheet for the full read-set at once.
    ///
    /// Read-only: `toShare` is empty. iOS never reveals the user's actual grant/deny
    /// choice per type for READ access (a privacy design), so callers do NOT treat
    /// the return of this call as "granted" — a deny is handled later at read time
    /// (Stage 2) by simply having no data, never fabricated values.
    ///
    /// Throws `HealthKitError.notAvailable` if the device has no Health support, so
    /// the primer can back out cleanly rather than presenting an empty sheet.
    func requestAuthorization() async throws {
        guard isHealthDataAvailable else { throw HealthKitError.notAvailable }
        try await store.requestAuthorization(toShare: [], read: readTypes)
    }
}
