import Foundation
import SwiftData

/// Composition root for the Coach surface's model (Phase 5.2 Build 2b), mirroring
/// the retired note-analysis card's composition root. In production it wires the sending provider for the chosen
/// provider and model, read per turn (`AIProviderSending`: OpenAI's or Claude's adapter, each with its own provider's
/// Keychain key) + the app's consent store. `choice` nil = the app's store (`AIProviderChoiceSource.live`).
/// Both paths take the consent store from its one source, `AgentHealthConsentSource.live`: the UserDefaults store,
/// or in a UI-test launch one in-memory store held for the launch.
/// Under a `-uitestCoach…` launch argument it wires a SCRIPTED provider and
/// a chosen consent state instead (a script that is granted grants `workout` on that store), so screenshots and the
/// gate never hit the live API (LOCKED #5). The
/// scripted path is INERT unless its argument is present, and exists only in DEBUG simulator builds.
///
/// Note what this does NOT do: it does not build an `AgentLoop`. The loop is created per-turn inside
/// `CoachModel` via `AgentLoop.live(...)`, the single composition point that attaches
/// `StoreConversationHistory` — so the conversation window cannot be silently dropped by a surface.
enum CoachComposition {

    @MainActor
    static func makeModel(context: ModelContext, choice: AIProviderChoiceStore? = nil) -> CoachModel {
        // The scripted path exists only in DEBUG SIMULATOR builds (data safety, 2026-10-04): on a physical device
        // or in Release, `CoachUITestState` is compiled out and Coach always gets the production wiring below.
        #if DEBUG && targetEnvironment(simulator)
        if let script = CoachUITestState.fromLaunchArguments() {
            let consent = AgentHealthConsentSource.live
            if script.granted { consent.setDecision(granted: true, scope: .workout) }
            var pendingWrites = script.pendingWrites
            if script.copySourceFromStore {
                // Slice 2 capture seam: a copy-start card for the newest FINISHED session, with the summary the
                // production start_session handler builds (`summaryForCopyStart`). Nothing seeded → no card.
                var newest = FetchDescriptor<WorkoutSession>(
                    predicate: #Predicate { $0.status == "finished" },
                    sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
                newest.fetchLimit = 1
                if let source = (try? context.fetch(newest))?.first {
                    let id = source.id.uuidString
                    pendingWrites.append(WriteProposal(
                        command: .startSession, payload: .startSession(StartSessionArgs(sourceSessionID: id)),
                        summary: ConfirmedAgentWrite.summaryForCopyStart(sourceID: id, in: context)))
                }
            }
            let model = CoachModel(context: context,
                                   consent: consent,
                                   makeProvider: { script.provider },
                                   phase: script.phase,
                                   answer: script.answer,
                                   reason: script.reason,
                                   question: script.question,
                                   pendingWrites: pendingWrites)
            // Follow-up (y) capture seam: a copy mid-way with a retired card and the "Set 2 of 7" card.
            if script.copySetCardScene { model.seedCopySetCardScene() }
            return model
        }
        #endif
        return CoachModel(
            context: context,
            consent: AgentHealthConsentSource.live,
            makeProvider: { AIProviderSending.makeProviderForCurrentChoice(choice: choice) })
    }
}

/// A deterministic `LLMProvider` for UI-test screenshots. It answers with TEXT only (it ignores the
/// offered tools), so the loop completes in one round — no tool execution, no network.
struct ScriptedAgentProvider: LLMProvider {
    enum Script {
        case text(String)       // stream the text, then complete → completed
        case stall(String)      // stream a little, then hang → stays running (for the running shot)
        case degraded(String)   // stream partial, then report over-budget usage → degraded
        case fail               // an out-of-credit stream error event, through the REAL decoder → failed
        case silent             // no text, no tool call — completes with NOTHING (Slice 2: a paused copy)
    }

    /// ⚠️ FIXTURE ONLY. An in-stream error event in the NESTED shape a device received on 2026-10-04 (out of
    /// credit), with the message text replaced by a placeholder. It is fed to `ResponsesStreamDecoder` — the
    /// production parser — so the failed capture shows the copy the classifier and settle actually produce.
    static let outOfCreditEventLineDoNotCopy =
        #"data: {"type":"error","error":{"type":"insufficient_quota","code":"credit_balance_exhausted","message":"(fixture)","param":null},"sequence_number":2}"#

    let script: Script
    init(_ script: Script) { self.script = script }

    func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
        let script = self.script
        return AsyncThrowingStream<LLMEvent, Error> { continuation in
            let task = Task {
                switch script {
                case .fail:
                    // The decoder THROWS the classified failure for an error event; finish the stream with it,
                    // exactly as `OpenAIResponsesProvider` does.
                    do {
                        _ = try ResponsesStreamDecoder.events(forSSELine: Self.outOfCreditEventLineDoNotCopy)
                        continuation.finish()
                    } catch {
                        continuation.finish(throwing: error)
                    }
                case .silent:
                    continuation.yield(.usage(inputTokens: 1200, outputTokens: 0, reasoningTokens: 40))
                    continuation.yield(.completed)
                    continuation.finish()
                case .text(let s):
                    for chunk in Self.chunks(s) {
                        continuation.yield(.textDelta(chunk))
                        try? await Task.sleep(nanoseconds: 40_000_000)
                    }
                    continuation.yield(.usage(inputTokens: 1200, outputTokens: 300, reasoningTokens: 80))
                    continuation.yield(.completed)
                    continuation.finish()
                case .stall(let s):
                    for chunk in Self.chunks(s).prefix(4) {
                        continuation.yield(.textDelta(chunk))
                        try? await Task.sleep(nanoseconds: 120_000_000)
                    }
                    try? await Task.sleep(nanoseconds: 120_000_000_000)   // hang: stays in `running`
                    continuation.finish()
                case .degraded(let s):
                    continuation.yield(.textDelta(s))
                    // Over the 100k per-turn budget → the loop stops and returns `degraded`.
                    continuation.yield(.usage(inputTokens: 120_000, outputTokens: 0, reasoningTokens: 0))
                    continuation.yield(.completed)
                    continuation.finish()
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Split into word-ish chunks so the text visibly streams.
    private static func chunks(_ s: String) -> [String] {
        s.split(separator: " ", omittingEmptySubsequences: false).map { String($0) + " " }
    }
}
