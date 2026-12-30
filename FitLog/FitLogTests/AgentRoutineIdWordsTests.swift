import XCTest
import SwiftData
@testable import FitLog

/// P17 — the routine tools' words about where a routine's id comes from (feature "coach-finds-things-and-talks",
/// decision 9), read from `WriteToolExecutor.schemas` and `AgentToolRegistry.schemas`.
///
/// STRING-LEVEL ONLY — NOT proof of model behaviour. These pin the words; whether Coach really calls resolve_routine
/// before a routine write is MODEL behaviour, proved only by the device run. A word of any of these changed turns RED.
@MainActor
final class AgentRoutineIdWordsTests: XCTestCase {

    private let newIdPhrase = "the routine's id (from resolve_routine when the user named the routine, or from create_routine's reply for a routine just created — never picked from list_routines yourself)"
    private let oldIdPhrase = "the routine's id (from list_routines)"

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func writeSchema(_ name: String) throws -> LLMToolSchema {
        let schemas = WriteToolExecutor(context: try makeContext(), sink: WriteProposalSink(),
                                        displayUnitProvider: FixedDisplayUnitProvider("kg")).schemas
        return try XCTUnwrap(schemas.first { $0.name == name }, "\(name) schema present")
    }

    private func routineIdDescription(_ name: String) throws -> String {
        let json = try writeSchema(name).parametersJSON
        let parameters = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any], "\(name)'s parameters — \(json)")
        let properties = try XCTUnwrap(parameters["properties"] as? [String: Any], "\(name)'s properties")
        let routineId = try XCTUnwrap(properties["routineId"] as? [String: Any], "\(name)'s routineId")
        return try XCTUnwrap(routineId["description"] as? String, "\(name)'s routineId description")
    }

    /// rename_routine, delete_routine, add_entry and add_entries: the new phrase, never the old one; their routineId
    /// text ends "from resolve_routine or list_routines."
    func testFourRoutineTools_sayWhereTheIdComesFrom() throws {
        for name in ["rename_routine", "delete_routine", "add_entry", "add_entries"] {
            let d = try writeSchema(name).description
            XCTAssertTrue(d.contains(newIdPhrase), "\(name)'s description lacks decision 9's phrase: \(d)")
            XCTAssertFalse(d.contains(oldIdPhrase), "\(name)'s description still says \(oldIdPhrase): \(d)")
            let idText = try routineIdDescription(name)
            XCTAssertTrue(idText.hasSuffix("from resolve_routine or list_routines."), "\(name)'s routineId: \(idText)")
        }
        XCTAssertEqual(try routineIdDescription("rename_routine"), "The Routine id (UUID), from resolve_routine or list_routines.")
        XCTAssertEqual(try routineIdDescription("delete_routine"),
                       "The Routine id (UUID) to delete, from resolve_routine or list_routines.")
        XCTAssertEqual(try routineIdDescription("add_entry"), "The Routine id (UUID), from resolve_routine or list_routines.")
        XCTAssertEqual(try routineIdDescription("add_entries"), "The Routine id (UUID), from resolve_routine or list_routines.")
    }

    /// remove_entry and reorder_entries: their new phrases, never the old ones.
    func testRemoveAndReorderEntries_sayWhereTheIdsComeFrom() throws {
        let remove = try writeSchema("remove_entry").description
        XCTAssertTrue(remove.contains("(both from resolve_routine when the user named the routine, else from list_routines — each entry carries its own id)"), remove)
        XCTAssertFalse(remove.contains("(both from list_routines — each entry carries its own id)"), remove)

        let reorder = try writeSchema("reorder_entries").description
        XCTAssertTrue(reorder.contains("entry ids (from resolve_routine when the user named the routine, else from list_routines)"), reorder)
        XCTAssertFalse(reorder.contains("entry ids (from list_routines)"), reorder)
    }

    /// reorder_routines, create_routine and list_routines are not changed at all: each equals its text word for word.
    func testUnchangedTools_keepTheirDescriptionsWordForWord() throws {
        XCTAssertEqual(try writeSchema("reorder_routines").description,
                       "Prepare to REORDER the user's saved routines. This does NOT write — it shows the user a confirmation card listing the new order, which they must tap to apply. Pass orderedRoutineIds: the FULL list of every routine id (from list_routines) in the desired order. It MUST list each existing routine EXACTLY ONCE — no missing, extra, unknown, or duplicate ids — otherwise it is rejected and nothing changes. The app re-checks on confirm.")
        XCTAssertEqual(try writeSchema("create_routine").description,
                       "Prepare to CREATE a new workout routine (a reusable template), empty or WITH its exercises. This does NOT write — it shows the user a confirmation card naming the routine, which they must tap to apply. Pass the routine name. Routine names must be UNIQUE (compared ignoring letter case, spaces and punctuation): if a routine with that name already exists this is refused and the reply names it — add exercises to that existing routine (add_entry, using its id from the reply or list_routines) instead of creating another. WHEN THE USER NAMED THE EXERCISES, pass them all in `entries` — ONE card creates the routine with every exercise; never create it empty and then add them one by one. Each entry follows add_entry's rules for `exerciseId` and `attributes`: resolve each name with resolve_exercise first, and when the user did not give an option for a dimension of ANY exercise, ASK before calling this tool — in ONE question that covers every exercise and lists each dimension separately with its own options; never pick an option yourself. Without `entries` the routine starts with no exercises. A routine is a TEMPLATE only — it holds no logged sets and no performance data.")
        let listRoutines = try XCTUnwrap(AgentToolRegistry.schemas.first { $0.name == "list_routines" }, "list_routines")
        XCTAssertEqual(listRoutines.description,
                       "List the user's saved routines (reusable workout TEMPLATES), each with its ordered exercises. A routine is a PLAN, not history: it holds no logged sets, so this returns NO volume, counts, PRs, or any performance figure — never describe a routine as performed or completed. Nothing in the data records which routine a past session came from, so you CANNOT say a given workout or session used a particular routine — do not infer it from an exercise match. Each entry has exerciseId, variationKey, and a display label. A routine the user has linked to weekdays carries `weekdays` — full day names, e.g. \"Monday, Thursday\"; a routine without it has none. Weekdays say only when the user usually does the routine — they are not a schedule, and the app never starts or reminds about one. You can't set or change a routine's weekdays yet — the user does that on the routine's screen in the app. To discuss how the user is actually progressing on a routine's exercises, use the metric tools (get_variation_trend, get_noted_sessions) over their LOGGED history, which is separate from the routine.")
    }
}
