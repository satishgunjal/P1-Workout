# History

The record of finished workouts: the History tab's calendar and list, the read-only session detail, how a
workout or one of its exercises is deleted, and the derived session title that Home and History share.

## Scope

**Owns:** the History card order; delete and discard (what is deleted, in what order, and from where); the
finished-only scoping of what counts as history, including the export's; the derived session title and date line
on every screen that shows one (Today's cards, `SessionRow`, the session-detail header); and the session-detail
screen's own layout (its header, totals strip and variation cards).

**Does not own** (each is a pointer, never restated here):
- Set order within a card, metrics on working sets only, and the set-number display style → `docs/features/logger.md`
  (LG2, LG3, LG4 — they apply here too).
- Set notation (`BW × 8 · +25 × 5`, `Stack 5 × 5`) and the excluded-volume note's wording → `SetFormatting`, owned by
  `docs/features/load-model.md`.
- The session-detail voice-note playback (listen-only, "Audio unavailable" when the file is missing) →
  `docs/features/voice-notes.md` "Listen-only playback in session detail" (VN21).
- The failure toast's mechanism and classification → `docs/features/settings-export.md` "Error surfacing".
- The backup format and import/restore → `docs/features/settings-export.md`.
- Coach's discard of the ACTIVE workout and its other writes → `docs/features/agent-layer.md`; the cards →
  `docs/features/coach.md`.
- Volume and e1RM formulas → `docs/metrics.md`.

## Locked decisions

No autonomous process may change these; escalate to the human. Numbered HI1, HI2…; a number is never reused. Each
rule's text is quoted from the original doc (`docs/archive/features/history-2026-10-12.md`); "…" marks an omitted
passage, listed in that doc's mapping table. "v1" = the v1 Locked Decisions block added to CLAUDE.md on 2026-07-18
(commit 3f3ee41), which predates the decision log; it moved into `docs/` with decisions.md 2026-07-23 — Adopt
authoritative docs/ system; CLAUDE.md becomes lean index + rules.

- **HI1** — History CARD order = first-appearance / chronological. Intentionally DIFFERENT from logger (live workspace vs. record).
  *formerly "Ordering" — History CARD order · decisions.md: none — v1*
- **HI2** — Discard DELETES outright (session + sets + notes via repo.deleteSession). No "discarded" status retained.
  *formerly "Delete & Discard" bullet 1 · decisions.md: none — v1*
- **HI3** — Whole-session delete lives ONLY in History detail via last-variation cascade. No delete control on History list rows.
  *formerly "Delete & Discard" bullet 2 · decisions.md: none — v1*
- **HI4** — Variation delete removes that variation's sets AND its ExerciseNote (no orphan notes).
  *formerly "Delete & Discard" bullet 3 · decisions.md: none — v1*
- **HI5** — No SwiftData cascade — sessions/sets/notes are flat tables linked by sessionID. Every delete must be EXPLICIT (sets, notes, then session).
  *formerly "Delete & Discard" bullet 4 · decisions.md: none — v1*
- **HI6** — Export (BackupService) filters to status=="finished" and scopes sets/notes to finished session IDs.
  *formerly "Delete & Discard" bullet 5 · decisions.md: none — v1*
- **HI7** — Session title is **derived** at display time (not stored, not a routine name), via `Utilities/SessionFormatting.swift`, in two parts: - **Exercise line:** cap names at 2, then `· +N more` — e.g. `Bench Press, Squat · +1 more`. - **Date line:** weekday-prefixed short date joined by the ` · ` separator — e.g. `Wed · Jul 22` — with the year only when the date is not in the current year — e.g. `Fri · Oct 17, 2025`. - Both Home (`TodayView`, `SessionRow`) and History use the same `SessionFormatting` helper so the two screens read identically. *(Amended 2026-10-18, operator-approved; original kept below.)*
  Original, verbatim: “Session title is **derived** at display time (not stored, not a routine name), via `Utilities/SessionFormatting.swift`, in two parts: - **Exercise line:** cap names at 2, then `· +N more` — e.g. `Bench Press, Squat · +1 more`. - **Date line:** weekday-prefixed short date joined by the ` · ` separator — e.g. `Wed · Jul 22`. - Both Home (`TodayView`, `SessionRow`) and History use the same `SessionFormatting` helper so the two screens read identically.”
  *formerly "Session title (derived)" — the LOCKED session-title rule · decisions.md: 2026-07-25 — Fixed 6 pre-existing v1 UI-drift findings (ui-reviewer's first run) · amended 2026-10-18 by operator decision (wording approved)*

## Current behaviour

### The History tab
A month calendar (days with a finished workout are filled; today is ringed; "N workouts in <month>"), then the
finished workouts grouped by period ("This Week", "Last Week", …), newest first. Each row is a `SessionRow`: the
HI7 title and date, the set count, volume and duration, set notation from `SetFormatting`, and the excluded-volume
note when a workout mixes kg with stack or band sets. Rows have no delete control (HI3). Tapping a row opens the
session detail.
Files: `Views/HistoryView.swift`, `Views/SessionRow.swift`, `Utilities/SessionFormatting.swift`.

### Session detail
Opened from a History row or from Today's "Last Workout" card — one shared view, `SessionDetailView`. The header
shows the exercise line through `SessionFormatting.exerciseTitle` (HI7), the date as HI7's date line —
`SessionFormatting.dateLabel`, "Tue · Aug 18" (with the year only outside the current year), on both the screen's
title and the header — and a totals strip —
volume · set count · "N exercises" (the logger's strip has no exercise count, LG10) — with the excluded-volume
note when it applies. Below it, one `VariationCard` per variation in first-appearance order (HI1): the variation,
its volume and e1RM, its sets as plain 1-based positions (LG4), and its note with listen-only playback (owned by
`docs/features/voice-notes.md`). Each card has a trash button.
Files: `Views/HistoryView.swift` (`SessionDetailView`, `VariationCard`).

### Deleting
- **One exercise:** the card's trash button → "Delete Exercise?" → `WriteCommandExecutor.deleteVariation` →
  `WorkoutRepository.deleteVariation`, which deletes that variation's sets and its notes (and their audio files),
  and the session too if no sets remain (HI4, HI5); the screen closes if the session is gone.
- **The whole workout (HI3):** the trash button on the LAST remaining card asks "Delete Workout?" instead, and
  deletes through `WriteCommandExecutor.deleteSession` → `WorkoutRepository.deleteSession`: sets, then notes, then
  the session (HI5); then their audio and the session's own voice note. The screen then closes.
- **Discard (HI2):** discarding the active workout — from the logger's finish sheet, Today's empty-finish choice,
  or Coach — goes through the same `deleteSession`. Nothing keeps a "discarded" status; `FitLogApp`'s one-time
  ghost cleanup removes any such rows left from before this rule.
- **All or nothing (DATA SAFETY, operator decisions 2026-10-17).** Both deletes mark every row deleted and commit
  them with ONE save — for `deleteVariation`, one save covering the variation AND, when no sets remain, the whole
  session. Whether sets remain is read from the session's rows before anything is marked. On ANY throw (a fetch or
  the save) they call `context.rollback()` before rethrowing, so the main context's autosave has nothing left to
  commit; this also drops any other unsaved edit in that context, accepted because FitLog saves almost everything
  at once. The recording files are removed only AFTER the save succeeds; a file whose removal then fails is logged
  and left. So a failed delete leaves every row and every recording exactly as it was. Code:
  `WorkoutRepository.commitDeletion` and `removeRecordings(ownedBy:)`.
  Before the save, owned by `docs/features/voice-notes.md` VN6 ((dm), operator decisions 2026-10-19): `commitDeletion`
  CLONES — never moves, never deletes — each of the delete's recordings that a store set aside by a recovery may own
  (one its list names with no copy yet, or any recording while a set-aside store has no usable list) into that
  recovery's copies folder (`RecoveryRecordingsList.cloneBeforeDestroying`). The live recordings stay in place and are
  removed only after the save, as above. If a clone can't be made, the delete fails like any other throw: rolled back,
  nothing deleted, the toast shown. Nothing needs undoing if the save then fails: the clone is simply the copy that
  recovery should have had, and the live recordings are untouched.
- A failed delete shows the toast "Couldn't delete — please try again" (a discard: "Couldn't discard — please try
  again"; Coach: "Couldn't save — please try again", the card left pending) and keeps the `[FitLog] ⚠️` log. A
  failed discard in the logger's finish sheet does not end the workout: the sheet stays open. A failed "Delete
  Workout" in the session detail likewise leaves the screen open. The ghost cleanup has no user behind it, so its
  failure is only logged, and it runs again at the next launch.
Files: `Views/HistoryView.swift`, `Agent/WriteCommandExecutor.swift`, `Repository/WorkoutRepository.swift`.

### Finished-only scoping (HI6)
`BackupService` exports only `status == "finished"` sessions, with sets and notes filtered to those session IDs.
Files: `Repository/BackupService.swift`, `Repository/WorkoutRepository.swift`.

### The session title on Today
Today's "Workout in Progress" card names its exercises through `SessionFormatting.exerciseTitle`, and its "Last
Workout" card uses the same title with the stat line `count · volume · minutes · Top: <top set>` — the same
volume as `SessionRow` and the detail header, with `—` when only reps-only sets contributed — plus the
excluded-volume note on its own line when it applies.
Files: `Views/TodayView.swift` (`activeExerciseNames`, `lastWorkoutStatLine`).

## Rules for changing it

Each invariant and its guard. "NO GUARD" means nothing fails if it breaks.

- **Discard deletes the session and its children** (HI2). → `WorkoutRepositoryTests.testDiscard_deletesSetsAndNotes`;
  `AgentDiscardSessionTests.testDiscard_activeSession_deletesSessionAndChildren`; UI
  `DiscardWorkoutUITests` (a clean return to Today); verify-fitlog step 3 (ghost-data guards).
- **No "discarded" status is read anywhere but the ghost cleanup** (HI2). → verify-fitlog step 3.
- **Deleting a variation removes its sets and note and leaves its siblings; the last one removes the session**
  (HI3, HI4). → `WorkoutRepositoryTests.testDeleteVariation_removesSetsAndNoteLeavesSiblings`,
  `testDeleteLastVariation_removesSession`, `testDeleteSession_removesAllSetsAndNotes`.
- **No delete control on History list rows** (HI3). → NO GUARD (ui-reviewer checks it).
- **Every delete is explicit** (HI5). → NO GUARD beyond the delete tests above; a new model linked by `sessionID`
  must be added to `deleteSession` by hand.
- **A delete is all or nothing, and the recordings go only after its one save** (DATA SAFETY). A failed save leaves
  every row and every recording, still after a later save; a success makes exactly ONE save (the last variation's
  delete included) and removes the files after it. → `WorkoutDeleteAllOrNothingTests` (an in-memory store, a temp
  recordings folder through `WorkoutRepository.audioDirectoryOverride`, the save failed through `deleteSaveFault`,
  saves counted with `ModelContext.didSave`). Never delete a file before the save, never split a delete into two
  saves, and never drop the rollback. The one pre-save file operation — CLONING a recording the set-aside store may own
  into its recovery's copies folder, never a move (rule owned by `docs/features/voice-notes.md` VN6) — →
  `UncopiedListedRecordingTests` (`testRepositoryDelete_…`: the clone made, and the live file still present, at the save;
  a failed clone failing the delete with nothing changed; a failure between the clone and the save leaving both; the
  no-list case); never let it move or delete a live recording. That a failed discard keeps the finish sheet open and the workout going, and
  that the ghost cleanup logs its failures → NO GUARD (view and launch code; a real save failure can't be forced).
- **The export is finished-only** (HI6). → `WorkoutRepositoryTests.testExport_excludesDiscardedSessions`;
  verify-fitlog step 3 (the `status == "finished"` filter in `BackupService`).
- **History cards are first-appearance** (HI1). → NO UNIT GUARD (ui-reviewer checks it); the repository's ordering
  helper → `WorkoutRepositoryTests.testExerciseNames_distinctInFirstAppearanceOrder`.
- **One title formatter on every surface** (HI7). → NO GUARD for `SessionFormatting` itself (ui-reviewer checks the
  cap-at-2 and date forms); `SessionFormatting.dateLabel` is exercised by Coach's card tests
  (`AgentConfirmCardDetailTests`, `AgentDiscardSessionTests`).
- **A failed delete shows the toast.** → NO GUARD (device-verified with the CRUD-UX gate, 2026-08-08).

## Known issues

- One-frame overlap of the calendar's day numbers when scrolling back to the top with momentum — parked as
  cosmetic. → roadmap: "PARKED — History-tab calendar flicker"
- Today's active-workout title is built from working sets only, so an exercise logged only as warm-ups is missing
  until the workout finishes. → roadmap: (bu)
- A source comment still points at this doc's pre-restructure section name. → roadmap: (cp)

## History

The original doc, verbatim and not authoritative: `docs/archive/features/history-2026-10-12.md` — including its
changelog. The why behind every decision above is in `docs/decisions.md`. No changelog and no build-by-build
narrative here.

### Mapping table — old labels to new homes

| Old label or position | New home |
| --- | --- |
| "Ordering" — History CARD order | HI1 |
| "Ordering" note — set order, metrics, set-number display style (LOCKED) | `docs/features/logger.md` LG2, LG3, LG4 (one home) |
| "Delete & Discard" bullets 1–5 | HI2, HI3, HI4, HI5, HI6 |
| "Session title (derived)" (the LOCKED session-title rule) | HI7 |
| "Session title" sub-bullets — the detail header, Today's active card, Today's hero volume (and the rest of the "Both Home…" bullet after "read identically.") | Current behaviour ("Session detail", "The session title on Today") |
| "Error surfacing" | Current behaviour "Deleting"; mechanism → `docs/features/settings-export.md` |
| "Session detail — voice-note playback" | `docs/features/voice-notes.md` (one home); a pointer in Scope |
| "Known issues" — calendar flicker | Known issues |
| "Changelog" | History (the archive) |
