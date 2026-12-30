import XCTest
import SwiftData
@testable import FitLog

/// Feature "coach-figures-from-the-app", slice 8 — THE EXECUTOR'S WEIGH-IN DELETE (P32, decision 34;
/// docs/features/agent-layer.md "The tools"). `WriteCommandExecutor.deleteBodyweightEntries` deletes only the weigh-ins
/// it is given, and a failed save deletes NOTHING: the delete's own save is the injectable `saveBatchWrite`, and when it
/// throws the deletes are taken back, so no later save removes the weigh-in. Origin `.userUI` (no token is needed).
/// "The store" is read through a fresh `ModelContext` on the same container, which sees saved data only.
@MainActor
final class WriteCommandExecutorWeighInDeleteTests: XCTestCase {

    private struct SaveFault: Error {}

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// A weigh-in, saved.
    @discardableResult
    private func weighIn(_ ctx: ModelContext, _ kg: Double, daysAgo: Double) throws -> BodyweightEntry {
        let entry = BodyweightEntry(weightKg: kg, loggedAt: Date(timeIntervalSince1970: 1_798_000_000 - daysAgo * 86_400))
        ctx.insert(entry); try ctx.save()
        return entry
    }

    /// The ids of every weigh-in in the store (a fresh context: saved data only).
    private func storedIDs(_ ctx: ModelContext) throws -> Set<UUID> {
        Set(try ModelContext(ctx.container).fetch(FetchDescriptor<BodyweightEntry>()).map(\.id))
    }

    /// P32 — the delete's save throws an injected fault: the call throws that fault, a fresh context still sees the
    /// weigh-in, and after a LATER successful save on the same context (another weigh-in inserted) a fresh context STILL
    /// sees it. PLANT: a delete left pending in the context after the failed save → RED at the last check.
    func testDeleteBodyweightEntries_saveFails_errorLeaves_entryStored_stillStoredAfterALaterSave() throws {
        let ctx = try makeContext()
        let entry = try weighIn(ctx, 80.5, daysAgo: 2)
        let executor = WriteCommandExecutor(context: ctx, saveBatchWrite: { throw SaveFault() })

        XCTAssertThrowsError(try executor.deleteBodyweightEntries([entry], origin: .userUI)) { error in
            XCTAssertTrue(error is SaveFault, "the injected fault leaves — got \(error)")
        }
        XCTAssertTrue(try storedIDs(ctx).contains(entry.id), "the weigh-in is still stored")

        let later = BodyweightEntry(weightKg: 81.0, loggedAt: Date(timeIntervalSince1970: 1_798_100_000))
        ctx.insert(later)
        try ctx.save()

        let stored = try storedIDs(ctx)
        XCTAssertTrue(stored.contains(later.id), "sanity: the later save stored its weigh-in")
        XCTAssertTrue(stored.contains(entry.id), "the weigh-in is still stored after a later save")
    }

    /// The save succeeds: exactly the named weigh-ins are deleted and every other is still stored. PLANT: a delete that
    /// takes every weigh-in, or none → RED.
    func testDeleteBodyweightEntries_saveSucceeds_deletesOnlyTheNamedEntries() throws {
        let ctx = try makeContext()
        let first = try weighIn(ctx, 80.5, daysAgo: 3)
        let second = try weighIn(ctx, 81.0, daysAgo: 2)
        let kept = try weighIn(ctx, 79.8, daysAgo: 1)

        try WriteCommandExecutor(context: ctx).deleteBodyweightEntries([first, second], origin: .userUI)

        XCTAssertEqual(try storedIDs(ctx), [kept.id], "only the weigh-in not named is still stored")
    }
}
