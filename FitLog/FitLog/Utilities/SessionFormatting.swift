import Foundation

/// Shared derivation of a session's DISPLAYED title + date, used by both Home
/// (`TodayView`, `SessionRow`) and History so the two screens read identically.
///
/// LOCKED session-title rule (see docs/features/history.md §"Session title"):
/// the title is derived at display time — cap exercise names at 2, then
/// "· +N more"; the date line is weekday-prefixed ("Wed · Jul 22"). Not stored,
/// not a routine name. Uses the LOCKED separator ` · ` (U+00B7, single space).
enum SessionFormatting {

    /// "Bench Press" / "Bench Press, Squat" (≤2) or "Bench Press, Squat · +1 more"
    /// (>2). Empty string when there are no names.
    static func exerciseTitle(_ names: [String]) -> String {
        guard !names.isEmpty else { return "" }
        if names.count <= 2 { return names.joined(separator: ", ") }
        let shown = names.prefix(2).joined(separator: ", ")
        return "\(shown) · +\(names.count - 2) more"
    }

    /// Weekday-prefixed short date joined by the LOCKED ` · ` separator,
    /// e.g. "Wed · Jul 22".
    static func dateLabel(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "EEE' · 'MMM d"
        return f.string(from: date)
    }
}
