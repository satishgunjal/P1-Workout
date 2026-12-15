import XCTest
import SwiftData
@testable import FitLog

#if DEBUG && targetEnvironment(simulator)
/// P5 — `get_readiness` with a verdict (decisions 12 and 15), and P6 — without a verdict, with strain and with missing
/// readings (decision 15), of the feature "coach-health-readiness" (agent-layer "Health tools").
///
/// The executor runs over a fake readiness source holding the readiness fixture's values (`UITestSeed.readinessFixture`)
/// read today at 08:00, on a fixed Gregorian calendar in UTC, a clock at 09:30 the same day and the display locale
/// en_US; both consents are granted. Every string is checked against its literal AND against what the Readiness detail
/// screen's own functions return for the same inputs.
@MainActor
final class AgentHealthReadinessTests: XCTestCase {

    /// A connected source holding fixed values; counts its refreshes.
    @MainActor private final class FixtureReadiness: AgentHealthReadinessSource {
        var accessState: ReadinessAccessState = .connected
        var signals: [SignalDisplayState]
        var deviations: [SignalDeviation]
        var strain: ReadinessStrain
        var trends: ReadinessTrends
        var lastRefreshed: Date?
        var isRefreshing = false
        private(set) var refreshes = 0

        init(signals: [SignalDisplayState], deviations: [SignalDeviation], strain: ReadinessStrain,
             trends: ReadinessTrends, lastRefreshed: Date?) {
            self.signals = signals
            self.deviations = deviations
            self.strain = strain
            self.trends = trends
            self.lastRefreshed = lastRefreshed
        }

        func refresh() async { refreshes += 1 }
    }

    private typealias Fixture = (signals: [SignalDisplayState], deviations: [SignalDeviation], strain: ReadinessStrain,
                                 trends: ReadinessTrends, asOf: Date)

    private let enUS = Locale(identifier: "en_US")
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }
    /// The clock: 2026-12-14 09:30 UTC — the fixture reads at 08:00 the same day.
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 9, minute: 30))! }

    private let verdictOnlyKeys = ["comparedWith", "reasons", "suggestion", "notes", "basedOn"]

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

    /// Finished bench sessions — three in the last 7 days (18 working sets), two a week in the 4 weeks before (12 a
    /// week) — so the training load has a chronic baseline: "Last 7 days · 18 working sets · usual 12".
    private func seedTraining(_ context: ModelContext) throws {
        let today = calendar.startOfDay(for: now)
        for daysAgo in [1, 3, 5, 8, 10, 15, 17, 22, 24, 29, 31] {
            let day = try XCTUnwrap(calendar.date(byAdding: .day, value: -daysAgo, to: today))
            let start = day.addingTimeInterval(10 * 3600)
            let id = UUID()
            context.insert(WorkoutSession(id: id, startedAt: start, finishedAt: start.addingTimeInterval(3000),
                                          dayKey: ReadinessRecordCoding.dayKey(for: day, calendar: calendar),
                                          status: "finished", bodyweightKg: 80))
            for order in 0..<6 {
                context.insert(WorkoutSet(sessionID: id, exerciseID: "bench_press",
                                          variationKey: "bench_press|angle=flat|equipment=barbell",
                                          attributes: ["angle": "Flat", "equipment": "Barbell"], externalLoadKg: 60,
                                          reps: 8, rir: 2, orderIndex: order, setKind: "working", loggedAt: start))
            }
        }
        try context.save()
    }

    /// The training load the card would compute over the same store, as of the clock.
    private func expectedTrainingLoad(_ context: ModelContext) throws -> TrainingLoadSummary {
        let days = TrainingLoadLogic.acuteDays * (TrainingLoadLogic.chronicWeeks + 1)
        let since = try XCTUnwrap(calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: now)))
        let rows = try WorkoutRepository(context: context).loadSetRows(since: since, calendar: calendar)
        return TrainingLoadLogic.summary(rows: rows, asOf: now, calendar: calendar)
    }

    private func fixture(_ variant: UITestSeed.ReadinessFixtureVariant) -> Fixture {
        UITestSeed.readinessFixture(asOf: now, calendar: calendar, variant: variant)
    }

    private func source(_ fixture: Fixture) -> FixtureReadiness {
        FixtureReadiness(signals: fixture.signals, deviations: fixture.deviations, strain: fixture.strain,
                         trends: fixture.trends, lastRefreshed: fixture.asOf)
    }

    /// The assessment the detail screen draws for the same values.
    private func assess(_ fixture: Fixture, trainingLoad: TrainingLoadSummary?) -> ReadinessAssessment {
        ReadinessVerdictLogic.assess(signals: fixture.signals, deviations: fixture.deviations, strain: fixture.strain,
                                     trends: fixture.trends, trainingLoad: trainingLoad, asOf: fixture.asOf,
                                     calendar: calendar)
    }

    private var format: (ReadinessSignal, Double) -> String {
        let locale = enUS
        return { ReadinessFormat.text(for: $0, value: $1, locale: locale) }
    }

    /// `get_readiness` through the executor, both consents granted, decoded.
    private func readiness(_ source: FixtureReadiness, context: ModelContext) async throws -> [String: Any] {
        let clock = now
        let seam = AgentHealthSeam(readiness: source, now: { clock }, calendar: calendar, locale: enUS)
        let consent = InMemoryAgentConsentStore()
        consent.setDecision(granted: true, scope: .workout)
        consent.setDecision(granted: true, scope: .health)
        let executor = AgentHealthToolExecutor(consent: consent, seam: seam, context: context)
        let result = try await executor.execute(name: "get_readiness", argumentsJSON: "{}")
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(result.utf8)) as? [String: Any], result)
    }

    /// The `signals` entries as string dictionaries.
    private func signalEntries(_ object: [String: Any]) throws -> [[String: String]] {
        let entries = try XCTUnwrap(object["signals"] as? [[String: Any]], "a signals list")
        return entries.map { entry in entry.compactMapValues { $0 as? String } }
    }

    private func entry(_ entries: [[String: String]], _ signal: ReadinessSignal) throws -> [String: String] {
        try XCTUnwrap(entries.first { $0["name"] == signal.displayName }, "\(signal.displayName) is listed")
    }

    /// What the detail screen's row shows for one display state, built here from the state itself.
    private func expectedEntry(_ state: SignalDisplayState) -> [String: String] {
        let signal = state.signal
        var entry = ["name": signal.displayName, "period": signal.window == .yesterday ? "yesterday" : "last night"]
        switch state.state {
        case .valueWithBaseline, .valueNoBaseline:
            if let value = state.value {
                if signal == .wristTemperature {
                    entry["value"] = ReadinessFormat.text(for: signal, value: value, locale: enUS) + " (sleeping)"
                } else {
                    entry["value"] = ReadinessFormat.text(for: signal, value: value, locale: enUS)
                    if state.state == .valueWithBaseline, let baseline = state.baseline {
                        entry["usual"] = ReadinessFormat.text(for: signal, value: baseline, locale: enUS)
                    }
                }
            }
        case .noReadingLastNight:
            entry["value"] = "no reading last night"
        case .signalUnavailable:
            entry["value"] = state.unavailableCopy
        }
        return entry
    }

    /// Every key name in the result, at any depth.
    private func allKeys(_ value: Any) -> [String] {
        if let object = value as? [String: Any] {
            return object.keys.map { $0 } + object.values.flatMap { allKeys($0) }
        }
        if let list = value as? [Any] { return list.flatMap { allKeys($0) } }
        return []
    }

    /// A missing reading is never shown as 0 or as an empty value.
    private func assertNoZeroOrEmptyValue(_ entries: [[String: String]], file: StaticString = #filePath,
                                          line: UInt = #line) {
        for entry in entries {
            for key in ["value", "usual"] {
                guard let text = entry[key] else { continue }
                XCTAssertNotEqual(text, "", "\(entry["name"] ?? "?") \(key) is empty", file: file, line: line)
                XCTAssertNotEqual(text, "0", "\(entry["name"] ?? "?") \(key) is 0", file: file, line: line)
                XCTAssertFalse(text.hasPrefix("0 "), "\(entry["name"] ?? "?") \(key) is '\(text)'", file: file,
                               line: line)
            }
            XCTAssertNotNil(entry["value"], "\(entry["name"] ?? "?") has a value", file: file, line: line)
        }
    }

    private func assertNoVerdictKeys(_ object: [String: Any], file: StaticString = #filePath, line: UInt = #line) {
        for key in verdictOnlyKeys {
            XCTAssertNil(object[key], "no '\(key)' without a verdict", file: file, line: line)
        }
    }

    // MARK: - P5: with a verdict

    /// P5: the orange variant read today at 08:00, with a seeded training load — the detail screen's content, in its
    /// order, each string the screen's own function's.
    func testOrangeVariant_isTheDetailScreensContent() async throws {
        let context = try makeContext()
        try seedTraining(context)
        let orange = fixture(.orange)
        let orangeSource = source(orange)

        let object = try await readiness(orangeSource, context: context)

        let load = try expectedTrainingLoad(context)
        let expected = assess(orange, trainingLoad: load)
        XCTAssertEqual(expected.outcome, .verdict(.takeItEasier), "the fixture's own verdict")

        XCTAssertEqual(object["status"] as? String, "data")
        XCTAssertEqual(object["readAt"] as? String, "Read at 8:00\u{202F}AM")
        XCTAssertEqual(object["readAt"] as? String,
                       ReadinessFormat.readAt(orange.asOf, locale: enUS, timeZone: calendar.timeZone))
        XCTAssertEqual(object["headline"] as? String, "Take it easier")
        XCTAssertEqual(object["headline"] as? String, ReadinessVerdict.takeItEasier.label)
        XCTAssertEqual(object["comparedWith"] as? String, "Compared with your last 60 days")
        XCTAssertEqual(object["comparedWith"] as? String, ReadinessVerdictCopy.comparedWith)
        XCTAssertEqual(object["reasons"] as? [String], ["HRV 46 ms — 21% below your usual 58 ms"])
        XCTAssertEqual(object["reasons"] as? [String],
                       expected.flags.map { ReadinessVerdictCopy.detailReason($0, format: format) })
        XCTAssertEqual(object["suggestion"] as? String, "Keep your top set — cut the back-off sets")
        XCTAssertEqual(object["suggestion"] as? String, ReadinessVerdict.takeItEasier.suggestion)
        XCTAssertEqual(object["trainingContext"] as? String, "Last 7 days · 18 working sets · usual 12")
        XCTAssertEqual(object["trainingContext"] as? String,
                       ReadinessVerdictCopy.trainingContext(expected.trainingContext))
        XCTAssertEqual(Set(object.keys),
                       ["status", "readAt", "headline", "comparedWith", "reasons", "suggestion", "trainingContext",
                        "signals"],
                       "no notes, basedOn or strain for orange; nothing else")

        let entries = try signalEntries(object)
        XCTAssertEqual(entries.map { $0["name"] ?? "" },
                       ["Sleep", "HRV", "Resting Heart Rate (asleep)", "Respiratory Rate", "Wrist Temperature",
                        "Active Energy", "Exercise Time", "Blood Oxygen", "Steps"])
        let order: [ReadinessSignal] = [.sleep, .hrv, .restingHeartRate, .respiratoryRate, .wristTemperature,
                                        .activeEnergy, .exerciseTime, .bloodOxygen, .steps]
        XCTAssertEqual(entries.map { $0["name"] ?? "" }, order.map(\.displayName))
        XCTAssertEqual(entries.map { $0["period"] ?? "" },
                       ["last night", "last night", "last night", "last night", "last night",
                        "yesterday", "yesterday", "last night", "yesterday"])
        let hrv = try entry(entries, .hrv)
        XCTAssertEqual(hrv["value"], "46 ms")
        XCTAssertEqual(hrv["usual"], "58 ms")
        for signal in order {
            let state = try XCTUnwrap(orange.signals.first { $0.signal == signal })
            XCTAssertEqual(try entry(entries, signal), expectedEntry(state), "\(signal.displayName)")
        }
        let rawEntries = try XCTUnwrap(object["signals"] as? [[String: Any]])
        for raw in rawEntries {
            XCTAssertTrue(Set(raw.keys).isSubset(of: ["name", "period", "value", "usual"]), "\(raw.keys)")
        }
        for key in allKeys(object) {
            for banned in ["spread", "distance", "score"] {
                XCTAssertFalse(key.lowercased().contains(banned), "no key '\(key)'")
            }
        }
        assertNoZeroOrEmptyValue(entries)
        XCTAssertEqual(orangeSource.refreshes, 0, "today's reading is used from memory")
    }

    // MARK: - P6: without a verdict, with strain, with missing readings

    /// P6: learning → its headline, no verdict key; HRV (no baseline yet) has a value and no usual; the training
    /// context shows with any outcome.
    func testLearningVariant_headlineOnly_noVerdictKeys() async throws {
        let context = try makeContext()
        try seedTraining(context)
        let learning = fixture(.learning)

        let object = try await readiness(source(learning), context: context)

        XCTAssertEqual(object["status"] as? String, "data")
        XCTAssertEqual(object["headline"] as? String, "Learning your normal · 10 of 14 nights")
        XCTAssertEqual(object["headline"] as? String, ReadinessVerdictCopy.learning(nights: 10))
        assertNoVerdictKeys(object)
        XCTAssertEqual(object["trainingContext"] as? String, "Last 7 days · 18 working sets · usual 12")
        let entries = try signalEntries(object)
        let hrvState = try XCTUnwrap(learning.signals.first { $0.signal == .hrv })
        XCTAssertEqual(hrvState.state, .valueNoBaseline, "the fixture's HRV has no baseline yet")
        let hrv = try entry(entries, .hrv)
        XCTAssertEqual(hrv["value"], ReadinessFormat.text(for: .hrv, value: try XCTUnwrap(hrvState.value), locale: enUS))
        XCTAssertNil(hrv["usual"], "no usual without a baseline")
        assertNoZeroOrEmptyValue(entries)
    }

    /// P6: waiting → "Waiting for last night's data", no verdict key.
    func testWaitingVariant_waitingHeadline() async throws {
        let object = try await readiness(source(fixture(.waiting)), context: try makeContext())

        XCTAssertEqual(object["headline"] as? String, "Waiting for last night's data")
        XCTAssertEqual(object["headline"] as? String, ReadinessVerdictCopy.waiting)
        assertNoVerdictKeys(object)
        XCTAssertNil(object["trainingContext"], "no training logged, no training context")
        assertNoZeroOrEmptyValue(try signalEntries(object))
    }

    /// P6: one core signal measured against its usual → "Not enough data from last night", no verdict key.
    func testOneCoreSignalMeasured_notEnoughData() async throws {
        let green = fixture(.green)
        let unmeasured: Set<ReadinessSignal> = [.hrv, .restingHeartRate]
        let deviations = green.deviations.map { deviation in
            unmeasured.contains(deviation.signal)
                ? SignalDeviation(signal: deviation.signal, status: .noSpread, value: nil, baseline: nil, spread: nil,
                                  delta: nil, percentOfUsual: nil, distance: nil)
                : deviation
        }
        let fixtureSource = FixtureReadiness(signals: green.signals, deviations: deviations, strain: green.strain,
                                             trends: green.trends, lastRefreshed: green.asOf)

        let object = try await readiness(fixtureSource, context: try makeContext())

        XCTAssertEqual(object["headline"] as? String, "Not enough data from last night")
        XCTAssertEqual(object["headline"] as? String, ReadinessVerdictCopy.notEnoughData)
        assertNoVerdictKeys(object)
        assertNoZeroOrEmptyValue(try signalEntries(object))
    }

    /// P6: partial → the verdict from sleep and HRV with its "Based on…" note; resting heart rate "no reading last
    /// night" with no usual.
    func testPartialVariant_basedOnNote_andNoReadingLastNight() async throws {
        let partial = fixture(.partial)

        let object = try await readiness(source(partial), context: try makeContext())

        XCTAssertEqual(object["basedOn"] as? String, "Based on sleep and HRV — no resting heart rate last night")
        XCTAssertEqual(object["basedOn"] as? String,
                       ReadinessVerdictCopy.basedOnNote(assess(partial, trainingLoad: nil)))
        let entries = try signalEntries(object)
        let resting = try entry(entries, .restingHeartRate)
        XCTAssertEqual(resting["value"], "no reading last night")
        XCTAssertNil(resting["usual"])
        assertNoZeroOrEmptyValue(entries)
    }

    /// P6: strain → `strain` with its line, one detail line per signal off and the reminder; wrist temperature (which
    /// has a baseline here) "{value} (sleeping)" and never a usual.
    func testStrainVariant_strainSection_andWristTemperatureSleeping() async throws {
        let strained = fixture(.strain)

        let object = try await readiness(source(strained), context: try makeContext())

        let expected = assess(strained, trainingLoad: nil)
        XCTAssertGreaterThanOrEqual(expected.strainSignals.count, 2, "signs of strain: two or more signals off")
        let strain = try XCTUnwrap(object["strain"] as? [String: Any], "a strain object")
        XCTAssertEqual(Set(strain.keys), ["line", "signals", "reminder"])
        XCTAssertEqual(strain["line"] as? String, "Signs of strain over the last few nights")
        XCTAssertEqual(strain["line"] as? String, ReadinessVerdictCopy.strainLine)
        XCTAssertEqual(strain["signals"] as? [String],
                       expected.strainSignals.map { ReadinessFormat.strainDetailLine($0, locale: enUS) })
        XCTAssertEqual((strain["signals"] as? [String])?.count, expected.strainSignals.count)
        XCTAssertEqual(strain["reminder"] as? String, ReadinessVerdictCopy.strainDisclaimer)

        let wristState = try XCTUnwrap(strained.signals.first { $0.signal == .wristTemperature })
        XCTAssertEqual(wristState.state, .valueWithBaseline, "wrist temperature has a usual the screen never shows")
        let entries = try signalEntries(object)
        let wrist = try entry(entries, .wristTemperature)
        XCTAssertEqual(wrist["value"],
                       ReadinessFormat.text(for: .wristTemperature, value: try XCTUnwrap(wristState.value),
                                            locale: enUS) + " (sleeping)")
        XCTAssertTrue(wrist["value"]?.hasSuffix("(sleeping)") ?? false)
        XCTAssertNil(wrist["usual"], "never a usual on wrist temperature")
        assertNoZeroOrEmptyValue(entries)
    }

    /// P6: a signal in display state 4 carries its own copy — the plain one, and the needs-sleep-tracking one — and no
    /// usual.
    func testDisplayStateFour_carriesItsUnavailableCopy() async throws {
        let green = fixture(.green)
        func unavailable(_ signal: ReadinessSignal, needsSleepTracking: Bool) -> SignalDisplayState {
            SignalDisplayState(signal: signal, value: nil, unit: signal.unit, baseline: nil, sampleDays: 0,
                               state: .signalUnavailable, lastReadingDate: nil, needsSleepTracking: needsSleepTracking)
        }
        let signals = green.signals.map { state -> SignalDisplayState in
            switch state.signal {
            case .bloodOxygen:     return unavailable(.bloodOxygen, needsSleepTracking: false)
            case .respiratoryRate: return unavailable(.respiratoryRate, needsSleepTracking: true)
            default:               return state
            }
        }
        let fixtureSource = FixtureReadiness(signals: signals, deviations: green.deviations, strain: green.strain,
                                             trends: green.trends, lastRefreshed: green.asOf)

        let object = try await readiness(fixtureSource, context: try makeContext())

        let entries = try signalEntries(object)
        let oxygen = try entry(entries, .bloodOxygen)
        XCTAssertEqual(oxygen["value"], "No data. Needs Apple Watch and this type on in Settings > Health.")
        XCTAssertEqual(oxygen["value"], ReadinessSignal.bloodOxygen.unavailableCopy)
        XCTAssertNil(oxygen["usual"])
        let respiratory = try entry(entries, .respiratoryRate)
        XCTAssertEqual(respiratory["value"], ReadinessSignal.needsSleepTrackingCopy)
        XCTAssertNil(respiratory["usual"])
        assertNoZeroOrEmptyValue(entries)
    }

    /// P6: green → Ready to train with the green reason; wrist temperature (its last reading 3 days old) "no reading
    /// last night" with no usual.
    func testGreenVariant_wristTemperatureNoReadingLastNight() async throws {
        let green = fixture(.green)

        let object = try await readiness(source(green), context: try makeContext())

        XCTAssertEqual(object["headline"] as? String, "Ready to train")
        XCTAssertEqual(object["reasons"] as? [String], [ReadinessVerdictCopy.allInUsualRange])
        let wristState = try XCTUnwrap(green.signals.first { $0.signal == .wristTemperature })
        XCTAssertEqual(wristState.state, .noReadingLastNight)
        let entries = try signalEntries(object)
        let wrist = try entry(entries, .wristTemperature)
        XCTAssertEqual(wrist["value"], "no reading last night")
        XCTAssertNil(wrist["usual"])
        assertNoZeroOrEmptyValue(entries)
    }
}
#endif
