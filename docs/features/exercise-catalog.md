# Exercise catalog

The library of exercises the app offers: the six bundled exercises in a read-only JSON asset, the user's own custom
exercises in the store, the merged list the pickers show, and the rules that keep every variation key stable.

## Scope

**Owns:** the bundled catalog (`exercise-catalog.json`, `ExerciseDefinition`, `Dimension`, `catalogVersion`,
`defaultExerciseID`); the merged catalog (`ExerciseCatalog.all`, `exercise(id:)`); `VariationKeyGenerator` and who may
call it with what; custom exercises — the model, the `custom_<uuid>` ids, the dimension and loadKind freezes, delete vs
archive, the Settings "Exercises" screens; and unique custom-exercise names (`CustomExerciseNameRule`).

**Does not own** (each is a pointer, never restated here):
- loadType vs loadKind, `LoadKind`, `resolveLoadMode` and the custom-exercise load-type captions →
  `docs/features/load-model.md` (LM1; "Entering a load").
- The app-wide meaning of "the same name" (`NameRule`) → `docs/features/routines.md` RT13 (its amendment made it
  app-wide); this doc owns only which custom-exercise names count as taken.
- The logger's single representation of the current variation → `docs/features/logger.md`,
  "One representation of the current variation".
- Coach's catalog tools — `list_exercise_library`, `resolve_exercise` and the exercise matcher, and the custom-exercise
  writes with their unit conversion, ranges and freeze-first checks → `docs/features/agent-layer.md` (A28, A34–A39,
  "Read tools", "Exercise matching", "Write tools and the command layer").
- The routines screen's variation picker → `docs/features/routines.md`.
- Custom exercises in the backup → `docs/features/settings-export.md`.
- Bundled catalog, not SwiftData → CLAUDE.md architecture #1 (EC3 restates it).

## Locked decisions

No autonomous process may change these; escalate to the human. Numbered EC1, EC2…; a number is never reused. Each
rule's text is quoted exactly — wording, spacing and line layout — from the original doc
(`docs/archive/features/exercise-catalog-2026-10-12.md`); a lock's bold label replaces its own leading list marker, and
any list inside it is kept byte-exact.

**EC1**

**Fail LOUD in BOTH Debug and Release.** A decode failure is a BUILD defect, never bad user data, so
  `ExerciseCatalog.load()` `fatalError`s in every config (naming the file + error). An empty/partial
  catalog would silently brick the logger — worse than a crash — so there is **NO empty fallback**.

*formerly "LOCKED decisions" bullet 1 · decisions.md: 2026-08-09 — Phase 4 Build 2: bundled catalog → versioned JSON asset (no schema change)*

**EC2**

**Ordered dimensions (semantically load-bearing).** `dimensions` is an ORDERED array. Order drives
  the variation chip/sheet order and the recap subtitle; JSON arrays + `Codable` preserve it. Do NOT
  reorder a dimension list without intent.

*formerly "LOCKED decisions" bullet 2 · decisions.md: 2026-08-09 — Phase 4 Build 2: bundled catalog → versioned JSON asset (no schema change)*

**EC3**

**Architecture #1 UPHELD.** Bundled catalog is still NOT SwiftData, NOT in backup/migration; it is a
  bundled read-only asset. `WorkoutSet.exerciseID` (String) keys into it.

*formerly "LOCKED decisions" bullet 3 · decisions.md: 2026-08-09 — Phase 4 Build 2: bundled catalog → versioned JSON asset (no schema change); CLAUDE.md architecture #1 (amended 2026-10-05) states the same rule*

**EC4**

**`variationKey` shape must not change.** Every logged set matches on `variationKey`; a key-shape
  change would orphan all history. The generator is unchanged; the lossless-move + variationKey tests
  pin it (incl. the bare `dip` case).

*formerly "LOCKED decisions" bullet 4 · decisions.md: 2026-08-09 — Phase 4 Build 2: bundled catalog → versioned JSON asset (no schema change)*

**EC5**

**`VariationKeyGenerator` TRUSTS its caller — it validates nothing and default-fills nothing. ~~Callers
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

*formerly "LOCKED decisions" bullet 5 (amended 2026-09-30, with its original and its resolved open note kept inside) · decisions.md: 2026-09-30 — log_set validates variationKey: refuse when meaning changes, tidy when only formatting differs (Issue 1, step 1); 2026-10-01 — Every agent write path now refuses an incomplete variation: add_entry brought in line, validator shared, refusal messages reworded*

**EC6**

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

*formerly the section "Exercise names are unique (operator decision 2026-10-02)" · (Promoted to a lock 2026-10-12, operator-approved; operator decision 2026-10-02, never marked LOCKED before.) · decisions.md: 2026-10-02 — Exercise and routine names are unique under one shared rule; the B3 'duplicate custom-exercise names allowed' rule is REVERSED*

## Current behaviour

### The bundled catalog
`Resources/exercise-catalog.json` is `{ catalogVersion, exercises }`, at `catalogVersion` 1, with six exercises:

| id | sortOrder | dimensions (default first) | loadType · loadKind | rest |
| --- | --- | --- | --- | --- |
| `bench_press` | 1 | angle (Flat/Incline/Decline), equipment (Barbell/Dumbbell) | dumbbell-capable · external | 120 s |
| `squat` | 2 | bar_position (Low bar/High bar/Front) | barbell · external | 180 s |
| `deadlift` | 3 | bar_type (Standard/Trap bar) | barbell · external | 180 s |
| `overhead_press` | 4 | position (Standing/Seated), equipment (Barbell/Dumbbell) | dumbbell-capable · external | 120 s |
| `pull_up` | 5 | grip_width (Wide/Standard/Narrow), grip_direction (Overhand/Neutral/Underhand) — defaults Standard/Neutral | bodyweight · externalAdded | 120 s |
| `dip` | 6 | none (no chip, bare key `dip`) | bodyweight · externalAdded | 120 s |

Every exercise has `defaultIncrementKg` 2.5. `ExerciseDefinition` (`id`, `name`, `category`, `dimensions`,
`loadType`, `loadKind`, `defaultIncrementKg`, `defaultRestSeconds`, `sortOrder`, `aliases`) and `Dimension` (`key`,
`label`, `options`, `defaultValue`) are `Codable`; `Dimension` decodes with synthesized `Codable`, and
`ExerciseDefinition` with its own `init(from:)` only so that `aliases` is optional: an exercise with no `aliases` key
decodes with none (an empty list). Its initialiser takes `aliases` last, empty by default.

**Nicknames (`aliases`).** Each of the six carries the nicknames people say for it, in this order:

| id | aliases |
| --- | --- |
| `bench_press` | bench, benching |
| `overhead_press` | ohp, overhead, military press, shoulder press, strict press |
| `squat` | squats, back squat |
| `deadlift` | deads, dl |
| `pull_up` | pullups, chin-up, chin-ups, chins |
| `dip` | dips, parallel bar dips |

They are read only by Coach's exercise matcher (its nickname step, owned by `docs/features/agent-layer.md` "Exercise
matching"); nothing on screen shows them, and adding them left `catalogVersion` at 1. A custom exercise has no
nicknames — `ExerciseCatalog.definition(from:)` passes none, because giving it some would need a new column (a schema
change, out of scope).
`ExerciseCatalog` decodes the asset once (a `static let`) from `Bundle(for: CatalogBundleToken.self)` and calls
`fatalError` if it is missing or fails to decode (EC1). `catalogVersion` is exposed read-only and used nowhere else —
not stored on sets, not in backups, never branched on. It exists so a future library revision is identifiable. **Do NOT
treat it as dead code.** `defaultExerciseID` is the bundled exercise with the lowest
`sortOrder` (bench_press). An unknown `exerciseID` returns nil from `exercise(id:)`; callers fall back to the raw id
for a name and `"external"` for a loadKind.
Files: `Resources/exercise-catalog.json`, `Data/ExerciseCatalog.swift`, `Data/ExerciseDefinition.swift`.

### Adding a bundled exercise
Append an `ExerciseDefinition` to the JSON with a unique `id`, the next `sortOrder`, its ordered `dimensions` (EC2) and
the right `loadType`/`loadKind`; bump `catalogVersion` if the revision should be identifiable. No code change and no
migration — but `ExerciseCatalogTests.testCatalog_sixExercisesInSortOrder` pins six bundled exercises and must be
relaxed.

### Variation keys
`VariationKeyGenerator` builds `exerciseID|key=value|…`: attributes sorted by key, each value lowercased with spaces as
underscores, joined by `|`; a zero-dimension exercise is the bare id. It validates and fills nothing (EC5). Its callers:
the screens' pickers fill visible defaults (the routines `VariationPickerSheet`; the logger completes every seeded
variation through `LoggerVariationChoices.completed`); Coach's writes refuse an incomplete or invalid set through
`Agent/VariationKeyValidator` — a missing, unknown or repeated dimension, an invalid value, any choice on a
zero-dimension exercise, a key for another exercise — for `log_set` (a key string, re-checked at confirm) and
`add_entry` (chosen options, through `Agent/RoutineEntryKeyBuilder`).

Progress and the routine's variation picker take an exercise's default choices from ONE pure function,
`VariationDefaults.attributes(of:)`: each dimension's key with its default. An exercise can be stored with two variations
of one key — saved by an older build, or brought by a restored backup; then the FIRST one's default is taken, and neither
screen stops the app.
Files: `Repository/VariationKeyGenerator.swift`, `Utilities/VariationDefaults.swift`, `Agent/VariationKeyValidator.swift`,
`Agent/RoutineEntryKeyBuilder.swift`.

### The merged catalog and custom exercises
`CustomExercise` (`id` = `custom_<uuid>`, `name`, `dimensionsJSON`, `loadType`, `loadKind`, `defaultIncrementKg`,
`defaultRestSeconds`, `createdAt`, `archivedAt`) lives in the store. Bundled ids never start with `custom_`, so ids
cannot collide and nothing checks at run time. `ExerciseCatalog` reads custom rows live through a provider registered
at launch (`registerCustomProvider`; none in unit tests): `all` = the bundled exercises in file order (written in
`sortOrder`) followed by non-archived custom exercises sorted by name, ignoring case (each with `sortOrder` 10 000);
`exercise(id:)` resolves bundled and every custom exercise, archived included, so history keeps its names.
`loadKind` is REQUIRED on every custom exercise. `WorkoutRepository`: `referenceCount(forExerciseID:)`;
`setCustomExerciseDimensions` throws `.dimensionsFrozen` once any set references the exercise — `variationKey` is built
from dimensions, so a post-hoc change would orphan every logged set; `setCustomExerciseLoadKind` throws
`.loadKindFrozen` by the same rule — flipping a referenced exercise from `externalAdded` to `stack` would silently
reinterpret the load mode of every set already logged against it — and `.invalidLoadKind` outside the vocabulary; `deleteCustomExercise` throws `.hasReferences` when referenced; `archiveCustomExercise` /
`unarchiveCustomExercise`; `customExercises(includeArchived:)`.
Files: `Models/CustomExercise.swift`, `Data/ExerciseCatalog.swift`, `Repository/WorkoutRepository.swift`.

### The Exercises screens
Settings → the **Custom Exercises** row, right after Routines in the Workouts group (its value is the number of custom
exercises, archived ones included — "1", "3" — or "None") → `CustomExercisesView`, titled "Exercises": custom
exercises only, active first, each with its load type, variation
count and "Used in N sets" when referenced; archived ones in a collapsed "Archived (N)" section with an Unarchive swipe;
an empty state (`ContentUnavailableView`) and a + button. Swipes: Delete (with a confirmation) only with no references,
otherwise Archive. The editor (`CustomExerciseEditView`): Name (always editable; unique — see below); Load type in plain
words — "Barbell / plate weight", "Bodyweight, can add or assist", "Machine stack", "Band" — with the captions owned by
load-model.md; Variations, up to 2, each a label and options (the first option is the default; a label with no options
is refused with an alert; none is valid); Defaults — increment (2.5 kg, shown in the display unit) and rest (120 s,
30–600 s in 15 s steps). When the exercise is referenced, load type and variations show as read-only text with "Used in
N set(s). Load type and variations can't be changed." Every write shows the failure toast if it fails.

**Two variations with the same name are refused.** Save stores nothing and shows the alert "Rename a variation" — "Two
variations can't have the same name. Give each one its own name." — with everything typed kept. Two names are the same
when they match ignoring letter case, spaces and punctuation (the app-wide rule, routines.md RT13), or when both would be
stored under the same key, which covers two names with no letter or digit ("—" and "—"). A name without options is
refused first, with its own alert, "Add options". An exercise that has sets skips the same-name check: its variations
can't be changed, and it can still be renamed and have its defaults changed when its stored variations share a name. The
rule is `CustomExerciseInput.resolveDimensions` (`refusingSameNames`, on unless left out).
Files: `Views/CustomExercisesView.swift`, `Utilities/CustomExerciseInput.swift`, `Views/SettingsView.swift`.

### Unique custom-exercise names
The rule is EC6. `CustomExerciseNameRule` (over `NameRule`, routines.md RT13): a name is taken when it matches one of the six built-in
names or any other custom exercise, active or archived; a rename excludes the exercise's own id. The editor shows
"“Bench Press” is a built-in exercise." / "An exercise called “Row” already exists." / "An archived exercise is already
called “Row”." and disables Save. Unarchiving is refused when the name is now taken — a "Can't Unarchive" alert saying
"Rename that exercise first, then unarchive this one." (or, for a built-in name, "Rename this exercise first, then
unarchive it."). Coach's `create_custom_exercise`, `rename_custom_exercise` and `unarchive_custom_exercise` refuse at
propose with no card — returning `existingExerciseId`, `existingExerciseName`, `existingIsBuiltIn`,
`existingIsArchived` — and re-check at confirm. Enforced in the app, not the store; existing duplicates are not repaired;
restore, UI-test seeds and the repository do not check. Pre-rule data only: an archived exercise clashing with another
archived one or a built-in can be renamed only through Coach, and an exercise already sharing a name can't save any edit
on the screen until renamed.
Files: `Utilities/CustomExerciseNameRule.swift`, `Utilities/NameRule.swift`, `Views/CustomExercisesView.swift`.

### What Coach sees
`list_exercise_library` lists bundled and custom exercises — active and archived — with `isCustom`, `isArchived`,
`loadKind` and `setsLogged`; the matcher behind `resolve_exercise` matches archived exercises by name and flags them,
and matches a built-in exercise by one of its nicknames too (an exercise's own name always wins over a nickname).
Coach's gated custom-exercise writes (set dimensions, set loadKind, delete) are freeze-first: they read
`referenceCount` live at propose — never a remembered `setsLogged` — and again at confirm; archive and unarchive are
never reference-gated. **Two variations at most on Coach's path, as on the screen:** `create_custom_exercise` and
`set_custom_exercise_dimensions` refuse more than two dimensions (`CustomExerciseVariationLimit.maxDimensions`) with
"An exercise can have up to two variations." and no card; the screen's own limit is unchanged. **Two variations with the
same name are refused on Coach's path too,** by the same rule as on the screen: both tools give a rejected card, at
propose and at confirm. (Owned by `docs/features/agent-layer.md`, "Write tools and the command layer".)

## Rules for changing it

Each invariant and its guard. "NO GUARD" means nothing fails if it breaks.

- **The JSON decodes to exactly the former hardcoded six, and every variation key is unchanged, dip included** (EC4). →
  `ExerciseCatalogJSONTests` (`testDecodedCatalogEqualsLegacyHardcodedArray_exactly`, `testVariationKeysUnchanged_inclBareDip`).
- **The six carry exactly their nickname lists, in order; `catalogVersion` stays 1; a definition without the `aliases`
  key decodes with none.** → `ExerciseCatalogAliasTests` (P18); the legacy array in `ExerciseCatalogJSONTests` carries
  the same lists.
- **Six bundled exercises in sortOrder; dip has no dimensions; default keys match the generator** (EC2). →
  `ExerciseCatalogTests` (in `WorkoutRepositoryTests.swift`).
- **The key shape** (EC4). → `VariationKeyGeneratorTests` (`testKey_dip`, `testKey_pullUpMultiDimSortIndependent`,
  `testKey_squatHighBarSpaceNormalization`).
- **Agent writes refuse an incomplete or invalid set** (EC5). → `AgentLogSetVariationKeyTests`,
  `AgentRoutineEntryWritesB2Tests`; the logger's completion → `LoggerVariationChoicesTests`.
- **Fail loud on a bad asset** (EC1). → NO GUARD (a crash at launch is the guard).
- **Merged order; freezes; delete only at zero references; no `custom_` bundled id.** → `CustomExerciseTests`.
- **Unique names, one shared rule.** → `CustomExerciseNameRuleTests`, `NameRuleTests`,
  `AgentCustomExerciseUniqueNameTests`; UI `CustomExercisesScreenshotTests.testAddExercise_builtInName_showsInlineMessage_andDisablesSave`.
- **Two variations with the same name are refused, naming both rows; a name without options is refused first; with the
  check left out they resolve to two variations.** → `WrongNumbersVariationNamesTests`. **On the screen: the alert
  "Rename a variation", the typed text kept, nothing saved** → UI
  `WrongNumbersExerciseUITests.testSave_twoVariationsOfOneName_showsTheAlert_andSavesNothing` (saves
  `wrong-numbers-03`). That the screen leaves the check out for an exercise with sets → NO GUARD.
- **Default choices: the first of two variations of one key, and no trap, on Progress and in the routine's picker.** →
  `WrongNumbersVariationDefaultsTests` (of the picker, only that building it doesn't stop the app).
- **Coach's custom-exercise writes** → `AgentCustomExerciseWritesB3Tests`, `AgentCustomExerciseFrozenWritesB4Tests`,
  `AgentCustomExerciseDefaultsUnitTests`, `AgentLibraryToolsTests`, `AgentCustomExerciseVariationLimitTests` (the
  two-variation limit), `WrongNumbersCoachVariationNamesTests` (two variations with the same name) (owned by
  `docs/features/agent-layer.md`).
- **The Exercises screens** → `CustomExercisesScreenshotTests`.

## Known issues

- `ExerciseCatalog.all` never sorts the bundled exercises; it relies on the JSON being written in `sortOrder`. →
  roadmap: (cy)
- The custom-exercise screen's default increment of 2.5 kg shows as 5.5 lbs, which its whole-pound stepper cannot set. →
  roadmap: (bo)
- No bundled exercise declares `stack` or `band`; the library has six exercises. → roadmap: "Exercise-library expansion"
- A stale header comment in `Views/CustomExercisesView.swift` (~:8) says logging against stack/band is still to come. →
  roadmap: (cp), closed 2026-12-31, see `docs/archive/roadmap-closed.md`

## History

The original doc, verbatim and not authoritative: `docs/archive/features/exercise-catalog-2026-10-12.md` — including
the build-by-build sections and the changelog. The why behind every decision above is in `docs/decisions.md`. No
changelog and no build-by-build narrative here.

### Mapping table — old labels to new homes

| Old label or position | New home |
| --- | --- |
| "LOCKED decisions" bullets 1–5 (bullet 5 with its 2026-09-30 amendment, original and resolved open note, kept verbatim) | EC1–EC5 |
| "What it does", "Key files", "JSON asset format", "The 6 exercises", "How it works" | Current behaviour "The bundled catalog", "Variation keys" |
| "How it works" — "`loadType` vs `loadKind` (STANDING RULE — Build 3e audit)" | `docs/features/load-model.md` LM1 (one home) |
| "Adding an exercise to the library" | Current behaviour "Adding a bundled exercise" |
| "Edge cases & nuances" | Current behaviour "The bundled catalog" |
| "Custom exercises + merged catalog (v10, Build 3a)" | Current behaviour "The merged catalog and custom exercises"; backup → `docs/features/settings-export.md` |
| — its "DEFERRED (Build 3b) — stack/band declaration" | retired — fulfilled (custom exercises declare stack/band; the logger logs them) |
| "Custom-exercise CRUD UI (Build 3c)" | Current behaviour "The Exercises screens" |
| "per the LOCKED convention" (its error-surfacing bullet) | CLAUDE.md Conventions, "CRUD-failure surfacing (LOCKED)" |
| "Agent access" (read and write tools) | `docs/features/agent-layer.md` (A34–A39); Current behaviour "What Coach sees" |
| "Exercise NAMES are matchable (Phase 5.2 Build 7e — LOCKED #6)" | `docs/features/agent-layer.md` A28 (agent-layer's old #6) and "Exercise matching"; Current behaviour "What Coach sees" |
| "Exercise names are unique (operator decision 2026-10-02)" | EC6 (promoted to a lock 2026-10-12, operator-approved); Current behaviour "Unique custom-exercise names"; the shared meaning → `docs/features/routines.md` RT13 |
| "Open items" — Build 3d stack/band entry | retired — fulfilled (the logger enters stack and band loads) |
| "Open items" — library growth | Known issues ("Exercise-library expansion") |
| "Changelog" | History (the archive) |
