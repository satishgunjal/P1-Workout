import XCTest
import SwiftData
@testable import FitLog

/// Feature "coach-cards-whole-request", slice 4 — the sets card at PROPOSE (P20, P21). Every card is made by the REAL
/// tools (`log_sets`, and `log_set` as the control) through `WriteToolExecutor.execute`, with an in-memory store and a
/// fixed display unit. Loads in lbs are given as `UnitConversion.fromDisplay(N, unit: "lbs")`. "The store" is read
/// through a fresh `ModelContext` on the same container, which sees saved data only.
///
/// NO live network (LOCKED #5): nothing here reaches a provider.
@MainActor
final class AgentSetsCardProposeTests: XCTestCase {
    /// This test's own settings suite and recordings and safety-copy folders ((ga)): unit tests run inside the app,
    /// so the real ones are the user's on a phone.
    private var sandbox: TestSandbox!
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
    }
    override func tearDown() {
        ExerciseCatalog.registerCustomProvider(nil)   // never leak a custom provider into another suite
        super.tearDown()
    }

    // MARK: - Harness

    private let benchKey = "bench_press|angle=flat|equipment=barbell"

    private func lbs(_ n: Double) -> Double { UnitConversion.fromDisplay(n, unit: "lbs") }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// A saved ACTIVE workout.
    private func activeSession(_ ctx: ModelContext) throws -> WorkoutSession {
        let session = WorkoutSession(dayKey: "2026-12-28")   // status defaults "active"
        ctx.insert(session)
        try ctx.save()
        return session
    }

    /// A saved FINISHED workout.
    private func finishedSession(_ ctx: ModelContext) throws -> WorkoutSession {
        let session = WorkoutSession(startedAt: Date().addingTimeInterval(-7200), finishedAt: Date().addingTimeInterval(-3600),
                                     dayKey: "2026-12-27", status: "finished")
        ctx.insert(session)
        try ctx.save()
        return session
    }

    /// One set as `log_sets` (and `log_set`) take it.
    private func set(_ exerciseID: String, _ key: String, reps: Int, loadKg: Double? = nil, rir: Int? = nil,
                     kind: String? = nil) -> [String: Any] {
        var s: [String: Any] = ["exerciseId": exerciseID, "variationKey": key, "reps": reps]
        if let loadKg { s["load"] = loadKg; s["loadUnit"] = "kg" }
        if let rir { s["rir"] = rir }
        if let kind { s["setKind"] = kind }
        return s
    }

    /// Runs the REAL write tool `tool` with `args` in `unit` and returns its result as a JSON object.
    private func run(_ ctx: ModelContext, _ sink: WriteProposalSink, _ tool: String, _ args: [String: Any],
                     unit: String = "lbs") async throws -> [String: Any] {
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider(unit))
        let data = try JSONSerialization.data(withJSONObject: args)
        let out = try await exec.execute(name: tool, argumentsJSON: String(decoding: data, as: UTF8.self))
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any],
                             "the tool answers a JSON object — got \(out)")
    }

    /// `log_sets` for `session` with `sets`.
    private func logSets(_ ctx: ModelContext, _ sink: WriteProposalSink, _ session: String, _ sets: [[String: Any]],
                         unit: String = "lbs") async throws -> [String: Any] {
        try await run(ctx, sink, "log_sets", ["sessionId": session, "sets": sets], unit: unit)
    }

    private func storedSetCount(_ ctx: ModelContext) throws -> Int {
        try ModelContext(ctx.container).fetchCount(FetchDescriptor<WorkoutSet>())
    }

    private func setsPayload(_ proposal: WriteProposal) -> LogSetsArgs? {
        if case .logSets(let args) = proposal.payload { return args }
        return nil
    }

    // MARK: - P20 — log_sets offers one card

    /// P20a — `log_sets` with ONE set records exactly the card the real `log_set` records for the same set: command
    /// `.logSet`, an equal payload and summary, no `finishedWorkoutDate`; the result is awaiting_confirmation with that
    /// summary. PLANT: a one-set call that makes a sets card → RED.
    func testLogSets_oneSet_recordsExactlyLogSetsCard() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)
        let one = set("bench_press", "bench_press|equipment=barbell|angle=flat", reps: 5, loadKg: lbs(100), rir: 2)

        let controlSink = WriteProposalSink()
        var logSetArgs = one
        logSetArgs["sessionId"] = session.id.uuidString
        _ = try await run(ctx, controlSink, "log_set", logSetArgs)
        let control = try XCTUnwrap(controlSink.proposals.first, "log_set offered its card")

        let sink = WriteProposalSink()
        let result = try await logSets(ctx, sink, session.id.uuidString, [one])

        XCTAssertEqual(sink.proposals.count, 1, "one card — got \(result)")
        let card = try XCTUnwrap(sink.proposals.first)
        XCTAssertEqual(card.command, .logSet)
        XCTAssertEqual(card.payload, control.payload)
        XCTAssertEqual(card.summary, control.summary)
        XCTAssertNil(card.finishedWorkoutDate)
        XCTAssertEqual(card.state, .pending)
        XCTAssertEqual(result["status"] as? String, "awaiting_confirmation")
        XCTAssertEqual(result["summary"] as? String, control.summary)
    }

    /// P20b — lbs; a bench warm-up 60×5, then 100×5, 100×5 and 100×5 RIR 2: exactly ONE pending card, command
    /// `.logSets`, its text exactly the label line and the four numbered sets; the result carries the same text; nothing
    /// stored. PLANT: one card per set, or a head line → RED.
    func testLogSets_fourSetsOneVariation_oneCard_labelLineAndNumberedSets_nothingStored() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)
        let sink = WriteProposalSink()
        let result = try await logSets(ctx, sink, session.id.uuidString, [
            set("bench_press", benchKey, reps: 5, loadKg: lbs(60), kind: "warmup"),
            set("bench_press", benchKey, reps: 5, loadKg: lbs(100)),
            set("bench_press", benchKey, reps: 5, loadKg: lbs(100)),
            set("bench_press", benchKey, reps: 5, loadKg: lbs(100), rir: 2),
        ])

        let expected = "Bench Press · Flat · Barbell\n1. 60 lbs × 5 · warmup\n2. 100 lbs × 5\n3. 100 lbs × 5\n4. 100 lbs × 5 · RIR 2"
        XCTAssertEqual(sink.proposals.count, 1, "exactly one card — got \(result)")
        let card = try XCTUnwrap(sink.proposals.first)
        XCTAssertEqual(card.command, .logSets)
        XCTAssertEqual(card.state, .pending)
        XCTAssertEqual(card.summary, expected)
        XCTAssertEqual(setsPayload(card)?.sets.count, 4, "the payload holds the four sets")
        XCTAssertEqual(result["status"] as? String, "awaiting_confirmation")
        XCTAssertEqual(result["summary"] as? String, expected)
        XCTAssertEqual(try storedSetCount(ctx), 0, "nothing stored at propose")
    }

    /// P20c — lbs; given in turn: dip BW×8, bench 100×5, dip BW×6, bench 100×3 → two blocks in the order the variations
    /// first appear, an empty line between them, each counted from 1; the payload's sets stay in the GIVEN order.
    /// PLANT: numbers counted over the whole card, or a set in the wrong block → RED.
    func testLogSets_twoVariationsInTurn_twoBlocksInFirstAppearanceOrder_eachCountedFromOne() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)
        let sink = WriteProposalSink()
        _ = try await logSets(ctx, sink, session.id.uuidString, [
            set("dip", "dip", reps: 8, loadKg: 0),
            set("bench_press", benchKey, reps: 5, loadKg: lbs(100)),
            set("dip", "dip", reps: 6, loadKg: 0),
            set("bench_press", benchKey, reps: 3, loadKg: lbs(100)),
        ])

        let card = try XCTUnwrap(sink.proposals.first)
        XCTAssertEqual(sink.proposals.count, 1)
        XCTAssertEqual(card.summary, "Dip\n1. BW × 8\n2. BW × 6\n\nBench Press · Flat · Barbell\n1. 100 lbs × 5\n2. 100 lbs × 3")
        let payload = try XCTUnwrap(setsPayload(card), "a sets card's payload")
        XCTAssertEqual(payload.sets.map(\.exerciseID), ["dip", "bench_press", "dip", "bench_press"], "the given order")
        XCTAssertEqual(payload.sets.map(\.reps), [8, 5, 6, 3])
        XCTAssertEqual(payload.sessionID, session.id.uuidString)
    }

    /// P20d — dip loadKg 0 ×8 and dip +25 lbs ×6 RIR 0 read "BW × 8" and "+25 lbs × 6 · RIR 0" in lbs; the same two in kg
    /// (loadKg 0 and 10) read "BW × 8" and "+10 kg × 6 · RIR 0". PLANT: RIR 0 dropped, or the kg figure in lbs → RED.
    func testLogSets_bodyweightAddedAndRIR0_readInDisplayUnit() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)

        let lbsSink = WriteProposalSink()
        _ = try await logSets(ctx, lbsSink, session.id.uuidString, [
            set("dip", "dip", reps: 8, loadKg: 0),
            set("dip", "dip", reps: 6, loadKg: lbs(25), rir: 0),
        ], unit: "lbs")
        XCTAssertEqual(try XCTUnwrap(lbsSink.proposals.first).summary, "Dip\n1. BW × 8\n2. +25 lbs × 6 · RIR 0")

        let kgSink = WriteProposalSink()
        _ = try await logSets(ctx, kgSink, session.id.uuidString, [
            set("dip", "dip", reps: 8, loadKg: 0),
            set("dip", "dip", reps: 6, loadKg: 10, rir: 0),
        ], unit: "kg")
        XCTAssertEqual(try XCTUnwrap(kgSink.proposals.first).summary, "Dip\n1. BW × 8\n2. +10 kg × 6 · RIR 0")
    }

    /// P20e — three bench sets keyed in canonical form, in another order and in another letter case: ONE block of three
    /// lines, and every set in the payload carries the canonical key. PLANT: an untidied key standing in its own block → RED.
    func testLogSets_keyDifferingOnlyInOrderOrCase_isTidied_sameBlock() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)
        let sink = WriteProposalSink()
        _ = try await logSets(ctx, sink, session.id.uuidString, [
            set("bench_press", "bench_press|angle=flat|equipment=barbell", reps: 5, loadKg: lbs(100)),
            set("bench_press", "bench_press|equipment=barbell|angle=flat", reps: 5, loadKg: lbs(100)),
            set("bench_press", "bench_press|Angle=Flat|Equipment=Barbell", reps: 5, loadKg: lbs(100)),
        ])

        let card = try XCTUnwrap(sink.proposals.first)
        XCTAssertEqual(card.summary, "Bench Press · Flat · Barbell\n1. 100 lbs × 5\n2. 100 lbs × 5\n3. 100 lbs × 5")
        XCTAssertEqual(try XCTUnwrap(setsPayload(card)).sets.map(\.variationKey), [benchKey, benchKey, benchKey])
    }

    // MARK: - P21 — log_sets is refused before a card exists

    /// P21a — a FINISHED workout's id: `error`, the message names log_set, NO card. PLANT: a sets card for a finished
    /// workout → RED.
    func testLogSets_finishedWorkout_error_noCard() async throws {
        let ctx = try makeContext()
        let finished = try finishedSession(ctx)
        let sink = WriteProposalSink()
        let result = try await logSets(ctx, sink, finished.id.uuidString, [
            set("bench_press", benchKey, reps: 5, loadKg: lbs(100)),
            set("bench_press", benchKey, reps: 5, loadKg: lbs(100)),
        ])

        XCTAssertEqual(result["status"] as? String, "error")
        XCTAssertTrue((result["message"] as? String ?? "").contains("log_set"), "the message names log_set — got \(result)")
        XCTAssertTrue(sink.proposals.isEmpty, "no card")
    }

    /// P21b — a session id that names no workout: `unavailable`, NO card.
    func testLogSets_unknownSession_unavailable_noCard() async throws {
        let ctx = try makeContext()
        let sink = WriteProposalSink()
        let result = try await logSets(ctx, sink, UUID().uuidString, [
            set("bench_press", benchKey, reps: 5, loadKg: lbs(100)),
            set("bench_press", benchKey, reps: 5, loadKg: lbs(100)),
        ])

        XCTAssertEqual(result["status"] as? String, "unavailable", "got \(result)")
        XCTAssertTrue(sink.proposals.isEmpty, "no card")
    }

    /// P21c — a valid bench set, then bench "bench_press|angle=flat" (a dimension missing): `rejected` with setIndex 2,
    /// exerciseId "bench_press" and the dimensions "angle" and "equipment"; NO card. PLANT: a card holding only the valid
    /// set → RED.
    func testLogSets_secondSetKeyRefused_rejectedWithDimensionsAndSetIndex2_noCard() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)
        let sink = WriteProposalSink()
        let result = try await logSets(ctx, sink, session.id.uuidString, [
            set("bench_press", benchKey, reps: 5, loadKg: lbs(100)),
            set("bench_press", "bench_press|angle=flat", reps: 5, loadKg: lbs(100)),
        ])

        XCTAssertEqual(result["status"] as? String, "rejected", "got \(result)")
        XCTAssertEqual(result["setIndex"] as? Int, 2)
        XCTAssertEqual(result["exerciseId"] as? String, "bench_press")
        let dimensions = try XCTUnwrap(result["dimensions"] as? [[String: Any]], "the dimensions")
        XCTAssertFalse(dimensions.isEmpty)
        XCTAssertEqual(Set(dimensions.compactMap { $0["key"] as? String }), ["angle", "equipment"])
        XCTAssertTrue(sink.proposals.isEmpty, "no card — not even one holding the valid set")
    }

    /// P21d — a valid set, then exerciseId "no_such_exercise": `unavailable` with setIndex 2 and the message
    /// "unknown exercise 'no_such_exercise'"; NO card.
    func testLogSets_unknownExercise_unavailableWithSetIndex_noCard() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)
        let sink = WriteProposalSink()
        let result = try await logSets(ctx, sink, session.id.uuidString, [
            set("bench_press", benchKey, reps: 5, loadKg: lbs(100)),
            set("no_such_exercise", "no_such_exercise", reps: 5, loadKg: lbs(100)),
        ])

        XCTAssertEqual(result["status"] as? String, "unavailable", "got \(result)")
        XCTAssertEqual(result["setIndex"] as? Int, 2)
        XCTAssertEqual(result["message"] as? String, "unknown exercise 'no_such_exercise'")
        XCTAssertTrue(sink.proposals.isEmpty, "no card")
    }

    // MARK: - The sets card's title and verb

    /// The recorded sets card's title is "Log these sets?" (its own, never "Log this set?") and its confirmed verb is
    /// "Logged". PLANT: a sets card under the fallback title → RED.
    func testLogSetsCard_titleIsLogTheseSets_verbIsLogged() async throws {
        let ctx = try makeContext()
        let session = try activeSession(ctx)
        let sink = WriteProposalSink()
        _ = try await logSets(ctx, sink, session.id.uuidString, [
            set("bench_press", benchKey, reps: 5, loadKg: lbs(100)),
            set("dip", "dip", reps: 8, loadKg: 0),
        ])

        let card = try XCTUnwrap(sink.proposals.first)
        XCTAssertEqual(card.command, .logSets, "sanity: the sets card")
        XCTAssertEqual(CoachCardTitle.title(for: card), "Log these sets?")
        XCTAssertEqual(CoachModel.confirmedVerb(for: .logSets), "Logged")
    }
}
