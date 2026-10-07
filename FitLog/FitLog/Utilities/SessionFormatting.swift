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
    /// e.g. "Wed · Jul 22". `timeZone` and `locale` default to the device's (auto-updating — the same a plain
    /// `DateFormatter` uses, including the user's region preferences); only a test passes others.
    static func dateLabel(_ date: Date, timeZone: TimeZone = .autoupdatingCurrent,
                          locale: Locale = .autoupdatingCurrent) -> String {
        let f = DateFormatter()
        f.locale = locale
        f.timeZone = timeZone
        f.dateFormat = "EEE' · 'MMM d"
        return f.string(from: date)
    }

    /// A workout's START TIME as the user reads it (follow-up bh, operator decision 2026-10-06), in the device's
    /// local time zone and its 12/24-hour setting (the system's short time style): the time of day when the start was
    /// TODAY — "6:42 PM" — and `dateLabel` plus the time when it was an earlier day — "Mon · Oct 5 · 6:42 PM".
    /// "Today" is decided from `now`, an injectable clock, in `timeZone`, so the result is deterministic in tests and
    /// correct around midnight.
    static func startTimeLabel(_ start: Date, now: Date = Date(),
                               timeZone: TimeZone = .autoupdatingCurrent,
                               locale: Locale = .autoupdatingCurrent) -> String {
        let f = DateFormatter()
        f.locale = locale
        f.timeZone = timeZone
        f.dateStyle = .none
        f.timeStyle = .short
        let time = f.string(from: start)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        if calendar.isDate(start, inSameDayAs: now) { return time }
        return "\(dateLabel(start, timeZone: timeZone, locale: locale)) · \(time)"
    }
}
