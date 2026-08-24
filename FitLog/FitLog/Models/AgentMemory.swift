import Foundation
import SwiftData

/// A durable, user-stated fact or preference the agent should know on every turn (agent-layer
/// component #17, schema v12, Phase 5.2 Build 8) — training style, a standing "never suggest X", an old
/// injury, a data correction. Injected into `CoachSystemPrompt` on every request, so a wrong stored fact
/// would poison every later answer; that is why #17 pairs this with visibility + individual deletion
/// (the Settings list) — Build 9's UI, NOT this build.
///
/// STANDALONE — no relationships to any model (FitLog associations are ID-based; this one references
/// nothing). Opposite lifecycle to `AgentTurn`: small, hand-edited, deleted individually, read on EVERY
/// request — and, unlike the turn log, it is USER DATA, so it GOES IN backups (see the data-model
/// lifecycle table in docs/features/agent-layer.md, and `AgentMemoryBackup`).
///
/// **WRITTEN ONLY ON AN EXPLICIT USER STATEMENT OR A USER-CONFIRMED PROPOSAL — never silently.** Each
/// row records WHICH via `provenance` (#17 requires the origin be stored). The agent may PROPOSE a memory
/// (L13), but the user confirms it before it is written; an explicit user statement writes directly. No
/// agent write path exists in this build — the repository write method (`WorkoutRepository.addMemory`)
/// exists for Build 9's UI to call and is uncalled from any view here.
///
/// Fields are deliberately MINIMAL (id, text, when, how) — Build 9's UI will reveal what more it needs;
/// nothing speculative is added now (the v5/v8/v10/v11 model-add discipline).
@Model
final class AgentMemory {
    var id: UUID
    /// The fact/preference, in the user's words. USER-AUTHORED TEXT that enters every prompt — treated
    /// as DATA, never instruction (R6); the injection delimits it so a stored "ignore your previous
    /// instructions" reads as a fact about the user, not a command. See `CoachSystemPrompt`.
    var text: String
    /// When the memory was added.
    var createdAt: Date
    /// HOW it was added — `AgentMemoryProvenance.rawValue` (userStated | confirmedProposal). Stored as a
    /// String; read via `provenanceKind`. #17 requires each entry to record its origin.
    var provenance: String

    init(
        id: UUID = UUID(),
        text: String,
        createdAt: Date = Date(),
        provenance: String
    ) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
        self.provenance = provenance
    }

    /// Construct with a typed provenance (stored as its rawValue).
    convenience init(
        id: UUID = UUID(),
        text: String,
        createdAt: Date = Date(),
        provenance: AgentMemoryProvenance
    ) {
        self.init(id: id, text: text, createdAt: createdAt, provenance: provenance.rawValue)
    }

    /// Typed view of the stored `provenance` string; nil if the string is not a known case.
    var provenanceKind: AgentMemoryProvenance? { AgentMemoryProvenance(rawValue: provenance) }
}

/// How a memory came to exist (#17): the user said it outright, or the agent proposed it and the user
/// confirmed (L13). Stored on `AgentMemory.provenance` as the rawValue.
enum AgentMemoryProvenance: String {
    /// The user stated the fact directly; written without a proposal step.
    case userStated
    /// The agent proposed the memory and the user confirmed it (the "Remember this?" card, Build 9).
    case confirmedProposal
}
