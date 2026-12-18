import XCTest
import SwiftData
@testable import FitLog

/// Coach's read tools name a workout by its STORED DAY (docs/features/agent-layer.md "Read tools"): the dates
/// `get_training_summary` (each session's date, and `dateSpan`), `get_noted_sessions` and `get_session_detail` return
/// are `WorkoutDay(session).dayKey` — the stored `dayKey` text when readable, otherwise the day of `startedAt` in the
/// phone's zone of now, never empty. The ORDER of every list stays by `startedAt` (then id).
///
/// Each workout here is stored days away from its moment, so a date made from `startedAt` is a different day and
/// shows up in the result.
@MainActor
final class AgentToolStoredDayTests: XCTestCase {

    private let now = AgentToolStoredDayTests.instant("2026-12-18T12:00:00Z")

    private static func instant(_ iso: String) -> Date {
        ISO8601DateFormatter().date(from: iso) ?? Date(timeIntervalSince1970: 0)
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func registry(_ ctx: ModelContext) -> AgentToolRegistry {
        AgentToolRegistry(context: ctx, now: { self.now }, displayUnitProvider: FixedDisplayUnitProvider("kg"))
    }

    /// A finished workout with the stored day `dayKey`, started at the UTC instant `started`, one working bench set
    /// and an optional session note.
    @discardableResult
    private func finished(_ ctx: ModelContext, dayKey: String, started: String, note: String? = nil) -> UUID {
        let start = Self.instant(started)
        let id = UUID()
        ctx.insert(WorkoutSession(id: id, startedAt: start, finishedAt: start.addingTimeInterval(3000),
                                  dayKey: dayKey, status: "finished", lastInteractionAt: start,
                                  note: note, bodyweightKg: 80))
        ctx.insert(WorkoutSet(sessionID: id, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell",
                              externalLoadKg: 60, reps: 5, orderIndex: 0, setKind: "working", loggedAt: start))
        return id
    }

    /// One tool's raw result and its parsed object.
    private func call(_ ctx: ModelContext, _ name: String, _ args: String) async throws -> (raw: String, obj: [String: Any]) {
        let raw = try await registry(ctx).execute(name: name, argumentsJSON: args)
        let obj = (try JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any] ?? [:]
        return (raw, obj)
    }

    private func sessions(_ obj: [String: Any]) -> [[String: Any]] { obj["sessions"] as? [[String: Any]] ?? [] }
    private func ids(_ obj: [String: Any]) -> [String] { sessions(obj).compactMap { $0["sessionId"] as? String } }
    private func dates(_ obj: [String: Any]) -> [String] { sessions(obj).compactMap { $0["date"] as? String } }
    private func span(_ obj: [String: Any], _ key: String) -> String? {
        (obj["dateSpan"] as? [String: Any])?[key] as? String
    }

    // MARK: - P15

    func testToolDates_areTheStoredDay_summaryNotedAndDetail() async throws {
        let ctx = try makeContext()
        let a = finished(ctx, dayKey: "2026-11-27", started: "2026-11-30T12:00:00Z", note: "Felt strong.")
        let b = finished(ctx, dayKey: "2026-11-20", started: "2026-11-23T12:00:00Z")
        try ctx.save()

        let summary = try await call(ctx, "get_training_summary", #"{"range":"all"}"#)
        XCTAssertEqual(ids(summary.obj), [a.uuidString, b.uuidString],
                       "the summary lists A then B — newest startedAt first")
        XCTAssertEqual(dates(summary.obj), ["2026-11-27", "2026-11-20"],
                       "a session's date was made from startedAt, not the stored day")
        XCTAssertEqual(span(summary.obj, "from"), "2026-11-20",
                       "dateSpan.from was made from startedAt, not the earliest stored day")
        XCTAssertEqual(span(summary.obj, "to"), "2026-11-27",
                       "dateSpan.to was made from startedAt, not the latest stored day")

        let noted = try await call(ctx, "get_noted_sessions", #"{"range":"all"}"#)
        XCTAssertEqual(ids(noted.obj), [a.uuidString], "only A carries a note")
        XCTAssertEqual(dates(noted.obj), ["2026-11-27"],
                       "the noted session's date was made from startedAt, not the stored day")

        let detail = try await call(ctx, "get_session_detail", "{\"sessionId\":\"\(a.uuidString)\"}")
        XCTAssertEqual(detail.obj["date"] as? String, "2026-11-27",
                       "the session detail's date was made from startedAt, not the stored day")

        for (name, raw) in [("get_training_summary", summary.raw), ("get_noted_sessions", noted.raw),
                            ("get_session_detail", detail.raw)] {
            XCTAssertFalse(raw.contains("2026-11-30") || raw.contains("2026-11-23"),
                           "\(name) returned a day made from startedAt: \(raw)")
        }
    }

    // MARK: - P16

    func testToolDates_unreadableStoredDay_isTheMomentsDay_orderStaysByTheMoment() async throws {
        let ctx = try makeContext()
        // C's stored day is unreadable, so its day is the moment's: 12:00 UTC is 2026-11-30 in every zone from
        // UTC−12 to UTC+11.
        let c = finished(ctx, dayKey: "", started: "2026-11-30T12:00:00Z")
        let d = finished(ctx, dayKey: "2026-11-12", started: "2026-11-10T12:00:00Z", note: "Tired.")
        // E: the newer moment, the earlier stored day.
        let e = finished(ctx, dayKey: "2026-11-09", started: "2026-11-11T12:00:00Z", note: "Good.")
        try ctx.save()

        let summary = try await call(ctx, "get_training_summary", #"{"range":"all"}"#)
        XCTAssertEqual(ids(summary.obj), [c.uuidString, e.uuidString, d.uuidString],
                       "the list is not ordered by the moment (newest startedAt first) — e.g. by the stored day")
        XCTAssertEqual(dates(summary.obj), ["2026-11-30", "2026-11-09", "2026-11-12"],
                       "an unreadable stored day did not fall back to the moment's day, or a readable one was not used")
        XCTAssertFalse(dates(summary.obj).contains(""), "an unreadable stored day gave an empty date")
        XCTAssertEqual(span(summary.obj, "from"), "2026-11-09",
                       "dateSpan.from is not the earliest of the workouts' days (the day of the earliest startedAt?)")
        XCTAssertEqual(span(summary.obj, "to"), "2026-11-30",
                       "dateSpan.to is not the latest of the workouts' days")

        let detail = try await call(ctx, "get_session_detail", "{\"sessionId\":\"\(c.uuidString)\"}")
        XCTAssertEqual(detail.obj["date"] as? String, "2026-11-30",
                       "an unreadable stored day did not give the moment's day in the session detail")

        let noted = try await call(ctx, "get_noted_sessions", #"{"range":"all"}"#)
        XCTAssertEqual(ids(noted.obj), [e.uuidString, d.uuidString],
                       "the noted list is not ordered by the moment (newest startedAt first) — e.g. by the stored day")
    }
}
