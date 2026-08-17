import Foundation

/// Executes one tool call for the agent loop — the seam in front of the tool registry (component #3).
/// ONE method. The REAL registry (Swift functions over app capabilities, with load-bearing
/// descriptions) is a LATER build; the loop depends only on this protocol so it can be tested against
/// a stub with no app capabilities wired in.
protocol ToolExecutor {
    /// Run the named tool with its JSON argument string; return the result as a JSON string.
    /// Throwing is surfaced back to the model as an error tool-result by the loop — never a crash.
    func execute(name: String, argumentsJSON: String) async throws -> String

    /// The schemas this executor's tools declare — the SINGLE SOURCE OF TRUTH (Build E): the loop
    /// sources its request `tools` from here rather than a separate hand-maintained list. Defaults to
    /// `[]` so a stub executor that offers no tools stays unchanged.
    var schemas: [LLMToolSchema] { get }
}

extension ToolExecutor {
    var schemas: [LLMToolSchema] { [] }
}
