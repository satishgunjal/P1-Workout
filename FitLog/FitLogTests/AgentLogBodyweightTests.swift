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

    // MARK: - Invalid value → rejected, no insert

    func testInvalidValue_rejected_noInsert() async throws {
        let ctx = try freshStore()

        // Non-positive.
        let zero = try await propose(weight: 0, unit: "kg", in: ctx)
        if case .rejected(let m)? = zero?.state {
            XCTAssertEqual(m, ConfirmedAgentWrite.bodyweightOutOfRangeMessage)
        } else { XCTFail("zero weight should be rejected") }

        // Absurd (8000 lb → ~3629 kg, over the 500 kg ceiling).
        let absurd = try await propose(weight: 8000, unit: "lbs", in: ctx)
        if case .rejected? = absurd?.state {} else { XCTFail("absurd weight should be rejected") }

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
