import XCTest
import SwiftData
@testable import FitLog

/// Each date-line place of a workout takes its text from the workout's STORED DAY (docs/features/history.md HI7,
/// "One title formatter on every surface"; docs/features/analytics.md "Note ↔ performance"), tested where each place
/// builds it — `SessionRow.dateText`, `TodayView.lastWorkoutDateText` and `AnalyticsView.noteDateText` (the session
/// detail's `dateLine` is in `ProgressReadoutAndDetailDateTests`) — so a place that goes back to `startedAt` in the
/// phone's zone fails here. And `WorkoutRepository.notedSessionsWithVolume()` hands each noted workout's stored day to
/// the view unchanged while the list stays ordered by `startedAt`, newest first (AN28).
/// The workout: stored "2026-11-27", moment 2026-11-28T00:00:00Z (Saturday the 28th in Kolkata), the phone on
/// Asia/Kolkata, the clock in December 2026, the locale en_US.
@MainActor
final class WorkoutDayDateLineTests: XCTestCase {

    private var ctx: ModelContext!
    private var repo: WorkoutRepository!

    private let us = Locale(identifier: "en_US")
    private let kolkata = TimeZone(identifier: "Asia/Kolkata")

    override func setUpWithError() throws {
        let schema = Schema([WorkoutSession.self, WorkoutSet.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        repo = WorkoutRepository(context: ctx)
    }

    override func tearDownWithError() throws { ctx = nil; repo = nil }

    private func moment(_ text: String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: text), "bad ISO literal \(text)")
    }

    private func clock() throws -> Date { try moment("2026-12-18T12:00:00Z") }

    private func zone() throws -> TimeZone { try XCTUnwrap(kolkata) }

    /// The finished workout every place is read for: stored "2026-11-27", started 2026-11-28T00:00:00Z.
    private func finishedWorkout() throws -> WorkoutSession {
        let start = try moment("2026-11-28T00:00:00Z")
        return WorkoutSession(startedAt: start, finishedAt: start.addingTimeInterval(3600), dayKey: "2026-11-27",
                              status: "finished", lastInteractionAt: start)
    }

    // MARK: - P4: each place gives the stored day's line

    func testSessionRow_dateIsTheStoredDay() throws {
        let session = try finishedWorkout(), now = try clock(), tz = try zone()
        XCTAssertEqual(SessionRow.dateText(for: session, now: now, timeZone: tz, locale: us),
                       "Fri · Nov 27", "the History / Earlier row names the stored Friday, not Kolkata's Saturday")
    }

    func testTodayLastWorkoutCard_dateIsTheStoredDay() throws {
        let session = try finishedWorkout(), now = try clock(), tz = try zone()
        XCTAssertEqual(TodayView.lastWorkoutDateText(for: session, now: now, timeZone: tz, locale: us),
                       "Fri · Nov 27", "Today's Last Workout card names the stored Friday, not Kolkata's Saturday")
    }

    func testAnalyticsNoteRow_dateIsTheStoredDay() throws {
        let noted = NotedSession(id: UUID(), date: try moment("2026-11-28T00:00:00Z"), dayKey: "2026-11-27",
                                 note: "a note", volumeKg: 500, usedRepsOnlyFallback: false, excludedNonKgSetCount: 0)
        let now = try clock(), tz = try zone()
        XCTAssertEqual(AnalyticsView.noteDateText(for: noted, now: now, timeZone: tz, locale: us),
                       "Fri · Nov 27", "the notes row names the stored Friday, not Kolkata's Saturday")
    }

    // MARK: - P5: the repository hands the stored day over; the order stays by the moment

    func testNotedSession_carriesTheStoredDay_orderStaysByTheMoment() throws {
        let a = UUID(), b = UUID()
        let startA = try moment("2026-11-30T12:00:00Z")
        let startB = try moment("2026-11-25T12:00:00Z")
        // B's stored day is LATER than A's while its moment is EARLIER: an order by stored day would put B first.
        ctx.insert(WorkoutSession(id: a, startedAt: startA, finishedAt: startA.addingTimeInterval(3600),
                                  dayKey: "2026-11-27", status: "finished", lastInteractionAt: startA, note: "a"))
        ctx.insert(WorkoutSession(id: b, startedAt: startB, finishedAt: startB.addingTimeInterval(3600),
                                  dayKey: "2026-11-29", status: "finished", lastInteractionAt: startB, note: "b"))
        for (sid, start) in [(a, startA), (b, startB)] {
            ctx.insert(WorkoutSet(sessionID: sid, exerciseID: "bench_press",
                                  variationKey: "bench_press|angle=flat|equipment=barbell",
                                  externalLoadKg: 100, reps: 5, orderIndex: 1, setKind: "working", loggedAt: start))
        }
        try ctx.save()

        let noted = try repo.notedSessionsWithVolume()
        XCTAssertEqual(noted.map(\.id), [a, b], "ordered by startedAt, newest first — never by the stored day")
        let first = try XCTUnwrap(noted.first { $0.id == a })
        XCTAssertEqual(first.dayKey, "2026-11-27", "A's stored day, unchanged — not filled in from its startedAt")
        XCTAssertEqual(first.date, startA, "A's date is still its startedAt")
        XCTAssertEqual(try XCTUnwrap(noted.first { $0.id == b }).dayKey, "2026-11-29", "B's stored day, unchanged")
    }
}
