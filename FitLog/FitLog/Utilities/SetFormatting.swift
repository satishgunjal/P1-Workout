import Foundation

/// Shared formatting for how a logged set reads everywhere it appears
/// (logger, recap, History, Progress). Encodes the signed bodyweight load model:
/// `0` = "BW", `> 0` = "+N", `< 0` = "−N"; loaded lifts show the converted weight.
enum SetFormatting {

    /// Full notation for one set, e.g. "70 × 5", "BW × 8", "+25 × 5", "−20 × 6", and (Build 3d)
    /// "Stack 7 × 10" (stack) / "Green × 12" (band, label verbatim). Routes ALL six load modes so
    /// every render site (logger, Today, recap, History, Progress) reads the same.
    static func notation(for set: WorkoutSet, displayUnit: String) -> String {
        switch set.resolvedLoadMode {
        case .stack:
            let pos = set.stackPosition.map(String.init) ?? "—"
            return "Stack \(pos) × \(set.reps)"
        case .band:
            let label = (set.bandLabel?.isEmpty == false) ? set.bandLabel! : "Band"
            return "\(label) × \(set.reps)"
        case .external, .bodyweight, .added, .assisted:
            return "\(loadLabel(for: set, displayUnit: displayUnit)) × \(set.reps)"
        }
    }

    /// The load portion only: "70", "BW", "+25", "−20", or "—" when no load.
    static func loadLabel(for set: WorkoutSet, displayUnit: String) -> String {
        // "Show BW / +N / −N?" is a LOAD-SEMANTICS question → key off loadKind, NOT loadType (Build 3e
        // audit). Only reached for kg modes (stack/band are handled in `notation` before this); no-op
        // for the bundled six where externalAdded ⟺ loadType "bodyweight".
        let isBodyweight = ExerciseCatalog.exercise(id: set.exerciseID)?.loadKind == "externalAdded"
        return loadLabel(kg: set.externalLoadKg, isBodyweight: isBodyweight, displayUnit: displayUnit)
    }

    /// Load label for a raw signed kg value (used by the logger's input echo, where there is no `WorkoutSet` yet).
    static func loadLabel(kg: Double?, isBodyweight: Bool, displayUnit: String) -> String {
        guard let kg = kg else { return "—" }
        if isBodyweight {
            if kg == 0 { return "BW" }
            let magnitude = UnitConversion.formatValue(UnitConversion.toDisplay(abs(kg), unit: displayUnit))
            return kg > 0 ? "+\(magnitude)" : "−\(magnitude)"
        }
        return UnitConversion.formatValue(UnitConversion.toDisplay(kg, unit: displayUnit))
    }

    /// Append the display-unit token to a load LABEL, except for tokenless labels ("BW" and "—" carry no
    /// unit). The ONE place the unit token is attached to a magnitude — so every set-naming surface (agent
    /// confirm cards, tool results) reads identically (Slice 3b-1b unification).
    static func unitized(_ loadLabel: String, displayUnit: String) -> String {
        (loadLabel == "BW" || loadLabel == "—") ? loadLabel : "\(loadLabel) \(displayUnit)"
    }

    /// Full notation WITH the unit token — the canonical set-naming string for an existing set. Mode-robust:
    /// stack/band carry NO weight, so they render via `notation` unchanged (no token); kg-bearing modes render
    /// "label unit × reps" (e.g. "132.5 lbs × 5", "+25 kg × 5", "BW × 8"). Every agent set-confirm card uses
    /// this so log/RIR/edit/delete name a set the same way (Slice 3b-1b).
    static func notationWithUnit(for set: WorkoutSet, displayUnit: String) -> String {
        switch set.resolvedLoadMode {
        case .stack, .band:
            return notation(for: set, displayUnit: displayUnit)   // no weight → no token
        case .external, .bodyweight, .added, .assisted:
            return "\(unitized(loadLabel(for: set, displayUnit: displayUnit), displayUnit: displayUnit)) × \(set.reps)"
        }
    }

    /// The AGENT read-surface per-set line (Phase 5.3c read-parity): `notationWithUnit` PLUS the two
    /// per-set facts bare notation omits — the set-TYPE and the RIR — so the model can see a past or
    /// active session's warmups and per-set RIR when it reasons or talks about them. A warmup is marked
    /// explicitly; a working set carries no type suffix (the common case, absence = working); RIR is
    /// appended only when recorded. Middle-dot separator (the LOCKED convention). This composes ON TOP of
    /// `notationWithUnit` and never changes it — the set-naming used by confirm cards stays load × reps.
    static func agentSetLine(for set: WorkoutSet, displayUnit: String) -> String {
        var line = notationWithUnit(for: set, displayUnit: displayUnit)
        if set.setKind == "warmup" { line += " · warmup" }
        if let rir = set.rir { line += " · RIR \(rir)" }
        return line
    }

    /// A set count with its singular/plural form: "1 set", "3 sets"; with `working`, "1 working set", "3 working
    /// sets". ONE helper for every displayed set count (2026-10-10), so no screen says "1 sets".
    static func setCountLabel(_ count: Int, working: Bool = false) -> String {
        "\(count) \(working ? "working " : "")\(count == 1 ? "set" : "sets")"
    }

    /// A set count that names the warm-ups too, for a surface that counts both kinds (the finish sheet's exercise
    /// chips, and Today's in-progress card over all the active workout's sets): no warm-ups → exactly
    /// `setCountLabel(working)` ("3 sets", "1 set", "0 sets"); warm-ups only → "1 warmup set", "2 warmup sets"; both →
    /// "3 sets · 2 warmup" (the working count, then the warm-up count, the middle dot with one space each side). The word is always "warmup" — never hyphenated, plural or capitalised.
    /// `setCountLabel` is unchanged and still the count for every surface that counts one kind.
    static func setCountText(working: Int, warmup: Int) -> String {
        guard warmup > 0 else { return setCountLabel(working) }
        guard working > 0 else { return "\(warmup) warmup \(warmup == 1 ? "set" : "sets")" }
        return "\(setCountLabel(working)) · \(warmup) warmup"
    }

    /// Plain-language note for a session whose volume total OMITS stack/band sets (Build 3d — the
    /// `sessionVolume.excludedNonKgSetCount` finally surfaces so a mixed total is never silently
    /// incomplete). nil when nothing was excluded. Shown wherever a session volume total appears.
    static func excludedVolumeNote(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        return "\(count) \(count == 1 ? "set" : "sets") not counted (stack/band)"
    }

    /// A session's volume figure, as every session surface shows it (SessionRow, Today's Last Workout line,
    /// History's totals strip, Analytics' noted sessions): "—" when nothing contributed kg — the volume is 0, and
    /// some set was stack or band, or used the reps-only fallback (AN27, amended 2026-10-18; the logger's rule);
    /// else the weight. Display only: `sessionVolume`'s volume and its `usedRepsOnlyFallback` flag are unchanged
    /// (docs/metrics.md).
    static func sessionVolumeText(volumeKg: Double, usedRepsOnlyFallback: Bool, excludedNonKgSetCount: Int,
                                  displayUnit: String) -> String {
        if volumeKg == 0 && (excludedNonKgSetCount > 0 || usedRepsOnlyFallback) { return "—" }
        return UnitConversion.formatWeight(volumeKg, unit: displayUnit)
    }

    /// The same, straight from `WorkoutRepository.sessionVolume`'s result — the one call each session surface
    /// makes. nil (the read failed) → "—".
    static func sessionVolumeText(_ vol: (volumeKg: Double, usedRepsOnlyFallback: Bool, excludedNonKgSetCount: Int)?,
                                  displayUnit: String) -> String {
        guard let vol else { return "—" }
        return sessionVolumeText(volumeKg: vol.volumeKg, usedRepsOnlyFallback: vol.usedRepsOnlyFallback,
                                 excludedNonKgSetCount: vol.excludedNonKgSetCount, displayUnit: displayUnit)
    }

    /// A joined recap line: "BW × 8 · +25 × 5 · −20 × 6".
    static func recap(_ sets: [WorkoutSet], displayUnit: String) -> String {
        sets.map { notation(for: $0, displayUnit: displayUnit) }.joined(separator: " · ")
    }

    /// Variation subtitle built generically from `set.attributes`, ordered by the
    /// exercise's catalog dimensions — e.g. "Flat · Barbell", "Low bar",
    /// "Standard · Neutral". Empty for zero-dimension exercises (dip). This is the
    /// generic replacement for the removed `.angle/.equipment/.grip/.position` reads,
    /// so it renders correctly for squat, deadlift, and pull-up. The " · " separator
    /// matches the logger's `variationSummary` so the two screens read the same.
    static func variationSubtitle(for set: WorkoutSet) -> String {
        guard let exercise = ExerciseCatalog.exercise(id: set.exerciseID) else { return "" }
        return exercise.dimensions
            .compactMap { set.attributes[$0.key] }
            .joined(separator: " · ")
    }
}
