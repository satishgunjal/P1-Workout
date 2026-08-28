import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.2 Build 9d — turn-log retention (LOCKED #4). Negatives kept in full forever; positives kept as
/// rating + short trace (toolCallsJSON dropped); unrated pruned at 90 days OR 500, both bounds.
@MainActor
final class AgentRetentionTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    @discardableResult
    private func insert(_ ctx: ModelContext, rating: Int?, daysAgo: Double, seconds: Double = 0,
                        tools: String = "[]") -> AgentTurn {
        let when = now.addingTimeInterval(-daysAgo * 86_400 + seconds)
        let t = AgentTurn(createdAt: when, userText: "q", responseText: "a", status: .completed,
                          modelId: "m", reasoningEffort: "low", promptVersion: "coach-scope-7",
                          toolCallsJSON: tools, rating: rating)
        ctx.insert(t)
        return t
    }

    private func pruner(_ ctx: ModelContext) -> AgentRetentionPruner {
        AgentRetentionPruner(context: ctx, now: { self.now })
    }

    // MARK: - Negatives survive at any age and any count

    func testNegatives_surviveAnyAgeAndCount() throws {
        let ctx = try makeContext()
        for i in 0..<10 { insert(ctx, rating: -1, daysAgo: 400, seconds: Double(i)) }  // ancient + many
        try ctx.save()
        try pruner(ctx).prune()
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 10, "negatives are never pruned")
    }

    // MARK: - Positives: kept, rating + Q/A + stamps, bulk (toolCallsJSON) dropped

    func testPositives_trimmedToShortTrace_notDeleted() throws {
        let ctx = try makeContext()
        let bulk = #"[{"name":"get_variation_trend","arguments":"{}","result":"…lots…"}]"#
        insert(ctx, rating: 1, daysAgo: 500, tools: bulk)   // ancient positive — kept, just trimmed
        try ctx.save()
        let (trimmed, deleted) = try pruner(ctx).prune()
        XCTAssertEqual(trimmed, 1)
        XCTAssertEqual(deleted, 0, "a positive is never deleted, only trimmed")
        let t = try XCTUnwrap(try ctx.fetch(FetchDescriptor<AgentTurn>()).first)
        XCTAssertEqual(t.rating, 1, "rating kept")
        XCTAssertEqual(t.userText, "q", "question kept")
        XCTAssertEqual(t.responseText, "a", "answer kept")
        XCTAssertEqual(t.modelId, "m", "stamps kept")
        XCTAssertEqual(t.toolCallsJSON, "[]", "the bulk (toolCallsJSON) is dropped")
    }

    // MARK: - Unrated: the two bounds, independently

    func testUnrated_prunedByAge_90days() throws {
        let ctx = try makeContext()
        insert(ctx, rating: nil, daysAgo: 100)   // older than 90d → deleted
        insert(ctx, rating: nil, daysAgo: 91)    // older than 90d → deleted
        let keep = insert(ctx, rating: nil, daysAgo: 10)   // recent → kept
        try ctx.save()
        let (_, deleted) = try pruner(ctx).prune()
        XCTAssertEqual(deleted, 2)
        let rows = try ctx.fetch(FetchDescriptor<AgentTurn>())
        XCTAssertEqual(rows.map(\.id), [keep.id], "only the recent unrated turn survives the age bound")
    }

    func testUnrated_prunedByCount_500() throws {
        let ctx = try makeContext()
        // 505 recent unrated (well within 90 days) → count bound trims to 500, oldest first.
        for i in 0..<505 { insert(ctx, rating: nil, daysAgo: 5, seconds: Double(i)) }
        try ctx.save()
        let (_, deleted) = try pruner(ctx).prune()
        XCTAssertEqual(deleted, 5, "count bound deletes the oldest 5 beyond 500")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 500)
        // The 5 deleted are the OLDEST (smallest seconds offset).
        let survivorSeconds = try ctx.fetch(FetchDescriptor<AgentTurn>())
            .map { $0.createdAt.timeIntervalSince1970 }.min() ?? 0
        XCTAssertGreaterThanOrEqual(survivorSeconds, now.addingTimeInterval(-5 * 86_400 + 5).timeIntervalSince1970,
                                    "the oldest five were the ones removed")
    }

    // MARK: - Idempotent, empty no-op, memory untouched

    func testIdempotent_secondRunDoesNothing() throws {
        let ctx = try makeContext()
        insert(ctx, rating: 1, daysAgo: 1, tools: #"[{"name":"x","arguments":"{}"}]"#)
        insert(ctx, rating: nil, daysAgo: 100)
        try ctx.save()
        _ = try pruner(ctx).prune()
        let (trimmed, deleted) = try pruner(ctx).prune()
        XCTAssertEqual(trimmed, 0)
        XCTAssertEqual(deleted, 0, "a second prune is a no-op")
    }

    func testEmptyLog_noOp() throws {
        let ctx = try makeContext()
        let (trimmed, deleted) = try pruner(ctx).prune()
        XCTAssertEqual(trimmed, 0)
        XCTAssertEqual(deleted, 0)
    }

    func testMemory_isNotTouchedByPruning() throws {
        let ctx = try makeContext()
        ctx.insert(AgentMemory(text: "keep me", provenance: .userStated))
        insert(ctx, rating: nil, daysAgo: 200)   // a turn that WILL be pruned
        try ctx.save()
        try pruner(ctx).prune()
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentMemory>()).count, 1, "pruning is turns-only")
    }
}
