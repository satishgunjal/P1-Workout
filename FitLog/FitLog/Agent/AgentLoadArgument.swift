import Foundation

/// The load of ONE set as the model passes it to a set tool — `log_set`'s arguments, one set of `log_sets`, or one change
/// of `copy_workout` (and `edit_set`'s arguments). The model passes the load exactly as the user said it: `load`, the
/// number, and `loadUnit` ("kg" or "lbs") ONLY when the user named a unit. The app converts it to kilograms here, ONCE,
/// when the card is made (CLAUDE.md rule 4: the agent tool layer converts), with `UnitConversion.fromDisplay` — the
/// named unit when one was passed, the user's display unit otherwise. The card's arguments carry kilograms, as before.
/// The old `loadKg` argument is refused. Every refusal is answered to the model as
/// `{"status":"error","message":<the line>}` with NO card. Main-actor isolated (the module default), as
/// `UnitConversion` and every caller are.
enum AgentLoadArgument {

    /// A call that still passes the old `loadKg` (any value, even null).
    static let loadKgRefusal = "loadKg is not accepted: pass load, and loadUnit only when the user named a unit."
    /// A `loadUnit` that is neither "kg" nor "lbs" (a non-string too).
    static let loadUnitRefusal = "loadUnit must be kg or lbs."
    /// A `load` that is not a JSON number (a string such as "225" is not a number).
    static let loadNotANumberRefusal = "load must be a number."

    /// What reading a set's load gives: its kilograms (nil = no load passed), or the refusal line.
    enum Reading: Equatable {
        case kilograms(Double?)
        case refused(String)
    }

    /// Reads and converts the load of `object`, in this order: `loadKg` present → refused; `loadUnit` present, not
    /// null and not exactly "kg" or "lbs" → refused; `load` present, not null and not a JSON number → refused; `load`
    /// absent or null → no load (nil); otherwise `UnitConversion.fromDisplay(load, unit:)` in the passed `loadUnit`,
    /// or in `displayUnit` when none was passed. No other rounding or conversion.
    static func read(_ object: [String: Any], displayUnit: String) -> Reading {
        if object.keys.contains("loadKg") { return .refused(loadKgRefusal) }
        var namedUnit: String?
        if let raw = given(object["loadUnit"]) {
            guard let unit = raw as? String, unit == "kg" || unit == "lbs" else { return .refused(loadUnitRefusal) }
            namedUnit = unit
        }
        guard let rawLoad = given(object["load"]) else { return .kilograms(nil) }
        guard let load = number(rawLoad) else { return .refused(loadNotANumberRefusal) }
        return .kilograms(UnitConversion.fromDisplay(load, unit: namedUnit ?? displayUnit))
    }

    /// The value when present and not JSON null.
    private static func given(_ value: Any?) -> Any? {
        guard let value, !(value is NSNull) else { return nil }
        return value
    }

    /// A JSON number (an integer or a decimal) as a Double. JSON `true`/`false` arrive as an `NSNumber` too, so a
    /// boolean is told apart and is not a number; a string is never one.
    private static func number(_ value: Any) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return number.doubleValue
    }
}
