import Foundation

/// Shared derivation of a session's DISPLAYED title + date, used by both Home
/// (`TodayView`, `SessionRow`) and History so the two screens read identically.
///
/// LOCKED session-title rule (see docs/features/history.md §"Session title"):
/// the title is derived at display time — cap exercises at 2, then "· +N more",
/// each exercise followed by the variation parts all its sets in that session
/// share (amended 2026-11-02; the entries come from
/// `VariationFormatting.sessionExerciseEntries`); the date line is
/// weekday-prefixed ("Wed · Jul 22"), a workout's made from its day
/// (`dateLabel(for:)`, `WorkoutDay`). Not stored, not a routine name. Uses the
/// LOCKED separator ` · ` (U+00B7, single space).
enum SessionFormatting {

    /// The exercise line from a session's title entries (each already carrying its shared variation parts):
    /// "Pull-up" / "Pull-up, Bench Press · Dumbbell" (≤2) or "Pull-up, Bench Press · Dumbbell · +1 more" (>2),
    /// joined by ", " in the order given. Empty string when there are no entries.
    static func exerciseTitle(_ names: [String]) -> String {
        let parts = exerciseTitleParts(names)
        guard let more = parts.more else { return parts.names }
        return "\(parts.names) \(more)"
    }

    /// The exercise line in its two pieces, for drawing (`SessionTitleLine`): the names — the first 2 entries joined
    /// by ", ", the piece that may shorten — and the cap marker "· +N more", which is NEVER cut off (nil at ≤2
    /// entries). `exerciseTitle` is the two joined by one space, so the text is the same either way.
    static func exerciseTitleParts(_ names: [String]) -> (names: String, more: String?) {
        guard names.count > 2 else { return (names.joined(separator: ", "), nil) }
        return (names.prefix(2).joined(separator: ", "), "· +\(names.count - 2) more")
    }

    /// Weekday-prefixed short date joined by the LOCKED ` · ` separator, e.g. "Wed · Jul 22" — with the year
    /// ONLY when the date is not in the current year, "Fri · Oct 17, 2025" (HI7, amended 2026-10-18). "The current
    /// year" is decided from `now`, an injectable clock, in `calendar` set to `timeZone`, so tests are deterministic.
    /// `timeZone`, `locale` and `calendar` default to the device's (auto-updating — the same a plain `DateFormatter`
    /// uses, including the user's region preferences); only a test passes others.
    static func dateLabel(_ date: Date, timeZone: TimeZone = .autoupdatingCurrent,
                          locale: Locale = .autoupdatingCurrent, now: Date = Date(),
                          calendar: Calendar = .autoupdatingCurrent) -> String {
        var cal = calendar
        cal.timeZone = timeZone
        let sameYear = cal.component(.year, from: date) == cal.component(.year, from: now)
        return dateLineText(date, withYear: !sameYear, calendar: cal, locale: locale)
    }

    /// HI7's date line of a WORKOUT, from its day (`WorkoutDay` — the stored day, or for an unreadable one the moment's
    /// day in the phone's zone): "Fri · Nov 27", with the year only when the day's year is not the year of the phone's
    /// day of now (`WorkoutDay.today(now:timeZone:)`) — "Fri · Oct 17, 2025". The day is formatted in
    /// `WorkoutDay.fixedCalendar` (Gregorian, UTC), so no time zone moves it; `timeZone` decides only today's year.
    /// The clock, zone and locale default to the device's; only a test passes others. Same text form as
    /// `dateLabel(_:timeZone:locale:now:calendar:)` — both build it in `dateLineText`.
    static func dateLabel(for day: WorkoutDay, now: Date = Date(), timeZone: TimeZone = .autoupdatingCurrent,
                          locale: Locale = .autoupdatingCurrent) -> String {
        let withYear = day.year != WorkoutDay.today(now: now, timeZone: timeZone).year
        return dateLineText(day.fixedDate, withYear: withYear, calendar: WorkoutDay.fixedCalendar, locale: locale)
    }

    /// The ONE place the date line's text is built, for both `dateLabel` forms: `date` in `calendar` (and its time
    /// zone) with `locale`, as "EEE' · 'MMM d", or "EEE' · 'MMM d', 'y" when `withYear`.
    private static func dateLineText(_ date: Date, withYear: Bool, calendar: Calendar, locale: Locale) -> String {
        let f = DateFormatter()
        f.locale = locale
        f.timeZone = calendar.timeZone
        f.calendar = calendar
        f.dateFormat = withYear ? "EEE' · 'MMM d', 'y" : "EEE' · 'MMM d"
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
        return "\(dateLabel(start, timeZone: timeZone, locale: locale, now: now, calendar: calendar)) · \(time)"
    }
}
