import Foundation

/// The most kinds of choice (dimensions) a custom exercise may have when Coach creates it or changes its
/// dimensions — TWO. The rule is checked on Coach's path only (`create_custom_exercise`,
/// `set_custom_exercise_dimensions` in `WriteToolExecutor`); the custom-exercise screen is not touched.
/// A refused call returns `unavailable` with `message` and records NO card. The same constant is written into
/// the app's-things block (`AgentThings`), so the description Coach reads and the rule it meets are one number.
/// See docs/features/agent-layer.md ("Write tools and the command layer") and docs/features/exercise-catalog.md.
nonisolated enum CustomExerciseVariationLimit {

    /// THE one constant: at most this many dimensions on Coach's path.
    static let maxDimensions = 2

    /// The line returned to Coach when a call asks for more (user-facing; approved text).
    static let message = "An exercise can have up to two variations."

    /// The one check: `message` when `dimensionCount` is above `maxDimensions`, else nil (the call goes on).
    static func refusal(dimensionCount: Int) -> String? {
        dimensionCount > maxDimensions ? message : nil
    }
}
