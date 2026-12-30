import XCTest
import SwiftData
@testable import FitLog

/// Architecture-review cleanup (2026-09-29, coach-scope-12): each rule in its correct LAYER —
/// (A) universal → base prompt, (B) tool-level → tool description/schema, (C) task-specific → task-scoped signal.
/// These are STRING-LEVEL assertions on the artifacts being moved (prompt text, tool schemas, the date anchor,
/// the prompt version). The signal-content half (a continuation turn still carries the multi-step rule, copy and
/// non-copy) lives in AgentCopyContinuationTests, which has the copy harness.
@MainActor
final class AgentLayeringTests: XCTestCase {

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }
    private func writeSchemaJSON(_ name: String) throws -> String {
        let exec = WriteToolExecutor(context: try makeContext(), sink: WriteProposalSink())
        let s = try XCTUnwrap(exec.schemas.first { $0.name == name }, "\(name) schema present")
        return s.parametersJSON
    }
    private func writeDesc(_ name: String) throws -> String {
        let exec = WriteToolExecutor(context: try makeContext(), sink: WriteProposalSink())
        return try XCTUnwrap(exec.schemas.first { $0.name == name }, "\(name) schema present").description
    }

    // MARK: - Change 1 — continuation rule OUT of the base prompt (string-level)

    /// PLANT: re-add the "When a request needs several changes, work through it ONE step at a time … CONTINUATION
    /// note …" paragraph to CoachSystemPrompt.text → RED.
    func testBasePrompt_hasNoContinuationRule() {
        let p = CoachSystemPrompt.text
        XCTAssertFalse(p.contains("CONTINUATION note"), "the continuation-note rule is not in the always-on prompt")
        XCTAssertFalse(p.contains("work through it ONE step at a time"), "…nor its opening clause")
    }

    // MARK: - Change 2 — set-id-source clause OUT of the base prompt, kept in the tools + ambient block

    /// PLANT: re-add "take that set's id straight from the block" to the base prompt → RED.
    func testBasePrompt_hasNoSetIdSourceClause() {
        XCTAssertFalse(CoachSystemPrompt.text.contains("take that set's id straight from the block"),
                       "the tool-level set-id-source how-to is not restated in the always-on prompt")
        // The ambient-block-as-valid-source framing is KEPT (it is the retrieve-first exception).
        XCTAssertTrue(CoachSystemPrompt.text.contains("valid, current source for this workout's ids and state"),
                      "the base prompt still names the ambient block as a valid source")
    }

    /// The set-id-source guidance still lives where it belongs — the set-write tool descriptions.
    func testSetTools_stillCarrySetIdSource() throws {
        for tool in ["change_set_rir", "edit_set", "delete_set"] {
            XCTAssertTrue(try writeDesc(tool).contains("ACTIVE WORKOUT SESSION context"),
                          "\(tool) still tells the model where the set id comes from")
        }
    }

    // MARK: - Change 3 — edit_set optional args carry omit-guidance

    /// PLANT: drop any of the three omit-guidance descriptions on edit_set → RED.
    func testEditSet_optionalArgs_carryOmitGuidance() throws {
        let j = try writeSchemaJSON("edit_set")
        XCTAssertTrue(j.contains("Omit to leave reps unchanged"), "reps says omit=unchanged — got \(j)")
        XCTAssertTrue(j.contains("Omit to leave it unchanged"), "setKind says omit=unchanged")
        XCTAssertTrue(j.contains("Omit to leave the load unchanged"), "loadKg says omit=unchanged")
    }

    // MARK: - Change 4 — date anchor is date-only; the rule moved to the base prompt

    /// PLANT: put the relative-day rule back into dateAnchorMessage → RED.
    func testDateAnchor_isDateOnly() {
        let anchor = AgentLoop.dateAnchorMessage(now: Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertNotNil(anchor.range(of: #"^Today is \d{4}-\d{2}-\d{2} \([A-Za-z]+\)\.$"#, options: .regularExpression),
                        "the anchor is ONLY the date line — got \(anchor)")
        XCTAssertFalse(anchor.contains("Resolve any relative day"), "the rule is not in the anchor anymore")
    }

    /// PLANT: remove the relative-day rule from the base prompt, or bring back "Resolve any relative day" → RED.
    /// Since coach-scope-17 (decision 22) the rule hands a named day to find_workouts instead of resolving it.
    func testBasePrompt_carriesRelativeDayRule() {
        let p = CoachSystemPrompt.text
        XCTAssertTrue(p.contains("pass their words to find_workouts and let the app resolve the day"),
                      "the relative-day rule lives in the base prompt: a named day goes to find_workouts")
        XCTAssertTrue(p.contains("Do not resolve a relative day yourself."), "…and Coach never resolves one itself")
        XCTAssertTrue(p.contains("do not guess the current date"), "…including the do-not-guess guard")
        // It must reference the separate per-turn date message so it works with the date in its own message.
        XCTAssertTrue(p.contains("beginning \"Today is\""), "the rule points at the separate 'Today is' message")
        XCTAssertFalse(p.contains("Resolve any relative day"), "the old resolve-it-yourself rule is gone")
    }

    // MARK: - Prompt version bump

    func testPromptVersion_isCoachScope17() {
        XCTAssertEqual(CoachSystemPrompt.version, "coach-scope-17")
    }
}
