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
/// fallback. Reads nothing from the store beyond a session's `dayKey` and `startedAt`; writes nothing.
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

    /// The phone's day of now: the Gregorian day of `now` in `timeZone`. Both default to the device's; only a test
    /// passes others.
    static func today(now: Date = Date(), timeZone: TimeZone = .autoupdatingCurrent) -> WorkoutDay {
        day(of: now, in: timeZone)
    }

    /// The Gregorian day of `date` in `timeZone`.
    private static func day(of date: Date, in timeZone: TimeZone) -> WorkoutDay {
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
