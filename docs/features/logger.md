# Logger (ActiveWorkoutView)

Authoritative reference for the active-workout logger: card/set ordering, set
numbering, RIR, layout, notes, rest timer, and plate math. Read before touching
the logger, ActiveWorkoutView, rest timer, RIR, or notes.

## Ordering (logger parts — see docs/features/history.md for the History card-order rule)

The Ordering decision spans three independent levels (never conflate). The
logger-side and cross-cutting bullets live here; the History card-order bullet
lives in docs/features/history.md.

- Logger CARD order = recency-first, driven by most recent set of ANY kind (working or warmup), via max(orderIndex).
- SET order within a card = oldest-first everywhere; logging appends to bottom; never reorder.
- Metrics (volume/e1RM) = WORKING sets only, everywhere. "Any kind" governs card ordering ONLY, never metrics.

## Set numbering (two-level principle)
- DISPLAYED set number = 1-based POSITION within the variation's set list (each card restarts at 1).
- **Display style (LOCKED): a PLAIN number — "1", "2", … — with NO "#" prefix and NEVER the raw `orderIndex`.** Same on every screen that shows set numbers (logger `LoggedSetRow`, History `VariationCard`). (Standardized 2026-07-25 — see docs/decisions.md.)
- STORED orderIndex = stable sort key with gaps after deletion. NEVER renumber stored orderIndex.

## RIR
- Two RIR entry paths, both LOCKED and NOT redundant:
  (1) **pre-log chips in the input card = capture-in-the-moment** (primary — set RIR while the set is fresh), and
  (2) **post-log inline tag on each set row / set-edit sheet = correct-after** (fix RIR, weight, or reps later).
  WHY: in-the-moment capture and later correction are different jobs. Do NOT flag "RIR settable in two places" as redundant and do NOT collapse them.
- After each Log Set, input RIR RESETS to nil (each new set starts blank; no carry-forward).
- Toggle-to-clear: tapping the selected RIR chip clears to nil (nil ≠ 0; never display nil as 0).
- Row RIR pill: amber for 0–1, neutral for 2+, dashed "+ RIR" when unset.

## Logger layout
- Lower section = thin totals strip (exercise · N working sets · total volume; NO e1RM) + one self-contained card per variation (own sets/volume/e1RM/editable note).
- **Excluded-volume note (2026-09-21, replaced the bare "*").** Both per-exercise volume labels (the totals strip AND the per-variation card) now render the standardized worded note `SetFormatting.excludedVolumeNote(count)` — the SAME note History/SessionRow/Analytics show — as a separate `.caption2`/`.tertiary` line, per-exercise, ONLY when count>0, instead of suffixing a bare `"*"` on the volume number. The per-exercise count is `WorkoutRepository.excludedWorkingSetCount(_:)`, using the SAME stack/band-only rule as the session-level `excludedNonKgSetCount` (`setKind == "working" && !resolvedLoadMode.isKgBearing`) — so a no-bodyweight bodyweight set (the reps-only fallback) is NOT counted and NOT labeled "(stack/band)", matching every other surface. The volume label's `"—"` fallbacks (empty working list; the reps-only `kg == 0 && any-unweighted` case) are UNCHANGED — they key off a LOCAL "any working set contributed no kg" flag, independent of the narrowed note count.
- Logger has NO exercise-count in strip; History DOES ("N exercises"). Intentional.
- Variation chip = pure input selector; all cards always visible.
- Rest card = one line, pinned outside ScrollView, timestamp-derived (restEndsAt persisted). No auto-scroll after logging.
- Edit + normal logging both wrapped in a card; edit buttons = 3 equal (Cancel · Delete · Update), Update filled blue, Delete red text, delete confirmation required (edit-mode Delete only).
- **Per-set delete on a logged-set row (Issue 3, LOCKED — visible trash control, IMMEDIATE).** Each `LoggedSetRow` shows a trailing **trash** button (the SAME affordance History uses to delete a variation: `Image(systemName: "trash")`, `.subheadline`, `.tertiary`, `.plain`) after the RIR pill. Tapping it deletes that ONE set immediately — NO confirm dialog (a logged set is quick to re-add; a confirm on every delete is friction). It is **additive** — the row's tap-to-edit is unchanged, and the trash button's own tap does not trigger the row tap. Applies to ANY logged set of the shown exercise (all variations, warmup + working). Routes through the SAME `deleteSet(_:)` as the edit-mode Delete (rest-timer teardown if the resting set is removed, cancel-editing, `context.delete(set)` + save, failure → CRUD toast) — it just skips the `confirmationDialog` the edit-mode Delete still shows. **No repository set-delete method exists or was added:** a single set is a flat row with no dependent cleanup (notes attach to the (session, exercise, variation) triple, not a set; siblings + the note remain), and volume/e1RM/PR are live-derived off the `allSessionSets` @Query, so they recompute automatically. (History has NO per-set delete — it deletes whole variations via `repo.deleteVariation` — so there was no shared set-delete path to reuse; only the visual trash affordance is matched. Failure copy matches History's "Couldn't delete — please try again".) **D1 revision:** the design's original "swipe-to-delete" was replaced by this visible trash control because `.swipeActions` is INERT here — the rows are a `VStack`/`ForEach` card, not a `List`, so a swipe never fired. The outcome (fast in-logger set delete) is unchanged.
- Note lifecycle (LOCKED — subtle, do NOT "simplify"; description matches `ActiveWorkoutView.swift`): per-variation note state is held in `noteTexts[variationKey]` / `noteEntities[variationKey]` dicts plus a `@FocusState focusedNoteKey`. `loadAllNotes()` overwrites both dicts from disk for the (session, exercise) pair whenever the exercise changes (`.task(id: selectedExerciseID)`). Save-on-blur is `.onChange(of: focusedNoteKey)` calling `saveNote(for: oldKey)` — it persists via the OLD focused key, never the new one. `saveNote(for:)` writes using the CARD'S OWN fixed `variationKey` (its comment: "never reads currentVariationKey"); empty text deletes the note, else update-or-insert. `flushAllNotes()` iterates all keys and is called on Finish, on Close, and on exercise switch (`selectExercise`). WHY: switching chip/exercise moves focus before the edit commits; keying saves to the fixed card key + old focus key prevents a note being written to the wrong variation.

## UI notes (logger)
- Rest timer auto-starts on log (`defaultRestSeconds`), adjustable.
- **Resume/open exercise seed (Build 2, catalog-derived; revised 2026-09-14).** The logger seeds its current exercise ONCE per presentation (`.onAppear`, one-shot via `didSeedInitialExercise`), through the pure `LoggerResumeSeed.exerciseIDToSeed`: when the session has **≥ 1 logged set**, it seeds from the **most-recent set's exerciseID** (`allSessionSets.last`, `@Query` sorted by `orderIndex`) — so a set logged by ANY writer, including the agent, is shown on resume (the store is the source of truth on open, not a stale pointer). A **0-set** session falls back to `lastSelectedExerciseID`, else `ExerciseCatalog.defaultExerciseID` (the first exercise by `sortOrder`; with the current six that is bench_press). `lastSelectedExerciseID` still tracks in-logger selection AFTER open (via `selectExercise`) and remains the 0-set fallback; it no longer overrides a session that already has sets. The one-shot guard preserves a deliberate mid-session exercise switch across a re-appear. WHY: an agent-logged set was invisible on resume because the logger opened on the stale `lastSelectedExerciseID` and filtered the set out — see docs/decisions.md 2026-09-14. See docs/features/exercise-catalog.md.
  - **Variation seed too (revised 2026-09-17).** The SAME one-shot seed now also derives the current VARIATION (`selectedAttributes`) from the seeded exercise's most-recent set, via `LoggerResumeSeed.variationAttributesToSeed` → `VariationFormatting.attributes(exerciseID:variationKey:)` applied AFTER `selectExercise` (which resets attributes to the exercise defaults). It derives from the set's **variationKey**, not `set.attributes`, so an OLD agent set (empty attributes, correct variationKey) still seeds the right variation. `nil` (no logged set for the exercise, or a zero-dimension exercise) keeps the defaults. Same one-shot guard — a mid-session variation switch is not re-seeded. WHY: without it the selector + per-variation card showed the DEFAULT variation ("Standard · Neutral"), not the agent-logged one (variation-sync Issue 3) — see docs/decisions.md 2026-09-17.
  - **ONE representation — what the logger shows is exactly what it saves (2026-10-01).** The logger used to keep TWO views of the current variation: what it DISPLAYED (the pickers/chip/summary read `selectedAttributes[key] ?? default`) and what it WROTE (`currentVariationKey` + the set's `attributes`, both from the RAW dictionary). The seeds above fill that dictionary from the lenient `VariationFormatting.attributes`, which DROPS a missing dimension — so a stored partial key (e.g. an unchecked agent write `pull_up|grip_width=wide`, or a routine entry saved before its custom exercise gained a dimension) made the pickers show "Wide · Neutral" while `pull_up|grip_width=wide` was saved into a separate history bucket, and the recap / smart defaults / note / target-line lookups (all keyed by `currentVariationKey`) read that phantom bucket. **Now a partial selection is UNREPRESENTABLE:** every assignment goes through ONE function, `setChoices(_:)` (a plain function — SwiftUI `@State` doesn't reliably fire `didSet`), which completes the choices with the pure `LoggerVariationChoices.completed` (each dimension of the SELECTED exercise keeps a valid supplied option, else takes its default; foreign keys dropped; dip → `[:]` → bare id). The initial `@State` value is complete too (not `[:]`). The chip and summary read `LoggerVariationChoices.displayed` over the same dictionary. So the display, the written key, the written attributes, and every lookup derive from one complete set of choices. Filling a default is allowed here — the logger is a SCREEN that shows the choice (the amended LOCKED rule, docs/features/exercise-catalog.md). Assignment sites: `.onAppear` resume seed, `selectQueueEntry` (routine queue), `selectExercise` (defaults), the picker binding's setter, and the initial value — all complete. **Regression guard — a GATE CHECK, not only construction:** the view is not unit-testable, so `verify-fitlog` step **4d** text-checks `ActiveWorkoutView.swift` every gate: `selectedAttributes` may be changed ONLY inside `setChoices(_:)` and only by assigning `LoggerVariationChoices.completed(…)`. It flags plain / `self.` / subscript / compound assignment, mutating calls (`removeValue`, `merge`, `updateValue`, `removeAll`, `append` via a subscript, …), a `$selectedAttributes` binding, `&selectedAttributes` inout, and a key path; a hit is a FAIL (verdict BROKEN), and its matcher self-test (16 known mutations must fire, 15 legitimate shapes must not) must pass before the result is trusted. `LoggerVariationChoicesTests` pins the pure completion for every seed shape plus the display-equals-written-key invariant. Known gaps of the text check: a mutation split across lines, a mutation inside a helper reached by another name, and the initial value reverting to `[:]` are not caught (see verify-fitlog.md 4d). No visual change: defaults were already displayed, and every UI-test seed key is canonical. See docs/decisions.md 2026-10-01.
- **Load ENTRY styles (Build 3d) — keyed off loadKind, not loadType.** `LoadEntryStyle.resolve(loadKind:loadType:isDumbbellSelected:)` (`Utilities/LoadMode.swift`) picks the load control: `external` → total-weight field (or per-hand when a dumbbell-capable exercise has Dumbbell selected — loadType's only entry role); `externalAdded` → the BW± control; `stack` → an ordinal stepper (min 1, no cap); `band` → a free-text field with quick-pick chips of the exercise's prior labels (`repo.distinctBandLabels`, case-insensitive dedup, not case-normalized on save). Band Log Set is disabled until a non-empty label is entered. All modes write through the shared `LoadMode.normalizedLoadFields` normalizer. This FIXED the 3c data-loss path (a stack/band exercise previously fell into the bodyweight control and its input was discarded). See docs/features/load-model.md.
- **Smart-default carry-forward (Build 3d) covers stack/band.** `WorkoutRepository.lastWorkingSet` (the load-mode-agnostic sibling of `smartDefault`) seeds the last `stackPosition` / `bandLabel` for the exercise+variation, exactly as kg sets carry weight; the last-time recap renders the new notation (`Stack N × R` / `Label × R`).
- **Bodyweight-load direct-edit (Issue 2, LOCKED — mode selector, sign is mode-driven).** On bodyweight lifts (pull-up, dip) the load is the SIGNED `externalLoadKg` (0 = BW, + = added, − = assisted). Besides the +/− steppers (kept, for quick nudges), tapping the **BW/+N/−N display** opens a small sheet with a **segmented mode selector (BW / Added / Assisted)** + a **positive-only magnitude** field: BW → 0, Added → +magnitude, Assisted → −magnitude. The **sign comes from the MODE, never typed** — the magnitude is positive-only (`abs`), so "forgot the sign" is structurally impossible. Opening pre-selects the mode + magnitude from the current value (e.g. −20 → Assisted / 20). It writes the resolved signed value into the SAME `inputWeightDisplay` the steppers use, so the existing log/save path (`logSet` → `externalLoadKg`, CRUD toast on failure) and all downstream volume/e1RM are reused — no new storage, no metrics change. The pure mapping is `Utilities/BodyweightLoadInput.swift` (`signedValue(mode:magnitude:)` / `decompose(signedValue:)`, unit-tested). Barbell/dumbbell load entry is UNCHANGED (plain positive field). The BW/+N/−N display formatting is unchanged (`SetFormatting`).
- **Weight-entry hint (LOCKED).** For barbell lifts the logger shows a STATIC reminder to enter the **TOTAL weight including the bar** — e.g. "Enter total incl. 45 lb bar" — using the **`barWeightKg`** setting (US default 45 lb ≈ 20.41 kg) only as the displayed bar figure. There is **NO per-side calculation**. Bar weight is never auto-added to what the user enters; the user logs the **total** for barbell lifts. WHY (reversal — see docs/decisions.md 2026-07-25): a per-side hint `(total − bar) / 2` was specced but never built; the user enters total-incl-bar by design and prefers it, so the requirement was retired rather than built. (The `barWeightKg` setting itself is documented in docs/features/settings-export.md.)
- Per-variation note. Each variation holds its own note; switching the variation chip loads that variation's note. Logger Logged Sets list groups BY VARIATION (matches History's cards); session volume is per-variation. **Voice notes (schema v6, Phase 2b) attach an optional recording to the note, transcribe it into `text`, and offer inline play/pause + duration in the note-area control row — see docs/features/voice-notes.md.** Note the v6 delete-rule change: a note is empty/deletable only when `text` is empty AND `audioPath == nil` (a voice-only note is kept); `saveNote`'s empty-text branch enforces this.

## Session dismissal — finish/discard (LOCKED — do not regress)

The active workout is a `fullScreenCover` in `TodayView` (`isPresented: $showActiveWorkout`)
whose content is `if let session = activeSessions.first { ActiveWorkoutView(...) }`. Both
**finish** and **discard** run from `FinishWorkoutSheet` and must return to Today.

- **Explicit end-intent signal (not a status guard).** `FinishWorkoutSheet` takes an
  `onEnded` callback that BOTH `saveWorkout` and `discardWorkout` invoke — for discard,
  **before** `deleteSession`. `ActiveWorkoutView` sets a `workoutEnded` flag from `onEnded`
  and dismisses in the finish sheet's `.onDisappear` when `workoutEnded` is true. **Do NOT**
  gate this dismissal on `session.status` — discard deletes the session (status stays
  "active" on the freed model), so a status read would fail and strand the cover.
- **TodayView safety reset.** `.onChange(of: activeSessions.isEmpty)` forces
  `showActiveWorkout = false` whenever the active session disappears — a belt-and-suspenders
  guard so the cover can never be left presenting a nil session (covers any future
  session-ending path). WHY (LOCKED): a 2026-07-27 bug left a **black, control-less screen**
  after discard (force-kill required) because the cover stayed presented with
  `activeSessions.first == nil`. See docs/decisions.md 2026-07-27.
- Covered by `FitLogUITests/DiscardWorkoutUITests` (empty-discard, with-set-discard,
  finish — each asserts a clean return to Today).
- **Empty-workout-finish rule (SOFT, 2026-09-16).** An EMPTY (zero-set) finish never completes
  silently. BOTH UI finish entries gate on the shared `WorkoutRepository.isSessionEmpty(_:)`:
  `TodayView`'s one-tap **Finish** (`finishTapped()`) and `FinishWorkoutSheet`'s **Save**
  (`saveTapped()`). On an empty session each opens a `confirmationDialog` **"This workout is
  empty"** — *Nothing was logged. Finish it anyway, or discard it?* — with **Finish anyway**
  (the existing `finishSession()`/`saveWorkout()`), **Discard** (the existing `discardSession()`/
  `discardWorkout()`), and **Cancel**. A non-empty finish is unchanged. The rule only interposes
  the choice — no new write. Empty-workout discard skips the second "cannot be undone" confirm
  (nothing to lose); non-empty discard keeps its destructive confirm. The agent's `finish_session`
  mirrors this with a two-card offer. See docs/decisions.md 2026-09-16 + docs/features/agent-layer.md ("Write tools and the command layer", `finish_session`).

## Error surfacing (CRUD-UX gate, Build 2)
- **USER-DATA saves toast on failure; the rest-timer stays quiet.** Set log/edit/delete, note
  save/empty-delete, voice-note attach + transcript, and the row RIR toggle now `catch` a failed
  `context.save()` and surface the app-wide toast (`ErrorReporter.shared.report(...)`, keeping the
  `[FitLog] ⚠️` log). The **rest-timer `restEndsAt` persistence** (startRest/adjustRest/endRest) is
  classified TRANSIENT — a failed persist is not lost user data and recomputes — so it logs only, NO
  toast. See docs/features/settings-export.md "Error surfacing" for the mechanism + classification rule.

## Open items

- **SetFormatting routing — live input echo — ✅ RESOLVED (2026-07-27).**
  `ActiveWorkoutView.bodyweightInputLabel` (the live pre-log input echo) now routes the
  BW / +N / −N notation through the shared `SetFormatting.loadLabel(kg:isBodyweight:displayUnit:)`
  — the SAME single path every other set display uses — instead of hand-rolling the sign
  logic. It converts the display input back to kg, calls `loadLabel`, and keeps the input
  echo's unit suffix for the signed case ("BW" stands alone). The U+2212 minus now comes
  from `SetFormatting` (no second copy). Behavior-preserving: BW / +N / −N render exactly
  as before for barbell and bodyweight lifts. (Was deferred to the Phase 2 cleanup gate;
  done in a cleanup pass — see `docs/decisions.md` 2026-07-27.)

## Changelog

- 2026-10-01 — **The logger writes what it displays (resume-seed fix).** A partial seeded variation (lenient parse
  drops a missing dimension) made the pickers show the default while the partial key was written into a separate
  bucket. `selectedAttributes` is now complete by construction: every assignment goes through `setChoices(_:)` →
  `LoggerVariationChoices.completed` (pure, `LoggerVariationChoicesTests`), and its initial value is complete. The
  regression guard is a GATE CHECK — `verify-fitlog` step 4d fails the gate if `selectedAttributes` is changed
  anywhere but `setChoices` (with a matcher self-test). No visual change. Volume's dumbbell check (reads stored attributes), custom-dimension freeze rules, backup restore,
  and stored data are untouched (separate follow-ups). See the "ONE representation" note under UI notes.
