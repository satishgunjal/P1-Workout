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

    // MARK: - Dimensions on a confident match (Issue 1 steps 2–3, 2026-10-04) — PLANT-AND-CATCH TARGETS

    private func dimensions(_ r: [String: Any]) -> [[String: Any]]? {
        (r["match"] as? [String: Any])?["dimensions"] as? [[String: Any]]
    }

    /// A BUILT-IN exercise's match lists every dimension's key, label and options, in catalog order — what Coach
    /// needs to ask "Angle: flat, incline or decline? Equipment: barbell or dumbbell?". PLANT: drop the bundled
    /// dimensions (e.g. map only customs) → RED.
    func testConfident_builtIn_returnsDimensionKeysLabelsOptions() async throws {
        let ctx = try makeContext()
        let r = try await resolve(ctx, "bench press")
        let dims = try XCTUnwrap(dimensions(r), "a confident match carries `dimensions` — got \(r)")
        XCTAssertEqual(dims.map { $0["key"] as? String }, ["angle", "equipment"])
        XCTAssertEqual(dims.map { $0["label"] as? String }, ["Angle", "Equipment"])
        XCTAssertEqual(dims.map { $0["options"] as? [String] }, [["Flat", "Incline", "Decline"], ["Barbell", "Dumbbell"]])
    }

    /// A CUSTOM exercise's match lists ITS dimensions, from the store. PLANT: build dimensions from the bundled
    /// catalog only → RED (a custom resolves with an empty list).
    func testConfident_custom_returnsItsDimensions() async throws {
        let ctx = try makeContext()
        ctx.insert(CustomExercise(name: "Hack Squat", dimensionsJSON: CustomExercise.encodeDimensions([
            Dimension(key: "stance", label: "Stance", options: ["Wide", "Narrow"], defaultValue: "Narrow")]),
                                  loadType: "barbell", loadKind: "external"))
        try ctx.save()
        let r = try await resolve(ctx, "hack squat")
        let dims = try XCTUnwrap(dimensions(r), "got \(r)")
        XCTAssertEqual(dims.count, 1)
        XCTAssertEqual(dims.first?["key"] as? String, "stance")
        XCTAssertEqual(dims.first?["label"] as? String, "Stance")
        XCTAssertEqual(dims.first?["options"] as? [String], ["Wide", "Narrow"])
    }

    /// An exercise with NO dimensions (dip) carries an EMPTY list — present, not missing, so "no variations" is
    /// explicit. PLANT: omit the field when empty → RED.
    func testConfident_dip_hasEmptyDimensions() async throws {
        let ctx = try makeContext()
        let r = try await resolve(ctx, "dip")
        XCTAssertEqual(dimensions(r)?.count, 0, "dip: an empty dimensions list — got \(r)")
    }

    /// NO default is exposed anywhere in the result (LOCKED design D2): if Coach could see the default it might pick it
    /// instead of asking. Checked over EVERY built-in exercise plus a custom whose default is NOT its first option:
    /// each dimension object has exactly key/label/options, and the raw result never contains "default". PLANT: add the
    /// default to the dimension's JSON → RED.
    func testResult_exposesNoDefaultAnywhere() async throws {
        let ctx = try makeContext()
        ctx.insert(CustomExercise(name: "Hack Squat", dimensionsJSON: CustomExercise.encodeDimensions([
            Dimension(key: "stance", label: "Stance", options: ["Wide", "Narrow"], defaultValue: "Narrow")]),
                                  loadType: "barbell", loadKind: "external"))
        try ctx.save()
        for name in ExerciseCatalog.bundled.map(\.name) + ["Hack Squat"] {
            let raw = try await registry(ctx).execute(name: "resolve_exercise", argumentsJSON: "{\"name\":\"\(name)\"}")
            XCTAssertFalse(raw.lowercased().contains("default"), "‘\(name)’: no default in the result — got \(raw)")
            let r = (try JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any] ?? [:]
            for d in try XCTUnwrap(dimensions(r), "‘\(name)’ resolves confidently — got \(raw)") {
                XCTAssertEqual(Set(d.keys), ["key", "label", "options"], "‘\(name)’: only key/label/options")
            }
        }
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
