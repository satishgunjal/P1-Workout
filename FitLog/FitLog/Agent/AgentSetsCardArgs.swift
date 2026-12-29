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
    /// What reading `sets` gives: the sets, a shape failure, or the first set's load refusal (its exact line).
    enum Parsed {
        case sets([LogSetArgs])
        case malformed
        case loadRefused(String)
    }

    /// Each set read as `log_set` reads its arguments: `exerciseId`, `variationKey` and `reps` required; `rir` (null or
    /// absent = none), `setKind` (absent = "working") and the load (`load`, `loadUnit` — read and converted to kilograms
    /// by `AgentLoadArgument` in `displayUnit`) optional; every set carries `sessionID`. `.malformed` when `sets` is
    /// absent, empty or not a list of objects, or a set lacks `exerciseId`, `variationKey` or `reps` — checked for EVERY
    /// set first; then `.loadRefused` with the first set's load refusal. Either is an `error` answer, no card.
    static func parse(_ raw: Any?, sessionID: String, displayUnit: String) -> Parsed {
        guard let list = raw as? [Any], !list.isEmpty else { return .malformed }
        var shaped: [(object: [String: Any], exerciseID: String, variationKey: String, reps: Int)] = []
        for item in list {
            guard let object = item as? [String: Any],
                  let exerciseID = object["exerciseId"] as? String, !exerciseID.isEmpty,
                  let variationKey = object["variationKey"] as? String, !variationKey.isEmpty,
                  let reps = object["reps"] as? Int
            else { return .malformed }
            shaped.append((object, exerciseID, variationKey, reps))
        }
        var sets: [LogSetArgs] = []
        for set in shaped {
            let loadKg: Double?
            switch AgentLoadArgument.read(set.object, displayUnit: displayUnit) {
            case .kilograms(let kg):     loadKg = kg
            case .refused(let line):     return .loadRefused(line)
            }
            sets.append(LogSetArgs(
                sessionID: sessionID, exerciseID: set.exerciseID, variationKey: set.variationKey,
                reps: set.reps, rir: set.object["rir"] as? Int, setKind: (set.object["setKind"] as? String) ?? "working",
                loadKg: loadKg))
        }
        return .sets(sets)
    }
}
