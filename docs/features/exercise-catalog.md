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
loadType: String                // EQUIPMENT ONLY: "barbell" | "dumbbell-capable" | "bodyweight"
loadKind: String                // HOW LOAD IS EXPRESSED (FOUR): "external" | "externalAdded" (BW±) | "stack" | "band" — feeds resolveLoadMode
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
- **`loadType` vs `loadKind` (STANDING RULE — Build 3e audit).** `loadType` answers EQUIPMENT questions
  ONLY; its one legitimate consumer is the external-kg total-vs-per-hand (dumbbell) split. Every
  load-semantics, control-selection, labelling, or metric-applicability decision keys off `loadKind`.
  They coincide for the bundled six (loadType "bodyweight" ⟺ loadKind "externalAdded"), which is why
  confusing them stayed invisible until custom stack/band exercises existed. Full rationale + the site
  inventory live in docs/features/load-model.md (LM1, the rule's owner) and docs/decisions.md (Build 3e).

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
- **`VariationKeyGenerator` TRUSTS its caller — it validates nothing and default-fills nothing. ~~Callers
  MUST validate AND default-fill.~~ AMENDED 2026-09-30.**
  ORIGINAL (Phase 4 / 5.4 B2): callers that build a key from raw attributes MUST validate the supplied values
  against the catalog dimensions AND default-fill every unspecified dimension first, or the key gets a shape no
  logged set matches. Two safe callers existed: the UI (`VariationPickerSheet` — seeds every dimension at its
  `defaultValue` + constrains values via Pickers) and the AGENT (`Agent/RoutineEntryKeyBuilder`, Phase 5.4 B2 —
  re-validates each value against `dim.options` normalized, rejects unknown dimension keys, and default-fills
  before calling the generator). Any new caller that constructs a key from a partial/unvalidated dict had to do
  the same.
  **AMENDMENT (authorized by the operator, 2026-09-30 — log_set variationKey validation, Issue 1 step 1):**
  "Callers must pass a complete, valid set of choices. A screen that shows the choice to the user may fill
  defaults, because the user sees and can change them. An agent write path must refuse an incomplete or invalid
  set rather than fill it, because no one sees a silently-filled default." The rule's PURPOSE is unchanged — the
  generator only ever receives complete choices. **WHY amended:** the "validate AND default-fill" wording
  contradicted the operator's refuse-don't-fill decision for `log_set` (a pull-up's default "Standard · Neutral"
  is not what most people mean; filling it silently is the defect). Callers today: the UI pickers (fill — the user sees them; since 2026-10-01 the LOGGER also completes every SEEDED
  variation — resume seed, routine queue — with defaults via `LoggerVariationChoices.completed`, so what it shows is
  what it writes, never a partial key); `Agent/VariationKeyValidator` — the ONE agent-side rule set, for a key string (`log_set`) and
  for chosen options (`add_entry`, via `Agent/RoutineEntryKeyBuilder`, now a thin adapter): REFUSES a missing
  dimension, an unknown dimension, an invalid value, and any attribute on a zero-dimension exercise; tidies
  formatting only; never fills.
  ~~**OPEN (escalated 2026-09-30, not changed):** `add_entry` is also an agent write path, so under the amended
  wording its default-fill is non-compliant; whether it must refuse too (or is exempt because its confirm card
  names the filled variation) is an operator decision.~~ **RESOLVED 2026-09-30 (validator-consistency slice):**
  `add_entry` now REFUSES a missing dimension (and a dip's stray attribute) through the shared validator, on its
  existing rejected-card path; its tool description no longer says an omitted dimension takes its default. The
  routines SCREEN (`VariationPickerSheet`) still fills defaults — allowed, the user sees them. See
  `docs/decisions.md` 2026-09-30.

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

## Custom exercises + merged catalog (v10, Build 3a)

User-defined exercises (`CustomExercise` @Model, schema v10) are USER DATA and live in the store. This
SCOPES Architecture #1 (does not repeal it): the BUNDLED catalog stays a read-only JSON asset; only
user-created exercises are persisted. `ExerciseCatalog` merges the two into ONE list. **Build 3a is
model+persistence only — NO UI** (add/edit screens are Build 3b).

- **`custom_<uuid>` id scheme — collision-proof BY CONSTRUCTION.** Custom ids are ALWAYS
  `custom_<uuid>`; bundled ids stay bare (`bench_press`). A bundled id can never start with `custom_`
  (asserted by test), so collision is structurally impossible — there is deliberately NO runtime
  collision check (a check would imply collision is possible).
- **Merged catalog.** `ExerciseCatalog` reads custom rows via a registered provider closure
  (`registerCustomProvider`, wired at app launch to the shared store; nil in tests = bundled-only, so
  the catalog stays testable and the bundled path needs no context). Two accessors:
  - `all` (PICKABLE) = bundled by `sortOrder`, then NON-archived custom **alphabetical by name
    (case-insensitive)**. Every existing picker caller uses this unchanged. Custom get a shared high
    `sortOrder` so a caller's `sorted { sortOrder }` keeps them after bundled (Swift's stable sort
    preserves the alphabetical tail).
  - `exercise(id:)` = id lookup across bundled + ALL custom **including archived** — so a set logged
    against an archived custom exercise still resolves its name/loadKind.
  - Custom rows are fetched LIVE (not cached) — the table is tiny/empty in 3a; caching+invalidation is
    a 3b concern.
- **`loadKind` vocabulary (FOUR values, Build 3b).** `loadKind` on BOTH bundled `ExerciseDefinition`
  and `CustomExercise` accepts `external`, `externalAdded`, `stack`, `band` — one shared vocabulary,
  the `LoadKind` enum (`Utilities/LoadMode.swift`) is the source of truth (feeds `resolveLoadMode`; see
  docs/features/load-model.md). **No BUNDLED exercise declares `stack`/`band` yet** (`catalogVersion`
  still 1); custom exercises can via `repo.setCustomExerciseLoadKind` (Build 3b), but there is no UI to
  do so until Build 3c.
- **Dimension freeze + loadKind freeze (data-integrity rules).** A custom exercise's **name is ALWAYS
  editable**; its **dimensions are FROZEN once ANY `WorkoutSet` references its id**
  (`repo.setCustomExerciseDimensions` throws `.dimensionsFrozen(referenceCount:)`) — `variationKey` is
  built from dimensions, so a post-hoc change would orphan every logged set. **`loadKind` is FROZEN by
  the SAME rule** (`repo.setCustomExerciseLoadKind` throws `.loadKindFrozen(referenceCount:)`, and
  `.invalidLoadKind` for a value outside the vocabulary): flipping a referenced exercise from
  `externalAdded` → `stack` would silently REINTERPRET the load mode of every set already logged
  against it. Both reuse `repo.referenceCount(forExerciseID:)` (exposed for Build 3b/3c's UI).
- **Delete vs archive.** `repo.deleteCustomExercise` is allowed ONLY at zero references (flat single-row
  delete, no cascade — sets reference by id string); with references it throws `.hasReferences(count:)`.
  **Archive instead** (`archiveCustomExercise` sets `archivedAt`): removed from the pickable `all`, but
  history stays intact and **still renderable** — `exercise(id:)` resolves archived exercises by id, so
  History/Progress/Analytics show the real name, never a placeholder. `unarchiveCustomExercise` clears it.
- **loadKind is REQUIRED** on every custom exercise and feeds `resolveLoadMode` unchanged — a custom
  `externalAdded` exercise resolves `.bodyweight`/`.added`/`.assisted` by sign exactly like bundled ones
  (see docs/features/load-model.md).
- **DEFERRED (Build 3b) — stack/band declaration.** `stack`/`band` load modes exist on `WorkoutSet`
  (Build 1), but HOW a custom exercise declares itself stack- or band-loaded is a 3b UI-and-vocabulary
  decision; `CustomExercise` gets NO stack/band-specific fields in 3a. Noted, not guessed.
- **Backup:** `CustomExerciseBackup` DTO in the 4.0 payload (additive optional; payload format stays
  "4.0"); restore inserts custom exercises independently of the sets that reference them (string-id).
  See docs/features/settings-export.md.

## Custom-exercise CRUD UI (Build 3c)

Surfaces the 3a/3b substrate — NO schema/model change. Key file: `Views/CustomExercisesView.swift`
(list + add/edit); pure input logic in `Utilities/CustomExerciseInput.swift` (`CustomExerciseInput`,
`LoadKindOption`).

- **Settings entry.** An "Exercises" grouped card (`SettingsView.exercisesSection`, same
  `settingsCard` idiom as ROUTINES) placed RIGHT AFTER Routines — both manage user-built library
  content, above the account-level Apple Health / Data cards. Its subtitle mirrors the ROUTINES count
  convention ("N custom exercises", or an invitation when none). Row → pushes `CustomExercisesView`.
- **Management screen.** Lists CUSTOM exercises only (the bundled six never appear). Active exercises
  first; each row shows name + a plain-language subtitle (load-kind label · variation count · `Used in
  N sets` when referenced). Archived exercises live in a SEPARATE collapsed section at the bottom
  ("Archived (N)", tap to expand) with an **Unarchive** swipe — not interleaved. EMPTY STATE (the
  normal new-user case) is a friendly `ContentUnavailableView` ("the built-in library covers the
  common exercises; add your own if something's missing") + an Add button — never a bare empty list. Add
  affordance = a `+` toolbar button (ROUTINES idiom) opening the add sheet.
- **Add / edit screen** (`CustomExerciseEditView`). Fields: **Name** (required, trimmed, empty
  rejected, ALWAYS editable; UNIQUE since 2026-10-02 — a taken or built-in name shows an inline message and disables
  Save, see "Exercise names are unique"); **Load type** in PLAIN LANGUAGE (the user never sees a raw enum) —
  `Barbell / plate weight`→external, `Bodyweight, can add or assist`→externalAdded, `Machine stack`→
  stack, `Band`→band, each with a one-line explanation (mapping + derived `loadType` live in
  `LoadKindOption`); **Variations** — up to 2, each a label + a comma-or-newline options list (first
  option = default; label-without-options is rejected with an alert; zero dimensions is valid, mirrors
  dip); **Defaults** — weight increment (pre-filled **2.5 kg**) and rest timer (pre-filled **120 s**),
  both ignorable.
- **Frozen fields — SHOWN, not hidden.** When `referenceCount > 0` the load-type control and the
  variations editor render DISABLED (as read-only text) with the reason inline
  (`CustomExerciseInput.frozenReason` → "Used in N sets. Load type and variations can't be changed.").
  Name stays editable. The repo already throws `.loadKindFrozen`/`.dimensionsFrozen`; the UI makes them
  unreachable, and any thrown error surfaces via the `ErrorReporter` toast (USER-DATA class).
- **Delete vs archive (decided from `referenceCount` BEFORE rendering).** At 0 references → a
  destructive **Delete** swipe + confirm. At ≥1 → NO delete; an **Archive** swipe + confirm ("history
  is kept, hidden from the picker") instead. Un-archive from the archived section. A delete that would
  fail is never presented.
- **Error surfacing.** Every write (create/rename/set-dimensions/set-loadKind/set-defaults/archive/
  unarchive/delete) is USER-DATA → `ErrorReporter.shared.report(...)` on failure per the LOCKED
  convention; no new mechanism.
- **Picker behaviour (verified, no new code):** a new active custom exercise appears in the logger
  picker after the bundled six; archiving removes it while its logged history still renders its name
  via `exercise(id:)`.

## Agent access (Phase 5.2 Build 7b)

The agent can now READ the full exercise library via the `list_exercise_library` tool
(`AgentToolRegistry`) — bundled + custom, ever-logged + never, active + archived, each with
`isCustom`/`isArchived`/`loadKind`/`setsLogged`. It reads custom rows through
`WorkoutRepository.customExercises(includeArchived:)` and bundled through `ExerciseCatalog.bundled`
(no `registerCustomProvider` dependency). It exists to solve the ABSENCE problem: `list_exercises`
shows only exercises with logged sets, so a created-but-never-trained exercise was invisible and the
agent could not tell "does not exist" from "never logged". `loadKind` only (never `loadType` — the
STANDING RULE above). Owner doc for the tool: `docs/features/agent-layer.md` ("Read tools").

**Custom-exercise WRITES arrived in Phase 5.4 Family 4 B3** — `create_custom_exercise`, `rename_custom_exercise`,
and `set_custom_exercise_defaults`, each a confirmable agent write (these are the "free" edits, with NO
reference-count gate). `create_custom_exercise` validates entirely at propose via `Agent/CustomExerciseCreateValidator`,
which REUSES the UI's own validators: `LoadKind.isValid` for the loadKind, `CustomExerciseInput.resolveDimensions`
for the dimensions (the SAME label→key slug the UI uses, so agent-created dimension keys match the picker's), and
`CustomExerciseInput.trimmedName` for the name; it DERIVES `loadType` from `loadKind` via `LoadKindOption`
(external→barbell, else bodyweight) — the model never supplies `loadType` nor authors dimension keys/ids. The result
is byte-identical to a UI-created exercise (same `dimensionsJSON` + keys). loadKind is the raw enum value; ~~duplicate
names are allowed (the `custom_<uuid>` id is the collision-proof key)~~ **REVERSED 2026-10-02 (operator decision):
custom-exercise names are UNIQUE** — see "Exercise names are unique" below; the B3 sentence only recorded that the screen
never checked, and its reason (the id is collision-proof) is about ids, not names. rename/defaults target the exercise by id
(via `resolve_exercise`); a bundled id resolves to nil, so a built-in can't be renamed or re-defaulted. **Defaults
through Coach follow the screen (2026-10-06):** the increment is given in the user's display unit and stored in kg
through `UnitConversion.fromDisplay`, as the screen stores it; only the screen's stepper ranges are accepted (1–100 lb
whole, or 0.5–45 kg in 0.5s; rest 30–600 s in 15s); and `set_custom_exercise_defaults` changes only the field the user
names — the other keeps its stored value. Owner of the tool rules: `docs/features/agent-layer.md`.

**The FROZEN custom-exercise writes arrived in Phase 5.4 Family 4 B4** — `set_custom_exercise_dimensions`,
`set_custom_exercise_loadKind`, `delete_custom_exercise`, `archive_custom_exercise`, and `unarchive_custom_exercise`,
each a confirmable agent write. These carry the reference-count logic the "free" edits do not. **FREEZE-FIRST:** the
three GATED ops (set-dimensions, set-loadKind, delete) read `referenceCount` LIVE at propose (never a model-remembered
`setsLogged`) and decline a frozen/referenced op up front with a SPECIFIC count-carrying reason, re-reading
`referenceCount` at confirm as a backstop — so the repo's `dimensionsFrozen`/`loadKindFrozen`/`hasReferences` throws
never surface as the generic "Couldn't save" toast. `delete_custom_exercise` at ≥1 ref REFUSES and names archive as the
alternative (it never silently auto-archives — the card names a delete, so it deletes or does nothing); a real delete
happens only at 0 refs. `set_custom_exercise_loadKind` updates the DERIVED `loadType` alongside `loadKind` (one save,
via `LoadKindOption`) so `loadType` never goes stale. `archive_custom_exercise` / `unarchive_custom_exercise` are NOT
reference-count-gated — they always succeed (they only flip `archivedAt`), so an exercise WITH history can still be
archived (the way to "remove" a referenced exercise). All five target the exercise by id (via `resolve_exercise`); a
bundled id resolves to nil → gone. Owner doc: `docs/features/agent-layer.md` (A34–A39 and "Write tools and the command layer"; the 2026-09-19 changelog entries are in `docs/archive/features/agent-layer-2026-10-05.md`).

## Exercise NAMES are matchable (Phase 5.2 Build 7e — LOCKED #6)

Exercise names can now be resolved to ids by the agent (the operator DICTATES, so a spoken name arrives
mis-transcribed — "deep" for "dip"). The matcher is `Agent/ExerciseMatcher.swift` (Soundex + Levenshtein,
pure/deterministic); the `resolve_exercise` tool exposes it. Two things this pins for the catalog:

- **The candidate set is the FULL merged catalog INCLUDING archived.** The matcher is fed
  `ExerciseCatalog.bundled` + `WorkoutRepository.customExercises(includeArchived: true)`. **Archived
  exercises are matchable by name** (they were excluded from the pickable `all`, but their history still
  renders via `exercise(id:)`, so a name query for one must resolve) — and the result **flags
  `isArchived`** so the answer can say the exercise is archived. This REVERSES the 7e investigation's lean
  (which suggested excluding archived from name-matching); see `docs/decisions.md` 2026-08-27 (Build 7e).
- **Shared tokens across custom + bundled are real ambiguity, not a bug.** "press" is in Bench Press,
  Overhead Press AND a custom "Leg Press"; "pull" is in Pull-up AND a custom "Pull-up Assist Band". A bare
  such token resolves AMBIGUOUS (the matcher returns the candidates and the model asks); a correct FULL
  name ("leg press", "pull-up") resolves to itself via the exact-name gate. Owner doc: `docs/features/agent-layer.md`
  (A28 and "Exercise matching").

## Exercise names are unique (operator decision 2026-10-02)

**Custom-exercise names are UNIQUE, and the six built-in names are reserved.** This REVERSES the Family 4 B3 rule
("duplicate names are allowed") — the 2026-10-02 investigation found it was never a product choice: the screen simply
never checked, B3 wrote that down so Coach would match the screen, and its reason (the `custom_<uuid>` id is
collision-proof) concerns ids, not names. References are by id (`WorkoutSet` / `RoutineExercise` / `ExerciseNote`
`.exerciseID`), so a name rule cannot break stored data.

- **What "the same name" means — app-wide.** `Utilities/NameRule` (shared with routines, LOCKED #13 amended): the same
  ignoring letter case, spaces AND punctuation — "Pull-up" = "Pullup" = "pull up". The key is DERIVED from Coach's
  matcher (`ExerciseMatcher.joined` — its exact + joined layers), so uniqueness and Coach's name lookup cannot drift. A
  name with no letter or digit ("---") is no name and is refused. A name that merely CONTAINS another ("Pull-up Assist
  Band", "Leg Press") is a different exercise and is allowed.
- **What counts as taken** (`Utilities/CustomExerciseNameRule`, the one custom-exercise caller): any of the six
  BUILT-IN names (Bench Press, Squat, Deadlift, Overhead Press, Pull-up, Dip), and ANY other custom exercise, active
  **or archived** — an archived exercise's name still shows in history and is still found by Coach, so it still counts.
  A rename excludes the exercise's OWN id (the editor renames on every save, even with the name unchanged).
- **Unarchive** is refused when the exercise's name is now taken. The message names the holder and says what to
  rename first ("Rename that exercise first, then unarchive this one."; for a built-in name, "Rename this exercise
  first, then unarchive it."), so it is never a dead end. Only an archived exercise is checked.
- **Coach** (`create_custom_exercise` / `rename_custom_exercise` / `unarchive_custom_exercise`): a taken name is refused
  at PROPOSE with NO card, returning `existingExerciseId` / `existingExerciseName` / `existingIsBuiltIn` /
  `existingIsArchived` so Coach can use (or unarchive) the existing exercise; a CONFIRM-time re-check catches a name
  taken in between (a rejected card, no write). The three tool descriptions state the rule.
- **Screen.** `CustomExerciseEditView` re-evaluates `CustomExerciseNameRule.decision` as the user types: a taken or
  built-in name shows an inline footer message ("“Bench Press” is a built-in exercise." / "An exercise called “Row”
  already exists." / "An archived exercise is already called “Row”.") and disables Save. An unarchive swipe whose name is
  now taken shows a "Can't Unarchive" alert with the refusal (a user-actionable refusal, so an alert).
- **No schema change; not repaired; unguarded paths.** Enforced in the APP, never by `@Attribute(.unique)`. Existing
  duplicates (from an older build or a restore) are not repaired — either can still be renamed to a new name. Backup
  restore, the UI-test seed and direct repository calls do not check (as for routines).
- **Known edges (pre-rule data only).** An ARCHIVED exercise can't be edited on the screen (only unarchived), so an
  archived exercise whose name clashes with another ARCHIVED one, or with a built-in, can be renamed only through
  Coach. And an exercise already sharing its name with another exercise or a built-in (legacy) can't save ANY edit on the
  screen until it is renamed — the editor saves the name with every edit. New data can't reach either state.

## Open items

- **Build 3d — stack/band ENTRY in the logger.** A user can CREATE a stack/band exercise now, but the
  kg logger can't log a set against one yet (no stackPosition/bandLabel input). See docs/decisions.md
  for the observed logger behaviour when a stack exercise is selected.
- Library growth (more than six bundled exercises) — a later data-only task.

## Changelog

- 2026-10-02 — **Custom-exercise names are UNIQUE (operator decision), reversing B3's "duplicates allowed".** One
  app-wide meaning of "the same name" (`Utilities/NameRule`, derived from the exercise matcher: case, spaces and
  punctuation ignored; blank = no name), shared with routines. `Utilities/CustomExerciseNameRule`: taken = a built-in
  name or any other custom exercise, active or archived; rename excludes its own id; unarchive refused when the name is
  now taken ("rename that exercise first"). Coach refuses at propose (no card, holder returned) + confirm re-check;
  the editor shows an inline message and disables Save; the list's unarchive shows an alert. No schema change.
  `CustomExerciseInput.trimmedName` now also rejects a punctuation-only name. See "Exercise names are unique".

- 2026-10-01 — Callers list: the logger now COMPLETES a seeded variation (`LoggerVariationChoices.completed`) instead
  of passing the lenient parse's partial dictionary to the generator — a screen filling a visible default, allowed
  by the amended rule. See docs/features/logger.md "One representation of the current variation".
- 2026-09-30 — The amended rule's OPEN note on `add_entry` RESOLVED: `RoutineEntryKeyBuilder` now delegates to the
  shared `VariationKeyValidator` (new `validate(attributes:)` entry point), so `add_entry` refuses a missing
  dimension instead of default-filling it, and refuses a dip's stray attribute instead of ignoring it. The
  invalid-value refusal is reworded article-free ("Angle can't be “sideways” for Bench Press.") — a/an can't be
  chosen reliably for a custom label. The routines screen still fills defaults (allowed).
- 2026-09-30 — LOCKED rule "VariationKeyGenerator TRUSTS its caller" AMENDED in place (operator-authorized):
  callers must pass a complete, valid set of choices; a screen that shows the choice may fill defaults, an agent
  write path must refuse rather than fill. Original wording kept. New third caller `Agent/VariationKeyValidator`
  (`log_set`). `add_entry`'s default-fill escalated as an open question, not changed. See `docs/decisions.md` 2026-09-30.
- 2026-08-09 — Created (Phase 4 Build 2). Bundled catalog relocated from a hardcoded Swift array to
  `Resources/exercise-catalog.json` (`catalogVersion: 1`), lossless (proven by an Equatable equality
  test vs a preserved legacy array). Added `catalogVersion` (read-only) + `defaultExerciseID`; fold-ins:
  catalog-derived logger default + the `LoadMode`→`LoadEntryStyle` private-enum rename in ActiveWorkoutView.
  Detail moved here out of `docs/data-model.md` (which now carries a pointer).
