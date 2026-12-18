import XCTest
@testable import FitLog

/// Slice 1 (2026-10-04) — Coach's error experience, the PURE half: every failure input → exactly one category
/// (E1), each category → its approved copy (E3), and which categories are retryable (E2). NO network (LOCKED #5):
/// the inputs are recorded payloads, including the device's out-of-credit event VERBATIM.
///
/// CODE-LEVEL tests (plant-and-catch targets) are the classification and retryability ones; the copy-table test is
/// STRING-LEVEL (it pins the approved wording, it proves no behaviour).
@MainActor
final class AgentFailureClassifierTests: XCTestCase {

    /// The out-of-credit stream event a device received on 2026-10-04, VERBATIM (nested shape).
    private static let deviceLine =
        #"data: {"type":"error","error":{"type":"insufficient_quota","code":"credit_balance_exhausted","message":"You have no credits remaining. Add credits to continue using the API at https://platform.openai.com/settings/organization/billing/.","param":null},"sequence_number":2}"#

    /// The failure the REAL decoder throws for one SSE line (nil if it did not throw a classified failure).
    private func decoded(_ line: String) -> AgentFailure? {
        do { _ = try ResponsesStreamDecoder.events(forSSELine: line); return nil }
        catch { if case .failure(let f) = error as? LLMError { return f }; return nil }
    }

    private func http(_ status: Int, _ body: String = "") -> AgentFailure {
        AgentFailureClassifier.classify(httpStatus: status, body: body)
    }

    // MARK: - HTTP status + body (before the stream) — PLANT-AND-CATCH TARGETS

    /// THE SPLIT the old mapping missed: HTTP 429 with an insufficient_quota body is an EMPTY ACCOUNT, not a rate
    /// limit. PLANT: ignore the body in `classify(httpStatus:body:)` → RED (rateLimited).
    func testHTTP429_insufficientQuotaBody_isOutOfCredit() {
        let f = http(429, #"{"error":{"message":"You exceeded your current quota.","type":"insufficient_quota","param":null,"code":"insufficient_quota"}}"#)
        XCTAssertEqual(f.category, .outOfCredit)
        XCTAssertTrue(f.detail.hasPrefix("HTTP 429: "), f.detail)
        XCTAssertTrue(f.detail.contains("insufficient_quota"), "the raw body is kept in the detail")
    }

    func testHTTP429_rateLimitBody_isRateLimited() {
        XCTAssertEqual(http(429, #"{"error":{"type":"requests","code":"rate_limit_exceeded","message":"slow down"}}"#).category,
                       .rateLimited)
    }

    /// A 429 with no recognisable code is treated as a rate limit (the status decides).
    func testHTTP429_noBody_isRateLimited() {
        let f = http(429)
        XCTAssertEqual(f.category, .rateLimited)
        XCTAssertEqual(f.detail, "HTTP 429: (no body)")
    }

    func testHTTP401and403_areKeyProblem() {
        XCTAssertEqual(http(401, #"{"error":{"type":"invalid_request_error","code":"invalid_api_key"}}"#).category, .keyProblem)
        XCTAssertEqual(http(401).category, .keyProblem)
        XCTAssertEqual(http(403).category, .keyProblem)
    }

    func testHTTP500_isServerProblem() {
        XCTAssertEqual(http(500).category, .serverProblem)
        XCTAssertEqual(http(503, "<html>Service Unavailable</html>").category, .serverProblem, "a non-JSON body falls back to the status")
    }

    func testHTTP400_contextLengthExceeded_isConversationTooLong() {
        XCTAssertEqual(http(400, #"{"error":{"type":"invalid_request_error","code":"context_length_exceeded","message":"too long"}}"#).category,
                       .conversationTooLong)
    }

    func testHTTP400_unknownCode_isUnknown() {
        XCTAssertEqual(http(400, #"{"error":{"type":"invalid_request_error","code":"something_new","message":"?"}}"#).category,
                       .unknown)
    }

    /// The provider's `mapStatus` routes through the classifier — the body is no longer ignored.
    func testProviderMapStatus_readsTheBody() {
        let mapped = OpenAIResponsesProvider.mapStatus(429, body: #"{"error":{"type":"insufficient_quota","code":"insufficient_quota"}}"#)
        guard case .failure(let f) = mapped else { return XCTFail("expected .failure, got \(mapped)") }
        XCTAssertEqual(f.category, .outOfCredit)
    }

    // MARK: - In-stream events (either shape) and response.failed — PLANT-AND-CATCH TARGETS

    /// THE DEVICE PAYLOAD, verbatim, through the REAL decoder → outOfCredit, with the payload kept whole. PLANT:
    /// read only the top-level `code` (flat shape) → RED (unknown).
    func testDevicePayload_nested_isOutOfCredit() throws {
        let f = try XCTUnwrap(decoded(Self.deviceLine), "the decoder throws a classified failure")
        XCTAssertEqual(f.category, .outOfCredit)
        XCTAssertTrue(f.detail.hasPrefix("stream error event: {\"type\":\"error\""), f.detail)
        XCTAssertTrue(f.detail.contains("credit_balance_exhausted"), "the raw payload is kept")
    }

    /// A credit/billing CODE alone (no insufficient_quota type) is enough. PLANT: match only "insufficient_quota" →
    /// RED.
    func testCreditCodeAlone_isOutOfCredit() {
        XCTAssertEqual(AgentFailureClassifier.classify(
            streamEventPayload: #"{"type":"error","error":{"type":"invalid_request_error","code":"credit_balance_exhausted"}}"#).category,
                       .outOfCredit)
        XCTAssertEqual(AgentFailureClassifier.classify(
            streamEventPayload: #"{"type":"error","code":"billing_hard_limit_reached","message":"x"}"#).category,
                       .outOfCredit)
    }

    /// A FLAT in-stream event (type, code, message, param, sequence_number). PLANT: read only `error.code` (nested
    /// shape) → RED (unknown).
    func testFlatStreamEvent_rateLimitExceeded_isRateLimited() throws {
        let line = #"data: {"type":"error","code":"rate_limit_exceeded","message":"slow down","param":null,"sequence_number":1}"#
        XCTAssertEqual(try XCTUnwrap(decoded(line)).category, .rateLimited)
    }

    /// The top-level `type` of an in-stream event is the EVENT type ("error"), never an error kind — it must not
    /// be matched (a flat event with no code is unknown, not anything else).
    func testFlatStreamEvent_noCode_isUnknown() throws {
        XCTAssertEqual(try XCTUnwrap(decoded(#"data: {"type":"error","message":"?","sequence_number":3}"#)).category, .unknown)
    }

    func testResponseFailed_serverError_isServerProblem() throws {
        let line = #"data: {"type":"response.failed","response":{"id":"resp_1","status":"failed","error":{"code":"server_error","message":"oops"}}}"#
        XCTAssertEqual(try XCTUnwrap(decoded(line)).category, .serverProblem)
    }

    func testStreamEvent_overloaded_isServerProblem() {
        XCTAssertEqual(AgentFailureClassifier.classify(
            streamEventPayload: #"{"type":"error","error":{"type":"overloaded_error","message":"busy"}}"#).category,
                       .serverProblem)
    }

    func testStreamEvent_contextLengthExceeded_isConversationTooLong() {
        XCTAssertEqual(AgentFailureClassifier.classify(
            streamEventPayload: #"{"type":"error","error":{"type":"invalid_request_error","code":"context_length_exceeded"}}"#).category,
                       .conversationTooLong)
    }

    func testStreamEvent_unknownCode_isUnknown() {
        XCTAssertEqual(AgentFailureClassifier.classify(
            streamEventPayload: #"{"type":"error","error":{"type":"brand_new_type","code":"brand_new_code"}}"#).category,
                       .unknown)
        XCTAssertEqual(AgentFailureClassifier.classify(streamEventPayload: "not json").category, .unknown)
    }

    /// Non-retryable categories are tested FIRST: an event carrying both a credit code and a rate-limit code is
    /// outOfCredit, so it is never retried.
    func testMixedIdentifiers_creditWinsOverRateLimit() {
        XCTAssertEqual(AgentFailureClassifier.category(forIdentifiers: ["rate_limit_exceeded", "insufficient_quota"]),
                       .outOfCredit)
    }

    // MARK: - Transport + missing key

    /// Each code in the offline set → offline (via the provider's mapping).
    func testEveryOfflineURLErrorCode_isOffline() {
        let codes: [URLError.Code] = [.notConnectedToInternet, .cannotConnectToHost, .cannotFindHost,
                                      .networkConnectionLost, .dnsLookupFailed, .dataNotAllowed]
        for code in codes {
            let mapped = OpenAIResponsesProvider.mapURLError(URLError(code))
            guard case .failure(let f) = mapped else { return XCTFail("\(code.rawValue): expected .failure, got \(mapped)") }
            XCTAssertEqual(f.category, .offline, "URLError \(code.rawValue)")
        }
    }

    func testTimedOut_isTimeout() {
        XCTAssertEqual(AgentFailureClassifier.classify(urlError: URLError(.timedOut)).category, .timeout)
    }

    func testOtherURLError_isUnknown_andCancelledIsNotAFailure() {
        XCTAssertEqual(AgentFailureClassifier.classify(urlError: URLError(.badServerResponse)).category, .unknown)
        XCTAssertEqual(OpenAIResponsesProvider.mapURLError(URLError(.cancelled)), .cancelled)
    }

    func testMissingKey_isKeyProblem() {
        XCTAssertEqual(AgentFailureClassifier.missingKey.category, .keyProblem)
    }

    // MARK: - Retryability (E2) — PLANT-AND-CATCH TARGET

    /// Exactly rateLimited, serverProblem and timeout are retryable. PLANT: make outOfCredit or unknown retryable
    /// → RED.
    func testRetryableCategories_areExactlyRateLimitedServerProblemTimeout() {
        let retryable = Set(AgentFailureCategory.allCases.filter(\.isRetryable))
        XCTAssertEqual(retryable, [.rateLimited, .serverProblem, .timeout])
    }

    // MARK: - The copy table (E3) — STRING-LEVEL

    /// Every category → its approved copy, verbatim (operator-approved 2026-10-04, coach.md LOCKED #12).
    func testEveryCategory_showsItsApprovedCopy() {
        let expected: [AgentFailureCategory: String] = [
            .outOfCredit: "Coach can't answer right now — the AI service account is out of credit.",
            .rateLimited: "Coach is busy right now. Try again in a moment.",
            .serverProblem: "The AI service is having problems. Try again in a few minutes.",
            .offline: "You're offline. Coach needs an internet connection — the rest of Priority One Workout works without one.",
            .timeout: "Coach took too long to answer. Try again.",
            .keyProblem: "Coach isn't set up — the AI key is missing or not working.",
            .conversationTooLong: "This conversation is too long for Coach. Clear it in Settings to carry on.",
            .unknown: "Coach couldn't answer. Try again.",
        ]
        XCTAssertEqual(Set(expected.keys), Set(AgentFailureCategory.allCases), "every category has copy")
        for category in AgentFailureCategory.allCases {
            XCTAssertEqual(AgentFailureCopy.text(for: category), expected[category], "\(category)")
        }
        XCTAssertEqual(AgentFailureCopy.questionRestoredHint, "Your question is back in the box — tap send to try again.")
    }

    /// No copy line carries anything that looks like provider text (a brace, a code, "HTTP").
    func testNoCopyLine_containsRawProviderMarkers() {
        for category in AgentFailureCategory.allCases {
            let text = AgentFailureCopy.text(for: category)
            for marker in ["{", "_", "HTTP", "error event"] {
                XCTAssertFalse(text.contains(marker), "\(category): '\(marker)' in '\(text)'")
            }
        }
    }

    /// The recorded message leads with the category and keeps the detail; retries are counted.
    func testRecordedMessage_format() {
        let f = AgentFailure(.rateLimited, detail: "HTTP 429: (no body)")
        XCTAssertEqual(f.recordedMessage(), "rateLimited: HTTP 429: (no body)")
        XCTAssertEqual(f.recordedMessage(retries: 1), "rateLimited: HTTP 429: (no body) (after 1 retry)")
        XCTAssertEqual(f.recordedMessage(retries: 2), "rateLimited: HTTP 429: (no body) (after 2 retries)")
    }
}
