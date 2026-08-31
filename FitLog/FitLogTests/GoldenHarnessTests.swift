#if DEBUG
import XCTest
import SwiftData
@testable import FitLog

/// Build 11c — the golden-run HARNESS. Runs the 18 golden cases (`golden-set.json`) through the REAL
/// `AgentLoop` / `AgentToolRegistry` / `OpenAIResponsesProvider` against a TEMP COPY of `store-v12.sqlite`,
/// and writes RAW per-case results (`GoldenRunRecord` JSON). It does NOT compute cost and does NOT grade
/// answer quality — prices + the comparison table are 11c-report; quality is a human read (Q10).
///
/// **LOCKED #5 — no live call in the gate.** The test `throw`s `XCTSkip` when `OPENAI_API_KEY` is absent, so
/// the gate (no key) runs it SKIPPED and makes ZERO API calls. A real run is the operator's separate step:
///
///   OPENAI_API_KEY=sk-… \
///   xcodebuild -scheme FitLog -destination 'platform=iOS Simulator,name=iPhone 17' \
///     -only-testing:FitLogTests/GoldenHarnessTests test
///
/// Env knobs (all optional): `GOLDEN_MODEL` (default gpt-5.6-terra), `GOLDEN_EFFORT` (default low),
/// `GOLDEN_RUNS` (repetitions per case, default 1 — 11c-report computes frequency across repeats),
/// `GOLDEN_OUT` (output dir, default ~/fitlog-golden-runs equivalent host path).
///
/// Reuses the shipped seams (the 11c investigation): `GoldenCaseResult`/`GoldenRunRecord`/`GoldenRunStore`,
/// the memory fingerprint (`StoreAgentMemory.currentMemories()`), and `AgentLoop.perform`. It builds the loop
/// DIRECTLY (not via `AgentLoop.live`) for ONE reason: `live` hardcodes `AgentToolRegistry(context:)` with the
/// UserDefaults display-unit/bar-weight providers, and the golden figures are pinned in LBS — so the harness
/// injects `FixedDisplayUnitProvider("lbs")` + `FixedBarWeightProvider(20.41)` (those drive EVERY weight
/// conversion, not just get_settings). Everything else `live` wires is replicated: StoreConversationHistory,
/// StoreAgentMemory, granted consent, UnlimitedAgentSpendGate.
final class GoldenHarnessTests: XCTestCase {

    /// A `KeyProvider` reading `OPENAI_API_KEY` from the environment (no Keychain). Test-target only.
    struct EnvKeyProvider: KeyProvider {
        func apiKey() throws -> String {
            guard let k = ProcessInfo.processInfo.environment["OPENAI_API_KEY"], !k.isEmpty else {
                throw LLMError.missingKey
            }
            return k
        }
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

    private func fixtureURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/store-v12.sqlite")
    }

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

        // LOCKED #5 — no key ⇒ SKIP, zero API calls. This is the path the gate hits.
        guard let key = env["OPENAI_API_KEY"], !key.isEmpty else {
            throw XCTSkip("OPENAI_API_KEY not set — golden harness skipped (LOCKED #5: no live call in the gate).")
        }

        let fm = FileManager.default
        let src = fixtureURL()
        XCTAssertTrue(fm.fileExists(atPath: src.path), "store-v12 fixture missing at \(src.path)")

        // FIXTURE ISOLATION — work on a TEMP COPY; never open the committed fixture (a WAL-mode open respawns
        // sidecars next to it, the store-v12-build trap).
        let tmpDir = fm.temporaryDirectory.appendingPathComponent("golden-11c-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpDir) }
        let tmpStore = tmpDir.appendingPathComponent("store-v12.sqlite")
        try fm.copyItem(at: src, to: tmpStore)

        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, url: tmpStore, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = ModelContext(container)

        // Run parameters (overridable so 11c-report can sweep models later).
        let modelId = env["GOLDEN_MODEL"] ?? "gpt-5.6-terra"
        let effort = env["GOLDEN_EFFORT"] ?? "low"
        let runs = max(1, Int(env["GOLDEN_RUNS"] ?? "1") ?? 1)
        let agentConfig = AgentConfiguration(modelId: modelId, reasoningEffort: effort)

        let consent = InMemoryAgentConsentStore()
        consent.setDecision(granted: true, scope: .workout, version: AgentConsentScope.workout.currentVersion)

        // Build the loop DIRECTLY so the registry gets FIXED lbs/bar providers (see the type doc).
        // This REPLICATES AgentLoop.live's wiring (StoreConversationHistory, StoreAgentMemory, granted
        // consent, UnlimitedAgentSpendGate) and diverges ONLY to inject the fixed providers — keep it in
        // sync with AgentLoop.live if that factory's turn assembly changes.
        func makeLoop() -> AgentLoop {
            AgentLoop(
                provider: OpenAIResponsesProvider(configuration: agentConfig, keyProvider: EnvKeyProvider()),
                toolExecutor: AgentToolRegistry(context: context,
                                                displayUnitProvider: FixedDisplayUnitProvider("lbs"),
                                                barWeightProvider: FixedBarWeightProvider(20.41)),
                context: context,
                configuration: agentConfig,
                consent: consent,
                history: StoreConversationHistory(context: context),
                memory: StoreAgentMemory(context: context),
                spendGate: UnlimitedAgentSpendGate())
        }

        // Memory fingerprint — captured ONCE (item 4; AgentTurn drops the injected memory).
        let memoryFacts = StoreAgentMemory(context: context).currentMemories()
        var record = GoldenRunRecord(runId: UUID(), startedAt: Date(),
                                     goldenSetVersion: GoldenSetCatalog.version,
                                     memoryFacts: memoryFacts, results: [], partial: false, stopReason: nil)

        for runIndex in 1...runs {
            for c in selectedCases {
                // Collect EVERY AgentTurn this case creates (setups + graded) and delete them only at CASE END —
                // deleting a setup turn early would erase the history the follow-up graded turn needs.
                var caseTurns: [AgentTurn] = []

                // Setup turns first (if any), through the same context so they become history.
                for setupText in (Self.setupChains[c.id] ?? []) {
                    let outcome = await makeLoop().perform(userText: setupText)
                    if case .ran(let t) = outcome { caseTurns.append(t) }
                    else { record.partial = true; record.stopReason = "setup blocked for \(c.id)" }
                }

                // The graded turn — the case's own question.
                let outcome = await makeLoop().perform(userText: c.question)
                switch outcome {
                case .ran(let turn):
                    caseTurns.append(turn)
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

                // DELETE-AT-CASE-END — every turn this case created, only now that the graded turn has run.
                for t in caseTurns { context.delete(t) }
                try? context.save()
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
}
#endif
