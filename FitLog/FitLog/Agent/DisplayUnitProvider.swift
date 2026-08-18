import Foundation

/// The display-unit seam for the agent tool layer (Phase 5.1 Build I). Tool output is copied verbatim
/// by the model into text the user reads, so tool output is a DISPLAY surface and must be in the user's
/// unit — not the kg internal unit. The registry reads the preference through THIS protocol (never
/// `UserDefaults` directly), so tests inject a fixed unit and never touch real defaults.
protocol DisplayUnitProviding {
    /// `"kg"` or `"lbs"` — the unit every weight figure in a tool result is expressed in.
    var displayUnit: String { get }
}

/// The shipping provider: reads `UserDefaultsKeys.displayUnit` (the SAME key the views' `@AppStorage`
/// uses), defaulting to `"lbs"` to match that default. This is the only place the registry's unit comes
/// from in production.
/// `nonisolated`: a pure value type (reads UserDefaults; no actor state), so its init is callable from
/// the nonisolated default-argument context of the `@MainActor` registry without a warning — the same
/// fix as `LLMToolSchema`, not a `nonisolated` static.
nonisolated struct UserDefaultsDisplayUnitProvider: DisplayUnitProviding {
    var displayUnit: String {
        UserDefaults.standard.string(forKey: UserDefaultsKeys.displayUnit) ?? "lbs"
    }
}

/// A fixed-unit provider for tests. `nonisolated` pure value type (see above).
nonisolated struct FixedDisplayUnitProvider: DisplayUnitProviding {
    let displayUnit: String
    init(_ unit: String) { self.displayUnit = unit }
}
