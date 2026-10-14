import Foundation

// THROWAWAY benchmark harness — NOT shipped app code.
//
// Minimal client for the OpenAI RESPONSES API using STREAMING (not the legacy
// chat-completions endpoint). Streaming is used deliberately: LOCKED agent-layer
// decision #2 makes streaming a protocol-SHAPE choice, so the harness proves the
// streaming + tool-call shape now, before the app's LLMProvider protocol is
// written.
//
// The API key is read ONLY from the OPENAI_API_KEY environment variable — never
// from Keychain, a file, or a literal — and is never printed.

struct BenchmarkError: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { self.description = message }
}

struct ModelUsage {
    var inputTokens: Int
    var outputTokens: Int
}

struct FunctionCall {
    let callID: String
    let name: String
    let arguments: String
}

/// The result of ONE streamed request/response.
struct StreamResult {
    var responseID: String?
    var text: String = ""
    var functionCalls: [FunctionCall] = []
    var usage: ModelUsage?
}

// MARK: - Streaming event decoding

private struct StreamEvent: Decodable {
    let type: String
    let delta: String?
    let item: OutputItem?
    let response: ResponseObject?
}

private struct OutputItem: Decodable {
    let type: String?
    let id: String?
    let call_id: String?
    let name: String?
    let arguments: String?
}

private struct ResponseObject: Decodable {
    let id: String?
    let usage: Usage?
}

private struct Usage: Decodable {
    let input_tokens: Int?
    let output_tokens: Int?
}

struct OpenAIClient {
    let apiKey: String
    let endpoint = URL(string: "https://api.openai.com/v1/responses")!

    /// A no-store session, the same rule as the app's `NoStoreNetworkSession` (FitLog roadmap (db),
    /// 2026-10-12): the system's shared session caches on disk, which would keep the `Authorization:
    /// Bearer` header — the API key — and the responses in this tool's cache. Ephemeral, `urlCache = nil`,
    /// cache policy ignoring local data; built once and reused.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }()

    init() throws {
        guard let key = ProcessInfo.processInfo.environment["OPENAI_API_KEY"], !key.isEmpty else {
            throw BenchmarkError("OPENAI_API_KEY is not set. Export it before running (see README).")
        }
        self.apiKey = key
    }

    /// Perform one streamed Responses-API request.
    /// - Parameters:
    ///   - input: conversation items for THIS turn (user message, or function_call_output items).
    ///   - previousResponseID: chains onto the prior response (server-side state); nil on the first turn.
    func stream(
        model: String,
        effort: String,
        instructions: String,
        input: [[String: Any]],
        tools: [[String: Any]],
        previousResponseID: String?
    ) async throws -> StreamResult {

        var body: [String: Any] = [
            "model": model,
            "instructions": instructions,
            "input": input,
            "tools": tools,
            "stream": true
        ]
        if let previousResponseID { body["previous_response_id"] = previousResponseID }
        // Reasoning effort applies to reasoning models; "none" means omit it.
        if effort != "none" { body["reasoning"] = ["effort": effort] }

        guard JSONSerialization.isValidJSONObject(body) else {
            throw BenchmarkError("Failed to build a valid JSON request body.")
        }
        let payload = try JSONSerialization.data(withJSONObject: body)

        var request = URLRequest(url: endpoint)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.httpBody = payload

        let (bytes, response) = try await Self.session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw BenchmarkError("No HTTP response.")
        }
        guard http.statusCode == 200 else {
            var raw = ""
            for try await line in bytes.lines { raw += line + "\n" }
            throw BenchmarkError("HTTP \(http.statusCode): \(raw)")
        }

        var result = StreamResult()
        let decoder = JSONDecoder()

        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let payloadText = line.dropFirst("data:".count).trimmingCharacters(in: .whitespaces)
            if payloadText.isEmpty || payloadText == "[DONE]" { continue }
            guard let data = payloadText.data(using: .utf8),
                  let event = try? decoder.decode(StreamEvent.self, from: data) else { continue }

            switch event.type {
            case "response.output_text.delta":
                if let delta = event.delta { result.text += delta }

            case "response.output_item.done":
                if let item = event.item, item.type == "function_call",
                   let name = item.name, let callID = item.call_id {
                    result.functionCalls.append(
                        FunctionCall(callID: callID, name: name, arguments: item.arguments ?? "{}")
                    )
                }

            case "response.completed", "response.incomplete":
                result.responseID = event.response?.id
                if let usage = event.response?.usage {
                    result.usage = ModelUsage(
                        inputTokens: usage.input_tokens ?? 0,
                        outputTokens: usage.output_tokens ?? 0
                    )
                }

            case "response.failed", "error":
                throw BenchmarkError("Stream error event: \(payloadText)")

            default:
                break
            }
        }

        return result
    }
}
