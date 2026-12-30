import XCTest
import SwiftData
@testable import FitLog

/// P1 — THE CALCULATOR COMPUTES, and P2 — THE CALCULATOR CONVERTS AS THE APP DOES (feature
/// "coach-finds-things-and-talks", decisions 1 to 3; docs/features/agent-layer.md "Read tools", `calculate`).
///
/// Every check goes through the registry, `AgentToolRegistry.execute(name: "calculate", argumentsJSON:)`, and decodes
/// the JSON it returns. The calculator reads no store, so the in-memory context stays empty.
///
/// A percent taken the wrong way round, a difference taken b minus a, or a number returned for a division by zero
/// turns P1 RED; a conversion by the plain factor rounded to one decimal (132.3 for 60 kg) turns P2 RED at the 60 kg
/// check.
@MainActor
final class AgentCalculatorTests: XCTestCase {

    private let unknownOperationLine = "Unknown operation 'modulo'. Use add, subtract, multiply, divide, percent_of, "
        + "percent_change, sum, average or convert."
    private let unworkableLine = "That can't be worked out."

    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// The raw JSON text of one `calculate` call.
    private func raw(_ args: String) async throws -> String {
        let registry = AgentToolRegistry(context: try makeContext())
        return try await registry.execute(name: "calculate", argumentsJSON: args)
    }

    /// The decoded result of one `calculate` call.
    private func run(_ args: String) async throws -> [String: Any] {
        let text = try await raw(args)
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any], text)
    }

    private func result(_ out: [String: Any], file: StaticString = #filePath, line: UInt = #line) throws -> Double {
        try XCTUnwrap(out["result"] as? Double, "result of \(out)", file: file, line: line)
    }

    private func assertRefused(_ args: String, status: String, message: String,
                               file: StaticString = #filePath, line: UInt = #line) async throws {
        let out = try await run(args)
        XCTAssertEqual(out["status"] as? String, status, args, file: file, line: line)
        XCTAssertEqual(out["message"] as? String, message, args, file: file, line: line)
        XCTAssertNil(out["result"], "a refusal carries no result: \(args)", file: file, line: line)
    }

    // MARK: - P1: the calculator computes

    func testPercentOf_85of265_is225_3() async throws {
        let out = try await run(#"{"operation":"percent_of","percent":85,"value":265}"#)
        XCTAssertEqual(out["status"] as? String, "data")
        XCTAssertEqual(out["operation"] as? String, "percent_of")
        XCTAssertEqual(out["percent"] as? Double, 85)
        XCTAssertEqual(out["value"] as? Double, 265)
        XCTAssertEqual(try result(out), 225.3, "85% of 265, never 265% of 85 or 85 ÷ 265")
        XCTAssertEqual(Set(out.keys), ["status", "operation", "percent", "value", "result"])
    }

    func testMultiply_2and265_is530() async throws {
        let out = try await run(#"{"operation":"multiply","a":2,"b":265}"#)
        XCTAssertEqual(out["status"] as? String, "data")
        XCTAssertEqual(out["a"] as? Double, 2)
        XCTAssertEqual(out["b"] as? Double, 265)
        XCTAssertEqual(try result(out), 530)
    }

    func testSubtract_isAMinusB_265minus225_is40() async throws {
        let out = try await run(#"{"operation":"subtract","a":265,"b":225}"#)
        XCTAssertEqual(out["status"] as? String, "data")
        XCTAssertEqual(try result(out), 40, "a minus b, never b minus a (−40)")
    }

    func testPercentChange_200to230_is15() async throws {
        let out = try await run(#"{"operation":"percent_change","from":200,"to":230}"#)
        XCTAssertEqual(out["status"] as? String, "data")
        XCTAssertEqual(out["from"] as? Double, 200)
        XCTAssertEqual(out["to"] as? Double, 230)
        XCTAssertEqual(try result(out), 15)
    }

    func testAverage_3_4_4_is3_7() async throws {
        let out = try await run(#"{"operation":"average","values":[3,4,4]}"#)
        XCTAssertEqual(out["status"] as? String, "data")
        XCTAssertEqual(out["values"] as? [Double], [3, 4, 4])
        XCTAssertEqual(try result(out), 3.7)
    }

    func testAddSumDivide() async throws {
        let add = try await run(#"{"operation":"add","a":2.5,"b":4}"#)
        XCTAssertEqual(try result(add), 6.5)
        let sum = try await run(#"{"operation":"sum","values":[1,2,3.5]}"#)
        XCTAssertEqual(try result(sum), 6.5)
        let divide = try await run(#"{"operation":"divide","a":10,"b":4}"#)
        XCTAssertEqual(try result(divide), 2.5, "a divided by b, never b divided by a")
    }

    func testRounding_halfAwayFromZero_neverMinusZero() async throws {
        let args = #"{"operation":"subtract","a":0.01,"b":0.02}"#
        let text = try await raw(args)
        let out = try await run(args)
        XCTAssertEqual(try result(out), 0)
        XCTAssertEqual(try result(out).sign, .plus, "never minus zero")
        XCTAssertFalse(text.contains("-0"), "the encoded result holds no minus zero: \(text)")

        let up = try await run(#"{"operation":"add","a":0.25,"b":0}"#)
        XCTAssertEqual(try result(up), 0.3, "half away from zero, upward")
        let down = try await run(#"{"operation":"subtract","a":0,"b":0.25}"#)
        XCTAssertEqual(try result(down), -0.3, "half away from zero, downward")
    }

    func testUnworkable_isUnavailable_exactLine() async throws {
        for args in [#"{"operation":"divide","a":10,"b":0}"#,
                     #"{"operation":"percent_change","from":0,"to":5}"#,
                     #"{"operation":"sum","values":[]}"#,
                     #"{"operation":"average","values":[]}"#] {
            try await assertRefused(args, status: "unavailable", message: unworkableLine)
        }
    }

    func testUnknownOperation_isError_exactLine() async throws {
        try await assertRefused(#"{"operation":"modulo","a":7,"b":2}"#, status: "error", message: unknownOperationLine)
    }

    func testMissingOrNonNumberInput_isError() async throws {
        try await assertRefused(#"{"operation":"multiply","a":2}"#, status: "error", message: "b must be a number.")
        try await assertRefused(#"{"operation":"multiply","a":"2","b":3}"#, status: "error",
                                message: "a must be a number.")
        try await assertRefused(#"{"operation":"multiply","a":true,"b":3}"#, status: "error",
                                message: "a must be a number.")
        try await assertRefused(#"{"operation":"sum","values":["x"]}"#, status: "error",
                                message: "values must be a number.")
    }

    func testMoreThan50Values_isError_exactLine() async throws {
        let fifty = Array(repeating: "1", count: 50).joined(separator: ",")
        let fiftyOne = Array(repeating: "1", count: 51).joined(separator: ",")
        try await assertRefused(#"{"operation":"sum","values":[\#(fiftyOne)]}"#, status: "error",
                                message: "values holds at most 50 numbers.")
        let out = try await run(#"{"operation":"sum","values":[\#(fifty)]}"#)
        XCTAssertEqual(out["status"] as? String, "data")
        XCTAssertEqual(try result(out), 50)
    }

    func testSchema_nameDescriptionParameters() throws {
        let schemas = AgentToolRegistry.schemas
        XCTAssertGreaterThan(schemas.count, 11, "the registry has at least twelve read tools")
        guard schemas.count > 11 else { return }
        let schema = schemas[11]
        XCTAssertEqual(schema.name, "calculate", "the twelfth read tool, right before find_workouts")
        XCTAssertEqual(schema.description, "Do arithmetic in the app. Use this for ANY sum the user asks for that no other tool already answers: a percentage of a figure, a multiple, a difference, a total, an average, a conversion between kg and lbs. Pass the numbers exactly as a tool or the user gave them. The result is computed by the app: repeat it as given and say which figures went into it (\"85% of 265 lbs is 225.3 lbs\"). NEVER use it to build a figure the app refuses to give: an estimated one-rep max for a bodyweight exercise, or the one-rep maxes of different variations added or averaged.")
        let parameters = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(schema.parametersJSON.utf8)) as? [String: Any], "parameters")
        let properties = try XCTUnwrap(parameters["properties"] as? [String: Any], "properties")
        XCTAssertEqual(Set(properties.keys),
                       ["operation", "a", "b", "percent", "value", "from", "to", "values", "fromUnit", "toUnit"])
        XCTAssertEqual(parameters["required"] as? [String], ["operation"])
        XCTAssertEqual(parameters["additionalProperties"] as? Bool, false)
        let operation = try XCTUnwrap(properties["operation"] as? [String: Any], "operation")
        XCTAssertEqual(operation["enum"] as? [String],
                       ["add", "subtract", "multiply", "divide", "percent_of", "percent_change", "sum", "average",
                        "convert"])
    }

    // MARK: - P2: the calculator converts as the app does

    func testConvert_kgToLbs_100and60_equalTheAppsConversion() async throws {
        let hundred = try await run(#"{"operation":"convert","value":100,"fromUnit":"kg","toUnit":"lbs"}"#)
        XCTAssertEqual(hundred["status"] as? String, "data")
        XCTAssertEqual(try result(hundred), 220.5)
        XCTAssertEqual(try result(hundred), UnitConversion.toDisplay(100, unit: "lbs"))
        XCTAssertEqual(hundred["unit"] as? String, "lbs")
        XCTAssertEqual(hundred["value"] as? Double, 100)
        XCTAssertEqual(hundred["fromUnit"] as? String, "kg")
        XCTAssertEqual(hundred["toUnit"] as? String, "lbs")

        let sixty = try await run(#"{"operation":"convert","value":60,"fromUnit":"kg","toUnit":"lbs"}"#)
        XCTAssertEqual(try result(sixty), 132.5, "the app's half-pound step, never the plain factor's 132.3")
        XCTAssertEqual(try result(sixty), UnitConversion.toDisplay(60, unit: "lbs"))
        XCTAssertEqual(sixty["unit"] as? String, "lbs")
    }

    func testConvert_lbsToKg_225_is102() async throws {
        let out = try await run(#"{"operation":"convert","value":225,"fromUnit":"lbs","toUnit":"kg"}"#)
        XCTAssertEqual(out["status"] as? String, "data")
        XCTAssertEqual(try result(out), 102)
        XCTAssertEqual(out["unit"] as? String, "kg")
    }

    func testConvert_sameUnit_returnsValue() async throws {
        let out = try await run(#"{"operation":"convert","value":80.3,"fromUnit":"kg","toUnit":"kg"}"#)
        XCTAssertEqual(try result(out), 80.3, "the value itself, not the quarter-kilogram step")
        XCTAssertEqual(out["unit"] as? String, "kg")
    }

    func testConvert_otherUnit_isError() async throws {
        try await assertRefused(#"{"operation":"convert","value":100,"fromUnit":"kg","toUnit":"stone"}"#,
                                status: "error", message: "toUnit must be kg or lbs.")
        try await assertRefused(#"{"operation":"convert","value":100,"fromUnit":"lb","toUnit":"kg"}"#,
                                status: "error", message: "fromUnit must be kg or lbs.")
    }
}
