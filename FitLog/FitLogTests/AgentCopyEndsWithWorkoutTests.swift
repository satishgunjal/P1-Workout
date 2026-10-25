import XCTest
import SwiftData
@testable import FitLog

/// Follow-up (bk), 2026-10-06 — a Coach copy ends when its workout ends ANYWHERE. Coach's own finish, discard and
/// cancel already ended it; a workout finished or discarded on a SCREEN did not, so "Copy paused." and Continue copy
/// stayed, and after a new workout started the old copy's sets were proposed, tied and written into it. Now the copy
/// records its workout (`copySessionID`), and `endCopyIfItsWorkoutEnded` ends it through `clearCopyLedger` at five
/// entry points: the cover opening (`AppShellModel.select(.coach)`), Continue copy and Skip this set, the
/// auto-continuation, a typed message, and settle. A copy whose workout is still active is never ended.
///
/// Screen-side endings run through the REAL `WriteCommandExecutor` with origin `.userUI`, exactly as Today, the
/// finish sheet and the logger call it. No live network (LOCKED #5). Every test is CODE-level; the PLANT line names
/// the change that turns it red.
@MainActor
final class AgentCopyEndsWithWorkoutTests: XCTestCase {
    /// This test's own settings suite and recordings and safety-copy folders ((ga)): unit tests run inside the app,
    /// so the real ones are the user's on a phone.
    private var sandbox: TestSandbox!
    override func setUpWithError() throws {
        try super.setUpWithError()
        armRealStateTripwire()
        sandbox = try makeTestSandbox()
    }

    /// A write executor whose deletes use this test's own recordings folder ((ga)), never the real one.
    private func executor(_ ctx: ModelContext, _ notifier: WorkoutNotifying? = nil) -> WriteCommandExecutor {
        guard let notifier else { return WriteCommandExecutor(context: ctx, audioDirectoryOverride: sandbox.audio) }
        return WriteCommandExecutor(context: ctx, notifier: notifier, audioDirectoryOverride: sandbox.audio)
    }

    // MARK: - Harness

    @MainActor final class QueueProvider: LLMProvider {
        var scripts: [[LLMEvent]] = []
        /// Called with the 0-based index of each send, before its events stream — lets a test act mid-run.
        var onSend: ((Int) -> Void)?
        private(set) var requests: [LLMRequest] = []
        var sendCount: Int { requests.count }
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            onSend?(requests.count)
            requests.append(request)
            let events = scripts.isEmpty ? [LLMEvent.textDelta("ok"), .completed] : scripts.removeFirst()
            return AsyncThrowingStream<LLMEvent, Error> { c in
                let t = Task { for e in events { c.yield(e) }; c.finish() }
                c.onTermination = { _ in t.cancel() }
            }
        }
    }

    private let flat = "bench_press|angle=flat|equipment=barbell"
    private let outOfDate = CoachModel.copyCardOutOfDateLine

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
    private func session(_ ctx: ModelContext, _ id: UUID) throws -> WorkoutSession? {
        try ctx.fetch(FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.id == id })).first
    }
    private func lastText(_ r: LLMRequest?) -> String {
        guard let m = r?.messages.last, case .text(_, let c) = m.kind else { return "" }
        return c
    }
    private func role(_ r: LLMRequest?) -> LLMMessage.Role? {
        guard let m = r?.messages.last, case .text(let role, _) = m.kind else { return nil }
        return role
    }
    private func logSetJSON(session: UUID, _ t: CoachModel.CopyTarget) -> LLMEvent {
        var obj: [String: Any] = ["sessionId": session.uuidString, "exerciseId": t.exerciseID,
                                  "variationKey": t.variationKey, "reps": t.reps, "setKind": t.setKind]
        if let l = t.loadKg { obj["loadKg"] = l }
        if let r = t.rir { obj["rir"] = r }
        let data = try! JSONSerialization.data(withJSONObject: obj)
        return .toolCall(id: "c-\(UUID().uuidString.prefix(4))", name: "log_set",
                         argumentsJSON: String(data: data, encoding: .utf8)!)
    }

    /// A FINISHED 2-set source (bench working 60 × 5 RIR 2; dip warmup BW × 7), copied through Coach. The start's
    /// continuation answers text only, so the copy is PAUSED at set 1 with Continue copy showing.
    private func pausedCopy(_ ctx: ModelContext, _ provider: QueueProvider) async throws -> (CoachModel, UUID) {
        let src = WorkoutSession(dayKey: "2026-09-19", status: "finished")
        ctx.insert(src)
        ctx.insert(WorkoutSet(sessionID: src.id, exerciseID: "bench_press", variationKey: flat, externalLoadKg: 60,
                              reps: 5, rir: 2, orderIndex: 0, setKind: "working", loadMode: "external"))
        ctx.insert(WorkoutSet(sessionID: src.id, exerciseID: "dip", variationKey: "dip", externalLoadKg: 0,
                              reps: 7, rir: nil, orderIndex: 1, setKind: "warmup", loadMode: "bodyweight"))
        try ctx.save()
        let start = WriteProposal(command: .startSession,
                                  payload: .startSession(StartSessionArgs(sourceSessionID: src.id.uuidString)),
                                  summary: "Start workout")
        let m = CoachModel(context: ctx, consent: granted(), makeProvider: { provider },
                           phase: .completed, answer: "ok", question: "copy my last workout", pendingWrites: [start],
                           audioDirectoryOverride: sandbox.audio)
        m.confirmWrite(m.thread.last!.id, start.id)
        await wait { m.phase == .completed }
        let active = try XCTUnwrap(ConfirmedAgentWrite.activeSession(in: ctx)).id
        XCTAssertEqual(m.copySessionID, active, "precondition: the copy records the workout it writes into")
        XCTAssertTrue(m.showsContinueCopyButton, "precondition: the copy is paused")
        return (m, active)
    }

    /// The user finishes the copy's workout on a SCREEN (Today / the finish sheet) — Coach is not involved.
    private func screenFinish(_ ctx: ModelContext, _ id: UUID) throws {
        try executor(ctx).finishSession(try XCTUnwrap(try session(ctx, id)), origin: .userUI)
    }
    private func screenDiscard(_ ctx: ModelContext, _ id: UUID) throws {
        try executor(ctx).deleteSession(try XCTUnwrap(try session(ctx, id)), origin: .userUI)
    }
    private func shellOpening(_ m: CoachModel, _ ctx: ModelContext) -> AppShellModel {
        let shell = AppShellModel(makeCoach: { _ in m })
        XCTAssertTrue(shell.coach(context: ctx) === m, "precondition: the shell holds this model")
        return shell
    }
    private func assertCopyEnded(_ m: CoachModel, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(m.isCopyActive, "the copy has ended", file: file, line: line)
        XCTAssertNil(m.copySessionID, file: file, line: line)
        XCTAssertFalse(m.showsCopyPausedLine, "no paused line", file: file, line: line)
        XCTAssertFalse(m.showsContinueCopyButton, "no Continue copy", file: file, line: line)
        XCTAssertFalse(m.showsSkipSetButton, "no Skip this set", file: file, line: line)
    }

    // MARK: - The cover opening (PLANT P1: remove the check in AppShellModel.select(.coach) → RED)

    /// After a SCREEN finish, opening Coach ends the copy: the paused line and both buttons are gone. The rendering
    /// properties stay pure — before the cover opens they still report the stale state; nothing mutates on read.
    func testScreenFinish_openingCoach_endsTheCopy_pausedLineAndButtonsHidden() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await pausedCopy(ctx, provider)
        let shell = shellOpening(m, ctx)
        try screenFinish(ctx, active)
        XCTAssertTrue(m.showsCopyPausedLine, "reading copy state changes nothing (the properties are pure)")
        shell.select(.coach)
        XCTAssertTrue(shell.isCoachPresented)
        assertCopyEnded(m)
    }

    /// After a SCREEN discard — the workout is gone from the store — opening Coach ends the copy too.
    /// PLANT (P6): treat a MISSING session as still active (check only the status) → RED.
    func testScreenDiscard_openingCoach_endsTheCopy() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await pausedCopy(ctx, provider)
        let shell = shellOpening(m, ctx)
        try screenDiscard(ctx, active)
        XCTAssertNil(try session(ctx, active), "precondition: the workout is gone")
        shell.select(.coach)
        assertCopyEnded(m)
    }

    /// A tied copy card left pending before the screen finish is retired with the out-of-date line when Coach opens
    /// (through `clearCopyLedger`, the one way a copy ends) — it stays in the thread and can never write.
    func testTiedCardPendingFromBeforeAScreenFinish_isRetired() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await pausedCopy(ctx, provider)
        let before = m.thread.count
        provider.scripts = [[logSetJSON(session: active, m.copyLedger[0]), .completed], [.completed]]
        m.continueCopyTapped()
        await wait { m.phase != .running && m.thread.count > before }
        let card = try XCTUnwrap(m.thread.last?.proposals.first { $0.command == .logSet })
        XCTAssertEqual(card.copyTie?.index, 0); XCTAssertEqual(card.state, .pending)
        let shell = shellOpening(m, ctx)
        try screenFinish(ctx, active)
        shell.select(.coach)
        XCTAssertEqual(m.thread.lazy.flatMap(\.proposals).first { $0.id == card.id }?.state, .rejected(outOfDate))
        assertCopyEnded(m)
    }

    // MARK: - Continue copy after a new workout (PLANT P2: remove the check from continueCopyTapped → RED)

    /// THE CARRY-OVER: the copy's workout is finished on a screen and a NEW workout is started on Today; a Continue
    /// copy tap must not resume the old copy into it — no copy signal, no card.
    func testScreenFinish_newWorkoutOnToday_continueCopy_carriesNothingOver() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await pausedCopy(ctx, provider)
        try screenFinish(ctx, active)
        try executor(ctx).startSession(SessionFactory.newSession(in: ctx), origin: .userUI)
        let sent = provider.sendCount, threadBefore = m.thread.count
        m.continueCopyTapped()
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(provider.sendCount, sent, "no copy signal is sent")
        XCTAssertEqual(m.thread.count, threadBefore, "no copy card is made")
        assertCopyEnded(m)
    }

    /// The same, with the new workout started THROUGH COACH's write path.
    func testScreenFinish_newWorkoutThroughCoach_continueCopy_carriesNothingOver() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await pausedCopy(ctx, provider)
        try screenFinish(ctx, active)
        XCTAssertEqual(try ConfirmedAgentWrite.confirmStartSession(context: ctx, executor: executor(ctx)),
                       .started)
        let sent = provider.sendCount, threadBefore = m.thread.count
        m.continueCopyTapped()
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(provider.sendCount, sent, "no copy signal is sent")
        XCTAssertEqual(m.thread.count, threadBefore, "no copy card is made")
        assertCopyEnded(m)
    }

    // MARK: - The auto-continuation (PLANT P3: remove the check from maybeStartContinuation → RED)

    /// A NON-copy card (a weigh-in, offered while the copy ran) confirmed after a screen finish: its continuation
    /// carries no copy block.
    func testNonCopyConfirm_afterScreenFinish_continuationSendsNoCopyBlock() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await pausedCopy(ctx, provider)
        let before = m.thread.count
        provider.scripts = [[.toolCall(id: "bw", name: "log_bodyweight", argumentsJSON: "{\"weight\":80}"), .completed],
                            [.textDelta("Log it?"), .completed]]
        m.input = "log my weight, 80"; m.sendTapped()
        await wait { m.phase != .running && m.thread.count > before }
        let ex = try XCTUnwrap(m.thread.last)
        let bw = try XCTUnwrap(ex.proposals.first { $0.command == .logBodyweight })
        try screenFinish(ctx, active)
        let sent = provider.sendCount
        provider.scripts = [[.textDelta("Done."), .completed]]
        m.confirmWrite(ex.id, bw.id)
        await wait { provider.sendCount > sent && m.phase != .running }
        XCTAssertGreaterThan(provider.sendCount, sent, "the confirm fired a continuation")
        let signal = lastText(provider.requests[sent])
        XCTAssertTrue(signal.hasPrefix("CONTINUATION"), signal)
        XCTAssertFalse(signal.contains("COPYING A WORKOUT"), "no copy block — got \(signal)")
        assertCopyEnded(m)
    }

    // MARK: - A typed message (PLANT P4: remove the check from startTurn → RED)

    /// A message typed after a screen finish carries NO copy status note.
    func testTypedMessage_afterScreenFinish_carriesNoCopyStatusNote() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await pausedCopy(ctx, provider)
        try screenFinish(ctx, active)
        let sent = provider.sendCount
        provider.scripts = [[.textDelta("Hi."), .completed]]
        m.input = "how did today go?"; m.sendTapped()
        await wait { provider.sendCount > sent && m.phase != .running }
        let req = try XCTUnwrap(provider.requests.last)
        XCTAssertEqual(role(req), .user, "the user's message is last — no status note after it")
        XCTAssertFalse(req.messages.contains { if case .text(_, let c) = $0.kind { return c.contains("COPY STATUS") }; return false })
        assertCopyEnded(m)
    }

    // MARK: - Settle (PLANT P5: remove the check from settle → RED)

    /// A run that STARTED while the copy's workout was active and SETTLES after a screen finish: its new tied card is
    /// retired as the run settles, never left live for a workout that has ended.
    func testRunThatSettlesAfterAScreenFinish_retiresItsNewTiedCard() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await pausedCopy(ctx, provider)
        let before = m.thread.count
        let base = provider.sendCount
        provider.scripts = [[logSetJSON(session: active, m.copyLedger[0]), .completed], [.completed]]
        // After the tool has proposed the card (the run's SECOND request), the user finishes on a screen.
        provider.onSend = { i in
            guard i == base + 1,
                  let s = try? ctx.fetch(FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.id == active })).first
            else { return }
            try? WriteCommandExecutor(context: ctx).finishSession(s, origin: .userUI)
        }
        m.continueCopyTapped()
        await wait { m.phase != .running && m.thread.count > before }
        XCTAssertEqual(try session(ctx, active)?.status, "finished", "precondition: the workout ended mid-run")
        let card = try XCTUnwrap(m.thread.last?.proposals.first { $0.command == .logSet })
        XCTAssertEqual(card.copyTie?.index, 0, "precondition: the card was made for the copy")
        XCTAssertEqual(card.state, .rejected(outOfDate), "retired as the run settled")
        assertCopyEnded(m)
    }

    // MARK: - REGRESSION: an ACTIVE workout's copy is never ended, at any call site

    func testWhileTheWorkoutIsActive_theCheckEndsNothing_atEveryCallSite() async throws {
        let ctx = try makeContext(); let provider = QueueProvider()
        let (m, active) = try await pausedCopy(ctx, provider)
        let copy = m.copyID
        func stillActive(_ site: String, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(m.isCopyActive, "\(site): the copy is still active", file: file, line: line)
            XCTAssertEqual(m.copyID, copy, "\(site): the same copy", file: file, line: line)
            XCTAssertEqual(m.copySessionID, active, "\(site): the same workout", file: file, line: line)
        }
        // (a) the cover opening
        let shell = shellOpening(m, ctx)
        shell.select(.coach); stillActive("cover")
        XCTAssertTrue(m.showsContinueCopyButton, "cover: still paused, Continue copy showing")
        // (b) Continue copy → a continuation for set 1 (and (e) its settle)
        var before = m.thread.count
        provider.scripts = [[logSetJSON(session: active, m.copyLedger[0]), .completed], [.completed]]
        m.continueCopyTapped()
        await wait { m.phase != .running && m.thread.count > before }
        stillActive("continue copy + settle")
        let ex = try XCTUnwrap(m.thread.last)
        let card = try XCTUnwrap(ex.proposals.first { $0.command == .logSet })
        XCTAssertEqual(card.state, .pending, "settle: the copy's card stays live")
        // (c) the auto-continuation after confirming it
        let sent = provider.sendCount
        provider.scripts = [[.completed]]
        m.confirmWrite(ex.id, card.id)
        await wait { provider.sendCount > sent && m.phase != .running }
        stillActive("auto-continuation")
        XCTAssertEqual(m.copyPointer, 1)
        XCTAssertTrue(lastText(provider.requests[sent]).contains("COPYING A WORKOUT"), "the continuation keeps its copy block")
        // (d) a typed message still carries the status note
        provider.scripts = [[.textDelta("Going well."), .completed]]
        let sent2 = provider.sendCount
        m.input = "how is it going?"; m.sendTapped()
        await wait { provider.sendCount > sent2 && m.phase != .running }
        stillActive("typed message")
        XCTAssertTrue(lastText(provider.requests.last).hasPrefix("COPY STATUS"), "the status note is still sent")
        // Skip this set (b, the second button) — at a copyable set it is a no-op, and never ends the copy
        before = m.thread.count
        m.skipSetTapped(); stillActive("skip")
        XCTAssertEqual(m.thread.count, before)
    }
}
