import XCTest
import SwiftData
@testable import FitLog

/// P3 — the gate at the call (decision 7), and P4 — `request_health_access` (decisions 10 and 11), of the feature
/// "coach-health-readiness" (agent-layer A49, "Health tools").
///
/// The executor is built directly over a fake readiness source that COUNTS every read of every property and every
/// refresh, and an in-memory store holding readiness records with recognisable figures. The workout consent is granted
/// throughout; only the Health consent varies.
@MainActor
final class AgentHealthGateTests: XCTestCase {

    /// Counts every read of every property and every refresh. Its figures are recognisable: HRV 46.5 ms against a usual
    /// of 58.25, sleep 7.75 h.
    @MainActor private final class CountingReadiness: AgentHealthReadinessSource {
        var state: ReadinessAccessState = .connected
        private(set) var reads = 0
        private(set) var refreshes = 0
        private let readAt = Date(timeIntervalSince1970: 1_800_000_000)

        /// Every read and every refresh.
        var total: Int { reads + refreshes }

        var accessState: ReadinessAccessState { reads += 1; return state }
        var signals: [SignalDisplayState] {
            reads += 1
            return [SignalDisplayState(signal: .hrv, value: 46.5, unit: "ms", baseline: 58.25, sampleDays: 40,
                                       state: .valueWithBaseline, lastReadingDate: readAt),
                    SignalDisplayState(signal: .sleep, value: 7.75, unit: "h", baseline: 7.0, sampleDays: 40,
                                       state: .valueWithBaseline, lastReadingDate: readAt)]
        }
        var deviations: [SignalDeviation] {
            reads += 1
            return [SignalDeviation(signal: .hrv, status: .measured, value: 46.5, baseline: 58.25, spread: 0.2,
                                    delta: -11.75, percentOfUsual: 79.8, distance: -1.1)]
        }
        var strain: ReadinessStrain { reads += 1; return .none }
        var trends: ReadinessTrends { reads += 1; return .none }
        var lastRefreshed: Date? { reads += 1; return readAt }
        var isRefreshing: Bool { reads += 1; return false }
        func refresh() async { refreshes += 1 }
    }

    private let gateSentence = "Coach can't read your Health data yet. Priority One Workout is asking for your permission now."
    private let notConnected = "Apple Health isn't connected in Priority One Workout. Connect it from the Readiness card on Today."
    private let unavailable = "Apple Health isn't available on this device."
    private let gateResult =
        #"{"message":"Coach can't read your Health data yet. Priority One Workout is asking for your permission now.","status":"unavailable"}"#
    /// The source's and the records' figures — none may appear in a gated result.
    private let figures = ["46.5", "58.25", "7.75", "79.8", "11.75", "41.25", "61.5", "HRV", "hrv"]

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    // MARK: - Harness

    /// An in-memory store holding today's and yesterday's readiness records, with recognisable figures.
    private func makeContextWithRecords() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let context = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let now = Date()
        for (offset, value) in [(0, "41.25"), (-1, "61.5")] {
            let day = Calendar.current.date(byAdding: .day, value: offset, to: now) ?? now
            context.insert(ReadinessDay(
                dayKey: DateFormatter.localDayKey(from: day), day: Calendar.current.startOfDay(for: day),
                recordedAt: day, ruleVersion: 1, outcomeCode: "verdict", verdictCode: "takeItEasier",
                learningNights: nil,
                detailJSON: "{\"allInUsualRange\":false,\"flags\":[{\"reason\":\"wellBelowUsual\",\"signal\":\"hrv\",\"usual\":58.25,\"value\":\(value)}],\"learning\":[],\"missing\":[],\"restingHeartRateNotInYet\":false,\"strain\":[],\"used\":[\"sleep\",\"hrv\",\"restingHeartRate\"]}"))
        }
        try context.save()
        return context
    }

    private func consent(healthGranted: Bool) -> InMemoryAgentConsentStore {
        let store = InMemoryAgentConsentStore()
        store.setDecision(granted: true, scope: .workout)
        if healthGranted { store.setDecision(granted: true, scope: .health) }
        return store
    }

    /// A result's JSON as a dictionary.
    private func decoded(_ result: String) throws -> [String: Any] {
        try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(result.utf8)) as? [String: Any], "a JSON object")
    }

    /// The gate's result, exactly: unavailable, the gate's sentence, no other key, none of the figures.
    private func assertGated(_ result: String, _ tool: String, file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(result, gateResult, "\(tool): exactly the gate's result", file: file, line: line)
        let object = try decoded(result)
        XCTAssertEqual(object["status"] as? String, "unavailable", "\(tool): status", file: file, line: line)
        XCTAssertEqual(object["message"] as? String, gateSentence, "\(tool): message", file: file, line: line)
        XCTAssertEqual(Set(object.keys), ["status", "message"], "\(tool): no other key", file: file, line: line)
        for figure in figures {
            XCTAssertFalse(result.contains(figure), "\(tool): '\(figure)' never leaves", file: file, line: line)
        }
    }

    // MARK: - P3: the gate at the call

    /// P3: without the Health consent, both figure tools answer the gate's sentence and read the source zero times.
    func testHealthNotGranted_figureToolsAnswerTheGate_andReadNothing() async throws {
        let context = try makeContextWithRecords()
        let source = CountingReadiness()
        let seam = AgentHealthSeam(readiness: source)
        let executor = AgentHealthToolExecutor(consent: consent(healthGranted: false), seam: seam, context: context)

        let readiness = try await executor.execute(name: "get_readiness", argumentsJSON: "{}")
        let history = try await executor.execute(name: "get_readiness_history", argumentsJSON: #"{"days":7}"#)

        try assertGated(readiness, "get_readiness")
        try assertGated(history, "get_readiness_history")
        XCTAssertEqual(source.total, 0, "the readiness source was never read nor refreshed")
        XCTAssertEqual(seam.accessAsks, 0, "a figure tool records no ask")
    }

    /// P3: the gate is at the call — an executor built while granted, then declined before the call, reads nothing.
    func testGrantedAtConstruction_declinedBeforeTheCall_figureToolsAnswerTheGate() async throws {
        let context = try makeContextWithRecords()
        let source = CountingReadiness()
        let seam = AgentHealthSeam(readiness: source)
        let store = consent(healthGranted: true)
        let executor = AgentHealthToolExecutor(consent: store, seam: seam, context: context)
        XCTAssertEqual(executor.schemas.map(\.name), ["get_readiness", "get_readiness_history"],
                       "built while granted: the figure tools")

        store.setDecision(granted: false, scope: .health)

        let readiness = try await executor.execute(name: "get_readiness", argumentsJSON: "{}")
        let history = try await executor.execute(name: "get_readiness_history", argumentsJSON: #"{"days":7}"#)

        try assertGated(readiness, "get_readiness")
        try assertGated(history, "get_readiness_history")
        XCTAssertEqual(source.total, 0, "the readiness source was never read nor refreshed")
    }

    // MARK: - P4: request_health_access

    private func ask(_ executor: AgentHealthToolExecutor) async throws -> [String: Any] {
        try decoded(try await executor.execute(name: "request_health_access", argumentsJSON: "{}"))
    }

    private func makeExecutor(_ state: ReadinessAccessState) throws -> (AgentHealthToolExecutor, AgentHealthSeam) {
        let source = CountingReadiness()
        source.state = state
        let seam = AgentHealthSeam(readiness: source)
        let executor = AgentHealthToolExecutor(consent: consent(healthGranted: false), seam: seam,
                                               context: try makeContextWithRecords())
        return (executor, seam)
    }

    /// P4: connected → one ask and the gate's sentence; a second call in the same turn leaves one ask.
    func testConnected_recordsOneAsk_secondCallRecordsNoMore() async throws {
        let (executor, seam) = try makeExecutor(.connected)
        XCTAssertEqual(seam.accessAsks, 0, "a new seam has no ask")

        let first = try await ask(executor)
        XCTAssertEqual(first["status"] as? String, "unavailable")
        XCTAssertEqual(first["message"] as? String, gateSentence)
        XCTAssertEqual(seam.accessAsks, 1, "one call, one ask")

        let second = try await ask(executor)
        XCTAssertEqual(second["status"] as? String, "unavailable")
        XCTAssertEqual(second["message"] as? String, gateSentence)
        XCTAssertEqual(seam.accessAsks, 1, "a second call in the same turn records nothing more")
    }

    /// P4: loading → one ask and the gate's sentence.
    func testLoading_recordsOneAsk() async throws {
        let (executor, seam) = try makeExecutor(.loading)
        let result = try await ask(executor)
        XCTAssertEqual(result["status"] as? String, "unavailable")
        XCTAssertEqual(result["message"] as? String, gateSentence)
        XCTAssertEqual(seam.accessAsks, 1)
    }

    /// P4: not connected → the connect sentence, no ask.
    func testNotConnected_saysConnect_recordsNoAsk() async throws {
        let (executor, seam) = try makeExecutor(.notConnected)
        let result = try await ask(executor)
        XCTAssertEqual(result["status"] as? String, "unavailable")
        XCTAssertEqual(result["message"] as? String, notConnected)
        XCTAssertEqual(seam.accessAsks, 0, "no ask while Apple Health is not connected")
    }

    /// P4: access off → `HealthCopy.accessOffGuidance`, no ask.
    func testAccessOff_saysTheGuidance_recordsNoAsk() async throws {
        let (executor, seam) = try makeExecutor(.accessOff)
        let result = try await ask(executor)
        XCTAssertEqual(result["status"] as? String, "unavailable")
        XCTAssertEqual(result["message"] as? String, HealthCopy.accessOffGuidance)
        XCTAssertEqual(seam.accessAsks, 0, "no ask while Health access is off")
    }

    /// P4: unavailable → the not-available sentence, no ask.
    func testUnavailable_saysNotAvailable_recordsNoAsk() async throws {
        let (executor, seam) = try makeExecutor(.unavailable)
        let result = try await ask(executor)
        XCTAssertEqual(result["status"] as? String, "unavailable")
        XCTAssertEqual(result["message"] as? String, unavailable)
        XCTAssertEqual(seam.accessAsks, 0, "no ask where Apple Health is not available")
    }

    /// P4: the executor offers exactly `request_health_access` without the Health consent; its schema has no
    /// parameter and decision 10's description, word for word.
    func testAskSchema_noParameters_exactDescription() throws {
        let (executor, _) = try makeExecutor(.connected)
        XCTAssertEqual(executor.schemas.map(\.name), ["request_health_access"])
        let schema = try XCTUnwrap(executor.schemas.first)
        XCTAssertEqual(schema.parametersJSON, #"{"type":"object","properties":{},"additionalProperties":false}"#)
        XCTAssertEqual(schema.description,
                       "Call this when answering needs the user's readiness, sleep, HRV, heart rate or any other Apple Health figure. You cannot read Health data yet: Priority One Workout asks the user for permission on a card, and the Health tools appear only after they allow it. Call it once, with no arguments. Then answer whatever you can from the training log, tell the user in one short sentence what the result's message says, and never guess or estimate a Health figure.")
    }
}
