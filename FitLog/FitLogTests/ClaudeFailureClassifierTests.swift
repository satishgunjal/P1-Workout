import XCTest
@testable import FitLog

/// P22 — Claude's failure map (feature "coach-claude-provider", slice 8, decision 22): each rule on its own, the
/// credit rules winning over the status, and a stream `error` event giving the same category as the same type over
/// HTTP. NO network: only the pure `ClaudeFailureClassifier`, a real `ClaudeStreamDecoder` fed one recorded-shape
/// line, and `ClaudeMessagesProvider.mapStatus`.
@MainActor
final class ClaudeFailureClassifierTests: XCTestCase {

    // MARK: - Messages

    private static let credit = "Your credit balance is too low to access the Anthropic API. Please go to Plans & Billing to upgrade or purchase credits."
    private static let limit = "You have reached your specified API usage limits. You will regain access on 2027-01-01 at 00:00 UTC."
    private static let long = "prompt is too long: 250000 tokens > 200000 maximum"

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    // MARK: - Harness

    private func http(_ status: Int, _ body: String) -> AgentFailure {
        ClaudeFailureClassifier.classify(httpStatus: status, body: body)
    }

    /// An Anthropic error body: `{"type":"error","error":{"type","message","details"?}}`.
    private func body(_ type: String, _ message: String, details: [String: Any]? = nil) -> String {
        var error: [String: Any] = ["type": type, "message": message]
        if let details {
            error["details"] = details
        }
        let object: [String: Any] = ["type": "error", "error": error]
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    /// The failure a real decoder gives for one stream `error` event of this type and message.
    private func stream(_ type: String, _ message: String, details: [String: Any]? = nil) -> AgentFailure? {
        var decoder = ClaudeStreamDecoder()
        return decoder.decode(sseLine: "data: " + body(type, message, details: details)).failure
    }

    private static var spendLimitDetails: [String: Any] { ["error_code": "enforced_spend_limit_reached"] }

    // MARK: - outOfCredit

    func testCreditMessage_winsOverStatus403AndItsPermissionType() {
        XCTAssertEqual(http(403, body("permission_error", Self.credit)).category, .outOfCredit,
                       "the credit message wins over status 403 and the permission_error type")
        XCTAssertFalse(http(403, body("permission_error", Self.credit)).category.isRetryable)
    }

    func testCreditMessage_withStatus400_isOutOfCredit() {
        let failure = http(400, body("invalid_request_error", Self.credit))

        XCTAssertEqual(failure.category, .outOfCredit)
        XCTAssertTrue(failure.detail.hasPrefix("HTTP 400: "), failure.detail)
    }

    func testBillingErrorType_isOutOfCredit() {
        XCTAssertEqual(http(400, body("billing_error", "Billing issue.")).category, .outOfCredit)
        XCTAssertEqual(stream("billing_error", "Billing issue.")?.category, .outOfCredit)
    }

    func testStatus402_alone_isOutOfCredit() {
        let failure = http(402, "")

        XCTAssertEqual(failure.category, .outOfCredit)
        XCTAssertEqual(failure.detail, "HTTP 402: (no body)")
    }

    func testStatus429_withTheEnforcedSpendLimitCode_isOutOfCredit_andNotRetried() {
        let failure = http(429, body("rate_limit_error", "Spend limit reached for this workspace.",
                                     details: Self.spendLimitDetails))

        XCTAssertEqual(failure.category, .outOfCredit, "a reached spend limit is not a rate limit")
        XCTAssertFalse(failure.category.isRetryable, "and so it is never retried")
    }

    func testStatus400_withTheUsageLimitsMessage_isOutOfCredit() {
        XCTAssertEqual(http(400, body("invalid_request_error", Self.limit)).category, .outOfCredit)
    }

    // MARK: - keyProblem

    func testAuthenticationError_status401_isKeyProblem() {
        XCTAssertEqual(http(401, body("authentication_error", "invalid x-api-key")).category, .keyProblem)
        XCTAssertEqual(http(401, "").category, .keyProblem, "a bare 401")
        XCTAssertEqual(stream("authentication_error", "invalid x-api-key")?.category, .keyProblem, "the type alone")
    }

    func testPermissionError_status403_isKeyProblem() {
        let message = "Your API key does not have permission to use the specified resource."
        XCTAssertEqual(http(403, body("permission_error", message)).category, .keyProblem)
        XCTAssertEqual(http(403, "").category, .keyProblem, "a bare 403")
        XCTAssertEqual(stream("permission_error", message)?.category, .keyProblem, "the type alone")
    }

    // MARK: - conversationTooLong

    func testRequestTooLarge_status413_isConversationTooLong() {
        let message = "Request exceeds the maximum allowed number of bytes."
        XCTAssertEqual(http(413, body("request_too_large", message)).category, .conversationTooLong)
        XCTAssertEqual(http(413, "").category, .conversationTooLong, "a bare 413")
        XCTAssertEqual(stream("request_too_large", message)?.category, .conversationTooLong, "the type alone")
    }

    func testStatus400_promptIsTooLong_isConversationTooLong() {
        XCTAssertEqual(http(400, body("invalid_request_error", Self.long)).category, .conversationTooLong)
    }

    // MARK: - rateLimited, timeout, serverProblem

    func testRateLimitError_andAPlain429_areRateLimited_andRetried() {
        let typed = http(429, body("rate_limit_error", "Number of request tokens has exceeded your per-minute rate limit."))
        XCTAssertEqual(typed.category, .rateLimited)
        XCTAssertEqual(http(429, "").category, .rateLimited, "a plain 429")
        XCTAssertTrue(typed.category.isRetryable)
    }

    func testTimeoutError_status504_isTimeout() {
        XCTAssertEqual(http(504, body("timeout_error", "Request timed out.")).category, .timeout)
        XCTAssertEqual(http(504, "").category, .timeout, "a bare 504 is a timeout, not a server problem")
        XCTAssertEqual(stream("timeout_error", "Request timed out.")?.category, .timeout, "the type alone")
    }

    func testOverloaded529_apiError500_andABare503_areServerProblem() {
        XCTAssertEqual(http(529, body("overloaded_error", "Overloaded")).category, .serverProblem)
        XCTAssertEqual(http(500, body("api_error", "Internal server error")).category, .serverProblem)
        XCTAssertEqual(http(503, "").category, .serverProblem, "a bare 503")
        XCTAssertTrue(AgentFailureCategory.serverProblem.isRetryable)
    }

    // MARK: - unknown

    func testNotFound404_andABodyThatIsNotJSON_areUnknown() {
        XCTAssertEqual(http(404, body("not_found_error", "Not found")).category, .unknown)
        XCTAssertEqual(http(400, "<html><body>Bad Request</body></html>").category, .unknown, "a body that is not JSON")
        XCTAssertEqual(http(400, body("invalid_request_error", "max_tokens: must be at least 1")).category, .unknown,
                       "a plain invalid request")
    }

    // MARK: - The stream

    func testStreamErrorEvents_giveTheSameCategoriesAsTheSameTypesOverHTTP() {
        let table: [(type: String, status: Int, category: AgentFailureCategory)] = [
            ("authentication_error", 401, .keyProblem),
            ("permission_error", 403, .keyProblem),
            ("billing_error", 402, .outOfCredit),
            ("request_too_large", 413, .conversationTooLong),
            ("rate_limit_error", 429, .rateLimited),
            ("timeout_error", 504, .timeout),
            ("overloaded_error", 529, .serverProblem),
            ("api_error", 500, .serverProblem),
            ("not_found_error", 404, .unknown),
            ("invalid_request_error", 400, .unknown),
        ]
        for row in table {
            let overStream = stream(row.type, "Something went wrong.")
            XCTAssertEqual(overStream?.category, row.category, row.type)
            XCTAssertEqual(http(row.status, body(row.type, "Something went wrong.")).category, row.category, row.type)
            XCTAssertTrue(overStream?.detail.hasPrefix("stream error event: ") ?? false, row.type)
        }
        XCTAssertEqual(stream("invalid_request_error", Self.credit)?.category, .outOfCredit, "the credit message")
        XCTAssertEqual(stream("rate_limit_error", "Spend limit reached for this workspace.",
                              details: Self.spendLimitDetails)?.category, .outOfCredit, "the spend-limit code")
    }

    // MARK: - The provider

    func testProviderMapStatus_usesClaudesClassifier() {
        let errorBody = body("permission_error", Self.credit)
        guard case .failure(let failure) = ClaudeMessagesProvider.mapStatus(403, body: errorBody) else {
            return XCTFail("mapStatus gives a classified failure")
        }

        XCTAssertEqual(failure.category, .outOfCredit, "Claude's map: the credit message wins over 403")
        XCTAssertEqual(failure, ClaudeFailureClassifier.classify(httpStatus: 403, body: errorBody))
    }
}
