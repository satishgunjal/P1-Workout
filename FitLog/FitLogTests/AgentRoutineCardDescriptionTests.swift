import XCTest
import SwiftData
@testable import FitLog

/// Feature "coach-cards-whole-request", slice 3 — the routine tools' text (P18), read from `WriteToolExecutor.schemas`.
///
/// STRING-LEVEL ONLY — NOT proof of model behaviour. These pin that decision 17's words are present (and that the old
/// one-by-one sentence is gone). Whether Coach really sends every exercise in one call, and asks one question for all of
/// them, is MODEL behaviour: its only proof is the device run.
@MainActor
final class AgentRoutineCardDescriptionTests: XCTestCase {
    /// This test's own settings suite and recordings and safety-copy folders ((ga)), as every Coach suite has.
    private var sandbox: TestSandbox!
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
    }
    override func tearDown() {
        ExerciseCatalog.registerCustomProvider(nil)   // never leak a custom provider into another suite
        super.tearDown()
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }
    private func schemas() throws -> [LLMToolSchema] {
        WriteToolExecutor(context: try makeContext(), sink: WriteProposalSink(),
                          displayUnitProvider: FixedDisplayUnitProvider("kg")).schemas
    }
    private func schema(_ name: String) throws -> LLMToolSchema {
        try XCTUnwrap(try schemas().first { $0.name == name }, "\(name) schema present")
    }
    private func parameters(_ name: String) throws -> [String: Any] {
        let json = try schema(name).parametersJSON
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
                             "\(name)'s parameters are a JSON object — got \(json)")
    }

    /// P18a — `create_routine`'s description holds decision 17's first sentence and its replacement text, keeps the
    /// unique-name sentences, and no longer says entries are added separately. PLANT: a `create_routine` that still tells
    /// the model to add exercises one by one → RED.
    func testCreateRoutine_description_holdsDecision17Sentences() throws {
        let d = try schema("create_routine").description
        XCTAssertTrue(d.hasPrefix("Prepare to CREATE a new workout routine (a reusable template), empty or WITH its exercises."), d)
        XCTAssertTrue(d.contains("WHEN THE USER NAMED THE EXERCISES, pass them all in `entries` — ONE card creates the routine with every exercise; never create it empty and then add them one by one. Each entry follows add_entry's rules for `exerciseId` and `attributes`: resolve each name with resolve_exercise first, and when the user did not give an option for a dimension of ANY exercise, ASK before calling this tool — in ONE question that covers every exercise and lists each dimension separately with its own options; never pick an option yourself. Without `entries` the routine starts with no exercises."), d)
        XCTAssertTrue(d.contains("Routine names must be UNIQUE"), d)
        XCTAssertTrue(d.contains("add exercises to that existing routine"), d)
        XCTAssertFalse(d.contains("entries are added separately"), d)
    }

    /// P18b — `create_routine`'s parameters hold `entries` (an array whose items carry `exerciseId` and `attributes`),
    /// and only `name` is required.
    func testCreateRoutine_parameters_entriesWithExerciseIdAndAttributes_onlyNameRequired() throws {
        let p = try parameters("create_routine")
        let properties = try XCTUnwrap(p["properties"] as? [String: Any], "properties")
        let entries = try XCTUnwrap(properties["entries"] as? [String: Any], "an `entries` parameter")
        XCTAssertEqual(entries["type"] as? String, "array")
        let items = try XCTUnwrap(entries["items"] as? [String: Any], "entries' items")
        let itemProperties = try XCTUnwrap(items["properties"] as? [String: Any], "an entry's properties")
        XCTAssertNotNil(itemProperties["exerciseId"], "an entry holds exerciseId")
        XCTAssertNotNil(itemProperties["attributes"], "an entry holds attributes")
        XCTAssertEqual(p["required"] as? [String], ["name"], "only name is required")
    }

    /// P18c — `add_entry`'s description ends with decision 17's sentence.
    func testAddEntry_description_endsWithAddEntriesSentence() throws {
        let d = try schema("add_entry").description
        XCTAssertTrue(d.hasSuffix("To add TWO OR MORE exercises to one routine use add_entries (ONE card), never several add_entry calls."), d)
    }

    /// P18d — `add_entries`' description holds its two sentences; `routineId` and `entries` are both required.
    func testAddEntries_description_holdsItsTwoSentences() throws {
        let d = try schema("add_entries").description
        XCTAssertTrue(d.contains("Prepare to ADD SEVERAL exercises to ONE existing routine. This does NOT write — it shows the user ONE confirmation card that lists every exercise, which they must tap to apply; one tap saves all of them or none."), d)
        XCTAssertTrue(d.contains("Pass the routine's id (from resolve_routine when the user named the routine, or from create_routine's reply for a routine just created — never picked from list_routines yourself) and `entries` in the order they should appear. Each entry follows add_entry's rules for `exerciseId` and `attributes`: resolve each name with resolve_exercise first, and when the user did not give an option for a dimension of ANY exercise, ASK before calling this tool — in ONE question that covers every exercise; never pick an option yourself."), d)
        XCTAssertEqual(try parameters("add_entries")["required"] as? [String], ["routineId", "entries"])
    }

    /// P18e — no write tool's name or description holds "weekday".
    func testNoWriteTool_namesWeekday() throws {
        for s in try schemas() {
            XCTAssertFalse((s.name + " " + s.description).lowercased().contains("weekday"), "\(s.name) names a weekday")
        }
    }
}
