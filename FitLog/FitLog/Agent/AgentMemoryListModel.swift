import Foundation
import SwiftData

/// The state behind the Settings "Coach Memory" list (agent-layer #17, Phase 5.2 Build 9a).
///
/// #17 makes visibility and individual deletion PART of the component, not an extra: a stored fact
/// reaches every prompt, so a wrong one poisons every later answer and must have an escape. This model
/// is that escape's logic — add, edit, delete — over `WorkoutRepository`'s memory methods.
///
/// **THE UI IS UPDATED ONLY AFTER THE WRITE SUCCEEDS**, the rating-control precedent (Build 3): the
/// list is this model's own `items` array, mutated only after the store write returns. A failed write
/// is USER DATA under the LOCKED CRUD convention — a deliberate judgement, not recomputable state — so
/// it logs `[FitLog] ⚠️` AND surfaces the passive toast, and leaves `items` untouched. This is why the
/// view holds THIS model rather than a `@Query`: a `@Query` reflects the context optimistically, so a
/// failed save would show a memory that vanishes on reopen (the exact bug the ordering prevents).
///
/// **Adding a fact FROM SETTINGS is an explicit user statement**, so provenance is `.userStated` (#17;
/// the only other provenance, `.confirmedProposal`, is Build 9b's agent proposal card).
@MainActor
@Observable
final class AgentMemoryListModel {

    /// A value snapshot of one stored fact. The list renders these, never the live `@Model` — so the
    /// screen only ever shows what a successful write produced.
    struct Item: Identifiable, Equatable {
        let id: UUID
        var text: String
        let createdAt: Date
    }

    /// The rendered list, oldest-first (matching the store read). Mutated ONLY after a store write.
    private(set) var items: [Item] = []

    private let context: ModelContext
    private var repo: WorkoutRepository { WorkoutRepository(context: context) }

    init(context: ModelContext) {
        self.context = context
        load()
    }

    private func load() {
        do {
            items = try repo.allMemories().map { Item(id: $0.id, text: $0.text, createdAt: $0.createdAt) }
        } catch {
            // TRANSIENT per the LOCKED CRUD convention: a failed read costs the list this launch, not
            // user data. Log, stay quiet (no toast), show nothing rather than crash.
            print("[FitLog] ⚠️ agent memory list fetch failed: \(error)")
        }
    }

    /// Add a fact the user typed in Settings — an EXPLICIT statement, so `.userStated` (#17). Whitespace
    /// is trimmed; an empty add is a no-op. On success the item joins the list; on failure the toast
    /// shows and the list is unchanged.
    func add(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            let memory = try WriteCommandExecutor(context: context).addMemory(text: trimmed, provenance: .userStated, origin: .userUI)
            ErrorReporter.shared.succeeded(FailureText.memorySave)
            items.append(Item(id: memory.id, text: memory.text, createdAt: memory.createdAt))
        } catch {
            print("[FitLog] ⚠️ agent memory add failed: \(error)")
            ErrorReporter.shared.report(FailureText.memorySave)
        }
    }

    /// Edit a stored fact. Whitespace-trimmed; an empty edit is a no-op (use delete to remove). On
    /// success the row updates; on failure the list is unchanged and the toast shows.
    func rename(_ id: UUID, to text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = items.firstIndex(where: { $0.id == id }) else { return }
        guard let row = fetch(id) else { failedWrite(FailureText.memorySave, id); return }
        do {
            try WriteCommandExecutor(context: context).updateMemory(row, text: trimmed, origin: .userUI)   // restores the row's text on a failed save
            ErrorReporter.shared.succeeded(FailureText.memorySave)
            items[index].text = trimmed
        } catch {
            print("[FitLog] ⚠️ agent memory rename failed: \(error)")
            ErrorReporter.shared.report(FailureText.memorySave)
        }
    }

    /// Delete a stored fact. On success it leaves the list; on failure the list is unchanged and the
    /// toast shows. Returns whether the delete FAILED (false too for a fact the list doesn't show).
    @discardableResult
    func delete(_ id: UUID) -> Bool {
        guard items.contains(where: { $0.id == id }) else { return false }
        guard let row = fetch(id) else { failedWrite(FailureText.memoryDelete, id); return true }
        do {
            try WriteCommandExecutor(context: context).deleteMemory(row, origin: .userUI)                  // re-inserts on a failed save
            ErrorReporter.shared.succeeded(FailureText.memoryDelete)
            items.removeAll { $0.id == id }
            return false
        } catch {
            print("[FitLog] ⚠️ agent memory delete failed: \(error)")
            ErrorReporter.shared.report(FailureText.memoryDelete)
            return true
        }
    }

    /// Convenience for the swipe/list APIs: delete by list position. When one of SEVERAL deletes failed, its message is
    /// reported again at the end: a later one's success took it away.
    func delete(atOffsets offsets: IndexSet) {
        var failed = false
        for id in offsets.map({ items[$0].id }) where delete(id) { failed = true }
        if failed && offsets.count > 1 { ErrorReporter.shared.report(FailureText.memoryDelete) }
    }

    private func fetch(_ id: UUID) -> AgentMemory? {
        (try? context.fetch(FetchDescriptor<AgentMemory>(
            predicate: #Predicate<AgentMemory> { $0.id == id })))?.first
    }

    /// A row the list shows but the store cannot find — a reachable inconsistency (the fact was removed
    /// on another surface, or a stale tap). Treated as a failed write, NOT ignored: silently accepting
    /// it would change the screen with nothing behind it. The list is left untouched. Mirrors the rating
    /// control's no-row branch.
    private func failedWrite(_ message: String, _ id: UUID) {
        print("[FitLog] ⚠️ agent memory: no row for \(id)")
        ErrorReporter.shared.report(message)
    }
}
