import XCTest
@testable import FitLog

/// P18 — the Claude URL request (feature "coach-claude-provider", slice 7, decision 19): a POST to the configuration's
/// endpoint with the key in `x-api-key` only, the pinned `anthropic-version`, JSON in and an event stream out; local
/// cache data ignored; the one no-store session by default; and a missing key thrown before anything else, with no
/// request made — and, as its positive control (slice 8), a key present hands the session exactly one request. NO live
/// network: both `send` tests inject an ephemeral session whose delegate counts every task it creates, and the one
/// request handed over goes to an unsupported scheme, so it fails inside URL loading with no DNS lookup and no socket.
/// The key is a placeholder, never a real key.
@MainActor
final class ClaudeMessagesProviderTests: XCTestCase {

    // MARK: - Fixtures

    private struct PlaceholderKey: KeyProvider {
        func apiKey() throws -> String { claudeTestPlaceholderKey }
    }

    private struct NoKey: KeyProvider {
        func apiKey() throws -> String { throw LLMError.missingKey }
    }

    private var config: AgentConfiguration { .standard(for: .anthropic, modelId: nil) }

    private func request() -> LLMRequest {
        LLMRequest(messages: [LLMMessage(role: .system, content: "PROMPT+MEMORY"),
                              LLMMessage(role: .user, content: "How was last week?")],
                   tools: [LLMToolSchema(name: "list_sessions", description: "Sessions",
                                         parametersJSON: #"{"type":"object","properties":{}}"#)],
                   modelId: config.modelId, reasoningEffort: config.reasoningEffort, maxOutputTokens: 4096)
    }

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    // MARK: - The URL request

    func testURLRequest_isAPostToTheConfigurationsEndpoint_withTheThreeHeaders() throws {
        let req = request()
        let urlRequest = try ClaudeMessagesProvider.makeURLRequest(req, endpoint: config.endpoint,
                                                                   key: claudeTestPlaceholderKey)

        XCTAssertEqual(urlRequest.httpMethod, "POST")
        XCTAssertEqual(config.endpoint.absoluteString, "https://api.anthropic.com/v1/messages")
        XCTAssertEqual(urlRequest.url, config.endpoint)
        XCTAssertEqual(urlRequest.value(forHTTPHeaderField: "x-api-key"), "placeholder-not-a-real-key-7Q")
        XCTAssertEqual(urlRequest.value(forHTTPHeaderField: "anthropic-version"), "2026-10-21")
        XCTAssertEqual(urlRequest.value(forHTTPHeaderField: "content-type"), "application/json")
        XCTAssertEqual(urlRequest.value(forHTTPHeaderField: "accept"), "text/event-stream")
        XCTAssertEqual(urlRequest.httpBody, try ClaudeRequestBody.data(for: req))
    }

    func testURLRequest_theKeyIsOnlyInXApiKey_noAuthorizationHeader_notInTheURLOrBody() throws {
        let urlRequest = try ClaudeMessagesProvider.makeURLRequest(request(), endpoint: config.endpoint,
                                                                   key: claudeTestPlaceholderKey)

        XCTAssertNil(urlRequest.value(forHTTPHeaderField: "Authorization"), "no Authorization header")
        let headers = urlRequest.allHTTPHeaderFields ?? [:]
        let carryingTheKey = headers.filter { $0.value.contains(claudeTestPlaceholderKey) }.map { $0.key.lowercased() }
        XCTAssertEqual(carryingTheKey, ["x-api-key"], "the key is in x-api-key and in no other header")
        XCTAssertFalse(urlRequest.url?.absoluteString.contains(claudeTestPlaceholderKey) ?? true, "not in the URL")
        let body = try XCTUnwrap(urlRequest.httpBody.flatMap { String(data: $0, encoding: .utf8) })
        XCTAssertFalse(body.contains(claudeTestPlaceholderKey), "not in the body")
    }

    func testURLRequest_ignoresLocalCacheData() throws {
        let urlRequest = try ClaudeMessagesProvider.makeURLRequest(request(), endpoint: config.endpoint,
                                                                   key: claudeTestPlaceholderKey)
        XCTAssertEqual(urlRequest.cachePolicy, .reloadIgnoringLocalCacheData,
                       "every request ignores local cache data, whatever session sends it")
    }

    // MARK: - The session

    func testDefaultSession_isTheOneNoStoreSession() {
        let first = ClaudeMessagesProvider(configuration: config, keyProvider: PlaceholderKey())
        let second = ClaudeMessagesProvider(configuration: config, keyProvider: NoKey())

        XCTAssertTrue(first.session === NoStoreNetworkSession.session, "the default is the one no-store session")
        XCTAssertTrue(second.session === first.session, "every instance reuses the same session")
        XCTAssertFalse(first.session === URLSession.shared,
                       "the shared session caches on disk — it once stored Coach's requests, key included")
    }

    // MARK: - The missing key

    func testSend_withNoKey_throwsMissingKey_andMakesNoRequest() async {
        let counter = ClaudeTestTaskCounter()
        let session = URLSession(configuration: .ephemeral, delegate: counter, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let provider = ClaudeMessagesProvider(configuration: config, keyProvider: NoKey(), session: session)

        do {
            _ = try await provider.send(request())
            XCTFail("a missing key must throw before anything else")
        } catch {
            XCTAssertEqual(error as? LLMError, .missingKey)
        }
        XCTAssertEqual(counter.count, 0, "the injected session was handed no request")
    }

    /// The positive control for the test above: the same counting session DOES see a request when there is a key, so
    /// its zero is not a counter that never counts.
    func testSend_withAKey_handsTheSessionExactlyOneRequest() async throws {
        let counter = ClaudeTestTaskCounter()
        let session = URLSession(configuration: .ephemeral, delegate: counter, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var configuration = config
        configuration.endpoint = try XCTUnwrap(URL(string: "fitlog-test-no-network://claude.invalid/v1/messages"))
        let provider = ClaudeMessagesProvider(configuration: configuration, keyProvider: PlaceholderKey(),
                                              session: session)

        var caught: Error?
        do {
            let stream = try await provider.send(request())
            for try await _ in stream {}
        } catch {
            caught = error
        }
        var waitedSteps = 0
        while counter.count < 1 && waitedSteps < 500 {   // up to 5 s, in 10 ms steps
            try await Task.sleep(nanoseconds: 10_000_000)
            waitedSteps += 1
        }

        XCTAssertEqual(counter.count, 1, "the injected session was handed exactly one request")
        guard case .failure(let failure)? = caught as? LLMError else {
            return XCTFail("the unsupported scheme fails as a classified failure, got \(String(describing: caught))")
        }
        XCTAssertTrue(failure.detail.hasPrefix("URLError "), failure.detail)
        XCTAssertFalse(failure.detail.contains(claudeTestPlaceholderKey), "the key is never put in an error")
    }

    // MARK: - Capabilities

    func testCapabilities_declareStreamingAndNoWindow() {
        let provider = ClaudeMessagesProvider(configuration: config, keyProvider: PlaceholderKey())
        XCTAssertTrue(provider.capabilities.supportsStreaming)
        XCTAssertNil(provider.capabilities.maxContextTokens)
        XCTAssertEqual(provider.capabilities, LLMProviderCapabilities(supportsStreaming: true, maxContextTokens: nil))
    }
}

// MARK: - File-level test doubles

/// The placeholder key — never a real key.
private let claudeTestPlaceholderKey = "placeholder-not-a-real-key-7Q"

/// An injected session's delegate that counts every task the session creates — one per request it is handed. A
/// protocol method, `urlSession(_:didCreateTask:)`, is called for each task, so nothing is overridden.
private final class ClaudeTestTaskCounter: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    var count: Int {
        lock.lock(); defer { lock.unlock() }
        return value
    }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        lock.lock(); defer { lock.unlock() }
        value += 1
    }
}
