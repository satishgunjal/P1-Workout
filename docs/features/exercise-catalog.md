# Exercise catalog (bundled JSON asset)

The read-only library of exercise definitions. Read before touching the catalog, `ExerciseDefinition`,
the JSON asset, `catalogVersion`, or how exercises/dimensions/loadKind feed the logger and
`resolveLoadMode`. Owner doc as of Phase 4 Build 2 (the catalog moved out of `docs/data-model.md`).

## What it does

Defines the exercises the logger offers, their variation dimensions, and their load semantics. Since
Build 2 the catalog is a **versioned JSON asset bundled in the app** (`Resources/exercise-catalog.json`),
not a hardcoded Swift array — so growing the library is a DATA edit with no code change and no
migration. **Architecture #1 UPHELD:** the catalog is still NOT SwiftData and is NOT in
backup/migration; it moved from Swift source to a bundled read-only asset.

## Key files

- `Resources/exercise-catalog.json` — the asset: `{ catalogVersion: Int, exercises: [ExerciseDefinition] }`.
- `Data/ExerciseCatalog.swift` — the loader (`ExerciseCatalog`): decodes once + caches, `all`,
  `catalogVersion`, `exercise(id:)`, `defaultExerciseID`, fail-loud policy, `CatalogBundleToken`.
- `Data/ExerciseDefinition.swift` — `ExerciseDefinition` + `Dimension` (both `Codable`, `Equatable`).
- `Repository/VariationKeyGenerator.swift` — builds `variationKey` from exerciseID + attributes.

## JSON asset format

```json
{
  "catalogVersion": 1,
  "exercises": [
    { "id": "bench_press", "name": "Bench Press", "category": "upper_push",
      "dimensions": [ { "key": "angle", "label": "Angle", "options": ["Flat","Incline","Decline"], "defaultValue": "Flat" }, … ],
      "loadType": "dumbbell-capable", "loadKind": "external",
      "defaultIncrementKg": 2.5, "defaultRestSeconds": 120, "sortOrder": 1 }
  ]
}
```

`ExerciseDefinition` fields (JSON keys are identical — no `CodingKeys` mapping was needed; synthesized
`Codable` decodes it directly, this asset being its first real decode):
```
id, name, category
dimensions: [Dimension]         // ORDERED (see invariant); [] = zero-dimension (no chip)
loadType: String                // "barbell" | "dumbbell-capable" | "bodyweight"
loadKind: String                // "external" (total resistance) | "externalAdded" (BW±) — feeds resolveLoadMode
defaultIncrementKg: Double
defaultRestSeconds: Int
sortOrder: Int
Dimension { key, label, options: [String], defaultValue }
```

### The 6 exercises (dimension lists)
```
bench_press   : [angle (Flat/Incline/Decline), equipment (Barbell/Dumbbell)]
squat         : [bar_position (Low bar/High bar/Front)]
deadlift      : [bar_type (Standard/Trap bar)]
overhead_press: [position (Standing/Seated), equipment (Barbell/Dumbbell)]
pull_up       : [grip_width (Wide/Standard/Narrow), grip_direction (Overhand/Neutral/Underhand)]
dip           : []                                  // no dimensions → no chip, no variation sheet
```

## How it works

- **Decode once, cached.** `ExerciseCatalog.decoded` is a `static let` (lazy, thread-safe) that reads
  the JSON via `Bundle(for: CatalogBundleToken.self)` (the FitLog module's bundle — the app bundle at
  runtime and the hosted-test app bundle under `xcodebuild test`; more robust than `Bundle.main`). The
  JSON is never re-decoded per call.
- **`catalogVersion`** is exposed read-only. Build 2 only READS/exposes it — it is NOT stored on any
  set, NOT written into the backup payload, and NOT used for branching. It exists so a future library
  revision is identifiable. **Do NOT treat it as dead code.**
- **`defaultExerciseID`** = the first exercise by `sortOrder` (catalog-derived logger default; replaced
  ActiveWorkoutView's hardcoded `"bench_press"` literals in Build 2). With the current six, sortOrder 1
  is bench_press, so the default is unchanged.
- **`loadKind`** feeds `resolveLoadMode` (see docs/features/load-model.md) — it must survive the move
  intact; the lossless-move test guarantees it.

## LOCKED decisions

- **Fail LOUD in BOTH Debug and Release.** A decode failure is a BUILD defect, never bad user data, so
  `ExerciseCatalog.load()` `fatalError`s in every config (naming the file + error). An empty/partial
  catalog would silently brick the logger — worse than a crash — so there is **NO empty fallback**.
- **Ordered dimensions (semantically load-bearing).** `dimensions` is an ORDERED array. Order drives
  the variation chip/sheet order and the recap subtitle; JSON arrays + `Codable` preserve it. Do NOT
  reorder a dimension list without intent.
- **Architecture #1 UPHELD.** Bundled catalog is still NOT SwiftData, NOT in backup/migration; it is a
  bundled read-only asset. `WorkoutSet.exerciseID` (String) keys into it.
- **`variationKey` shape must not change.** Every logged set matches on `variationKey`; a key-shape
  change would orphan all history. The generator is unchanged; the lossless-move + variationKey tests
  pin it (incl. the bare `dip` case).

## Adding an exercise to the library

Edit `exercise-catalog.json`: append an `ExerciseDefinition` object with a unique `id`, the next
`sortOrder`, its `dimensions` (ordered), and correct `loadType`/`loadKind`. Bump `catalogVersion` if
you want the revision identifiable. No code change, no migration. (The Build-2 `all.count == 6` /
`sortOrder [1…6]` count pin in `ExerciseCatalogTests` will need relaxing — slated for Build 3, when
custom exercises make a fixed count meaningless.)

## Edge cases & nuances

- Zero-dimension exercise (dip): no variation chip, no sheet; `variationKey` is the bare id (`dip`).
- Unknown `exerciseID` (a set referencing an exercise not in the catalog): `exercise(id:)` returns nil;
  callers fall back (name → the raw id; loadKind → `"external"`).

## Open items

- **Build 3 — custom exercises + merged catalog.** A user-defined exercise store merged with this
  bundled catalog (bundled + custom). This doc will own the merge rules. The count pin relaxes then.
- Library growth (more than six bundled exercises) — a later data-only task.

## Changelog

- 2026-08-09 — Created (Phase 4 Build 2). Bundled catalog relocated from a hardcoded Swift array to
  `Resources/exercise-catalog.json` (`catalogVersion: 1`), lossless (proven by an Equatable equality
  test vs a preserved legacy array). Added `catalogVersion` (read-only) + `defaultExerciseID`; fold-ins:
  catalog-derived logger default + the `LoadMode`→`LoadEntryStyle` private-enum rename in ActiveWorkoutView.
  Detail moved here out of `docs/data-model.md` (which now carries a pointer).
