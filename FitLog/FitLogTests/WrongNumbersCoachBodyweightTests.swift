import XCTest
import SwiftData
@testable import FitLog

/// Feature "wrong-numbers", slice 3 (P8, P9): when Coach logs a set of a bodyweight exercise (load kind `externalAdded`)
/// and the call gives no `load`, the set IS a bodyweight set — on the card before the tap ("BW × 8") and in the store
/// after Confirm (`externalLoadKg` 0, `loadMode` "bodyweight") — by the one rule `AgentBodyweightLoad`. Every card is
/// made by the REAL `WriteToolExecutor.execute` and confirmed from its own payload with the real
/// `ConfirmedAgentWrite.confirmLogSet` / `confirmLogSets`; the store is read through a fresh `ModelContext` on the same
/// container, which sees saved data only.
///
/// NO live network: no provider is involved — the tools are called directly. All data is invented.
@MainActor
final class WrongNumbersCoachBodyweightTests: XCTestCase {
    /// This test's own settings suite and recordings and safety-copy folders ((ga)), as every Coach suite has.
    private var sandbox: TestSandbox!
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
    }

    // MARK: - Fixture

    private struct Lift {
        let name: String
        let exerciseID: String
        let key: String
    }

    private let pullUp = Lift(name: "pull-up", exerciseID: "pull_up", key: "pull_up|grip_direction=overhand|grip_width=wide")
    private let dip = Lift(name: "dip", exerciseID: "dip", key: "dip")
    private let bench = Lift(name: "bench press", exerciseID: "bench_press",
                             key: "bench_press|angle=flat|equipment=barbell")

    /// A set's stored values, read from the store.
    private struct StoredSet: Equatable {
        let id: UUID
        let exerciseID: String
        let variationKey: String
        let kg: Double?
        let mode: String?
        let reps: Int
        let rir: Int?
        let order: Int
        let kind: String
        let loggedAt: Date
        init(_ s: WorkoutSet) {
            id = s.id; exerciseID = s.exerciseID; variationKey = s.variationKey; kg = s.externalLoadKg
            mode = s.loadMode; reps = s.reps; rir = s.rir; order = s.orderIndex; kind = s.setKind; loggedAt = s.loggedAt
        }
    }

    /// Takes every notification call and does nothing.
    final class SilentNotifier: WorkoutNotifying {
        func requestPermission() {}
        func scheduleStaleWorkoutAlert() {}
        func cancelStaleWorkoutAlert() {}
        func cancelRestDoneAlert() {}
    }

    private struct WrongPayload: Error {}

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func executor(_ ctx: ModelContext) -> WriteCommandExecutor {
        WriteCommandExecutor(context: ctx, notifier: SilentNotifier())
    }

    /// An empty workout in progress, saved.
    private func activeWorkout(_ ctx: ModelContext) throws -> WorkoutSession {
        let session = WorkoutSession(dayKey: "2026-12-28")   // status defaults "active"
        ctx.insert(session)
        try ctx.save()
        return session
    }

    /// A FINISHED workout that holds one set of `lift` with 5 kg added × 6, saved.
    private func finishedWorkout(_ ctx: ModelContext, holding lift: Lift) throws -> WorkoutSession {
        let start = Date(timeIntervalSince1970: 1_797_876_000)   // 2026-12-21 18:00 UTC
        let session = WorkoutSession(startedAt: start, finishedAt: start.addingTimeInterval(3600), dayKey: "2026-12-21",
                                     status: "finished", lastInteractionAt: start.addingTimeInterval(3600))
        ctx.insert(session)
        ctx.insert(WorkoutSet(sessionID: session.id, exerciseID: lift.exerciseID, variationKey: lift.key,
                              attributes: VariationFormatting.attributes(exerciseID: lift.exerciseID, variationKey: lift.key),
                              externalLoadKg: 5, reps: 6, rir: 2, orderIndex: 1, setKind: "working",
                              loggedAt: start.addingTimeInterval(300), loadMode: "added"))
        try ctx.save()
        return session
    }

    /// One set as `log_set` / `log_sets` take it, its load left out — or, with `nullLoad`, passed as JSON null.
    private func setObject(_ lift: Lift, reps: Int, nullLoad: Bool = false) -> [String: Any] {
        var set: [String: Any] = ["exerciseId": lift.exerciseID, "variationKey": lift.key, "reps": reps]
        if nullLoad { set["load"] = NSNull() }
        return set
    }

    /// Calls the REAL write tool in a kg display; asserts it offered ONE card, and returns that card and the tool result.
    private func propose(_ ctx: ModelContext, _ tool: String, _ args: [String: Any],
                         _ label: String) async throws -> (card: WriteProposal, result: [String: Any]) {
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))
        let data = try JSONSerialization.data(withJSONObject: args)
        let out = try await exec.execute(name: tool, argumentsJSON: String(decoding: data, as: UTF8.self))
        let result = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any],
                                   "\(label): not a JSON object — \(out)")
        XCTAssertEqual(result["status"] as? String, "awaiting_confirmation", "\(label): \(out)")
        XCTAssertEqual(sink.proposals.count, 1, "\(label): one card")
        return (try XCTUnwrap(sink.proposals.first, "\(label): no card — \(out)"), result)
    }

    private func proposeLogSet(_ ctx: ModelContext, _ session: WorkoutSession, _ lift: Lift, reps: Int,
                               nullLoad: Bool = false,
                               _ label: String) async throws -> (card: WriteProposal, result: [String: Any]) {
        var args = setObject(lift, reps: reps, nullLoad: nullLoad)
        args["sessionId"] = session.id.uuidString
        return try await propose(ctx, "log_set", args, label)
    }

    private func proposeLogSets(_ ctx: ModelContext, _ session: WorkoutSession, _ sets: [[String: Any]],
                                _ label: String) async throws -> WriteProposal {
        let args: [String: Any] = ["sessionId": session.id.uuidString, "sets": sets]
        return try await propose(ctx, "log_sets", args, label).card
    }

    private func logSetPayload(_ card: WriteProposal, _ label: String) throws -> LogSetArgs {
        guard case .logSet(let args) = card.payload else {
            XCTFail("\(label): expected a log_set payload — got \(card.payload)")
            throw WrongPayload()
        }
        return args
    }

    private func logSetsPayload(_ card: WriteProposal, _ label: String) throws -> LogSetsArgs {
        guard case .logSets(let args) = card.payload else {
            XCTFail("\(label): expected a log_sets payload — got \(card.payload)")
            throw WrongPayload()
        }
        return args
    }

    /// Every saved set, by `orderIndex`.
    private func storedSets(_ ctx: ModelContext) throws -> [StoredSet] {
        let fresh = ModelContext(ctx.container)
        return try fresh.fetch(FetchDescriptor<WorkoutSet>(sortBy: [SortDescriptor(\.orderIndex)])).map { StoredSet($0) }
    }

    private func assertBodyweight(_ set: StoredSet, _ label: String, file: StaticString = #filePath,
                                  line: UInt = #line) {
        XCTAssertEqual(set.kg, 0, "\(label): 0 kilograms, never nil", file: file, line: line)
        XCTAssertEqual(set.mode, "bodyweight", "\(label): load mode", file: file, line: line)
    }

    private func assertNoLoad(_ set: StoredSet, _ label: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNil(set.kg, "\(label): no kilograms", file: file, line: line)
        XCTAssertEqual(set.mode, "external", "\(label): load mode", file: file, line: line)
    }

    /// `value` as a kept card holds it: encoded to JSON and decoded again.
    private func roundTripped<T: Codable>(_ value: T) throws -> T {
        try JSONDecoder().decode(T.self, from: try JSONEncoder().encode(value))
    }

    // MARK: - P8 — the card

    /// P8 — `log_set` for a pull-up and a dip, `load` left out and `load` null: the card ends "BW × 8" and holds no "—",
    /// and the tool result's summary is the same text. A card that reads "—" → RED.
    func testLogSet_bodyweightExercise_noLoad_cardReadsBW() async throws {
        for lift in [pullUp, dip] {
            for nullLoad in [false, true] {
                let label = "\(lift.name), load \(nullLoad ? "null" : "left out")"
                let ctx = try makeContext()
                let session = try activeWorkout(ctx)

                let out = try await proposeLogSet(ctx, session, lift, reps: 8, nullLoad: nullLoad, label)

                XCTAssertTrue(out.card.summary.hasSuffix("BW × 8"), "\(label): \(out.card.summary)")
                XCTAssertFalse(out.card.summary.contains("—"), "\(label): \(out.card.summary)")
                XCTAssertEqual(out.result["summary"] as? String, out.card.summary, "\(label): the result's summary")
                if lift.exerciseID == pullUp.exerciseID {
                    XCTAssertEqual(out.card.summary, "Log Pull-up · Wide · Overhand: BW × 8", label)
                }
            }
        }
    }

    /// P8 — `log_sets` with two dip sets, the load left out of both: every line reads "BW × {reps}".
    func testLogSets_twoDipSets_noLoad_everyLineReadsBW() async throws {
        let ctx = try makeContext()
        let session = try activeWorkout(ctx)

        let card = try await proposeLogSets(ctx, session, [setObject(dip, reps: 8), setObject(dip, reps: 6)],
                                            "two dip sets")

        XCTAssertEqual(card.summary, "Dip\n1. BW × 8\n2. BW × 6")
    }

    /// P8 — a bench press with no load still reads "— × 5". A rule that makes every left-out load bodyweight → RED.
    func testLogSet_benchPress_noLoad_stillReadsDash() async throws {
        let ctx = try makeContext()
        let session = try activeWorkout(ctx)

        let card = try await proposeLogSet(ctx, session, bench, reps: 5, "bench press").card

        XCTAssertTrue(card.summary.hasSuffix("— × 5"), "bench press: \(card.summary)")
    }

    // MARK: - P9 — the store

    /// P9 — `log_set` into the workout in progress: the stored pull-up and dip have 0 kilograms and "bodyweight".
    /// A confirm that stores nil or "external" → RED.
    func testConfirmLogSet_activeWorkout_noLoad_storesBodyweight() async throws {
        for lift in [pullUp, dip] {
            let label = "\(lift.name), workout in progress"
            let ctx = try makeContext()
            let session = try activeWorkout(ctx)
            let card = try await proposeLogSet(ctx, session, lift, reps: 8, label).card

            try ConfirmedAgentWrite.confirmLogSet(try logSetPayload(card, label), context: ctx, executor: executor(ctx))

            let stored = try storedSets(ctx)
            XCTAssertEqual(stored.count, 1, "\(label): one set stored")
            let set = try XCTUnwrap(stored.first, "\(label): no set stored")
            XCTAssertEqual(set.exerciseID, lift.exerciseID, "\(label): exercise")
            XCTAssertEqual(set.reps, 8, "\(label): reps")
            assertBodyweight(set, label)
        }
    }

    /// P9 — `log_set` adding to a finished workout that holds a set of the exercise with added weight: the dated card ends
    /// "BW × 8", the ADDED set has 0 kilograms and "bodyweight", and the set that was there is unchanged.
    func testConfirmLogSet_finishedWorkout_noLoad_storesBodyweight() async throws {
        for lift in [dip, pullUp] {
            let label = "\(lift.name), finished workout"
            let ctx = try makeContext()
            let session = try finishedWorkout(ctx, holding: lift)
            let before = try XCTUnwrap(try storedSets(ctx).first, "\(label): the workout's own set")
            let card = try await proposeLogSet(ctx, session, lift, reps: 8, label).card
            XCTAssertNotNil(card.finishedWorkoutDate, "\(label): the card names the workout's date")
            XCTAssertTrue(card.summary.hasSuffix("BW × 8"), "\(label): \(card.summary)")

            try ConfirmedAgentWrite.confirmLogSet(try logSetPayload(card, label), context: ctx, executor: executor(ctx),
                                                  finishedWorkout: true)

            let stored = try storedSets(ctx)
            XCTAssertEqual(stored.count, 2, "\(label): exactly one set added")
            let added = try XCTUnwrap(stored.first { $0.id != before.id }, "\(label): no set added")
            XCTAssertEqual(added.variationKey, lift.key, "\(label): variation")
            XCTAssertEqual(added.reps, 8, "\(label): reps")
            assertBodyweight(added, label)
            XCTAssertEqual(stored.first { $0.id == before.id }, before, "\(label): the set that was there is unchanged")
        }
    }

    /// P9 — `log_sets` with a dip and a pull-up, the load left out of both: both stored sets are bodyweight sets.
    func testConfirmLogSets_noLoad_storesBodyweight() async throws {
        let ctx = try makeContext()
        let session = try activeWorkout(ctx)
        let card = try await proposeLogSets(ctx, session, [setObject(dip, reps: 8), setObject(pullUp, reps: 6)],
                                            "dip and pull-up")

        try ConfirmedAgentWrite.confirmLogSets(try logSetsPayload(card, "dip and pull-up"), context: ctx,
                                               executor: executor(ctx))

        let stored = try storedSets(ctx)
        XCTAssertEqual(stored.map(\.exerciseID), ["dip", "pull_up"], "both sets stored, in the card's order")
        XCTAssertEqual(stored.map(\.reps), [8, 6], "reps")
        for set in stored { assertBodyweight(set, "log_sets, \(set.exerciseID)") }
    }

    /// P9 — a card made before this build holds no load: its payload, kept and read back, confirmed now stores a
    /// bodyweight set. A rule applied only when the card is made → RED.
    func testConfirm_cardMadeBeforeThisBuild_noLoad_storesBodyweight() throws {
        func oldDip(_ session: WorkoutSession, reps: Int) -> LogSetArgs {
            LogSetArgs(sessionID: session.id.uuidString, exerciseID: "dip", variationKey: "dip", reps: reps, rir: nil,
                       setKind: "working", loadKg: nil)
        }

        let single = try makeContext()
        let singleSession = try activeWorkout(single)
        let singleArgs = try roundTripped(oldDip(singleSession, reps: 8))
        XCTAssertNil(singleArgs.loadKg, "sanity: the old log_set card holds no load")
        try ConfirmedAgentWrite.confirmLogSet(singleArgs, context: single, executor: executor(single))
        let singleStored = try storedSets(single)
        XCTAssertEqual(singleStored.map(\.reps), [8], "old log_set card: its one set stored")
        for set in singleStored { assertBodyweight(set, "old log_set card") }

        let several = try makeContext()
        let severalSession = try activeWorkout(several)
        let severalArgs = try roundTripped(LogSetsArgs(
            sessionID: severalSession.id.uuidString,
            sets: [oldDip(severalSession, reps: 8), oldDip(severalSession, reps: 6)]))
        XCTAssertEqual(severalArgs.sets.map(\.loadKg), [nil, nil], "sanity: the old log_sets card holds no load")
        try ConfirmedAgentWrite.confirmLogSets(severalArgs, context: several, executor: executor(several))
        let severalStored = try storedSets(several)
        XCTAssertEqual(severalStored.map(\.reps), [8, 6], "old log_sets card: its two sets stored")
        for set in severalStored { assertBodyweight(set, "old log_sets card, × \(set.reps)") }
    }

    /// P9 — a bench press with no load, through `log_set` and as two sets through `log_sets`: nil and "external", as
    /// before. A rule that ignores the load kind → RED.
    func testConfirm_benchPress_noLoad_storesNilExternal() async throws {
        let single = try makeContext()
        let singleSession = try activeWorkout(single)
        let singleCard = try await proposeLogSet(single, singleSession, bench, reps: 5, "bench, log_set").card
        try ConfirmedAgentWrite.confirmLogSet(try logSetPayload(singleCard, "bench, log_set"), context: single,
                                              executor: executor(single))
        let singleStored = try storedSets(single)
        XCTAssertEqual(singleStored.map(\.reps), [5], "bench, log_set: its one set stored")
        for set in singleStored { assertNoLoad(set, "bench, log_set") }

        let several = try makeContext()
        let severalSession = try activeWorkout(several)
        let severalCard = try await proposeLogSets(
            several, severalSession, [setObject(bench, reps: 5), setObject(bench, reps: 4)], "bench, log_sets")
        try ConfirmedAgentWrite.confirmLogSets(try logSetsPayload(severalCard, "bench, log_sets"), context: several,
                                               executor: executor(several))
        let severalStored = try storedSets(several)
        XCTAssertEqual(severalStored.map(\.reps), [5, 4], "bench, log_sets: its two sets stored")
        for set in severalStored { assertNoLoad(set, "bench, log_sets, × \(set.reps)") }
    }
}
