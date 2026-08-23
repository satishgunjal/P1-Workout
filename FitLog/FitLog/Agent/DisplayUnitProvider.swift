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

/// The bar-weight seam for the agent settings tool (Phase 5.2 Build 7c). The `get_settings` tool reports
/// the configured barbell weight named in the logger's static "enter total incl. the bar" reminder (the
/// app does NO per-side plate calculation — that was specced and retired, see docs/decisions.md
/// 2026-07-25). Read through THIS protocol —
/// never `UserDefaults` directly (Build I rule) — so tests inject a fixed value and never touch real
/// defaults. Stored internally in KG (like every weight); the tool converts to the display unit.
protocol BarWeightProviding {
    /// The configured empty-bar weight in KILOGRAMS (the `UserDefaultsKeys.barWeightKg` value, or its
    /// default when unset).
    var barWeightKg: Double { get }
}

/// The shipping provider: reads `UserDefaultsKeys.barWeightKg` (the SAME key the logger's `@AppStorage`
/// uses), defaulting to `UserDefaultsKeys.defaultBarWeightKg` (20.41 kg = 45 lb) to match that default.
/// `nonisolated`: a pure value type (see `UserDefaultsDisplayUnitProvider`).
nonisolated struct UserDefaultsBarWeightProvider: BarWeightProviding {
    var barWeightKg: Double {
        (UserDefaults.standard.object(forKey: UserDefaultsKeys.barWeightKg) as? Double)
            ?? UserDefaultsKeys.defaultBarWeightKg
    }
}

/// A fixed bar-weight provider for tests. `nonisolated` pure value type (see above).
nonisolated struct FixedBarWeightProvider: BarWeightProviding {
    let barWeightKg: Double
    init(_ kg: Double) { self.barWeightKg = kg }
}
