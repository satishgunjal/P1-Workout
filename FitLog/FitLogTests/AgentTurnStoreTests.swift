import XCTest
import SwiftData
@testable import FitLog

/// AgentTurn (schema v11) — init defaults, the typed-status convenience, and a full field-by-field
/// round-trip through an in-memory SwiftData store (insert → save → fetch → every property intact).
final class AgentTurnStoreTests: XCTestCase {

    private func makeStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    func testInit_defaults() {
        let turn = AgentTurn(userText: "hi", responseText: "hello",
                             status: "completed",
                             modelId: "gpt-5.6-terra", reasoningEffort: "low", promptVersion: "v1")
        XCTAssertEqual(turn.toolCallsJSON, "[]")
        XCTAssertEqual(turn.inputTokens, 0)
        XCTAssertEqual(turn.outputTokens, 0)
        XCTAssertEqual(turn.reasoningTokens, 0)
        XCTAssertEqual(turn.durationMs, 0)
        XCTAssertNil(turn.errorMessage)
        XCTAssertNil(turn.rating)
    }

    func testStatusKind_typedRoundTrip() {
        // Convenience init stores the rawValue; statusKind reads it back typed.
        for kind in [AgentTurnStatus.completed, .failed, .cancelled, .degraded] {
            let turn = AgentTurn(userText: "q", responseText: "a", status: kind,
                                 modelId: "m", reasoningEffort: "low", promptVersion: "v1")
            XCTAssertEqual(turn.status, kind.rawValue)
            XCTAssertEqual(turn.statusKind, kind)
        }
        // An unknown stored string yields nil (not a crash).
        let weird = AgentTurn(userText: "q", responseText: "a", status: "???",
                              modelId: "m", reasoningEffort: "low", promptVersion: "v1")
        XCTAssertNil(weird.statusKind)
    }

    func testRoundTrip_everyFieldSurvives() throws {
        let ctx = try makeStore()
        let id = UUID()
        let created = Date(timeIntervalSince1970: 1_800_000_000)
        let turn = AgentTurn(
            id: id, createdAt: created,
            userText: "How did last week compare?",
            responseText: "Squat volume up ~8%; bench flat.",
            status: "failed",
            errorMessage: "rate_limited",
            modelId: "gpt-5.6-terra", reasoningEffort: "low", promptVersion: "primer-2026-08-15",
            toolCallsJSON: #"[{"name":"get_training_summary","arguments":{"range":"last_week"}}]"#,
            inputTokens: 1234, outputTokens: 1452, reasoningTokens: 10_725, durationMs: 14_600,
            rating: -1)
        ctx.insert(turn)
        try ctx.save()

        let all = try ctx.fetch(FetchDescriptor<AgentTurn>())
        XCTAssertEqual(all.count, 1)
        let r = try XCTUnwrap(all.first)
        XCTAssertEqual(r.id, id)
        XCTAssertEqual(r.createdAt, created)
        XCTAssertEqual(r.userText, "How did last week compare?")
        XCTAssertEqual(r.responseText, "Squat volume up ~8%; bench flat.")
        XCTAssertEqual(r.status, "failed")
        XCTAssertEqual(r.statusKind, .failed)
        XCTAssertEqual(r.errorMessage, "rate_limited")
        XCTAssertEqual(r.modelId, "gpt-5.6-terra")
        XCTAssertEqual(r.reasoningEffort, "low")
        XCTAssertEqual(r.promptVersion, "primer-2026-08-15")
        XCTAssertEqual(r.toolCallsJSON, #"[{"name":"get_training_summary","arguments":{"range":"last_week"}}]"#)
        XCTAssertEqual(r.inputTokens, 1234)
        XCTAssertEqual(r.outputTokens, 1452)
        XCTAssertEqual(r.reasoningTokens, 10_725)
        XCTAssertEqual(r.durationMs, 14_600)
        XCTAssertEqual(r.rating, -1)
    }
}
