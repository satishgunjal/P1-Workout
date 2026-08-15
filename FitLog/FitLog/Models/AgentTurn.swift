import Foundation
import SwiftData

/// One stored record per agent response — the turn log (agent-layer component #16, schema v11,
/// Phase 5.1). It is BOTH the diagnostic trace and the feedback record: what the user asked, what
/// the agent answered, the tool calls it made, the token/latency accounting, and an optional
/// rating. It later doubles as the action log (LOCKED #7) once write tools exist — a write-tool
/// turn records before/after summaries inside `toolCallsJSON`, so no third model is needed.
///
/// STANDALONE LOG — no relationships to any other model (associations elsewhere in FitLog are
/// ID-based anyway; this one references nothing). Append-only, pruned by retention (LOCKED #4);
/// read rarely, for diagnosis.
///
/// THREE decisions baked in here (see docs/features/agent-layer.md + docs/decisions.md 2026-08-15):
///   1. COST IS NOT STORED. Only token counts are persisted; spend is computed from tokens at read
///      time (a model can change price without rewriting history, and a stored cost would drift).
///   2. TOOL CALLS ARE ONE JSON STRING (`toolCallsJSON`) — names + arguments (+ truncated results,
///      later + before/after summaries) — NOT a child `@Model`. Matches the `dimensionsJSON`
///      pattern on `CustomExercise`; a turn's tool calls are read as a unit, never queried piecewise.
///   3. EXCLUDED FROM BACKUP. This is a diagnostic log, not user data (see the data-model table in
///      agent-layer.md), so there is NO `AgentTurn` backup DTO and it is not carried in the 4.0
///      payload. `BackupCouplingGuardTests` asserts the exclusion so it stays a conscious choice.
@Model
final class AgentTurn {
    var id: UUID
    var createdAt: Date
    /// The user's message for this turn.
    var userText: String
    /// The agent's final answer (visible output).
    var responseText: String
    /// `AgentTurnStatus.rawValue`. Stored as String; read via `statusKind`. See `AgentTurnStatus`.
    var status: String
    /// Present only when `status == failed` (nil otherwise): the error surfaced to the loop.
    var errorMessage: String?
    /// The model that produced the answer (e.g. "gpt-5.6-terra"). Load-bearing for the feedback
    /// corpus — without it a rating is uninterpretable after a model swap. From configuration.
    var modelId: String
    /// The reasoning effort in effect (e.g. "low"). Stamped alongside `modelId` because the shipped
    /// choice is a model AND an effort, and the two vary independently (decisions 2026-08-15).
    var reasoningEffort: String
    /// The system-prompt + primer version in effect. The third load-bearing stamp.
    var promptVersion: String
    /// One JSON string holding this turn's tool calls (names + arguments, truncated results). No
    /// child model — read as a unit. See decision #2 above.
    var toolCallsJSON: String
    /// Prompt/input tokens billed for this turn (summed across the loop's requests).
    var inputTokens: Int
    /// Visible output tokens billed for this turn.
    var outputTokens: Int
    /// REASONING tokens billed for this turn — invisible in the answer but billed, and the token
    /// budget cap must count them (agent-layer #12). Stored separately from `outputTokens`.
    var reasoningTokens: Int
    /// Wall-clock duration of the turn, milliseconds.
    var durationMs: Int
    /// User rating: +1 (good), -1 (bad), or nil (unrated). Drives retention (LOCKED #4).
    var rating: Int?

    init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        userText: String,
        responseText: String,
        status: String,
        errorMessage: String? = nil,
        modelId: String,
        reasoningEffort: String,
        promptVersion: String,
        toolCallsJSON: String = "[]",
        inputTokens: Int = 0,
        outputTokens: Int = 0,
        reasoningTokens: Int = 0,
        durationMs: Int = 0,
        rating: Int? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.userText = userText
        self.responseText = responseText
        self.status = status
        self.errorMessage = errorMessage
        self.modelId = modelId
        self.reasoningEffort = reasoningEffort
        self.promptVersion = promptVersion
        self.toolCallsJSON = toolCallsJSON
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.reasoningTokens = reasoningTokens
        self.durationMs = durationMs
        self.rating = rating
    }

    /// Convenience: construct with a typed status (stored as its rawValue).
    convenience init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        userText: String,
        responseText: String,
        status: AgentTurnStatus,
        errorMessage: String? = nil,
        modelId: String,
        reasoningEffort: String,
        promptVersion: String,
        toolCallsJSON: String = "[]",
        inputTokens: Int = 0,
        outputTokens: Int = 0,
        reasoningTokens: Int = 0,
        durationMs: Int = 0,
        rating: Int? = nil
    ) {
        self.init(
            id: id, createdAt: createdAt, userText: userText, responseText: responseText,
            status: status.rawValue, errorMessage: errorMessage, modelId: modelId,
            reasoningEffort: reasoningEffort, promptVersion: promptVersion,
            toolCallsJSON: toolCallsJSON, inputTokens: inputTokens, outputTokens: outputTokens,
            reasoningTokens: reasoningTokens, durationMs: durationMs, rating: rating)
    }

    /// Typed view of the stored `status` string; nil if the string is not a known case.
    var statusKind: AgentTurnStatus? { AgentTurnStatus(rawValue: status) }
}

/// String-backed status for a turn, for call sites. Stored on `AgentTurn.status` as the rawValue.
enum AgentTurnStatus: String {
    /// The loop finished and produced an answer.
    case completed
    /// The loop threw / the provider errored; `errorMessage` carries the detail.
    case failed
    /// The user cancelled the turn mid-flight.
    case cancelled
    /// The turn ran in a degraded mode (e.g. a cap was hit) but still returned something.
    case degraded
}
