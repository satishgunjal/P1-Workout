import XCTest
import SwiftData
@testable import FitLog

/// Feature "Coach — copy a workout in one card", slice 2 — THE CARD'S FIRST TWO LINES AND ITS BLOCKS (P8, P9).
/// `AgentWorkoutCopyWords` is pure: plans are built with the memberwise initializers (P8d alone goes through the
/// store). Every expected date line comes from `SessionFormatting` for the test's fixed dates; everything else in an
/// expected string is a literal, typed character for character.
@MainActor
final class AgentWorkoutCopyWordsCardTests: XCTestCase {

    private typealias F = AgentWorkoutCopyWordsFixture

    // MARK: - P8 — the card's first two lines

    /// P8a — five rows to save and 65 minutes: "Copy of {date} — 5 sets · 65 min", also the card's first line.
    /// PLANT: a hyphen or a middle dot in the place of the em dash → RED.
    func testHeadLine_fiveRowsSixtyFiveMinutes_readsCopyOfDateFiveSets() {
        let plan = F.sectionThreePlan()
        let head = AgentWorkoutCopyWords.headLine(for: plan, today: F.today)
        XCTAssertEqual(head, "Copy of \(F.sourceDateLine) — 5 sets · 65 min")
        let card = AgentWorkoutCopyWords.cardText(for: plan, today: F.today, displayUnit: "lbs")
        XCTAssertEqual(F.lines(card).first, head)
    }

    /// P8b — one row to save, 30 minutes: "1 set". PLANT: "1 sets" → RED.
    func testHeadLine_oneRow_saysOneSet() {
        let plan = F.plan([F.copied("dip", F.dip, position: 1, F.bw(reps: 10))], minutes: 30)
        XCTAssertEqual(AgentWorkoutCopyWords.headLine(for: plan, today: F.today),
                       "Copy of \(F.sourceDateLine) — 1 set · 30 min")
    }

    /// P8c — the count leaves out LEFT OUT and NOT COPIED rows: 2 copied + 1 changed of 6 rows → "3 sets".
    /// PLANT: a count of all source sets → RED.
    func testHeadLine_countLeavesOutLeftOutAndNotCopiedRows() {
        let plan = F.plan([
            F.copied("bench_press", F.incline, position: 1, F.external(135, reps: 8, rir: nil)),
            F.copied("bench_press", F.incline, position: 2, F.external(155, reps: 8, rir: 2)),
            F.changed("bench_press", F.incline, position: 3, old: F.external(155, reps: 7, rir: 2),
                      new: F.external(155, reps: 7, rir: 0)),
            F.leftOut("dip", F.dip, position: 1, F.bw(reps: 10)),
            F.notCopied(.exerciseMissing, "no_such_exercise", "no_such_exercise", position: 1,
                        F.external(100, reps: 5, rir: nil)),
            F.notCopied(.variationRefused, "bench_press", "bench_press|angle=flat", position: 1,
                        F.external(135, reps: 5, rir: nil)),
        ])
        XCTAssertEqual(AgentWorkoutCopyWords.headLine(for: plan, today: F.today),
                       "Copy of \(F.sourceDateLine) — 3 sets · 65 min")
    }

    /// P8d — through the store: a source whose stored day (2026-12-21) and `startedAt` day (2026-12-23) differ; the
    /// head line names the STORED day. PLANT: the `startedAt` day → RED.
    func testHeadLine_storedDayDiffersFromStartedAtDay_usesStoredDay() throws {
        let ctx = try AgentWorkoutCopyPlanFixture.makeContext()
        let startedAt = try XCTUnwrap(WorkoutDay.fixedCalendar.date(
            from: DateComponents(year: 2026, month: 12, day: 23, hour: 12)))
        let session = WorkoutSession(startedAt: startedAt, finishedAt: startedAt.addingTimeInterval(65 * 60),
                                     dayKey: "2026-12-21", status: "finished", lastInteractionAt: startedAt)
        ctx.insert(session)
        AgentWorkoutCopyPlanFixture.insertSet(in: ctx, session, "dip", F.dip, kg: 0, reps: 10, rir: nil, order: 0,
                                              mode: "bodyweight")
        let outcome = AgentWorkoutCopyPlanner.plan(sourceSessionID: session.id.uuidString,
                                                   request: AgentWorkoutCopyRequest(duration: .minutes(65),
                                                                                    note: .noNote),
                                                   in: ctx)
        let plan = try XCTUnwrap(AgentWorkoutCopyPlanFixture.planOf(outcome))
        let head = AgentWorkoutCopyWords.headLine(for: plan, today: F.today)
        let stored = SessionFormatting.dateLabel(for: WorkoutDay(year: 2026, month: 12, day: 21), now: F.today)
        XCTAssertTrue(head.hasPrefix("Copy of " + stored + " — "), head)
        XCTAssertFalse(head.contains(SessionFormatting.dateLabel(startedAt, now: F.today)), head)
    }

    /// P8e — the second line is "Saved as a finished workout for today ({today})." with the date line of the day
    /// given, for two days; and it is the card's second line. PLANT: a fixed or clock-read day → RED.
    func testSavedAsLine_namesTheDayGiven() throws {
        let calendar = Calendar.current
        let days = try [
            XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 12))),
            XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 6, day: 15, hour: 12))),
        ]
        let plan = F.sectionThreePlan()
        for day in days {
            let line = AgentWorkoutCopyWords.savedAsLine(today: day)
            XCTAssertEqual(line, "Saved as a finished workout for today (\(SessionFormatting.dateLabel(day, now: day))).")
            let card = AgentWorkoutCopyWords.cardText(for: plan, today: day, displayUnit: "lbs")
            let lines = F.lines(card)
            XCTAssertGreaterThan(lines.count, 1)
            if lines.count > 1 { XCTAssertEqual(lines[1], line) }
        }
    }

    // MARK: - P9 — the card's blocks

    /// P9a — section 3's example plan: the whole card equals the example character for character, empty lines
    /// included.
    func testCardText_sectionThreeExample_equalsCharacterForCharacter() {
        let card = AgentWorkoutCopyWords.cardText(for: F.sectionThreePlan(), today: F.today, displayUnit: "lbs")
        let expected = "Copy of \(F.sourceDateLine) — 5 sets · 65 min\n"
            + "Saved as a finished workout for today (\(F.todayDateLine)).\n\n"
            + "Bench Press · Incline · Barbell\n1. 135 lbs × 8 · warmup\n2. 155 lbs × 8 · RIR 2\n"
            + "3. 155 lbs × 7 · RIR 2 → 155 lbs × 7 · RIR 0\n\nDip\n1. BW × 10\n2. +45 lbs × 5\n"
            + "3. +45 lbs × 4 — left out\n\nNote: “Shoulder a bit tight.”"
        XCTAssertEqual(card, expected)
    }

    /// P9b — variations that alternate (incline, dip, incline, flat, dip): the blocks stand in first-appearance order,
    /// each holding its own rows. PLANT: blocks sorted another way, or a block per run of rows → RED.
    func testCardText_alternatingVariations_blocksInFirstAppearanceOrder() {
        let lines = F.lines(AgentWorkoutCopyWords.cardText(for: F.alternatingPlan(), today: F.today,
                                                           displayUnit: "lbs"))
        let labels = lines.filter { $0.hasPrefix("Bench Press") || $0 == "Dip" }
        XCTAssertEqual(labels, ["Bench Press · Incline · Barbell", "Dip", "Bench Press · Flat · Barbell"])
        XCTAssertEqual(F.blockSection(lines), [
            "Bench Press · Incline · Barbell", "1. 135 lbs × 8", "2. 155 lbs × 8 · RIR 2", "",
            "Dip", "1. BW × 10", "2. +45 lbs × 5", "",
            "Bench Press · Flat · Barbell", "1. 185 lbs × 5",
        ])
    }

    /// P9c — a row's number is its position within its variation in the source (positions 1, 1, 2, 1, 2).
    /// PLANT: numbers counted over the whole workout → RED.
    func testCardText_rowNumber_isPositionWithinVariation() {
        let lines = F.lines(AgentWorkoutCopyWords.cardText(for: F.alternatingPlan(), today: F.today,
                                                           displayUnit: "lbs"))
        let numbered = F.blockSection(lines).filter { $0.first?.isNumber == true }
        XCTAssertEqual(numbered, ["1. 135 lbs × 8", "2. 155 lbs × 8 · RIR 2", "1. BW × 10", "2. +45 lbs × 5",
                                  "1. 185 lbs × 5"])
    }

    /// P9d — a CHANGED row reads "{position}. {old set} → {new set}": a RIR change and a load change.
    /// PLANT: a changed line that shows only the new values → RED.
    func testCardText_changedRow_showsOldArrowNew() {
        let example = F.lines(AgentWorkoutCopyWords.cardText(for: F.sectionThreePlan(), today: F.today,
                                                             displayUnit: "lbs"))
        XCTAssertTrue(example.contains("3. 155 lbs × 7 · RIR 2 → 155 lbs × 7 · RIR 0"), example.joined(separator: "\n"))

        let plan = F.plan([F.changed("bench_press", F.incline, position: 1, old: F.external(135, reps: 8, rir: nil),
                                     new: F.external(145, reps: 8, rir: nil))])
        let lines = F.lines(AgentWorkoutCopyWords.cardText(for: plan, today: F.today, displayUnit: "lbs"))
        XCTAssertTrue(lines.contains("1. 135 lbs × 8 → 145 lbs × 8"), lines.joined(separator: "\n"))
    }

    /// P9e — a LEFT OUT second row of three keeps its number and ends " — left out", between its neighbours.
    /// PLANT: a left-out set dropped from the list → RED.
    func testCardText_leftOutRow_keepsNumberAndEndsLeftOut() {
        let plan = F.plan([
            F.copied("dip", F.dip, position: 1, F.bw(reps: 10)),
            F.leftOut("dip", F.dip, position: 2, F.added(45, reps: 5)),
            F.copied("dip", F.dip, position: 3, F.added(45, reps: 4)),
        ])
        let lines = F.lines(AgentWorkoutCopyWords.cardText(for: plan, today: F.today, displayUnit: "lbs"))
        let first = lines.firstIndex(of: "1. BW × 10")
        XCTAssertNotNil(first, lines.joined(separator: "\n"))
        if let first {
            XCTAssertEqual(Array(lines[first...].prefix(3)), ["1. BW × 10", "2. +45 lbs × 5 — left out",
                                                               "3. +45 lbs × 4"])
        }
    }

    /// P9f — a bodyweight set, an added load and an assisted load read "BW × n", "+N lbs × n" and "−N lbs × n" with
    /// the real minus sign U+2212. PLANT: a hyphen-minus → RED.
    func testCardText_bodyweightAddedAssisted_setLines() {
        let plan = F.plan([
            F.copied("dip", F.dip, position: 1, F.bw(reps: 10)),
            F.copied("dip", F.dip, position: 2, F.added(45, reps: 5)),
            F.copied("pull_up", F.pullUpWideOverhand, position: 1,
                     F.values("assisted", F.kg(-20), reps: 6, rir: nil)),
        ])
        let card = AgentWorkoutCopyWords.cardText(for: plan, today: F.today, displayUnit: "lbs")
        let lines = F.lines(card)
        XCTAssertTrue(lines.contains("1. BW × 10"), card)
        XCTAssertTrue(lines.contains("2. +45 lbs × 5"), card)
        XCTAssertTrue(lines.contains("1. \u{2212}20 lbs × 6"), card)
        XCTAssertFalse(card.contains("-20"), card)
    }

    /// P9g — a stack set and a band set read as `SetFormatting.agentSetLine` gives them.
    /// PLANT: a re-implemented formatter that drops the "Stack" word or the band label → RED.
    func testCardText_stackAndBand_readAsAgentSetLine() {
        let stackKey = "deadlift|bar_type=standard"
        let bandKey = "pull_up|grip_direction=neutral|grip_width=standard"
        let stack = F.values("stack", nil, reps: 10, rir: 2, stack: 7)
        let band = F.values("band", nil, reps: 12, rir: nil, band: "Red")
        let plan = F.plan([F.copied("deadlift", stackKey, position: 1, stack),
                           F.copied("pull_up", bandKey, position: 1, band)])
        let card = AgentWorkoutCopyWords.cardText(for: plan, today: F.today, displayUnit: "lbs")
        let lines = F.lines(card)
        XCTAssertTrue(lines.contains("1. Stack 7 × 10 · RIR 2"), card)
        XCTAssertTrue(lines.contains("1. Red × 12"), card)

        let stackSet = WorkoutSet(sessionID: UUID(), exerciseID: "deadlift", variationKey: stackKey, reps: 10, rir: 2,
                                  orderIndex: 0, loadMode: "stack", stackPosition: 7)
        let bandSet = WorkoutSet(sessionID: UUID(), exerciseID: "pull_up", variationKey: bandKey, reps: 12,
                                 orderIndex: 0, loadMode: "band", bandLabel: "Red")
        XCTAssertTrue(lines.contains("1. " + SetFormatting.agentSetLine(for: stackSet, displayUnit: "lbs")), card)
        XCTAssertTrue(lines.contains("1. " + SetFormatting.agentSetLine(for: bandSet, displayUnit: "lbs")), card)
    }

    /// P9h — a warm-up shows " · warmup", RIR 0 shows " · RIR 0", a set with no RIR shows none.
    /// PLANT: RIR 0 dropped, or a "RIR —" for no RIR → RED.
    func testCardText_warmupRirZeroAndNoRir() {
        let plan = F.plan([
            F.copied("bench_press", F.incline, position: 1, F.external(135, reps: 8, rir: nil, kind: "warmup")),
            F.copied("bench_press", F.incline, position: 2, F.external(155, reps: 8, rir: 0)),
            F.copied("bench_press", F.incline, position: 3, F.external(155, reps: 8, rir: nil)),
        ])
        let lines = F.lines(AgentWorkoutCopyWords.cardText(for: plan, today: F.today, displayUnit: "lbs"))
        let first = lines.firstIndex(of: "1. 135 lbs × 8 · warmup")
        XCTAssertNotNil(first, lines.joined(separator: "\n"))
        if let first {
            XCTAssertEqual(Array(lines[first...].prefix(3)), ["1. 135 lbs × 8 · warmup", "2. 155 lbs × 8 · RIR 0",
                                                               "3. 155 lbs × 8"])
        }
        XCTAssertFalse(lines.contains { $0.hasPrefix("3. ") && $0.contains(" · RIR") })
    }

    /// P9i — an exercise with no variation (Dip) has its bare name as its label line.
    func testCardText_exerciseWithoutVariation_bareNameLabel() {
        let plan = F.plan([F.copied("dip", F.dip, position: 1, F.bw(reps: 10))])
        let lines = F.lines(AgentWorkoutCopyWords.cardText(for: plan, today: F.today, displayUnit: "lbs"))
        XCTAssertGreaterThan(lines.count, 3)
        if lines.count > 3 { XCTAssertEqual(lines[3], "Dip") }
    }
}

// MARK: - Shared fixture (the two AgentWorkoutCopyWords*Tests files)

/// Pure plans for the copy card's words: rows built with the memberwise initializers and random UUIDs; loads typed in
/// lbs and stored in kg (`UnitConversion.fromDisplay`). The source's stored day is 2026-12-21; `today` is 2026-12-27
/// 12:00 in the device's calendar and zone.
@MainActor
enum AgentWorkoutCopyWordsFixture {

    static let incline = "bench_press|angle=incline|equipment=barbell"
    static let flat = "bench_press|angle=flat|equipment=barbell"
    static let dip = "dip"
    static let pullUpWideOverhand = "pull_up|grip_direction=overhand|grip_width=wide"

    static let sourceDay = WorkoutDay(year: 2026, month: 12, day: 21)
    /// 2026-12-27 12:00 in the device's current calendar and zone.
    static let today = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 12))
        ?? Date(timeIntervalSince1970: 0)
    /// The source day's date line, as SessionFormatting gives it for `today`.
    static var sourceDateLine: String { SessionFormatting.dateLabel(for: sourceDay, now: today) }
    /// Today's date line.
    static var todayDateLine: String { SessionFormatting.dateLabel(today, now: today) }

    /// `lbs` pounds in kilograms (signed for an assisted load).
    static func kg(_ lbs: Double) -> Double { UnitConversion.fromDisplay(lbs, unit: "lbs") }

    static func values(_ mode: String, _ kg: Double?, reps: Int, rir: Int?, kind: String = "working",
                       stack: Int? = nil, band: String? = nil) -> AgentWorkoutCopySetValues {
        AgentWorkoutCopySetValues(loadMode: mode, externalLoadKg: kg, stackPosition: stack, bandLabel: band,
                                  reps: reps, rir: rir, setKind: kind)
    }

    /// An external (barbell) set of `lbs` pounds.
    static func external(_ lbs: Double, reps: Int, rir: Int?, kind: String = "working") -> AgentWorkoutCopySetValues {
        values("external", kg(lbs), reps: reps, rir: rir, kind: kind)
    }

    /// A bodyweight set (0 kg).
    static func bw(reps: Int, rir: Int? = nil) -> AgentWorkoutCopySetValues {
        values("bodyweight", 0, reps: reps, rir: rir)
    }

    /// A bodyweight-plus set with `lbs` pounds added.
    static func added(_ lbs: Double, reps: Int, rir: Int? = nil) -> AgentWorkoutCopySetValues {
        values("added", kg(lbs), reps: reps, rir: rir)
    }

    static func row(_ exerciseID: String, _ key: String, position: Int, _ values: AgentWorkoutCopySetValues,
                    old: AgentWorkoutCopySetValues?, state: AgentWorkoutCopyRow.State) -> AgentWorkoutCopyRow {
        AgentWorkoutCopyRow(sourceSetID: UUID(), exerciseID: exerciseID, variationKey: key, position: position,
                            values: values, old: old, state: state)
    }

    static func copied(_ exerciseID: String, _ key: String, position: Int,
                       _ values: AgentWorkoutCopySetValues) -> AgentWorkoutCopyRow {
        row(exerciseID, key, position: position, values, old: nil, state: .copied)
    }

    static func changed(_ exerciseID: String, _ key: String, position: Int, old: AgentWorkoutCopySetValues,
                        new: AgentWorkoutCopySetValues) -> AgentWorkoutCopyRow {
        row(exerciseID, key, position: position, new, old: old, state: .changed)
    }

    static func leftOut(_ exerciseID: String, _ key: String, position: Int,
                        _ values: AgentWorkoutCopySetValues) -> AgentWorkoutCopyRow {
        row(exerciseID, key, position: position, values, old: nil, state: .leftOut)
    }

    static func notCopied(_ reason: AgentWorkoutCopyRow.NotCopiedReason, _ exerciseID: String, _ key: String,
                          position: Int, _ values: AgentWorkoutCopySetValues) -> AgentWorkoutCopyRow {
        row(exerciseID, key, position: position, values, old: nil, state: .notCopied(reason))
    }

    /// A plan of `rows` from the source day; 65 minutes and no note unless given.
    static func plan(_ rows: [AgentWorkoutCopyRow], minutes: Int = 65, note: String? = nil) -> AgentWorkoutCopyPlan {
        AgentWorkoutCopyPlan(sourceSessionID: UUID(), sourceDay: sourceDay, rows: rows, durationMinutes: minutes,
                             note: note)
    }

    /// The plan of section 3's example: incline bench 135 × 8 warmup, 155 × 8 RIR 2, 155 × 7 RIR 2 → RIR 0; dip
    /// BW × 10, +45 × 5, +45 × 4 left out; 65 minutes; note "Shoulder a bit tight.".
    static func sectionThreePlan() -> AgentWorkoutCopyPlan {
        plan([
            copied("bench_press", incline, position: 1, external(135, reps: 8, rir: nil, kind: "warmup")),
            copied("bench_press", incline, position: 2, external(155, reps: 8, rir: 2)),
            changed("bench_press", incline, position: 3, old: external(155, reps: 7, rir: 2),
                    new: external(155, reps: 7, rir: 0)),
            copied("dip", dip, position: 1, bw(reps: 10)),
            copied("dip", dip, position: 2, added(45, reps: 5)),
            leftOut("dip", dip, position: 3, added(45, reps: 4)),
        ], minutes: 65, note: "Shoulder a bit tight.")
    }

    /// Variations that alternate in plan order — incline, dip, incline, flat, dip (positions 1, 1, 2, 1, 2); no note.
    static func alternatingPlan() -> AgentWorkoutCopyPlan {
        plan([
            copied("bench_press", incline, position: 1, external(135, reps: 8, rir: nil)),
            copied("dip", dip, position: 1, bw(reps: 10)),
            copied("bench_press", incline, position: 2, external(155, reps: 8, rir: 2)),
            copied("bench_press", flat, position: 1, external(185, reps: 5, rir: nil)),
            copied("dip", dip, position: 2, added(45, reps: 5)),
        ])
    }

    /// A text's lines, empty ones kept.
    static func lines(_ text: String) -> [String] { text.components(separatedBy: "\n") }

    /// The block section of a card WITHOUT a note and without "Not copied" lines: from the fourth line up to the
    /// empty line before "No note.".
    static func blockSection(_ lines: [String]) -> [String] {
        guard lines.count >= 5 else { return [] }
        return Array(lines[3..<(lines.count - 2)])
    }
}
