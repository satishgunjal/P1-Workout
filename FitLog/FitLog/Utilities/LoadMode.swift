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
}

/// Resolve the load mode for a KG-based set from its catalog `loadKind` and the sign of its
/// `externalLoadKg`. This is the SINGLE source of truth for the pre-v9 → mode mapping, called from
/// THREE places (never duplicated): the migration backfill (`LoadModeBackfill`), the backup restore
/// path (`BackupService.applyPayload`), and the read-time accessor (`WorkoutSet.resolvedLoadMode`).
///
/// It NEVER returns `.stack` or `.band` — those modes only arise from genuinely-new v9 data (a set
/// created as stack/band), never from resolving legacy kg rows.
///
/// - `loadKind == "external"`      → `.external` (the kg IS the total resistance, any sign/none).
/// - `loadKind == "externalAdded"` → `externalLoadKg == 0` → `.bodyweight`;
///                                   `> 0` → `.added`; `< 0` → `.assisted`;
///                                   `nil` → `.external` (see note).
/// - any other `loadKind`          → `.external` (safe default).
///
/// NOTE — the `nil` `externalLoadKg` case (documented deliberately; see docs/decisions.md).
/// `nil` is the reserved "no kilograms recorded" sentinel (`WorkoutSet.externalLoadKg` comment:
/// "nil reserved for future repsOnly") and does NOT occur in any real row today (bodyweight is
/// stored as 0, not nil). Resolving it to `.external` is the neutral choice: it does not FABRICATE
/// a bodyweight / added / assisted meaning from absent data, and `.external` with a nil kg simply
/// falls out of the kg-bearing volume/e1RM math (which already returns nil for a nil load) rather
/// than being counted against 0. It is NOT resolved to `.bodyweight` because a nil load is not the
/// same signal as a logged 0.
func resolveLoadMode(loadKind: String, externalLoadKg: Double?) -> LoadMode {
    guard loadKind == "externalAdded" else { return .external }
    guard let kg = externalLoadKg else { return .external }
    if kg == 0 { return .bodyweight }
    return kg > 0 ? .added : .assisted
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
