import Foundation
import SwiftData

/// Composition root for the note-analysis card's model (Phase 5.1 Build G). In production it wires the
/// real OpenAI provider + the Keychain key + the UserDefaults consent store. Under a UI-test launch
/// argument it wires a SCRIPTED provider and a chosen consent state instead — so screenshots and the
/// gate never hit the live API (LOCKED #5). The scripted path is INERT unless a launch argument selects
/// it (mirrors `UITestSeed`).
enum NoteAnalysisComposition {

    @MainActor
    static func makeModel(context: ModelContext) -> NoteAnalysisModel {
        if let script = AgentUITestScript.fromLaunchArguments() {
            return NoteAnalysisModel(
                context: context,
                consent: script.consent,
                makeProvider: { script.provider })
        }
        return NoteAnalysisModel(
            context: context,
            consent: UserDefaultsAgentConsentStore(),
            makeProvider: { OpenAIResponsesProvider(configuration: AgentConfiguration(),
                                                    keyProvider: KeychainKeyProvider()) })
    }
}

/// A UI-test wiring: a scripted provider + a consent state, selected by launch argument. App-target
/// (like `UITestSeed`) so the app process can render each card state deterministically for screenshots,
/// with NO network. Only ever constructed when its argument is present.
struct AgentUITestScript {
    let provider: LLMProvider
    let consent: AgentConsentStore

    /// Parse the launch arguments once. Returns nil in production (no scripted argument present).
    static func fromLaunchArguments() -> AgentUITestScript? {
        let args = ProcessInfo.processInfo.arguments
        func granted() -> AgentConsentStore {
            let c = InMemoryAgentConsentStore()
            c.setDecision(granted: true, scope: .workout)
            return c
        }
        // ⚠️ FIXTURE TEXT — NOT A TEMPLATE FOR REAL OUTPUT. The `kg` below is HARDCODED and is wrong
        // for a user whose display unit is lbs (visible in screenshots/agent-layer/agent-layer-04). That
        // is acceptable HERE because a scripted provider replays this string under a `-uitestAgent…`
        // launch argument — it never comes from the agent. REAL answers must never hardcode a unit:
        // every figure comes from AgentToolRegistry via the injectable DisplayUnitProviding seam
        // (Phase 5.1 Build I, CLAUDE.md rule #4). Do not copy this shape into producing code.
        // v2 shape: a SHORT markdown answer (heading + a few bold-led bullets) — exercises the renderer.
        let answer = """
        ### Squat · last 3 months

        - **Jul 22** — Your note said *"felt weak,"* but this was your best session: **105 kg × 5** (e1RM **122.5 kg**), a period high.
        - **Jun 17** — *"Big session, a ton of volume"* overstates it: recorded volume was **1,200 kg**, among the lowest in the window.
        - **May 18** — Note *"tweaked knee"* lines up with a drop to **90 kg × 3** from **100 kg × 5** the week before.
        """
        if args.contains("-uitestAgentConsentPrompt") {
            // Not granted → tapping Run shows the consent prompt. Provider is never reached.
            return AgentUITestScript(provider: ScriptedAgentProvider(.fail), consent: InMemoryAgentConsentStore())
        }
        if args.contains("-uitestAgentCompleted") {
            return AgentUITestScript(provider: ScriptedAgentProvider(.text(answer)), consent: granted())
        }
        if args.contains("-uitestAgentRunning") {
            return AgentUITestScript(provider: ScriptedAgentProvider(.stall(answer)), consent: granted())
        }
        if args.contains("-uitestAgentDegraded") {
            return AgentUITestScript(provider: ScriptedAgentProvider(.degraded("Here is what I found so far,")), consent: granted())
        }
        if args.contains("-uitestAgentFailed") {
            return AgentUITestScript(provider: ScriptedAgentProvider(.fail), consent: granted())
        }
        return nil
    }
}

/// A deterministic `LLMProvider` for UI-test screenshots. It answers with TEXT only (it ignores the
/// offered tools), so the loop completes in one round — no tool execution, no network.
struct ScriptedAgentProvider: LLMProvider {
    enum Script {
        case text(String)       // stream the text, then complete → completed
        case stall(String)      // stream a little, then hang → stays running (for the running shot)
        case degraded(String)   // stream partial, then report over-budget usage → degraded
        case fail               // throw a permanent error → failed
    }

    let script: Script
    init(_ script: Script) { self.script = script }

    func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
        if case .fail = script { throw LLMError.permanent("scripted failure (UI test)") }
        let script = self.script
        return AsyncThrowingStream<LLMEvent, Error> { continuation in
            let task = Task {
                switch script {
                case .fail:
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
