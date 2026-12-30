import Foundation
import SwiftData

/// The agent loop (component #2, Phase 5.1 Build C). ONE public entry, `perform(userText:)` — the
/// CONSENT gate is UNBYPASSABLE (Build F, revised): it checks the `workout` consent scope BEFORE the
/// first provider call; without consent the turn never starts (no provider call, no tokens, no tool
/// execution) and it returns `.consentRequired` — writing NO `AgentTurn`. With consent it delegates to
/// the `private` core `executeTurn(input:)`, which drives a single turn to completion: send →
/// consume the event stream → execute any tool calls → thread the results back → repeat until the model
/// answers with text and no tool calls.
///
/// **The core is `private`, not `internal`** (revised Build F): `@testable import` exposes `internal`
/// but NOT `private`, so there is NO in-module entry — test or production — that reaches the provider
/// without passing through the gate. The earlier wrapped-entry shape left the core `internal` and
/// ungated, which made consent advisory (a later call site wiring the core directly would have bypassed
/// it with no test failing). That is now a compile-time impossibility. See `docs/decisions.md`
/// 2026-08-17 (consent bypass closed).
///
/// NARROWED INVARIANT (Build F): `executeTurn(input:)` still ALWAYS writes exactly one `AgentTurn`
/// (component #16) — completed, degraded, failed, or cancelled — and NEVER discards it. But a
/// CONSENT-BLOCKED turn writes NO `AgentTurn`, because nothing happened: `perform` returns
/// `.consentRequired` without ever calling the core. (Build C's "always exactly one per loop
/// invocation" is thus narrowed to "one per turn that actually starts".)
///
/// Bounds (LOCKED #12 + this build's spec):
/// - **≤ 10 iterations.** An iteration is one provider round. Hitting the cap → `degraded` with the
///   text received so far.
/// - **300,000-token budget PER TURN**, summed as inputTokens + outputTokens + **reasoningTokens**
///   across EVERY iteration and every retried attempt (reasoning counts — that is the point of #12). The
///   budget stops FURTHER WORK only: a finished answer (a round with no tool call and no
///   `outputLimitReached`) ends `completed` whatever the total. At the end of a round that asks for tools,
///   a total over the budget ends the turn `degraded`: that round's tools are not run, no further round is
///   sent, and the text so far is kept. A round's stream is always read to its end.
/// - **The cause of a `degraded` stop** is kept in memory on `lastStopCause` (never stored): reply length,
///   then budget, then steps — the first that holds wins.
/// - **Retries (Slice 1, 2026-10-04): by CATEGORY, ≤ 2, with backoff.** Only `rateLimited`,
///   `serverProblem` and `timeout` are retried — before the stream or in it — and NEVER a round that has
///   already produced output (text or a tool call): that round fails instead, so streamed text is never
///   duplicated. A retry does NOT consume an iteration, but its tokens DO count toward the budget.
/// - **Cancellable mid-stream** → `cancelled` with whatever partial text arrived, still recorded.
/// - **A reply cut at the output limit** (the stream carried `outputLimitReached`) → `degraded` with the text and
///   usage that arrived; no further round, no error message, no retry.
/// - **Conversation window (Phase 5.2 Build 1, L10):** the last `historyExchangeLimit` exchanges are
///   prepended as context, **TEXT ONLY** — a past turn's tool calls and tool results are NEVER resent
///   (L10b; see `ConversationHistoryProviding` for why that clause is the load-bearing one). The
///   CURRENT turn threads its tool results normally (L10c). A `historyCharacterBudget` backstop drops
///   whole exchanges oldest-first if the window is still too big (L10d).
/// - **Tool-result cap (L20):** every result is bounded to `toolResultCharacterLimit` characters
///   before it is threaded back — REPLACED by a well-formed truncation object, never chopped.
/// - **Provider capabilities (#20, Build 6):** the loop READS `provider.capabilities` rather than
///   assuming. No streaming → the turn does not start and is recorded `failed` with a plain reason.
///   A declared `maxContextTokens` smaller than `tokenBudgetPerTurn` CLAMPS the budget. Both default
///   to today's behaviour, so an adapter that declares nothing is treated exactly as before.
///
/// `@MainActor`: it writes a SwiftData `ModelContext` (not Sendable), so the whole loop is main-actor
/// isolated; the provider (an async seam) and tool executor are awaited across the actor boundary.
@MainActor
final class AgentLoop {
    static let maxIterations = 10
    static let tokenBudgetPerTurn = 300_000
    static let maxRetries = 2

    /// The per-turn token budget ACTUALLY in force, after the provider's declared context window
    /// (#20, Build 6). `tokenBudgetPerTurn` is a COST bound we chose; a provider's window is a
    /// physical limit it will reject us for exceeding. The smaller wins — a budget above what the
    /// provider can accept is not a budget, it is a guaranteed late failure. A provider declaring no
    /// window (`nil`) leaves the configured budget untouched, which is every adapter shipped today.
    private var effectiveTokenBudget: Int {
        guard let window = provider.capabilities.maxContextTokens else { return Self.tokenBudgetPerTurn }
        return min(Self.tokenBudgetPerTurn, window)
    }

    private let provider: LLMProvider
    private let toolExecutor: ToolExecutor
    private let tools: [LLMToolSchema]
    private let configuration: AgentConfiguration
    private let context: ModelContext
    private let consent: AgentConsentStore
    private let history: ConversationHistoryProviding
    private let memory: AgentMemoryProviding
    /// nil = NOT WIRED → no active-session block is injected (existing non-live call sites and tests keep
    /// their exact message array). `AgentLoop.live` wires the store-backed provider, so the PRODUCTION /
    /// Coach path carries the block every turn (component #11, Slice 3a).
    private let activeSession: ActiveSessionContextProviding?
    private let spendGate: AgentSpendGate
    private let maxOutputTokens: Int
    private let now: () -> Date
    private let backoff: (Int) async -> Void

    /// The classified failure of the LAST turn this loop ran, or nil when it did not fail (Slice 1). The
    /// surface reads the CATEGORY from here to choose its copy; the full detail is also on the turn's
    /// `errorMessage`. Set by `executeTurn` only — a consent- or cap-blocked turn leaves it untouched (nil on a
    /// fresh loop, which is how `CoachModel` uses it: one loop per turn).
    private(set) var lastFailure: AgentFailure?

    /// Why the LAST turn this loop ran ended `degraded`, or nil when it ended completed, failed or cancelled.
    /// Exactly one cause per degraded turn; when more than one holds, the first of reply length, budget, steps
    /// wins. In memory only — `AgentTurn` stores none. Reset at the start of every turn `executeTurn` runs; a
    /// consent- or cap-blocked turn leaves it untouched, like `lastFailure` (one loop per turn).
    private(set) var lastStopCause: AgentStopCause?

    init(
        provider: LLMProvider,
        toolExecutor: ToolExecutor,
        context: ModelContext,
        // nil = source the schemas from the executor (Build E: one source of truth — the registry).
        // Pass an explicit list only to override (tests do this with a stub list).
        tools: [LLMToolSchema]? = nil,
        // nil = use the shipped defaults. Resolved in the body rather than as a default argument:
        // a default `AgentConfiguration()` is evaluated in a nonisolated context and warns under this
        // @MainActor initializer. Call sites that omit it are unchanged.
        configuration: AgentConfiguration? = nil,
        // nil = a fresh NOT-GRANTED in-memory store (never auto-grants). The gate in the sole public
        // entry `perform(userText:)` consults it before any provider call; the private core is
        // unreachable without it. Resolved in the body to avoid the main-actor default-argument
        // warning. `AgentLoop.live` wires the real UserDefaults store.
        consent: AgentConsentStore? = nil,
        // nil = NO prior context (Phase 5.2 Build 1). The empty default keeps every existing call site
        // — tests, and the fixed-question note-analysis card, which is a one-shot surface and not part
        // of the conversation thread — behaving exactly as before. `AgentLoop.live` wires the real
        // store-backed history. Resolved in the body to avoid the main-actor default-argument warning.
        history: ConversationHistoryProviding? = nil,
        // nil = NO memory (`EmptyAgentMemory`), so every existing call site (and the note-analysis card)
        // sends the base prompt unchanged. `AgentLoop.live` wires the real store-backed memory (#17).
        memory: AgentMemoryProviding? = nil,
        // nil = NOT WIRED (component #11, Slice 3a): no active-session block, so every existing call site
        // (and every test that builds the loop directly) keeps its exact message array. `AgentLoop.live`
        // wires `StoreActiveSessionContext`, which is what makes the block reach every production turn.
        activeSession: ActiveSessionContextProviding? = nil,
        // nil = NO cap (`UnlimitedAgentSpendGate`), which keeps every existing call site behaving
        // exactly as before. ⚠️ Same shape as the empty `history` default that silently made the
        // conversation window dead code until Build 2b — so the mitigation is the same: `AgentLoop.live`
        // wires the REAL meter, and a production loop is built ONLY through `live`.
        spendGate: AgentSpendGate? = nil,
        maxOutputTokens: Int = 16000,
        now: @escaping () -> Date = Date.init,
        backoff: @escaping (Int) async -> Void = { attempt in
            try? await Task.sleep(nanoseconds: UInt64(attempt) * 500_000_000)
        }
    ) {
        self.provider = provider
        self.toolExecutor = toolExecutor
        self.context = context
        self.tools = tools ?? toolExecutor.schemas   // one source of truth: the executor/registry
        self.configuration = configuration ?? AgentConfiguration()
        self.consent = consent ?? InMemoryAgentConsentStore()
        self.history = history ?? EmptyConversationHistory()
        self.memory = memory ?? EmptyAgentMemory()
        self.activeSession = activeSession   // nil = not wired → no block (see the property doc)
        self.spendGate = spendGate ?? UnlimitedAgentSpendGate()
        self.maxOutputTokens = maxOutputTokens
        self.now = now
        self.backoff = backoff
    }

    /// The REAL composition (Build E; extended Phase 5.2 Build 2b): a live `AgentLoop` over the shipped
    /// pieces — the chosen provider's adapter (streaming) with that provider's own Keychain key reader, built by
    /// `AIProviderSending`, the `AgentToolRegistry` over `context`, the UserDefaults consent store, and — the part
    /// that matters —
    /// **`StoreConversationHistory`, so the Phase 5.2 conversation window is actually wired.**
    ///
    /// **THIS IS THE ONLY SUPPORTED WAY TO BUILD A PRODUCTION LOOP. Do not construct `AgentLoop`
    /// directly from a surface.** Until Build 2b nothing called this, and the note-analysis card built
    /// its own loop instead — which silently got the EMPTY default history, with no test failing,
    /// because an empty history is legitimate for a one-shot card. A second surface copying that shape
    /// would have made the conversation window dead on arrival. `provider` and `consent` are injectable
    /// HERE (rather than by bypassing this factory) precisely so a scripted UI-test wiring still goes
    /// through the one place that remembers to attach history.
    ///
    /// Tools are omitted, so the loop sources its schemas from its tool executor (one source of truth): the read
    /// registry alone; with a `writeSink`, the read registry then the write executor; with a `health` seam, the Health
    /// family last (`AgentHealthToolExecutor`), whose schemas follow the Health consent of the provider chosen when
    /// the loop is built — `request_health_access` alone without it, `get_readiness` and `get_readiness_history` with
    /// it (agent-layer A49). The Health family is built over the SAME consent store as the loop's gate. No `health`
    /// seam = no Health tool. The turn gate in `run(input:)` still checks the workout scope alone.
    /// `configuration` nil = the choice's configuration (`AIProviderChoiceSource.configuration(for: choice)`:
    /// provider, model, effort, endpoint), read now; an explicit configuration wins. The model and effort sent and
    /// stamped are that configuration's, and with no `provider` its adapter is built for it. `choice` nil = the
    /// app's store. Every default is nil and resolved in the body to avoid the main-actor default-argument warning.
    static func live(context: ModelContext,
                     configuration: AgentConfiguration? = nil,
                     provider: LLMProvider? = nil,
                     consent: AgentConsentStore? = nil,
                     spendGate: AgentSpendGate? = nil,
                     writeSink: WriteProposalSink? = nil,
                     health: AgentHealthSeam? = nil,
                     choice: AIProviderChoiceStore? = nil) -> AgentLoop {
        let config = configuration ?? AIProviderChoiceSource.configuration(for: choice)
        let consentStore = consent ?? UserDefaultsAgentConsentStore(choice: choice)
        // Read-only unless a confirm SINK or a Health seam is supplied. With a sink, the single toolExecutor becomes
        // the composite of the untouched read registry + the write executor (write-tools Slice 1); with a Health seam,
        // the Health family joins it last, over `consentStore`.
        let read = AgentToolRegistry(context: context)
        let healthTools = health.map { AgentHealthToolExecutor(consent: consentStore, seam: $0, context: context) }
        let toolExecutor: ToolExecutor
        switch (writeSink, healthTools) {
        case let (sink?, family):
            toolExecutor = CompositeToolExecutor(read: read, write: WriteToolExecutor(context: context, sink: sink),
                                                 health: family)
        case let (nil, family?):
            toolExecutor = CompositeToolExecutor(read: read, health: family)
        case (nil, nil):
            toolExecutor = read
        }
        return AgentLoop(
            provider: provider ?? AIProviderSending.makeProvider(for: config),
            toolExecutor: toolExecutor,
            context: context,
            configuration: config,
            consent: consentStore,
            history: StoreConversationHistory(context: context),
            memory: StoreAgentMemory(context: context),
            // Component #11 (Slice 3a): the live path carries the ambient active-session block every turn.
            activeSession: StoreActiveSessionContext(context: context),
            // The REAL spend meter (#14): reads this month's turns, prices each at its own model's list
            // price (the table in AgentConfiguration), and compares against the operator's UserDefaults cap.
            // Injectable for the same reason `provider`/`consent` are — so a test path goes THROUGH this
            // factory rather than around it.
            spendGate: spendGate ?? AgentSpendMeter(context: context))
    }

    /// The CONSENT-GATED public entry (Build F, component #7). Enforces the `workout` consent scope
    /// BEFORE the first provider call: without consent the turn does not start (no provider call, no
    /// tokens spent, no tool execution) and NO `AgentTurn` is written — a distinct `.consentRequired`
    /// outcome, not an error and not a degraded turn. With consent it runs the turn normally.
    ///
    /// `statusNote` (Slice 3, D1): an optional TASK-SPECIFIC system note sent right after the user's message — Coach's
    /// copy status while a copy is active. It rides this request only and is NEVER persisted (only `userText` is).
    /// nil = no note, which is every caller except Coach mid-copy.
    func perform(userText: String, statusNote: String? = nil) async -> AgentRunOutcome {
        await run(input: .user(userText, statusNote: statusNote))
    }

    /// The AUTO-CONTINUATION entry (Phase 5.3c, Coach multi-step continuation). Fired by `CoachModel`
    /// after a user CONFIRMS a write and no confirm card is left pending, so Coach proposes the next
    /// step of a multi-step request — or recognises the task is done and stops — with no user nudge.
    ///
    /// It routes through the SAME gate sequence as `perform` (`run(input:)`), so a continuation inherits
    /// consent, the spend cap, and the exactly-one-`AgentTurn` accounting — it is a normal turn in every
    /// respect the loop cares about. The ONLY differences are its INPUT: it carries an outcome `signal`
    /// (see `CoachModel.continuationSignal`) placed as a SYSTEM message where the user message would go,
    /// and it persists an EMPTY `userText`, so NOTHING fabricated enters the saved conversation (D3d).
    /// It NEVER auto-executes a write: any write the continuation proposes still bails to a confirm card.
    func performContinuation(signal: String) async -> AgentRunOutcome {
        await run(input: .continuation(signal: signal))
    }

    /// The shared consent + spend pre-flight for BOTH a user turn and a continuation.
    private func run(input: AgentTurnInput) async -> AgentRunOutcome {
        let scope = AgentConsentScope.workout
        guard consent.isGranted(scope) else {
            return .consentRequired(scope: scope.rawValue)
        }
        // SPEND CAP (#14, Build 4) — the second pre-flight gate, checked in the same place and with the
        // same shape as consent: no provider call, no tokens, NO `AgentTurn`. Consent is tested FIRST
        // because it is a privacy boundary and the cap is only a cost guardrail; a user who has not
        // consented must not be told about their spend instead.
        //
        // This is a CROSS-TURN bound and is a different thing from `tokenBudgetPerTurn`, which bounds
        // ONE turn's tokens and stops its further tool rounds. This one decides whether a turn starts at all.
        // A continuation is subject to it too (Phase 5.3c): it is a real turn and it costs tokens.
        if spendGate.isAtCap() {
            return .capReached(message: spendGate.capMessage())
        }
        return .ran(await executeTurn(input: input))
    }

    /// Build the INITIAL per-turn message array (component #11, Slice 3a). **Pure and testable:** given
    /// the system content, the optional active-session block, the already-fitted history, and the user
    /// text, it returns `[system, (active-session block at INDEX 1 when present), ...history, user]`.
    ///
    /// The active-session block is a SEPARATE system message at index 1 — index 0 stays byte-identical, so
    /// the provider prefix cache still hits. A `nil` block (the provider was not wired) inserts nothing, so
    /// every existing non-live caller keeps its exact array; a wired provider always passes a non-nil block
    /// (detail, or the "No active workout session." line). Only this initial array is assembled here; the
    /// loop-iteration `function_call`/`tool_result` appends are unchanged.
    static func assembleInitialMessages(systemContent: String, activeSessionBlock: String?,
                                        dateAnchor: String? = nil,
                                        history: [LLMMessage], userText: String) -> [LLMMessage] {
        assembleInitialMessages(systemContent: systemContent, activeSessionBlock: activeSessionBlock,
                                dateAnchor: dateAnchor, history: history, input: .user(userText))
    }

    /// The per-turn DATE ANCHOR (Item 2 — relative-date fix). The model had no today-anchor anywhere and
    /// guessed which past session was "yesterday" (on device it copied the wrong day). This carries ONLY the
    /// per-turn DATUM — today's LOCAL date + weekday, in the same `localDayKey` "yyyy-MM-dd" the model-facing
    /// session list uses. The RULE for what to do with it (resolve relative days, don't guess, match yyyy-MM-dd
    /// against tool results) lives in the base system prompt (coach-scope-12), where it is CACHED rather than
    /// re-sent every turn — the base rule references "a separate message beginning 'Today is'", i.e. this one, so
    /// it works with the date in its own message. Computed from the INJECTABLE `now`, never `Date()`, so a test
    /// can pin the date.
    static func dateAnchorMessage(now: Date) -> String {
        let day = DateFormatter.localDayKey(from: now)
        let weekday = DateFormatter.localWeekday(from: now)
        return "Today is \(day) (\(weekday))."
    }

    /// The `input`-taking form (Phase 5.3c). A `.user` input appends the user message exactly as before;
    /// a `.continuation` input appends the outcome SIGNAL as a SYSTEM message in the position the user
    /// message would occupy — NO user message is fabricated (D3d). The Responses API generates the next
    /// assistant turn from an input list that ends in a system item; `OpenAIResponsesProvider` maps every
    /// message straight into `input` (it hoists none into an `instructions` field), so the signal keeps
    /// its latest-instruction position and a userless turn is a valid, drivable request.
    static func assembleInitialMessages(systemContent: String, activeSessionBlock: String?,
                                        dateAnchor: String? = nil,
                                        history: [LLMMessage], input: AgentTurnInput) -> [LLMMessage] {
        var messages = [LLMMessage(role: .system, content: systemContent)]
        if let block = activeSessionBlock {
            messages.append(LLMMessage(role: .system, content: block))   // index 1
        }
        // The per-turn DATE ANCHOR (Item 2) goes AFTER the ambient block (index 2 when the block is present)
        // and BEFORE the .user/.continuation switch, so it rides EVERY turn kind — user, continuation, and
        // no-active-session turns (where the block is the bare "No active workout session." line, the exact
        // case that failed on device). Index 0 (system prompt) stays the stable cache prefix; index 1 stays
        // the ambient block. `nil` = an unwired/legacy caller, which appends nothing (existing arrays intact).
        if let dateAnchor {
            messages.append(LLMMessage(role: .system, content: dateAnchor))
        }
        messages += history
        switch input {
        case .user(let text, let statusNote):
            messages.append(LLMMessage(role: .user, content: text))
            // Slice 3 (D1): the copy status note sits DIRECTLY after the user's message, at the END of the input —
            // the position a continuation's signal occupies. Index 0 (the cached system prompt) is untouched, so the
            // provider prefix cache still hits (session state at index 0 was rejected for exactly that reason).
            if let statusNote {
                messages.append(LLMMessage(role: .system, content: statusNote))
            }
        case .continuation(let signal):
            messages.append(LLMMessage(role: .system, content: signal))
        }
        return messages
    }

    /// The ungated turn-execution core. **`private` by design** — the ONLY caller is `perform`, so the
    /// consent gate cannot be skipped by any in-module entry point (see the type doc). Always returns
    /// (and persists) exactly one `AgentTurn`; never throws.
    @discardableResult
    private func executeTurn(input: AgentTurnInput) async -> AgentTurn {
        let start = now()
        // What is stored on the turn's `userText`: the real message for a user turn, EMPTY for a
        // continuation (its "input" is a system signal, not the user's words). An empty `userText` is
        // how `StoreConversationHistory` recognises a continuation turn and re-sends it assistant-only.
        let userText = input.persistedUserText
        // Reset FIRST, so every turn that executes — the no-streaming failed turn below included — starts with none.
        lastStopCause = nil

        // CAPABILITY CHECK (#20, Build 6) — before any provider call. LOCKED #2 makes streaming a
        // protocol-SHAPE decision, and this loop is built on it: text arrives as `textDelta` events
        // and the surface renders them as they land. A provider that cannot stream would leave the
        // user watching a spinner that never fills, so it is a KNOWN-UNSUPPORTED case that says so
        // (#13) rather than a silent dead surface.
        //
        // It records a FAILED turn rather than returning a distinct outcome: the consent and spend
        // gates answer "should this user's turn run?" and write nothing, whereas this is an
        // environment fault worth having in the turn log with its reason. `failed` is the existing
        // vocabulary for exactly that, so no new state is added.
        if !provider.capabilities.supportsStreaming {
            // Slice 1: an environment fault, not a provider error — no category fits, so it is `unknown` and the
            // surface shows the unknown copy. The plain reason stays in the record.
            let failure = AgentFailure(.unknown,
                                       detail: "This AI provider can't stream answers, which Coach needs. Nothing was sent.")
            lastFailure = failure
            let turn = AgentTurn(
                userText: userText, responseText: "", status: AgentTurnStatus.failed.rawValue,
                errorMessage: failure.recordedMessage(),
                modelId: configuration.modelId, reasoningEffort: configuration.reasoningEffort,
                promptVersion: configuration.promptVersion,
                durationMs: max(0, Int(now().timeIntervalSince(start) * 1000)))
            context.insert(turn)
            try? context.save()
            return turn
        }

        // The request is assembled INSIDE the core — after the consent gate, before the first provider
        // call — so `perform(userText:)` keeps its signature and the gate stays the sole unbypassable
        // entry. Order (fixed): SYSTEM PROMPT first, then the per-turn active-session block at index 1
        // (#11, Slice 3a), then the conversation window, then the current message.
        //
        // The SYSTEM PROMPT (Build 10a, S1–S10) is the single most stable content in the request, so it
        // goes FIRST — that is what lets provider prefix-caching discount the resends across a multi-step
        // turn (#14). `CoachSystemPrompt.withMemory` returns the WHOLE first system message: the base prompt,
        // an empty line, the app's-things block (`AgentThings.block`), then the user's durable memory (#17,
        // Build 8) after another empty line when there is any — ONE system message, the block never a message
        // of its own. Empty memory adds nothing, so a user with no stored facts sends the base prompt + the
        // block byte-for-byte. It is added ONCE per turn: subsequent iterations only APPEND function_call/
        // tool_result items to `messages`, so the prompt stays at index 0 and is sent once per request.
        //
        // Memory is read HERE, inside the consent-gated core — so consent withheld means no request is
        // made and NOTHING is transmitted (the read never happens); R6 delimiting lives in `withMemory`.
        //
        // The conversation window (L10) is TEXT ONLY (L10b), bounded oldest-first by the character
        // backstop (L10d); the current user message follows it (Build 1 / Build D1 shapes unchanged).
        // Component #11 (Slice 3a): read the ambient active-session context and format its block. `nil`
        // provider (not wired) → no block; a wired provider always yields a block (detail, or the
        // "No active workout session." line). The block is per-turn only — it enters the LOCAL `messages`
        // array here and is never written to the turn log.
        let activeSessionBlock = activeSession.map { ActiveSessionContext.block(for: $0.current()) }
        var messages = Self.assembleInitialMessages(
            systemContent: CoachSystemPrompt.withMemory(memory.currentMemories()),
            activeSessionBlock: activeSessionBlock,
            dateAnchor: Self.dateAnchorMessage(now: now()),   // Item 2: today's local date, from the injectable clock
            history: ConversationWindow.fit(
                history.priorExchanges(limit: configuration.historyExchangeLimit),
                characterBudget: configuration.historyCharacterBudget),
            input: input)
        var totals = TokenTotals()
        var text = ""
        var toolRecords: [ToolCallRecord] = []
        // Default is degraded: if the for-loop runs out of iterations without the model finishing,
        // that IS the cap-hit degraded case (cause: steps, set after the loop).
        var status: AgentTurnStatus = .degraded
        var errorMessage: String?
        lastFailure = nil

        iterations: for _ in 0..<Self.maxIterations {
            if Task.isCancelled { status = .cancelled; break }

            switch await performRound(messages: messages, text: &text, totals: &totals) {
            case .failed(let failure, let retries):
                status = .failed
                lastFailure = failure
                errorMessage = failure.recordedMessage(retries: retries)
                break iterations
            case .cancelled:
                status = .cancelled; break iterations
            case .outputLimitReached:
                // The reply was cut at the request's output limit (decision 18 of "coach-claude-default"): the turn
                // ends degraded with the text and usage that arrived — no further round (even if the round also
                // carried tool calls), no error message, no retry. REPLY LENGTH is the first cause: it wins over a
                // budget also exceeded by this round.
                status = .degraded; lastStopCause = .replyLength; break iterations
            case .answered(let toolCalls, let assistantPayload):
                if toolCalls.isEmpty {
                    // A FINISHED ANSWER: final text, no tools → done, whatever the turn's token total — the budget
                    // stops further work only, and there is none. (A payload is dropped.)
                    status = .completed; break iterations
                }
                // The budget, judged at the end of a round that asks for tools: over it, the turn stops here —
                // these tools are NOT run, no further round is sent, the text so far is kept, the payload is
                // dropped. "Over" is strictly greater than.
                if totals.total > effectiveTokenBudget {
                    status = .degraded; lastStopCause = .budget; break iterations
                }
                // Stateless threading (Build D1 — no previous_response_id): echo the assistant's own
                // function_call items FIRST, then their matching outputs, in the order the Responses
                // API expects (assistant tool calls, then tool results).
                //
                // The provider's own content of this round (decision 14 of "coach-claude-provider") rides the
                // FIRST echo of THIS round only, so a provider that needs it back gets it on the next request.
                // It stays on that echo in the local `messages` for the rest of the turn, is never attached to
                // a later round's echoes, and is never written to `AgentTurn` or history. nil = today's messages.
                for (index, call) in toolCalls.enumerated() {
                    messages.append(LLMMessage(functionCallID: call.id, name: call.name, argumentsJSON: call.argumentsJSON,
                                               assistantPayload: index == 0 ? assistantPayload : nil))
                }
                var cancelledDuringTools = false
                for call in toolCalls {
                    toolRecords.append(ToolCallRecord(name: call.name, arguments: call.argumentsJSON))
                    do {
                        let result = try await toolExecutor.execute(name: call.name, argumentsJSON: call.argumentsJSON)
                        messages.append(LLMMessage(toolResultCallID: call.id, output: bounded(result)))
                    } catch is CancellationError {
                        cancelledDuringTools = true; break
                    } catch {
                        // Component #2: a throwing tool returns the error to the model, not a crash.
                        let payload = "{\"error\":\(Self.jsonString(String(describing: error)))}"
                        messages.append(LLMMessage(toolResultCallID: call.id, output: bounded(payload)))
                    }
                }
                if cancelledDuringTools { status = .cancelled; break iterations }
                // else: loop again, sending the echoed function_call items + tool results back.
            }
        }
        // Every exit above that ends `degraded` names its cause; still degraded with none means the for-loop ran
        // out: the last allowed round asked for a tool (whose tools ran, as always) — STEPS.
        if status == .degraded, lastStopCause == nil { lastStopCause = .steps }

        let turn = AgentTurn(
            userText: userText,
            responseText: text,
            status: status,
            errorMessage: status == .failed ? errorMessage : nil,
            modelId: configuration.modelId,
            reasoningEffort: configuration.reasoningEffort,
            promptVersion: configuration.promptVersion,
            toolCallsJSON: Self.encode(toolRecords),
            inputTokens: totals.input,
            outputTokens: totals.output,
            reasoningTokens: totals.reasoning,
            durationMs: max(0, Int(now().timeIntervalSince(start) * 1000)))
        context.insert(turn)
        try? context.save()
        return turn
    }

    // MARK: - One provider round (with transient retry)

    private enum RoundResult {
        // stream completed cleanly; toolCalls may be empty (final text). `assistantPayload` is the provider's own
        // content of this round (`LLMEvent.assistantPayload`), nil when it sent none.
        case answered([ToolCallEvent], assistantPayload: String?)
        case failed(AgentFailure, retries: Int)   // the classified failure + how many retries were spent
        case cancelled
        case outputLimitReached   // the stream carried `LLMEvent.outputLimitReached`: the reply was cut off
        // No budget case: a round is always read to its end, and the caller judges the budget (it stops only a
        // round that asks for tools).
    }

    private struct ToolCallEvent {
        let id: String
        let name: String
        let argumentsJSON: String
    }

    /// Send once and consume the stream, retrying a RETRYABLE failure (≤ maxRetries) WITHOUT advancing the
    /// caller's iteration count. Token usage from every attempt (including retried ones) is accumulated into
    /// `totals` as it arrives.
    ///
    /// **Retry rule (Slice 1, E2).** A failure is retried only when BOTH hold: its category `isRetryable`
    /// (rateLimited / serverProblem / timeout — whether it arrived before the stream or in it), AND this
    /// attempt has produced NO output yet. "Output" = any `.textDelta` or `.toolCall` event seen on THIS
    /// attempt (`producedOutput`, reset at the top of every attempt). A round that has already streamed text
    /// FAILS instead: the text is already in `text` (inout, shared across rounds) and already on screen via the
    /// streaming tap, so a retry would show and store it twice. Usage events are not output — a retry after
    /// usage alone duplicates nothing — and neither is `outputLimitReached`.
    private func performRound(messages: [LLMMessage], text: inout String, totals: inout TokenTotals) async -> RoundResult {
        var attempt = 0
        while true {
            let request = LLMRequest(
                messages: messages, tools: tools,
                modelId: configuration.modelId,
                reasoningEffort: configuration.reasoningEffort,
                maxOutputTokens: maxOutputTokens,
                store: configuration.storeServerSide)
            var producedOutput = false
            do {
                let stream = try await provider.send(request)
                var toolCalls: [ToolCallEvent] = []
                // Local to ONE attempt of ONE round: a retried attempt starts without one.
                var assistantPayload: String?
                // Whether THIS attempt's stream carried `outputLimitReached` (a reply cut at the output limit).
                var limitReached = false
                var firstDeltaThisRound = true
                for try await event in stream {
                    switch event {
                    case .textDelta(let delta):
                        // The turn's `text` persists across rounds (inout), and `text += delta` inserts no
                        // separator — so a text emission in one round and another in a later round ran together
                        // (the device "…workout.\"Copied workout…" concatenation). Insert a paragraph break ONLY
                        // before THIS round's first delta, and only when text already carried from a prior round
                        // without trailing whitespace — NEVER between deltas of the same emission (that would break
                        // words). The stream marks the ROUND boundary (one performRound = one round); it does NOT
                        // mark output-item boundaries WITHIN a round, so two output_text items in a single round
                        // would still concatenate — not the observed case, and not detectable from these events.
                        if firstDeltaThisRound, let last = text.last, !last.isWhitespace {
                            text += "\n\n"
                        }
                        firstDeltaThisRound = false
                        producedOutput = true
                        text += delta
                    case .toolCall(let id, let name, let args):
                        producedOutput = true
                        toolCalls.append(ToolCallEvent(id: id, name: name, argumentsJSON: args))
                    case .assistantPayload(let payload):
                        // Not output (`producedOutput` untouched): nothing of it is shown or stored, so a retry
                        // after it duplicates nothing. The retry rule is unchanged.
                        assistantPayload = payload
                    case .usage(let input, let output, let reasoning):
                        totals.input += input
                        totals.output += output
                        totals.reasoning += reasoning
                        // No budget check here: the stream is read to its end, and the caller judges the total
                        // once the round is known to ask for tools or not.
                    case .outputLimitReached:
                        // Not output (`producedOutput` untouched): the retry rule is unchanged.
                        limitReached = true
                    case .completed:
                        break
                    }
                }
                // A stop mid-stream: a cancelled task's stream iterator returns nil rather than throwing, so the loop above
                // just ends — without this the round would read as answered and the turn record `completed`.
                if Task.isCancelled { return .cancelled }
                // A cut reply wins over everything else this round carried (tool calls, a total over the budget).
                if limitReached { return .outputLimitReached }
                return .answered(toolCalls, assistantPayload: assistantPayload)
            } catch let error as LLMError {
                switch error {
                case .failure(let failure):
                    guard failure.category.isRetryable, !producedOutput, attempt < Self.maxRetries else {
                        return .failed(failure, retries: attempt)
                    }
                    attempt += 1            // a retry — does NOT advance the loop iteration
                    await backoff(attempt)
                    continue
                case .missingKey:
                    return .failed(AgentFailureClassifier.missingKey, retries: attempt)
                case .cancelled:
                    return .cancelled
                }
            } catch is CancellationError {
                return .cancelled
            } catch {
                return .failed(AgentFailure(.unknown, detail: String(describing: error)), retries: attempt)
            }
        }
    }

    // MARK: - Helpers

    private struct TokenTotals {
        var input = 0
        var output = 0
        var reasoning = 0
        var total: Int { input + output + reasoning }
    }

    /// One tool call recorded for `AgentTurn.toolCallsJSON` — name + raw arguments JSON string.
    private struct ToolCallRecord: Codable {
        let name: String
        let arguments: String
    }

    private static func encode(_ records: [ToolCallRecord]) -> String {
        guard !records.isEmpty,
              let data = try? JSONEncoder().encode(records),
              let json = String(data: data, encoding: .utf8) else { return "[]" }
        return json
    }

    /// Apply this loop's configured tool-result cap. Instance-level so the limit comes from
    /// `AgentConfiguration` and never appears as a literal at the call site.
    private func bounded(_ result: String) -> String {
        Self.boundedToolResult(result, limit: configuration.toolResultCharacterLimit)
    }

    /// Bound ONE tool result before it is threaded back as `function_call_output` (L20).
    ///
    /// At or under the limit the result passes through **byte-identical**. Over the limit it is
    /// **REPLACED** by a well-formed JSON object — never chopped. Chopping a JSON payload mid-value
    /// yields invalid JSON, which the model must then either fail to parse or, worse, guess at; a
    /// replacement object is always parseable, says plainly that it is incomplete, still carries the
    /// leading partial data, and tells the model how to get a complete answer instead.
    ///
    /// This is the LOOP's cap: general across every tool, and independent of any self-limiting a tool
    /// does for itself (e.g. the registry's 20-session cap on `get_noted_sessions`).
    static func boundedToolResult(_ result: String, limit: Int) -> String {
        guard result.count > limit else { return result }
        let partial = String(result.prefix(max(0, limit)))
        let object: [String: Any] = [
            "status": "truncated",
            "originalCharacterCount": result.count,
            "characterLimit": limit,
            "partial": partial,
            "hint": "This tool result was too large to send in full, so only the first \(limit) "
                  + "characters are included and they may stop mid-value. Do not treat the partial "
                  + "text as the complete answer. Narrow the range, or call a more specific tool.",
        ]
        if let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
           let json = String(data: data, encoding: .utf8) {
            return json
        }
        // Serialization of a [String: Any] of strings and ints does not realistically fail; if it ever
        // did, still return VALID JSON rather than the oversized original.
        return "{\"status\":\"truncated\",\"characterLimit\":\(limit),"
             + "\"originalCharacterCount\":\(result.count),\"partial\":\(jsonString(partial))}"
    }

    /// JSON-encode a string to a quoted JSON literal (safe embedding of arbitrary error text).
    private static func jsonString(_ string: String) -> String {
        guard let data = try? JSONEncoder().encode(string),
              let json = String(data: data, encoding: .utf8) else { return "\"\"" }
        return json
    }
}

/// What drives ONE turn of the loop (Phase 5.3c, Coach multi-step continuation). Either a normal USER
/// message, or an auto-CONTINUATION that carries an outcome `signal` instead of user text.
///
/// A continuation exists so Coach can self-drive a multi-step task ("copy my Friday workout"): after the
/// user confirms one step, the loop runs a continuation turn so the model PROPOSES the next step (which
/// the user still confirms) — or says the task is done and stops. It never auto-writes.
enum AgentTurnInput {
    /// A normal user send — the message text, plus an optional TASK-SPECIFIC system note sent right after it (Slice 3:
    /// Coach's copy status). The note is never persisted: `persistedUserText` is the text alone.
    case user(String, statusNote: String? = nil)
    /// An auto-continuation. `signal` names the just-applied action and asks the model to propose the
    /// next step or stop; the loop places it as a SYSTEM message, never as user text.
    case continuation(signal: String)

    /// What is persisted to `AgentTurn.userText`. A continuation persists EMPTY — the signal is a system
    /// instruction, not the user's words — so no fabricated user text ever enters the turn log or the
    /// re-sent history window (D3d). `StoreConversationHistory` treats an empty-`userText` turn as
    /// assistant-only for exactly this reason.
    var persistedUserText: String {
        switch self {
        case .user(let text, _): return text   // the status note is NEVER saved
        case .continuation:   return ""
        }
    }
}

/// The outcome of a consent-gated `AgentLoop.perform(userText:)` / `performContinuation(signal:)` call.
/// A distinct type so a consent block is NOT conflated with an error or a degraded turn: it is a normal,
/// expected state in which nothing ran and no `AgentTurn` exists.
enum AgentRunOutcome {
    /// The turn ran (consent was present). Carries the single written `AgentTurn`.
    case ran(AgentTurn)
    /// The turn did not start — consent for `scope` is absent or out of date. No provider call was
    /// made, no tokens were spent, and no `AgentTurn` was written.
    case consentRequired(scope: String)
    /// The turn did not start — the period's spend has reached the operator's cap (#14). Same shape as
    /// `consentRequired`: no provider call, no tokens spent, no `AgentTurn` written. `message` is the
    /// plain user-facing reason, which the surface shows as a degradation line (#13) rather than an
    /// error — nothing went wrong, a limit was reached.
    case capReached(message: String)
}
