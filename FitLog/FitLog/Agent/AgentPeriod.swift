import Foundation

/// A period Coach's read tools were asked for, resolved to DAYS (docs/features/agent-layer.md "Read tools"): its name
/// — the `range` value as passed, or "custom" for `from`/`to` — and its first and last day, both included; no bounds
/// for `all`. The workouts a tool reads are exactly those `WorkoutPeriod` holds for these days.
struct AgentResolvedPeriod {
    let name: String
    /// The first and the last day, both included; nil = every day (`all`).
    let bounds: (first: WorkoutDay, last: WorkoutDay)?

    /// The period rule for these days; `timeZone` reads an unreadable stored day's `startedAt`.
    func workoutPeriod(timeZone: TimeZone) -> WorkoutPeriod {
        guard let bounds else { return WorkoutPeriod(nil, timeZone: timeZone) }
        return WorkoutPeriod(first: bounds.first, last: bounds.last, timeZone: timeZone)
    }

    /// The days the result says it used (`"period"`).
    var days: AgentPeriodDays {
        AgentPeriodDays(name: name, from: bounds?.first.dayKey, to: bounds?.last.dayKey)
    }
}

/// What a tool's period arguments read as: a period, or the exact line that refuses them. Never a guess.
enum AgentPeriodReading {
    case period(AgentResolvedPeriod)
    case refused(String)
}

/// Reads and refuses the period arguments of `get_training_summary`, `get_noted_sessions` and `get_variation_trend`
/// (and the summary's second period), and counts the named periods' days. Pure: the day of now and the first weekday
/// are handed in (the registry's injected clock and calendar); every count is done on `WorkoutDay` values in
/// `WorkoutDay.fixedCalendar`, never through a zone.
enum AgentPeriodReader {

    /// The argument names of one period: the first (`range`/`from`/`to`) or the second
    /// (`compareRange`/`compareFrom`/`compareTo`) — read and refused alike.
    struct Keys {
        let range: String
        let from: String
        let to: String

        static let primary = Keys(range: "range", from: "from", to: "to")
        static let comparison = Keys(range: "compareRange", from: "compareFrom", to: "compareTo")
    }

    /// The eleven named periods, in the order the schemas list them. `nonisolated`: the schemas are built from it.
    nonisolated static let rangeNames = ["this_week", "last_week", "this_month", "last_month", "this_year",
                                         "last_year", "last_7_days", "last_30_days", "last_90_days",
                                         "last_365_days", "all"]
    /// The schemas' enum of `rangeNames`, as JSON text.
    nonisolated static let rangeEnumJSON = "[" + rangeNames.map { "\"\($0)\"" }.joined(separator: ",") + "]"

    /// The period with neither `range` nor `from`/`to`.
    static let defaultRange = "last_90_days"

    /// The refusal of an unknown `range` (or `compareRange`) value — approved text.
    static func unknownRangeLine(_ value: String) -> String {
        "Unknown period '\(value)'. Use this_week, last_week, this_month, last_month, this_year, last_year, "
            + "last_7_days, last_30_days, last_90_days, last_365_days or all — or pass from and to."
    }

    /// The refusal of a range given with a date, one date without the other, a date not written yyyy-MM-dd (or not a
    /// real date), or `from` after `to` — approved text.
    static let datesLine = "Pass either range, or from and to together: two dates written yyyy-MM-dd, from on or before to."

    /// The note in place of `weeks` for a period with no first and last day (`all`) — approved text.
    static let weeksNote = "A week-by-week split needs a period with a first and a last day."

    /// Whether any argument of `keys` was passed (a JSON null counts as not passed).
    static func isPresent(_ keys: Keys, in args: [String: Any]) -> Bool {
        value(keys.range, args) != nil || value(keys.from, args) != nil || value(keys.to, args) != nil
    }

    /// The period `keys` name in `args`, with `today` the phone's day of now and weeks beginning on `firstWeekday`:
    /// nothing passed → `defaultRange`; `range` alone → that named period, an unknown value refused with
    /// `unknownRangeLine`; `from` and `to` together, each a real date written yyyy-MM-dd (`WorkoutDay.stored`), `from`
    /// on or before `to` → "custom", both days included; anything else refused with `datesLine`.
    static func read(_ args: [String: Any], keys: Keys, today: WorkoutDay, firstWeekday: Int) -> AgentPeriodReading {
        let range = value(keys.range, args), from = value(keys.from, args), to = value(keys.to, args)
        if let range {
            guard from == nil, to == nil else { return .refused(datesLine) }
            let text = range as? String ?? "\(range)"
            guard let period = named(text, today: today, firstWeekday: firstWeekday) else {
                return .refused(unknownRangeLine(text))
            }
            return .period(period)
        }
        if from == nil, to == nil {
            guard let period = named(defaultRange, today: today, firstWeekday: firstWeekday) else {
                return .refused(datesLine)
            }
            return .period(period)
        }
        guard let fromText = from as? String, let toText = to as? String,
              let first = WorkoutDay.stored(fromText), let last = WorkoutDay.stored(toText), first <= last
        else { return .refused(datesLine) }
        return .period(AgentResolvedPeriod(name: "custom", bounds: (first, last)))
    }

    /// The named period `name` on `today`, or nil for a name that is not one of `rangeNames`. this_week: the seven
    /// days beginning on `firstWeekday` that hold today, up to today; last_week: the seven days before them, whole;
    /// this_month / this_year: the 1st of the month / 1 January to today; last_month / last_year: the whole calendar
    /// month / year before; last_N_days: today and the N − 1 days before it; all: every day.
    static func named(_ name: String, today: WorkoutDay, firstWeekday: Int) -> AgentResolvedPeriod? {
        let bounds: (first: WorkoutDay, last: WorkoutDay)?
        let monthStart = WorkoutDay(year: today.year, month: today.month, day: 1)
        switch name {
        case "this_week":
            bounds = (today.weekStart(firstWeekday: firstWeekday), today)
        case "last_week":
            let start = today.weekStart(firstWeekday: firstWeekday).adding(days: -7)
            bounds = (start, start.adding(days: 6))
        case "this_month":
            bounds = (monthStart, today)
        case "last_month":
            let lastDay = monthStart.adding(days: -1)
            bounds = (WorkoutDay(year: lastDay.year, month: lastDay.month, day: 1), lastDay)
        case "this_year":
            bounds = (WorkoutDay(year: today.year, month: 1, day: 1), today)
        case "last_year":
            bounds = (WorkoutDay(year: today.year - 1, month: 1, day: 1), WorkoutDay(year: today.year - 1, month: 12, day: 31))
        case "last_7_days":   bounds = (today.adding(days: -6), today)
        case "last_30_days":  bounds = (today.adding(days: -29), today)
        case "last_90_days":  bounds = (today.adding(days: -89), today)
        case "last_365_days": bounds = (today.adding(days: -364), today)
        case "all":           bounds = nil
        default:              return nil
        }
        return AgentResolvedPeriod(name: name, bounds: bounds)
    }

    /// Every week that touches `first`...`last`, oldest first — a week is the seven days from `firstWeekday` — each
    /// with its own first day (`start`, the key its workouts are grouped by) and its days CUT to the period.
    static func weeks(first: WorkoutDay, last: WorkoutDay, firstWeekday: Int)
        -> [(start: WorkoutDay, first: WorkoutDay, last: WorkoutDay)] {
        var weeks: [(start: WorkoutDay, first: WorkoutDay, last: WorkoutDay)] = []
        var start = first.weekStart(firstWeekday: firstWeekday)
        while start <= last {
            weeks.append((start, max(start, first), min(start.adding(days: 6), last)))
            let next = start.adding(days: 7)
            guard next > start else { break }
            start = next
        }
        return weeks
    }

    /// The argument `key` of `args`; a JSON null is read as not passed.
    private static func value(_ key: String, _ args: [String: Any]) -> Any? {
        guard let value = args[key], !(value is NSNull) else { return nil }
        return value
    }
}
