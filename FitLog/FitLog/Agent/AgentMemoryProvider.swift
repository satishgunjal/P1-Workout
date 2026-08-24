import Foundation
import SwiftData

/// Durable user memory, assembled for the agent loop (agent-layer component #17, schema v12, Build 8).
///
/// Memory is injected into the system prompt on EVERY request (see `CoachSystemPrompt.withMemory`). This
/// seam turns the stored `AgentMemory` rows into the plain fact strings the prompt delimits. It mirrors
/// `ConversationHistoryProviding`: an injectable protocol with an EMPTY default (so every existing call
/// site — and the fixed-question note-analysis card — is unchanged) and a store-backed production impl
/// wired only through `AgentLoop.live`.
protocol AgentMemoryProviding {
    /// The user's stored facts, as plain text, oldest-first. Empty when there are none.
    func currentMemories() -> [String]
}

/// No memory — the DEFAULT everywhere the caller does not opt in (every existing test, and the
/// one-shot note-analysis card). Keeps the prompt at its base size (empty memory adds nothing).
struct EmptyAgentMemory: AgentMemoryProviding {
    func currentMemories() -> [String] { [] }
}

/// The production implementation: reads the `AgentMemory` rows out of the store, oldest-first.
@MainActor
struct StoreAgentMemory: AgentMemoryProviding {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func currentMemories() -> [String] {
        let descriptor = FetchDescriptor<AgentMemory>(
            sortBy: [SortDescriptor(\.createdAt, order: .forward)])
        do {
            return try context.fetch(descriptor).map { $0.text }
        } catch {
            // TRANSIENT/recomputable per the LOCKED CRUD convention: a failed memory read costs the
            // agent some context this turn, not user data — so it LOGS and stays quiet (no toast). The
            // turn still runs, just without stored memory.
            print("[FitLog] ⚠️ agent memory fetch failed: \(error)")
            return []
        }
    }
}
