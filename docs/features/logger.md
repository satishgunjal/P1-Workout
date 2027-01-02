# Logger

The active-workout screen (`ActiveWorkoutView`): picking an exercise and variation, entering a load and reps,
logging sets with RIR, editing and deleting them, the rest timer, per-variation notes, and how the screen is
dismissed when a workout ends.

## Scope

**Owns:** the logger's card order; set order within a card and the set-number display (on every screen); metrics
on working sets only (everywhere); RIR capture and correction; the logger's layout (input card, totals strip,
variation cards, rest card, edit mode); per-set delete; the note lifecycle; load entry; the resume seed and the
single representation of the current variation; the weight-entry hint; and finish, discard and the empty-finish
choice — including how the logger and Today dismiss.

**Does not own** (each is a pointer, never restated here):
- The History card order, delete/discard rules and the session title → `docs/features/history.md`.
- The rest-done notification, the stale-workout alert, their schedule/cancel rules and the foreground rest-end cue
  → `docs/features/notifications.md` (the logger's rest seams call it).
- Load modes, `LoadEntryStyle`, `resolveLoadMode` and set notation → `docs/features/load-model.md`.
- Voice-note recording, transcription, playback and the audio-aware empty-note rule →
  `docs/features/voice-notes.md`.
- Variation keys and the amended "a screen may fill a visible default" rule → `docs/features/exercise-catalog.md` (EC5).
- The routine queue → `docs/features/routines.md`.
- The failure toast's mechanism and classification → `docs/features/settings-export.md` "Error surfacing".
- The bar-weight setting → `docs/features/settings-export.md`.
- Volume and e1RM formulas → `docs/metrics.md`.
- Coach's writes into the active workout and its finish/discard cards → `docs/features/agent-layer.md`,
  `docs/features/coach.md`.

## Locked decisions

No autonomous process may change these; escalate to the human. Numbered LG1, LG2…; a number is never reused. Each
rule's text is quoted from the original doc (`docs/archive/features/logger-2026-10-12.md`); "…" marks an omitted
passage, listed in this doc's mapping table. An amended rule shows its new wording with the original quoted beneath
it. "v1" = the v1 Locked Decisions block added to CLAUDE.md on 2026-07-18 (commit 3f3ee41), which predates the
decision log; it moved into `docs/` with decisions.md 2026-07-23 — Adopt authoritative docs/ system; CLAUDE.md
becomes lean index + rules.

### Ordering and numbering
- **LG1** — Logger CARD order = recency-first, driven by most recent set of ANY kind (working or warmup), via max(orderIndex).
  *formerly "Ordering" bullet 1 · decisions.md: none — v1*
- **LG2** — SET order within a card = oldest-first everywhere; logging appends to bottom; never reorder.
  *formerly "Ordering" bullet 2 · decisions.md: none — v1*
- **LG3** — Metrics (volume/e1RM) = WORKING sets only, everywhere. "Any kind" governs card ordering ONLY, never metrics.
  *formerly "Ordering" bullet 3 · decisions.md: none — v1*
- **LG4** — DISPLAYED set number = 1-based POSITION within the variation's set list (each card restarts at 1). - **Display style (LOCKED): a PLAIN number — "1", "2", … — with NO "#" prefix and NEVER the raw `orderIndex`.** Same on every screen that shows set numbers (logger `LoggedSetRow`, History `VariationCard`). (Standardized 2026-07-25 — see docs/decisions.md.)
  *formerly "Set numbering" bullets 1–2, incl. "Display style (LOCKED)" · decisions.md: none — v1; 2026-07-25 — Set-number display standardized to plain 1-based (no "#" prefix)*
- **LG5** — STORED orderIndex = stable sort key with gaps after deletion. NEVER renumber stored orderIndex.
  *formerly "Set numbering" bullet 3 · decisions.md: none — v1*

### RIR
- **LG6** — Two RIR entry paths, both LOCKED and NOT redundant: (1) **pre-log chips in the input card = capture-in-the-moment** (primary — set RIR while the set is fresh), and (2) **post-log inline row of RIR choices on the set's RIR pill, plus the edit card = correct-after** (fix RIR, weight, or reps later). WHY: in-the-moment capture and later correction are different jobs. Do NOT flag "RIR settable in two places" as redundant and do NOT collapse them. *(Amended 2026-10-12, operator-approved; original kept below.)*
  Original, verbatim: “Two RIR entry paths, both LOCKED and NOT redundant: (1) **pre-log chips in the input card = capture-in-the-moment** (primary — set RIR while the set is fresh), and (2) **post-log inline tag on each set row / set-edit sheet = correct-after** (fix RIR, weight, or reps later). WHY: in-the-moment capture and later correction are different jobs. Do NOT flag "RIR settable in two places" as redundant and do NOT collapse them.”
  *formerly "RIR" bullet 1 · decisions.md: none — v1*
- **LG7** — After each SAVED Log Set, input RIR RESETS to nil (each new set starts blank; no carry-forward). A Log Set whose save failed resets nothing: the chosen RIR stays for the retry. *(Amended 2027-01-01, operator-approved; original kept below.)*
  Original, verbatim: “After each Log Set, input RIR RESETS to nil (each new set starts blank; no carry-forward).”
  *formerly "RIR" bullet 2 · decisions.md: none — v1 · amended 2027-01-01 by operator decision (wording approved): a failed Log Set keeps the chosen RIR — decisions.md: 2027-01-01 — The trust fixes: a failed action never looks done, and no voice note is lost*
- **LG8** — Toggle-to-clear: tapping the selected RIR chip clears to nil (nil ≠ 0; never display nil as 0).
  *formerly "RIR" bullet 3 · decisions.md: none — v1*
- **LG9** — Row RIR pill: amber for 0–1, neutral for 2+, dashed "+ RIR" when unset.
  *formerly "RIR" bullet 4 · decisions.md: none — v1*

### Layout
- **LG10** — Lower section = thin totals strip (exercise · set count · total volume; NO e1RM) + one self-contained card per variation (own sets/volume/e1RM/editable note). The strip's set count: with no warm-up set of the exercise, "N working sets"; with warm-up sets, the shared count text that names them (`SetFormatting.setCountText`) — "1 warmup set", "2 warmup sets", "3 sets · 2 warmup". The strip shows the total volume only when there is one: with no volume to show — warm-up sets only, or working sets that contributed no kg — the strip ends after the set count, with no "—". … Logger has NO exercise-count in strip; History DOES ("N exercises"). Intentional. *(Amended 2026-11-26, operator-approved; original kept below.)*
  Original, verbatim: “Lower section = thin totals strip (exercise · N working sets · total volume; NO e1RM) + one self-contained card per variation (own sets/volume/e1RM/editable note). … Logger has NO exercise-count in strip; History DOES ("N exercises"). Intentional.”
  *formerly "Logger layout" bullets 1 and 3 · decisions.md: none — v1 · amended 2026-11-26 by operator decision (wording approved)*
- **LG11** — Variation chip = pure input selector; all cards always visible.
  *formerly "Logger layout" bullet 4 · decisions.md: none — v1*
- **LG12** — Rest card = one line, pinned outside ScrollView, timestamp-derived (restEndsAt persisted). No auto-scroll after logging.
  WHY (source: the original notifications doc, "Edge cases & nuances", `docs/archive/features/notifications-2026-10-12.md`): “`restEndsAt` persists across Close/Resume; a scheduled rest-done is a pending OS request independent of the view lifecycle (survives backgrounding — that's the point).”
  *formerly "Logger layout" bullet 5 · decisions.md: none — v1*
- **LG13** — Edit + normal logging both wrapped in a card; edit buttons = 3 equal (Cancel · Delete · Update), Update filled blue, Delete red text, delete confirmation required (edit-mode Delete only).
  *formerly "Logger layout" bullet 6 · decisions.md: none — v1*
- **LG14** — **Per-set delete on a logged-set row (Issue 3, LOCKED — visible trash control, IMMEDIATE).** Each `LoggedSetRow` shows a trailing **trash** button (the SAME affordance History uses to delete a variation: `Image(systemName: "trash")`, `.subheadline`, `.tertiary`, `.plain`) after the RIR pill. Tapping it deletes that ONE set immediately — NO confirm dialog (a logged set is quick to re-add; a confirm on every delete is friction). It is **additive** — the row's tap-to-edit is unchanged, and the trash button's own tap does not trigger the row tap. Applies to ANY logged set of the shown exercise (all variations, warmup + working). …
  *formerly "Per-set delete on a logged-set row (Issue 3, LOCKED)" · decisions.md: 2026-08-06 — Logger per-set delete (Issue 3): visible trash control, immediate (D1 revised from swipe)*
- **LG15** — Note lifecycle (LOCKED — subtle, do NOT "simplify"; description matches `ActiveWorkoutView.swift`): per-variation note state is held in `noteTexts[variationKey]` / `noteEntities[variationKey]` dicts plus a `@FocusState focusedNoteKey`. `loadAllNotes()` overwrites both dicts from disk for the (session, exercise) pair whenever the exercise changes (`.task(id: selectedExerciseID)`). Save-on-blur is `.onChange(of: focusedNoteKey)` calling `saveNote(for: oldKey)` — it persists via the OLD focused key, never the new one. `saveNote(for:)` writes using the CARD'S OWN fixed `variationKey` (its comment: "never reads currentVariationKey"); empty text deletes the note, else update-or-insert. `flushAllNotes()` iterates all keys and is called on Finish, on Close, and on exercise switch (`selectExercise`). WHY: switching chip/exercise moves focus before the edit commits; keying saves to the fixed card key + old focus key prevents a note being written to the wrong variation.
  *formerly "Note lifecycle (LOCKED)" · decisions.md: none found*

### Load entry
- **LG16** — **Bodyweight-load direct-edit (Issue 2, LOCKED — mode selector, sign is mode-driven).** On bodyweight lifts (pull-up, dip) the load is the SIGNED `externalLoadKg` (0 = BW, + = added, − = assisted). Besides the +/− steppers (kept, for quick nudges), tapping the **BW/+N/−N display** opens a small sheet with a **segmented mode selector (BW / Added / Assisted)** + a **positive-only magnitude** field: BW → 0, Added → +magnitude, Assisted → −magnitude. The **sign comes from the MODE, never typed** — the magnitude is positive-only (`abs`), so "forgot the sign" is structurally impossible. Opening pre-selects the mode + magnitude from the current value (e.g. −20 → Assisted / 20). It writes the resolved signed value into the SAME `inputWeightDisplay` the steppers use, so the existing log/save path (`logSet` → `externalLoadKg`, CRUD toast on failure) and all downstream volume/e1RM are reused — no new storage, no metrics change. The pure mapping is `Utilities/BodyweightLoadInput.swift` (`signedValue(mode:magnitude:)` / `decompose(signedValue:)`, unit-tested). Barbell/dumbbell load entry is UNCHANGED (plain positive field). The BW/+N/−N display formatting is unchanged (`SetFormatting`).
  *formerly "Bodyweight-load direct-edit (Issue 2, LOCKED)" · decisions.md: 2026-08-06 — Bodyweight load direct-edit (Issue 2): mode selector + positive magnitude*
- **LG17** — **Weight-entry hint (LOCKED).** For barbell lifts the logger shows a STATIC reminder to enter the **TOTAL weight including the bar** — e.g. "Enter total incl. 45 lbs bar" — using the **`barWeightKg`** setting (US default 45 lb ≈ 20.41 kg) only as the displayed bar figure. There is **NO per-side calculation**. Bar weight is never auto-added to what the user enters; the user logs the **total** for barbell lifts. WHY (reversal — see docs/decisions.md 2026-07-25): a per-side hint `(total − bar) / 2` was specced but never built; the user enters total-incl-bar by design and prefers it, so the requirement was retired rather than built. (The `barWeightKg` setting itself is documented in docs/features/settings-export.md.) *(Amended 2026-10-12, operator-approved; original kept below.)*
  Original, verbatim: “**Weight-entry hint (LOCKED).** For barbell lifts the logger shows a STATIC reminder to enter the **TOTAL weight including the bar** — e.g. "Enter total incl. 45 lb bar" — using the **`barWeightKg`** setting (US default 45 lb ≈ 20.41 kg) only as the displayed bar figure. There is **NO per-side calculation**. Bar weight is never auto-added to what the user enters; the user logs the **total** for barbell lifts. WHY (reversal — see docs/decisions.md 2026-07-25): a per-side hint `(total − bar) / 2` was specced but never built; the user enters total-incl-bar by design and prefers it, so the requirement was retired rather than built. (The `barWeightKg` setting itself is documented in docs/features/settings-export.md.)”
  *formerly "Weight-entry hint (LOCKED)" · decisions.md: 2026-07-25 — REVERTED: per-side plate-math hint requirement (Option A)*

### Ending a workout
- **LG18** — **Explicit end-intent signal (not a status guard).** `FinishWorkoutSheet` takes an `onEnded` callback that BOTH `saveWorkout` and `discardWorkout` invoke — each only **after** its write succeeded (`finishSession` for Save, `deleteSession` for Discard), still before `dismiss()`; a failed save and a failed discard call neither, and the sheet stays open. `ActiveWorkoutView` sets a `workoutEnded` flag from `onEnded` and dismisses in the finish sheet's `.onDisappear` when `workoutEnded` is true. **Do NOT** gate this dismissal on `session.status` — discard deletes the session (status stays "active" on the freed model), so a status read would fail and strand the cover. *(Amended 2026-10-17 and 2027-01-01, operator-approved; the previous wording and the original kept below.)*
  Previous wording (as amended 2026-10-17), verbatim: “**Explicit end-intent signal (not a status guard).** `FinishWorkoutSheet` takes an `onEnded` callback that BOTH `saveWorkout` and `discardWorkout` invoke — for discard, only **after** a successful `deleteSession`, still before `dismiss()`; a failed discard calls neither. `ActiveWorkoutView` sets a `workoutEnded` flag from `onEnded` and dismisses in the finish sheet's `.onDisappear` when `workoutEnded` is true. **Do NOT** gate this dismissal on `session.status` — discard deletes the session (status stays "active" on the freed model), so a status read would fail and strand the cover.”
  Original, verbatim: “**Explicit end-intent signal (not a status guard).** `FinishWorkoutSheet` takes an `onEnded` callback that BOTH `saveWorkout` and `discardWorkout` invoke — for discard, **before** `deleteSession`. `ActiveWorkoutView` sets a `workoutEnded` flag from `onEnded` and dismisses in the finish sheet's `.onDisappear` when `workoutEnded` is true. **Do NOT** gate this dismissal on `session.status` — discard deletes the session (status stays "active" on the freed model), so a status read would fail and strand the cover.”
  *formerly "Session dismissal — finish/discard (LOCKED — do not regress)", bullet 1 · decisions.md: 2026-07-27 — Bug fix: black screen after discarding a workout · amended 2026-10-17 by operator decision (wording approved) · amended 2027-01-01 by operator decision (wording approved): a failed Save Workout keeps the finish sheet open, as a failed discard does — decisions.md: 2027-01-01 — The trust fixes: a failed action never looks done, and no voice note is lost*
- **LG19** — **TodayView safety reset.** `.onChange(of: activeSessions.isEmpty)` forces `showActiveWorkout = false` whenever the active session disappears — a belt-and-suspenders guard so the cover can never be left presenting a nil session (covers any future session-ending path). WHY (LOCKED): a 2026-07-27 bug left a **black, control-less screen** after discard (force-kill required) because the cover stayed presented with `activeSessions.first == nil`. See docs/decisions.md 2026-07-27.
  *formerly "Session dismissal — finish/discard (LOCKED — do not regress)", bullet 2 · decisions.md: 2026-07-27 — Bug fix: black screen after discarding a workout*
- **LG20** — **Empty-workout-finish rule (2026-09-16).** An EMPTY (zero-set) finish never completes silently. BOTH UI finish entries gate on the shared `WorkoutRepository.isSessionEmpty(_:)`: `TodayView`'s one-tap **Finish** (`finishTapped()`) and `FinishWorkoutSheet`'s **Save** (`saveTapped()`). On an empty session each opens a `confirmationDialog` **"This workout is empty"** — *Nothing was logged. Finish it anyway, or discard it?* — with **Finish anyway** (the existing `finishSession()`/`saveWorkout()`), **Discard** (the existing `discardSession()`/ `discardWorkout()`), and **Cancel**. A non-empty finish is unchanged. The rule only interposes the choice — no new write. Empty-workout discard skips the second "cannot be undone" confirm (nothing to lose); non-empty discard keeps its destructive confirm. The agent's `finish_session` mirrors this with a two-card offer. *(Amended 2026-10-12, operator-approved; original kept below.)*
  Original, verbatim: “**Empty-workout-finish rule (SOFT, 2026-09-16).** An EMPTY (zero-set) finish never completes silently. BOTH UI finish entries gate on the shared `WorkoutRepository.isSessionEmpty(_:)`: `TodayView`'s one-tap **Finish** (`finishTapped()`) and `FinishWorkoutSheet`'s **Save** (`saveTapped()`). On an empty session each opens a `confirmationDialog` **"This workout is empty"** — *Nothing was logged. Finish it anyway, or discard it?* — with **Finish anyway** (the existing `finishSession()`/`saveWorkout()`), **Discard** (the existing `discardSession()`/ `discardWorkout()`), and **Cancel**. A non-empty finish is unchanged. The rule only interposes the choice — no new write. Empty-workout discard skips the second "cannot be undone" confirm (nothing to lose); non-empty discard keeps its destructive confirm. The agent's `finish_session` mirrors this with a two-card offer.”
  *formerly "Session dismissal — Empty-workout-finish rule (SOFT, 2026-09-16)" · confirmed a full lock by the operator, 2026-10-12, which dropped the "SOFT" label · decisions.md: 2026-09-16 — Empty-workout-finish rule (SOFT): offer finish-anyway or discard, on agent + both UI finish paths*

## Current behaviour

### Layout and order
The active workout is a full-screen cover on Today. From the top: Close · elapsed time · Finish; the rest card when
resting (LG12); the exercise picker; the variation summary with Change; the "Last time" block (below);
Working / Warmup; the load and reps controls; the RIR chips; Log Set. Below the input card: the totals strip
(LG10) — with the excluded-volume note `SetFormatting.excludedVolumeNote` on its own line when stack or band sets
are left out of the volume, on the strip and on each variation card — then one card per variation in recency-first order (LG1), each with its volume, best
e1RM (external-load exercises only), its sets oldest-first as plain positions (LG2, LG4), "Tap a set to edit it",
the note field and the voice-note control row. A variation card's volume label shows "—" when nothing contributed kg.
The strip's line is `ActiveWorkoutTotalsLine.line`, over all the exercise's logged sets in this workout (every
variation): the exercise's name · the set count · the total volume, joined by " · " (the middle dot, one space each
side). The set count is `SetFormatting.setCountLabel(working, working: true)` with no warm-up set ("1 working set",
"3 working sets"), else `SetFormatting.setCountText(working:warmup:)` ("1 warmup set", "2 warmup sets",
"3 sets · 2 warmup") — never "0 working sets". The volume (movedLoadKg × reps over the working sets) is the
display-unit figure through `UnitConversion.formatValue`, a space and the unit ("1225 lbs"; a weighed zero is
"0 lbs"); it is left out, with its separator, when there is no volume to show — no working sets, or a kg total of 0
with some working set unweighable (stack, band or the reps-only fallback) — so the strip ends after the count
("Bench Press · 1 warmup set", "Lat Pulldown · 1 working set"), never with "—". A real volume above 0 shows also
when some sets were stack or band. The line's Text carries the identifier `loggerTotalsStripLine`, the strip's
excluded-volume note `loggerTotalsStripNote`.
Files: `Views/ActiveWorkoutView.swift` (`exerciseTotalsStrip`; `exerciseTotals` and the variation card's
`volumeLabel` and excluded-volume note, which call the shared function), `Utilities/WorkoutTotals.swift`
(`WorkoutTotals.of` — the shared function: working and warm-up counts, the volume over working sets, whether a
working set brought no kg, the stack/band working sets left out; the strip, the variation cards' volume and Coach's
active-workout block call it), `Views/ActiveWorkoutTotalsLine.swift` (`ActiveWorkoutTotalsLine` — the line, and
`countText`, its set-count words), `Utilities/SetFormatting.swift`, `Repository/WorkoutRepository.swift`
(`movedLoadKg`, `excludedWorkingSetCount`).

### Logging, RIR and rest
Log Set writes the set through `WriteCommandExecutor.logSet`. Only after the set has SAVED does it reset the input RIR
to nil (LG7) and, for a WORKING set only, start the rest timer — `restEndsAt` = now + the exercise's
`defaultRestSeconds` (120 s if none), persisted on the session — and re-seed the load and reps to the next highlighted
set (see "Load entry"); a warm-up leaves the load and reps as they are. A failed Log stores nothing: the executor takes
the new set back out (see "Failures"), so no row appears and no later save — another write's or SwiftData's autosave —
stores it; the toast "Couldn't save the set — please try again" shows, the typed load and reps and the chosen RIR stay,
and no rest starts. A rest that was already running goes on exactly as it was, with its card and its rest-done alert.
One more tap on Log Set stores the set ONCE, with that load, those reps and that RIR, and takes the message away; only
then do the RIR chips reset and the rest start. The view reads the set kind for the rest and the re-seed before the
write. The rest card counts down from `restEndsAt` and offers −15s, +15s and Skip. The RIR chips toggle
(LG8); the chosen chip carries the accessibility "selected" trait. Each logged row shows its RIR pill (LG9); tapping the pill opens an inline row of RIR choices to correct it
(LG6, path 2); tapping a choice saves it and closes the row, and the choice already set clears it. A failed RIR change
shows "Couldn't save the RIR — please try again", the row closes as after a saved one and the pill shows the old value
again; with the row opened again, a second tap on the same choice sets it rather than clearing it.
Files: `Views/ActiveWorkoutView.swift` (`logSet`, `startRest`, `adjustRest`, `endRest`, `LoggedSetRow`),
`Views/ActiveWorkoutRIRTag.swift` (the row's RIR pill),
`Views/ActiveWorkoutSetWrites.swift` (`LoggerSetWriteExecutor`, the executor each set write is built with),
`Views/ActiveWorkoutSessionWrites.swift` (`WorkoutSessionWriteExecutor`, the executor an RIR change is built with).

### Editing and deleting a set
Tapping a row loads the set into the input card in edit mode (LG13): Cancel, Delete (with a confirmation) and
Update, three equal-width buttons on one row — each label carries the full-width frame (`EditModeButtonsUITests`). The row's trash button deletes that set at once (LG14). Both deletes go through
`WriteCommandExecutor.deleteSet`; deleting the set being rested on ends the rest only once the delete has SAVED.
Deleting the set being edited — from the edit card's Delete or from that set's row trash button — ends the
edit and, once the delete has saved, re-seeds the load and reps to the highlighted set, with Working selected and RIR
empty, as Cancel does; the re-seed reads the sets after the delete, never the deleted set. Volume, e1RM and the "Last
time" block's highlight recompute from the live set query. When an edit ends by Cancel, or by an Update that saves,
the load and reps re-seed to the highlighted set too. Deleting a set that is not being edited leaves the input card as
it is, and the Working / Warmup toggle never re-seeds.

**The edit card follows the set it edits.** While a set is being edited, the input card's entry style (`loadEntryStyle`)
comes from THAT set — its exercise's `loadKind` and `loadType`, and Dumbbell read from its own `variationKey`
(`FinishedWorkoutEditDraft.entryStyle`; an exercise missing from the catalog reads as the barbell style) — never from the
variation picker. The title, the caption, the load control, the band chips and reason line, whether Update is enabled and
the steppers' floor at 0 all read that style, so a barbell set edited while the picker stands on Dumbbell still reads
"Weight (lbs)" and "Enter total incl. 45 lbs bar", and changing the picker during an edit does not change them. With no
edit open the card follows the picker.

**An untouched weight is stored back as it was.** When Update finds the weight field still holding the value the card
opened with (`UnitConversion.toDisplay` of the stored kilograms), it stores the set's own `externalLoadKg` and load mode
exactly: 61.25 kg shown as 135 lbs stays 61.25 kg when only the reps change. It covers every kg-bearing set — external,
bodyweight, added and assisted — and compares values, so a weight stepped away and back counts as untouched. A changed
weight, a stack set, a band set and a set with no stored load are worked out from the inputs (`fromDisplay` →
`resolveLoadMode` → `normalizedLoadFields`). The reps, set kind and RIR are always stored as edited. The rule is the pure
`LoggerEditLoad.storedLoad`; Log Set does not use it.

An edit ends only after its write saved (`endEditingAndReseed`):
- **A failed Update** shows "Couldn't save the set — please try again" and keeps the edit card open on that set, with the
  numbers the user typed, so one more tap on Update retries; the executor put the set's stored values back, so its
  row shows them meanwhile.
- **A failed delete** shows "Couldn't delete the set — please try again" and the set stays in the list (the executor kept
  it). If it was the set being rested on, the rest goes on, with its card and its rest-done alert. If it was the set
  being edited — from the edit card's Delete or its row trash button — the edit card stays open
  on it with the typed numbers and the input card is not refilled; with no edit open, nothing else changes.
Files: `Views/ActiveWorkoutView.swift` (`loadEntryStyle`, `logSet`, `deleteSet`, `endEditingAndReseed`),
`Views/ActiveWorkoutEditLoad.swift` (`LoggerEditLoad`), `Utilities/FinishedWorkoutEditDraft.swift` (`entryStyle`),
`Views/ActiveWorkoutSetWrites.swift`, `Agent/WriteCommandExecutor.swift`.

### Load entry
`LoadEntryStyle.resolve` picks the control from the exercise's `loadKind` (owned by `docs/features/load-model.md`):
a total-weight field (per hand when a dumbbell-capable exercise has Dumbbell selected in the picker or, during an edit,
when the edited set's `variationKey` says dumbbell — "Editing and deleting a set"), the BW± control with the
LG16 sheet, a stack stepper, or a band label field with quick-pick chips of the exercise's earlier labels. Log Set, and
the edit card's Update, stay disabled until a band label is entered; while they are, a line directly under Log Set reads
"Enter a band label to log this set", and under the row of Cancel · Delete · Update "Enter a band label to update this
set" (the rule, the texts' home and the VoiceOver hint: `docs/features/load-model.md` "Entering a load"). The barbell
hint reads "Enter total incl. <bar> <unit> bar" from `barWeightKg` in the display unit — for example "Enter total incl. 45 lbs bar" (LG17). The load card's title and
caption for each entry style — "Weight (<unit>)" and that hint; "Per hand (<unit>)" and "Per hand · both arms count
toward volume"; "Load" and "BW = bodyweight · + added · − assisted"; "Stack position" and "Machine pin/plate position
(not counted in volume)"; "Band" and "Name or colour (not counted in volume)" — live in one place,
`Utilities/LoadEntryText.swift` (`LoadEntryText.title`, `LoadEntryText.caption`), which the logger and History's
Edit Set sheet (`Views/SessionDetailSetSheet.swift`, `docs/features/history.md` "Editing a finished workout") call.
The same sheet writes through this logger's executor, `LoggerSetWriteExecutor.make(_:for: .update)`, so the
`-uitestFailFirstSetUpdate` seam (see "Failures") fails its first Update too. The live input echo for
bodyweight loads goes through `SetFormatting.loadLabel`, like every other set display. The weight field's text is
`UnitConversion.formatValue` of the display figure, and a value on the display grid — quarter kilograms, half pounds —
prints exactly ("60.25"), so reading the text back changes nothing and Log Set stores the number the field shows
(guarded by `WrongNumbersFormatTests`: the format, and that every grid value's text reads back). The smart default — the
load and reps the input card pre-fills (CLAUDE.md architecture #5) — is last time's matching set, the set the
"Last time" block highlights: the (N+1)th working set of the last finished session of the variation
(`WorkoutRepository.previousWorkoutSets`), N being this session's working sets of the variation. It follows last time
even when today departed from it: last time 175 × 7 · 175 × 6, today 180 × 7 logged → set 2 pre-fills 175 × 6. Past
last time's count, or with no last time, it is the last performed working set (`WorkoutRepository.lastWorkingSet`:
this session's latest, else the most recent finished session's). One method chooses — `WorkoutRepository.inputSeedSet`
— and it counts N with its OWN store fetch, never the view's set query or `contextSets`, so a seed right after an
exercise change (before the view reloads its recap) can't read the previous exercise's last time. The seed carries the
reps plus the stack position, band label or signed kg; RIR is never seeded (LG7). It runs on opening, on an exercise or
variation change, after a working set saves, when an edit ends by Cancel or a saved Update, and after a saved delete
of the set being edited — never while editing, on any other delete or on the Working / Warmup toggle. Both repository queries pick "the most recent finished session" by
`dayKey`, and two on one day by `startedAt` — the later start wins (`WorkoutRepository.isOlderSession`).
Files: `Views/ActiveWorkoutView.swift`, `Views/ActiveWorkoutBandQuickPicks.swift` (the chips),
`Views/ActiveWorkoutBandReason.swift` (the line under a disabled button), `Utilities/LoadMode.swift`,
`Utilities/LoadEntryText.swift`, `Utilities/BodyweightLoadInput.swift`, `Repository/WorkoutRepository.swift`.

### The "Last time" block
In the input card's slot above Working / Warmup, a clock-with-arrow icon (`clock.arrow.circlepath`) and:
- **With history** — a heading "Last time · <weekday> · <month day>" from the last finished session's STORED DAY
  (`dayKey`, through `WorkoutDay` and `SessionFormatting.dateLabel(for:)`; an unreadable stored day falls back to the
  start's day in the phone's zone): middle dots, the year only when the day's year is not the year of the phone's day
  of now — "Last time · Tue · Oct 28", "Last time · Fri · Oct 17, 2025" — or "Last time · Today" when that day equals
  the phone's day of now. The start never decides the day, so after a flight the heading still names the day the
  workout stands on. With the session unreadable, the heading is "Last time". Beneath it, every WORKING set of that
  session of this exact `variationKey`, in logged order, each through `SetFormatting.notation` with bare numbers
  ("175 × 7", "+25 × 6", "Stack 7 × 10", "Green × 12"), joined by " · ", with no set numbers. At most four to a line,
  wrapping earlier when the items are wide or the text is large (`LastTimeWrapLayout`), never truncated — no line
  limit, no scaling.
- **The highlight** — N is today's WORKING sets of the current variation (`workingSetsThisVariation`, live from the
  session's set query). Last time's (N+1)th set is highlighted with a tinted capsule AND semibold; the sets before it
  are dimmed (`.secondary`); after it, normal. Warm-ups never count, so it stays on the next working set while Warmup
  is selected and while a set is being edited; an edit to warm-up or a delete moves it back. With N at or past last
  time's count, every set is dimmed and nothing else is shown. The load and reps pre-fill the highlighted set (see
  "Load entry"); past last time's count they fall back to the last performed working set.
- **First time** — with no earlier session of this variation, one line: "First time with this variation".
- **VoiceOver** — the block is one element whose label is built from words: "Last time, Tuesday, October 28. 4 sets:
  175 pounds for 7, 175 pounds for 6, 155 pounds for 6, 155 pounds for 5. Next: set 2." — the unit as a word; with
  none left, no "Next". The first-time line reads as written. The spoken day is the heading's day: "today" when the
  stored day equals the phone's day of now, otherwise the stored day in words, with ", 2025" only when its year is not
  the year of the phone's day of now (formatted in `WorkoutDay.fixedCalendar`, never from the start).

The content comes from `contextSets` / `contextDay` (the session's stored day and start, one for one; loaded with the
variation sheet's recap in `refreshDefaults` → `loadContextRecap`); the pure part is `LastTimeRecap` (the marks, the
heading, the label, the line breaks). The variation sheet has its own recap of the same session: the header
"LAST TIME · …" with the variation's parts joined by " · ", a date line, the sets line and the session's note. The date
line IS the block's heading — the same `LastTimeRecap.Recap.heading`, from `contextSets` / `contextDay` — so the sheet and
the block always name the same day ("Last time · Sun · Nov 1", "Last time · Today", or "Last time" with the session
unreadable). With no history the sheet reads "No history for this variation yet".
Files: `Views/ActiveWorkoutView.swift` (`lastTimeBlock`, `lastTimeItem`, `variationRecap`), `Utilities/LastTimeRecap.swift`,
`Repository/WorkoutRepository.swift` (`previousWorkoutSets`, `isOlderSession`).

### Opening: the resume seed
The logger seeds its exercise once per presentation (`didSeedInitialExercise`), through `LoggerResumeSeed`: with
at least one logged set, the most recent set's exercise — whoever logged it, Coach included; with none,
`lastSelectedExerciseID`, else `ExerciseCatalog.defaultExerciseID`. `lastSelectedExerciseID` still tracks the in-logger
selection after opening (through `selectExercise`), and stays the zero-set fallback. The same seed then sets the variation from that
exercise's most recent set's `variationKey` (not its stored attributes). A mid-session switch is not re-seeded.
Selecting an exercise — on opening as well as from the picker — resets the inputs and then re-applies the smart
default for the variation it lands on (`seedInputsFromHistory`, the same seeding `refreshDefaults` runs on every
variation change), so opening on the initial exercise and variation pre-fills the highlighted set instead of 0.
Files: `Views/ActiveWorkoutView.swift` (the view), `Views/ActiveWorkoutResumeSeed.swift` (`LoggerResumeSeed`).

### One representation of the current variation
`selectedAttributes` is always complete: every assignment goes through `setChoices(_:)`, which completes the
choices with `LoggerVariationChoices.completed` (each dimension of the selected exercise keeps a valid choice or
takes its default; foreign keys are dropped), and its initial value is complete. The chip and summary read
`LoggerVariationChoices.displayed` over the same dictionary, so what the screen shows, the key it writes, the
attributes it writes and every lookup agree. Filling a visible default is allowed here (owned by
`docs/features/exercise-catalog.md`).
Files: `Views/ActiveWorkoutView.swift` (`setChoices` and `LoggerVariationChoices`).

### Notes
Each variation has its own note (LG15). An emptied note is deleted only when it also has no recording — the rule
lives in `WriteCommandExecutor.applyNoteText`, shared with Coach (owned by `docs/features/voice-notes.md` VN5).
Recording, transcription and playback are owned by `docs/features/voice-notes.md`. A recording is stored at Stop with the
exercise and variation its Record was tapped on; its transcript may still arrive after an exercise switch or Close, and then
goes into the stored note if that is empty. A recording still running at Close, Finish, an exercise switch or the app going
to the background is stopped and kept, as at Stop; a variation change leaves it running ("Recording in the logger" there).
Files: `Views/ActiveWorkoutView.swift` (`loadAllNotes`, `saveNote`, `flushAllNotes`), `Views/VoiceNoteCapture.swift` (the
recording and its text).

### Finishing and discarding
Finish opens `FinishWorkoutSheet` (exercise chips, session note, voice note, Save, Discard). Each chip names an
exercise as the session title does — its name and the variation parts all its sets in the session share
(`VariationFormatting.sessionExerciseEntries`, rule owned by `docs/features/history.md` HI7) — with its own
exercise's count through `SetFormatting.setCountText`: its working sets, and its warm-ups named — "3 sets", "1 warmup
set", "2 warmup sets", "2 sets · 1 warmup" — counted from that exercise's sets only (`FinishWorkoutChips.chips`); the
chips stand left to right in the order each exercise was first logged — its first set of any kind, warm-up or working,
by `orderIndex`. Save finishes through
`WriteCommandExecutor.finishSession`; Discard asks once, then deletes through `deleteSession` (owned by
`docs/features/history.md` HI2). Each calls `onEnded`, then closes, only after its write succeeded (LG18). Today's card
of a workout that has gone stale also has a one-tap Finish. An empty
workout gets the LG20 choice from either entry. Today closes the cover when the active session disappears (LG19).
- **A failed Save Workout** ("Finish anyway" included) shows "Couldn't save the workout — please try again" and the
  finish screen stays open with the typed note and the recording as they were; the workout goes on, and a second tap on
  Save Workout saves it with them and closes the screen.
- **A failed Finish on Today** shows the same message and the workout's card stays; a second tap finishes it.
- **A failed Start on Today** — from the "+", its menu or the routine row — shows "Couldn't start the workout — please try
  again", stores no workout, opens no logger and drops the routine queue; Today stays as it was, and a second tap starts
  the workout and opens the logger.
Files: `Views/FinishWorkoutSheet.swift`, `Views/FinishWorkoutChips.swift`, `Views/ActiveWorkoutView.swift`,
`Views/TodayView.swift`
(`startSession`, `finishTapped`, `finishSession`, the `activeSessions.isEmpty` reset),
`Views/ActiveWorkoutSessionWrites.swift` (the executor a start and a finish are built with).

### Failures
Each failure shows the toast that names its action, a constant of `FailureText` (`docs/features/settings-export.md`
SE2), each ending "— please try again"; it stays until it is tapped or until the same kind of action is saved (SE1):
- a set log or Update — "Couldn't save the set …"; a set delete — "Couldn't delete the set …";
- the RIR choice on a logged set's row — "Couldn't save the RIR …";
- a note saved, changed or emptied, a transcript's save, and "Replace" in "Replace note text?" — "Couldn't save the
  note …";
- a recording that can't be put in place, or whose attach save fails — "Couldn't save the recording …"; both it and a
  failed transcript's save are undone (`docs/features/voice-notes.md`, "Recording in the logger");
- a recording that can't start — "Couldn't start the recording …"; with the microphone not allowed the "Microphone access
  needed" alert appears instead (the same section there);
- the workout's start (Today) — "Couldn't start the workout …"; its finish (the finish sheet, Today) — "Couldn't save
  the workout …"; its discard (either) — "Couldn't discard the workout …".

A failed `restEndsAt` save is logged only. A failed set log, edit or delete, a failed RIR change and a failed start or
finish are also UNDONE by `WriteCommandExecutor`
(owned by `docs/features/agent-layer.md`, "Write tools and the command layer"): the new set is taken back out, the edited set's
values are put back, the deleted set is kept, the set's RIR is put back, the new workout is taken back out, the
workout's status, finish time, note and recording are put back — only that write's own change, never the context's other pending changes —
so "Couldn't save …" means nothing was saved, a retry saves once, and no later save stores the failed change. What the screen then shows is in "Logging, RIR and
rest", "Editing and deleting a set" and "Finishing and discarding".
The executor's save for the three set writes is injectable. A simulator-only seam,
`Views/ActiveWorkoutSetWrites.swift` (`LoggerSetWriteFailOnce`, inside `#if DEBUG && targetEnvironment(simulator)`),
makes the FIRST save of one kind of logger set write in a launch fail — log, Update or delete, one launch argument
each — for `LoggerFailedSaveUITests` and, for log and delete, `TrustFixesLoggerRestUITests` (and, for Update, History's Edit Set sheet's `SessionDetailEditSetUITests`); a
release or device build builds the plain `WriteCommandExecutor(context:)`.
The save for a start, a finish and an RIR change is injectable too, with a seam of its own built the same way,
`Views/ActiveWorkoutSessionWrites.swift` (`WorkoutSessionWriteFailOnce`, inside the same condition): the FIRST save of
one kind in a launch fails — `-uitestFailFirstStart`, `-uitestFailFirstFinish` (Today's Finish and the finish screen's
Save Workout are one kind) or `-uitestFailFirstRIRChange` — for `TrustFixesSessionUITests`.

## Rules for changing it

Each invariant and its guard. "NO GUARD" means nothing fails if it breaks.

- **The current variation is complete by construction; only `setChoices` changes `selectedAttributes`.** →
  verify-fitlog step 4d (a text check of `ActiveWorkoutView.swift`, with a matcher self-test — a hit fails the gate);
  `LoggerVariationChoicesTests`. The text check misses a mutation split across lines, one inside a helper reached
  by another name, and the initial value reverting to `[:]`.
- **The resume seed picks the latest set's exercise and variation** → `LoggerResumeSeedTests`.
- **The inputs follow the highlighted set** (CLAUDE.md #5) — last time's (N+1)th working set, N counted from the store
  (working sets of this key only; an edit to warm-up and a delete move it back), every load mode (stack position, band
  label, signed bodyweight), the later of two same-day sessions, a different exercise's own last time, and past the
  count or with no history the `lastWorkingSet` fallback → `InputSeedSetTests`. On screen — opening on the initial
  exercise and variation, after one log, and after a cancelled edit → UI `LoggerScreenshotTests/testLastTimeBlock`
  (175 and 7 on opening, last time's set 1; 175 and 6 after one log and after Cancel, set 2). That a saved delete of
  the set being edited refills the input card from the highlighted set (load, reps, Working, RIR empty), from the edit
  card's Delete or the row trash button alike, and that any other delete does not → UI `LoggerDeleteRefillUITests`:
  `testDeleteFromEditCard_refillsInputsFromHighlightedSet` (a warm-up with RIR 2, edited and confirmed-deleted, leaves
  the values a Cancel gave — 175 × 7, Working selected, the next logged set without an RIR — and then a working set
  edited and deleted leaves last time's set 1, read after the delete),
  `testRowTrashOnEditedSet_refillsInputsFromHighlightedSet` (the same steps, the edited set deleted with its row trash
  button) and `testRowTrashWithNoEditOpen_leavesInputsUnchanged` (a delete with no edit open leaves 135, 9 and
  Warmup as they were). That the view re-seeds after a saved working set and at an edit's end, and not after a
  warm-up or the toggle → NO UNIT GUARD (the view is not unit-testable; the UI tests cover the log, Cancel and the
  deletes above). That a failed Log, Update or delete does not re-seed → UI `LoggerFailedSaveUITests` (below).
- **A failed set write is undone, and the screen shows what is stored** — the executor half (a failed log stores
  nothing, also after a later save, and a retry stores once; a failed edit puts all eight set values back, in memory and
  in the store; a failed delete keeps the set; the context's other pending changes survive each; Coach's `log_set`
  and `delete_set` confirms alike) → `WriteCommandExecutorFailedSaveTests`. On screen, each with the simulator-only
  fail-once seam → UI `LoggerFailedSaveUITests`: `testFailedUpdate_keepsEditOpen_rowShowsStoredValues_thenRetrySaves`
  (the toast; Update still there, Log Set not; the typed 180 and 8 kept; row 1 still the stored 175 × 7; the second
  Update saves 180 × 8 and ends the edit, with no row 2), `testFailedDeleteFromEditCard_keepsSetAndEditOpen_noRefill`
  (the toast; row 1 still 135 × 8; the edit card open with the typed 135, 9 and Warmup — no refill; the second Delete
  deletes it and refills 175, 7 and Working) and `testFailedLog_keepsTypedNumbers_thenRetryStoresOneSet` (the toast;
  no row 1; the typed 180, 8 and Working kept and the block still on set 1; the second Log stores one set, 180 × 8,
  the block moves to set 2 and the inputs re-seed to 175 and 6). A failed delete from the row trash button with no edit
  open keeps the set, and a second tap deletes it → UI `TrustFixesLoggerRestUITests` (below); from the row trash button
  of the set being edited → NO GUARD (the same `deleteSet` path as the edit card's Delete).
- **A failed Log Set starts no rest and keeps the chosen RIR** (LG7), with the simulator-only fail-once seam → UI
  `TrustFixesLoggerRestUITests/testFailedLogSet_startsNoRest_keepsTheRIR_thenRetryStoresBoth` (no "Skip", chip "2" alone
  still selected, 175 and 7 kept, no row 1; the second Log Set stores one set, 175 × 7 with RIR 2, starts the rest and
  clears the chips). That a rest ALREADY running goes on after a failed Log Set, its card and its alert → NO GUARD (the
  launch argument fails the first Log Set, before any rest runs; read in review).
- **The rest ends with the set being rested on only once the delete has saved** → UI
  `TrustFixesLoggerRestUITests/testFailedDelete_ofTheSetRestedOn_keepsTheRest_thenRetryEndsIt` (after the failed delete
  from the row trash button, row 1 and "Skip" are still there; the second tap takes both away). The rest-done alert
  itself → NO GUARD (view code; `docs/features/notifications.md`).
- **A failed start, finish or RIR change is undone** — the executor half (a failed start stores no workout, also after a
  later save, and a second start stores one; a failed finish, either overload, puts back the status, the finish time, the
  note, the recording and its length; a failed RIR change puts the old RIR back; no notifier call; the context's other
  pending changes survive each) → `WriteCommandExecutorSessionFailedSaveTests`.
- **After a failed start, finish or RIR change the screen stays and a second tap does it**, each with the
  simulator-only fail-once seam → UI `TrustFixesSessionUITests`:
  `testFailedSaveWorkout_finishScreenStaysWithTheNote_thenRetryClosesIt` (the finish screen still there with the typed
  note), `testFailedStart_opensNoLogger_thenRetryOpensIt`, `testFailedFinishOnToday_cardStays_thenRetryFinishes` and
  `testFailedRIRChange_pillShowsTheOldValue_thenTheSameChoiceSetsIt`. That a recording held by the finish screen is
  saved by the second Save Workout →
  `VoiceNoteCaptureLeavingTests.testFinishScreen_aFailedSaveWorkout_keepsTheRecordingForTheSecondTry` (the capture; the
  sheet's own wiring: read in review). That a failed start from a routine drops its queue → NO GUARD (read in review).
- **The "Last time" block** — the highlight on last time's (N+1)th set, N counting working sets of this variation only
  (warm-ups, other variations, an edit to warm-up and a delete), every load mode through `SetFormatting.notation`,
  the heading's middle dots in an injected calendar, clock and locale, the VoiceOver label and the line breaks →
  `LastTimeRecapTests`; the heading's and the label's day and "Today" are the stored day against the phone's day of
  now — flown east, flown west, today, another year and an unreadable stored day →
  `LastTimeRecapTests.testHeading_dotsNeverAComma_andToday`, `testAccessibilityLabel_inWords`; the block on screen
  (the day, the sets, the next set, after a log, a wrap and a stack exercise) → UI
  `LoggerScreenshotTests/testLastTimeBlock`. That the view feeds the block from `previousWorkoutSets` and the live set
  query → NO UNIT GUARD (the view is not unit-testable; the UI test covers it).
- **The variation sheet's date line is the block's heading**, character for character, with no relative date ("3 Days
  Ago") → UI `WrongNumbersLoggerUITests/testVariationSheet_showsTheLastTimeBlocksHeading` (saves `wrong-numbers-02`).
- **The edit card's title and caption follow the set being edited, not the picker** → UI `WrongNumbersLoggerUITests`:
  `testEditCard_barbellSetWhileDumbbellPicked_isTitledForTheSet` (saves `wrong-numbers-01`) and
  `testEditCard_dumbbellSetWhileBarbellPicked_isTitledPerHand`.
- **An Update that did not change the weight stores the load back exactly**; a changed weight, a stack set, a band set and
  a set with no stored load are worked out from the inputs → `WrongNumbersEditLoadTests` (the pure
  `LoggerEditLoad.storedLoad`). That the view's Update calls it, with the edited set's own load, mode and `loadKind` → NO
  GUARD (read in review).
- **"Last time" is the later of two same-day sessions** (the recap and the smart default) →
  `LastTimeRecapTests.testSameDay_laterSessionWins`, `testIsOlderSession_dayThenStart`;
  `InputSeedSetTests.testSameDay_laterSessionWins` for the seed.
- **The bodyweight sheet's sign comes from the mode** (LG16) → `BodyweightLoadInputTests`.
- **The load card's titles and captions, every entry style, read exactly as written** — in "lbs" with a 45 lb bar
  and in "kg" with a 20 kg bar, each text asserted whole (the unit in the titles, the bar figure, the middle dots and
  the real minus) → `LoadEntryTextTests`. That the logger shows them through `LoadEntryText` → NO UNIT GUARD (the
  view is not unit-testable; read in review).
- **A Log Set or Update disabled for a missing band label says why, and the line goes as soon as a label is there** → the
  texts: `BandLabelReasonTests`; on screen, with `-uitestSeedBand`: UI
  `TrustFixesBandReasonUITests/testLogger_logSetSaysWhy_untilALabelIsThere` (the line under Log Set; gone after a typed
  label and after a tapped chip; saves `trust-fixes-04`) and `testLoggerEditCard_updateSaysWhy_untilALabelIsTyped` (the
  line under the edit card's row). That the button's VoiceOver hint equals the line → NO GUARD (read in review).
- **Stack and band carry forward; the load control follows `loadKind`** → `StackBandEntryTests`.
- **The excluded-volume count matches every other surface** → `ExcludedWorkingSetCountTests`.
- **The totals strip's line** (LG10) — the count names the warm-ups as `SetFormatting.setCountText` does ("N working
  sets" with none, never "0 working sets"); the volume reads as before, a weighed zero as "0" with the unit, and a
  real volume shows also when some sets were stack or band; with no volume to show (no working sets, or 0 kg with
  some working set unweighable) the line ends after the count, with no separator after it and no "—"; every
  separator the middle dot with one space each side → `LoggerTotalsStripLineTests`. On screen, on
  `-uitestSeedLastTime` — one warm-up ("Bench Press · 1 warmup set", nothing reading "0 working sets"), then a
  working set 175 × 7 ("Bench Press · 1 set · 1 warmup · 1225 lbs"), then a Lat Pulldown stack working set
  ("Lat Pulldown · 1 working set", the note "1 set not counted (stack/band)") → UI `LoggerTotalsStripUITests`. The
  sums themselves (`WorkoutTotals.of`: counts, the volume over working sets only, the unweighable flag, the
  stack/band count) → `WorkoutTotalsTests`; that the view feeds them to the line (`exerciseTotals`) → the UI test
  only (the view is not unit-testable).
- **Discard and finish return to Today; the cover never strands** (LG18, LG19) → UI `DiscardWorkoutUITests`
  (empty discard, discard with a set, finish).
- **The finish sheet's chips: each counts its own exercise's sets through `SetFormatting.setCountText`, and they
  stand in first-logged order (each exercise's lowest `orderIndex`, warm-ups counted)** → `SetCountTextTests`,
  `FinishWorkoutChipsTests`; UI `FinishWorkoutChipsUITests`.
- **An empty finish offers the choice** (LG20) → `AgentEmptyFinishTests.testSharedHelper_isSessionEmpty_trueAtZero_falseAtOne`;
  UI `EmptyFinishDiscardScreenshotTests.testTodayEmptyFinishDialog`; the sheet's dialog → NO UNIT GUARD.
- **Set order, card order, set numbering, RIR display and the layout rules** (LG1–LG5, LG7–LG13) → NO UNIT GUARD
  (the view is not unit-testable); ui-reviewer checks each one against the screenshots and code. LG7 — the RIR kept
  after a failed Log Set, reset after the saved one — is guarded on screen by UI `TrustFixesLoggerRestUITests` (above).
- **The per-set trash deletes immediately** (LG14) → NO GUARD.
- **The note lifecycle** (LG15) → NO GUARD. A recording's note and its transcript are not part of it: they are guarded by
  `VoiceNoteCaptureLoggerTests`, `VoiceNoteCaptureLeavingTests` and `VoiceNoteCaptureStartTests`
  (`docs/features/voice-notes.md`, "Rules for changing it").
- **The weight hint stays static, with no per-side figure** (LG17) → NO GUARD (ui-reviewer checks it).
- **Failure toasts on user data, quiet on `restEndsAt`** → the failed set log's and Update's "Couldn't save the set
  — please try again" and the failed set delete's "Couldn't delete the set — please try again" → UI
  `LoggerFailedSaveUITests`; the failed start's, finish's and RIR change's own texts → UI `TrustFixesSessionUITests`; the
  texts themselves, and that no site passes a text of its own → `FailureTextTests`;
  every other site's toast → NO GUARD (device-verified with the CRUD-UX gate).
- **The fail-once seams exist only in a DEBUG simulator build; a release or device build builds the plain executor**
  (`Views/ActiveWorkoutSetWrites.swift`, `Views/ActiveWorkoutSessionWrites.swift`) → NO GUARD (the `#if DEBUG && targetEnvironment(simulator)` condition is
  read in review).

## Known issues

- The rest card hides while a set is being edited, and no doc says whether that is intended. → roadmap: (by)
- A source comment still points at this doc's pre-restructure section name. → roadmap: (cp), closed 2026-12-31, see `docs/archive/roadmap-closed.md`

## History

The original doc, verbatim and not authoritative: `docs/archive/features/logger-2026-10-12.md` — including its
changelog and the as-built narrative. The why behind every decision above is in `docs/decisions.md`. No changelog
and no build-by-build narrative here.

### Mapping table — old labels to new homes

| Old label or position | New home |
| --- | --- |
| "Ordering" bullets 1–3 | LG1, LG2, LG3 |
| "Set numbering" bullets 1–3 (incl. "Display style (LOCKED)") | LG4 (bullets 1–2), LG5 (bullet 3) |
| "RIR" bullets 1–4 (the two paths "both LOCKED") | LG6, LG7, LG8, LG9 |
| "Logger layout" bullets 1 and 3 (strip; no exercise count) | LG10 |
| "Logger layout" bullet 2 (the excluded-volume note) | Current behaviour "Layout and order"; the note's wording → `docs/features/load-model.md` |
| "Logger layout" bullets 4, 5, 6 | LG11, LG12, LG13 |
| "Per-set delete" (Issue 3, LOCKED) | LG14; its omitted passages ("…") — the routing through `deleteSet(_:)` and "No repository set-delete method exists or was added", History having no per-set delete, and the D1 revision from swipe — → Current behaviour "Editing and deleting a set" (which follows the code: `WriteCommandExecutor.deleteSet`) and decisions.md 2026-08-06 |
| "Note lifecycle" (LOCKED) | LG15 |
| "UI notes" — rest auto-start | Current behaviour "Logging, RIR and rest" |
| "UI notes" — resume seed (exercise and variation) | Current behaviour "Opening: the resume seed" |
| "UI notes" — ONE representation (2026-10-01) | Current behaviour "One representation…"; guard → Rules for changing it |
| "UI notes" — load entry styles; smart-default carry-forward | Current behaviour "Load entry"; `LoadEntryStyle` → `docs/features/load-model.md` |
| "Bodyweight-load direct-edit" (Issue 2, LOCKED) | LG16 |
| "Weight-entry hint" (LOCKED) | LG17 |
| "UI notes" — per-variation note; voice notes; the empty-note rule | Current behaviour "Notes"; the audio-aware rule → `docs/features/voice-notes.md` (one home) |
| "Session dismissal" (LOCKED) — end-intent signal; Today safety reset | LG18, LG19; the section's opening paragraph (the cover and `activeSessions.first`) and its test note → Current behaviour "Finishing and discarding", Rules for changing it |
| "Session dismissal" — Empty-workout-finish rule (SOFT) | LG20 ("SOFT" dropped 2026-10-12, operator-approved); its trailing citation ("See docs/decisions.md 2026-09-16 + …") → LG20's decisions.md line |
| "Error surfacing" | Current behaviour "Failures"; mechanism → `docs/features/settings-export.md` |
| "Open items" — SetFormatting routing of the input echo (RESOLVED 2026-07-27) | retired — fulfilled (the echo goes through `SetFormatting.loadLabel`); Current behaviour "Load entry" |
| "Changelog" | History (the archive) |
