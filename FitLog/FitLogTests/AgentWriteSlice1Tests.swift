import XCTest
import SwiftData
@testable import FitLog

/// Deterministic proof for agent write-tools Slice 1 — NO API, NO network, in the normal suite. Rules 14+15:
/// each guard is proven to FIRE on a plant, not merely observed green. Runs against a fresh IN-MEMORY store
/// (the committed fixture is never touched).
@MainActor
final class AgentWriteSlice1Tests: XCTestCase {

    private func freshStore() throws -> (ModelContext, WorkoutSession) {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = ModelContext(container)
        let session = WorkoutSession(dayKey: "2026-09-01")
        context.insert(session)
        try context.save()
        return (context, session)
    }

    private func args(_ session: WorkoutSession, reps: Int = 5, loadKg: Double? = 60) -> LogSetArgs {
        // bench_press is a bundled `external` lift, so loadKg is carried verbatim as externalLoadKg. The key is the
        // CANONICAL one (every dimension, sorted) — confirmLogSet now refuses a partial key (Issue 1 step 1).
        LogSetArgs(sessionID: session.id.uuidString, exerciseID: "bench_press", variationKey: "bench_press|angle=flat|equipment=barbell",
                   reps: reps, rir: nil, setKind: "working", loadKg: loadKg)
    }

    // MARK: - KEYSTONE — the unforgeable gate

    /// `.agent` + confirmable + NO token → LOUD throw, and NOTHING is written. (A silent no-op would be a FAIL.)
    /// The `testConfirmPath_writesOneSet` case is the plant: the SAME `executor.logSet(... origin: .agent ...)`
    /// call DOES write once it carries a real token (minted only inside `confirmLogSet`) — so the throw here is
    /// caused by the missing token, not by an unrelated failure.
    func testKeystone_agentWriteWithoutToken_throws_andWritesNothing() throws {
        let (context, session) = try freshStore()
        let executor = WriteCommandExecutor(context: context)
        let set = WorkoutSet(sessionID: session.id, exerciseID: "bench_press",
                             variationKey: "bench_press", reps: 5, orderIndex: 1)

        XCTAssertThrowsError(try executor.logSet(set, in: session, origin: .agent, confirmed: nil)) { error in
            guard case WriteGateError.confirmationRequired(let command) = error else {
                return XCTFail("expected WriteGateError.confirmationRequired, got \(error)")
            }
            XCTAssertEqual(command, .logSet)
        }
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<WorkoutSet>()), 0, "no set may be inserted")
    }

    // MARK: - CONFIRM PATH writes

    /// Drive the confirm-tap path (re-resolve valid args → mint token → run): exactly ONE set is inserted, with
    /// the correct normalized load fields and orderIndex computed at write-time.
    func testConfirmPath_writesOneSet_withNormalizedLoadAndOrderIndex() throws {
        let (context, session) = try freshStore()
        let executor = WriteCommandExecutor(context: context)

        try ConfirmedAgentWrite.confirmLogSet(args(session, reps: 5, loadKg: 60), context: context, executor: executor)

        let sets = try context.fetch(FetchDescriptor<WorkoutSet>())
        XCTAssertEqual(sets.count, 1, "exactly one set written")
        let set = try XCTUnwrap(sets.first)
        XCTAssertEqual(set.sessionID, session.id)
        XCTAssertEqual(set.reps, 5)
        XCTAssertEqual(set.externalLoadKg, 60, "external loadKind → kg carried as externalLoadKg")
        XCTAssertEqual(set.loadMode, LoadMode.external.rawValue, "normalized to .external at write-time")
        XCTAssertNil(set.stackPosition)
        XCTAssertNil(set.bandLabel)
        XCTAssertEqual(set.orderIndex, 1, "first set → nextOrderIndex = 1")

        // A second confirmed write proves orderIndex is computed per-session, not hardcoded.
        try ConfirmedAgentWrite.confirmLogSet(args(session, reps: 4, loadKg: 65), context: context, executor: executor)
        let second = try XCTUnwrap(try context.fetch(FetchDescriptor<WorkoutSet>(
            sortBy: [SortDescriptor(\.orderIndex)])).last)
        XCTAssertEqual(second.orderIndex, 2, "second set → nextOrderIndex = 2")
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<WorkoutSet>()), 2)
    }

    // MARK: - Issue 2: an agent-logged set carries populated attributes (from its variationKey)

    /// The on-device bug: the agent set stored an EMPTY attributes dict, so the per-variation card subtitle
    /// (which reads set.attributes) rendered BLANK. Now confirmLogSet derives attributes from the variationKey,
    /// so an agent set matches a UI set and the subtitle renders "Wide · Overhand".
    func testConfirmPath_populatesAttributesFromVariationKey_soSubtitleRenders() throws {
        let (context, session) = try freshStore()
        let executor = WriteCommandExecutor(context: context)
        let vk = "pull_up|grip_direction=overhand|grip_width=wide"
        let a = LogSetArgs(sessionID: session.id.uuidString, exerciseID: "pull_up", variationKey: vk,
                           reps: 8, rir: nil, setKind: "working", loadKg: 0)

        try ConfirmedAgentWrite.confirmLogSet(a, context: context, executor: executor)

        let set = try XCTUnwrap(try context.fetch(FetchDescriptor<WorkoutSet>()).first)
        XCTAssertEqual(set.variationKey, vk)
        // PLANT-AND-CATCH RED line: with attributes left [:], this equality (and the subtitle below) fails.
        XCTAssertFalse(set.attributes.isEmpty, "an agent set now carries its resolved attributes")
        XCTAssertEqual(set.attributes,
                       VariationFormatting.attributes(exerciseID: "pull_up", variationKey: vk),
                       "attributes are the catalog-driven inverse of the variationKey")
        XCTAssertEqual(SetFormatting.variationSubtitle(for: set), "Wide · Overhand",
                       "the per-variation card subtitle now renders the variation (not blank)")
    }

    // MARK: - STALE ID fails safe

    /// Re-resolution with a sessionID that does not exist → typed failure NAMING the missing session, NO write,
    /// NO crash.
    func testStaleSessionID_failsSafe_namesMissingSession_noWrite() throws {
        let (context, _) = try freshStore()
        let executor = WriteCommandExecutor(context: context)
        let bogus = UUID().uuidString
        let stale = LogSetArgs(sessionID: bogus, exerciseID: "bench_press", variationKey: "bench_press|angle=flat|equipment=barbell",
                               reps: 5, rir: nil, setKind: "working", loadKg: 60)

        XCTAssertThrowsError(try ConfirmedAgentWrite.confirmLogSet(stale, context: context, executor: executor)) { error in
            guard case WriteResolveError.sessionNotFound(let id) = error else {
                return XCTFail("expected sessionNotFound, got \(error)")
            }
            XCTAssertEqual(id, bogus, "the failure names the missing session")
        }
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<WorkoutSet>()), 0, "no set written on a stale id")
    }

    /// An unknown exercise id also fails safe (typed, named, no write) — the second re-resolution guard.
    func testUnknownExercise_failsSafe_namesExercise_noWrite() throws {
        let (context, session) = try freshStore()
        let executor = WriteCommandExecutor(context: context)
        let bad = LogSetArgs(sessionID: session.id.uuidString, exerciseID: "not_a_real_exercise",
                             variationKey: "x", reps: 5, rir: nil, setKind: "working", loadKg: 60)

        XCTAssertThrowsError(try ConfirmedAgentWrite.confirmLogSet(bad, context: context, executor: executor)) { error in
            guard case WriteResolveError.unknownExercise(let id) = error else {
                return XCTFail("expected unknownExercise, got \(error)")
            }
            XCTAssertEqual(id, "not_a_real_exercise")
        }
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<WorkoutSet>()), 0)
    }

    // MARK: - Confirm-card summary obeys the load-notation convention (BW / +N / −N)

    private func summaryArgs(_ exerciseID: String, loadKg: Double?, reps: Int = 3) -> LogSetArgs {
        LogSetArgs(sessionID: UUID().uuidString, exerciseID: exerciseID, variationKey: exerciseID,
                   reps: reps, rir: nil, setKind: "working", loadKg: loadKg)
    }

    /// The MASKED bug: pull_up is a bundled `externalAdded` lift, so +25 must render "+25" (not "25"). A
    /// bench-press-only test would re-mask it — this covers the path that actually failed.
    func testSummary_externalAdded_positiveLoad_rendersPlusSign() {
        let s = ConfirmedAgentWrite.summary(for: summaryArgs("pull_up", loadKg: 25), displayUnit: "kg")
        XCTAssertTrue(s.contains("+25 kg"), "externalAdded +25 must render with the '+' sign — got \(s)")
        XCTAssertFalse(s.contains(": 25 kg"), "the bare magnitude without '+' is the bug — got \(s)")
    }

    /// An assist (negative added load) renders the real minus U+2212.
    func testSummary_externalAdded_assist_rendersRealMinus() {
        let s = ConfirmedAgentWrite.summary(for: summaryArgs("pull_up", loadKg: -10), displayUnit: "kg")
        XCTAssertTrue(s.contains("\u{2212}10 kg"), "assisted −10 must render with U+2212 — got \(s)")
    }

    /// Zero added load on a bodyweight lift renders "BW".
    func testSummary_externalAdded_bodyweight_rendersBW() {
        let s = ConfirmedAgentWrite.summary(for: summaryArgs("pull_up", loadKg: 0), displayUnit: "kg")
        XCTAssertTrue(s.contains(": BW ×"), "bodyweight (0 added) must render 'BW' — got \(s)")
    }

    /// An external lift shows the bare magnitude with NO sign (regression guard — the case that was already
    /// right must stay right).
    func testSummary_external_noSign() {
        let s = ConfirmedAgentWrite.summary(for: summaryArgs("bench_press", loadKg: 60, reps: 5), displayUnit: "kg")
        XCTAssertTrue(s.contains("60 kg × 5"), "external lift shows bare magnitude — got \(s)")
        XCTAssertFalse(s.contains("+60"), "external load carries no '+' sign — got \(s)")
    }

    // MARK: - Existing paths unchanged (behavior-preserving)

    /// The `.userUI` path still writes with NO token (a tap is its own confirmation) — Slice 2 behavior intact.
    func testUserUIPath_stillWritesWithoutToken() throws {
        let (context, session) = try freshStore()
        let executor = WriteCommandExecutor(context: context)
        let set = WorkoutSet(sessionID: session.id, exerciseID: "bench_press",
                             variationKey: "bench_press", reps: 5, orderIndex: 1)
        XCTAssertNoThrow(try executor.logSet(set, in: session, origin: .userUI))
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<WorkoutSet>()), 1)
    }
}
