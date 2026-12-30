import XCTest
import SwiftData
@testable import FitLog

/// Deterministic proof for agent session-context #11 (Slice 3a) — the ambient active-session block.
/// NO API, NO network, in the normal suite. Covers the pure formatter, the pure initial-message
/// assembly (block at index 1, index 0 unchanged; the per-turn DATE ANCHOR at index 2 — Item 2), the
/// provider mapping (leading system messages survive), and non-persistence (the per-turn context reaches
/// the request but never the turn log).
@MainActor
final class ActiveSessionContextTests: XCTestCase {

    private func text(_ m: LLMMessage) -> String {
        if case .text(_, let content) = m.kind { return content }
        return ""
    }
    private func role(_ m: LLMMessage) -> String {
        if case .text(let r, _) = m.kind { return r.rawValue }
        return "non-text"
    }

    // MARK: - 1 & 2. The pure formatter

    /// Active: exact multi-line block — per-variation, each set's id present IN ORDER with a load×reps hint,
    /// the canonical variationKey shown, and singular/plural "set(s)" correct.
    func testFormatter_activeSession_exactBlock() {
        let a = UUID(uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!
        let b = UUID(uuidString: "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB")!
        let c = UUID(uuidString: "CCCCCCCC-CCCC-CCCC-CCCC-CCCCCCCCCCCC")!
        let ctx = ActiveSessionContext(
            sessionID: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            startedAt: Date(timeIntervalSince1970: 0),
            entries: [
                .init(variation: "Bench Press", variationKey: "bench_press|angle=flat|equipment=barbell",
                      sets: [.init(id: a, label: "60 kg × 5"),
                             .init(id: b, label: "62.5 kg × 5", newPRKinds: [.e1RM, .heaviest, .volume])]),
                .init(variation: "Squat", variationKey: "squat|bar=high|stance=medium",
                      sets: [.init(id: c, label: "100 kg × 5")])],
            // The totals of these sets (decision 26): the whole workout, then each exercise in first-set order.
            totals: WorkoutTotals(workingCount: 3, warmupCount: 0, volumeKg: 1112.5, hadUnweighted: false,
                                  excludedCount: 0),
            exerciseTotals: [
                .init(exercise: "Bench Press", totals: WorkoutTotals(workingCount: 2, warmupCount: 0, volumeKg: 612.5,
                                                                     hadUnweighted: false, excludedCount: 0)),
                .init(exercise: "Squat", totals: WorkoutTotals(workingCount: 1, warmupCount: 0, volumeKg: 500,
                                                               hadUnweighted: false, excludedCount: 0))],
            displayUnit: "kg")
        // RECONCILED (follow-up bh, 2026-10-06): "Started:" was the raw UTC instant ("1970-01-01T00:00:00Z"); it is now
        // the user's local start time, through SessionFormatting.startTimeLabel — here a start "today" (fixed clock, UTC,
        // en_US) reads as the time of day. Exact text kept; the system's narrow no-break space before "AM" is normalised.
        let expected = """
        ACTIVE WORKOUT SESSION
        Session id: 11111111-1111-1111-1111-111111111111
        Started: 12:00 AM
        Totals so far: 3 working sets · 1112.5 kg · 60 min
        By exercise:
          Bench Press · 2 working sets · 612.5 kg
          Squat · 1 working set · 500 kg
        Logged so far:
        To change/edit/delete a set below, pass its `id:` as the setId for change_set_rir / edit_set / delete_set.
        To write a note on an exercise below, pass its bracketed [variationKey] as the variationKey for write_exercise_note.
          Bench Press [bench_press|angle=flat|equipment=barbell]: 2 sets
            1) 60 kg × 5  id: AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA
            2) 62.5 kg × 5 · new PR: best e1RM, heaviest, best volume  id: BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB
          Squat [squat|bar=high|stance=medium]: 1 set
            1) 100 kg × 5  id: CCCCCCCC-CCCC-CCCC-CCCC-CCCCCCCCCCCC
        """
        let block = ActiveSessionContext.block(for: ctx, now: Date(timeIntervalSince1970: 3600),
                                               timeZone: TimeZone(identifier: "UTC")!, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(block.replacingOccurrences(of: "\u{202F}", with: " "), expected)
    }

    /// The block is SELF-DESCRIBING: it NAMES the set-write tools as the consumer of the per-set ids, so the
    /// model connects the "id:" lines to setId (Bug C fix). PLANT-AND-CATCH target — remove the guidance line
    /// from `block(for:)` and this fails.
    func testFormatter_namesSetToolsAsIdConsumer() {
        let ctx = ActiveSessionContext(
            sessionID: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            startedAt: Date(timeIntervalSince1970: 0),
            entries: [.init(variation: "Bench Press", variationKey: "bench_press|angle=flat|equipment=barbell",
                             sets: [.init(id: UUID(), label: "60 kg × 5")])])
        let block = ActiveSessionContext.block(for: ctx)
        XCTAssertTrue(block.contains("change_set_rir / edit_set / delete_set"),
                      "the block must name the set-write tools as the consumer of its per-set ids")
        XCTAssertTrue(block.contains("pass its `id:` as the setId"),
                      "the block must tell the model the per-set id is the setId argument")
    }

    /// The block also NAMES write_exercise_note as the consumer of the bracketed [variationKey] (Bug D fix), so
    /// the model passes the exact key the note is stored/read under. PLANT-AND-CATCH target — remove the
    /// variationKey-guidance line from `block(for:)` and this fails.
    func testFormatter_namesNoteToolAsVariationKeyConsumer() {
        let ctx = ActiveSessionContext(
            sessionID: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            startedAt: Date(timeIntervalSince1970: 0),
            entries: [.init(variation: "Deadlift", variationKey: "deadlift|bar_type=standard",
                             sets: [.init(id: UUID(), label: "100 kg × 5")])])
        let block = ActiveSessionContext.block(for: ctx)
        XCTAssertTrue(block.contains("write_exercise_note"),
                      "the block must name write_exercise_note as the consumer of the bracketed [variationKey]")
        XCTAssertTrue(block.contains("bracketed [variationKey] as the variationKey"),
                      "the block must tell the model the bracketed key is the variationKey argument")
    }

    /// Active but nothing logged yet → the "nothing logged yet" tail (deterministic empty case).
    func testFormatter_activeSession_empty_saysNothingLoggedYet() {
        let ctx = ActiveSessionContext(
            sessionID: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!,
            startedAt: Date(timeIntervalSince1970: 0),
            entries: [])
        XCTAssertTrue(ActiveSessionContext.block(for: ctx).hasSuffix("Logged so far: nothing logged yet"),
                      "empty session renders 'nothing logged yet'")
    }

    /// None: the exact single line.
    func testFormatter_noSession_exactLine() {
        XCTAssertEqual(ActiveSessionContext.block(for: nil), "No active workout session.")
    }

    // MARK: - 3 & 4. The pure initial-message assembly

    /// Active: index 0 is the system content unchanged; the block is a SECOND system message at index 1; the
    /// per-turn DATE ANCHOR is a THIRD system message at index 2 (Item 2); history follows; the user is last.
    /// SHAPE CHANGE (2026-09-24, deliberate): +1 message vs. before — the date anchor was added AFTER the block
    /// on purpose so index 0 (cache prefix) and index 1 (block) are untouched; only the count + the history
    /// index-range shift. This is an expected update, not a regression.
    func testAssembly_activeSession_blockAtIndex1_dateAnchorAtIndex2_historyFollows() {
        let session = ActiveSessionContext(
            sessionID: UUID(uuidString: "33333333-3333-3333-3333-333333333333")!,
            startedAt: Date(timeIntervalSince1970: 0),
            entries: [.init(variation: "Deadlift", variationKey: "deadlift|bar=conventional",
                             sets: [.init(id: UUID(), label: "100 kg × 5")])])
        let block = ActiveSessionContext.block(for: session)
        let history = [LLMMessage(role: .user, content: "prev q"),
                       LLMMessage(role: .assistant, content: "prev a")]

        let messages = AgentLoop.assembleInitialMessages(
            systemContent: "SYSTEM", activeSessionBlock: block, dateAnchor: "TODAY-ANCHOR",
            history: history, userText: "log it")

        XCTAssertEqual(messages.count, 6, "system, block, date anchor, 2 history, user (+1: the per-turn date anchor)")
        XCTAssertEqual(role(messages[0]), "system")
        XCTAssertEqual(text(messages[0]), "SYSTEM", "index 0 is the system content, unchanged")
        XCTAssertEqual(role(messages[1]), "system")
        XCTAssertEqual(text(messages[1]), block, "index 1 is the active-session block, a second system message")
        XCTAssertEqual(role(messages[2]), "system")
        XCTAssertEqual(text(messages[2]), "TODAY-ANCHOR", "index 2 is the per-turn date anchor, after the block")
        XCTAssertEqual(messages.map(text)[3...4], ["prev q", "prev a"], "history follows the date anchor")
        XCTAssertEqual(text(messages.last!), "log it", "the current message is last")
    }

    /// None: with no active session the index-1 block is the "no session" line, AND the date anchor still
    /// rides at index 2 (Item 2 — this is the exact no-session case that failed on device). +1 vs. before.
    func testAssembly_noSession_dateAnchorStillInjected() {
        let block = ActiveSessionContext.block(for: nil)
        let messages = AgentLoop.assembleInitialMessages(
            systemContent: "SYSTEM", activeSessionBlock: block, dateAnchor: "TODAY-ANCHOR",
            history: [], userText: "hi")

        XCTAssertEqual(messages.count, 4, "system, no-session block, date anchor, user (+1: the date anchor)")
        XCTAssertEqual(text(messages[0]), "SYSTEM")
        XCTAssertEqual(role(messages[1]), "system")
        XCTAssertEqual(text(messages[1]), "No active workout session.")
        XCTAssertEqual(text(messages[2]), "TODAY-ANCHOR", "the date anchor rides even a no-active-session turn")
        XCTAssertEqual(text(messages[3]), "hi")
    }

    /// A nil block (provider not wired) inserts NOTHING — the existing non-live message array is preserved.
    /// (dateAnchor also defaults nil here, so a legacy/unwired caller still gets exactly [system, user].)
    func testAssembly_notWired_noBlockInserted() {
        let messages = AgentLoop.assembleInitialMessages(
            systemContent: "SYSTEM", activeSessionBlock: nil, history: [], userText: "hi")
        XCTAssertEqual(messages.map(text), ["SYSTEM", "hi"], "no active-session block when not wired")
    }

    // MARK: - 4b. Date anchor (Item 2 — relative-date resolution)

    /// A fixed instant so the anchor is DETERMINISTIC (proves it is computed from the passed clock, not Date()).
    private func fixedDate() -> Date {
        var c = DateComponents(); c.year = 2026; c.month = 9; c.day = 24; c.hour = 12
        return Calendar.current.date(from: c)!
    }

    /// The anchor states today's LOCAL date (localDayKey "yyyy-MM-dd") + weekday, computed FROM THE PASSED clock,
    /// and NOTHING ELSE. RENAMED from testDateAnchor_format_localDayKeyPlusWeekday_fromInjectedClock (2026-09-29,
    /// coach-scope-12): the self-contained relative-day RULE moved OUT of the anchor into the cached base prompt, so
    /// the per-turn anchor is now date-only. Plant targets: switch to Date(), drop the weekday, change the format, or
    /// put the rule back → this goes RED. (The rule's presence in the base prompt is pinned by
    /// AgentLayeringTests.testBasePrompt_carriesRelativeDayRule — not duplicated here.)
    func testDateAnchor_isDateOnly_localDayKeyPlusWeekday_fromInjectedClock() {
        let d = fixedDate()
        let msg = AgentLoop.dateAnchorMessage(now: d)
        let expectedDay = DateFormatter.localDayKey(from: d)
        let expectedWeekday = DateFormatter.localWeekday(from: d)
        // EXACT equality (stronger than the old hasPrefix): the anchor is ONLY the date line, computed from the clock.
        XCTAssertEqual(msg, "Today is \(expectedDay) (\(expectedWeekday)).",
                       "the anchor is exactly today's local date + weekday, and nothing else")
        XCTAssertTrue(expectedDay.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil,
                      "the date is yyyy-MM-dd")
        XCTAssertFalse(msg.contains("Resolve any relative day"),
                       "the relative-day rule is NOT in the anchor anymore — it moved to the base prompt")
    }

    /// The anchor date uses the SAME localDayKey "yyyy-MM-dd" the model-facing session list uses (get_training_
    /// summary formats its `sessions` dates via `Self.day` → `localDayKey`), so the model can resolve the day
    /// then string-match it against tool results — the whole point of the fix.
    func testDateAnchor_matchesSessionListDateFormat() {
        let d = fixedDate()
        let sessionListFormat = DateFormatter.localDayKey(from: d)   // what get_training_summary emits
        XCTAssertTrue(AgentLoop.dateAnchorMessage(now: d).contains(sessionListFormat),
                      "the anchor carries the date in the session-list's own yyyy-MM-dd format")
    }

    /// LIVE (the exact device failure case): on a NO-ACTIVE-SESSION user turn — where the block is the bare
    /// "No active workout session." line — the sent request still carries the date anchor at index 2, from the
    /// pinned clock. This is where "copy yesterday" is asked (no session started yet).
    func testDateAnchor_ridesNoActiveSessionUserTurn_inSentRequest() async throws {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let consent = InMemoryAgentConsentStore(); consent.setDecision(granted: true, scope: .workout)
        let provider = RecordingProvider(text: "ok")
        let d = fixedDate()
        let loop = AgentLoop(
            provider: provider, toolExecutor: NoTools(), context: ctx,
            tools: [], configuration: AgentConfiguration(),
            consent: consent, history: EmptyConversationHistory(),
            activeSession: FakeActiveSession(nil),   // wired, but NO active session → the bare block line
            maxOutputTokens: 1000, now: { d }, backoff: { _ in })

        _ = await loop.perform(userText: "copy yesterday's workout")

        let sent = try XCTUnwrap(provider.requests.first).messages
        XCTAssertEqual(text(sent[1]), "No active workout session.", "index 1 is the bare no-session block")
        XCTAssertEqual(text(sent[2]), AgentLoop.dateAnchorMessage(now: d),
                       "the date anchor rides at index 2 even with no active session (the device failure case)")
    }

    /// The anchor rides a CONTINUATION turn too — it is added BEFORE the .user/.continuation switch, so it is
    /// present at index 2 ahead of the trailing continuation signal.
    func testDateAnchor_ridesContinuationTurn() {
        let messages = AgentLoop.assembleInitialMessages(
            systemContent: "SYSTEM", activeSessionBlock: "No active workout session.",
            dateAnchor: "TODAY-ANCHOR", history: [],
            input: .continuation(signal: "CONTINUATION — there is no new user message."))
        XCTAssertEqual(text(messages[2]), "TODAY-ANCHOR", "the anchor is present on a continuation turn")
        XCTAssertEqual(role(messages.last!), "system", "the trailing continuation signal is a system message")
        XCTAssertTrue(text(messages.last!).contains("CONTINUATION"),
                      "the continuation signal follows the anchor as the last message")
    }

    // MARK: - 5. Provider mapping — both leading system messages survive

    /// A request with two leading system messages maps to a body whose `input` carries BOTH, in order.
    /// Fails if the second system message is dropped.
    func testProvider_mapsBothLeadingSystemMessages() throws {
        let request = LLMRequest(
            messages: [LLMMessage(role: .system, content: "SYS"),
                       LLMMessage(role: .system, content: "BLOCK"),
                       LLMMessage(role: .user, content: "U")],
            tools: [], modelId: "m", reasoningEffort: "none", maxOutputTokens: 10)

        let body = OpenAIResponsesProvider.requestBody(for: request)
        let input = try XCTUnwrap(body["input"] as? [[String: Any]])
        let systemContents = input.compactMap { item -> String? in
            (item["role"] as? String) == "system" ? item["content"] as? String : nil
        }
        XCTAssertEqual(systemContents, ["SYS", "BLOCK"],
                       "both system messages are in the request body, in order — the second is not dropped")
    }

    // MARK: - 6. Non-persistence — the block reaches the request, never the turn log

    /// A live-style turn: the sent request carries the active-session block at index 1, but the persisted
    /// `AgentTurn` and the conversation history contain NO block text — it lives only in the per-turn array.
    func testBlock_isSentButNeverPersisted() async throws {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let ctx = ModelContext(try ModelContainer(for: schema, configurations: [config]))

        let consent = InMemoryAgentConsentStore()
        consent.setDecision(granted: true, scope: .workout)
        let provider = RecordingProvider(text: "Logged.")
        let active = FakeActiveSession(ActiveSessionContext(
            sessionID: UUID(uuidString: "44444444-4444-4444-4444-444444444444")!,
            startedAt: Date(timeIntervalSince1970: 0),
            entries: [.init(variation: "Bench Press", variationKey: "bench_press|angle=flat|equipment=barbell",
                             sets: [.init(id: UUID(), label: "60 kg × 5")])]))

        let loop = AgentLoop(
            provider: provider, toolExecutor: NoTools(), context: ctx,
            tools: [], configuration: AgentConfiguration(),
            consent: consent, history: EmptyConversationHistory(),
            activeSession: active, maxOutputTokens: 1000, backoff: { _ in })

        _ = await loop.perform(userText: "log a set")

        // Sent: the block is index 1 of the request.
        let requests = provider.requests
        let sent = try XCTUnwrap(requests.first).messages
        XCTAssertTrue(text(sent[1]).hasPrefix("ACTIVE WORKOUT SESSION"),
                      "the active-session block is sent at index 1")

        // Persisted: the turn log carries the user text and answer — but NOT the block.
        let turns = try ctx.fetch(FetchDescriptor<AgentTurn>())
        XCTAssertEqual(turns.count, 1)
        let turn = try XCTUnwrap(turns.first)
        XCTAssertEqual(turn.userText, "log a set")
        XCTAssertFalse(turn.userText.contains("ACTIVE WORKOUT SESSION"))
        XCTAssertFalse(turn.responseText.contains("ACTIVE WORKOUT SESSION"))
        XCTAssertFalse(turn.toolCallsJSON.contains("ACTIVE WORKOUT SESSION"))

        // And the conversation history the NEXT turn would read carries no block either.
        let historyTexts = StoreConversationHistory(context: ctx).priorExchanges(limit: 10).map(text)
        XCTAssertFalse(historyTexts.contains { $0.contains("ACTIVE WORKOUT SESSION") },
                       "the block is per-turn only — it never enters the history the model reads next")
    }

    // MARK: - Store-backed builder: per-set ids in order (the set-id fix)

    private func freshStore() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func seedActiveBench(in ctx: ModelContext) throws -> (WorkoutSession, WorkoutSet, WorkoutSet) {
        let session = WorkoutSession(dayKey: "2026-09-13")   // status defaults "active"
        ctx.insert(session)
        let vk = "bench_press|angle=flat|equipment=barbell"
        let s1 = WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: vk,
                            externalLoadKg: 60, reps: 5, orderIndex: 1, loadMode: "external")
        let s2 = WorkoutSet(sessionID: session.id, exerciseID: "bench_press", variationKey: vk,
                            externalLoadKg: 62.5, reps: 5, orderIndex: 2, loadMode: "external")
        ctx.insert(s1); ctx.insert(s2); try ctx.save()
        return (session, s1, s2)
    }

    /// The builder surfaces each variation's set ids IN orderIndex ORDER, with the canonical variationKey and
    /// the all-sets count and a load×reps hint. This is the id source the set-write tools were missing.
    ///
    /// PLANT-AND-CATCH target: the ordered-id assertion. Under a builder regression that emits the ids reversed
    /// (or drops them), `entry.sets.map(\.id)` no longer equals `[s1, s2]` and this fails — "last" correctness
    /// depends on the order being real.
    func testBuilder_surfacesOrderedSetIdsAndVariationKey() throws {
        let ctx = try freshStore()
        let (_, s1, s2) = try seedActiveBench(in: ctx)

        let active = StoreActiveSessionContext(context: ctx, displayUnitProvider: FixedDisplayUnitProvider("kg")).current()
        let entry = try XCTUnwrap(active?.entries.first)

        XCTAssertEqual(entry.variationKey, "bench_press|angle=flat|equipment=barbell")
        XCTAssertEqual(entry.setCount, 2, "all-sets count equals the number of sets")
        XCTAssertEqual(entry.sets.map(\.id), [s1.id, s2.id],
                       "set ids in orderIndex order — 'last' = the last id, '2nd' = the 2nd")
        XCTAssertEqual(entry.sets.map(\.label), ["60 kg × 5", "62.5 kg × 5"], "load×reps hint per set")
    }

    /// The end-to-end path that no-oped on device: the model reads a set id FROM the block and a set write
    /// (change_set_rir) targeting that id resolves the live set and writes.
    func testIntegration_setIdFromBlock_resolvesAndWrites() throws {
        let ctx = try freshStore()
        let (_, _, s2) = try seedActiveBench(in: ctx)

        // The model picks the LAST set's id from the block.
        let active = StoreActiveSessionContext(context: ctx).current()
        let lastId = try XCTUnwrap(active?.entries.first?.sets.last?.id)
        XCTAssertEqual(lastId, s2.id, "the last block id is the last logged set")

        // Target it with the UNCHANGED id-only change_set_rir path.
        let exec = WriteCommandExecutor(context: ctx)
        let updated = try ConfirmedAgentWrite.confirmSetRIR(
            SetRIRArgs(target: SetTargetArgs(setID: lastId.uuidString), rir: 2), context: ctx, executor: exec)

        XCTAssertEqual(updated?.id, s2.id, "the block's id resolved to the live set")
        XCTAssertEqual(s2.rir, 2, "the set write landed — the on-device no-op is unblocked")
    }

    // MARK: - Fakes

    private struct FakeActiveSession: ActiveSessionContextProviding {
        let value: ActiveSessionContext?
        init(_ value: ActiveSessionContext?) { self.value = value }
        func current() -> ActiveSessionContext? { value }
    }

    private struct NoTools: ToolExecutor {
        func execute(name: String, argumentsJSON: String) async throws -> String { "{}" }
    }

    /// Records each request and streams a fixed text answer, so the loop completes in one round.
    @MainActor private final class RecordingProvider: LLMProvider {
        private let answer: String
        private(set) var requests: [LLMRequest] = []
        init(text: String) { self.answer = text }

        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            let answer = self.answer
            return AsyncThrowingStream<LLMEvent, Error> { continuation in
                continuation.yield(.textDelta(answer))
                continuation.yield(.usage(inputTokens: 5, outputTokens: 2, reasoningTokens: 0))
                continuation.yield(.completed)
                continuation.finish()
            }
        }
    }
}
