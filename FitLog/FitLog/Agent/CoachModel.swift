import Foundation
import SwiftUI

/// The state behind the Coach surface (agent-layer component #10, Phase 5.2 Build 2a — the SHELL).
///
/// **This build does NOT run a turn.** There is no `AgentLoop`, no provider call, no tool call, no
/// consent prompt, and no `AgentTurn` read or write. The model holds the input text, the render phase,
/// and the starter behaviour, so the surface can exist and be screenshotted before anything is wired.
/// Build 2b adds turn execution. See `docs/features/coach.md`.
@MainActor
@Observable
final class CoachModel {

    /// The render states, reusing the vocabulary the note-analysis card established (Build G) minus the
    /// two consent steps — consent is not reachable from this surface until a turn can actually run.
    enum Phase: Equatable {
        case idle        // nothing asked yet → the empty state with its starters
        case running     // a turn is in flight (stop affordance) — injected only, in this build
        case completed   // a final answer
        case degraded    // a partial answer + a plain one-line reason
        case failed      // a plain error message
        case cancelled   // partial text, if any
    }

    private(set) var phase: Phase = .idle
    /// The answer text for the non-idle phases. Rendered as markdown once the turn SETTLES and as plain
    /// text while `running`, exactly as the note-analysis card does (Build J) — partial markdown never
    /// renders half-parsed.
    private(set) var answer: String = ""
    /// A plain one-line reason for `degraded`, or the error message for `failed`.
    private(set) var reason: String?

    /// What the user has typed. A starter fills this; nothing sends in this build.
    var input: String = ""
    /// Set when the user taps the inert ACT starter — drives a brief plain-language line.
    var showActNotice: Bool = false

    init(phase: Phase = .idle, answer: String = "", reason: String? = nil) {
        self.phase = phase
        self.answer = answer
        self.reason = reason
    }

    /// Build the model for a UI-test launch argument, or the plain idle model in production.
    static func forLaunchEnvironment() -> CoachModel {
        CoachUITestState.fromLaunchArguments()?.makeModel() ?? CoachModel()
    }

    // MARK: - Controls

    /// The send/stop button is a SINGLE control with three states (L16) — there is no separate Cancel.
    enum SendButtonState: Equatable {
        case disabled   // empty field: dim, not tappable
        case send       // text entered: accent, up-arrow
        case stop       // turn running: accent, square
    }

    var sendButtonState: SendButtonState {
        if phase == .running { return .stop }
        return input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .disabled : .send
    }

    /// Tapping a starter. **The enabled check is HERE, in Swift — not in the view's styling.** A dimmed
    /// appearance is a hint, not an enforcement: if inertness lived only in the view, a later layout
    /// change could quietly make ACT live, and the model could then claim a write it has no tool for.
    func tapStarter(_ starter: CoachStarter) {
        guard starter.isEnabled else {
            showActNotice = true      // explains, populates nothing, sends nothing
            return
        }
        input = starter.prompt
    }

    /// The empty state shows only while nothing has been asked AND nothing has been typed.
    var showsEmptyState: Bool {
        phase == .idle && input.isEmpty
    }
}

/// One tappable prompt starter in the Coach empty state (L15).
///
/// `isEnabled` is DATA, not styling: the ACT group ships visible but inert because no write tool exists
/// until 5.3. Showing it states the product's direction; making it live would spend real money to be
/// refused, and risks the model claiming a write it cannot perform.
struct CoachStarter: Identifiable, Equatable {
    /// The four starter groups (L15). ASK, ANALYSE, and PLAN are live in 5.2 — none needs a write tool.
    enum Group: String, CaseIterable, Identifiable {
        case ask = "ASK"
        case analyse = "ANALYSE"
        case plan = "PLAN"
        case act = "ACT"

        var id: String { rawValue }

        /// The one-line subtitle under the group label.
        var caption: String {
            switch self {
            case .ask: return "what happened"
            case .analyse: return "patterns in the data"
            case .plan: return "what to do next"
            case .act: return "change my data"
            }
        }

        /// ACT is tagged so the UI can render the marker without hardcoding the group in the view.
        var badge: String? { self == .act ? "LATER" : nil }
    }

    let id: String
    let group: Group
    /// The label shown on the chip AND the text placed in the input field when tapped.
    let prompt: String
    /// False ONLY for ACT in this build. Enforced by `CoachModel.tapStarter`, never by appearance.
    let isEnabled: Bool
}

/// The starter catalogue — ONE place, as data, never scattered through the view body.
enum CoachStarters {
    static let all: [CoachStarter] = [
        CoachStarter(id: "ask-last-session", group: .ask,
                     prompt: "How did my last session go?", isEnabled: true),
        CoachStarter(id: "ask-last-week", group: .ask,
                     prompt: "What did I train last week?", isEnabled: true),

        CoachStarter(id: "analyse-squat-trend", group: .analyse,
                     prompt: "Is my squat getting stronger over the last 3 months?", isEnabled: true),
        CoachStarter(id: "analyse-notes", group: .analyse,
                     prompt: "Do my session notes match how I actually performed?", isEnabled: true),

        CoachStarter(id: "plan-next-session", group: .plan,
                     prompt: "What should I focus on in my next session?", isEnabled: true),
        CoachStarter(id: "plan-stalled", group: .plan,
                     prompt: "Which exercises have stalled, and what would you change?", isEnabled: true),

        // INERT (L15). Write tools arrive in 5.3.
        CoachStarter(id: "act-log-set", group: .act,
                     prompt: "Log 3 sets of 8 at 60 kg on bench", isEnabled: false),
    ]

    static func starters(in group: CoachStarter.Group) -> [CoachStarter] {
        all.filter { $0.group == group }
    }

    /// The plain-language line shown when an inert starter is tapped.
    static let actNotice = "Changing your data from Coach arrives in a later update. For now Coach can read your training and answer questions about it."
}

/// A UI-test wiring for the Coach surface: a launch argument selects a starting phase + text, so each
/// state can be screenshotted deterministically. INERT unless its argument is present (mirrors
/// `UITestSeed` and `AgentUITestScript`). Nothing here can reach a network — this build has no provider.
struct CoachUITestState {
    let phase: CoachModel.Phase
    let answer: String
    let reason: String?

    func makeModel() -> CoachModel {
        CoachModel(phase: phase, answer: answer, reason: reason)
    }

    /// A short markdown answer that exercises the shared renderer (heading + bold-led bullets).
    static let sampleAnswer = """
    ### Squat · last 3 months

    - **Jul 22** — Your best session of the window: **105 kg × 5** (e1RM **122.5 kg**), even though the note said *"felt weak."*
    - **Jun 17** — Volume was **1,200 kg**, among the lowest in the period, not the "big session" the note describes.
    - **May 18** — A drop to **90 kg × 3** lines up with the *"tweaked knee"* note from that day.
    """

    static func fromLaunchArguments() -> CoachUITestState? {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-uitestCoachRunning") {
            return CoachUITestState(phase: .running, answer: "Looking at your squat sessions", reason: nil)
        }
        if args.contains("-uitestCoachCompleted") {
            return CoachUITestState(phase: .completed, answer: sampleAnswer, reason: nil)
        }
        if args.contains("-uitestCoachDegraded") {
            return CoachUITestState(phase: .degraded, answer: sampleAnswer,
                                    reason: "Stopped before finishing — this answer may be incomplete.")
        }
        if args.contains("-uitestCoachFailed") {
            return CoachUITestState(phase: .failed, answer: "", reason: "Couldn't reach the AI service.")
        }
        if args.contains("-uitestCoachEmpty") {
            return CoachUITestState(phase: .idle, answer: "", reason: nil)
        }
        return nil
    }
}
