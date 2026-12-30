import XCTest
import SwiftData
@testable import FitLog

/// P14 — A STOPPED QUESTION COMES BACK (`docs/features/coach.md` "Sending, stopping and input focus"). The user's stop
/// ends the turn `cancelled`: a typed turn stopped before any text gets its question back in a blank field with the
/// line "Stopped — your question is back in the box.", or keeps newer text with the line "Stopped."; a stop after text
/// keeps the partial answer with "Stopped before finishing — this is the partial answer."; a stopped follow-up the app
/// started that left nothing shows no line. A cancelled turn that leaves the input empty, or one that overwrites newer
/// text, turns this RED.
///
/// Through a REAL `CoachModel` over an in-memory store, with a stub provider of this file's own that records requests.
/// NO live network, no real key. Every stop is made only after the stub has received its request, so it is
/// deterministic: the turn is in the provider's stream, never before it.
@MainActor
final class CoachStoppedQuestionBackTests: XCTestCase {

    // MARK: - Stub

    /// Answers every request by yielding `prefix` (nothing when empty), then hanging until it is cancelled.
    @MainActor private final class HangingProvider: LLMProvider {
        private let prefix: [LLMEvent]
        private(set) var requests: [LLMRequest] = []

        init(_ prefix: [LLMEvent] = []) { self.prefix = prefix }

        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            let prefix = self.prefix
            return AsyncThrowingStream<LLMEvent, Error> { c in
                let task = Task {
                    for e in prefix { c.yield(e) }
                    try? await Task.sleep(nanoseconds: 60_000_000_000)   // hang → the turn stays running
                    c.finish()
                }
                c.onTermination = { _ in task.cancel() }
            }
        }
    }

    /// A spend gate never at the cap.
    private final class OpenGate: AgentSpendGate {
        func isAtCap() -> Bool { false }
        func capMessage() -> String { "Coach is paused — you've reached this month's limit." }
    }

    // MARK: - Harness

    private let question = "How did my last session go?"

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore(); c.setDecision(granted: true, scope: .workout); return c
    }

    private func model(_ ctx: ModelContext, provider: LLMProvider) -> CoachModel {
        CoachModel(context: ctx, consent: granted(), makeProvider: { provider }, spendGate: OpenGate())
    }

    /// Poll the main actor until `condition` holds or the budget runs out.
    private func wait(_ seconds: Double = 10, until condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    // MARK: - P14 (a). Stopped before any text: the question comes back

    /// Proves a typed turn stopped before any text puts its (trimmed) question back in the blank field with its exact
    /// line, adds nothing to the conversation and shows no second line and no debug line.
    func testStopBeforeText_putsTheQuestionBack_withItsLine() async throws {
        let ctx = try makeContext()
        let provider = HangingProvider()
        let m = model(ctx, provider: provider)
        m.input = "  How did my last session go?  "
        m.sendTapped()
        XCTAssertEqual(m.input, "", "send empties the field")
        await wait { provider.requests.count == 1 }
        XCTAssertEqual(provider.requests.count, 1, "precondition: the stub received the request")
        XCTAssertEqual(m.phase, .running, "precondition: the turn is running")

        m.sendTapped()   // the stop control
        await wait { m.phase != .running }

        XCTAssertEqual(m.phase, .cancelled)
        XCTAssertEqual(m.input, "How did my last session go?", "the (trimmed) question is back in the box")
        XCTAssertEqual(m.reason, "Stopped — your question is back in the box.")
        XCTAssertNil(m.reasonFollowUp, "one line only")
        XCTAssertTrue(m.thread.isEmpty, "a stop with nothing to show adds no exchange to the conversation")
        XCTAssertNil(m.pendingUserText)
        #if DEBUG
        XCTAssertNil(m.stopCauseDebugLine, "no limit stopped this turn — the user did")
        #endif
    }

    // MARK: - P14 (b). Newer text typed meanwhile is kept

    /// Proves a stop never overwrites text typed since send: the field keeps the newer text and the line is "Stopped.".
    func testStopBeforeText_withNewerText_keepsItAndSaysStopped() async throws {
        let ctx = try makeContext()
        let provider = HangingProvider()
        let m = model(ctx, provider: provider)
        m.input = question
        m.sendTapped()
        await wait { provider.requests.count == 1 }
        XCTAssertEqual(provider.requests.count, 1, "precondition: the stub received the request")
        m.input = "a newer question"   // typed while the turn is running

        m.sendTapped()   // the stop control
        await wait { m.phase != .running }

        XCTAssertEqual(m.phase, .cancelled)
        XCTAssertEqual(m.input, "a newer question", "the user's own newer text wins")
        XCTAssertEqual(m.reason, "Stopped.")
        XCTAssertNil(m.reasonFollowUp)
        XCTAssertTrue(m.thread.isEmpty, "the stopped question did not join the conversation")
    }

    // MARK: - P14 (c). Stopped after text: the partial answer stays, with its line

    /// Proves a stop after text arrived keeps that text in the conversation with the partial-answer line and puts
    /// nothing back in the field.
    func testStopAfterText_keepsThePartialAnswerWithItsLine() async throws {
        let ctx = try makeContext()
        let provider = HangingProvider([.textDelta("Your last session ")])
        let m = model(ctx, provider: provider)
        m.input = question
        m.sendTapped()
        await wait { provider.requests.count == 1 && m.answer.contains("Your last session") }
        XCTAssertTrue(m.answer.contains("Your last session"), "precondition: the text is streaming — got \(m.answer)")

        m.cancel()
        await wait { m.phase != .running }

        XCTAssertEqual(m.phase, .cancelled)
        XCTAssertEqual(m.reason, "Stopped before finishing — this is the partial answer.")
        XCTAssertNil(m.reasonFollowUp)
        XCTAssertEqual(m.thread.count, 1, "the exchange joined the conversation")
        XCTAssertEqual(m.thread.first?.userText, "How did my last session go?")
        XCTAssertTrue(m.thread.first?.answer.contains("Your last session") ?? false,
                      "the exchange keeps its text — got \(m.thread.first?.answer ?? "nil")")
        XCTAssertEqual(m.input, "", "nothing is put back: the question is in the conversation")
    }

    // MARK: - P14 (d). A stopped follow-up that left nothing shows nothing

    /// Proves a follow-up the app started (no question) that is stopped before anything shows leaves no line, no second
    /// line, nothing in the conversation and the field untouched.
    func testStoppedFollowUp_leavingNothing_showsNoLine() async throws {
        let ctx = try makeContext()
        let provider = HangingProvider()
        let m = model(ctx, provider: provider)
        m.startHealthContinuation("The user allowed Apple Health. Continue the request.", afterTap: true)
        await wait { provider.requests.count == 1 }
        XCTAssertEqual(provider.requests.count, 1, "precondition: the stub received the request")
        XCTAssertEqual(m.phase, .running, "precondition: the follow-up is running")

        m.cancel()
        await wait { m.phase != .running }

        XCTAssertEqual(m.phase, .cancelled)
        XCTAssertNil(m.reason, "a stopped follow-up that left nothing shows no line")
        XCTAssertNil(m.reasonFollowUp)
        XCTAssertTrue(m.thread.isEmpty)
        XCTAssertEqual(m.input, "", "the field is untouched")
    }
}
