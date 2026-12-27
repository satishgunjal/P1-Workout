#if DEBUG
import XCTest
import SwiftData
@testable import FitLog

/// Build 11c — the golden-run HARNESS. Runs the 18 golden cases (`golden-set.json`) through the REAL
/// `AgentLoop` / `AgentToolRegistry` and the REAL adapter of the provider named by `GOLDEN_PROVIDER` —
/// `OpenAIResponsesProvider` or `ClaudeMessagesProvider`, built by the app's own factory,
/// `AIProviderSending.makeProvider(for:keyProvider:)`, with an environment key reader (feature
/// "coach-claude-provider", decision 30) — against a TEMP COPY of `store-v12.sqlite`, and writes RAW per-case
/// results (`GoldenRunRecord` JSON). It does NOT compute cost and does NOT grade answer quality — prices + the
/// comparison table are 11c-report; quality is a human read (Q10).
///
/// **LOCKED #5 — no live call in the gate.** The test `throw`s `XCTSkip` when the chosen provider's key
/// variable (`ANTHROPIC_API_KEY` or `OPENAI_API_KEY`) is absent, so the gate (no key) runs it SKIPPED and makes
/// ZERO API calls. A real run is the operator's separate step:
///
///   . ../.claude/pinned-simulator.sh   # from FitLog/ — sets FITLOG_SIM_DEST to the pinned udid
///   ANTHROPIC_API_KEY=sk-ant-… \
///   xcodebuild -scheme FitLog -destination "$FITLOG_SIM_DEST" \
///     -only-testing:FitLogTests/GoldenHarnessTests test
///
/// (A name such as "iPhone 17" is ambiguous — more than one simulator can share it; the udid in
/// `.claude/pinned-simulator.sh` selects exactly one.) For the OpenAI baseline, set `GOLDEN_PROVIDER=openai` and
/// `OPENAI_API_KEY` instead (docs/testing-the-agent.md §6).
///
/// Env knobs (all optional): `GOLDEN_PROVIDER` (`anthropic` — unset, empty or blank gives the app's default,
/// `AIProvider.appDefault`, Anthropic — or `openai`; any other word fails the run before the key check),
/// `GOLDEN_MODEL` (default: the provider's default model; passed through as typed,
/// never replaced), `GOLDEN_EFFORT` (default: the provider's own effort — `medium` for Anthropic, `low` for OpenAI;
/// a set value wins, passed through as typed), `GOLDEN_RUNS` (repetitions per case, default 1 — 11c-report
/// computes frequency across repeats), `GOLDEN_OUT` (output dir, default ~/fitlog-golden-runs equivalent host path).
///
/// Reuses the shipped seams (the 11c investigation): `GoldenCaseResult`/`GoldenRunRecord`/`GoldenRunStore`,
/// the memory fingerprint (`StoreAgentMemory.currentMemories()`), and `AgentLoop.perform`. It builds the loop
/// DIRECTLY (not via `AgentLoop.live`) for ONE reason: `live` hardcodes `AgentToolRegistry(context:)` with the
/// UserDefaults display-unit/bar-weight providers, and the golden figures are pinned in LBS — so the harness
/// injects `FixedDisplayUnitProvider("lbs")` + `FixedBarWeightProvider(20.41)` (those drive EVERY weight
/// conversion, not just get_settings). Everything else `live` wires is replicated: StoreConversationHistory,
/// StoreAgentMemory, granted consent, UnlimitedAgentSpendGate.
final class GoldenHarnessTests: XCTestCase {

    /// A `KeyProvider` reading the environment variable `variable` (`OPENAI_API_KEY` or `ANTHROPIC_API_KEY`) —
    /// no Keychain. Test-target only.
    struct EnvKeyProvider: KeyProvider {
        let variable: String

        func apiKey() throws -> String {
            guard let k = ProcessInfo.processInfo.environment[variable], !k.isEmpty else {
                throw LLMError.missingKey
            }
            return k
        }
    }

    /// A `GOLDEN_PROVIDER` word that names neither provider.
    struct GoldenProviderError: Error, CustomStringConvertible, LocalizedError {
        let word: String
        var description: String { "GOLDEN_PROVIDER '\(word)' is neither openai nor anthropic" }
        var errorDescription: String? { description }
    }

    /// PURE: the provider named by `GOLDEN_PROVIDER`. nil, or empty once trimmed → the app's default provider,
    /// `AIProvider.appDefault` (Anthropic), read from the app's code; exactly "openai" or "anthropic" (the raw values)
    /// → that provider; anything else ("claude", "Anthropic") throws.
    static func goldenProvider(from word: String?) throws -> AIProvider {
        let trimmed = (word ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return AIProvider.appDefault }
        guard let provider = AIProvider(rawValue: trimmed) else { throw GoldenProviderError(word: trimmed) }
        return provider
    }

    /// PURE: the environment variable holding `provider`'s API key.
    static func keyVariable(for provider: AIProvider) -> String {
        switch provider {
        case .openAI: return "OPENAI_API_KEY"
        case .anthropic: return "ANTHROPIC_API_KEY"
        }
    }

    /// PURE: the effort named by `GOLDEN_EFFORT` (decision 13). nil (the variable unset) → the provider's own
    /// effort, `provider.reasoningEffort`, read from the app's code (`medium` for Anthropic, `low` for OpenAI); a
    /// set value wins and is passed through as typed.
    static func goldenEffort(from word: String?, provider: AIProvider) -> String {
        word ?? provider.reasoningEffort
    }

    /// Setup chains for the 3 follow-up cases (side table — golden-set.json stays id/question/knownGood/source).
    /// Each listed user turn runs (verbatim, dictation intact) through the SAME loop over the SAME temp context
    /// BEFORE the graded turn, so its persisted `AgentTurn` auto-surfaces as history. Only the graded turn
    /// (the case's own `question`) is recorded.
    static let setupChains: [String: [String]] = [
        "ambiguity-ask-day": ["What is my overhead press estimated 1RM?"],
        "followup-resolves-day": ["What is my one rap Max for deep?", "Set details on that day"],
        "rep-range-grounded-followup": ["What rep range suits hypertrophy?"],
    ]

    private static func mechanicalFailure(status: String, answer: String) -> Bool {
        status != AgentTurnStatus.completed.rawValue
            || answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @MainActor
    func testRunGoldenSet_realLoop_tempStoreV12() async throws {
        let env = ProcessInfo.processInfo.environment

        // Single-case filter (GOLDEN_CASE) — same env pattern as GOLDEN_RUNS (SIMCTL_CHILD_ passthrough at
        // invocation). Validated BEFORE the key skip so a bad id fails the run even with no key, rather than
        // reaching a real run and only then discovering the id matched nothing.
        let selectedCases = try GoldenSetCatalog.filteredCases(all: GoldenSetCatalog.cases,
                                                               caseID: env["GOLDEN_CASE"])

        // The provider (GOLDEN_PROVIDER, decision 30) — validated BEFORE the key skip too, so a misspelt provider
        // fails the run even with no key rather than silently running (or skipping) the other one.
        let provider = try Self.goldenProvider(from: env["GOLDEN_PROVIDER"])
        let keyVar = Self.keyVariable(for: provider)

        // LOCKED #5 — no key ⇒ SKIP, zero API calls. This is the path the gate hits.
        guard let key = env[keyVar], !key.isEmpty else {
            throw XCTSkip("\(keyVar) not set — golden harness skipped (LOCKED #5: no live call in the gate).")
        }

        let fm = FileManager.default

        // PER-CASE FIXTURE RESET (Phase 5.3): build a checkpointed pristine MASTER once, then reset every case
        // from it — a write case must not pollute the next. The committed fixture is never mutated, and the
        // master is never opened by SwiftData (so it never re-grows sidecars; every copy is complete).
        let master = try GoldenFixtureReset.makeMaster()
        defer { try? fm.removeItem(at: master.dir) }

        // Run parameters (overridable so 11c-report can sweep models later). The model is passed through AS TYPED
        // (never `AgentConfiguration.standard`, which would replace an id it doesn't list), with the provider's own
        // endpoint.
        let modelId = env["GOLDEN_MODEL"] ?? provider.defaultModelId
        let effort = Self.goldenEffort(from: env["GOLDEN_EFFORT"], provider: provider)
        let runs = max(1, Int(env["GOLDEN_RUNS"] ?? "1") ?? 1)
        let agentConfig = AgentConfiguration(provider: provider, modelId: modelId, reasoningEffort: effort,
                                             endpoint: provider.endpoint)
        _ = key   // read only to decide the skip; the adapter reads the key itself through `EnvKeyProvider`

        let consent = InMemoryAgentConsentStore()
        consent.setDecision(granted: true, scope: .workout, version: AgentConsentScope.workout.currentVersion)

        // Build the loop DIRECTLY so the registry gets FIXED lbs/bar providers (see the type doc).
        // This REPLICATES AgentLoop.live's wiring (StoreConversationHistory, StoreAgentMemory, granted
        // consent, UnlimitedAgentSpendGate, and — Slice 3b-0 — StoreActiveSessionContext so every turn
        // carries the index-1 active-session block) and diverges ONLY to inject the fixed providers — keep
        // it in sync with AgentLoop.live if that factory's turn assembly changes. store-v12 is all-finished,
        // so the block is the constant "No active workout session." line on every case.
        func makeLoop(context: ModelContext) -> AgentLoop {
            AgentLoop(
                provider: AIProviderSending.makeProvider(for: agentConfig,
                                                         keyProvider: EnvKeyProvider(variable: keyVar)),
                toolExecutor: AgentToolRegistry(context: context,
                                                displayUnitProvider: FixedDisplayUnitProvider("lbs"),
                                                barWeightProvider: FixedBarWeightProvider(20.41)),
                context: context,
                configuration: agentConfig,
                consent: consent,
                history: StoreConversationHistory(context: context),
                memory: StoreAgentMemory(context: context),
                activeSession: StoreActiveSessionContext(context: context),   // Slice 3b-0: match .live's index-1 block
                spendGate: UnlimitedAgentSpendGate())
        }

        // RUN-START INTEGRITY (layer a): a fresh copy of the master must match the FROZEN reference shape
        // (reset asserts it) — catches a corrupt/swapped fixture before any case runs. The injected-memory
        // fingerprint (item 4) is read from that same probe copy; it is identical across every reset.
        let probe = try GoldenFixtureReset.reset(from: master.url, into: master.dir)
        let memoryFacts = StoreAgentMemory(context: probe.context).currentMemories()
        var record = GoldenRunRecord(runId: UUID(), startedAt: Date(),
                                     goldenSetVersion: GoldenSetCatalog.version,
                                     memoryFacts: memoryFacts, results: [], partial: false, stopReason: nil)

        for runIndex in 1...runs {
            for c in selectedCases {
                // PER-CASE RESET — a pristine fixture for THIS case (integrity asserted inside reset()). No
                // delete-at-case-end is needed anymore: setup + graded turns write to THIS per-case store,
                // which is discarded when the next case resets, so nothing leaks between cases.
                let store = try GoldenFixtureReset.reset(from: master.url, into: master.dir)

                // Setup turns first (if any), through the per-case context so they become history.
                for setupText in (Self.setupChains[c.id] ?? []) {
                    let outcome = await makeLoop(context: store.context).perform(userText: setupText)
                    if case .ran = outcome {} else { record.partial = true; record.stopReason = "setup blocked for \(c.id)" }
                }

                // The graded turn — the case's own question.
                let outcome = await makeLoop(context: store.context).perform(userText: c.question)
                switch outcome {
                case .ran(let turn):
                    let mechFail = Self.mechanicalFailure(status: turn.status, answer: turn.responseText)
                    record.results.append(GoldenCaseResult(
                        caseId: c.id, question: c.question, answer: turn.responseText, status: turn.status,
                        modelId: turn.modelId, reasoningEffort: turn.reasoningEffort,
                        promptVersion: turn.promptVersion, toolCallsJSON: turn.toolCallsJSON,
                        inputTokens: turn.inputTokens, outputTokens: turn.outputTokens,
                        reasoningTokens: turn.reasoningTokens, durationMs: turn.durationMs))
                    let toolCount = (try? JSONSerialization.jsonObject(with: Data(turn.toolCallsJSON.utf8)))
                        .flatMap { ($0 as? [Any])?.count } ?? 0
                    print("[[11c]] run \(runIndex)/\(runs) case \(c.id): status=\(turn.status) tools=\(toolCount) " +
                          "in=\(turn.inputTokens) out=\(turn.outputTokens) reasoning=\(turn.reasoningTokens) " +
                          "dur=\(turn.durationMs)ms mechFail=\(mechFail)")
                case .capReached:
                    record.partial = true; record.stopReason = "spend cap reached"
                case .consentRequired:
                    record.partial = true; record.stopReason = "consent not granted"
                }
            }
        }

        // OUTPUT — one JSON file per model run (raw only): <model>-<effort>-<runId>.json.
        // Default output dir: <host home>/fitlog-golden-runs — no baked-in username. Inside a simulator
        // test process `NSHomeDirectory()` is the app CONTAINER, not the Mac home, so the sim-injected
        // `SIMULATOR_HOST_HOME` (the host user's home) is used, with `NSHomeDirectory()` as the plain-macOS
        // fallback. Resolves to the same path the operator has always used (~/fitlog-golden-runs on the Mac);
        // `GOLDEN_OUT` still overrides. The "[[11c]] wrote … to <path>" line below prints the resolved path.
        let hostHome = env["SIMULATOR_HOST_HOME"] ?? NSHomeDirectory()
        let outDir = URL(fileURLWithPath: env["GOLDEN_OUT"] ?? (hostHome + "/fitlog-golden-runs"))
        try fm.createDirectory(at: outDir, withIntermediateDirectories: true)
        let outURL = outDir.appendingPathComponent("\(modelId)-\(effort)-\(record.runId.uuidString).json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(record).write(to: outURL)
        print("[[11c]] wrote \(record.results.count) results to \(outURL.path)")

        XCTAssertEqual(record.results.count, selectedCases.count * runs,
                       "one graded result per selected case per run")
    }

    /// FREE static check (Slice 3b-0) — NO API key, NO paid call: proves the harness loop now injects the
    /// active-session block at index 1, matching `.live`, and that store-v12 (all-finished) makes it the
    /// constant "No active workout session." line. It captures the ACTUAL assembled request through a local
    /// recording provider, wired exactly as `makeLoop` above. Runs in the normal gate (unlike
    /// `testRunGoldenSet_realLoop_tempStoreV12`, which `XCTSkip`s without a key) — this is the static proof we
    /// could not do before, when the harness bypassed injection.
    @MainActor
    func testActiveSessionBlock_injectedInHarness_asNoActiveSessionLine() async throws {
        let fm = FileManager.default
        let master = try GoldenFixtureReset.makeMaster()
        defer { try? fm.removeItem(at: master.dir) }
        let store = try GoldenFixtureReset.reset(from: master.url, into: master.dir)

        // store-v12 is all-finished → no active session → the block is the constant line.
        XCTAssertNil(StoreActiveSessionContext(context: store.context).current(),
                     "store-v12 carries no active session")

        let consent = InMemoryAgentConsentStore()
        consent.setDecision(granted: true, scope: .workout, version: AgentConsentScope.workout.currentVersion)
        let provider = RecordingTextProvider()
        let loop = AgentLoop(
            provider: provider,
            toolExecutor: AgentToolRegistry(context: store.context,
                                            displayUnitProvider: FixedDisplayUnitProvider("lbs"),
                                            barWeightProvider: FixedBarWeightProvider(20.41)),
            context: store.context,
            configuration: AgentConfiguration(),
            consent: consent,
            history: StoreConversationHistory(context: store.context),
            memory: StoreAgentMemory(context: store.context),
            activeSession: StoreActiveSessionContext(context: store.context),
            spendGate: UnlimitedAgentSpendGate())

        _ = await loop.perform(userText: "hi")

        let requests = provider.requests
        let messages = try XCTUnwrap(requests.first).messages
        // index 0 = system prompt (unchanged); index 1 = the injected active-session block.
        guard case .text(.system, let block) = messages[1].kind else {
            return XCTFail("messages[1] is not a system message: \(messages[1].kind)")
        }
        XCTAssertEqual(block, "No active workout session.",
                       "the harness turn carries the constant active-session block at index 1")
    }

    // MARK: - The provider knob (decision 30) — FREE: no key, no send

    /// P11 (feature "coach-claude-default", slice 7, decision 22): unset, empty or blank → the app's default,
    /// Anthropic (a literal expectation here); `openai` and `anthropic` exactly name their provider.
    func testGoldenProviderKnob_defaultsToAnthropic_acceptsOpenAI_rejectsAnythingElse() throws {
        XCTAssertEqual(try Self.goldenProvider(from: nil), .anthropic, "unset → Anthropic")
        XCTAssertEqual(try Self.goldenProvider(from: ""), .anthropic, "empty → Anthropic")
        XCTAssertEqual(try Self.goldenProvider(from: "   "), .anthropic, "blank → Anthropic")
        XCTAssertEqual(try Self.goldenProvider(from: "openai"), .openAI)
        XCTAssertEqual(try Self.goldenProvider(from: "anthropic"), .anthropic)
        for word in ["claude", "Anthropic", "OpenAI", "anthropic-api"] {
            XCTAssertThrowsError(try Self.goldenProvider(from: word), "'\(word)' names neither provider") { error in
                XCTAssertEqual(String(describing: error),
                               "GOLDEN_PROVIDER '\(word)' is neither openai nor anthropic")
            }
        }
    }

    func testGoldenProviderKnob_keyVariableAndDefaultModel_followTheProvider() throws {
        XCTAssertEqual(Self.keyVariable(for: .openAI), "OPENAI_API_KEY")
        XCTAssertEqual(Self.keyVariable(for: .anthropic), "ANTHROPIC_API_KEY")
        XCTAssertEqual(Self.keyVariable(for: try Self.goldenProvider(from: nil)), "ANTHROPIC_API_KEY",
                       "unset GOLDEN_PROVIDER reads ANTHROPIC_API_KEY (the app's default, Anthropic)")
        XCTAssertEqual(Self.keyVariable(for: try Self.goldenProvider(from: "openai")), "OPENAI_API_KEY",
                       "GOLDEN_PROVIDER=openai reads OPENAI_API_KEY")
        XCTAssertEqual(AIProvider.openAI.defaultModelId, "gpt-5.6-terra", "GOLDEN_MODEL unset, OpenAI")
        XCTAssertEqual(AIProvider.anthropic.defaultModelId, "claude-sonnet-5-6", "GOLDEN_MODEL unset, Anthropic")
    }

    // MARK: - The effort knob (decision 13) — FREE: no key, no send

    func testGoldenEffortKnob_unsetFollowsTheProvider_aSetValueWins() {
        XCTAssertEqual(Self.goldenEffort(from: nil, provider: .anthropic), "medium", "unset, Anthropic")
        XCTAssertEqual(Self.goldenEffort(from: nil, provider: .openAI), "low", "unset, OpenAI")
        XCTAssertEqual(Self.goldenEffort(from: "high", provider: .anthropic), "high", "a set value wins")
        XCTAssertEqual(Self.goldenEffort(from: "low", provider: .anthropic), "low", "a set value wins")
        XCTAssertEqual(Self.goldenEffort(from: "medium", provider: .openAI), "medium", "a set value wins")
    }

    /// The harness's provider comes from the app's own factory with the environment reader. Constructed only —
    /// `send` is never called.
    @MainActor
    func testHarnessProvider_builtByTheAppsFactory_carriesTheEnvironmentKeyReader() {
        let config = AgentConfiguration(provider: .anthropic, modelId: "some-future-model", reasoningEffort: "low",
                                        endpoint: AIProvider.anthropic.endpoint)
        let made = AIProviderSending.makeProvider(for: config,
                                                  keyProvider: EnvKeyProvider(variable: "ANTHROPIC_API_KEY"))
        XCTAssertFalse(made is OpenAIResponsesProvider, "Anthropic never goes through the OpenAI adapter")
        guard let claude = made as? ClaudeMessagesProvider else {
            return XCTFail("Anthropic gives the Claude adapter — got \(type(of: made))")
        }
        XCTAssertEqual((claude.keyProvider as? EnvKeyProvider)?.variable, "ANTHROPIC_API_KEY",
                       "the harness's environment reader, not the Keychain")
        XCTAssertFalse(claude.keyProvider is KeychainKeyProvider)
        XCTAssertEqual(claude.configuration.modelId, "some-future-model", "the model as typed, never replaced")
        XCTAssertEqual(claude.configuration.endpoint.absoluteString, "https://api.anthropic.com/v1/messages")
    }

    @MainActor
    func testHarnessProvider_openAI_builtByTheAppsFactory_carriesTheEnvironmentKeyReader() {
        let config = AgentConfiguration(provider: .openAI, modelId: "some-future-model", reasoningEffort: "low",
                                        endpoint: AIProvider.openAI.endpoint)
        let made = AIProviderSending.makeProvider(for: config,
                                                  keyProvider: EnvKeyProvider(variable: "OPENAI_API_KEY"))
        XCTAssertFalse(made is ClaudeMessagesProvider, "OpenAI never goes through the Claude adapter")
        guard let openAI = made as? OpenAIResponsesProvider else {
            return XCTFail("OpenAI gives the OpenAI adapter — got \(type(of: made))")
        }
        XCTAssertEqual((openAI.keyProvider as? EnvKeyProvider)?.variable, "OPENAI_API_KEY",
                       "the harness's environment reader, not the Keychain")
        XCTAssertFalse(openAI.keyProvider is KeychainKeyProvider)
        XCTAssertEqual(openAI.configuration.modelId, "some-future-model", "the model as typed, never replaced")
        XCTAssertEqual(openAI.configuration.endpoint.absoluteString, "https://api.openai.com/v1/responses")
    }

    /// Records each request, then streams a one-token answer so the loop completes in one round — no tools, no
    /// network, no key. The request is inspected on the @MainActor test body (never inside the actor).
    @MainActor private final class RecordingTextProvider: LLMProvider {
        private(set) var requests: [LLMRequest] = []
        func send(_ request: LLMRequest) async throws -> AsyncThrowingStream<LLMEvent, Error> {
            requests.append(request)
            return AsyncThrowingStream<LLMEvent, Error> { c in
                c.yield(.textDelta("ok"))
                c.yield(.usage(inputTokens: 1, outputTokens: 1, reasoningTokens: 0))
                c.yield(.completed)
                c.finish()
            }
        }
    }
}
#endif
