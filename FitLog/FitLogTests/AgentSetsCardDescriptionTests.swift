import XCTest
import SwiftData
@testable import FitLog

/// Feature "coach-cards-whole-request", slice 4 — the sets tools' text (P24), read from `WriteToolExecutor.schemas`.
///
/// STRING-LEVEL ONLY — NOT proof of model behaviour. These pin that decision 21's words are present and that log_set's
/// description is otherwise unchanged. Whether Coach really sends every set in one `log_sets` call is MODEL behaviour:
/// its only proof is the device run.
@MainActor
final class AgentSetsCardDescriptionTests: XCTestCase {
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

    /// `log_set`'s description as it stood before this slice, copied verbatim from `WriteToolExecutor.swift`.
    private let oldLogSetDescription = "Prepare to log ONE set to the user's ACTIVE workout session — or, ONLY when the user asked to add a set to a PAST workout they named, to that FINISHED workout: pass that workout's session id (from get_training_summary or get_session_detail) and a variationKey exactly as get_session_detail shows it for that workout; a set can be added only to an exercise variation already in that workout, and the card names the workout's date. NEVER pick a finished workout because no workout is active: with no active workout and no past workout named, offer start_session. This does NOT write — it shows the user a confirmation card they must tap to apply. Pass the session's id, the exercise id (resolve a spoken name with resolve_exercise first — its match lists the exercise's variation dimensions and their options), the variationKey (format: see the variationKey parameter), reps, and the load in the user's own unit is NOT accepted here — pass loadKg (kilograms, the app's internal unit; positive added load, 0 for bodyweight). CHOOSING THE VARIATION — this applies ONLY when the user gave no exact variation: every dimension must be chosen. If the user did not say which option they want for a dimension, ASK before calling this tool — in ONE question that lists EACH dimension separately with its own options (e.g. \"Grip width: wide, standard or narrow? Grip direction: overhand, neutral or underhand?\"); never merge separate dimensions into one list, and never pick an option yourself — the order the options are listed in is not a preference. Do not treat an ordinary word (\"standard\", \"regular\", \"normal\") as a dimension choice unless the user clearly meant that dimension. SAME VARIATION MID-WORKOUT: if the ACTIVE WORKOUT SESSION context shows this exercise logged in EXACTLY ONE variation in this workout and the user named none, use that variation's [variationKey] as is — the confirmation card shows it before anything is saved; if the exercise is logged in two or more variations in this workout, ask. Do not compute orderIndex or load mode; the app does that on confirm."

    private let decision21Sentence =
        "To log TWO OR MORE sets in the workout in progress use log_sets (ONE card for all of them), never several log_set calls."

    /// The load words of the old description, and what replaced them (the load as the user said it, `load` + `loadUnit`).
    private let oldLoadWords = "and the load in the user's own unit is NOT accepted here — pass loadKg (kilograms, the app's internal unit; positive added load, 0 for bodyweight)."
    private let newLoadWords = "and the load exactly as the user said it — pass load (the number; positive added load, 0 for bodyweight) and, ONLY when the user named a unit, loadUnit (kg or lbs); with no loadUnit the app reads the number in the user's own unit. NEVER convert a load yourself."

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

    /// P24a — `log_set`'s description EQUALS its old text with the load words replaced (the load as the user said it), a
    /// single space and decision 21's sentence: it keeps every other sentence it had and ends by naming log_sets.
    /// PLANT: a `log_set` description that no longer names `log_sets` → RED.
    func testLogSet_description_isTheOldTextPlusDecision21Sentence() throws {
        XCTAssertTrue(oldLogSetDescription.contains(oldLoadWords), "the old text holds the replaced load words")
        let expected = oldLogSetDescription.replacingOccurrences(of: oldLoadWords, with: newLoadWords)
        XCTAssertEqual(try schema("log_set").description, expected + " " + decision21Sentence)
    }

    /// P24b — `log_sets`' description holds its three sentences, word for word.
    func testLogSets_description_holdsItsThreeSentences() throws {
        let d = try schema("log_sets").description
        XCTAssertTrue(d.contains("Prepare to log SEVERAL sets to the user's ACTIVE workout session in ONE card. This does NOT write — it shows the user ONE confirmation card that lists every set, which they must tap to apply; one tap saves all of them or none."), d)
        XCTAssertTrue(d.contains("Use it whenever the user asks for two or more sets — of one exercise or of several. Pass `sets` in the order they were done. Each set takes the same fields as log_set, and log_set's rules for the variation apply to every set: ask when a dimension was not given, and reuse an exercise's only variation in this workout."), d)
        XCTAssertTrue(d.contains("Only for the workout in progress: a set for a FINISHED workout goes through log_set, one at a time."), d)
    }

    /// P24c — `log_sets`' parameters: `sessionId` and `sets`, both required; `sets` an array whose items hold
    /// exerciseId, variationKey, reps, rir, setKind, load and loadUnit and no loadKg, with exactly exerciseId,
    /// variationKey and reps required.
    func testLogSets_parameters_sessionIdAndSetsRequired_setFields() throws {
        let p = try parameters("log_sets")
        XCTAssertEqual(p["required"] as? [String], ["sessionId", "sets"])
        let properties = try XCTUnwrap(p["properties"] as? [String: Any], "properties")
        XCTAssertNotNil(properties["sessionId"], "a `sessionId` parameter")
        let sets = try XCTUnwrap(properties["sets"] as? [String: Any], "a `sets` parameter")
        XCTAssertEqual(sets["type"] as? String, "array")
        let items = try XCTUnwrap(sets["items"] as? [String: Any], "sets' items")
        let itemProperties = try XCTUnwrap(items["properties"] as? [String: Any], "a set's properties")
        for field in ["exerciseId", "variationKey", "reps", "rir", "setKind", "load", "loadUnit"] {
            XCTAssertNotNil(itemProperties[field], "a set holds \(field)")
        }
        XCTAssertNil(itemProperties["loadKg"], "a set holds no loadKg")
        XCTAssertEqual(Set(try XCTUnwrap(items["required"] as? [String], "a set's required fields")),
                       ["exerciseId", "variationKey", "reps"])
    }
}
