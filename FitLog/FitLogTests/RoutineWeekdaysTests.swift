import XCTest
import SwiftData
@testable import FitLog

/// Routines linked to weekdays (schema v14; docs/features/routines.md RT14): the mask and its one writer, the day
/// order and names, the ONE choice of what Today offers, the routines list row, and the executor's write with its
/// failure path. Pure functions run on fixed calendars, so nothing depends on the machine's locale or clock.
final class RoutineWeekdaysTests: XCTestCase {

    /// A Gregorian calendar in a fixed zone and first weekday — 1 = Sunday-first (US), 2 = Monday-first.
    private func calendar(firstWeekday: Int = 1, zone: String = "UTC") -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: zone)!
        cal.locale = Locale(identifier: "en_US_POSIX")
        cal.firstWeekday = firstWeekday
        return cal
    }

    /// `y-m-d h:m` in `cal`'s zone.
    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 9, _ min: Int = 0, in cal: Calendar) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    // MARK: - The mask

    /// Bit n−1 is weekday n: Sunday (1) is bit 0, Saturday (7) is bit 6 — and every one of the 127 non-empty sets
    /// round-trips through the stored value.
    func testMask_setToMaskAndBack_sundayAndSaturdayAtTheEdges() {
        XCTAssertEqual(RoutineWeekdays.storedMask([1]), 1, "Sunday is bit 0")
        XCTAssertEqual(RoutineWeekdays.storedMask([7]), 64, "Saturday is bit 6")
        XCTAssertEqual(RoutineWeekdays.storedMask([1, 7]), 65)
        XCTAssertEqual(RoutineWeekdays.storedMask([2, 5]), 0b0010010, "Monday and Thursday")
        XCTAssertEqual(RoutineWeekdays.storedMask(Set(1...7)), 127)
        XCTAssertEqual(RoutineWeekdays.weekdays(fromMask: 1), [1])
        XCTAssertEqual(RoutineWeekdays.weekdays(fromMask: 64), [7])
        XCTAssertEqual(RoutineWeekdays.weekdays(fromMask: 127), Set(1...7))
        for mask in 1...127 {
            XCTAssertEqual(RoutineWeekdays.storedMask(RoutineWeekdays.weekdays(fromMask: mask)), mask, "mask \(mask)")
        }
        let routine = Routine(name: "Push Day", weekdayMask: 0b1000001)
        XCTAssertEqual(routine.weekdays, [1, 7], "the model reads its mask through the same function")
    }

    /// "None" is stored as nil — NEVER 0 — and a number outside 1…7 is dropped. PLANT: store 0 for none → RED.
    func testMask_noneIsNil_neverZero() {
        XCTAssertNil(RoutineWeekdays.storedMask([]), "no weekdays is nil, never 0")
        XCTAssertNil(RoutineWeekdays.storedMask([0, 8, -1]), "only 1…7 are weekdays")
        XCTAssertEqual(RoutineWeekdays.storedMask([0, 3, 8]), 4, "the real day is kept, the rest dropped")
        XCTAssertEqual(RoutineWeekdays.weekdays(fromMask: nil), [])
        XCTAssertEqual(RoutineWeekdays.weekdays(fromMask: 0), [], "a stray 0 reads as none")
        XCTAssertEqual(RoutineWeekdays.weekdays(fromMask: 128 | 2), [2], "bits above the seventh are ignored")
        XCTAssertNil(Routine(name: "New").weekdayMask, "a new routine has no weekdays")
    }

    // MARK: - Order and names

    /// The editor's order follows the calendar's first weekday: Sunday-first (1) and Monday-first (2).
    func testPickerOrder_firstWeekdaySundayAndMonday() {
        XCTAssertEqual(RoutineWeekdays.weekOrder(firstWeekday: 1), [1, 2, 3, 4, 5, 6, 7])
        XCTAssertEqual(RoutineWeekdays.weekOrder(firstWeekday: 2), [2, 3, 4, 5, 6, 7, 1])
        XCTAssertEqual(RoutineWeekdays.weekOrder(firstWeekday: 7), [7, 1, 2, 3, 4, 5, 6])
        XCTAssertEqual(RoutineWeekdays.ordered([1, 2, 5], firstWeekday: 1), [1, 2, 5])
        XCTAssertEqual(RoutineWeekdays.ordered([1, 2, 5], firstWeekday: 2), [2, 5, 1], "Sunday last in a Monday week")
    }

    func testNames_shortForTheScreen_fullEnglishForCoach() {
        XCTAssertEqual(RoutineWeekdays.shortNames([5, 2], calendar: calendar()), "Mon, Thu")
        XCTAssertEqual(RoutineWeekdays.shortNames([1, 2], calendar: calendar(firstWeekday: 2)), "Mon, Sun")
        XCTAssertEqual(RoutineWeekdays.shortNames([], calendar: calendar()), "")
        XCTAssertEqual(RoutineWeekdays.fullNames([5, 2], firstWeekday: 1), "Monday, Thursday")
        XCTAssertEqual(RoutineWeekdays.fullNames([1, 7], firstWeekday: 1), "Sunday, Saturday")
        XCTAssertEqual(RoutineWeekdays.fullNames([1, 7], firstWeekday: 2), "Saturday, Sunday")
        XCTAssertEqual(RoutineWeekdays.fullNames([], firstWeekday: 1), "")
    }

    /// The routines list row: the days, then the count, middle-dot separated — or the count alone.
    func testListRow_daysThenCount_orTheCountAlone() {
        let cal = calendar()
        XCTAssertEqual(RoutinesView.rowDetail(weekdays: [2, 5], count: 6, calendar: cal), "Mon, Thu · 6 exercises")
        XCTAssertEqual(RoutinesView.rowDetail(weekdays: [3], count: 1, calendar: cal), "Tue · 1 exercise")
        XCTAssertEqual(RoutinesView.rowDetail(weekdays: [], count: 2, calendar: cal), "2 exercises")
    }

    // MARK: - Today's candidates (Today shows only the DUE one of them — RoutineDueTests, RT15)

    private func offered(_ routines: [Routine], counts: [UUID: Int], active: Bool = false, finishedAt: [Date] = [],
                         on day: Date, _ cal: Calendar) -> [String] {
        RoutineWeekdays.todaysRoutines(routines, exerciseCounts: counts, hasActiveWorkout: active,
                                       finishedAt: finishedAt, date: day, calendar: cal).map(\.routine.name)
    }

    /// None, one, and two in `sortOrder` (ties by `createdAt`); a routine with no exercises is left out.
    /// PLANT: show an empty routine on Today → RED.
    func testTodaysRoutines_noneOneTwoInSortOrder_anEmptyRoutineLeftOut() {
        let cal = calendar()
        let monday = date(2026, 11, 2, in: cal)       // a Monday
        let tuesday = date(2026, 11, 3, in: cal)
        let wednesday = date(2026, 11, 4, in: cal)
        let legs = Routine(name: "Legs", sortOrder: 2, weekdayMask: RoutineWeekdays.storedMask([2]))
        let push = Routine(name: "Push", sortOrder: 0, weekdayMask: RoutineWeekdays.storedMask([2, 5]))
        let pull = Routine(name: "Pull", sortOrder: 1, weekdayMask: RoutineWeekdays.storedMask([3]))
        let empty = Routine(name: "Empty", sortOrder: 3, weekdayMask: RoutineWeekdays.storedMask([2, 3]))
        let none = Routine(name: "No days", sortOrder: 4)
        let all = [legs, push, pull, empty, none]
        let counts = [legs.id: 3, push.id: 6, pull.id: 4, none.id: 2]   // Empty has no exercises

        XCTAssertEqual(offered(all, counts: counts, on: wednesday, cal), [], "no routine on Wednesday")
        XCTAssertEqual(offered(all, counts: counts, on: tuesday, cal), ["Pull"],
                       "one — and the empty routine on Tuesday is left out")
        XCTAssertEqual(offered(all, counts: counts, on: monday, cal), ["Push", "Legs"],
                       "two, in sortOrder; the empty one left out")
        let offer = RoutineWeekdays.todaysRoutines(all, exerciseCounts: counts, hasActiveWorkout: false,
                                                   finishedAt: [], date: monday, calendar: cal)
        XCTAssertEqual(offer.map(\.exerciseCount), [6, 3], "each offer carries its exercise count")

        // A sortOrder tie falls back to createdAt.
        let early = Routine(name: "Early", createdAt: Date(timeIntervalSince1970: 1_000), sortOrder: 0,
                            weekdayMask: RoutineWeekdays.storedMask([4]))
        let late = Routine(name: "Late", createdAt: Date(timeIntervalSince1970: 2_000), sortOrder: 0,
                           weekdayMask: RoutineWeekdays.storedMask([4]))
        XCTAssertEqual(offered([late, early], counts: [early.id: 1, late.id: 1], on: wednesday, cal), ["Early", "Late"])
    }

    /// Nothing while a workout is active. PLANT: show the shortcut during an active workout → RED.
    func testTodaysRoutines_hiddenWhileAWorkoutIsActive() {
        let cal = calendar()
        let monday = date(2026, 11, 2, in: cal)
        let push = Routine(name: "Push", weekdayMask: RoutineWeekdays.storedMask([2]))
        XCTAssertEqual(offered([push], counts: [push.id: 6], on: monday, cal), ["Push"], "precondition: offered")
        XCTAssertEqual(offered([push], counts: [push.id: 6], active: true, on: monday, cal), [],
                       "hidden while a workout is active")
    }

    /// Nothing once a workout was finished TODAY; one finished yesterday doesn't hide it.
    func testTodaysRoutines_hiddenOnceAWorkoutWasFinishedToday() {
        let cal = calendar()
        let monday = date(2026, 11, 2, 18, in: cal)
        let push = Routine(name: "Push", weekdayMask: RoutineWeekdays.storedMask([2]))
        let yesterday = date(2026, 11, 1, 20, in: cal)
        let thisMorning = date(2026, 11, 2, 7, in: cal)
        XCTAssertEqual(offered([push], counts: [push.id: 6], finishedAt: [yesterday], on: monday, cal), ["Push"],
                       "a workout finished yesterday doesn't hide today's routine")
        XCTAssertEqual(offered([push], counts: [push.id: 6], finishedAt: [yesterday, thisMorning], on: monday, cal), [],
                       "hidden once a workout was finished today")
    }

    /// "Today" is the CALENDAR day in the calendar's own time zone: 23:30 on a Monday in UTC is already Tuesday
    /// in Tokyo.
    func testTodaysRoutines_theCalendarDayInTheCalendarsTimeZone() {
        let utc = calendar()
        let tokyo = calendar(zone: "Asia/Tokyo")
        let instant = date(2026, 11, 2, 23, 30, in: utc)   // Monday 23:30 UTC = Tuesday 08:30 Tokyo
        let monday = Routine(name: "Monday", weekdayMask: RoutineWeekdays.storedMask([2]))
        let tuesday = Routine(name: "Tuesday", sortOrder: 1, weekdayMask: RoutineWeekdays.storedMask([3]))
        let counts = [monday.id: 1, tuesday.id: 1]
        XCTAssertEqual(offered([monday, tuesday], counts: counts, on: instant, utc), ["Monday"])
        XCTAssertEqual(offered([monday, tuesday], counts: counts, on: instant, tokyo), ["Tuesday"])
    }

    // MARK: - The UI-test seed

    /// `-uitestSeedRoutines` alone gives no routine weekdays (so no other UI test sees Today offer one);
    /// `-uitestRoutineOnToday` puts Pull Day on the launch date's weekday; `-uitestRoutineWeekdays` gives Push Day
    /// Monday and Thursday.
    func testUITestSeed_weekdaysOnlyWhenAsked_onTodayIsTheLaunchWeekday() throws {
        let cal = calendar()
        let saturday = date(2026, 11, 7, in: cal)
        func seeded(weekdays: Bool, onToday: Bool) throws -> [String: Set<Int>] {
            let ctx = try makeContext()
            UITestSeed.seedRoutines(into: ctx.container, weekdays: weekdays, onToday: onToday, now: saturday, calendar: cal)
            let routines = try ModelContext(ctx.container).fetch(FetchDescriptor<Routine>())
            return Dictionary(uniqueKeysWithValues: routines.map { ($0.name, $0.weekdays) })
        }
        XCTAssertEqual(try seeded(weekdays: false, onToday: false), ["Pull Day": [], "Push Day": []])
        XCTAssertEqual(try seeded(weekdays: false, onToday: true), ["Pull Day": [7], "Push Day": []])
        XCTAssertEqual(try seeded(weekdays: true, onToday: false), ["Pull Day": [], "Push Day": [2, 5]])
    }

    // MARK: - The executor's write

    /// The write stores the mask; clearing every day stores nil — never 0 — and both read back from a fresh
    /// context. PLANT: store 0 for none → RED.
    func testExecutor_setWeekdays_writesTheMask_andClearingStoresNil() throws {
        let ctx = try makeContext()
        let routine = Routine(name: "Push Day")
        ctx.insert(routine)
        try ctx.save()
        let executor = WriteCommandExecutor(context: ctx)

        try executor.setRoutineWeekdays(routine, to: [2, 5], origin: .userUI)
        XCTAssertEqual(routine.weekdayMask, 0b0010010)
        XCTAssertFalse(ctx.hasChanges, "the write saved")
        let reread = try XCTUnwrap(try ModelContext(ctx.container).fetch(FetchDescriptor<Routine>()).first)
        XCTAssertEqual(reread.weekdays, [2, 5])

        try executor.setRoutineWeekdays(routine, to: [], origin: .userUI)
        XCTAssertNil(routine.weekdayMask, "clearing every day stores nil, never 0")
        let cleared = try XCTUnwrap(try ModelContext(ctx.container).fetch(FetchDescriptor<Routine>()).first)
        XCTAssertNil(cleared.weekdayMask)
    }

    /// A failed save throws (the screen then shows "Couldn't save — please try again") and puts the saved days back,
    /// so the editor never shows days that weren't saved; the store still holds the earlier days.
    func testExecutor_setWeekdays_saveFails_throws_andTheSavedDaysStay() throws {
        let ctx = try makeContext()
        let routine = Routine(name: "Push Day", weekdayMask: RoutineWeekdays.storedMask([2]))
        ctx.insert(routine)
        try ctx.save()
        struct InjectedFault: Error {}
        var executor = WriteCommandExecutor(context: ctx)
        executor.weekdaysSaveFault = { InjectedFault() }

        XCTAssertThrowsError(try executor.setRoutineWeekdays(routine, to: [3, 6], origin: .userUI)) { error in
            XCTAssertTrue(error is InjectedFault, "the save's own error is rethrown")
        }
        XCTAssertEqual(routine.weekdays, [2], "the routine shows its saved days again")
        try ctx.save()
        let reread = try XCTUnwrap(try ModelContext(ctx.container).fetch(FetchDescriptor<Routine>()).first)
        XCTAssertEqual(reread.weekdays, [2], "the store still holds the earlier days")
    }

    /// No Coach write: the command is not a write tool, and an agent-origin call without a confirmation is refused
    /// and writes nothing.
    @MainActor func testExecutor_setWeekdays_isNotACoachWrite() throws {
        let ctx = try makeContext()
        let writeTools = WriteToolExecutor(context: ctx, sink: WriteProposalSink()).schemas
        XCTAssertFalse(writeTools.isEmpty, "precondition: Coach has write tools")
        XCTAssertFalse(writeTools.contains { ($0.name + $0.description).lowercased().contains("weekday") },
                       "no Coach write tool sets a routine's weekdays")
        let routine = Routine(name: "Push Day")
        ctx.insert(routine)
        try ctx.save()
        XCTAssertThrowsError(try WriteCommandExecutor(context: ctx).setRoutineWeekdays(routine, to: [2], origin: .agent),
                             "an agent-origin call without a confirmation is refused")
        XCTAssertNil(routine.weekdayMask, "nothing written")
    }
}
