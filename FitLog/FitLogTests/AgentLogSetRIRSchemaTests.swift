import XCTest
import SwiftData
@testable import FitLog

/// log_set's rir schema fix (2026-09-27). The model sent `rir: 0` for a source set with NO RIR recorded because
/// log_set's rir was a BARE non-nullable integer whose description gave no omit-guidance — unlike its own sibling
/// `loadKg` ("Omit or 0 for bodyweight", handled correctly) and `change_set_rir`'s `["integer","null"]` rir ("null
/// clears it", handled correctly). rir is now `["integer","null"]` with explicit omit-guidance, so the model has a
/// schema-valid way to say "no RIR".
///
/// TWO layers:
/// • SCHEMA-STRING assertion — the log_set schema declares rir nullable + carries the omit-guidance. Meaningful here
///   because the SCHEMA is the artifact being fixed (it does NOT prove model behaviour).
/// • CODE-LEVEL parse (PLANT-AND-CATCH targets) — absent → nil, explicit null → nil, explicit 0 → 0, real → value.
@MainActor
final class AgentLogSetRIRSchemaTests: XCTestCase {

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// The rir field of the emitted log_set proposal for a given rir JSON fragment (or absence).
    private func parsedRIR(_ rirFragment: String, in ctx: ModelContext, sid: String,
                           setKind: String = "warmup") async throws -> Int? {
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))
        let json = "{\"sessionId\":\"\(sid)\",\"exerciseId\":\"dip\",\"variationKey\":\"dip\",\"reps\":7,\"setKind\":\"\(setKind)\"\(rirFragment)}"
        _ = try await exec.execute(name: "log_set", argumentsJSON: json)
        let p = try XCTUnwrap(sink.proposals.first, "log_set recorded a proposal")
        guard case .logSet(let args) = p.payload else { XCTFail("expected a log_set payload"); return nil }
        return args.rir
    }

    // MARK: - SCHEMA-STRING assertion (the artifact being fixed)

    /// The log_set schema declares rir as nullable AND its description carries the omit-guidance (omit/null = no RIR,
    /// 0 = to failure). PLANT: revert rir to `{"type":"integer","description":"Optional reps-in-reserve."}` → RED.
    func testLogSetSchema_rirNullable_withOmitGuidance() throws {
        let ctx = try makeContext()
        let exec = WriteToolExecutor(context: ctx, sink: WriteProposalSink(),
                                     displayUnitProvider: FixedDisplayUnitProvider("kg"))
        let logSet = try XCTUnwrap(exec.schemas.first { $0.name == "log_set" }, "log_set schema present")
        let json = logSet.parametersJSON
        XCTAssertTrue(json.contains("\"rir\":{\"type\":[\"integer\",\"null\"]"),
                      "rir is declared nullable (integer|null), like change_set_rir — got \(json)")
        XCTAssertFalse(json.contains("\"rir\":{\"type\":\"integer\","),
                      "rir is no longer a bare non-nullable integer")
        // Omit-guidance in the description: names omit/null = none, and 0 = to failure.
        XCTAssertTrue(json.contains("Omit or send null when no RIR was recorded"),
                      "description tells the model to omit/null when there is no RIR — got \(json)")
        XCTAssertTrue(json.contains("do NOT send 0 for a set with no RIR"),
                      "description warns 0 ≠ none — got \(json)")
        // rir must remain OPTIONAL (absent from required) — nullable is not the same as required.
        XCTAssertTrue(json.contains("\"required\":[\"sessionId\",\"exerciseId\",\"variationKey\",\"reps\"]"),
                      "rir stays out of the required array — got \(json)")
    }

    // MARK: - CODE-LEVEL parse (PLANT-AND-CATCH targets)

    /// PLANT: change the parse to `(args["rir"] as? Int) ?? 0` → the absent and null cases go RED (they become 0).
    func testLogSetParse_absentRIR_isNil() async throws {
        let ctx = try makeContext()
        let s = WorkoutSession(dayKey: "2026-09-27", status: "active"); ctx.insert(s); try ctx.save()
        let rir = try await parsedRIR("", in: ctx, sid: s.id.uuidString)   // no rir key at all
        XCTAssertNil(rir, "an absent rir key parses to nil (no RIR recorded)")
    }

    func testLogSetParse_explicitNull_isNil() async throws {
        let ctx = try makeContext()
        let s = WorkoutSession(dayKey: "2026-09-27", status: "active"); ctx.insert(s); try ctx.save()
        let rir = try await parsedRIR(",\"rir\":null", in: ctx, sid: s.id.uuidString)
        XCTAssertNil(rir, "an explicit JSON null parses to nil (the nullable type's 'no value' token)")
    }

    func testLogSetParse_explicitZero_isZero() async throws {
        let ctx = try makeContext()
        let s = WorkoutSession(dayKey: "2026-09-27", status: "active"); ctx.insert(s); try ctx.save()
        let rir = try await parsedRIR(",\"rir\":0", in: ctx, sid: s.id.uuidString, setKind: "working")
        XCTAssertEqual(rir, 0, "an explicit 0 parses to 0 (taken to failure — distinct from none)")
    }

    /// Regression: a real rir still parses to that value — the nullable type did not break normal RIR.
    func testLogSetParse_realRIR_isPreserved() async throws {
        let ctx = try makeContext()
        let s = WorkoutSession(dayKey: "2026-09-27", status: "active"); ctx.insert(s); try ctx.save()
        let rir = try await parsedRIR(",\"rir\":2", in: ctx, sid: s.id.uuidString, setKind: "working")
        XCTAssertEqual(rir, 2, "a real rir is preserved")
    }
}
