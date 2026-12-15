import Foundation

/// The ONE source of the app's consent store (feature "coach-health-readiness", slice 1) — every scope, the workout
/// consent and the Health consent (agent-layer A49) alike. Coach's composition takes its store from here, so the
/// Coach screen and every later Health surface read and write one store.
///
/// - **Normally** the UserDefaults store (`UserDefaultsAgentConsentStore()`), which keeps one record per scope per
///   provider, read from the chosen provider at each call. The unit-test host keeps it too.
/// - **In a UI-test launch** (DEBUG simulator builds only) one in-memory store, held for the length of the launch, so
///   a UI test never reads or writes the real consent records and a decision made in it lasts until the launch ends.
enum AgentHealthConsentSource {
    enum Mode: Equatable {
        /// The real UserDefaults store.
        case stored
        /// One in-memory store, not granted at the start, for the length of a UI-test launch.
        case launchMemory
    }

    /// PURE: a UI-test launch → `launchMemory`; anything else → `stored`.
    static func mode(isUITestLaunch: Bool) -> Mode {
        isUITestLaunch ? .launchMemory : .stored
    }

    /// The app's consent store, decided once per process.
    static let live: AgentConsentStore = {
        switch mode(isUITestLaunch: isUITestLaunch) {
        case .stored: return UserDefaultsAgentConsentStore()
        case .launchMemory: return InMemoryAgentConsentStore()
        }
    }()

    #if DEBUG && targetEnvironment(simulator)
    /// A UI-test launch is any `-uitest…` argument (the same rule as `UITestSeed` and `AIProviderChoiceSource`).
    private static var isUITestLaunch: Bool { UITestSeed.isUITestLaunch(ProcessInfo.processInfo.arguments) }
    #else
    private static let isUITestLaunch = false
    #endif
}
