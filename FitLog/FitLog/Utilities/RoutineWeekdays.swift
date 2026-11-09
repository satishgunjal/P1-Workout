import Foundation

/// A routine's weekdays (schema v14, routines linked to weekdays; docs/features/routines.md RT14) — PURE, no SwiftData
/// writes. A weekday is a Calendar weekday number, 1 = Sunday … 7 = Saturday. `Routine.weekdayMask` stores them as a
/// 7-bit mask, bit n−1 = weekday n; nil = none.
///
/// The weekdays say only when a routine is usually done. FitLog uses them to offer today's routine on Today
/// (`todaysRoutines`) — it never starts, reminds or enforces one.
enum RoutineWeekdays {
    static let all: ClosedRange<Int> = 1...7

    /// THE one way a set of weekdays becomes the stored value: nil for none — never 0. Numbers outside 1…7 are dropped.
    static func storedMask(_ weekdays: Set<Int>) -> Int? {
        let mask = weekdays.filter { all.contains($0) }.reduce(0) { $0 | (1 << ($1 - 1)) }
        return mask == 0 ? nil : mask
    }

    /// The weekdays a stored mask names; empty for nil. Bits above the seventh are ignored, so a stray value from a
    /// crafted backup reads as the days it does name, never a crash.
    static func weekdays(fromMask mask: Int?) -> Set<Int> {
        guard let mask else { return [] }
        return Set(all.filter { mask & (1 << ($0 - 1)) != 0 })
    }

    /// All seven weekdays in the order a week runs on this calendar, starting at `firstWeekday` (1 = Sunday,
    /// 2 = Monday) — the editor's order.
    static func weekOrder(firstWeekday: Int) -> [Int] {
        let first = all.contains(firstWeekday) ? firstWeekday : 1
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
    }

    /// `weekdays` in week order.
    static func ordered(_ weekdays: Set<Int>, firstWeekday: Int) -> [Int] {
        weekOrder(firstWeekday: firstWeekday).filter { weekdays.contains($0) }
    }

    /// The phone's short day names, in week order, comma-separated — "Mon, Thu". Empty for none.
    static func shortNames(_ weekdays: Set<Int>, calendar: Calendar) -> String {
        let symbols = calendar.shortWeekdaySymbols
        return ordered(weekdays, firstWeekday: calendar.firstWeekday).map { symbols[$0 - 1] }.joined(separator: ", ")
    }

    /// Full English day names, in week order, comma-separated — "Monday, Thursday" — for Coach's `list_routines`.
    /// English whatever the phone's language, like the rest of Coach's tool output. Empty for none.
    static func fullNames(_ weekdays: Set<Int>, firstWeekday: Int) -> String {
        var english = Calendar(identifier: .gregorian)
        english.locale = Locale(identifier: "en_US_POSIX")
        let symbols = english.weekdaySymbols
        return ordered(weekdays, firstWeekday: firstWeekday).map { symbols[$0 - 1] }.joined(separator: ", ")
    }

    /// One routine Today offers: the routine and how many exercises it holds.
    struct TodayOffer: Identifiable {
        let routine: Routine
        let exerciseCount: Int
        var id: UUID { routine.id }
    }

    /// THE choice of the routines Today may offer — its candidates; Today shows only the DUE one of them
    /// (`RoutineDue.todaysOffer`, RT15). `date`'s CALENDAR day in `calendar` (its time zone) decides the weekday —
    /// never the readiness sleep day. Returns the routines assigned to that weekday, in `sortOrder` (ties by
    /// `createdAt`), leaving out a routine with no exercises. Nothing at all while a workout is active, or once a
    /// workout has been finished on that day.
    static func todaysRoutines(_ routines: [Routine], exerciseCounts: [UUID: Int], hasActiveWorkout: Bool,
                               finishedAt: [Date], date: Date, calendar: Calendar) -> [TodayOffer] {
        guard !hasActiveWorkout,
              !finishedAt.contains(where: { calendar.isDate($0, inSameDayAs: date) }) else { return [] }
        let weekday = calendar.component(.weekday, from: date)
        let assigned: [Routine] = routines.filter { routine in
            routine.weekdays.contains(weekday) && (exerciseCounts[routine.id] ?? 0) > 0
        }
        let inOrder: [Routine] = assigned.sorted { a, b in
            a.sortOrder != b.sortOrder ? a.sortOrder < b.sortOrder : a.createdAt < b.createdAt
        }
        return inOrder.map { TodayOffer(routine: $0, exerciseCount: exerciseCounts[$0.id] ?? 0) }
    }
}
