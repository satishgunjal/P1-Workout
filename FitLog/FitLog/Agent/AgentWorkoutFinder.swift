import Foundation

/// Coach's read tool `find_workouts` — the APP finds a finished workout the way the user names it: by its day, its
/// position counted from the newest, an exercise or a body area (docs/features/agent-layer.md "Read tools"). This type
/// is the PURE part: reading the arguments, reading `day`, filtering and ordering workouts, and rendering the result.
/// The store is read by `AgentToolRegistry+FindWorkouts.swift`, which hands the workouts here as `Workout` values.
///
/// The registry's `ToolResult` is private to `AgentToolRegistry.swift`, so this type renders its own result in the
/// SAME envelope, as `AgentCalculator` does: a JSON object encoded with `JSONSerialization` and sorted keys —
/// `{"status":"data", …fields}`, `{"status":"empty","message":…}`, `{"status":"unavailable","message":…}` or
/// `{"status":"error","message":…}`.
///
/// Rules:
/// - A key absent or JSON null is "not passed"; none of the four arguments is required.
/// - `day` is today, yesterday, a weekday's full English name in any letter case (the most recent such day, TODAY
///   INCLUDED) or a date written yyyy-MM-dd (`WorkoutDay.stored`). Days are counted in `WorkoutDay.fixedCalendar`
///   (`adding(days:)`), never through a time zone; a workout belongs to a day by its STORED day (`WorkoutDay`).
/// - `position` is a whole number of 1 or more; a boolean, 0, a negative, a fraction or a string is refused.
/// - `bodyArea` keeps the workouts with a WORKING set of a BUILT-IN exercise (`ExerciseCatalog.bundled`) of that
///   catalog `category`; a custom exercise has no body area, and a warm-up never counts.
/// - Order: `startedAt` descending, then the id ascending.
/// - Refusals are checked before any matching, in the order day, bodyArea, position (then the exercise name, which
///   the registry resolves with `resolve_exercise`).
enum AgentWorkoutFinder {

    /// The most workouts one result lists when no `position` is passed.
    static let limit = 20
    /// The body areas `bodyArea` takes — the catalog's `category` values of the built-in exercises.
    static let bodyAreas = ["lower", "upper_push", "upper_pull"]

    static let positionLine = "position must be a whole number, 1 or more."
    static let noMatchLine = "No workout matches that."
    static let askNote = "More than one workout matches. ASK the user which one, naming each by its start time and exercises."

    static func unknownDayLine(_ value: String) -> String {
        "Unknown day '\(value)'. Use today, yesterday, a weekday's name or a date written yyyy-MM-dd."
    }

    static func unknownBodyAreaLine(_ value: String) -> String {
        "Unknown body area '\(value)'. Use lower, upper_push or upper_pull."
    }

    /// The `empty` line of a lone `day` with no workout; `dateLabel` is `SessionFormatting.dateLabel(for:…)`.
    static func noWorkoutLine(dateLabel: String) -> String { "No workout on \(dateLabel)." }

    static func limitNote(matchCount: Int) -> String {
        "Showing the \(limit) most recent of \(matchCount) workouts. Name a day to see an older one."
    }

    /// The weekday names `day` reads, lowercased, in `Calendar`'s weekday order (1 = Sunday … 7 = Saturday).
    private static let weekdayNames = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]

    // MARK: - Values

    /// One finished workout as the finder sees it.
    struct Workout {
        let id: UUID
        let startedAt: Date
        /// Its STORED day (`WorkoutDay(session, timeZone:)`).
        let day: WorkoutDay
        /// The ids of the exercises it holds a WORKING set of, each once, in the order of their first working set.
        let workingExerciseIDs: [String]
    }

    /// The arguments as read — each nil when not passed.
    struct Query {
        var day: WorkoutDay?
        var bodyArea: String?
        var position: Int?
        /// The `exerciseName` value exactly as passed; the registry resolves it with `resolve_exercise`.
        var exerciseName: Any?

        /// Whether `day` was the ONLY argument passed.
        var isLoneDay: Bool { day != nil && bodyArea == nil && position == nil && exerciseName == nil }
    }

    /// What one call's arguments give: the query, or the refusal.
    enum Reading {
        case query(Query)
        case refused(Outcome)
    }

    /// What one call gives before the envelope.
    enum Outcome {
        case data([String: Any])
        case empty(String)
        case unavailable(String)
        case error(String)
    }

    // MARK: - Reading the arguments

    /// The query of `args`, or the first refusal in the order day, bodyArea, position. `today` is the registry's day
    /// of now.
    static func read(_ args: [String: Any], today: WorkoutDay) -> Reading {
        var query = Query()
        if let raw = passed(args["day"]) {
            guard let text = raw as? String, let named = Self.day(text, today: today) else {
                return .refused(.unavailable(unknownDayLine(describe(raw))))
            }
            query.day = named
        }
        if let raw = passed(args["bodyArea"]) {
            guard let text = raw as? String, bodyAreas.contains(text) else {
                return .refused(.unavailable(unknownBodyAreaLine(describe(raw))))
            }
            query.bodyArea = text
        }
        if let raw = passed(args["position"]) {
            guard let whole = Self.position(raw) else { return .refused(.error(positionLine)) }
            query.position = whole
        }
        query.exerciseName = passed(args["exerciseName"])
        return .query(query)
    }

    /// The day `text` names, or nil: "today", "yesterday" or a weekday's full English name in any letter case — the
    /// most recent such day, today included — or a date written yyyy-MM-dd, read strictly (`WorkoutDay.stored`).
    static func day(_ text: String, today: WorkoutDay) -> WorkoutDay? {
        let word = text.lowercased()
        if word == "today" { return today }
        if word == "yesterday" { return today.adding(days: -1) }
        if let index = weekdayNames.firstIndex(of: word) {
            let todayWeekday = WorkoutDay.fixedCalendar.component(.weekday, from: today.fixedDate)
            let back = (todayWeekday - (index + 1) + 7) % 7
            return today.adding(days: -back)
        }
        return WorkoutDay.stored(text)
    }

    /// A whole number of 1 or more, or nil. `JSONSerialization` gives a JSON boolean as an `NSNumber` too, so a
    /// boolean is refused by its Core Foundation type; a fraction, 0, a negative and a string are refused.
    static func position(_ any: Any) -> Int? {
        guard let number = any as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let value = number.doubleValue
        guard value >= 1, value == value.rounded(), let whole = Int(exactly: value) else { return nil }
        return whole
    }

    // MARK: - Matching

    /// The ids of a workout's WORKING sets' exercises, each once, in the order of their first working set by
    /// `orderIndex` (then the set's id, so the order is total). A warm-up never counts.
    static func workingExerciseIDs(_ sets: [WorkoutSet]) -> [String] {
        let working = sets
            .filter { $0.setKind == "working" }
            .sorted { $0.orderIndex == $1.orderIndex ? $0.id.uuidString < $1.id.uuidString : $0.orderIndex < $1.orderIndex }
        var ids: [String] = []
        for set in working where !ids.contains(set.exerciseID) { ids.append(set.exerciseID) }
        return ids
    }

    /// Newest first: `startedAt` descending, then the id ascending.
    static func newestFirst(_ workouts: [Workout]) -> [Workout] {
        workouts.sorted { $0.startedAt == $1.startedAt
                            ? $0.id.uuidString < $1.id.uuidString
                            : $0.startedAt > $1.startedAt }
    }

    /// The workouts `query`'s day and body area and the resolved `exerciseID` leave, in the order given. `position`
    /// is not applied here.
    static func matching(_ workouts: [Workout], query: Query, exerciseID: String?) -> [Workout] {
        let areaIDs = query.bodyArea.map { bodyAreaExerciseIDs($0) }
        return workouts.filter { workout in
            if let day = query.day, workout.day != day { return false }
            if let exerciseID, !workout.workingExerciseIDs.contains(exerciseID) { return false }
            if let areaIDs, !workout.workingExerciseIDs.contains(where: { areaIDs.contains($0) }) { return false }
            return true
        }
    }

    /// The ids of the BUILT-IN exercises whose catalog `category` is `area`. A custom exercise is never one.
    static func bodyAreaExerciseIDs(_ area: String) -> Set<String> {
        Set(ExerciseCatalog.bundled.filter { $0.category == area }.map(\.id))
    }

    /// The exercise id of a `resolve_exercise` result whose `resolution` is "confident"; nil for any other result.
    static func confidentExerciseID(_ resolveResult: String) -> String? {
        guard let object = (try? JSONSerialization.jsonObject(with: Data(resolveResult.utf8))) as? [String: Any],
              object["status"] as? String == "data",
              object["resolution"] as? String == "confident",
              let match = object["match"] as? [String: Any],
              let id = match["exerciseId"] as? String else { return nil }
        return id
    }

    // MARK: - The day's words

    /// The full English name of `day`'s weekday ("Monday") — en_US_POSIX "EEEE" of the day placed in
    /// `WorkoutDay.fixedCalendar`, so no time zone moves it.
    static func weekdayName(_ day: WorkoutDay) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = WorkoutDay.fixedCalendar
        formatter.timeZone = WorkoutDay.fixedCalendar.timeZone
        formatter.dateFormat = "EEEE"
        return formatter.string(from: day.fixedDate)
    }

    // MARK: - The envelope

    /// The tool result JSON of one outcome.
    static func result(_ outcome: Outcome) -> String {
        switch outcome {
        case .data(let payload):
            var object = payload
            object["status"] = "data"
            return json(object)
        case .empty(let message): return json(["status": "empty", "message": message])
        case .unavailable(let message): return json(["status": "unavailable", "message": message])
        case .error(let message): return json(["status": "error", "message": message])
        }
    }

    // MARK: - Helpers

    /// The value of a key that was passed: nil for an absent key or JSON null.
    private static func passed(_ any: Any?) -> Any? {
        guard let any, !(any is NSNull) else { return nil }
        return any
    }

    /// A passed value as a refusal line names it: a string as it is, anything else as Foundation writes it.
    private static func describe(_ any: Any) -> String {
        any as? String ?? String(describing: any)
    }

    /// The registry's envelope encoding: sorted keys, and the same line when a result can't be encoded.
    private static func json(_ object: [String: Any]) -> String {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else {
            return #"{"status":"error","message":"result encoding failed"}"#
        }
        return String(decoding: data, as: UTF8.self)
    }
}
