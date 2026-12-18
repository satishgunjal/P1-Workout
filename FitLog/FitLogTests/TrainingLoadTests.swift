import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.4 slice 1 — training load (`TrainingLoadLogic.summary`, docs/metrics.md "Training load", LOCKED
/// 2026-10-25): rolling days, never calendar weeks; the acute 7 days against the UNCOUPLED mean of days 8–35, with a
/// 2-week minimum; stack and band counted in sets but never in kg; a missing RIR never 0. Pure rows, a fixed UTC
/// calendar and a fixed asOf.
@MainActor
final class TrainingLoadTests: XCTestCase {

    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2                                  // Monday — so a calendar week would differ
        return c
    }()

    /// asOf: Friday 2026-05-01 08:00 UTC.
    private let asOf = Date(timeIntervalSince1970: 1_777_622_400)

    private func day(_ daysAgo: Int) -> Date {
        cal.date(byAdding: .day, value: -daysAgo, to: cal.startOfDay(for: asOf))!
    }

    private func row(_ daysAgo: Int, session: UUID = UUID(), working: Bool = true, kg: Double? = 100,
                     reps: Int = 5, rir: Int? = nil, kgBearing: Bool = true) -> LoadSetRow {
        LoadSetRow(sessionID: session, day: day(daysAgo), isWorking: working, movedKg: kg, reps: reps, rir: rir,
                   isKgBearing: kgBearing)
    }

    private func rows(_ count: Int, daysAgo: Int, session: UUID = UUID()) -> [LoadSetRow] {
        (0..<count).map { _ in row(daysAgo, session: session) }
    }

    private func summary(_ rows: [LoadSetRow]) -> TrainingLoadSummary {
        TrainingLoadLogic.summary(rows: rows, asOf: asOf, calendar: cal)
    }

    // MARK: - the acute window

    /// The acute window is the ROLLING last 7 days, today included: days 0 and 6 count, day 7 doesn't. Day 6 is the
    /// Saturday of the PREVIOUS calendar week, so a calendar-week window would miss it.
    func testAcute_isTheRolling7Days_notTheCalendarWeek() {
        let s = summary([row(0), row(6), row(7)])
        XCTAssertEqual(s.acute.workingSets, 2)
        XCTAssertEqual(s.acute.volumeKg, 1000)
        XCTAssertEqual(s.acute.sessions, 2)
        XCTAssertEqual(cal.component(.weekday, from: day(6)), 7, "day 6 is a Saturday")
    }

    /// Warm-ups are no load; a row after today is ignored everywhere.
    func testWarmupsAndFutureRows_areNotCounted() {
        let s = summary([row(1, working: false), row(1), row(-1)])
        XCTAssertEqual(s.acute.workingSets, 1)
        XCTAssertEqual(s.daysSinceLastSession, 1)
    }

    /// Days since the last session: 0 for today, nil with none.
    func testDaysSinceLastSession() {
        XCTAssertEqual(summary([row(3), row(12)]).daysSinceLastSession, 3)
        XCTAssertEqual(summary([row(0)]).daysSinceLastSession, 0)
        XCTAssertNil(summary([]).daysSinceLastSession)
    }

    /// Several sessions on one day are counted as sessions, not days.
    func testSessions_areCountedBySession_notByDay() {
        XCTAssertEqual(summary([row(2), row(2), row(2, session: UUID())]).acute.sessions, 3)
    }

    // MARK: - the chronic baseline

    /// UNCOUPLED: the chronic baseline is the mean per 7-day block over days 8–35, so the acute week is never part
    /// of it. Acute: 30 sets. Days 7–13: 10 sets; days 14–20: 10 sets; days 21–34: none → (10 + 10 + 0 + 0) ÷ 4 = 5
    /// sets a week, ratio 6. A set on day 35 is outside both windows.
    func testChronic_isUncoupled_daysEightToThirtyFive_neverTheAcuteWeek() {
        let s = summary(rows(30, daysAgo: 2) + rows(10, daysAgo: 7) + rows(10, daysAgo: 20) + rows(50, daysAgo: 35))
        XCTAssertEqual(s.acute.workingSets, 30)
        XCTAssertEqual(s.chronicWeeksWithData, 2)
        XCTAssertEqual(s.chronic?.workingSetsPerWeek, 5)
        XCTAssertEqual(s.chronic?.volumeKgPerWeek, 2500)
        XCTAssertEqual(s.chronic?.sessionsPerWeek, 0.5)
        XCTAssertEqual(s.setsRatio, 6)
        XCTAssertEqual(s.volumeRatio, 6)
    }

    /// Fewer than 2 weeks with data → no chronic baseline and no ratios; the week count is still reported.
    func testChronic_needsTwoWeeksWithData() {
        let s = summary(rows(10, daysAgo: 1) + rows(10, daysAgo: 9))
        XCTAssertEqual(s.chronicWeeksWithData, 1)
        XCTAssertNil(s.chronic)
        XCTAssertNil(s.setsRatio)
        XCTAssertNil(s.volumeRatio)
        XCTAssertEqual(s.acute.workingSets, 10)
    }

    /// The CHRONIC side carries its own stack/band count and fallback, as the acute side does. Acute: 10 kg sets
    /// (5000 kg). Days 8–35: 10 kg sets + a stack and a band set in one block, 10 kg sets in another → 22 sets ÷ 4 =
    /// 5.5 a week, 10000 kg ÷ 4 = 2500, 2 sets excluded and carried, the ratio 2.0 — a stack/band exclusion alone
    /// doesn't blank it. Add one unweightable set to a chronic block → its kg is understated, so the kg ratio is nil
    /// (the sets ratio stays). The same for an unweightable set on the ACUTE side.
    func testChronic_carriesStackBandAndFallback_volumeRatioNilOnlyForTheFallback() {
        let base = rows(10, daysAgo: 2) + rows(10, daysAgo: 8) + rows(10, daysAgo: 15)
            + [row(9, kg: nil, reps: 10, kgBearing: false),               // stack
               row(9, kg: nil, reps: 15, kgBearing: false)]               // band
        let s = summary(base)
        XCTAssertEqual(s.chronic?.workingSetsPerWeek, 5.5)
        XCTAssertEqual(s.chronic?.volumeKgPerWeek, 2500)
        XCTAssertEqual(s.chronic?.excludedNonKgSetCount, 2)
        XCTAssertEqual(s.chronic?.usedRepsOnlyFallback, false)
        XCTAssertEqual(s.volumeRatio, 2.0)
        XCTAssertEqual(s.setsRatio!, 10 / 5.5, accuracy: 1e-9)
        XCTAssertEqual(s.acute.excludedNonKgSetCount, 0)

        let chronicFallback = summary(base + [row(16, kg: nil, reps: 8)])  // kg-bearing, unweightable
        XCTAssertEqual(chronicFallback.chronic?.usedRepsOnlyFallback, true)
        XCTAssertEqual(chronicFallback.chronic?.excludedNonKgSetCount, 2)
        XCTAssertNil(chronicFallback.volumeRatio, "an understated chronic kg is never compared")
        XCTAssertNotNil(chronicFallback.setsRatio)

        let acuteFallback = summary(base + [row(1, kg: nil, reps: 8)])
        XCTAssertTrue(acuteFallback.acute.usedRepsOnlyFallback)
        XCTAssertEqual(acuteFallback.chronic?.usedRepsOnlyFallback, false)
        XCTAssertNil(acuteFallback.volumeRatio, "an understated acute kg is never compared")
        XCTAssertNotNil(acuteFallback.setsRatio)
    }

    // MARK: - kg volume

    /// Stack and band sets count as working sets but NEVER as kg — even a malformed stack row that carries a kg
    /// figure — and are reported as excluded. Not a fallback.
    func testStackAndBand_countInSets_neverInKg() {
        let s = summary([
            row(1, kg: 100, reps: 5),
            row(1, kg: 50, reps: 10, kgBearing: false),     // stack, with a stray kg figure
            row(1, kg: nil, reps: 15, kgBearing: false),    // band
        ])
        XCTAssertEqual(s.acute.workingSets, 3)
        XCTAssertEqual(s.acute.volumeKg, 500)
        XCTAssertEqual(s.acute.excludedNonKgSetCount, 2)
        XCTAssertFalse(s.acute.usedRepsOnlyFallback)
    }

    /// A kg-bearing set that couldn't be weighted is left out of the kg and flags the fallback — never counted as 0.
    func testUnweightableKgSet_flagsTheFallback() {
        let s = summary([row(1, kg: 100, reps: 5), row(1, kg: nil, reps: 8)])
        XCTAssertEqual(s.acute.workingSets, 2)
        XCTAssertEqual(s.acute.volumeKg, 500)
        XCTAssertTrue(s.acute.usedRepsOnlyFallback)
        XCTAssertEqual(s.acute.excludedNonKgSetCount, 0)
    }

    // MARK: - effort (RIR)

    /// A missing RIR is never 0: RIRs nil, nil, 0, 2 → 2 of 4 logged (coverage 0.5), a mean of 1.0, and ONE
    /// near-failure set (the 0). Read as 0, the nils would give a mean of 0.5 and three near-failure sets.
    func testRIR_nilIsNeverZero() {
        let s = summary([row(1, rir: nil), row(1, rir: nil), row(1, rir: 0), row(1, rir: 2)])
        XCTAssertEqual(s.effort.workingSets, 4)
        XCTAssertEqual(s.effort.rirLoggedSets, 2)
        XCTAssertEqual(s.effort.coverage, 0.5)
        XCTAssertEqual(s.effort.meanRIR, 1.0)
        XCTAssertEqual(s.effort.nearFailureSets, 1)
    }

    /// RIR 1 is near failure; RIR 2 isn't. Only the acute week's working sets count; none logged → no mean.
    func testRIR_nearFailureIsOneOrLess_acuteWorkingSetsOnly() {
        let s = summary([row(1, rir: 1), row(1, rir: 2), row(1, working: false, rir: 0), row(9, rir: 0)])
        XCTAssertEqual(s.effort.workingSets, 2)
        XCTAssertEqual(s.effort.nearFailureSets, 1)
        let none = summary([row(1), row(2)])
        XCTAssertNil(none.effort.meanRIR)
        XCTAssertEqual(none.effort.coverage, 0)
        XCTAssertNil(summary([]).effort.coverage)
    }
}

/// `WorkoutRepository.loadSetRows(since:calendar:)` — the ONE gatherer for training load applies the locked volume,
/// stack/band and RIR rules, and keys each row by the workout's stored day in the injected calendar (an unreadable one: the start's).
@MainActor
final class LoadSetRowsTests: XCTestCase {

    func testLoadSetRows_appliesTheLockedVolumeStackBandAndRIRRules() throws {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let repo = WorkoutRepository(context: ctx)

        // UTC+2: a session started 2026-04-28 23:30 UTC began on 2026-04-29 in this calendar.
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 2 * 3600)!
        let start = Date(timeIntervalSince1970: 1_777_419_000)       // 2026-04-28 23:30 UTC
        let since = start.addingTimeInterval(-3600)

        let sid = UUID()
        ctx.insert(WorkoutSession(id: sid, startedAt: start, finishedAt: start.addingTimeInterval(3600),
                                  dayKey: "2026-04-29", status: "finished", bodyweightKg: 80))
        let loggedNextDay = start.addingTimeInterval(30 * 3600)       // the SET's own time must not key the row
        func add(_ exerciseID: String, _ kg: Double?, reps: Int, rir: Int?, kind: String = "working",
                 attributes: [String: String] = [:], mode: LoadMode? = nil, order: Int) {
            ctx.insert(WorkoutSet(sessionID: sid, exerciseID: exerciseID, variationKey: "\(exerciseID)-\(order)",
                                  attributes: attributes, externalLoadKg: kg, reps: reps, rir: rir, orderIndex: order,
                                  setKind: kind, loggedAt: loggedNextDay, loadMode: mode?.rawValue,
                                  stackPosition: mode == .stack ? 9 : nil, bandLabel: mode == .band ? "Red" : nil))
        }
        add("bench_press", 100, reps: 5, rir: 2, attributes: ["equipment": "Barbell"], order: 0)    // 100 kg
        add("bench_press", 30, reps: 10, rir: nil, attributes: ["equipment": "Dumbbell"], order: 1) // ×2 → 60 kg
        add("pull_up", 10, reps: 6, rir: 0, order: 2)                                               // 80 + 10 = 90
        add("leg_press", 40, reps: 12, rir: 1, mode: .stack, order: 3)                              // never kg
        add("band_row", nil, reps: 15, rir: nil, mode: .band, order: 4)                             // never kg
        add("bench_press", 40, reps: 10, rir: nil, kind: "warmup", attributes: ["equipment": "Barbell"], order: 5)

        // Excluded: an ACTIVE session, and a finished session that started before `since`.
        let active = UUID()
        ctx.insert(WorkoutSession(id: active, startedAt: start, dayKey: "2026-04-29", status: "active"))
        ctx.insert(WorkoutSet(sessionID: active, exerciseID: "squat", variationKey: "squat", externalLoadKg: 100,
                              reps: 5, orderIndex: 0))
        let old = UUID()
        ctx.insert(WorkoutSession(id: old, startedAt: since.addingTimeInterval(-60), dayKey: "2026-04-28",
                                  status: "finished"))
        ctx.insert(WorkoutSet(sessionID: old, exerciseID: "squat", variationKey: "squat", externalLoadKg: 100,
                              reps: 5, orderIndex: 0))
        try ctx.save()

        let rows = try repo.loadSetRows(since: since, calendar: cal).sorted { $0.reps < $1.reps }
        XCTAssertEqual(rows.count, 6, "only the one finished session in range")
        XCTAssertTrue(rows.allSatisfy { $0.sessionID == sid })
        let wantDay = cal.date(from: DateComponents(year: 2026, month: 4, day: 29))!
        XCTAssertTrue(rows.allSatisfy { $0.day == wantDay }, "keyed by the session's start day, in the calendar given")

        func find(_ reps: Int, working: Bool = true) -> LoadSetRow? {
            rows.first { $0.reps == reps && $0.isWorking == working }
        }
        XCTAssertEqual(find(5)?.movedKg, 100)
        XCTAssertEqual(find(5)?.rir, 2)
        XCTAssertEqual(find(10)?.movedKg, 60, "the dumbbell ×2")
        XCTAssertNil(find(10)?.rir, "a missing RIR stays nil")
        XCTAssertEqual(find(6)?.movedKg, 90, "bodyweight + added load")
        XCTAssertEqual(find(6)?.rir, 0, "a logged 0 stays 0")
        XCTAssertNil(find(12)?.movedKg, "a stack set carries no kg, even with a stored figure")
        XCTAssertEqual(find(12)?.isKgBearing, false)
        XCTAssertNil(find(15)?.movedKg)
        XCTAssertEqual(find(15)?.isKgBearing, false)
        XCTAssertEqual(find(10, working: false)?.isWorking, false, "the warm-up is gathered, flagged")

        // Through the summary: 5 working sets, 500 + 600 + 540 kg, the stack and band set excluded, RIR 2 of 5 nil.
        let asOf = start.addingTimeInterval(2 * 86400)
        let s = TrainingLoadLogic.summary(rows: rows, asOf: asOf, calendar: cal)
        XCTAssertEqual(s.acute.workingSets, 5)
        XCTAssertEqual(s.acute.volumeKg, 1640, accuracy: 1e-9)
        XCTAssertEqual(s.acute.excludedNonKgSetCount, 2)
        XCTAssertEqual(s.effort.rirLoggedSets, 3)
        XCTAssertEqual(s.effort.nearFailureSets, 2)
        XCTAssertEqual(s.daysSinceLastSession, 2)
    }

    /// P11: a row's day is the first moment of the workout's STORED day in the injected calendar — east of UTC and
    /// west of it — and the moment's day in that calendar only when the stored day is unreadable; `since` stays on
    /// the start moment.
    func testLoadSetRows_dayIsTheStoredDay_eastWestAndUnreadable() throws {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let repo = WorkoutRepository(context: ctx)

        let iso = ISO8601DateFormatter()
        func instant(_ text: String) throws -> Date { try XCTUnwrap(iso.date(from: text), text) }
        func insertFinished(dayKey: String, startedAt: Date) -> UUID {
            let id = UUID()
            ctx.insert(WorkoutSession(id: id, startedAt: startedAt, finishedAt: startedAt.addingTimeInterval(3600),
                                      dayKey: dayKey, status: "finished", bodyweightKg: 80))
            ctx.insert(WorkoutSet(sessionID: id, exerciseID: "bench_press",
                                  variationKey: "bench_press|angle=flat|equipment=barbell",
                                  attributes: ["angle": "Flat", "equipment": "Barbell"], externalLoadKg: 60,
                                  reps: 8, rir: 2, orderIndex: 0, setKind: "working", loggedAt: startedAt))
            return id
        }

        let startA = try instant("2026-11-28T00:00:00Z")
        let startB = try instant("2026-07-17T00:30:00Z")
        let startC = try instant("2026-08-10T20:00:00Z")
        let startE = try instant("2026-09-01T20:00:00Z")
        let startD = try instant("2026-06-30T23:00:00Z")
        let a = insertFinished(dayKey: "2026-11-27", startedAt: startA)
        let b = insertFinished(dayKey: "2026-07-17", startedAt: startB)
        let c = insertFinished(dayKey: "", startedAt: startC)
        let e = insertFinished(dayKey: "2026-02-30", startedAt: startE)
        let d = insertFinished(dayKey: "2026-07-01", startedAt: startD)
        try ctx.save()
        let since = try instant("2026-07-01T00:00:00Z")

        func calendar(_ zone: String) throws -> Calendar {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = try XCTUnwrap(TimeZone(identifier: zone), zone)
            return cal
        }
        let kolkata = try calendar("Asia/Kolkata")
        let losAngeles = try calendar("America/Los_Angeles")

        var dayOf: [String: [UUID: Date]] = [:]
        for cal in [kolkata, losAngeles] {
            let zone = cal.timeZone.identifier
            let rows = try repo.loadSetRows(since: since, calendar: cal)
            XCTAssertFalse(rows.contains { $0.sessionID == d },
                           "since stays on the moment: D started before since, so no row (\(zone))")
            for (id, name) in [(a, "A"), (b, "B"), (c, "C"), (e, "E")] {
                XCTAssertEqual(rows.filter { $0.sessionID == id }.count, 1, "\(name) gives exactly one row (\(zone))")
            }
            dayOf[zone] = Dictionary(rows.map { ($0.sessionID, $0.day) }, uniquingKeysWith: { first, _ in first })

            let rowC = try XCTUnwrap(dayOf[zone]?[c], "C's row (\(zone))")
            XCTAssertEqual(rowC, cal.startOfDay(for: startC),
                           "unreadable: an empty stored day keys the row by the start's day in the calendar (\(zone))")
            let rowE = try XCTUnwrap(dayOf[zone]?[e], "E's row (\(zone))")
            XCTAssertEqual(rowE, cal.startOfDay(for: startE),
                           "unreadable: 2026-02-30 keys the row by the start's day in the calendar (\(zone))")
            let secondMarch = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 3, day: 2)))
            XCTAssertNotEqual(rowE, secondMarch, "unreadable: 2026-02-30 is never read as a day in March (\(zone))")
        }

        let rowA = try XCTUnwrap(dayOf[kolkata.timeZone.identifier]?[a], "A's row in Kolkata")
        let novemberTwentySeventh = try XCTUnwrap(kolkata.date(from: DateComponents(year: 2026, month: 11, day: 27)))
        XCTAssertEqual(rowA, novemberTwentySeventh, "east: the row is keyed by the stored 27 November in Kolkata")
        XCTAssertNotEqual(rowA, kolkata.startOfDay(for: startA), "east: not the start's day there, the 28th")

        let rowB = try XCTUnwrap(dayOf[losAngeles.timeZone.identifier]?[b], "B's row in Los Angeles")
        let julySeventeenth = try XCTUnwrap(losAngeles.date(from: DateComponents(year: 2026, month: 7, day: 17)))
        XCTAssertEqual(rowB, julySeventeenth, "west: the row is keyed by the stored 17 July in Los Angeles")
        XCTAssertNotEqual(rowB, losAngeles.startOfDay(for: startB), "west: not the start's day there, the 16th")
    }
}
