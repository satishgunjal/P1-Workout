import XCTest
import SwiftData
@testable import FitLog

#if DEBUG && targetEnvironment(simulator)
/// P7 — which reading `get_readiness` uses (decisions 13 and 14) of the feature "coach-health-readiness" (agent-layer
/// "Health tools").
///
/// A fake readiness source logs, in order, every read of each property and every refresh; its refresh swaps in a second
/// set of values (the orange fixture in memory → the green fixture after it, with a new `lastRefreshed`). The clock and
/// calendar (Gregorian, UTC) and the display locale (en_US) are injected; both consents are granted.
@MainActor
final class AgentHealthReadingTests: XCTestCase {

    private typealias Values = (signals: [SignalDisplayState], deviations: [SignalDeviation], strain: ReadinessStrain,
                                trends: ReadinessTrends)

    /// Logs every read and every refresh. `refresh()` swaps in `afterRefresh` (when given) and its time; with
    /// `stillRunning`, a refresh was already running: `refresh()` returns at once, changing nothing.
    @MainActor private final class LoggingReadiness: AgentHealthReadinessSource {
        private(set) var log: [String] = []
        var state: ReadinessAccessState
        var values: Values
        var refreshedAt: Date?
        var running = false
        var afterRefresh: (values: Values, at: Date, state: ReadinessAccessState)?

        init(state: ReadinessAccessState, values: Values, refreshedAt: Date?) {
            self.state = state
            self.values = values
            self.refreshedAt = refreshedAt
        }

        var accessState: ReadinessAccessState { log.append("accessState"); return state }
        var signals: [SignalDisplayState] { log.append("signals"); return values.signals }
        var deviations: [SignalDeviation] { log.append("deviations"); return values.deviations }
        var strain: ReadinessStrain { log.append("strain"); return values.strain }
        var trends: ReadinessTrends { log.append("trends"); return values.trends }
        var lastRefreshed: Date? { log.append("lastRefreshed"); return refreshedAt }
        var isRefreshing: Bool { log.append("isRefreshing"); return running }

        func refresh() async {
            log.append("refresh")
            guard !running, let after = afterRefresh else { return }
            complete(after)
        }

        /// What a completed refresh leaves: the new values, their time, the new state.
        func complete(_ after: (values: Values, at: Date, state: ReadinessAccessState)) {
            values = after.values
            refreshedAt = after.at
            state = after.state
        }

        var refreshes: Int { log.filter { $0 == "refresh" }.count }
    }

    private let enUS = Locale(identifier: "en_US")
    private let figureReads: Set<String> = ["signals", "deviations", "strain", "trends"]
    private let notConnected = "Apple Health isn't connected in Priority One Workout. Connect it from the Readiness card on Today."

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    // MARK: - Harness

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// A fixture variant's values on the clock's day.
    private func values(_ variant: UITestSeed.ReadinessFixtureVariant, on day: Date) -> Values {
        let fixture = UITestSeed.readinessFixture(asOf: day, calendar: calendar, variant: variant)
        return (fixture.signals, fixture.deviations, fixture.strain, fixture.trends)
    }

    /// `get_readiness` at `clock`, decoded.
    private func readiness(_ source: LoggingReadiness, clock: Date) async throws -> [String: Any] {
        let seam = AgentHealthSeam(readiness: source, now: { clock }, calendar: calendar, locale: enUS)
        let consent = InMemoryAgentConsentStore()
        consent.setDecision(granted: true, scope: .workout)
        consent.setDecision(granted: true, scope: .health)
        let executor = AgentHealthToolExecutor(consent: consent, seam: seam, context: try makeContext())
        let result = try await executor.execute(name: "get_readiness", argumentsJSON: "{}")
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(result.utf8)) as? [String: Any], result)
    }

    private func readAt(_ date: Date) -> String? {
        ReadinessFormat.readAt(date, locale: enUS, timeZone: calendar.timeZone)
    }

    /// "refresh" appears exactly once, before the first read of any figure.
    private func assertRefreshedOnceBeforeAnyFigure(_ log: [String], file: StaticString = #filePath,
                                                    line: UInt = #line) {
        XCTAssertEqual(log.filter { $0 == "refresh" }.count, 1, "exactly one refresh: \(log)", file: file, line: line)
        let refresh = log.firstIndex(of: "refresh")
        let firstFigure = log.firstIndex { figureReads.contains($0) }
        XCTAssertNotNil(firstFigure, "a figure was read: \(log)", file: file, line: line)
        if let refresh, let firstFigure {
            XCTAssertLessThan(refresh, firstFigure, "the refresh came before any figure: \(log)", file: file, line: line)
        }
    }

    /// Exactly `status` "unavailable" and `message`, no figure.
    private func assertUnavailable(_ object: [String: Any], _ message: String, file: StaticString = #filePath,
                                   line: UInt = #line) {
        XCTAssertEqual(object["status"] as? String, "unavailable", file: file, line: line)
        XCTAssertEqual(object["message"] as? String, message, file: file, line: line)
        XCTAssertEqual(Set(object.keys), ["status", "message"], "no figure", file: file, line: line)
    }

    // MARK: - P7: which reading

    /// P7: a reading from earlier today is used from memory at once — no refresh, no look at a running refresh.
    func testReadingFromToday_usesMemory_noRefresh() async throws {
        let clock = at(14, 9, 30)
        let source = LoggingReadiness(state: .connected, values: values(.orange, on: clock), refreshedAt: at(14, 7, 15))
        source.afterRefresh = (values: values(.green, on: clock), at: at(14, 9, 30), state: .connected)

        let object = try await readiness(source, clock: clock)

        XCTAssertEqual(object["status"] as? String, "data")
        XCTAssertEqual(object["headline"] as? String, "Take it easier", "the values in memory")
        XCTAssertEqual(object["readAt"] as? String, "Read at 7:15\u{202F}AM")
        XCTAssertEqual(object["readAt"] as? String, readAt(at(14, 7, 15)))
        XCTAssertFalse(source.log.contains("refresh"), "no refresh: \(source.log)")
        XCTAssertFalse(source.log.contains("isRefreshing"), "no wait for a refresh: \(source.log)")
    }

    /// P7: yesterday's reading (23:50), the clock today at 06:10 → one refresh before any figure is read, and the
    /// refreshed values and their time.
    func testReadingFromYesterday_refreshesOnceFirst_usesTheRefreshedValues() async throws {
        let clock = at(14, 6, 10)
        let source = LoggingReadiness(state: .connected, values: values(.orange, on: at(13, 9, 0)),
                                      refreshedAt: at(13, 23, 50))
        source.afterRefresh = (values: values(.green, on: clock), at: clock, state: .connected)

        let object = try await readiness(source, clock: clock)

        assertRefreshedOnceBeforeAnyFigure(source.log)
        XCTAssertEqual(object["status"] as? String, "data")
        XCTAssertEqual(object["headline"] as? String, "Ready to train", "the refreshed values, never yesterday's")
        XCTAssertEqual(object["readAt"] as? String, "Read at 6:10\u{202F}AM")
        XCTAssertEqual(object["readAt"] as? String, readAt(clock))
    }

    /// P7: no reading yet → the same: one refresh first, then the refreshed values.
    func testNoReadingYet_refreshesOnceFirst_usesTheRefreshedValues() async throws {
        let clock = at(14, 6, 10)
        let source = LoggingReadiness(state: .loading, values: values(.orange, on: at(13, 9, 0)), refreshedAt: nil)
        source.afterRefresh = (values: values(.green, on: clock), at: clock, state: .connected)

        let object = try await readiness(source, clock: clock)

        assertRefreshedOnceBeforeAnyFigure(source.log)
        XCTAssertEqual(object["headline"] as? String, "Ready to train")
        XCTAssertEqual(object["readAt"] as? String, readAt(clock))
    }

    /// P7: not connected, access off and unavailable → `unavailable` with that state's sentence, no figure.
    func testAccessStates_giveTheirSentence_noFigure() async throws {
        let clock = at(14, 9, 30)
        let cases: [(ReadinessAccessState, String)] = [
            (.notConnected, notConnected),
            (.accessOff, "Health access is off. Turn it on in Settings > Privacy & Security > Health > P1 Workout."),
            (.unavailable, "Apple Health isn't available on this device.")
        ]
        for (state, sentence) in cases {
            let source = LoggingReadiness(state: state, values: values(.orange, on: clock), refreshedAt: at(14, 7, 15))
            let object = try await readiness(source, clock: clock)
            assertUnavailable(object, sentence)
            XCTAssertFalse(source.log.contains { figureReads.contains($0) }, "\(state): no figure read: \(source.log)")
        }
        XCTAssertEqual(HealthCopy.accessOffGuidance,
                       "Health access is off. Turn it on in Settings > Privacy & Security > Health > P1 Workout.")
    }

    /// P7: still loading after the awaited refresh → the not-connected sentence.
    func testStillLoadingAfterTheRefresh_saysNotConnected() async throws {
        let clock = at(14, 6, 10)
        let source = LoggingReadiness(state: .loading, values: values(.orange, on: clock), refreshedAt: nil)

        let object = try await readiness(source, clock: clock)

        assertUnavailable(object, notConnected)
        XCTAssertEqual(source.refreshes, 1, "the refresh was awaited once")
    }

    /// P7: a stale reading while a refresh is already running — `refresh()` returns at once — waits for that refresh
    /// to end and answers with what it left.
    func testStaleReadingWhileARefreshRuns_waitsForItsEnd() async throws {
        let clock = at(14, 6, 10)
        let source = LoggingReadiness(state: .connected, values: values(.orange, on: at(13, 9, 0)),
                                      refreshedAt: at(13, 23, 50))
        source.running = true
        let fresh = (values: values(.green, on: clock), at: clock, state: ReadinessAccessState.connected)
        let finisher = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            source.complete(fresh)
            source.running = false
        }

        let object = try await readiness(source, clock: clock)
        await finisher.value

        XCTAssertEqual(object["headline"] as? String, "Ready to train", "the running refresh's values")
        XCTAssertEqual(object["readAt"] as? String, readAt(clock))
        XCTAssertEqual(source.refreshes, 1)
        let lastWait = try XCTUnwrap(source.log.lastIndex(of: "isRefreshing"), "the running refresh was waited for")
        let firstFigure = try XCTUnwrap(source.log.firstIndex { figureReads.contains($0) })
        XCTAssertLessThan(lastWait, firstFigure, "no figure before the refresh ended: \(source.log)")
    }
}
#endif
