import XCTest
import SwiftData
@testable import FitLog

/// Phase 5.2 Build 2b — Coach runs a real turn. NO live network (LOCKED #5): a scripted stub provider
/// throughout. Two assertions here are the reason this build exists:
///   1. a running turn SURVIVES the cover being dismissed (L17), and
///   2. the conversation window actually REACHES the provider (L10) — the failure mode that would
///      otherwise be silent, because an empty history is legitimate for the note-analysis card.
@MainActor
final class CoachTurnTests: XCTestCase {

    // MARK: - Stubs

    /// Records every request it is sent, so the history threading can be inspected.
    @MainActor private final class RecordingProvider: LLMProvider {
        private let text: String
        private let stall: Bool
        private(set) var requests: [LLMRequest] = []
        private(set) var sendCount = 0

        init(text: String = "Answer.", stall: Bool = false) { self.text = text; self.stall = stall }

        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            sendCount += 1
            let text = self.text, stall = self.stall
            return AsyncThrowingStream<LLMEvent, Error> { continuation in
                let task = Task {
                    continuation.yield(.textDelta(text))
                    if stall {
                        try? await Task.sleep(nanoseconds: 60_000_000_000)   // hang → stays running
                    }
                    continuation.yield(.usage(inputTokens: 10, outputTokens: 5, reasoningTokens: 0))
                    continuation.yield(.completed)
                    continuation.finish()
                }
                continuation.onTermination = { _ in task.cancel() }
            }
        }
    }

    // MARK: - Harness

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func granted() -> InMemoryAgentConsentStore {
        let c = InMemoryAgentConsentStore(); c.setDecision(granted: true, scope: .workout); return c
    }

    private func model(_ ctx: ModelContext, provider: LLMProvider,
                       consent: AgentConsentStore? = nil) -> CoachModel {
        CoachModel(context: ctx, consent: consent ?? granted(), makeProvider: { provider })
    }

    /// Poll the main actor until `condition` holds or the budget runs out.
    private func wait(_ seconds: Double = 5, until condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    private func text(_ m: LLMMessage) -> String {
        if case .text(_, let content) = m.kind { return content }
        return ""
    }
    private func kind(_ m: LLMMessage) -> String {
        switch m.kind {
        case .text(let role, _): return "text:\(role.rawValue)"
        case .functionCall: return "functionCall"
        case .toolResult: return "toolResult"
        }
    }

    // MARK: - 1. L17 — a running turn survives the cover being dismissed

    /// The model is owned ABOVE the cover, so dismissing the cover must not touch the turn. The cover
    /// is a `View`; a unit test cannot dismiss one — but it can prove the property that matters: the
    /// turn runs to completion with NO view in existence at all, and the answer is on the model
    /// afterwards, ready for whatever re-presents it.
    func testTurnSurvivesWithNoViewAtAll_andCompletes() async throws {
        let ctx = try makeContext()
        let provider = RecordingProvider(text: "Squat volume is up 8%.")
        let m = model(ctx, provider: provider)

        m.input = "how did last week go?"
        m.sendTapped()
        XCTAssertEqual(m.phase, .running, "the turn started")

        // Nothing holds a view. If the turn were owned by one, this is where it would die.
        await wait { m.phase == .completed }

        XCTAssertEqual(m.phase, .completed, "the turn completed without any view retaining it")
        // Build 2c: a settled answer lives in the THREAD, not in `answer` — `answer` is only the
        // in-flight streaming buffer now. The property being asserted moved; the guarantee did not.
        XCTAssertEqual(m.thread.last?.answer, "Squat volume is up 8%.",
                       "the answer is on the model, ready to re-present")
        XCTAssertEqual(m.answer, "", "and is no longer a floating current value")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 1)
    }

    /// The shell hands out the SAME model every time, which is what makes re-presenting the cover
    /// re-attach to a turn already in flight instead of showing a fresh, empty surface.
    func testShellReturnsTheSameCoachModel_soReopeningReattaches() throws {
        let ctx = try makeContext()
        let shell = AppShellModel()
        let first = shell.coach(context: ctx)
        let second = shell.coach(context: ctx)
        XCTAssertTrue(first === second, "re-presenting the cover must not create a second model")
    }

    // MARK: - 2. L10 — the conversation window actually reaches the provider

    /// THE load-bearing assertion of this build. A second turn's request must carry the first turn's
    /// user text AND answer text — and must carry NO `.functionCall` / `.toolResult` from it (L10b:
    /// past exchanges are TEXT ONLY, because a stale tool figure is indistinguishable from a fresh one).
    ///
    /// If Coach's loop were built directly instead of through `AgentLoop.live`, history would be the
    /// empty default and this test is the only thing that would notice.
    func testSecondTurn_carriesFirstTurnsTextOnly_noToolMessages() async throws {
        let ctx = try makeContext()
        let provider = RecordingProvider(text: "First answer.")
        let m = model(ctx, provider: provider)

        m.input = "first question"
        m.sendTapped()
        await wait { m.phase == .completed }
        XCTAssertEqual(m.phase, .completed)

        m.input = "second question"
        m.sendTapped()
        await wait { m.phase == .completed }
        XCTAssertEqual(m.phase, .completed)

        let requests = provider.requests
        XCTAssertEqual(requests.count, 2, "two turns, two provider rounds")

        let second = requests[1].messages
        XCTAssertEqual(kind(second.first!), "text:system",
                       "the system prompt (Build 10a) leads the SECOND turn too, not just the first")
        let texts = second.map(text)
        XCTAssertTrue(texts.contains("first question"), "the prior turn's USER text is sent: \(texts)")
        XCTAssertTrue(texts.contains("First answer."), "the prior turn's ANSWER text is sent: \(texts)")
        XCTAssertEqual(texts.last, "second question", "the current message is last")

        let kinds = second.map(kind)
        XCTAssertFalse(kinds.contains("functionCall"),
                       "a past turn's tool CALL must never be resent (L10b): \(kinds)")
        XCTAssertFalse(kinds.contains("toolResult"),
                       "a past turn's tool RESULT must never be resent — it is a stale figure: \(kinds)")
    }

    /// And the first turn carries no history, because there is none yet.
    func testFirstTurn_carriesOnlyTheCurrentMessage() async throws {
        let ctx = try makeContext()
        let provider = RecordingProvider()
        let m = model(ctx, provider: provider)

        m.input = "only me"
        m.sendTapped()
        await wait { m.phase == .completed }

        let requests = provider.requests
        let messages = try XCTUnwrap(requests.first).messages
        // Component #11 (Slice 3a): the live path injects the ambient active-session block as a SECOND system
        // message at index 1 (here the "no session" line). Item 2 (2026-09-24): a THIRD system message — the
        // per-turn DATE ANCHOR — rides at index 2, after the block, before the current message. The exact
        // 4-message SHAPE is pinned (count, kinds, block at index 1, "only me" last); index 2 is asserted by
        // ROLE + FORMAT (yyyy-MM-dd (Weekday) + the rule text), NOT a specific date — the live path (CoachModel
        // → AgentLoop.live) uses the real clock and `live` exposes no injectable `now` without a production
        // change, so a date-specific assertion would flake at midnight rollover. The EXACT anchor string is
        // pinned by the direct-AgentLoop tests that control `now` (AgentLoopBoundsTests), so no coverage is lost.
        XCTAssertEqual(messages.count, 4, "system prompt, active-session block, date anchor, current message")
        XCTAssertEqual(kind(messages[0]), "text:system")
        XCTAssertEqual(text(messages[0]), CoachSystemPrompt.text + "\n\n" + AgentThings.block,
                       "index 0 is the system prompt, then the app's-things block")
        XCTAssertEqual(kind(messages[1]), "text:system")
        XCTAssertEqual(text(messages[1]), "No active workout session.", "index 1 is the active-session block")
        XCTAssertEqual(kind(messages[2]), "text:system", "index 2 is the per-turn date anchor (a system message)")
        // coach-scope-12 (2026-09-29): the date anchor now carries ONLY the per-turn datum; the relative-day RULE
        // moved to the cached base prompt (referencing this "Today is" message). Pin the anchor is date-ONLY…
        XCTAssertNotNil(text(messages[2]).range(of: #"^Today is \d{4}-\d{2}-\d{2} \([A-Za-z]+\)\.$"#,
                                                options: .regularExpression),
                        "the anchor states today's date as yyyy-MM-dd (Weekday) and nothing else")
        XCTAssertFalse(text(messages[2]).contains("Resolve any relative day"),
                       "the relative-day rule is NOT in the anchor anymore — it lives in the base prompt")
        // …and pin the rule is now in the base system prompt (index 0), so nothing was lost.
        XCTAssertTrue(text(messages[0]).contains("Do not resolve a relative day yourself.")
                        && text(messages[0]).contains("pass their words to find_workouts")
                        && text(messages[0]).contains("do not guess the current date"),
                      "the base prompt carries the relative-day rule")
        XCTAssertEqual(kind(messages[3]), "text:user")
        XCTAssertEqual(text(messages[3]), "only me", "the current message is last")
    }

    // MARK: - 2b. The rendered thread (L8) — and it must agree with the history provider

    @discardableResult
    private func insertTurn(_ ctx: ModelContext, _ minutesAgo: Int,
                            _ q: String, _ a: String,
                            _ status: AgentTurnStatus = .completed) -> AgentTurn {
        let t = AgentTurn(createdAt: Date().addingTimeInterval(-Double(minutesAgo) * 60),
                          userText: q, responseText: a, status: status,
                          modelId: "m", reasoningEffort: "low", promptVersion: "v2")
        ctx.insert(t); try? ctx.save(); return t
    }

    func testThreadRendersOldestFirst() throws {
        let ctx = try makeContext()
        insertTurn(ctx, 30, "oldest q", "oldest a")
        insertTurn(ctx, 20, "middle q", "middle a")
        insertTurn(ctx, 10, "newest q", "newest a")

        let m = model(ctx, provider: RecordingProvider())

        XCTAssertEqual(m.thread.map(\.userText), ["oldest q", "middle q", "newest q"],
                       "oldest at the top, newest at the bottom")
        XCTAssertEqual(m.thread.map(\.answer), ["oldest a", "middle a", "newest a"])
    }

    /// The screen and the prompt must agree on which turns exist. `StoreConversationHistory` includes a
    /// turn when `responseText` is non-empty, whatever its status; the thread applies the same rule, so
    /// a failed turn the user saw no answer for is absent from BOTH.
    func testThreadExcludesEmptyResponseText_matchingTheHistoryProvider() throws {
        let ctx = try makeContext()
        insertTurn(ctx, 30, "answered", "here you go")
        insertTurn(ctx, 20, "failed one", "", .failed)
        insertTurn(ctx, 10, "cancelled but partial", "partial…", .cancelled)

        let m = model(ctx, provider: RecordingProvider())
        let history = StoreConversationHistory(context: ctx).priorExchanges(limit: 10)
        let historyTexts = history.compactMap { msg -> String? in
            if case .text(_, let c) = msg.kind { return c }
            return nil
        }

        XCTAssertEqual(m.thread.count, 2, "the answer-less turn is not rendered")
        XCTAssertFalse(m.thread.contains { $0.userText == "failed one" })
        XCTAssertTrue(m.thread.contains { $0.answer == "partial…" },
                      "a cancelled turn's partial text IS shown — the user read it")
        // The agreement itself:
        for exchange in m.thread {
            XCTAssertTrue(historyTexts.contains(exchange.userText),
                          "every rendered turn is also sent to the model: \(exchange.userText)")
        }
        XCTAssertFalse(historyTexts.contains("failed one"),
                       "and the one the screen hides is hidden from the model too")
    }

    func testASettledTurnJoinsTheThread() async throws {
        let ctx = try makeContext()
        let m = model(ctx, provider: RecordingProvider(text: "Fresh answer."))
        XCTAssertTrue(m.thread.isEmpty)

        m.input = "a new question"
        m.sendTapped()
        XCTAssertEqual(m.pendingUserText, "a new question", "the question shows while the turn runs")
        await wait { m.phase == .completed }

        XCTAssertEqual(m.thread.count, 1, "the settled turn joined the thread")
        XCTAssertEqual(m.thread.last?.userText, "a new question")
        XCTAssertEqual(m.thread.last?.answer, "Fresh answer.")
        XCTAssertNil(m.pendingUserText, "and stopped being the in-flight turn")
        XCTAssertEqual(m.answer, "", "the answer is no longer a floating current value")
    }

    /// REGRESSION: removing the note-analysis card changed nothing about what reaches the model. The
    /// window still comes from the turn log via `StoreConversationHistory`.
    func testHistoryProviderStillSuppliesTheWindow_afterCardRemoval() throws {
        let ctx = try makeContext()
        for n in stride(from: 12, through: 1, by: -1) {
            insertTurn(ctx, n, "q\(n)", "a\(n)")
        }
        let messages = StoreConversationHistory(context: ctx).priorExchanges(limit: 10)
        XCTAssertEqual(messages.count, 20, "10 exchanges × 2 messages, unchanged by the card's removal")
        let texts = messages.compactMap { msg -> String? in
            if case .text(_, let c) = msg.kind { return c }
            return nil
        }
        XCTAssertEqual(texts.first, "q10", "still the 10-exchange window, oldest-first")
        XCTAssertEqual(texts.last, "a1")
    }

    /// The thread is deliberately UNBOUNDED while the prompt window is 10 — the user may scroll back
    /// further than the model receives.
    func testThreadShowsMoreThanTheModelReceives() throws {
        let ctx = try makeContext()
        for n in stride(from: 14, through: 1, by: -1) { insertTurn(ctx, n, "q\(n)", "a\(n)") }

        let m = model(ctx, provider: RecordingProvider())
        let windowExchanges = StoreConversationHistory(context: ctx)
            .priorExchanges(limit: AgentConfiguration().historyExchangeLimit).count / 2

        XCTAssertEqual(m.thread.count, 14, "the screen shows the whole conversation")
        XCTAssertEqual(windowExchanges, 10, "the model receives only the last 10")
        XCTAssertGreaterThan(m.thread.count, windowExchanges,
                             "scrollback deliberately exceeds the prompt window")
    }

    // MARK: - 3. Consent

    func testConsentUngranted_firstSendAsks_andMakesNoProviderCall() async throws {
        let ctx = try makeContext()
        let provider = RecordingProvider()
        let m = model(ctx, provider: provider, consent: InMemoryAgentConsentStore())   // NOT granted

        m.input = "anything"
        m.sendTapped()

        XCTAssertEqual(m.phase, .consentPrompt, "the first send ASKS rather than running")
        let count = provider.sendCount
        XCTAssertEqual(count, 0, "no provider call while the prompt is up")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 0)
    }

    func testConsentDeclined_zeroProviderCalls_andNoAgentTurn() async throws {
        let ctx = try makeContext()
        let provider = RecordingProvider()
        let store = InMemoryAgentConsentStore()
        let m = model(ctx, provider: provider, consent: store)

        m.input = "anything"
        m.sendTapped()
        m.declineConsent()

        XCTAssertEqual(m.phase, .consentDeclined)
        XCTAssertFalse(store.isGranted(.workout), "the decline is recorded, not just displayed")
        let count = provider.sendCount
        XCTAssertEqual(count, 0, "declining must make ZERO provider calls")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 0, "and write NO AgentTurn")
    }

    func testConsentGranted_runsAndWritesExactlyOneAgentTurn() async throws {
        let ctx = try makeContext()
        let provider = RecordingProvider(text: "Done.")
        let store = InMemoryAgentConsentStore()
        let m = model(ctx, provider: provider, consent: store)

        m.input = "go"
        m.sendTapped()
        XCTAssertEqual(m.phase, .consentPrompt)
        m.grantConsentAndSend()
        await wait { m.phase == .completed }

        XCTAssertTrue(store.isGranted(.workout))
        XCTAssertEqual(m.phase, .completed)
        XCTAssertEqual(m.thread.last?.answer, "Done.", "the answer joined the thread")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 1, "exactly one AgentTurn")
    }

    // MARK: - 4. The send/stop control (L16)

    func testStopCancelsARunningTurn() async throws {
        let ctx = try makeContext()
        let provider = RecordingProvider(text: "partial ", stall: true)
        let m = model(ctx, provider: provider)

        m.input = "long one"
        m.sendTapped()
        await wait { m.phase == .running }
        XCTAssertEqual(m.sendButtonState, .stop, "running turns the control into stop")

        m.sendTapped()   // the square
        await wait { m.phase == .cancelled }

        XCTAssertEqual(m.phase, .cancelled, "the stop button cancels the turn")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<AgentTurn>()).count, 1,
                       "a cancelled turn is still recorded")
    }

    /// Renamed from `testSendClearsTheInputField` (Build 8a). It asserts the MODEL's `input` property is
    /// emptied by `startTurn`, which is true and worth keeping — but it does NOT exercise the SwiftUI
    /// `TextField` binding or focus, so it can never observe the reported device symptom (the rendered
    /// field keeping its text). The Build 7c investigation found this test was being read as a
    /// field-level guarantee it never made; the name now says what it checks. The view-level guard is
    /// `CoachInputFieldUITests.testSend_emptiesTheRenderedField`. (Renamed, not weakened — the Build 7b
    /// `testLoopSendsTheRegistrysFiveSchemas` precedent.)
    func testSend_emptiesTheModelInputProperty_notTheRenderedField() async throws {
        let ctx = try makeContext()
        let m = model(ctx, provider: RecordingProvider())
        m.input = "a question"
        m.sendTapped()
        XCTAssertEqual(m.input, "", "startTurn empties the model's input property when the turn starts")
    }

    // MARK: - 5. States render from a settled turn

    /// RECONCILED (Slice 1, 2026-10-04) from `testFailedProviderYieldsFailedPhaseWithAReason`, which pinned the
    /// RAW provider message ("scripted failure") as the visible reason — the exact behaviour coach.md LOCKED #12
    /// forbids. Same setup; the premise is reversed: the visible reason is the approved category copy, and the
    /// raw text survives only on the turn record.
    func testFailedProvider_showsTheCategoryCopy_notTheRawMessage() async throws {
        let ctx = try makeContext()
        struct Failing: LLMProvider {
            func send(_ r: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
                throw LLMError.failure(AgentFailure(.unknown, detail: "scripted failure"))
            }
        }
        let m = model(ctx, provider: Failing())
        m.input = "boom"
        m.sendTapped()
        await wait { m.phase == .failed }

        XCTAssertEqual(m.phase, .failed)
        XCTAssertEqual(m.reason, "Coach couldn't answer. Try again.")
        XCTAssertFalse(m.reason?.contains("scripted failure") ?? true, "raw text never reaches the screen")
        let turns = try ctx.fetch(FetchDescriptor<AgentTurn>())
        XCTAssertEqual(turns.count, 1)
        XCTAssertEqual(turns.first?.errorMessage, "unknown: scripted failure", "the raw detail is kept on the record")
    }

    // MARK: - 6. Coach's error experience (Slice 1, 2026-10-04)

    /// The out-of-credit stream event a device received on 2026-10-04, VERBATIM (nested shape).
    private static let deviceOutOfCreditLine =
        #"data: {"type":"error","error":{"type":"insufficient_quota","code":"credit_balance_exhausted","message":"You have no credits remaining. Add credits to continue using the API at https://platform.openai.com/settings/organization/billing/.","param":null},"sequence_number":2}"#

    /// The error the REAL decoder throws for the device line — the production classification, decoded here on
    /// the main actor and handed to the stub providers as a value.
    private func deviceError() throws -> Error {
        struct DecoderDidNotThrow: Error {}
        do { _ = try ResponsesStreamDecoder.events(forSSELine: Self.deviceOutOfCreditLine) } catch { return error }
        XCTFail("the decoder must throw for the device error line")
        throw DecoderDidNotThrow()
    }

    /// Streams `deltas`, then fails with `error` (after an optional delay, so a test can type mid-turn).
    private struct StreamThenFail: LLMProvider {
        let deltas: [String]
        let error: Error
        var delayNanoseconds: UInt64 = 0
        func send(_ r: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            let deltas = self.deltas, error = self.error, delay = delayNanoseconds
            return AsyncThrowingStream<LLMEvent, Error> { c in
                let task = Task {
                    if delay > 0 { try? await Task.sleep(nanoseconds: delay) }
                    for d in deltas { c.yield(.textDelta(d)) }
                    c.finish(throwing: error)
                }
                c.onTermination = { _ in task.cancel() }
            }
        }
    }

    /// THE DEVICE CASE end to end: the raw out-of-credit payload becomes the approved copy on screen, and NOTHING
    /// of the payload is visible; the turn record keeps it whole. PLANT: in settle, show `turn.errorMessage`
    /// again → RED.
    func testDevicePayload_showsOutOfCreditCopy_rawPayloadOnlyOnTheRecord() async throws {
        let ctx = try makeContext()
        let m = model(ctx, provider: StreamThenFail(deltas: [], error: try deviceError()))
        m.input = "How did my last session go?"
        m.sendTapped()
        await wait { m.phase == .failed }

        XCTAssertEqual(m.reason, "Coach can't answer right now — the AI service account is out of credit.")
        let visible = (m.reason ?? "") + (m.reasonFollowUp ?? "")
        for fragment in ["credit_balance_exhausted", "insufficient_quota", "stream error", "{", "platform.openai.com"] {
            XCTAssertFalse(visible.contains(fragment), "raw '\(fragment)' must not reach the screen — got \(visible)")
        }
        let recorded = try XCTUnwrap(try ctx.fetch(FetchDescriptor<AgentTurn>()).first?.errorMessage)
        XCTAssertTrue(recorded.hasPrefix("outOfCredit: stream error event: "), recorded)
        XCTAssertTrue(recorded.contains("credit_balance_exhausted"), "the raw payload is kept — \(recorded)")
    }

    /// E4 — nothing lost: a failed USER turn with no answer and no card puts the question back in the input and
    /// shows the hint AFTER the error. PLANT: remove the restore call in settle's failed branch → RED.
    func testFailedUserTurn_restoresTheQuestion_andShowsTheHint() async throws {
        let ctx = try makeContext()
        let m = model(ctx, provider: StreamThenFail(deltas: [], error: try deviceError()))
        m.input = "  How did my last session go?  "
        m.sendTapped()
        XCTAssertEqual(m.input, "", "send empties the field, as before")
        await wait { m.phase == .failed }

        XCTAssertEqual(m.input, "How did my last session go?", "the (trimmed) question is back in the box")
        XCTAssertEqual(m.reasonFollowUp, "Your question is back in the box — tap send to try again.")
        XCTAssertEqual(m.sendButtonState, .send, "one tap retries")
        XCTAssertNil(m.pendingUserText)
    }

    /// E4 guard — text the user typed WHILE the turn ran is never overwritten, and the hint (which would then be
    /// false) is not shown. PLANT: drop the non-empty-input guard → RED (the user's text is replaced).
    func testFailedUserTurn_neverOverwritesTextTypedDuringTheTurn() async throws {
        let ctx = try makeContext()
        // Stalls long enough for the user to type, then fails with the device payload.
        let m = model(ctx, provider: StreamThenFail(deltas: [], error: try deviceError(), delayNanoseconds: 300_000_000))
        m.input = "first question"
        m.sendTapped()
        m.input = "a newer question"            // typed while the turn is running
        await wait { m.phase == .failed }

        XCTAssertEqual(m.input, "a newer question", "the user's own newer text wins")
        XCTAssertNil(m.reasonFollowUp, "no 'back in the box' hint when the question was not put back")
        XCTAssertEqual(m.reason, "Coach can't answer right now — the AI service account is out of credit.")
    }

    // MARK: - The spend-cap restore uses the same guard (Slice 1 fix, 2026-10-04)

    /// A gate that is always at the cap — the turn never starts, settle takes the `.capReached` path.
    private struct AlwaysAtCap: AgentSpendGate {
        func isAtCap() -> Bool { true }
        func capMessage() -> String { "Coach is paused — you've reached this month's limit." }
    }

    private func cappedModel(_ ctx: ModelContext, provider: LLMProvider) -> CoachModel {
        CoachModel(context: ctx, consent: granted(), makeProvider: { provider }, spendGate: AlwaysAtCap())
    }

    /// A cap-blocked send with a blank field puts the question back (the Build 4 behaviour, unchanged).
    func testCapBlocked_blankInput_restoresTheQuestion() async throws {
        let ctx = try makeContext()
        let provider = RecordingProvider()
        let m = cappedModel(ctx, provider: provider)
        m.input = "How did my last session go?"
        m.sendTapped()
        await wait { m.phase == .degraded }

        XCTAssertEqual(m.phase, .degraded)
        XCTAssertEqual(m.input, "How did my last session go?", "the blocked question is back in the field")
        XCTAssertEqual(m.reason, "Coach is paused — you've reached this month's limit.")
        XCTAssertNil(m.reasonFollowUp, "the cap path shows no hint")
        let calls = provider.sendCount
        XCTAssertEqual(calls, 0, "a cap block makes no provider call")
    }

    /// The SAME guard as the failed path: text typed after send (before the cap settle) is never overwritten, and
    /// no hint is shown. The turn's task runs only after this test yields, so the assignment below lands between
    /// send and settle deterministically. PLANT: restore the unguarded `input = question` in settle's
    /// `.capReached` branch → RED (the user's text is replaced).
    func testCapBlocked_neverOverwritesTextTypedSinceSend() async throws {
        let ctx = try makeContext()
        let m = cappedModel(ctx, provider: RecordingProvider())
        m.input = "first question"
        m.sendTapped()
        m.input = "a newer question"            // typed after send, before the cap settle
        await wait { m.phase == .degraded }

        XCTAssertEqual(m.phase, .degraded)
        XCTAssertEqual(m.input, "a newer question", "the user's own newer text wins")
        XCTAssertNil(m.reasonFollowUp, "no hint")
        XCTAssertEqual(m.reason, "Coach is paused — you've reached this month's limit.")
    }

    /// E4 boundary — a failed turn that DID stream text keeps its question in the THREAD with the partial answer,
    /// so nothing is lost and the input is left alone.
    func testFailedUserTurn_withPartialText_doesNotRestore() async throws {
        let ctx = try makeContext()
        let m = model(ctx, provider: StreamThenFail(deltas: ["Your last session "], error: try deviceError()))
        m.input = "How did my last session go?"
        m.sendTapped()
        await wait { m.phase == .failed }

        XCTAssertEqual(m.input, "", "the question is in the thread, not restored")
        XCTAssertEqual(m.thread.last?.userText, "How did my last session go?")
        XCTAssertNil(m.reasonFollowUp)
        XCTAssertEqual(m.reason, "Coach can't answer right now — the AI service account is out of credit.")
    }
}
