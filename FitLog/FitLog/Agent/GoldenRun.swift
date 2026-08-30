import Foundation

/// One case's answer within a golden run. Carries everything needed to interpret a comparison MONTHS
/// later — the same fields `AgentTurn` stamps (modelId / reasoningEffort / promptVersion / tokens / tool
/// calls), because those are exactly what makes a swap or a prompt edit interpretable.
struct GoldenCaseResult: Codable, Identifiable, Equatable {
    let caseId: String
    let question: String
    let answer: String
    let status: String
    let modelId: String
    let reasoningEffort: String
    let promptVersion: String
    let toolCallsJSON: String
    let inputTokens: Int
    let outputTokens: Int
    let reasoningTokens: Int
    /// Wall-clock duration of the turn, stamped from `AgentTurn.durationMs` (Build 11c — the harness records
    /// it per case; 11c-report reads it). Additive; older callers that omit it round-trip fine.
    let durationMs: Int

    var id: String { caseId }
}

/// A whole golden run — a DIAGNOSTIC CORPUS, not a conversation.
///
/// **Persisted as a JSON FILE (not SwiftData), and golden turns are DELETED from the store.** A golden run
/// writes a transient `AgentTurn` per case (the loop always does; Build 11 does not touch the loop), the
/// runner captures its fields here, then DELETES the turn — so golden answers NEVER reach Coach's thread
/// or the store at rest (`CoachModel.loadThread` reads `AgentTurn`, and there are none left). File storage
/// needs no schema change and mirrors `AgentTurn`'s own diagnostic / excluded-from-backup stance.
struct GoldenRunRecord: Codable, Equatable {
    let runId: UUID
    let startedAt: Date
    let goldenSetVersion: String

    /// The MEMORY FINGERPRINT captured at run time (the item-4 fix): the stored `AgentMemory` facts,
    /// verbatim. `AgentTurn` does NOT persist the assembled prompt or the injected memory, so this is the
    /// ONLY record of what memory shaped this run. A run-vs-run comparison (Build 12: with-primer vs
    /// without) is only CLEAN when this — and modelId / reasoningEffort / promptVersion (on each result) —
    /// match across the two runs; otherwise the comparison moves more than one variable, and the reader
    /// must know that. See `GoldenComparison.provenance`.
    let memoryFacts: [String]

    var results: [GoldenCaseResult]

    /// True when the run stopped early (cancelled, or blocked by the spend cap / missing consent). A
    /// partial run must READ as partial — the comparison view says so and does not pretend the missing
    /// cases passed.
    var partial: Bool

    /// A short reason when `partial` (e.g. "stopped", "spend cap reached", "consent not granted"), else nil.
    var stopReason: String?
}

/// Reads/writes golden run records as JSON files under Application Support/GoldenRuns/. Injectable
/// directory so tests use a temp dir and never touch the real container.
struct GoldenRunStore {
    private let directory: URL

    init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("GoldenRuns", isDirectory: true)
    }

    func save(_ record: GoldenRunRecord) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let stamp = Int(record.startedAt.timeIntervalSince1970)
        let url = directory.appendingPathComponent("golden-run-\(stamp).json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(record).write(to: url)
    }

    /// Delete every stored golden run (Build 9d, for delete-all). Golden runs hold the user's questions
    /// and the model's answers, so "delete all agent data" includes them — an all-except-one-folder wipe
    /// would be a promise with a footnote. Best-effort: removes the directory if present; a missing dir
    /// (the release/no-runs case) is a no-op, not a failure.
    func deleteAll() {
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        do { try FileManager.default.removeItem(at: directory) }
        catch { print("[FitLog] ⚠️ Golden-run delete-all failed: \(error)") }
    }

    /// The most recent run on disk, or nil if none.
    func latest() -> GoldenRunRecord? {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil) else { return nil }
        return files
            .filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(GoldenRunRecord.self, from: Data(contentsOf: $0)) }
            .max { $0.startedAt < $1.startedAt }
    }
}

/// One row of the comparison: a golden case beside its answer from a run (nil = the run did not cover it).
struct GoldenPair: Identifiable, Equatable {
    let caseId: String
    let question: String
    let knownGood: String
    let source: String
    let newAnswer: String?      // nil = not run in this record
    let newStatus: String?
    let promptVersion: String?

    var id: String { caseId }
    var wasRun: Bool { newAnswer != nil }
}

/// PURE comparison logic (no view, no network) — the testable core of the golden-set screen.
enum GoldenComparison {
    /// Pair every case in `set` with its result from `run` (matched by id). Cases the run did not cover
    /// carry a nil answer, so a PARTIAL run reads as partial rather than looking complete.
    static func pairs(set: GoldenSet, run: GoldenRunRecord?) -> [GoldenPair] {
        let byId = Dictionary(uniqueKeysWithValues: (run?.results ?? []).map { ($0.caseId, $0) })
        return set.cases.map { c in
            let r = byId[c.id]
            return GoldenPair(caseId: c.id, question: c.question, knownGood: c.knownGood, source: c.source,
                              newAnswer: r?.answer, newStatus: r?.status, promptVersion: r?.promptVersion)
        }
    }

    /// A one-line PROVENANCE banner for a run: the inputs a future comparison must match to be clean.
    /// **This is what makes Build 12's with/without-primer comparison honest** — it states the modelId,
    /// effort, promptVersion, and memory fingerprint the run used. If two runs' banners differ, the
    /// comparison moves more than one variable.
    static func provenance(_ run: GoldenRunRecord?) -> String {
        guard let run else { return "No run yet — tap Run to record answers for the current build." }
        let first = run.results.first
        let model = first.map { "\($0.modelId) · \($0.reasoningEffort) · \($0.promptVersion)" } ?? "no cases run"
        let mem = run.memoryFacts.isEmpty
            ? "no stored memory"
            : "\(run.memoryFacts.count) memory fact\(run.memoryFacts.count == 1 ? "" : "s")"
        let partial = run.partial ? " · PARTIAL (\(run.stopReason ?? "stopped"))" : ""
        return "\(model) · \(mem)\(partial). A comparison against another run is only clean when these match."
    }
}

/// The cost PREVIEW shown before a run starts — computed from the configured prices and the per-case
/// token estimate. A run costs real money and is a significant single spend, so the operator sees the
/// figure first.
enum GoldenTokenEstimate {
    static func estimatedUSD(cases: Int, prices: AgentTokenPrices) -> Double {
        let per = GoldenSetCatalog.estimatedTokensPerCase
        return prices.cost(inputTokens: per.input * cases,
                           outputTokens: per.output * cases,
                           reasoningTokens: per.reasoning * cases)
    }
}
