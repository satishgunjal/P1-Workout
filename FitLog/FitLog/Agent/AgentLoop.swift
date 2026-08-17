import Foundation
import SwiftData

/// The agent loop (component #2, Phase 5.1 Build C). ONE entry point, `run(userText:)`, that drives a
/// single turn to completion: send → consume the event stream → execute any tool calls → thread the
/// results back → repeat until the model answers with text and no tool calls. It OWNS the turn
/// lifecycle: it always writes exactly one `AgentTurn` (component #16) — completed, degraded, failed,
/// or cancelled — and NEVER discards the record.
///
/// Bounds (LOCKED #12 + this build's spec):
/// - **≤ 6 iterations.** An iteration is one provider round. Hitting the cap → `degraded` with the
///   text received so far.
/// - **100,000-token budget PER TURN**, summed as inputTokens + outputTokens + **reasoningTokens**
///   across EVERY iteration (reasoning counts — that is the point of #12). Exceeding it stops the loop
///   and returns `degraded`.
/// - **Retries: transient only, ≤ 2, with backoff.** Never retries permanent / missingKey / cancelled
///   / unavailable. A retry does NOT consume an iteration, but its tokens DO count toward the budget.
/// - **Cancellable mid-stream** → `cancelled` with whatever partial text arrived, still recorded.
///
/// `@MainActor`: it writes a SwiftData `ModelContext` (not Sendable), so the whole loop is main-actor
/// isolated; the provider (an async seam) and tool executor are awaited across the actor boundary.
@MainActor
final class AgentLoop {
    static let maxIterations = 6
    static let tokenBudgetPerTurn = 100_000
    static let maxRetries = 2

    private let provider: LLMProvider
    private let toolExecutor: ToolExecutor
    private let tools: [LLMToolSchema]
    private let configuration: AgentConfiguration
    private let context: ModelContext
    private let maxOutputTokens: Int
    private let now: () -> Date
    private let backoff: (Int) async -> Void

    init(
        provider: LLMProvider,
        toolExecutor: ToolExecutor,
        context: ModelContext,
        // nil = source the schemas from the executor (Build E: one source of truth — the registry).
        // Pass an explicit list only to override (tests do this with a stub list).
        tools: [LLMToolSchema]? = nil,
        // nil = use the shipped defaults. Resolved in the body rather than as a default argument:
        // a default `AgentConfiguration()` is evaluated in a nonisolated context and warns under this
        // @MainActor initializer. Call sites that omit it are unchanged.
        configuration: AgentConfiguration? = nil,
        maxOutputTokens: Int = 4096,
        now: @escaping () -> Date = Date.init,
        backoff: @escaping (Int) async -> Void = { attempt in
            try? await Task.sleep(nanoseconds: UInt64(attempt) * 500_000_000)
        }
    ) {
        self.provider = provider
        self.toolExecutor = toolExecutor
        self.context = context
        self.tools = tools ?? toolExecutor.schemas   // one source of truth: the executor/registry
        self.configuration = configuration ?? AgentConfiguration()
        self.maxOutputTokens = maxOutputTokens
        self.now = now
        self.backoff = backoff
    }

    /// The REAL composition (Build E): a live `AgentLoop` over the shipped pieces — the OpenAI
    /// Responses-API provider (streaming), the Keychain key provider, and the `AgentToolRegistry` over
    /// `context`. Tools are omitted, so the loop sources its schemas from the registry (one source of
    /// truth). Every dependency is still injectable via the designated initializer, so tests build the
    /// loop with stubs unchanged. `configuration` is nil-defaulted and resolved in the body to avoid the
    /// main-actor default-argument warning.
    static func live(context: ModelContext, configuration: AgentConfiguration? = nil) -> AgentLoop {
        let config = configuration ?? AgentConfiguration()
        let registry = AgentToolRegistry(context: context)
        let provider = OpenAIResponsesProvider(configuration: config, keyProvider: KeychainKeyProvider())
        return AgentLoop(provider: provider, toolExecutor: registry, context: context, configuration: config)
    }

    /// Run one turn. Always returns (and persists) an `AgentTurn`; never throws.
    @discardableResult
    func run(userText: String) async -> AgentTurn {
        let start = now()
        // Build C sends just the user message; the vocabulary primer (#5) is prepended in a later build.
        var messages: [LLMMessage] = [LLMMessage(role: .user, content: userText)]
        var totals = TokenTotals()
        var text = ""
        var toolRecords: [ToolCallRecord] = []
        // Default is degraded: if the for-loop runs out of iterations without the model finishing,
        // that IS the cap-hit degraded case.
        var status: AgentTurnStatus = .degraded
        var errorMessage: String?

        iterations: for _ in 0..<Self.maxIterations {
            if Task.isCancelled { status = .cancelled; break }

            switch await performRound(messages: messages, text: &text, totals: &totals) {
            case .failed(let message):
                status = .failed; errorMessage = message; break iterations
            case .cancelled:
                status = .cancelled; break iterations
            case .budgetExceeded:
                status = .degraded; break iterations
            case .answered(let toolCalls):
                if toolCalls.isEmpty {
                    status = .completed; break iterations   // final text, no tools → done
                }
                // Stateless threading (Build D1 — no previous_response_id): echo the assistant's own
                // function_call items FIRST, then their matching outputs, in the order the Responses
                // API expects (assistant tool calls, then tool results).
                for call in toolCalls {
                    messages.append(LLMMessage(functionCallID: call.id, name: call.name, argumentsJSON: call.argumentsJSON))
                }
                var cancelledDuringTools = false
                for call in toolCalls {
                    toolRecords.append(ToolCallRecord(name: call.name, arguments: call.argumentsJSON))
                    do {
                        let result = try await toolExecutor.execute(name: call.name, argumentsJSON: call.argumentsJSON)
                        messages.append(LLMMessage(toolResultCallID: call.id, output: result))
                    } catch is CancellationError {
                        cancelledDuringTools = true; break
                    } catch {
                        // Component #2: a throwing tool returns the error to the model, not a crash.
                        let payload = "{\"error\":\(Self.jsonString(String(describing: error)))}"
                        messages.append(LLMMessage(toolResultCallID: call.id, output: payload))
                    }
                }
                if cancelledDuringTools { status = .cancelled; break iterations }
                // else: loop again, sending the echoed function_call items + tool results back.
            }
        }

        let turn = AgentTurn(
            userText: userText,
            responseText: text,
            status: status,
            errorMessage: status == .failed ? errorMessage : nil,
            modelId: configuration.modelId,
            reasoningEffort: configuration.reasoningEffort,
            promptVersion: configuration.promptVersion,
            toolCallsJSON: Self.encode(toolRecords),
            inputTokens: totals.input,
            outputTokens: totals.output,
            reasoningTokens: totals.reasoning,
            durationMs: max(0, Int(now().timeIntervalSince(start) * 1000)))
        context.insert(turn)
        try? context.save()
        return turn
    }

    // MARK: - One provider round (with transient retry)

    private enum RoundResult {
        case answered([ToolCallEvent])   // stream completed cleanly; toolCalls may be empty (final text)
        case failed(String)
        case cancelled
        case budgetExceeded
    }

    private struct ToolCallEvent {
        let id: String
        let name: String
        let argumentsJSON: String
    }

    /// Send once and consume the stream, retrying transient errors (≤ maxRetries) WITHOUT advancing
    /// the caller's iteration count. Token usage from every attempt (including retried ones) is
    /// accumulated into `totals` as it arrives.
    private func performRound(messages: [LLMMessage], text: inout String, totals: inout TokenTotals) async -> RoundResult {
        var attempt = 0
        while true {
            let request = LLMRequest(
                messages: messages, tools: tools,
                modelId: configuration.modelId,
                reasoningEffort: configuration.reasoningEffort,
                maxOutputTokens: maxOutputTokens,
                store: configuration.storeServerSide)
            do {
                let stream = try await provider.send(request)
                var toolCalls: [ToolCallEvent] = []
                var budgetHit = false
                for try await event in stream {
                    switch event {
                    case .textDelta(let delta):
                        text += delta
                    case .toolCall(let id, let name, let args):
                        toolCalls.append(ToolCallEvent(id: id, name: name, argumentsJSON: args))
                    case .usage(let input, let output, let reasoning):
                        totals.input += input
                        totals.output += output
                        totals.reasoning += reasoning
                        if totals.total > Self.tokenBudgetPerTurn { budgetHit = true }
                    case .completed:
                        break
                    }
                    if budgetHit { break }
                }
                return budgetHit ? .budgetExceeded : .answered(toolCalls)
            } catch let error as LLMError {
                switch error {
                case .transient(let message):
                    guard attempt < Self.maxRetries else {
                        return .failed("transient error after \(Self.maxRetries) retries: \(message)")
                    }
                    attempt += 1            // a retry — does NOT advance the loop iteration
                    await backoff(attempt)
                    continue
                case .permanent(let message):
                    return .failed(message)
                case .missingKey:
                    return .failed("missing API key")
                case .unavailable:
                    return .failed("provider unavailable")
                case .cancelled:
                    return .cancelled
                }
            } catch is CancellationError {
                return .cancelled
            } catch {
                return .failed(String(describing: error))
            }
        }
    }

    // MARK: - Helpers

    private struct TokenTotals {
        var input = 0
        var output = 0
        var reasoning = 0
        var total: Int { input + output + reasoning }
    }

    /// One tool call recorded for `AgentTurn.toolCallsJSON` — name + raw arguments JSON string.
    private struct ToolCallRecord: Codable {
        let name: String
        let arguments: String
    }

    private static func encode(_ records: [ToolCallRecord]) -> String {
        guard !records.isEmpty,
              let data = try? JSONEncoder().encode(records),
              let json = String(data: data, encoding: .utf8) else { return "[]" }
        return json
    }

    /// JSON-encode a string to a quoted JSON literal (safe embedding of arbitrary error text).
    private static func jsonString(_ string: String) -> String {
        guard let data = try? JSONEncoder().encode(string),
              let json = String(data: data, encoding: .utf8) else { return "\"\"" }
        return json
    }
}
