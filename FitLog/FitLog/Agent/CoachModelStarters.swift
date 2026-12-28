import Foundation

// The starters of the Coach empty state, moved word for word out of `CoachModel.swift` (to make room there for the
// routine cards' Confirm). `CoachModel.starters(in:)` (`CoachModelHealthStarter.swift`) is what the view lists.

/// One tappable prompt starter in the Coach empty state. Every starter is live — tapping it fills the
/// input field with its prompt. (Through Phase 5.2 an ACT group shipped visible-but-inert with a "LATER"
/// badge because no write tool existed; write tools shipped in 5.3/5.3b/5.3c, so the inert ACT placeholder
/// and its "arrives later" copy were removed — L15 amended 2026-09-21. Coach writes flow through the normal
/// conversation: the user asks in plain language and gets a confirm card. Adding a live ACT starter is a
/// deferred, separate feature — not reintroduced here.)
struct CoachStarter: Identifiable, Equatable {
    /// The starter groups — all live.
    enum Group: String, CaseIterable, Identifiable {
        case ask = "ASK"
        case analyse = "ANALYSE"
        case plan = "PLAN"

        var id: String { rawValue }

        /// The one-line subtitle under the group label.
        var caption: String {
            switch self {
            case .ask: return "what happened"
            case .analyse: return "patterns in the data"
            case .plan: return "what to do next"
            }
        }
    }

    let id: String
    let group: Group
    /// The label shown on the chip AND the text placed in the input field when tapped.
    let prompt: String
}

/// The starter catalogue — ONE place, as data, never scattered through the view body.
enum CoachStarters {
    static let all: [CoachStarter] = [
        CoachStarter(id: "ask-last-session", group: .ask,
                     prompt: "How did my last session go?"),
        CoachStarter(id: "ask-last-week", group: .ask,
                     prompt: "What did I train last week?"),

        CoachStarter(id: "analyse-squat-trend", group: .analyse,
                     prompt: "Is my squat getting stronger over the last 3 months?"),
        CoachStarter(id: "analyse-notes", group: .analyse,
                     prompt: "Do my session notes match how I actually performed?"),

        CoachStarter(id: "plan-next-session", group: .plan,
                     prompt: "What should I focus on in my next session?"),
        CoachStarter(id: "plan-stalled", group: .plan,
                     prompt: "Which exercises have stalled, and what would you change?"),
    ]

    static func starters(in group: CoachStarter.Group) -> [CoachStarter] {
        all.filter { $0.group == group }
    }
}
