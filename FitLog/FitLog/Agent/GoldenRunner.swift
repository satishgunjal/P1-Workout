#if DEBUG
import Foundation
import SwiftData

/// Runs the golden set against the current provider and records the answers (agent-layer #19, Build 11).
/// **`#if DEBUG` — an operator tool, compiled out of release** (the `AgentKeyDebugStore` precedent).
///
/// **LOCKED #5 — live calls NEVER run in the gate, and no test triggers a live run.** Three structural
/// guarantees, not intentions: (1) the whole runner is `#if DEBUG`, so it is not in release; (2) it has no
/// provider default — a caller MUST inject `makeProvider`, so a test cannot accidentally reach the network
/// (it passes `ScriptedAgentProvider`); (3) the only place a real `OpenAIResponsesProvider` is wired is the
/// `#if DEBUG` view composition, reachable only by an explicit operator tap. Running is on-demand.
///
/// **Golden turns are DELETED after capture** so they never reach Coach's thread (see `GoldenRunRecord`).
/// A run goes THROUGH `AgentLoop.perform` unchanged, so it honours the consent gate and the spend gate:
/// if the operator's monthly cap is already reached, the run stops (partial). Interruptible per case.
@MainActor
@Observable
final class GoldenRunner {
    enum Phase: Equatable { case idle, running, finished }

    private(set) var phase: Phase = .idle
    private(set) var completed = 0
    let total: Int
    /// The record produced by the last (or in-flight) run — drives the comparison view.
    private(set) var record: GoldenRunRecord?

    private let context: ModelContext
    private let makeProvider: () -> LLMProvider
    private let cases: [GoldenCase]
    private let store: GoldenRunStore
    private let consent: AgentConsentStore?
    private let spendGate: AgentSpendGate?
    private var task: Task<Void, Never>?

    /// `cases`/`store` are nil-defaulted and resolved in the body (not as default arguments) to avoid the
    /// main-actor default-argument warning — the `AgentLoop` init convention. Tests inject both explicitly.
    init(context: ModelContext,
         makeProvider: @escaping () -> LLMProvider,
         cases: [GoldenCase]? = nil,
         store: GoldenRunStore? = nil,
         consent: AgentConsentStore? = nil,
         spendGate: AgentSpendGate? = nil) {
        self.context = context
        self.makeProvider = makeProvider
        let resolvedCases = cases ?? GoldenSetCatalog.cases
        self.cases = resolvedCases
        self.store = store ?? GoldenRunStore()
        self.consent = consent
        self.spendGate = spendGate
        self.total = resolvedCases.count
    }

    func start() {
        guard phase != .running else { return }
        phase = .running
        completed = 0

        // Memory fingerprint captured ONCE, at run start (item 4). The operator does not edit memory
        // mid-run; this is the only record of what memory shaped the run, since AgentTurn drops it.
        let memory = StoreAgentMemory(context: context).currentMemories()
        var rec = GoldenRunRecord(runId: UUID(), startedAt: Date(),
                                  goldenSetVersion: GoldenSetCatalog.version,
                                  memoryFacts: memory, results: [], partial: false, stopReason: nil)
        record = rec

        task = Task { @MainActor [weak self] in
            guard let self else { return }
            for c in self.cases {
                if Task.isCancelled { rec.partial = true; rec.stopReason = "stopped"; break }

                let loop = AgentLoop.live(context: self.context,
                                          provider: self.makeProvider(),
                                          consent: self.consent,
                                          spendGate: self.spendGate)
                let outcome = await loop.perform(userText: c.question)

                switch outcome {
                case .ran(let turn):
                    rec.results.append(GoldenCaseResult(
                        caseId: c.id, question: c.question, answer: turn.responseText, status: turn.status,
                        modelId: turn.modelId, reasoningEffort: turn.reasoningEffort,
                        promptVersion: turn.promptVersion, toolCallsJSON: turn.toolCallsJSON,
                        inputTokens: turn.inputTokens, outputTokens: turn.outputTokens,
                        reasoningTokens: turn.reasoningTokens, durationMs: turn.durationMs))
                    // DELETE the transient turn — keep golden answers out of Coach's thread and the store.
                    self.context.delete(turn)
                    try? self.context.save()
                    self.completed += 1
                    self.record = rec       // publish progress after each case

                case .capReached:
                    rec.partial = true; rec.stopReason = "spend cap reached"
                case .consentRequired:
                    rec.partial = true; rec.stopReason = "consent not granted"
                }
                if rec.partial && outcome.stoppedTheRun { break }
            }
            self.finish(rec)
        }
    }

    func stop() { task?.cancel() }

    private func finish(_ rec: GoldenRunRecord) {
        try? store.save(rec)
        record = rec
        phase = .finished
    }
}

private extension AgentRunOutcome {
    /// A cap/consent block stops the whole run; a normal `.ran` continues.
    var stoppedTheRun: Bool {
        switch self {
        case .capReached, .consentRequired: return true
        case .ran: return false
        }
    }
}
#endif
