import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.2 Build 7e — the `resolve_exercise` TOOL (LOCKED #6) over a real store, exercising the paths
/// the pure `ExerciseMatcherTests` cannot: custom exercises pulled from the store, an archived custom, and
/// the three-state envelope (data-confident / data-ambiguous / empty-miss / unavailable-empty-input).
@MainActor
final class ResolveExerciseToolTests: XCTestCase {

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func registry(_ ctx: ModelContext) -> AgentToolRegistry {
        AgentToolRegistry(context: ctx, now: Date.init, displayUnitProvider: FixedDisplayUnitProvider("kg"))
    }

    private func resolve(_ ctx: ModelContext, _ name: String) async throws -> [String: Any] {
        let json = try await registry(ctx).execute(name: "resolve_exercise",
                                                   argumentsJSON: "{\"name\":\"\(name)\"}")
        return (try JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
    }

    // MARK: - Bundled-only paths

    func testConfident_deep_resolvesToDip() async throws {
        let ctx = try makeContext()
        let r = try await resolve(ctx, "deep")
        XCTAssertEqual(r["status"] as? String, "data")
        XCTAssertEqual(r["resolution"] as? String, "confident")
        let match = r["match"] as? [String: Any]
        XCTAssertEqual(match?["exerciseId"] as? String, "dip")
        XCTAssertEqual(match?["matchedVia"] as? String, "soundex")
        XCTAssertEqual(match?["isArchived"] as? Bool, false)
    }

    func testMiss_nonExercise_isEmpty() async throws {
        let ctx = try makeContext()
        let r = try await resolve(ctx, "rap range")
        XCTAssertEqual(r["status"] as? String, "empty", "'rep range' is not an exercise → empty, not a match")
    }

    func testEmptyName_isUnavailable() async throws {
        let ctx = try makeContext()
        let r = try await resolve(ctx, "")
        XCTAssertEqual(r["status"] as? String, "unavailable")
    }

    // MARK: - Custom exercises pulled from the store

    func testCustom_resolvesByName() async throws {
        let ctx = try makeContext()
        ctx.insert(CustomExercise(name: "Barbell Row", dimensionsJSON: "[]",
                                  loadType: "barbell", loadKind: "external"))
        try ctx.save()
        let r = try await resolve(ctx, "barbell row")
        let match = r["match"] as? [String: Any]
        XCTAssertEqual(r["resolution"] as? String, "confident")
        XCTAssertEqual(match?["name"] as? String, "Barbell Row")
    }

    func testSharedToken_withCustom_isAmbiguous() async throws {
        let ctx = try makeContext()
        ctx.insert(CustomExercise(name: "Pull-up Assist Band", dimensionsJSON: "[]",
                                  loadType: "bodyweight", loadKind: "band"))
        try ctx.save()
        let r = try await resolve(ctx, "pull")
        XCTAssertEqual(r["resolution"] as? String, "ambiguous")
        let names = Set((r["candidates"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String })
        XCTAssertEqual(names, ["Pull-up", "Pull-up Assist Band"], "the model is handed both, to ask")
        XCTAssertNotNil(r["note"], "the note tells the model to ask, not pick")
    }

    func testArchivedCustom_resolvesAndIsFlagged() async throws {
        let ctx = try makeContext()
        ctx.insert(CustomExercise(name: "Old Machine", dimensionsJSON: "[]",
                                  loadType: "bodyweight", loadKind: "stack",
                                  archivedAt: Date(timeIntervalSince1970: 1_800_000_000)))
        try ctx.save()
        let r = try await resolve(ctx, "old machine")
        let match = r["match"] as? [String: Any]
        XCTAssertEqual(r["resolution"] as? String, "confident")
        XCTAssertEqual(match?["name"] as? String, "Old Machine")
        XCTAssertEqual(match?["isArchived"] as? Bool, true, "archived resolves and is flagged so the answer can say so")
    }
}
