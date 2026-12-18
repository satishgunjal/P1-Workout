import Foundation

/// The Health tools' names, schemas and fixed result sentences (feature "coach-health-readiness"). Descriptions are
/// model-facing (CLAUDE.md "Agent tool strings"); the sentences in `AgentHealthWords` are result text the model passes
/// on to the user, so they are displayed copy.
nonisolated enum AgentHealthSchemas {
    static let requestHealthAccessName = "request_health_access"
    static let getReadinessName = "get_readiness"
    static let getReadinessHistoryName = "get_readiness_history"

    /// The family's three names — what `AgentHealthToolExecutor.handles(_:)` answers for.
    static let allNames: Set<String> = [requestHealthAccessName, getReadinessName, getReadinessHistoryName]

    /// Offered only while the Health consent is NOT granted.
    static let requestHealthAccess = LLMToolSchema(
        name: requestHealthAccessName,
        description: "Call this when answering needs the user's readiness, sleep, HRV, heart rate or any other Apple Health figure. You cannot read Health data yet: \(AppName.full) asks the user for permission on a card, and the Health tools appear only after they allow it. Call it once, with no arguments. Then answer whatever you can from the training log, tell the user in one short sentence what the result's message says, and never guess or estimate a Health figure.",
        parametersJSON: #"{"type":"object","properties":{},"additionalProperties":false}"#)

    /// Offered only while the Health consent IS granted.
    static let getReadiness = LLMToolSchema(
        name: getReadinessName,
        description: "Today's readiness exactly as \(AppName.full)'s Readiness screen shows it: the headline (a verdict — Ready to train, Take it easier or Rest today — or why there is none yet), the reasons with their figures, the suggestion, notes, signs of strain over the last few nights, the training context, and each of the nine signals with last night's (or yesterday's) value and the user's usual. Use it for any question about today's recovery, sleep last night, HRV, resting heart rate or whether to train. Every figure is computed by the app and already in the user's units: repeat them as given, never convert or recompute, and never derive a score. `readAt` says when \(AppName.full) last read Apple Health. \(AppName.full) reads Apple Health again by itself after this call and tells the user if anything changed, so do not call this tool twice in one turn and do not promise to check again. `unavailable` carries a message to pass on. For earlier days use get_readiness_history.",
        parametersJSON: #"{"type":"object","properties":{},"additionalProperties":false}"#)

    /// Offered only while the Health consent IS granted.
    static let getReadinessHistory = LLMToolSchema(
        name: getReadinessHistoryName,
        description: "What \(AppName.full)'s Readiness card showed on past days, newest first: each day's date, headline, reasons with their figures, notes and signs of strain, plus `verdictCounts` for the range. Use it for questions about earlier days or patterns over days (for example which days were Take it easier, or how often HRV was low). Only days with a stored record are listed; `daysWithRecord` says how many of the `days` asked have one — never treat a missing day as a good or a bad day. A day holds figures only for the signals that counted or were noted that day, not every signal's value. `restingHeartRate` \"daily\" marks an older record whose resting heart rate was Apple's daily value, not the asleep value. Figures are computed by the app: repeat them as given.",
        parametersJSON: #"{"type":"object","properties":{"days":{"type":"integer","minimum":1,"maximum":90,"description":"How many days back from today to list, today included."}},"required":["days"],"additionalProperties":false}"#)

    /// The schemas a request carries, decided by the Health consent: not granted → exactly `request_health_access`;
    /// granted → exactly `get_readiness`, then `get_readiness_history`. Never all three (agent-layer A49).
    static func schemas(healthGranted: Bool) -> [LLMToolSchema] {
        healthGranted ? [getReadiness, getReadinessHistory] : [requestHealthAccess]
    }
}

/// The Health tools' result sentences — displayed copy, character for character as approved.
nonisolated enum AgentHealthWords {
    /// The gate's sentence: a figure tool called without the Health consent, and an ask recorded.
    static let askingForPermission = "Coach can't read your Health data yet. \(AppName.full) is asking for your permission now."
    static let notConnected = "Apple Health isn't connected in \(AppName.full). Connect it from the Readiness card on Today."
    static let unavailable = "Apple Health isn't available on this device."
    static let noRecord = "\(AppName.full) has no readiness record for those days."
    /// A signal's value with no reading in today's sleep day (display state 3) — the detail screen's row says
    /// "— no reading last night".
    static let noReadingLastNight = "no reading last night"
    /// After wrist temperature's value, as on the detail screen's row.
    static let sleeping = "(sleeping)"
    /// A signal's period: the night signals' and the day signals' (`ReadinessSignal.window`).
    static let lastNight = "last night"
    static let yesterday = "yesterday"
    /// A stored record the record coding cannot read — its headline in `get_readiness_history`.
    static let noReadableRecord = "no readable record"
    /// A stored record's resting heart rate: Apple's daily value (rule version 3 or below) or the asleep value.
    static let daily = "daily"
    static let asleep = "asleep"
}

/// The Health tools' result envelope — the read tools' shape (JSON, sorted keys, `status` "data" | "empty" |
/// "unavailable", or "error" for an unknown name, with a `message`), kept in the family so `AgentToolRegistry`'s own
/// helper stays file-private. `data` carries the result's own keys beside `status`.
nonisolated enum AgentHealthResult {
    /// `status` "data" and `fields`' keys. A `fields` key named "status" is overwritten.
    static func data(_ fields: [String: Any]) -> String {
        var object = fields
        object["status"] = "data"
        return json(object)
    }
    static func empty(_ message: String) -> String { json(["status": "empty", "message": message]) }
    static func unavailable(_ message: String) -> String { json(["status": "unavailable", "message": message]) }
    static func error(_ message: String) -> String { json(["status": "error", "message": message]) }

    private static func json(_ object: [String: Any]) -> String {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else {
            return #"{"message":"result encoding failed","status":"error"}"#
        }
        return String(decoding: data, as: UTF8.self)
    }
}
