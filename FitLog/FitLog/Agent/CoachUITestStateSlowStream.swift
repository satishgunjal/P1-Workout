import Foundation

// SIMULATOR-ONLY (data safety, 2026-10-04), like `CoachUITestState`: compiled out on a device and in Release.
#if DEBUG && targetEnvironment(simulator)
/// The slow stream's UI-test state (`-uitestCoachSlowStream`): idle, the workout consent granted, and a provider whose
/// answer arrives slowly enough for a UI test to look at the screen between two pieces.
extension CoachUITestState {

    /// The state, or nil without its argument. In `CoachComposition.makeModel`'s chain, after the other states.
    static func slowStreamStateFromLaunchArguments() -> CoachUITestState? {
        guard ProcessInfo.processInfo.arguments.contains("-uitestCoachSlowStream") else { return nil }
        return CoachUITestState(phase: .idle, answer: "", reason: nil, provider: SlowStreamAgentProvider(),
                                granted: true, question: "How did my last session go?")
    }
}

/// A deterministic `LLMProvider` with no network: every question of the launch gets the same answer, in eight pieces
/// 0.3 seconds apart. A type of its own, because `ScriptedAgentProvider` cuts its text at the spaces and sends it far
/// faster.
struct SlowStreamAgentProvider: LLMProvider {
    static let pieceCount = 8
    /// Before each piece, the first included.
    static let pieceInterval: Duration = .milliseconds(300)
    /// How long the stream stays open after the last piece, so that a UI test can look at the WHOLE answer, or finish a
    /// scroll, while the turn is still in flight: 8 seconds, because XCUITest performs a gesture only after the pieces
    /// have come, and one snapshot of a long conversation is slow.
    static let openAfterLastPiece: Duration = .seconds(8)

    /// ⚠️ FIXTURE ONLY. Piece `number`, counted from 1. An empty line stands between two pieces, so each one makes the
    /// answer taller and the settled markdown shows each as a paragraph of its own.
    static func piece(_ number: Int) -> String {
        (number == 1 ? "" : "\n\n") + "Slow stream piece \(number)."
    }

    func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
        AsyncThrowingStream<LLMEvent, Error> { continuation in
            let task = Task {
                do {
                    for number in 1...Self.pieceCount {
                        try await Task.sleep(for: Self.pieceInterval)
                        continuation.yield(.textDelta(Self.piece(number)))
                    }
                    try await Task.sleep(for: Self.openAfterLastPiece)
                    continuation.yield(.usage(inputTokens: 1200, outputTokens: 300, reasoningTokens: 80))
                    continuation.yield(.completed)
                } catch {
                    // Cancelled: no further piece; the stream simply ends, as a real one does.
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
#endif
