import Foundation

/// Two argument readers of `WriteToolExecutor`'s custom-exercise tools (`create_custom_exercise`,
/// `set_custom_exercise_defaults`), moved word for word out of `WriteToolExecutor.swift` (only their access level
/// changed, from private, so the tools there can still call them).
extension WriteToolExecutor {

    /// A JSON number argument as a Double (an integer or a decimal), or nil when absent or not a number.
    static func number(_ value: Any?) -> Double? {
        if let d = value as? Double { return d }
        if let i = value as? Int { return Double(i) }
        return nil
    }

    /// A seconds argument: a whole number, or a FRACTIONAL one (e.g. 90.5), which is refused rather than truncated.
    static func seconds(_ value: Any?) -> (whole: Int?, fractional: Bool, given: Bool) {
        if let i = value as? Int { return (i, false, true) }
        if let d = value as? Double {
            return d == d.rounded() && abs(d) < Double(Int.max) ? (Int(d), false, true) : (nil, true, true)
        }
        return (nil, false, false)
    }
}
