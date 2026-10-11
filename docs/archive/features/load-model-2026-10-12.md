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

## loadType vs loadKind (STANDING RULE — LOCKED, Build 3e)

Two catalog properties are easy to confuse and have caused four separate defects (see docs/decisions.md
Build 3e). The rule that prevents recurrence:

- **`loadType` answers EQUIPMENT questions ONLY** — `"barbell"` / `"dumbbell-capable"` / `"bodyweight"`.
  Its ONE legitimate consumer is splitting an external kg lift into total vs per-hand (dumbbell counts
  both hands for VOLUME; e1RM and the displayed load use the per-hand value — see docs/metrics.md).
- **`loadKind` answers HOW LOAD IS EXPRESSED** — `"external"` / `"externalAdded"` / `"stack"` / `"band"`.
  It is the source of truth for **every** load-semantics decision: which entry control to show, whether
  a lift is bodyweight-style (BW/+/−), whether e1RM/volume applies, and every metric/label branch.
- **Why the confusion hid so long:** for the bundled six, `loadType == "bodyweight"` ⟺
  `loadKind == "externalAdded"`, so a loadType-keyed check is a no-op there. It only diverges for custom
  **stack**/**band** exercises, whose derived `loadType` is `"bodyweight"` but which are NOT
  bodyweight-style. Any load-semantics check keyed off `loadType` mislabels those.
- **Enforcement is by convention + naming + tests**, deliberately not a new type (kept proportionate):
  a derived "is this bodyweight-style?" helper is named `isBodyweightLoadKind` (states its basis), the
  two catalog properties carry doc comments stating what each does and does NOT answer, and
  `LoadKindAuditTests` asserts the fixed decisions derive from loadKind (bundled = no-op; stack/band
  diverge). If you add a new load-semantics branch, key it off `loadKind`.
- **Residual loadType on stack/band (dead for decisions).** A stack or band custom exercise still
  carries a DERIVED `loadType` of `"bodyweight"` (`LoadKindOption` maps every non-external kind to it —
  this is exactly how the 3c observation surfaced a stack exercise as "bodyweight"). After the 3e sweep
  that value is DEAD for decision purposes: its sole remaining consumer is the barbell/dumbbell entry
  split, which only runs when `loadKind == "external"` — so a stack/band exercise's `loadType` is never
  read to decide anything. Recorded so a future reader does not mistake it for meaningful.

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

### Load FAMILY — `LoadMode.loadKindFamily` (added 2026-09-14)

A mode's **family** is the catalog `loadKind` it belongs to: `added`/`assisted`/`bodyweight` are ALL the ONE
**`externalAdded`** family (a bodyweight-plus lift's set is the same load TYPE whether the added weight is +N,
−N, or BW — one continuous signed scale, not a user-chosen type), `external` → `external`, `stack` → `stack`,
`band` → `band`. **Rule (LOCKED):** a `loadKg`-only edit STAYS WITHIN the set's family — the signed kg alone
picks the specific mode via `resolveLoadMode` (so +25 → 0 → −10 moves `.added`↔`.bodyweight`↔`.assisted`
without being a "load type" change). The ONLY genuine cross-TYPE change is a move BETWEEN families
(`external` ↔ `externalAdded` ↔ `stack` ↔ `band`). This is what the UI edit path does (re-derive the mode
from the exercise `loadKind` + the new signed kg) and, as of 2026-09-14, what the agent `edit_set` tool does
too — a Dip/Pull-up added-weight edit is same-family, never a cross-mode reject. See docs/features/agent-layer.md
("Write tools and the command layer", `edit_set`) and docs/decisions.md 2026-09-14.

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

### Logger entry (Build 3d) — entry style keys off loadKind

How the logger presents load ENTRY is decided by `LoadEntryStyle.resolve(loadKind:loadType:isDumbbellSelected:)`
(`Utilities/LoadMode.swift`), keyed off **loadKind** (how load is EXPRESSED), NOT loadType (equipment).
This FIXES the 3c data-loss path where a stack/band exercise fell into the bodyweight control and its
input was discarded on save. Mapping: `external` → total-weight field (or per-hand when a
dumbbell-capable exercise has Dumbbell selected — loadType's ONLY entry role); `externalAdded` → the
BW±  control; `stack` → an ordinal stepper; `band` → a free-text field.
- **Stack input:** an Int stepper, **minimum 1, NO upper cap** (machines vary; a per-exercise max would
  need schema). `externalLoadKg` stays nil — a position is an ORDINAL, never run through `UnitConversion`.
- **Band input:** a free-text field + quick-pick chips of labels previously used FOR THAT EXERCISE
  (`WorkoutRepository.distinctBandLabels(exerciseID:)`, most-recent-first, case-insensitive dedup). Case
  is NOT normalized on save (the user's exact spelling is kept); the chips make reuse the easy path so
  "Green"/"green" don't fragment. Label trimmed; empty/whitespace rejected (Log Set disabled).
- Both save through the EXISTING Build-3b normalizer (`LoadMode.normalizedLoadFields`): stack → only
  `stackPosition`; band → only `bandLabel`; kg → only `externalLoadKg`. No parallel write path.
- Carry-forward: the last `stackPosition`/`bandLabel` for the exercise+variation is seeded via
  `WorkoutRepository.lastWorkingSet` (the load-mode-agnostic sibling of `smartDefault`), exactly as kg
  sets carry weight.
- Custom-exercise load-type CAPTIONS (`Utilities/CustomExerciseInput.swift`) were reworded here — the 3c
  "(logging comes later)" placeholders for Machine stack / Band are stale now that entry exists; they read
  "A pin-selected weight stack — you log the pin position." and "A resistance band, identified by its
  colour or label."

### Set notation — all six modes (Build 3d)

`SetFormatting.notation` renders every mode (route ALL render sites through it — logger, Today, recap,
History, Progress): `70 × 5` (external) · `BW × 8` / `+25 × 5` / `−20 × 6` (bodyweight/added/assisted) ·
**`Stack 7 × 10`** (stack) · **`Green × 12`** (band — label verbatim).

### Excluded-volume note (Build 3d)

`sessionVolume.excludedNonKgSetCount` (added Build 1) SURFACES: wherever a volume total that omits stack/band
sets is shown, when the count is > 0 a plain-language note appears — `SetFormatting.excludedVolumeNote(_:)` →
"N sets not counted (stack/band)". Sites: `SessionRow` (Today "Earlier" + History list), the Today hero card,
History session-detail totals strip, the logger's totals strip and variation cards, the Analytics
noted-sessions list, and (2026-10-10, operator decision) the Progress screen's range total — its summary
strip's Volume cell, fed by `totalVolume(range:).excludedNonKgSetCount`, counted in the same pass as the figure.
So no total — session or range — reports a silently-incomplete figure.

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
    `sessionVolume` (and `totalVolume(range:)`) return `excludedNonKgSetCount`, and (Build 3d) a
    plain-language note ("N sets not counted (stack/band)", `SetFormatting.excludedVolumeNote`) is shown
    wherever a volume total that omits stack/band sets appears — every session total and the Progress
    range total — so no total reports a silently incomplete figure. (Amended 2026-10-10, operator-approved:
    every total, including Progress; original in docs/decisions.md.)
  - **e1RM** — unchanged; kg-bearing loaded lifts only; NEVER for `stack`/`band`.
  - **PRs** — `stack` gets **heaviest** (ordered by `stackPosition`, WITHIN its own variation/exercise
    only, never across exercises) and **most reps**. `band` gets **most reps ONLY** — band labels have
    no inherent order, so there is NO meaningful "heaviest" (`heaviestMagnitude` returns nil for band).

- **The `screenshots/load-model/` captures are HAND-MADE ARTIFACTS: their CONTENT is authoritative,
  their SHELL CHROME is not (LOCKED, 2026-08-21).** All six were captured by hand at Phase 4 Build 3d
  (commit `d51ae8c`, 2026-08-10) on an iPhone 17 Pro Max simulator, dark. What they document — the
  stack-position stepper, the band field with Log Set disabled on an empty label, logged `Stack 5 × 5`,
  logged `Green × 5` plus the carry-forward chip, the session total with "2 sets not counted
  (stack/band)", and the unchanged bundled-barbell control — is real, verified behaviour and remains the
  reference for it.
  - **Their surrounding chrome is STALE AND WILL STAY STALE.** `load-model-04d` shows the pre-Phase-5.2
    FOUR-slot tab bar (`Today · History · Progress · Analytics`), not today's five slots with **Stats**
    and **Coach**. Read the load-mode content; ignore the shell around it.
  - **They are not regenerable, twice over.** No `shot()` name in `FitLogUITests` mentions stack, band,
    or load — verified again 2026-08-21 — so `scripts/regen-screenshots.sh` deliberately ABORTS on a
    `load-model` selector rather than reporting them missing. And they are **1320×2868** (iPhone 17 Pro
    Max) while regen pins **1206×2622** (iPhone 17), so even a suite run today would not reproduce these
    files; it would replace them with differently-dimensioned ones.
  - **DO NOT DELETE THEM to resolve the staleness** — already considered and rejected
    (`docs/decisions.md` 2026-08-20): they document real stack/band behaviour that nothing else captures,
    and the gap is in the tooling, not the images.
  - **REOPEN CONDITION:** a load-model UI screenshot suite exists that emits these shots. Writing that
    suite is the real fix. It is a **phase-boundary task, NOT a 5.2 one** — 5.2 is the agent layer, and
    this folder covers the Phase 4 load model. Until then this is a decided, stable state, not an open
    question, and a reviewer noting the stale chrome is observing something already recorded here.

## Edge cases & nuances

- `heaviestMagnitude(for:)` centralises the mode-aware heaviest value: stackPosition for `.stack`, nil
  for `.band`, `externalLoadKg` for kg modes. Never mix units — the per-`variationKey` scoping of every
  PR query guarantees one exercise, so a stackPosition is never compared to a kg.
- The read accessor's catalog fallback: an unknown `exerciseID` → `loadKind "external"` → `.external`.
- Editing a set recomputes its `loadMode` + fields from the exercise's loadKind via the normalizer
  (Build 3d) — a stack set stays stack (position kept), a band set stays band, a kg set stays kg.
- Progress/Analytics for a stack/band exercise: e1RM / added-load / volume series are EMPTY (these
  carry no kg — `e1RM`/`movedLoadKg` return nil), so the chart renders its empty-state rather than
  corrupt data; PRs still show heaviest-by-`stackPosition` (stack) / most-reps (both).

## Open items

- **Catalog** entries with `loadKind` "stack"/"band" (the public library) — later builds. No BUNDLED
  exercise declares stack/band yet (`catalogVersion` 1); the paths are proven by tests + custom exercises.
- A dedicated stack/band Progress/Analytics view (e.g. position-over-time) — a future analytics build.
- **A load-model UI screenshot suite** — the reopen condition for the LOCKED capture decision above.
  Phase-boundary work, deliberately not 5.2. It is the ONLY thing that turns these six hand-made files
  into regenerable artifacts.

## Changelog

- 2026-08-10 — Build 3e: loadType/loadKind audit sweep. Enumerated every `loadType` read, classified
  each EQUIPMENT / LOAD-SEMANTICS / plumbing, and re-keyed the load-semantics sites onto `loadKind`:
  `movedLoadKg` bodyweight-add, `e1RM` applicability, `SetFormatting.loadLabel` BW/+/− choice,
  `ProgressUI.isBodyweight`→`isBodyweightLoadKind`, and the logger card's e1RM gate (→ `showsE1RM`,
  keyed on `loadKind == "external"`). No-op for the bundled six; correct for custom stack/band. Added
  the loadType-vs-loadKind STANDING RULE (above), property doc comments, and `LoadKindAuditTests`.
  Absorbed the ProgressUI + stale-comment follow-up chips. No schema/behavior change for bundled.
- 2026-08-09 — Build 3d: stack/band ENTRY in the logger (closes the 3c data-loss path). `LoadEntryStyle`
  keys off loadKind; stack stepper (min 1, no cap) + band free-text with quick-pick chips; notation
  extended (`Stack N × R` / `Label × R`); carry-forward via `lastWorkingSet`; the excluded-volume note
  surfaces at every session-total site. Also reworded the now-stale custom-exercise load-type captions.
  Tier-1 runtime e2e verified on-device-class simulator (dark): created a Machine-stack and a Band custom
  exercise, logged both alongside a barbell set, confirmed `Stack 5 × 5` / `Green × 5` persisted and the
  "2 sets not counted (stack/band)" note on the session total; stack/band cards show NO kg metrics row;
  barbell/bodyweight controls unchanged. Screenshots in `screenshots/load-model/`. No schema change.
- 2026-08-09 — Build 3b: stack/band load kinds reachable (loadKind vocabulary + resolveLoadMode branches
  + write-path normalizer). No schema change.
- 2026-08-09 — Created (Phase 4 Build 1). Schema v9: `WorkoutSet.loadMode`/`stackPosition`/`bandLabel`;
  `LoadMode` + `resolveLoadMode` + read accessor; guarded v8→v9 backfill; `SetBackup` extended
  (restore-resolves); metrics per mode. Model-only (no UI/catalog). Proven against the real-device
  `store-v8.sqlite` fixture (resolves 67 external / 56 bodyweight / 12 added / 0 assisted); the
  assisted + nil branches are proven synthetically (the fixture has none).
