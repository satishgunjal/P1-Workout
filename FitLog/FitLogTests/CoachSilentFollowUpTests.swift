import XCTest
import SwiftData
@testable import FitLog

/// P13 — A FOLLOW-UP WITH NOTHING TO SAY SHOWS NOTHING (feature "Coach finds things, calculates, and talks better",
/// decision 17; docs/features/coach.md "Continuations as the user sees them"). Through the REAL `CoachModel` →
/// `AgentLoop.live` path: a typed turn puts up a `log_set` card, the card is confirmed with `confirmWrite` (which starts
/// the one follow-up turn, no card being left waiting), and the follow-up's reply has no text and no tool call. After it
/// settles the conversation holds the same exchanges, no line is shown, and the phase is `completed`.
///
/// In-memory SwiftData; a queue-scripted, request-recording provider; a fake readiness source; no cutoff store; an
/// unlimited spend gate. NO live network (LOCKED #5).
@MainActor
final class CoachSilentFollowUpTests: XCTestCase {
    /// This test's own recordings and safety-copy folders ((ga)), handed to the model's confirm.
    private var sandbox: TestSandbox!
    override func setUpWithError() throws {
        try super.setUpWithError()
        sandbox = try makeTestSandbox()
    }

    // MARK: - Stubs

    @MainActor final class QueueProvider: LLMProvider {
        var scripts: [[LLMEvent]] = []
        private(set) var requests: [LLMRequest] = []
        var sendCount: Int { requests.count }
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            let events = scripts.isEmpty ? [LLMEvent.textDelta("ok"), .completed] : scripts.removeFirst()
            return AsyncThrowingStream<LLMEvent, Error> { c in
                let t = Task { for e in events { c.yield(e) }; c.finish() }
                c.onTermination = { _ in t.cancel() }
            }
        }
    }

    /// Apple Health connected, with nothing to read: this test never reaches a figure.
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

    /// No clear-conversation cutoff, without reading the real one.
    private struct NoCutoff: ConversationCutoffStore {
        func cutoff() -> Date? { nil }
        func setCutoff(_ date: Date) {}
    }

    // MARK: - Harness

    private let benchKey = "bench_press|angle=flat|equipment=barbell"

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore(); c.setDecision(granted: true, scope: .workout); return c
    }

    /// Returns as soon as the provider holds `requests` requests and the turn is no longer running — a turn's phase
    /// leaves `running` only in `settle`, after its last request. Polls; the deadline is generous so a slow machine
    /// never fails it, and a missed deadline FAILS the test, naming what it waited for.
    private func settled(_ m: CoachModel, _ provider: QueueProvider, requests: Int,
                         file: StaticString = #filePath, line: UInt = #line) async {
        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline {
            if provider.sendCount >= requests && m.phase != .running { return }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("the turn never settled after \(requests) requests (sent \(provider.sendCount), phase \(m.phase))",
                file: file, line: line)
    }

    // MARK: - P13

    /// PLANT: append an exchange for a turn with no text and no card, or show a line for it → RED.
    func testFollowUpWithNoTextAndNoCard_showsNothing_phaseCompleted() async throws {
        let ctx = try makeContext()
        let session = WorkoutSession(dayKey: DateFormatter.localDayKey(from: Date()))   // ACTIVE
        ctx.insert(session); try ctx.save()
        let provider = QueueProvider()
        let logSet = "{\"sessionId\":\"\(session.id.uuidString)\",\"exerciseId\":\"bench_press\","
            + "\"variationKey\":\"\(benchKey)\",\"reps\":5,\"load\":60,\"loadUnit\":\"kg\"}"
        provider.scripts = [
            [.toolCall(id: "call-1", name: "log_set", argumentsJSON: logSet), .completed],   // the typed turn: a card
            [.completed],                                                                   // …and nothing more
            [.completed],                                                                   // the follow-up: nothing
        ]
        let m = CoachModel(context: ctx, consent: granted(), makeProvider: { provider }, cutoffStore: NoCutoff(),
                           spendGate: UnlimitedAgentSpendGate(), audioDirectoryOverride: sandbox.audio,
                           healthReadiness: FakeReadiness())

        // The typed turn puts up ONE log_set card: the thread holds one exchange holding it.
        m.input = "log bench 60 kg for 5"
        m.sendTapped()
        await settled(m, provider, requests: 2)
        XCTAssertEqual(m.phase, .completed, "sanity: the typed turn completed")
        XCTAssertEqual(m.thread.count, 1, "sanity: one exchange")
        let exchange = try XCTUnwrap(m.thread.first)
        XCTAssertEqual(exchange.proposals.count, 1, "sanity: one card")
        let card = try XCTUnwrap(exchange.proposals.first)
        XCTAssertEqual(card.command, .logSet)
        XCTAssertEqual(card.state, .pending, "sanity: the card waits for Confirm")
        let idsBefore = m.thread.map(\.id)

        // Confirm: the set is saved and, no card being left waiting, the one follow-up turn starts.
        m.confirmWrite(exchange.id, card.id)
        XCTAssertEqual(m.phase, .running, "Confirm started the follow-up turn")
        await settled(m, provider, requests: 3)

        XCTAssertEqual(provider.sendCount, 3, "exactly one follow-up request")
        XCTAssertEqual(m.thread.map(\.id), idsBefore, "the same exchanges: none joined for a silent follow-up")
        XCTAssertEqual(m.thread.count, 1)
        XCTAssertNil(m.reason, "no line")
        XCTAssertNil(m.reasonFollowUp, "no second line")
        XCTAssertEqual(m.phase, .completed)
        XCTAssertEqual(m.thread.first?.proposals.first?.state, .confirmed(verb: "Logged"),
                       "the card's own confirmed line is the confirmation")
        XCTAssertEqual(try ModelContext(ctx.container).fetchCount(FetchDescriptor<WorkoutSet>()), 1, "the set is saved")
    }
}
