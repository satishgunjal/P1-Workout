# Load model

How a logged set's load is represented: an explicit load mode on every set (six modes), how it is resolved, how
stack and band loads are entered and shown, and which metrics each mode feeds.

## Scope

**Owns:** `WorkoutSet.loadMode`, `stackPosition` and `bandLabel`; the `LoadMode` and `LoadKind` vocabularies,
`resolveLoadMode`, the load family and `resolvedLoadMode`; the v9 load-mode backfill; the repair of sets stored without a
load (`BodyweightLoadRepair`); the write-path normalizer; the loadType-vs-loadKind rule; load ENTRY styles
(`LoadEntryStyle`); set notation for all six modes (`SetFormatting.notation`); the excluded-volume note and where it shows; volume, e1RM and PR applicability per mode;
the backup's load fields; and the hand-made `screenshots/load-model/` captures.

**Does not own** (each is a pointer, never restated here):
- The logger's controls and layout → `docs/features/logger.md` (it follows `LoadEntryStyle` and this doc's
  notation).
- The volume and e1RM formulas, PR kinds, the dumbbell ×2, and volume/e1RM/PR applicability PER LOAD MODE →
  `docs/metrics.md` ("Metrics per load mode (LOCKED, v9)" — the one home since 2026-10-12; LM7 points there).
- The catalog's `loadKind` and `loadType` fields and custom exercises → `docs/features/exercise-catalog.md` (the
  custom-exercise load-type captions for stack and band are described here, under "Entering a load").
- The backup format → `docs/features/settings-export.md` (this doc owns only the load fields in `SetBackup`).
- Coach's `log_set` and `edit_set` → `docs/features/agent-layer.md` (they follow LM2 and the normalizer).
- Schema versions → `docs/data-model.md`.

## Locked decisions

No autonomous process may change these; escalate to the human. Numbered LM1, LM2…; a number is never reused. Each
rule's text is quoted exactly — wording, spacing and line layout — from the original doc
(`docs/archive/features/load-model-2026-10-12.md`); an amended rule shows its new wording with the original quoted
beneath it.

**LM1**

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

*formerly "loadType vs loadKind (STANDING RULE — LOCKED, Build 3e)" · decisions.md: 2026-08-10 — Phase 4 Build 3e: loadType / loadKind audit sweep (no schema change, no behavior change for bundled)*

**LM2**

**Rule (LOCKED):** a `loadKg`-only edit STAYS WITHIN the set's family — the signed kg alone
picks the specific mode via `resolveLoadMode` (so +25 → 0 → −10 moves `.added`↔`.bodyweight`↔`.assisted`
without being a "load type" change). The ONLY genuine cross-TYPE change is a move BETWEEN families
(`external` ↔ `externalAdded` ↔ `stack` ↔ `band`).

*formerly "Load FAMILY — Rule (LOCKED)" (2026-09-14) · decisions.md: 2026-09-14 — Bug fix: agent wrongly rejected editing a bodyweight-added set's added weight*

**LM3**

**`externalLoadKg` means KILOGRAMS AND NOTHING ELSE, permanently.** `stack`/`band` sets store `nil`
  there and carry their value in `stackPosition`/`bandLabel`. No sign or magnitude in `externalLoadKg`
  ever encodes stack/band.

*formerly "LOCKED decisions" bullet 1 · decisions.md: 2026-08-09 — Phase 4 Build 1: explicit load mode (schema v9)*

**LM4**

**`loadMode` is OPTIONAL, never non-optional-with-default.** A non-optional default would make an
  un-backfilled row indistinguishable from a genuinely-`external` one; `nil` = "not yet resolved" is
  detectable. See docs/decisions.md.

*formerly "LOCKED decisions" bullet 2 · decisions.md: 2026-08-09 — Phase 4 Build 1: explicit load mode (schema v9)*

**LM5** *(Amended 2026-10-12, operator-approved; original kept below.)*

**ONE `resolveLoadMode`, used by every caller.** No duplicated sign→mode logic. (Its current callers are listed in Current behaviour "Resolving a mode".)

Original, verbatim:

> **ONE `resolveLoadMode`, three call sites.** No duplicated sign→mode logic.

*formerly "LOCKED decisions" bullet 3 · decisions.md: 2026-08-09 — Phase 4 Build 1: explicit load mode (schema v9)*

**LM6** *(Amended 2027-01-02, operator-approved; original kept below.)*

**The `nil` `externalLoadKg` case resolves to `.external`** (reserved "no kilograms" sentinel; the
  neutral choice — does not fabricate a bodyweight/added/assisted meaning; falls out of kg math as nil).
  **A set of a bodyweight-added exercise is never STORED with a `nil` load:** Coach's left-out load is stored
  as 0 (`bodyweight`), and a repair at app start and after every restore rewrites such a stored set to 0
  (`bodyweight`).

Original, verbatim:

> **The `nil` `externalLoadKg` case resolves to `.external`** (reserved "no kilograms" sentinel; the
>   neutral choice — does not fabricate a bodyweight/added/assisted meaning; falls out of kg math as nil).

*formerly "LOCKED decisions" bullet 4 · decisions.md: 2026-08-09 — Phase 4 Build 1: explicit load mode (schema v9) · amended 2027-01-02 by operator decision (wording approved): a set of a bodyweight-added exercise is never stored without a load — decisions.md: 2027-01-02 — Wrong numbers: every figure is shown as it is stored, and worked out one way*

**LM7** *(Amended 2026-10-12, operator-approved; original kept below.)*

**Metrics per mode:** owned by `docs/metrics.md` "Metrics per load mode (LOCKED, v9)" — the one home for volume, e1RM and PR applicability per load mode (operator decision, 2026-10-12). Nothing is restated here.

Original, verbatim:

> **Metrics per mode:**
>   - **Volume** = kg-bearing sets only (`Σ movedLoad × reps`). `stack`/`band` contribute NOTHING.
>     `sessionVolume` (and `totalVolume(range:)`) return `excludedNonKgSetCount`, and (Build 3d) a
>     plain-language note ("N sets not counted (stack/band)", `SetFormatting.excludedVolumeNote`) is shown
>     wherever a volume total that omits stack/band sets appears — every session total and the Progress
>     range total — so no total reports a silently incomplete figure. (Amended 2026-10-10, operator-approved:
>     every total, including Progress; original in docs/decisions.md.)
>   - **e1RM** — unchanged; kg-bearing loaded lifts only; NEVER for `stack`/`band`.
>   - **PRs** — `stack` gets **heaviest** (ordered by `stackPosition`, WITHIN its own variation/exercise
>     only, never across exercises) and **most reps**. `band` gets **most reps ONLY** — band labels have
>     no inherent order, so there is NO meaningful "heaviest" (`heaviestMagnitude` returns nil for band).

*formerly "LOCKED decisions" bullet 5, "Metrics per mode" (its Volume clause amended 2026-10-10) · decisions.md: 2026-08-09 — Phase 4 Build 1: explicit load mode (schema v9); 2026-08-09 — Phase 4 Build 3d: stack & band entry in the logger (no schema change); 2026-10-10 — Every total that leaves out stack and band sets says so — including Progress — and every set count reads '1 set' · one home moved to docs/metrics.md, 2026-10-12, operator decision*

**LM8**

**The `screenshots/load-model/` captures are HAND-MADE ARTIFACTS: their CONTENT is authoritative,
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

*formerly "LOCKED decisions" bullet 6, the `screenshots/load-model/` captures (LOCKED, 2026-08-21) · decisions.md: 2026-08-20 — Harness pass: gate corrections (inert invariant, selectable regen, reviewer independence); 2026-08-21 — Phase 5.2 Build 4: cost and quota, the client half (calendar month, Settings, unenforceable by design)*

## Current behaviour

### The six modes
| Mode | Meaning | Magnitude lives in |
| --- | --- | --- |
| `external` | kg that is the total resistance | `externalLoadKg` |
| `bodyweight` | a bodyweight-plus lift at bodyweight | `externalLoadKg == 0` |
| `added` | bodyweight-plus with extra kg | `externalLoadKg > 0` |
| `assisted` | bodyweight-plus with kg of assistance | `externalLoadKg < 0` |
| `stack` | pin-loaded machine — an ordinal | `stackPosition` (not kg) |
| `band` | resistance band — a label | `bandLabel` (not kg, not ordered) |

The first four are kg-bearing (`isKgBearing`). `loadKindFamily` maps `added`, `assisted` and `bodyweight` to
`externalAdded`, the others to themselves (LM2). `LoadKind` has four values — `external`, `externalAdded`, `stack`,
`band` — and is ONE vocabulary, used by both bundled exercises (`ExerciseDefinition`) and custom ones
(`CustomExercise`).
Files: `Utilities/LoadMode.swift`, `Models/WorkoutSet.swift`.

### Resolving a mode
`resolveLoadMode(loadKind:externalLoadKg:)`: `stack` → `.stack` and `band` → `.band`, ignoring kg; `external` →
`.external`; `externalAdded` → `.bodyweight` at 0, `.added` above, `.assisted` below, `.external` for nil (LM6);
anything else → `.external`. For the kg kinds it never returns `.stack` or `.band`, so no kg data can be
reinterpreted. `WorkoutSet.resolvedLoadMode` returns the stored `loadMode`, else resolves from the catalog's
`loadKind` (unknown exercise → `external`). Production callers: the logger's create (`logSet`) and edit
(`LoggerEditLoad.storedLoad`, unless a kg set's weight is untouched), History's
Edit Set sheet (`FinishedWorkoutEditDraft`: a set's missing `loadMode` at open, and a changed load at Update), Coach's
`log_set` and `edit_set` (at confirm, and `edit_set`'s check at propose), the backfill, backup restore and the read
accessor — plus `UITestSeed`. See Known issues for LM5.
Files: `Utilities/LoadMode.swift`, `Views/ActiveWorkoutView.swift`, `Views/ActiveWorkoutEditLoad.swift`,
`Utilities/FinishedWorkoutEditDraft.swift`, `Agent/ConfirmedAgentWrite.swift`, `Agent/WriteToolExecutor.swift`,
`Utilities/LoadModeBackfill.swift`, `Repository/BackupService.swift`.

### The backfill
`LoadModeBackfill.run` persists `loadMode` for every set where it is nil, once — `FitLogApp.runLoadModeBackfillIfNeeded()`,
gated on `didBackfillLoadMode_v9` (Swift name `didBackfillLoadModeV9`), set only on success. A row is never wrong
before then, because the accessor resolves on the fly.
Files: `Utilities/LoadModeBackfill.swift`, `FitLogApp.swift`.

### The repair of sets stored without a load
`BodyweightLoadRepair.run` rewrites every set, of finished workouts and of the one in progress alike, whose exercise has
the load kind `externalAdded` and that holds no load: `externalLoadKg` nil, `loadMode` nil or one of the four kg-bearing
words, `stackPosition` and `bandLabel` both nil. Such a set gets `externalLoadKg` 0 and `loadMode` "bodyweight" (LM6);
none of its other fields and nothing of its workout changes. Left alone: a set of any other load kind (a barbell set
without a load keeps nil), a "stack" or "band" set, a set with an unknown mode word, and a set whose exercise is not
found.

The load kind is read from the bundled catalog and then from the `CustomExercise` rows of the SAME context, archived ones
included — not through `ExerciseCatalog.exercise(id:)`, whose provider reads another context. It writes straight on the
context with one save, only when something changed, not through `WriteCommandExecutor`: no time stamp moves and no alert
is rescheduled. It returns how many sets it changed; run again it changes none.

It runs at two times:
- **Once, at the app's start** — `FitLogApp.runBodyweightLoadRepairIfNeeded()`, directly after the load-mode backfill →
  `BodyweightLoadRepair.runOnce`, gated on `didRepairBodyweightLoads_v1` (Swift name `didRepairBodyweightLoadsV1`), set
  only on success, so a failed repair is tried again at the next start.
- **After each of the four restore actions of Settings** — `SettingsBackupActions` (`docs/features/settings-export.md`
  "The Settings screen") → `BodyweightLoadRepair.runAfterRestore`, which neither reads nor sets the key.

A failure at either time is logged only (`[FitLog] ⚠️`); the user sees nothing, and a restore still counts as succeeded.
Files: `Utilities/BodyweightLoadRepair.swift`, `FitLogApp.swift`, `Utilities/SettingsBackupActions.swift`,
`Utilities/UserDefaultsKeys.swift`.

### The write path
Every user-facing set creation stores a resolved `loadMode` and runs `LoadMode.normalizedLoadFields`: kg modes keep
only `externalLoadKg`, stack only `stackPosition`, band only `bandLabel`; any other field is dropped to nil and logged
`[FitLog] ⚠️` (normalize, not reject). Callers: the logger's create (`logSet`) and edit (`LoggerEditLoad.storedLoad`),
History's Edit Set sheet (`FinishedWorkoutEditDraft.storedFields`), Coach's `log_set` and `edit_set`.
`WriteCommandExecutor` stores what it is given. Editing a set re-derives its mode from the exercise's `loadKind` and
the new value, so a stack set stays stack and a band set stays band. The logger's Update and History's Edit Set sheet
store an untouched kg load back exactly as it was, kilograms and mode, and re-derive only a changed one
(`docs/features/logger.md` "Editing and deleting a set"; `docs/features/history.md` "Editing a finished workout"). Most
`UITestSeed` inserts leave `loadMode` nil and rely on the accessor.
Files: `Utilities/LoadMode.swift`, `Views/ActiveWorkoutView.swift`, `Views/ActiveWorkoutEditLoad.swift`,
`Utilities/FinishedWorkoutEditDraft.swift`, `Agent/ConfirmedAgentWrite.swift`.

### Entering a load
`LoadEntryStyle.resolve(loadKind:loadType:isDumbbellSelected:)`: `external` → a total-weight field (per hand when a
dumbbell-capable exercise has Dumbbell selected — loadType's only entry role, LM1); `externalAdded` → the BW± control;
`stack` → a stepper (minimum 1, no upper cap; never converted); `band` → a text field with quick-pick chips of that
exercise's earlier labels (`WorkoutRepository.distinctBandLabels`, newest first, deduplicated ignoring case; the
typed spelling is kept). Log Set, Update and the Add Set sheet's Add stay disabled until a band label is entered (empty
or spaces only is none), and one line of text directly under the button, or under the row it stands in, says why:
- "Enter a band label to log this set" — the logger's Log Set;
- "Enter a band label to update this set" — Update, in the logger's edit card and in History's Edit Set sheet;
- "Enter a band label to add this set" — Add, in History's Add Set sheet.

The line shows only while the button is disabled for that reason; a typed label or a tapped quick-pick chip takes it away
at once, and then it takes no room. While it shows, the button's VoiceOver hint is the same text; otherwise the button has
no hint. The three texts live in `LoadEntryText.bandLabelReason`; the line (`BandLabelReasonLine`) and the hint
(`bandLabelReasonHint`) are shared by both screens. The line decides nothing: `ActiveWorkoutView.canLog` and
`FinishedWorkoutEditDraft.canSave` disable the buttons. The set the inputs pre-fill
(`inputSeedSet`: last time's matching set, else `lastWorkingSet` — owned by `docs/features/logger.md` "Load entry")
seeds the stack position or band label, like kg loads. The logger's edit card and History's Edit Set sheet take the style
of the set being edited through `FinishedWorkoutEditDraft.entryStyle`, Dumbbell read from the set's `variationKey`
(`equipment=dumbbell`), never its attributes or the logger's picker; the sheet's BW± control is an inline BW / Added /
Assisted choice with a positive magnitude, the sign from the mode (`docs/features/history.md` "Editing a finished
workout"). On the custom
exercise screen, the load-type captions read "A pin-selected weight stack — you log the pin position." (stack) and "A
resistance band, identified by its colour or label." (band) — `Utilities/CustomExerciseInput.swift`.
Files: `Utilities/LoadMode.swift`, `Utilities/LoadEntryText.swift`, `Views/ActiveWorkoutView.swift`,
`Views/ActiveWorkoutBandReason.swift`, `Views/ActiveWorkoutBandQuickPicks.swift` (the logger's chips),
`Utilities/FinishedWorkoutEditDraft.swift`, `Views/SessionDetailSetSheet.swift`, `Repository/WorkoutRepository.swift`,
`Utilities/CustomExerciseInput.swift`.

### Notation
`SetFormatting.notation` renders every set: `70 × 5`; `BW × 8`, `+25 × 5`, `−20 × 6` (U+2212); `Stack 7 × 10`;
`Green × 12` (the label as typed). Every set display routes through it. Progress's Added-load readout (the pull-up
and dip deep view) reads the same load label with its unit — `BW`, `+30 lbs`, `−20 lbs` — through
`SetFormatting.loadLabel` and `unitized` (`ProgressUI.readoutText`); its delta chip is signed with the real minus
(`ProgressUI.deltaText`). The chart's axis ticks are plain numbers in the display unit.
Files: `Utilities/SetFormatting.swift`, `Views/ProgressChartView.swift`.

### Metrics per mode
The rules are owned by `docs/metrics.md` (LM7). In code: `movedLoadKg` returns nil for stack and band, so volume excludes them; `sessionVolume`, `totalVolume(range:)` and the
logger's per-exercise `excludedWorkingSetCount` report the excluded count. In `sessionVolume` and `totalVolume(range:)`
alike, a stack or band working set is counted in `excludedNonKgSetCount` alone and never sets `usedRepsOnlyFallback`,
which is true only when a kg-bearing set could not be weighed (a bodyweight set whose workout stored no body weight).
e1RM applies only to the `external`
loadKind (never stack, band or bodyweight-plus). `heaviestMagnitude` is `stackPosition` for stack, nil for band and
`externalLoadKg` otherwise; PRs are scoped per `variationKey`, and most-reps applies to every mode.
Files: `Repository/WorkoutRepository.swift`.

### The excluded-volume note
`SetFormatting.excludedVolumeNote` → "1 set not counted (stack/band)" / "N sets not counted (stack/band)", shown
under every volume total that omits stack or band sets: `SessionRow`, Today's "Last Workout" card, History's
session-detail strip, the logger's totals strip and each variation card, the Analytics note list, and Progress's
summary strip. Coach's training summary carries the count too (`excludedSetCount`), and the note when it is above 0.
**A stack- or band-only workout's volume reads "—"**, not "0 lbs", on every session surface — `SessionRow`, Today's
"Last Workout" line, History's session-detail strip and the Analytics note list — matching the logger's variation
cards and Progress's range total (`ProgressUI.volumeCellText`, `docs/features/progress.md`):
`SetFormatting.sessionVolumeText` shows "—" when nothing contributed kg — the volume is 0, and some set was stack or
band, or used the reps-only fallback (AN27, the logger's rule). Display only — the volume and `usedRepsOnlyFallback`
are unchanged (docs/metrics.md), and any volume above 0 reads as its weight.
The logger's totals strip shows no "—": with no volume to show — no working sets, or a kg total of 0 with some
working set unweighable — its line ends after the set count ("Lat Pulldown · 1 working set"), and the
excluded-volume note still shows beneath it (`ActiveWorkoutTotalsLine`; LG10 in docs/features/logger.md).
Files: `Utilities/SetFormatting.swift`, `Views/SessionRow.swift`, `Views/TodayView.swift`, `Views/HistoryView.swift`,
`Views/ActiveWorkoutView.swift`, `Views/ActiveWorkoutTotalsLine.swift`, `Views/AnalyticsView.swift`,
`Views/ProgressChartView.swift`.

### Stack and band on Progress and Analytics
Progress lists only `external` and `externalAdded` exercises, so a stack or band exercise has no Progress row and no
deep view; it appears there only in the summary strip's excluded-volume note. Analytics has no per-exercise load
series. Stack and band sets stay fully visible in History and the logger.
Files: `Views/ProgressChartView.swift`.

### Backup
`SetBackup` carries `loadMode`, `stackPosition` and `bandLabel` (optional, defaulted). On restore an absent
`loadMode` is resolved with `resolveLoadMode`, never defaulted; a present one is kept, and so is a nil load, as the file
holds them. The four restore actions of Settings then run the repair ("The repair of sets stored without a load").
Files: `Repository/BackupService.swift`, `Utilities/SettingsBackupActions.swift`.

### The hand-made screenshots
`screenshots/load-model/` holds six PNGs (1320×2868, dark) and a README; `scripts/regen-screenshots.sh` aborts on a
`load-model` selector because no UI suite produces them (LM8). `load-model-02b` still shows the band field with Log Set
disabled on an empty label, but it predates the line under the button ("Entering a load"). The line is in
`screenshots/trust-fixes/`, from `TrustFixesBandReasonUITests`: `trust-fixes-04-logger-band-reason-dark.png` (Log Set),
`trust-fixes-05-history-edit-set-band-reason-dark.png` (Update) and
`trust-fixes-06-history-add-set-band-reason-dark.png` (Add).

## Rules for changing it

Each invariant and its guard. "NO GUARD" means nothing fails if it breaks.

- **`resolveLoadMode`'s mapping, the accessor's fallback and the normalizer per mode** (LM3, LM6). → `LoadModeTests`.
- **The v8→v9 migration keeps every set and the backfill resolves every mode** (LM4). → `LoadModeMigrationTests` (run
  by `schema-guard-clear.sh`).
- **The repair rewrites the sets of bodyweight exercises stored without a load and nothing else; at the start once, by
  its key, set only on success; after each of the four restore actions, before the report, and never after a failed
  one** (LM6). → `WrongNumbersLoadRepairTests`. That `FitLogApp` calls it at the start, after the load-mode backfill → NO
  GUARD (the order of the start-up jobs is in no test).
- **Load-semantics decisions key off `loadKind`** (LM1). → `LoadKindAuditTests`.
- **Entry style, notation, band-label dedup, carry-forward** → `StackBandEntryTests`.
- **The line under a button disabled for a missing band label**: its three texts, each whole and for its own action;
  nothing for a band set with a label or for any other style; for History's draft, a text exactly when `canSave` is
  false → `BandLabelReasonTests`. On screen, with `-uitestSeedBand` (`Utilities/UITestSeedBand.swift`): the line under
  the gray button with that button's own text, gone once a label is there → UI `TrustFixesBandReasonUITests`:
  `testLogger_logSetSaysWhy_untilALabelIsThere` (a typed label and a quick-pick chip),
  `testLoggerEditCard_updateSaysWhy_untilALabelIsTyped`, `testHistoryEditSet_updateSaysWhy_untilALabelIsTyped` and
  `testHistoryAddSet_addSaysWhy_untilALabelIsTyped`. That the button's VoiceOver hint equals the line → NO GUARD (read in
  review; XCUITest cannot read a hint).
- **Stack and band are excluded from volume; band has no heaviest; stack heaviest by position; backup round-trips
  without acquiring kg** (LM3, LM7). → `StackBandLoadKindTests`, `LoadModeMetricsTests`, `BackupLoadModeTests`.
- **The excluded count and its singular/plural note** (LM7). → `ExcludedWorkingSetCountTests`.
- **A same-family kg edit is allowed; a cross-family edit is refused** (LM2). → Coach's `edit_set` tests (owned by
  `docs/features/agent-layer.md`).
- **One `resolveLoadMode`, no duplicated sign→mode logic** (LM5). → NO GUARD (convention).
- **The hand-made screenshots are not deleted or regenerated** (LM8). → `regen-screenshots.sh` aborts on
  `load-model`; ui-reviewer applies the LM8 exception.

## Known issues

- Coach's `log_set` on a custom stack or band exercise stores the set with no pin position or band label — nothing
  refuses it. → roadmap: (ct)
- A dedicated stack/band progress view (for example position over time) does not exist; Progress excludes those
  exercises. → roadmap: (cu)
- No bundled exercise declares `stack` or `band` yet (`catalogVersion` 1); the paths are proven by tests and custom
  exercises. → roadmap: "Exercise-library expansion"
- The screenshots in `screenshots/load-model/` are hand-made and partly stale (LM8); `load-model-03c` / `03d` lack the
  excluded-volume line. → roadmap: (v)
- The load-model pictures themselves still have no UI suite, though the test seeds now log such sets:
  `-uitestSeedLastTime` stack sets, `-uitestSeedBand` band sets. → roadmap: (v)

## History

The original doc, verbatim and not authoritative: `docs/archive/features/load-model-2026-10-12.md` — including its
build-by-build narrative and changelog. The why behind every decision above is in `docs/decisions.md`. No changelog
and no build-by-build narrative here.

### Mapping table — old labels to new homes

| Old label or position | New home |
| --- | --- |
| "loadType vs loadKind (STANDING RULE — LOCKED, Build 3e)" — its introduction and five bullets | LM1 |
| "Load FAMILY" — "Rule (LOCKED)" | LM2; the family mapping → Current behaviour "The six modes" |
| "LOCKED decisions" bullets 1–4 | LM3, LM4, LM5, LM6 |
| "LOCKED decisions" bullet 5, "Metrics per mode" (Volume amended 2026-10-10) | LM7 — now a pointer: the rules' one home is `docs/metrics.md` "Metrics per load mode (LOCKED, v9)" (2026-10-12, operator-approved; every part was already stated there; LM7's original kept below it) |
| "LOCKED decisions" bullet 6, the `screenshots/load-model/` captures (LOCKED, 2026-08-21) | LM8 |
| `resolveLoadMode`'s "INVARIANT (revised Build 3b)" | Current behaviour "Resolving a mode" |
| "Write-path invariant" (normalize-and-log) | Current behaviour "The write path" |
| "Logger entry", "Set notation", "Excluded-volume note", "Write path", "Backup", "Read accessor & backfill" | Current behaviour (following the code) |
| "Key files" (incl. "`fitLogStoreSchemaVersion = 9`") | Current behaviour; the schema version is 12 now (`docs/data-model.md`) |
| "Edge cases & nuances" — `heaviestMagnitude`, unknown exercise, editing | Current behaviour |
| "Edge cases & nuances" — Progress/Analytics for a stack/band exercise ((bm)) | Current behaviour "Stack and band on Progress and Analytics", following the code (Progress excludes them) |
| "Open items" — catalog stack/band entries | Known issues ("Exercise-library expansion") |
| "Open items" — a dedicated stack/band Progress view | Known issues (cu) |
| "Open items" — a load-model UI screenshot suite | LM8's reopen condition; Known issues (v), (z) |
| "Changelog" | History (the archive) |
