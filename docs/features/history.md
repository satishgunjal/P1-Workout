# History

The record of finished workouts: the History tab's calendar and list, the session detail with its edit mode, how a
workout or one of its exercises is deleted, and the derived session title that Home and History share.

## Scope

**Owns:** the History card order; delete and discard (what is deleted, in what order, and from where); the
finished-only scoping of what counts as history, including the export's; the derived session title and date line
on every screen that shows one (Today's cards, `SessionRow`, the session-detail header); and the session-detail
screen's own layout (its header, totals strip and variation cards) and its edit mode ("Edit" / "Done"; the plain view
changes nothing); editing a set of a finished workout (the Edit Set sheet, its draft, Update, Cancel and the failed
save); deleting a set of a finished workout (the row's trash, "Delete Set?", and the last set of an exercise or of the
workout); adding a set to a finished workout (a card's "Add Set", the Add Set sheet, Add and the failed save).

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
- **HI3** — Whole-session delete lives in two places: History detail, via last-variation cascade, and a Coach card the user confirms (`docs/features/coach.md` C22). No delete control on History list rows. *(Amended 2026-12-28, operator-approved; original kept below.)*
  Original, verbatim: “Whole-session delete lives ONLY in History detail via last-variation cascade. No delete control on History list rows.”
  *formerly "Delete & Discard" bullet 2 · decisions.md: none — v1 · amended 2026-12-28 by operator decision (wording approved): a Coach card the user confirms is the second place a whole workout is deleted — decisions.md: 2026-12-28 — Coach's cards: one card for a whole request, and Coach knows what was tapped; the original is kept above*
- **HI4** — Variation delete removes that variation's sets AND its ExerciseNote (no orphan notes).
  *formerly "Delete & Discard" bullet 3 · decisions.md: none — v1*
- **HI5** — No SwiftData cascade — sessions/sets/notes are flat tables linked by sessionID. Every delete must be EXPLICIT (sets, notes, then session).
  *formerly "Delete & Discard" bullet 4 · decisions.md: none — v1*
- **HI6** — Export (BackupService) filters to status=="finished" and scopes sets/notes to finished session IDs.
  *formerly "Delete & Discard" bullet 5 · decisions.md: none — v1*
- **HI7** — Session title is **derived** at display time (not stored, not a routine name), via `Utilities/SessionFormatting.swift`, in two parts: - **Exercise line:** cap at 2, then `· +N more`; each exercise is followed by the variation parts all its sets in that session share, in catalog order — e.g. `Pull-up, Bench Press · Dumbbell`. - **Date line:** weekday-prefixed short date joined by the ` · ` separator — e.g. `Wed · Jul 22` — with the year only when the date is not in the current year — e.g. `Fri · Oct 17, 2025`. - Both Home (`TodayView`, `SessionRow`) and History use the same `SessionFormatting` helper so the two screens read identically. *(Amended 2026-11-02, operator-approved; original kept below.)*
  Previous wording (the first amendment, 2026-10-18), verbatim: “Session title is **derived** at display time (not stored, not a routine name), via `Utilities/SessionFormatting.swift`, in two parts: - **Exercise line:** cap names at 2, then `· +N more` — e.g. `Bench Press, Squat · +1 more`. - **Date line:** weekday-prefixed short date joined by the ` · ` separator — e.g. `Wed · Jul 22` — with the year only when the date is not in the current year — e.g. `Fri · Oct 17, 2025`. - Both Home (`TodayView`, `SessionRow`) and History use the same `SessionFormatting` helper so the two screens read identically.”
  Original, verbatim: “Session title is **derived** at display time (not stored, not a routine name), via `Utilities/SessionFormatting.swift`, in two parts: - **Exercise line:** cap names at 2, then `· +N more` — e.g. `Bench Press, Squat · +1 more`. - **Date line:** weekday-prefixed short date joined by the ` · ` separator — e.g. `Wed · Jul 22`. - Both Home (`TodayView`, `SessionRow`) and History use the same `SessionFormatting` helper so the two screens read identically.”
  *formerly "Session title (derived)" — the LOCKED session-title rule · decisions.md: 2026-07-25 — Fixed 6 pre-existing v1 UI-drift findings (ui-reviewer's first run) · amended 2026-10-18 by operator decision (wording approved) · amended 2026-11-02 by operator decision (wording approved): each exercise in the exercise line is followed by the variation parts all its sets in that session share, read from the variationKey — Home, History and the finish sheet's chips alike; the previous wording and the original are kept above*
- **HI8** — A finished workout changes only in two places: the session detail's edit mode, entered with "Edit" and left with "Done", and a Coach card the user confirms, which names the workout's date. Outside edit mode the session detail has no control that changes anything. In edit mode: a set's load, reps, RIR and working / warm-up kind can be edited; a set can be deleted, after a confirmation; a set can be added to a variation already in the workout; an exercise or the whole workout can be deleted (HI3, HI4). Each change saves on its own. Not editable: a set's exercise or variation, the workout's date and times, and its notes (`docs/features/voice-notes.md` VN21). Through Coach: a set's load, reps, RIR and working / warm-up kind can be edited; a set can be deleted while another set of its variation remains; a set can be added to a variation already in the workout; an exercise or the whole workout can be deleted, each through a card that names what is deleted and says it cannot be undone (`docs/features/coach.md` C22). *(Amended 2026-12-01 and 2026-12-28, operator-approved; the previous wording and the original kept below.)*
  Previous wording (as amended 2026-12-01), verbatim: “A finished workout changes only in two places: the session detail's edit mode, entered with "Edit" and left with "Done", and a Coach card the user confirms, which names the workout's date. Outside edit mode the session detail has no control that changes anything. In edit mode: a set's load, reps, RIR and working / warm-up kind can be edited; a set can be deleted, after a confirmation; a set can be added to a variation already in the workout; an exercise or the whole workout can be deleted (HI3, HI4). Each change saves on its own. Not editable: a set's exercise or variation, the workout's date and times, and its notes (`docs/features/voice-notes.md` VN21). Through Coach: a set's load, reps, RIR and working / warm-up kind can be edited; a set can be deleted while another set of its variation remains; a set can be added to a variation already in the workout. Coach never deletes an exercise or a whole finished workout.”
  Original, verbatim: “A finished workout changes only in the session detail's edit mode, entered with "Edit" and left with "Done". Outside edit mode the session detail has no control that changes anything. In edit mode: a set's load, reps, RIR and working / warm-up kind can be edited; a set can be deleted, after a confirmation; a set can be added to a variation already in the workout; an exercise or the whole workout can be deleted (HI3, HI4). Each change saves on its own. Not editable: a set's exercise or variation, the workout's date and times, and its notes (`docs/features/voice-notes.md` VN21).”
  *decisions.md: 2026-11-28 — Edit finished workouts, History first: an edit mode, and an edit never moves a workout in time · new 2026-11-28 by operator decision (wording approved) · amended 2026-12-01 by operator decision (wording approved): a Coach card the user confirms is the second place a finished workout changes, with Coach's limits — decisions.md: 2026-12-01 — Coach edits a finished workout: a card that names the workout's date · amended 2026-12-28 by operator decision (wording approved): through a Coach card an exercise or the whole workout can be deleted — decisions.md: 2026-12-28 — Coach's cards: one card for a whole request, and Coach knows what was tapped; the previous wording and the original are kept above*
- **HI9** — An edit never moves a finished workout in time. An edited set keeps its `loggedAt`. An added set takes the `loggedAt` of the last set of its variation in that workout and goes last (`orderIndex` = the session's highest + 1). The session's `startedAt`, `finishedAt`, `dayKey` and `lastInteractionAt` never change. WHY: charts, PRs and rest times read `loggedAt`; a correction made today must count on the day the set was done.
  *decisions.md: 2026-11-28 — Edit finished workouts, History first: an edit mode, and an edit never moves a workout in time · new 2026-11-28 by operator decision (wording approved)*

## Current behaviour

### The History tab
A month calendar (days with a finished workout are filled; today is ringed; "N workouts in <month>"), then the
finished workouts grouped by period ("This Week", "Last Week", …; each workout under its own day's period, see "The
weeks"), newest first. Each row is a `SessionRow`: the HI7 title and date, the set count, volume and duration, set
notation from `SetFormatting`, and the excluded-volume note when a workout mixes kg with stack or band sets. Rows have no delete control (HI3). Tapping a row opens the
session detail.
**The list after a workout is added or deleted.** The list is one `LazyVStack` with one lazy child for each period
title and one for each row — never one child for a whole period. Its identity is the workouts' ids
(`.id(sessions.map(\.id))`), so it is a NEW list whenever a workout is added or deleted, on this screen, in the logger
or by Coach. It is then put back at the workout that was at the top of the screen when the list last came to rest, or
if that one was deleted, at the next one that was on screen (`HistoryListPlace`). When the newest workout was on
screen, nothing is scrolled: the top of the list keeps its place by itself.
**A row follows an edit with no relaunch.** An edit of a finished workout changes no `WorkoutSession` (HI9), so
`SessionRow` reads its sets through a live per-session query (`@Query` filtered by the session's id, in `orderIndex`
order): its exercise line (`VariationFormatting.sessionExerciseEntries` over those sets — what
`WorkoutRepository.exerciseNames` computes over the same ordered sets) and its working-set count come from them, so a
set added or deleted in the session detail shows on the row at Back. The volume and the excluded-volume note stay on
`WorkoutRepository.sessionVolume` (the metric rule stays in the repository), re-read whenever the row redraws; a load
or reps edit redraws it too, since that read goes over the same context's sets. Today's "Earlier" rows are the same
`SessionRow`.
Files: `Views/HistoryView.swift`, `Views/SessionRow.swift`, `Utilities/SessionFormatting.swift`.

### The exercise line (HI7)
One shared function names a session's exercises: `VariationFormatting.sessionExerciseEntries`, over ALL the session's
sets (working and warm-up), taken in `orderIndex` order. One entry per exercise, in first-appearance order; each is
the exercise's name, then ` · ` and the variation parts EVERY one of its sets in that session shares, in the catalog's
dimension order (`docs/features/exercise-catalog.md` EC2) — read from each set's `variationKey` (CLAUDE.md
architecture #3), never `set.attributes`. A part that differs between its
sets is dropped; when nothing is shared, or the exercise has no dimensions (Dip), the entry is the bare name. Built-in
and custom exercises alike, archived customs included. `SessionFormatting.exerciseTitle` then joins the entries with
`, `, caps them at 2 and adds `· +N more`. A session of pull-ups in three grips and flat, incline and decline dumbbell
bench reads `Pull-up, Bench Press · Dumbbell`; the same with barbell, `Pull-up, Bench Press · Barbell`.
Every title line goes through it — `SessionRow` (the History list and Today's "Earlier", over its live per-session
query's sets in `orderIndex` order), the session-detail header and Today's "Last Workout" card (these two through
`WorkoutRepository.exerciseNames`, which feeds it the session's `orderedSets`) and Today's active and stale cards —
and so do the logger's finish-sheet chips (owned by `docs/features/logger.md`).
On ONE line — `SessionRow`, Today's "Last Workout", active and stale cards — the line is drawn by ONE shared view,
`SessionTitleLine`, so Home and History stay identical. A capped title is drawn in two pieces
(`SessionFormatting.exerciseTitleParts`): the names, which shorten with "…" when the line is too narrow, and the cap
marker `· +N more`, which is never cut off — "Bench Press · Flat · Barbell, Squat · Low b… · +1 more", never
"…Squat · Low b…" with the third exercise gone. The text is unchanged: the two pieces joined by one space are
`exerciseTitle`. VoiceOver reads the line as one static text, the whole title with the count. The session-detail
header has no line limit — it wraps — so it keeps its single `exerciseTitle` text.
Files: `Utilities/VariationFormatting.swift`, `Utilities/SessionFormatting.swift`, `Views/SessionTitleLine.swift`,
`Repository/WorkoutRepository.swift` (`exerciseNames`).

### The date line (HI7)
A workout's date line is made from the WORKOUT'S DAY: its stored day, `WorkoutSession.dayKey` ("yyyy-MM-dd", written
once at the start and never changed, HI9), read as plain numbers and never shifted by the phone's time zone — so after
a flight the row still says "Fri · Nov 27" where the calendar marks Friday 27 November. A stored day is readable only
when it is exactly "yyyy-MM-dd" in ASCII digits and names a real Gregorian date; for an unreadable one ("", "2026-11",
"2026-02-30" — never read as a day in March) the line falls back to the day of `startedAt` in the phone's time zone of
now. The pure day logic has one home, `Utilities/WorkoutDay.swift` (`WorkoutDay`); a day is placed in a fixed
Gregorian calendar in UTC, so its weekday is the date's own whatever the phone's zone. `SessionFormatting.dateLabel(for:)`
formats it in the same form as `SessionFormatting.dateLabel` (one shared format code): "Fri · Nov 27", with the year
only when the day's year is not the year of the phone's day of now — "Fri · Oct 17, 2025". The look of the line is
unchanged, and nothing stored is written or repaired. Each place takes its text from one static function of its own
view, which builds the `WorkoutDay` and calls `dateLabel(for:)`: the History and Earlier rows
(`SessionRow.dateText(for:)`), Today's "Last Workout" card (`TodayView.lastWorkoutDateText(for:)`), and the session
detail's title and header (`SessionDetailView.dateLine(for:)`); Analytics' notes rows do the same
(`docs/features/analytics.md`).
Files: `Utilities/WorkoutDay.swift`, `Utilities/SessionFormatting.swift`, `Views/SessionRow.swift`,
`Views/TodayView.swift`, `Views/SessionDetailView.swift`.

### The weeks
History's period titles and Today's week figures read the WORKOUT'S DAY — its stored day, or for an unreadable one the
moment's day in the phone's zone, as on the date line — against the phone's week; never `startedAt`. A week is seven
days beginning on the phone calendar's first weekday. "This Week" holds the phone's day of now (the Gregorian day of
now in the phone's zone); "Last Week" is the seven days before it. Any other workout stands under the month and year
of its day, "LLLL yyyy" ("November 2026") — a workout stored a day ahead of this week too, under its month, never
"This Week". The periods keep their order of first appearance, and the list stays ordered by `startedAt`, newest
first. Today's "N workouts this week" (`TodayView.workoutsThisWeekCount`) and its working-set count
(`WorkoutRepository.workingSetsThisWeek`, warm-ups excluded) count the FINISHED workouts whose day is in this week. The
rule lives in `Utilities/WorkoutDay.swift` (`WorkoutDay.weekPlace`): the days are counted in the fixed Gregorian
calendar in UTC, never through a time zone. Today's week dots and the streak are not part of this rule.
Files: `Utilities/WorkoutDay.swift`, `Views/HistoryView.swift` (`weekBucketTitle(for:now:calendar:locale:)`),
`Views/TodayView.swift`, `Repository/WorkoutRepository.swift`.

### Session detail
Opened from a History row or from Today's "Last Workout" card — one shared view, `SessionDetailView`. The header
shows the exercise line through `SessionFormatting.exerciseTitle` (HI7, in its existing uppercase caption style —
"PULL-UP, BENCH PRESS · DUMBBELL"), the date as HI7's date line — "Tue · Aug 18" (with the year only outside the
current year), on both the screen's title and the header (`SessionDetailView.dateLine(for:)`, see "The date line"
below) — and a totals strip —
volume · set count · "N exercises" (the logger's strip has no exercise count, LG10) — with the excluded-volume
note when it applies. Below it, one `VariationCard` per variation in first-appearance order (HI1): the variation,
its volume and e1RM, its sets as plain 1-based positions (LG4), and its note with listen-only playback (owned by
`docs/features/voice-notes.md`).
**The plain view and edit mode.** The navigation bar's trailing item is one text button: "Edit" in the plain view,
"Done" in edit mode; tapping it switches between the two. The plain view has no control that changes anything — no
card trash button, and each set row is the plain row (its position, notation, "W" tag and RIR tag) with no button.
Edit mode shows each card's trash button in its head (see "Deleting"), and makes each set row ONE button: the same
row with a pencil (`pencil`, `.subheadline`, `.secondary`) after the RIR tag, which VoiceOver reads as "Edit set
{n}" — n the set's 1-based position in its card (LG4) — and which opens the Edit Set sheet (see "Editing a finished
workout"). The row button is the first child of its row; beside it, as the second child and never inside it, stands
the set's trash button (`trash`, `.subheadline`, `.tertiary`), which VoiceOver reads as "Delete set {n}" and whose tap
never opens the sheet (see "Editing a finished workout" — deleting a set). The plain view has neither.
Edit mode also shows, in each card, an **"Add Set"** row under the card's last set row and above its note: one plain
button (`plus.circle` and the text "Add Set", blue, the card's full width), which VoiceOver reads as "Add Set" and
which opens the Add Set sheet for that card's variation (see "Editing a finished workout" — adding a set). The plain
view has none.
Edit mode is view state only, never stored: it ends when the screen is left (Back, or any other way off the screen),
so the screen always opens in the plain view, from History and from Today alike; opening and closing the Edit Set
or Add Set sheet leaves it on. The Back button stays available in edit mode — it is the bar's leading item, "Edit" /
"Done" the trailing one.
**When its workout is no longer stored, the screen closes itself.** The screen judges the workout it was OPENED for:
it keeps that workout's id (`openedForID`, view state whose first value survives a rebuilt link) and reads the workout
live, by its id (a second `@Query`, `storedSession`). As soon as that workout is no longer stored — deleted by Coach's
workout delete card, or by anything else than this screen's own two delete buttons — or a rebuilt link hands the open
screen another workout, the screen leaves the navigation stack it was pushed on, back to the list it was opened from:
a History row, Today's "Last Workout" card or one of Today's "Earlier" rows. (Today's card is built from the newest
finished workout, so once that workout is deleted the card's link names the previous one; the open screen never shows
that other workout — it draws no header and no card for it while it closes.) In edit mode as in the plain view; and
also when the workout goes while Coach's cover is over the screen, so closing Coach shows that list, never an empty
detail nor another workout's (the close waits while the screen is off screen and happens as soon as it shows again —
`closeIfGone()`, also called from `.onAppear`). It closes ONCE: one guard (`closeOnce()`) is shared with the own
delete buttons' close, so the list's own screen is never popped with it. Nothing is said about it — no message, toast,
alert or dialog; Coach's own "Deleted — …" line is the only word about the delete. A change that leaves the workout stored never closes it: an
exercise deleted (the rest of the cards stay), a set edited, added or deleted — by Coach or on this screen.
Files: `Views/SessionDetailView.swift` (`SessionDetailView`, `VariationCard`; `closeOnce()`, `closeIfGone()`);
`Views/SessionDetailSetRow.swift` (a set row, plain or the "Edit set {n}" button with its "Delete set {n}" trash);
`Views/SessionDetailAddSetRow.swift` (a card's "Add Set" row); `Views/HistoryView.swift` (the row that opens it).
UI test: `SessionDetailGoneUITests` — Coach's workout delete card confirmed over the open detail closes it to the
History list, with no row for that workout; Coach's exercise delete card leaves it open, showing the other exercise.
Screenshots: `screenshots/history/history-10-detail-plain-dark.png` (the plain view: "Edit", no trash button), from
`SessionDetailEditModeUITests`; `history-11-detail-edit-mode-dark.png` (edit mode: "Done", each card's trash, the set
rows with their pencil and trash, "Add Set" under each card's last row), from `SessionDetailAddSetUITests`;
`history-04` to `history-08` (`HistoryScreenshotTests`) are also taken in the plain view.

### Editing a finished workout
In edit mode, tapping a set row opens the **Edit Set** sheet (`SessionDetailSetSheet`, opened with
`.sheet(item:)` from `SessionDetailView`): a navigation bar titled "Edit Set" with no buttons, then
- **the naming line** — `FinishedWorkoutEdit.namingLine`: the card's exercise name and variation
  (`SetFormatting.variationSubtitle`), the non-empty parts joined by " · ", then " · Set {n}" — "Bench Press · Flat ·
  Barbell · Set 1", "Dip · Set 2";
- **Working / Warmup**, a segmented choice;
- **the load**, by the set's entry style — the logger's `LoadEntryStyle.resolve` over the exercise's catalog
  `loadKind` and `loadType` (an exercise missing from the catalog reads as `external`, the barbell style), with
  Dumbbell read from the set's `variationKey` (`equipment=dumbbell`), never `set.attributes` — under the logger's
  title and caption (`LoadEntryText`, the bar figure from `barWeightKg`): barbell or dumbbell, − / a weight field / +
  (step 0.5 lbs or 0.25 kg, never below 0), beside the reps as in the logger; bodyweight, full width with the reps
  under it, an inline BW / Added / Assisted choice and, for Added or Assisted, "Added ({unit})" / "Assisted ({unit})"
  over a positive magnitude field — the sign comes only from the choice (LG16), never from typed text, and never a
  second sheet; stack, − / the position / + (never below 1); band, a label field ("e.g. Green") with quick-pick chips
  of the exercise's earlier labels (`WorkoutRepository.distinctBandLabels`);
- **Reps**, − / the count / + (never below 1), and **RIR**, the chips 0, 1, 2, 3, "4+" (tapping the selected chip
  clears it, LG8);
- **Cancel** and **Update**, two equal-width buttons on one row pinned above the keyboard (Update filled blue,
  disabled for a band set whose label is empty or spaces only; while it is, a line under the row, in the same pinned
  bar, reads "Enter a band label to update this set" — `docs/features/load-model.md` "Entering a load"). There is no
  Delete in this sheet.
No field is focused when it opens. A typed weight or magnitude is read as the logger reads one (a comma is a point;
a text that is not a number ≥ 0 keeps the value before it) when its field loses focus and at Update.
Its values are a pure draft, `FinishedWorkoutEditDraft`, built from the set (kind, reps, RIR, and its load in the
display unit). **An untouched load is stored unchanged:** until the user really changes the load — a step, a typed
value different from the shown one, another bodyweight choice, a new stack position or band label — Update stores the
set's four stored load values exactly (`loadMode`, `externalLoadKg`, `stackPosition`, `bandLabel`), so 61.2 kg shown as
"135" lbs stays 61.2 kg when only the reps change. A changed load is stored the logger's way: the display value (for
bodyweight the signed value from the choice and magnitude) → kg → `resolveLoadMode` → `normalizedLoadFields` with only
the style's own field — so Assisted 20 lbs is a negative kg with the mode "assisted", BW is 0 and "bodyweight", a stack
set keeps no kg and a band set its trimmed label and no kg.
**Update** writes through `WriteCommandExecutor.updateSet`, origin `.userUI`, built by the logger's
`LoggerSetWriteExecutor.make(_:for: .update)`; on success the sheet closes and the screen stays in edit mode, the row
showing the new values. **Cancel** or a swipe down closes the sheet and saves nothing. **A failed save** shows the toast
"Couldn't save the set — please try again" (CLAUDE.md CRUD-failure surfacing), keeps the `[FitLog] ⚠️` log and keeps the
sheet open with the typed values, so one more Update retries; the executor put the set's stored values back, so its row
behind the sheet shows them meanwhile.
**What an edit never changes** (HI9): the set's `loggedAt`, its exercise and variation, and the session's `startedAt`,
`finishedAt`, `dayKey` and `lastInteractionAt` — `updateSet` stamps times only for an ACTIVE session.
Files: `Views/SessionDetailSetSheet.swift` (`SessionDetailSetSheet`, `SessionDetailSetEditTarget`),
`Views/SessionDetailSetRow.swift`, `Views/SessionDetailView.swift`, `Utilities/FinishedWorkoutEditDraft.swift`,
`Utilities/FinishedWorkoutEdit.swift` (`namingLine`), `Views/ActiveWorkoutSetWrites.swift` (the executor, owned by
`docs/features/logger.md`), `Agent/WriteCommandExecutor.swift`.
Screenshots: `screenshots/history/history-12-edit-set-sheet-barbell-dark.png` (Bench Press · Flat · Barbell set 1:
Working, 135, 8, RIR 2, Cancel and Update) and `history-13-edit-set-sheet-bodyweight-dark.png` (the pull-up's −20 × 6:
Assisted, 20), from `SessionDetailEditSetUITests`; `screenshots/trust-fixes/trust-fixes-05-history-edit-set-band-reason-dark.png`
(a band set with no label: Update disabled, the line under the row), from `TrustFixesBandReasonUITests`.

**Adding a set.** In edit mode, a card's "Add Set" opens the **Add Set** sheet — the same `SessionDetailSetSheet`, from
the same `.sheet(item:)`, in its add mode (`SessionDetailSetSheetMode.add`; editing is `.edit(number:)`). It is filled
from the card's LAST set — `FinishedWorkoutEdit.lastSet(variationKey:in:)`, the set of that card's `variationKey` with
the highest `orderIndex` among the session's sets, never another card's — through
`FinishedWorkoutEditDraft(addingAfter:…)`: the same load, reps and working / warm-up kind, and **no RIR selected**. It
differs from the Edit Set sheet only in its title, "Add Set"; its naming line, which has no set number —
`FinishedWorkoutEdit.namingLine` with no number, "Bench Press · Flat · Barbell", or the bare name ("Dip"); and its right
button, **Add** instead of Update. Every control, identifier and rule above is the same (no Delete; Add disabled for a
band set with no label, the line under the row then reading "Enter a band label to add this set"; a typed weight or
magnitude read at Add).
**Add** builds a NEW set on every tap with `FinishedWorkoutEdit.addedSet` from the draft's stored fields — its
identity and `loggedAt` from the variation's last set, `orderIndex` the session's highest + 1 (HI9) — so the new row
shows LAST in its card; the set is never kept between taps. It logs it through `WriteCommandExecutor.logSet`, origin
`.userUI`, built by the logger's `LoggerSetWriteExecutor.make(_:for: .log)`; on success the sheet closes and the screen
stays in edit mode. No rest timer starts and no notification is scheduled, and the session changes in no field —
`logSet` stamps `lastInteractionAt` only for an ACTIVE session. **Cancel** or a swipe down stores nothing. **A failed
save** stores nothing — `logSet` takes the unsaved set back out — shows the toast "Couldn't save the set — please try again"
(CLAUDE.md CRUD-failure surfacing), keeps the `[FitLog] ⚠️` log and keeps the sheet open with its values, so one more
Add retries and stores exactly one set.
Files: `Views/SessionDetailSetSheet.swift` (`SessionDetailSetSheetMode`, `add()`), `Views/SessionDetailAddSetRow.swift`,
`Views/SessionDetailView.swift`, `Utilities/FinishedWorkoutEdit.swift` (`lastSet`, `addedSet`, `namingLine`),
`Utilities/FinishedWorkoutEditDraft.swift` (`init(addingAfter:…)`).
Screenshots: `screenshots/history/history-15-add-set-sheet-dark.png` (Add Set for Bench Press · Flat · Barbell: 145, 6,
Working, no RIR, Cancel and Add), from `SessionDetailAddSetUITests`;
`screenshots/trust-fixes/trust-fixes-06-history-add-set-band-reason-dark.png` (a band set with no label: Add disabled,
the line under the row), from `TrustFixesBandReasonUITests`.

**Deleting a set.** In edit mode, a set's trash button ("Delete set {n}") asks one of three questions, picked by the
pure `FinishedWorkoutEdit.deleteQuestion(for:in:)` over the session's sets — matched by `variationKey`, never
`exerciseID`, so Flat and Incline bench are two variations:
- **another set of the same variation remains** → **"Delete Set?"** (`SessionDetailSetDeleteDialog`, a confirmation
  dialog with its title shown) with the message `FinishedWorkoutEdit.deleteSetMessage` — "This removes set {n}
  ({notation}) from this workout.", n the set's position in its card (LG4) and the notation the row's own text
  (`SetFormatting.notation`), e.g. "This removes set 2 (145 × 6) from this workout." — and the buttons "Delete"
  (destructive) and "Cancel". "Delete" removes that one set through `WriteCommandExecutor.deleteSet`, origin
  `.userUI`, built by the logger's `LoggerSetWriteExecutor.make(_:for: .delete)`. The variation's note (text and
  recording) stays; no other set's `orderIndex` changes — the remaining rows simply show their new 1-based positions;
  the screen stays in edit mode. "Cancel", or dismissing the dialog, deletes nothing.
- **the only set of its variation, in a workout with other variations** → the card trash's own **"Delete Exercise?"**
  and its `deleteVariation` delete — the set and the variation's note and recording (HI4); see "Deleting".
- **the only set of the workout** → the card trash's own **"Delete Workout?"** and its `deleteSession` delete; the
  screen closes and the workout's row leaves History (HI3); see "Deleting".
So no delete leaves a card with no set or a workout with no set.
**A failed set delete** changes nothing — `deleteSet` rolls its own delete back — and shows the toast "Couldn't delete
the set — please try again" (CLAUDE.md CRUD-failure surfacing), keeping the `[FitLog] ⚠️` log; the dialog closes, both rows
stay, the screen stays in edit mode, and one more delete retries.
Files: `Views/SessionDetailSetDelete.swift` (`SessionDetailSetDeleteDialog`, `SessionDetailSetDeleteTarget`),
`Views/SessionDetailView.swift` (the routing), `Views/SessionDetailSetRow.swift` (the trash),
`Utilities/FinishedWorkoutEdit.swift` (`deleteQuestion`, `deleteSetMessage`).
Screenshot: `screenshots/history/history-14-delete-set-dialog-dark.png` ("Delete Set?" for Flat · Barbell set 2, the
message "This removes set 2 (145 × 6) from this workout."), from `SessionDetailDeleteSetUITests`.

**Through Coach.** Coach can change a set's RIR, edit its load, reps or working / warm-up kind, delete it, or add a
set to a variation already in the workout, in a finished workout, with a card the user confirms that names the
workout's date ("Mon · Nov 23 — Edit Bench Press · Flat · Barbell: …", "Mon · Nov 23 — Log Bench Press · Flat ·
Barbell: …"; the words: `docs/features/coach.md` "Confirmation cards"). The Confirm writes through the same
`WriteCommandExecutor.updateSet`, `updateSetRIR`, `deleteSet` or `logSet` as these sheets and dialogs, origin
`.agent`, so HI9 holds by the executor's own rule: the set's `loggedAt` and the session's `startedAt`, `finishedAt`,
`dayKey`, `lastInteractionAt` and status stay, and a deleted set takes nothing else (the note and recording stay, no
other set's `orderIndex` changes). An added set is built by the same `FinishedWorkoutEdit.addedSet` as Add — its
variation's identity, attributes and `loggedAt` from that variation's last set, `orderIndex` after the workout's
highest — and starts no rest timer and schedules no notification. Coach's set delete never deletes the only set of a
variation — that is "Delete Exercise?" or "Delete Workout?" here — so it refuses and names Coach's exercise delete
card instead (see "Deleting"); and it adds a set only to a variation the workout already has, refusing any other. How it works: `docs/features/agent-layer.md` ("A set of a
finished workout: a card that names its date", "A set added to a finished workout").

### Deleting
- **The card's trash button is shown in edit mode only** (see "Session detail"); the plain view has none.
- **A set's trash button** (edit mode only) deletes one set through "Delete Set?" while its variation keeps another
  set; the last set of an exercise is routed into the "Delete Exercise?" below, and the last set of the workout into
  "Delete Workout?" — the same dialogs and deletes as the card's trash (see "Editing a finished workout").
- **One exercise:** the card's trash button → "Delete Exercise?" → `WriteCommandExecutor.deleteVariation` →
  `WorkoutRepository.deleteVariation`, which deletes that variation's sets and its notes (and their audio files),
  and the session too if no sets remain (HI4, HI5); the screen closes if the session is gone.
- **The whole workout (HI3):** the trash button on the LAST remaining card asks "Delete Workout?" instead, and
  deletes through `WriteCommandExecutor.deleteSession` → `WorkoutRepository.deleteSession`: sets, then notes, then
  the session (HI5); then their audio and the session's own voice note. The screen then closes.
- **Through Coach (HI3, HI8; `docs/features/coach.md` C22):** Coach's two red delete cards, for a FINISHED workout
  only and each confirmed by the user, delete through the same executor methods as the session detail, origin
  `.agent` with the confirmation token: the workout card ("Delete this workout?") through
  `WriteCommandExecutor.deleteSession`, the exercise card ("Delete this exercise from the workout?") through
  `WriteCommandExecutor.deleteVariation` — so the same one all-or-nothing save below, the recordings removed after
  it. The exercise card is refused at the tap when the workout's sets are no longer the ones the card showed, so it
  never cascades into the whole workout; a workout's only exercise is offered as the workout card instead. Confirming
  the workout card closes an open detail of that workout, with no word (see "Session detail"), so closing Coach shows
  the list it was opened from; the exercise card leaves the detail open, showing the remaining exercises. The words
  and checks: `docs/features/coach.md` "Confirmation cards".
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
- A failed delete shows the toast that names it — "Couldn't delete the workout — please try again", "Couldn't delete
  the exercise — please try again", "Couldn't delete the set — please try again" (a discard: "Couldn't discard the
  workout — please try again"); Coach's card for the same action shows the same text and is left pending — and keeps
  the `[FitLog] ⚠️` log. A
  failed discard in the logger's finish sheet does not end the workout: the sheet stays open. A failed "Delete
  Workout" in the session detail likewise leaves the screen open, and a failed set delete leaves the set and its row.
  The ghost cleanup has no user behind it, so its failure is only logged, and it runs again at the next launch.
Files: `Views/SessionDetailView.swift`, `Views/SessionDetailSetDelete.swift`, `Agent/WriteCommandExecutor.swift`,
`Repository/WorkoutRepository.swift`; Coach's delete cards: `Agent/WriteToolExecutorWorkoutDelete.swift`,
`Agent/AgentWorkoutDeleteCheck.swift`, `Agent/ConfirmedAgentWrite.swift`.

### Finished-only scoping (HI6)
`BackupService` exports only `status == "finished"` sessions, with sets and notes filtered to those session IDs.
Files: `Repository/BackupService.swift`, `Repository/WorkoutRepository.swift`.

### The session title on Today
Today's "Workout in Progress" card and its stale form ("Workout Still Active") name EVERY exercise of the active
workout, warm-ups included, through `SessionFormatting.exerciseTitle` (drawn by `SessionTitleLine`): the entries are
`TodayActiveCard.entries` — `sessionExerciseEntries` over ALL the workout's sets, working and warm-up, in first-logged
(`orderIndex`) order — so an exercise logged only as warm-ups is named, and each one reads exactly as it will once the
workout is finished. The in-progress card's count is `TodayActiveCard.countText` — `SetFormatting.setCountText` over
ALL the workout's sets, of every exercise: "2 sets", "2 warmup sets", "2 sets · 1 warmup", "0 sets". It is also the
card's VoiceOver value (the card is labelled "Resume workout"). The stale card has no count. Both cards read the
workout's sets through a live query (`TodayActiveSessionSets`, filtered by the session's id), so a set logged or
deleted in the logger shows on the card as soon as the logger closes, with no relaunch.
Finished-workout surfaces keep counting WORKING sets only: the "Last Workout" card, `SessionRow` (History and Today's
"Earlier"), the session detail and the weekly line. The "Last Workout" card uses the same title with the stat line
`count · volume · minutes · Top: <top set>` — the working-set count, the same volume as `SessionRow` and the detail
header, with `—` when only reps-only sets contributed — plus the excluded-volume note on its own line when it applies.
Both follow an edit of the finished workout with no relaunch: the "Last Workout" card counts through Today's live
working-set query (`allWorkingSets`), and `SessionRow` — Today's "Earlier" rows — reads its sets through its own live
per-session query (see "The History tab").
Files: `Views/TodayView.swift` (`activeSessionCard`, `staleSessionCard`, `lastWorkoutStatLine`),
`Views/TodayActiveCard.swift` (`TodayActiveCard`, `TodayActiveSessionSets`), `Views/SessionTitleLine.swift`,
`Utilities/SetFormatting.swift` (`setCountText`).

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
- **Coach deletes a finished workout, or one exercise of it, only through a confirmed card, through the same
  `deleteSession` / `deleteVariation`; the exercise card leaves the workout, its times and its other variation as they
  were; a workout changed since the card was made is refused** (HI3, HI8). → `AgentWorkoutDeleteConfirmTests`;
  the card itself → `AgentWorkoutDeleteProposeTests` (`docs/features/coach.md` "Rules for changing it").
- **The session detail's plain view has no control that changes anything; "Edit" enters edit mode and "Done" leaves
  it; a card's trash button shows in edit mode only and still asks "Delete Exercise?"; edit mode ends when the screen
  is left.** → UI `SessionDetailEditModeUITests`: the plain view from a History row shows "Edit" (tappable), no
  "Done", no card trash (identifier `sessionDetailCardTrash`), no "Add Set" and nothing named "Edit set 1" or "Delete
  set 1" (`testPlainView_fromHistoryRow_showsEditAndNoChangingControl`, which also saves `history-10`); "Edit" →
  "Done" and a trash on each of the two cards, "Done" → the plain view again
  (`testEditMode_editBecomesDone_cardsShowTrash_doneReturnsPlainView`); on the Squat and Deadlift workout a card's
  trash appears only in edit mode and asks "Delete Exercise?", not "Delete Workout?"
  (`testEditMode_cardTrash_asksDeleteExercise_onSquatAndDeadlift`); the same "Edit" from Today's Last Workout card,
  and the plain view again after Back and reopening
  (`testEdit_fromTodaysLastWorkoutCard_andEditModeEndsWhenTheScreenIsLeft`). Never draw a changing control outside
  edit mode, never store edit mode, and keep "Edit" / "Done" the bar's trailing item so Back stays its first button
  (`HistoryScreenshotTests.back()` taps the bar's first button).
- **In edit mode every set row is one button, "Edit set {n}" (n its position in its card); the plain view has none.**
  → UI `SessionDetailEditSetUITests.testEditMode_everySetRowAnswersToEditSet_doneRemovesThem` (Bench: none in the
  plain view, two "Edit set 1" and two "Edit set 2" and no "Edit set 3" in edit mode, none after "Done" and the plain
  "135 × 8" back; Squat and Deadlift: two "Edit set 1", one "Edit set 2"); the plain view's "nothing named Edit set 1"
  → `SessionDetailEditModeUITests` (above). Never put a set row's button in the plain view, and never put a second
  control inside the row button.
- **The Edit Set draft: built from a set it holds its kind, reps, RIR and load in the display unit; an untouched load
  is stored back EXACTLY; a changed load is stored the logger's way, the bodyweight sign only from the choice; stack and
  band carry no kg; a band label of spaces only cannot be saved; Dumbbell from the key.** →
  `FinishedWorkoutEditDraftTests`: barbell 61.2 kg built as 135 lbs and stored as 61.2 exactly with only the reps
  changed (no accuracy), steps and typed text (a comma, "abc", "", "-5", 0 never below 0, kg's 0.25 step), dumbbell from
  the key with attributes saying Barbell, BW / Added 11.3 / Assisted −9.1 built and stored unchanged exactly, BW →
  Assisted 20 negative, Assisted → BW 0, Added with no typing positive and a typed "-10" refused, stack 7 (no kg, never
  below 1), band "Green" (trimmed, no kg, spaces-only not savable), kind and RIR alone leaving the load, the Add draft
  with no RIR, and the naming line's four forms. Never re-read an untouched load from its rounded text, never take a
  sign from typed text, never read Dumbbell from `set.attributes`.
- **The Edit Set sheet: the naming line, the set's values, Cancel and Update only (no Delete); Update saves and leaves
  edit mode on; Cancel saves nothing; the bodyweight choice is in the same sheet; a failed save keeps the sheet open
  with the typed values while the row shows what is stored, and a retry saves.** → UI `SessionDetailEditSetUITests`:
  `testEditSetSheet_barbell_showsTheSet_updateSaves_staysInEditMode` ("Bench Press · Flat · Barbell · Set 1", Working,
  135, 8, RIR 2 alone selected, exactly "Cancel" and "Update", no "Delete"; reps + and Update → 135 × 9, 145 × 6 kept,
  "Done" still there; saves `history-12`), `testEditSetSheet_cancel_savesNothing`,
  `testEditSetSheet_bodyweight_assistedAddedBW_inTheSameSheet` (−20 × 6 → Assisted and 20, no "Edit load", no other
  bar after choosing Added; Added 10 → +10 × 6, Assisted with no typing → −10 × 6, BW → BW × 6, rows 1 and 2 kept;
  saves `history-13`), and with `-uitestFailFirstSetUpdate`
  `testFailedUpdate_keepsTheSheetOpen_rowShowsStoredValues_retrySaves` (the toast, the sheet open with 9 and 135, the row
  behind it still 135 × 8, the second Update → 135 × 9) and `testFailedUpdate_thenCancel_rowKeepsTheStoredValues`. That
  the sheet writes through `LoggerSetWriteExecutor.make(_:for: .update)` and `updateSet` with origin `.userUI` → the
  failed-save tests (the seam fails only that executor's Update) and review. The sheet's stack control on screen → NO UI
  GUARD (no UI test opens the sheet on a stack set; the draft tests cover its values).
- **The sheet's band control, and the line that says why Update or Add is disabled: with the label cleared the button is
  disabled and the line under the row reads that button's own text; with a label typed the line is gone and the button
  enabled.** → UI `TrustFixesBandReasonUITests`, with `-uitestSeedBand`:
  `testHistoryEditSet_updateSaysWhy_untilALabelIsTyped` (saves `trust-fixes-05`) and
  `testHistoryAddSet_addSaysWhy_untilALabelIsTyped` (saves `trust-fixes-06`); the texts → `BandLabelReasonTests`. The
  sheet's quick-pick chips, and an Update or Add that stores a changed label → NO UI GUARD (the draft tests cover the
  stored values). That the button's VoiceOver hint equals the line → NO GUARD (read in review). Keep the bar's identifier
  `editSetActions` and its two buttons: the line is a text, never a third button.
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
- **One title formatter on every surface** (HI7). → NO GUARD that each site calls it (ui-reviewer checks the sites,
  the cap-at-2 and the date forms); `SessionFormatting.dateLabel` is exercised by Coach's card tests
  (`AgentConfirmCardDetailTests`, `AgentDiscardSessionTests`).
- **A workout's date line is its stored day** (HI7) — the stored `dayKey`, or for an unreadable one the moment's day
  in the phone's zone, through `SessionFormatting.dateLabel(for:)` and `Utilities/WorkoutDay.swift`, with the year
  only when the day's year is not the phone's year of now. → `WorkoutDayTests` (east, west and near midnight; the
  year against the phone's today; the fallback for an unreadable stored day; reading the stored day exactly);
  `WorkoutDayDateLineTests` (`SessionRow.dateText`, `TodayView.lastWorkoutDateText` and Analytics' notes row each give
  the stored day's line); `ProgressReadoutAndDetailDateTests.testSessionDetailDate_isTheDateLine`
  (`SessionDetailView.dateLine(for:)`). That each screen CALLS its function → NO GUARD (ui-reviewer checks the sites).
- **The weeks read the workout's day** — History's period title, Today's "N workouts this week" and
  `WorkoutRepository.workingSetsThisWeek` place the stored day (or for an unreadable one the moment's day) in the
  phone's week, which begins on the calendar's first weekday; a day after this week is in neither week. →
  `WorkoutWeekTests.testHistoryGroup_isTheStoredDaysWeek_eastWestAheadMonthAndFirstWeekday` (east, west, a day ahead,
  the month, first weekday Monday), `testTodayWeekCount_countsByTheStoredDay` (an active workout never counted),
  `testWorkingSetsThisWeek_countsByTheStoredDay` (2, where `startedAt` gives 5). That HistoryView and TodayView CALL
  these functions → NO GUARD (review).
- **Each exercise entry is its name plus the parts ALL its sets share, from the key, in catalog order** (HI7, amended
  2026-11-02). → `SessionExerciseEntriesTests`: four typical sessions exactly
  (`testOperatorsSessions_exactTitles`), a shared part kept and a differing one dropped
  (`testSharedPartKept_differingPartDropped`), nothing shared → the bare name, a dimensionless exercise, empty
  `set.attributes` still labelled from the key (`testEmptyAttributes_stillLabelledFromTheKey`), catalog order
  (`testParts_inCatalogDimensionOrder`), warm-ups counted, first-appearance order, custom and archived exercises, and
  the cap with longer entries; `WorkoutRepositoryTests.testExerciseNames_distinctInFirstAppearanceOrder` (through the
  repository); UI `HistoryScreenshotTests.testHistoryStates` step 8 (a barbell row and a dumbbell row, each exactly).
  Never read `set.attributes` here — it can be empty; the `variationKey` is the source of truth (CLAUDE.md
  architecture #3).
- **Today's in-progress and stale cards name every exercise of the active workout, warm-ups included; the in-progress
  card counts all its sets ("2 sets · 1 warmup") and is up to date when the logger closes; finished-workout surfaces
  count working sets only.** → `TodayActiveCardTests` (a warm-up-only exercise named, warm-ups of one and working sets
  of another both in first-logged order and equal to `sessionExerciseEntries`, `orderIndex` not array order; the count
  for warm-ups only, both kinds, working only, no set, and across exercises); `TodayLastWorkoutCountTests` (a finished
  workout of 3 working sets and 2 warm-ups reads "3 sets" on the Last Workout card's line and the workout row, while
  `TodayActiveCard.countText` over the same sets reads "3 sets · 2 warmup"); UI
  `TodayActiveCardUITests.testActiveCard_countsAWarmupLoggedInTheLogger_afterClose_noRelaunch` (a warm-up logged in
  the logger, the logger closed → the card's value is "2 sets · 1 warmup", no relaunch); UI
  `TodayActiveCardUITests.testLastWorkoutCard_finishedWorkoutWithWarmups_reads3Sets` (a workout of 2 warm-ups and 3
  working sets logged and saved from a clean store → Today's Last Workout card, by its identifier
  `todayLastWorkoutCard`, and its History row read "3 sets", never "5 sets" or a warm-up count). Never build the
  active cards from the working-sets-only query, never give the stale card a count, and never count warm-ups on a
  finished workout's surface.
- **A failed delete shows the toast.** → NO GUARD (device-verified with the CRUD-UX gate, 2026-08-08), except the
  session detail's set delete → `SessionDetailDeleteSetUITests.testFailedDelete_showsTheToast_bothRowsStay_retryDeletes`
  (below). The texts themselves → `FailureTextTests`; which one each of Coach's delete cards gives →
  `CoachCardFailureTextTests`.
- **A set's delete asks the question that fits: "Delete Set?" while its variation keeps another set; the variation's
  only set → "Delete Exercise?"; the workout's only set → "Delete Workout?" — matched by `variationKey`, never
  `exerciseID`; the message names the set's position and its row's notation.** → `FinishedWorkoutEditDeleteQuestionTests`
  (flat ×2 beside incline ×2, dip ×2 alone and the middle of three pull-ups → `.set`; squat ×2 + deadlift ×1 → the
  deadlift `.exercise`, a squat `.set`; squat ×1 + deadlift ×1 → both `.exercise`; flat ×1 + incline ×2 of one exercise
  → flat `.exercise`, incline `.set`; dip ×1 alone → `.workout`; the message exactly, the real minus kept; arrays not in
  `orderIndex` order). Never match by `exerciseID`, never let a set question remove a variation's or a workout's last
  set.
- **On screen: every set row in edit mode has its trash "Delete set {n}", none in the plain view or after "Done", and
  its tap never opens the Edit Set sheet; "Delete Set?" has its exact title and message; "Delete" removes only that set
  — the note stays, the other card is untouched, the screen stays in edit mode — and "Cancel" nothing; the last set of
  an exercise asks "Delete Exercise?" and removes its card; the workout's last set asks "Delete Workout?", closes the
  screen and takes the row off History; a failed delete shows the toast and leaves both rows, and a retry deletes.** →
  UI `SessionDetailDeleteSetUITests`: `testDeleteSet_dialogWording_cancelKeepsBothRows` (saves `history-14`),
  `testDeleteSet_delete_removesOnlyThatSet_noteStays_otherCardUntouched`,
  `testLastSetOfExercise_asksDeleteExercise_confirmRemovesDeadliftKeepsSquat`,
  `testLastSetOfWorkout_dip_setQuestionThenWorkoutQuestion_closesAndRowIsGone`,
  `testEditMode_everySetRowAnswersToDeleteSet_doneRemovesThem_trashNeverOpensTheSheet`, and with
  `-uitestFailFirstSetDelete` `testFailedDelete_showsTheToast_bothRowsStay_retryDeletes`; the plain view's "nothing
  named Delete set 1" → `SessionDetailEditModeUITests`. That the delete goes through
  `LoggerSetWriteExecutor.make(_:for: .delete)` and `deleteSet` with origin `.userUI` → the failed-delete test (the seam
  fails only that executor's delete) and review. That no other set's `orderIndex` changes → NO GUARD beyond review
  (`deleteSet` writes no other row). Never put the trash inside the row button, never give it the label "Delete" or the
  identifier `sessionDetailCardTrash`, and never change the card trash's dialogs for it.
- **The Add Set sheet is filled from its OWN card's last set — the highest `orderIndex` of that `variationKey`, whatever
  the array order; nil for a variation not in the workout.** → `FinishedWorkoutEditLastSetTests` (flat 1, 2 beside
  incline 3, 4 → flat's 2 and incline's 4; the same shuffled with flat's 2 first → still flat's 2; flat 1, 2, 5 beside
  incline 3, 4 → flat's 5; an unknown key → nil). Never take the workout's last set, the variation's first, or the last
  in array order.
- **On screen: every card shows "Add Set" in edit mode, under its last set row and above its note, none in the plain
  view or after "Done"; it opens "Add Set" filled from that card's last set (load, reps, kind) with no RIR selected,
  the naming line with no set number, and exactly "Cancel" and "Add"; "Add" stores ONE set, last in its card, with no
  RIR tag, the other card untouched, the totals counting it, the screen still in edit mode; "Cancel" stores nothing; a
  failed Add shows the toast, keeps the sheet open with its values and stores nothing, and a retry stores exactly one.**
  → UI `SessionDetailAddSetUITests`:
  `testAddSet_flat_sheetFilledFromTheCardsLastSet_addStoresItLast_noRIR_fiveSets` ("Bench Press · Flat · Barbell", 145
  not 105, 6, Working, no selected RIR chip, "Cancel" and "Add" and no "Update"; then rows 135 × 8, 145 × 6, 145 × 6 and
  no fourth, Incline's two rows kept, "· 5 sets · 1 exercise"; in the plain view the lower 145 × 6 has no RIR tag;
  saves `history-15`), `testAddSet_changedReps_newRowIsTheThirdOfItsCard` (145 × 7 the third row),
  `testAddSet_incline_filledFromItsOwnLastSet_cancelStoresNothing` (105, 8, no RIR; Cancel → both cards keep two rows),
  `testEditMode_everyCardShowsAddSet_noneInThePlainViewOrAfterDone` (two in edit mode, their places against Flat's row
  2, its note and Incline's row 2, none in the plain view or after "Done", two on the Squat and Deadlift workout; saves
  `history-11`), and with `-uitestFailFirstSetLog`
  `testFailedAdd_toast_sheetStays_nothingStored_retryStoresExactlyOne` (the toast, the sheet open with 145 and 6, two
  flat rows a second later, the retry → three rows and never four, also after leaving and reopening the workout). That
  the add goes through `LoggerSetWriteExecutor.make(_:for: .log)` and `logSet` with origin `.userUI` → the failed-add
  test (the seam fails only that executor's log) and review. That Add starts no rest timer and schedules no
  notification → NO GUARD beyond review and `FinishedWorkoutEditWritePathTests` (`logSet` on a finished workout makes
  no notifier call). Never keep the built set between taps (after a failed save the executor has discarded it), never
  copy the last set's RIR, and never show "Add Set" outside edit mode.
- **An edit of a finished workout keeps every set's `loggedAt` and the session's times** (HI9). An edited set keeps its
  `loggedAt`; `WriteCommandExecutor.updateSet` and `logSet` stamp `loggedAt` and `lastInteractionAt` only for an ACTIVE
  session (the session's `startedAt`, `finishedAt`, `dayKey` and `status` are never written by a set write); an added
  set is built by `FinishedWorkoutEdit.addedSet` — identity and `loggedAt` from its variation's last set (highest
  `orderIndex`), `orderIndex` = the session's highest + 1 — and counts on the workout's own day, never today. →
  `FinishedWorkoutEditAddedSetTests` (the builder: identity, `loggedAt` and numbering against a session whose highest
  set is another variation's, array order shuffled, the given values carried, an unknown variation → nil);
  `FinishedWorkoutEditWritePathTests` (`updateSet` and `logSet` on a finished workout: the values stored, `loggedAt`
  and the session's times unchanged in memory and in the store, no notifier call; on an active workout still stamped
  and rescheduled; `totalVolume(range:)` over the workout's past day and over today after an edit and an add);
  `AgentPastWorkoutSetCardsTests` `testConfirm_finished*` (Coach's confirmed edit, RIR change and delete);
  `AgentPastWorkoutAddSetTests` `testConfirm_finishedAdd_*` (Coach's confirmed add: its own variation's `loggedAt` and
  attributes, numbered after the workout's highest, the session's times unchanged, no notifier call). Never stamp a
  finished workout's set or session with the time of the edit.
- **The History row and Today's Last Workout card follow an edit of a finished workout with no relaunch** — a reps
  edit shows the edited volume, a set delete the new count — although the edit changes no `WorkoutSession` (HI9). →
  UI `SessionDetailFollowsUITests`: `testHistoryRow_followsARepsEditAndASetDelete_noRelaunch` (from the History row,
  Flat set 1's reps 8 → 9, Back → the row reads "4 sets · 3875 lbs · 62 min", not the "4 sets · 3740 lbs · 62 min" it
  showed before; then Flat set 2 deleted, Back → "3 sets · 3005 lbs · 62 min") and
  `testTodayLastWorkoutCard_followsARepsEditAndASetDelete_noRelaunch` (the same from `todayLastWorkoutCard`: the card
  shows "4 sets · 3875 lbs · 62 min" and no "3740 lbs", then "3 sets · 3005 lbs · 62 min" and no "4 sets"); neither
  swipes the list nor switches a tab between Back and the check, so a rebuilt lazy row cannot hide a stale one. Never
  read a `SessionRow` figure from a one-off fetch alone with nothing live behind it: keep its per-session `@Query` of
  sets, and keep the Last Workout card's count on Today's live working-set query.
- **The History list must not freeze after a workout is added or deleted: it has one lazy child for each period title and
  one for each row, and it is a NEW list each time (its identity is the workouts' ids).** The freeze: the `LazyVStack`
  places its children again and again inside one screen update and never settles; the delete itself is saved. It depends
  on the exact heights in the list, so on the date; it needs neither a whole period removed nor a scrolled list. One
  lazy child for each title and row stays, and did not stop it alone. → UI `SessionDetailDeleteSetUITests`
  `testLastSetOfWorkout_dip_setQuestionThenWorkoutQuestion_closesAndRowIsGone` (a workout alone in its period, below
  the fold) and `HistoryListAfterDeleteUITests.testDeleteNewestWorkout_listStaysUsable` (the newest workout; the list
  walked to its top, down to its last row and up again), both with `-uitestHistoryLonePeriod` beside
  `-uitestSeedHistory` (`Utilities/UITestSeed+HistoryLonePeriod.swift`: the Dip workout on the 15th of the month two
  months back, the old bench workout three months back). Without the identity neither goes red on every date (see
  "Known issues"). Never remove the list's identity, and never wrap a period's title and rows in one
  container inside the lazy stack.
- **The new list keeps its place: it is scrolled back to the workout that was at the top of the screen.** A new list
  alone loses its place — by about 45 workouts after a delete 100 rows down in a history of 3,000. → UI
  `HistoryListAfterDeleteUITests.testDeleteFarDownInLongHistory_listKeepsItsPlace`, with `-uitestHistoryLong` beside
  `-uitestSeedHistory` (`Utilities/UITestSeed+HistoryLong.swift`: 3,000 finished workouts, those about 100 rows down
  Overhead Press · Barbell): the row below the deleted one comes to rest within 200 points (about two rows) of the
  deleted one's place; it does not depend on the date. That the place is kept when a workout is ADDED → NO GUARD
  (measured on 2026-12-29). Never remove the scroll-back while the identity stays.
- **Scrolling never redraws History.** Its body sorts every workout into its period at each redraw (160 to 190 ms with
  3,000 workouts), so the memory of the rows on screen (`HistoryListPlace`) is a plain class held in `@State`, outside
  observation. → NO GUARD (measured on 2026-12-29; review). Never make it `@Observable` or an `ObservableObject`, and
  never keep the rows' frames in a `@State` value.

## Known issues

- One-frame overlap of the calendar's day numbers when scrolling back to the top with momentum — parked as
  cosmetic. → roadmap: "PARKED — History-tab calendar flicker"
- A source comment still points at this doc's pre-restructure section name. → roadmap: (cp), closed 2026-12-31, see `docs/archive/roadmap-closed.md`
- The two tests of the list's freeze do not go red without the fix on every date: of the dates tried on 2026-12-29, the
  Dip workout's delete froze on 3 of 29 and the newest workout's on 6 of 7. A test that does so on every date needs a
  simulated clock. → roadmap: (f833)
- With 3,000 workouts the list does not come back to exactly its place far down, near row 100: it moved 14, 14, 19 and
  106 points in four deletes (one row is about 98) and 38 to 68 after an add. For about 0.9 s after the detail closes it
  shows other rows, months away, before it is put back — seen with 3,000 workouts, not measured with a shorter history.
  Why is not known. → roadmap: (f834)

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
