# Routines

Reusable workout TEMPLATES (schema v8, Phase 2b). Read before touching `Routine`/
`RoutineExercise`, the routine repository methods, or `RoutinesView`.

**Build status:** **Build 1 (data + management) + Build 2 (start-from-routine) both shipped.**
Build 1 = models, v8 migration, repository, CRUD screen. Build 2 = starting a workout that walks a
routine's exercises in order (the one logger seam). No targets, no days, no backup change.

## What it does

A routine is a named, ordered list of exercise + variation entries the user saves to reuse.
From **Settings → Routines** (a pushed screen, no tab) you can:
- Create a routine (name), rename it, delete it (with confirmation), and reorder routines.
- Open a routine and manage its entries: add an exercise (pick exercise → pick variation),
  remove an entry, and reorder entries.
- An **empty routine (zero entries) is valid** and shows an "add your first exercise" state.

**Start-from-routine (Build 2):** the Today FAB becomes a **menu** when at least one startable
routine exists ("Empty Workout" + one entry per routine); with no startable routines it stays the
plain "+" start button (non-routine users see no change). Choosing a routine starts a workout seeded
with that routine's exercises in order. Inside the logger, a subtle **"Next in routine: <exercise · variation>"**
cue lets you jump to the next queued exercise — it shows the resolved variation (via the canonical
`VariationFormatting.entryLabel`, e.g. "Pull-up · Wide · Overhand"; dip → bare "Dip") so entries that
share an exercise but differ by variation are distinguishable. The queue seeds ORDER only — you can
still pick any exercise, add exercises not in the routine, and skip queued ones freely.

## Key files

- `Models/Routine.swift` — `@Model` (v8): `id`, `name`, `createdAt`, `sortOrder`.
- `Models/RoutineExercise.swift` — `@Model` (v8): `id`, `routineID`, `orderIndex`, `exerciseID`,
  `variationKey`. Associated to its routine by `routineID` (ID-based, like `WorkoutSet.sessionID`).
- `Data/FitLogSchema.swift` — both added to `fitLogModels`; v8 stamp.
- `Repository/WorkoutRepository.swift` — the routine methods (see below).
- `Utilities/VariationFormatting.swift` — display helpers (recovers labels from a stored
  `variationKey`, mirroring the app's `Flat · Barbell` subtitle convention).
- `Views/RoutinesView.swift` — `RoutinesView` (list), `RoutineDetailView` (entries),
  `VariationPickerSheet` (per-dimension picker reusing the catalog + `VariationKeyGenerator`), and
  `RoutineQueueEntry` (the transient start-order value type, Build 2).
- `Views/SettingsView.swift` — the "Routines" card → pushed `RoutinesView`.
- `Views/TodayView.swift` (Build 2) — the start-from-routine FAB menu + `startFromRoutine` (builds the
  transient queue) + `startSession(routineQueue:)` + passes the queue into the `fullScreenCover`.
- `Views/ActiveWorkoutView.swift` (Build 2) — the `routineQueue` init param, the `.onAppear` seed
  (gated on `allSessionSets.isEmpty`), `selectQueueEntry` (seeds via the `selectExercise` choke point),
  and the "Next in routine" cue. NO change to the dismissal/audio-teardown machinery.
- `FitLogTests/RoutineMigrationTests.swift` + `Fixtures/store-v7.sqlite` — v8 migration-sim.
- `FitLogTests/RoutineRepositoryTests.swift`, `VariationFormattingTests.swift` — unit tests.
- `.claude/hooks/schema-guard-clear.sh` — now runs v5+v6+v7+**v8** migration tests.

## Repository methods (`WorkoutRepository`)

Routine-level: `allRoutines()` (ordered by `sortOrder`), `createRoutine(name:)` (appended at next
`sortOrder`), `renameRoutine(_:to:)`, `reorderRoutines(_:)` (reassign `sortOrder` by position),
`deleteRoutine(_:)`. Entry-level: `entries(for:)` (ordered by `orderIndex`), `addEntry(to:exerciseID:variationKey:)`
(appended at next `orderIndex`), `removeEntry(_:)`, `reorderEntries(_:)` (reassign `orderIndex` by position).

## LOCKED decisions

1. **Schema v8 = two NEW `@Model`s** (`Routine`, `RoutineExercise`), added by lightweight
   migration — the v5 `BodyweightEntry` model-add pattern, NOT a field-add on an existing model.
   No plan, no backfill; a pre-v8 store gains two empty tables. Proven by `RoutineMigrationTests`
   against the committed `store-v7.sqlite`.
2. **ID-based association, NO cascade.** `RoutineExercise.routineID` links to its `Routine`
   (matching `WorkoutSet.sessionID`) — NOT a SwiftData relationship. Cleanup is explicit.
3. **`deleteRoutine` explicit cleanup.** Loop-delete the routine's `RoutineExercise` rows FIRST,
   then the `Routine` row (mirrors `deleteSession`/`deleteVariation`). It touches NOTHING in
   workout history — routines are templates, never logged sets.
4. **Entries = resolved variation.** Each entry stores the canonical `variationKey`
   (built via `VariationKeyGenerator`; a zero-dimension exercise like dip → bare `dip`, no
   variation step). **Duplicate entries** (same exercise+variation) are allowed.
5. **Empty routines are valid** — no ≥1-entry validation, anywhere.
6. **Templates, not history.** A routine holds no sets and is never part of the workout log,
   metrics, PRs, or session/variation queries.
7. **Routines are OUT of the JSON backup (Build 1).** See Backup below.
8. **Nav = pushed from Settings, no tab.** `RoutinesView` is a `NavigationLink` on the Settings
   "Routines" card, onto Settings' existing NavigationStack. No new tab; the 4-tab shell is untouched.
9. **Start-from-routine = TRANSIENT queue through the `selectExercise` choke point (Build 2, LOCKED).**
   `ActiveWorkoutView` takes a `routineQueue: [RoutineQueueEntry]` (default empty). `TodayView`
   builds it from a routine's ordered entries and passes it via the `fullScreenCover`; it is
   **NEVER persisted on `WorkoutSession`** (sets already carry `exerciseID`/`variationKey`; the queue
   is nav intent only — no kill-recovery of queue progress). Seeded ONCE in `.onAppear`, gated on
   `allSessionSets.isEmpty` (a resume after logging falls back to the normal `lastExerciseID` seed —
   never re-jumps to the routine's first exercise). Seeding + the "Next in routine" advance both go
   through the EXISTING `selectExercise(_:clearRest:)` choke point, so the audio-stop-on-variation-change
   hook and every other logger behavior fire unchanged. A dip entry seeds as bare `dip` (no variation).
10. **Guide, not lock (LOCKED).** The queue seeds ORDER and never restricts: the exercise/variation
    picker still jumps anywhere, off-routine exercises can be added, and queued ones can be skipped.
    The "Next in routine" cue is a single manual affordance — **NO progression, NO auto-advance on set
    count, NO targets.** The cue's label reuses the canonical `VariationFormatting.entryLabel`
    (exercise name + resolved variation, middle-dot separated; dip → bare name) — same formatter path
    the logger/recap/History use, so it never hand-rolls a variation string.
11. **Warm-ups = order the entry; NO warm-up/working flag on routine entries (LOCKED).** A
    `RoutineExercise` has no `setKind`/warm-up flag — warm-up lives at the SET level via `WorkoutSet.setKind`.
    Putting a warm-up variant earlier in the routine order is how you sequence it. A per-entry warm-up
    flag is a deferred future targets-layer item, not modeled now.
12. **The LOCKED dismissal + audio-teardown machinery is UNTOUCHED (LOCKED).** Build 2 adds NO
    status-based dismissal and reuses `startSession()`/`activeSessions`; the finish-sheet black-screen
    machinery (`onEnded` → `workoutEnded` → `TodayView.activeSessions.isEmpty` reset) and the voice
    stop-on-leave hooks are unchanged. A queue-driven `selectExercise` stops logger audio via the
    existing `currentVariationKey`-change hook — no new audio coupling.
13. **Routine names are UNIQUE (LOCKED — operator decision, 2026-10-01). Matching AMENDED 2026-10-02.** No two routines may share a name, whether
    created or renamed through Coach or on the routines screen. **WHY:** on device Coach created "Push Day" twice —
    confirmed writes are not visible to Coach on later turns, so it lost track that the routine existed; the app knows
    the name is taken, so it must not depend on Coach remembering. **ONE shared check, `Utilities/RoutineNameRule`**
    (`key` / `conflict` / `decision`), called by the agent's create/rename handlers (propose), the agent's confirm-time
    re-check, AND the screen's create/rename sheets — no second copy of the rule. ~~**Matching:** leading/trailing
    whitespace trimmed, internal runs of whitespace collapsed to one space, compared case-insensitively ("Push Day" =
    "push day" = "  Push   Day ").~~ *(ORIGINAL matching, 2026-10-01 — superseded by the amendment below.)* A routine renamed to its OWN name in a different letter case is allowed (the check
    excludes the routine being renamed, by id). **Enforced in the APP, not the store** — no `@Attribute(.unique)`
    (a schema change needing a migration, which could fail on duplicates already stored). **Existing duplicates are
    NOT repaired:** with two routines already sharing a name, either can still be renamed to a NEW name, but not to
    the other's name. Paths that bypass both callers — backup restore, UI-test seeds, the repository itself — do not
    check (the repository stays a plain write).
    **AMENDMENT (authorized by the operator, 2026-10-02):** custom-exercise names became unique too, and the operator
    decided the whole app has ONE meaning of "the same name": **the same ignoring letter case, spaces AND punctuation**
    — so "Push Day" = "Push-Day" = "PushDay" = "push day" (punctuation used to make a different routine name). The rule
    now lives in the shared `Utilities/NameRule` (derived from Coach's exercise matcher, `ExerciseMatcher.joined`, so it
    matches how Coach looks names up); `RoutineNameRule` is a thin routine adapter over it (Routine values in, routine
    wording out — the messages are unchanged). Two consequences: a routine name with no letter or digit ("---") is now
    NO name and is refused (Save disabled; Coach's "A routine needs a name."); and a routine may now be renamed to its
    own name in another spelling ("Push Day" → "Push-Day"), since its own id is excluded. Everything else in this rule
    — where it is enforced, no schema change, existing duplicates not repaired, the unguarded paths — is unchanged.

## Backup (documentation — no `BackupService` change)

Routines are deliberately **OUT of the JSON backup** — the same call already made for
`BodyweightEntry` and voice audio. WHY: the backup's scope is the finished workout LOG
(`status == "finished"` sessions + their sets/notes); a routine is a template, not history.
Routines-in-backup pairs naturally with the OPEN **Phase 3 Google-Drive backup / format design
gate** (where the whole payload format is reconsidered), so it is deferred there rather than
bolted onto the local-JSON `schemaVersion "3.0"` now. `BackupService` code is untouched.

**Backup scope is a Phase 3 gate (clarification, no code change).** What belongs in a backup —
routines AND app settings are both currently OUT — is decided at the Phase 3 backup/format gate,
not piecemeal here. Reinforced deferral; no `BackupService` change in Build 2.

## Edge cases & nuances

- **Create / rename on the screen use a SHEET, not an alert (2026-10-01).** `Views/RoutineNameSheet.swift` (Form +
  "Name" section header + footer + Cancel/confirm toolbar, the `CustomExerciseEditView` layout) re-evaluates `RoutineNameRule.decision` as the
  user types: a taken name shows the inline footer "A routine called “Push Day” already exists." and disables
  Create/Save, so the user learns BEFORE tapping. A sheet replaced the two `.alert` text fields because an alert's
  message and button state do not reliably update while its field is being edited. The empty-name rule is unchanged
  (Save disabled, no message) — except that since 2026-10-02 a name with no letter or digit ("---") also counts as empty. Rename opens pre-filled with the routine's current name.
- **Reorder + `@Query`:** the views capture the ordered `@Query` array, apply `.move`, and call
  `reorderRoutines`/`reorderEntries` (which reassign `sortOrder`/`orderIndex` by position); the
  `@Query` re-fetches after save.
- **`addEntry` uses max(`orderIndex`)+1**, so it never collides after a middle removal (gaps are fine).
- **Variation display:** `RoutineExercise` stores only `variationKey`; `VariationFormatting` parses it
  back to display-cased attributes via the catalog (inverse of `VariationKeyGenerator`) for the
  `Flat · Barbell` subtitle. A zero-dimension exercise → empty subtitle.
- **Fixture capture (v8):** `store-v7.sqlite` was captured while the schema was still v7 (before the
  two models were added to `fitLogModels`), via a throwaway capture test, then committed pristine;
  the migration test copies it to temp before opening.

## Open items

- **Device sign-off (gate cannot prove):** Build 1 CRUD + v8 migration verified on device
  (2026-08-02). Build 2 start-from-routine items (seeds order, guide-not-lock, dip bare,
  empty/no-routines affordance, no finish/discard regression) tracked in `docs/device-signoff.md`
  (Phase 2b).
- **Not modeled (deliberate):** targets/sets-per-exercise, per-entry warm-up/working flag (warm-up
  = order the entry + set-level `setKind`; a per-entry flag is a future targets-layer item),
  scheduled days, supersets, progression/auto-advance.
- **Backup scope** (routines + settings OUT) is decided at the Phase 3 backup/format gate.

## Error surfacing
- All 8 `RoutinesView` CRUD sites (create / rename / delete / reorder-routines / add-entry ×2 /
  remove-entry / reorder-entries) now surface a save failure via the app-wide passive toast
  (`ErrorReporter.shared.report("Couldn't save — please try again")` in the `catch`, keeping the
  `[FitLog] ⚠️` technical log). This is the PROOF site for the app-wide CRUD-failure convention (Build 1);
  the mechanism + alert-vs-toast split are documented in `docs/features/settings-export.md`
  ("Error surfacing"). No repository signature change — the repo methods already throw.

## Agent access (read: Phase 5.2 Build 7b · write: Phase 5.4 Family 4 B1)

The agent can READ routines via the `list_routines` tool (`AgentToolRegistry`) — each routine with
its ordered entries, each entry carrying its own `id` plus the canonical `VariationFormatting.entryLabel`
label (the id lets the agent target an entry for `remove_entry` / `reorder_entries`). `list_routines` itself
is read-only and honours the locks here: **LOCKED #6** (a routine is a template → the tool returns no volume,
counts, PRs, or any performance figure) and **LOCKED #9** (the start-queue is transient → nothing records
which routine a past session came from, so the tool exposes no session→routine link and the agent must not
infer one). Owner doc for the tool: `docs/features/agent-layer.md` ("Read tools").

**Routine WRITES arrived in Phase 5.4 Family 4 B1** — `create_routine`, `rename_routine`, `delete_routine`,
and `reorder_routines`, each a confirmable agent write (the agent proposes; the user taps Confirm before
anything persists). They honour the same routine locks: **LOCKED #3** (delete loop-deletes the routine's
entries then the routine, touching NO workout history) and **LOCKED #6** (a routine is a template — writes
never create logged sets or any performance data). `reorder_routines` takes the full new order and requires
an EXACT permutation of the current routine ids (missing / extra / duplicate → rejected, never a partial
order). These four tools touch NO exercise or variation. **Unique names (LOCKED #13, 2026-10-01):** `create_routine` refuses a
taken name and `rename_routine` refuses ANOTHER routine's name — at PROPOSE back to the model with NO card (it learns the
routine exists and can offer to add to it; the reply carries the existing routine's id), and again at CONFIRM for a
name taken meanwhile (a rejected card, no write). Both tool descriptions now say names must be unique.

**Routine-ENTRY WRITES arrived in Phase 5.4 Family 4 B2** — `add_entry`, `remove_entry`, and
`reorder_entries`, each a confirmable agent write. `add_entry` builds the entry's `variationKey` IN SWIFT
from the model's supplied option values (via `Agent/RoutineEntryKeyBuilder` → `VariationKeyGenerator`) — the
model supplies a resolved `exerciseID` (through `resolve_exercise`, LOCKED #6) + chosen dimension values and
NEVER authors the key; the builder validates the values against the catalog dimensions so the key is
byte-identical to a UI-built one. **Since 2026-09-30 it does NOT default-fill:** under the amended LOCKED rule
(`docs/features/exercise-catalog.md` — an agent write path must refuse an incomplete set rather than fill it), the
builder delegates to the shared `Agent/VariationKeyValidator` (the same rules as `log_set`), so a MISSING dimension
is refused — a `.rejected` card naming every dimension + option, with the reason returned to the model — and a
dip's stray attribute is refused rather than ignored. Dip with an empty set still works. The tool description now
says every dimension must be chosen. The routines SCREEN (`VariationPickerSheet`) still seeds defaults — allowed,
because the user sees and can change them. Honours **LOCKED #4** (duplicate entries allowed — never
rejected) and **LOCKED #6** (a routine is a template — an entry write creates no logged set or performance
data). `remove_entry` requires the entry to belong to the named routine (cross-routine scoping); `reorder_entries`
requires an EXACT permutation of THAT routine's own entry ids (missing / extra / duplicate / foreign → rejected).
Owner doc: `docs/features/agent-layer.md` (A34–A39 and "Write tools and the command layer"; the 2026-09-19 changelog entries are in `docs/archive/features/agent-layer-2026-10-05.md`).

## Changelog

- 2026-10-02 — **LOCKED #13 matching AMENDED (operator decision).** Routine names now use the app-wide `NameRule`
  shared with custom exercises: the same name ignoring case, spaces AND punctuation ("Push-Day" is taken against "Push
  Day"); a name with no letter or digit ("---") is refused as no name. `RoutineNameRule` is now a thin adapter over
  `NameRule`; its API and messages are unchanged. Amendment recorded in place under #13 (original wording kept). New
  tests: `RoutineNameRuleTests.testTaken_punctuationAndSpacingVariants_amendedRule` + `testBlankName_isNoName`,
  `AgentRoutineUniqueNameTests.testCreate_punctuationVariantTaken_blankNameRefused`. See docs/features/exercise-catalog.md
  "Exercise names are unique".
- 2026-10-01 — **Routine names are unique (LOCKED #13, operator decision).** One shared check, `Utilities/RoutineNameRule`
  (trim + collapse internal whitespace + case-insensitive; a case-only rename of a routine's own name allowed), used by
  Coach's `create_routine`/`rename_routine` (propose: refused to the model, no card; confirm: re-checked → rejected
  card, no write) and by the routines screen, whose create/rename now use `RoutineNameSheet` (inline "already exists"
  footer + disabled Create/Save) in place of the two `.alert` fields. Enforced in the app, not the store (no schema
  change); existing duplicates not repaired. Two new `RoutinesScreenshotTests` assert the sheet wiring the unit tests
  cannot see — `testNewRoutine_duplicateName_showsInlineMessage_andDisablesCreate` (message exists and is visible, +
  Create disabled for "push day") and `testRenameRoutine_sheetOpensPrefilledWithCurrentName` (pre-filled, no message,
  Save enabled) — and produce the Tier-1 shots `routines-04-duplicate-name` / `routines-05-rename-sheet` (Tier-1
  capture 2026-10-02; the "…" menu is found by its fixed identifier `routineMoreMenu`). **Keyboard coverage, as
  proven (plant-and-catch 2026-10-02):** in this Form a message pushed behind the keyboard scrolls out of view and drops
  from the accessibility tree, so a covered message is caught by the message-EXISTS check — that protection is PROVEN
  (two layout plants, both RED there). The test's keyboard-clearance assertion (`message.frame.maxY <=
  keyboard.frame.minY`; fails loudly if no software keyboard is shown) could not be made to fire: it is an UNEXERCISED
  backstop and guards nothing proven. See docs/features/agent-layer.md ("Write tools and the command layer") + docs/decisions.md 2026-10-02.
- 2026-09-30 — `add_entry` refuses a missing dimension (no default-fill) and a dip's stray attribute, via the shared
  `VariationKeyValidator` (`RoutineEntryKeyBuilder` is now a thin adapter); its tool description says every
  dimension must be chosen. The routines screen's default seeding is unchanged (a visible choice). See
  docs/features/agent-layer.md ("Write tools and the command layer") + docs/decisions.md 2026-09-30.
- 2026-08-22 — Agent read access added: `list_routines` tool (read-only), honouring LOCKED #6/#9. No
  routine code changed. See docs/features/agent-layer.md ("Read tools") + docs/decisions.md 2026-08-22.
- 2026-08-05 — RoutinesView CRUD now surfaces failures via the app-wide error toast (CRUD-UX gate,
  Build 1 proof site). See docs/features/settings-export.md + docs/decisions.md 2026-08-05.

- 2026-08-02 — Fix: the "Next in routine" advance cue now shows the resolved VARIATION, not just the
  exercise name — new canonical `RoutineFormatting.entryLabel` (name + `entrySubtitle`, middle-dot
  separated; dip → bare name) so pull-up entries differing only by grip are distinguishable. Display-only;
  no queue/seed/choke-point change. Covered by `RoutineFormattingTests` (entryLabel cases).
- 2026-08-02 — Build 2 (start-from-routine) shipped: transient `RoutineQueueEntry` queue passed from
  the Today FAB menu into `ActiveWorkoutView`, seeded once in `.onAppear` (gated on no-sets-logged) via
  the `selectExercise` choke point; subtle "Next in routine" cue; guide-not-lock (order only, no
  restriction/progression). Cosmetic: removed the trailing period on the Settings "Routines" subtitle.
  Clarifications recorded: warm-up = order-only (no per-entry flag), backup scope = Phase 3 gate. NO
  schema/dismissal/audio-teardown/BackupService change. Build 1 CRUD + v8 migration device-signed-off.
- 2026-08-02 — Build 1 (data + management) shipped: schema v8 (`Routine` + `RoutineExercise`,
  lightweight migration + committed `store-v7.sqlite` fixture + `RoutineMigrationTests`); repository
  CRUD + entry methods (`RoutineRepositoryTests`); `RoutineFormatting` (+ tests); `RoutinesView`
  CRUD screen pushed from Settings; clear-script runs v5+v6+v7+v8. Routines out of backup (docs-only).
  Build 2 (start-from-routine) deferred.
