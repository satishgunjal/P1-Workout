import Foundation

/// The loop's single `toolExecutor`: the untouched READ registry plus the WRITE executor, and — when the loop was given
/// a Health seam — the Health family (`AgentHealthToolExecutor`) as an optional third member. `schemas` merges them in
/// that order (read, then write, then Health); `execute` routes by name (write tools first, then the Health family's
/// names, else the read registry). Read-registry construction stays `AgentToolRegistry(context:)` — the confirm seam
/// (`sink`) is injected only into the write executor.
@MainActor struct CompositeToolExecutor: ToolExecutor {
    let read: AgentToolRegistry
    let write: WriteToolExecutor?
    let health: AgentHealthToolExecutor?
    /// Merged at construction (every side's `schemas` is nonisolated); a `nonisolated let` so it satisfies the
    /// protocol's nonisolated `schemas` requirement exactly as `AgentToolRegistry` does.
    nonisolated let schemas: [LLMToolSchema]

    init(read: AgentToolRegistry, write: WriteToolExecutor, health: AgentHealthToolExecutor? = nil) {
        self.init(read: read, writeOrNone: write, health: health)
    }

    /// Read + Health with no write executor: a loop given a Health seam but no confirm sink.
    init(read: AgentToolRegistry, health: AgentHealthToolExecutor) {
        self.init(read: read, writeOrNone: nil, health: health)
    }

    private init(read: AgentToolRegistry, writeOrNone write: WriteToolExecutor?, health: AgentHealthToolExecutor?) {
        self.read = read
        self.write = write
        self.health = health
        self.schemas = read.schemas + (write?.schemas ?? []) + (health?.schemas ?? [])
    }

    func execute(name: String, argumentsJSON: String) async throws -> String {
        if let write, write.handles(name) { return try await write.execute(name: name, argumentsJSON: argumentsJSON) }
        if let health, health.handles(name) { return try await health.execute(name: name, argumentsJSON: argumentsJSON) }
        return try await read.execute(name: name, argumentsJSON: argumentsJSON)
    }
}
