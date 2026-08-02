# Routines

Reusable workout TEMPLATES (schema v8, Phase 2b). Read before touching `Routine`/
`RoutineExercise`, the routine repository methods, or `RoutinesView`.

**Build status:** **Build 1 (data + management) shipped** — models, v8 migration, repository,
and a CRUD screen reachable from Settings. **Build 2 (start-from-routine) is NOT built yet**
(walking a routine's entries into the logger). No targets, no days, no backup change.

## What it does

A routine is a named, ordered list of exercise + variation entries the user saves to reuse.
From **Settings → Routines** (a pushed screen, no tab) you can:
- Create a routine (name), rename it, delete it (with confirmation), and reorder routines.
- Open a routine and manage its entries: add an exercise (pick exercise → pick variation),
  remove an entry, and reorder entries.
- An **empty routine (zero entries) is valid** and shows an "add your first exercise" state.

There is deliberately **no "Start" action** in Build 1 — start-from-routine is Build 2.

## Key files

- `Models/Routine.swift` — `@Model` (v8): `id`, `name`, `createdAt`, `sortOrder`.
- `Models/RoutineExercise.swift` — `@Model` (v8): `id`, `routineID`, `orderIndex`, `exerciseID`,
  `variationKey`. Associated to its routine by `routineID` (ID-based, like `WorkoutSet.sessionID`).
- `Data/FitLogSchema.swift` — both added to `fitLogModels`; v8 stamp.
- `Repository/WorkoutRepository.swift` — the routine methods (see below).
- `Utilities/RoutineFormatting.swift` — display helpers (recovers labels from a stored
  `variationKey`, mirroring the app's `Flat · Barbell` subtitle convention).
- `Views/RoutinesView.swift` — `RoutinesView` (list), `RoutineDetailView` (entries),
  `VariationPickerSheet` (per-dimension picker reusing the catalog + `VariationKeyGenerator`).
- `Views/SettingsView.swift` — the "Routines" card → pushed `RoutinesView`.
- `FitLogTests/RoutineMigrationTests.swift` + `Fixtures/store-v7.sqlite` — v8 migration-sim.
- `FitLogTests/RoutineRepositoryTests.swift`, `RoutineFormattingTests.swift` — unit tests.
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

## Backup (documentation — no `BackupService` change)

Routines are deliberately **OUT of the JSON backup** — the same call already made for
`BodyweightEntry` and voice audio. WHY: the backup's scope is the finished workout LOG
(`status == "finished"` sessions + their sets/notes); a routine is a template, not history.
Routines-in-backup pairs naturally with the OPEN **Phase 3 Google-Drive backup / format design
gate** (where the whole payload format is reconsidered), so it is deferred there rather than
bolted onto the local-JSON `schemaVersion "3.0"` now. `BackupService` code is untouched.

## Edge cases & nuances

- **Reorder + `@Query`:** the views capture the ordered `@Query` array, apply `.move`, and call
  `reorderRoutines`/`reorderEntries` (which reassign `sortOrder`/`orderIndex` by position); the
  `@Query` re-fetches after save.
- **`addEntry` uses max(`orderIndex`)+1**, so it never collides after a middle removal (gaps are fine).
- **Variation display:** `RoutineExercise` stores only `variationKey`; `RoutineFormatting` parses it
  back to display-cased attributes via the catalog (inverse of `VariationKeyGenerator`) for the
  `Flat · Barbell` subtitle. A zero-dimension exercise → empty subtitle.
- **Fixture capture (v8):** `store-v7.sqlite` was captured while the schema was still v7 (before the
  two models were added to `fitLogModels`), via a throwaway capture test, then committed pristine;
  the migration test copies it to temp before opening.

## Open items

- **Build 2 — start-from-routine (NOT built).** Walk a routine's ordered entries into the logger
  (transient queue seam in `ActiveWorkoutView`; see the Build-1 investigation). No logger changes
  were made in Build 1.
- **Device sign-off (gate cannot prove):** CRUD create/rename/delete/reorder, add/remove/reorder
  entries, empty-routine persistence, and the v8 migration on a REAL device store. Tracked in
  `docs/device-signoff.md` (Phase 2b).
- **Not modeled (deliberate):** targets/sets-per-exercise, scheduled days, supersets.

## Changelog

- 2026-08-02 — Build 1 (data + management) shipped: schema v8 (`Routine` + `RoutineExercise`,
  lightweight migration + committed `store-v7.sqlite` fixture + `RoutineMigrationTests`); repository
  CRUD + entry methods (`RoutineRepositoryTests`); `RoutineFormatting` (+ tests); `RoutinesView`
  CRUD screen pushed from Settings; clear-script runs v5+v6+v7+v8. Routines out of backup (docs-only).
  Build 2 (start-from-routine) deferred.
