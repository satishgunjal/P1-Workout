import XCTest
import SwiftData
@testable import FitLog

/// P2 — the tools a request carries (feature "coach-health-readiness", decisions 4 to 6; agent-layer A49, "Health
/// tools", "The loop").
///
/// Through a loop built by `AgentLoop.live` with a counting provider, a write sink and a Health seam: without the
/// Health consent the request's tools are the fourteen read tools, then the write tools, then exactly
/// `request_health_access`; with it, the read and write tools then exactly `get_readiness`, `get_readiness_history`.
/// A loop built with no Health seam carries none of the three in either consent state. The read tools and their order
/// are the same in every case. The workout consent is granted throughout, so every turn starts.
@MainActor
final class AgentHealthToolsLoopTests: XCTestCase {

    /// Records every request; answers with text and completes, so a turn is one request.
    @MainActor private final class CountingProvider: LLMProvider {
        private(set) var requests: [LLMRequest] = []

        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            return AsyncThrowingStream { continuation in
                continuation.yield(.textDelta("An answer."))
                continuation.yield(.usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 0))
                continuation.yield(.completed)
                continuation.finish()
            }
        }
    }

    /// A readiness source that is never expected to be read here.
    @MainActor private final class FakeReadiness: AgentHealthReadinessSource {
        var accessState: ReadinessAccessState = .connected
        var signals: [SignalDisplayState] = []
        var deviations: [SignalDeviation] = []
        var strain: ReadinessStrain = .none
        var trends: ReadinessTrends = .none
        var lastRefreshed: Date?
        var isRefreshing = false
        func refresh() async {}
    }

    private let healthNames = ["request_health_access", "get_readiness", "get_readiness_history"]

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private var readNames: [String] { AgentToolRegistry.schemas.map(\.name) }

    private func writeNames(_ context: ModelContext) -> [String] {
        WriteToolExecutor(context: context, sink: WriteProposalSink()).schemas.map(\.name)
    }

    /// A store with the workout consent granted, and the Health consent as asked.
    private func consent(healthGranted: Bool) -> InMemoryAgentConsentStore {
        let store = InMemoryAgentConsentStore()
        store.setDecision(granted: true, scope: .workout)
        if healthGranted { store.setDecision(granted: true, scope: .health) }
        return store
    }

    /// The tool names of the first request of one turn, through `AgentLoop.live`.
    private func toolNames(context: ModelContext, healthGranted: Bool, withHealthSeam: Bool) async throws -> [String] {
        let provider = CountingProvider()
        let seam = withHealthSeam ? AgentHealthSeam(readiness: FakeReadiness()) : nil
        let loop = AgentLoop.live(context: context, provider: provider, consent: consent(healthGranted: healthGranted),
                                  spendGate: UnlimitedAgentSpendGate(), writeSink: WriteProposalSink(),
                                  health: seam, choice: InMemoryAIProviderChoiceStore())
        let outcome = await loop.perform(userText: "Am I ready to train today?")
        guard case .ran = outcome else {
            XCTFail("the workout-consented turn runs — got \(outcome)")
            return []
        }
        let first = try XCTUnwrap(provider.requests.first, "one request was made")
        return first.tools.map(\.name)
    }

    // MARK: - P2

    /// P2: Health consent not granted → read, write, then exactly `request_health_access`; no figure tool.
    func testHealthNotGranted_requestCarriesOnlyTheAskTool() async throws {
        let context = try makeContext()
        let names = try await toolNames(context: context, healthGranted: false, withHealthSeam: true)

        XCTAssertEqual(names, readNames + writeNames(context) + ["request_health_access"])
        XCTAssertFalse(names.contains("get_readiness"), "no figure tool without the Health consent")
        XCTAssertFalse(names.contains("get_readiness_history"), "no figure tool without the Health consent")
        XCTAssertEqual(readNames.count, 14)
        XCTAssertEqual(Array(names.prefix(14)), readNames, "the read tools first, in their order")
    }

    /// P2: Health consent granted → read, write, then exactly `get_readiness`, `get_readiness_history`; no ask tool.
    func testHealthGranted_requestCarriesTheTwoFigureTools() async throws {
        let context = try makeContext()
        let names = try await toolNames(context: context, healthGranted: true, withHealthSeam: true)

        XCTAssertEqual(names, readNames + writeNames(context) + ["get_readiness", "get_readiness_history"])
        XCTAssertFalse(names.contains("request_health_access"), "never all three at once")
        XCTAssertEqual(readNames.count, 14)
        XCTAssertEqual(Array(names.prefix(14)), readNames, "the read tools first, in their order")
    }

    /// P2: no Health seam → exactly read + write, in either Health consent state.
    func testNoHealthSeam_requestCarriesNoHealthTool_inEitherConsentState() async throws {
        for granted in [false, true] {
            let context = try makeContext()
            let names = try await toolNames(context: context, healthGranted: granted, withHealthSeam: false)

            XCTAssertEqual(names, readNames + writeNames(context), "Health consent granted: \(granted)")
            for name in healthNames {
                XCTAssertFalse(names.contains(name), "\(name) absent without a seam (granted: \(granted))")
            }
            XCTAssertEqual(readNames.count, 14)
            XCTAssertEqual(Array(names.prefix(14)), readNames, "the read tools first, in their order")
        }
    }

    /// P2: each Health schema's description and parameters, exactly.
    func testHealthSchemas_exactDescriptionsAndParameters() throws {
        let noParameters = #"{"type":"object","properties":{},"additionalProperties":false}"#

        XCTAssertEqual(AgentHealthSchemas.requestHealthAccess.name, "request_health_access")
        XCTAssertEqual(AgentHealthSchemas.requestHealthAccess.parametersJSON, noParameters)
        XCTAssertEqual(AgentHealthSchemas.requestHealthAccess.description,
                       "Call this when answering needs the user's readiness, sleep, HRV, heart rate or any other Apple Health figure. You cannot read Health data yet: Priority One Workout asks the user for permission on a card, and the Health tools appear only after they allow it. Call it once, with no arguments. Then answer whatever you can from the training log, tell the user in one short sentence what the result's message says, and never guess or estimate a Health figure.")

        XCTAssertEqual(AgentHealthSchemas.getReadiness.name, "get_readiness")
        XCTAssertEqual(AgentHealthSchemas.getReadiness.parametersJSON, noParameters)
        XCTAssertEqual(AgentHealthSchemas.getReadiness.description,
                       "Today's readiness exactly as Priority One Workout's Readiness screen shows it: the headline (a verdict — Ready to train, Take it easier or Rest today — or why there is none yet), the reasons with their figures, the suggestion, notes, signs of strain over the last few nights, the training context, and each of the nine signals with last night's (or yesterday's) value and the user's usual. Use it for any question about today's recovery, sleep last night, HRV, resting heart rate or whether to train. Every figure is computed by the app and already in the user's units: repeat them as given, never convert or recompute, and never derive a score. `readAt` says when Priority One Workout last read Apple Health. Priority One Workout reads Apple Health again by itself after this call and tells the user if anything changed, so do not call this tool twice in one turn and do not promise to check again. `unavailable` carries a message to pass on. For earlier days use get_readiness_history.")

        XCTAssertEqual(AgentHealthSchemas.getReadinessHistory.name, "get_readiness_history")
        XCTAssertEqual(AgentHealthSchemas.getReadinessHistory.parametersJSON,
                       #"{"type":"object","properties":{"days":{"type":"integer","minimum":1,"maximum":90,"description":"How many days back from today to list, today included."}},"required":["days"],"additionalProperties":false}"#)
        XCTAssertEqual(AgentHealthSchemas.getReadinessHistory.description,
                       "What Priority One Workout's Readiness card showed on past days, newest first: each day's date, headline, reasons with their figures, notes and signs of strain, plus `verdictCounts` for the range. Use it for questions about earlier days or patterns over days (for example which days were Take it easier, or how often HRV was low). Only days with a stored record are listed; `daysWithRecord` says how many of the `days` asked have one — never treat a missing day as a good or a bad day. A day holds figures only for the signals that counted or were noted that day, not every signal's value. `restingHeartRate` \"daily\" marks an older record whose resting heart rate was Apple's daily value, not the asleep value. Figures are computed by the app: repeat them as given.")
    }
}
