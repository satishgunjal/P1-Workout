import XCTest
import SwiftData
@testable import FitLog

/// The logger's "Last time" block (docs/features/logger.md, "The Last time block"): `LastTimeRecap` — last time's
/// working sets through `SetFormatting.notation`, the (N+1)th highlighted where N is today's working sets of the
/// variation, the heading "Last time · Tue · Oct 27" / "Last time · Today", the VoiceOver label in words and the
/// line-wrapping — and the repository's same-day tie-break behind it (`WorkoutRepository.isOlderSession`).
///
/// Sets are unattached `WorkoutSet`s (the helper is pure); the tie-break tests use an in-memory store.
final class LastTimeRecapTests: XCTestCase {

    private let lb = { (x: Double) in x / 2.20462 }
    private let bench = "bench_press|angle=flat|equipment=barbell"
    private let incline = "bench_press|angle=incline|equipment=barbell"
    private let pullUp = "pull_up|grip_direction=neutral|grip_width=standard"

    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    private let enUS = Locale(identifier: "en_US_POSIX")
    /// Wed 2026-11-04 12:00 UTC.
    private let now = Date(timeIntervalSince1970: 1_793_793_600)

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 9) -> Date {
        utc.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    private func set(_ variationKey: String, _ exerciseID: String = "bench_press", lbs: Double? = nil, kg: Double? = nil,
                     reps: Int, kind: String = "working", order: Int, mode: LoadMode? = nil,
                     stack: Int? = nil, band: String? = nil, session: UUID = UUID()) -> WorkoutSet {
        WorkoutSet(sessionID: session, exerciseID: exerciseID, variationKey: variationKey,
                   externalLoadKg: lbs.map(lb) ?? kg, reps: reps, orderIndex: order, setKind: kind,
                   loadMode: mode?.rawValue, stackPosition: stack, bandLabel: band)
    }

    /// Last time's four bench sets: 175 × 7 · 175 × 6 · 155 × 6 · 155 × 5.
    private var lastBench: [WorkoutSet] {
        [(175.0, 7), (175, 6), (155, 6), (155, 5)].enumerated().map { i, e in
            set(bench, lbs: e.0, reps: e.1, order: i + 1, mode: .external)
        }
    }

    private func recap(_ lastSets: [WorkoutSet], done: Int, startedAt: Date? = nil) -> LastTimeRecap.Recap? {
        LastTimeRecap.recap(lastSets: lastSets, startedAt: startedAt ?? date(2026, 10, 27), done: done,
                            displayUnit: "lbs", now: now, calendar: utc, locale: enUS)
    }

    // MARK: - The highlight

    /// N = 0: the first of last time's sets is next, the rest ahead.
    func testHighlight_beforeTheFirstSet() throws {
        let r = try XCTUnwrap(recap(lastBench, done: 0))
        XCTAssertEqual(r.items.map(\.mark), [.next, .ahead, .ahead, .ahead])
    }

    /// N mid-way: the first N dimmed, the (N+1)th next, the rest normal.
    func testHighlight_midway_isTheNPlusOneth() throws {
        XCTAssertEqual(try XCTUnwrap(recap(lastBench, done: 1)).items.map(\.mark), [.done, .next, .ahead, .ahead])
        XCTAssertEqual(try XCTUnwrap(recap(lastBench, done: 3)).items.map(\.mark), [.done, .done, .done, .next])
    }

    /// N at or past last time's count: all dimmed, nothing highlighted.
    func testHighlight_atAndPastTheCount_allDone_noNext() throws {
        for done in [4, 6] {
            let r = try XCTUnwrap(recap(lastBench, done: done))
            XCTAssertEqual(r.items.map(\.mark), [.done, .done, .done, .done], "N = \(done)")
            XCTAssertFalse(r.accessibilityLabel.contains("Next"), "N = \(done): no 'Next'")
        }
    }

    /// No earlier session → no block; the view shows the first-time line.
    func testNone_firstTimeLine() {
        XCTAssertNil(recap([], done: 0))
        XCTAssertNil(recap([set(bench, lbs: 95, reps: 10, kind: "warmup", order: 1)], done: 0),
                     "a session with only a warm-up of this variation has no working set to show")
        XCTAssertEqual(LastTimeRecap.firstTimeLine, "First time with this variation")
    }

    // MARK: - N — today's working sets of this variation

    /// Warm-ups never count toward N, and last time's warm-ups are never shown.
    func testWarmUps_neverCounted() throws {
        let today = [set(bench, lbs: 95, reps: 10, kind: "warmup", order: 1),
                     set(bench, lbs: 135, reps: 5, kind: "warmup", order: 2),
                     set(bench, lbs: 175, reps: 7, order: 3)]
        XCTAssertEqual(LastTimeRecap.doneCount(today, variationKey: bench), 1)
        let withWarmUp = [set(bench, lbs: 95, reps: 10, kind: "warmup", order: 0)] + lastBench
        XCTAssertEqual(try XCTUnwrap(recap(withWarmUp, done: 0)).items.map(\.text),
                       ["175 × 7", "175 × 6", "155 × 6", "155 × 5"])
    }

    /// Editing a working set into a warm-up moves the highlight back; so does deleting one.
    func testEditToWarmUp_andDelete_moveTheHighlightBack() {
        var today = [set(bench, lbs: 175, reps: 7, order: 1), set(bench, lbs: 175, reps: 6, order: 2)]
        XCTAssertEqual(LastTimeRecap.doneCount(today, variationKey: bench), 2)
        today[1].setKind = "warmup"
        XCTAssertEqual(LastTimeRecap.doneCount(today, variationKey: bench), 1, "working → warm-up")
        today.removeFirst()
        XCTAssertEqual(LastTimeRecap.doneCount(today, variationKey: bench), 0, "a delete")
    }

    /// Another variation's sets — of the same exercise or another — never count.
    func testOtherVariations_ignored() {
        let today = [set(incline, lbs: 135, reps: 8, order: 1),
                     set(pullUp, "pull_up", kg: 0, reps: 8, order: 2),
                     set(bench, lbs: 175, reps: 7, order: 3)]
        XCTAssertEqual(LastTimeRecap.doneCount(today, variationKey: bench), 1)
        XCTAssertEqual(LastTimeRecap.todaysWorkingSets(today, variationKey: bench).map(\.orderIndex), [3])
    }

    // MARK: - The text

    /// Every load mode reads through `SetFormatting.notation` — bare numbers, no unit, no set numbers — in logged order.
    func testEveryLoadMode_throughNotation_inLoggedOrder() throws {
        let sets = [set(pullUp, "pull_up", kg: lb(-20), reps: 8, order: 6, mode: .assisted),
                    set(pullUp, "pull_up", kg: 0, reps: 10, order: 2, mode: .bodyweight),
                    set(pullUp, "pull_up", kg: lb(25), reps: 6, order: 4, mode: .added),
                    set(bench, lbs: 175, reps: 7, order: 1, mode: .external),
                    set("lat", "lat", reps: 10, order: 7, mode: .stack, stack: 7),
                    set("band", "band", reps: 12, order: 8, mode: .band, band: "Green")]
        let r = try XCTUnwrap(recap(sets, done: 0))
        XCTAssertEqual(r.items.map(\.text),
                       ["175 × 7", "BW × 10", "+25 × 6", "\u{2212}20 × 8", "Stack 7 × 10", "Green × 12"])
        XCTAssertEqual(r.items.map(\.text), sets.sorted { $0.orderIndex < $1.orderIndex }
            .map { SetFormatting.notation(for: $0, displayUnit: "lbs") })
    }

    /// The heading: "Last time · <weekday> · <month day>", joined by middle dots — never a comma — from the session's
    /// START, in the injected calendar and locale; "Last time · Today" for an earlier session today; the year only
    /// outside the current year, as every date line.
    func testHeading_dotsNeverAComma_andToday() throws {
        XCTAssertEqual(try XCTUnwrap(recap(lastBench, done: 0)).heading, "Last time · Tue · Oct 27")
        XCTAssertEqual(try XCTUnwrap(recap(lastBench, done: 0, startedAt: date(2026, 11, 4, 6))).heading,
                       "Last time · Today")
        XCTAssertEqual(try XCTUnwrap(recap(lastBench, done: 0, startedAt: date(2025, 10, 17))).heading,
                       "Last time · Fri · Oct 17, 2025")
        let heading = try XCTUnwrap(recap(lastBench, done: 0)).heading
        XCTAssertFalse(heading.contains(","), "dots, never a comma, inside the current year")
        // The day is decided in the injected calendar: 23:30 UTC on Nov 3 is still "Tue · Nov 3" in UTC.
        XCTAssertEqual(try XCTUnwrap(recap(lastBench, done: 0, startedAt: date(2026, 11, 3, 23))).heading,
                       "Last time · Tue · Nov 3")
    }

    /// VoiceOver reads one label, in words: the day, the count, each set with its unit as a word, and the next set.
    func testAccessibilityLabel_inWords() throws {
        XCTAssertEqual(try XCTUnwrap(recap(lastBench, done: 1)).accessibilityLabel,
                       "Last time, Tuesday, October 27. 4 sets: 175 pounds for 7, 175 pounds for 6, 155 pounds for 6, "
                       + "155 pounds for 5. Next: set 2.")
        XCTAssertEqual(try XCTUnwrap(recap(lastBench, done: 0, startedAt: date(2026, 11, 4, 6))).accessibilityLabel,
                       "Last time, today. 4 sets: 175 pounds for 7, 175 pounds for 6, 155 pounds for 6, "
                       + "155 pounds for 5. Next: set 1.")
        let modes = [set(pullUp, "pull_up", kg: 0, reps: 10, order: 1, mode: .bodyweight),
                     set(pullUp, "pull_up", kg: lb(25), reps: 6, order: 2, mode: .added),
                     set(pullUp, "pull_up", kg: lb(-20), reps: 8, order: 3, mode: .assisted),
                     set("lat", "lat", reps: 10, order: 4, mode: .stack, stack: 7),
                     set("band", "band", reps: 12, order: 5, mode: .band, band: "Green")]
        XCTAssertEqual(try XCTUnwrap(recap(modes, done: 5)).accessibilityLabel,
                       "Last time, Tuesday, October 27. 5 sets: bodyweight for 10, bodyweight plus 25 pounds for 6, "
                       + "bodyweight minus 20 pounds for 8, stack 7 for 10, Green for 12.")
        let kg = try XCTUnwrap(LastTimeRecap.recap(lastSets: [set(bench, kg: 80, reps: 5, order: 1, mode: .external)],
                                                   startedAt: date(2026, 10, 27), done: 0, displayUnit: "kg",
                                                   now: now, calendar: utc, locale: enUS))
        XCTAssertEqual(kg.accessibilityLabel, "Last time, Tuesday, October 27. 1 set: 80 kilograms for 5. Next: set 1.")
    }

    // MARK: - The wrap

    /// At most four to a line, and fewer when the next one wouldn't fit; an item wider than the line gets its own.
    func testLines_atMostFour_wrapEarlierWhenWide() {
        XCTAssertEqual(LastTimeRecap.lines(widths: Array(repeating: 50, count: 5), available: 1000, maxPerLine: 4,
                                           spacing: 4), [[0, 1, 2, 3], [4]])
        XCTAssertEqual(LastTimeRecap.lines(widths: [100, 100, 100], available: 250, maxPerLine: 4, spacing: 4),
                       [[0, 1], [2]], "the third doesn't fit beside two")
        XCTAssertEqual(LastTimeRecap.lines(widths: [400, 50], available: 300, maxPerLine: 4, spacing: 4),
                       [[0], [1]], "a too-wide item takes a line alone")
        XCTAssertEqual(LastTimeRecap.lines(widths: [], available: 300, maxPerLine: 4, spacing: 4), [])
    }

    // MARK: - The same-day tie-break (WorkoutRepository)

    /// Two finished sessions of one variation on the same day: the LATER start is "last time", for the recap
    /// (`previousWorkoutSets`) and for the smart default (`lastWorkingSet`) — whichever order they were saved in.
    func testSameDay_laterSessionWins() throws {
        for laterFirst in [true, false] {
            let schema = Schema(fitLogModels)
            let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            let context = ModelContext(try ModelContainer(for: schema, configurations: [config]))
            let repo = WorkoutRepository(context: context)

            func finished(_ hour: Int, load: Double) -> WorkoutSession {
                let start = date(2026, 10, 27, hour)
                let s = WorkoutSession(startedAt: start, finishedAt: start.addingTimeInterval(3600),
                                       dayKey: "2026-10-27", status: "finished",
                                       lastInteractionAt: start, bodyweightKg: 80)
                context.insert(s)
                context.insert(WorkoutSet(sessionID: s.id, exerciseID: "bench_press", variationKey: bench,
                                          externalLoadKg: lb(load), reps: 5, orderIndex: 1, setKind: "working",
                                          loggedAt: start))
                return s
            }
            let later: WorkoutSession
            if laterFirst { later = finished(18, load: 185); _ = finished(7, load: 135) }
            else { _ = finished(7, load: 135); later = finished(18, load: 185) }
            try context.save()

            let recap = try repo.previousWorkoutSets(variationKey: bench, beforeDayKey: "2026-11-04")
            XCTAssertEqual(recap.map(\.sessionID), [later.id], "recap — later saved first: \(laterFirst)")
            let last = try XCTUnwrap(repo.lastWorkingSet(variationKey: bench, currentSessionID: UUID()))
            XCTAssertEqual(last.sessionID, later.id, "smart default — later saved first: \(laterFirst)")
        }
    }

    /// The order itself: by day first, then by start.
    func testIsOlderSession_dayThenStart() {
        func s(_ day: String, _ hour: Int) -> WorkoutSession {
            WorkoutSession(startedAt: date(2026, 10, 27, hour), dayKey: day, status: "finished",
                           lastInteractionAt: date(2026, 10, 27, hour))
        }
        XCTAssertTrue(WorkoutRepository.isOlderSession(s("2026-10-26", 20), s("2026-10-27", 6)), "an earlier day")
        XCTAssertTrue(WorkoutRepository.isOlderSession(s("2026-10-27", 7), s("2026-10-27", 18)), "same day, earlier start")
        XCTAssertFalse(WorkoutRepository.isOlderSession(s("2026-10-27", 18), s("2026-10-27", 7)))
    }
}
