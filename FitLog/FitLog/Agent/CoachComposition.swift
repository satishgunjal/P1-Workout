import Foundation
import SwiftData

/// Composition root for the Coach surface's model (Phase 5.2 Build 2b), mirroring
/// `NoteAnalysisComposition`. In production it wires the real OpenAI provider + Keychain key + the
/// UserDefaults consent store. Under a `-uitestCoach…` launch argument it wires a SCRIPTED provider and
/// a chosen consent state instead, so screenshots and the gate never hit the live API (LOCKED #5). The
/// scripted path is INERT unless its argument is present.
///
/// Note what this does NOT do: it does not build an `AgentLoop`. The loop is created per-turn inside
/// `CoachModel` via `AgentLoop.live(...)`, the single composition point that attaches
/// `StoreConversationHistory` — so the conversation window cannot be silently dropped by a surface.
enum CoachComposition {

    @MainActor
    static func makeModel(context: ModelContext) -> CoachModel {
        if let script = CoachUITestState.fromLaunchArguments() {
            let consent = InMemoryAgentConsentStore()
            if script.granted { consent.setDecision(granted: true, scope: .workout) }
            return CoachModel(context: context,
                              consent: consent,
                              makeProvider: { script.provider },
                              phase: script.phase,
                              answer: script.answer,
                              reason: script.reason)
        }
        return CoachModel(
            context: context,
            consent: UserDefaultsAgentConsentStore(),
            makeProvider: { OpenAIResponsesProvider(configuration: AgentConfiguration(),
                                                    keyProvider: KeychainKeyProvider()) })
    }
}
