import XCTest
import SwiftData
@testable import FitLog

/// Deterministic proof for agent write-tools Slice 3b-1b — set EDIT + DELETE, and the unified set-card
/// notation. NO API, NO network, in the normal suite. Rules 14+15: both gates are proven to FIRE without a
/// token (plant-and-catch), cross-mode is rejected with no write, set-gone writes nothing, and all four set
/// cards name a set through the same notation+unit path.
@MainActor
final class AgentSetEditDeleteTests: XCTestCase {

    private func freshStore() throws -> (ModelContext, WorkoutSession) {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let context = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let session = WorkoutSession(dayKey: "2026-09-03")
        context.insert(session)
        try context.save()
        return (context, session)
    }

    @discardableResult
    private func insertSet(_ context: ModelContext, _ session: WorkoutSession, reps: Int = 5, rir: Int? = 2,
                           loadKg: Double? = 60, order: Int = 1, kind: String = "working",
                           mode: String = "external", stackPosition: Int? = nil) throws -> WorkoutSet {
        let set = WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: "bench_press",
                             externalLoadKg: loadKg, reps: reps, rir: rir, orderIndex: order,
                             setKind: kind, loadMode: mode, stackPosition: stackPosition)
        context.insert(set)
        try context.save()
        return set
    }

    private func target(_ set: WorkoutSet) -> SetTargetArgs { SetTargetArgs(setID: set.id.uuidString) }

    // MARK: - 1–3. Edit: subset semantics through the chokepoint

    func testEdit_load_writesNewLoad_othersUnchanged() throws {
        let (context, session) = try freshStore()
        let set = try insertSet(context, session, reps: 5, loadKg: 60, kind: "working")
        let executor = WriteCommandExecutor(context: context)

        let outcome = try ConfirmedAgentWrite.confirmSetEdit(
            SetEditArgs(target: target(set), loadKg: 62.5, reps: nil, setKind: nil, loadMode: nil),
            context: context, executor: executor)

        XCTAssertEqual(outcome, .wrote)
        XCTAssertEqual(set.externalLoadKg, 62.5)
        XCTAssertEqual(set.reps, 5, "reps unchanged")
        XCTAssertEqual(set.setKind, "working", "setKind unchanged")
        XCTAssertEqual(set.rir, 2, "RIR untouched by edit_set")
    }

    func testEdit_repsOnly_loadAndKindUnchanged() throws {
        let (context, session) = try freshStore()
        let set = try insertSet(context, session, reps: 5, loadKg: 60, kind: "working")
        let executor = WriteCommandExecutor(context: context)

        _ = try ConfirmedAgentWrite.confirmSetEdit(
            SetEditArgs(target: target(set), loadKg: nil, reps: 8, setKind: nil, loadMode: nil),
            context: context, executor: executor)

        XCTAssertEqual(set.reps, 8)
        XCTAssertEqual(set.externalLoadKg, 60, "load unchanged")
        XCTAssertEqual(set.setKind, "working", "setKind unchanged")
    }

    func testEdit_setKind_workingToWarmup() throws {
        let (context, session) = try freshStore()
        let set = try insertSet(context, session, kind: "working")
        let executor = WriteCommandExecutor(context: context)

        _ = try ConfirmedAgentWrite.confirmSetEdit(
            SetEditArgs(target: target(set), loadKg: nil, reps: nil, setKind: "warmup", loadMode: nil),
            context: context, executor: executor)

        XCTAssertEqual(set.setKind, "warmup")
        XCTAssertEqual(set.externalLoadKg, 60)
        XCTAssertEqual(set.reps, 5)
    }

    // MARK: - 4. Cross-mode reject — no write, no silent coercion

    func testEdit_crossMode_rejected_writesNothing() throws {
        let (context, session) = try freshStore()
        let kgSet = try insertSet(context, session, loadKg: 60, mode: "external")
        let executor = WriteCommandExecutor(context: context)

        // (a) a differing explicit loadMode on a kg set → reject.
        let outcome = try ConfirmedAgentWrite.confirmSetEdit(
            SetEditArgs(target: target(kgSet), loadKg: 50, reps: nil, setKind: nil, loadMode: "stack"),
            context: context, executor: executor)
        guard case .crossMode = outcome else { return XCTFail("expected .crossMode, got \(outcome)") }
        XCTAssertEqual(kgSet.externalLoadKg, 60, "nothing written on a cross-mode reject")

        // (b) a kg load on a NON-kg (stack) set → reject.
        let stackSet = try insertSet(context, session, loadKg: nil, order: 2, mode: "stack", stackPosition: 7)
        let outcome2 = try ConfirmedAgentWrite.confirmSetEdit(
            SetEditArgs(target: target(stackSet), loadKg: 40, reps: nil, setKind: nil, loadMode: nil),
            context: context, executor: executor)
        guard case .crossMode = outcome2 else { return XCTFail("expected .crossMode on kg-onto-stack, got \(outcome2)") }
        XCTAssertNil(stackSet.externalLoadKg, "the stack set gained no kg load")
    }

    // MARK: - 5 & 7. KEYSTONE gates — .agent + confirmable WITHOUT a token THROWS

    func testKeystone_agentEditWithoutToken_throws_writesNothing() throws {
        let (context, session) = try freshStore()
        let set = try insertSet(context, session, loadKg: 60)
        let executor = WriteCommandExecutor(context: context)

        XCTAssertThrowsError(try executor.updateSet(
            set, loadMode: "external", externalLoadKg: 62.5, stackPosition: nil, bandLabel: nil,
            reps: 5, setKind: "working", rir: set.rir, in: session, origin: .agent)) { error in
            guard case WriteGateError.confirmationRequired(let c) = error else {
                return XCTFail("expected confirmationRequired, got \(error)")
            }
            XCTAssertEqual(c, .updateSet)
        }
        XCTAssertEqual(set.externalLoadKg, 60, "a gated agent edit wrote nothing")
    }

    func testKeystone_agentDeleteWithoutToken_throws_writesNothing() throws {
        let (context, session) = try freshStore()
        let set = try insertSet(context, session)
        let executor = WriteCommandExecutor(context: context)

        XCTAssertThrowsError(try executor.deleteSet(set, origin: .agent)) { error in
            guard case WriteGateError.confirmationRequired(let c) = error else {
                return XCTFail("expected confirmationRequired, got \(error)")
            }
            XCTAssertEqual(c, .deleteSet)
        }
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<WorkoutSet>()), 1, "a gated agent delete removed nothing")
    }

    // MARK: - 6. Delete happy path — the set is removed via the chokepoint

    func testDelete_removesTheSet() throws {
        let (context, session) = try freshStore()
        let set = try insertSet(context, session)
        let sid = set.id
        let executor = WriteCommandExecutor(context: context)

        let outcome = try ConfirmedAgentWrite.confirmSetDelete(target(set), context: context, executor: executor)

        XCTAssertEqual(outcome, .wrote)
        XCTAssertEqual(try context.fetch(FetchDescriptor<WorkoutSet>(
            predicate: #Predicate { $0.id == sid })).count, 0, "the set is gone from the session")
    }

    // MARK: - 8. Set-gone — both tools: an unresolved id writes nothing

    func testSetGone_editAndDelete_noWrite() throws {
        let (context, session) = try freshStore()
        let keep = try insertSet(context, session, loadKg: 60)
        let executor = WriteCommandExecutor(context: context)
        let gone = SetTargetArgs(setID: UUID().uuidString)

        XCTAssertEqual(try ConfirmedAgentWrite.confirmSetEdit(
            SetEditArgs(target: gone, loadKg: 99, reps: nil, setKind: nil, loadMode: nil),
            context: context, executor: executor), .gone)
        XCTAssertEqual(try ConfirmedAgentWrite.confirmSetDelete(gone, context: context, executor: executor), .gone)

        XCTAssertEqual(keep.externalLoadKg, 60, "the real set is untouched")
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<WorkoutSet>()), 1, "nothing deleted")
    }

    // MARK: - 9. Delete card names the full target from the fresh resolve

    func testDeleteSummary_namesVariationLoadRepsPosition() throws {
        let (context, session) = try freshStore()
        _ = try insertSet(context, session, reps: 5, loadKg: 60, order: 1)   // set 1
        let set2 = try insertSet(context, session, reps: 6, loadKg: 65, order: 2)   // set 2

        let position = ConfirmedAgentWrite.setPosition(of: set2, in: context)
        let summary = ConfirmedAgentWrite.summaryForSetDelete(set: set2, position: position, displayUnit: "kg")

        XCTAssertTrue(summary.contains("Bench Press"), "names the variation: \(summary)")
        XCTAssertTrue(summary.contains("65 kg × 6"), "names load × reps with the unit token: \(summary)")
        XCTAssertTrue(summary.contains("set 2"), "names the 1-based position: \(summary)")
    }

    // MARK: - 10. Notation unification — all four set cards render load identically (notation + unit token)

    func testNotationUnified_acrossAllFourSetCards() throws {
        let (context, session) = try freshStore()
        let set = try insertSet(context, session, reps: 5, rir: 2, loadKg: 60)

        let logArgs = LogSetArgs(sessionID: session.id.uuidString, exerciseID: "bench_press",
                                 variationKey: "bench_press", reps: 5, rir: nil, setKind: "working", loadKg: 60)
        let log = ConfirmedAgentWrite.summary(for: logArgs, displayUnit: "kg")
        let rir = ConfirmedAgentWrite.summaryForSetRIR(set: set, newRIR: 1, displayUnit: "kg")
        let edit = ConfirmedAgentWrite.summaryForSetEdit(
            set: set, args: SetEditArgs(target: target(set), loadKg: nil, reps: 8, setKind: nil, loadMode: nil),
            displayUnit: "kg")
        let del = ConfirmedAgentWrite.summaryForSetDelete(set: set, position: 1, displayUnit: "kg")

        // Every card renders the load the same way: "60 kg × 5" (unit token attached to the magnitude).
        for s in [log, rir, edit, del] {
            XCTAssertTrue(s.contains("60 kg × 5"), "unified notation+token missing in: \(s)")
        }
    }

    // MARK: - 11. Origin — edit and delete are gated by origin (.agent needs a token; .userUI passes through)

    func testOrigin_editAndDelete_agentGated_userUIPasses() throws {
        let (context, session) = try freshStore()
        let set = try insertSet(context, session, loadKg: 60)
        let executor = WriteCommandExecutor(context: context)

        // EDIT: .userUI writes with no token; .agent without a token throws; confirmSetEdit (token) writes.
        try executor.updateSet(set, loadMode: "external", externalLoadKg: 61, stackPosition: nil, bandLabel: nil,
                               reps: 5, setKind: "working", rir: set.rir, in: session, origin: .userUI)
        XCTAssertEqual(set.externalLoadKg, 61, ".userUI edit passes through")
        XCTAssertThrowsError(try executor.updateSet(set, loadMode: "external", externalLoadKg: 99, stackPosition: nil,
                                                    bandLabel: nil, reps: 5, setKind: "working", rir: set.rir,
                                                    in: session, origin: .agent))
        XCTAssertEqual(set.externalLoadKg, 61, "the agent edit attempt wrote nothing")
        _ = try ConfirmedAgentWrite.confirmSetEdit(
            SetEditArgs(target: target(set), loadKg: 62.5, reps: nil, setKind: nil, loadMode: nil),
            context: context, executor: executor)
        XCTAssertEqual(set.externalLoadKg, 62.5, "the agent edit lands only via the minted-token .agent path")

        // DELETE: .agent without a token throws (set survives); confirmSetDelete (token) removes it.
        XCTAssertThrowsError(try executor.deleteSet(set, origin: .agent))
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<WorkoutSet>()), 1, "the agent delete attempt removed nothing")
        _ = try ConfirmedAgentWrite.confirmSetDelete(target(set), context: context, executor: executor)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<WorkoutSet>()), 0, "the agent delete lands only via the token path")
    }
}
