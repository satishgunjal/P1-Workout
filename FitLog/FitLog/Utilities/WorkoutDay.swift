import Foundation

/// A workout's calendar DAY, as Gregorian year, month and day numbers — the one home of the pure day logic behind
/// every date line of a workout (docs/features/history.md HI7, "One title formatter on every surface").
///
/// The workout's day is its STORED DAY, `WorkoutSession.dayKey` ("yyyy-MM-dd", written once when the workout starts,
/// never changed — HI9), read as plain numbers: never shifted by the phone's time zone, so after a flight the line
/// still names the day the calendar marks. Only when the stored day is unreadable does the day come from the moment,
/// `startedAt`, in the phone's time zone of now — what the app showed before.
///
/// Day arithmetic never passes through a time zone: a day is placed in `fixedCalendar`, a Gregorian calendar fixed to
/// UTC, so 2026-11-27 is a Friday whatever zone the phone is in. The phone's zone is used only by `today` and the
/// fallback; `startOfDay(of:in:)` uses the zone of the calendar it is given. Reads nothing from the store beyond a
/// session's `dayKey` and `startedAt`; writes nothing.
struct WorkoutDay: Equatable, Hashable {
    let year: Int
    let month: Int
    let day: Int

    /// The fixed calendar every day is placed in: Gregorian, in UTC — like `AgentHealthHistory`'s day-key formatter —
    /// so a day's weekday and its neighbours never depend on the phone's zone.
    static let fixedCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }()

    /// 00:00 UTC of this day in `fixedCalendar` — the instant to format or count from with that calendar. Every day
    /// this type makes is a real Gregorian date, so the calendar always finds it; the epoch stands in only to avoid a
    /// force-unwrap.
    var fixedDate: Date {
        Self.fixedCalendar.date(from: DateComponents(year: year, month: month, day: day))
            ?? Date(timeIntervalSince1970: 0)
    }
}

extension WorkoutDay {

    /// The stored day `dayKey`, READABLE only when it is exactly four ASCII digits, "-", two digits, "-", two digits
    /// AND names a real Gregorian date: "2026-11-27" → (2026, 11, 27). Anything else is nil — "", "2026-11",
    /// "27/11/2026", "2026-1-01", " 2026-11-27", "2026-11-27T00", a month outside 1...12 ("2026-13-01") or a day the
    /// month does not have ("2026-02-30", never read as a day in March). No lenient reading: the numbers are placed
    /// in `fixedCalendar` and must come back unchanged.
    static func stored(_ dayKey: String) -> WorkoutDay? {
        let bytes = Array(dayKey.utf8)
        let dash = UInt8(ascii: "-")
        guard bytes.count == 10, bytes[4] == dash, bytes[7] == dash else { return nil }
        guard let year = digits(bytes[0..<4]), let month = digits(bytes[5..<7]), let day = digits(bytes[8..<10]),
              (1...12).contains(month), day >= 1 else { return nil }
        let candidate = WorkoutDay(year: year, month: month, day: day)
        guard let date = fixedCalendar.date(from: DateComponents(year: year, month: month, day: day)) else { return nil }
        let back = fixedCalendar.dateComponents([.year, .month, .day], from: date)
        guard back.year == year, back.month == month, back.day == day else { return nil }
        return candidate
    }

    /// The workout's day: the stored day `dayKey` when it is readable (`stored`); otherwise the Gregorian day of
    /// `startedAt` in `timeZone` — the phone's zone of now, its default; only a test passes another.
    init(dayKey: String, startedAt: Date, timeZone: TimeZone = .autoupdatingCurrent) {
        self = Self.stored(dayKey) ?? Self.day(of: startedAt, in: timeZone)
    }

    /// The workout's day of `session`, from its `dayKey` and `startedAt` — as `init(dayKey:startedAt:timeZone:)`.
    init(_ session: WorkoutSession, timeZone: TimeZone = .autoupdatingCurrent) {
        self.init(dayKey: session.dayKey, startedAt: session.startedAt, timeZone: timeZone)
    }

    /// This day written as "yyyy-MM-dd" text — four-digit year, two-digit month, two-digit day, zero-padded, ASCII
    /// digits — whatever the phone's locale and calendar: (2026, 11, 27) → "2026-11-27". For a readable stored day it
    /// gives back exactly the stored text (`stored`), so `WorkoutDay(session).dayKey` is the day Coach's read tools
    /// return (docs/features/agent-layer.md "Read tools").
    var dayKey: String { String(format: "%04d-%02d-%02d", year, month, day) }

    /// The first moment of `session`'s workout day in `calendar` — the day a training-load row is keyed by
    /// (docs/metrics.md "Training load"). For a READABLE stored day (`stored(session.dayKey)`) it is 00:00 of that
    /// year, month and day in `calendar`'s zone, never the phone's. The stored day's numbers are Gregorian, so they are
    /// placed in a Gregorian calendar carrying `calendar.timeZone` — the same instant `calendar` itself gives when it
    /// is Gregorian, and the right one when the phone's calendar is another (a Buddhist year 2026 is not 2026 CE).
    /// Should that calendar fail to place it, `calendar.startOfDay(for: session.startedAt)` stands in. For an
    /// UNREADABLE stored day it is `calendar.startOfDay(for: session.startedAt)` — the moment's day, what the app keyed
    /// by before.
    static func startOfDay(of session: WorkoutSession, in calendar: Calendar) -> Date {
        let fallback = calendar.startOfDay(for: session.startedAt)
        guard let day = stored(session.dayKey) else { return fallback }
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        return gregorian.date(from: DateComponents(year: day.year, month: day.month, day: day.day)) ?? fallback
    }

    /// The phone's day of now: the Gregorian day of `now` in `timeZone`. Both default to the device's; only a test
    /// passes others.
    static func today(now: Date = Date(), timeZone: TimeZone = .autoupdatingCurrent) -> WorkoutDay {
        day(of: now, in: timeZone)
    }

    /// Where a workout's day stands against the phone's week (docs/features/history.md "The weeks").
    enum WeekPlace: Equatable {
        /// The week holding the phone's day of now.
        case thisWeek
        /// The seven days before this week.
        case lastWeek
        /// Any other day — earlier, or after this week (a day stored ahead of the phone's).
        case other
    }

    /// This day's place against the phone's week. A week is seven days beginning on `calendar.firstWeekday`; THIS
    /// WEEK holds the phone's day of now — the Gregorian day of `now` in `calendar.timeZone` — and LAST WEEK is the
    /// seven days before it. The counting is done in `fixedCalendar`, never in a zone: today's weekday there, back
    /// to the week's first weekday, then the whole days from that start to this day — 0...6 this week, −7...−1 last
    /// week, anything else `other`. The clock and calendar default to the device's; only a test passes others.
    func weekPlace(now: Date = Date(), calendar: Calendar = .current) -> WeekPlace {
        let fixed = Self.fixedCalendar
        let today = Self.today(now: now, timeZone: calendar.timeZone).fixedDate
        let back = (fixed.component(.weekday, from: today) - calendar.firstWeekday + 7) % 7
        guard let weekStart = fixed.date(byAdding: .day, value: -back, to: today),
              let offset = fixed.dateComponents([.day], from: weekStart, to: fixedDate).day else { return .other }
        switch offset {
        case 0...6: return .thisWeek
        case -7 ... -1: return .lastWeek
        default: return .other
        }
    }

    /// This day moved by `days` whole days (negative: earlier), counted in `fixedCalendar` — never through a zone, so
    /// 2026-12-29 less 89 days is 2026-10-01 wherever the phone is. Coach's periods are counted with it
    /// (docs/features/agent-layer.md "Read tools"). Every day this type makes is a real Gregorian date, so the calendar
    /// always moves it; the day itself stands in only to avoid a force-unwrap.
    func adding(days: Int) -> WorkoutDay {
        let fixed = Self.fixedCalendar
        guard let date = fixed.date(byAdding: .day, value: days, to: fixedDate) else { return self }
        return Self.day(of: date, in: fixed.timeZone)
    }

    /// The first day of the seven-day week that holds this day, a week beginning on `firstWeekday` (1 = Sunday …
    /// 7 = Saturday, as `Calendar.firstWeekday`) — counted in `fixedCalendar`, as `weekPlace` counts.
    func weekStart(firstWeekday: Int) -> WorkoutDay {
        let back = (Self.fixedCalendar.component(.weekday, from: fixedDate) - firstWeekday + 7) % 7
        return adding(days: -back)
    }

    /// The Gregorian day of `date` in `timeZone` — also how `WorkoutPeriod` reads a range's first and last day.
    static func day(of date: Date, in timeZone: TimeZone) -> WorkoutDay {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return WorkoutDay(year: calendar.component(.year, from: date),
                          month: calendar.component(.month, from: date),
                          day: calendar.component(.day, from: date))
    }

    /// The number written by `bytes` when every one is an ASCII digit; nil otherwise.
    private static func digits(_ bytes: ArraySlice<UInt8>) -> Int? {
        var value = 0
        for byte in bytes {
            guard byte >= UInt8(ascii: "0"), byte <= UInt8(ascii: "9") else { return nil }
            value = value * 10 + Int(byte - UInt8(ascii: "0"))
        }
        return value
    }
}

/// Days in calendar order — year, then month, then day — so a period can ask whether a day lies between two others
/// (`WorkoutPeriod`).
extension WorkoutDay: Comparable {
    static func < (lhs: WorkoutDay, rhs: WorkoutDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}
