import XCTest
@testable import FitLog

/// Feature "trust-fixes", slice 2 — THE HELD MESSAGES (P6, P8, P9; docs/features/settings-export.md SE1). Each test uses an
/// `ErrorReporter` of its own, never the shared one.
@MainActor
final class FailureMessageReporterTests: XCTestCase {

    private let setText = "Couldn't save the set — please try again"
    private let noteText = "Couldn't save the note — please try again"
    private let routineText = "Couldn't save the routine — please try again"

    // MARK: - P6 — a message stays

    /// P6 — held after later reports of other texts and after more than the old toast's 3 seconds. PLANT: a text removed
    /// after a time, or replaced by the next one → RED.
    func testReportedText_staysHeld_afterOtherReports_andAfterAWait() async throws {
        let reporter = ErrorReporter()
        reporter.report(setText)
        XCTAssertEqual(reporter.messages, [setText])

        reporter.report(noteText)
        reporter.report(routineText)
        XCTAssertEqual(reporter.messages, [setText, noteText, routineText], "oldest first")

        try await Task.sleep(for: .seconds(3.5))
        XCTAssertEqual(reporter.messages, [setText, noteText, routineText], "time removes nothing")
    }

    /// P6 — a tap, a success of its kind and `clear()` each remove it; none of them changes `token`.
    func testClose_succeeded_andClear_eachRemoveTheText() {
        let reporter = ErrorReporter()

        reporter.report(setText)
        reporter.close(setText)
        XCTAssertEqual(reporter.messages, [], "close removes it")
        XCTAssertNil(reporter.message)

        reporter.report(setText)
        reporter.succeeded(setText)
        XCTAssertEqual(reporter.messages, [], "succeeded removes it")
        XCTAssertNil(reporter.message)

        reporter.report(setText)
        reporter.report(noteText)
        reporter.clear()
        XCTAssertEqual(reporter.messages, [], "clear removes every message")
        XCTAssertNil(reporter.message)

        XCTAssertEqual(reporter.token, 4, "only the four reports counted")
    }

    /// P7's unit half — `close` removes that one only.
    func testClose_removesOnlyThatText() {
        let reporter = ErrorReporter()
        [setText, noteText, routineText].forEach { reporter.report($0) }

        reporter.close(setText)
        XCTAssertEqual(reporter.messages, [noteText, routineText])

        reporter.close(setText)   // no longer held
        XCTAssertEqual(reporter.messages, [noteText, routineText])
        XCTAssertEqual(reporter.token, 3)
    }

    // MARK: - P8 — a success removes its own text only

    /// P8 — PLANT: a success that removes every message, or none → RED.
    func testSucceeded_removesOnlyItsText_keepsTheOrder_andLeavesTheToken() {
        let reporter = ErrorReporter()
        [setText, noteText, routineText].forEach { reporter.report($0) }
        let token = reporter.token

        reporter.succeeded(noteText)
        XCTAssertEqual(reporter.messages, [setText, routineText], "the others stay, in order")
        XCTAssertEqual(reporter.token, token)

        reporter.succeeded("Couldn't delete the workout — please try again")
        XCTAssertEqual(reporter.messages, [setText, routineText], "a text that is not held changes nothing")
        XCTAssertEqual(reporter.message, routineText)
        XCTAssertEqual(reporter.token, token)
    }

    // MARK: - P9 — no double

    /// P9 — PLANT: the same text held twice, or a repeat that doesn't count → RED.
    func testSameTextTwice_isHeldOnce_andTokenWentUpByTwo() {
        let reporter = ErrorReporter()
        let token = reporter.token
        reporter.report(setText)
        reporter.report(setText)
        XCTAssertEqual(reporter.messages, [setText])
        XCTAssertEqual(reporter.token, token + 2)
    }

    // MARK: - `message`

    func testMessage_isTheMostRecentlyReportedStillHeld() {
        let reporter = ErrorReporter()
        XCTAssertNil(reporter.message, "nil when none is held")

        reporter.report(setText)
        XCTAssertEqual(reporter.message, setText)
        reporter.report(noteText)
        XCTAssertEqual(reporter.message, noteText)

        reporter.report(setText)
        XCTAssertEqual(reporter.message, setText, "reported again, it is the most recent")
        XCTAssertEqual(reporter.messages, [setText, noteText], "but it keeps its first place")

        reporter.close(setText)
        XCTAssertEqual(reporter.message, noteText, "closing the newest gives the one reported before it")
        reporter.close(noteText)
        XCTAssertNil(reporter.message)
    }
}
