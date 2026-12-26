import Foundation

// MARK: - 11c-report
//
// Reads one or more raw golden-run JSON files (the `GoldenRunRecord` shape the Build 11c harness writes) and
// prints a readable Markdown report to stdout: per case — tools called, tokens (in/out/reasoning), COST,
// duration, status — with the answer placed BESIDE the case's `knownGood` for a HUMAN to compare (Q10).
// It does NOT grade answers. Run totals + FLAGS at the end.
//
// Prices live in THIS tool (dated + sourced), keyed by model id — a map built for many models, populated for
// gpt-5.6-terra and five Claude models (claude-sonnet-5-6, claude-opus-5-6, claude-haiku-5-5, and the
// claude-sonnet-5-5 and claude-opus-5-5 that earlier runs used). An unknown model FLAGS ("no price for <id>") rather than costing zero. Rates are SHORT-CONTEXT; a case whose inputTokens
// exceed the long-context threshold is FLAGGED and NOT silently costed at short rates. Multi-run: pass several
// JSON paths → per-case side-by-side (e.g. a terra run beside a Claude run).

// MARK: Price table (dated + sourced — do not bake bare literals)

struct ModelRates {
    let inputPerM: Double        // USD per 1M input tokens
    let outputPerM: Double       // USD per 1M output tokens
    let reasoningPerM: Double    // USD per 1M reasoning tokens
    let source: String
    let verified: String         // YYYY-MM-DD
    let note: String
}

/// Long-context boundary: above this many INPUT tokens on a single request, the long-context meter applies
/// (2x input, 1.5x output for the full request). The report assumes SHORT-context; a case over this is
/// FLAGGED and left uncosted rather than silently under-priced.
let longContextInputThreshold = 272_000

let priceTable: [String: ModelRates] = [
    "gpt-5.6-terra": ModelRates(
        inputPerM: 2.00,
        outputPerM: 12.00,
        reasoningPerM: 12.00,   // Terra bills reasoning under the output meter
        source: "OpenAI pricing page (developers.openai.com/api/docs/pricing)",
        verified: "2026-08-30",
        note: "SHORT-CONTEXT rates. Long-context meter (2x input, 1.5x output) applies for prompts >272K input tokens."
    ),
    // The Claude models: the three Coach can be pointed at (claude-sonnet-5-6, claude-opus-5-6, claude-haiku-5-5),
    // and the two 5.5 models earlier runs used (feature "coach-claude-provider", decision 31). Claude bills
    // extended-thinking tokens as output, so reasoning is at the output rate.
    "claude-sonnet-5-6": ModelRates(
        inputPerM: 2.00,
        outputPerM: 10.00,
        reasoningPerM: 10.00,   // thinking tokens are billed at the output rate
        source: "Anthropic pricing page (platform.claude.com/docs/en/about-claude/pricing)",
        verified: "2026-12-26",
        note: "List rates; reasoning (thinking) tokens at the output rate."
    ),
    "claude-opus-5-6": ModelRates(
        inputPerM: 4.00,
        outputPerM: 20.00,
        reasoningPerM: 20.00,   // thinking tokens are billed at the output rate
        source: "Anthropic pricing page (platform.claude.com/docs/en/about-claude/pricing)",
        verified: "2026-12-26",
        note: "List rates; reasoning (thinking) tokens at the output rate."
    ),
    "claude-sonnet-5-5": ModelRates(
        inputPerM: 2.00,
        outputPerM: 10.00,
        reasoningPerM: 10.00,   // thinking tokens are billed at the output rate
        source: "Anthropic pricing page (platform.claude.com/docs/en/about-claude/pricing)",
        verified: "2026-12-12",
        note: "List rates; reasoning (thinking) tokens at the output rate."
    ),
    "claude-haiku-5-5": ModelRates(
        inputPerM: 0.10,
        outputPerM: 0.50,
        reasoningPerM: 0.50,    // thinking tokens are billed at the output rate
        source: "Anthropic pricing page (platform.claude.com/docs/en/about-claude/pricing)",
        verified: "2026-12-12",
        note: "List rates for prompts up to 100,000 tokens; reasoning (thinking) tokens at the output rate."
    ),
    "claude-opus-5-5": ModelRates(
        inputPerM: 4.00,
        outputPerM: 20.00,
        reasoningPerM: 20.00,   // thinking tokens are billed at the output rate
        source: "Anthropic pricing page (platform.claude.com/docs/en/about-claude/pricing)",
        verified: "2026-12-12",
        note: "List rates; reasoning (thinking) tokens at the output rate."
    ),
    // Add other models here as `id: ModelRates(...)` when a run against them exists.
]

// MARK: - Input shapes (mirror the committed GoldenRunRecord / GoldenCaseResult JSON contract)

struct CaseResult: Decodable {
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
    let durationMs: Int
}

struct RunRecord: Decodable {
    let runId: String
    let startedAt: String
    let goldenSetVersion: String
    let memoryFacts: [String]
    let partial: Bool
    let stopReason: String?      // absent in JSON when nil (encoder omits nil optionals)
    let results: [CaseResult]
}

struct GoldenCase: Decodable { let id: String; let question: String; let knownGood: String; let source: String }
struct GoldenSet: Decodable { let version: String; let cases: [GoldenCase] }

// MARK: - Helpers

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data(("11c-report: " + message + "\n").utf8))
    exit(1)
}

/// Tool names (in order) parsed from a `toolCallsJSON` array-of-objects string.
func toolNames(_ json: String) -> [String] {
    guard let data = json.data(using: .utf8),
          let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
    return arr.compactMap { $0["name"] as? String }
}

func money(_ v: Double) -> String { String(format: "$%.4f", v) }

/// Per-case cost, or a flag reason when it cannot be costed (unknown model / long-context).
struct CaseCost { let usd: Double?; let flag: String? }

func cost(for r: CaseResult) -> CaseCost {
    guard let rates = priceTable[r.modelId] else {
        return CaseCost(usd: nil, flag: "no price for model '\(r.modelId)'")
    }
    if r.inputTokens > longContextInputThreshold {
        return CaseCost(usd: nil, flag: "LONG-CONTEXT: \(r.inputTokens) input tokens > \(longContextInputThreshold); short-context rate NOT applied")
    }
    let usd = Double(r.inputTokens) / 1_000_000 * rates.inputPerM
            + Double(r.outputTokens) / 1_000_000 * rates.outputPerM
            + Double(r.reasoningTokens) / 1_000_000 * rates.reasoningPerM
    return CaseCost(usd: usd, flag: nil)
}

// MARK: - Locate golden-set.json (committed asset) and the run files

func repoGoldenSetURL() -> URL? {
    // 1) from the source location (#filePath → repo/tools/agent-report/Sources/agent-report/main.swift)
    var u = URL(fileURLWithPath: #filePath)
    for _ in 0..<5 { u.deleteLastPathComponent() }   // → repo root
    let fromSource = u.appendingPathComponent("FitLog/FitLog/Resources/golden-set.json")
    if FileManager.default.fileExists(atPath: fromSource.path) { return fromSource }
    // 2) relative to CWD (running from the repo root)
    let fromCWD = URL(fileURLWithPath: "FitLog/FitLog/Resources/golden-set.json")
    if FileManager.default.fileExists(atPath: fromCWD.path) { return fromCWD }
    return nil
}

func defaultRunFiles() -> [URL] {
    let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("fitlog-golden-runs")
    guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])
        .filter({ $0.pathExtension == "json" }) else { return [] }
    let newest = files.sorted {
        let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        return a > b
    }.first
    return newest.map { [$0] } ?? []
}

// MARK: - Argument parsing

var runPaths: [String] = []
var goldenOverride: String?
var it = CommandLine.arguments.dropFirst().makeIterator()
while let a = it.next() {
    switch a {
    case "--golden": goldenOverride = it.next()
    case "-h", "--help":
        print("""
        Usage: agent-report [run1.json [run2.json …]] [--golden path/to/golden-set.json]
          No run paths → the newest JSON in ~/fitlog-golden-runs.
          Several run paths → per-case side-by-side (model-swap comparison).
        Reads JSON only; no model call, no key, no network.
        """)
        exit(0)
    default: runPaths.append(a)
    }
}

let runURLs = runPaths.isEmpty ? defaultRunFiles() : runPaths.map { URL(fileURLWithPath: $0) }
if runURLs.isEmpty { fail("no run JSON given and none found in ~/fitlog-golden-runs") }

guard let goldenURL = goldenOverride.map({ URL(fileURLWithPath: $0) }) ?? repoGoldenSetURL() else {
    fail("could not locate golden-set.json (pass --golden <path>)")
}

let decoder = JSONDecoder()
let goldenSet: GoldenSet
do { goldenSet = try decoder.decode(GoldenSet.self, from: Data(contentsOf: goldenURL)) }
catch { fail("failed to read golden set at \(goldenURL.path): \(error)") }
let knownGood = Dictionary(uniqueKeysWithValues: goldenSet.cases.map { ($0.id, $0.knownGood) })

struct LoadedRun { let label: String; let record: RunRecord; let byCase: [String: CaseResult] }
var runs: [LoadedRun] = []
for url in runURLs {
    let rec: RunRecord
    do { rec = try decoder.decode(RunRecord.self, from: Data(contentsOf: url)) }
    catch { fail("failed to decode run \(url.lastPathComponent): \(error)") }
    let byCase = Dictionary(rec.results.map { ($0.caseId, $0) }, uniquingKeysWith: { a, _ in a })
    runs.append(LoadedRun(label: url.deletingPathExtension().lastPathComponent, record: rec, byCase: byCase))
}

// MARK: - Report

var out = ""
func p(_ s: String = "") { out += s + "\n" }

p("# 11c golden-run report")
p()
p("- Golden set (asset): **\(goldenSet.version)**, \(goldenSet.cases.count) cases")
for r in runs {
    p("- Run `\(r.label)`: golden-set-version **\(r.record.goldenSetVersion)**, \(r.record.results.count) results, " +
      "started \(r.record.startedAt)\(r.record.partial ? " — PARTIAL (\(r.record.stopReason ?? "?"))" : "")")
    if r.record.goldenSetVersion != goldenSet.version {
        p("  - ⚠️ FLAG: run's golden-set version (\(r.record.goldenSetVersion)) ≠ current asset (\(goldenSet.version)) — figures may be pinned to a different snapshot.")
    }
    if !r.record.memoryFacts.isEmpty { p("  - memory fingerprint: \(r.record.memoryFacts.count) fact(s): \(r.record.memoryFacts.joined(separator: " | "))") }
}
p()
p("_Quality is a human read (Q10): the answer is placed beside `knownGood`; this tool does NOT grade._")
p()

var flags: [String] = []

p("## Cases (golden-set order)")
for gc in goldenSet.cases {
    p()
    p("### \(gc.id)")
    p()
    p("**knownGood:** \(knownGood[gc.id] ?? "(missing)")")
    for r in runs {
        p()
        p(runs.count > 1 ? "**Run `\(r.label)`:**" : "**Result:**")
        guard let res = r.byCase[gc.id] else {
            p("- (not run in this record)")
            continue
        }
        let names = toolNames(res.toolCallsJSON)
        let c = cost(for: res)
        let costStr: String
        if let usd = c.usd { costStr = money(usd) }
        else { costStr = "N/A — " + (c.flag ?? "uncosted"); flags.append("\(gc.id) [\(r.label)]: \(c.flag ?? "uncosted")") }
        if res.status != "completed" { flags.append("\(gc.id) [\(r.label)]: status=\(res.status)") }
        p("- model: `\(res.modelId)` · effort: `\(res.reasoningEffort)` · prompt: `\(res.promptVersion)` · status: **\(res.status)**")
        p("- tools (\(names.count)): \(names.isEmpty ? "—" : names.joined(separator: ", "))")
        p("- tokens: in \(res.inputTokens) · out \(res.outputTokens) · reasoning \(res.reasoningTokens)")
        p("- cost: **\(costStr)** · duration: \(res.durationMs) ms")
        p("- answer:")
        p("  > " + res.answer.replacingOccurrences(of: "\n", with: "\n  > "))
    }
}

p()
p("## Run totals")
for r in runs {
    let rs = r.record.results
    let tin = rs.reduce(0) { $0 + $1.inputTokens }
    let tout = rs.reduce(0) { $0 + $1.outputTokens }
    let trea = rs.reduce(0) { $0 + $1.reasoningTokens }
    var totalCost = 0.0; var uncosted = 0
    for res in rs { if let u = cost(for: res).usd { totalCost += u } else { uncosted += 1 } }
    let durs = rs.map { $0.durationMs }.sorted()
    let totalDur = durs.reduce(0, +)
    let median = durs.isEmpty ? 0 : (durs.count % 2 == 1 ? durs[durs.count/2] : (durs[durs.count/2 - 1] + durs[durs.count/2]) / 2)
    var statusCounts: [String: Int] = [:]
    for res in rs { statusCounts[res.status, default: 0] += 1 }
    p()
    p("**Run `\(r.label)`** — \(rs.count) cases")
    p("- status: \(statusCounts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ", "))")
    p("- tokens: in \(tin) · out \(tout) · reasoning \(trea)")
    p("- cost: **\(money(totalCost))**\(uncosted > 0 ? " (\(uncosted) case(s) uncosted — see flags)" : "")")
    p("- duration: total \(totalDur) ms · median \(median) ms")
}

p()
p("## Flags")
if flags.isEmpty { p("- none") } else { for f in flags { p("- ⚠️ \(f)") } }

p()
p("## Prices used")
for (id, r) in priceTable.sorted(by: { $0.key < $1.key }) {
    p("- `\(id)`: input \(money(r.inputPerM))/1M · output \(money(r.outputPerM))/1M · reasoning \(money(r.reasoningPerM))/1M — source: \(r.source); verified \(r.verified). \(r.note)")
}

print(out, terminator: "")
