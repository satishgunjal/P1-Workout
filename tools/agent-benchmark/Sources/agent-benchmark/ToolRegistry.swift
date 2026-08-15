import Foundation

// THROWAWAY benchmark harness — NOT shipped app code.
//
// Five READ-ONLY tool schemas declared to the model, plus a deterministic
// executor that answers every call from the committed fixture.json. There are
// NO real implementations and NO store access — this exists only to measure how
// a model plans and reasons over multi-step tool calls (agent-layer Q4).
//
// The descriptions are written as the real tool registry (component #3) would
// write them, because tool descriptions are load-bearing — they are how the
// model chooses what to call.
enum ToolRegistry {

    // MARK: - Schemas (OpenAI Responses-API function-tool shape)

    static let schemas: [[String: Any]] = [
        [
            "type": "function",
            "name": "list_exercises",
            "description": """
            List every exercise that has logged sets in the user's history, with the variations \
            actually used and each exercise's load kind (external | externalAdded | stack | band). \
            Call this first to discover which exercises and variation keys exist before requesting \
            detail or trends. Returns no metrics.
            """,
            "parameters": [
                "type": "object",
                "properties": [:] as [String: Any],
                "required": [] as [Any],
                "additionalProperties": false
            ]
        ],
        [
            "type": "function",
            "name": "get_training_summary",
            "description": """
            High-level summary for a range: number of finished sessions, the date span, \
            per-exercise session counts, total logged volume in kilograms, and reference averages. \
            Volume EXCLUDES stack/band sets (they carry no kilograms). Use this for the big picture \
            before drilling into individual sessions.
            """,
            "parameters": [
                "type": "object",
                "properties": [
                    "range": [
                        "type": "string",
                        "enum": ["last_month", "last_3_months", "last_6_months", "last_year", "all"],
                        "description": "Time window to summarise."
                    ] as [String: Any]
                ] as [String: Any],
                "required": ["range"] as [Any],
                "additionalProperties": false
            ]
        ],
        [
            "type": "function",
            "name": "get_noted_sessions",
            "description": """
            Finished sessions that carry a note, most-recent-first, up to `limit`. Each entry gives \
            the date, the written session note, any per-exercise notes, the session's total volume \
            in kilograms, whether that volume is partial, the number of sets excluded from volume \
            (stack/band), duration in minutes, density (volume per minute), and average RIR. A note \
            may be a voice recording with no transcript — reported as audio present with an empty \
            text note. This is the primary tool for comparing what the user WROTE against how they \
            actually PERFORMED.
            """,
            "parameters": [
                "type": "object",
                "properties": [
                    "range": [
                        "type": "string",
                        "enum": ["last_month", "last_3_months", "last_6_months", "last_year", "all"],
                        "description": "Time window to search for noted sessions."
                    ] as [String: Any],
                    "limit": [
                        "type": "integer",
                        "description": "Maximum number of noted sessions to return (most recent first)."
                    ] as [String: Any]
                ] as [String: Any],
                "required": ["range"] as [Any],
                "additionalProperties": false
            ]
        ],
        [
            "type": "function",
            "name": "get_session_detail",
            "description": """
            Full detail for one session: every set rendered in FitLog notation, the per-variation \
            computed metrics, and all notes. Bodyweight-added exercises (pull-up, dip) report top \
            added load and reps and have NO e1RM. Stack/band sets carry no kilograms and are \
            excluded from volume. Use this after get_noted_sessions to inspect a specific session.
            """,
            "parameters": [
                "type": "object",
                "properties": [
                    "sessionId": [
                        "type": "string",
                        "description": "The id of the session to expand (from a summary or noted-sessions result)."
                    ] as [String: Any]
                ] as [String: Any],
                "required": ["sessionId"] as [Any],
                "additionalProperties": false
            ]
        ],
        [
            "type": "function",
            "name": "get_variation_trend",
            "description": """
            Time series for ONE variation and ONE metric over a range. `metric` is one of \
            e1RM | top_set | volume. e1RM is per-variation and defined ONLY for kg-bearing loaded \
            lifts — it is NOT defined for bodyweight-added exercises (pull-up, dip) or for \
            stack/band; requesting it there returns an explanatory error, not a number.
            """,
            "parameters": [
                "type": "object",
                "properties": [
                    "exerciseId": ["type": "string", "description": "Exercise id, e.g. bench_press."] as [String: Any],
                    "variationKey": ["type": "string", "description": "Canonical variation key from list_exercises."] as [String: Any],
                    "metric": [
                        "type": "string",
                        "enum": ["e1RM", "top_set", "volume"],
                        "description": "Which series to return."
                    ] as [String: Any],
                    "range": [
                        "type": "string",
                        "enum": ["last_month", "last_3_months", "last_6_months", "last_year", "all"],
                        "description": "Time window for the series."
                    ] as [String: Any]
                ] as [String: Any],
                "required": ["exerciseId", "variationKey", "metric", "range"] as [Any],
                "additionalProperties": false
            ]
        ]
    ]

    // MARK: - Executor (deterministic, fixture-backed, offline)

    private static let bodyweightAddedExercises: Set<String> = ["pull_up", "dip"]

    /// Answer a tool call from the fixture. Returns a JSON string (the tool output).
    static func execute(name: String, argumentsJSON: String, fixture: [String: Any]) -> String {
        let args = (try? JSONSerialization.jsonObject(with: Data(argumentsJSON.utf8))) as? [String: Any] ?? [:]

        switch name {
        case "list_exercises":
            return json(["exercises": fixture["exercises"] ?? []])

        case "get_training_summary":
            return json(fixture["trainingSummary"] ?? [:])

        case "get_noted_sessions":
            var noted = (fixture["notedSessions"] as? [[String: Any]]) ?? []
            if let limit = intValue(args["limit"]), limit >= 0, limit < noted.count {
                noted = Array(noted.prefix(limit))
            }
            return json(["sessions": noted])

        case "get_session_detail":
            let id = args["sessionId"] as? String ?? ""
            let sessions = (fixture["sessions"] as? [[String: Any]]) ?? []
            if let match = sessions.first(where: { ($0["id"] as? String) == id }) {
                return json(match)
            }
            return json(["error": "No session with id '\(id)'."])

        case "get_variation_trend":
            let exerciseId = args["exerciseId"] as? String ?? ""
            let metric = (args["metric"] as? String ?? "").lowercased()
            if metric == "e1rm" && bodyweightAddedExercises.contains(exerciseId) {
                return json(["error": "e1RM is not defined for bodyweight-added exercises (pull_up, dip). Use top_set or volume."])
            }
            let trends = (fixture["trends"] as? [String: Any]) ?? [:]
            let series = trends[exerciseId] ?? ([] as [Any])
            return json([
                "exerciseId": exerciseId,
                "variationKey": args["variationKey"] as? String ?? "",
                "metric": metric,
                "series": series
            ])

        default:
            return json(["error": "Unknown tool '\(name)'."])
        }
    }

    // MARK: - Helpers

    private static func intValue(_ any: Any?) -> Int? {
        if let i = any as? Int { return i }
        if let d = any as? Double { return Int(d) }
        if let s = any as? String { return Int(s) }
        return nil
    }

    private static func json(_ object: Any) -> String {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else {
            return "{}"
        }
        return String(decoding: data, as: UTF8.self)
    }
}
