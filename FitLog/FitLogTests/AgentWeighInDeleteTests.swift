import XCTest
import SwiftData
@testable import FitLog

/// Feature "coach-figures-from-the-app", slice 8 — THE WEIGH-IN DELETE (P29, P30, P31; decisions 32–35;
/// docs/features/agent-layer.md "The tools", coach.md "Confirmation cards"). Every card is recorded by the REAL handler
/// (`AgentWeighInDeleteTool.execute`, or `delete_weigh_in` through `WriteToolExecutor.execute`), placed in a `CoachModel`
/// through `pendingWrites:` and confirmed with `CoachModel.confirmWrite`. "The store" is read through a fresh
/// `ModelContext` on the same container, which sees saved data only.
///
/// The handler runs on an injected zone (America/New_York), locale (en_US_POSIX), clock (2026-12-29 12:00 local) and
/// display unit, so nothing reads the machine. The expected time of day is built by the test's own DateFormatter (short
/// time, the zone, en_US_POSIX), never typed by hand; the weight and the date are literals.
///
/// NO live network (LOCKED #5) — a queue-scripted provider answers the continuation a Confirm starts.
@MainActor
final class AgentWeighInDeleteTests: XCTestCase {
    /// This test's own settings suite and recordings and safety-copy folders ((ga)): unit tests run inside the app,
    /// so the real ones are the user's on a phone.
    private var sandbox: TestSandbox!
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
    }

    // MARK: - Harness

    @MainActor final class QueueProvider: LLMProvider {
        var scripts: [[LLMEvent]] = []
        private(set) var requests: [LLMRequest] = []
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            let events = scripts.isEmpty ? [LLMEvent.textDelta("ok"), .completed] : scripts.removeFirst()
            return AsyncThrowingStream<LLMEvent, Error> { c in
                let t = Task { for e in events { c.yield(e) }; c.finish() }
                c.onTermination = { _ in t.cancel() }
            }
        }
    }

    private struct SaveFault: Error {}

    private let zoneID = "America/New_York"
    private let goneLine = "That weigh-in no longer exists, so nothing was changed."
    private let permanentLine = "This weigh-in will be permanently deleted. This cannot be undone."
    private let decision35Description = "Prepare to DELETE ONE weigh-in. This does NOT write — it shows the user a red confirmation card that names the weigh-in's weight, date and time and says it cannot be undone; they must tap to apply. Read the weigh-ins with get_body_weight first and pass that entry's `id` as entryId; never guess an id and never show one to the user. One weigh-in per call. When more than one weigh-in could be meant, ASK which one first. A workout keeps the body weight it stored when it started, so deleting a weigh-in does NOT change the volume of a workout already logged: say so when the user expects it to."

    private var zone: TimeZone { TimeZone(identifier: zoneID) ?? .gmt }
    private var locale: Locale { Locale(identifier: "en_US_POSIX") }

    /// A moment given in the test's zone (America/New_York).
    private func local(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        return calendar.date(from: parts) ?? Date(timeIntervalSince1970: 0)
    }

    private var now: Date { local(2026, 12, 29, 12, 0) }
    /// The target weigh-in's moment: 2026-12-21 07:42 local (a Monday).
    private var targetAt: Date { local(2026, 12, 21, 7, 42) }

    /// The expected short time of `date`: short time, the test's zone, en_US_POSIX.
    private func expectedTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        formatter.timeZone = zone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: date)
    }

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }
    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore(); c.setDecision(granted: true, scope: .workout); return c
    }
    private func wait(_ seconds: Double = 5, until cond: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline { if cond() { return }; try? await Task.sleep(nanoseconds: 20_000_000) }
    }

    /// A weigh-in, saved.
    @discardableResult
    private func weighIn(_ ctx: ModelContext, _ kg: Double, at date: Date) throws -> BodyweightEntry {
        let entry = BodyweightEntry(weightKg: kg, loggedAt: date)
        ctx.insert(entry); try ctx.save()
        return entry
    }

    /// The target (80.5 kg, 2026-12-21 07:42) and two others (81.0 kg on Dec 10, 79.8 kg on Dec 27), all saved.
    private func threeWeighIns(_ ctx: ModelContext) throws -> (target: BodyweightEntry, others: [BodyweightEntry]) {
        let target = try weighIn(ctx, 80.5, at: targetAt)
        let older = try weighIn(ctx, 81.0, at: local(2026, 12, 10, 8, 5))
        let newer = try weighIn(ctx, 79.8, at: local(2026, 12, 27, 6, 55))
        return (target, [older, newer])
    }

    /// The handler, on the test's zone, locale and clock; returns its result and the sink.
    private func propose(_ ctx: ModelContext, _ args: [String: Any], unit: String = "kg")
        -> (result: [String: Any], sink: WriteProposalSink) {
        let sink = WriteProposalSink()
        let raw = AgentWeighInDeleteTool.execute(args, context: ctx, sink: sink, displayUnit: unit,
                                                 timeZone: zone, locale: locale, now: now)
        let result = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any] ?? [:]
        return (result, sink)
    }

    /// The ONE card the real handler records for `entry`.
    private func makeCard(_ ctx: ModelContext, for entry: BodyweightEntry, unit: String = "kg") throws -> WriteProposal {
        let made = propose(ctx, ["entryId": entry.id.uuidString], unit: unit)
        XCTAssertEqual(made.sink.proposals.count, 1, "one card — got \(made.result)")
        return try XCTUnwrap(made.sink.proposals.first, "the real handler offered a card — got \(made.result)")
    }

    /// A model with `proposals` pending in one settled exchange.
    private func model(_ ctx: ModelContext, _ proposals: [WriteProposal]) -> CoachModel {
        let provider = QueueProvider()
        return CoachModel(context: ctx, consent: granted(), makeProvider: { provider }, phase: .completed,
                          answer: "Here is what would be deleted — confirm below.", question: "delete that weigh-in",
                          pendingWrites: proposals, audioDirectoryOverride: sandbox.audio)
    }

    /// Confirm `proposal`; waits for any continuation it starts to settle.
    private func confirm(_ m: CoachModel, _ proposal: WriteProposal) async throws {
        let exchange = try XCTUnwrap(m.thread.first { $0.proposals.contains { $0.id == proposal.id } })
        m.confirmWrite(exchange.id, proposal.id)
        await wait { m.phase != .running }
    }

    private func state(_ m: CoachModel, _ id: UUID) -> WriteProposal.State? {
        m.thread.lazy.flatMap(\.proposals).first { $0.id == id }?.state
    }

    /// The ids of every weigh-in in the store (a fresh context: saved data only).
    private func storedIDs(_ ctx: ModelContext) throws -> Set<UUID> {
        Set(try ModelContext(ctx.container).fetch(FetchDescriptor<BodyweightEntry>()).map(\.id))
    }

    // MARK: - P29 — the card's words

    /// P29 — for a stored weigh-in the real handler records exactly ONE pending card, titled "Delete this weigh-in?",
    /// judged red, whose text is exactly decision 32's two lines; the result is `awaiting_confirmation`; nothing is
    /// deleted. PLANT: one character off in either line, or a title that is not red → RED.
    func testDeleteWeighIn_storedEntry_recordsOneRedCard_exactTitleAndTwoLines_storesNothing() throws {
        let ctx = try makeContext()
        let target = try weighIn(ctx, 80.5, at: targetAt)
        let other = try weighIn(ctx, 81.0, at: local(2026, 12, 10, 8, 5))

        let made = propose(ctx, ["entryId": target.id.uuidString])

        XCTAssertEqual(made.sink.proposals.count, 1, "exactly one card")
        let card = try XCTUnwrap(made.sink.proposals.first)
        XCTAssertEqual(card.state, .pending)
        XCTAssertEqual(card.command, .deleteBodyweightEntries)
        let title = CoachCardTitle.title(for: card)
        XCTAssertEqual(title, "Delete this weigh-in?")
        XCTAssertTrue(CoachCardLook.isDestructive(title: title), "the card is red")
        let expected = "80.5 kg · Mon · Dec 21 · " + expectedTime(targetAt) + "\n" + permanentLine
        XCTAssertEqual(card.summary, expected)
        XCTAssertEqual(card.summary.components(separatedBy: "\n").count, 2, "exactly two lines")
        XCTAssertEqual(made.result["status"] as? String, "awaiting_confirmation")
        XCTAssertEqual(made.result["summary"] as? String, expected)
        XCTAssertEqual(try storedIDs(ctx), [target.id, other.id], "both weigh-ins are still stored")
    }

    /// P29 — the weight is in the display unit (80.5 kg → "177.5 lbs") and a weigh-in of another year carries the year
    /// ("Sun · Dec 21, 2025"). PLANT: the kg figure under lbs, or no year → RED.
    func testDeleteWeighIn_lbsAndLastYear_weightInDisplayUnit_dateCarriesTheYear() throws {
        let ctx = try makeContext()
        let lastYear = local(2025, 12, 21, 7, 42)
        let entry = try weighIn(ctx, 80.5, at: lastYear)

        let card = try makeCard(ctx, for: entry, unit: "lbs")

        let lines = card.summary.components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines.first, "177.5 lbs · Sun · Dec 21, 2025 · " + expectedTime(lastYear))
        XCTAssertEqual(lines.last, permanentLine)
    }

    /// P29 — the line after Confirm comes from the ONE pure function `CoachView` reads: exactly "Deleted — weigh-in: "
    /// and the card's three parts; nil for a card that is not a weigh-in delete. PLANT: a line built from another verb,
    /// or a value for another card → RED.
    func testConfirmedLine_isDeletedWeighInWithTheSameThreeParts() throws {
        let ctx = try makeContext()
        let target = try weighIn(ctx, 80.5, at: targetAt)
        let card = try makeCard(ctx, for: target)

        XCTAssertEqual(AgentWeighInDeleteWords.confirmedLine(for: card),
                       "Deleted — weigh-in: 80.5 kg · Mon · Dec 21 · " + expectedTime(targetAt))
        let logCard = WriteProposal(command: .logBodyweight, payload: .logBodyweight(LogBodyweightArgs(weightKg: 80.5)),
                                    summary: "Add weigh-in: 80.5 kg · now")
        XCTAssertNil(AgentWeighInDeleteWords.confirmedLine(for: logCard), "another card keeps its usual line")
    }

    /// P29 — `delete_weigh_in` is dispatched by `WriteToolExecutor.execute`: one pending card titled "Delete this
    /// weigh-in?" with the command `deleteBodyweightEntries`. PLANT: a dispatch line that is missing → RED.
    func testExecute_deleteWeighIn_isDispatched_recordsTheRedCard() async throws {
        let ctx = try makeContext()
        let target = try weighIn(ctx, 80.5, at: targetAt)
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))

        let out = try await exec.execute(name: "delete_weigh_in", argumentsJSON: #"{"entryId":"\#(target.id.uuidString)"}"#)

        XCTAssertEqual(sink.proposals.count, 1, "one card — got \(out)")
        let card = try XCTUnwrap(sink.proposals.first)
        XCTAssertEqual(card.state, .pending)
        XCTAssertEqual(card.command, .deleteBodyweightEntries)
        XCTAssertEqual(CoachCardTitle.title(for: card), "Delete this weigh-in?")
    }

    // MARK: - P30 — Confirm deletes that one weigh-in

    /// P30 — Confirm ends the card `.confirmed(verb: "Deleted")`; the target is gone from the store and every other
    /// weigh-in is still stored. PLANT: a Confirm that deletes every weigh-in, or none → RED.
    func testConfirm_deletesThatWeighInOnly_everyOtherStored() async throws {
        let ctx = try makeContext()
        let (target, others) = try threeWeighIns(ctx)
        let card = try makeCard(ctx, for: target)
        let m = model(ctx, [card])

        try await confirm(m, card)

        XCTAssertEqual(state(m, card.id), .confirmed(verb: "Deleted"))
        let stored = try storedIDs(ctx)
        XCTAssertFalse(stored.contains(target.id), "the target is gone")
        XCTAssertEqual(stored, Set(others.map(\.id)), "every other weigh-in is still stored")
    }

    /// P30 — the executor's weigh-in delete from Coach's path (`.agent`) without the token throws
    /// `WriteGateError.confirmationRequired` and deletes nothing. PLANT: a delete that needs no token → RED.
    func testExecutorDelete_agentOriginWithoutToken_throws_deletesNothing() throws {
        let ctx = try makeContext()
        let entry = try weighIn(ctx, 80.5, at: targetAt)

        XCTAssertThrowsError(try WriteCommandExecutor(context: ctx).deleteBodyweightEntries([entry], origin: .agent)) { error in
            guard case WriteGateError.confirmationRequired(let command) = error else {
                return XCTFail("expected confirmationRequired — got \(error)")
            }
            XCTAssertEqual(command, .deleteBodyweightEntries)
        }
        try ctx.save()
        XCTAssertEqual(try storedIDs(ctx), [entry.id], "the weigh-in is still stored")
    }

    // MARK: - P31 — a weigh-in that is gone

    /// P31 — an `entryId` that names no stored weigh-in (a random UUID, or not a UUID) answers `unavailable` with exactly
    /// decision 33's line and records no card. PLANT: a card for an unknown id → RED.
    func testUnknownEntryId_unavailable_exactLine_noCard() throws {
        let ctx = try makeContext()
        try weighIn(ctx, 80.5, at: targetAt)

        for id in [UUID().uuidString, "not-a-uuid"] {
            let made = propose(ctx, ["entryId": id])
            XCTAssertEqual(made.result["status"] as? String, "unavailable", "for \(id)")
            XCTAssertEqual(made.result["message"] as? String, goneLine, "for \(id)")
            XCTAssertTrue(made.sink.proposals.isEmpty, "no card for \(id)")
        }
    }

    /// Decision 33 — a missing or empty `entryId` answers `error` and records no card.
    func testMissingOrEmptyEntryId_error_noCard() throws {
        let ctx = try makeContext()
        try weighIn(ctx, 80.5, at: targetAt)

        let cases: [[String: Any]] = [[:], ["entryId": ""]]
        for args in cases {
            let made = propose(ctx, args)
            XCTAssertEqual(made.result["status"] as? String, "error", "for \(args)")
            XCTAssertTrue(made.sink.proposals.isEmpty, "no card for \(args)")
        }
    }

    /// P31 — a weigh-in deleted after its card was made (in the Analytics log, `.userUI`) turns the card
    /// `.rejected` with exactly the gone line at Confirm, never `.confirmed`, and no other weigh-in is deleted. PLANT: a
    /// Confirm that reports the delete as done → RED.
    func testWeighInDeletedAfterCard_confirmRefusesWithTheLine_noOtherDeleted() async throws {
        let ctx = try makeContext()
        let (target, others) = try threeWeighIns(ctx)
        let card = try makeCard(ctx, for: target)
        try WriteCommandExecutor(context: ctx).deleteBodyweightEntries([target], origin: .userUI)
        let m = model(ctx, [card])

        try await confirm(m, card)

        XCTAssertEqual(state(m, card.id), .rejected(goneLine))
        XCTAssertNotEqual(state(m, card.id), .confirmed(verb: "Deleted"), "never reported as done")
        XCTAssertEqual(try storedIDs(ctx), Set(others.map(\.id)), "no other weigh-in is deleted")
    }

    // MARK: - Decision 34 — a failed save at Confirm

    /// Decision 34 — the confirm's save throws: the card stays `.pending`, the toast reads exactly "Couldn't delete the
    /// weigh-in — please try again", and the weigh-in is still stored, also after a later save. PLANT: a "Couldn't save
    /// the weigh-in" toast, or a delete left pending → RED.
    func testConfirm_saveFails_cardStaysPending_toastCouldntDelete_weighInStored() async throws {
        let ctx = try makeContext()
        let (target, others) = try threeWeighIns(ctx)
        let card = try makeCard(ctx, for: target)
        let m = model(ctx, [card])
        m.batchConfirmSaveFault = { throw SaveFault() }
        let token = ErrorReporter.shared.token

        try await confirm(m, card)

        XCTAssertEqual(state(m, card.id), .pending, "the card stays pending")
        XCTAssertEqual(ErrorReporter.shared.token, token + 1, "one toast")
        XCTAssertEqual(ErrorReporter.shared.message, "Couldn't delete the weigh-in — please try again")
        XCTAssertEqual(try storedIDs(ctx), Set([target.id] + others.map(\.id)), "the weigh-in is still stored")
        try ctx.save()   // a later save deletes nothing
        XCTAssertTrue(try storedIDs(ctx).contains(target.id), "still stored after a later save")
    }

    // MARK: - Decision 35 — the two descriptions

    /// Decision 35 — `delete_weigh_in`'s description is decision 35's text exactly; its schema requires exactly
    /// ["entryId"]; `log_bodyweight`'s description points to it and no longer says a weigh-in cannot be deleted.
    /// STRING-LEVEL ONLY — whether Coach asks which weigh-in is meant is model behaviour, proven on device. PLANT: a
    /// word changed, or the old log_bodyweight clause kept → RED.
    func testDescriptions_deleteWeighInExact_logBodyweightPointsToIt_entryIdRequired() throws {
        let ctx = try makeContext()
        let schemas = WriteToolExecutor(context: ctx, sink: WriteProposalSink(),
                                        displayUnitProvider: FixedDisplayUnitProvider("kg")).schemas
        let delete = try XCTUnwrap(schemas.first { $0.name == "delete_weigh_in" }, "delete_weigh_in is offered")
        XCTAssertEqual(delete.description, decision35Description)
        let parameters = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(delete.parametersJSON.utf8)) as? [String: Any])
        XCTAssertEqual(parameters["required"] as? [String], ["entryId"])
        let properties = try XCTUnwrap(parameters["properties"] as? [String: Any])
        XCTAssertEqual(Array(properties.keys), ["entryId"], "entryId is the only parameter")
        XCTAssertEqual(parameters["additionalProperties"] as? Bool, false)

        let log = try XCTUnwrap(schemas.first { $0.name == "log_bodyweight" }, "log_bodyweight is offered")
        XCTAssertTrue(log.description.contains(
            "you CANNOT backdate, and you cannot edit a past weigh-in; to delete one use delete_weigh_in."))
        XCTAssertFalse(log.description.contains("cannot edit or delete a past weigh-in here"))
    }
}
