import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.1 Build E — the loop wired to the real tool registry. No live network (LOCKED #5): a
/// scripted stub provider drives the loop while the REAL `AgentToolRegistry` executes over an
/// in-memory store.
@MainActor
final class AgentLoopRegistryTests: XCTestCase {

    /// Replays scripted event sequences and captures every request (to inspect the sent tools + the
    /// threaded tool results). An actor → Sendable, satisfies the async `LLMProvider` requirement.
    @MainActor private final class ScriptedProvider: LLMProvider {
        private let steps: [[LLMEvent]]
        private var index = 0
        private(set) var requests: [LLMRequest] = []
        init(_ steps: [[LLMEvent]]) { self.steps = steps }
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            let events = steps[Swift.min(index, steps.count - 1)]
            index += 1
            return AsyncThrowingStream { continuation in
                for event in events { continuation.yield(event) }
                continuation.finish()
            }
        }
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func seedOneFinishedSession(_ ctx: ModelContext) throws {
        let started = Date().addingTimeInterval(-3 * 86_400)
        let s = WorkoutSession(startedAt: started, finishedAt: started.addingTimeInterval(3_000),
                               dayKey: DateFormatter.localDayKey(from: started), status: "finished",
                               lastInteractionAt: started, bodyweightKg: 80)
        ctx.insert(s)
        ctx.insert(WorkoutSet(sessionID: s.id, exerciseID: "bench_press",
                              variationKey: "bench_press|angle=flat|equipment=barbell",
                              externalLoadKg: 60, reps: 8, orderIndex: 0))
        try ctx.save()
    }

    private func toolResults(_ request: LLMRequest) -> [(callID: String, output: String)] {
        request.messages.compactMap { message in
            if case .toolResult(let callID, let output) = message.kind { return (callID, output) }
            return nil
        }
    }

    /// The `workout` scope granted at the current version — these tests are about registry wiring, not
    /// the gate, so they run through the (now sole) `perform` entry with consent present.
    private func grantedConsent() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore()
        c.setDecision(granted: true, scope: .workout)
        return c
    }

    /// Drive a turn through the consent-gated `perform` (the core is `private`) and return the turn.
    private func runGated(_ loop: AgentLoop, _ userText: String,
                          file: StaticString = #filePath, line: UInt = #line) async throws -> AgentTurn {
        switch await loop.perform(userText: userText) {
        case .ran(let turn): return turn
        case .consentRequired(let scope):
            XCTFail("consent unexpectedly required for scope '\(scope)'", file: file, line: line)
            throw ConsentUnexpectedlyRequired()
        case .capReached(let message):
            // No spend gate is wired here, so the default is unlimited; a block is a gate defect.
            XCTFail("spend cap unexpectedly blocked the turn: \(message)", file: file, line: line)
            throw ConsentUnexpectedlyRequired()
        }
    }
    private struct ConsentUnexpectedlyRequired: Error {}

    // MARK: - Schemas come from the registry (one source of truth)

    func testLoopSendsTheRegistrysSchemas() async throws {
        let ctx = try makeContext()
        let provider = ScriptedProvider([[.textDelta("done"), .usage(inputTokens: 1, outputTokens: 1, reasoningTokens: 0), .completed]])
        // No `tools:` override → the loop sources them from the registry.
        let loop = AgentLoop(provider: provider, toolExecutor: AgentToolRegistry(context: ctx), context: ctx, consent: grantedConsent())

        _ = try await runGated(loop, "hi")

        let requests = provider.requests
        let sentNames = requests.first?.tools.map { $0.name } ?? []
        XCTAssertEqual(sentNames, AgentToolRegistry.schemas.map { $0.name }, "loop sends exactly the registry's schemas, in order")
        // The full set the loop must offer. Build 7b added list_routines + list_exercise_library, Build 7c
        // added get_personal_records + get_settings to the Build D five, and Build 7e added resolve_exercise
        // — each grew the list by exactly the tools its one concern introduced, all attributable. Feature
        // "coach-figures-from-the-app" added get_body_weight, and feature "coach-finds-things-and-talks" added
        // calculate, find_workouts and resolve_routine: fourteen read tools.
        XCTAssertEqual(sentNames.count, 14, "fourteen read tools")
        XCTAssertEqual(Set(sentNames),
                       ["list_exercises", "get_training_summary", "get_noted_sessions",
                        "get_session_detail", "get_variation_trend",
                        "list_routines", "list_exercise_library",
                        "get_personal_records", "get_settings", "resolve_exercise",
                        "get_body_weight", "calculate", "find_workouts", "resolve_routine"])
    }

    // MARK: - A tool call routes to the right tool and threads back

    func testToolCallRoutesThroughRegistry_andThreadsResultBack() async throws {
        let ctx = try makeContext()
        try seedOneFinishedSession(ctx)
        let provider = ScriptedProvider([
            [.toolCall(id: "c1", name: "get_training_summary", argumentsJSON: #"{"range":"all"}"#),
             .usage(inputTokens: 5, outputTokens: 2, reasoningTokens: 0), .completed],
            [.textDelta("Read the summary."), .usage(inputTokens: 3, outputTokens: 2, reasoningTokens: 0), .completed],
        ])
        let loop = AgentLoop(provider: provider, toolExecutor: AgentToolRegistry(context: ctx), context: ctx, consent: grantedConsent())

        let turn = try await runGated(loop, "how's training?")

        XCTAssertEqual(turn.statusKind, .completed)
        let requests = provider.requests
        XCTAssertEqual(requests.count, 2, "one tool round trip = two requests")
        // The SECOND request carries the real registry's result as a function_call_output for c1.
        let result = try XCTUnwrap(toolResults(requests[1]).first)
        XCTAssertEqual(result.callID, "c1", "output matches the tool call id")
        XCTAssertTrue(result.output.contains("\"status\":\"data\""), "the registry returned a data result")
        XCTAssertTrue(result.output.contains("sessionCount"), "get_training_summary actually ran (right tool)")
    }

    // MARK: - Unknown tool name from the provider → error result, no crash

    func testUnknownToolFromProvider_yieldsErrorResult_doesNotCrashTheTurn() async throws {
        let ctx = try makeContext()
        let provider = ScriptedProvider([
            [.toolCall(id: "c9", name: "does_not_exist", argumentsJSON: "{}"),
             .usage(inputTokens: 1, outputTokens: 1, reasoningTokens: 0), .completed],
            [.textDelta("ok"), .usage(inputTokens: 1, outputTokens: 1, reasoningTokens: 0), .completed],
        ])
        let loop = AgentLoop(provider: provider, toolExecutor: AgentToolRegistry(context: ctx), context: ctx, consent: grantedConsent())

        let turn = try await runGated(loop, "call a bogus tool")

        XCTAssertEqual(turn.statusKind, .completed, "the turn completes; an unknown tool does not crash it")
        let requests = provider.requests
        let result = try XCTUnwrap(toolResults(requests[1]).first)
        XCTAssertTrue(result.output.contains("\"status\":\"error\""), "unknown tool yields an error result")
    }

    // MARK: - Text accumulation across rounds (2026-09-30, Defect 2a) — separate emissions get a separator

    /// TWO text-emitting ROUNDS in one turn (round 1 emits text + a tool call, round 2 emits text) must NOT be
    /// concatenated with no separator (the device "…workout.\"Copied workout…"). A paragraph break is inserted
    /// before round 2's first delta. PLANT: revert to a bare `text += delta` → RED (no separator).
    func testResponseText_separatesEmissionsAcrossRounds() async throws {
        let ctx = try makeContext()
        let provider = ScriptedProvider([
            [.textDelta("First emission."), .toolCall(id: "c1", name: "does_not_exist", argumentsJSON: "{}"),
             .usage(inputTokens: 1, outputTokens: 1, reasoningTokens: 0), .completed],
            [.textDelta("Second emission."), .usage(inputTokens: 1, outputTokens: 1, reasoningTokens: 0), .completed],
        ])
        let loop = AgentLoop(provider: provider, toolExecutor: AgentToolRegistry(context: ctx), context: ctx, consent: grantedConsent())
        let turn = try await runGated(loop, "two emissions")
        XCTAssertEqual(turn.responseText, "First emission.\n\nSecond emission.",
                       "separate round emissions are separated, not run together")
    }

    /// REGRESSION GUARD: multiple streaming deltas of ONE emission (same round) must NOT gain a separator — that
    /// would break words/sentences mid-stream. PLANT: insert the separator between every delta → RED.
    func testResponseText_doesNotSeparateDeltasWithinOneEmission() async throws {
        let ctx = try makeContext()
        let provider = ScriptedProvider([
            [.textDelta("Squat "), .textDelta("volume up 8%."),
             .usage(inputTokens: 1, outputTokens: 1, reasoningTokens: 0), .completed],
        ])
        let loop = AgentLoop(provider: provider, toolExecutor: AgentToolRegistry(context: ctx), context: ctx, consent: grantedConsent())
        let turn = try await runGated(loop, "one emission, two deltas")
        XCTAssertEqual(turn.responseText, "Squat volume up 8%.",
                       "deltas of one emission assemble verbatim — no separator injected mid-emission")
    }
}
