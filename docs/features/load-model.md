# Load model (explicit load mode)

How a logged set's load MEANING is represented. Read before touching `WorkoutSet` load fields,
`resolveLoadMode`, the load-mode backfill, or any volume/e1RM/PR code that branches on load type.
Owner doc for schema v9 (Phase 4 Build 1).

## What it does

Every set has an EXPLICIT load mode (schema v9) instead of the meaning being implicit in the sign of
`externalLoadKg`. Six modes: `external`, `bodyweight`, `added`, `assisted`, `stack`, `band`. This
prepares FitLog for a large public exercise library where machine stacks and resistance bands cannot
be expressed as a signed kilogram value at all. **Build 1 is MODEL-ONLY** — no UI, no catalog data
changes; the library entries that use `stack`/`band` arrive in later builds.

## Key files

- `Utilities/LoadMode.swift` — the `LoadMode` enum (+ `isKgBearing`), the pure `resolveLoadMode`, and
  the `WorkoutSet.resolvedLoadMode` read accessor.
- `Models/WorkoutSet.swift` — the three v9 fields: `loadMode: String?`, `stackPosition: Int?`,
  `bandLabel: String?`.
- `Utilities/LoadModeBackfill.swift` — the one-time v8→v9 backfill worker (`run(context:)`).
- `FitLogApp.swift` — `runLoadModeBackfillIfNeeded()` (guarded by `didBackfillLoadModeV9`).
- `Repository/WorkoutRepository.swift` — `movedLoadKg`/`sessionVolume`/`e1RM`/`heaviestMagnitude`/
  `personalRecords`/`newPRs` (metrics per mode).
- `Repository/BackupService.swift` — `SetBackup` (extended) + restore-resolves.
- `Data/StoreSchemaVersion.swift` — `fitLogStoreSchemaVersion = 9`.

## How it works

### The six modes

| Mode | Meaning | Magnitude lives in |
| --- | --- | --- |
| `external` | kg that IS the total resistance (barbell bar total, single implement) | `externalLoadKg` (kg) |
| `bodyweight` | a bodyweight-plus lift at bodyweight (added 0) | `externalLoadKg == 0` |
| `added` | bodyweight-plus lift with EXTRA kg (belt/plate) | `externalLoadKg > 0` |
| `assisted` | bodyweight-plus lift with kg of ASSISTANCE removed | `externalLoadKg < 0` |
| `stack` | pin-loaded machine; magnitude is an ORDINAL | `stackPosition: Int` (NOT kg) |
| `band` | resistance band; identified by a label | `bandLabel: String` (NOT kg, NOT ordered) |

`external`/`bodyweight`/`added`/`assisted` are **kg-bearing** (`LoadMode.isKgBearing == true`).
`stack`/`band` are not.

### `resolveLoadMode` — ONE function, THREE call sites

```
resolveLoadMode(loadKind: String, externalLoadKg: Double?) -> LoadMode
```
**`loadKind` vocabulary (the FOUR values, Build 3b) — one shared source of truth, the `LoadKind` enum
(`Utilities/LoadMode.swift`), used by BOTH bundled `ExerciseDefinition` and `CustomExercise` (one
vocabulary, not two):** `external`, `externalAdded`, `stack`, `band`.
- `loadKind == "stack"`         → `.stack` (**IGNORES `externalLoadKg` entirely** — no sign/kg reading).
- `loadKind == "band"`          → `.band`  (**IGNORES `externalLoadKg` entirely**).
- `loadKind == "external"`      → `.external` (any sign / nil).
- `loadKind == "externalAdded"` → `0` → `.bodyweight`; `> 0` → `.added`; `< 0` → `.assisted`;
  `nil` → `.external` (see the nil note below).
- any other (unrecognized) `loadKind` → `.external` (safe default).
- **INVARIANT (revised Build 3b — was "never returns `.stack`/`.band`" in Build 1):** for the KG
  loadKinds (`external`/`externalAdded`) and any unrecognized value, it never returns `.stack`/`.band`
  — no existing kg data can be reinterpreted. `.stack`/`.band` arise ONLY from an exercise that
  DECLARES itself stack/band via `loadKind`. **No BUNDLED exercise declares `stack`/`band` yet** (the
  bundled six are `external`/`externalAdded`, `catalogVersion` still 1), so these paths are proven by
  tests only until the library grows.

The SAME function is the single source of the legacy→mode mapping, called from exactly three places
(no duplicated logic): **(a)** the migration backfill (`LoadModeBackfill`), **(b)** the backup
restore path (`BackupService.applyPayload`), and **(c)** the read-time accessor
(`WorkoutSet.resolvedLoadMode`).

### Read accessor & backfill

`WorkoutSet.resolvedLoadMode` returns the stored `loadMode` when present, else resolves on the fly via
`resolveLoadMode` using the catalog `loadKind` for the set's `exerciseID`. So a row is **never wrong,
only possibly not-yet-persisted**. The guarded one-time launch backfill (`LoadModeBackfill.run`, flag
`didBackfillLoadModeV9`, wired in `FitLogApp`) then persists `loadMode` for every nil row exactly once
(idempotent — only touches `loadMode == nil`, never overwrites a real `.stack`/`.band`).

### Write-path invariant (Build 3b)

The per-mode load-field consistency is enforced at the WRITE PATH (not as a SwiftData constraint) by
the pure normalizer `LoadMode.normalizedLoadFields(externalLoadKg:stackPosition:bandLabel:)`:
- kg-bearing modes (`external`/`bodyweight`/`added`/`assisted`): keep `externalLoadKg`; `stackPosition`
  + `bandLabel` nil.
- `.stack`: keep `stackPosition`; `externalLoadKg` + `bandLabel` nil.
- `.band`: keep `bandLabel`; `externalLoadKg` + `stackPosition` nil.

**Enforcement choice = NORMALIZE-and-log (not reject).** Any inconsistent field is dropped to nil and
logged `[FitLog] ⚠️`. WHY: an inconsistent field is a PROGRAMMER error, not user error — normalizing is
structurally safe (a persisted set can NEVER carry inconsistent load fields) and never surfaces a
user-facing failure; rejecting would need a throwing write path + error UI for a condition users can't
cause. `ActiveWorkoutView.logSet()` routes both branches through it (a no-op for today's kg sets — the
kg logger produces no stack/band; Build 3c's stack/band input will route through the same normalizer).

### Write path

Every production `WorkoutSet` creation sets `loadMode` via `resolveLoadMode` (then normalizes fields):
- `ActiveWorkoutView.logSet()` — both the create branch (new set) and the edit branch (recomputes for
  kg-based sets; never clobbers a `.stack`/`.band` set, which the kg logger cannot create/edit today).
- `BackupService.applyPayload` — restore (see Backup below).
- (DEBUG) `UITestSeed.addSets` sets it too; the remaining standalone DEBUG seed inserts rely on the
  read accessor (not persisted, correct-by-resolution).

### Backup

`SetBackup` carries `loadMode`/`stackPosition`/`bandLabel` (all optional + defaulted → additive). On
restore, an **absent** `loadMode` (any pre-v9 backup) is RESOLVED via `resolveLoadMode`, NOT defaulted —
a restored assisted set comes back as `.assisted`, never as external+negative-kg. A present `loadMode`
(v9 backup, incl. stack/band) is kept verbatim. Payload format stays `"4.0"`; the Build 0
`storeSchemaVersion` stamp (now 9) disambiguates provenance. See docs/features/settings-export.md.

## LOCKED decisions

- **`externalLoadKg` means KILOGRAMS AND NOTHING ELSE, permanently.** `stack`/`band` sets store `nil`
  there and carry their value in `stackPosition`/`bandLabel`. No sign or magnitude in `externalLoadKg`
  ever encodes stack/band.
- **`loadMode` is OPTIONAL, never non-optional-with-default.** A non-optional default would make an
  un-backfilled row indistinguishable from a genuinely-`external` one; `nil` = "not yet resolved" is
  detectable. See docs/decisions.md.
- **ONE `resolveLoadMode`, three call sites.** No duplicated sign→mode logic.
- **The `nil` `externalLoadKg` case resolves to `.external`** (reserved "no kilograms" sentinel; the
  neutral choice — does not fabricate a bodyweight/added/assisted meaning; falls out of kg math as nil).
- **Metrics per mode:**
  - **Volume** = kg-bearing sets only (`Σ movedLoad × reps`). `stack`/`band` contribute NOTHING.
    `sessionVolume` returns `excludedNonKgSetCount` so a mixed session never reports a silently
    incomplete total (UI wording is a later build).
  - **e1RM** — unchanged; kg-bearing loaded lifts only; NEVER for `stack`/`band`.
  - **PRs** — `stack` gets **heaviest** (ordered by `stackPosition`, WITHIN its own variation/exercise
    only, never across exercises) and **most reps**. `band` gets **most reps ONLY** — band labels have
    no inherent order, so there is NO meaningful "heaviest" (`heaviestMagnitude` returns nil for band).

## Edge cases & nuances

- `heaviestMagnitude(for:)` centralises the mode-aware heaviest value: stackPosition for `.stack`, nil
  for `.band`, `externalLoadKg` for kg modes. Never mix units — the per-`variationKey` scoping of every
  PR query guarantees one exercise, so a stackPosition is never compared to a kg.
- The read accessor's catalog fallback: an unknown `exerciseID` → `loadKind "external"` → `.external`.
- Editing a kg set's load recomputes its `loadMode` (e.g. a pull-up edited +25 → 0 becomes
  `added` → `bodyweight`); stack/band sets are left untouched by the kg logger.

## Open items

- **UI** for creating/editing `stack`/`band` sets (mode picker, stackPosition stepper, band-label
  field) — a later build. Today no production path creates stack/band; they exist in the model + backup
  + metrics only.
- **Catalog** entries with `loadKind` "stack"/"band" (the public library) — later builds.
- **Mixed-session volume WORDING** — the `excludedNonKgSetCount` signal exists; surfacing it in the UI
  ("+N machine/band sets not in total") is a later build.

## Changelog

- 2026-08-09 — Created (Phase 4 Build 1). Schema v9: `WorkoutSet.loadMode`/`stackPosition`/`bandLabel`;
  `LoadMode` + `resolveLoadMode` + read accessor; guarded v8→v9 backfill; `SetBackup` extended
  (restore-resolves); metrics per mode. Model-only (no UI/catalog). Proven against the real-device
  `store-v8.sqlite` fixture (resolves 67 external / 56 bodyweight / 12 added / 0 assisted); the
  assisted + nil branches are proven synthetically (the fixture has none).
