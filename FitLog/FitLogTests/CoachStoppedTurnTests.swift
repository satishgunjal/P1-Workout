import XCTest
import SwiftData
@testable import FitLog

/// Coach's screen for a stopped answer (`docs/features/coach.md` "The screen: states, streaming and markdown"):
/// the EMPTY STOP — a `degraded` turn with nothing to show — gets its own line and puts a typed question back with a
/// second line; a stop with text keeps the partial-answer line and joins the conversation; in a debug build a line
/// names which limit stopped the turn (P8–P11).
///
/// Through a REAL `CoachModel` over an in-memory store, with a scripted stub provider of this file's own. NO live
/// network, no real key. Only non-retryable failures are used (the decoded out-of-credit error), because
/// `AgentLoop.live` backs off for real on retryable ones.
@MainActor
final class CoachStoppedTurnTests: XCTestCase {

    // MARK: - Stubs

    /// Answers each request with the step `steps(index)` gives for it (0-based), after an optional delay.
    @MainActor private final class StubProvider: LLMProvider {
        enum Step {
            case events([LLMEvent])   // yield these, then finish
            case fail(Error)          // finish the stream with this error
            case stall                // hang → the turn stays running
        }
        private let steps: (Int) -> Step
        private let delayNanoseconds: UInt64
        private(set) var requests: [LLMRequest] = []

        init(delayNanoseconds: UInt64 = 0, _ steps: @escaping (Int) -> Step) {
            self.delayNanoseconds = delayNanoseconds
            self.steps = steps
        }

        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            let step = steps(requests.count)
            requests.append(request)
            let delay = delayNanoseconds
            return AsyncThrowingStream<LLMEvent, Error> { c in
                let task = Task {
                    if delay > 0 { try? await Task.sleep(nanoseconds: delay) }
                    switch step {
                    case .events(let events):
                        for e in events { c.yield(e) }
                        c.finish()
                    case .fail(let error):
                        c.finish(throwing: error)
                    case .stall:
                        try? await Task.sleep(nanoseconds: 60_000_000_000)
                        c.finish()
                    }
                }
                c.onTermination = { _ in task.cancel() }
            }
        }
    }

    /// A spend gate of the test's own: not at the cap until `atCap` is flipped.
    private final class FlippableGate: AgentSpendGate {
        var atCap = false
        func isAtCap() -> Bool { atCap }
        func capMessage() -> String { "Coach is paused — you've reached this month's limit." }
    }

    // MARK: - Harness

    private let question = "How did my last session go?"
    /// A real read tool `AgentLoop.live` offers (`AgentToolRegistry`); it takes no arguments.
    private let readTool = "list_routines"
    private var smallUsage: LLMEvent { .usage(inputTokens: 1200, outputTokens: 300, reasoningTokens: 80) }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore(); c.setDecision(granted: true, scope: .workout); return c
    }

    /// `gate` nil = a gate never at the cap (resolved in the body, the main-actor default-argument convention).
    private func model(_ ctx: ModelContext, provider: LLMProvider, gate: FlippableGate? = nil) -> CoachModel {
        CoachModel(context: ctx, consent: granted(), makeProvider: { provider }, spendGate: gate ?? FlippableGate())
    }

    /// Poll the main actor until `condition` holds or the budget runs out.
    private func wait(_ seconds: Double = 10, until condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    /// The out-of-credit stream event a device received (nested shape), message replaced; decoded by the REAL decoder.
    private static let outOfCreditLine =
        #"data: {"type":"error","error":{"type":"insufficient_quota","code":"credit_balance_exhausted","message":"(fixture)","param":null},"sequence_number":2}"#

    /// The (non-retryable) error the real decoder throws for that line.
    private func outOfCreditError() throws -> Error {
        struct DecoderDidNotThrow: Error {}
        do { _ = try ResponsesStreamDecoder.events(forSSELine: Self.outOfCreditLine) } catch { return error }
        XCTFail("the decoder must throw for the out-of-credit line")
        throw DecoderDidNotThrow()
    }

    /// A reply with no text, ordinary usage, cut at the reply limit.
    private var emptyCutReply: StubProvider.Step { .events([smallUsage, .outputLimitReached, .completed]) }

    /// Sends `text` and waits for the turn to leave `running`.
    private func send(_ m: CoachModel, _ text: String) async {
        m.input = text
        m.sendTapped()
        await wait { m.phase != .running }
    }

    // MARK: - P8. The empty stop puts the question back

    func testEmptyStop_putsTheQuestionBack_withTheTwoLines() async throws {
        let ctx = try makeContext()
        let m = model(ctx, provider: StubProvider { _ in self.emptyCutReply })
        m.input = "  How did my last session go?  "
        m.sendTapped()
        XCTAssertEqual(m.input, "", "send empties the field, as before")
        await wait { m.phase == .degraded }

        XCTAssertEqual(m.phase, .degraded)
        XCTAssertEqual(m.reason, "Coach stopped before it could answer.")
        XCTAssertEqual(m.reasonFollowUp, "Your question is back in the box — try asking for less at once.")
        XCTAssertEqual(m.input, "How did my last session go?", "the (trimmed) question is back in the box")
        XCTAssertTrue(m.thread.isEmpty, "an empty stop adds no exchange to the conversation")
        XCTAssertNil(m.pendingUserText)
    }

    // MARK: - P9. The empty stop never overwrites newer text

    func testEmptyStop_neverOverwritesTextTypedDuringTheTurn() async throws {
        let ctx = try makeContext()
        let m = model(ctx, provider: StubProvider(delayNanoseconds: 300_000_000) { _ in self.emptyCutReply })
        m.input = question
        m.sendTapped()
        m.input = "a newer question"            // typed while the turn is running
        await wait { m.phase == .degraded }

        XCTAssertEqual(m.input, "a newer question", "the user's own newer text wins")
        XCTAssertEqual(m.reason, "Coach stopped before it could answer.")
        XCTAssertNil(m.reasonFollowUp, "no second line when the question was not put back")
    }

    // MARK: - P10. A stop with text is as before

    func testStopWithText_keepsThePartialLine_andJoinsTheConversation() async throws {
        let ctx = try makeContext()
        let m = model(ctx, provider: StubProvider { _ in
            .events([.textDelta("Your last session "), self.smallUsage, .outputLimitReached, .completed])
        })
        m.input = question
        m.sendTapped()
        await wait { m.phase == .degraded }

        XCTAssertEqual(m.phase, .degraded)
        XCTAssertEqual(m.reason, "Stopped before finishing — this is the partial answer.")
        XCTAssertEqual(m.input, "", "nothing is put back: the question is in the conversation")
        XCTAssertNil(m.reasonFollowUp, "no second line")
        XCTAssertEqual(m.thread.count, 1, "the exchange joined the conversation")
        XCTAssertEqual(m.thread.first?.userText, "How did my last session go?")
        XCTAssertTrue(m.thread.first?.answer.contains("Your last session") ?? false,
                      "the exchange keeps its text — got \(m.thread.first?.answer ?? "nil")")
    }

    // MARK: - P11. The debug line names the cause (debug builds)

    #if DEBUG
    func testDebugLine_stepLimit() async throws {
        let ctx = try makeContext()
        let provider = StubProvider { i in
            .events([.toolCall(id: "call_\(i)", name: self.readTool, argumentsJSON: "{}"),
                     .usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 0), .completed])
        }
        let m = model(ctx, provider: provider)
        await send(m, question)

        let offered = provider.requests.first?.tools.map(\.name) ?? []
        XCTAssertTrue(offered.contains(readTool), "the tool asked for is a real read tool the loop offers — \(offered)")
        XCTAssertEqual(provider.requests.count, AgentLoop.maxIterations, "every allowed round asked for a tool")
        XCTAssertEqual(m.phase, .degraded)
        XCTAssertEqual(m.stopCauseDebugLine, "Debug: stopped by the step limit (10).")
    }

    func testDebugLine_tokenBudget() async throws {
        let ctx = try makeContext()
        let provider = StubProvider { i in
            .events([.toolCall(id: "call_\(i)", name: self.readTool, argumentsJSON: "{}"),
                     .usage(inputTokens: AgentLoop.tokenBudgetPerTurn, outputTokens: 1, reasoningTokens: 0),
                     .completed])
        }
        let m = model(ctx, provider: provider)
        await send(m, question)

        XCTAssertEqual(provider.requests.count, 1, "the budget stopped the turn after its first round")
        XCTAssertEqual(m.phase, .degraded)
        XCTAssertEqual(m.stopCauseDebugLine, "Debug: stopped by the token budget (300,000).")
    }

    func testDebugLine_replyLength() async throws {
        let ctx = try makeContext()
        let m = model(ctx, provider: StubProvider { _ in self.emptyCutReply })
        await send(m, question)

        XCTAssertEqual(m.phase, .degraded)
        XCTAssertEqual(m.stopCauseDebugLine, "Debug: stopped by the reply length limit (16,000).")
    }

    func testDebugLine_noneAfterACompletedTurn() async throws {
        let ctx = try makeContext()
        let m = model(ctx, provider: StubProvider { _ in
            .events([.textDelta("Your last session went well."), self.smallUsage, .completed])
        })
        await send(m, question)

        XCTAssertEqual(m.phase, .completed)
        XCTAssertNil(m.stopCauseDebugLine)
    }

    func testDebugLine_noneAfterAFailedTurn() async throws {
        let ctx = try makeContext()
        let error = try outOfCreditError()
        let m = model(ctx, provider: StubProvider { _ in .fail(error) })
        await send(m, question)

        XCTAssertEqual(m.phase, .failed)
        XCTAssertNil(m.stopCauseDebugLine)
    }

    func testDebugLine_noneAfterACapBlockedSend() async throws {
        let ctx = try makeContext()
        let gate = FlippableGate()
        let m = model(ctx, provider: StubProvider { _ in self.emptyCutReply }, gate: gate)
        await send(m, question)
        XCTAssertEqual(m.stopCauseDebugLine, "Debug: stopped by the reply length limit (16,000).",
                       "precondition: the reply-limit stop shows its line")

        gate.atCap = true
        await send(m, "And the one before?")

        XCTAssertEqual(m.phase, .degraded)
        XCTAssertEqual(m.reason, "Coach is paused — you've reached this month's limit.")
        XCTAssertNil(m.stopCauseDebugLine, "a send blocked by the monthly limit shows no debug line")
    }

    func testDebugLine_clearedWhenTheNextTurnStarts() async throws {
        let ctx = try makeContext()
        let provider = StubProvider { i in i == 0 ? self.emptyCutReply : .stall }
        let m = model(ctx, provider: provider)
        await send(m, question)
        XCTAssertEqual(m.stopCauseDebugLine, "Debug: stopped by the reply length limit (16,000).",
                       "precondition: the reply-limit stop shows its line")

        m.input = "And the one before?"
        m.sendTapped()
        XCTAssertEqual(m.phase, .running)
        XCTAssertNil(m.stopCauseDebugLine, "the line is gone once the next turn starts")
        XCTAssertNil(m.reason)

        m.cancel()
        await wait { m.phase != .running }
    }
    #endif
}
