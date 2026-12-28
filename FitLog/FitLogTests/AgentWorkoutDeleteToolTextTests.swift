import XCTest
import SwiftData
@testable import FitLog

/// Feature "coach-cards-whole-request", slice 5 — the delete tools' text (P32), read from `WriteToolExecutor.schemas`.
///
/// STRING-LEVEL ONLY — NOT proof of model behaviour. These pin that decisions 26 and 27's words are present. Whether
/// Coach really asks which workout is meant, or calls one tool per workout, is MODEL behaviour: its only proof is the
/// device run.
@MainActor
final class AgentWorkoutDeleteToolTextTests: XCTestCase {

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }
    private func schema(_ name: String) throws -> LLMToolSchema {
        let schemas = WriteToolExecutor(context: try makeContext(), sink: WriteProposalSink(),
                                        displayUnitProvider: FixedDisplayUnitProvider("kg")).schemas
        return try XCTUnwrap(schemas.first { $0.name == name }, "\(name) schema present")
    }
    private func parameters(_ name: String) throws -> [String: Any] {
        let json = try schema(name).parametersJSON
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
                             "\(name)'s parameters are a JSON object — got \(json)")
    }

    /// P32a — `delete_set`'s description holds decision 26's new sentence, still holds "the only set of an exercise
    /// variation cannot be deleted here", and no longer "names History". PLANT: the old sentence kept → RED.
    func testDeleteSetDescription_namesDeleteWorkoutExercise_notHistory() throws {
        let text = try schema("delete_set").description
        XCTAssertTrue(text.contains("In a FINISHED workout the only set of an exercise variation cannot be deleted here; "
                                    + "use delete_workout_exercise for it, which shows the user a card for the whole exercise."))
        XCTAssertTrue(text.contains("the only set of an exercise variation cannot be deleted here"))
        XCTAssertFalse(text.contains("names History"))
    }

    /// P32b — `discard_session`'s description holds "A FINISHED workout is deleted with delete_workout, never with this
    /// tool." and no longer "cannot be discarded from chat". PLANT: a discard_session that still says a finished workout
    /// cannot be removed → RED.
    func testDiscardSessionDescription_namesDeleteWorkout_notCannotBeDiscarded() throws {
        let text = try schema("discard_session").description
        XCTAssertTrue(text.contains("A FINISHED workout is deleted with delete_workout, never with this tool."))
        XCTAssertFalse(text.contains("cannot be discarded from chat"))
    }

    /// P32c — `delete_workout`'s description holds its three sentences; its parameters are exactly `sessionId`, required
    /// exactly ["sessionId"]. PLANT: a sentence dropped, or a second parameter → RED.
    func testDeleteWorkoutDescription_threeSentences_sessionIdOnlyRequired() throws {
        let text = try schema("delete_workout").description
        for sentence in [
            "Prepare to DELETE ONE FINISHED workout — all its sets, its notes and its voice recordings — for good. This "
                + "does NOT delete — it shows the user ONE red confirmation card that names the workout and says it cannot "
                + "be undone, which they must tap to apply.",
            "Use it ONLY when the user asked to delete a past workout and it is clear which one: pass its session id from "
                + "get_training_summary or get_session_detail. When more than one workout could be meant, ASK which one "
                + "first. ONE workout per call; never call it for several workouts at once.",
            "The workout in progress is not deleted here: use discard_session.",
        ] {
            XCTAssertTrue(text.contains(sentence), "delete_workout holds: \(sentence)")
        }
        let params = try parameters("delete_workout")
        let properties = try XCTUnwrap(params["properties"] as? [String: Any])
        XCTAssertEqual(Set(properties.keys), ["sessionId"])
        XCTAssertEqual(params["required"] as? [String], ["sessionId"])
        XCTAssertEqual(params["additionalProperties"] as? Bool, false)
    }

    /// P32d — `delete_workout_exercise`'s description holds its three sentences; `sessionId` and `variationKey` are both
    /// required. PLANT: a missing required parameter → RED.
    func testDeleteWorkoutExerciseDescription_threeSentences_sessionIdAndVariationKeyRequired() throws {
        let text = try schema("delete_workout_exercise").description
        for sentence in [
            "Prepare to DELETE ONE EXERCISE from a FINISHED workout — every set of one exercise variation, with its note "
                + "and voice recording — for good. This does NOT delete — it shows the user ONE red confirmation card, "
                + "which they must tap to apply.",
            "Pass the workout's session id and the variationKey exactly as get_session_detail shows it for that workout. "
                + "Flat and incline bench are two variations: delete only the one the user named, and ASK when it is not "
                + "clear.",
            "When it is the workout's only exercise, the card deletes the whole workout and says so.",
        ] {
            XCTAssertTrue(text.contains(sentence), "delete_workout_exercise holds: \(sentence)")
        }
        let required = try XCTUnwrap(try parameters("delete_workout_exercise")["required"] as? [String])
        XCTAssertTrue(required.contains("sessionId"))
        XCTAssertTrue(required.contains("variationKey"))
    }
}
