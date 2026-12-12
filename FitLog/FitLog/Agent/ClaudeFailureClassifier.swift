import Foundation

/// Claude's failure map (decision 22 of the feature "coach-claude-provider"; `docs/features/agent-layer.md`
/// "Failures"): an HTTP error or a stream `error` event from Anthropic's Messages API → ONE `AgentFailureCategory`.
/// OpenAI's map is `AgentFailureClassifier`; the categories, the retry rule and the on-screen copy are shared.
///
/// Both inputs are read in Anthropic's error shape, `{"type":"error","error":{"type","message","details":
/// {"error_code"}}}`; a body that is not JSON gives no fields. The type and the code are compared lowercased and
/// exactly; the message lowercased. **Order is deliberate — the first rule that matches wins**, and the credit rules
/// come first, so an empty account is never read as a refused key (a 403) or a rate limit (a 429) and retried:
///   1. the message contains "credit balance is too low" → outOfCredit
///   2. type `billing_error`, or status 402 → outOfCredit
///   3. code `enforced_spend_limit_reached`, or the message begins "you have reached your specified api usage
///      limits" → outOfCredit
///   4. type `authentication_error` or `permission_error`, or status 401 or 403 → keyProblem
///   5. type `request_too_large`, or status 413, or the message contains "prompt is too long" → conversationTooLong
///   6. type `rate_limit_error`, or status 429 → rateLimited
///   7. type `timeout_error`, or status 504 → timeout
///   8. type `overloaded_error` or `api_error`, or a status from 500 to 599 → serverProblem
///   9. anything else → unknown
enum ClaudeFailureClassifier {

    /// An HTTP error status and its (bounded) body, read before the stream starts.
    static func classify(httpStatus status: Int, body: String) -> AgentFailure {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let detail = "HTTP \(status): " + (trimmed.isEmpty ? "(no body)" : trimmed)
        let fields = errorFields(trimmed)
        return AgentFailure(category(status: status, type: fields.type, message: fields.message,
                                     errorCode: fields.errorCode),
                            detail: detail)
    }

    /// A stream `error` event — the raw `data:` payload. There is no status to fall back on.
    static func classify(streamEventPayload payload: String) -> AgentFailure {
        let detail = "stream error event: \(payload)"
        let fields = errorFields(payload)
        return AgentFailure(category(status: nil, type: fields.type, message: fields.message,
                                     errorCode: fields.errorCode),
                            detail: detail)
    }

    /// The nine rules, in order (see the type's comment).
    static func category(status: Int?, type: String?, message: String?, errorCode: String?) -> AgentFailureCategory {
        let type = type?.lowercased()
        let code = errorCode?.lowercased()
        let message = message?.lowercased() ?? ""
        let status = status ?? 0

        if message.contains("credit balance is too low") { return .outOfCredit }
        if type == "billing_error" || status == 402 { return .outOfCredit }
        if code == "enforced_spend_limit_reached"
            || message.hasPrefix("you have reached your specified api usage limits") {
            return .outOfCredit
        }
        if type == "authentication_error" || type == "permission_error" || status == 401 || status == 403 {
            return .keyProblem
        }
        if type == "request_too_large" || status == 413 || message.contains("prompt is too long") {
            return .conversationTooLong
        }
        if type == "rate_limit_error" || status == 429 { return .rateLimited }
        if type == "timeout_error" || status == 504 { return .timeout }
        if type == "overloaded_error" || type == "api_error" || (500..<600).contains(status) { return .serverProblem }
        return .unknown
    }

    // MARK: - Helpers

    /// `error.type`, `error.message` and `error.details.error_code`, each nil when absent or not a string, or when
    /// the text is not a JSON object.
    private static func errorFields(_ text: String) -> (type: String?, message: String?, errorCode: String?) {
        guard let json = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any],
              let error = json["error"] as? [String: Any] else {
            return (nil, nil, nil)
        }
        let details = error["details"] as? [String: Any]
        return (error["type"] as? String, error["message"] as? String, details?["error_code"] as? String)
    }
}
