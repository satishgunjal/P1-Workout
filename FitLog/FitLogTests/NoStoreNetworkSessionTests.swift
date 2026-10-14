import XCTest
@testable import FitLog

/// Coach's traffic is never written to disk (roadmap (db), 2026-10-12): the provider's default session is
/// the one reused no-store session — never the system's shared one, whose cache is on disk — and every
/// request ignores local cache data. NO live network: nothing here sends a request. The key is a
/// placeholder string, never a real key.
@MainActor
final class NoStoreNetworkSessionTests: XCTestCase {

    private struct PlaceholderKey: KeyProvider {
        func apiKey() throws -> String { "placeholder-not-a-real-key" }
    }

    func testProviderDefaultSession_isTheNoStoreSession_notTheSharedOne() {
        let provider = OpenAIResponsesProvider(keyProvider: PlaceholderKey())
        XCTAssertTrue(provider.session === NoStoreNetworkSession.session,
                      "the provider's default must be the no-store session, so no call site can miss it")
        XCTAssertFalse(provider.session === URLSession.shared,
                       "the shared session caches on disk — it stored Coach's requests, key included")
    }

    func testNoStoreSession_hasNoCache_andIgnoresLocalCacheData() {
        let configuration = NoStoreNetworkSession.session.configuration
        XCTAssertNil(configuration.urlCache, "no URL cache at all — nothing can be stored, on disk or in memory")
        XCTAssertEqual(configuration.requestCachePolicy, .reloadIgnoringLocalCacheData)
        // The factory itself, so a rebuilt session gets the same rule.
        XCTAssertNil(NoStoreNetworkSession.configuration().urlCache)
        XCTAssertEqual(NoStoreNetworkSession.configuration().requestCachePolicy, .reloadIgnoringLocalCacheData)
    }

    func testNoStoreSession_isOneReusedInstance() {
        let a = OpenAIResponsesProvider(keyProvider: PlaceholderKey())
        let b = OpenAIResponsesProvider(configuration: AgentConfiguration(), keyProvider: PlaceholderKey())
        XCTAssertTrue(a.session === b.session, "every provider reuses ONE session, never one per provider")
        XCTAssertTrue(NoStoreNetworkSession.session === NoStoreNetworkSession.session)
    }

    func testMakeURLRequest_ignoresLocalCacheData() throws {
        let request = LLMRequest(messages: [LLMMessage(role: .user, content: "hi")],
                                 modelId: "m", reasoningEffort: "low", maxOutputTokens: 100)
        let urlRequest = try OpenAIResponsesProvider.makeURLRequest(
            request, endpoint: AgentConfiguration().endpoint, key: "placeholder-not-a-real-key")
        XCTAssertEqual(urlRequest.cachePolicy, .reloadIgnoringLocalCacheData,
                       "every request ignores local cache data, whatever session sends it")
    }
}
