import XCTest
import SwiftData
@testable import FitLog

/// The set tools' descriptions name BOTH id sources (feature "coach-edit-finished-workout", slice 3, P9): the
/// ACTIVE WORKOUT SESSION context for the workout in progress, and get_session_detail's `setRefs` for a FINISHED
/// workout — in the description and in the `setId` parameter's description. String-level only: a tool description
/// is model-facing, and the model's behaviour is proven on device.
@MainActor
final class AgentPastWorkoutDescriptionsTests: XCTestCase {

    private func schema(_ name: String) throws -> LLMToolSchema {
        let models = Schema(fitLogModels)
        let config = ModelConfiguration(schema: models, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let ctx = ModelContext(try ModelContainer(for: models, configurations: [config]))
        let exec = WriteToolExecutor(context: ctx, sink: WriteProposalSink())
        return try XCTUnwrap(exec.schemas.first { $0.name == name }, "\(name) schema present")
    }

    private func setIdDescription(_ tool: LLMToolSchema) throws -> String {
        let json = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(tool.parametersJSON.utf8)) as? [String: Any], tool.name)
        let properties = try XCTUnwrap(json["properties"] as? [String: Any], tool.name)
        let setId = try XCTUnwrap(properties["setId"] as? [String: Any], tool.name)
        return try XCTUnwrap(setId["description"] as? String, tool.name)
    }

    /// PLANT: put back "the `id:` shown … in the ACTIVE WORKOUT SESSION context" as the only id source in any of the
    /// three descriptions or `setId` descriptions → RED.
    func testSetTools_descriptionAndSetId_nameBothIdSources() throws {
        for name in ["change_set_rir", "edit_set", "delete_set"] {
            let tool = try schema(name)
            let setId = try setIdDescription(tool)
            for text in [tool.description, setId] {
                XCTAssertTrue(text.contains("ACTIVE WORKOUT SESSION context"), "\(name): \(text)")
                XCTAssertTrue(text.contains("get_session_detail's `setRefs`"), "\(name): \(text)")
            }
        }
    }

    /// PLANT: drop the only-set sentence from delete_set → RED.
    func testDeleteSet_description_namesTheOnlySetRefusal() throws {
        XCTAssertTrue(try schema("delete_set").description.contains(
            "the only set of an exercise variation cannot be deleted here"))
    }

    func testSessionDetail_description_namesSetRefs_andNeverShowAnId() throws {
        let description = try XCTUnwrap(
            AgentToolRegistry.schemas.first { $0.name == "get_session_detail" }?.description)
        XCTAssertTrue(description.contains("`setRefs`"), description)
        XCTAssertTrue(description.contains("Never show an id to the user."), description)
    }
}
