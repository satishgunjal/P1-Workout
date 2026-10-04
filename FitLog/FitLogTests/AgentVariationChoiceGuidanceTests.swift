import XCTest
import SwiftData
@testable import FitLog

/// Issue 1 steps 2–3 (2026-10-04) — the TOOL-LEVEL guidance that tells Coach each exercise's variation choices and to
/// ASK when one is unspecified (LOCKED design D3–D5 + the copy deference). All of it lives in tool descriptions/schemas
/// (AGENT GUIDANCE IS LAYERED) — nothing in the base prompt.
///
/// STRING-LEVEL ONLY — NOT plant-and-catch targets and NOT proof of model behaviour. These pin that the words are
/// present (and that no default is named). Whether Coach actually ASKS, and asks well (one question, each dimension
/// separately), is MODEL behaviour: its only proof is the device run.
@MainActor
final class AgentVariationChoiceGuidanceTests: XCTestCase {

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }
    private func writeSchema(_ name: String) throws -> LLMToolSchema {
        let exec = WriteToolExecutor(context: try makeContext(), sink: WriteProposalSink(),
                                     displayUnitProvider: FixedDisplayUnitProvider("kg"))
        return try XCTUnwrap(exec.schemas.first { $0.name == name }, "\(name) schema present")
    }

    /// D3 + D4 + the copy deference, in log_set's description.
    func testLogSet_description_askRule_sameVariationMidWorkout_defersToExactVariation() throws {
        let d = try writeSchema("log_set").description
        // D3 — the ask rule.
        XCTAssertTrue(d.contains("every dimension must be chosen"), d)
        XCTAssertTrue(d.contains("ASK before calling this tool"), d)
        XCTAssertTrue(d.contains("lists EACH dimension separately with its own options"), d)
        XCTAssertTrue(d.contains("Grip width: wide, standard or narrow? Grip direction: overhand, neutral or underhand?"), d)
        XCTAssertTrue(d.contains("never merge separate dimensions into one list"), d)
        XCTAssertTrue(d.contains("never pick an option yourself"), d)
        XCTAssertTrue(d.contains("Do not treat an ordinary word"), d)
        // D4 — same variation mid-workout, log_set only.
        XCTAssertTrue(d.contains("EXACTLY ONE variation in this workout"), d)
        XCTAssertTrue(d.contains("two or more variations in this workout, ask"), d)
        // Copy deference — D3/D4 apply ONLY when no exact variation was given (user or continuation note).
        XCTAssertTrue(d.contains("ONLY when no exact variation was given, by the user or by a CONTINUATION note"), d)
        XCTAssertTrue(d.contains("use it exactly as given and skip this paragraph"), d)
    }

    /// D5 — the variationKey format is explained on the parameter itself.
    func testLogSet_variationKeyParameter_explainsTheFormat() throws {
        let j = try writeSchema("log_set").parametersJSON
        XCTAssertTrue(j.contains("\"variationKey\":{\"type\":\"string\",\"description\":\"Format: exerciseId|dimension=option|…"), j)
        XCTAssertTrue(j.contains("Order and letter case do not matter"), j)
        XCTAssertTrue(j.contains("uses its bare id"), j)
        XCTAssertTrue(j.contains("can be used as is"), j)
        XCTAssertTrue(j.contains("\"required\":[\"sessionId\",\"exerciseId\",\"variationKey\",\"reps\"]"), "required unchanged")
    }

    /// D3 for add_entry — always ask (a routine has no workout context), and NO mid-workout reuse rule.
    func testAddEntry_description_askRule_alwaysAsk_noMidWorkoutRule() throws {
        let d = try writeSchema("add_entry").description
        XCTAssertTrue(d.contains("lists EACH dimension separately with its own options"), d)
        XCTAssertTrue(d.contains("never merge separate dimensions into one list"), d)
        XCTAssertTrue(d.contains("Do not treat an ordinary word"), d)
        XCTAssertTrue(d.contains("always ask"), d)
        XCTAssertFalse(d.contains("SAME VARIATION MID-WORKOUT"), "the mid-workout rule is log_set's only")
        XCTAssertTrue(d.contains("Every dimension must be chosen"), "the existing rule is kept")
    }

    /// D1 described, D2 respected: resolve_exercise's description names the dimensions and never mentions a default.
    func testResolveExercise_description_namesDimensions_noDefault() throws {
        let reg = AgentToolRegistry(context: try makeContext(), now: Date.init,
                                    displayUnitProvider: FixedDisplayUnitProvider("kg"))
        let d = try XCTUnwrap(reg.schemas.first { $0.name == "resolve_exercise" }).description
        XCTAssertTrue(d.contains("matchedVia, dimensions"), d)
        XCTAssertTrue(d.contains("`key`, display `label` and `options`"), d)
        XCTAssertFalse(d.lowercased().contains("default"), "no default is named — got \(d)")
    }
}
