import Foundation
import SwiftData

/// Composition root for the Coach surface's model (Phase 5.2 Build 2b), mirroring
/// the retired note-analysis card's composition root. In production it wires the sending provider for the chosen
/// provider and model, read per turn (`AIProviderSending`: OpenAI's or Claude's adapter, each with its own provider's
/// Keychain key) + the app's consent store. `choice` nil = the app's store (`AIProviderChoiceSource.live`).
/// Both paths take the consent store from its one source, `AgentHealthConsentSource.live`: the UserDefaults store,
/// or in a UI-test launch one in-memory store held for the launch.
/// Under a `-uitestCoach…` launch argument it wires a SCRIPTED provider and
/// a chosen consent state instead (a script that is granted grants `workout` on that store, and one whose
/// `healthGranted` is set grants `health` too, and the Health-answer marker is kept in memory for the launch,
/// `UITestLaunchConversationCutoff`), so screenshots and the gate never hit the live API (LOCKED #5). The
/// scripted path is INERT unless its argument is present, and exists only in DEBUG simulator builds. The states
/// are `CoachUITestState` (`Agent/CoachUITestState.swift`).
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
        if let script = CoachUITestState.fromLaunchArguments() ?? CoachUITestState.healthStateFromLaunchArguments()
            ?? CoachUITestState.slowStreamStateFromLaunchArguments() {
            let consent = AgentHealthConsentSource.live
            if script.granted { consent.setDecision(granted: true, scope: .workout) }
            if script.healthGranted { consent.setDecision(granted: true, scope: .health) }
            var pendingWrites = script.pendingWrites
            if script.copyCardFromStore,
               let card = CoachUITestState.copyCardProposal(
                   in: context, displayUnit: UserDefaultsDisplayUnitProvider().displayUnit, now: Date()) {
                // Slice 5 capture seam (one-card copy): ONE copy card for the newest FINISHED session, built by the
                // real plan and words. Nothing seeded → no card.
                pendingWrites.append(card)
            }
            if script.routineCardFromStore, let card = CoachUITestState.routineCardProposal(in: context) {
                // Slice 3 capture seam (routine cards): ONE routine card, recorded by the real `create_routine` handler.
                pendingWrites.append(card)
            }
            if script.setsCard {
                // Slice 4 capture seam (the sets card): ONE sets card, its text built by the real words in the app's unit.
                pendingWrites.append(CoachUITestState.setsCardProposal(displayUnit: UserDefaultsDisplayUnitProvider().displayUnit))
            }
            // Slice 5 capture seams (the delete cards): ONE delete card, recorded by the real handler for a seeded
            // finished workout. Nothing seeded → no card.
            if script.deleteWorkoutCardFromStore, let card = CoachUITestState.deleteWorkoutCardProposal(in: context) {
                pendingWrites.append(card)
            }
            if script.deleteExerciseCardFromStore, let card = CoachUITestState.deleteExerciseCardProposal(in: context) {
                pendingWrites.append(card)
            }
            // Slice 8 capture seam (the weigh-in delete card): the state stores ONE weigh-in and the real handler records
            // its card, in the app's display unit.
            if script.deleteWeighInCardFromStore,
               let card = CoachUITestState.deleteWeighInCardProposal(
                   in: context, displayUnit: UserDefaultsDisplayUnitProvider().displayUnit) {
                pendingWrites.append(card)
            }
            return CoachModel(context: context,
                              consent: consent,
                              makeProvider: { script.provider },
                              // The Health-answer marker lives in memory for the launch, like its consent store;
                              // the cutoff itself stays in UserDefaults (`UITestLaunchConversationCutoff`).
                              cutoffStore: UITestLaunchConversationCutoff.launch,
                              phase: script.phase,
                              answer: script.answer,
                              reason: script.reason,
                              question: script.question,
                              pendingWrites: pendingWrites)
        }
        #endif
        return CoachModel(
            context: context,
            consent: AgentHealthConsentSource.live,
            makeProvider: { AIProviderSending.makeProviderForCurrentChoice(choice: choice) })
    }
}

/// A deterministic `LLMProvider` for UI-test screenshots — no network. Every script but `rounds` answers with TEXT
/// only (it ignores the offered tools), so the loop completes in one round with no tool execution. `rounds` (DEBUG
/// simulator builds only) plays a script of rounds in order across the whole launch: a round is one named tool call,
/// which the loop really executes, or a text answer.
struct ScriptedAgentProvider: LLMProvider {
    enum Script {
        case text(String)       // stream the text, then complete → completed
        case stall(String)      // stream a little (no text for ""), then hang → stays running until cancelled
        case degraded(String)   // stream partial (no text for ""), then a reply cut at the reply limit → degraded
        case fail               // an out-of-credit stream error event, through the REAL decoder → failed
        #if DEBUG && targetEnvironment(simulator)
        case rounds(RoundQueue) // each request takes the next round of ONE queue shared by every turn of the launch
        #endif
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
        #if DEBUG && targetEnvironment(simulator)
        if case .rounds(let queue) = script {
            return Self.stream(for: queue.next() ?? .text(Self.roundsExhaustedAnswerDoNotCopy))
        }
        #endif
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
                case .text(let s):
                    for chunk in Self.chunks(s) {
                        continuation.yield(.textDelta(chunk))
                        try? await Task.sleep(nanoseconds: 40_000_000)
                    }
                    continuation.yield(.usage(inputTokens: 1200, outputTokens: 300, reasoningTokens: 80))
                    continuation.yield(.completed)
                    continuation.finish()
                case .stall(let s):
                    // An empty string yields no text at all, not even a space (`-uitestCoachStopBeforeAnswer`).
                    for chunk in (s.isEmpty ? [] : Self.chunks(s)).prefix(4) {
                        continuation.yield(.textDelta(chunk))
                        try? await Task.sleep(nanoseconds: 120_000_000)
                    }
                    try? await Task.sleep(nanoseconds: 120_000_000_000)   // hang: stays in `running`
                    continuation.finish()
                case .degraded(let s):
                    // An empty string yields no text at all (`-uitestCoachStoppedEmpty`: an empty stop).
                    if !s.isEmpty { continuation.yield(.textDelta(s)) }
                    // Ordinary usage, then `outputLimitReached`: a reply cut at the reply limit → the loop stops
                    // and returns `degraded`.
                    continuation.yield(.usage(inputTokens: 1200, outputTokens: 300, reasoningTokens: 80))
                    continuation.yield(.outputLimitReached)
                    continuation.yield(.completed)
                    continuation.finish()
                #if DEBUG && targetEnvironment(simulator)
                case .rounds:
                    continuation.finish()   // never reached: `send` answers a `rounds` script above
                #endif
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

#if DEBUG && targetEnvironment(simulator)
/// The conversation cutoff store of a UI-test launch's scripted path (DEBUG simulator builds only). The cutoff,
/// `setCutoff` and `clearCutoff` go UNCHANGED to `UserDefaultsConversationCutoff`, so the cutoff persists exactly as
/// in production (`StoreConversationHistory` reads it from there). The Health-answer marker (agent-layer A49) is kept
/// in memory instead, for the launch — as long as the launch's in-memory consent store (`AgentHealthConsentSource`)
/// holds the Health grant. Written to UserDefaults it outlived that grant: every later launch, and the unit-test
/// host, then saw "Health not granted + a live marker" and cut the conversation at its first turn.
final class UITestLaunchConversationCutoff: ConversationCutoffStore {
    /// The one store of the launch.
    static let launch = UITestLaunchConversationCutoff()

    private let persisted: UserDefaultsConversationCutoff
    private var marker: Date?

    /// `defaults` = where the cutoff persists; `.standard` in the app, a test's own suite in tests.
    init(defaults: UserDefaults = .standard) {
        persisted = UserDefaultsConversationCutoff(defaults: defaults)
    }

    func cutoff() -> Date? { persisted.cutoff() }
    func setCutoff(_ date: Date) { persisted.setCutoff(date) }
    func clearCutoff() { persisted.clearCutoff() }
    func healthAnswerMarker() -> Date? { marker }
    func setHealthAnswerMarker(_ date: Date) { marker = date }
}

extension ScriptedAgentProvider {
    /// One round of a `rounds` script.
    enum Round {
        /// One named tool call, then usage and `.completed`: the loop executes the tool and sends again.
        case toolCall(id: String, name: String, argumentsJSON: String)
        /// A text answer, streamed as `.text` streams, then usage and `.completed`.
        case text(String)
    }

    /// The rounds of a `rounds` script, consumed in order. A REFERENCE type inside the value-type provider, because
    /// `CoachComposition` hands Coach the same provider value for every turn: every turn's requests — a typed turn's
    /// rounds and a later continuation's — take from this one queue for the whole launch.
    final class RoundQueue {
        private var rounds: [Round]

        init(_ rounds: [Round]) { self.rounds = rounds }

        /// The next round, or nil once every round was taken.
        func next() -> Round? {
            rounds.isEmpty ? nil : rounds.removeFirst()
        }
    }

    /// ⚠️ FIXTURE ONLY. The short fixed answer to a request that finds the `rounds` queue empty. No figure, no unit.
    static let roundsExhaustedAnswerDoNotCopy = "That's all from the training log for now."

    /// The events of one round.
    private static func stream(for round: Round) -> AsyncThrowingStream<LLMEvent, Error> {
        AsyncThrowingStream<LLMEvent, Error> { continuation in
            let task = Task {
                switch round {
                case .toolCall(let id, let name, let argumentsJSON):
                    continuation.yield(.toolCall(id: id, name: name, argumentsJSON: argumentsJSON))
                    continuation.yield(.usage(inputTokens: 1200, outputTokens: 20, reasoningTokens: 40))
                case .text(let s):
                    for chunk in Self.chunks(s) {
                        continuation.yield(.textDelta(chunk))
                        try? await Task.sleep(nanoseconds: 40_000_000)
                    }
                    continuation.yield(.usage(inputTokens: 1200, outputTokens: 300, reasoningTokens: 80))
                }
                continuation.yield(.completed)
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
#endif
