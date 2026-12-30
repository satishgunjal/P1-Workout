import Foundation

// MARK: - Bodyweight weigh-in (Family 3, Build 3b; soft caution 2026-09-13)

/// The weigh-in log card's checks and words (`log_bodyweight`). None of them mints a token — the sole mint sites
/// (`confirmLogBodyweight`, `confirmDeleteWeighIn`) stay in `ConfirmedAgentWrite.swift`, where the private init is —
/// so they live here, called exactly as before (`ConfirmedAgentWrite.isLoggableBodyweightKg`, …).
extension ConfirmedAgentWrite {

    /// The ONLY hard reject for a weigh-in: the value must be a real POSITIVE, FINITE number — a non-weight,
    /// not a magnitude. MAGNITUDE IS NOT GATED (operator decision 2026-09-13): a hard ceiling both wrongly
    /// blocked and, at `≤ 500 kg`, still let an obviously-wrong 900 lb slip. Any positive weight logs; an
    /// unusually low/high one carries an informational caution on the confirm card (see `bodyweightCaution`).
    static func isLoggableBodyweightKg(_ kg: Double) -> Bool { kg > 0 && kg.isFinite }
    /// No-write card text for the ONLY reject — a value that isn't a weight at all (`≤ 0` / non-finite).
    static let bodyweightInvalidMessage = "That isn't a weight I can log."

    /// Soft-caution thresholds in KG. OUTSIDE `[LOW, HIGH]` the confirm card adds ONE caution line; the value
    /// still logs on the single confirm tap. Informational bounds, NEVER a gate.
    static let bodyweightCautionLowKg = 20.0
    static let bodyweightCautionHighKg = 120.0

    /// The caution line for an unusually low/high weight, or `nil` inside `[LOW, HIGH]`. Evaluated in kg; the
    /// card renders the value itself in the user's display unit, so an lb user sees the caution beside lb.
    static func bodyweightCaution(forKg kg: Double) -> String? {
        if kg < bodyweightCautionLowKg { return "This looks unusually low — are you sure?" }
        if kg > bodyweightCautionHighKg { return "This looks unusually high — are you sure?" }
        return nil
    }

    /// Confirm-card summary — the weight in the user's DISPLAY unit (via the same `UnitConversion.formatWeight`
    /// the Settings weigh-in list uses) + "now", PLUS one caution line when the value is unusually low/high.
    /// The caution is part of the SAME card (one confirm tap); it never blocks the write.
    static func summaryForBodyweight(weightKg: Double, displayUnit: String) -> String {
        let base = "Add weigh-in: \(UnitConversion.formatWeight(weightKg, unit: displayUnit)) · now"
        if let caution = bodyweightCaution(forKg: weightKg) { return base + "\n" + caution }
        return base
    }
}
