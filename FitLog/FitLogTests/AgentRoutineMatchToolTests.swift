import XCTest
import SwiftData
@testable import FitLog

/// P5 and P17 — the `resolve_routine` TOOL over an in-memory store (feature "coach-finds-things-and-talks",
/// decision 8; agent-layer "Read tools"): its results and lines, word for word, and its place and description among the
/// read tools. Every call goes through `AgentToolRegistry.execute(name: "resolve_routine", …)`.
@MainActor
final class AgentRoutineMatchToolTests: XCTestCase {

    private let ambiguousNote = "Ambiguous — ASK the user which routine they mean; do not pick one yourself."

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func registry(_ ctx: ModelContext) -> AgentToolRegistry {
        AgentToolRegistry(context: ctx, now: Date.init, displayUnitProvider: FixedDisplayUnitProvider("kg"))
    }

    private func call(_ ctx: ModelContext, _ tool: String, _ args: [String: Any]) async throws -> [String: Any] {
        let argsJSON = String(decoding: try JSONSerialization.data(withJSONObject: args), as: UTF8.self)
        let raw = try await registry(ctx).execute(name: tool, argumentsJSON: argsJSON)
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any], raw)
    }

    private func resolve(_ ctx: ModelContext, _ name: String) async throws -> [String: Any] {
        try await call(ctx, "resolve_routine", ["name": name])
    }

    // MARK: - Results

    /// "pool day" is confident for Pull Day, and `match` is Pull Day's object exactly as `list_routines` gives it.
    /// PLANT: build the match by hand without `entryCount` (or with another routine) → RED.
    func testConfident_matchEqualsListRoutinesObject() async throws {
        let ctx = try makeContext()
        let repo = WorkoutRepository(context: ctx)
        let push = try repo.createRoutine(name: "Push Day A")
        try repo.addEntry(to: push, exerciseID: "bench_press", variationKey: "bench_press|angle=flat|equipment=barbell")
        let pull = try repo.createRoutine(name: "Pull Day")
        try repo.addEntry(to: pull, exerciseID: "pull_up", variationKey: "pull_up|grip_direction=neutral|grip_width=standard")

        let r = try await resolve(ctx, "pool day")
        XCTAssertEqual(r["status"] as? String, "data", "\(r)")
        XCTAssertEqual(r["resolution"] as? String, "confident", "\(r)")
        let match = try XCTUnwrap(r["match"] as? [String: Any], "a confident result carries `match` — got \(r)")

        let listed = try await call(ctx, "list_routines", [:])
        let routines = try XCTUnwrap(listed["routines"] as? [[String: Any]], "\(listed)")
        let pullListed = try XCTUnwrap(routines.first { $0["name"] as? String == "Pull Day" }, "\(listed)")
        XCTAssertEqual(NSDictionary(dictionary: match), NSDictionary(dictionary: pullListed),
                       "the match is not Pull Day's list_routines object: \(match) vs \(pullListed)")
        XCTAssertNil(r["candidates"], "a confident result carries no candidates")
    }

    /// "leg day" matches no routine: `empty`, exactly "No routine matches 'leg day'."
    func testLegDay_isEmpty_exactLine() async throws {
        let ctx = try makeContext()
        let repo = WorkoutRepository(context: ctx)
        try repo.createRoutine(name: "Push Day A")
        try repo.createRoutine(name: "Pull Day")

        let r = try await resolve(ctx, "leg day")
        XCTAssertEqual(r["status"] as? String, "empty", "\(r)")
        XCTAssertEqual(r["message"] as? String, "No routine matches 'leg day'.")
        XCTAssertNil(r["match"], "no match for 'leg day'")
    }

    /// "push day" with "Push Day A" and "Push Day B": ambiguous, `candidates` exactly the two (id and name only, in
    /// list_routines' order), the note word for word, and no `match`. PLANT: return the first as confident → RED.
    func testPushDay_isAmbiguous_candidatesIdAndName_exactNote() async throws {
        let ctx = try makeContext()
        let repo = WorkoutRepository(context: ctx)
        let a = try repo.createRoutine(name: "Push Day A")
        let b = try repo.createRoutine(name: "Push Day B")

        let r = try await resolve(ctx, "push day")
        XCTAssertEqual(r["status"] as? String, "data", "\(r)")
        XCTAssertEqual(r["resolution"] as? String, "ambiguous", "\(r)")
        let candidates = try XCTUnwrap(r["candidates"] as? [[String: Any]], "\(r)")
        XCTAssertEqual(candidates.count, 2, "\(r)")
        for candidate in candidates {
            XCTAssertEqual(Set(candidate.keys), ["id", "name"], "a candidate carries exactly id and name: \(candidate)")
        }
        XCTAssertEqual(candidates.map { $0["name"] as? String }, ["Push Day A", "Push Day B"])
        XCTAssertEqual(candidates.map { $0["id"] as? String }, [a.id.uuidString, b.id.uuidString])
        XCTAssertEqual(r["note"] as? String, ambiguousNote)
        XCTAssertNil(r["match"], "an ambiguous result never carries a match")
    }

    /// No routine stored: `empty`, exactly "No routines saved yet."
    func testNoRoutines_isEmpty_noRoutinesSavedYet() async throws {
        let ctx = try makeContext()
        let r = try await resolve(ctx, "push day")
        XCTAssertEqual(r["status"] as? String, "empty", "\(r)")
        XCTAssertEqual(r["message"] as? String, "No routines saved yet.")
    }

    /// An empty or blank name: `unavailable`, exactly the decision-8 line.
    func testEmptyName_isUnavailable_exactLine() async throws {
        let ctx = try makeContext()
        try WorkoutRepository(context: ctx).createRoutine(name: "Pull Day")
        for name in ["", "   "] {
            let r = try await resolve(ctx, name)
            XCTAssertEqual(r["status"] as? String, "unavailable", "'\(name)': \(r)")
            XCTAssertEqual(r["message"] as? String, "Provide the routine name to resolve (the word the user used).",
                           "'\(name)'")
        }
    }

    // MARK: - The schema

    /// `resolve_routine` is the fourteenth and last read tool, right after `find_workouts`, with decision 8's
    /// description word for word and `name` its one required argument. A word changed turns this RED.
    func testSchema_resolveRoutine_isLast_afterFindWorkouts_descriptionWordForWord() throws {
        let schemas = AgentToolRegistry.schemas
        XCTAssertEqual(schemas.count, 14, "fourteen read tools")
        guard schemas.count == 14 else { return }
        XCTAssertEqual(schemas[12].name, "find_workouts", "find_workouts is not right before resolve_routine")
        let schema = schemas[13]
        XCTAssertEqual(schema.name, "resolve_routine", "resolve_routine is not the last read tool (index 13)")
        XCTAssertEqual(schema.description, "Resolve a routine's name as the user said it to ONE routine. The app does the matching, as resolve_exercise does for exercises: confident (one routine, with its id, name and entries), ambiguous (candidates — ASK the user which, never pick) or no match. Call this whenever the user names a routine, before any tool that takes a routineId; never choose a routine from list_routines yourself. Never show an id to the user.",
                       "resolve_routine's description is not word for word")

        let parameters = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(schema.parametersJSON.utf8)) as? [String: Any], "parameters")
        XCTAssertEqual(parameters["type"] as? String, "object")
        XCTAssertEqual(parameters["required"] as? [String], ["name"])
        XCTAssertEqual(parameters["additionalProperties"] as? Bool, false)
        let properties = try XCTUnwrap(parameters["properties"] as? [String: Any], "properties")
        XCTAssertEqual(Set(properties.keys), ["name"])
        let name = try XCTUnwrap(properties["name"] as? [String: Any], "name")
        XCTAssertEqual(name["type"] as? String, "string")
        XCTAssertEqual(name["description"] as? String,
                       "The routine name as the user said it (just the name, not the whole question).")
    }
}
