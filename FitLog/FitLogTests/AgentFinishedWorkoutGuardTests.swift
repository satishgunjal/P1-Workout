import XCTest
import SwiftData
@testable import FitLog

/// A card WITHOUT a date never changes a finished workout (operator decisions 2026-10-05 and 2026-12-01). `log_set`
/// on a finished workout, for a variation already in it, offers a DATED card (nothing stored at propose).
/// `change_set_rir` and `edit_set` on a set of a finished workout offer a DATED card, and `delete_set` on its
/// variation's only set offers none (the only-set line). Any card offered while its workout was ACTIVE and confirmed
/// after it finished is `.rejected` with the approved line, nothing written, never left pending. An ACTIVE workout's
/// sets are written exactly as before.
@MainActor
final class AgentFinishedWorkoutGuardTests: XCTestCase {

    private let finishedLine = "That workout has finished, so nothing was changed."
    private let goneLine = "That workout no longer exists, so nothing was changed."
    private let benchKey = "bench_press|angle=flat|equipment=barbell"

    // MARK: - Harness

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore(); c.setDecision(granted: true, scope: .workout); return c
    }

    private func session(_ ctx: ModelContext, status: String = "active") throws -> WorkoutSession {
        let s = WorkoutSession(dayKey: "2026-10-04", status: status)
        ctx.insert(s); try ctx.save()
        return s
    }

    @discardableResult
    private func insertSet(_ ctx: ModelContext, _ s: WorkoutSession, rir: Int? = 2) throws -> WorkoutSet {
        let set = WorkoutSet(sessionID: s.id, exerciseID: "bench_press", variationKey: benchKey,
                             externalLoadKg: 60, reps: 5, rir: rir, orderIndex: 1,
                             setKind: "working", loadMode: "external")
        ctx.insert(set); try ctx.save()
        return set
    }

    private func executor(_ ctx: ModelContext, _ sink: WriteProposalSink) -> WriteToolExecutor {
        WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))
    }

    private func result(_ raw: String) throws -> [String: Any] {
        try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any], "not JSON: \(raw)")
    }

    private func logSetJSON(_ s: WorkoutSession) -> String {
        #"{"sessionId":"\#(s.id.uuidString)","exerciseId":"bench_press","variationKey":"\#(benchKey)","reps":5,"load":60,"loadUnit":"kg"}"#
    }

    /// The three set tools, each with arguments targeting `set`.
    private func setToolCalls(_ set: WorkoutSet) -> [(name: String, json: String)] {
        let id = set.id.uuidString
        return [("change_set_rir", #"{"setId":"\#(id)","rir":0}"#),
                ("edit_set", #"{"setId":"\#(id)","reps":9}"#),
                ("delete_set", #"{"setId":"\#(id)"}"#)]
    }

    private func setCount(_ ctx: ModelContext, _ s: WorkoutSession) throws -> Int {
        let sid = s.id
        return try ctx.fetchCount(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.sessionID == sid }))
    }

    /// Confirm `proposal` through the real Coach tap and return the card's resulting state.
    private func confirmThroughCoach(_ ctx: ModelContext, _ proposal: WriteProposal) throws -> WriteProposal.State {
        let m = CoachModel(context: ctx, consent: granted(), makeProvider: { ScriptedAgentProvider(.text("")) },
                           phase: .completed, answer: "Ready.", question: "log it", pendingWrites: [proposal])
        let ex = try XCTUnwrap(m.thread.last)
        m.confirmWrite(ex.id, proposal.id)
        return try XCTUnwrap(m.thread.last?.proposals.first { $0.id == proposal.id }).state
    }

    // MARK: - log_set — PROPOSE

    /// A FINISHED workout's id (the read tools hand these out), for a variation already in it (decision 12): ONE
    /// pending card whose summary names the workout's STORED DAY (never the day of its `startedAt`), and nothing
    /// stored at propose.
    /// PLANT P1: drop the date from log_set's summary on a finished workout, or date it from `startedAt` → RED.
    func testLogSet_propose_finishedWorkout_variationInWorkout_datedCard() async throws {
        let ctx = try makeContext()
        // Built inline: stored "2026-10-04", started on another day (September 2025).
        let started = Date(timeIntervalSince1970: 1_757_600_000)
        let finished = WorkoutSession(startedAt: started, dayKey: "2026-10-04", status: "finished")
        ctx.insert(finished); try ctx.save()
        try insertSet(ctx, finished)
        let line = SessionFormatting.dateLabel(for: WorkoutDay(finished))
        let startedLine = SessionFormatting.dateLabel(started)
        let sink = WriteProposalSink()

        let r = try result(try await executor(ctx, sink).execute(name: "log_set", argumentsJSON: logSetJSON(finished)))

        XCTAssertEqual(r["status"] as? String, "awaiting_confirmation")
        XCTAssertEqual(sink.proposals.count, 1, "one card is offered for the finished workout")
        let card = try XCTUnwrap(sink.proposals.first)
        XCTAssertTrue(card.summary.hasPrefix(line + " — "),
                      "the card names the workout's stored day — got \(card.summary)")
        XCTAssertEqual(card.finishedWorkoutDate, line, "the card carries the stored-day line")
        XCTAssertFalse(card.summary.contains(startedLine), "never the day of startedAt — got \(card.summary)")
        XCTAssertFalse((card.finishedWorkoutDate ?? "").contains(startedLine), "never the day of startedAt")
        XCTAssertEqual(card.state, .pending)
        XCTAssertEqual(try setCount(ctx, finished), 1, "nothing is stored at propose")
    }

    /// A workout id that does not exist keeps today's propose behaviour: `unavailable`, no card.
    func testLogSet_propose_missingWorkout_staysUnavailable_noCard() async throws {
        let ctx = try makeContext()
        let ghost = WorkoutSession(dayKey: "2026-10-04")   // never inserted
        let sink = WriteProposalSink()

        let r = try result(try await executor(ctx, sink).execute(name: "log_set", argumentsJSON: logSetJSON(ghost)))

        XCTAssertEqual(r["status"] as? String, "unavailable")
        XCTAssertTrue((r["message"] as? String ?? "").contains(ghost.id.uuidString), "names the missing workout")
        XCTAssertTrue(sink.proposals.isEmpty)
    }

    // MARK: - log_set — CONFIRM

    /// The workout FINISHED between propose and confirm: a `.rejected` card with EXACTLY the first approved line,
    /// nothing written, the card not pending.
    /// PLANT P2: remove the active check at confirm → RED (the set is appended to the finished workout).
    func testLogSet_confirm_afterWorkoutFinished_rejectedWithFinishedLine_noWrite() async throws {
        let ctx = try makeContext()
        let s = try session(ctx)
        let sink = WriteProposalSink()
        _ = try await executor(ctx, sink).execute(name: "log_set", argumentsJSON: logSetJSON(s))
        let proposal = try XCTUnwrap(sink.proposals.first, "the active workout gets its card")

        s.status = "finished"; try ctx.save()   // finished on Today while the card waited

        XCTAssertEqual(try confirmThroughCoach(ctx, proposal), .rejected(finishedLine))
        XCTAssertEqual(try setCount(ctx, s), 0, "nothing was written to the finished workout")
    }

    /// The workout was DELETED between propose and confirm: a `.rejected` card with EXACTLY the second approved
    /// line — the card no longer stays pending behind a generic toast (the stuck-card fix).
    /// PLANT P3: remove the sessionNotFound → rejected mapping → RED (the card stays `.pending`).
    func testLogSet_confirm_afterWorkoutDeleted_rejectedWithGoneLine_notStuck() async throws {
        let ctx = try makeContext()
        let s = try session(ctx)
        let sink = WriteProposalSink()
        _ = try await executor(ctx, sink).execute(name: "log_set", argumentsJSON: logSetJSON(s))
        let proposal = try XCTUnwrap(sink.proposals.first)

        ctx.delete(s); try ctx.save()   // discarded while the card waited

        let state = try confirmThroughCoach(ctx, proposal)
        XCTAssertNotEqual(state, .pending, "the card must not stay stuck")
        XCTAssertEqual(state, .rejected(goneLine))
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSet>()), 0, "nothing was written")
    }

    /// The direct confirm function refuses a finished workout with the typed error (no write).
    func testConfirmLogSet_finishedWorkout_throwsSessionNotActive_noWrite() throws {
        let ctx = try makeContext()
        let finished = try session(ctx, status: "finished")
        let args = LogSetArgs(sessionID: finished.id.uuidString, exerciseID: "bench_press", variationKey: benchKey,
                              reps: 5, rir: nil, setKind: "working", loadKg: 60)

        XCTAssertThrowsError(try ConfirmedAgentWrite.confirmLogSet(args, context: ctx,
                                                                   executor: WriteCommandExecutor(context: ctx))) { error in
            guard case WriteResolveError.sessionNotActive = error else {
                return XCTFail("expected sessionNotActive, got \(error)")
            }
        }
        XCTAssertEqual(try setCount(ctx, finished), 0)
    }

    // MARK: - The set tools — PROPOSE

    /// Each set tool on the ONLY set of a FINISHED workout (decision 12): change_set_rir and edit_set each record ONE
    /// pending card whose summary names the workout's STORED DAY (never the day of its `startedAt`); delete_set records
    /// NO card and returns `unavailable` with the only-set line — Coach never deletes an exercise or a whole finished
    /// workout. Nothing is stored at propose.
    /// PLANT P4: drop the date from the set tools' summary, date it from `startedAt`, or drop the only-set check from
    /// delete_set → RED.
    func testSetTools_propose_setInFinishedWorkout_datedCards_onlySetNotDeleted() async throws {
        let ctx = try makeContext()
        // Built inline: stored "2026-10-04", started on another day (September 2025).
        let started = Date(timeIntervalSince1970: 1_757_600_000)
        let finished = WorkoutSession(startedAt: started, dayKey: "2026-10-04", status: "finished")
        ctx.insert(finished); try ctx.save()
        let set = try insertSet(ctx, finished, rir: 2)
        let line = SessionFormatting.dateLabel(for: WorkoutDay(finished))
        let startedLine = SessionFormatting.dateLabel(started)
        let datePrefix = line + " — "
        let onlySetLine = "That is the only Bench Press · Flat · Barbell set in that workout, so nothing was changed. "
            + "Ask Coach to delete the exercise instead."

        for call in setToolCalls(set) {
            let sink = WriteProposalSink()
            let r = try result(try await executor(ctx, sink).execute(name: call.name, argumentsJSON: call.json))
            if call.name == "delete_set" {
                XCTAssertEqual(r["status"] as? String, "unavailable", call.name)
                XCTAssertEqual(r["message"] as? String, onlySetLine, call.name)
                XCTAssertTrue(sink.proposals.isEmpty, "delete_set offers no card for a workout's only set")
            } else {
                XCTAssertEqual(r["status"] as? String, "awaiting_confirmation", call.name)
                XCTAssertEqual(sink.proposals.count, 1, "\(call.name) offers one card")
                let card = try XCTUnwrap(sink.proposals.first)
                XCTAssertTrue(card.summary.hasPrefix(datePrefix), "\(call.name) names the date — got \(card.summary)")
                XCTAssertEqual(card.finishedWorkoutDate, line, "\(call.name) carries the stored-day line")
                XCTAssertFalse(card.summary.contains(startedLine), "\(call.name) never names the day of startedAt")
                XCTAssertFalse((card.finishedWorkoutDate ?? "").contains(startedLine),
                               "\(call.name) never carries the day of startedAt")
                XCTAssertEqual(card.state, .pending, call.name)
            }
        }
        XCTAssertEqual(try setCount(ctx, finished), 1)
        XCTAssertEqual(set.rir, 2); XCTAssertEqual(set.reps, 5)
    }

    // MARK: - The set tools — CONFIRM

    /// Each set tool, proposed while the workout was active, confirmed after it FINISHED: a `.rejected` card with
    /// the first approved line, and the set unchanged (not re-RIR'd, not edited, not deleted).
    func testSetTools_confirm_afterWorkoutFinished_rejectedWithFinishedLine_setUnchanged() async throws {
        let ctx = try makeContext()
        let s = try session(ctx)
        let set = try insertSet(ctx, s, rir: 2)
        var proposals: [WriteProposal] = []
        for call in setToolCalls(set) {
            let sink = WriteProposalSink()
            _ = try await executor(ctx, sink).execute(name: call.name, argumentsJSON: call.json)
            proposals.append(try XCTUnwrap(sink.proposals.first, "\(call.name) offers a card while active"))
        }

        s.status = "finished"; try ctx.save()

        for proposal in proposals {
            XCTAssertEqual(try confirmThroughCoach(ctx, proposal), .rejected(finishedLine), "\(proposal.command)")
        }
        XCTAssertEqual(try setCount(ctx, s), 1, "the set was not deleted")
        XCTAssertEqual(set.rir, 2, "the RIR was not changed")
        XCTAssertEqual(set.reps, 5, "the set was not edited")
    }

    /// A set that is GONE keeps today's `.gone` behaviour (the workout itself is still active).
    func testSetTools_confirm_setGone_staysGone() async throws {
        let ctx = try makeContext()
        let s = try session(ctx)
        let set = try insertSet(ctx, s)
        let sink = WriteProposalSink()
        _ = try await executor(ctx, sink).execute(name: "change_set_rir", argumentsJSON: setToolCalls(set)[0].json)
        let proposal = try XCTUnwrap(sink.proposals.first)

        ctx.delete(set); try ctx.save()

        XCTAssertEqual(try confirmThroughCoach(ctx, proposal), .gone)
    }

    // MARK: - Regression — the ACTIVE workout behaves exactly as before

    func testActiveWorkout_logSet_proposeAndConfirm_writesAsBefore() async throws {
        let ctx = try makeContext()
        let s = try session(ctx)
        let sink = WriteProposalSink()
        let r = try result(try await executor(ctx, sink).execute(name: "log_set", argumentsJSON: logSetJSON(s)))
        XCTAssertEqual(r["status"] as? String, "awaiting_confirmation")
        let proposal = try XCTUnwrap(sink.proposals.first)

        guard case .confirmed = try confirmThroughCoach(ctx, proposal) else {
            return XCTFail("the active workout's set is logged")
        }
        let stored = try XCTUnwrap(try ctx.fetch(FetchDescriptor<WorkoutSet>()).first)
        XCTAssertEqual(stored.sessionID, s.id)
        XCTAssertEqual(stored.variationKey, benchKey)
        XCTAssertEqual(stored.externalLoadKg, 60)
        XCTAssertEqual(stored.orderIndex, 1)
    }

    func testActiveWorkout_setTools_proposeAndConfirm_writeAsBefore() async throws {
        let ctx = try makeContext()
        let s = try session(ctx)
        let set = try insertSet(ctx, s, rir: 2)
        let calls = setToolCalls(set)

        func proposeAndConfirm(_ call: (name: String, json: String)) async throws -> WriteProposal.State {
            let sink = WriteProposalSink()
            let raw = try await executor(ctx, sink).execute(name: call.name, argumentsJSON: call.json)
            XCTAssertEqual(try result(raw)["status"] as? String, "awaiting_confirmation", call.name)
            return try confirmThroughCoach(ctx, try XCTUnwrap(sink.proposals.first))
        }

        guard case .confirmed = try await proposeAndConfirm(calls[0]) else { return XCTFail("RIR change confirms") }
        XCTAssertEqual(set.rir, 0)
        guard case .confirmed = try await proposeAndConfirm(calls[1]) else { return XCTFail("edit confirms") }
        XCTAssertEqual(set.reps, 9)
        guard case .confirmed = try await proposeAndConfirm(calls[2]) else { return XCTFail("delete confirms") }
        XCTAssertEqual(try setCount(ctx, s), 0, "the active workout's set is deleted")
    }
}
