import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.2 Build 9d — delete all agent data (agent-layer #17's required wipe). Asserts BOTH directions:
/// it removes everything it claims (turns, memory, golden runs, the conversation cutoff) and leaves the
/// device preferences it must not touch (consent, spend cap). Plus idempotence and the failure toast.
@MainActor
final class AgentDataEraserTests: XCTestCase {

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func tempDir() -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("golden-\(UUID())", isDirectory: true)
        return d
    }

    private func suite() -> UserDefaults {
        UserDefaults(suiteName: "eraser-test-\(UUID())")!
    }

    func testEraseAll_removesConversation_andLeavesMemoryAndPreferences() throws {
        let ctx = try makeContext()
        // Conversation DATA that must go.
        ctx.insert(AgentTurn(userText: "q1", responseText: "a1", status: .completed,
                             modelId: "m", reasoningEffort: "low", promptVersion: "coach-scope-7"))
        ctx.insert(AgentTurn(userText: "q2", responseText: "a2", status: .completed,
                             modelId: "m", reasoningEffort: "low", promptVersion: "coach-scope-7", rating: -1))
        // Memory that must SURVIVE (9d-fix reversal — the user has a precise control for it in Settings).
        ctx.insert(AgentMemory(text: "I train three days a week.", provenance: .userStated))
        try ctx.save()

        let goldenDir = tempDir()
        let goldenStore = GoldenRunStore(directory: goldenDir)
        try goldenStore.save(GoldenRunRecord(runId: UUID(), startedAt: Date(), goldenSetVersion: "v",
                                             memoryFacts: [], results: [], partial: false, stopReason: nil))
        XCTAssertNotNil(goldenStore.latest(), "a golden run exists before the wipe")

        let defaults = suite()
        let cutoff = UserDefaultsConversationCutoff(defaults: defaults)
        cutoff.setCutoff(Date())
        XCTAssertNotNil(cutoff.cutoff(), "a cutoff exists before the wipe")

        // Device PREFERENCES that must survive, in the same suite.
        let consent = UserDefaultsAgentConsentStore(defaults: defaults)
        consent.setDecision(granted: true, scope: .workout)
        let cap = UserDefaultsAgentSpendCapStore(defaults: defaults)
        cap.monthlyCapUSD = 15

        try AgentDataEraser(context: ctx, goldenRuns: goldenStore, cutoff: cutoff).eraseAll()

        // Removed:
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 0, "all turns gone (incl. the negative)")
        XCTAssertNil(goldenStore.latest(), "golden runs gone")
        XCTAssertNil(cutoff.cutoff(), "cutoff reset to never-cleared")
        // Left:
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentMemory>()).count, 1,
                       "memory SURVIVES delete-all (9d-fix reversal) — the user deletes facts in Settings")
        XCTAssertTrue(consent.isGranted(.workout), "consent is a privacy decision — kept")
        XCTAssertEqual(cap.monthlyCapUSD, 15, "the spend cap is a preference — kept")
    }

    /// Regression: after a delete-all, the Settings memory list still reads the surviving facts.
    func testMemoryList_stillReadsAfterDeleteAll() throws {
        let ctx = try makeContext()
        ctx.insert(AgentMemory(text: "Bad left shoulder.", provenance: .userStated))
        ctx.insert(AgentTurn(userText: "q", responseText: "a", status: .completed,
                             modelId: "m", reasoningEffort: "low", promptVersion: "coach-scope-7"))
        try ctx.save()
        try AgentDataEraser(context: ctx, goldenRuns: GoldenRunStore(directory: tempDir()),
                            cutoff: UserDefaultsConversationCutoff(defaults: suite())).eraseAll()
        let memories = try WorkoutRepository(context: ctx).allMemories()
        XCTAssertEqual(memories.map(\.text), ["Bad left shoulder."], "the memory list survives the wipe")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 0, "but the turns are gone")
    }

    func testEraseAll_isIdempotent_andNoOpOnEmpty() throws {
        let ctx = try makeContext()
        let eraser = AgentDataEraser(context: ctx, goldenRuns: GoldenRunStore(directory: tempDir()),
                                     cutoff: UserDefaultsConversationCutoff(defaults: suite()))
        try eraser.eraseAll()   // empty log
        try eraser.eraseAll()   // again — must not throw
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 0)
    }

    func testCoachDataModel_failedErase_toastsAndReportsNoSuccess() {
        struct Boom: Error {}
        let before = ErrorReporter.shared.token
        let model = CoachDataModel(erase: { throw Boom() })
        let ok = model.eraseAll()
        XCTAssertFalse(ok, "a failed delete reports NO success")
        XCTAssertGreaterThan(ErrorReporter.shared.token, before, "a passive toast was raised")
    }

    func testCoachDataModel_success_returnsTrue() throws {
        let ctx = try makeContext()
        ctx.insert(AgentTurn(userText: "q", responseText: "a", status: .completed,
                             modelId: "m", reasoningEffort: "low", promptVersion: "coach-scope-7"))
        try ctx.save()
        let eraser = AgentDataEraser(context: ctx, goldenRuns: GoldenRunStore(directory: tempDir()),
                                     cutoff: UserDefaultsConversationCutoff(defaults: suite()))
        XCTAssertTrue(CoachDataModel(erase: { try eraser.eraseAll() }).eraseAll())
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 0)
    }
}
