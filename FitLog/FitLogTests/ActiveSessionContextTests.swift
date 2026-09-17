import XCTest
import SwiftData
@testable import FitLog

/// Deterministic proof for agent session-context #11 (Slice 3a) — the ambient active-session block.
/// NO API, NO network, in the normal suite. Covers the pure formatter, the pure initial-message
/// assembly (block at index 1, index 0 unchanged), the provider mapping (two leading system messages
/// both survive), and non-persistence (the block reaches the request but never the turn log).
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
                      sets: [.init(id: a, label: "60 kg × 5"), .init(id: b, label: "62.5 kg × 5")]),
                .init(variation: "Squat", variationKey: "squat|bar=high|stance=medium",
                      sets: [.init(id: c, label: "100 kg × 5")])])
        let expected = """
        ACTIVE WORKOUT SESSION
        Session id: 11111111-1111-1111-1111-111111111111
        Started: 1970-01-01T00:00:00Z
        Logged so far:
        To change/edit/delete a set below, pass its `id:` as the setId for change_set_rir / edit_set / delete_set.
        To write a note on an exercise below, pass its bracketed [variationKey] as the variationKey for write_exercise_note.
          Bench Press [bench_press|angle=flat|equipment=barbell]: 2 sets
            1) 60 kg × 5  id: AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA
            2) 62.5 kg × 5  id: BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB
          Squat [squat|bar=high|stance=medium]: 1 set
            1) 100 kg × 5  id: CCCCCCCC-CCCC-CCCC-CCCC-CCCCCCCCCCCC
        """
        XCTAssertEqual(ActiveSessionContext.block(for: ctx), expected)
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

    /// Active: the block is a SECOND system message at index 1; index 0 is the system content unchanged;
    /// history follows; the user message is last.
    func testAssembly_activeSession_blockAtIndex1_index0Unchanged_historyFollows() {
        let session = ActiveSessionContext(
            sessionID: UUID(uuidString: "33333333-3333-3333-3333-333333333333")!,
            startedAt: Date(timeIntervalSince1970: 0),
            entries: [.init(variation: "Deadlift", variationKey: "deadlift|bar=conventional",
                             sets: [.init(id: UUID(), label: "100 kg × 5")])])
        let block = ActiveSessionContext.block(for: session)
        let history = [LLMMessage(role: .user, content: "prev q"),
                       LLMMessage(role: .assistant, content: "prev a")]

        let messages = AgentLoop.assembleInitialMessages(
            systemContent: "SYSTEM", activeSessionBlock: block, history: history, userText: "log it")

        XCTAssertEqual(messages.count, 5, "system, block, 2 history, user")
        XCTAssertEqual(role(messages[0]), "system")
        XCTAssertEqual(text(messages[0]), "SYSTEM", "index 0 is the system content, unchanged")
        XCTAssertEqual(role(messages[1]), "system")
        XCTAssertEqual(text(messages[1]), block, "index 1 is the active-session block, a second system message")
        XCTAssertEqual(messages.map(text)[2...3], ["prev q", "prev a"], "history follows the block")
        XCTAssertEqual(text(messages.last!), "log it", "the current message is last")
    }

    /// None: with no active session the index-1 block is the "no session" line (still injected).
    func testAssembly_noSession_index1IsTheNoSessionLine() {
        let block = ActiveSessionContext.block(for: nil)
        let messages = AgentLoop.assembleInitialMessages(
            systemContent: "SYSTEM", activeSessionBlock: block, history: [], userText: "hi")

        XCTAssertEqual(messages.count, 3, "system, block, user")
        XCTAssertEqual(text(messages[0]), "SYSTEM")
        XCTAssertEqual(role(messages[1]), "system")
        XCTAssertEqual(text(messages[1]), "No active workout session.")
        XCTAssertEqual(text(messages[2]), "hi")
    }

    /// A nil block (provider not wired) inserts NOTHING — the existing non-live message array is preserved.
    func testAssembly_notWired_noBlockInserted() {
        let messages = AgentLoop.assembleInitialMessages(
            systemContent: "SYSTEM", activeSessionBlock: nil, history: [], userText: "hi")
        XCTAssertEqual(messages.map(text), ["SYSTEM", "hi"], "no active-session block when not wired")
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
