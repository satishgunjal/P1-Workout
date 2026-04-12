import Foundation

enum UserDefaultsKeys {
    static let displayUnit = "displayUnit"
    static let lastSelectedExerciseID = "lastSelectedExerciseID"
    static let defaultBodyweightKg = "defaultBodyweightKg"
}

extension DateFormatter {
    static func localDayKey(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: date)
    }
}
