import Foundation

enum UserDefaultsKeys {
    static let displayUnit = "displayUnit"
    static let lastSelectedExerciseID = "lastSelectedExerciseID"
    static let defaultBodyweightKg = "defaultBodyweightKg"
    static let barWeightKg = "barWeightKg"
    static let appearance = "appearance"  // "system" | "light" | "dark"
    /// Set to true when a store migration failure occurred and files were preserved.
    /// ContentView reads this to show a one-time recovery notice; cleared on dismiss.
    static let storeRecoveryOccurred = "storeRecoveryOccurred"
    /// Set to true once the one-time ghost-data cleanup (discarded-session rows) has run.
    static let ghostCleanupV1Done = "ghostCleanup_v1_done"
    /// Set to true once the one-time v4→v5 bodyweight backfill (per-session
    /// bodyweightKg → BodyweightEntry) has run. Guards BodyweightBackfill.run.
    static let didBackfillBodyweightV5 = "didBackfillBodyweight_v5"

    /// US standard Olympic bar, 45 lb ≈ 20.41 kg. Used for the plate-math hint.
    static let defaultBarWeightKg = 20.41
}

extension DateFormatter {
    static func localDayKey(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: date)
    }
}
