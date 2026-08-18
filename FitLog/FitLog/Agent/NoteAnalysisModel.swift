import Foundation
import Combine
import SwiftData

/// The state machine behind the note-analysis card on Analytics (agent-layer note-analysis card,
/// Phase 5.1 Build G). ON-DEMAND ONLY: nothing runs until the user taps Run — an automatic run would
/// spend money on every tab visit and fire the consent prompt at a moment the user did not choose.
///
/// It respects the consent gate (the turn is driven through `AgentLoop.perform`, the sole gated entry)
/// and NEVER auto-grants. Streaming text arrives via a `StreamingTapProvider` so the answer appears as
/// it is generated (LOCKED #2). It reads the LAST `AgentTurn` on creation — the turn log is the store,
/// so no new persistence is added.
///
/// The question is FIXED in code for this build (the user does not type it) and is stamped
/// `promptVersion` "v1" via `AgentConfiguration` (its default). Tokens/cost are deliberately NOT shown.
@MainActor
final class NoteAnalysisModel: ObservableObject {

    /// The seven distinct render states (component spec). `consentPrompt` is the transient asking step.
    enum Phase: Equatable {
        case idle            // no turn yet → the run button
        case consentPrompt   // first run: asking for the workout scope
        case running         // streaming in progress (+ cancel)
        case completed       // final answer
        case degraded        // partial answer + a plain one-line reason
        case failed          // a plain error message + the run button
        case cancelled       // partial text (if any) + the run button
        case consentDeclined // short explanation + the run button
    }

    @Published private(set) var phase: Phase = .idle
    /// The streamed / partial / final answer text (whichever the phase implies).
    @Published private(set) var text: String = ""
    /// A plain one-line reason for `degraded`, or the error message for `failed`.
    @Published private(set) var reason: String?

    /// The fixed question for this build (the user does not type it). Same shape proven by the live
    /// smoke runs. Stamped as promptVersion "v1" (AgentConfiguration default).
    static let question = """
    Look at the last three months. Have my session notes lined up with how I actually performed? \
    Call out anything specific you find.
    """

    private let context: ModelContext
    private let consent: AgentConsentStore
    private let configuration: AgentConfiguration
    private let makeProvider: () -> LLMProvider
    private var runTask: Task<Void, Never>?

    init(context: ModelContext,
         consent: AgentConsentStore,
         configuration: AgentConfiguration = AgentConfiguration(),
         makeProvider: @escaping () -> LLMProvider) {
        self.context = context
        self.consent = consent
        self.configuration = configuration
        self.makeProvider = makeProvider
        loadLastTurn()
    }

    // MARK: - Intent

    /// Run tapped. If the `workout` scope is already granted, start immediately; otherwise ASK — never
    /// auto-grant. On-demand only: this is the only thing that ever starts a turn.
    func runTapped() {
        guard phase != .running else { return }
        if consent.isGranted(.workout) {
            startRun()
        } else {
            phase = .consentPrompt
        }
    }

    /// The user allowed the workout scope in the consent prompt → record it and run.
    func grantConsentAndRun() {
        consent.setDecision(granted: true, scope: .workout)
        startRun()
    }

    /// The user declined → record the decision and show the declined state. NO provider call is made.
    func declineConsent() {
        consent.setDecision(granted: false, scope: .workout)
        text = ""
        reason = nil
        phase = .consentDeclined
    }

    /// Cancel a running turn. The loop returns a `cancelled` turn with whatever partial text arrived.
    func cancel() {
        runTask?.cancel()
    }

    // MARK: - Run

    private func startRun() {
        text = ""
        reason = nil
        phase = .running

        // A serial channel for streamed deltas, consumed in order on the main actor.
        let (deltas, continuation) = AsyncStream<String>.makeStream()
        let consumer = Task { @MainActor [weak self] in
            for await delta in deltas { self?.text += delta }
        }

        runTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let tapped = StreamingTapProvider(self.makeProvider(), onDelta: { continuation.yield($0) })
            let loop = AgentLoop(
                provider: tapped,
                toolExecutor: AgentToolRegistry(context: self.context),
                context: self.context,
                configuration: self.configuration,
                consent: self.consent)

            let outcome = await loop.perform(userText: Self.question)
            continuation.finish()
            await consumer.value   // drain any remaining buffered deltas before we settle
            self.settle(outcome)
        }
    }

    private func settle(_ outcome: AgentRunOutcome) {
        switch outcome {
        case .ran(let turn):
            applyTurn(turn)
        case .consentRequired:
            // Defensive: startRun is only reached with consent present, so this should not occur.
            phase = .consentDeclined
        }
    }

    // MARK: - Reading the last turn (the turn log is the store — no new persistence)

    private func loadLastTurn() {
        var descriptor = FetchDescriptor<AgentTurn>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        descriptor.fetchLimit = 1
        guard let turn = try? context.fetch(descriptor).first else { return }
        applyTurn(turn)
    }

    private func applyTurn(_ turn: AgentTurn) {
        switch turn.statusKind {
        case .completed:
            text = turn.responseText
            reason = nil
            phase = .completed
        case .degraded:
            text = turn.responseText
            reason = "Stopped before finishing — this is the partial answer."
            phase = .degraded
        case .failed:
            text = ""
            reason = turn.errorMessage ?? "Something went wrong. Please try again."
            phase = .failed
        case .cancelled:
            text = turn.responseText
            reason = nil
            phase = .cancelled
        case .none:
            phase = .idle
        }
    }
}
