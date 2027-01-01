import Foundation
import SwiftData

/// Delete all agent data (agent-layer #17's required "delete all agent data" action, Phase 5.2 Build 9d).
///
/// **WHY IT MUST EXIST.** L14's clear-conversation only HIDES turns and its copy promises the data "stays
/// on this device" — a promise that is only honest if there is a way to actually remove it. A turn trace
/// holds the user's notes and health figures, as sensitive as the source, so a real wipe is required.
///
/// **SCOPE — this wipes the CONVERSATION, not the memory (see `docs/decisions.md` 9d + the 9d-fix reversal):**
/// - **`AgentTurn`** rows — the point: the whole conversation/turn log.
/// - **Golden run results** (`Application Support/GoldenRuns/`) — they hold the user's questions and the
///   model's answers, so they are agent data; excluding them would make "delete all" a footnote.
/// - **The L14 conversation cutoff** — conversation-view state that, once the conversation is wiped, refers
///   to nothing; reset for a genuine clean slate.
///
/// **`AgentMemory` is NOT erased — a deliberate reversal of Build 9d.** Agent-layer's "delete-all must
/// cover turns AND memory" was written BEFORE memory had a UI. Settings now lists every fact, individually
/// editable and deletable, so the user already has a PRECISE control for memory; bundling it here would
/// make "clear my chat history" silently wipe training preferences with no way to do one without the other.
/// The original reasoning was sound when written; the memory UI is what changed it. (Memory is also in
/// backups; turns are not.)
///
/// It also does NOT touch **consent** (a privacy DECISION the user made — wiping it would silently
/// re-prompt), the **monthly spend cap** (a budget PREFERENCE), or the **debug API key** (an access
/// CREDENTIAL, `#if DEBUG` only). Those are preferences/credentials, not recorded conversation data.
///
/// **KNOWN CONSEQUENCE, decided at the design session (9d-fix):** spend is COMPUTED from the token counts
/// on `AgentTurn` rows (#14, Build A — cost is never stored), so erasing turns makes `AgentSpendMeter` sum
/// nothing and the month's usage resets to $0. The cap itself is untouched; the RESET is a side effect of
/// computed-spend. **SETTLED (9d-fix 2): accept the reset and DISCLOSE it — no stored period total.** A
/// stored total would be a second source of truth for money and a schema field, against Build A's
/// "cost is computed, never stored"; and delete-all is deliberate/itemised/confirmed, so the reset is a
/// consequence to tell the user about, not one worth a schema change to prevent. The confirmation copy now
/// says the month's usage resets. See `docs/decisions.md` 2026-08-28 (9d-fix).
///
/// **The SwiftData wipe is the USER-DATA operation; golden/cutoff cleanup is best-effort.** `eraseAll`
/// deletes the turns and saves — if that save throws, it THROWS (the caller toasts and reports no success,
/// per the LOCKED CRUD convention). Golden-run and cutoff cleanup are best-effort (logged, never fail the
/// wipe): the turns are already gone, and a leftover diagnostic file must not report the whole wipe as failed.
@MainActor
struct AgentDataEraser {
    let context: ModelContext
    var goldenRuns = GoldenRunStore()
    var cutoff: ConversationCutoffStore = UserDefaultsConversationCutoff()

    /// Erase the conversation (turns), golden runs, and the cutoff. Memory is LEFT untouched (above).
    /// Throws only if the SwiftData delete of turns fails.
    func eraseAll() throws {
        for turn in try context.fetch(FetchDescriptor<AgentTurn>()) { context.delete(turn) }
        try context.save()                 // USER DATA — a failure here is surfaced by the caller.
        goldenRuns.deleteAll()             // best-effort (logged) — see the type doc.
        cutoff.clearCutoff()               // reset the now-meaningless conversation-view state.
    }
}

/// The Settings-facing model for the delete-all action. Follows the rating-control / memory-list
/// discipline: a failed delete is USER DATA — log `[FitLog] ⚠️` AND surface the passive toast, and report
/// NO success — rather than optimistically claiming the wipe happened. `erase` is injected so a test can
/// drive both the success path (a real `AgentDataEraser` over an in-memory store) and the failure path (a
/// throwing closure) without needing to force a SwiftData save error.
@MainActor
final class CoachDataModel {
    private let erase: () throws -> Void

    init(erase: @escaping () throws -> Void) { self.erase = erase }

    convenience init(context: ModelContext) {
        let eraser = AgentDataEraser(context: context)
        self.init(erase: { try eraser.eraseAll() })
    }

    /// Returns true on success. On failure: log + toast, return false (no success reported).
    @discardableResult
    func eraseAll() -> Bool {
        do {
            try erase()
            ErrorReporter.shared.succeeded(FailureText.coachDataDelete)
            return true
        } catch {
            print("[FitLog] ⚠️ Delete all Coach data failed: \(error)")
            ErrorReporter.shared.report(FailureText.coachDataDelete)
            return false
        }
    }
}
