# Routines

Reusable workout templates: a named, ordered list of exercise-and-variation entries, managed from Settings and
used to start a workout whose exercises are queued in order.

## Scope

**Owns:** the `Routine` and `RoutineExercise` models and their repository methods; the routines screens
(`RoutinesView`, `RoutineDetailView`, `VariationPickerSheet`, `RoutineNameSheet`); unique routine names; starting a
workout from a routine — the Today menu, the transient queue and the logger's "Next in routine" cue; a routine's
weekdays (`Routine.weekdayMask`, schema v14) — the routine screen's "Days" section and Today's routine shortcut; which
of today's routines is due (`RoutineDue`, RT15).

**Does not own** (each is a pointer, never restated here):
- The logger itself — its resume seed, `selectExercise`, the single representation of the variation, and its
  dismissal rules → `docs/features/logger.md` — the rules routines depend on are LG18 and LG19 (the dismissal
  machinery RT12 leaves untouched) and "Opening: the resume seed" (RT9).
- Which custom-exercise names count as taken → `docs/features/exercise-catalog.md` "Unique custom-exercise names";
  the app-wide meaning of "the same name" (`NameRule`) is RT13's amendment, here.
- Variation keys, `VariationKeyGenerator` and the "a screen may fill a visible default" rule →
  `docs/features/exercise-catalog.md` (EC4, EC5).
- The backup's contents → `docs/features/settings-export.md` "Export / import".
- The routine tools Coach uses (`list_routines`, `resolve_routine`, the routine and entry writes) →
  `docs/features/agent-layer.md` (A28, A34–A39, "Read tools", "Write tools and the command layer"); their cards →
  `docs/features/coach.md`.
- The failure toast's mechanism → `docs/features/settings-export.md` "Error surfacing".

## Locked decisions

No autonomous process may change these; escalate to the human. Numbered RT1, RT2…; a number is never reused. Each
rule's text is quoted exactly — wording, spacing and line layout — from the original doc
(`docs/archive/features/routines-2026-10-12.md`); an amended rule shows its new wording with the original quoted
beneath it. The numbers match the old #1–#13.

**RT1**

**Schema v8 = two NEW `@Model`s** (`Routine`, `RoutineExercise`), added by lightweight
   migration — the v5 `BodyweightEntry` model-add pattern, NOT a field-add on an existing model.
   No plan, no backfill; a pre-v8 store gains two empty tables. Proven by `RoutineMigrationTests`
   against the committed `store-v7.sqlite`.

*formerly #1 · decisions.md: 2026-08-02 — v2 Phase 2b Routines Build 1 (data + management): schema v8, repository, CRUD screen*

**RT2**

**ID-based association, NO cascade.** `RoutineExercise.routineID` links to its `Routine`
   (matching `WorkoutSet.sessionID`) — NOT a SwiftData relationship. Cleanup is explicit.

*formerly #2 · decisions.md: 2026-08-02 — v2 Phase 2b Routines Build 1 (data + management): schema v8, repository, CRUD screen*

**RT3**

**`deleteRoutine` explicit cleanup.** Loop-delete the routine's `RoutineExercise` rows FIRST,
   then the `Routine` row (mirrors `deleteSession`/`deleteVariation`). It touches NOTHING in
   workout history — routines are templates, never logged sets.

*formerly #3 · decisions.md: 2026-08-02 — v2 Phase 2b Routines Build 1 (data + management): schema v8, repository, CRUD screen*

**RT4**

**Entries = resolved variation.** Each entry stores the canonical `variationKey`
   (built via `VariationKeyGenerator`; a zero-dimension exercise like dip → bare `dip`, no
   variation step). **Duplicate entries** (same exercise+variation) are allowed.

*formerly #4 · decisions.md: 2026-08-02 — v2 Phase 2b Routines Build 1 (data + management): schema v8, repository, CRUD screen*

**RT5**

**Empty routines are valid** — no ≥1-entry validation, anywhere.

*formerly #5 · decisions.md: 2026-08-02 — v2 Phase 2b Routines Build 1 (data + management): schema v8, repository, CRUD screen*

**RT6**

**Templates, not history.** A routine holds no sets and is never part of the workout log,
   metrics, PRs, or session/variation queries.

*formerly #6 · decisions.md: 2026-08-02 — v2 Phase 2b Routines Build 1 (data + management): schema v8, repository, CRUD screen*

**RT7** *(Amended 2026-10-12, operator-approved; original kept below.)*

**Routines are ALWAYS in the JSON backup.** Routines and their entries are exported, imported (inserting only ids not already present), and replaced on restore — see Current behaviour "Backup" and `docs/features/settings-export.md`.

Original, verbatim:

> **Routines are OUT of the JSON backup (Build 1).** See Backup below.

*formerly #7 · decisions.md: 2026-08-02 — v2 Phase 2b Routines Build 1 (data + management): schema v8, repository, CRUD screen · amended 2026-10-12 by operator decision (a meaning change: "routines should be in the backup always")*

**RT8** *(Amended 2026-10-12 and 2026-11-19, operator-approved; the previous wording and the original kept below.)*

**Nav = pushed from Settings, no tab.** `RoutinesView` is a `NavigationLink` on the Settings "Routines" row, onto Settings' existing NavigationStack. No new tab: the app has five tabs, and routines have none of their own.

Previous wording (as amended 2026-10-12), verbatim:

> **Nav = pushed from Settings, no tab.** `RoutinesView` is a `NavigationLink` on the Settings "Routines" card, onto Settings' existing NavigationStack. No new tab: the app has five tabs, and routines have none of their own.

Original, verbatim:

> **Nav = pushed from Settings, no tab.** `RoutinesView` is a `NavigationLink` on the Settings
>    "Routines" card, onto Settings' existing NavigationStack. No new tab; the 4-tab shell is untouched.

*formerly #8 · decisions.md: 2026-08-02 — v2 Phase 2b Routines Build 1 (data + management): schema v8, repository, CRUD screen · amended 2026-11-19 by operator decision (wording only), the Settings redesign: a row, not a card*

**RT9** *(Amended 2026-10-12, operator-approved; original kept below.)*

**Start-from-routine = TRANSIENT queue through the `selectExercise` choke point (Build 2, LOCKED).** `ActiveWorkoutView` takes a `routineQueue: [RoutineQueueEntry]` (default empty). `TodayView` builds it from a routine's ordered entries and passes it via the `fullScreenCover`; it is **NEVER persisted on `WorkoutSession`** (sets already carry `exerciseID`/`variationKey`; the queue is nav intent only — no kill-recovery of queue progress). Seeded ONCE in `.onAppear`, gated on `allSessionSets.isEmpty` (a resume after logging goes through the shared resume seed, `LoggerResumeSeed` — `docs/features/logger.md` "Opening: the resume seed" — and never re-jumps to the routine's first exercise). Seeding + the "Next in routine" advance both go through the EXISTING `selectExercise(_:clearRest:)` choke point, so the audio-stop-on-variation-change hook and every other logger behavior fire unchanged. A dip entry seeds as bare `dip` (no variation).

Original, verbatim:

> **Start-from-routine = TRANSIENT queue through the `selectExercise` choke point (Build 2, LOCKED).**
>    `ActiveWorkoutView` takes a `routineQueue: [RoutineQueueEntry]` (default empty). `TodayView`
>    builds it from a routine's ordered entries and passes it via the `fullScreenCover`; it is
>    **NEVER persisted on `WorkoutSession`** (sets already carry `exerciseID`/`variationKey`; the queue
>    is nav intent only — no kill-recovery of queue progress). Seeded ONCE in `.onAppear`, gated on
>    `allSessionSets.isEmpty` (a resume after logging falls back to the normal `lastExerciseID` seed —
>    never re-jumps to the routine's first exercise). Seeding + the "Next in routine" advance both go
>    through the EXISTING `selectExercise(_:clearRest:)` choke point, so the audio-stop-on-variation-change
>    hook and every other logger behavior fire unchanged. A dip entry seeds as bare `dip` (no variation).

*formerly #9 · decisions.md: 2026-08-02 — v2 Phase 2b Routines Build 2 (start-from-routine): transient queue through the selectExercise choke point*

**RT10**

**Guide, not lock (LOCKED).** The queue seeds ORDER and never restricts: the exercise/variation
    picker still jumps anywhere, off-routine exercises can be added, and queued ones can be skipped.
    The "Next in routine" cue is a single manual affordance — **NO progression, NO auto-advance on set
    count, NO targets.** The cue's label reuses the canonical `VariationFormatting.entryLabel`
    (exercise name + resolved variation, middle-dot separated; dip → bare name) — same formatter path
    the logger/recap/History use, so it never hand-rolls a variation string.

*formerly #10 · decisions.md: 2026-08-02 — v2 Phase 2b Routines Build 2 (start-from-routine): transient queue through the selectExercise choke point; 2026-08-02 — Routines advance-cue shows the resolved variation (canonical formatter), not just the exercise name*

**RT11**

**Warm-ups = order the entry; NO warm-up/working flag on routine entries (LOCKED).** A
    `RoutineExercise` has no `setKind`/warm-up flag — warm-up lives at the SET level via `WorkoutSet.setKind`.
    Putting a warm-up variant earlier in the routine order is how you sequence it. A per-entry warm-up
    flag is a deferred future targets-layer item, not modeled now.

*formerly #11 · decisions.md: 2026-08-02 — v2 Phase 2b Routines Build 2 (start-from-routine): transient queue through the selectExercise choke point*

**RT12** *(Amended 2026-10-12, operator-approved; original kept below.)*

**The LOCKED dismissal + audio-teardown machinery is UNTOUCHED (LOCKED).** Starting from a routine adds NO status-based dismissal and reuses `startSession()`/`activeSessions`; the finish-sheet black-screen machinery (`onEnded` → `workoutEnded` → `TodayView.activeSessions.isEmpty` reset) and the voice stop-on-leave hooks are unchanged. A queue-driven `selectExercise` stops logger audio via the existing `currentVariationKey`-change hook — no new audio coupling.

Original, verbatim:

> **The LOCKED dismissal + audio-teardown machinery is UNTOUCHED (LOCKED).** Build 2 adds NO
>     status-based dismissal and reuses `startSession()`/`activeSessions`; the finish-sheet black-screen
>     machinery (`onEnded` → `workoutEnded` → `TodayView.activeSessions.isEmpty` reset) and the voice
>     stop-on-leave hooks are unchanged. A queue-driven `selectExercise` stops logger audio via the
>     existing `currentVariationKey`-change hook — no new audio coupling.

*formerly #12 · decisions.md: 2026-08-02 — v2 Phase 2b Routines Build 2 (start-from-routine): transient queue through the selectExercise choke point*

**RT13**

**Routine names are UNIQUE (LOCKED — operator decision, 2026-10-01). Matching AMENDED 2026-10-02.** No two routines may share a name, whether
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

*formerly #13 · decisions.md: 2026-10-02 — Routine names are unique, through Coach and on the routines screen (LOCKED #13); 2026-10-02 — Exercise and routine names are unique under one shared rule; the B3 'duplicate custom-exercise names allowed' rule is REVERSED*

**RT14** *(New lock 2026-11-01, operator-approved.)*

A routine's weekdays say only when it's usually done — never a schedule. FitLog offers today's routine on Today; it never starts, reminds or enforces one.

*decisions.md: 2026-11-01 — routines linked to weekdays; schema v14*

*(New lock 2026-11-09, operator-approved.)*

**RT15** When two or more routines are assigned to today, Today offers only the DUE one: the routine done least recently, counting finished workouts on any weekday; a routine never done is the most due; a tie keeps the routines' order. A finished workout counts as a routine only when its working sets' exercise-and-variation pairs score at least 0.5 against that routine's entries (shared pairs ÷ all pairs of both) and strictly higher than against any other routine; otherwise it counts as none. Sessions still never record their routine. The + menu lists every routine, the due one first with the subtitle 'Due today'.

*decisions.md: 2026-11-09 — the alternation helper: which of today's routines is due*

## Current behaviour

### Managing routines
Settings → the **Routines** row (in the Workouts group; its value is the number of routines — "1", "3" — or "None")
pushes `RoutinesView` (RT8). The list shows the routines in
`sortOrder` (ties broken by `createdAt`), each row the name and beneath it the routine's days, if any, then its
exercise count — "Mon, Thu · 6 exercises" (the approved "Push · Mon, Thu · 6 exercises", on the row's two lines;
`RoutinesView.rowDetail`); you can create, rename (both in `RoutineNameSheet`, RT13 — rename opens
pre-filled with the routine's current name), delete (with a confirmation) and reorder them. Opening a routine shows,
at the top, its **Days** section — all seven days in the phone's short names, ordered by `Calendar.current.firstWeekday`,
each a toggle (VoiceOver reads the full day name, "Selected" when on); several days may be chosen and two routines may
share one (RT14). It is shown in the empty-routine state too. A tap saves at once through
`WriteCommandExecutor.setRoutineWeekdays`. Below it, its entries in `orderIndex` order: add an exercise (pick the
exercise, then its variation in `VariationPickerSheet`, which starts from each dimension's default —
`VariationDefaults.attributes(of:)`, the function Progress uses too, so the picker also opens for an exercise stored with
two variations of one key (exercise-catalog.md "Variation keys"); a zero-dimension
exercise such as dip adds directly), remove entries and reorder them. An empty routine is valid (RT5) and shows an
"add your first exercise" state. Each entry's subtitle is recovered from its `variationKey` by `VariationFormatting`
(`Flat · Barbell`; empty for a zero-dimension exercise).
Files: `Views/RoutinesView.swift` (`RoutineDaysPicker`, `rowDetail`), `Views/RoutineNameSheet.swift`,
`Views/SettingsView.swift`, `Utilities/VariationDefaults.swift`, `Utilities/VariationFormatting.swift`,
`Utilities/RoutineWeekdays.swift`.

### The data and repository
`Routine` (`id`, `name`, `createdAt`, `sortOrder`, and since v14 `weekdayMask`) and `RoutineExercise` (`id`, `routineID`, `orderIndex`,
`exerciseID`, `variationKey`), linked by `routineID` only (RT2). `WorkoutRepository`: `allRoutines()`,
`createRoutine(name:)` (next `sortOrder`), `renameRoutine(_:to:)`, `reorderRoutines(_:)` and `reorderEntries(_:)`
(reassign by position), `deleteRoutine(_:)` (entries first, then the routine — RT3), `entries(for:)`,
`addEntry(to:exerciseID:variationKey:)` (max `orderIndex` + 1, so a removal never causes a collision) and
`removeEntry(_:)`. Nothing on `WorkoutSession` records which routine a workout came from.
`weekdayMask: Int?` is a 7-bit mask, bit n−1 = Calendar weekday n (1 = Sunday … 7 = Saturday), read through the
computed `weekdays: Set<Int>`. nil = no weekdays — every routine from before v14, and a new one. The ONE writer is
`RoutineWeekdays.storedMask`, which turns "none" into nil, never 0 (and drops a number outside 1…7); it is called by
`WriteCommandExecutor.setRoutineWeekdays` (a UI command only — no Coach write tool names it) and by the backup's
import. A failed save there puts the previous value back and rethrows, so the Days section never shows unsaved days;
the screen shows "Couldn't save the routine — please try again".
Files: `Models/Routine.swift`, `Models/RoutineExercise.swift`, `Repository/WorkoutRepository.swift`,
`Utilities/RoutineWeekdays.swift`, `Agent/WriteCommandExecutor.swift`.

### Unique names
`RoutineNameRule` (`key`, `conflict`, `decision`, `takenMessage`) is a routine adapter over the shared `NameRule`,
whose key is `ExerciseMatcher.joined` — the same name ignoring case, spaces and punctuation; a name with no letter or
digit is no name. The sheet re-checks as the user types: a taken name shows "A routine called “<name>” already
exists." under the field and disables Create/Save; a rename excludes the routine's own id. Coach's
`create_routine` / `rename_routine` check at propose (refused to the model, no card) and again at confirm (a rejected
card, no write). Restore, UI-test seeds and the repository do not check.
Files: `Utilities/RoutineNameRule.swift`, `Utilities/NameRule.swift`, `Views/RoutineNameSheet.swift`,
`Agent/WriteToolExecutor.swift`, `Agent/ConfirmedAgentWrite.swift`.

### How Coach finds a routine the user names
When the user names a routine ("my pull day"), Coach finds it with `resolve_routine`: the APP matches the name — the
same name under the shared `NameRule` meaning first, then by words, each word by sound or spelling, so "pool day" is
"Pull Day" — and Coach never picks a routine from `list_routines` itself. One match is used; when several routines
match ("push day" with "Push Day A" and "Push Day B") Coach asks which one; with none it says no routine matches. The
routine writes take the id from that answer (or from `create_routine`'s reply for a routine just created). Owned by
`docs/features/agent-layer.md` (A28, "Read tools").

### Starting a workout from a routine
Today's "+" becomes a menu — "Empty Workout" plus a "Start from Routine" section — when at least one routine has an
entry; routines with no entries are not offered, and with none the "+" starts an empty workout. The section lists the
routines in `sortOrder`, except that the due routine (below, RT15), when there is one, comes first, with the subtitle
"Due today" (`RoutineDue.menuOrder`, `RoutineDue.menuSubtitle`); nothing else in the menu moves. The menu opens upward
from the "+" at the bottom of the screen, so iOS shows its items bottom-up: "Empty Workout" at the bottom, and the
first routine — the due one — just above it (operator decision, 2026-11-09). Choosing a routine
builds a transient `[RoutineQueueEntry]` from its entries and passes it to the logger's cover (RT9). On appear, with
no sets logged yet, the logger seeds the queue's first entry through `selectQueueEntry` → `selectExercise`, then
sets that entry's variation; once sets exist, the logger's own resume seed applies (`docs/features/logger.md`). The
cue "Next in routine: <label>", labelled by `VariationFormatting.entryLabel` (RT10), jumps to the next queued entry
on tap. Nothing is restricted and nothing advances on its own (RT10).

**Today's routine** (RT14, RT15). Just below the Readiness card, Today shows ONE row — the due routine among those
assigned to today: "Today · <routine name>", beneath it the exercise count, and a **Start** button (VoiceOver "Start
the <routine name> routine") that calls `startFromRoutine(_:)` exactly as the + menu's routine item does. The other
routines assigned to today are not offered on Today; the + menu still lists them.
The candidates come from ONE pure function,
`RoutineWeekdays.todaysRoutines(_:exerciseCounts:hasActiveWorkout:finishedAt:date:calendar:)`: the routines whose
weekdays include the CALENDAR weekday of the date (in the calendar's time zone — never the readiness sleep day), in
`sortOrder` (ties by `createdAt`), leaving out a routine with no exercises; nothing while a workout is active, and
nothing once a workout has been finished that day.
The due one is chosen by ONE pure function, `RoutineDue.todaysOffer` (injected clock and calendar; no `Date()`
inside), in two steps:
- **Which routine a finished workout was — inferred, never stored** (RT6, RT9, RT11 unchanged). S = the set of
  (exerciseID, variationKey) pairs over the session's WORKING sets (warm-ups excluded); R = the same over a routine's
  entries; score = |S ∩ R| ÷ |S ∪ R|. The session counts as routine X only if X's score is ≥ 0.5 and strictly
  greater than every other routine's — EVERY routine, not only today's; otherwise it counts as none, as does a
  session with no working sets (`RoutineDue.matchedRoutine`).
- **Which routine is due.** Each candidate's last-done is the finish time of the newest finished session that counts
  as it, on ANY weekday. The due one is a candidate never done (the first, in order), else the one with the oldest
  last-done; equal finish times keep the order (`RoutineDue.dueRoutine`). Sessions are scanned newest first, and the
  scan stops once every candidate has a last-done.
Today computes it when it appears, when the app returns to the foreground, and when the sessions, their working sets
or the routines change (`TodayView.refreshDueRoutine`, through a change of `dueRoutineInputs`) — never per render.
Nothing starts, reminds or notifies on its own.
Files: `Views/TodayView.swift` (`startableRoutines`, `todaysRoutineOffer`, `dueRoutineInputs`, `refreshDueRoutine`,
`todaysRoutineRows`, the + menu in `fabButton`, `startFromRoutine`, `startSession(routineQueue:)`),
`Utilities/RoutineWeekdays.swift`, `Utilities/RoutineDue.swift`,
`Views/ActiveWorkoutView.swift` (`routineQueue`, `selectQueueEntry`, the cue), `Views/RoutinesView.swift`
(`RoutineQueueEntry`).

### Backup
The 4.0 backup carries routines and their entries: export writes them, import adds those not already present (by
id), and restore replaces them (RT7; the format is owned by `docs/features/settings-export.md`). Each routine carries
its weekdays (`RoutineBackup.weekdayMask`, optional — the format stays "4.0"): an older backup restores its routines
with no weekdays, and an import that skips a routine already on the device keeps the device's weekdays.
Files: `Repository/BackupService.swift`.

### Failures
A failed change on the routines screen shows "Couldn't save the routine — please try again" (create, rename, reorder
routines, add an entry two ways, remove entries, reorder entries, set its days); a failed "Delete Routine?" shows
"Couldn't delete the routine — please try again". Coach's routine cards show the same two texts
(`docs/features/agent-layer.md`). The `[FitLog] ⚠️` log keeps the raw error.

## Rules for changing it

Each invariant and its guard. "NO GUARD" means nothing fails if it breaks.

- **The v8 migration opens a v7 store, keeps its data and adds two empty tables** (RT1). → `RoutineMigrationTests`
  (run by `schema-guard-clear.sh`).
- **Create appends; delete removes the routine and its entries and leaves history intact; `addEntry` never collides
  after a removal** (RT3, RT6). → `RoutineRepositoryTests` (`testCreateRoutine_appendsWithIncreasingSortOrder`,
  `testDeleteRoutine_removesRoutineAndItsEntries`, `testDeleteRoutine_leavesWorkoutHistoryIntact`,
  `testAddEntry_afterRemoval_usesMaxPlusOne_noIndexCollision`).
- **Entry labels and subtitles come from `VariationFormatting`; dip is a bare name** (RT10). →
  `VariationFormattingTests`.
- **Building the variation picker for an exercise with two variations of one key doesn't stop the app.** →
  `WrongNumbersVariationDefaultsTests.testRoutinePicker_opensForSuchAnExercise`.
- **Unique names, one shared rule, own name excluded, "---" refused** (RT13). → `RoutineNameRuleTests`,
  `AgentRoutineUniqueNameTests`; UI `RoutinesScreenshotTests.testNewRoutine_duplicateName_showsInlineMessage_andDisablesCreate`,
  `testRenameRoutine_sheetOpensPrefilledWithCurrentName`.
- **Coach's routine and entry writes** → `AgentRoutineWritesB1Tests`, `AgentRoutineEntryWritesB2Tests` (owned by
  `docs/features/agent-layer.md`).
- **Coach finds a named routine through the app's match, asking when several match** → `AgentRoutineMatcherTests`,
  `AgentRoutineMatchToolTests`, `AgentRoutineIdWordsTests` (owned by `docs/features/agent-layer.md`).
- **The queue is transient, seeds once only with no sets logged, goes through `selectExercise`, and never restricts**
  (RT9, RT10, RT12). → Mostly NO GUARD: no test references `RoutineQueueEntry`;
  `RoutinesScreenshotTests.testStartFromRoutineMenu` asserts only that the "Start Workout" button exists — not the
  menu or the queue. Since v14, `RoutinesScreenshotTests.testTodayShortcut_startOpensTheLoggerOnTheRoutinesFirstEntry`
  checks one thing: a start from Today's shortcut opens the logger on the routine's first entry (the cue names the
  second). The seed-once rule, the transient queue and never-restricting stay unguarded.
- **No warm-up flag on entries; nothing records a session's routine** (RT11, RT6). → NO GUARD.
- **The v14 migration opens a v13 store with every row unchanged and every routine without weekdays; a weekday write
  survives reopening.** → `RoutineWeekdaysMigrationTests` (against `store-v13.sqlite`).
- **"None" is stored as nil, never 0; the mask round-trips, Sunday and Saturday at the edges; the editor's order
  follows the first weekday** (RT14). → `RoutineWeekdaysTests` (`testMask_noneIsNil_neverZero`,
  `testMask_setToMaskAndBack_sundayAndSaturdayAtTheEdges`, `testPickerOrder_firstWeekdaySundayAndMonday`,
  `testExecutor_setWeekdays_writesTheMask_andClearingStoresNil`).
- **Today's candidates are only today's calendar weekday's routines with exercises, in `sortOrder` — none during an
  active workout or after one finished today** (RT14). → `RoutineWeekdaysTests` (`testTodaysRoutines_*`); UI
  `RoutinesScreenshotTests.testTodayShortcut_startOpensTheLoggerOnTheRoutinesFirstEntry`.
- **Today offers only the DUE candidate; a workout counts as a routine only at a score ≥ 0.5 and strictly best (a
  tie, a lower score or no working sets → none; warm-ups never count); never done is most due, then the oldest
  last-done, on any weekday; a tie keeps the order; the + menu lists the due routine first with "Due today"** (RT15).
  → `RoutineDueTests` (the match, due, Today, the + menu, the seed, `testApprovedStrings_dueToday`); UI
  `RoutinesScreenshotTests.testRoutineDue_todayOffersOnlyTheDueOne_andTheMenuListsItFirst` (Today's single card, the
  menu's on-screen order and "Due today"; routines-07).
- **A failed weekday save throws and leaves the saved days; no Coach write sets them.** → `RoutineWeekdaysTests`
  (`testExecutor_setWeekdays_saveFails_throws_andTheSavedDaysStay`, `testExecutor_setWeekdays_isNotACoachWrite`).
- **Toggled days survive leaving and reopening the routine.** → UI
  `RoutinesScreenshotTests.testRoutineDays_toggledDaysSurviveLeavingAndReopening`.
- **The weekdays are in the backup; an older backup restores none; an import keeps the device's.** →
  `BackupCouplingGuardTests` (`testRoutineShape`, the full round trip,
  `testRoutineWeekdays_olderPayloadWithoutTheField_restoresWithNoWeekdays`,
  `testRoutineWeekdays_importSkippingAnExistingRoutine_keepsTheDevicesDays`).
- **Coach reads the weekdays as full day names, absent when none** → `AgentLibraryToolsTests`
  (`testRoutine_weekdays_asFullDayNames_absentWhenNone`; owned by `docs/features/agent-layer.md`).
- **Failure toasts on the routines screen.** → NO GUARD that each shows; the texts themselves → `FailureTextTests`;
  Coach's routine cards → `CoachCardFailureTextTests`, `AgentRoutineCardConfirmTests`.

## Known issues

- The start-from-routine queue has no test. → roadmap: (cr)

## History

The original doc, verbatim and not authoritative: `docs/archive/features/routines-2026-10-12.md` — including its
build status, backup notes and changelog. The why behind every decision above is in `docs/decisions.md`. No
changelog and no build-by-build narrative here.

### Mapping table — old labels to new homes

| Old label or position | New home |
| --- | --- |
| LOCKED #1–#13 (including #13's 2026-10-02 amendment, kept verbatim) | RT1–RT13 |
| "What it does", "Key files", "Repository methods" | Current behaviour |
| "Backup" (routines OUT; Phase 3 gate) | Current behaviour "Backup" (follows the code); RT7, amended 2026-10-12 (routines always in the backup) |
| "Edge cases & nuances" (the name sheet, reorder, `addEntry`, variation display) | Current behaviour; the v8 fixture capture → the archive |
| "Open items" — device sign-off | retired — fulfilled (Phase 2b signed off 2026-10-12) |
| "Open items" — not modeled (targets, per-entry warm-up flag, days, supersets, progression) | RT10, RT11; CLAUDE.md architecture #6 — except days, modeled since v14 (2026-11-01) as a routine's weekdays: RT14 |
| "Open items" — backup scope at the Phase 3 gate | retired — fulfilled (the 4.0 backup includes routines; RT7 amended 2026-10-12) |
| "Error surfacing" | Current behaviour "Failures"; mechanism → `docs/features/settings-export.md` |
| "Agent access" (read and write tools; "LOCKED #3", "#4", "#6", "#9", "#13" there) | `docs/features/agent-layer.md` (A34–A39); the routine locks it cites are RT3, RT4, RT6, RT9, RT13 — except "`resolve_exercise`, LOCKED #6", which is agent-layer's old #6, now A28 |
| "Changelog" | History (the archive) |
