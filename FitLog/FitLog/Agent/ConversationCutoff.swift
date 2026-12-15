import Foundation

/// The "clear conversation" cutoff (L14, Phase 5.2 Build 9a).
///
/// **Clear-conversation does NOT delete `AgentTurn` rows.** LOCKED #4 keeps rated-negative turns
/// indefinitely as the feedback corpus and the golden set's raw material (the golden set is the very
/// next build — deleting rows would destroy its input). Instead, clearing records a CUTOFF TIMESTAMP
/// in UserDefaults and both readers of the thread render only turns created STRICTLY AFTER it. The rows
/// are still on disk; they are hidden, not gone. The Settings copy says so plainly, and this is honest:
/// there is no UI to un-clear.
///
/// **ONE inclusion rule, shared by BOTH readers — this is the load-bearing part.** Coach's visible
/// thread (`CoachModel.loadThread`) and the prompt's conversation window (`StoreConversationHistory`)
/// must agree EXACTLY on which turns are visible. If they diverged, the model would reason over
/// exchanges the user cleared and cannot see — the exact failure the Build 2c matching inclusion rule
/// exists to prevent. Both build their `FetchDescriptor` predicate from `ConversationVisibility`
/// (below), so the agreement is structural, and `ConversationCutoffTests` asserts it directly rather
/// than trusting two rules that merely look alike.
protocol ConversationCutoffStore {
    /// The clear-conversation cutoff, or nil when the conversation has never been cleared.
    func cutoff() -> Date?
    /// Record `date` as the cutoff — Coach then hides every turn at or before it. Nothing is deleted.
    func setCutoff(_ date: Date)
    /// Reset to "never cleared" (Build 9d, for delete-all). A no-op by default so test doubles need not
    /// implement it — only the production store must actually clear the key.
    func clearCutoff()
    /// The Health-answer marker (agent-layer A49, feature "coach-health-readiness"): the `createdAt` of the newest
    /// answered Coach turn that read Health (called `get_readiness` or `get_readiness_history`), or nil when none was
    /// ever marked. Coach's A49 check reads it because the retention trim (LOCKED #4's short trace) resets a positive
    /// turn's `toolCallsJSON` to "[]", after which the turn's own record no longer says it read Health. A time only —
    /// never a Health figure. nil by default, so test doubles need not implement it.
    func healthAnswerMarker() -> Date?
    /// Record `date` as the Health-answer marker. A no-op by default.
    func setHealthAnswerMarker(_ date: Date)
}

extension ConversationCutoffStore {
    func clearCutoff() {}
    func healthAnswerMarker() -> Date? { nil }
    func setHealthAnswerMarker(_ date: Date) {}
}

/// Production store: one timestamp under a UserDefaults key. A DEVICE PREFERENCE — like the consent
/// records and the spend cap, NOT user data: not in the schema, not in backups. A cleared conversation
/// is a per-device view choice, and on a fresh install there is nothing to hide.
struct UserDefaultsConversationCutoff: ConversationCutoffStore {
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func cutoff() -> Date? {
        // "Never cleared" must read as nil, so a MISSING key is distinguished from a present one — a
        // stored reference-date 0 is a legitimate value in principle and must not read as "unset".
        guard defaults.object(forKey: UserDefaultsKeys.agentConversationCutoff) != nil else { return nil }
        return Date(timeIntervalSinceReferenceDate:
                        defaults.double(forKey: UserDefaultsKeys.agentConversationCutoff))
    }

    func setCutoff(_ date: Date) {
        defaults.set(date.timeIntervalSinceReferenceDate, forKey: UserDefaultsKeys.agentConversationCutoff)
    }

    /// Delete-all resets the cutoff to "never cleared": it is conversation-view state, and after the
    /// conversation is wiped it refers to nothing. Removing the key (not writing 0) keeps `cutoff()`'s
    /// missing-key-means-nil contract intact.
    func clearCutoff() {
        defaults.removeObject(forKey: UserDefaultsKeys.agentConversationCutoff)
    }

    /// The Health-answer marker's key — a timestamp stored as a Double (`timeIntervalSinceReferenceDate`), ABSENT =
    /// never marked. A device preference beside the cutoff, like it: not user data, not in the schema, not in backups.
    static let healthAnswerMarkerKey = "agentConversationHealthAnswerMarker"

    func healthAnswerMarker() -> Date? {
        guard defaults.object(forKey: Self.healthAnswerMarkerKey) != nil else { return nil }
        return Date(timeIntervalSinceReferenceDate: defaults.double(forKey: Self.healthAnswerMarkerKey))
    }

    func setHealthAnswerMarker(_ date: Date) {
        defaults.set(date.timeIntervalSinceReferenceDate, forKey: Self.healthAnswerMarkerKey)
    }
}

/// The SINGLE inclusion rule both thread readers use (`CoachModel.loadThread` and
/// `StoreConversationHistory`). Kept here, in one place, so the two cannot drift.
enum ConversationVisibility {
    /// The effective lower bound: a turn is visible when created strictly after this. An ABSENT cutoff
    /// resolves to `.distantPast`, so every answered turn qualifies — one predicate shape, no optional
    /// `Date?` inside a `#Predicate`.
    static func lowerBound(_ cutoff: Date?) -> Date { cutoff ?? .distantPast }

    /// The ONE predicate: a turn is visible when it produced an answer AND was created strictly after
    /// the cutoff. `responseText != ""` is the Build 1/2c inclusion rule (an answer the user saw is
    /// context; an error they saw is not); `createdAt > cutoff` is the clear-conversation filter.
    static func visibleTurns(after cutoff: Date) -> Predicate<AgentTurn> {
        #Predicate<AgentTurn> { $0.responseText != "" && $0.createdAt > cutoff }
    }
}
