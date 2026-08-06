import XCTest
@testable import FitLog

/// App-wide passive error surface (`ErrorReporter`). The toast rendering is device-visible; only the
/// pure state transitions the toast host observes are unit-tested here (same approach as AppRouter).
@MainActor
final class ErrorReporterTests: XCTestCase {

    /// A fresh instance per test (the shared singleton persists process-wide). `init` is private, so
    /// exercise the shared one but capture its baseline token to stay order-independent.
    func testReport_setsMessageAndBumpsToken() {
        let r = ErrorReporter.shared
        let base = r.token
        r.report("Couldn't save — please try again")
        XCTAssertEqual(r.message, "Couldn't save — please try again")
        XCTAssertEqual(r.token, base + 1, "each report bumps the trigger token")
    }

    func testReport_repeatedIdenticalMessage_stillReTriggers() {
        let r = ErrorReporter.shared
        r.report("Couldn't save — please try again")
        let afterFirst = r.token
        r.report("Couldn't save — please try again")   // identical text
        XCTAssertEqual(r.token, afterFirst + 1,
                       "a repeated identical message must still bump the token so the toast re-shows")
        XCTAssertEqual(r.message, "Couldn't save — please try again")
    }

    func testClear_resetsMessage_withoutBumpingToken() {
        let r = ErrorReporter.shared
        r.report("Couldn't save — please try again")
        let afterReport = r.token
        r.clear()
        XCTAssertNil(r.message, "clear removes the current message")
        XCTAssertEqual(r.token, afterReport, "clear does not bump the trigger token")
    }
}
