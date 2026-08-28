import Foundation
import SwiftData

/// Delete all agent data (agent-layer #17's required "delete all agent data" action, Phase 5.2 Build 9d).
///
/// **WHY IT MUST EXIST.** L14's clear-conversation only HIDES turns and its copy promises the data "stays
/// on this device" — a promise that is only honest if there is a way to actually remove it. A turn trace
/// holds the user's notes and health figures, as sensitive as the source, so a real wipe is required.
///
/// **SCOPE — what this erases, and the line drawn on device preferences (see `docs/decisions.md` 9d):**
/// - **`AgentTurn`** rows — the point: the whole conversation/turn log.
/// - **`AgentMemory`** rows — the data-model section requires delete-all to cover BOTH. Note memory IS in
///   backups (turns are not), so a later restore brings memory back and cannot bring turns back.
/// - **Golden run results** (`Application Support/GoldenRuns/`) — they hold the user's questions and the
///   model's answers, so they are agent data; excluding them would make "delete all" a footnote.
/// - **The L14 conversation cutoff** — conversation-view state that, once the conversation is wiped, refers
///   to nothing; reset for a genuine clean slate.
/// It deliberately does NOT touch **consent** (a privacy DECISION the user made, not data Coach recorded —
/// wiping it would silently re-prompt), the **monthly spend cap** (a budget PREFERENCE; usage is computed
/// from turns and auto-zeroes when they go), or the **debug API key** (an access CREDENTIAL, `#if DEBUG`
/// only — wiping it would just break Coach). Those are preferences/credentials, not recorded agent data.
///
/// **The SwiftData wipe is the USER-DATA operation; golden/cutoff cleanup is best-effort.** `eraseAll`
/// deletes turns + memory and saves — if that save throws, it THROWS (the caller toasts and reports no
/// success, per the LOCKED CRUD convention). Golden-run and cutoff cleanup are best-effort (logged, never
/// fail the wipe): the user's turns and memory are already gone, and a leftover diagnostic file must not
/// report the whole wipe as failed.
@MainActor
struct AgentDataEraser {
    let context: ModelContext
    var goldenRuns = GoldenRunStore()
    var cutoff: ConversationCutoffStore = UserDefaultsConversationCutoff()

    /// Erase all agent data. Throws only if the SwiftData delete of turns + memory fails.
    func eraseAll() throws {
        for turn in try context.fetch(FetchDescriptor<AgentTurn>()) { context.delete(turn) }
        for memory in try context.fetch(FetchDescriptor<AgentMemory>()) { context.delete(memory) }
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
            return true
        } catch {
            print("[FitLog] ⚠️ Delete all Coach data failed: \(error)")
            ErrorReporter.shared.report("Couldn't delete — please try again")
            return false
        }
    }
}
