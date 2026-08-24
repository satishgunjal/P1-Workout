import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.2 Build 9a — the Settings memory list (`AgentMemoryListModel`, agent-layer #17).
///
/// #17 makes visibility + individual deletion part of the component: a stored fact reaches every prompt.
/// These tests check the STORE, not just the in-memory list — a fact that only exists in memory reaches
/// no prompt and can't be removed. And they check the failure discipline (the rating-control precedent):
/// a failed write leaves the visible list UNCHANGED and surfaces the toast, so the screen never shows a
/// fact that vanishes on reopen.
@MainActor
final class AgentMemoryListTests: XCTestCase {

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func storedMemories(_ ctx: ModelContext) throws -> [AgentMemory] {
        try ctx.fetch(FetchDescriptor<AgentMemory>(sortBy: [SortDescriptor(\.createdAt, order: .forward)]))
    }

    // MARK: - 1. Add / edit / delete each PERSIST

    func testAdd_persistsWithUserStatedProvenance_andShowsInList() throws {
        let ctx = try makeContext()
        let model = AgentMemoryListModel(context: ctx)
        XCTAssertTrue(model.items.isEmpty, "empty is the normal starting state")

        model.add("  Bad left shoulder — avoid overhead press.  ")

        // In the visible list…
        XCTAssertEqual(model.items.count, 1)
        XCTAssertEqual(model.items.first?.text, "Bad left shoulder — avoid overhead press.",
                       "whitespace is trimmed")
        // …and on disk, as an EXPLICIT user statement (#17 — the only provenance a user creates here).
        let stored = try storedMemories(ctx)
        XCTAssertEqual(stored.count, 1)
        XCTAssertEqual(stored.first?.text, "Bad left shoulder — avoid overhead press.")
        XCTAssertEqual(stored.first?.provenanceKind, .userStated)
    }

    func testAdd_emptyOrWhitespace_isANoOp() throws {
        let ctx = try makeContext()
        let model = AgentMemoryListModel(context: ctx)
        model.add("")
        model.add("   \n ")
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertTrue(try storedMemories(ctx).isEmpty, "nothing was written")
    }

    func testEdit_persistsTheNewText() throws {
        let ctx = try makeContext()
        let model = AgentMemoryListModel(context: ctx)
        model.add("Train Mon/Wed/Fri.")
        let id = try XCTUnwrap(model.items.first?.id)

        model.rename(id, to: "Train Tue/Thu/Sat.")

        XCTAssertEqual(model.items.first?.text, "Train Tue/Thu/Sat.")
        XCTAssertEqual(try storedMemories(ctx).first?.text, "Train Tue/Thu/Sat.",
                       "the edit reached the row, not just the list")
    }

    func testDelete_removesFromListAndStore() throws {
        let ctx = try makeContext()
        let model = AgentMemoryListModel(context: ctx)
        model.add("Fact A")
        model.add("Fact B")
        let idA = try XCTUnwrap(model.items.first?.id)

        model.delete(idA)

        XCTAssertEqual(model.items.map(\.text), ["Fact B"], "A left the list")
        XCTAssertEqual(try storedMemories(ctx).map(\.text), ["Fact B"], "and left the store")
    }

    func testFreshModel_reloadsPersistedMemories_oldestFirst() throws {
        let ctx = try makeContext()
        let seed = AgentMemoryListModel(context: ctx)
        seed.add("First")
        seed.add("Second")

        // A fresh model over the same store sees what was saved, in order.
        let reopened = AgentMemoryListModel(context: ctx)
        XCTAssertEqual(reopened.items.map(\.text), ["First", "Second"])
    }

    // MARK: - 2. A failed write leaves the UI UNCHANGED and surfaces the toast

    /// The reachable failure (the rating-control precedent): a row the list shows but the store no longer
    /// has — deleted on another surface, or a stale tap. The write can't happen; the toast fires and the
    /// list is left exactly as it was, so the screen never changes without a store change behind it.
    func testDelete_missingRow_showsToast_andLeavesListUnchanged() throws {
        let ctx = try makeContext()
        let model = AgentMemoryListModel(context: ctx)
        model.add("Fact A")
        let id = try XCTUnwrap(model.items.first?.id)
        let before = model.items

        // Remove the row behind the model's back, then ask the model to delete it.
        let row = try XCTUnwrap(try storedMemories(ctx).first)
        ctx.delete(row); try ctx.save()

        let baseToken = ErrorReporter.shared.token
        model.delete(id)

        XCTAssertEqual(model.items, before, "a failed delete leaves the visible list unchanged")
        XCTAssertEqual(ErrorReporter.shared.token, baseToken + 1, "and surfaces the toast")
    }

    func testRename_missingRow_showsToast_andLeavesListUnchanged() throws {
        let ctx = try makeContext()
        let model = AgentMemoryListModel(context: ctx)
        model.add("Original")
        let id = try XCTUnwrap(model.items.first?.id)
        let before = model.items

        let row = try XCTUnwrap(try storedMemories(ctx).first)
        ctx.delete(row); try ctx.save()

        let baseToken = ErrorReporter.shared.token
        model.rename(id, to: "Edited")

        XCTAssertEqual(model.items, before, "a failed edit leaves the visible list unchanged")
        XCTAssertEqual(model.items.first?.text, "Original", "the row still shows its old text")
        XCTAssertEqual(ErrorReporter.shared.token, baseToken + 1, "and surfaces the toast")
    }

    // MARK: - 3. Add cleans up a phantom on a failed save (no optimistic ghost)

    /// `WorkoutRepository.addMemory` deletes the just-inserted object if the save throws, so a failed add
    /// never leaves a pending-but-unsaved row a later reload would surface. A successful add, by contrast,
    /// is fetchable — the positive control that the cleanup path doesn't over-delete.
    func testAdd_successfulRow_isFetchableById() throws {
        let ctx = try makeContext()
        let repo = WorkoutRepository(context: ctx)
        let memory = try repo.addMemory(text: "Persisted", provenance: .userStated)
        let wantedID = memory.id   // bind to a local UUID; #Predicate can't capture a member access
        let fetched = try ctx.fetch(FetchDescriptor<AgentMemory>(
            predicate: #Predicate<AgentMemory> { $0.id == wantedID }))
        XCTAssertEqual(fetched.count, 1, "a saved add is on disk under its id")
        XCTAssertEqual(fetched.first?.provenanceKind, .userStated)
    }
}
