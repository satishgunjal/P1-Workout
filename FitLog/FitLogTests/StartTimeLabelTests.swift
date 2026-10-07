import XCTest
import SwiftData
@testable import FitLog

/// Follow-up (bh), 2026-10-06 — a workout's start time reads in a readable, LOCAL form: the time of day when the start
/// was today ("6:42 PM"), and `dateLabel` plus the time for an earlier day ("Mon · Mar 9 · 6:42 PM"), in the device's
/// time zone and 12/24-hour setting (`SessionFormatting.startTimeLabel`). It is used by the "already active" card —
/// shown to the user and returned to the model — and by the "Started:" line of Coach's active-workout block, which
/// Coach can repeat. It replaces a raw ISO 8601 instant in UTC, which was also the wrong hour for the user.
///
/// A FIXED clock, time zone (America/New_York) and locale throughout, so every result is deterministic. The system
/// short time style puts a narrow no-break space (U+202F) before AM/PM on current systems; `plain` normalises it so
/// the exact text can be compared. Every test is CODE-level; the PLANT line names the change that turns it red.
@MainActor
final class StartTimeLabelTests: XCTestCase {

    private let newYork = TimeZone(identifier: "America/New_York")!
    private let us = Locale(identifier: "en_US")      // 12-hour
    private let uk = Locale(identifier: "en_GB")      // 24-hour

    /// A moment in New York local time (2026-03-09 is a Monday; US daylight time began on Mar 8).
    private func ny(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var c = DateComponents(); c.year = 2026; c.month = 3; c.day = day; c.hour = hour; c.minute = minute
        var cal = Calendar(identifier: .gregorian); cal.timeZone = newYork
        return cal.date(from: c)!
    }
    /// Regular spaces for the system's no-break spaces, so exact text compares across OS versions.
    private func plain(_ s: String) -> String {
        s.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
    }
    private func label(_ start: Date, now: Date, _ locale: Locale? = nil) -> String {
        plain(SessionFormatting.startTimeLabel(start, now: now, timeZone: newYork, locale: locale ?? us))
    }

    // MARK: - The helper

    /// A start earlier TODAY → the time of day only, in LOCAL time. PLANT (P2): format in UTC → RED ("10:42 PM");
    /// PLANT (P4): decide "today" from the real clock → RED (the date appears).
    func testStartEarlierToday_showsTheTimeOfDayOnly() {
        XCTAssertEqual(label(ny(10, 18, 42), now: ny(10, 20, 0)), "6:42 PM")
    }

    /// A start on an EARLIER day → the date (dateLabel's style) plus the time. PLANT (P3): always the time only → RED.
    func testStartOnAnEarlierDay_showsTheDateAndTheTime() {
        XCTAssertEqual(label(ny(9, 18, 42), now: ny(10, 20, 0)), "Mon · Mar 9 · 6:42 PM")
        XCTAssertEqual(label(ny(2, 7, 5), now: ny(10, 20, 0)), "Mon · Mar 2 · 7:05 AM")
    }

    /// Just before midnight: read just before, it is still today (time only); read just after, it is yesterday (the
    /// date is shown). "Today" comes from the injected clock, in the local time zone. PLANT (P4): use the real clock →
    /// RED (the first read shows a date).
    func testStartJustBeforeMidnight_readJustBefore_isToday_readJustAfter_showsTheDate() {
        let start = ny(9, 23, 50)
        XCTAssertEqual(label(start, now: ny(9, 23, 55)), "11:50 PM", "still the same local day")
        XCTAssertEqual(label(start, now: ny(10, 0, 10)), "Mon · Mar 9 · 11:50 PM", "after midnight the date is shown")
    }

    /// The 12- and 24-hour settings each produce their own form (the system's short time style follows the setting).
    func testTwelveAndTwentyFourHourSettings_eachProduceTheirForm() {
        XCTAssertEqual(label(ny(10, 18, 42), now: ny(10, 20, 0), us), "6:42 PM", "12-hour")
        XCTAssertEqual(label(ny(10, 18, 42), now: ny(10, 20, 0), uk), "18:42", "24-hour")
        XCTAssertEqual(label(ny(9, 18, 42), now: ny(10, 20, 0), uk), "Mon · Mar 9 · 18:42", "24-hour, earlier day")
    }

    // MARK: - The "already active" card (PLANT P1: format with ISO8601Format() again → RED)

    func testAlreadyActiveCard_exactText_today_andEarlierDay() {
        let today = WorkoutSession(startedAt: ny(10, 18, 42), dayKey: "2026-03-10")
        XCTAssertEqual(plain(ConfirmedAgentWrite.alreadyActiveMessage(today, now: ny(10, 20, 0), timeZone: newYork, locale: us)),
                       "A workout is already active (started 6:42 PM).")
        let yesterday = WorkoutSession(startedAt: ny(9, 18, 42), dayKey: "2026-03-09")
        XCTAssertEqual(plain(ConfirmedAgentWrite.alreadyActiveMessage(yesterday, now: ny(10, 20, 0), timeZone: newYork, locale: us)),
                       "A workout is already active (started Mon · Mar 9 · 6:42 PM).")
    }

    /// Both places the card appears — the propose-time rejected card (and the tool result Coach reads) and the
    /// confirm-time refusal — carry the same readable text, never an ISO instant.
    func testAlreadyActive_proposeAndConfirm_bothUseTheReadableText() async throws {
        let schema = Schema(fitLogModels)
        let ctx = ModelContext(try ModelContainer(for: schema, configurations: [
            ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)]))
        let active = WorkoutSession(dayKey: "2026-03-10"); ctx.insert(active); try ctx.save()
        let expected = ConfirmedAgentWrite.alreadyActiveMessage(active)
        XCTAssertFalse(expected.contains("T") && expected.contains("Z"), "not an ISO instant — got \(expected)")
        let sink = WriteProposalSink()
        let raw = try await WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))
            .execute(name: "start_session", argumentsJSON: "{}")
        XCTAssertTrue(raw.contains(expected), "the tool result carries the card text — got \(raw)")
        XCTAssertEqual(sink.proposals.first?.state, .rejected(expected), "the propose-time card")
        XCTAssertEqual(try ConfirmedAgentWrite.confirmStartSession(context: ctx, executor: WriteCommandExecutor(context: ctx)),
                       .alreadyActive(expected), "the confirm-time refusal")
    }

    // MARK: - Coach's active-workout block

    /// The block's "Started:" line uses the SAME helper, so Coach can only ever repeat a readable local time.
    func testActiveWorkoutBlock_startedLine_usesTheSameHelper() {
        func ctx(_ start: Date) -> ActiveSessionContext {
            ActiveSessionContext(sessionID: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!, startedAt: start, entries: [])
        }
        let now = ny(10, 20, 0)
        let today = plain(ActiveSessionContext.block(for: ctx(ny(10, 18, 42)), now: now, timeZone: newYork, locale: us))
        XCTAssertTrue(today.contains("\nStarted: 6:42 PM\n"), today)
        let earlier = plain(ActiveSessionContext.block(for: ctx(ny(9, 18, 42)), now: now, timeZone: newYork, locale: us))
        XCTAssertTrue(earlier.contains("\nStarted: Mon · Mar 9 · 6:42 PM\n"), earlier)
        XCTAssertEqual(earlier.components(separatedBy: "\n").first { $0.hasPrefix("Started: ") },
                       "Started: " + label(ny(9, 18, 42), now: now), "the block line is the helper's output")
    }
}
