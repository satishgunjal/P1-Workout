import XCTest
import SwiftData
@testable import FitLog

/// P8 — `get_readiness_history` (decisions 17 and 18) of the feature "coach-health-readiness" (agent-layer "Health
/// tools").
///
/// Records are written as `ReadinessDay` rows through the real record coding (`ReadinessRecordCoding.fields(for:)`) of
/// real assessments, on a fixed Gregorian calendar in UTC with the clock at 2026-12-14 (a Monday) 09:30: today Take it
/// easier (HRV Low), 1 day back Rest today (HRV Low, resting heart rate Up), 3 days back learning (9 nights), 5 days
/// back a rule-version-3 Ready to train, 6 days back a record whose detail does not decode; nothing 2 and 4 days back.
/// The display locale is en_US; both consents are granted. After every call the store holds the same rows.
@MainActor
final class AgentHealthHistoryTests: XCTestCase {

    /// A source that must never be read by the history tool.
    @MainActor private final class UnreadReadiness: AgentHealthReadinessSource {
        private(set) var reads = 0
        var accessState: ReadinessAccessState { reads += 1; return .connected }
        var signals: [SignalDisplayState] { reads += 1; return [] }
        var deviations: [SignalDeviation] { reads += 1; return [] }
        var strain: ReadinessStrain { reads += 1; return .none }
        var trends: ReadinessTrends { reads += 1; return .none }
        var lastRefreshed: Date? { reads += 1; return nil }
        var isRefreshing: Bool { reads += 1; return false }
        func refresh() async { reads += 1 }
    }

    private let enUS = Locale(identifier: "en_US")
    private let noRecord = "Priority One Workout has no readiness record for those days."
    private let hrvLow = ReadinessFlag(signal: .hrv, reason: .hrvLow, value: 46, usual: 58)
    private let restingUp = ReadinessFlag(signal: .restingHeartRate, reason: .restingHeartRateUp, value: 61, usual: 56)

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }
    /// The clock: Monday 2026-12-14 09:30 UTC.
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 9, minute: 30))! }

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    // MARK: - Harness

    private func makeContainer() throws -> ModelContainer {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [config])
    }

    private func day(_ back: Int) -> Date {
        calendar.date(byAdding: .day, value: -back, to: calendar.startOfDay(for: now))!
    }

    private func assessment(_ outcome: ReadinessOutcome, flags: [ReadinessFlag] = [],
                            allInUsualRange: Bool = false) -> ReadinessAssessment {
        let isVerdict: Bool
        if case .verdict = outcome { isVerdict = true } else { isVerdict = false }
        return ReadinessAssessment(outcome: outcome, flags: flags,
                                   usedSignals: isVerdict ? [.sleep, .hrv, .restingHeartRate] : [], missingSignals: [],
                                   learningSignals: [], shortSleepNoteHours: nil, restingHeartRateNotInYet: false,
                                   allInUsualRange: allInUsualRange, trainingContext: nil, strainSignals: [])
    }

    /// One row, through the real coding.
    private func insert(_ assessment: ReadinessAssessment, back: Int, ruleVersion: Int = 4,
                        into context: ModelContext) throws {
        let fields = try ReadinessRecordCoding.fields(for: assessment)
        insert(fields, back: back, ruleVersion: ruleVersion, into: context)
    }

    private func insert(_ fields: ReadinessRecordFields, back: Int, ruleVersion: Int = 4, into context: ModelContext) {
        let start = day(back)
        context.insert(ReadinessDay(dayKey: ReadinessRecordCoding.dayKey(for: start, calendar: calendar), day: start,
                                    recordedAt: start.addingTimeInterval(8 * 3600), ruleVersion: ruleVersion,
                                    outcomeCode: fields.outcomeCode, verdictCode: fields.verdictCode,
                                    learningNights: fields.learningNights, detailJSON: fields.detailJSON))
    }

    /// The five records of the brief, saved.
    private func seedWeek(_ context: ModelContext) throws {
        try insert(assessment(.verdict(.takeItEasier), flags: [hrvLow]), back: 0, into: context)
        try insert(assessment(.verdict(.restToday), flags: [hrvLow, restingUp]), back: 1, into: context)
        try insert(assessment(.learning(nights: 9)), back: 3, into: context)
        try insert(assessment(.verdict(.readyToTrain), allInUsualRange: true), back: 5, ruleVersion: 3, into: context)
        insert(ReadinessRecordFields(outcomeCode: "verdict", verdictCode: "restToday", learningNights: nil,
                                     detailJSON: "{not json"), back: 6, into: context)
        try context.save()
    }

    /// Every row's every field, read through a fresh context on the same container.
    private func snapshot(_ container: ModelContainer) throws -> [String] {
        try ModelContext(container).fetch(FetchDescriptor<ReadinessDay>()).map { row in
            [row.dayKey, "\(row.day.timeIntervalSince1970)", "\(row.recordedAt.timeIntervalSince1970)",
             "\(row.ruleVersion)", row.outcomeCode, row.verdictCode ?? "-", row.learningNights.map { "\($0)" } ?? "-",
             row.detailJSON].joined(separator: "|")
        }.sorted()
    }

    /// `get_readiness_history` with `argumentsJSON`, decoded — and the store unchanged, the context with no change, the
    /// readiness source never read. The seam's calendar and clock are the file's (UTC, `now`) unless given.
    private func history(_ argumentsJSON: String, container: ModelContainer, context: ModelContext,
                         seamCalendar: Calendar? = nil, clock: Date? = nil,
                         file: StaticString = #filePath, line: UInt = #line) async throws -> [String: Any] {
        let result = try await historyResult(argumentsJSON, container: container, context: context,
                                             seamCalendar: seamCalendar, clock: clock, file: file, line: line)
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(result.utf8)) as? [String: Any], result)
    }

    /// `get_readiness_history` with `argumentsJSON`, the result as the tool returns it — and the same checks.
    private func historyResult(_ argumentsJSON: String, container: ModelContainer, context: ModelContext,
                               seamCalendar: Calendar? = nil, clock: Date? = nil,
                               file: StaticString = #filePath, line: UInt = #line) async throws -> String {
        let before = try snapshot(container)
        let source = UnreadReadiness()
        let clock = clock ?? now
        let seam = AgentHealthSeam(readiness: source, now: { clock }, calendar: seamCalendar ?? calendar, locale: enUS)
        let consent = InMemoryAgentConsentStore()
        consent.setDecision(granted: true, scope: .workout)
        consent.setDecision(granted: true, scope: .health)
        let executor = AgentHealthToolExecutor(consent: consent, seam: seam, context: context)

        let result = try await executor.execute(name: "get_readiness_history", argumentsJSON: argumentsJSON)

        XCTAssertEqual(try snapshot(container), before, "the store holds the same rows", file: file, line: line)
        XCTAssertFalse(context.hasChanges, "nothing pending in the executor's context", file: file, line: line)
        XCTAssertEqual(source.reads, 0, "the readiness source is not read", file: file, line: line)
        return result
    }

    private func records(_ object: [String: Any]) throws -> [[String: Any]] {
        try XCTUnwrap(object["records"] as? [[String: Any]], "a records list")
    }

    private func dates(_ object: [String: Any]) throws -> [String] {
        try records(object).map { $0["date"] as? String ?? "" }
    }

    private var format: (ReadinessSignal, Double) -> String {
        let locale = enUS
        return { ReadinessFormat.text(for: $0, value: $1, locale: locale) }
    }

    // MARK: - P8

    /// P8: seven days → the five records, newest first, each with its weekday, headline and figures; the verdict
    /// counts over the listed readable verdicts; the version-3 day "daily"; the undecodable day only its date,
    /// weekday and "no readable record".
    func testSevenDays_listsTheFiveRecords_newestFirst_withTheirContent() async throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        try seedWeek(context)

        let object = try await history(#"{"days":7}"#, container: container, context: context)

        XCTAssertEqual(object["status"] as? String, "data")
        XCTAssertEqual(object["days"] as? Int, 7)
        XCTAssertEqual(object["daysWithRecord"] as? Int, 5)
        XCTAssertEqual(object["detailedRecords"] as? Int, 5, "everything fits: every record keeps its detail")
        XCTAssertEqual(Set(object.keys),
                       ["status", "days", "daysWithRecord", "verdictCounts", "detailedRecords", "records"])
        XCTAssertEqual(try dates(object), ["2026-12-14", "2026-12-13", "2026-12-11", "2026-12-09", "2026-12-08"],
                       "exactly the five days, newest first")
        let list = try records(object)
        XCTAssertEqual(list.map { $0["weekday"] as? String ?? "" },
                       ["Monday", "Sunday", "Friday", "Wednesday", "Tuesday"])

        let counts = try XCTUnwrap(object["verdictCounts"] as? [String: Int])
        XCTAssertEqual(counts, ["Ready to train": 1, "Take it easier": 1, "Rest today": 1])
        XCTAssertEqual(Set(counts.keys), Set(ReadinessVerdict.allCases.map(\.label)))

        // Today: Take it easier, the detail reason with the record's own figures.
        let today = list[0]
        XCTAssertEqual(today["headline"] as? String, "Take it easier")
        XCTAssertEqual(today["reasons"] as? [String], ["HRV 46 ms — 21% below your usual 58 ms"])
        XCTAssertEqual(today["reasons"] as? [String], [ReadinessVerdictCopy.detailReason(hrvLow, format: format)])
        XCTAssertEqual(today["suggestion"] as? String, ReadinessVerdict.takeItEasier.suggestion)
        XCTAssertEqual(today["restingHeartRate"] as? String, "asleep")
        XCTAssertNil(today["trainingContext"], "never a past day's training context")
        XCTAssertNil(today["comparedWith"])
        XCTAssertNil(today["notes"])
        XCTAssertNil(today["basedOn"])
        XCTAssertNil(today["strain"])

        // 1 day back: Rest today, both detail lines.
        let yesterday = list[1]
        XCTAssertEqual(yesterday["headline"] as? String, "Rest today")
        XCTAssertEqual(yesterday["reasons"] as? [String],
                       ["HRV 46 ms — 21% below your usual 58 ms", "Resting heart rate 61 bpm — up 5 from your usual 56"])
        XCTAssertEqual(yesterday["reasons"] as? [String],
                       [hrvLow, restingUp].map { ReadinessVerdictCopy.detailReason($0, format: format) })
        XCTAssertEqual(yesterday["restingHeartRate"] as? String, "asleep")

        // 3 days back: learning — its headline, no verdict's keys.
        let learning = list[2]
        XCTAssertEqual(learning["headline"] as? String, "Learning your normal · 9 of 14 nights")
        XCTAssertEqual(learning["headline"] as? String, ReadinessVerdictCopy.learning(nights: 9))
        XCTAssertNil(learning["reasons"])
        XCTAssertNil(learning["suggestion"])
        XCTAssertEqual(learning["restingHeartRate"] as? String, "asleep")
        XCTAssertEqual(Set(learning.keys), ["date", "weekday", "headline", "restingHeartRate"])

        // 5 days back: rule version 3 — Apple's daily resting heart rate.
        let older = list[3]
        XCTAssertEqual(older["headline"] as? String, "Ready to train")
        XCTAssertEqual(older["reasons"] as? [String], [ReadinessVerdictCopy.allInUsualRange])
        XCTAssertEqual(older["restingHeartRate"] as? String, "daily")

        // 6 days back: unreadable — only date, weekday and "no readable record"; counted in no verdict.
        let unreadable = list[4]
        XCTAssertEqual(Set(unreadable.keys), ["date", "weekday", "headline"])
        XCTAssertEqual(unreadable["headline"] as? String, "no readable record")
    }

    /// P8: `days` 1 → today only.
    func testOneDay_listsTodayOnly() async throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        try seedWeek(context)

        let object = try await history(#"{"days":1}"#, container: container, context: context)

        XCTAssertEqual(object["days"] as? Int, 1)
        XCTAssertEqual(object["daysWithRecord"] as? Int, 1)
        XCTAssertEqual(object["detailedRecords"] as? Int, 1)
        XCTAssertEqual(try dates(object), ["2026-12-14"])
        XCTAssertEqual(object["verdictCounts"] as? [String: Int],
                       ["Ready to train": 0, "Take it easier": 1, "Rest today": 0])
    }

    /// P8: `days` 0, 500 and missing are read as 1, 90 and 7; 0 lists today only.
    func testDaysOutOfRangeOrMissing_areClamped() async throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        try seedWeek(context)

        let zero = try await history(#"{"days":0}"#, container: container, context: context)
        XCTAssertEqual(zero["days"] as? Int, 1)
        XCTAssertEqual(try dates(zero), ["2026-12-14"])

        let many = try await history(#"{"days":500}"#, container: container, context: context)
        XCTAssertEqual(many["days"] as? Int, 90)
        XCTAssertEqual(many["daysWithRecord"] as? Int, 5)

        let missing = try await history("{}", container: container, context: context)
        XCTAssertEqual(missing["days"] as? Int, 7)
        XCTAssertEqual(missing["daysWithRecord"] as? Int, 5)
    }

    /// P8: the range's edge — with `days` 90, a record 89 days back is listed and one 90 days back is not.
    func testNinetyDays_edgeOfTheRange() async throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        try insert(assessment(.verdict(.readyToTrain), allInUsualRange: true), back: 89, into: context)
        try insert(assessment(.verdict(.restToday), flags: [hrvLow, restingUp]), back: 90, into: context)
        try context.save()

        let object = try await history(#"{"days":90}"#, container: container, context: context)

        XCTAssertEqual(object["daysWithRecord"] as? Int, 1)
        XCTAssertEqual(try dates(object), [ReadinessRecordCoding.dayKey(for: day(89), calendar: calendar)])
        XCTAssertEqual(object["verdictCounts"] as? [String: Int],
                       ["Ready to train": 1, "Take it easier": 0, "Rest today": 0])
    }

    /// A verdict with every detail the record coding stores: three reasons (one a 7-night mean), a note, a "Based on…"
    /// note (resting heart rate still being learned) and four strain signals off.
    private func fullestAssessment(_ verdict: ReadinessVerdict) -> ReadinessAssessment {
        let sleepUnder = ReadinessFlag(signal: .sleep, reason: .sleepUnderUsual, value: 5.5, usual: 7.5)
        let hrvWeekLow = ReadinessFlag(signal: .hrv, reason: .hrvWeekLow, value: 50, usual: 58, nights: 7)
        let rising = ReadinessFlag(signal: .restingHeartRate, reason: .restingHeartRateRising, value: 60, usual: 56,
                                   nights: 5)
        func off(_ signal: ReadinessSignal, _ direction: StrainDirection, mean: Double,
                 usual: Double) -> StrainSignalReading {
            StrainSignalReading(signal: signal, direction: direction, mean: mean, nights: 5, usual: usual, spread: 1,
                                distance: 2, isOff: true)
        }
        return ReadinessAssessment(
            outcome: .verdict(verdict), flags: [sleepUnder, hrvLow, hrvWeekLow], usedSignals: [.sleep, .hrv],
            missingSignals: [], learningSignals: [.restingHeartRate], shortSleepNoteHours: nil,
            restingHeartRateNotInYet: false, allInUsualRange: false, trainingContext: nil,
            strainSignals: [off(.restingHeartRate, .up, mean: 60, usual: 56), off(.hrv, .down, mean: 48, usual: 58),
                            off(.respiratoryRate, .up, mean: 15.2, usual: 14),
                            off(.wristTemperature, .up, mean: 36.7, usual: 36.2)],
            notes: [rising])
    }

    /// P8: 90 days in a row of records with the fullest detail, `days` 90 → the result fits the loop's tool-result
    /// limit, so the loop passes it on unchanged; every day is listed newest first with its summary keys, the verdict
    /// counts are whole, the newest records keep their detail and the oldest lose it first.
    func testNinetyFullDays_fitTheToolResultLimit_countsWhole() async throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let verdicts: [ReadinessVerdict] = [.restToday, .takeItEasier, .readyToTrain]
        for back in 0..<90 {
            try insert(fullestAssessment(verdicts[back % verdicts.count]), back: back, into: context)
        }
        try context.save()

        let result = try await historyResult(#"{"days":90}"#, container: container, context: context)

        let limit = AgentConfiguration().toolResultCharacterLimit
        XCTAssertLessThanOrEqual(result.count, limit, "the result fits the loop's tool-result limit")
        XCTAssertEqual(AgentLoop.boundedToolResult(result, limit: limit), result, "the loop passes it on unchanged")
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(result.utf8)) as? [String: Any])
        XCTAssertEqual(object["status"] as? String, "data")
        XCTAssertEqual(object["days"] as? Int, 90)
        XCTAssertEqual(object["daysWithRecord"] as? Int, 90)
        let expectedDates = (0..<90).map { ReadinessRecordCoding.dayKey(for: day($0), calendar: calendar) }
        XCTAssertEqual(try dates(object), expectedDates, "all 90 days, newest first")

        let list = try records(object)
        var tally = Dictionary(uniqueKeysWithValues: ReadinessVerdict.allCases.map { ($0.label, 0) })
        for headline in list.compactMap({ $0["headline"] as? String }) where tally.keys.contains(headline) {
            tally[headline, default: 0] += 1
        }
        XCTAssertEqual(object["verdictCounts"] as? [String: Int], tally, "the counts agree with the listed days")
        XCTAssertEqual(tally, ["Ready to train": 30, "Take it easier": 30, "Rest today": 30])

        let newest = list[0]
        let full = fullestAssessment(.restToday)
        XCTAssertEqual(newest["headline"] as? String, "Rest today")
        XCTAssertEqual(newest["reasons"] as? [String],
                       full.flags.map { ReadinessVerdictCopy.detailReason($0, format: format) })
        XCTAssertEqual(newest["notes"] as? [String], ReadinessVerdictCopy.detailNotes(full, format: format))
        XCTAssertEqual(newest["basedOn"] as? String, ReadinessVerdictCopy.basedOnNote(full))
        XCTAssertNotNil(newest["suggestion"])
        let strain = try XCTUnwrap(newest["strain"] as? [String: Any], "the newest record keeps its strain")
        XCTAssertEqual((strain["signals"] as? [String])?.count, 4)

        let oldest = try XCTUnwrap(list.last)
        XCTAssertEqual(Set(oldest.keys), ["date", "weekday", "headline", "restingHeartRate"])

        let detailed = try XCTUnwrap(object["detailedRecords"] as? Int)
        XCTAssertEqual(detailed, list.filter { $0["reasons"] != nil }.count)
        XCTAssertLessThan(detailed, 90, "the full detail of 90 days does not fit")
        XCTAssertGreaterThan(detailed, 0)
        let detailKeys: Set<String> = ["reasons", "suggestion", "notes", "basedOn", "strain"]
        for (index, record) in list.enumerated() {
            let keys = Set(record.keys)
            if index < detailed {
                XCTAssertTrue(detailKeys.isSubset(of: keys), "record \(index) of the newest keeps its detail")
            } else {
                XCTAssertEqual(keys, ["date", "weekday", "headline", "restingHeartRate"], "record \(index): no detail")
            }
        }
    }

    /// P8: records written in Paris (each `day` local midnight there, each `dayKey` from the coding in Paris), then
    /// read on a phone now in Los Angeles on the same date — Monday 2026-12-14 09:30 there: both records are listed,
    /// today's and the one 6 days back, newest first, each with its own date's weekday. (Read by the stored instant in
    /// Los Angeles, both would be a day early: Sunday and Monday, and the older one out of the range.)
    func testRecordsWrittenInAnotherTimeZone_keepTheirDayAndWeekday() async throws {
        var paris = Calendar(identifier: .gregorian)
        paris.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Paris"))
        var losAngeles = Calendar(identifier: .gregorian)
        losAngeles.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let clock = try XCTUnwrap(losAngeles.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 9,
                                                                        minute: 30)))
        let container = try makeContainer()
        let context = ModelContext(container)
        let written: [(dayOfMonth: Int, verdict: ReadinessVerdict)] = [(14, .takeItEasier), (8, .restToday)]
        for (dayOfMonth, verdict) in written {
            let start = try XCTUnwrap(paris.date(from: DateComponents(year: 2026, month: 12, day: dayOfMonth)))
            let fields = try ReadinessRecordCoding.fields(for: assessment(.verdict(verdict), flags: [hrvLow]))
            context.insert(ReadinessDay(dayKey: ReadinessRecordCoding.dayKey(for: start, calendar: paris), day: start,
                                        recordedAt: start.addingTimeInterval(8 * 3600), ruleVersion: 4,
                                        outcomeCode: fields.outcomeCode, verdictCode: fields.verdictCode,
                                        learningNights: fields.learningNights, detailJSON: fields.detailJSON))
        }
        try context.save()

        let object = try await history(#"{"days":7}"#, container: container, context: context,
                                       seamCalendar: losAngeles, clock: clock)

        XCTAssertEqual(object["status"] as? String, "data")
        XCTAssertEqual(object["daysWithRecord"] as? Int, 2, "today's record and the one 6 days back are both listed")
        XCTAssertEqual(try dates(object), ["2026-12-14", "2026-12-08"], "newest first")
        XCTAssertEqual(try records(object).map { $0["weekday"] as? String ?? "" }, ["Monday", "Tuesday"],
                       "each record's weekday is its own date's")
        XCTAssertEqual(try records(object).map { $0["headline"] as? String ?? "" }, ["Take it easier", "Rest today"])
    }

    /// P8: no record in the range → `empty` with exactly the no-record sentence.
    func testNoRecordInTheRange_isEmpty() async throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        try insert(assessment(.verdict(.takeItEasier), flags: [hrvLow]), back: 10, into: context)
        try context.save()

        let object = try await history(#"{"days":7}"#, container: container, context: context)

        XCTAssertEqual(object["status"] as? String, "empty")
        XCTAssertEqual(object["message"] as? String, noRecord)
        XCTAssertEqual(Set(object.keys), ["status", "message"])
    }
}
