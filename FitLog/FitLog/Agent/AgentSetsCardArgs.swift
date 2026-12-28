import Foundation

/// The sets card's payload (feature "coach-cards-whole-request", decisions 18–20; `log_sets` with two sets or more): the
/// workout's session id and the sets IN THE GIVEN ORDER, each a `LogSetArgs` of that session with its CANONICAL key —
/// what Confirm re-checks and stores, in this order.
struct LogSetsArgs: Codable, Equatable {
    let sessionID: String
    let sets: [LogSetArgs]
}

/// The `sets` argument of `log_sets` as the model sent it.
enum LogSetsArgument {
    /// Each set read as `log_set` reads its arguments: `exerciseId`, `variationKey` and `reps` required; `rir` (null or
    /// absent = none), `setKind` (absent = "working") and `loadKg` optional; every set carries `sessionID`. nil when `sets`
    /// is absent, empty or not a list of objects, or a set lacks `exerciseId`, `variationKey` or `reps` — an `error`
    /// answer, no card.
    static func parse(_ raw: Any?, sessionID: String) -> [LogSetArgs]? {
        guard let list = raw as? [Any], !list.isEmpty else { return nil }
        var sets: [LogSetArgs] = []
        for item in list {
            guard let object = item as? [String: Any],
                  let exerciseID = object["exerciseId"] as? String, !exerciseID.isEmpty,
                  let variationKey = object["variationKey"] as? String, !variationKey.isEmpty,
                  let reps = object["reps"] as? Int
            else { return nil }
            sets.append(LogSetArgs(
                sessionID: sessionID, exerciseID: exerciseID, variationKey: variationKey,
                reps: reps, rir: object["rir"] as? Int, setKind: (object["setKind"] as? String) ?? "working",
                loadKg: object["loadKg"] as? Double))
        }
        return sets
    }
}
