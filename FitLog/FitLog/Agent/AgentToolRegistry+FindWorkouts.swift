import Foundation

// MARK: - find_workouts(day, position, exerciseName, bodyArea) (feature "coach-finds-things-and-talks", decisions 4–5)
//
// docs/features/agent-layer.md "Read tools". The APP finds a FINISHED workout by its stored day, its position counted
// from the newest, an exercise or a body area; the model never works out a date or picks a workout from a list. The
// arguments, the day and the matching are `AgentWorkoutFinder` (pure); this extension reads the store through
// `WorkoutRepository`'s existing reads, resolves an exercise name exactly as `resolve_exercise` does, and builds each
// workout's words. No weight and no figure is in the result.
extension AgentToolRegistry {

    /// `find_workouts`: a refusal (day, bodyArea, position, in that order) before any matching; an `exerciseName` that
    /// `resolve_exercise` does not resolve confidently returns that tool's result UNCHANGED; otherwise the matching
    /// workouts, newest first — `matchCount` the true number, `workouts` the one at `position` or at most the 20 newest.
    func findWorkouts(_ args: [String: Any]) async throws -> String {
        let query: AgentWorkoutFinder.Query
        switch AgentWorkoutFinder.read(args, today: today) {
        case .refused(let outcome): return AgentWorkoutFinder.result(outcome)
        case .query(let read): query = read
        }

        var exerciseID: String?
        if let name = query.exerciseName {
            let resolved = try await execute(name: "resolve_exercise", argumentsJSON: Self.resolveArguments(name))
            guard let id = AgentWorkoutFinder.confidentExerciseID(resolved) else { return resolved }
            exerciseID = id
        }
        return AgentWorkoutFinder.result(try foundWorkoutsOutcome(query, exerciseID: exerciseID))
    }

    /// The finished workouts the query leaves, as the result lists them.
    private func foundWorkoutsOutcome(_ query: AgentWorkoutFinder.Query,
                                      exerciseID: String?) throws -> AgentWorkoutFinder.Outcome {
        let sessions = try repo.finishedSessions(range: nil)
        let workingSets = try repo.workingSetsBySession(of: sessions)
        let workouts = sessions.map { session in
            AgentWorkoutFinder.Workout(
                id: session.id,
                startedAt: session.startedAt,
                day: WorkoutDay(session, timeZone: calendar.timeZone),
                workingExerciseIDs: AgentWorkoutFinder.workingExerciseIDs(workingSets[session.id] ?? []))
        }
        let matched = AgentWorkoutFinder.matching(AgentWorkoutFinder.newestFirst(workouts),
                                                  query: query, exerciseID: exerciseID)

        let returned: [AgentWorkoutFinder.Workout]
        if let position = query.position {
            returned = position <= matched.count ? [matched[position - 1]] : []
        } else {
            returned = Array(matched.prefix(AgentWorkoutFinder.limit))
        }

        guard !returned.isEmpty else {
            if query.isLoneDay, let day = query.day {
                let label = SessionFormatting.dateLabel(for: day, now: now(), timeZone: calendar.timeZone)
                return .empty(AgentWorkoutFinder.noWorkoutLine(dateLabel: label))
            }
            return .empty(AgentWorkoutFinder.noMatchLine)
        }

        let names = try exerciseNames()
        let formatter = workoutStartTimeFormatter()
        let found = returned.map { workout in
            AgentFoundWorkout(sessionId: workout.id,
                              date: workout.day.dayKey,
                              weekday: AgentWorkoutFinder.weekdayName(workout.day),
                              startTime: formatter.string(from: workout.startedAt),
                              exercises: workout.workingExerciseIDs.map { names[$0] ?? $0 })
        }

        var payload: [String: Any] = ["matchCount": matched.count, "workouts": found.map { $0.jsonObject }]
        if query.position == nil {
            if matched.count > returned.count {
                payload["note"] = AgentWorkoutFinder.limitNote(matchCount: matched.count)
            }
            if query.day != nil && returned.count > 1 {
                payload["note"] = AgentWorkoutFinder.askNote
            }
        }
        return .data(payload)
    }

    /// Every exercise's name by id: the bundled catalog's, else the user's custom exercise row (archived included).
    private func exerciseNames() throws -> [String: String] {
        var names: [String: String] = [:]
        for custom in try repo.customExercises(includeArchived: true) where names[custom.id] == nil {
            names[custom.id] = custom.name
        }
        for def in ExerciseCatalog.bundled { names[def.id] = def.name }
        return names
    }

    /// The short time of day, in the registry's calendar's zone and locale (the device's unless a test injects one) —
    /// as a weigh-in's `time` in `get_body_weight`.
    private func workoutStartTimeFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        formatter.timeZone = calendar.timeZone
        formatter.locale = calendar.locale ?? .current
        return formatter
    }

    /// `{"name": <the value as passed>}` — the arguments of the `resolve_exercise` call that matches the name. The value
    /// came from a decoded JSON object, so it always encodes; `{}` stands in only to avoid a force-unwrap.
    private static func resolveArguments(_ name: Any) -> String {
        let object: [String: Any] = ["name": name]
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }
}
