import Foundation

/// Coach's network session — NOTHING it carries is ever written to disk (roadmap (db), 2026-10-12).
///
/// **WHY.** Coach once used the system's shared session, whose `URLCache` lives on disk in
/// `Library/Caches/<bundle id>/Cache.db`. Successful streamed turns were stored there, request headers
/// included — so the OpenAI key (the `Authorization: Bearer` header, in DEBUG builds) and, very likely,
/// the responses, which carry the user's training data, sat in a file that app-data container copies
/// and device backups pick up. See docs/security.md "Coach's network flow".
///
/// **THE RULE.** One session, built ONCE and reused: an `.ephemeral` configuration (no persistent
/// cache, cookie or credential storage), with `urlCache = nil` (no cache at all, not even in memory)
/// and `requestCachePolicy = .reloadIgnoringLocalCacheData`. It is `OpenAIResponsesProvider`'s default,
/// so every call site gets it without naming it. `urlCache = nil` is what stops anything being STORED;
/// the cache policies (here, and again on every request in `OpenAIResponsesProvider.makeURLRequest`)
/// only stop a cached answer being READ.
/// The gate's `verify-fitlog` step 4f forbids the shared session anywhere in the app's sources.
nonisolated enum NoStoreNetworkSession {

    /// The configuration Coach's session is built from — a fresh value each call, so tests can inspect it.
    static func configuration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return configuration
    }

    /// The ONE reused session (a session per request would leak its delegate queue and connections).
    static let session: URLSession = URLSession(configuration: configuration())
}
