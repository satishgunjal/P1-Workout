import Foundation

/// THE APP'S THINGS — one description, for Coach, of what each word means in this app (workout, set, exercise,
/// body area, load kind, variation, routine, weigh-in, personal record, unit, period). It rides Coach's FIRST
/// system message, after the base prompt and before the memory block (`CoachSystemPrompt.withMemory`), once per
/// request — never a message of its own.
///
/// Every value that could drift is READ FROM THE APP, never typed here: the built-in exercises' names
/// (`ExerciseCatalog.bundled`, sorted by `sortOrder`), the body areas and their exercises (the catalog's
/// `category`), the four load kinds (`LoadKindOption.allCases`, each with its fixed words below) and the
/// variation limit (`CustomExerciseVariationLimit.maxDimensions`). It holds nothing that changes from turn to
/// turn or user to user — no custom exercise, no memory, no date — and never a variation's default value, so the
/// text is the same on every request (prefix caching) and names no choice the user did not make.
///
/// The block ENDS, after an empty line, with the list of what Coach cannot do (`CoachLimits.list`: its heading and
/// the twelve "I can't" lines, each after "- ").
/// Owner doc: docs/features/agent-layer.md ("System prompt and memory injection").
enum AgentThings {

    /// The body areas in their fixed order (the catalog's `category` values for built-in exercises).
    private static let areas = ["lower", "upper_push", "upper_pull"]

    /// The whole block: one line per element, joined with "\n", then an empty line and `CoachLimits.list`;
    /// no trailing newline.
    static var block: String {
        let bundled = ExerciseCatalog.bundled.sorted { $0.sortOrder < $1.sortOrder }
        let names = bundled.map { $0.name }.joined(separator: ", ")
        let areaText = areas.map { area in
            let members = bundled.filter { $0.category == area }.map { $0.name }.joined(separator: ", ")
            return "\(area) (\(members))"
        }.joined(separator: ", ")
        let kinds = LoadKindOption.allCases.map { "\($0.rawValue) (\(words(for: $0)))" }.joined(separator: ", ")
        let limit = CustomExerciseVariationLimit.maxDimensions
        return [
            "THE APP'S THINGS — what each word means in this app:",
            "- Workout: one training session. At most one is in progress; every other is finished and belongs to one day. A tool result's \"session\" is a workout.",
            "- Set: one set of one exercise in a workout: its reps and its load. A set is a working set or a warm-up; a warm-up never counts in volume, records or set counts. RIR is the reps in reserve the user logged for a set, when they logged one.",
            "- Exercise: built-in or custom. The built-in exercises are \(names). A custom exercise is one the user made.",
            "- Body area: \(areaText). A custom exercise has no body area.",
            "- Load kind: how an exercise's load is expressed: \(kinds).",
            "- Variation: one combination of an exercise's choices, such as its grip or its angle. Every set belongs to exactly one variation, and figures of different variations are never added together or compared as one. A custom exercise has at most \(limit) kinds of choice.",
            "- Routine: a named template, a list of exercises with their variations. It holds no sets, no targets and no progression. The days it names are the days it is usually done on, never a schedule.",
            "- Weigh-in: one body weight the user logged in this app, with its date and time.",
            "- Personal record: for one variation, its best estimated one-rep max, heaviest load, best volume or most reps in a working set.",
            "- Unit: the user's display unit, kg or lbs. Every weight in a tool result is already in it.",
            "- Period: a span of whole days. A workout belongs to a period by its day.",
        ].joined(separator: "\n") + "\n\n" + CoachLimits.list
    }

    /// Each load kind's fixed words — exhaustive, so a fifth kind cannot be added without its words.
    private static func words(for kind: LoadKindOption) -> String {
        switch kind {
        case .external:      return "a weight, logged as a total"
        case .externalAdded: return "bodyweight, with weight added or assistance"
        case .stack:         return "a machine's pin position, no weight"
        case .band:          return "a band, no weight"
        }
    }
}
