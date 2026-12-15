import Foundation
import Observation

/// The logic behind Settings → Coach's Permissions group (`SettingsCoachPermissionsGroup`; docs/features/
/// settings-export.md, "The Coach screen"; feature "coach-health-readiness", decisions 31–35).
///
/// - **Two switches, read from the store each time.** Workout Data reads `isGranted(.workout)` and Health Data reads
///   `isGranted(.health)` on the ONE consent source, for the provider chosen at the moment of reading — nothing is
///   cached, so after the provider changes the switches show that provider's records. `revision` is bumped on every
///   write and every appear, so SwiftUI redraws the switches whenever the store may have changed.
/// - **Turning a switch on never grants by itself.** It raises an alert; only its Allow records a grant (for that
///   scope alone), and its Cancel records nothing.
/// - **Workout Data off** records a declined workout consent at once, with no alert; the Health record is untouched.
/// - **Health Data off** raises "Turn Off Health Data?"; its Turn Off records a declined Health consent AND sets the
///   conversation cutoff to `now()` (agent-layer A49): earlier answers may hold Health figures. Nothing is deleted —
///   turns, memory facts, the workout consent, the spend cap and the other provider's records all stay.
///
/// One method per alert button (`allowTapped`, `cancelTapped`, `turnOffTapped`), so a unit test drives exactly what the
/// buttons call.
@MainActor
@Observable
final class SettingsCoachPermissionsModel {

    /// The alert waiting for an answer.
    enum PendingAlert: Equatable {
        /// "Send workout data to AI?" — Cancel / Allow.
        case allowWorkout
        /// "Send Health data to AI?" — Cancel / Allow.
        case allowHealth
        /// "Turn Off Health Data?" — Cancel / Turn Off.
        case turnOffHealth
    }

    /// The group's words, character for character (displayed copy, approved for the feature).
    enum Words {
        static let header = "Permissions"
        static let workoutLabel = "Workout Data"
        static let healthLabel = "Health Data"
        static let workoutAllowTitle = "Send workout data to AI?"
        static let healthAllowTitle = "Send Health data to AI?"
        static let turnOffTitle = "Turn Off Health Data?"
        static let turnOffMessage = "Coach stops reading your Health data. Your Coach conversation is cleared too, because earlier answers may hold Health figures — nothing is deleted, and this can't be undone here."
        static let cancel = "Cancel"
        static let allow = "Allow"
        static let turnOff = "Turn Off"

        /// The footnote under the group, by provider.
        static func footnote(for provider: AIProvider) -> String {
            switch provider {
            case .openAI:
                return "What Coach may send to the OpenAI API to answer your questions. Turning Health Data off also clears your Coach conversation."
            case .anthropic:
                return "What Coach may send to Anthropic's Claude API to answer your questions. Turning Health Data off also clears your Coach conversation."
            }
        }
    }

    /// The alert showing, or nil.
    private(set) var pendingAlert: PendingAlert?
    /// Bumped on every write and every appear; the switches read it, so SwiftUI redraws them.
    private(set) var revision = 0
    /// The alert raised last — kept so the alert's title does not go blank while it is being dismissed.
    @ObservationIgnored private var lastRaised: PendingAlert = .allowWorkout

    private let consent: AgentConsentStore
    private let cutoffStore: ConversationCutoffStore
    private let choice: AIProviderChoiceStore
    private let now: () -> Date

    /// Every argument nil = production: the one consent source (`AgentHealthConsentSource.live`), the store Clear
    /// Conversation writes (`UserDefaultsConversationCutoff()`), the app's provider choice (`AIProviderChoiceSource.live`)
    /// and the wall clock. Resolved in the body, not as default arguments (the main-actor default-argument warning).
    init(consent: AgentConsentStore? = nil, cutoffStore: ConversationCutoffStore? = nil,
         choice: AIProviderChoiceStore? = nil, now: (() -> Date)? = nil) {
        self.consent = consent ?? AgentHealthConsentSource.live
        self.cutoffStore = cutoffStore ?? UserDefaultsConversationCutoff()
        self.choice = choice ?? AIProviderChoiceSource.live
        self.now = now ?? Date.init
    }

    // MARK: - What the group shows

    /// The provider chosen now.
    var provider: AIProvider {
        _ = revision
        return choice.provider
    }

    /// The Workout Data switch: the chosen provider's workout consent, read now.
    var isWorkoutOn: Bool {
        _ = revision
        return consent.isGranted(.workout)
    }

    /// The Health Data switch: the chosen provider's Health consent, read now.
    var isHealthOn: Bool {
        _ = revision
        return consent.isGranted(.health)
    }

    /// The footnote for the provider chosen now.
    var footnote: String { Words.footnote(for: provider) }

    /// The title of the alert showing (or of the one raised last, while it closes).
    var alertTitle: String { Self.title(of: pendingAlert ?? lastRaised) }

    static func title(of alert: PendingAlert) -> String {
        switch alert {
        case .allowWorkout: return Words.workoutAllowTitle
        case .allowHealth: return Words.healthAllowTitle
        case .turnOffHealth: return Words.turnOffTitle
        }
    }

    /// The alert's message, for the provider chosen now.
    func message(of alert: PendingAlert) -> String {
        switch alert {
        case .allowWorkout: return AgentConsentPrompt.sentence(for: provider)
        case .allowHealth: return AgentConsentPrompt.healthSentence(for: provider)
        case .turnOffHealth: return Words.turnOffMessage
        }
    }

    // MARK: - The switches

    /// The Workout Data switch was flipped to `on`. On → the allow alert (nothing recorded yet); off → a declined
    /// workout consent at once, no alert, the Health record untouched.
    func workoutSwitchChanged(to on: Bool) {
        if on {
            if !consent.isGranted(.workout) { raise(.allowWorkout) }
        } else if consent.isGranted(.workout) {
            consent.setDecision(granted: false, scope: .workout)
        }
        revision += 1
    }

    /// The Health Data switch was flipped to `on`. On → the allow alert; off → the turn-off alert. Nothing is recorded
    /// until the alert is answered.
    func healthSwitchChanged(to on: Bool) {
        let granted = consent.isGranted(.health)
        if on && !granted { raise(.allowHealth) }
        if !on && granted { raise(.turnOffHealth) }
        revision += 1
    }

    // MARK: - The alert buttons

    /// **Allow** on either allow alert: records a grant for that alert's scope alone.
    func allowTapped() {
        switch pendingAlert {
        case .allowWorkout: consent.setDecision(granted: true, scope: .workout)
        case .allowHealth: consent.setDecision(granted: true, scope: .health)
        case .turnOffHealth, .none: return
        }
        close()
    }

    /// **Turn Off** on "Turn Off Health Data?": a declined Health consent for the chosen provider, and the conversation
    /// cutoff set to now. Nothing is deleted.
    func turnOffTapped() {
        guard pendingAlert == .turnOffHealth else { return }
        consent.setDecision(granted: false, scope: .health)
        cutoffStore.setCutoff(now())
        close()
    }

    /// **Cancel** on any alert, or the alert closed any other way: nothing is recorded.
    func cancelTapped() {
        guard pendingAlert != nil else { return }
        close()
    }

    /// The group came on screen: read the stores again (the provider may have changed on Developer Tools).
    func screenAppeared() {
        revision += 1
    }

    // MARK: - Private

    private func raise(_ alert: PendingAlert) {
        lastRaised = alert
        pendingAlert = alert
    }

    private func close() {
        pendingAlert = nil
        revision += 1
    }
}
