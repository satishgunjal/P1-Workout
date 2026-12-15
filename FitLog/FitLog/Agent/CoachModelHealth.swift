import Foundation
import SwiftData

/// The Health data card in Coach (feature "coach-health-readiness", decisions 19–21; coach.md "The Health data card").
///
/// A turn whose `request_health_access` call recorded an ask on its Health seam settles with a card on its exchange,
/// pending (`CoachModel.settle`). The card asks "Send Health data to AI?" with one sentence naming where the data
/// goes (`AgentConsentPrompt.healthSentence(for:)`), and **Not now** / **Allow**:
///
/// - **Allow** records the Health consent FIRST, then shows "Health data allowed" in place of the card, then — only
///   when that exchange is the latest, has answer text, no turn is running and no write card is pending in it — starts
///   ONE continuation with `healthAllowedSignal`, so Coach answers the question now with the Health tools. Otherwise
///   it only records and shows the line.
/// - **Not now** records a declined Health consent and shows the declined line. No continuation, no provider call,
///   no turn, no thread entry; the next turn's loop offers `request_health_access` again, by consent.
///
/// The state lives on the exchange in memory only: never stored, never rebuilt by `loadThread`.
extension CoachModel {

    /// The Health data card's state on one exchange.
    enum HealthCard: Equatable {
        /// The card shows, with Not now and Allow.
        case pending
        /// The user allowed: the "Health data allowed" line shows instead.
        case allowed
        /// The user said Not now: the declined line shows instead.
        case declined
    }

    // MARK: - Words (displayed copy, approved for the feature)

    /// The card's title.
    static let healthCardTitle = "Send Health data to AI?"
    /// The line shown in place of the card after Allow.
    static let healthAllowedLine = "Health data allowed"
    /// The line shown in place of the card after Not now.
    static let healthDeclinedLine = "Coach can't read your Health data. You can allow it any time."

    /// The signal of the one continuation Allow starts (decision 20) — a task-specific system note, never saved.
    static let healthAllowedSignal = "CONTINUATION — there is no new user message. The user just tapped Allow on the Health data card, so you may now read their readiness and Apple Health figures with the Health tools. Answer the user's last question now."

    // MARK: - Actions

    /// The user tapped **Allow** on an exchange's Health data card. Only while that card is pending, so a second tap
    /// does nothing. The consent is recorded BEFORE anything else — the continuation's loop is built after it, so its
    /// request offers the Health tools.
    func allowHealthTapped(_ exchangeID: UUID) {
        guard healthCard(of: exchangeID) == .pending else { return }
        recordHealthDecision(granted: true)
        setHealthCard(.allowed, forExchange: exchangeID)
        // Every other card still asking is answered too: the consent it asks for is now given. Only the tapped card's
        // exchange can start the continuation (below), so they start nothing.
        for other in thread where other.healthCard == .pending {
            setHealthCard(.allowed, forExchange: other.id)
        }
        // The continuation answers "the user's last question", so only from the latest exchange, never over a running
        // turn, and never past a write card still waiting there (the one pending-card rule). And only when that
        // exchange has answer text: a turn with none is not in the conversation history (the visibility rule needs an
        // answer), so the continuation's request would not carry the question its signal points to (review R3-1:F2).
        guard let latest = thread.last, latest.id == exchangeID, !latest.answer.isEmpty,
              phase != .running, !hasPendingCardInLatestExchange else { return }
        startHealthContinuation(Self.healthAllowedSignal, afterTap: true)   // a tap: the depth resets to 0, then 1
    }

    /// The user tapped **Not now** on an exchange's Health data card. Only while that card is pending. Records a
    /// declined Health consent and shows the declined line; nothing is sent and no turn starts. When the chosen
    /// provider's Health consent was GRANTED at the tap (another card's Allow was answered before, or the provider
    /// changed), this turns it off, so the conversation cutoff is set to now as well (A49): an earlier answer may hold
    /// a Health figure and must not be sent again. Nothing is deleted. A plain Not now sets no cutoff.
    func declineHealthTapped(_ exchangeID: UUID) {
        guard healthCard(of: exchangeID) == .pending else { return }
        let wasGranted = isHealthConsentGranted
        recordHealthDecision(granted: false)
        if wasGranted { setConversationCutoff(Date()) }
        setHealthCard(.declined, forExchange: exchangeID)
    }

    // MARK: - The history before a turn (A49, finding R3-2:F1)

    /// Called by `beginRun` before the turn's loop is built — typed turns and continuations alike, so before any
    /// provider request. The Health consent is kept per provider (A49): after the provider is switched in Developer
    /// Tools, the newly chosen provider's Health consent is usually not granted, yet the conversation window (A13)
    /// would still carry earlier answers that state Health figures. So when the chosen provider's Health consent is
    /// NOT granted and the visible conversation — the rule the history and `loadThread` use, through the model's own
    /// cutoff store — holds an answered turn that read Health, this sets the conversation cutoff to now, exactly as
    /// Not now over a grant does: no earlier Health answer reaches that provider. Nothing is deleted. With the consent
    /// granted, or no such turn visible, nothing changes. A failed read cannot prove there is none, so it is logged
    /// and the cutoff is set too.
    ///
    /// Two signs, either enough (review R3-1:F1): the Health-answer marker (`markHealthAnswer`) after the visible lower
    /// bound — it survives the retention trim, which resets a thumbs-up turn's `toolCallsJSON` to "[]" — or a visible
    /// turn whose stored tool calls still name a Health tool (`readHealth(toolCallsJSON:)`). A trimmed turn that read
    /// no Health figure has no marker, so it sets no cutoff.
    func cutConversationIfHealthAnswersLackConsent() {
        guard !isHealthConsentGranted else { return }
        let lowerBound = ConversationVisibility.lowerBound(conversationCutoff)
        if let marker = conversationCutoffStore.healthAnswerMarker(), marker > lowerBound {
            setConversationCutoff(Date())
            return
        }
        let visible = FetchDescriptor<AgentTurn>(predicate: ConversationVisibility.visibleTurns(after: lowerBound))
        let holdsHealthAnswer: Bool
        do {
            holdsHealthAnswer = try conversationContext.fetch(visible)
                .contains { Self.readHealth(toolCallsJSON: $0.toolCallsJSON) }
        } catch {
            print("[FitLog] ⚠️ Coach Health history check failed: \(error)")
            holdsHealthAnswer = true
        }
        if holdsHealthAnswer { setConversationCutoff(Date()) }
    }

    /// Called by `settle` for every turn that joined the thread: when the turn has answer text (so the visibility rule
    /// can show it and send it in the history) and read Health, the Health-answer marker becomes its `createdAt` — the
    /// newest one wins. Only a time is stored, never a figure. The marker is compared with the visible lower bound the
    /// same way the visibility rule compares `createdAt`, so it stops counting once a cutoff passes it.
    func markHealthAnswer(_ turn: AgentTurn) {
        guard !turn.responseText.isEmpty, Self.readHealth(toolCallsJSON: turn.toolCallsJSON) else { return }
        let store = conversationCutoffStore
        if let marker = store.healthAnswerMarker(), marker >= turn.createdAt { return }
        store.setHealthAnswerMarker(turn.createdAt)
    }

    /// The model's conversation cutoff now, from its own cutoff store.
    var conversationCutoff: Date? { conversationCutoffStore.cutoff() }

    /// Sets the conversation cutoff on the model's own cutoff store (A49). Nothing is deleted.
    func setConversationCutoff(_ date: Date) { conversationCutoffStore.setCutoff(date) }

    // MARK: - Memory (A49, decision 30)

    /// The two tools that return Health figures.
    static let healthFigureToolNames: Set<String> = ["get_readiness", "get_readiness_history"]

    /// PURE: did a turn read Health — do its stored tool calls (`AgentTurn.toolCallsJSON`) name `get_readiness` or
    /// `get_readiness_history`? `request_health_access` reads nothing, so it does not count. Unreadable JSON → false.
    static func readHealth(toolCallsJSON: String) -> Bool {
        FeedbackExport.toolCallNames(toolCallsJSON).contains { healthFigureToolNames.contains($0) }
    }

    /// The fact a settled answer offers to remember, or nil (A49): an answer of a turn that read Health never offers
    /// a memory — memory is in FitLog's backup and iCloud, where Health data must not go. Every other turn offers its
    /// marker's fact as before. The marker itself is stripped from the shown text either way (`settle`).
    static func proposedMemory(in responseText: String, toolCallsJSON: String) -> String? {
        readHealth(toolCallsJSON: toolCallsJSON) ? nil : AgentMemoryProposal.firstFact(in: responseText)
    }

    /// The Health card state of the exchange `exchangeID`, or nil when it has none (or is not in the thread).
    func healthCard(of exchangeID: UUID) -> HealthCard? {
        thread.first { $0.id == exchangeID }?.healthCard
    }

    /// Sets one exchange's Health card state; an exchange not in the thread is left alone.
    func setHealthCard(_ state: HealthCard, forExchange exchangeID: UUID) {
        updateExchange(exchangeID) { $0.healthCard = state }
    }
}
