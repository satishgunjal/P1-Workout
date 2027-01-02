import XCTest
import SwiftData
@testable import FitLog

/// The shared step (`ReadinessRefresh.run(_:source:trainingLoad:store:calendar:)`) for a request served from memory: one
/// of Today's records a finished reading not recorded yet, once and with no Health read (P18); a last read that left
/// Health access off serves nothing (P19). Invented figures (`UITestSeed.readinessFixture`), fixed dates and a fixed
/// calendar (New York), a fake source with its own clock, the real store in memory; no HealthKit.
///
/// PLANTS: a served request that returns with no record, as before → `testTodayAppears_servedByTheDetailsRead_…` and
/// `testTodayForeground_…` RED; the mark kept on the refresh time instead of the finished read → `testTodayForeground_…`
/// RED (both reads carry 08:00 there); no mark, or none after a refresh → `testARecordedReading_isNotWrittenAgain` RED;
/// the detail screen's served request writing → `testServedDetail_writesNothing` RED; a write while a read runs →
/// `testServedByARunningRead_writesNothing` RED; the access-off rule dropped from `ReadinessFreshness.answer` →
/// `testAccessOff_aPassiveRequestAlwaysReads` and `testAccessTurnedOn_…` RED.
@MainActor
final class SpeedReadinessServedRecordTests: XCTestCase {

    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }()

    /// A moment in May 2026, in New York.
    private func may(_ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 5, day: day, hour: hour, minute: minute, second: second))!
    }

    // MARK: - The fake source

    /// A readiness source with its own clock. A read takes two seconds of it and gives `variant`'s figures, or none at
    /// all while `isAccessOff`.
    @MainActor
    private final class FakeSource: ReadinessRefreshSource {
        var now: Date
        var variant: UITestSeed.ReadinessFixtureVariant
        var isAccessOff = false
        /// The refresh time every read reports; nil → the read's own clock, as a real read does.
        var fixedRefreshTime: Date?
        /// The clock of a read still running; nil when none runs.
        var runningClock: Date?
        private(set) var refreshes = 0
        private let calendar: Calendar

        let isHealthDataAvailable = true
        let hasRequestedAuthorization = true
        var isRefreshing: Bool { runningClock != nil }
        private(set) var lastFinishedRead: ReadinessFreshness.FinishedRead?
        var lastRecordedRead: ReadinessFreshness.FinishedRead?
        private(set) var cardInputs = ReadinessCardInputs(signals: [], deviations: [], strain: .none, trends: .none,
                                                          accessState: .loading, lastRefreshed: nil)

        init(now: Date, variant: UITestSeed.ReadinessFixtureVariant, calendar: Calendar) {
            self.now = now
            self.variant = variant
            self.calendar = calendar
        }

        func freshnessAnswer(isPassive: Bool) -> ReadinessFreshness.Answer {
            ReadinessFreshness.answer(
                isPassive: isPassive, runningClock: runningClock, lastFinished: lastFinishedRead,
                leftCardWaiting: ReadinessFreshness.leavesCardWaiting(cardInputs.signals, asOf: now, calendar: calendar),
                leftAccessOff: cardInputs.accessState == .accessOff, now: now, calendar: calendar)
        }

        func refresh() async {
            refreshes += 1
            let clock = now
            let figures = isAccessOff
                ? UITestSeed.readinessNeverRead(asOf: clock, calendar: calendar)
                : UITestSeed.readinessFixture(asOf: clock, calendar: calendar, variant: variant)
            cardInputs = ReadinessCardInputs(signals: figures.signals, deviations: figures.deviations,
                                             strain: figures.strain, trends: figures.trends,
                                             accessState: isAccessOff ? .accessOff : .connected,
                                             lastRefreshed: fixedRefreshTime ?? clock)
            now = clock.addingTimeInterval(2)
            lastFinishedRead = ReadinessFreshness.FinishedRead(clock: clock, finished: now)
        }

        func aMinuteLater() { now = now.addingTimeInterval(60) }
    }

    // MARK: - The store

    private func makeContainer() throws -> ModelContainer {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [config])
    }

    /// One stored record, as the tests compare it: its codes as stored.
    private struct Stored: Equatable {
        let dayKey: String
        let outcomeCode: String
        var verdictCode: String?
        let recordedAt: Date
    }

    private func stored(in container: ModelContainer) throws -> [Stored] {
        let context = ModelContext(container)
        return try context.fetch(FetchDescriptor<ReadinessDay>()).map { record in
            Stored(dayKey: record.dayKey, outcomeCode: record.outcomeCode, verdictCode: record.verdictCode,
                   recordedAt: record.recordedAt)
        }
    }

    /// What a stored record shows, read back as the strip reads it (no record here is a learning day).
    private func outcome(_ record: Stored) -> ReadinessOutcome? {
        ReadinessRecordCoding.outcome(outcomeCode: record.outcomeCode, verdictCode: record.verdictCode,
                                      learningNights: nil)
    }

    private func deleteRecords(in container: ModelContainer) throws {
        let context = ModelContext(container)
        for record in try context.fetch(FetchDescriptor<ReadinessDay>()) { context.delete(record) }
        try context.save()
    }

    /// One request through the step.
    private func request(_ trigger: ReadinessRefreshTrigger, _ source: FakeSource,
                         _ container: ModelContainer) async -> ReadinessHistoryStore.Outcome? {
        await ReadinessRefresh.run(trigger, source: source, trainingLoad: nil,
                                   store: ReadinessHistoryStore(container: container), calendar: calendar)
    }

    // MARK: - P18: a served request of Today's records a reading not recorded yet

    /// The whole case: Today reads and records "waiting"; a minute later the detail screen's read finds the night and
    /// writes nothing; a minute later `trigger` is served, and records the verdict. Every read reports `refreshTime` as
    /// its refresh time (nil → its own clock). Returns the source and the store after it.
    private func detailFindsTheNight_thenServed(
        _ trigger: ReadinessRefreshTrigger, refreshTime: Date?
    ) async throws -> (source: FakeSource, container: ModelContainer) {
        let container = try makeContainer()
        let source = FakeSource(now: may(12, 7, 0), variant: .waiting, calendar: calendar)
        source.fixedRefreshTime = refreshTime

        let first = await request(.todayAppears, source, container)
        XCTAssertEqual(first, .written)
        XCTAssertEqual(source.refreshes, 1)
        let waiting = [Stored(dayKey: "2026-05-12", outcomeCode: "waiting", recordedAt: refreshTime ?? may(12, 7, 0))]
        XCTAssertEqual(try stored(in: container), waiting, "Today recorded the card waiting")

        source.aMinuteLater()
        source.variant = .green
        let detailClock = source.now
        let detail = await request(.detailAppears, source, container)
        XCTAssertNil(detail, "the detail screen's request on appearing writes nothing")
        XCTAssertEqual(source.refreshes, 2, "the waiting card is never served: the detail screen read")
        XCTAssertEqual(try stored(in: container), waiting, "the day still reads waiting")

        source.aMinuteLater()
        let served = await request(trigger, source, container)
        XCTAssertEqual(served, .written, "\(trigger)")
        XCTAssertEqual(source.refreshes, 2, "\(trigger) was served: no new Health read")
        let records = try stored(in: container)
        XCTAssertEqual(records, [Stored(dayKey: "2026-05-12", outcomeCode: "verdict", verdictCode: "readyToTrain",
                                        recordedAt: refreshTime ?? detailClock)],
                       "one record, with the verdict now on the card, as of the detail screen's reading")
        XCTAssertEqual(records.first.flatMap { outcome($0) }, .verdict(.readyToTrain))
        return (source, container)
    }

    func testTodayAppears_servedByTheDetailsRead_recordsItsVerdict_once() async throws {
        let (source, container) = try await detailFindsTheNight_thenServed(.todayAppears, refreshTime: nil)

        // The next day's strip reads that day from its record.
        let records = try stored(in: container)
        let cells = ReadinessHistoryStrip.cells(today: may(13, 7, 0), todayOutcome: nil,
                                                records: records.map { (dayKey: $0.dayKey, outcome: outcome($0)) },
                                                calendar: calendar)
        let day = calendar.startOfDay(for: may(12, 7, 0))
        let yesterday = try XCTUnwrap(cells.first { $0.day == day })
        XCTAssertEqual(yesterday.outcome, .verdict(.readyToTrain), "the day no longer shows waiting")

        // A third request, still inside five minutes: the reading is recorded already.
        try deleteRecords(in: container)
        source.aMinuteLater()
        let third = await request(.todayAppears, source, container)
        XCTAssertNil(third)
        XCTAssertEqual(source.refreshes, 2, "served")
        XCTAssertEqual(try stored(in: container), [], "the store was not touched")
    }

    /// The same for Today returning to the foreground — here with every read reporting 08:00, as the UI-test fixture's
    /// do: which reading was recorded is told by the read, never by its refresh time.
    func testTodayForeground_servedByTheDetailsRead_recordsItsVerdict() async throws {
        _ = try await detailFindsTheNight_thenServed(.todayForeground, refreshTime: may(12, 8, 0))
    }

    /// Every refresh that writes — Today's own and the user-started ones — marks its read, so the served request after it
    /// writes nothing: a record deleted in between stays deleted.
    func testARecordedReading_isNotWrittenAgain() async throws {
        for trigger in ReadinessRefreshTrigger.allCases where trigger.writesRecord {
            let container = try makeContainer()
            let source = FakeSource(now: may(12, 7, 0), variant: .green, calendar: calendar)
            let first = await request(trigger, source, container)
            XCTAssertEqual(first, .written, "\(trigger)")
            XCTAssertEqual(try stored(in: container).count, 1, "\(trigger)")

            try deleteRecords(in: container)
            source.aMinuteLater()
            let served = await request(.todayAppears, source, container)
            XCTAssertNil(served, "after \(trigger)")
            XCTAssertEqual(source.refreshes, 1, "after \(trigger): served")
            XCTAssertEqual(try stored(in: container), [], "after \(trigger): the store was not touched")
        }
    }

    /// The detail screen's request never writes, served or not; the same reading is then recorded by Today's.
    func testServedDetail_writesNothing() async throws {
        let container = try makeContainer()
        let source = FakeSource(now: may(12, 7, 0), variant: .green, calendar: calendar)
        await source.refresh()   // a read outside the step, as Settings makes one: not recorded
        source.aMinuteLater()

        let detail = await request(.detailAppears, source, container)
        XCTAssertNil(detail)
        XCTAssertEqual(source.refreshes, 1, "served")
        XCTAssertEqual(try stored(in: container), [])

        let today = await request(.todayAppears, source, container)
        XCTAssertEqual(today, .written, "the reading was there to record")
        XCTAssertEqual(source.refreshes, 1, "served")
    }

    /// Served by a read still running, Today writes nothing, though a finished reading is not recorded yet; once the
    /// read has ended, the next request records.
    func testServedByARunningRead_writesNothing() async throws {
        let container = try makeContainer()
        let source = FakeSource(now: may(12, 7, 0), variant: .green, calendar: calendar)
        await source.refresh()
        source.aMinuteLater()
        source.runningClock = source.now
        source.now = source.now.addingTimeInterval(1)

        for trigger in [ReadinessRefreshTrigger.todayAppears, .todayForeground] {
            let whileRunning = await request(trigger, source, container)
            XCTAssertNil(whileRunning, "\(trigger)")
            XCTAssertEqual(source.refreshes, 1, "\(trigger) was served")
            XCTAssertEqual(try stored(in: container), [], "\(trigger)")
        }

        source.runningClock = nil
        let after = await request(.todayAppears, source, container)
        XCTAssertEqual(after, .written, "the reading was there to record")
        XCTAssertEqual(source.refreshes, 1, "served")
    }

    // MARK: - P19: a last read that left access off serves nothing

    func testAccessOff_aPassiveRequestAlwaysReads() {
        let finished = ReadinessFreshness.FinishedRead(clock: may(12, 10, 0), finished: may(12, 10, 0, 2))
        func answer(running: Date?, accessOff: Bool, now: Date) -> ReadinessFreshness.Answer {
            ReadinessFreshness.answer(isPassive: true, runningClock: running, lastFinished: finished,
                                      leftCardWaiting: false, leftAccessOff: accessOff, now: now, calendar: calendar)
        }
        let afterFinish = may(12, 10, 0, 3)
        XCTAssertEqual(answer(running: nil, accessOff: true, now: afterFinish), .read, "one second after the finish")
        XCTAssertEqual(answer(running: nil, accessOff: false, now: afterFinish), .skip, "with access on, served")

        let began = may(12, 10, 1)
        let whileRunning = may(12, 10, 1, 1)
        XCTAssertEqual(answer(running: began, accessOff: true, now: whileRunning), .read, "while a read runs")
        XCTAssertEqual(answer(running: began, accessOff: false, now: whileRunning), .skip, "with access on, served")
    }

    /// Access off at Today's first read; turned on, and back in the app a minute later: Today reads again at once and
    /// records, and the request after that is served.
    func testAccessTurnedOn_theForegroundReads_andRecords() async throws {
        let container = try makeContainer()
        let source = FakeSource(now: may(12, 7, 0), variant: .green, calendar: calendar)
        source.isAccessOff = true
        let off = await request(.todayAppears, source, container)
        XCTAssertEqual(off, .skipped, "no record while access is off")
        XCTAssertEqual(source.refreshes, 1)
        XCTAssertEqual(try stored(in: container), [])
        XCTAssertTrue(source.cardInputs.signals.allSatisfy { $0.state == .signalUnavailable }, "nothing was read")

        source.aMinuteLater()
        source.isAccessOff = false
        let clock = source.now
        let back = await request(.todayForeground, source, container)
        XCTAssertEqual(back, .written)
        XCTAssertEqual(source.refreshes, 2, "never served with access off")
        let verdict = [Stored(dayKey: "2026-05-12", outcomeCode: "verdict", verdictCode: "readyToTrain",
                              recordedAt: clock)]
        XCTAssertEqual(try stored(in: container), verdict)

        source.aMinuteLater()
        let next = await request(.todayForeground, source, container)
        XCTAssertNil(next, "recorded already")
        XCTAssertEqual(source.refreshes, 2, "connected now: served")
        XCTAssertEqual(try stored(in: container), verdict)
    }
}
