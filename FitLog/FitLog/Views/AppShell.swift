import Foundation
import SwiftData

/// The five tab-bar slots (Phase 5.2 Build 2a, shell-gate L2).
///
/// Four are real destinations. **`coach` is not a destination — it is an action**: selecting it presents
/// a full-screen cover and the selected tab never changes (L1). It still needs a `Hashable` tag because
/// `TabView` selection is tag-driven; that tag is the thing `AppShellModel.select` intercepts.
enum AppTab: Hashable, CaseIterable {
    case today, history, progress, stats, coach

    /// The DISPLAYED label. `stats` shows "Stats" — a display-string rename only (Analytics keeps its
    /// view, file name, screenshots, and owner doc; see docs/features/analytics.md).
    var label: String {
        switch self {
        case .today: return "Today"
        case .history: return "History"
        case .progress: return "Progress"
        case .stats: return "Stats"
        case .coach: return "Coach"
        }
    }

    var systemImage: String {
        switch self {
        case .today: return "house.fill"
        case .history: return "clock.fill"
        case .progress: return "chart.line.uptrend.xyaxis"
        case .stats: return "chart.bar.xaxis"
        case .coach: return "sparkles"
        }
    }
}

/// Owns which tab is selected, whether the Coach cover is up, **and the `CoachModel` itself**.
///
/// **Why this is a model and not just `@State` in `ContentView`:** two load-bearing rules live here, and
/// both should be assertable in a unit test rather than only visible on screen.
/// - **L1** — selecting Coach presents a cover and leaves the selected tab untouched. That is the whole
///   mechanism of the fifth slot.
/// - **L17** — the `CoachModel` is retained HERE, above the cover, so a running turn survives dismissal.
///   If the cover owned it, closing Coach mid-answer would cancel the turn.
@MainActor
@Observable
final class AppShellModel {

    /// The REAL selected destination. It can never become `.coach` (see `select`).
    private(set) var selectedTab: AppTab = .today
    /// Whether the Coach full-screen cover is presented.
    var isCoachPresented: Bool = false

    /// The Coach conversation model, created ONCE and retained here — ABOVE the cover (L17).
    ///
    /// A running turn must survive dismissal: close Coach mid-answer, go to History, come back, and the
    /// answer is still streaming or finished. If `CoachView` owned this as `@State` it would be
    /// destroyed with the cover and the turn cancelled — which is exactly what Build 2a had, and why
    /// L17 was left recorded-but-unsatisfied until now.
    private var coachModel: CoachModel?
    /// How the Coach model is built. nil = the production composition (`CoachComposition.makeModel`), resolved in
    /// `coach(context:)` rather than as a default argument (the main-actor default-argument rule). Tests only.
    private let makeCoach: ((ModelContext) -> CoachModel)?

    init(selectedTab: AppTab = .today, makeCoach: ((ModelContext) -> CoachModel)? = nil) {
        self.selectedTab = selectedTab
        self.makeCoach = makeCoach
    }

    /// The Coach model for this session. Repeated calls return the SAME instance, so re-presenting the
    /// cover re-attaches to a turn already in flight rather than starting a fresh, empty surface.
    func coach(context: ModelContext) -> CoachModel {
        if let existing = coachModel { return existing }
        let created = makeCoach?(context) ?? CoachComposition.makeModel(context: context)
        coachModel = created
        return created
    }

    /// The interception point (L1). Selecting the Coach tag presents the cover and returns WITHOUT
    /// writing `.coach` into `selectedTab`, so the tab bar re-renders with the tab the user was already
    /// on. Closing the cover therefore lands them back where they came from with no extra bookkeeping —
    /// there is no "previous tab" to store, because the selection never moved.
    ///
    /// Opening the cover is also where a copy whose workout ended elsewhere is ended (follow-up bk): every Coach
    /// tap passes through here, BEFORE the cover renders, so stale "Copy paused." state never shows, even for a frame.
    /// Before the first open there is no model, so there is no copy either.
    func select(_ tab: AppTab) {
        guard tab != .coach else {
            coachModel?.endCopyIfItsWorkoutEnded()
            isCoachPresented = true
            return
        }
        selectedTab = tab
    }
}
