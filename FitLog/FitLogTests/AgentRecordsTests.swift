import XCTest
import SwiftData
@testable import FitLog

/// `get_personal_records`' days and new records (decisions 22 and 23; docs/features/agent-layer.md "Read tools",
/// docs/metrics.md "Agent access"): P20, P21, P34 and P35. Every workout has a fixed readable stored day and a start
/// moment on that day in the test machine's zone; every set is a flat-barbell bench working set. No live API: an
/// in-memory store, a registry with a fixed clock and the display unit kg.
@MainActor
final class AgentRecordsTests: XCTestCase {

    private let benchKey = "bench_press|angle=flat|equipment=barbell"
    private let benchLabel = "Bench Press · Flat · Barbell"
    /// 2026-12-29 12:00 in the machine's zone.
    private var now: Date { moment(2026, 12, 29, 12) }

    // MARK: - Fixture

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func registry(_ ctx: ModelContext) -> AgentToolRegistry {
        let fixedNow = now
        return AgentToolRegistry(context: ctx, now: { fixedNow }, displayUnitProvider: FixedDisplayUnitProvider("kg"))
    }

    /// The moment `y-mo-d h:mi` in the machine's zone, Gregorian.
    private func moment(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi)) ?? .distantPast
    }

    /// A finished workout (not inserted) whose stored day is `day` ("yyyy-MM-dd") and which starts at 09:00 that day.
    private func workout(_ day: String) -> WorkoutSession {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        let start = moment(parts[0], parts[1], parts[2], 9)
        return WorkoutSession(startedAt: start, finishedAt: start.addingTimeInterval(3600), dayKey: day,
                              status: "finished", lastInteractionAt: start, bodyweightKg: 80)
    }

    /// A bench working set (not inserted) of `session`, logged `minute` minutes after its start.
    private func bench(_ session: WorkoutSession, _ kg: Double, _ reps: Int, order: Int = 0,
                       minute: Double = 10) -> WorkoutSet {
        WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: benchKey, externalLoadKg: kg,
                   reps: reps, orderIndex: order, setKind: "working",
                   loggedAt: session.startedAt.addingTimeInterval(minute * 60), loadMode: LoadMode.external.rawValue)
    }

    private func call(_ ctx: ModelContext, _ args: String) async throws -> [String: Any] {
        let out = try await registry(ctx).execute(name: "get_personal_records", argumentsJSON: args)
        return try XCTUnwrap((try JSONSerialization.jsonObject(with: Data(out.utf8))) as? [String: Any], out)
    }

    private func records(_ out: [String: Any]) -> [String: Any]? {
        (out["personalRecords"] as? [[String: Any]])?
            .first { $0["variationKey"] as? String == benchKey }?["records"] as? [String: Any]
    }

    // MARK: - P20. A record's day is the first day

    /// Workout E (2026-12-01) benches 100 kg × 5, workout L (2026-12-08) 100 kg × 3 — equal heaviest. Whichever is
    /// stored first, the heaviest record's day is E's, in the tool and in the repository; E also holds the other three
    /// records. PLANT: let a tie replace the record (`>=`), or take the sets in fetch order → RED.
    func testRecordDay_tieKeepsTheEarlierWorkoutsDay_whicheverIsStoredFirst() async throws {
        for laterStoredFirst in [true, false] {
            let ctx = try makeContext()
            let early = workout("2026-12-01"), late = workout("2026-12-08")
            let earlySet = bench(early, 100, 5), lateSet = bench(late, 100, 3)
            if laterStoredFirst {
                ctx.insert(late); ctx.insert(lateSet); ctx.insert(early); ctx.insert(earlySet)
            } else {
                ctx.insert(early); ctx.insert(earlySet); ctx.insert(late); ctx.insert(lateSet)
            }
            try ctx.save()
            let order = laterStoredFirst ? "L stored first" : "E stored first"

            let result = try await call(ctx, "{}")
            let r = try XCTUnwrap(records(result), order)
            XCTAssertEqual(r["heaviestLoadKg"] as? Double, 100, order)
            XCTAssertEqual(r["heaviestLoadDate"] as? String, "2026-12-01", "a later tie never moves the day — \(order)")
            XCTAssertEqual(r["bestE1RMDate"] as? String, "2026-12-01", order)
            XCTAssertEqual(r["bestVolumeDate"] as? String, "2026-12-01", order)
            XCTAssertEqual(r["mostRepsDate"] as? String, "2026-12-01", order)
            XCTAssertEqual(try WorkoutRepository(context: ctx).personalRecords(variationKey: benchKey).heaviest?.dayKey,
                           "2026-12-01", order)
        }
    }

    // MARK: - P21. The new records of a period are Progress's count

    /// W1 (2026-12-01, before the period) 100 × 5; W2 (2026-12-10) 100 × 5 — ties only — then 105 × 3 (heaviest);
    /// W3 (2026-12-15) 110 × 5 (best e1RM, heaviest, best volume; its 5 reps only tie). For 2026-12-05 to 2026-12-20:
    /// four new records, the count Progress's `newPRCount` gives for the same days, listed newest first; neither the
    /// tie set nor W1 is in them. PLANT: build the list by another rule than the count, or let a tie in → RED.
    func testNewRecords_periodEqualsProgressNewPRCount_newestFirst_tieInNeither() async throws {
        let ctx = try makeContext()
        let w1 = workout("2026-12-01"), w2 = workout("2026-12-10"), w3 = workout("2026-12-15")
        [w1, w2, w3].forEach { ctx.insert($0) }
        ctx.insert(bench(w1, 100, 5))
        ctx.insert(bench(w2, 100, 5, order: 0, minute: 10))
        ctx.insert(bench(w2, 105, 3, order: 1, minute: 15))
        ctx.insert(bench(w3, 110, 5))
        try ctx.save()

        let out = try await call(ctx, #"{"from":"2026-12-05","to":"2026-12-20"}"#)
        XCTAssertEqual(out["status"] as? String, "data")
        let sameDays = DateInterval(start: moment(2026, 12, 5, 0), end: moment(2026, 12, 20, 12))
        XCTAssertEqual(out["newRecordCount"] as? Int, 4)
        XCTAssertEqual(out["newRecordCount"] as? Int, try WorkoutRepository(context: ctx).newPRCount(range: sameDays),
                       "the count is Progress's New PRs for the same days")
        let period = try XCTUnwrap(out["period"] as? [String: Any])
        XCTAssertEqual(period["name"] as? String, "custom")
        XCTAssertEqual(period["from"] as? String, "2026-12-05")
        XCTAssertEqual(period["to"] as? String, "2026-12-20")

        let list = try XCTUnwrap(out["newRecords"] as? [[String: Any]])
        // 110 × (1 + 5/30) = 128.33… kg, shown through the registry's w(): the nearest 0.25 (128.25), one decimal.
        let expected: [(kind: String, valueKg: Double, date: String)] = [
            ("bestE1RM", 128.3, "2026-12-15"), ("heaviestLoad", 110, "2026-12-15"),
            ("bestVolume", 550, "2026-12-15"), ("heaviestLoad", 105, "2026-12-10"),
        ]
        XCTAssertEqual(list.count, expected.count)
        for (entry, want) in zip(list, expected) {
            XCTAssertEqual(entry["kind"] as? String, want.kind)
            XCTAssertEqual(entry["valueKg"] as? Double, want.valueKg, want.kind)
            XCTAssertNil(entry["value"], "a weight is under valueKg only")
            XCTAssertEqual(entry["date"] as? String, want.date, want.kind)
            XCTAssertEqual(entry["exerciseId"] as? String, "bench_press")
            XCTAssertEqual(entry["name"] as? String, "Bench Press")
            XCTAssertEqual(entry["variationKey"] as? String, benchKey)
            XCTAssertEqual(entry["label"] as? String, benchLabel)
        }
        XCTAssertFalse(list.contains { $0["date"] as? String == "2026-12-01" }, "W1 is before the period")
        XCTAssertFalse(list.contains { $0["kind"] as? String == "heaviestLoad" && $0["valueKg"] as? Double == 100 },
                       "the tie set's 100 kg is no new heaviest")
        XCTAssertFalse(list.contains { $0["kind"] as? String == "bestVolume" && $0["valueKg"] as? Double == 500 },
                       "the tie set's 500 kg is no new best volume")
        XCTAssertFalse(list.contains { $0["kind"] as? String == "mostReps" }, "5 reps only ever tie")
        XCTAssertNil(out["newRecordsNote"], "four records: nothing cut")
    }

    // MARK: - P34. The new-records list is cut at 50, and says so

    /// `count` workouts on 2026-11-01, -02, …, one bench set each, every one heavier than the last: 100 × 5 (first
    /// ever: 4 records), 102.5 × 6 (4: more reps too), then 105 × 6, 107.5 × 6, … (3 each: the reps only tie).
    private func climbingStore(workouts count: Int) throws -> ModelContext {
        let ctx = try makeContext()
        for i in 0..<count {
            let session = workout(String(format: "2026-11-%02d", i + 1))
            ctx.insert(session)
            ctx.insert(bench(session, 100 + 2.5 * Double(i), i == 0 ? 5 : 6))
        }
        try ctx.save()
        return ctx
    }

    /// 17 workouts hold 4 + 4 + 15 × 3 = 53 new records: the count is 53, the list the 50 newest — the first is the
    /// last workout's best e1RM (140 × 1.2 = 168 kg), the 50th the first workout's best e1RM — and the note names 53.
    /// 16 workouts hold exactly 50: all listed, no note. PLANT: a cap other than 50, the count taken from the cut list,
    /// or a note one character off → RED.
    func testNewRecords_cutAtFifty_withNote_andNoNoteAtFifty() async throws {
        let args = #"{"from":"2026-11-01","to":"2026-11-30"}"#

        let over = try await call(try climbingStore(workouts: 17), args)
        let n = 53
        XCTAssertEqual(over["newRecordCount"] as? Int, n, "the true number, not the cut list's length")
        let list = try XCTUnwrap(over["newRecords"] as? [[String: Any]])
        XCTAssertEqual(list.count, 50)
        XCTAssertEqual(list.first?["kind"] as? String, "bestE1RM")
        XCTAssertEqual(list.first?["date"] as? String, "2026-11-17", "the newest event first")
        XCTAssertEqual(list.first?["valueKg"] as? Double, 168)
        XCTAssertEqual(list.last?["kind"] as? String, "bestE1RM")
        XCTAssertEqual(list.last?["date"] as? String, "2026-11-01", "the 50th newest: the first workout's best e1RM")
        XCTAssertEqual(over["newRecordsNote"] as? String,
                       "Showing the 50 most recent of \(n) new records. Ask for a shorter period to see the others.")

        let exactly = try await call(try climbingStore(workouts: 16), args)
        XCTAssertEqual(exactly["newRecordCount"] as? Int, 50)
        XCTAssertEqual((exactly["newRecords"] as? [[String: Any]])?.count, 50)
        XCTAssertNil(exactly["newRecordsNote"], "exactly 50: nothing cut, no note")
    }

    // MARK: - P35. A records period is read as the other tools read it, and none means none

    /// An unknown `range` and a lone `from` are refused with decision 13's exact lines; with no period argument the
    /// result holds no `period`, `newRecordCount` or `newRecords` — no default period is taken, although the store has
    /// sets inside the last 90 days — and its records still carry their days. PLANT: take a default period when none
    /// is passed, or answer a bad period → RED.
    func testRecordsPeriod_refusedLikeOtherTools_andNoPeriodMeansNoNewRecords() async throws {
        let ctx = try makeContext()
        let recent = workout("2026-12-20")
        ctx.insert(recent)
        ctx.insert(bench(recent, 100, 5))
        try ctx.save()

        let unknown = try await call(ctx, #"{"range":"fortnight"}"#)
        XCTAssertEqual(unknown["status"] as? String, "unavailable")
        XCTAssertEqual(unknown["message"] as? String, AgentPeriodReader.unknownRangeLine("fortnight"))
        XCTAssertEqual(unknown["message"] as? String, "Unknown period 'fortnight'. Use this_week, last_week, this_month, last_month, this_year, last_year, last_7_days, last_30_days, last_90_days, last_365_days or all — or pass from and to.")

        let lone = try await call(ctx, #"{"from":"2026-12-01"}"#)
        XCTAssertEqual(lone["status"] as? String, "unavailable")
        XCTAssertEqual(lone["message"] as? String,
                       "Pass either range, or from and to together: two dates written yyyy-MM-dd, from on or before to.")

        let none = try await call(ctx, "{}")
        XCTAssertEqual(none["status"] as? String, "data")
        XCTAssertNil(none["period"], "no period passed: no default period")
        XCTAssertNil(none["newRecordCount"])
        XCTAssertNil(none["newRecords"])
        XCTAssertNil(none["newRecordsNote"])
        let r = try XCTUnwrap(records(none))
        XCTAssertEqual(r["heaviestLoadDate"] as? String, "2026-12-20")
        XCTAssertEqual(r["bestE1RMDate"] as? String, "2026-12-20")
        XCTAssertEqual(r["bestVolumeDate"] as? String, "2026-12-20")
        XCTAssertEqual(r["mostRepsDate"] as? String, "2026-12-20")
    }
}
