import Foundation

/// A pass-through `LLMProvider` that TAPS the visible text as it streams (Phase 5.1 Build G). It wraps
/// any provider, forwards every event to the loop unchanged, and side-channels each `.textDelta` to an
/// `onDelta` callback so the UI can show tokens AS THEY ARRIVE (LOCKED #2) — WITHOUT changing the agent
/// loop, the registry, or the tools. The loop consumes this exactly like the real provider; it never
/// knows a tap is present.
///
/// Ordering is preserved because the single upstream stream is iterated once, in order, and each delta
/// is handed to `onDelta` before the event is yielded onward. The card feeds `onDelta` into a serial
/// `AsyncStream` it consumes on the main actor, so the on-screen text matches the stream order.
struct StreamingTapProvider: LLMProvider {
    private let wrapped: LLMProvider
    private let onDelta: @Sendable (String) -> Void

    init(_ wrapped: LLMProvider, onDelta: @escaping @Sendable (String) -> Void) {
        self.wrapped = wrapped
        self.onDelta = onDelta
    }

    func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
        // Pre-flight faults (missing key, un-encodable body) still throw HERE, before any tap.
        let upstream = try await wrapped.send(request)
        let onDelta = self.onDelta   // capture the Sendable closure, not `self`/`wrapped`.
        return AsyncThrowingStream<LLMEvent, Error> { continuation in
            let task = Task {
                do {
                    for try await event in upstream {
                        if case .textDelta(let delta) = event { onDelta(delta) }
                        continuation.yield(event)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
