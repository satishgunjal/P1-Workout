import Foundation

/// The loop's single `toolExecutor`: the untouched READ registry plus the WRITE executor. `schemas` merges
/// both; `execute` routes by name (write tools first). Read-registry construction stays `AgentToolRegistry(context:)`
/// — the confirm seam (`sink`) is injected only into the write executor.
@MainActor struct CompositeToolExecutor: ToolExecutor {
    let read: AgentToolRegistry
    let write: WriteToolExecutor
    /// Merged at construction (both sides' `schemas` are nonisolated); a `nonisolated let` so it satisfies the
    /// protocol's nonisolated `schemas` requirement exactly as `AgentToolRegistry` does.
    nonisolated let schemas: [LLMToolSchema]

    init(read: AgentToolRegistry, write: WriteToolExecutor) {
        self.read = read
        self.write = write
        self.schemas = read.schemas + write.schemas
    }

    func execute(name: String, argumentsJSON: String) async throws -> String {
        if write.handles(name) { return try await write.execute(name: name, argumentsJSON: argumentsJSON) }
        return try await read.execute(name: name, argumentsJSON: argumentsJSON)
    }
}
