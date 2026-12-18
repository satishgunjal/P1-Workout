import Foundation

/// Coach's error experience (Slice 1, 2026-10-04 — coach.md LOCKED #12). Every way a turn can fail is sorted
/// into ONE category by a PURE classifier; the category alone decides two things:
///   1. whether the loop RETRIES (`isRetryable`), and
///   2. what the user READS (`AgentFailureCopy.text(for:)` — the approved plain copy).
/// The raw provider/network text NEVER reaches the screen. It is kept, in full, in `AgentFailure.detail`,
/// which the loop records on `AgentTurn.errorMessage` (diagnostics + the DEBUG feedback export).
///
/// **WHY a category, not the old transient/permanent pair:** HTTP 429 means BOTH "slow down" (retry) and "the
/// account is out of credit" (never retry); only the error BODY tells them apart, and the old mapping ignored
/// the body. A category read from the body makes the retry decision and the on-screen copy agree by construction.
nonisolated enum AgentFailureCategory: String, CaseIterable, Sendable {
    case outOfCredit
    case rateLimited
    case serverProblem
    case offline
    case timeout
    case keyProblem
    case conversationTooLong
    case unknown

    /// The loop retries ONLY these (≤ `AgentLoop.maxRetries`, existing backoff) — and never a round that has
    /// already produced output (see `AgentLoop.performRound`). Everything else fails at once: retrying cannot
    /// fix an empty account, a bad key, an over-long conversation or no network, and an UNKNOWN code is not
    /// known to be safe to repeat.
    var isRetryable: Bool {
        switch self {
        case .rateLimited, .serverProblem, .timeout: return true
        case .outOfCredit, .offline, .keyProblem, .conversationTooLong, .unknown: return false
        }
    }
}

/// One classified failure: its category plus the full technical detail (status, code, raw payload).
nonisolated struct AgentFailure: Error, Equatable, Sendable {
    let category: AgentFailureCategory
    /// The technical detail, verbatim — e.g. `HTTP 429: {"error":{…}}` or `stream error event: {…}`. NEVER
    /// displayed; recorded on the turn for diagnostics.
    let detail: String

    init(_ category: AgentFailureCategory, detail: String) {
        self.category = category
        self.detail = detail
    }

    /// What the loop stores on `AgentTurn.errorMessage`: the category name first (so the record says which copy
    /// the user saw), then the detail, then how many retries were spent, if any.
    func recordedMessage(retries: Int = 0) -> String {
        let base = "\(category.rawValue): \(detail)"
        guard retries > 0 else { return base }
        return base + " (after \(retries) \(retries == 1 ? "retry" : "retries"))"
    }
}

/// The PURE classifier (E1). Every input the provider can fail with maps to exactly one category.
///
/// **Error identifiers.** OpenAI reports an error's kind in two fields — `type` and `code` — and publishes no
/// complete list of either, so the rules below match on KNOWN identifiers and fall back to the HTTP status
/// (when there is one) and then to `.unknown`. Which fields are read depends on where the error arrived:
///   - an HTTP error body `{"error":{"type","code",…}}` → `error.type` and `error.code`;
///   - a FLAT in-stream event `{"type":"error","code",…}` → the top-level `code` (the top-level `type` is the
///     EVENT type, "error", never an error kind, so it is not read);
///   - a NESTED in-stream event `{"type":"error","error":{"type","code",…}}` → `error.type` and `error.code`;
///   - `response.failed` `{"type":"response.failed","response":{"error":{"type"?,"code",…}}}` →
///     `response.error.type` and `response.error.code`.
/// All identifiers are lowercased before matching.
nonisolated enum AgentFailureClassifier {

    // MARK: - The inputs

    /// An HTTP error status and its (bounded) body, read BEFORE the stream starts. Identifiers in the body win;
    /// the status decides only when no identifier is recognised: 401/403 → keyProblem, 429 → rateLimited (a 429
    /// with no recognisable code is treated as a rate limit), 5xx → serverProblem, anything else → unknown.
    static func classify(httpStatus status: Int, body: String) -> AgentFailure {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let detail = "HTTP \(status): " + (trimmed.isEmpty ? "(no body)" : trimmed)
        let json = jsonObject(trimmed)
        let error = json?["error"] as? [String: Any]
        if let category = category(forIdentifiers: identifiers(error?["type"], error?["code"])) {
            return AgentFailure(category, detail: detail)
        }
        switch status {
        case 401, 403:  return AgentFailure(.keyProblem, detail: detail)
        case 429:       return AgentFailure(.rateLimited, detail: detail)
        case 500..<600: return AgentFailure(.serverProblem, detail: detail)
        default:        return AgentFailure(.unknown, detail: detail)
        }
    }

    /// An in-stream `error` event (FLAT or NESTED) or a `response.failed` event — the raw `data:` payload. With
    /// no recognised identifier the result is `.unknown` (there is no status to fall back on).
    static func classify(streamEventPayload payload: String) -> AgentFailure {
        let detail = "stream error event: \(payload)"
        guard let json = jsonObject(payload) else { return AgentFailure(.unknown, detail: detail) }
        let nested = json["error"] as? [String: Any]
        let failed = (json["response"] as? [String: Any])?["error"] as? [String: Any]
        let ids = identifiers(json["code"],                       // FLAT
                              nested?["type"], nested?["code"],   // NESTED
                              failed?["type"], failed?["code"])   // response.failed
        return AgentFailure(category(forIdentifiers: ids) ?? .unknown, detail: detail)
    }

    /// A transport error. The offline set is the pre-Slice-1 `mapURLError` set, unchanged; `.timedOut` →
    /// timeout; every other code → unknown. (`.cancelled` is NOT a failure — the provider maps it to
    /// `LLMError.cancelled` before calling this; if it ever arrives here it is `.unknown`.)
    static func classify(urlError: URLError) -> AgentFailure {
        let detail = "URLError \(urlError.code.rawValue)"
        switch urlError.code {
        case .notConnectedToInternet, .cannotConnectToHost, .cannotFindHost,
             .networkConnectionLost, .dnsLookupFailed, .dataNotAllowed:
            return AgentFailure(.offline, detail: detail)
        case .timedOut:
            return AgentFailure(.timeout, detail: detail)
        default:
            return AgentFailure(.unknown, detail: detail)
        }
    }

    /// No API key in the Keychain (`LLMError.missingKey`).
    static let missingKey = AgentFailure(.keyProblem, detail: "missing API key")

    // MARK: - The identifier rules

    /// Map the identifiers found in an error to a category, or nil when none is recognised. **Order is
    /// deliberate:** the NON-retryable categories are tested first, so an error carrying both a credit code and
    /// (say) a rate-limit word is never retried. Rules, on each lowercased identifier:
    ///   - outOfCredit — `== "insufficient_quota"`, or contains `"credit"` or `"billing"`
    ///                   (e.g. `credit_balance_exhausted`, `billing_hard_limit_reached`);
    ///   - keyProblem — `== "invalid_api_key"`;
    ///   - conversationTooLong — `== "context_length_exceeded"`;
    ///   - rateLimited — contains `"rate_limit"` (e.g. `rate_limit_exceeded`);
    ///   - serverProblem — `== "server_error"`, or contains `"overloaded"`.
    static func category(forIdentifiers ids: [String]) -> AgentFailureCategory? {
        if ids.contains(where: { $0 == "insufficient_quota" || $0.contains("credit") || $0.contains("billing") }) {
            return .outOfCredit
        }
        if ids.contains("invalid_api_key") { return .keyProblem }
        if ids.contains("context_length_exceeded") { return .conversationTooLong }
        if ids.contains(where: { $0.contains("rate_limit") }) { return .rateLimited }
        if ids.contains(where: { $0 == "server_error" || $0.contains("overloaded") }) { return .serverProblem }
        return nil
    }

    // MARK: - Helpers

    private static func identifiers(_ values: Any?...) -> [String] {
        values.compactMap { $0 as? String }.map { $0.lowercased() }.filter { !$0.isEmpty }
    }

    private static func jsonObject(_ text: String) -> [String: Any]? {
        guard let data = text.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}

/// The PURE display mapping (E3): category → the approved on-screen copy, verbatim. DISPLAYED COPY — it follows
/// the locked conventions (the spaced em dash joins clauses). Changing a line here is a copy decision: the
/// strings were approved by the operator on 2026-10-04 (coach.md LOCKED #12).
nonisolated enum AgentFailureCopy {
    static func text(for category: AgentFailureCategory) -> String {
        switch category {
        case .outOfCredit:
            return "Coach can't answer right now — the AI service account is out of credit."
        case .rateLimited:
            return "Coach is busy right now. Try again in a moment."
        case .serverProblem:
            return "The AI service is having problems. Try again in a few minutes."
        case .offline:
            return "You're offline. Coach needs an internet connection — the rest of \(AppName.full) works without one."
        case .timeout:
            return "Coach took too long to answer. Try again."
        case .keyProblem:
            return "Coach isn't set up — the AI key is missing or not working."
        case .conversationTooLong:
            return "This conversation is too long for Coach. Clear it in Settings to carry on."
        case .unknown:
            return "Coach couldn't answer. Try again."
        }
    }

    /// Shown AFTER the error when a failed USER turn's question was put back in the input (E4).
    static let questionRestoredHint = "Your question is back in the box — tap send to try again."
}
