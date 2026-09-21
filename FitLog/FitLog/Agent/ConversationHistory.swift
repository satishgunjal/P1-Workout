import Foundation
import SwiftData

/// Prior conversation exchanges, assembled for the agent loop (Phase 5.2 Build 1, spec L10).
///
/// Phase 5.2 locked ONE permanent conversation thread with no new-chat button (L8/L9), so "the
/// conversation" IS every `AgentTurn` in order — there is no conversation id, no schema change, and
/// no migration. This seam turns those stored turns into request messages.
///
/// **THE LOAD-BEARING RULE (L10b): a past exchange carries TEXT ONLY.** Never emit `.functionCall`
/// or `.toolResult` messages for a past turn, even though `AgentTurn.toolCallsJSON` holds that data.
/// A past tool result is a STALE FIGURE that is indistinguishable, to the model, from a fresh one —
/// resending it re-introduces exactly the failure R1/R3 exist to prevent (Swift owns every figure;
/// the model reasons over numbers it did not produce). If the model needs a number again it re-queries
/// the tool and gets today's value. Excluding tool traffic also drops an exchange from ~2–5k tokens to
/// ~150–300, which is why the WINDOW SIZE is not the cost lever — this clause is.
protocol ConversationHistoryProviding {
    /// The most recent qualifying exchanges, OLDEST-FIRST, as alternating user/assistant text
    /// messages (exactly two per exchange). At most `limit` exchanges.
    func priorExchanges(limit: Int) -> [LLMMessage]
}

/// No history — the DEFAULT everywhere the caller does not opt in (every existing test, and the
/// fixed-question note-analysis card, which is a one-shot surface and not part of the thread).
struct EmptyConversationHistory: ConversationHistoryProviding {
    func priorExchanges(limit: Int) -> [LLMMessage] { [] }
}

/// The production implementation: reads the thread out of the `AgentTurn` log (component #16).
///
/// INCLUSION RULE — a turn qualifies when `responseText` is NON-EMPTY, whatever its `status`. An
/// answer the user saw is context; an error the user saw is not. That single rule naturally excludes
/// `failed` turns (which carry no answer) while KEEPING the partial text of `degraded` and
/// `cancelled` ones, because the user read that partial text and may well refer to it.
@MainActor
struct StoreConversationHistory: ConversationHistoryProviding {
    private let context: ModelContext
    private let cutoffStore: ConversationCutoffStore

    /// `cutoffStore` nil = the production UserDefaults store, so `AgentLoop.live` and every existing call
    /// site stay unchanged; tests inject a fixed cutoff. Resolved in the body rather than as a default
    /// argument to avoid the main-actor default-argument warning (the `AgentLoop` init convention).
    init(context: ModelContext, cutoffStore: ConversationCutoffStore? = nil) {
        self.context = context
        self.cutoffStore = cutoffStore ?? UserDefaultsConversationCutoff()
    }

    func priorExchanges(limit: Int) -> [LLMMessage] {
        guard limit > 0 else { return [] }

        // The SHARED inclusion rule (L14): answered turns created strictly after the clear-conversation
        // cutoff. This is the SAME predicate `CoachModel.loadThread` builds, so the prompt window and the
        // visible thread can never disagree about which turns exist (asserted in ConversationCutoffTests).
        let cutoff = ConversationVisibility.lowerBound(cutoffStore.cutoff())

        // Newest-first with a fetch limit so the query stays bounded as the log grows, then reversed
        // into chronological order for the request.
        var descriptor = FetchDescriptor<AgentTurn>(
            predicate: ConversationVisibility.visibleTurns(after: cutoff),
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        descriptor.fetchLimit = limit

        let newestFirst: [AgentTurn]
        do {
            newestFirst = try context.fetch(descriptor)
        } catch {
            // TRANSIENT/recomputable per the LOCKED CRUD-failure convention: a failed history read
            // costs context, not user data, so it LOGS and stays quiet — no toast. The turn still runs,
            // just without prior context.
            print("[FitLog] ⚠️ agent conversation history fetch failed: \(error)")
            return []
        }

        // TEXT ONLY (L10b) — never a tool call or tool result. Two messages for a normal exchange; ONE
        // (assistant-only) for a CONTINUATION turn (Phase 5.3c), which is persisted with an EMPTY
        // `userText` because it had no user message. Re-sending it as an assistant-only message gives
        // the model continuity of what it already did WITHOUT fabricating a user turn (D3d) — the same
        // reason its `userText` was left empty in the first place.
        return newestFirst.reversed().flatMap { turn -> [LLMMessage] in
            if turn.userText.isEmpty {
                return [LLMMessage(role: .assistant, content: turn.responseText)]
            }
            return [LLMMessage(role: .user, content: turn.userText),
                    LLMMessage(role: .assistant, content: turn.responseText)]
        }
    }
}

/// The history BACKSTOP (L10d): a pure, testable bound applied after the window is assembled.
enum ConversationWindow {
    /// Drop whole exchanges from the OLDEST end until the window fits `characterBudget`.
    ///
    /// - Exchanges are dropped in PAIRS — a user message is never left without its answer, which
    ///   would read to the model as an unanswered question.
    /// - The MOST RECENT exchange is always kept whole, even if it alone exceeds the budget. Assistant
    ///   text is already bounded by `maxOutputTokens`, so this cannot run away, and the 100,000-token
    ///   per-turn budget remains the real ceiling.
    ///
    /// **CHARACTERS, not tokens, deliberately.** There is no tokenizer available offline, and a
    /// fabricated "4 characters per token" figure would be false precision in a safety bound — a
    /// number that looks like a token count but is not one invites reasoning that it cannot support.
    /// A character count is exact, cheap, and monotonic in the thing we are actually bounding.
    static func fit(_ messages: [LLMMessage], characterBudget: Int) -> [LLMMessage] {
        guard !messages.isEmpty else { return [] }

        var pairs = exchangePairs(messages)
        var total = characterCount(messages)
        while pairs.count > 1, total > characterBudget {
            total -= characterCount(pairs.removeFirst())
        }
        return pairs.flatMap { $0 }
    }

    /// Group the flat message list into DROP UNITS for the backstop. A `.user` message starts a new
    /// unit; the assistant (and any further non-user) messages that follow attach to it. For strictly
    /// alternating user/assistant history this yields exactly the old two-message pairs (existing tests
    /// unchanged); it additionally keeps a CONTINUATION turn's lone assistant message (Phase 5.3c) with
    /// its neighbours instead of splitting a user message from its answer. A leading non-user message
    /// (a continuation at the very start of the window) forms its own unit rather than being dropped.
    private static func exchangePairs(_ messages: [LLMMessage]) -> [[LLMMessage]] {
        var groups: [[LLMMessage]] = []
        for message in messages {
            if case .text(.user, _) = message.kind {
                groups.append([message])                     // a user message starts a new unit
            } else if groups.isEmpty {
                groups.append([message])                     // leading non-user → its own unit
            } else {
                groups[groups.count - 1].append(message)     // attach to the current unit
            }
        }
        return groups
    }

    private static func characterCount(_ messages: [LLMMessage]) -> Int {
        messages.reduce(0) { sum, message in
            if case .text(_, let content) = message.kind { return sum + content.count }
            return sum
        }
    }
}
