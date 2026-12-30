import Foundation

/// One workout `find_workouts` returns (docs/features/agent-layer.md "Read tools"). It NAMES a workout so the user can
/// tell which one is meant, and carries no weight and no figure: those are `get_session_detail`'s, given the
/// `sessionId`.
struct AgentFoundWorkout {
    let sessionId: UUID
    /// The STORED day, "yyyy-MM-dd" (`WorkoutDay(session, timeZone:).dayKey`).
    let date: String
    /// That stored day's weekday as a full English name, "Monday" — never the weekday of `startedAt`.
    let weekday: String
    /// The short time of day of `startedAt`, in the registry's calendar's zone and locale.
    let startTime: String
    /// The names of the exercises it holds a WORKING set of, each once, in the order of their first working set.
    let exercises: [String]

    var jsonObject: [String: Any] {
        ["sessionId": sessionId.uuidString, "date": date, "weekday": weekday, "startTime": startTime,
         "exercises": exercises]
    }
}
