import Foundation

// THROWAWAY benchmark harness — NOT shipped app code. See README.md.
//
// Runs ONE fixed multi-step tool-calling task against a candidate OpenAI model
// and writes a human-readable result file the operator scores by hand. This
// resolves agent-layer open item Q4 (which cloud model to use). No app code is
// imported; no store is touched; the model's tool calls are answered from
// fixture.json.

@main
struct Benchmark {

    // The single, fixed benchmark question — identical across every run so
    // results are comparable.
    static let benchmarkQuestion = """
    Look at the last three months. Have my session notes lined up with how I actually performed? \
    Call out anything specific you find.
    """

    static let allowedEfforts: Set<String> = ["none", "low", "medium", "high", "xhigh", "max"]
    static let maxSteps = 8

    static func main() async {
        do {
            let (model, effort) = try parseArguments()
            let fixture = try loadFixture()
            let client = try OpenAIClient()

            let start = Date()
            let outcome = try await runConversation(client: client, model: model, effort: effort, fixture: fixture)
            let elapsed = Date().timeIntervalSince(start)

            let path = try writeResult(model: model, effort: effort, elapsed: elapsed, outcome: outcome)
            print("Wrote \(path)")
        } catch {
            FileHandle.standardError.write(Data("Error: \(error)\n".utf8))
            exit(1)
        }
    }

    // MARK: - The multi-step tool-calling loop

    struct Outcome {
        var toolCalls: [(name: String, arguments: String)] = []
        var finalAnswer: String = ""
        var inputTokens: Int = 0
        var outputTokens: Int = 0
        var steps: Int = 0
    }

    static func runConversation(
        client: OpenAIClient,
        model: String,
        effort: String,
        fixture: [String: Any]
    ) async throws -> Outcome {

        var outcome = Outcome()
        var input: [[String: Any]] = [["role": "user", "content": benchmarkQuestion]]
        var previousResponseID: String?

        while outcome.steps < maxSteps {
            outcome.steps += 1

            let result = try await client.stream(
                model: model,
                effort: effort,
                instructions: SystemPrompt.text,
                input: input,
                tools: ToolRegistry.schemas,
                previousResponseID: previousResponseID
            )

            previousResponseID = result.responseID
            outcome.inputTokens += result.usage?.inputTokens ?? 0
            outcome.outputTokens += result.usage?.outputTokens ?? 0
            if !result.text.isEmpty { outcome.finalAnswer = result.text }

            // No tool calls => the model has produced its final answer.
            if result.functionCalls.isEmpty { break }

            // Execute each tool call from the fixture and feed the outputs back.
            var nextInput: [[String: Any]] = []
            for call in result.functionCalls {
                outcome.toolCalls.append((name: call.name, arguments: call.arguments))
                let output = ToolRegistry.execute(name: call.name, argumentsJSON: call.arguments, fixture: fixture)
                nextInput.append([
                    "type": "function_call_output",
                    "call_id": call.callID,
                    "output": output
                ])
            }
            input = nextInput
        }

        return outcome
    }

    // MARK: - Arguments

    static func parseArguments() throws -> (model: String, effort: String) {
        var model: String?
        var effort = "medium"
        let args = Array(CommandLine.arguments.dropFirst())
        var i = 0
        while i < args.count {
            switch args[i] {
            case "--model":
                guard i + 1 < args.count else { throw BenchmarkError("--model requires a value.") }
                model = args[i + 1]; i += 2
            case "--effort":
                guard i + 1 < args.count else { throw BenchmarkError("--effort requires a value.") }
                effort = args[i + 1]; i += 2
            default:
                throw BenchmarkError("Unknown argument '\(args[i])'. Usage: --model <id> --effort <none|low|medium|high|xhigh|max>")
            }
        }
        guard let model, !model.isEmpty else {
            throw BenchmarkError("--model <id> is required.")
        }
        guard allowedEfforts.contains(effort) else {
            throw BenchmarkError("--effort must be one of none|low|medium|high|xhigh|max (got '\(effort)').")
        }
        return (model, effort)
    }

    // MARK: - Fixture

    static func loadFixture() throws -> [String: Any] {
        guard let url = Bundle.module.url(forResource: "fixture", withExtension: "json") else {
            throw BenchmarkError("fixture.json not found in the bundle.")
        }
        let data = try Data(contentsOf: url)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw BenchmarkError("fixture.json is not a JSON object.")
        }
        return object
    }

    // MARK: - Output

    static func writeResult(model: String, effort: String, elapsed: TimeInterval, outcome: Outcome) throws -> String {
        let iso = ISO8601DateFormatter()
        let timestamp = iso.string(from: Date())

        var lines: [String] = []
        lines.append("# Benchmark run")
        lines.append("")
        lines.append("- Model: \(model)")
        lines.append("- Effort: \(effort)")
        lines.append("- Timestamp: \(timestamp)")
        lines.append("- Elapsed: \(String(format: "%.1f", elapsed)) s")
        lines.append("- Steps (model turns): \(outcome.steps)")
        lines.append("- Input tokens: \(outcome.inputTokens)")
        lines.append("- Output tokens: \(outcome.outputTokens)")
        lines.append("")
        lines.append("## Question")
        lines.append("")
        lines.append(benchmarkQuestion)
        lines.append("")
        lines.append("## Tool calls (in order)")
        lines.append("")
        if outcome.toolCalls.isEmpty {
            lines.append("_(none — the model answered without calling any tool)_")
        } else {
            for (n, call) in outcome.toolCalls.enumerated() {
                lines.append("\(n + 1). `\(call.name)(\(call.arguments))`")
            }
        }
        lines.append("")
        lines.append("## Final answer")
        lines.append("")
        lines.append(outcome.finalAnswer.isEmpty ? "_(empty)_" : outcome.finalAnswer)
        lines.append("")

        let markdown = lines.joined(separator: "\n")

        let resultsDir = URL(fileURLWithPath: "results", isDirectory: true)
        try FileManager.default.createDirectory(at: resultsDir, withIntermediateDirectories: true)
        let safeModel = model.replacingOccurrences(of: "/", with: "_")
        let fileURL = resultsDir.appendingPathComponent("\(safeModel)-\(effort).md")
        try markdown.write(to: fileURL, atomically: true, encoding: .utf8)
        return fileURL.path
    }
}
