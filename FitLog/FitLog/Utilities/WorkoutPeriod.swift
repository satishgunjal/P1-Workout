import Foundation

/// THE PERIOD RULE — the one place that decides which workouts a range holds (docs/features/progress.md "Which
/// workouts a range holds"; docs/features/agent-layer.md "Read tools"). Every range figure — the repository's range
/// functions, the Progress screen, Coach's `get_training_summary` and `get_noted_sessions` — asks this type; none
/// keeps a second copy.
///
/// A range is read as WHOLE DAYS: its first day is the calendar day of `range.start`, its last day the calendar day
/// of `range.end` — Gregorian day numbers in `timeZone`, the phone's zone of now by default (the reading `WorkoutDay`
/// uses). No range (nil) means every day. A FINISHED workout is in the range when its day — `WorkoutDay(session)`:
/// its stored `dayKey`, or for an unreadable one the day of its `startedAt` — lies from the first day to the last,
/// both included. Every set goes with its workout, whatever its own `loggedAt`. A workout in progress (any status
/// but "finished") is in no range. Pure: reads a session's `status`, `dayKey` and `startedAt`; writes nothing.
struct WorkoutPeriod {
    /// The first and the last day, both included; nil = every day.
    let bounds: (first: WorkoutDay, last: WorkoutDay)?
    /// The zone a range's moments, and an unreadable stored day's `startedAt`, are read in.
    let timeZone: TimeZone

    /// The period of `range` — nil: every day. `timeZone` defaults to the phone's; only a test passes another.
    init(_ range: DateInterval?, timeZone: TimeZone = .autoupdatingCurrent) {
        self.timeZone = timeZone
        guard let range else { bounds = nil; return }
        bounds = (WorkoutDay.day(of: range.start, in: timeZone), WorkoutDay.day(of: range.end, in: timeZone))
    }

    /// The period from the day `first` to the day `last`, both included — built from resolved DAYS (Coach's periods,
    /// `AgentPeriodReader`), so the days a tool uses are exactly these and never pass through a moment. `timeZone` is
    /// the zone an unreadable stored day's `startedAt` is read in.
    init(first: WorkoutDay, last: WorkoutDay, timeZone: TimeZone = .autoupdatingCurrent) {
        self.timeZone = timeZone
        bounds = (first, last)
    }

    /// Whether `day` lies from the first day to the last, both included — always, with no range.
    func contains(_ day: WorkoutDay) -> Bool {
        guard let bounds else { return true }
        return bounds.first <= day && day <= bounds.last
    }

    /// Whether `session` is a FINISHED workout whose day (`WorkoutDay(session, timeZone:)`) is in the period.
    func contains(_ session: WorkoutSession) -> Bool {
        session.status == "finished" && contains(WorkoutDay(session, timeZone: timeZone))
    }
}
