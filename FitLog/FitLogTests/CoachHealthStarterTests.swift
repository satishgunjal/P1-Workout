import XCTest
import SwiftData
@testable import FitLog

/// P20 — the Health starter in Coach's empty state, through the model (feature "coach-health-readiness", decision 38;
/// coach.md "The empty state and starters").
///
/// With the readiness source `connected`, ASK lists the catalogue's two and then "Am I ready to train today?", and
/// tapping it fills the field with exactly that text; in every other state ASK lists the first two only. ANALYSE and
/// PLAN are the catalogue's in every state, there are still three groups, and `CoachStarters.all` still holds six.
///
/// Each model is built with an in-memory store, a provider that only counts (no starter test sends anything), and a
/// fake readiness source whose state the test sets. No network, no key, no real Health data.
@MainActor
final class CoachHealthStarterTests: XCTestCase {

    // MARK: - Stubs

    /// Counts requests; answers "ok" if one ever arrives. These tests never send.
    @MainActor private final class CountingProvider: LLMProvider {
        private(set) var requests = 0
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests += 1
            return AsyncThrowingStream<LLMEvent, Error> { continuation in
                continuation.yield(.textDelta("ok"))
                continuation.yield(.completed)
                continuation.finish()
            }
        }
    }

    /// A readiness source whose access state the test sets; nothing to read.
    @MainActor private final class FakeReadiness: AgentHealthReadinessSource {
        var accessState: ReadinessAccessState
        var signals: [SignalDisplayState] = []
        var deviations: [SignalDeviation] = []
        var strain: ReadinessStrain = .none
        var trends: ReadinessTrends = .none
        var lastRefreshed: Date?
        var isRefreshing = false
        init(_ state: ReadinessAccessState) { accessState = state }
        func refresh() async {}
    }

    /// No clear-conversation cutoff, without reading the real one.
    private struct NoCutoff: ConversationCutoffStore {
        func cutoff() -> Date? { nil }
        func setCutoff(_ date: Date) {}
    }

    // MARK: - Harness

    private let healthID = "ask-ready-today"
    private let healthPrompt = "Am I ready to train today?"
    private let askPrompts = ["How did my last session go?", "What did I train last week?"]
    private let analysePrompts = ["Is my squat getting stronger over the last 3 months?",
                                  "Do my session notes match how I actually performed?"]
    private let planPrompts = ["What should I focus on in my next session?",
                               "Which exercises have stalled, and what would you change?"]
    private let notConnectedStates: [ReadinessAccessState] = [.notConnected, .accessOff, .loading, .unavailable]
    private let allStates: [ReadinessAccessState] = [.connected, .notConnected, .accessOff, .loading, .unavailable]

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// A model on `source`, with `provider` (nil = a fresh counting one).
    private func model(_ source: FakeReadiness, provider: CountingProvider? = nil) throws -> CoachModel {
        let provider = provider ?? CountingProvider()
        return CoachModel(context: try makeContext(), consent: InMemoryAgentConsentStore(),
                          makeProvider: { provider }, cutoffStore: NoCutoff(), spendGate: UnlimitedAgentSpendGate(),
                          healthReadiness: source)
    }

    private func allListed(_ m: CoachModel) -> [CoachStarter] {
        CoachStarter.Group.allCases.flatMap { m.starters(in: $0) }
    }

    // MARK: - Connected

    /// PLANT: drop the Health starter from ASK, or put it first → RED.
    func testConnected_askListsThreeInOrder() throws {
        let m = try model(FakeReadiness(.connected))
        let ask = m.starters(in: .ask)
        XCTAssertEqual(ask.map(\.id), ["ask-last-session", "ask-last-week", healthID])
        XCTAssertEqual(ask.map(\.prompt), askPrompts + [healthPrompt])
        XCTAssertTrue(ask.allSatisfy { $0.group == .ask }, "every ASK starter belongs to ASK")
    }

    /// PLANT: give the starter a different prompt, or fill the field with something else → RED.
    func testTappingTheHealthStarter_fillsTheFieldExactly() throws {
        let provider = CountingProvider()
        let m = try model(FakeReadiness(.connected), provider: provider)
        let ask = m.starters(in: .ask)
        XCTAssertEqual(ask.count, 3)
        guard ask.count == 3 else { return }
        XCTAssertEqual(m.input, "", "the field starts empty")
        m.tapStarter(ask[2])
        XCTAssertEqual(m.input, healthPrompt, "the field holds exactly the starter's prompt")
        XCTAssertEqual(m.phase, .idle, "a tap only fills the field — nothing is sent")
        XCTAssertEqual(provider.requests, 0, "the provider received nothing")
    }

    // MARK: - Not connected

    /// PLANT: show the Health starter in any state but `connected` → RED.
    func testNotConnectedStates_askListsTheFirstTwoOnly() throws {
        for state in notConnectedStates {
            let m = try model(FakeReadiness(state))
            XCTAssertEqual(m.starters(in: .ask).map(\.prompt), askPrompts, "\(state): ASK lists the first two only")
            XCTAssertFalse(allListed(m).contains { $0.id == healthID }, "\(state): no group lists the Health starter")
        }
    }

    // MARK: - ANALYSE, PLAN and the catalogue

    /// PLANT: put the Health starter in ANALYSE or PLAN, or change either list → RED.
    func testAnalyseAndPlan_unchanged_inEveryState() throws {
        for state in allStates {
            let m = try model(FakeReadiness(state))
            XCTAssertEqual(m.starters(in: .analyse), CoachStarters.starters(in: .analyse), "\(state): ANALYSE")
            XCTAssertEqual(m.starters(in: .plan), CoachStarters.starters(in: .plan), "\(state): PLAN")
            XCTAssertEqual(m.starters(in: .analyse).map(\.prompt), analysePrompts, "\(state): ANALYSE's prompts")
            XCTAssertEqual(m.starters(in: .plan).map(\.prompt), planPrompts, "\(state): PLAN's prompts")
        }
    }

    /// PLANT: add the Health starter to `CoachStarters.all`, or add a fourth group → RED.
    func testCatalogue_stillSix_andThreeGroups() {
        XCTAssertEqual(CoachStarters.all.count, 6, "the catalogue still holds six")
        XCTAssertFalse(CoachStarters.all.contains { $0.id == healthID }, "the Health starter is outside the catalogue")
        XCTAssertEqual(CoachStarter.Group.allCases, [.ask, .analyse, .plan], "still exactly three groups")
    }

    // MARK: - Live

    /// PLANT: read the state once at init and keep it → RED.
    func testStarters_followTheSourceAfterInit() throws {
        let source = FakeReadiness(.notConnected)
        let m = try model(source)
        XCTAssertEqual(m.starters(in: .ask).count, 2, "not connected: two")

        source.accessState = .connected
        XCTAssertEqual(m.starters(in: .ask).map(\.id), ["ask-last-session", "ask-last-week", healthID],
                       "connected: three")

        source.accessState = .accessOff
        XCTAssertEqual(m.starters(in: .ask).map(\.prompt), askPrompts, "access off: two again")
    }
}
