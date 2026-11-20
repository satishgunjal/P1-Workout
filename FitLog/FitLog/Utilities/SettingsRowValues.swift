import Foundation

/// The values the Settings main screen shows on the right of its rows, its Health and Privacy footnote line and its
/// version line, and the Coach screen's memory count (docs/features/settings-export.md, "The Settings screen") — pure
/// functions, without a view, a store or UserDefaults, so a unit test can call each one (`SettingsRowValuesTests`).
enum SettingsRowValues {

    /// A count on a row (Routines, Custom Exercises): "None" for 0, otherwise the number — "1", "3".
    static func count(_ n: Int) -> String {
        n == 0 ? "None" : "\(n)"
    }

    /// The Body Weight row: the last weigh-in in the display unit with the app's display rounding — 80 kg in lbs is
    /// "176.5 lbs" — or "None" when nothing is logged.
    static func bodyWeight(latestKg: Double?, unit: String) -> String {
        guard let latestKg else { return "None" }
        return UnitConversion.formatWeight(latestKg, unit: unit)
    }

    /// The Coach row: "Paused" when the monthly limit is $0 (checked first — a $0 limit is also at the limit), "Limit
    /// reached" once the estimate has reached the limit, otherwise the estimate and the limit in the allowance's money
    /// format — "$0.19 of $10".
    static func coachSpend(_ summary: AgentSpendSummary) -> String {
        if summary.capUSD <= 0 { return "Paused" }
        if summary.isAtCap { return "Limit reached" }
        return "\(AgentSpendSummary.money(summary.estimatedUSD)) of \(AgentSpendSummary.money(summary.capUSD))"
    }

    /// The Coach screen's "What Coach Remembers" row: the number of stored memory facts — "None" for 0, "1 fact" for 1,
    /// otherwise "3 facts".
    static func memoryFacts(_ n: Int) -> String {
        switch n {
        case 0: return "None"
        case 1: return "1 fact"
        default: return "\(n) facts"
        }
    }

    /// The Apple Health row's value and whether a tap does anything.
    struct HealthRow: Equatable {
        let value: String
        let isTappable: Bool
    }

    /// The Apple Health row for an access state: Connected (opens the Readiness detail), Not Connected (opens the
    /// primer) and Off (opens FitLog's page in the iPhone's Settings app) are tappable; Unavailable and Reading… are not.
    static func health(_ state: ReadinessAccessState) -> HealthRow {
        switch state {
        case .connected:    return HealthRow(value: "Connected", isTappable: true)
        case .notConnected: return HealthRow(value: "Not Connected", isTappable: true)
        case .accessOff:    return HealthRow(value: "Off", isTappable: true)
        case .unavailable:  return HealthRow(value: "Unavailable", isTappable: false)
        case .loading:      return HealthRow(value: "Reading…", isTappable: false)
        }
    }

    /// The Health line of the Health and Privacy footnote for an access state; nil while Health is being read.
    static func healthFootnote(_ state: ReadinessAccessState) -> String? {
        switch state {
        case .notConnected: return "Read sleep, HRV, and heart rate for readiness."
        case .connected:    return "Used for readiness."
        case .accessOff:    return HealthCopy.accessOffGuidance
        case .unavailable:  return "Apple Health isn't available on this device."
        case .loading:      return nil
        }
    }

    /// The version line under the last group: "FitLog {version} ({build})", from the bundle's short version and build
    /// number. A missing field reads as an empty string.
    static func versionLine(info: [String: Any]) -> String {
        let version = info["CFBundleShortVersionString"] as? String ?? ""
        let build = info["CFBundleVersion"] as? String ?? ""
        return "FitLog \(version) (\(build))"
    }
}
