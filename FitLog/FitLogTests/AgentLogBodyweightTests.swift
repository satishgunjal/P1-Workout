import XCTest
import SwiftData
@testable import FitLog

/// Deterministic proof for Family 3 Build 3b — the confirmable `log_bodyweight` agent tool. It appends a
/// weigh-in at NOW (never backdated, symmetry rule #6), accepts the value in the user's DISPLAY unit and STORES
/// kg (LOCKED, like every weight), and refuses an out-of-range value. NO API, NO network, in the normal suite.
///
/// The display→kg conversion is plant-and-catch-proven (see the build handback): the stored value must be the
/// CONVERTED kg, not the raw lb number the user spoke.
@MainActor
final class AgentLogBodyweightTests: XCTestCase {

    private func freshStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// Drive the real tool (propose) with a fixed display unit; return the recorded proposal.
    private func propose(weight: Any, unit: String, in ctx: ModelContext) async throws -> WriteProposal? {
        let sink = WriteProposalSink()
        let tool = WriteToolExecutor(context: ctx, sink: sink,
                                     displayUnitProvider: FixedDisplayUnitProvider(unit))
        _ = try await tool.execute(name: "log_bodyweight", argumentsJSON: Self.json(["weight": weight]))
        return sink.proposals.first
    }

    private static func json(_ o: [String: Any]) -> String {
        String(data: try! JSONSerialization.data(withJSONObject: o), encoding: .utf8)!
    }

    private func allEntries(in ctx: ModelContext) -> [BodyweightEntry] {
        (try? ctx.fetch(FetchDescriptor<BodyweightEntry>())) ?? []
    }

    // MARK: - Valid kg log inserts one entry at now

    func testValidKg_insertsOneEntryAtNow() async throws {
        let ctx = try freshStore()
        let exec = WriteCommandExecutor(context: ctx)
        let before = Date()

        let proposal = try await propose(weight: 72.5, unit: "kg", in: ctx)
        guard case .logBodyweight(let args)? = proposal?.payload else { return XCTFail("no logBodyweight proposal") }
        XCTAssertEqual(args.weightKg, 72.5, accuracy: 0.0001, "kg input stored as-is")

        let entry = try ConfirmedAgentWrite.confirmLogBodyweight(args, context: ctx, executor: exec)

        XCTAssertEqual(allEntries(in: ctx).count, 1, "exactly one weigh-in inserted")
        XCTAssertEqual(entry.weightKg, 72.5, accuracy: 0.0001)
        XCTAssertGreaterThanOrEqual(entry.loggedAt, before, "logged at now, not backdated")
        XCTAssertLessThanOrEqual(entry.loggedAt.timeIntervalSinceNow, 1.0)
    }

    // MARK: - lb input converts and stores the correct kg (the conversion invariant — plant-and-catch target)

    func testLbInput_convertsAndStoresKg() async throws {
        let ctx = try freshStore()
        let exec = WriteCommandExecutor(context: ctx)
        let expectedKg = UnitConversion.fromDisplay(185, unit: "lbs")   // ≈ 83.914 kg

        let proposal = try await propose(weight: 185, unit: "lbs", in: ctx)
        guard case .logBodyweight(let args)? = proposal?.payload else { return XCTFail("no logBodyweight proposal") }

        // Plant-and-catch RED line: under a regression that stores the raw display number without converting,
        // args.weightKg would be 185, not ~83.9 — this fails.
        XCTAssertEqual(args.weightKg, expectedKg, accuracy: 0.001, "lb input must be converted to kg, not stored raw")
        XCTAssertNotEqual(args.weightKg, 185, accuracy: 0.001, "the raw lb number must NOT be stored as kg")

        let entry = try ConfirmedAgentWrite.confirmLogBodyweight(args, context: ctx, executor: exec)
        XCTAssertEqual(entry.weightKg, expectedKg, accuracy: 0.001)
    }

    // MARK: - Soft caution (2026-09-13): magnitude is not gated; the card cautions but still logs

    /// In-range (84 kg ∈ [20, 120]): the card carries NO caution line, and it logs normally.
    func testInRange_noCaution_logs() async throws {
        let ctx = try freshStore()
        let exec = WriteCommandExecutor(context: ctx)

        let proposal = try await propose(weight: 84, unit: "kg", in: ctx)
        XCTAssertEqual(proposal?.state, .pending, "in-range is a normal confirm card, not rejected")
        let summary = try XCTUnwrap(proposal?.summary)
        XCTAssertFalse(summary.contains("unusually"), "no caution line inside [20, 120] kg")

        guard case .logBodyweight(let args)? = proposal?.payload else { return XCTFail("no proposal") }
        _ = try ConfirmedAgentWrite.confirmLogBodyweight(args, context: ctx, executor: exec)
        XCTAssertEqual(allEntries(in: ctx).count, 1)
    }

    /// Unusually LOW (15 kg < 20): the card shows the LOW caution and STILL logs on confirm.
    func testLow_showsCaution_stillLogs() async throws {
        let ctx = try freshStore()
        let exec = WriteCommandExecutor(context: ctx)

        let proposal = try await propose(weight: 15, unit: "kg", in: ctx)
        XCTAssertEqual(proposal?.state, .pending, "a low value is confirmable, not rejected")
        XCTAssertTrue(try XCTUnwrap(proposal?.summary).contains("unusually low"), "LOW caution present")

        guard case .logBodyweight(let args)? = proposal?.payload else { return XCTFail("no proposal") }
        let entry = try ConfirmedAgentWrite.confirmLogBodyweight(args, context: ctx, executor: exec)
        XCTAssertEqual(entry.weightKg, 15, accuracy: 0.0001, "the low value logs unchanged")
        XCTAssertEqual(allEntries(in: ctx).count, 1)
    }

    /// Unusually HIGH — the on-device 900 lb (~408 kg) case: it MUST now LOG WITH A WARNING, not reject.
    /// PLANT-AND-CATCH target: the caution-present assertion. Drop/invert the caution and this goes RED.
    func testHigh_showsCaution_stillLogs_theOnDeviceCase() async throws {
        let ctx = try freshStore()
        let exec = WriteCommandExecutor(context: ctx)

        let proposal = try await propose(weight: 900, unit: "lbs", in: ctx)   // ≈ 408 kg
        XCTAssertEqual(proposal?.state, .pending, "the 900 lb case logs with a warning — it is NOT rejected")
        XCTAssertTrue(try XCTUnwrap(proposal?.summary).contains("unusually high"),
                      "HIGH caution present — this is the exact on-device miss that must not silently vanish")

        guard case .logBodyweight(let args)? = proposal?.payload else { return XCTFail("no proposal") }
        _ = try ConfirmedAgentWrite.confirmLogBodyweight(args, context: ctx, executor: exec)
        XCTAssertEqual(allEntries(in: ctx).count, 1, "it logs on confirm — caution is informational, not a gate")
    }

    /// The caution + value render in the user's display unit (an lb input shows the lb number, still cautioned).
    func testHighCaution_respectsDisplayUnit() async throws {
        let ctx = try freshStore()
        let proposal = try await propose(weight: 900, unit: "lbs", in: ctx)
        let summary = try XCTUnwrap(proposal?.summary)
        XCTAssertTrue(summary.contains("900 lbs"), "the value renders in the user's display unit")
        XCTAssertTrue(summary.contains("unusually high"), "with the caution")
    }

    // MARK: - Invalid value (≤ 0 / non-finite) → the ONLY hard reject, no insert

    func testInvalidValue_rejected_noInsert() async throws {
        let ctx = try freshStore()

        let zero = try await propose(weight: 0, unit: "kg", in: ctx)
        if case .rejected(let m)? = zero?.state {
            XCTAssertEqual(m, ConfirmedAgentWrite.bodyweightInvalidMessage)
        } else { XCTFail("zero weight should be rejected — it is not a weight") }

        let negative = try await propose(weight: -5, unit: "kg", in: ctx)
        if case .rejected? = negative?.state {} else { XCTFail("negative weight should be rejected") }

        XCTAssertTrue(allEntries(in: ctx).isEmpty, "a rejected proposal inserts nothing")
    }

    // MARK: - Token gate: .agent + confirmable without a token THROWS

    func testTokenGate_agentLogBodyweight_throwsWithoutToken() throws {
        let ctx = try freshStore()
        let exec = WriteCommandExecutor(context: ctx)
        let entry = BodyweightEntry(weightKg: 70, loggedAt: Date())

        XCTAssertThrowsError(try exec.logBodyweight(entry, origin: .agent),
                             "logBodyweight on .agent without a token must throw the gate error")
        XCTAssertTrue(allEntries(in: ctx).isEmpty, "the blocked agent write inserts nothing")
    }
}
