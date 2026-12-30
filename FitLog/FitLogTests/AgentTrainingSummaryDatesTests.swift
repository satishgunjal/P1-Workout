import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.2 Build 7d — `get_training_summary` now returns every finished session's date + id.
///
/// The gap this closed: no tool listed all finished-session dates. `get_noted_sessions` returns dates but
/// is note-gated, so an UN-NOTED session's date and id were unreachable. These pin:
///   1. Every finished session in range appears — including one with NO note at all; active sessions do not.
///   2. Range filtering works; an empty range returns `empty`, not an error.
///   3. Two sessions on the same instant order deterministically (total comparator, id tie-break).
///   4. The list is capped and the whole result stays under the loop's `toolResultCharacterLimit`; the true
///      total is still reported.
@MainActor
final class AgentTrainingSummaryDatesTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_787_000_000)

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func registry(_ ctx: ModelContext) -> AgentToolRegistry {
        AgentToolRegistry(context: ctx, now: { self.now }, displayUnitProvider: FixedDisplayUnitProvider("kg"))
    }

    /// A finished session `daysAgo` before `now`, with one working set, and optional note text.
    @discardableResult
    private func finished(_ ctx: ModelContext, id: UUID = UUID(), daysAgo: Int,
                          note: String? = nil, at: Date? = nil) -> WorkoutSession {
        let started = at ?? now.addingTimeInterval(-Double(daysAgo) * 86_400)
        let s = WorkoutSession(id: id, startedAt: started, finishedAt: started.addingTimeInterval(3000),
                               dayKey: DateFormatter.localDayKey(from: started), status: "finished",
                               lastInteractionAt: started, note: note, bodyweightKg: 80)
        ctx.insert(s)
        ctx.insert(WorkoutSet(sessionID: id, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell",
                              externalLoadKg: 60, reps: 5, orderIndex: 0, setKind: "working", loggedAt: started))
        return s
    }

    private func result(_ ctx: ModelContext, range: String = "all") async throws -> [String: Any] {
        let json = try await registry(ctx).execute(name: "get_training_summary",
                                                   argumentsJSON: "{\"range\":\"\(range)\"}")
        return (try JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
    }

    private func sessionIds(_ obj: [String: Any]) -> [String] {
        (obj["sessions"] as? [[String: Any]])?.compactMap { $0["sessionId"] as? String } ?? []
    }

    // MARK: - 1. Every finished session appears, including un-noted; active excluded

    func testAllFinishedSessions_appear_includingUnnoted() async throws {
        let ctx = try makeContext()
        let noted = UUID(); let voiceOnly = UUID(); let bare = UUID()
        finished(ctx, id: noted, daysAgo: 2, note: "Good session.")
        // Voice-only: audio, no text.
        let v = finished(ctx, id: voiceOnly, daysAgo: 4); v.audioPath = "voice/x.m4a"; v.durationSec = 9
        // BARE: no session note, no audio, no exercise note — the case get_noted_sessions can't show.
        finished(ctx, id: bare, daysAgo: 6)
        // An ACTIVE session must NOT appear.
        let active = finished(ctx, id: UUID(), daysAgo: 1); active.status = "active"; active.finishedAt = nil
        try ctx.save()

        let obj = try await result(ctx)
        XCTAssertEqual(obj["sessionCount"] as? Int, 3, "three FINISHED sessions")
        let ids = Set(sessionIds(obj))
        XCTAssertTrue(ids.contains(noted.uuidString))
        XCTAssertTrue(ids.contains(voiceOnly.uuidString))
        XCTAssertTrue(ids.contains(bare.uuidString), "the un-noted session's date+id is reachable now")
        XCTAssertFalse(ids.contains(active.id.uuidString), "an active session is not finished history")
        // Newest first: 2d, 4d, 6d ago.
        XCTAssertEqual(sessionIds(obj), [noted.uuidString, voiceOnly.uuidString, bare.uuidString])
        // Every entry carries a yyyy-MM-dd date.
        let dates = (obj["sessions"] as? [[String: Any]])?.compactMap { $0["date"] as? String } ?? []
        XCTAssertEqual(dates.count, 3)
        XCTAssertTrue(dates.allSatisfy { $0.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil })
        XCTAssertNil(obj["sessionsTruncated"], "not capped at 3 sessions")
    }

    // MARK: - 2. Range filtering + empty range

    /// last_month is the WHOLE calendar month before this one: `now` is 2026-08-17, so it is July 2026 — a session 30
    /// days ago (July) is in; one 10 days ago (August, this month) and one 200 days ago are not.
    func testRangeFiltering_and_emptyRange() async throws {
        let ctx = try makeContext()
        let july = UUID()
        finished(ctx, id: july, daysAgo: 30)       // in last_month (July 2026)
        finished(ctx, id: UUID(), daysAgo: 10)     // August: this month, not last_month
        finished(ctx, id: UUID(), daysAgo: 200)    // outside last_month
        try ctx.save()

        let month = try await result(ctx, range: "last_month")
        XCTAssertEqual(sessionIds(month), [july.uuidString], "only the in-range session")

        // Empty range → empty (not an error, not a crash).
        let emptyCtx = try makeContext()
        let json = try await registry(emptyCtx).execute(name: "get_training_summary",
                                                        argumentsJSON: "{\"range\":\"last_month\"}")
        let empty = (try JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
        XCTAssertEqual(empty["status"] as? String, "empty")
    }

    // MARK: - 3. Same-day ordering is deterministic (total comparator, id tie-break)

    func testSameInstant_ordersDeterministically_byId() async throws {
        let ctx = try makeContext()
        let shared = now.addingTimeInterval(-3 * 86_400)
        let a = UUID(uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!
        let b = UUID(uuidString: "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB")!
        // Insert in the "wrong" order (b then a) so a naive fetch order can't accidentally be right.
        finished(ctx, id: b, daysAgo: 0, at: shared)
        finished(ctx, id: a, daysAgo: 0, at: shared)
        try ctx.save()

        // Same instant → id ascending: A before B, every run.
        let ids = sessionIds(try await result(ctx))
        XCTAssertEqual(ids, [a.uuidString, b.uuidString],
                       "two sessions sharing an instant order by id ascending — deterministic")
    }

    // MARK: - 4. Cap bounds the payload; true total still reported

    func testCap_boundsPayloadAndReportsTrueTotal() async throws {
        let ctx = try makeContext()
        let total = 130                     // > the 120 cap
        for i in 0..<total { finished(ctx, id: UUID(), daysAgo: i) }
        try ctx.save()

        let json = try await registry(ctx).execute(name: "get_training_summary",
                                                   argumentsJSON: "{\"range\":\"all\"}")
        let obj = (try JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]

        XCTAssertEqual(obj["sessionCount"] as? Int, total, "sessionCount is the TRUE total, not the cap")
        XCTAssertEqual((obj["sessions"] as? [[String: Any]])?.count, 120, "the list is capped at 120")
        XCTAssertEqual(obj["sessionsTruncated"] as? Bool, true)
        XCTAssertNotNil(obj["sessionsNote"], "a note says the list was capped and to narrow the range")

        // The whole result must stay under the loop's replace-on-overflow limit, or the summary would be
        // silently replaced by a truncation object in year two. This is the reason the cap exists.
        let limit = AgentConfiguration().toolResultCharacterLimit   // 12_000
        XCTAssertLessThan(json.count, limit,
                          "capped result (\(json.count) chars) must stay under toolResultCharacterLimit \(limit)")
    }
}
