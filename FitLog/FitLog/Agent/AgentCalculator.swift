import Foundation

/// Coach's read tool `calculate` — arithmetic done by the app, with the app's own kg/lbs conversion
/// (docs/features/agent-layer.md "Read tools"). A PURE function of the call's decoded arguments: no store, no clock,
/// no settings, so the same call always gives the same result.
///
/// The registry's `ToolResult` is private to `AgentToolRegistry.swift`, so this type renders its own result in the
/// SAME envelope: a JSON object encoded with `JSONSerialization` and sorted keys — `{"status":"data", …fields}` for a
/// result, `{"status":"unavailable","message":…}` for a sum that can't be worked out and
/// `{"status":"error","message":…}` for a malformed call.
///
/// Rules (agent-layer.md "Read tools", `calculate`):
/// - Every `result` but `convert`'s is rounded to one decimal, half away from zero, and is never minus zero.
/// - `convert` goes through `UnitConversion` exactly as every card and read tool does (pounds to the nearest half,
///   kilograms to the nearest quarter) and is not rounded again.
/// - A number is a JSON number; a boolean, a string, null or an absent key is not.
/// - Checks run in this order: the operation, the inputs' types, the 50-value bound, the unworkable cases.
enum AgentCalculator {

    /// The most numbers `sum` and `average` take.
    static let maxValues = 50
    /// The line of every sum that can't be worked out: a division by zero, a change from 0, no values.
    static let unworkableLine = "That can't be worked out."

    /// What one call gives before the envelope.
    enum Outcome {
        case data([String: Any])
        case unavailable(String)
        case error(String)
    }

    /// The tool result JSON of one call.
    static func result(_ args: [String: Any]) -> String {
        switch outcome(args) {
        case .data(let payload):
            var object = payload
            object["status"] = "data"
            return json(object)
        case .unavailable(let message): return json(["status": "unavailable", "message": message])
        case .error(let message): return json(["status": "error", "message": message])
        }
    }

    /// The computation itself: the result's fields, or the refusal.
    static func outcome(_ args: [String: Any]) -> Outcome {
        let operation = args["operation"] as? String ?? ""
        switch operation {
        case "add", "subtract", "multiply", "divide":
            guard let a = number(args["a"]) else { return notANumber("a") }
            guard let b = number(args["b"]) else { return notANumber("b") }
            let x = a.doubleValue, y = b.doubleValue
            let value: Double
            switch operation {
            case "add":      value = x + y
            case "subtract": value = x - y
            case "multiply": value = x * y
            default:
                guard y != 0 else { return .unavailable(unworkableLine) }
                value = x / y
            }
            return .data(["operation": operation, "a": a, "b": b, "result": rounded(value)])

        case "percent_of":
            guard let percent = number(args["percent"]) else { return notANumber("percent") }
            guard let value = number(args["value"]) else { return notANumber("value") }
            let figure = (percent.doubleValue * value.doubleValue) / 100
            return .data(["operation": operation, "percent": percent, "value": value, "result": rounded(figure)])

        case "percent_change":
            guard let from = number(args["from"]) else { return notANumber("from") }
            guard let to = number(args["to"]) else { return notANumber("to") }
            guard from.doubleValue != 0 else { return .unavailable(unworkableLine) }
            let change = (to.doubleValue - from.doubleValue) / from.doubleValue * 100
            return .data(["operation": operation, "from": from, "to": to, "result": rounded(change)])

        case "sum", "average":
            guard let list = args["values"] as? [Any] else { return notANumber("values") }
            var values: [NSNumber] = []
            for element in list {
                guard let n = number(element) else { return notANumber("values") }
                values.append(n)
            }
            guard values.count <= maxValues else { return .error("values holds at most \(maxValues) numbers.") }
            guard !values.isEmpty else { return .unavailable(unworkableLine) }
            let total = values.reduce(0) { $0 + $1.doubleValue }
            let figure = operation == "sum" ? total : total / Double(values.count)
            return .data(["operation": operation, "values": values, "result": rounded(figure)])

        case "convert":
            guard let value = number(args["value"]) else { return notANumber("value") }
            guard let fromUnit = unit(args["fromUnit"]) else { return .error("fromUnit must be kg or lbs.") }
            guard let toUnit = unit(args["toUnit"]) else { return .error("toUnit must be kg or lbs.") }
            return .data(["operation": operation, "value": value, "fromUnit": fromUnit, "toUnit": toUnit,
                          "unit": toUnit,
                          "result": converted(value.doubleValue, from: fromUnit, to: toUnit)])

        default:
            return .error("Unknown operation '\(operation)'. Use add, subtract, multiply, divide, percent_of, "
                + "percent_change, sum, average or convert.")
        }
    }

    // MARK: - Helpers

    /// A JSON number, or nil. `JSONSerialization` gives a JSON boolean as an `NSNumber` too, so a boolean is
    /// refused by its Core Foundation type; a string, null or an absent key is no `NSNumber` at all.
    private static func number(_ any: Any?) -> NSNumber? {
        guard let n = any as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
        return n
    }

    /// "kg" or "lbs" exactly, or nil.
    private static func unit(_ any: Any?) -> String? {
        guard let text = any as? String, text == "kg" || text == "lbs" else { return nil }
        return text
    }

    private static func notANumber(_ name: String) -> Outcome { .error("\(name) must be a number.") }

    /// One decimal, half away from zero (Swift's default `rounded()`), and never minus zero.
    private static func rounded(_ x: Double) -> Double {
        let r = (x * 10).rounded() / 10
        return r == 0 ? 0 : r
    }

    /// The app's own conversion — the number every card and read tool shows — not rounded again.
    private static func converted(_ value: Double, from fromUnit: String, to toUnit: String) -> Double {
        guard fromUnit != toUnit else { return value }
        if toUnit == "lbs" { return UnitConversion.toDisplay(value, unit: "lbs") }
        return UnitConversion.toDisplay(UnitConversion.fromDisplay(value, unit: "lbs"), unit: "kg")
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
