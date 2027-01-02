import Foundation

/// The EXPLICIT load meaning of a logged set (schema v9). Before v9 the meaning was implicit in
/// the SIGN of `externalLoadKg` (0 = bodyweight, > 0 = added, < 0 = assisted) combined with the
/// catalog's per-exercise `loadKind`. From v9 it is stored explicitly per set as `WorkoutSet.loadMode`.
///
/// Stored as a `String` (`rawValue`), matching the `status` / `setKind` / `loadType` convention.
/// See docs/features/load-model.md (owner doc).
///
/// - `external`   — a kg load that IS the total resistance (barbell bar total, single-implement).
/// - `bodyweight` — a bodyweight-plus lift performed at bodyweight (added load 0).
/// - `added`      — a bodyweight-plus lift with EXTRA kg added (belt/plate).
/// - `assisted`   — a bodyweight-plus lift with kg of ASSISTANCE removed (band/machine).
/// - `stack`      — a pin-loaded machine; magnitude is an ORDINAL `stackPosition`, NOT kilograms.
/// - `band`       — resistance-band work; identified by a free-text `bandLabel`, NOT ordered, NOT kg.
///
/// `external`/`bodyweight`/`added`/`assisted` are KG-BEARING (their magnitude lives in
/// `externalLoadKg`, kilograms). `stack`/`band` carry NO kilograms — `externalLoadKg` is nil for
/// them and their value lives in `stackPosition` / `bandLabel`.
enum LoadMode: String, CaseIterable {
    case external
    case bodyweight
    case added
    case assisted
    case stack
    case band

    /// True for the four modes whose magnitude is a real kilogram value in `externalLoadKg`
    /// (so they contribute to volume / e1RM). `stack` and `band` are NOT kg-bearing.
    var isKgBearing: Bool {
        switch self {
        case .external, .bodyweight, .added, .assisted: return true
        case .stack, .band: return false
        }
    }

    /// The catalog `loadKind` FAMILY this mode belongs to — `bodyweight`/`added`/`assisted` are all the ONE
    /// `externalAdded` family (a bodyweight-added lift's set is the same load TYPE whether the added weight is
    /// +N, −N, or BW). Used to tell a genuine cross-TYPE edit (barbell↔stack↔band) from an in-family kg change
    /// (a Dip/Pull-up's added weight), so `edit_set` never mistakes an added-load edit for a mode switch.
    var loadKindFamily: String {
        switch self {
        case .external:                      return "external"
        case .added, .assisted, .bodyweight: return "externalAdded"
        case .stack:                         return "stack"
        case .band:                          return "band"
        }
    }

    /// Enforce the per-mode load-field invariant (Build 3b) — the WRITE-PATH normalizer. Given a
    /// mode + candidate values, returns field-consistent values so a persisted `WorkoutSet` can NEVER
    /// carry inconsistent load fields:
    /// - kg-bearing modes (external/bodyweight/added/assisted): keep `externalLoadKg`; position/label nil.
    /// - `.stack`: keep `stackPosition`; externalLoadKg/label nil.
    /// - `.band`: keep `bandLabel`; externalLoadKg/position nil.
    /// NORMALIZE-and-log (not reject): any inconsistent field is dropped to nil and logged `[FitLog] ⚠️`
    /// (a programmer error, not user error — normalizing is structurally safe and never surfaces a
    /// user-facing failure). See docs/features/load-model.md "Write-path invariant".
    func normalizedLoadFields(
        externalLoadKg: Double?, stackPosition: Int?, bandLabel: String?
    ) -> (externalLoadKg: Double?, stackPosition: Int?, bandLabel: String?) {
        let result: (externalLoadKg: Double?, stackPosition: Int?, bandLabel: String?)
        switch self {
        case .external, .bodyweight, .added, .assisted:
            result = (externalLoadKg, nil, nil)
        case .stack:
            result = (nil, stackPosition, nil)
        case .band:
            result = (nil, nil, bandLabel)
        }
        if result.externalLoadKg != externalLoadKg || result.stackPosition != stackPosition
            || result.bandLabel != bandLabel {
            print("[FitLog] ⚠️ normalizedLoadFields dropped inconsistent load field(s) for mode \(rawValue)")
        }
        return result
    }
}

/// The vocabulary of catalog `loadKind` values — the SINGLE source of truth (Build 3b). Applies to
/// BOTH bundled `ExerciseDefinition` and `CustomExercise` (one vocabulary, not two). Stored as a
/// String on both; this enum validates + drives `resolveLoadMode`. Do NOT scatter loadKind literals.
enum LoadKind: String, CaseIterable {
    case external            // a kg load that IS the total resistance
    case externalAdded       // bodyweight-plus: 0 = BW, > 0 = added, < 0 = assisted (by sign)
    case stack               // pin-loaded machine (ordinal stackPosition, NOT kg)
    case band                // resistance band (free-text bandLabel, NOT kg, NOT ordered)

    /// True if `raw` is a recognized loadKind.
    static func isValid(_ raw: String) -> Bool { LoadKind(rawValue: raw) != nil }
}

/// How the LOGGER presents load ENTRY for an exercise (Build 3d) — keyed off `loadKind` (how load is
/// EXPRESSED), NOT `loadType` (which is EQUIPMENT and only splits an external kg lift into total vs
/// per-hand). Fixes the 3c data-loss path where a stack/band exercise fell into the bodyweight entry
/// control and its input was discarded. See docs/decisions.md.
enum LoadEntryStyle: Equatable {
    case barbell       // total kg (single implement / barbell)
    case dumbbell      // per-hand kg (×2 to volume)
    case bodyweight    // BW / +added / −assisted (signed kg)
    case stack         // machine-stack position (ordinal Int, NOT kg)
    case band          // band label (free text, NOT kg)

    /// Resolve from the catalog `loadKind` (+ `loadType`/equipment for the external split). The four
    /// pre-3d cases are UNCHANGED: externalAdded→.bodyweight; external→.dumbbell iff a dumbbell-capable
    /// exercise has "Dumbbell" selected, else .barbell.
    static func resolve(loadKind: String, loadType: String, isDumbbellSelected: Bool) -> LoadEntryStyle {
        switch LoadKind(rawValue: loadKind) {
        case .stack: return .stack
        case .band:  return .band
        case .externalAdded: return .bodyweight
        case .external, .none:
            return (loadType == "dumbbell-capable" && isDumbbellSelected) ? .dumbbell : .barbell
        }
    }
}

/// Resolve the load mode for a KG-based set from its catalog `loadKind` and the sign of its
/// `externalLoadKg`. This is the SINGLE source of truth for the pre-v9 → mode mapping, called from
/// THREE places (never duplicated): the migration backfill (`LoadModeBackfill`), the backup restore
/// path (`BackupService.applyPayload`), and the read-time accessor (`WorkoutSet.resolvedLoadMode`).
///
/// INVARIANT (revised Build 3b — was "never returns .stack/.band" in Build 1): for the kg loadKinds
/// (`external`/`externalAdded`) it NEVER returns `.stack` or `.band` — no existing kg data can be
/// reinterpreted as stack/band. `.stack`/`.band` arise ONLY from an exercise that DECLARES itself
/// stack/band via `loadKind` (reachable from Build 3b). See docs/decisions.md 2026-08-09 (Build 3b).
///
/// - `loadKind == "stack"`         → `.stack` (IGNORES externalLoadKg entirely — no sign/kg reading).
/// - `loadKind == "band"`          → `.band`  (IGNORES externalLoadKg entirely).
/// - `loadKind == "external"`      → `.external` (the kg IS the total resistance, any sign/none).
/// - `loadKind == "externalAdded"` → `externalLoadKg == 0` → `.bodyweight`;
///                                   `> 0` → `.added`; `< 0` → `.assisted`;
///                                   `nil` → `.external` (see note).
/// - any other `loadKind`          → `.external` (safe default).
///
/// NOTE — the `nil` `externalLoadKg` case (documented deliberately; see docs/decisions.md).
/// `nil` is the reserved "no kilograms recorded" sentinel (`WorkoutSet.externalLoadKg` comment:
/// "nil reserved for future repsOnly"). A bodyweight-added set is never STORED with nil any more:
/// Coach's left-out load is stored as 0, and `BodyweightLoadRepair` rewrites older sets; a barbell
/// set Coach logs without a load still has nil.
/// Resolving it to `.external` is the neutral choice: it does not FABRICATE
/// a bodyweight / added / assisted meaning from absent data, and `.external` with a nil kg simply
/// falls out of the kg-bearing volume/e1RM math (which already returns nil for a nil load) rather
/// than being counted against 0. It is NOT resolved to `.bodyweight` because a nil load is not the
/// same signal as a logged 0.
func resolveLoadMode(loadKind: String, externalLoadKg: Double?) -> LoadMode {
    switch LoadKind(rawValue: loadKind) {
    case .stack: return .stack   // declared stack — ignores externalLoadKg entirely
    case .band:  return .band    // declared band  — ignores externalLoadKg entirely
    case .externalAdded:
        guard let kg = externalLoadKg else { return .external }
        if kg == 0 { return .bodyweight }
        return kg > 0 ? .added : .assisted
    case .external, .none:       // "external" + any unrecognized loadKind → safe default
        return .external
    }
}

extension WorkoutSet {
    /// Read-time load mode (call site (c)). Returns the stored `loadMode` when present; otherwise
    /// resolves it on the fly via `resolveLoadMode` using the catalog `loadKind` for this set's
    /// exercise. A row is therefore NEVER wrong — only possibly not-yet-persisted (the v9 backfill
    /// pass fills `loadMode` once; until then this accessor gives the correct value).
    var resolvedLoadMode: LoadMode {
        if let raw = loadMode, let mode = LoadMode(rawValue: raw) { return mode }
        let loadKind = ExerciseCatalog.exercise(id: exerciseID)?.loadKind ?? "external"
        return resolveLoadMode(loadKind: loadKind, externalLoadKg: externalLoadKg)
    }
}
