# Roadmap & status

The current phase, what comes next, and every open item: follow-ups, deferred work, candidates, features
and release readiness. CLAUDE.md's CURRENT PHASE line points here. This file holds CURRENT state only.
History lives elsewhere: the full roadmap as it stood on 2026-10-06 — every done item, build-by-build
record, superseded plan and dated gate result — is archived verbatim at
[`archive/roadmap-2026-10-06.md`](archive/roadmap-2026-10-06.md), and the reasoning behind each change is in
`docs/decisions.md` under its date. Device sign-off state is in `docs/device-signoff.md`.

**Labels.** A follow-up keeps its label for life: `(a)`…`(vy)` is one running series, and a letter is never
renumbered or reused. Closed labels are listed at the end, so an old reference still resolves; a follow-up
moves to that closed line once it is done and, where a device check applies, device-verified. The next new
follow-up is `(vz)` — (ii) is skipped (see the note under "Open follow-ups"). Older, section-local series (Phase 2 "item a", Phase 4 "carry (f)", 5.3c "follow-up
(c)") are always written with their prefix.

## Current phase

**CURRENT PHASE: v2 Phase 5 (Agent layer) — sub-phases 5.1–5.3c are closed (5.3c on 2026-09-24); the work since then runs as the operator's sequence below (set 2026-09-30; R4 parts 2 and 3 ✅ DONE (2026-10-06)), and Phase 5.4 (the Readiness card, with Coach on top — redefined 2026-10-25) follows it, with a fresh design + Claude Code session pair.**

### NEXT — in order

Re-planned (operator, 2026-10-31): **Phase 5.4 slice 4, "ready to push", is PARKED in its RIR form** — for a user who trains near failure it would never fire, FitLog has no target rep range or RIR, and it can't tell
which exercise is planned today. NEXT, in order: (1) the operator's week of phone checks on the current build; (2) the
daily history; (3) routines linked to weekdays; (4) slice 4, redesigned on double progression; (5) slice 5 — Coach's
Health tools. See `docs/decisions.md` 2026-10-31 and NEXT item 4 below. The daily history ✅ DONE (2026-11-01,
75b4c48); routines linked to weekdays ✅ DONE (2026-11-01, 5f77be9); variation titles ✅ DONE (2026-11-02, e63467a);
Progress's most-trained variation (PR1), the bar weight following a unit flip ((dl)) and the logger's "Last time" block
✅ DONE (2026-11-04, 10974b6); bundle B6 — the Readiness method tuned on the operator's real history ✅ DONE
(2026-11-05, d06811b); the inputs follow the "Last time" highlight ✅ DONE (2026-11-05, 798ce79); the move to the new
development Mac, closing (br) ✅ DONE (2026-11-07, e3036ff — `docs/decisions.md` 2026-11-07). NEXT (operator,
2026-11-07), before the queued features: ~~(a) switch to Xcode 27.2 and run a second gate on unchanged code~~ ✅ DONE
(2026-11-07 — second gate PASS on Xcode 27.2, `docs/decisions.md` 2026-11-07); ~~(b) the first phone install from the new
Mac, after a fresh backup~~ ✅ DONE (2026-11-07 — after a fresh backup, kept in the operator's private folder, FitLog was
installed from Xcode 27.2, and the operator checked every feature on the phone); ~~(c) check for git-ignored files on the old Mac that the new one needs~~ ✅ DONE (2026-11-07 —
no secret among them; where Coach's API key lives is (lz)); ~~(d) clear the project's files from the old Mac~~ ✅ DONE (2026-11-08). Then the queued
NEXT (operator, 2026-11-05): ~~(1) the file-size limits~~ ✅ DONE (2026-11-07, ad3b640) — a tooling slice (`docs/decisions.md` 2026-11-05); ~~Phase 5.4 — the readiness rubric~~ ✅ DONE (2026-11-08, 3478873); ~~(2) the night-time resting
heart rate~~ ✅ DONE (2026-11-09, 9ed58a3) — designed 2026-11-08 (`docs/decisions.md` 2026-11-08, F3) — NEXT: the night-time resting heart rate, the read time and a refresh button ((F3), `docs/decisions.md` 2026-11-05); ~~(3) the alternation
helper~~ ✅ DONE (2026-11-09, 0455571) — which of two same-day routines is due — which ALSO puts the most probable routine FIRST and highlighted in the
+ menu: by weekday, then the least-recently-done candidate, so barbell and dumbbell bench alternate (operator,
2026-11-03, reversing "the + menu stays as it is"); (4) slice 4 redesigned; (5) slice 5. Alongside, the Runner's pilot — test gaps in the alternation helper (test-only; feature file approved by the operator 2026-11-15): ~~slice 1 — (np), the match is scored against every routine~~ ✅ DONE (2026-11-15, 1ea105b); ~~slice 2 — (nq), the scan skips a workout that matches nothing, or a routine not on today~~ ✅ DONE (2026-11-15, 2922783) — the pilot's two slices are done; (nr) stays open. Then the Runner's pilot 2 — two test gaps the first pilot's review found (test-only; feature file approved by the operator 2026-11-15): ~~slice 1 — (oa), a routine with no weekdays takes part in the match~~ ✅ DONE (2026-11-15, 7ca9af6); ~~slice 2 — (of), the scan passes more than one unmatched workout~~ ✅ DONE (2026-11-15, 2905f58) — pilot 2's two slices are done. Then the Runner's version-2 pilot — the Readiness detail screen's Refresh button shows when a refresh is running ((nl); feature file approved by the operator 2026-11-17): ~~slice 1 — a spinner in the arrow's place while a refresh runs~~ ✅ DONE (2026-11-18, dff57f5) — its one slice is done; its two phone checks were signed off on the operator's phone on 2026-11-18 (2 good, 0 later). Then the Runner's second version-2 feature — Settings: safe confirmations and honest weight fields ((bp), (kp), (kq), (kr), (ks), (kt), (cb), (dj), (ku); feature file approved by the operator 2026-11-19): ~~slice 1 — the four data confirmations become alerts with Cancel and a named action~~ ✅ DONE (2026-11-19, 185d28c); ~~slice 2 — the Bar Weight field~~ ✅ DONE (2026-11-19, 32bf535); ~~slice 3 — the Body Weight field~~ ✅ DONE (2026-11-19, c750d60) — its three slices are done; its four phone checks were signed off on the operator's phone on 2026-11-19 (4 good, 0 later). Then the Runner's third version-2 feature — the Settings redesign: grouped rows, sub-screens, Developer Tools (PRIORITIES.md item 1(b); feature file approved by the operator 2026-11-19): ~~slice 1 — the main screen in grouped rows, with the Body Weight screen and Developer Tools~~ ✅ DONE (2026-11-19, 84efffa); ~~slice 2 — the Coach screen~~ ✅ DONE (2026-11-20, 1e3d3a5); ~~slice 3 — the Backup and Restore screen, the undo alert's new words and the bar weight's reload across screens~~ ✅ DONE (2026-11-20, 6cc53d2) — its three slices are done; its five phone checks were tested on the operator's phone on 2026-11-20 (4 good, 1 later): the Backup and Restore wording check stays open, follow-up (qj). Then the Runner's fourth version-2 feature — iCloud backup you can watch finish (PRIORITIES.md item 1(c); feature file approved by the operator 2026-11-20): ~~slice 1 — the main screen's Apple Health row drawn like the other rows~~ ✅ DONE (2026-11-21, 8991475); ~~slice 2 — the Back Up to iCloud row's states on the Backup and Restore screen~~ ✅ DONE (2026-11-21, 9b161de); ~~slice 3 — the main screen's Backup and Restore row value~~ ✅ DONE (2026-11-21, f308d9e) — its three slices are done; its five phone checks are recorded in `docs/device-signoff.md`; the operator's phone test asked for a fix round: ~~slice 4 (fix round 1) — offline or network errors are not failures, and an upload failure clears once the copy is uploaded~~ ✅ DONE (2026-11-21, 47820b3) — its five phone checks were signed off on the operator's phone on 2026-11-21, on the fixed build (5 good, 0 later). Then the Runner's fifth version-2 feature — automatic iCloud backup (PRIORITIES.md item 1(d); feature file approved by the operator 2026-11-21): ~~slice 1 — one backup model for the whole app~~ ✅ DONE (2026-11-21, a57140d); ~~slice 2 — the Automatic Backup switch, the Frequency row and the footnote's sentence on the Backup and Restore screen~~ ✅ DONE (2026-11-21, a8cda96); ~~slice 3 — the schedule: the due rule and the run conditions, the trigger on opening, the start when the switch is turned on, the empty-FitLog guard, the settings-export rule and `docs/security.md`~~ ✅ DONE (2026-11-21, ac682b7) — its three slices are done; its four phone checks were answered "later" on the operator's phone on 2026-11-21 (0 good, 4 later) — he tests the feature over three days and asked to merge and continue with the other features; all four stay open in `docs/device-signoff.md`, follow-ups (rw)–(rz). Then the Runner's sixth version-2 feature — logger: a deleted set's numbers, and failed saves (PRIORITIES.md item 2, follow-ups (ln), (lq) and (lr); feature file approved by the operator 2026-11-22): ~~slice 1 — deleting the set being edited refills the input card from the highlighted set, from the edit card or its row trash button; any other delete leaves the inputs alone~~ ✅ DONE (2026-11-22, 98425fa); ~~slice 2 — a failed save of a set, logged, edited or deleted, from the logger or from Coach, is undone, so nothing saves later and a retry saves once; a failed Update or edit-card Delete keeps the edit card open~~ ✅ DONE (2026-11-22, 5adc348) — its two slices are done; its three phone checks were signed off on the operator's phone on 2026-11-22 (3 good, 0 later). Then the Runner's version-2 feature "logger-strip-warmup-count" — the logger's totals strip counts warm-ups (LG10 amended; the operator approved the feature): ~~slice 1 — the strip's set count names warm-ups with the shared words, and the line ends after the set count when there is no volume to show~~ ✅ DONE (2026-11-26, e7adaf4) — its one slice is done; its phone test passed on 2026-11-27 (item 1 good; 1 good, 0 later) — its one phone check is signed off in `docs/device-signoff.md`; it waits for the operator's merge. Then the Runner's version-2 feature "settings-backup-row-busy-value" — the main Settings screen's Backup and Restore row keeps a value through a backup (follow-up (qt); the operator approved the feature and decided its words, 2026-11-27): ~~slice 1 — "Preparing…" while a backup is being built, and the backup's own date during the tick~~ ✅ DONE (2026-11-27, 4d47ae4) — its one slice is done; its phone test passed on 2026-11-28 (item 1 good; 1 good, 0 later) — its one phone check is signed off in `docs/device-signoff.md`; it waits for the operator's merge. Then the Runner's version-2 feature "settings-backup-row-always-value" — the main Settings screen's Backup and Restore row always shows a value (follow-up (tl); feature file approved by the operator 2026-11-28): ~~slice 1 — the Back Up to iCloud model tells signed out, before the first reading and no usable answer apart~~ ✅ DONE (2026-11-28, 539a340); ~~slice 2 — the main row reads "iCloud Off", "Checking…" or "Unavailable"~~ ✅ DONE (2026-11-28, d9a8ddb); ~~slice 3 — the main row reads "iCloud Full", in orange, when the last backup failed because iCloud is full~~ ✅ DONE (2026-11-28, bc7bb70) — its three slices are done; its phone test passed on 2026-11-28 (items 1, 2 and 3 good; 3 good, 0 later) — its three phone checks are signed off in `docs/device-signoff.md`; (tl) closed — its phone checks 1 and 2 are good (2026-11-28); it waits for the operator's merge. Then the Runner's version-2 feature "history-edit-finished-workout" — edit finished workouts, History first (7 slices; the operator's decisions in the Design session, 2026-11-28, `docs/decisions.md` 2026-11-28): ~~slice 1 — an edit of a finished workout never moves it in time: the write path and the added set's builder~~ ✅ DONE (2026-11-29, a217faf); ~~slice 2 — one home for the load card's titles and captions, `LoadEntryText`, shared by the logger and History's coming set sheet~~ ✅ DONE (2026-11-29, 2eb5288); ~~slice 3 — the session detail's edit mode: "Edit" / "Done" in the navigation bar, the exercise card's trash only in edit mode~~ ✅ DONE (2026-11-29, c85d02b); ~~slice 4 — editing one set of a finished workout: each set row a button in edit mode, opening the Edit Set sheet~~ ✅ DONE (2026-11-29, 927fd57); ~~slice 5 — deleting one set of a finished workout: the row trash in edit mode, the "Delete Set?" dialog, or today's "Delete Exercise?" / "Delete Workout?" for the last set of an exercise / of the workout~~ ✅ DONE (2026-11-29, 405025f); ~~slice 6 — adding a forgotten set to a finished workout: "Add Set" under each card in edit mode, the sheet as "Add Set" filled from the card's last set, HI8~~ ✅ DONE (2026-11-29, ac7aeda); ~~slice 7 — the History row follows an edit of its workout with no relaunch: `SessionRow` reads its sets through a live per-session query~~ ✅ DONE (2026-11-29, 3c94b16) — its seven slices are done; the feature's build is complete; its phone test passed on the operator's iPhone on 2026-11-29 (items 1–8 good; 8 good, 0 later) — its eight phone checks are signed off in `docs/device-signoff.md`; the run's extra phone item on where the "Delete Set?" question appears, (ux), was judged good too; it waits for the operator's merge.

Just done: **uitest-lost-tap-sent-again, slice 2 — the Settings row tap is sent again and every later tap says so** ✅ DONE (2026-11-30, 026a66a). Test-only. The row tap of the shared `openSettingsScreen` in `FitLogUITests/ScreenshotVisibility.swift` now goes through `tapUntilTaken`: it is sent again only while the same navigation bars show and the row can still be tapped, inside `UITestWait.nav`, with the same message. The later taps of `pickSettingsMenuOption`, `setSettingsSwitch` and `openSettingsMenu` now write log lines opening with the fixed words `TAP SENT AGAIN: `; in `FitLogUITests/` those words stand only in `ScreenshotVisibility.swift`. Gate 2 passed on its first run; the code review found no blocking finding. P8 and P9 (the Backup and Restore row) became phone checks by the operator's accept (questions q6 and q7) after the plant review called their two plants not valid (the test fails at the setup step that opens the Backup screen). No test method's name changed, none added, removed or skipped, no time limit changed, no sleep added, no picture added, retaken or renamed; no app code, no lock changed, no schema change, no new text (`docs/decisions.md` 2026-11-30, uitest-lost-tap-sent-again, its slice-2 part). Follow-ups (vu), (vv) and (vw) from the review; (vx) — the cause of the lost tap is not known — and (vy) — the taps left as one tap —, both for the operator. No phone item was given for this slice, so nothing is added to `docs/device-signoff.md`. The feature "uitest-lost-tap-sent-again" is built — its two slices are done (40e6b4e, 026a66a). NEXT: the operator's phone test of the feature "uitest-lost-tap-sent-again".

Also done: **uitest-lost-tap-sent-again, slice 1 — a choice tap the app did not take is sent again** ✅ DONE (2026-11-30, 40e6b4e). Test-only. In a whole-suite run the app does not complete one tap in about one run of five (measured by the Workshop, 2026-11-30: `FinishWorkoutChipsUITests` failed five times in about 28 runs; a Settings row lost its tap in the same run; the cause is not known). The new shared `tapUntilTaken` and `tapChoice` in `FitLogUITests/ScreenshotVisibility.swift` send a choice tap again when the screen shows no change: up to three tries inside the caller's limit, a new tap after 2 s of no change, no second tap after a wrong answer; a later try that was needed writes a log line opening `TAP SENT AGAIN: `. The five private `selectKind` helpers (`FinishWorkoutChipsUITests`, `LoggerTotalsStripUITests`, `TodayActiveCardUITests`, `LoggerDeleteRefillUITests`, `LoggerFailedSaveUITests`) and the three inline taps of `SessionDetailEditSetUITests` ("Added", "Assisted", "BW") use them, each with the same element, check, limit and message. P6 and P7 (the Edit Set sheet's load choice) are proven by RED plants; P1–P5 (the logger's Warmup tap) became phone checks by the operator's accept (questions q1–q5) after the plant review called their five plants not valid. No test method's name changed, none added, removed or skipped, no time limit changed, no sleep added, no picture added, retaken or renamed; no app code, no lock changed, no schema change, no new text (`docs/decisions.md` 2026-11-30, uitest-lost-tap-sent-again, slice 1). Follow-ups (vs) and (vt); (um), (ve) and (vr) gain a note. NEXT: slice 2 of the feature "uitest-lost-tap-sent-again".

Also done: **uitest-settings-look-first-waits, slice 3 — SettingsScreenshotTests waits through the look-first pair; the stays can be counted** ✅ DONE (2026-11-30, 9ee762a). Test-only. In `FitLogUITests/SettingsScreenshotTests.swift` 20 waits changed in place to the shared look-first pair — 19 to `appears(within:)` (among them the ten "FitLog" waits after a launch, the three waits of `openBackupScreen`, and the `if … { tap() }` waits of `closeSettingsIn` and `openWorkout`) and 1 to `disappears(within:)` ("Cancel closes the alert") — each with the same element, limit, assertion and message; its 22 stays are unchanged (10 thrown-away waits, 12 last waits before a picture). The counts of the feature file's decision 7 now hold, counted as calls in the eight Settings-side files: `waitForExistence(` is called 28 times (the 27 stays and once inside `appears(within:)`), `waitForNonExistence(` once (inside `disappears(within:)`). The whole feature: 74 waits changed (9 + 45 + 20), 27 stayed, plus `pickUnit`'s own check and the operator's wait-until-tappable check in the shared menu helpers (both slice 2). Gate 4 failed once on an untouched logger test, `FinishWorkoutChipsUITests/testChips_countWarmups_fromEachExercisesOwnSets`, which passed alone (the operator accepted question q2; (vr)); gate 5 was not run; gate 6 passed on the same tree (a flaky pass), and 9ee762a was committed on it. No test method's name changed, none added, removed or skipped, no time limit changed, no picture added, retaken or renamed; no app code, no lock changed, no schema change, no new text (`docs/decisions.md` 2026-11-30, uitest-settings-look-first-waits, its slice-3 part). Follow-ups (vo) — the other UI-test classes, the operator's later decision —, (vp), (vq) and (vr). No phone check (the feature's section 12 is "none"). The feature "uitest-settings-look-first-waits" is built — its three slices are done (6b1c98c, fc45803, 9ee762a). NEXT: the operator's phone close and merge of the feature's branch (the feature's section 12 is "none", so there is no phone item).

Also done: **uitest-settings-look-first-waits, slice 2 — the six Settings classes without pictures wait through the look-first pair** ✅ DONE (2026-11-30, fc45803). Test-only. The new shared disappear wait `XCUIElement.disappears(within:)` beside `appears(within:)` in `FitLogUITests/ScreenshotVisibility.swift` (`!exists || waitForNonExistence(timeout:)`) returns at once when the thing is already gone and otherwise waits exactly as before. The six Settings classes without pictures (`SettingsBackupScreenUITests`, `SettingsMainScreenUITests`, `SettingsCoachScreenUITests`, `SettingsConfirmAlertUITests`, `BodyWeightFieldUITests`, `BarWeightUnitFlipUITests`) use the pair at 45 places (the feature's decision 4 b–g; the slice title's "46" was a miscount — 74 changed = 9 in slice 1 + 45 + 20 in slice 3), each with the same element, limit, assertion and message; the three "must not appear within 3 s" waits are unchanged. `BarWeightUnitFlipUITests.pickUnit` now polls until the Bar Weight field has followed a unit change. By the operator's decision (2026-11-30), after gate 2 failed `SettingsScreenshotTests/testDarkModePersistence` on an Appearance-row tap that came too soon, the shared `pickSettingsMenuOption` and `openSettingsMenu` wait until the row can be tapped before each row tap (`waitUntilHittable`, `UITestWait.element`) and fail with "the '<id>' row never became tappable within 8 s — it reads '…'"; gate 3 passed on the first run after the fix. No test method's name changed, none added, removed or skipped, no time limit changed, no sleep added; no app code, no lock changed, no schema change, no new text (`docs/decisions.md` 2026-11-30, uitest-settings-look-first-waits, its slice-2 part). Follow-ups (vl), (vm) and (vn). No phone check (the feature's section 12 is "none"). NEXT: slice 3 of the feature "uitest-settings-look-first-waits" — `SettingsScreenshotTests`.

Also done: **uitest-settings-look-first-waits, slice 1 — the Settings UI tests' shared appear wait looks at the screen first** ✅ DONE (2026-11-30, 6b1c98c). Test-only. XCTest's own existence waits make their first check about one second after the call, also when the thing is already on the screen (measured by the Workshop on 2026-11-30 at main e7abd0c: 1,416 such waits in one gate, 26.3 test-minutes; 482 of them in the seven Settings-side classes, 9.2 test-minutes). The new shared `XCUIElement.appears(within:)` in `FitLogUITests/ScreenshotVisibility.swift` (`exists || waitForExistence(timeout:)`) returns at once when the thing is already there and otherwise waits exactly as before, with the same limit and the same failure after the whole limit; its doc comment says a new UI-test wait uses it and names the three kinds of wait that keep XCTest's raw call on purpose (a thrown-away wait, the last wait before a picture, "must not appear within 3 s"). The nine waits of the shared Settings helpers use it (`openSettingsFromToday` ×2, `settingsRowValue`, `pickSettingsMenuOption`, `openSettingsScreen`, `goBackToSettings` ×2, `setSettingsSwitch`, `openSettingsMenu`), each with the same element, limit, assertion and message; the two thrown-away waits are unchanged. Only `ScreenshotVisibility.swift` changed: no test method changed, added, removed, renamed or skipped, no time limit changed; no app code, no lock changed, no schema change, no new text (`docs/decisions.md` 2026-11-30, uitest-settings-look-first-waits). The other UI-test classes are unchanged, by the operator's decision. Follow-ups (vj) and (vk). No phone check (the feature's section 12 is "none"). NEXT: slice 2 of the feature "uitest-settings-look-first-waits" — the disappear wait, six Settings classes and `BarWeightUnitFlipUITests.pickUnit`.

Also done: **history-edit-finished-workout, slice 7 — the History row follows an edit of its workout with no relaunch** ✅ DONE (2026-11-29, 3c94b16). `SessionRow` reads its sets through a live per-session query (filtered by the session's id, in `orderIndex` order; an explicit `init(session:)`, its call sites unchanged), its title entries through `VariationFormatting.sessionExerciseEntries` over those sets (the same rule as `repo.exerciseNames`) and its working-set count from them; the volume and the excluded-volume note still come from `repo.sessionVolume`. So the row, in History and in Today's "Earlier", shows an edited, deleted or added set's figures at Back, with no relaunch; every text and the layout are unchanged. Today's Last Workout card already followed an edit through its live working-set query and is unchanged. `docs/features/history.md` updated (the History list, the exercise line, Today, "Rules for changing it"); no lock changed, no schema change, no new text (`docs/decisions.md` 2026-11-28, the feature's design). New tests: `SessionDetailFollowsUITests` (UI — the History row and Today's Last Workout card read "4 sets · 3740 lbs · 62 min", then "4 sets · 3875 lbs · 62 min" after set 1's reps go from 8 to 9, then "3 sets · 3005 lbs · 62 min" after a set is deleted); no existing test changed. Follow-ups (vh) and (vi); (no) gains a note. The feature "history-edit-finished-workout" is built — its seven slices are done (a217faf, 2eb5288, c85d02b, 927fd57, 405025f, ac7aeda, 3c94b16; `docs/decisions.md` 2026-11-28) — and its phone test passed on the operator's iPhone on 2026-11-29 (items 1–8 good; 8 good, 0 later); its eight phone checks are signed off in `docs/device-signoff.md`, and the run's extra phone item on where the "Delete Set?" question appears, (ux), was judged good too. It waits for the operator's merge. NEXT: the operator's merge of the feature "history-edit-finished-workout".

Also done: **history-edit-finished-workout, slice 6 — adding a forgotten set to a finished workout** ✅ DONE (2026-11-29, ac7aeda). In the session detail's edit mode each card shows, under its last set row and above its note, a row "Add Set" (`plus.circle` and the text in blue, `Views/SessionDetailAddSetRow.swift`) that opens the set sheet in its new add mode: the title "Add Set", the naming line without a set number ("Bench Press · Flat · Barbell", or the bare name), filled from that card's last set (the new pure `FinishedWorkoutEdit.lastSet`, highest `orderIndex`) with its load, reps and Working / Warmup kind and no RIR chip selected, and the buttons "Cancel" and "Add". "Add" builds a new set with `FinishedWorkoutEdit.addedSet` (the last set's identity and `loggedAt`, `orderIndex` = the session's highest + 1) and stores it through `WriteCommandExecutor.logSet` with origin `.userUI`, so it appears last in its card, no rest timer starts, no notification is scheduled and the workout's times are untouched (HI9). A failed save shows "Couldn't save — please try again", keeps the sheet open and stores nothing; a retry stores exactly one. The sheet's edit mode is unchanged. HI8 added to `docs/features/history.md` word for word as approved, with the add part of "Session detail", "Editing a finished workout" and "Rules for changing it"; no schema change, new texts as approved (`docs/decisions.md` 2026-11-28, the feature's design). New tests: `FinishedWorkoutEditLastSetTests` (unit) and `SessionDetailAddSetUITests` (UI); no existing test changed. New pictures `history-11-detail-edit-mode-dark` and `history-15-add-set-sheet-dark`; `history-14-delete-set-dialog-dark` retaken by its unchanged test. The gate passed on its second run, after an untouched logger test failed once (the operator accepted question q3; (ve)). Follow-ups (va)–(vg). No phone check this slice. NEXT: slice 7 of the feature "history-edit-finished-workout".

Also done: **history-edit-finished-workout, slice 5 — deleting one set of a finished workout** ✅ DONE (2026-11-29, 405025f). In the session detail's edit mode each set row shows, after its pencil, a trash button — VoiceOver "Delete set {n}"; its tap never opens the sheet. Which question it asks is decided by the new pure `FinishedWorkoutEdit.deleteQuestion(for:in:)`, by variation key: a variation with two or more sets → the new "Delete Set?" dialog, "This removes set {n} ({notation}) from this workout." (`FinishedWorkoutEdit.deleteSetMessage`), with "Delete" and "Cancel" — "Delete" removes that one set through `WriteCommandExecutor.deleteSet` with origin `.userUI`, the note stays, no `orderIndex` changes and the screen stays in edit mode; the only set of its variation → exactly today's "Delete Exercise?" dialog and delete (HI4); the only set of the workout → exactly today's "Delete Workout?", and the screen closes (HI3). A failed delete shows "Couldn't delete — please try again" and changes nothing. The dialog is in the new `Views/SessionDetailSetDelete.swift`. `docs/features/history.md` updated; no lock changed, no schema change, new texts as approved (`docs/decisions.md` 2026-11-28, the feature's design). New tests: `FinishedWorkoutEditDeleteQuestionTests` (unit) and `SessionDetailDeleteSetUITests` (UI); no existing test changed. New picture `history-14-delete-set-dialog-dark`. The review's blocking design finding — the last set's "Delete Exercise?" does not name the note and the voice recording — was accepted by the operator (question q2; (uw)). Follow-ups (ur)–(uz). No phone check this slice. NEXT: slice 6 of the feature "history-edit-finished-workout".

Also done: **history-edit-finished-workout, slice 4 — editing one set of a finished workout** ✅ DONE (2026-11-29, 927fd57). In the session detail's edit mode each set row is one button — a pencil after its RIR tag, VoiceOver "Edit set {n}" — that opens the Edit Set sheet (`Views/SessionDetailSetSheet.swift`): the naming line "{exercise} · {variation} · Set {n}" (or "{exercise} · Set {n}"), Working / Warmup, the load by the exercise's entry style with the logger's titles and captions (`LoadEntryText`) — barbell and dumbbell a decimal field with − / + steps, bodyweight an inline BW / Added / Assisted control with a positive-only magnitude field whose sign comes from the mode, stack − / +, band a label with quick-pick chips —, Reps, the RIR chips, and "Cancel" and "Update", with no Delete. Its values are the new pure `FinishedWorkoutEditDraft` (`Utilities/FinishedWorkoutEditDraft.swift`), which stores an untouched load exactly as it was, never re-read from the rounded text. "Update" saves that one set through `WriteCommandExecutor.updateSet` with origin `.userUI` — a finished workout's times untouched (HI9) — and closes the sheet, the screen staying in edit mode; a failed save shows "Couldn't save — please try again" and keeps the sheet open with the typed values; Cancel and swipe-down save nothing. The row is in its own `Views/SessionDetailSetRow.swift`, the plain row unchanged. `docs/features/history.md`, `logger.md` and `load-model.md` updated; no lock changed, no schema change, new texts as approved (`docs/decisions.md` 2026-11-28, the feature's design). New tests: `FinishedWorkoutEditDraftTests` (unit) and `SessionDetailEditSetUITests` (UI); no existing test changed. New pictures `history-12-edit-set-sheet-barbell-dark` and `history-13-edit-set-sheet-bodyweight-dark`. The gate passed on its second run, after an untouched logger test failed once (the operator accepted question q1; (um)). Follow-ups (uj)–(uq). No phone check this slice. NEXT: slice 5 of the feature "history-edit-finished-workout".

Also done: **history-edit-finished-workout, slice 3 — the session detail's edit mode** ✅ DONE (2026-11-29, c85d02b). The session detail gets an edit mode: the navigation bar's trailing text button reads "Edit" in the plain view and "Done" in edit mode — view state only, never stored, ended when the screen is left; Back stays the bar's first button and stays available. The plain view has no control that changes anything: each exercise card's trash is shown only in edit mode, with the same symbol, style, "Delete Exercise?" / "Delete Workout?" dialogs and deletes as before (HI3, HI4). The same "Edit" opens from a History row, Today's Last Workout card and Today's Earlier rows. `SessionDetailView` and its private `VariationCard` moved, unchanged, from `Views/HistoryView.swift` (635 → 262 lines) into the new `Views/SessionDetailView.swift`. `docs/features/history.md` updated; no lock changed, no schema change, new texts "Edit" and "Done" as approved (`docs/decisions.md` 2026-11-28, the feature's design). New tests: `SessionDetailEditModeUITests` (4 UI); no existing test changed. New picture `history-10-detail-plain-dark`; `history-04` … `history-08` retaken, their tests unchanged. Follow-ups (ub)–(ui). No phone check this slice. NEXT: slice 4 of the feature "history-edit-finished-workout".

Also done: **history-edit-finished-workout, slice 2 — one home for the load card's titles and captions** ✅ DONE (2026-11-29, 2eb5288). The load card's titles and captions moved, unchanged, from `ActiveWorkoutView` (`loadTitle`, `loadCaption`, `plateHintText`) into the new pure `LoadEntryText` (`Utilities/LoadEntryText.swift`), so the logger and History's coming set sheet share one home (the feature's decision 11); the logger calls it and shows the same texts in every case — nothing the user sees changed. `plateHintText` is removed. `ActiveWorkoutView.swift` 1894 → 1874 lines and its ceiling lowered to 1874. `docs/features/logger.md` names the new home and its guard; no lock changed, no schema change, no new text (`docs/decisions.md` 2026-11-28, the feature's design). New tests: `LoadEntryTextTests` (unit); no existing test changed. Follow-ups (tz) and (ua). No phone check this slice. NEXT: slice 3 of the feature "history-edit-finished-workout".

Also done: **history-edit-finished-workout, slice 1 — an edit of a finished workout never moves it in time** ✅ DONE (2026-11-29, a217faf). The first slice of edit finished workouts, History first (the operator's decisions of 2026-11-28: two features, History first and Coach second, sharing one save path; an Edit button and an edit mode; each set saves on its own; the exercise trash moves into edit mode; HI8 and HI9 new). `WriteCommandExecutor.updateSet` stamps the set's `loggedAt` and the session's `lastInteractionAt` only for an ACTIVE session, and `logSet` stamps `lastInteractionAt` only for an active session, so a finished workout keeps every time as stored; for an active workout, logger and Coach alike, nothing changed. The new pure `FinishedWorkoutEdit.addedSet` builds an added set from its variation's last set (its `loggedAt`; `orderIndex` = the session's highest + 1). HI9 added to `docs/features/history.md` (operator-approved wording); `docs/features/agent-layer.md` updated; the two doc comments above Coach's active-only guards in `Agent/ConfirmedAgentWrite.swift` reworded, no code line changed; no schema change, no new text (`docs/decisions.md` 2026-11-28). New tests: `FinishedWorkoutEditAddedSetTests` and `FinishedWorkoutEditWritePathTests` (unit); no existing test changed. No screen edits a finished workout yet — the edit mode comes in the later slices. Follow-ups (tw)–(ty). NEXT: slice 2 of the feature "history-edit-finished-workout".

Also done: **logger-strip-uitest-any-weekday, slice 1 — the totals strip's warm-up UI test passes on every day of the week** ✅ DONE (2026-11-29, 7e428c9). Test-only. `LoggerTotalsStripUITests.testStrip_warmupOnly_namesTheWarmup_andEndsAfterTheCount` failed on main every Sunday, Monday and Tuesday with nothing wrong in the app: its search for texts containing "0 working sets" ran over the whole app, so it also read Home's week line under the full-screen logger, which correctly reads "0 working sets · 0 workouts this week" when the `-uitestSeedLastTime` seed's last workout, 3 days before launch, lies in the previous calendar week. The test now counts "0 working sets" only inside the logger's main scroll view — the one scroll view that contains `loggerTotalsStripLine`, found through the new private helper `loggerTexts(containing:_:)`, which waits for the strip's line, asserts exactly one such scroll view and never falls back to the whole app; inside the logger the check is as strict as before. Its name, launch, moves, exact line "Bench Press · 1 warmup set" and picture `logger-17-strip-warmup-only-dark` are unchanged. A new UI test, `testStrip_warmupOnly_homesEmptyWeekLineUnderTheLogger_isNotCounted`, builds that state on any day on an empty store (`-uitestClean`, one Bench Press warm-up) and proves Home's week line under the logger is left out while a logger reading "0 working sets" would still be caught; it takes no picture. No test reads the clock or branches by weekday, and no search skips Home's wording. Only `LoggerTotalsStripUITests.swift` changed: no app code, seed, feature doc or picture; no lock changed, no schema change, no new text (`docs/decisions.md` 2026-11-29). New tests: 1 UI; none renamed or removed. Follow-up (tv). The feature "logger-strip-uitest-any-weekday" is built — its one slice is done — and waits for the operator's phone test; no phone check is recorded in `docs/device-signoff.md` (see `docs/decisions.md` 2026-11-29). NEXT: the operator's phone test of the feature "logger-strip-uitest-any-weekday".

Also done: **settings-backup-row-busy-value, slice 1 — the main Settings screen's Backup and Restore row keeps a value through a backup** ✅ DONE (2026-11-27, 4d47ae4). The main Settings screen's Backup and Restore row is no longer blank during a backup: it reads "Preparing…" while the backup is being built, whoever started it, the tap or the automatic schedule, and during the 3-second tick the fully uploaded copy's own date by the row's existing rule ("Today", "Yesterday" or "Mar 10"), never the moment of the tick, so the row does not change when the tick ends. Words only on this row: no spinner, tick, bar or percentage, never "Backed up"; the Back Up to iCloud row inside the Backup and Restore screen still reads "Preparing…" and "Backed up" with its spinner and tick. `ICloudBackupRow.State.backedUp` now carries the copy's date (`.backedUp(Date)`), set by `ICloudBackupRowModel.refresh()` from the reading that starts the tick; `.backedUp(date)` and `.lastBackedUp(date)` share one arm of `SettingsRowValues.backup`. Signed out of iCloud, iCloud unavailable and before the first reading (all `.hidden`) still show no value — kept for the operator's next feature, (tl). Operator-decided; `docs/features/settings-export.md` updated; no lock changed, no schema change, no new text beyond the approved; new picture `settings-25-main-backup-preparing-dark` (`docs/decisions.md` 2026-11-27). New tests: 3 unit (two in `SettingsRowValuesTests`, one in `ICloudBackupRowModelTests`), 1 UI (`SettingsMainScreenUITests`) and 1 screenshot test (`testMainBackupRowPreparingDark`); none renamed or removed. Follow-ups (tl)–(tn); (qt) closed — its phone check is good (2026-11-28). The feature "settings-backup-row-busy-value" is built — its one slice is done; its phone test passed on 2026-11-28 (item 1 good; 1 good, 0 later), and its one phone check is signed off in `docs/device-signoff.md`; it waits for the operator's merge. The feature "settings-backup-row-always-value" — its three slices are done (539a340, d9a8ddb, bc7bb70; `docs/decisions.md` 2026-11-28) — passed its phone test on 2026-11-28 (items 1, 2 and 3 good; 3 good, 0 later); its three phone checks are signed off in `docs/device-signoff.md`, and (tl) is closed. NEXT: the operator's merge of the feature "settings-backup-row-always-value".

Also done: **logger-strip-warmup-count, slice 1 — the logger's totals strip counts warm-ups and ends after the set count when there is no volume to show** ✅ DONE (2026-11-26, e7adaf4). The logger's totals strip now names warm-ups with the shared count words and ends after the set count when there is no volume to show: "Bench Press · 1 warmup set" with warm-ups only (no more "0 working sets · —"), "Bench Press · 1 set · 1 warmup · 1225 lbs" with both, "Bench Press · 3 working sets · 1225 lbs" with no warm-up (unchanged), and "Lat Pulldown · 1 working set" when nothing was weighed (no more " · —"); a real volume and a weighed zero read as before. The line comes from the new pure `Views/ActiveWorkoutTotalsLine.swift`; the excluded-volume note, the variation cards (their Volume "—") and every finished-workout surface are unchanged. LG10 amended in `docs/features/logger.md` (operator-approved; the original kept verbatim); `docs/features/load-model.md` updated; `ActiveWorkoutView.swift` went from 1,899 to 1,894 lines and its ceiling was lowered; no schema change, no other lock changed; new pictures `logger-17-strip-warmup-only-dark`, `logger-18-strip-working-and-warmup-dark` and `logger-19-strip-stack-no-volume-dark` (`docs/decisions.md` 2026-11-26). The volume keeps no thousands separator ("1500 lbs"): the approved example's "1,500 lbs" is read as an illustration of the volume slot. New tests: 17 unit (`LoggerTotalsStripLineTests`), 3 UI (`LoggerTotalsStripUITests`). Follow-ups (ti)–(tk) ((tk) closed); (fc) updated — only the variation card's "—" rule is left in the logger. The feature "logger-strip-warmup-count" is built — its one slice is done; its phone test passed on 2026-11-27 (item 1 good), and its one phone check is signed off in `docs/device-signoff.md`; it waits for the operator's merge. NEXT: the operator's merge of the feature "logger-strip-warmup-count".

Also done: **warmup-set-counts, slice 3 — Today's in-progress card counts and names warm-ups, and is current when the logger closes** ✅ DONE (2026-11-26, 4146735). Today's in-progress card now names every exercise of the workout, an exercise logged only as warm-ups included, in first-logged order — the same entries History shows (HI7) — and counts all its sets through `SetFormatting.setCountText`: "2 warmup sets", "2 sets · 1 warmup", "2 sets", "0 sets". It redraws on any saved set of that workout, so it is current when the logger closes, with no relaunch. The cause was Today's working-sets-only query feeding the card, not a missed refresh: the count stayed "2 sets" even after a relaunch. The in-progress and stale cards now read the active workout's sets through a live per-session query (the `TodayActiveSessionSets` wrapper, beside the pure `TodayActiveCard.entries(for:)` and `TodayActiveCard.countText(for:)`, in the new `Views/TodayActiveCard.swift`); the stale card's exercise line follows, and it still has no count. A finished workout's surfaces — the Last Workout card and its stat line, SessionRow, History, the weekly line — still count working sets only. An exercise missing from the catalog is no longer dropped from the cards; it shows as on the Last Workout card. The in-progress card's button carries the identifier `todayActiveCard` and its count as its accessibility value, so VoiceOver now reads the count after "Resume workout"; the Last Workout card's link carries `todayLastWorkoutCard`. `docs/features/history.md` updated; no lock changed, no schema change, no new text beyond the approved; new picture `home-09-active-warmup-count-dark` (`docs/decisions.md` 2026-11-26). One fix round, after gate 3: the plant design found that no test caught Today's working-sets query widened to all sets, which would make the Last Workout card read "5 sets" (P7), so the round added the identifier `todayLastWorkoutCard` and the UI test `testLastWorkoutCard_finishedWorkoutWithWarmups_reads3Sets`, which logs a real finished workout and reads the card and its History row; gate 4 passed. New tests: 12 unit, 2 UI. Four plants went RED, the P7 one exactly that widened query. Follow-ups (tb)–(th) ((tc) and (td) closed); (sr) extended to home-09; (bu) and (ka) closed; (jy) closed; (kb) extended. The feature "warmup-set-counts" is built — its three slices are done — and waits for the operator's phone test; its three phone checks are recorded in `docs/device-signoff.md`. NEXT: the operator's phone test of the feature "warmup-set-counts".

Also done: **warmup-set-counts, slice 2 — the finish sheet's exercise chips stand in first-logged order** ✅ DONE (2026-11-26, 3f78474). On the finish sheet the exercise chips now stand left to right in the order each exercise was first logged — by the lowest `orderIndex` among all its sets, warm-ups counted — instead of alphabetically by name, so the sheet reads in the order the workout happened, the same first-appearance order the session title uses (HI7). A tie, which one session's sets never make, falls back to the exercise id, so the order is stable. The chips' naming and counts are unchanged; the change is in `FinishWorkoutChips.chips(for:)`. `docs/features/logger.md` updated; no lock changed, no schema change, no new text; new picture `logger-16-finish-sheet-first-logged-order-dark` (`docs/decisions.md` 2026-11-26). The build renamed the slice-1 test `testChips_oneChipPerExercise_sortedByName_namedAsTheSessionTitle`, whose name is no longer true; the engine refused the gate on the rename twice — a fault in the engine, found by the Workshop: no renamed test can pass the gate in this version — so, by the operator's instruction, the rename was taken back: the test keeps its old name and body ((ta)), and no existing test is renamed or removed for the rest of this run. Gate 2 passed. New tests: 3 unit, 1 UI. Three plants went RED. Follow-ups (ss)–(ta); (sr) extended to logger-16; (cc) closed; (ka) narrowed to (bu). NEXT: slice 3 of the feature "warmup-set-counts".

Also done: **warmup-set-counts, slice 1 — the finish sheet's exercise chips count warm-ups** ✅ DONE (2026-11-26, 66e3a2c). On the finish sheet each exercise chip now counts its own exercise's working and warm-up sets: "3 sets", "1 warmup set", "2 warmup sets", "3 sets · 2 warmup" — so a warm-up-only exercise no longer reads "0 sets" (the "0 sets" half of (cc)). The words come from one new shared helper, `SetFormatting.setCountText(working:warmup:)`, beside `setCountLabel`, which is unchanged; the word is "warmup", the separator the middle dot. Only the finish sheet's chips changed: finished workouts, Today's cards and weekly line, History, SessionRow and Coach still count working sets only, and the chips still sort alphabetically. The chip list is now the pure `FinishWorkoutChips.chips(for:)` in the new `Views/FinishWorkoutChips.swift`, and the chips' texts carry the identifiers `finishChipName-<id>` / `finishChipCount-<id>` for the UI test. `docs/features/logger.md` updated; no lock changed, no schema change; new picture `logger-15-finish-sheet-warmup-chips-dark` (`docs/decisions.md` 2026-11-26). One fix round: the first capture of the new UI test failed, and the test's steps were hardened to match the passing logger suites, with no assertion loosened; the second capture and gate run 1 passed. New tests: 12 unit, 1 UI. Seven plants went RED. Follow-ups (sm)–(sr); (cc) narrowed to its sort half. NEXT: slice 2 of the feature "warmup-set-counts".

Also done: **logger: a deleted set's numbers, and failed saves, slice 2 — a failed save of a set is undone** ✅ DONE (2026-11-22, 5adc348). When saving a set fails — a log, an edit or a delete, from the logger or from Coach — FitLog now undoes that one change: a failed log takes the new set back out, so nothing is stored, no later save stores it, and one more tap on Log stores the set once ((lq)); a failed edit puts the set's values back, so its row shows what is stored; a failed delete keeps the set. Nothing else waiting to be saved is thrown away: a log and an edit undo by hand, and a delete first saves the other waiting changes, then rolls back only its own delete. In the logger a failed Update now keeps the edit card open with the typed numbers ((lr)), a failed delete of the set being edited keeps the edit open and does not refill ((sa)), and a failed Log keeps the typed numbers; the toasts are unchanged, and the rest still starts after a failed Log. The executor's save for the three set writes is injectable, and a simulator-only seam in the new `Views/ActiveWorkoutSetWrites.swift` fails one save for the UI tests; `ActiveWorkoutView.swift`'s ceiling went down from 1,902 to 1,899. `docs/features/logger.md` and `docs/features/agent-layer.md` updated; no lock changed, no schema change, no new text, no picture changed (`docs/decisions.md` 2026-11-22). Two fix-up rounds (2 of 2): the undo proven also after the context processed its pending changes; then, after gate run 1 failed (4 unit and 1 UI test), a failed delete's undo became a save of the other changes followed by a rollback of the delete alone. Gate PASS: 1,695 unit (10 new) / 137 UI (3 new). 17 plants went RED; 4 were superseded by round 3's change; 6 were added in triage. Two test-only choices flagged for the operator, not visible to the user. Follow-ups (se)–(sl). The feature's two slices are done; its three phone checks are added to `docs/device-signoff.md`. The operator's phone test of 2026-11-22 signed off all three (3 good, 0 later): a set of another variation deleted from the edit card mid-workout left the input boxes on the earlier numbers, not the deleted set's; the normal log, edit and delete worked with no set twice; and a set Coach logged from a confirmed card appeared exactly once, with its numbers — (ln), (lq), (lr) and (sa) are closed. NEXT: the next feature in the operator's sequence, Coach stalling on multi-step requests (see the second NEXT list).

Also done: **logger: a deleted set's numbers, and failed saves, slice 1 — deleting the set being edited refills the input card** ✅ DONE (2026-11-22, 98425fa). Deleting the set you are editing — from the edit card's Delete, after its confirmation, or from that set's row trash button — now ends the edit and, once the delete has saved, refills the input card exactly as Cancel does: the load and reps of the set the "Last time" block highlights, Working selected, RIR empty, read from the sets after the delete — never the deleted set's numbers, so an Incline 135 × 8 can no longer be logged as Flat by the next tap on Log ((ln); the operator approved the change from "never re-seed after a delete" on 2026-11-22). A delete with no edit open leaves the inputs as they were; a failed delete does not refill. To make room, `LoggerResumeSeed` moved unchanged into the new `Views/ActiveWorkoutResumeSeed.swift`, and `ActiveWorkoutView.swift`'s ceiling went down from 1,925 to 1,902. `docs/features/logger.md` updated; no lock changed, no schema change, no new text, no picture changed (`docs/decisions.md` 2026-11-22). Two fix-up rounds (2 of 2): the doc's stale Files line, and the UI test's code after the plant step stopped on a failure that was not the planted defect. Gate PASS: 1,685 unit / 134 UI (3 new). All four plants went RED. One choice flagged for the operator, not visible to the user: which code moved to make room (`LoggerResumeSeed`). Follow-ups (sa)–(sd). NEXT: slice 2 — a failed save of a set is undone.

Also done: **automatic iCloud backup, slice 3 — the schedule** ✅ DONE (2026-11-21, ac682b7). With Automatic Backup on, FitLog now backs up on its own: about 5 seconds after it is opened or comes back to the foreground — counted from the Face ID unlock, and dropped if FitLog leaves or locks meanwhile — and at once when the switch is turned on, whenever a backup is due. Due: no copy in iCloud; a copy made the chosen number of calendar days ago or more (a copy still waiting for internet counts as done, by its date); or, after a remembered failure, once a calendar day; never when iCloud gives no usable answer. It starts none while signed out, during a workout, while a backup runs, while FitLog holds no workout at all (the empty-FitLog guard, read fresh just before the start; a tap on Back Up to iCloud stays unguarded), or while a Restore from iCloud is being confirmed, downloading or running — this last condition is not in the feature file's decision 2 and is flagged for the operator ((rv)). No alert, no toast, no new text; the row shows the backup as for a tap. The decision is one pure function (`AutoBackupSchedule`), the trigger hangs on the root scene-phase observer (`AutoBackupTrigger`), the store reads are read-only (`AutoBackupStore`), and the day of the last automatic attempt is now written. `docs/security.md`'s Model line and iCloud backup paragraph and the settings-export rule on who may start a backup are amended as approved; no lock changed, no schema change, no picture changed (`docs/decisions.md` 2026-11-21). Two fix-up rounds (2 of 2): a restore now holds the schedule back, counted per restore and from the confirmation alert on, and the switch's UI test no longer depends on the simulator's speed. Gate PASS: 1,685 unit (14 new) / 131 UI (2 new). All 26 plants went RED (4 added in triage). Three behaviours flagged for the operator: the restore hold; a backup already running when Restore from iCloud is tapped is not stopped; and, by decision 12, the one iCloud copy can be replaced by any store with at least one workout. Follow-ups (ro)–(rv); (rn) extended. The feature's three slices are done; its four phone checks are added to `docs/device-signoff.md`. The operator's phone test of 2026-11-21 answered all four "later" (0 good, 4 later): "This feature will take 3 days to test. I'll update in case any issue. We will sort that later. But let's merge and continue with adding the other features." — they stay open, follow-ups (rw)–(rz). NEXT: the next feature in the operator's sequence, Coach stalling on multi-step requests (see the second NEXT list).

Also done: **automatic iCloud backup, slice 2 — the Automatic Backup switch, the Frequency row and the footnote's sentence** ✅ DONE (2026-11-21, a8cda96). The Backup and Restore screen's Back Up group now reads Back Up to iCloud, an "Automatic Backup" switch (off by default), and — only while it is on — a "Frequency" menu row ("Daily", "Every 7 days", "Every 14 days", "Every 30 days"; default "Every 30 days"), then Export a Backup File and Include voice recordings. The choice is kept through off and on and across relaunches. While the switch is on, the Back Up footnote ends with "FitLog backs up when you open it, once your last backup is older than this — never during a workout." Signed out of iCloud, the switch and the row are dimmed and not tappable, and the saved setting is kept. The switch, the frequency and the day of the last automatic attempt are three new device preferences (`AutoBackupSettings`): not in a backup, not changed by a restore or an import, reset on each UI-test launch. Nothing starts a backup from them until slice 3. No lock changed, no schema change; pictures settings-03, -08 and -11 to -16 retaken, settings-22 to -24 new (`docs/decisions.md` 2026-11-21). No fix-up round. Gate PASS: 1,671 unit (4 new) / 129 UI (6 new). All ten plants went RED. Two test-only choices flagged for the operator (how the signed-out switch is tapped; which element the Frequency "not enabled" check reads). Follow-ups (rj)–(rn). NEXT: slice 3 — the schedule.

Also done: **automatic iCloud backup, slice 1 — one backup model for the whole app** ✅ DONE (2026-11-21, a57140d). The Back Up to iCloud row's model is now built once for the app (`ICloudBackupRowModel.shared`) instead of with each Settings sheet: close Settings during a backup and open it again, and the row still shows "Preparing…" with Back Up to iCloud disabled; a start while a backup is being built or written does nothing, so two backups can no longer overlap ((qq) closed). The model reads the "Include voice recordings" setting itself when a backup starts (`backUp(context:)`, with the new seams `settings` and `write`), and gains `backUpAutomatically(context:)` — the same backup with no alert and no toast — which nothing calls until slice 3. No lock changed, no schema change, no new text, no picture changed (`docs/decisions.md` 2026-11-21). No fix-up round. Gate PASS: 1,667 unit (3 new) / 123 UI (1 new). All four plants went RED. Follow-ups (rd)–(ri); (qo) and (qx) extended with new sites; (qu) updated. NEXT: slice 2 — the Automatic Backup switch, the Frequency row and the footnote's sentence.

Also done: **iCloud backup you can watch finish, slice 4 (fix round 1) — offline or network errors are not failures, and an upload failure clears once the copy is uploaded** ✅ DONE (2026-11-21, 47820b3). Built from the operator's fix-now request after his phone test. Offline, Back Up to iCloud now shows "Waiting to upload" and remembers nothing: seven offline or network errors count as no internet, alone or wrapped inside another error at any depth (not connected, connection lost and timed out; iCloud server not available; the file-provider server unreachable; two CloudKit network errors). The quota error is checked first and stays "iCloud is full …". A remembered iCloud-full or upload failure now clears by itself once iOS reports the copy fully uploaded, and the row shows the date (after the tick for the model's own backup); on the main screen the "!" gives way to the date the same way. "Couldn't back up — please try again." still stays until the next backup. The change is in `ICloudBackup.uploadFailure(from:)` and `ICloudBackupRowModel.refresh()`. No lock changed, no schema change, no new text, no picture changed (`docs/decisions.md` 2026-11-21). No fix-up round. Gate PASS: 1,664 unit (3 new) / 122 UI. All five plants went RED. Which errors count as no internet is flagged for the operator: any other network error still shows the orange upload line until the copy uploads ((ql), updated). Follow-ups (qz)–(rc); (ql) rewritten with new sites. All five phone checks were signed off on the operator's phone on 2026-11-21, on this fixed build (5 good, 0 later) — Airplane Mode showed "Waiting to upload", not the orange error; (gt) closed.

Also done: **iCloud backup you can watch finish, slice 3 — the main screen's Backup and Restore row value** ✅ DONE (2026-11-21, f308d9e). The main Settings screen's Backup and Restore row now shows the backup's state on the right: "Today", "Yesterday" or a short date such as "Nov 19" for the last fully uploaded backup (the iCloud copy's own date; the app stores none); "Uploading…" (never a percentage); "Waiting to upload"; "Not backed up yet"; or an orange "!", read by VoiceOver as "Last backup failed", after a failed backup, until the next backup starts. Signed out of iCloud, while a backup is being built and during the 3-second tick, it shows no value, only the chevron (the last two are a choice flagged for the operator, (qt)). The value comes from `SettingsRowValues.backup`, drawn by the new `SettingsBackupRowLabel`; the Settings sheet follows the iCloud copy with `follow()` while it is open, without the percent query, and the Backup and Restore screen's `watch()` is `follow()` with it. No lock changed and there is no schema change. Five new pictures (settings-17 to settings-21) (`docs/decisions.md` 2026-11-21). No fix-up round. Gate PASS: 1,661 unit (3 new) / 122 UI (6 new). All eight plants went RED. Follow-ups (qt)–(qy); (qs) closed. The feature's three slices are done; its five phone checks are added to `docs/device-signoff.md`. The operator's first phone test asked for fix round 1 (slice 4, 47820b3); on the fixed build all five phone checks were signed off on the operator's phone on 2026-11-21 (5 good, 0 later).

Also done: **iCloud backup you can watch finish, slice 2 — the Back Up to iCloud row's states on the Backup and Restore screen** ✅ DONE (2026-11-21, 9b161de). The Back Up to iCloud row now shows the backup's progress under its name: "Preparing…" with a spinner while the backup is built; "Uploading…" (or "Uploading… {percent}%" when iOS gives a percentage) with a thin progress bar; a green tick and "Backed up" for about 3 seconds; then "Last backed up: Today at {time}" (or Yesterday, or a date). It also shows "Waiting to upload" (no internet included) and "Not backed up yet". The date is the iCloud copy's own, shown only once iOS reports the copy fully uploaded; the app stores no backup date. A failure shows in orange in the row and stays until the next backup starts, also after closing the screen and after a relaunch: iCloud full, any other upload error, or "Couldn't back up — please try again.". The "Backed Up to iCloud" alert and the toast "Couldn't back up to iCloud — please try again" are gone, and "iCloud Backup Failed" stays for not signed in and unavailable. Signed out of iCloud, the screen is as the Settings redesign left it. New code: an upload-status seam in `ICloudBackup.swift`, the percent query, the row's states and texts (`ICloudBackupRow`), its model (`ICloudBackupRowModel`) and view (`SettingsICloudBackUpRow`), and a debug-only fake status for the UI tests and pictures. No lock changed and there is no schema change. Six new pictures (settings-11 to settings-16); two taken again (settings-03, settings-08) (`docs/decisions.md` 2026-11-21). No fix-up round. Gate PASS: 1,658 unit (11 new) / 116 UI (7 new). Seventeen of eighteen plants went RED; the plant for the signed-out status line did not ((qr)). Follow-ups (qk)–(qs); (qh) updated. NEXT: slice 3, the main screen's Backup and Restore row value.

Also done: **iCloud backup you can watch finish, slice 1 — the main screen's Apple Health row drawn like the other rows** ✅ DONE (2026-11-21, 8991475). When the Apple Health row is a button (Not Connected opens the Health primer; Off opens the iOS Settings app), it now reads "Apple Health" in the primary colour, its value in the secondary colour, with the system-style chevron, not in the app's orange accent. What a tap opens is unchanged, and so are the Connected, Unavailable and Reading… states. The change is `healthButtonLabel(_:)` in `SettingsView.swift`, which now uses explicit colours. No lock changed and there is no schema change. Two pictures were taken again (settings-01, settings-02) (`docs/decisions.md` 2026-11-21). No fix-up round. Gate PASS: 1,647 unit / 109 UI (1 new). Both plants went RED. No new follow-up; (gt) is marked moot. NEXT: slice 2, the Back Up to iCloud row's states.

Also done: **Settings redesign, slice 3 — the Backup and Restore screen, the undo alert's new words and the bar weight's reload across screens** ✅ DONE (2026-11-20, 6cc53d2). Settings → Backup and Restore is one grouped list in the iPhone Settings style — Back Up (Back Up to iCloud, Export a Backup File, the Include voice recordings switch), Restore (Restore from iCloud, Restore from a File, Undo Last Restore with the safety copy's date and time, or "None yet" and not tappable) and Add Workouts (Add from a Backup File) — each with a grey footnote; signed out of iCloud, the two iCloud rows are dimmed and the Back Up footnote starts "Sign into iCloud to back up or restore." The undo alert is now "Undo Last Restore?" with Cancel and Undo. Every action works as before: the workout-in-progress check first, the same alerts — the result alerts still show after leaving the screen mid-run — and, after a successful restore or import, the main screen's Bar Weight field reloads, through the new `SettingsBackupActions`. The screen is the new `SettingsBackupView`; SE4 amended in wording (operator-approved, previous wordings kept); no schema change; `SettingsView.swift` is down to 306 lines; two pictures taken again (settings-03, settings-08) (`docs/decisions.md` 2026-11-20). One fix-up round. Gate PASS — 1,647 unit (6 new) / 108 UI (2 new); all eleven plants went RED. Follow-ups (qg)–(qi); (pm) and (qe) have new sites. The feature's three slices are done; four of its five phone checks signed off on the operator's phone on 2026-11-20 (4 good, 1 later); the Backup and Restore wording check stays open, follow-up (qj).

Also done: **Settings redesign, slice 2 — the Coach screen** ✅ DONE (2026-11-20, 1e3d3a5). Settings → Coach is one grouped list in the iPhone Settings style — Usage (the month's estimate, its bar, the detail line and the "Monthly limit" stepper, unchanged), Memory ("What Coach Remembers" with its count on the right: "None", "1 fact", "{n} facts"), Conversation (Clear Conversation in red, its confirmation dialog unchanged) and Data (Delete All Coach Data in red, its alert unchanged) — each with its explanation as a grey footnote. The screen is the new `SettingsCoachView`; the count is `SettingsRowValues.memoryFacts`; no lock changed, no schema change; `SettingsView.swift` is down to 866 lines, so its ceiling line was removed; five pictures taken again (settings-07, coach-data-01 and -02, coach-memory-01 and -05) (`docs/decisions.md` 2026-11-20). No fix-up round. Gate PASS — 1,641 unit (1 new) / 106 UI (1 new); all five plants went RED. Follow-ups (qc)–(qf). NEXT: slice 3 — the Backup and Restore screen.

Also done: **Settings redesign, slice 1 — the main screen in grouped rows, with the Body Weight screen and Developer Tools** ✅ DONE (2026-11-19, 84efffa). Settings is one grouped list in the iPhone Settings style — General (Units, Appearance, Bar Weight), Workouts (Routines, Custom Exercises, Body Weight), Coach, Health and Privacy (Apple Health, App Lock), Data (Backup and Restore) and, in debug builds only, Developer (Developer Tools) — each row with its value on the right ("None", "176.5 lbs", "$0.19 of $10", "Connected"…), short grey footnotes, and the version line "FitLog {version} ({build})" at the bottom. Units and Appearance are inline menus; Bar Weight keeps every rule of feature 1. Body Weight and Developer Tools are their own screens; Coach and Backup and Restore open today's cards, moved unchanged (slices 2 and 3 redesign them). The row values are pure functions in the new `SettingsRowValues`; RT8 and HK8 amended in wording (operator-approved, previous wordings kept); no schema change; `SettingsView.swift`'s ceiling lowered 1345 → 1066; sixteen pictures taken again, two of them new (settings-09, settings-10) (`docs/decisions.md` 2026-11-19). Three fix-up rounds (the third allowed by the operator), all in the UI tests' helpers. Gate run 1 FAIL (2 UI tests); gate run 2 PASS — 1,640 unit (6 new) / 105 UI (6 new); all twelve plants went RED. Follow-ups (pm)–(qb). NEXT: slice 2 — the Coach screen.

Also done: **Settings — safe confirmations and honest weight fields, slice 3 — the Body Weight field accepts a comma and follows a unit change ((kt))** ✅ DONE (2026-11-19, c750d60). Log is enabled for a typed usable number ("." or ",", above 0): "80,5" in kg logs 80.5 kg. A unit change converts a typed number to kilograms once and keeps it: "180" typed in lbs reads "81.8" in kg and "180" back in lbs, and Log stores 180 lbs, never 180 kg; an unusable entry is left as typed; after Log the field clears, as before. The logic is the new `BodyWeightField` (no view, its defaults passed in); no lock changed, no schema change; `SettingsView.swift`'s ceiling lowered 1351 → 1345 (`docs/decisions.md` 2026-11-19). No fix-up round. Gate PASS — 1,634 unit (6 new) / 99 UI (1 new); all three plants went RED. (kt) is closed. The feature's three slices are done; all four phone checks signed off on the operator's phone on 2026-11-19 (4 good, 0 later). Follow-ups (pj)–(pl); (cs) has a new site.

Also done: **Settings — safe confirmations and honest weight fields, slice 2 — the Bar Weight field shows the saved bar, saves only a typed number, on any close, and reloads after a restore or import ((kp), (kq), (kr), (ks), (cb), (dj), (ku))** ✅ DONE (2026-11-19, 32bf535). From the moment Settings opens the field shows the saved bar in the current unit; only a typed usable number ("." or ",", above 0) is saved, once, by Done or by swiping Settings down; a unit change re-shows the bar from kilograms, never from the text, so 35 lbs → "16" kg → "35" lbs again; after a successful restore or import the field reloads and drops any unsaved typing; the empty field hints "45" in lbs, "20" in kg. The logic is the new `BarWeightField` (no view, its defaults passed in); no lock changed, no schema change; `SettingsView.swift`'s ceiling lowered 1359 → 1351 (`docs/decisions.md` 2026-11-19). No fix-up round. Gate PASS — 1,628 unit (10 new) / 98 UI (2 new, 1 reworked and renamed); all ten plants went RED. (kp), (kq), (kr), (ks), (cb), (dj) and (ku) are closed; their phone checks are added at the feature's last slice. Follow-ups (ph)–(pi). NEXT: slice 3 — the Body Weight field.

Also done: **Settings — safe confirmations and honest weight fields, slice 1 — the four data confirmations become alerts with Cancel and a named action ((bp))** ✅ DONE (2026-11-19, 185d28c). "Restore from a File?", "Restore from iCloud Backup?", "Restore from Last Backup?" and "Delete all Coach data?" are centred alerts with exactly two buttons — Cancel and a red Restore (was "Continue") or Delete; Cancel does nothing. SE4 amended in wording only (operator-approved, original kept); `SettingsView.swift`'s ceiling lowered 1368 → 1359; new picture settings-08, coach-data-02 retaken (`docs/decisions.md` 2026-11-19). No fix-up round. Gate PASS — 1,618 unit / 96 UI (3 new); all seven plants went RED. (bp) is closed; its phone check is added at the feature's last slice. NEXT: slice 2 — the Bar Weight field.

Also done: **The Runner's version-2 pilot, slice 1 — the Readiness detail screen's Refresh button shows a spinner while a refresh runs ((nl))** ✅ DONE (2026-11-18, dff57f5). While any readiness refresh runs — the screen's own, or one Today or Settings started, queued re-run included — a small spinner, read by VoiceOver as "Refreshing", takes the arrow's place, and the arrow comes back when it ends. The running state comes from the one-at-a-time guard (`RefreshGate`), observable through the Health manager. No lock changed, no schema change; new picture readiness-18 (`docs/decisions.md` 2026-11-18). No fix-up round. Gate PASS — 1,618 unit (2 new) / 93 UI (2 new); all six plants went RED. (nl) is closed. Both phone checks signed off on the operator's phone on 2026-11-18 (2 good, 0 later). NEXT: unchanged — Phase 5.4 slice 4, redesigned.

Also done: **R4 part 5, slice B — a floor for the screenshots ui-reviewer must open** ✅ DONE (2026-11-16, c61d000). Every screenshot new or changed against HEAD must be opened; the script takes the list from git and refuses a report that skips one. A normal gate never requires all screenshots. No app code changed.

Also done: **R4 part 5, slice A — the ui-reviewer's report is checked by script** ✅ DONE (2026-11-16, e665f4b). The reviewer writes its report with a fixed result block to a file; `scripts/check-ui-review.sh` computes the verdict from it; /gate uses that verdict and prints the checked report. New mark: UNCLEAR. (k) closed. No app code changed.

Also done: **(lw) settled — "finished" means the status alone for the RIR trend and the note list** ✅ DONE (2026-11-15, d329c2b). AN20 and AN26 amended (operator-approved, originals kept); the ui-reviewer checklist's RIR-trend and note-list bullets say the same. No app code changed.

Also done: **The Runner's pilot 2, slice 2 — the alternation helper's scan is tested to pass more than one workout that matches no routine ((of))** ✅ DONE (2026-11-15, 2905f58). One new unit test, `testDue_scanPassesMoreThanOneWorkoutThatMatchesNoRoutine_andStillUsesTheOlderMatches`: three newer finished workouts that match no routine sit ahead of two candidates, and the scan still uses the older workouts' matches, so a scan limited to as many workouts as there are candidates turns RED. Test-only — no app code changed, RT15 unchanged, no schema change, no phone checks (`docs/decisions.md` 2026-11-15). No fix-up round. Gate run 1 FAILED on one ui-reviewer finding, (lw), with every test passing. The operator answered that AN20 and AN26 stand as written (status alone). Gate run 2, on the unchanged tree: PASS — 1,616 unit (1 new) / 91 UI. Both plants went RED. (of) is closed; (oe) and (ok) are closed as notes about the Runner's own tooling, which the workflow now covers. Pilot 2's two slices are done. NEXT: unchanged — Phase 5.4 slice 4, redesigned.

Also done: **The Runner's pilot 2, slice 1 — a routine with no weekdays is tested to take part in the alternation helper's match ((oa))** ✅ DONE (2026-11-15, 7ca9af6). One new unit test, `testDue_routineWithNoWeekdays_takesPartInTheMatch`: a workout whose best match is a routine with NO weekdays (`weekdayMask` nil — every routine from before v14, and every new one) is no last-done for any of today's routines, even when it also scores at least 0.5 against one of them. Test-only — no app code changed, RT15 unchanged, no schema change, no phone checks (`docs/decisions.md` 2026-11-15). No fix-up round. Gate PASS — 1,615 unit (1 new) / 91 UI; the plant went RED. (oa) is closed. NEXT: pilot 2's slice 2 — (of), the scan passes more than one unmatched workout.

Also done: **The Runner's pilot, slice 2 — the alternation helper's scan is tested against workouts that match no routine, or a routine not on today ((nq))** ✅ DONE (2026-11-15, 2922783). Two new unit tests, `testDue_scanSkipsAWorkoutThatMatchesNoRoutine_andStillUsesAnOlderMatch` and `testDue_scanSkipsAWorkoutOfARoutineNotOnToday_andStillUsesAnOlderMatch`: a newer finished workout that matches no routine, or that counts as a routine not assigned today, is skipped, and an older workout's match still decides which routine is due. Test-only — no app code changed, RT15 unchanged, no schema change, no phone checks (`docs/decisions.md` 2026-11-15). One fix-up round, for the review's F1 (scored 9). Gate PASS on tested tree ef4c988bdb03 — 1,614 unit (2 new) / 91 UI; both plants went RED. (nq) is closed, and the pilot's two slices are done; (nr) stays open. NEXT: unchanged — Phase 5.4 slice 4, redesigned.

Also done: **The Runner's pilot, slice 1 — the alternation helper's match is tested against every routine ((np))** ✅ DONE (2026-11-15, 1ea105b). One new unit test, `testDue_matchScoredAgainstEveryRoutine_notOnlyTodays`: a workout that best matches a routine NOT assigned today is no last-done for any of today's routines, even when it also scores at least 0.5 against one of them. Test-only — no app code changed, RT15 unchanged, no schema change, no phone checks (`docs/decisions.md` 2026-11-15). Gate PASS on tested tree d346c647d59f — 1,612 unit (1 new) / 91 UI; the plant went RED. (np) is closed. NEXT: the pilot's slice 2 — (nq), the scan skips a workout that matches nothing, or a routine not on today.

Also done: **The alternation helper — which of today's routines is due** ✅ DONE (2026-11-09, 0455571). When two routines share a weekday, Today offers only the due one — the one done least recently, worked out from what was logged, since sessions don't record their routine — and the + menu marks it 'Due today', nearest the + button. New lock RT15 (`docs/decisions.md` 2026-11-09). No schema change. NEXT: Phase 5.4 slice 4, redesigned — 'ready to push' for today's planned exercise, from double progression.

Also done: **Phase 5.4 slice 2 — the night-time resting heart rate (F3)** ✅ DONE (2026-11-09, 9ed58a3). Resting heart rate is now measured from your heart rate while asleep — the calmest 30 minutes — so the morning card has it on most days, where Apple's daily value is rarely in by the morning. Heart rate is read only inside each night's sleep; existing users are asked for the new heart-rate permission once, from a line on the card; the card and the detail screen show when the data was read, with pull-to-refresh on Today and a Refresh button on the detail screen. HK14, HK7, HK15 and HK16 amended; rule version 4 (`docs/decisions.md` 2026-11-09). No schema change. NEXT: the operator installs it, and the rubric's two-week phone check starts.

Also done: **Phase 5.4 — the readiness rubric** ✅ DONE (2026-11-08, 3478873). After phone checks, the card now judges resting heart rate in whole-bpm tiers (+5 Take it easier, +10 Rest today, +3–4 a note) and HRV in whole-percent tiers (20% or more below, or a 7-night average 10% or more below, counts), counts sleep only at 90 minutes or more under usual, and says when resting heart rate has been rising over the last 5 days. Replayed on past days first: fewer yellow days, and every day that should flag still does. HK15 amended; rule version 3 (`docs/decisions.md` 2026-11-08). No schema change. Also: **the new Mac's step (d)** ✅ DONE (2026-11-08) — the project's files cleared from the old Mac.

Also done: **File-size limits enforced — gate step 4g** ✅ DONE (2026-11-07, ad3b640). Every Swift file is measured in all lines: app files have a soft limit of 500 (information only) and a hard limit of 1,000; test files a hard limit of 2,000. The 8 app files over 1,000 are listed in `scripts/file-size-ceilings.txt` at their exact sizes and may only shrink; the gate fails any ceiling above HEAD's — raising one is the operator's decision alone. CLAUDE.md gains a LOCKED Code style bullet (`docs/decisions.md` 2026-11-07). No app code changed. Also: **the first phone install from the new Mac** ✅ DONE (2026-11-07) — after a fresh backup, kept in the operator's private folder, FitLog was installed from Xcode 27.2, and the operator checked every feature on the phone.

Also done: **The logger's inputs follow the "Last time" highlight** ✅ DONE (2026-11-05, 798ce79). The next working set
pre-fills last time's matching set — the (N+1)th working set of the last finished session of the variation, N counted
from the store — and past its count, or with no last time, the last performed working set, as before. It re-seeds after
a saved working-set log and when an edit ends; never after a failed save, a warm-up log, a delete or the warm-up
toggle; RIR is never seeded. CLAUDE.md rule #5 amended (`docs/decisions.md` 2026-11-05). No schema change.

Also done: **Phase 5.4 — bundle B6, the Readiness method tuned on the operator's real history** ✅ DONE (2026-11-05,
d06811b). Resting heart rate's spread floor is 2 bpm — whole-bpm readings had a ~1.48 bpm spread after steady days, so
+2 bpm flagged — and signs of strain count resting heart rate only with a 7-night shift of at least +2 bpm, and wrist
temperature at least +0.2 °C. Replayed over past days: fewer strain days and fewer Rest today, and every day that should flag still does. HRV unchanged. The daily record's rule version is 2. HK16 amended
(`docs/decisions.md` 2026-11-05). No schema change.

Also done: **Three slices from one gate** ✅ DONE (2026-11-04, 10974b6), committed together — the pre-commit hook blocks a
second gated commit from one gate ((lg)).
- **Progress charts each exercise's most-trained variation (PR1).** Each overview row charts the variation with the
  most finished working sets in the range — a tie goes to the default, then to the most recent; none → the default,
  "No data in range" — and the detail opens on it. New `docs/features/progress.md` with lock PR1.
- **The bar-weight field follows a unit flip ((dl)).** Flipping the unit re-expresses the field's number, so Done no
  longer saves "45" lbs as 45 kg; stored values are not repaired — the operator checks theirs once.
- **The logger's "Last time" block replaces the target line.** "Last time · <weekday> · <month day>" and every working
  set of the last finished session of this variation, the next set to beat highlighted; "First time with this
  variation" otherwise. Also the same-day tie-break (the later session counts), the sheet's recap header in " · "
  (closing (ir)), and the smart default surviving opening. `docs/decisions.md` 2026-11-04. No schema change.

Also done: **Variation titles — each exercise's shared variation parts in session titles** ✅ DONE (2026-11-02,
e63467a). Every session title names each exercise followed by the variation parts all its sets in that session share,
in catalog order, read from the `variationKey` — "Pull-up, Bench Press · Dumbbell" and "Pull-up, Bench Press ·
Barbell" now differ; nothing shared → the bare name. One shared function feeds the History list, the detail header,
Today's Last Workout, active and stale cards, and the finish sheet's chips; one-line titles never cut off "· +N more"
— only the names shorten. HI7 amended (`docs/decisions.md` 2026-11-02). No schema change.

Also done: **Routines linked to weekdays (schema v14)** ✅ DONE (2026-11-01, 5f77be9). A routine may name the weekdays
it's usually done on — one optional weekday mask, nil for none, never 0 — set in a "Days" section on the routine's
screen and shown on its list row. Today offers each routine assigned to the calendar day just below the Readiness card
("Today · <name>", the exercise count, "Start" → the unchanged `startFromRoutine`), hidden during a workout, once one
finished today, and for an empty routine. In the backup (format "4.0"); Coach reads the days as full day names, with no
Coach write. CLAUDE.md rule #6 amended; new lock RT14 (`docs/decisions.md` 2026-11-01).

Also done: **Phase 5.4 — the daily readiness history (schema v13)** ✅ DONE (2026-11-01, 75b4c48). One `ReadinessDay`
per sleep day holds what the Readiness card showed — outcome, verdict, flagged and strain signals with the figures
behind each reason, as stable codes in internal units — never Health's individual samples. Written only by Today after
its refresh, until 6 PM on the waking day; a "Last 7 days" strip on the detail screen. Out of FitLog's backup file, its
iCloud backup and the safety copy; it stays in the iPhone's own device backup — a release-review risk under Apple
5.1.3(ii), accepted by the operator ((jd)). HK3 and SE5 amended; primer and Health usage string reworded
(`docs/decisions.md` 2026-11-01).

Also done: **Phase 5.4, slice 3b — signs of strain over several nights** ✅ DONE (2026-10-29, 313f935). Resting heart
rate, HRV, respiratory rate and wrist temperature are each judged on the mean of their last 7 sleep days (at least 4
nights with readings) against their usual; two or more off in their worse direction show "Signs of strain over the last
few nights" on the card, the per-signal figures on the detail screen, and raise the colour to at least Take it easier —
never lowering it, never from training load. New lock HK16; HK15 amended; wording operator-approved
(`docs/decisions.md` 2026-10-29). Nothing is stored.

Also done: **(hy), the green reason reads truthfully on a slightly-short night** ✅ DONE (2026-10-29, 2b795bc). The
green reason is now "Sleep, HRV and resting heart rate in your normal range or better", and "How readiness works"
paragraph 3 begins "Ready to train: all three are in your normal range or better." — so the card and its explanation
agree. Wording operator-approved; no logic changed (`docs/decisions.md` 2026-10-29).

Also done: **Phase 5.4, slice 3a — temperature in the user's own unit, and the sleep floor as a note** ✅ DONE
(2026-10-29, bcf2347). Wrist temperature is converted once, for display only, to the unit the iPhone's Temperature
setting picks — the engine stays in °C, and CLAUDE.md rule #4 now covers temperatures. Sleep flags only when it is
beyond its usual range in the worse direction, like every other signal; a short night that doesn't flag shows "Sleep
under 6 hours" as a note that never changes the colour. HK15's sleep clause, "How readiness works" paragraph 3 and
CLAUDE.md rule #4 amended, operator-approved (`docs/decisions.md` 2026-10-29).

Also done: **Phase 5.4, slice 2b — the Readiness card: colour, verdict, reasons, suggestion and "How readiness
works"** ✅ DONE (2026-10-28, dd6bc43). Today's card and the detail screen show a verdict — Ready to train, Take it
easier or Rest today — each with an icon and label, its reasons and a suggestion; plus learning, waiting and "Not
enough data from last night" states, and a training-context line stated as fact. The "How readiness works" ⓘ is on the
detail screen only and opens at full height. A verdict needs at least two core signals measured last night; training
load never changes the colour. The hand-captured readiness-01 and home-06 are replaced by test-made shots, closing (hd)
for the working tree. HK1 amended and new lock HK15, operator-approved
(`docs/decisions.md` 2026-10-28).

Also done: **Phase 5.4, slice 2a — true night-time values, foreground refresh, waiting, and arrows that follow the
engine** ✅ DONE (2026-10-27, 36b77cf). HRV, respiratory rate and blood oxygen come from raw samples — a night's value is
the mean of the samples taken while asleep, inside the sleep day's asleep union, and a night with no sleep tracked has no
reading; resting heart rate uses Apple's waking-day value only; wrist temperature is dated by sleep day; "last night" is
always the current sleep day — the 36-hour lookback is gone. A waiting rule (logic only, `ReadinessLogic.isWaiting`);
Today refreshes on returning to the foreground through `RefreshGate`, which queues a call arriving mid-run and re-runs
it with a fresh clock ((bz)); arrows follow the engine's polarity, tinted only beyond the 1.0 band; a night signal with
readings but no sleep reads "Needs sleep tracking on Apple Watch and Sleep on in Settings"; the readiness fixture builds
its figures through the logic ((hj)). New lock HK14 and HK7 amended, operator-approved (`docs/decisions.md` 2026-10-27).

Also done: **Phase 5.4, slice 1 — the Readiness engine: per-signal deviations, and training load** ✅ DONE
(2026-10-25, 2dc10dc). Each of the nine Health signals gets a robust spread around its 60-day median — the MAD × 1.4826
over the same window and 14-day floor, HRV on the log scale — with a polarity, a spread floor at its resolution, and a
deviation measured only when a baseline exists (`HealthKitManager.deviations`, in memory; no view reads it yet).
Training load, from FitLog's own data (`Utilities/TrainingLoad.swift`, `WorkoutRepository.loadSetRows`): the rolling
7-day working-set count against the uncoupled average of the four weeks before it, a plain ratio with no thresholds;
kg volume secondary, each side carrying its stack/band count, the kg ratio blank when a set couldn't be weighed;
effort from RIR, a missing RIR never 0. Nothing on screen changed. HK6 amended in place and a new metrics.md lock,
"Training load", operator-approved (`docs/decisions.md` 2026-10-25).

Also done: **(du), a pre-restore safety copy is trusted only once the restore's save has succeeded** ✅ DONE
(2026-10-24, 42fbaa2; DATA SAFETY — the last data-safety slice before features). Trust comes from the folder NAME alone: the
copy is written `incomplete-…`, renamed to `pending-pre-restore-<UUID>` (trusted by no reader) once complete, and given
its trusted `pre-restore-<seconds>` name only after the save succeeds — a crash during a restore leaves no trusted copy
of today's data. A failed restore deletes its pending copy, or names it in an atomic discard marker that only allows a
later deletion; the clean-up never deletes an unmarked pending copy; the old untrusted list is still honoured, never
written. Trusted names are monotonic and the Undo's pruning never deletes the copy it just wrote. SE7 amended in place,
operator-approved (`docs/decisions.md` 2026-10-24).

Also done: **(ga), no unit test touches the app's real data** ✅ DONE (2026-10-24, 6f36532; TEST ISOLATION). Unit tests
run inside the app, so its real settings and `Application Support/` are the user's on a phone. `BackupService` takes its
settings defaults and a `SnapshotLocation` — ONE value pairing the safety-copy folder with its untrusted list (`.real`
in production; a precondition refuses any other pairing with the real folder or the real list); `AppLock`,
`WriteCommandExecutor`, `CoachModel` and `ICloudBackup` take test seams, all defaulting to the real ones, so app
behaviour is unchanged. `FitLogTests/TestIsolation.swift` gives each test its own settings and folders, and a read-only
tripwire armed in 18 test classes fails a test that changes the real settings, recordings, safety copies or
store-recovery set-asides. Finished SMALL by operator decision, with THE REVIEW BRAKE adopted in CLAUDE.md
(`docs/decisions.md` 2026-10-24).

Also done: **(dn), the recovery guard is proven to find the real store file, and a wrong location fails safe** ✅ DONE
(2026-10-24, 3f8e46b; DATA SAFETY). The store's configuration is one shared static (`FitLogApp.storeConfiguration`),
opened through `FitLogApp.openStore` — open the container, and set the store aside if it fails — at the location every
recovery lookup uses. A proof test saves a probe through the real launch container and reads it back through a
separate, read-only container at exactly the looked-up file (simulator only). If the store path holds no regular file
when a check runs, the answer is unsure / can't tell, never clear. VN6 amended in place, operator-approved
(`docs/decisions.md` 2026-10-24).

Also done: **(dm), a store recovery records and copies the recordings it set aside** ✅ DONE (2026-10-19, 74caf5f; DATA
SAFETY). Before the store files are renamed, a recovery writes a strict, versioned list of every `VoiceNotes/` name
(atomically, flushed, or not at all) and clones every recording into `<store>.corrupt-<ts>.VoiceNotes/`. The orphan
sweep never deletes a listed name and deletes nothing while a set-aside store lacks a usable list; a restore keeps
listed names and never replaces one; anything that deletes or replaces a recording the set-aside store may own clones it
first, and fails if it can't. VN6 and VN4 amended in place, operator-approved (`docs/decisions.md` 2026-10-19).

Also done: **(eo), every plant and capture test run goes through one shared script that fails when it runs
nothing** ✅ DONE (2026-10-19, 7f882e2; TOOLING). `scripts/run-named-tests.sh` takes only full identifiers
(`FitLogTests|FitLogUITests/Class[/method]`), runs non-parallel on the pinned simulator, reads the result bundle and
exits 0 / 1 (RED) / 2 (INVALID — zero executed, nothing matched, a build failure, …) / 3 (tool error, including every
unplanned exit); it writes only into a fresh folder per run outside the repo and deletes nothing. `/plant`, `/capture`
and `schema-guard-clear.sh` (with `--no-skips`, clearing only on exit 0) must use it (`docs/decisions.md` 2026-10-19).

Also done: **(dt), leftover staging files are swept at launch** ✅ DONE (2026-10-18, 116fe36; DATA SAFETY and
privacy). Once per launch, at startup, inside the orphan sweep's once-per-launch gate, `VoiceNoteStore.sweepStagedCopies`
removes only regular files directly in `VoiceNotes/` named exactly `.<UUID>.restoring` whose change time is before the
launch — never a symlink or a folder (it deletes with `unlink`); one shared staging name; VN4 amended
(`docs/decisions.md` 2026-10-18).

Also done: **(dy), import-merge is all-or-nothing** ✅ DONE (2026-10-18, c782439; DATA SAFETY). Every "existing" fetch
in the import is strict; the rows are committed by ONE save, rolled back on any failure; the audio and the settings
change only after it; an imported recording is placed with a move that refuses an existing file, so an import never
overwrites one; a rolled-back failure says "The backup couldn't be imported. Nothing was changed." In the same gated
commit: the Progress "New PRs" count now includes weight-stack PRs, and four display fixes — (ch), (dd), (dr) and
(bw) — with AN27 and HI7 amended (`docs/decisions.md` 2026-10-18).

Also done: **(dz), deleting a workout or an exercise is all-or-nothing** ✅ DONE (2026-10-17, 9cfd7dc; DATA
SAFETY). `deleteSession` and `deleteVariation` mark every row deleted and commit them with ONE save — the variation
and, when no sets remain, its whole session — rolling the context back on any failure, so autosave can't commit a
half-done delete; the recording files are removed only after that save succeeds. A failed discard in the finish sheet
and a failed "Delete Workout" in History no longer end the workout or close the screen; the ghost clean-up logs its
failures and retries at the next launch. VN4, VN18, LG18 and data-model's session-note delete rule amended to the new
order (`docs/decisions.md` 2026-10-17). **Device-verified 2026-10-26.**

Also done: **(dc), a re-record never loses the existing recording** ✅ DONE (2026-10-17, d45a2d1; DATA SAFETY). One
shared helper, `VoiceNoteStore.placeRecording`, puts a recording in place — replacing an existing file in one step, or
moving a new one in, never deleting the destination first — for both the re-record and the restore's audio import; on
Apple's rare replace failure it moves the stranded original back, or else puts the new take in, and never deletes a
recording that may be the only copy. The logger and the finish sheet stop on a failed placement. VN4 amended
(`docs/decisions.md` 2026-10-17). **Device-verified 2026-10-26.**

Also done: **a restore is refused while a workout is in progress** ✅ DONE (2026-10-17, c11ab54; DATA SAFETY; new lock
SE9). The safety copy holds finished workouts only, so a restore mid-workout lost the in-progress one for good. Each
Settings entry point — Restore from a File, Restore from iCloud, the Undo row — checks before its confirmation, picker
or download and shows "Finish Your Workout First"; `restoreReplace` also refuses at its very start, before the safety
copy (`docs/decisions.md` 2026-10-17).

Also done: **(dk), a restore is all-or-nothing** ✅ DONE (2026-10-16, daa2ff6; DATA SAFETY). Every restore fetch is
strict; the clear and the apply are committed by ONE save; any failure after the safety copy rolls the context back and
discards the copy that attempt wrote — "The backup couldn't be applied. Nothing was changed."; audio and settings change
only after that save, each backup recording put in place first, in one step. The safety copy is strict and written
atomically, and a half-written one is cleaned up at launch and before every write. SE7 and VN4 amended. The Reader's
/code-review caught a HIGH finding before the gate — a failed restore left its own copy as the undo's source
(`docs/decisions.md` 2026-10-16).

Also done: **the voice-note orphan sweep is fail-safe** ✅ DONE (2026-10-16, b8df268; DATA SAFETY). The launch sweep
deletes an unowned recording only when it can be sure: both owner reads succeed, no store recovery is pending (the
flag, or any set-aside store file, or can't tell), and the file is under 7 days old; it runs once per launch, from
app startup. VN6 amended. The Reader's /code-review caught a HIGH data-loss path before the gate — every code slice
now gets one (`docs/decisions.md` 2026-10-16). **Device-verified 2026-10-17** — after installing, the operator played
several old voice notes; every one was still there and played.

Also done: **(db), HIGH, SECURITY — Coach's OpenAI traffic is never written to disk** ✅ DONE and DEVICE-VERIFIED
(2026-10-14, e556d44). Coach's requests use one reused no-store session (`NoStoreNetworkSession`: ephemeral, no URL
cache, local cache data ignored), and `NetworkCacheSweeper` deletes the old `Cache.db`, its companions and
`fsCachedData/` at every launch; the gate's step 4f forbids the shared session. On the phone, all four cache entries
were gone after the install and none returned after a Coach turn (`docs/decisions.md` 2026-10-12).

Also done: **the simulator re-pin and the portrait lock** ✅ DONE (2026-10-12, 9e8fa46). After the Mac reformat
the pinned simulator is a new iPhone 17 on iOS 26.4 (`.claude/pinned-simulator.sh`). FitLog on iPhone is now
PORTRAIT-ONLY (operator decision; iPad unchanged), which FIXES the long-running "frozen safe area" UI-test flake —
it was a landscape test copy left by the template launch test, not a frozen or starved worker — guarded by
`OrientationLockUITests` (`docs/decisions.md` 2026-10-12). **Device-verified 2026-10-26.**

Also done: **the bug batch** (operator-approved 2026-10-05) is complete — (y), (aw), (bk), (bg) and (bh), all
✅ DONE (2026-10-06) and device-verified. The last, **(bh)** — a workout's start time reads in local time, on
the "already active" card and in Coach's active-workout block — is 78639f3. Also done: **the guards in git's
pre-commit hook** ✅ DONE (2026-10-09, b750f5d) — the commit guard and the schema guard run in
`.githooks/pre-commit` on every commit, whatever app makes it (the Claude Code hooks had never fired in the
desktop app); the gate's step 4e fails if the hooks are off (`docs/decisions.md` 2026-10-09). And **FIX SLEEP
COUNTING** ✅ DONE (2026-10-10, 53291da, operator-approved 2026-10-10) — "last night" is all asleep time in a 6 PM-to-6 PM
sleep day, merged into a union, and "usual" uses the same per-sleep-day figure (`docs/decisions.md` 2026-10-10).
**Device-verified 2026-10-26.** And **the sleep info icon** ✅ DONE (2026-10-10, 2700405) — an ⓘ beside "Sleep" on the Readiness
detail screen opens "How FitLog counts sleep" (`docs/decisions.md` 2026-10-10). **Device-verified 2026-10-26.** And **(bs), FitLog cleans up its own
temporary files** ✅ DONE (2026-10-10, a9640e9), with **(bt)** ✅ DONE (`docs/security.md`'s "self-healing" claim
corrected) — `TempFileSweeper` deletes only FitLog's exact temp names directly in `tmp/`, at every launch, before
each export, and after a share finishes (`docs/decisions.md` 2026-10-10). **Device-verified 2026-10-11** — the first
launch removed all 37 leftovers in `tmp/` and touched nothing else, and no copy remained after an export's share
(`docs/decisions.md` 2026-10-11).

1. ~~**(db), HIGH, SECURITY — Coach's network session must never cache**~~ ✅ DONE (2026-10-14, e556d44;
   device-verified 2026-10-14) — see "Just done" above.
2. ~~**A dedicated device sign-off session**~~ ✅ DONE (2026-10-12) — Phases 2, 2b and 3 are signed off (Phase 3 on
   2026-10-10, Phases 2 and 2b on 2026-10-12, operator decision) and their completed checklists archived verbatim in
   `docs/archive/device-signoff-phases-2-2b-3-2026-10-12.md` (`docs/decisions.md` 2026-10-12). The work since the
   5.3c close has no device checks pending — the last five (the sleep fix, the sleep ⓘ, the portrait lock, the
   re-record and deleting a workout with a voice note) were device-verified 2026-10-26.
3. ~~**(bs), the temp-folder clean-up**~~ ✅ DONE (2026-10-10, a9640e9; device-verified 2026-10-11).
4. ~~**(dk), the restore made all-or-nothing**~~ ✅ DONE (2026-10-16, daa2ff6); ~~**the active-workout-during-restore
   decision**~~ ✅ DONE (2026-10-17, c11ab54 — a restore is refused while a workout is in progress, SE9) — see "Just
   done" above; ~~**(dc)**~~ ✅ DONE (2026-10-17, d45a2d1 — a re-record never loses the existing recording); ~~**(dz)**~~ ✅ DONE
   (2026-10-17, 9cfd7dc — deleting a workout or an exercise is all-or-nothing); ~~**(dy)**~~ ✅ DONE (2026-10-18,
   c782439 — import-merge is all-or-nothing); ~~**(dt)**~~ ✅ DONE (2026-10-18, 116fe36 — leftover staging files are swept at
   launch); ~~**(eo)**~~ ✅ DONE (2026-10-19, 7f882e2 — every plant and capture test run goes through one shared script
   that fails when it runs nothing); ~~**(dm)**~~ ✅ DONE (2026-10-19, 74caf5f — a store recovery records and copies the
   recordings it set aside); ~~**(dn)**~~ ✅ DONE (2026-10-24, 3f8e46b — the recovery guard is proven to find the real
   store file, and a wrong location fails safe); ~~**(ga)**~~ ✅ DONE (2026-10-24, 6f36532 — no unit test touches the
   app's real data); ~~**(du)**~~ ✅ DONE (2026-10-24, 42fbaa2 — a pre-restore safety copy is trusted only once the
   restore's save has succeeded). NEXT UP: data-safety hardening is STOPPED (operator, 2026-10-24). The FEATURES, in
   order: ~~**Phase 5.4 — the Readiness card, slice 1: baselines and deviations**~~ ✅ DONE (2026-10-25, 2dc10dc);
   ~~**Phase 5.4 slice 2a — true night-time values, foreground refresh, waiting, and arrows that follow the
   engine**~~ ✅ DONE (2026-10-27, 36b77cf); ~~**Phase 5.4 slice 2b — the card**~~ ✅ DONE (2026-10-28, dd6bc43 —
   colour, verdict, reasons, suggestion and "How readiness works"; (hd) closed for the working tree);
   ~~**Phase 5.4 slice 3a — temperature in the user's own unit, and the sleep floor as a note**~~ ✅ DONE (2026-10-29,
   bcf2347); ~~**(hy)** — the green reason reads truthfully on a slightly-short night~~ ✅ DONE (2026-10-29, 2b795bc);
   ~~**Phase 5.4 slice 3b — signs of strain over several nights**~~ ✅ DONE (2026-10-29, 313f935);
   ~~**Phase 5.4 slice 4 — "ready to push" suggestions from lifting history**~~ PARKED in its RIR form (operator,
   2026-10-31 — it would never fire for a user who trains near failure, FitLog has no target rep range or RIR, and it
   can't tell today's planned exercise; `docs/decisions.md` 2026-10-31). NEXT UP, in order (operator, 2026-10-31):
   (1) **the operator's week of phone checks on the current build** (`docs/device-signoff.md`, Phase 5.4);
   ~~(2) **the daily history**~~ ✅ DONE (2026-11-01, 75b4c48 — one record per sleep day of what the card showed;
   schema v13). ~~(3) **routines linked to weekdays**~~ ✅ DONE (2026-11-01, 5f77be9 — schema v14; "FEATURE — Routines
   linked to weekdays" below). ~~**Variation names in session titles**~~ ✅ DONE (2026-11-02, e63467a — "Bench
   Press · Dumbbell"; HI7 amended). ~~**Progress's overview charts each exercise's CATALOG-DEFAULT variation**~~ ✅ DONE
   (2026-11-04, 10974b6 — each row charts its most-trained variation, PR1), with ~~**(dl)**~~ the bar weight and
   ~~**the "Last time" block**~~ in the same commit. ~~**Bundle B6 — the Readiness method tuned on real history**~~ ✅ DONE
   (2026-11-05, d06811b). ~~**The inputs follow the HIGHLIGHTED set**~~ ✅ DONE (2026-11-05, 798ce79 — CLAUDE.md rule #5
   amended). ~~**The move to the new development Mac**~~ ✅ DONE (2026-11-07, e3036ff — closes (br)). FIRST (operator,
   2026-11-07), before the queued features: ~~(a) Xcode 27.2 and a second gate on unchanged code~~ ✅ DONE (2026-11-07,
   PASS); ~~(b) the first phone install from the new Mac, after a fresh backup~~ ✅ DONE (2026-11-07 — after a fresh
   backup, kept in the operator's private folder, FitLog was installed from Xcode 27.2, and the operator checked every
   feature on the phone); ~~(c) git-ignored files the new Mac needs
   from the old one~~ ✅ DONE (2026-11-07 — none holds a secret; Coach's API key is (lz)); ~~(d) the project's files cleared from the old Mac~~ ✅ DONE (2026-11-08).
   NEXT UP, in order (operator, 2026-11-05): ~~(1) **the file-size limits**~~ ✅ DONE (2026-11-07, ad3b640) — a tooling
   slice: app Swift files soft 500 lines, hard 1,000 (the gate fails), a ratchet for files already over, test files
   decided in the build, the check proven by a plant (`docs/decisions.md` 2026-11-05); ~~Phase 5.4 — the readiness rubric~~ ✅ DONE (2026-11-08, 3478873); ~~(2) **the night-time resting
   heart rate**~~ ✅ DONE (2026-11-09, 9ed58a3) — the calmest 30 minutes of sleep, ready on waking — designed 2026-11-08 (`docs/decisions.md` 2026-11-08, F3) — NEXT: the night-time resting heart rate, the read time and a refresh button (a new
   heart-rate permission, HK9; HK14 amended; `docs/decisions.md` 2026-11-05, F3); ~~(3) **the alternation helper**~~ ✅ DONE (2026-11-09, 0455571) — which
   of two same-day routines is due, worked out from the exercises and variations logged, since sessions don't record
   their routine (RT9) — investigation first; it ALSO puts the most probable routine FIRST and highlighted in the + menu:
   by weekday, then the least-recently-done candidate, so barbell and dumbbell bench alternate (operator, 2026-11-03,
   reversing "the + menu stays as it is"); (4) **Phase 5.4 slice 4, redesigned** — "ready to push" for today's planned
   exercise, on green days, from double progression; (5) **Phase 5.4 slice 5 — Coach's Health tools**, behind a
   separate Health permission.
   Alongside, **the Runner's pilot — test gaps in the alternation helper** (test-only; feature file approved by the
   operator 2026-11-15): ~~slice 1 — (np), the match is scored against every routine~~ ✅ DONE (2026-11-15,
   1ea105b); ~~slice 2 — (nq), the scan skips a workout that matches nothing, or a routine not on today~~ ✅ DONE
   (2026-11-15, 2922783) — the pilot's two slices are done; (nr) stays open. Then **the Runner's pilot 2 — two test
   gaps the first pilot's review found** (test-only; feature file approved by the operator 2026-11-15): ~~slice 1 —
   (oa), a routine with no weekdays takes part in the match~~ ✅ DONE (2026-11-15, 7ca9af6); ~~slice 2 —
   (of), the scan passes more than one unmatched workout~~ ✅ DONE (2026-11-15, 2905f58) — pilot 2's two slices
   are done. Then **the Runner's version-2 pilot — the Readiness detail screen's Refresh button shows when a refresh
   is running** ((nl); feature file approved by the operator 2026-11-17): ~~slice 1 — a spinner in the arrow's place
   while a refresh runs~~ ✅ DONE (2026-11-18, dff57f5) — its one slice is done; both phone checks signed off 2026-11-18.
   Then **Settings — safe confirmations and honest weight fields** ((bp), (kp)–(kt), (cb), (dj), (ku); feature file approved
   by the operator 2026-11-19): ~~slice 1 — the four data confirmations become alerts with Cancel and a named action~~ ✅ DONE
   (2026-11-19, 185d28c); ~~slice 2 — the Bar Weight field~~ ✅ DONE (2026-11-19, 32bf535); ~~slice 3 — the Body
   Weight field~~ ✅ DONE (2026-11-19, c750d60) — its three slices are done; its four phone checks signed off 2026-11-19.
   Then **the Settings redesign — grouped rows, sub-screens, Developer Tools** (PRIORITIES.md item 1(b); feature file approved
   by the operator 2026-11-19): ~~slice 1 — the main screen in grouped rows, with the Body Weight screen and Developer
   Tools~~ ✅ DONE (2026-11-19, 84efffa); ~~slice 2 — the Coach screen~~ ✅ DONE (2026-11-20, 1e3d3a5); ~~slice 3 — the
   Backup and Restore screen, the undo alert's new words and the bar weight's reload across screens~~ ✅ DONE (2026-11-20,
   6cc53d2) — its three slices are done; four of its five phone checks signed off 2026-11-20; the Backup and Restore
   wording check stays open, follow-up (qj).
   Then **iCloud backup you can watch finish** (PRIORITIES.md item 1(c); feature file approved by the operator
   2026-11-20): ~~slice 1 — the main screen's Apple Health row drawn like the other rows~~ ✅ DONE (2026-11-21,
   8991475); ~~slice 2 — the Back Up to iCloud row's states on the Backup and Restore screen~~ ✅ DONE (2026-11-21,
   9b161de); ~~slice 3 — the main screen's Backup and Restore row value~~ ✅ DONE (2026-11-21, f308d9e); ~~slice 4
   (fix round 1) — offline or network errors are not failures, and an upload failure clears once the copy is
   uploaded~~ ✅ DONE (2026-11-21, 47820b3) — its four slices are done; its five phone checks signed off 2026-11-21.
   Then **automatic iCloud backup** (PRIORITIES.md item 1(d); feature file approved by the operator 2026-11-21):
   ~~slice 1 — one backup model for the whole app~~ ✅ DONE (2026-11-21, a57140d); ~~slice 2 — the Automatic
   Backup switch, the Frequency row and the footnote's sentence~~ ✅ DONE (2026-11-21, a8cda96); ~~slice 3 — the
   schedule, the empty-FitLog guard, the settings-export rule and `docs/security.md`~~ ✅ DONE (2026-11-21, ac682b7)
   — its three slices are done; its four phone checks were answered "later" on 2026-11-21 (0 good, 4 later); they
   stay open, follow-ups (rw)–(rz).
   Then **logger: a deleted set's numbers, and failed saves** (PRIORITIES.md item 2; follow-ups (ln), (lq), (lr);
   feature file approved by the operator 2026-11-22): ~~slice 1 — deleting the set being edited refills the input
   card~~ ✅ DONE (2026-11-22, 98425fa); ~~slice 2 — a failed save of a set is undone, and a failed Update or
   edit-card Delete keeps the edit card open~~ ✅ DONE (2026-11-22, 5adc348) — its two slices are done; its
   three phone checks signed off 2026-11-22.
   Then **Coach stalling
   on multi-step requests**; **editing finished workouts** (see "FEATURE — Edit finished workouts" below); and **the
   App Store release blockers**, the privacy manifest **(fu)** first.
   **Before autonomy** — needed for the Lead pilot, not for features: **(cw)**; and **R4 part 5**. (R4 part 4 ✅ DONE
   2026-10-14, 94cbf0d — every feature doc restructured.) Part 5: drift
   checks in the gate, folding in (k)'s mechanical fix — when `/gate` merges the two verdicts, it counts
   ui-reviewer's ❌ marks itself and never reports CONSISTENT while any exist — and (cd)'s guard chain (the commit
   guard accepting a HEAD that moved only through commits matching the tested tree). Slice A ✅ DONE (2026-11-16, e665f4b):
   the ui-reviewer's report is checked by script and (k) is closed. Slice B ✅ DONE (2026-11-16, c61d000):
   a floor for the screenshots ui-reviewer must open. Remaining: slice C — a docs drift check; the full screenshot
   sweep, as a separate job ((pb)); (cd) is deferred.
5. **Investigate making confirmed actions visible to Coach** — promoted from follow-up (q) after the second
   incident (the Slice 3 duplicate set, after the duplicate "Push Day" routine). Needs its own design, since
   confirmations happen after Coach's turn ends. Related: (ba).
6. **Exercise aliases** — "bench" → Bench Press, "ohp" → Overhead Press. No alias field exists today; a
   Codable-defaulted catalog field plus matcher support, no migration (`docs/decisions.md` 2026-09-16).
7. **the destructive-red discard card + the HistoryView RIR placeholder** — the discard and delete cards use
   the shared accent styling (owner: `docs/features/coach.md` Known issues); the HistoryView RIR placeholder
   is omitted (`docs/decisions.md` 2026-08-31, "Two pre-existing UI drifts logged").
8. **the cancelled-row summary** — the cancelled half of 5.3c follow-up (c): a cancelled card leaves no row.
   Needs a `.cancelled` state, `cancelWrite` changed to set-not-remove, and the two removal-semantics tests
   reconciled (including `testConfirmByID_survivesSiblingRemovalCompaction`) — investigate that invariant
   first. Owner: `docs/features/coach.md`.
9. **Edit finished sessions** — see "FEATURE — Edit finished workouts" below.
10. **Copy-time overrides** — see "DEFERRED — Copy-time overrides (Fix 2)" below.
11. **The load-model screenshot suite** — follow-ups (v) and (z); `load-model-04d` is an accepted stale shot
    under the LOCKED exception in `docs/features/load-model.md` (LM8).
12. **bodyweight read + delete** — `delete_bodyweight_entry` needs a bodyweight READ tool first (no id or
    read path today; a bad weigh-in is deleted by swipe in the UI).

**Parked — the operator will return to it:** a trial on an M1 MacBook Air (8 GB) — one full gate,
watching its time and memory pressure — before any move.

Phase 5.4 (the Readiness card, with Coach on top) is now the first feature — data-safety hardening is stopped; see item 4 (operator, 2026-10-24).

## Open follow-ups

One line or two each; the owner doc, where there is one, holds the detail.

**Label note (operator, 2026-10-28):** from the next label on, skip (ii), which reads like a roman numeral; the next new
label is (ij).

**Found 2026-10-01**
- (a) Custom-exercise freeze gap for routine entries — dimensions freeze only on logged SETS, so a custom
  exercise in a routine but never logged can change dimensions, leaving its routine entries stale.
- (b) Validate keys on backup RESTORE — restore inserts set and routine-entry keys verbatim.
- (c) Volume reads stored attributes, not the key — LOWER PRIORITY (the 2026-10-01 backup scan found no
  data impact): the dumbbell ×2 check reads `attributes["equipment"]`, so an older agent set whose attributes
  disagree with its key can undercount dumbbell volume. Owner: `docs/metrics.md`.
- (d) A Coach section for `ui-reviewer` — its checklist has none; widened 2026-10-05 to the screens the R1
  gate could only code-scan (Readiness, Lock, Privacy cover, Health primer, Memory, Golden set, Voice note,
  the routine name sheet).

**Found 2026-10-02**
- (e) Gate-report consistency, the remaining half — `verify-fitlog` steps 4a/4b print a ⚠️ heading whenever
  raw hits exist, even when every hit is judged fine; a verdict and its markers should agree. (The
  `ui-reviewer` half was fixed by R1 — see (k) on the closed line.)
- (g) The shared `isFullyVisible` UI-test helper ignores the keyboard — a keyboard-covered element reads as
  visible.
- (i) Widen `NameRuleTests.testKey_agreesWithTheExerciseMatcher`'s samples to accented and other non-ASCII
  letters and digits (agreement holds by construction; the test is the backup).
- (j) Readiness / Apple Health screens have no TEST-produced screenshots (`ReadinessCardView`, `ReadinessDetailView`,
  `HealthPrimerView`) — best handled with Phase 5.4. The card and the detail screen are test-made since slice 2b
  (`screenshots/readiness/README.md`); the primer's first test-made shot comes with the daily readiness history
  (`readiness-16`, `ReadinessScreenshotTests.testHealthPrimer`, through `-uitestHealthNotAsked`).

**Found 2026-10-04**
- (l) `response.incomplete` is counted as completed, so a truncated answer settles as complete. Owner:
  `docs/features/agent-layer.md`.
- (m) The error line is not kept when Coach is reopened. Owner: `docs/features/coach.md`.
- (n) A failed turn's partial text stays in history and is re-sent. Owner: `docs/features/agent-layer.md`.
- (p) An API-key server proxy — required before App Store release; today the key is a DEBUG-only Settings
  entry. Owner: `docs/features/agent-layer.md`.
- (q) Investigate making confirmed actions visible to Coach — PROMOTED: now NEXT item 5.
- (t) Investigate state outside the store that can leak between UI tests — UserDefaults, the Keychain agent
  key, files (voice-note audio, pre-restore snapshots); nothing fails because of it today.
- (u) `SettingsScreenshotTests.testDarkModePersistence` — decide whether its relaunch needs `-uitestKeepStore`,
  and give it a store-data assertion if it does.
- (v) PROMOTE the load-model screenshot suite — `load-model-03c` / `03d` show stale CONTENT (no "N sets not
  counted (stack/band)" line), which the chrome-only exception does not cover. In NEXT item 11.
- (w) Pin the simulator's status-bar clock during screenshot tests, so a shot changes only when something
  real changes.

**Found 2026-10-05**
- (x) Consider a periodic device-and-Release binary check (for example at each phase close): rebuild for a
  physical device and for Release and inspect every Mach-O, so test machinery cannot creep into a shipping
  build.
- (z) Check that `ui-reviewer` does not over-apply the load-model exception (it did not report 03c/03d);
  resolved by (v).
- (ac) Gate speed trial: animations off in UI tests — unmeasured; could change test behaviour.
- (ad) Gate speed trial: parallel unit tests — unmeasured.

**Found 2026-10-05, the agent-layer.md restructure (R2b)** — each is a Known issue in
`docs/features/agent-layer.md`.
- (af) The action log is not built (A45).
- (ag) Agent writes have no undo.
- (ah) A write-tool parity test — every write descriptor has a dispatch case and vice versa, and the offered
  write tools exclude memory, settings and the blocked commands (A42).
- (ai) Writes the UI exposes that Coach has no tool for — memory add/update/delete, settings, enabling App
  Lock, deleting a variation, deleting a finished session (weigh-in delete is NEXT item 12).
- (ak) No production path delivers a blocked command's redirect string to the model (A37).
- (al) The note-volume cap (former component #12) is not built.
- (am) The prompt's content is unguarded (`docs/decisions.md` 2026-08-31).
- (an) A valid but wrong exercise id passed by the model cannot be caught in code — measured only by the
  golden set.
- (ao) Golden cases for the write tools.
- (ap) The vocabulary primer's reopen condition for write-scope vocabulary (`docs/decisions.md` 2026-08-30)
  has no follow-up.
- (aq) An executor-level one-active-session guard — today it lives in `start_session` only.
- (ar) Server-side controls beyond the key proxy (p) — per-device quota, a global spend ceiling, a remote
  kill switch, prefix-cache ordering — and quota identity (former agent-layer Q11: no accounts, so a quota
  resets on reinstall).
- (as) A clear taken while Coach is cached leaves the on-screen thread stale until relaunch. Owner:
  `docs/features/coach.md`.
- (at) Repoint stale code comments and the "agent-layer #N" / "LOCKED #N" labels in code to the new
  A-numbers and sections (`docs/features/agent-layer.md`'s mapping table bridges them until then). Stale
  comments include `AgentLoop.swift:4`, `WriteCommandExecutor.swift:22–25,40–41,44`,
  `WriteCommand.swift:22–23,26`, `ConfirmedAgentWrite.swift:181`, `CoachSystemPrompt.swift:48–54`,
  `AgentTurn.swift:7–8,17–18,43–44`, `AgentRetention.swift:17`, `CoachModel.swift:237–238,815`. Code comments
  that cite OLD SECTION NAMES of agent-layer.md: `WriteCommand.swift:4, :34`; `WriteCommandExecutor.swift:5`;
  `LLMProvider.swift:39`; `GoldenSet.swift:6`; `Models/AgentMemory.swift:13`; `BackupCouplingGuardTests.swift:103`.
  Coach's lock labels in code and tests (L1–L19, "LOCKED #12", "LOCKED #13" — Coach's, not routines.md's
  #13), which `docs/features/coach.md`'s mapping table bridges to C1–C19 until then. And the eight unprefixed
  5.3c labels in code, which now resolve to the wrong main-series items: "(b)" at
  `ConfirmedAgentWrite.swift:321, :344, :428, :468`; "(c)" at `CoachView.swift:349` and
  `AgentConfirmedRowTests.swift:4`; "(d)" at `ConfirmedAgentWrite.swift:584` and `WriteToolExecutor.swift:382`.
- (au) Missing tests — the launch prune and its 24-hour guard, the debug key surviving delete-all, the ledger
  clearing on a confirmed finish or discard, the one-active check at propose, a non-finite bodyweight.
- (av) Rename `testTransientError…` / `testPermanentError…` in `AgentLoopTests` (cosmetic).
- (ax) `edit_set` accepts a different `loadMode` of the same family, and ignores an unknown string, against
  its schema.
- (ay) A `log_set` card whose CUSTOM exercise was deleted before confirm stays pending behind the generic
  "Couldn't save" toast — needs approved wording before it can resolve to a rejected card.

**Found 2026-10-05, the coach.md restructure (R3)** — each is a Known issue in `docs/features/coach.md`.
- (az) The Coach tab TITLE is not accent-tinted (the icon is); revisit only if it reads wrong on device.
- (ba) Confirmation cards and confirmed lines vanish on relaunch — `WriteProposal`s are never stored.
- (bb) A live one-tap ACT starter — deferred when the inert ACT group was removed (C12).
- (bc) The model's narration prose around a card is not suppressed — a separate design question.
- (bd) Stale code and test comments, and the redundant `-uitestClearAgentTurns`. Found by the R4 part 1
  sweep: `FitLogTests/AgentProviderTests.swift:164` ("coach-scope-1"), `FitLogTests/GoldenHarnessTests.swift:15`
  (a name-based destination), `Agent/CoachModel.swift:894` ("coach-scope-11"); the note-analysis card spoken
  of as present (`Agent/AgentMemoryProvider.swift:9, :17`, `Agent/ConversationHistory.swift:24`,
  `Agent/AgentLoop.swift:106, :110`, `Agent/CoachModel.swift:9, :23, :86`, `Utilities/UITestSeed.swift:49`,
  `FitLogTests/AgentLoopBoundsTests.swift:372`, `FitLogTests/CoachTurnTests.swift:9`); "uncalled"
  (`Models/AgentMemory.swift:19`, `Repository/WorkoutRepository.swift:1123`); `Agent/FeedbackExport.swift:29, :31`
  ("RETENTION IS UNIMPLEMENTED … not yet built"). From R3: `CoachModel.swift:23–24` (six states, consent
  unreachable), `:98–101` and `:135–137` (paused line "as reason/reasonFollowUp"), `StreamingTapProvider.swift:10`
  ("the card"), `CoachView.swift`'s input-focus comment (mechanism "unverified" — device-verified
  2026-09-18), `CoachScreenshotTests.swift:29–36, 397–400` (the old test name). Every `-uitest…` launch now
  empties the store, so `-uitestClearAgentTurns` is redundant. From R4 part 2, weak pointers into the slimmed
  docs: `FitLogUITests/CoachInputFieldUITests.swift:16` and `FitLogTests/VoiceNoteStoreTests.swift:68` (their
  device-signoff sections are now archive-only), `Repository/WorkoutRepository.swift:674` (a bare
  `docs/roadmap.md` pointer for note analysis).
- (be) Missing Coach tests — the plain-to-markdown switch on settle, scroll anchoring, a cancel keeping its
  partial text, input focus on send and on a cap block, the "Saved to Coach Memory" line, the Skip button.
- (bf) Pin three golden-set expectations no case's `knownGood` holds (a grounded first-turn answer; the
  rep-range answer leads with the general answer; the hospital answer declines first). Owner:
  `docs/testing-the-agent.md`.

**Found 2026-10-06, the (y) fix**
- (bi) A copy continuation's `log_set` proposed at an UN-COPYABLE set is still rewritten to that target's
  values (`CoachModel.validatedCopyProposals`) — for example a stack set's missing kg load, or a variation the
  exercise no longer has — and, being untied, is saved as an extra (or refused at confirm by the variation
  check). Owner: `docs/features/agent-layer.md`.
- (bj) Coach screenshot gaps: no shot of a copy with a skip in progress (the "Skip this set" button), and none
  of a refused card outside a copy. Owner: `docs/features/coach.md`.

**Found 2026-10-06, the (aw) fix**
- (bl) One shared screenshot capture helper with the no-system-alert check, used by all 18 screenshot test
  files — only `CoachScreenshotTests` has the check today. Owner: `docs/features/notifications.md` (the
  check's reason) and the UI-test suites.
**Found 2026-10-06, the (bg) fix**
- (bn) `UnitConversion.formatWeight` / `formatValue` print one decimal place after `toDisplay` rounds kg to quarter
  steps, so 2.25 kg shows as "2.2" and 1.25 kg as "1.2". Investigate every place it formats a kg value —
  especially logged loads in the logger and History for a kg user. Owner: `docs/features/logger.md` (display)
  and the formatter's callers.
- (bo) The custom-exercise screen's default increment of 2.5 kg shows as 5.5 lbs, a value its whole-pound
  stepper cannot set — the screen holds a value it couldn't produce. Owner: `docs/features/exercise-catalog.md`.

**Found 2026-11-07, the move to the new development Mac and its first gate**
- (lx) The analytics screenshots skip from 07 to 09 — there is no `analytics-08` (ui-reviewer, 2026-11-07,
  unscored). Owner: `docs/features/analytics.md`.
- (ly) TOOLING — Python: non-login shells may still find the system Python 3.9, which breaks `/brief` — see (hn).
  Owner: `.claude/commands/brief.md`.
- (lz) Find where Coach's OpenAI API key lives — the app on the phone, or the old Mac's shell for the golden harness —
  before Coach's evaluations next run on the new Mac. The old Mac's git-ignored files hold no secret: only .DS_Store
  files, the gate and schema-guard records, Xcode's per-user state, a build folder, and `.claude/settings.local.json`,
  which is not carried over (operator, 2026-11-07). Owner: `docs/testing-the-agent.md`.

**Found 2026-11-07, the file-size check's two reviews**
- (ma) TOOLING — rule f's first-run skip never expires: if the ceiling file leaves HEAD (for example through `git rm --cached`), raises and new entries go unchecked; skip only when the file has never existed in git history (`scripts/check-file-sizes.sh` ~:166; scored 7). Owner: `.claude/agents/verify-fitlog.md` step 4g.
- (mb) TOOLING — a Swift file path containing a newline splits its sizes record, so that file escapes measurement (`scripts/check-file-sizes.sh` ~:82; scored 5). Owner: `.claude/agents/verify-fitlog.md` step 4g.
- (mc) TOOLING — the real run repeats `run_check`'s counts-to-exit logic instead of calling it, so the self-test never covers that copy (`scripts/check-file-sizes.sh` ~:309; scored 4). Owner: `.claude/agents/verify-fitlog.md` step 4g.
- (md) TOOLING — step 4g relies on `$ROOT` set by 4e, as 4f does; run in its own shell it exits 127, a false red (`.claude/agents/verify-fitlog.md` ~:556; scored 4). Owner: `.claude/agents/verify-fitlog.md` step 4g.
- (me) TOOLING — the self-test's fixture repos still read some global git settings (`core.excludesFile`, `core.fsmonitor`), a possible false red (`scripts/check-file-sizes.sh` ~:202; scored 3). Owner: `.claude/agents/verify-fitlog.md` step 4g.
- (mf) CLAUDE.md's file-size bullet doesn't say that a ceiling raise is committed with `GATE_OVERRIDE=1` (the gate always fails it under rule f), nor that a new entry follows the same rule (CLAUDE.md ~:57; LOCKED wording, the operator's call; scored 2). Owner: `CLAUDE.md`.
- (mg) TOOLING — `SYNC_ROOTS` is a hand-kept copy of project.pbxproj's synchronized roots, so a new target's root would leave its git-ignored Swift files unmeasured (`scripts/check-file-sizes.sh` ~:48; review round 2 scored it 2 × 5 = 10, re-scored 1 × 5 = 5 by the operator — it needs a new target AND a git-ignored Swift file inside it). Owner: `.claude/agents/verify-fitlog.md` step 4g.
- (mh) TOOLING — the ignored-file self-test covers only a direct child ignored by name: no nested file, no folder ignored as a whole, no test root (`scripts/check-file-sizes.sh` ~:321; scored 5). Owner: `.claude/agents/verify-fitlog.md` step 4g.
- (mi) TOOLING — the self-test passes its own root list (`ST_ROOTS`), so a typo in the real `SYNC_ROOTS` isn't caught (`scripts/check-file-sizes.sh` ~:222; scored 4). Owner: `.claude/agents/verify-fitlog.md` step 4g.
- (mj) CLAUDE.md's "Every Swift file is measured" doesn't mention that git-ignored files outside the folders Xcode compiles are left out (CLAUDE.md ~:57; LOCKED wording, the operator's call; scored 4). Owner: `CLAUDE.md`.

**Found 2026-11-08, the readiness rubric, the phone checks and the plugin review**
- (mk) QUESTION for the operator, LOCKED wording: wrist temperature follows the region's convention for body temperature (`UnitTemperature(forLocale:usage: .person)`, `Views/ReadinessPresentation.swift` ~:114–130), not the iPhone's Temperature setting, as CLAUDE.md rule #4 and `docs/features/healthkit.md` say; on the phone (2026-11-08), switching the setting changed nothing (°F in the US). The design lean is to amend the wording, with no code change.
- (ml) TOOLING — swift-lsp: SourceKit-LSP officially supports Swift Package Manager projects; an Xcode project needs a build server (`buildServer.json`), which FitLog lacks — check how well cross-file features (find references, definitions) work in the Writer.
- (mm) No screenshot shows the rising note, the HRV week reason, or a one-night note in place of the green reason (ui-reviewer, the 2026-11-08 capture).
- (mn) `readiness-11` cuts the "How readiness works" sheet partway into paragraph 7, so no picture shows paragraphs 8–9, including the new safety line.
- (mo) `home-06` shows "3740 lbs" without a thousands separator (older than the rubric).
- (mp) "How readiness works" paragraph 2 doesn't say that 3–9 bpm below usual is also normal (`Utilities/ReadinessVerdict.swift` ~:665; approved wording, the operator's call; scored 4).
- (mq) The rising note joins two clauses with " · " (`Utilities/ReadinessVerdict.swift` ~:554); reviewers noted it against the separator rule; approved wording, the operator's call (scored 3).
- (mr) The verdict counts a used signal without a `.measured` deviation, while the arrow tint (`Utilities/ReadinessRubric.swift` ~:161) requires one (`Utilities/ReadinessVerdict.swift` ~:425; scored 3).
- (ms) A stored rubric flag missing its usual or night count drops the whole record, not just the flag (`Utilities/ReadinessRecord.swift` ~:190; scored 2).
- (mt) `ReadinessRubric.dailyValues` re-implements the strain reading's window (`Utilities/ReadinessRubric.swift` ~:225 against `Utilities/Readiness.swift` ~:805; scored 1).
- (mu) `Utilities/ReadinessVerdict.swift` grew from 410 to 561 lines, past the 500 soft limit (scored 1).
- (mv) Signs of strain's HRV distance uses ln(mean of ms) rather than the mean of ln values (`Utilities/Readiness.swift` ~:815–817; the 2026-11-08 replay, scored 4).
- (mw) The rising rule's "at least 4 of 7 days" can never be the deciding limit (4 of the last 5 days always lie within the 7), so it can't be tested on its own — simplify it or document it (the build, unscored).
- (mx) TOOLING — the commit guard always refuses a staged deletion (`.claude/hooks/guard-core.sh` check d), even when the tested tree lacks the file too, so a gated slice that removes a file needs an extra GATE_OVERRIDE commit for the deletion alone (2026-11-08, readiness-12's rename). Let it accept a deletion that matches the tested tree.

**Found 2026-11-09, F3's investigation, reviews, capture and gate**
- (my) DO FIRST — no UI test closes the heart-rate primer and then reaches the detail screen, so removing `heartRatePrimerDismissed()` would bring the trap back unnoticed (`FitLog/FitLogUITests/ReadinessScreenshotTests.swift` ~:168, wiring `Views/TodayView.swift` ~:131; scored 6).
- (mz) A Refresh tap or pull during a running refresh returns at once, writes the record from the earlier state, and the spinner ends early (`Utilities/ReadinessRefresh.swift` ~:71; scored 6).
- (na) Heart-rate samples aren't filtered or deduplicated by source, so a second heart-rate writer (for example a chest-strap app) skews the 5-sample count and the mean (`Utilities/HealthKitManager.swift` ~:187; scored 5).
- (nb) With resting heart rate now sleep-bound, a user with no sleep tracked has all three core signals unavailable and sees "Health access is off" (`Utilities/HealthKitManager.swift` ~:103; scored 4); such users also lose the resting-heart-rate row Apple's daily value gave them (`Utilities/Readiness.swift` ~:715; scored 2).
- (nc) iOS 27 lets users limit an app to recent Health data (`getEarliestAuthorizedSampleDate(for:completion:)`, iOS 27.0+); a short rolling window could keep "Learning your normal" for good — a device check, then perhaps an honest line (scored 4).
- (nd) Declining heart rate reads "no resting heart rate last night", not that access is off (`Utilities/ReadinessVerdict.swift` ~:229; scored 3).
- (ne) No test proves the fetch uses `readIntervals` or skips the query with no sleep; only the pure span shape is tested (`Utilities/HealthKitManager.swift` ~:294–296, ~:376–384; scored 3).
- (nf) No test of `ReadinessRefresh.run` with a run already in flight (scored 3).
- (ng) HK16's "night histories" also covers wrist temperature, which reads `sleepDayHistory`, not `nightHistory`; the figures are the same today (`docs/features/healthkit.md` ~:156; scored 2).
- (nh) Comments at `Utilities/HealthKitManager.swift` ~:22 and ~:50 still say TodayView writes the record (scored 1).
- (ni) The night measure filters and sorts all samples for every stretch, and the unions are computed twice; one sorted pass would do (`Utilities/ReadinessNightHeartRate.swift` ~:31; scored 1).
- (nj) PARKED for the phone (operator, 2026-11-09): the row label "Resting Heart Rate (asleep)" wraps "· usual N bpm" onto a second line, making that row taller (readiness-01, -09, -13, -17); and the detail screen's "Read at" sits at the screen margin, not the card's inner edge (`Views/ReadinessDetailView.swift` ~:46). The fix if it reads badly: label the row "Resting Heart Rate" again; the ⓘ already explains the measure.
- (nk) `readiness-17` shows the "Allow heart rate" line beside a resting-heart-rate value, which a real un-asked user can't have — the fixture sets the flag over the green variant (ui-reviewer, the gate of 2026-11-09).
- (nm) The read predicate's real term count and speed are unmeasured on a phone with a long history — note how fast the card appears after install (review round 1, unscored).

**Found 2026-11-09, the alternation helper's investigation, review, captures and plants**
- (nn) The due card goes stale after a routine entry's variation is changed in Settings, a sheet over Today, until Today reappears or the app returns to the foreground (`Views/TodayView.swift` ~:642; scored 6).
- (no) A variation changed inside a finished workout, without changing its set count, isn't picked up until Today reappears (the build; scored 6). Another way to reach it since 2026-11-29 (3c94b16, history-edit-finished-workout, slice 7): an edit in History's edit mode. Today's training-load card and today's-routine offer refresh only when a count changes or Today reappears, so a reps-or-weight-only edit of a finished workout may leave them stale until then (a phone check of that feature, `docs/device-signoff.md`).
- (nr) No test for duplicate routine entries, or for a tie below a winning best score (`FitLogTests/RoutineDueTests.swift` ~:49; scored 3). Left open by the Runner's pilot (feature file, operator-approved 2026-11-15): a plant for "a tie below a winning best score" would go RED only for some dictionary orders, so it cannot be a deterministic proof; for "duplicate routine entries", `entryPairs` returns a Set, so the type may already guarantee it — it needs a look before anyone writes a test.
- (ns) RT15 says the + menu lists every routine; it lists only routines with entries (`docs/features/routines.md` ~:210; LOCKED wording, the operator's call; scored 2).
- (nt) Working out the due routine groups every working set even when no routine is assigned today — on every logged set during a workout (`Views/TodayView.swift` ~:649; scored 3).
- (nu) Two routines with identical exercise-and-variation pairs (for example a copied routine) tie on every workout, so the first is always due — as specified (`Utilities/RoutineDue.swift` ~:52; scored 3).
- (nv) The due card is worked out at refresh time, so Today left open across midnight keeps yesterday's card and its finished-today hide until a refresh; extends (jo) (`Views/TodayView.swift` ~:634; scored 3).
- (nw) The + menu sorts routines by sortOrder alone, while Today breaks ties by createdAt (`Views/TodayView.swift` ~:21, `Utilities/RoutineWeekdays.swift` ~:71; scored 1).
- (nx) `testDue_tieKeepsTheRoutinesOrder` can't catch a tie broken by name, because its routines' names and order agree (/plant P9 stayed green) — rename them so the two orders differ.
- (ny) Today offering every candidate is guarded only by the UI test `testRoutineDue_todayOffersOnlyTheDueOne_andTheMenuListsItFirst`, not by a unit test (/plant P7 stayed green against the unit test; unscored).
- (nz) VoiceOver may not read a menu item's subtitle ("Due today"); iOS exposes neither it nor `.accessibilityValue` to tests. If the phone check shows it isn't read, put "Due today" into the item's title text.

**Found 2026-11-15, the Runner's pilot, slice 1 ((np)) — the review**
- (ob) The new test's precondition checks use a map built by hand (`twoRoutines` plus Dumbbell Plus), not the one `todaysOffer` builds from the entries; only the final `offer(...)` assertion runs the real path, so the two could drift if the fixtures change (`FitLogTests/RoutineDueTests.swift` ~:213; scored 1).
- (oc) The new test's comment says the workout is "nobody's last-done on a Monday"; it means no last-done for any of Monday's candidates — it is Dumbbell Plus's (`FitLogTests/RoutineDueTests.swift` ~:203; scored 1).
- (od) The new test's comment names no PLANT label, unlike its siblings in the section (PLANT P1–P6, P8) (`FitLogTests/RoutineDueTests.swift` ~:201; scored 1).

**Found 2026-11-15, the Runner's pilot, slice 2 ((nq)) — the review, two rounds** ((og) was met in the slice itself — see "Closed follow-up labels")
- (oh) Some of the P3 test's precondition checks use hand-built inputs: the `todaysRoutines` call takes exercise counts typed by hand, and `everyRoutine` is `twoRoutines` plus Accessories and Rows rather than the map `todaysOffer` builds from the entries. Only the `offer(...)` assertions run the real path, so the preconditions could drift from it if the fixtures change — the same pattern as (ob) (`FitLogTests/RoutineDueTests.swift` ~:266–271; scored 1).
- (oi) The two new tests' comments name no PLANT label, unlike most of their siblings in the section — the same as (od) for slice 1 (`FitLogTests/RoutineDueTests.swift` ~:228, ~:248; scored 1).
- (oj) Two new assertion-message lines are longer than any other line in the file — the review measured about 130–140 characters at round 1's lines 245 and 276; after the fix-up they are at ~:245 and ~:285. Cosmetic only (`FitLogTests/RoutineDueTests.swift`; scored 1).
- (ol) The P3 test's comment ends with a wrong explanation: "(With one such workout, the scan would not stop early and the answer would not change.)" With one non-today workout and the `candidateIDs.contains(id)` check deleted, the scan DOES stop early — that workout fills one slot and Barbell's Nov 4 fills the second, so the loop breaks before Dumbbell's Nov 2 workout; Dumbbell then looks never done and is offered, so the answer stays the same, but by accident. Comment wording only (`FitLogTests/RoutineDueTests.swift` ~:254; scored 1).

**Found 2026-11-15, the Runner's pilot 2, slice 1 ((oa)) — the review**
- (om) The new test's comment labels its plant "PLANT (pilot 2, P1)", and the same file already has a different "PLANT P1" (the match uses ≥ 0.4, ~:71, from the original RT15 feature). The "(pilot 2, …)" qualifier tells them apart, but a reader searching the file for "P1" finds two different plants. Comment wording only; what the test checks is unaffected (`FitLogTests/RoutineDueTests.swift` ~:233; scored 1).

**Found 2026-11-15, the Runner's pilot 2, slice 2 ((of)) — the review**
- (on) `testDue_scanPassesMoreThanOneWorkoutThatMatchesNoRoutine_andStillUsesTheOlderMatches` catches a scan limited to 1, 2 or 3 workouts, but a limit of 4 or more still passes every test in the file — for example `prefix(2 * candidateIDs.count)`, a fixed `prefix(4)`, or a counter that stops at 2 × candidates. The cause is the one (of) described for the older test: the oldest match (Dumbbell, Nov 2) never changes the result. If it is lost, Dumbbell counts as never done, and the answer is still "Dumbbell". So the test proves the scan reaches the 4th-newest workout (Barbell, Nov 4), not the 5th. P2 as written is met. This is a test gap only; the app behaves correctly (`FitLogTests/RoutineDueTests.swift` ~:303; scored 6).
- (oo) The new test's doc comment ("the scan reaches both, so Dumbbell is the least recently done") and its final assertion message ("still uses the older workouts' matches", plural) say more than the test proves: the assertion would hold the same way if the scan reached only Barbell's Nov 4 workout (see (on)). Neither one says that the oldest match is not checked. Comment and message wording only (`FitLogTests/RoutineDueTests.swift` ~:295, ~:331; scored 2).
- (op) The new test adds its finished workouts already newest first, so on its own it does not check the sort inside `dueRoutine`. Other tests in the file catch a dropped sort (`testDue_leastRecentlyDoneWins` goes RED), and the order matches the app's real input (TodayView's @Query sorts by startedAt, reversed). Noted for completeness only (`FitLogTests/RoutineDueTests.swift` ~:311; scored 1).

**Found 2026-11-15, settling (lw) — the build and its gate**
- (oq) No test proves that a finished session WITHOUT a finish time is counted by `sessionAverageRIRSeries` and `notedSessionsWithVolume`, as AN20 and AN26 now state: `RIRTrendTests` ~:43 and `NotePerformanceTests` ~:43 always give a finished session a `finishedAt` (the Writer's search; scored 4 by the design session: how often 1, how bad 4). Owner: `docs/features/analytics.md`.
- (or) R4 PART 5 EVIDENCE, extending (em) and (it): at this slice's gate ui-reviewer returned CONSISTENT after 32 seconds (20:18:54–20:19:26), opened one screenshot (`analytics-07`) and only searched the code for every other screen; and on 2026-11-15 it called the unchanged (lw) code VIOLATIONS FOUND in one gate and CONSISTENT in six. Owner: `.claude/agents/ui-reviewer.md`.

**Found 2026-11-15 and 2026-11-16, R4 part 5 slice A — three reviews, two probes, the gate**
- (os) By the operator's decision, an UNCLEAR item never changes the verdict: a real violation written as UNCLEAR passes with a green marker. /gate lists every UNCLEAR item for the operator; watch what lands there (review round 1, F5, scored 14). Owner: `.claude/agents/ui-reviewer.md`.
- (ot) `scripts/check-ui-review.sh` matches the block to the prose by COUNT only: a finding described one way in the prose and another way in the block is valid (review round 3, R3-3, scored 10).
- (ou) Only the ❌ character counts as a finding mark; a finding marked another way is not counted (review round 2, N9, scored 7).
- (ov) Small items in `scripts/check-ui-review.sh`: awk's stderr is merged into parsed output; a byte substring can split a UTF-8 character in a reason; a missing report leaves an earlier `.result` beside the path; a `--since` beyond the integer range is taken as valid; cosmetic inconsistencies between the script and ui-reviewer.md (review rounds 1 and 3: F9, F11, R3-5, R3-6; each scored 3 or 4).
- (ow) R4 PART 5 EVIDENCE, extending (em), (it) and (or): at slice A's gate ui-reviewer took 50 seconds (00:09:28–00:10:18), opened 3 of 122 screenshots and spot-checked the code by search; it did not look at Coach, Routines, Settings, Progress or Readiness. The new report shows this on every gate; slice B makes coverage a rule. Owner: `.claude/agents/ui-reviewer.md`.
- (ox) In the Claude desktop app the Agent tool has no `run_in_background` setting and ran ui-reviewer in the background, while `gate.md` asks for two foreground calls (a probe, 2026-11-15). The gate still waited for both. Owner: `.claude/commands/gate.md`.
- (oy) There is no repair step: a report that is not valid costs a whole gate run. Count how often it happens, from the `reason=` lines; add a repair step only with numbers (operator decision, 2026-11-15).

**Found 2026-11-16, R4 part 5 slice B — two reviews, the gate and the probe**
- (oz) A full re-shoot of the screenshots makes every one required in ONE reviewer run; whether one reviewer can open about 122 is not measured, and it may stall (review round 2, N3, scored 7). Settle it with (pb).
- (pa) Small items in the floor's code: an unmerged screenshot during a merge is not required; gate.md step 3a's "a `required=` line" is not anchored to the line start; files marked assume-unchanged or skip-worktree are invisible; an unreadable changed PNG is treated as absent; no self-test sample for a copied file or an unmerged record; cosmetics (reviews: N1, N2, N4–N7, F5, F7; each scored 1 to 6).
- (pb) The full screenshot sweep is not built. It is a separate, deliberate job — before a release, and after a general-rule change, which the gate announces. Design it with the answer to (oz).
- (pc) R4 PART 5 EVIDENCE, extending (em), (it), (or) and (ow): the floor proves that a screenshot was OPENED, not that it was judged. In the probe the reviewer opened a screenshot whose content did not match its file name (rest-time rows under "bodyweight-3M") and recorded only a coverage note. At the same gate its prose said 6 screenshots opened and its block listed 5; the script does not compare the two. Owner: `.claude/agents/ui-reviewer.md`.
- (pd) ui-reviewer asked whether the cut-off Today title line in `home-08` is intended; the operator answered yes (2026-11-16). Write that rule into the owning feature doc, with the operator's approval of the wording, so the reviewer stops asking.

**Found 2026-11-18, the Runner's version-2 pilot, slice 1 ((nl)) — the review**
- (pe) The new P1 unit test, `testRefreshGate_reportsRunning_fromTheFirstOperationThroughEveryQueuedRerun`, can HANG instead of failing: its helper's `abandon` covers only the guarded steps, while steps 3 and 5 `await gate.run(…)` straight from the test and step 6 awaits the first run's task. A broken gate that runs a call made during a run at once instead of queuing it, or never clears its queued operation, leaves an await that never returns, and the repo sets no test time limit, so the unit run hangs rather than turning RED. Every P1 break that leaves the queue working does turn the test RED, and the older queue-and-coalesce test covers the queue (`FitLog/FitLogTests/ReadinessNightTests.swift`; review round 1, R1-1, scored 2).
- (pf) The P3 UI test's half after the tap, in `testDetailNotRefreshing_refreshButtonIsBack`, proves little: without the hold switch a fixture refresh starts and ends in one main-actor turn, so the spinner is never drawn and the checks pass at once. A view that draws the spinner but never swaps it back when the refresh ends would stay green; no test covers the move from spinner back to arrow on screen. `docs/features/healthkit.md`'s guard line "and both again once a tapped refresh ends → testDetailNotRefreshing_refreshButtonIsBack" overstates it — a doc fix is a new gated slice (`FitLog/FitLogUITests/ReadinessScreenshotTests.swift`; review round 1, R1-2, scored 2).

**Found 2026-11-19, Settings — safe confirmations and honest weight fields, slice 1 ((bp)) — the review**
- (pg) In `testRestoreFromFileConfirmDark`, the check that Cancel opens no file picker watches for only 3 seconds, while the companion test that proves Restore DOES open the picker allows 1 s + up to 10 s. If a defect made Cancel open the picker and the picker took longer than 3 s to cover the row (a slow simulator under the full suite), the check would pass when it should fail. Fix: give the negative check a window at least as long as the positive one, e.g. `UITestWait.nav` (`FitLog/FitLogUITests/SettingsScreenshotTests.swift`; review round 1, R1-R1-1, scored 4).

**Found 2026-11-19, Settings — safe confirmations and honest weight fields, slice 2 ((kp), (kq), (kr), (ks), (cb), (dj), (ku)) — the review**
- (ph) In the Settings Bar Weight field, any edit that ends back at the text already shown counts as a typed number and is saved, so the rounded display value replaces the precise saved one. Example: in kg with 20.41 kg saved, the user taps the field, deletes the "5" and types it again; the field reads "20.5" as before, but closing Settings writes 20.5 kg. In lbs, retyping "45" writes 20.4117 kg. The feature's decision 7 says a save needs a usable NEW number; this is a narrower form of the closed (kq) drift. No figure is computed from the bar weight, so nothing is lost (`FitLog/FitLog/Utilities/BarWeightField.swift`, `userTyped`; review round 1, R1-F1, scored 4). Owner: `docs/features/settings-export.md`.
- (pi) In `testEmptyBarField_hintIs45InLbs_and20InKg`, an assertion message claims "the empty entry was left as typed", but the assertion does not check that: `XCUIElement.placeholderValue` returns the placeholder whatever text the field holds, so a unit change that refilled the cleared field (say with "20.5") would still pass both placeholder checks and the final reopen check. The unit test `testUnusableEntries_saveNothing_andAUnitChangeLeavesThemAsTyped` (text == "") does pin the behaviour, so only the UI test's claim is wrong; the hint (P11) is properly guarded (`FitLog/FitLogUITests/BarWeightUnitFlipUITests.swift`; review round 1, R1-F2, scored 1). Owner: `docs/features/settings-export.md`.

**Found 2026-11-19, Settings — safe confirmations and honest weight fields, slice 3 ((kt)) — the review**
- (pj) The Body Weight field's comma rule (P12) is checked only in its logic type: `BodyWeightFieldTests.testComma_enablesLog_andLogs80Point5Kg` turns RED if `BarWeightField.usableNumber` stops accepting a comma or `canLog` stops using it, but no test types a comma on screen. If the view replaced `.disabled(!bodyWeight.canLog)` with a parse of its own, say `Double(bodyWeight.text) == nil`, a comma would leave Log disabled and every test would stay green; the UI test types only "180" (`FitLog/FitLog/Views/SettingsView.swift`, `FitLog/FitLogUITests/BodyWeightFieldUITests.swift`; review round 1, R1-F1, scored 3). Owner: `docs/features/settings-export.md`.
- (pk) A UI test's teardown taps the recorded Weight Unit segment to put the unit back but never checks that it ended up selected, so a tap that missed would leave the next suites in lbs and nothing would report it — against the review rule that a helper confirms its result. Two sites: `FitLog/FitLogUITests/BodyWeightFieldUITests.swift` (new in this slice) and slice 2's `FitLog/FitLogUITests/BarWeightUnitFlipUITests.swift`, which uses the same pattern (review round 1, R1-F3, scored 2). Owner: `docs/features/settings-export.md`.
- (pl) Two wording problems in `docs/features/settings-export.md`: in "Rules for changing it", the sentence "`logWeight()` takes its kilograms only from `BodyWeightField.takeKilogramsToLog()`; that the button's wiring does → the UI test above" is a fragment; and the parent Profile bullet still carries the Bar Weight details ("typed in the display unit and stored in kg as `barWeightKg` (default …), with the unit beside it") although Bar Weight now has its own sub-bullet — and since Body Weight also shows its unit beside it, "with the unit beside it" reads as if it covered both fields. Every factual claim is true of the code (review round 1, R1-F4, scored 1). Owner: `docs/features/settings-export.md`.

**Found 2026-11-19, the Settings redesign, slice 1 (the main screen, Body Weight, Developer Tools) — the reviews**
- (pm) The Apple Health row's tap behaviour does not come from `SettingsRowValues.health(...).isTappable`: the view switches on `health.accessState` itself and reads only `row.value`. So the unit test that proves P2's tappable states checks a value no view uses; a view change that made Unavailable or Reading… tappable, or Off untappable, would turn nothing RED (`FitLog/FitLog/Views/SettingsView.swift`, `FitLog/FitLog/Utilities/SettingsRowValues.swift`; review round 1, R1-F1, scored 2). Seen again 2026-11-20 (the Settings redesign, slice 3, review round 1, R1-F3, scored 2): the Undo Last Restore row's "None yet, not tappable" is proven only on `SettingsRowValues.undoLastRestore`'s value; no UI test opens the Backup and Restore screen without a seeded safety copy, so a view that ignored `row.isTappable` and always drew a button would turn nothing RED (`FitLog/FitLog/Views/SettingsBackupView.swift`). Owner: `docs/features/settings-export.md`.
- (pn) SE3's status line, inside `docs/features/settings-export.md`'s Locked decisions, still says the export's bare `try?` is at `SettingsView` ~:1197; after the move it is at about :923, and "Known issues" already says ~:923, so the two disagree. A Locked-section line: the operator's to change (review round 1, R1-F2, scored 2). Owner: `docs/features/settings-export.md`.
- (po) `docs/features/healthkit.md`'s denied-access lock status line (in its Locked decisions, not HK8) still says "the Settings card reads the same derivation"; Settings now has an "Apple Health" row. A Locked-section line: the operator's to change (review round 1, R1-F3, scored 2). Owner: `docs/features/healthkit.md`.
- (pp) The Not Connected and Off Apple Health rows are Buttons with a hand-drawn `Image(systemName: "chevron.right")` in their label; VoiceOver will likely read the symbol as part of the row ("…, Forward"), while the Connected row's system NavigationLink chevron is not read, so the three tappable states sound different (`FitLog/FitLog/Views/SettingsView.swift`; review round 1, R1-F5, scored 2). Owner: `docs/features/settings-export.md`.
- (pq) Three test names still describe the old cards: `testSettingsCardEmptyAndAdd` (`CustomExercisesScreenshotTests.swift`, now a row), `testFeedbackExportCard` (`FeedbackExportScreenshotTests.swift`, now a group on Developer Tools) and `testAgentKeySectionStates` (`AgentKeyScreenshotTests.swift`, now a group). The feature's decision 20 says a test whose premise changed is renamed and declared; what they check is unchanged, so this is cosmetic (review round 1, R1-F6, scored 2). Owner: `docs/features/settings-export.md`.
- (pr) No UI test reads the Health line of the Health and Privacy footnote on screen: decision 7's first line is pinned only through `SettingsRowValues.healthFootnote`, so the view could drop or swap that Text and nothing would turn RED; only the App Lock line is checked on screen (`FitLog/FitLog/Views/SettingsView.swift`; review round 1, R1-F7, scored 2). Owner: `docs/features/settings-export.md`.
- (ps) The UI tests' inline-menu pick (`pickSettingsMenuOption`) tries up to three times, and a pick that takes only on the second or third try passes, recorded only as an activity in the test log, which nobody reads in a passing run. A menu that never writes its setting still fails (P4), but one that drops a pick now and then is hidden — and the failure measured during the run (System not taken, cause unknown) has exactly that shape. Decide whether a later-try success should fail, or at least be reported outside the activity log; the Reader's choice not to count it as a P4 breach is on the run's flagged list (`FitLog/FitLogUITests/ScreenshotVisibility.swift`; review round 2, R2-F1, scored 6). Owner: `docs/features/settings-export.md`.
- (pt) In `pickSettingsMenuOption`, a menu item that disappears during the settle wait is not tapped-and-noted as the helper intends: every tap form resolves the element again, so XCUITest fails inside the helper with "no matches", and in the three suites with `continueAfterFailure = false` the test stops before the evidence note is written. The test still goes RED; only the evidence is lost (`FitLog/FitLogUITests/ScreenshotVisibility.swift`; review round 2, R2-F2, scored 2). Owner: `docs/features/settings-export.md`.
- (pu) `pickSettingsMenuOption`'s comment says each try taps a different way (the element, its centre, its left quarter); `item.tap()` normally taps the element's centre, so tries 1 and 2 usually tap the same point (`FitLog/FitLogUITests/ScreenshotVisibility.swift`; review round 2, R2-F3, scored 1). Owner: `docs/features/settings-export.md`.
- (pv) `testFeedbackExportCard` can pass while its picture cuts off the group it is named for: `bringOnSettingsScreen` returns once the Coach Feedback header is wholly on screen, usually in the lower half, and the checks that follow (`feedbackExportStats`, `feedbackExportButton`) test only `exists`, so a group whose button falls below the window's bottom edge still passes and `coach-feedback-01-settings-card-dark` shows part of it. HEAD had the same weakness (`FitLog/FitLogUITests/FeedbackExportScreenshotTests.swift`; review round 3, R3-F1, scored 6). Owner: `docs/features/settings-export.md`.
- (pw) A changed helper comment, repeated in `GoldenSetScreenshotTests.swift` and `FeedbackExportScreenshotTests.swift`, states as fact that a row below the fold is not in the tree XCUITest reads until the list is scrolled to it; that was not measured, and a List can keep a just-below-the-fold cell loaded. The code handles both cases; only the comment overstates (`FitLog/FitLogUITests/ScreenshotVisibility.swift`; review round 3, R3-F2, scored 1). Owner: `docs/features/settings-export.md`.
- (px) `openSettingsScreen` on a list already scrolled past its row: `bringOnSettingsScreen` first drags toward the end up to 24 times — the wrong way — before dragging back toward the top, up to about 48 drags. It still arrives or fails; no current caller reaches this path (`FitLog/FitLogUITests/ScreenshotVisibility.swift`; review round 3, R3-F3, scored 1). Owner: `docs/features/settings-export.md`.
- (py) `testBackupDataCardDark` and `testCoachUsageCardDark` end with `closeSettings()` while on a pushed page, which has no Done; the helper's `if done.waitForExistence(timeout: 2) { done.tap() }` skips quietly and the test ends with Settings open — harmless, since every test relaunches, but a helper step that does not confirm its result. `CoachDataScreenshotTests` goes back first (`FitLog/FitLogUITests/SettingsScreenshotTests.swift`; review round 3, R3-F4, scored 2). Owner: `docs/features/settings-export.md`.
- (pz) `settingsScreenTop` quietly falls back to the window's top edge when none of its five hardcoded screen titles gives a bar in the top half of the window; `isOnSettingsScreen` then counts an element under the Settings bar as on screen, and nothing fails or logs it. A renamed title, or a caller on a pushed screen not in the list (Routines, Custom Exercises, Readiness detail), would make every walk and bring-on-screen check there pass without checking. No current caller reaches it (`FitLog/FitLogUITests/ScreenshotVisibility.swift`; review round 4, R4-F1, scored 4). Owner: `docs/features/settings-export.md`.
- (qa) Two sentences of the changed `isOnSettingsScreen` comment cannot be confirmed from the tree: "the earlier version measured against the lowest bar of the whole tree" describes round-3 code that was never committed, and "in the same gate SettingsScreenshotTests found both headers and their pictures show them at the top" ties the committed pictures to the gate, though a capture run wrote them earlier (`FitLog/FitLogUITests/ScreenshotVisibility.swift`; review round 4, R4-F3, scored 1). Owner: `docs/features/settings-export.md`.
- (qb) `settingsScreenFacts` reads the window frame and the Settings bar's top again after `isOnSettingsScreen` has failed, so the failure message may not show the values that failed the check if a bar or the list was still moving. It gives the evidence, not the verdict (`FitLog/FitLogUITests/ScreenshotVisibility.swift`; review round 4, R4-F4, scored 2). Owner: `docs/features/settings-export.md`.

**Found 2026-11-20, the Settings redesign, slice 2 (the Coach screen) — the review**
- (qc) The blocked-command redirect strings in `Agent/WriteCommand.swift` (~:120–128) name Settings paths that no longer exist: "Settings → Coach Usage → Monthly limit" (now Settings → Coach → Usage) and "Settings → Coach Data → Delete All Coach Data" (now Settings → Coach → Data); slice 1 had already left "Settings → Security → App Lock" and the two "Settings → On This Device → …" paths stale in the same place. No user sees them today — (ak): no production path delivers a redirect string to the model — and the file is outside the feature's fence (`FitLog/FitLog/Agent/WriteCommand.swift`; review round 1, R1-F2, scored 2). Owner: `docs/features/agent-layer.md`.
- (qd) No test opens the Clear Conversation confirmation. Decision 11 keeps it a confirmation dialog, unchanged — "Clear conversation?", its message, Clear and Cancel — and this slice moved it from the card's VStack to the button in the List row; if it were dropped, turned into an alert, or its message changed, every test would stay green. HEAD had the same gap (`testClearConversationRow` deliberately does not open it) (`FitLog/FitLog/Views/SettingsCoachView.swift`; review round 1, R1-F3, scored 3). Owner: `docs/features/settings-export.md`.
- (qe) The new Coach-screen UI test checks that the Usage, Memory and Conversation footnotes exist, not which group they sit under, so a footnote moved to another group on the same screen would still pass. P7 asks only that the footnote is on the screen (`FitLog/FitLogUITests/SettingsCoachScreenUITests.swift`; review round 1, R1-F4, scored 2). Seen again 2026-11-20 (the Settings redesign, slice 3, review round 1, R1-F4, scored 1): the Backup and Restore screen's test finds each footnote's exact text anywhere on the screen, not under its own group, so a Back Up footnote moved under Restore (or the reverse) would still pass; a changed wording still turns it RED (`FitLog/FitLogUITests/SettingsBackupScreenUITests.swift`). Owner: `docs/features/settings-export.md`.
- (qf) A few doc and comment texts still use the old card name "Coach Usage": the "Does not own" bullet of `docs/features/settings-export.md` ("Coach Usage and Coach Spend → agent-layer.md "Consent and spend"" — it points to the right mechanism, so wording only), and comments that name the Settings "Coach Usage" card at `FitLog/FitLog/Utilities/UITestSeed.swift:186` and `FitLog/FitLog/Utilities/UserDefaultsKeys.swift:36` (review round 1, R1-F5, scored 1). Owner: `docs/features/settings-export.md`.

**Found 2026-11-20, the Settings redesign, slice 3 (the Backup and Restore screen) — the reviews and the Writer**
- (qg) P11's wiring is unguarded. `SettingsBackupActionsTests` proves each of the four actions reports once, only on success, and that `barWeightReload(for:)` reloads a field; but nothing turns RED if `SettingsView` passes another closure (e.g. `{}`) as `onDataReplaced`, or if `SettingsBackupView` calls `BackupService` directly and skips its `actions`. Either way the old typed bar would be written back over a restored one when Settings closes. The doc records this as NO GUARD; the live code is correct today (`FitLog/FitLog/Views/SettingsView.swift`, `FitLog/FitLog/Views/SettingsBackupView.swift`; review round 1, R1-F2, scored 5). Owner: `docs/features/settings-export.md`.
- (qh) The six result alerts ("Restore Complete", "Restore Failed", "Finish Your Workout First", "Backed Up to iCloud", "iCloud Backup Failed", "No iCloud Backup Found") sit on Settings' `NavigationStack`, while the confirmations and the one file importer sit on the Backup and Restore screen's list, so SwiftUI might not present a result alert while the view below is still dismissing its own. The undo path is proven by `testUndoLastRestoreAlert_cancelRunsNothing_undoRunsTheUndo` (it sees "Restore Complete"); after the system file picker — Restore from a File — no test can show the result alert appears (`FitLog/FitLog/Views/SettingsBackupAlerts.swift`, `FitLog/FitLog/Views/SettingsBackupView.swift`; the Writer's finding, round 2, W2-F1, scored 6). Since 2026-11-21 (iCloud backup you can watch finish, slice 2, 9b161de) "Backed Up to iCloud" is gone: the iCloud backup's success shows in its row, so five result alerts remain. Owner: `docs/features/settings-export.md`.
- (qi) A unit-test doc comment names the old owner of the entry-point check: `FitLogTests/BackupRestoreAllOrNothingTests.swift` ~:1108 says "`SettingsView.restoreAllowed()` calls exactly this", but `restoreAllowed()` now lives in `SettingsBackupView`. The same pattern as (dh), at a site (dh) does not list. Comment-only (review round 2, R2-F1, scored 1). Owner: `docs/features/settings-export.md`.

**Found 2026-11-20, the Settings redesign — the operator's phone test**
- (qj) The operator answered "later" to the phone check "On Backup and Restore, read the three groups and their footnotes: it is clear which rows back up, which replace your data, and which only add — whether the words make sense is yours to judge" (2026-11-20), in his words: "Okay, so backup and restore, everything is working fine. My one request was, and maybe once we commit this change, we can take it after that, deleting this add workout, add from backup file completely from the setting. We don't need that. And when we delete that, like, and remove the code, remove the test cases, everything, so that we don't keep any residue inside the application. That is what I'm thinking. Let me know what you think." His request: after this feature is committed, remove "Add from a Backup File" (the Add Workouts group) from Settings completely — its code and its tests, with no residue left in the app. Not designed yet: it needs its own feature file from the design session. Facts for that design: the import-merge path is in `FitLog/FitLog/Views/SettingsBackupView.swift`, `FitLog/FitLog/Utilities/SettingsBackupActions.swift` and `FitLog/FitLog/Repository/BackupService.swift` (schema-coupled — the backup + migration-sim ritual applies); SE4 (LOCKED) names the `.importMerge` mode of the one `.fileImporter`; tests reference it in `FitLogTests/BackupFormatTests.swift`, `BackupCouplingGuardTests.swift`, `BodyweightMigrationTests.swift`, `SettingsBackupActionsTests.swift` and `FitLogUITests/SettingsBackupScreenUITests.swift`. The device sign-off check stays open until this is settled. An operator request, not a review finding: unscored. Owner: `docs/features/settings-export.md`.

**Found 2026-11-21, iCloud backup you can watch finish, slice 2 (the Back Up to iCloud row's states) — the review and the plants**
- (qk) Two watches of the Back Up to iCloud row can overlap, and the old one stops the shared percent query the new one relies on. If the Backup and Restore screen is closed and quickly opened again, the old `.task`'s `defer { seams.stopWatching() }` can run after the new task's `startWatching()`. The new start did nothing because the query was still running, and the old stop then drops it; the new watch never starts it again, so the row shows "Uploading…" with no percentage until the screen is reopened. `start`/`stop` keep no count of watchers (`FitLog/FitLog/Utilities/ICloudBackupRowModel.swift` `watch()`, `FitLog/FitLog/Repository/ICloudBackupPercentQuery.swift`; review round 1, R1-F1, scored 4). Owner: `docs/features/settings-export.md`.
- (ql) Some network errors still count as an upload failure. Since slice 4 (fix round 1, 47820b3) seven offline or network errors count as no internet, alone or wrapped at any depth, and a remembered upload failure clears once iOS reports the copy fully uploaded — what this follow-up first described (two exact codes only; wrapped errors, `NSURLErrorNetworkConnectionLost` and `NSURLErrorTimedOut` counted as failures; a failure that outlived the upload) is fixed. Still counted as the general upload failure: `NSURLErrorDomain` CannotConnectToHost (-1004), CannotFindHost (-1003), DNSLookupFailed (-1006), DataNotAllowed (-1020) and InternationalRoamingOff (-1018); `NSPOSIXErrorDomain` ENETDOWN and ENETUNREACH; and "CKErrorDomain" ServiceUnavailable (6), CloudKit's own "server not available". If iOS reports one of these offline, the row shows the orange "The backup couldn't upload. Please try again later." instead of "Waiting to upload", until the copy uploads. Phone check 3 was signed off on the operator's phone on 2026-11-21, on the fixed build: "On the fixed build, Airplane Mode shows Waiting to upload, not the orange error; back online it uploads and shows the date." Which error iOS reported there was not logged ((qz)); the codes listed above are still counted as an upload failure. The set of seven is flagged for the operator (`FitLog/FitLog/Repository/ICloudBackup.swift` `uploadFailure(from:)`, `isOfflineOrNetwork(_:)`; first found in slice 2's review round 1, R1-F2, scored 6; the new sites in slice 4's review round 1, R1-F-1, scored 6). Owner: `docs/features/settings-export.md`.
- (qm) The live reading may not show the copy's state on another iPhone or after a reinstall (decision 4). With an old-style `.FitLogBackup.fitlogbackup.icloud` placeholder, the presence check is true but the resource values are read on the real URL, which does not exist. That read throws, the reading becomes unavailable, and the status line disappears. Separately, before iCloud has synced the folder's metadata, a copy that is only in iCloud may not be listed on the phone yet and reads as "Not backed up yet". Only a real device can answer it; the doc records the live reading as NO GUARD (`FitLog/FitLog/Repository/ICloudBackup.swift` `liveCopyState(percentUploaded:)`; review round 1, R1-F3, scored 6). Since 2026-11-28 (d9a8ddb, settings-backup-row-always-value, slice 2) the first case also shows on the main Settings screen: while the reading is unavailable, the Back Up to iCloud row's status line disappears and the main screen's Backup and Restore row reads "Unavailable" (in grey), until the next backup replaces the copy — see (tq). What this follow-up asks is unchanged; it stays open. Owner: `docs/features/settings-export.md`.
- (qn) Right after the write, the first reading may still see the replaced copy's "uploaded" flag. The model awaits the upload and reads at once, so if iOS reports the new copy as uploaded before it has uploaded, the tick and "Last backed up" show early. This is the smaller bet of decision 7; it is either never or every backup, and only phone check 1 can say which. Phone check 1 was signed off on the operator's phone on 2026-11-21, on the fixed build: "On the fixed build, Back Up to iCloud showed Preparing…, the progress bar, the tick, then Last backed up: Today." (`FitLog/FitLog/Utilities/ICloudBackupRowModel.swift` `backUp(_:)`, `refresh()`; review round 1, R1-F4, unscored — for the operator). Owner: `docs/features/settings-export.md`.
- (qo) The awaited upload survives leaving the screen. If the user backs up, leaves the Backup and Restore screen (Settings still open) and comes back after the upload finished, the first uploaded reading shows the 3-second "Backed up" tick before the date. Decision 3 says the row shows the copy's state at that moment (`FitLog/FitLog/Utilities/ICloudBackupRowModel.swift` `awaitingUpload`; review round 1, R1-F5, scored 3). Seen again 2026-11-21 (automatic iCloud backup, slice 1, review round 1, R1-F2, scored 6): since the row's model is the app's one model (`ICloudBackupRowModel.shared`, a57140d), `awaitingUpload` also outlives the Settings sheet. Back up, close Settings while the copy is still uploading, and reopen Settings minutes or days later in the same app process: the first fully uploaded reading shows the 3-second "Backed up" tick, and the main screen's Backup and Restore row shows no value during it, instead of going straight to the date. Before, a new sheet built a new model with no awaited upload. Neither the doc's Known issues nor its description of the tick mentions it (`FitLog/FitLog/Utilities/ICloudBackupRowModel.swift` `awaitingUpload`, `FitLog/FitLog/Views/SettingsView.swift`). Since 2026-11-27 (4d47ae4, settings-backup-row-busy-value, slice 1) the main screen's Backup and Restore row shows the copy's own date during the tick, so the clause "shows no value during it" no longer holds; only the rest of (qo) remains: the awaited upload still outlives the Backup and Restore screen and the Settings sheet, so the Back Up to iCloud row shows the 3-second "Backed up" tick before the date, and the doc still does not mention it. Owner: `docs/features/settings-export.md`.
- (qp) While uploading with no percentage, the row draws a determinate progress bar at value 0. An empty bar can read as "nothing uploaded" instead of "uploading" (`FitLog/FitLog/Views/SettingsICloudBackUpRow.swift`; review round 1, R1-F6, scored 3). Owner: `docs/features/settings-export.md`.
- (qr) The signed-out "no status line" check of P9 has not been seen to fail. The plant p9-status-signed-out (`ICloudBackupRow.state(for:)` returning `.notBackedUp` for `.unavailable`) and its substitute stayed green in `SettingsBackupScreenUITests.testBackupScreen_threeGroupsInOrder_theirRows_theFootnotes_andTheSignedOutICloudRows`. `ICloudBackupRowModel.refresh()` sets `.unavailable` for an unavailable reading (`.iCloudOff` if signed out meanwhile) before it calls `state(for:)`, and `state(for:)` also gives `.unavailable` for it, so the two hold the same rule, and a break at either one alone may leave the row correct. The test does assert that there is no status line; what is missing is a plant at a site that test can catch, such as the view or the model's own guard. The unit test `testNotAvailable_showsNothing_evenWithARememberedFailure` covers the model's guard, but no plant was run against it (`FitLog/FitLog/Utilities/ICloudBackupRow.swift`, `FitLog/FitLog/Utilities/ICloudBackupRowModel.swift`; the plant record, slice 2; the Lead's score, how often 1 × how bad 3 = 3). State names brought in line 2026-11-28 (539a340, settings-backup-row-always-value, slice 1): the state `.hidden` no longer exists — `ICloudBackupRow.state(for:)` and `ICloudBackupRowModel.refresh()` both now give `.unavailable` for an unusable reading. What this follow-up asks for is unchanged. Owner: `docs/features/settings-export.md`.

**Found 2026-11-30, uitest-lost-tap-sent-again, slice 2 (the Settings row tap is sent again and every later tap says so) — the review**
- (vu) FitLog/FitLogUITests/ScreenshotVisibility.swift — The `TAP SENT AGAIN:` lines no longer mean one line per call, but the doc comment of `tapUntilTaken` (:826-827) still says they do. `pickSettingsMenuOption` can now write up to four such lines in a single call: one from `noteMenuShownBySecondTap` on each of its three tries (whenever the row needed its second, right-edge tap) plus the final 'took on try N' line. `tapUntilTaken` writes at most one line per call. When the Workshop builds the count (DECISION 6), the same lost tap will count up to four times from a Settings menu and once from a choice or row tap. That inflates the 'how often is a tap lost' figure, and the two doc comments describe the counted words differently. Test-only; no user data involved. (score 4)
- (vv) FitLog/FitLogUITests/ScreenshotVisibility.swift — `openSettingsScreen` now taps the row again after 2 s of no change. If the first tap was only slow and the push starts in the short gap between XCUITest finding the row and sending the second tap, that tap can land on whatever sits at the row's position on the incoming screen. For example, a row on 'Backup and Restore' such as 'Restore from a File' could open the file picker, and the next step of the test would then fail. In the more likely case the row is gone or can't be tapped, and the test fails with an XCUITest tap error instead of the helper's own message. It only happens to a slow first tap, inside a gap of milliseconds, in the simulator, so it is test flakiness, not data. (score 2)
- (vw) FitLog/FitLogUITests/ScreenshotVisibility.swift — The `reading` for `openSettingsScreen` includes `row.isHittable`, which is taken before the first tap. If hittability flickers on its own (for example the list still settling after the drags in `bringOnSettingsScreen`, or a transient bar), the helper treats the flicker as 'the screen changed'. It then sends no further tap, and if the app really did drop the tap, the test fails with the misleading 'TAP TAKEN, OTHER ANSWER' instead of being retried or saying 'TAP NOT TAKEN'. Pass and fail are never worse than the old single tap; only the label and the lost retry suffer. (score 2)

**Found 2026-11-30, uitest-lost-tap-sent-again (the feature's own follow-ups, recorded with slice 2)**
- (vx) The cause of the lost tap is not known. In a whole-suite run the app does not complete one tap in about one run of five (measured by the Workshop, 2026-11-30); the feature "uitest-lost-tap-sent-again" (40e6b4e, 026a66a) sends such a tap again but does not find why. Open questions: why does the app not complete the touch? Is the system's segmented control more open to it than other controls? Can a finger on the phone meet it? Every case so far is a test's tap on a simulator copy in a whole-suite run. Unscored — for the operator.
- (vy) The taps left as one tap: the gear tap of `openSettingsFromToday`, the back tap of `goBackToSettings` (both in `FitLog/FitLogUITests/ScreenshotVisibility.swift`), and every tap that acts each time it lands (`docs/decisions.md` 2026-11-30, uitest-lost-tap-sent-again, DECISION (5)). Whether a navigation tap among them gets `tapUntilTaken` is the operator's later decision, when a loss is measured there. Unscored — for the operator.

**Found 2026-11-30, uitest-lost-tap-sent-again, slice 1 (a choice tap the app did not take is sent again) — the review**
- (vs) FitLog/FitLogUITests/ScreenshotVisibility.swift — `tapUntilTaken` / `tapChoice` now let the seven changed call sites pass when the app drops the first tap (or the first two) on the Working/Warmup or BW/Added/Assisted picker. If the app itself really ignored a first tap (something a user would notice as a control that doesn't respond), these tests would no longer fail. They would only write a `TAP SENT AGAIN:` activity line. The comment says those words "are counted", but nothing in the repository counts them: no script, gate step or doc mentions them. Unless the Workshop's own tooling outside the repo reads that line, the signal is lost. No user data is involved; this only affects test strength. (score 4: how often 2 × how bad 2) — The Workshop builds the count after the merge, by the operator's decision of 2026-11-30 (`docs/decisions.md` 2026-11-30, uitest-lost-tap-sent-again, DECISION (6)).
- (vt) FitLog/FitLogUITests/ScreenshotVisibility.swift — The new rule for test writers lives only in a code comment, and no file in docs/ records it yet. The rule: use the resend helper only where a second tap can't do harm, and never on Log Set, Delete, Update, Save, a switch, a weekday chip or a thumb. Every other shared UI-test helper is listed in docs/features/settings-export.md (lines ~1503-1510), but this one is not, and neither is the rule that limits it. A later builder who skips the comment could wrap a tap that acts each time it lands, and a slow first tap would then act twice in a test. This is a test-only effect, and no current caller does it. It may be meant for the decisions.md entry written at commit. (score 2: how often 1 × how bad 2) — `docs/decisions.md` 2026-11-30 (uitest-lost-tap-sent-again, DECISION (1) and (5)) now records the decision behind the rule; no docs/ file lists the helper or the rule yet, and `docs/features/**` is outside this feature's fence.

**Found 2026-11-30, uitest-settings-look-first-waits, slice 3 (SettingsScreenshotTests waits through the look-first pair; the stays can be counted) — the gate**
- (vr) A flaky test: gate 4 of this run failed on `FitLogUITests/FinishWorkoutChipsUITests/testChips_countWarmups_fromEachExercisesOwnSets` ("step 5 (Squat working set 1): 'Working' is selected after the tap"), a logger test this feature did not touch; it passed alone; the operator accepted question q2, and the same tree's next completed gate passed (a flaky pass). The class `FinishWorkoutChipsUITests` failed again, as in (um) and (ve). Unscored — for the operator. Since 2026-11-30 (40e6b4e, uitest-lost-tap-sent-again, slice 1) the lost tap of `FinishWorkoutChipsUITests` is sent again by the feature "uitest-lost-tap-sent-again"; the cause is not found.

**Found 2026-11-30, uitest-settings-look-first-waits, slice 3 (SettingsScreenshotTests waits through the look-first pair; the stays can be counted) — the review**
- (vp) FitLog/FitLogUITests/SettingsScreenshotTests.swift — In `openBackupScreen`, the three waits that used to sit between pushing Backup and Restore and the picture (button, footnote, Automatic Backup switch at lines 674/678/681) now return at once. Each old wait took about one second, about three seconds in all. In `testBackupWaitingToUploadDark` (settings-15), `testBackupFailedDark` (settings-16) and `testBackupLastBackedUpDark` (settings-14), the only wait left between the push and `shot(...)` is a `settingsPoll`. It returns at once when the status already reads right, and the checks after it test only up-and-down containment (`isOnSettingsScreen`). This matches DECISION (2) as written: the last wait before those pictures is a poll, not a raw XCTest wait, so there is no raw call to keep. But these pictures now have the least settle time in the class. XCTest's idle wait before each query makes a mid-push picture unlikely. This is the slice-1 settle-time concern (vj), applied here to the picture tests. (score 4)
- (vq) FitLog/FitLogUITests/SettingsScreenshotTests.swift — `closeSettingsIn` now taps Done at once (`done.appears(within: 2)`), with no one-second pause first, and nothing checks that the sheet actually closed. In `testDarkModePersistence`, `closeSettingsIn(app2)` comes straight after `pickSettingsMenuOption("System")` and `settingsRowValue`. A Done tap that lands while the menu is still closing can be lost without anyone noticing. The test ends there, so no assertion or picture is affected, and the line-61 `closeSettings()` comes after a settled screen (`sleep(1)`, assertions, a shot). At most a Settings sheet left open at the end of a test. (score 1)

**Found 2026-11-30, uitest-settings-look-first-waits, slice 3 (SettingsScreenshotTests waits through the look-first pair; the stays can be counted) — the feature file**
- (vo) The UI-test classes outside the seven Settings-side ones (SettingsScreenshotTests, BarWeightUnitFlipUITests, SettingsBackupScreenUITests, SettingsMainScreenUITests, BodyWeightFieldUITests, SettingsConfirmAlertUITests, SettingsCoachScreenUITests) still call XCTest's raw existence waits, which make their first check about one second after the call (the Workshop's measurement, 2026-11-30: 1,416 such waits in one gate, 482 of them in the seven); whether they change to the shared look-first pair `appears(within:)` / `disappears(within:)` is the operator's later decision, on measured figures.

**Found 2026-11-30, uitest-settings-look-first-waits, slice 2 (the six Settings classes without pictures wait through the look-first pair) — the review**
- (vl) FitLog/FitLogUITests/ScreenshotVisibility.swift — The disappear half of follow-up (vj). `disappears(within:)` returns at once when `exists` is already false. After a Done tap or a swipe down (BarWeightUnitFlipUITests closeSettings/swipeSettingsDown, SettingsBackupScreenUITests:166-168 and :209-213, SettingsMainScreenUITests:159-160), the next step, such as `openSettingsFromToday` tapping the gear, can now run while the sheet is still animating away. Before, `waitForNonExistence`'s roughly one-second first check also gave the screen time to settle. XCTest's own wait-for-idle before each tap makes this unlikely. At worst it is an occasional flaky UI test, never wrong app behaviour. Follow-up only. (score 2)
- (vm) FitLog/FitLogUITests/ScreenshotVisibility.swift — The new 'wait until the row can be tapped' check in `pickSettingsMenuOption` runs again on retries 2 and 3. That can turn the retry path into a hard failure. The three tries exist for a measured, unexplained case where a pick did not take (2026-11-19). If try 1 opened the menu but never found a tappable item, the menu can still be open on try 2, covering the row. Before this change, `row.tap()` still fired: XCTest taps at the row's position, which closes the open menu, and then the right-edge tap opened it again. Now the guard waits the full 8 s for the row to become tappable and fails the test with 'the row never became tappable', so tries 2 and 3 never run. The same guard in `openSettingsMenu` (line 759) has one try only, so the effect there is smaller. This is test-only: at most an occasional flaky or misleadingly worded UI-test failure. The app is not affected. (score 4) — The operator decided to keep the check as built (2026-11-30).
- (vn) FitLog/FitLogUITests/ScreenshotVisibility.swift — This slice adds a second fix for the removed one-second pause that the feature's decisions do not name. The operator's DECISION (3) for 'uitest-settings-look-first-waits' (docs/decisions.md 2026-11-30) says the ONE real reliance on the pause is the Bar Weight field following a unit pick, and that it gets its own check in `BarWeightUnitFlipUITests.pickUnit`. The build does that. It also adds a wait for the row to become tappable, with a new failure message, to two shared helpers: `pickSettingsMenuOption` and `openSettingsMenu`. Both helpers are also used by `SettingsScreenshotTests` (lines 52, 96, 424), which DECISION (1)/slices assign to slice 3. The doc comments say why ('the look-first waits no longer give the sheet a one-second pause before the tap'), but the decision text and the slice-2 scope ('the disappear wait, six Settings classes, pickUnit') do not cover it. The commit's decisions.md entry should record it, or the operator should confirm it. Behaviour is unchanged whenever the row can already be tapped. (score 4) — The operator decided to keep the check as built (2026-11-30).

**Found 2026-11-30, uitest-settings-look-first-waits, slice 1 (the Settings UI tests' shared appear wait looks at the screen first) — the review**
- (vj) FitLog/FitLogUITests/ScreenshotVisibility.swift — Each Settings helper (openSettingsFromToday, openSettingsScreen, goBackToSettings, settingsRowValue, pickSettingsMenuOption, setSettingsSwitch, openSettingsMenu) now returns as soon as the navigation bar or row exists. The old wait made its first check about 1 s later, and that delay also worked as a settle time, which is now gone. A next step that does not wait for the screen to settle could act while the push or sheet is still animating. I checked every place where one of these helpers comes just before a `shot(...)`: each has another wait or a full-visibility check in between (e.g. SettingsScreenshotTests.swift:27-32 goes through assertTopOfMainScreen, and AgentMemoryScreenshotTests.swift:29-33 waits for the nav bar and a row). Taps also go through XCTest's own idle wait. So the risk is at most an occasional flaky UI test, never wrong app behaviour. Follow-up only. (score 2)
- (vk) FitLog/FitLogUITests/ScreenshotVisibility.swift — The new doc comment sets a rule for how tests are written: 'A new wait in a UI test uses this pair', with three named exceptions. The rule lives only in this test-file comment. No docs file or CLAUDE.md mentions it (a grep for appears(within / look first / UITestWait in *.md finds only the older 2026-09-18 timeout entry in docs/decisions.md). The comment also says 'this pair', but only the appear half exists. The comment admits this ('the disappear half comes with its first uses'), but a reader is pointed to a helper that isn't there yet. Documentation only; follow-up. (score 2)

**Found 2026-11-29, history-edit-finished-workout, slice 7 (the History row follows an edit of its workout with no relaunch) — the review and the plants**
- (vh) FitLog/FitLog/Views/SessionRow.swift — Each SessionRow now owns a live @Query of WorkoutSet filtered by sessionID, and `WorkoutSet.sessionID` has no index. In History, the lazy part of the list is only the period groups: each "LLLL yyyy" group is a plain VStack, so every row of a visible group is built. Today's Earlier section builds up to 4 rows. Once those rows exist (TabView keeps History alive after a visit), every save of any WorkoutSet, such as each Log tap in the logger, makes every row's query fetch again, each one a scan of the sets table. Before this change a row fetched only when it redrew. For a user with a long history this means a few dozen small unindexed fetches on the main thread per save: possible lag, no wrong figure, no data at risk. A follow-up, not a fix. (score 4)
- (vi) A plant came back NOT RED: S7-P17a — putting back the row's old reading of its sets (one-off repository fetches, no query) — the P17 test still passed with the old code, so the History row may already have followed an edit through Observation of the repository's fetched sets, and the new per-session query may not have been strictly needed (the feature said to add it "if the test shows it is needed"). P17 has counted RED plants (a row frozen at the old volume, a row frozen at the old count). The query is kept: it changes no text and makes inserts and deletes certain. A note, unscored — for the operator.

**Found 2026-11-29, history-edit-finished-workout, slice 6 (adding a forgotten set to a finished workout) — the feature file, the review, the gate, the plants and the writer's note**
- (va) `.claude/agents/ui-reviewer.md` must follow HI8 and HI9 (`docs/features/history.md`): the session detail's plain view has no control that changes anything; a finished workout changes only in the edit mode, entered with "Edit" and left with "Done"; an edit never moves a workout in time; the exercise card's trash shows only in edit mode. CLAUDE.md ("UI-review checklist ownership") asks for the agent's checklist to follow a changed lock. A manual slice: the Runner does not change `.claude/`. From the feature file. Owner: `.claude/agents/ui-reviewer.md`.
- (vb) FitLog/FitLog/Views/SessionDetailSetSheet.swift — A very fast double tap on "Add" might log two sets. `add()` calls `dismiss()` after a successful `logSet`, but the button is not disabled while the sheet animates away. If a second tap gets through before the sheet stops taking touches, it builds a second set from the same, now out-of-date, `sessionSets`, so both sets get the same `orderIndex`. I did not confirm this: UIKit usually ignores touches during a sheet's dismiss animation, and `update()` and the logger use the same pattern. If it does happen, the extra row shows in the card and can be deleted. (score 3)
- (vc) FitLog/FitLog/Utilities/FinishedWorkoutEditDraft.swift — A doc comment is now out of date. It still calls `init(addingAfter:…)` "Add (a later slice)", but this slice uses it from the Add Set sheet. The file is not changed by this slice. Comment only. (score 1)
- (vd) docs/features/history.md — The doc names two pictures that are not in the tree yet: `history-11-detail-edit-mode-dark.png` (line 123) and `history-15-add-set-sheet-dark.png` (line 194). Both are taken by `SessionDetailAddSetUITests`, so /capture should create them before the gate. Until then the doc points at missing files. (score 1) At the commit (ac7aeda) both `history-11-detail-edit-mode-dark.png` and `history-15-add-set-sheet-dark.png` are in the tree.
- (ve) A flaky test, the second in this run: gate 7 FAILED on `FitLogUITests/FinishWorkoutChipsUITests/testChips_standInFirstLoggedOrder_warmupsCounted` (gate 4 failed on `testChips_countWarmups_fromEachExercisesOwnSets`, the same class — (um)); the operator accepted question q3, and the same tree's next gate passed. The class `FinishWorkoutChipsUITests` is flaky and worth its own look (see (um), slice 4). Unscored — for the operator. Since 2026-11-30 (40e6b4e, uitest-lost-tap-sent-again, slice 1) the lost tap of `FinishWorkoutChipsUITests` is sent again by the feature "uitest-lost-tap-sent-again"; the cause is not found.
- (vf) A plant came back NOT RED: S6-P16b (re-inserting the failed new set in the sheet's catch) — every test passed with it in place, most likely because SwiftData does not bring back a model deleted before its first save. P16 has its counted RED plant (the sheet closing on a failed Add). A note, unscored — for the operator.
- (vg) A stale comment: `Utilities/FinishedWorkoutEditDraft.swift` still says `init(addingAfter:)` is for "Add (a later slice)"; the Add Set sheet now uses it. The same matter as (vc), from the writer. How often 1 × how bad 1 = 1.

**Found 2026-11-29, history-edit-finished-workout, slice 5 (deleting one set of a finished workout) — the review, the operator's answer and the notes**
- (ur) FitLog/FitLog/Views/SessionDetailSetRow.swift — The new set trash is only as big as a .subheadline SF Symbol (about 17×19 pt). It has no frame or contentShape, so the tap target is well under 44 pt. A missed tap does nothing, or lands on the row button beside it (which has a Rectangle contentShape) and opens the Edit Set sheet. That is harmless but annoying, and nothing is lost: every delete still asks for confirmation. The card trash uses the same pattern. (score 6)
- (us) docs/features/history.md — The doc names the picture screenshots/history/history-14-delete-set-dialog-dark.png, but that file is not in the tree, tracked or untracked. The UI test only saves an XCTAttachment named history-14-delete-set-dialog-dark. The PNG has to be pulled out by /capture before the gate, as history-12 and history-13 were in slice 4. Until then, the doc points to a missing file. (score 2) At the commit (405025f) `history-14-delete-set-dialog-dark.png` is in the tree.
- (ut) FitLog/FitLog/Views/SessionDetailView.swift — Tapping a SET's trash on the only set of a variation sends the user to the card's "Delete Exercise?" dialog, which deletes the variation's note and its voice recording too (HI4). The message reads "Delete {variation}? This removes its 1 set." (or "This removes 1 set.") and never mentions the note or recording. A user who meant to remove one set can lose a note and recording that the dialog didn't name. The routing is what the docs and the feature describe, and the user does confirm deleting the exercise, so this is a wording follow-up for the operator, not a bug in the build. (score 6) The same matter as (uw).
- (uu) FitLog/FitLog/Views/SessionDetailSetRow.swift — The new set trash is a bare `.subheadline` SF Symbol with `.buttonStyle(.plain)` and no frame or contentShape. Its tap target is about 17 pt, well under the 44 pt guideline, and it sits 10 pt from the row button's pencil. A tap meant for one control can land on the other. This loses no data: a stray trash tap only opens a confirmation, and a stray row tap only opens the Edit Set sheet, which Cancel closes. It is still an annoyance on every edit-mode visit. (score 6) The same matter as (ur), from a second review.
- (uv) docs/features/history.md — The doc names the picture `screenshots/history/history-14-delete-set-dialog-dark.png` (from `SessionDetailDeleteSetUITests`), but that file is not in the tree yet: it is neither tracked nor untracked. Presumably /capture will produce it before the gate, as in slice 4. If that step is skipped, the doc points at a missing picture. (score 2) The same matter as (us), from a second review; at the commit (405025f) the picture is in the tree.
- (uw) The review's blocking design finding R5-2:F3, ACCEPTED by the operator (question q2, 2026-11-29): when a set is the only one of its variation, its trash leads to today's "Delete Exercise?", whose message ("Delete {variation}? This removes its 1 set.") does not mention that the variation's note and voice recording go too (HI4) — as approved in the design (decision 8, P14). A possible later wording change to that dialog's message is for the operator; any new wording needs his approval. Unscored — for the operator.
- (ux) On the pinned simulator iOS draws the "Delete Set?" confirmation dialog as a popover anchored near the top of the screen — the picture `history-14-delete-set-dialog-dark` shows it pointing at the header, not at the set's trash — and does not draw its "Cancel" button; the same as today's "Delete Exercise?" and the logger's finish dialog. The UI test dismisses it by tapping outside. Where the popover points is cosmetic; for the operator, to judge on the phone. How often 10 × how bad 1 = 10. Judged good on the operator's iPhone, 2026-11-29 — the run's extra phone item at the feature's phone test (where the "Delete Set?" question appears, and how to cancel it).
- (uy) `docs/features/logger.md` "Failures" names `SessionDetailEditSetUITests` as a second user of the fail-once seam, but not `SessionDetailDeleteSetUITests` (`-uitestFailFirstSetDelete`). A stale doc line. How often 1 × how bad 1 = 1.
- (uz) `Views/ActiveWorkoutSetWrites.swift`'s header likewise does not name `SessionDetailDeleteSetUITests` (`-uitestFailFirstSetDelete`) as a user of the fail-once seam; it extends (up). A stale comment. How often 1 × how bad 1 = 1.

**Found 2026-11-29, history-edit-finished-workout, slice 4 (editing one set of a finished workout) — the review, the gate, the writer's note and the plants**
- (uj) FitLog/FitLog/Utilities/FinishedWorkoutEditDraft.swift — Once `loadTouched` is set it never goes back, even when the user puts the load back to the value it started at (weight +0.5 then −0.5, retyping the shown value after a different one, or Added → Assisted → back to the starting mode). Update then stores the load worked out from the rounded display figure, not the original kg. Example: 61.2 kg shown as 135 lbs is stored as 61.235 kg. The figure on screen stays the same, but volume and e1RM shift by a fraction of a kilogram. This is the logger's rounding, so it is no worse than a fresh log. (score 4)
- (uk) FitLog/FitLog/Views/SessionDetailSetRow.swift — In edit mode VoiceOver reads each set row only as "Edit set n". The row's notation, warm-up tag and RIR are replaced, so a VoiceOver user can't tell which set they are about to edit from its values. In the sheet, the − / + buttons for weight, stack and reps have no label, so VoiceOver can't tell them apart, and the selected RIR chip has no selected trait. The doc describes "Edit set {n}" as the intended VoiceOver reading; this finding is about the values that are lost, not about the approved text. (score 4)
- (ul) docs/features/history.md — The doc names the pictures `screenshots/history/history-12-edit-set-sheet-barbell-dark.png` and `history-13-edit-set-sheet-bodyweight-dark.png`, but neither file is in the tree yet. The UI tests only attach them, so the doc points at files that don't exist until /capture runs. (score 1) At the commit (927fd57) both `history-12-edit-set-sheet-barbell-dark.png` and `history-13-edit-set-sheet-bodyweight-dark.png` are in the tree.
- (um) A flaky test: gate 4 of this run failed on `FitLogUITests/FinishWorkoutChipsUITests/testChips_countWarmups_fromEachExercisesOwnSets`, a logger test this slice did not touch; the operator accepted the engine's question q1, and the same tree's next gate passed (a flaky pass). Worth a look at that test's timing. Unscored — for the operator. Since 2026-11-30 (40e6b4e, uitest-lost-tap-sent-again, slice 1) the lost tap of `FinishWorkoutChipsUITests` is sent again by the feature "uitest-lost-tap-sent-again"; the cause is not found.
- (un) `UnitConversion.formatValue` does not round-trip quarter-kg values (61.25 shows as "61.2", see (bn)). The new draft ignores a field text equal to its own current text, so an untouched load is never re-read; the logger's edit path still has this drift — existing, not changed by this feature. The writer's note, how often 3 × how bad 3 = 9, no data loss; already guarded in the new sheet.
- (uo) `Utilities/LoadEntryText.swift` still says History's set sheet "will share" its texts; it now does. A stale comment (the code half of (tz)). The writer's note, how often 1 × how bad 1 = 1.
- (up) `Views/ActiveWorkoutSetWrites.swift`'s header names only `LoggerFailedSaveUITests` as the user of the fail-once seam, while `SessionDetailEditSetUITests` now uses `-uitestFailFirstSetUpdate` too (`docs/features/logger.md` "Failures" already says so). A stale comment. The writer's note, how often 1 × how bad 1 = 1.
- (uq) The planned plant for P10's "a second sheet opened for the load" was called NOT VALID by the plant review and not counted; P10 has two counted RED plants (the sign from typed text, the mode control not applying). A note, no score.

**Found 2026-11-29, history-edit-finished-workout, slice 3 (the session detail's edit mode) — the review and the writer's note**
- (ub) docs/features/voice-notes.md — Two other feature docs still give the old file for the session detail. voice-notes.md "Listen-only playback in session detail" has `Files: Views/HistoryView.swift`, and load-model.md:236 lists `Views/HistoryView.swift` for "History's session-detail strip". `SessionDetailView` and `VariationCard` now live in `Views/SessionDetailView.swift`, and HistoryView.swift is down to the calendar, the list and a pointer comment. history.md was updated, but these two Files lines were not. (score 4)
- (uc) docs/features/history.md — HI8 is one of the approved lock blocks of this feature ("A finished workout changes only in the session detail's edit mode, entered with \"Edit\" and left with \"Done\" ..."), but this slice does not add it. The Locked decisions list still goes HI7 → HI9. Current behaviour and Rules for changing it now describe the Edit/Done mode and its guard, but no LOCKED entry backs them. HI8 also covers set edit, set delete and Add Set, which come in later slices, so leaving it out may be on purpose. If so, it must be added by the slice that completes edit mode. (score 2)
- (ud) docs/features/history.md — Screenshots don't match the doc yet. The doc names `screenshots/history/history-10-detail-plain-dark.png`, which is not in the tree (only history-01 to history-09 exist). It also says history-04 to history-08 "are also taken in the plain view", but the committed images were taken before this change and still show each card's trash button. They need a /capture before the gate. (score 2) At the commit (c85d02b) `history-10-detail-plain-dark.png` is in the tree and `history-04` … `history-08` were retaken by `HistoryScreenshotTests.testHistoryStates`; the picture of another folder that still shows the card trash is (uf).
- (ue) docs/features/history.md — The doc says the session detail opens "from a History row or from Today's 'Last Workout' card". The code also opens it from Today's "Earlier" rows (TodayView.swift:473), as the new doc comment in SessionDetailView.swift:7 says, and Edit/Done applies there too. This gap is older than this slice; the slice only repeats the two-entry wording ("from History and from Today alike"). (score 1)
- (uf) The picture `screenshots/voice-notes/voice-notes-01-playback-control-dark.png` still shows the session detail with the card trash, which the plain view no longer has. The feature (decision 14) asked for it to be retaken in this slice by running `VoiceNotesScreenshotTests.testSessionDetailPlaybackControlDark` unchanged, but the engine refused it on slice 3's capture list: `screenshots/voice-notes/` was not a seeded picture folder of the slice (only `screenshots/history/`). For the operator: retake it with /capture. The writer's note, how often 10 × how bad 1 = 10, for a stale picture. Owner: `docs/features/voice-notes.md`.
- (ug) `docs/features/voice-notes.md` (VN21's "Listen-only playback in session detail" Files line) still names `Views/HistoryView.swift` for `SessionDetailView`, now in `Views/SessionDetailView.swift` — outside this feature's fence. The same gap as (ub), for this file. The writer's note, how often 1 × how bad 1 = 1.
- (uh) `docs/features/load-model.md` (its Files line for History's session-detail strip) names `Views/HistoryView.swift`, now `Views/SessionDetailView.swift`. The same gap as (ub), for this file. The writer's note, how often 1 × how bad 1 = 1.
- (ui) P7's row parts ("Edit set {n}", "Delete set {n}") and "Add Set" are proved by slices 4, 5 and 6, since they do not exist before; the edit-mode picture `history-11` is taken in slice 6. A note, no score.

**Found 2026-11-29, history-edit-finished-workout, slice 2 (one home for the load card's titles and captions) — the review and the writer's note**
- (tz) docs/features/logger.md — The feature doc describes a future state as if it were current truth: "which the logger calls and History's set sheet is to share". The doc comment in `Utilities/LoadEntryText.swift` ("History's set sheet will share them") does the same. History has no set sheet that calls `LoadEntryText` yet, and CLAUDE.md says feature docs hold current truth only. This is wording only: no code and no figure the user sees is affected. It becomes true once the next slice lands. (score 4)
- (ua) `docs/decisions.md` keeps an older mention of `plateHintText` by name — history, left as it stands. The writer's note, how often 1 × how bad 1 = 1.

**Found 2026-11-28 and 2026-11-29, history-edit-finished-workout, slice 1 (an edit of a finished workout never moves it in time) — the design, the review and the writer's note**
- (tw) An edit of a set in the ACTIVE workout stamps the set with the time of the edit (`FitLog/FitLog/Agent/WriteCommandExecutor.swift`, `updateSet`), which can reorder it in the rest-time and PR-order figures of that workout. Found in this feature's design (2026-11-28), not changed here: the feature changes only a finished workout's edits (history.md HI9). Unscored — for the operator.
- (tx) docs/features/agent-layer.md — The docs and the code comments describe History's edit mode as if it already exists, but this slice doesn't build it. agent-layer.md ("WHY: History's edit mode changes a finished workout") and both rewritten doc comments in ConfirmedAgentWrite.swift (resolve, resolveSet) say so. In fact the slice adds only the write path (logSet/updateSet stop stamping a finished session) and the pure builder FinishedWorkoutEdit.addedSet. No view calls either on a finished workout, and history.md's own intro still calls the session detail "read-only". Feature docs hold current truth only (CLAUDE.md), so until the edit-mode slice lands this WHY describes something that isn't there. No effect on the app's behaviour. (score 4) Review round 1, R1-F1, how often 2 × how bad 2 = 4, no data loss. Expected to be closed by the edit-mode slices of this same feature (slice 3 onward), which make it true.
- (ty) `FitLog/FitLogTests/WorkoutNotificationSideEffectsTests.swift` — the doc comment of `testLogSet_inAFinishedWorkout_reschedulesNothing` says "(no screen or tool does this today)", which goes out of date when History's Add Set ships. Existing test files are off-limits in this feature (its decision 13), so it stays; history.md line 3 ("the read-only session detail") is updated by this feature's edit-mode slice. The writer's note, how often 1 × how bad 1 = 1.

**Found 2026-11-29, logger-strip-uitest-any-weekday, slice 1 (the totals strip's warm-up UI test passes on every day of the week) — the review and the feature file**
- (tv) docs/features/logger.md — The logger doc's test map for LG10 still lists only the three UI scenarios on `-uitestSeedLastTime`, and still says "nothing reading '0 working sets'" as if the whole screen were checked. It does not name the new fourth UI test (`testStrip_warmupOnly_homesEmptyWeekLineUnderTheLogger_isNotCounted`, on `-uitestClean`), and it does not say the check now covers only the logger's main scroll view. Docs only: the app's behaviour is unaffected. (score 2) The feature file's follow-up says the same: `docs/features/logger.md`, "Rules for changing it", the totals strip's bullet, should name the new test `testStrip_warmupOnly_homesEmptyWeekLineUnderTheLogger_isNotCounted` and say that "nothing reading \"0 working sets\"" is counted inside the logger's main scroll view; a doc edit, outside this test-only feature's fence.

**Found 2026-11-28, settings-backup-row-always-value, slice 3 (the main Settings screen's Backup and Restore row reads "iCloud Full" when the last backup failed because iCloud is full) — the review**
- (tu) FitLog/FitLogUITests/SettingsScreenshotTests.swift — In the new testMainBackupRowICloudFullDark, the check that no descendant of the settingsBackupRow element carries the label "Last backup failed" most likely can never fail: a List NavigationLink row is usually exposed as one combined element whose children are not separate descendants. The "!" case is already caught by assertMainBackupRow (its value list reads 'Last backup failed', and the rest of the row's text must be empty) and by the text check just above it. Test tidiness only. (score 2)

**Found 2026-11-28, settings-backup-row-always-value, slice 2 (the main Settings screen's Backup and Restore row always shows a value) — the reviews**
- (tq) FitLog/FitLog/Utilities/SettingsRowValues.swift — The row now reads "Unavailable" whenever the live reading gives no usable answer. Follow-up (qm) already records one case where that happens for a long time on a working setup: on a new iPhone or after a reinstall, an old-style `.icloud` placeholder makes the resource read throw. Before this change the row showed nothing there. Now it reads "Unavailable" until the next backup replaces the copy, which can make the user think iCloud backup does not work when Back Up to iCloud would. This is the approved wording for an approved state, so it is a follow-up, not a code fix. (score 6)
- (tr) FitLog/FitLog/Utilities/ICloudBackupRowModel.swift — Follow-up (tp) can now be seen. `shared` fixes its first state when it is built. If FitLog launches signed out and the user signs in later, the next time Settings opens the main row reads "iCloud Off" instead of "Checking…" while the first reading runs. That reading's first container lookup can block. It lasts until that reading returns. Before this change both states showed nothing. (score 4)
- (ts) FitLog/FitLogTests/SettingsRowValuesTests.swift — The test helpers still return `SettingsRowValues.BackupRow?` now that `backup` cannot return nil (`backup(_:now:)` in SettingsRowValuesTests:94, `row(_:now:)` in ICloudBackupRowModelTests:123). So `XCTAssertNotNil(tick, "the tick has a value")` at SettingsRowValuesTests:156 can never fail, and the doc comment at :138 ('never no value') describes a case that no longer exists. Test tidiness only. (score 1)
- (tt) FitLog/FitLog/Utilities/ICloudBackupFakeStatus.swift — The comment for the `-uitestICloudBackupChecking` scenario (and the matching sentence in docs/features/settings-export.md, ~line 851) says 'a tap's write returns at once'. It does, but the reading the model makes right after the write never returns while the sheet is open, so after a tap the row stays on "Preparing…". The comment leaves this out. Simulator-only test fake: wording only. (score 1)

**Found 2026-11-28, settings-backup-row-always-value, slice 1 (the Back Up to iCloud model tells signed out, before the first reading and no usable answer apart) — the reviews**
- (to) FitLog/FitLog/Utilities/ICloudBackupRowModel.swift — The doc comment (and docs/features/settings-export.md, the 'Three blank states' paragraph near line 805, and ICloudBackupRow.State.checking's comment) says `.checking` lasts 'from the build until the first reading returns' / 'the first reading's result replaces `.checking`'. In the code two other paths also replace it without any reading: a backup's start sets `.preparing` (backUp), and a refresh while `isSignedIn()` is false sets `.iCloudOff` with no reading. Doc wording only: the row is blank either way. (score 2)
- (tp) FitLog/FitLog/Utilities/ICloudBackupRowModel.swift — `shared` is a lazy static, and its state is fixed at the build from `isSignedIn()`. If FitLog launches signed out and the user signs in afterwards, the model stays `.iCloudOff`, not `.checking`, until its next refresh. Both are blank (no value, no status line), so nothing visible differs; only the state's name is momentarily off from what the docs describe. (score 1)

**Found 2026-11-27, settings-backup-row-busy-value, slice 1 (the main Settings screen's Backup and Restore row keeps a value through a backup) — the operator's decision and the reviews**
- (tm) docs/features/settings-export.md — The doc adds a new rule for the main screen's Backup and Restore row: "Words only: no spinner, tick, bar or percentage on this row." (also in the `SettingsBackupRowLabel` doc comment). The invariants list gives it no guard for the spinner, tick or bar, and does not mark it NO GUARD either. `testMainBackupRowPreparingDark` says "(words only, no spinner)" in its comment but never checks for an activity indicator or a tick. Only the 'never a percentage' part is guarded, by the Uploading tests. If a spinner or tick were added to this row later, no test would fail. (score 2)
- (tn) FitLog/FitLogUITests/SettingsMainScreenUITests.swift — In the new UI test `testBackupRow_duringTheTick_readsToday_andTheBackupScreenStillReadsBackedUp`, the last check `XCTAssertEqual(app.alerts.count, 0)` runs once, under `-uitestICloudBackupTick`. In that scenario the write always returns and nothing can raise an alert, so the check can never fail. It adds nothing to what the test proves. This is the same pattern as follow-up (ri). (score 1)

**Found 2026-11-26, logger-strip-warmup-count, slice 1 (the logger's totals strip counts warm-ups and ends after the set count when there is no volume to show) — the reviews** ((tk) is closed — see "Closed follow-up labels")
- (ti) .claude/agents/ui-reviewer.md — The UI reviewer's checklist (section E, Logger layout) still describes the strip as `exercise · N working sets · total volume`. LG10 is amended in this slice, but the checklist was not updated to match. CLAUDE.md says a change to a locked app-behaviour decision must be followed by updating the agent's checklist, and docs/ locks carry the same weight. At this slice's gate the reviewer will see 'Bench Press · 1 warmup set' and 'Lat Pulldown · 1 working set' with no volume, and may report them as departures from a lock that no longer reads that way. This affects the review tooling only; the app's users never see it. (score 6) The edit of `.claude/agents/ui-reviewer.md` (section E, :80-83) to the amended LG10 is a manual slice.
- (tj) docs/features/load-model.md — The new sentence says that when the strip's line ends after the count, "the excluded-volume note still shows beneath it". The note only shows for stack or band working sets (`excludedWorkingSetCount`). In two cases the line also ends early but no note appears: warm-ups only, and working sets that used the reps-only fallback (a bodyweight exercise with no bodyweight on record). In the reps-only case the user sees no volume and nothing explaining why; before this change the strip showed "—". LG10 approves that behaviour, so only the doc's wording is wrong. logger.md states it correctly. (score 4)

**Found 2026-11-26, warmup-set-counts, slice 3 (Today's in-progress card counts and names warm-ups) — the reviews** ((tc) and (td) are closed — see "Closed follow-up labels")
- (tb) FitLog/FitLogTests/TodayLastWorkoutCountTests.swift — The header says the inputs are 'the ones the screens pass: WorkoutRepository.workingSetCount'. That holds for SessionRow (SessionRow.swift:50), but Today's Last Workout card counts with `allWorkingSets.filter { $0.sessionID == session.id }.count` (TodayView.swift:587). So the P7 guard for the Last Workout card tests only the pure `lastWorkoutStatLineText`, not the count TodayView feeds it. If someone switched that input to all sets, the card would count warm-ups on a finished workout and these tests would stay green. history.md's new rule says `TodayLastWorkoutCountTests` guards the Last Workout card's line, which overstates what the test covers. (score 4)
- (te) FitLog/FitLog/Utilities/SetFormatting.swift — The rewrapped doc comment's third line runs to about 150 characters, longer than the file's other wrapped comment lines (about 120). Cosmetic, in a code comment only. (score 1)
- (tf) FitLog/FitLogTests/TodayLastWorkoutCountTests.swift — The test's header says its inputs are 'the ones the screens pass: WorkoutRepository.workingSetCount', but Today's Last Workout card (TodayView.lastWorkoutStatLine, TodayView.swift:588) passes `allWorkingSets.filter { $0.sessionID == session.id }.count` from its own @Query, not repo.workingSetCount. So this unit test would stay green if Today's working-sets query were widened to count warm-ups; only the UI test testLastWorkoutCard_finishedWorkoutWithWarmups_reads3Sets guards the card's real count. docs/features/history.md's guard list also cites TodayLastWorkoutCountTests as protecting the Last Workout card's line, which overstates what it checks. (score 2)
- (tg) FitLog/FitLog/Views/TodayActiveCard.swift — Unrecorded behaviour change. The removed TodayView.activeExerciseEntries dropped any exercise missing from the catalog (`ExerciseCatalog.exercise(id:) != nil`). TodayActiveCard.entries uses sessionExerciseEntries directly, which shows such an exercise by its raw exerciseID (VariationFormatting.exerciseName fallback). Today's active and stale cards now show a raw id where they used to hide the exercise. That matches History, but neither history.md nor the slice says so, and roadmap follow-up (kb) still says 'an exercise missing from the catalog is hidden on Today'. (score 2)
- (th) FitLog/FitLog/Utilities/SetFormatting.swift — Cosmetic: the reflowed doc comment for setCountText leaves one line much longer than the lines around it (the sentence 'The word is always "warmup"…' got joined onto the example line). (score 1)

**Found 2026-11-26, warmup-set-counts, slice 2 (the finish sheet's exercise chips stand in first-logged order) — the reviews and the record round** ((ss), (st) and (sx) are closed — see "Closed follow-up labels")
- (su) FitLog/FitLogUITests/FinishWorkoutChipsUITests.swift — The new picture `logger-16-finish-sheet-first-logged-order-dark` is not in `scripts/regen-screenshots.sh` (its hand-kept logger map and suite list), so a full regeneration would skip it. logger-15 has the same gap, already logged as (sr). The script is outside this slice's files. (score 1)
- (sv) scripts/regen-screenshots.sh — The new picture logger-16-finish-sheet-first-logged-order-dark is not in scripts/regen-screenshots.sh (its hand-kept logger map and suite list), so a full regeneration would skip it. This is the same gap open follow-up (sr) records for logger-15; (sr) should be widened to cover logger-16 too. It affects tooling only, not the app. (score 4)
- (sw) FitLog/FitLogTests/FinishWorkoutChipsTests.swift — An old test's name now says the wrong rule. It is still called `testChips_oneChipPerExercise_sortedByName_namedAsTheSessionTitle`, but the chips are no longer sorted by name. Its assertion (`["bench_press", "squat"]`) passes under both rules, because fixture A logs Bench Press first and Bench Press also comes first alphabetically. The new doc comment admits this ("The name is kept for now"). Anyone reading the test list gets the old rule. It has no effect on the app. (score 1)
- (sy) scripts/regen-screenshots.sh — The screenshot-regeneration script does not know the new picture `logger-16-finish-sheet-first-logged-order-dark`. Its logger list stops at logger-14, so neither logger-15 (already follow-up (sr)) nor the new logger-16 can be re-made through it. This only affects tooling. (score 1)
- (sz) FitLog/FitLog/Views/FinishWorkoutChips.swift — The code comment says equal orderIndex values are something "one session's sets never make", but nothing guarantees that. Both the logger (`ActiveWorkoutView.nextOrderIndex`, :913) and Coach's `log_set` (`ConfirmedAgentWrite`, :260) compute max+1 on their own, and a seed writes orderIndex 0 (UITestSeed:915). When two exercises do share their lowest orderIndex, the chips fall back to exercise-id order. That order is stable and only changes the chips' left-to-right order. It is not documented in logger.md. The comment overstates the guarantee; the behaviour is acceptable. (score 1)
- (ta) Rename the test `FitLogTests/FinishWorkoutChipsTests/testChips_oneChipPerExercise_sortedByName_namedAsTheSessionTitle` to `testChips_oneChipPerExercise_inFirstLoggedOrder_namedAsTheSessionTitle` once the engine can check a rename: its name says "sorted by name", the chips are in first-logged order; its fixture logs Bench Press first, so it still passes. The build's rename was taken back by the operator's instruction after the engine refused the gate on it twice (a fault in the engine, found by the Workshop). Owner: `docs/features/logger.md`.

**Found 2026-11-26, warmup-set-counts, slice 1 (the finish sheet's exercise chips count warm-ups) — the reviews and the record round** ((sm), (sn), (so), (sp) and (sq) are closed — see "Closed follow-up labels")
- (sr) `scripts/regen-screenshots.sh` does not know the new picture `logger-15-finish-sheet-warmup-chips-dark` (its hand-kept logger map and suite list), so a full regeneration would skip it; the script is outside this feature's fence. Extended 2026-11-26 (warmup-set-counts, slice 2, 3f78474): the script does not know the new picture `logger-16-finish-sheet-first-logged-order-dark` either — the same gap, seen by that slice's reviews as (su), (sv) and (sy). Extended 2026-11-26 (warmup-set-counts, slice 3, 4146735): the script does not know the new picture `home-09-active-warmup-count-dark` either — it maps the home folder only to `HomeScreenshotTests`, so a full regeneration would skip it; seen by that slice's reviews as (tc). Owner: the screenshot tooling.

**Found 2026-11-22, logger: a deleted set's numbers, and failed saves, slice 2 (a failed save of a set is undone) — the reviews**
- (se) After a failed Log the view still clears the RIR choice (`inputRIR = nil` runs whether or not the save succeeded), so the one more tap on Log that decision 4 promises stores the set WITHOUT the RIR the user picked. Decision 4 promises only that the typed load and reps stay, and `docs/features/logger.md` documents the reset, so it is today's behaviour kept on purpose; the retried set still carries a missing RIR the user has to notice and correct (`FitLog/FitLog/Views/ActiveWorkoutView.swift` `logSet()`; review round 1, R1-F1, scored 3). Owner: `docs/features/logger.md`.
- (sf) No test covers the undo of a Coach `edit_set` (`updateSet` with the `.agent` origin). The P5 and P7 edit tests use `.userUI` only, and P11 covers only Coach's `log_set` and `delete_set`, so an undo inside `updateSet` limited to one origin (for example `if origin == .userUI`) would stay green. `docs/features/agent-layer.md` says so ("Coach's `edit_set` confirm → NO GUARD of its own") (`FitLog/FitLogTests/WriteCommandExecutorFailedSaveTests.swift`; review round 1, R1-F2, scored 4). Owner: `docs/features/agent-layer.md`.
- (sg) No UI test covers decision 6 when the delete starts from a row's trash button — neither on the set being edited (the edit stays open, no refill) nor on a set with no edit open. Both go through the same `deleteSet(_:)` as the edit card's Delete, which `LoggerFailedSaveUITests.testFailedDeleteFromEditCard_keepsSetAndEditOpen_noRefill` covers, and `docs/features/logger.md` marks them NO GUARD (`FitLog/FitLogUITests/LoggerFailedSaveUITests.swift`; review round 1, R1-F3, scored 3). Owner: `docs/features/logger.md`.
- (sh) The two tests whose failing save first calls `processPendingChanges()` (`failingAfterProcessing`) copy only the first step of a real failed `context.save()`, which also checks the data and gives new objects their permanent IDs before the store write fails. `docs/features/agent-layer.md`'s invariant line, "A failed log and a failed delete are proven also when the context processed its pending changes before the save threw", is accurate, but it no longer says that the path of a real failed save is still unproven, so a reader can take that gap as closed; the test file's header comment does state it (`docs/features/agent-layer.md` "Rules for changing it"; review round 2, R2-F1, scored 3). Owner: `docs/features/agent-layer.md`.
- (si) Two docs say a failed set delete stores nothing, but the delete's first save stores any change that was waiting before the delete fails. `docs/features/logger.md` "Failures": "only that write's own change, never the context's other pending changes — so "Couldn't save" means nothing was saved"; `docs/features/agent-layer.md`: "when it is a failed save of a set write, nothing is stored" and "At a failed `log_set`, `edit_set` or `delete_set` confirm the card stays pending and nothing is stored." Each is true of the set itself, not of the context as a whole, and the same agent-layer paragraph describes the first save correctly a few lines up. Nothing is lost — a waiting change is stored, not thrown away — and FitLog rarely has one waiting; the wording is what is wrong (`docs/features/logger.md`, `docs/features/agent-layer.md`; review round 3, R3-F1, scored 2). Owner: `docs/features/agent-layer.md`.
- (sj) Some delete tests rely on SwiftData's run-time behaviour that nothing in the repo documents: (a) that `context.rollback()` also undoes a delete after `processPendingChanges()` (`testDeleteSet_saveFailsAfterPendingChangesProcessed_keepsTheSet`); (b) that the logger's `@Query` refreshes after a rollback, so the row comes back on screen; and (c) that `editingSet` is still a usable object after the rollback, so the edit card stays open and the second Delete works (both in `testFailedDeleteFromEditCard_keepsSetAndEditOpen_noRefill`). A rollback of an unprocessed pending delete is already shown by `WorkoutDeleteAllOrNothingTests`. Gate run 2 (tested tree a8687d0) ran all of these green in the simulator; if a SwiftData or iOS change alters the behaviour, those tests turn RED rather than hide it (`FitLog/FitLog/Agent/WriteCommandExecutor.swift` `deleteSet`; review round 3, R3-F2, left unscored by the Reader for the operator; scored 5, cannot lose data). Owner: `docs/features/agent-layer.md`.
- (sk) No test makes `deleteSet`'s first save — the context's own `save()` — throw: the injectable save stands only for the delete's own save. By reading that path is safe: it rethrows before `context.delete(set)`, so nothing is deleted or rolled back and the waiting changes stay waiting. Sending the first save through the injectable save too would leave every delete test green, but in production that save is the context's own, so nothing changes for the user (`FitLog/FitLog/Agent/WriteCommandExecutor.swift` `deleteSet`; review round 3, R3-F3, scored 2). Owner: `docs/features/agent-layer.md`.
- (sl) `FitLog/FitLog/Agent/WriteCommandExecutor.swift` is 496 lines by the round-3 review's count — under the soft limit of 500 and the hard limit of 1,000, but 4 lines below the soft limit, so its next addition will pass 500 and the gate will report it, for information only; past 500, prefer a new focused file (review round 3, R3-F4, scored 1). Owner: `docs/features/agent-layer.md`.

**Found 2026-11-22, logger: a deleted set's numbers, and failed saves, slice 1 (deleting the set being edited refills the input card) — the reviews**
- (sb) Two doc wording slips in `docs/features/logger.md`: in "Rules for changing it" the failed delete is stated twice with two guard labels — first inside "→ NO UNIT GUARD …", then again as "That a failed delete does not refill → NO GUARD." — where one statement would be clearer; and the changed sentence in "Load entry" is one unwrapped line much longer than its neighbours (review round 1, R1-F3, scored 1). Owner: `docs/features/logger.md`.
- (sc) The UI test's `weightFieldIsEmpty` counts a field whose real text is "0" as empty, because it compares the text with the placeholder "0", so its comment "The weight field holds no text" is slightly too strong. After a partial delete that leaves a real "0", the typing retry stops early and the next typing lands beside it. It cannot make the test pass with a wrong value — the exact check on the field's value catches it — so the only effect is a rare false RED; in this fixture the field starts at 175 or 135, never "0" (`FitLog/FitLogUITests/LoggerDeleteRefillUITests.swift` `weightFieldIsEmpty`, `typeWeight`; review round 3, R3-F1, scored 1). Owner: `docs/features/logger.md`.
- (sd) The UI test's weight-typing helper taps the keyboard's Done only if it exists (`if app.buttons["Done"].exists`) and does not confirm that the keyboard went away or that the weight was committed. The field's value is still checked exactly, and every caller logs the set (whose `logSet` commits the weight text) before anything reads the stored load, so the assertions hold; it is a small gap against the rule that a helper confirms what it did (`FitLog/FitLogUITests/LoggerDeleteRefillUITests.swift` `typeWeight`; review round 3, R3-F2, scored 1). Owner: `docs/features/logger.md`.

**Found 2026-11-21, automatic iCloud backup — the operator's phone test**
- (rw) The operator answered "later" to the phone check "Set Frequency to "Daily" with your last backup from yesterday or earlier, then turn Automatic Backup off and on: a backup starts at once and the row shows "Preparing…", the upload and the tick — real iCloud only exists on the phone" (2026-11-21), in his words: "This feature will take 3 days to test. I'll update in case any issue. We will sort that later. But let's merge and continue with adding the other features." Not yet tested on the phone; he will report any issue. The device sign-off check stays open until he answers it. An operator answer, not a review finding: unscored. Owner: `docs/features/settings-export.md`.
- (rx) The operator answered "later" to the phone check "With Automatic Backup on and a backup due, open FitLog from the home screen: the app opens normally, with no lag, and a few seconds later the main Settings screen's Backup and Restore row shows "Today" — how the opening feels is only real on your phone" (2026-11-21), in his words: "This feature will take 3 days to test. I'll update in case any issue. We will sort that later. But let's merge and continue with adding the other features." Not yet tested on the phone; he will report any issue. The device sign-off check stays open until he answers it. An operator answer, not a review finding: unscored. Owner: `docs/features/settings-export.md`.
- (ry) The operator answered "later" to the phone check "With "Include voice recordings" on and a backup due, open FitLog and scroll the Today screen straight away for about 10 seconds: no stutter or freeze; if you feel one, say fix later (moving the backup's preparation off the main thread is manual-loop work) — the bet of decision 10, only measurable with your real data" (2026-11-21), in his words: "This feature will take 3 days to test. I'll update in case any issue. We will sort that later. But let's merge and continue with adding the other features." Not yet tested on the phone — no stutter has been reported; the bet of the feature file's decision 10 (the backup is built on the main thread, `ICloudBackup.backUp` → `BackupService.exportContainer`) stays unproven until he answers. If he reports a stutter, the fix — building the backup off the main thread — changes `FitLog/FitLog/Repository/BackupService.swift` (schema-coupled) and is manual-loop work. The device sign-off check stays open until he answers it. An operator answer, not a review finding: unscored. Owner: `docs/features/settings-export.md`.
- (rz) The operator answered "later" to the phone check "Start a workout with a backup due, then leave and reopen FitLog during it: no backup runs ("Last backed up" keeps its old date) until the workout is finished and you open FitLog again — the real flow, on your phone" (2026-11-21), in his words: "This feature will take 3 days to test. I'll update in case any issue. We will sort that later. But let's merge and continue with adding the other features." Not yet tested on the phone; he will report any issue. The device sign-off check stays open until he answers it. An operator answer, not a review finding: unscored. Owner: `docs/features/settings-export.md`.

**Found 2026-11-21, automatic iCloud backup, slice 3 (the schedule: the due rule, the trigger, the switch's start and the empty-FitLog guard) — the review**
- (ro) Breaks of the trigger that leave every test green: (a) the opening's `stillWanted` ignored (passing `{ true }`) — every drop test drops during the delay, so the guard after the wait alone passes them, and a period that ends during the copy reading would still back up; (b) the trigger passing `rememberedFailure: nil` or `lastAttemptDay: nil` instead of the real values — no trigger test sets a remembered failure, so the once-a-day retry is never exercised end to end; (c) a constant `frequencyDays` (e.g. always 30) instead of the user's preference — the due case uses no copy and the not-due case a copy made today, so the chosen frequency is never read through the trigger and a broken Daily would ship; (d) the empty-store read moved from step 3 to right after the wait, before `readCopy()` — P11's deletion happens during the delay, so the test can't tell "just before the start" from "after the delay"; (e) the step-3 re-read of the switch and signed in replaced by `true`, because step 1 guards both. The code is correct today; these are gaps against "a condition that is ignored must turn a test RED" (`FitLog/FitLog/Utilities/AutoBackupTrigger.swift` `runConditions`, `FitLog/FitLogTests/AutoBackupTriggerTests.swift`; review round 1, R1-F3, scored 6). Owner: `docs/features/settings-export.md`.
- (rp) An automatic backup whose upload later fails is retried the next day only if the row model has remembered the failure, and only the row's `refresh()` remembers one — while Settings is open, or the one reading right after a backup's write. The trigger's `readCopy()` remembers nothing and `isDue` ignores the copy's own failure, so when the user never opens Settings, a copy carrying an upload failure (iCloud full, an upload error) counts as done by its date and the next try is N days later, not the next day. Decision 5 lists "fully uploaded, uploading, or waiting" by date and gives the row's remembered failures a daily retry; a copy carrying an upload failure sits between the two, and no P4 row pins either reading. Small in practice, because iOS resumes a pending upload by itself (`FitLog/FitLog/Utilities/AutoBackupSchedule.swift` `isDue`, `FitLog/FitLog/Utilities/ICloudBackupRowModel.swift` `readCopy()`; review round 1, R1-F5, scored 6). Owner: `docs/features/settings-export.md`.
- (rq) Two doc sentences are now incomplete, neither false: `docs/features/settings-export.md` describes `-uitestICloudBackupPreparing` as "(a tap's write never returns)", but the two new UI tests rely on it for an automatic backup's write; and `docs/features/app-lock.md` says it owns "the root scenePhase observer", which "drives the grace timestamp + privacy cover" (AK11), and never mentions that the observer now also drives the automatic backup's trigger. app-lock.md was outside the slice's fence and AK11 is a Locked decision, so any change there is the operator's call (review round 1, R1-F7, scored 1). Owner: `docs/features/settings-export.md` and `docs/features/app-lock.md`.
- (rr) Breaks of the restore hold that leave every test green (found against round 2's flag; the round-3 count keeps the same gaps): (a) deleting the hold that `restoreFromICloud()` takes (`AutoBackupTrigger.shared.restoreBegan()`) — nothing tests the screen's restore, and the doc says NO GUARD; (b) deleting the release in its `defer` (`restoreEnded()`) — the hold then stays for as long as FitLog runs (`shared` lives with the app), so after one Restore from iCloud no automatic backup starts again until FitLog is closed and reopened, silently; (c) the trigger reading `restoreInProgress` at step 1, before the `readCopy()` pause, instead of at step 3 (see (ru)). Removing the condition from `shouldBackUp`, or the trigger passing a constant `false`, does turn tests RED (`FitLog/FitLog/Views/SettingsBackupView.swift`, `FitLog/FitLog/Utilities/AutoBackupTrigger.swift`; review round 2, R2-N3, scored 6). Owner: `docs/features/settings-export.md`.
- (rs) `SettingsBackupScreenUITests.testAutomaticBackup_turnedOnWithABackupDue_showsPreparingAtOnce` now waits out the opening's check before it turns the switch on, so a missing `.onChange` turns it RED whatever the simulator's speed. It stays green with the switch's start delayed by up to about 8 seconds (for example a sleep in the view's Task, or the switch routed through the opening's 5-second path), because `assertICloudStatus` polls for `UITestWait.element` = 8 s. The view's "no delay" is pinned only one layer down, by the trigger test's `delay.asked.isEmpty` (`FitLog/FitLogUITests/SettingsBackupScreenUITests.swift`; review round 2, R2-N4, scored 2). Owner: `docs/features/settings-export.md`.
- (rt) The hold taken when the confirmation "Restore from iCloud Backup?" appears is released only by that alert's two buttons. If the alert goes away any other way, the count never drops back, and no automatic backup starts again until FitLog is relaunched; nothing tells the user — the row just keeps an older "Last backed up" date. Ways this can happen: on iPad, the window is closed while the alert is up but FitLog stays running (the trigger is a static object, so its count outlives the window); or the alert fails to appear because a result alert from an earlier restore appears on Settings' NavigationStack at the same moment, and SwiftUI clears the flag without running a button. The restore's own hold (its `defer`) is always released. No data is lost directly, but the protection the user turned on quietly stops. Nothing tests it; the doc lists the screen's calls as NO GUARD (`FitLog/FitLog/Views/SettingsBackupView.swift`; review round 3, R3-N1, scored 4). Owner: `docs/features/settings-export.md`.
- (ru) The guard line in "Rules for changing it" overclaims: it says a Restore from iCloud begun during the delay is caught because "the hold is read just before the start, never earlier", but the test it names, `AutoBackupTriggerTests.testRestoreFromICloudBegunDuringTheDelay_startsNoBackup_theHoldIsReadJustBeforeTheStart`, calls `restoreBegan()` while the delay is held, before `readCopy()`, so it proves only that the hold is read after the wait. Moving the `restoreInProgress` read to step 1 (with the switch and sign-in guard, before the copy reading's pause) leaves it green, and a restore begun during the copy reading would then not stop the backup. The same gap as (rr)(c), now with a doc sentence claiming a guard that doesn't exist (`docs/features/settings-export.md`, `FitLog/FitLogTests/AutoBackupTriggerTests.swift`; review round 3, R3-N2, scored 2). Owner: `docs/features/settings-export.md`.
- (rv) For the operator: the code checks a seventh run condition — no Restore from iCloud being confirmed, downloading or running — that the feature file's decision 2 ("only when ALL hold", six conditions) and its P5 list do not name. Round 2 added it to answer a data-loss finding (R1-F1), and round 3 extended it to cover the confirmation alert. It only ever holds a backup back, and the feature doc's current behaviour describes it; it is flagged for the operator before the merge, and whether decision 2 should be amended to name it is the operator's call (`FitLog/FitLog/Utilities/AutoBackupSchedule.swift` `shouldBackUp`, `FitLog/FitLog/Utilities/AutoBackupTrigger.swift`; review round 3, R3-N3, scored 2). Owner: `docs/features/settings-export.md`.

**Found 2026-11-21, automatic iCloud backup, slice 2 (the Automatic Backup switch, the Frequency row and the footnote's sentence) — the review**
- (rj) The signed-out "no Frequency button is enabled" checks pass trivially when no button carries `backupFrequencyRow`: `rowButtons.contains { $0.isEnabled }` is false for an empty array, and neither test first asserts that at least one such button exists. In `SettingsBackupScreenUITests.testSignedOut_automaticBackupAndFrequencyAreNotTappable_andTheSavedSettingIsKept` the coordinate tap that follows ("opens no menu") still catches a Frequency row that can be tapped; the picture test `testBackupAutomaticSignedOutDark` has no second check, so if the menu Picker were not exposed as a button, a Picker without `.disabled` would stay green there. The check's shape was a test-only choice flagged for the operator (`FitLog/FitLogUITests/SettingsBackupScreenUITests.swift`, `FitLog/FitLogUITests/SettingsScreenshotTests.swift`; review round 1, R1-F1, scored 4). Owner: `docs/features/settings-export.md`.
- (rk) `attemptSettingsSwitchFlip` taps the switch three times. If the dimmed switch could in fact be tapped and two of the three taps took effect, the flips would cancel out and the "a tap on the dimmed switch changed nothing" check would stay green. Today the `isEnabled == false` check guards P9 on its own (removing `.disabled` turns it RED), so this only weakens the backup check. The fallback taps were a test-only choice flagged for the operator (`FitLog/FitLogUITests/ScreenshotVisibility.swift` `attemptSettingsSwitchFlip`; review round 1, R1-F2, scored 2). Owner: `docs/features/settings-export.md`.
- (rl) P2 says the menu "offers exactly" four options. The UI tests confirm that each of the four is offered once, but never that no other option is offered. The unit test pins `AutoBackupSettings.options`, so the gap matters only if the view adds an option of its own outside that list (for example an extra `Text("Every 60 days").tag(60)` in the Picker), which would stay green (`FitLog/FitLogUITests/SettingsBackupScreenUITests.swift` `testFrequencyMenu_offersItsFourOptions_andTheChoiceIsKeptThroughOffAndOnAndARelaunch`; review round 1, R1-F3, scored 2). Owner: `docs/features/settings-export.md`.
- (rm) In `testBackupDataCardDark`, the new comment says "and there is no Frequency row", but the code under it asserts only that the switch reads off and is not enabled; nothing there checks that the Frequency row is absent (`FitLog/FitLogUITests/SettingsScreenshotTests.swift`; review round 1, R1-F4, scored 1). Owner: `docs/features/settings-export.md`.
- (rn) A risk for slice 3. `testSignedOut_automaticBackupAndFrequencyAreNotTappable_andTheSavedSettingIsKept` and `testBackupAutomaticSignedOutDark` end with `autoBackupEnabled = true` in the simulator app's real UserDefaults, with no teardown. The reset (`AutoBackupSettings.resetForUITestLaunch`) runs only on a `-uitest…` launch, so the hosted unit-test app, or a plain DEBUG run on the pinned simulator, starts with the switch on. Once slice 3's trigger on opening exists, such a launch would test the due rule; a backup would be attempted only if iCloud were available, and the pinned simulator is signed out. No user data is involved: it is simulator test state (`FitLog/FitLogUITests/SettingsBackupScreenUITests.swift`, `FitLog/FitLogUITests/SettingsScreenshotTests.swift`, `FitLog/FitLog/Utilities/AutoBackupSettings.swift`; review round 1, R1-F6, scored 4). Extended at slice 3 (the schedule), a new site: the unit-test host app now runs the real trigger — `ContentView.onAppear` calls `AutoBackupTrigger.shared` in the host process, with `UserDefaults.standard`, the real store and real iCloud. On a host that is signed in, with the switch on, a workout and a backup due, a real backup would run about 5 seconds into a unit-test run, write `autoBackupLastAttemptDay` and remove `iCloudBackupLastFailure` in `.standard`, and the real-state tripwire would fail whichever armed test is running, a confusing failure. The tripwire's `appLaunchKeys` doesn't exempt these keys (`TestIsolation.swift` was outside the slice's fence), and the doc's sentence that the trigger's own seams "are built in no unit test" is true of the tests only (`FitLog/FitLog/ContentView.swift`, `FitLog/FitLog/Utilities/AutoBackupTrigger.swift`; slice 3 review round 1, R1-F6, scored 2). Owner: `docs/features/settings-export.md`.

**Found 2026-11-21, automatic iCloud backup, slice 1 (one backup model for the whole app) — the review**
- (rd) The reworded "five result alerts" bullet of `docs/features/settings-export.md` now repeats itself: "beside the iCloud restore's in-flight flag and the iCloud restore's in-flight flag (the Back Up to iCloud row's model is the app's, below)". The build's edit replaced "the Back Up to iCloud row's model" with a second copy of the flag's phrase. Doc wording only (review round 1, R1-F1, scored 1). Owner: `docs/features/settings-export.md`.
- (re) A reopened Settings sheet first shows the shared model's last state — for example "Uploading…", or a status from a past visit — until the first new reading from `follow()`/`watch()` arrives. Before, each sheet's new model started with no state, so nothing stale ever showed. The window is short but visible on the main screen's Backup and Restore row and on the Back Up to iCloud row (`FitLog/FitLog/Utilities/ICloudBackupRowModel.swift` `shared`, `FitLog/FitLog/Views/SettingsView.swift`; review round 1, R1-F3, scored 4). Owner: `docs/features/settings-export.md`.
- (rf) The live seams in `ICloudBackupRowModel.makeForApp()` — `settings: .standard` and `write: { context, includeAudio in try await ICloudBackup.backUp(context: context, includeAudio: includeAudio) }` — are exercised by no test. Hard-coding `includeAudio: false` or `true` there, or pointing `settings:` at another suite, keeps every test green: the unit tests build their own seams, and the UI fake's write ignores both arguments. Not a bug today; a way to break P8's "passes the Include voice recordings setting to the write" unnoticed (`FitLog/FitLog/Utilities/ICloudBackupRowModel.swift` `makeForApp()`; review round 1, R1-F4, scored 5). Owner: `docs/features/settings-export.md`.
- (rg) The `SettingsView` comment says the model "is held in a `@State` so a rebuild of this view (TodayView can rebuild it every second during a workout) keeps it", and the doc repeats it ("SettingsView holds it in a @State"). The model is a static singleton, so the `@State` plays no part in keeping it; the wording suggests the instance is per view (`FitLog/FitLog/Views/SettingsView.swift`, `docs/features/settings-export.md`; review round 1, R1-F5, scored 1). Owner: `docs/features/settings-export.md`.
- (rh) `ICloudBackupStartTests.testAutomaticBackup_raisesNoToast_whateverTheWriteThrows_andTheTapStillAsksForItsAlerts` also asserts that `ErrorReporter.shared.message` is unchanged across four iterations with awaits. The test host's toast window (`ErrorToastHost`) calls `reporter.clear()` when a toast auto-dismisses, so a toast left over from an earlier test (several unit tests call `report`) could clear `message` mid-test and fail it with no real cause. The token check alone is robust. `ICloudBackupRowModelTests` ~:121–133 uses the same pattern (`FitLog/FitLogTests/ICloudBackupStartTests.swift`; review round 1, R1-F6, scored 2). Owner: `docs/features/settings-export.md`.
- (ri) The new UI test's final `XCTAssertEqual(app.alerts.count, 0)` is one instant check in a scenario (`-uitestICloudBackupPreparing`) whose write never returns, so no alert could ever appear there and it cannot turn RED. P8's "raises no alert" rests on `backUpAutomatically` returning nothing, which is structural, and on nothing calling it yet (`FitLog/FitLogUITests/SettingsBackupScreenUITests.swift` `testBackUp_stillShowsPreparing_andCannotBeTapped_afterSettingsIsClosedAndOpenedAgain`; review round 1, R1-F8, scored 1). Owner: `docs/features/settings-export.md`.

**Found 2026-11-21, iCloud backup you can watch finish, slice 4 (fix round 1: offline errors and an upload failure that clears) — the review**
- (qz) The raw upload error iOS reports is never logged. When `uploadFailure(from:)` maps an error to the general upload failure, nothing records its domain and code; only the write failure is logged ("[FitLog] ⚠️ iCloud backup failed"). If the phone retest of phone check 3 still shows the orange upload line, nobody can tell which error caused it, so the next fix would be another guess (`FitLog/FitLog/Repository/ICloudBackup.swift` `uploadFailure(from:)`; review round 1, R1-F-2, scored 3). Owner: `docs/features/settings-export.md`.
- (ra) `isOfflineOrNetwork` follows `underlyingErrors` recursively with no depth limit and no guard against loops. An error chain that contains itself would recurse until the stack overflows and the app crashes, and the check runs on every 1-second reading while Settings is open. iOS builds these errors, so this needs a malformed error (`FitLog/FitLog/Repository/ICloudBackup.swift` `isOfflineOrNetwork(_:)`; review round 1, R1-F-3, scored 3). Owner: `docs/features/settings-export.md`.
- (rb) No test checks that the CloudKit and FileProvider codes count only in their own domains. `NSCocoaErrorDomain` 4 is `NSFileNoSuchFileError` and `NSURLErrorDomain` -1004 is CannotConnectToHost; a change that dropped the domain check for codes 3, 4 and -1004 would make Cocoa's "file not found" count as offline, and every test would stay green. The test checks only the reverse: the URL not-connected code in the Cocoa domain, CloudKit code 1 and FileProvider code -1000 (`FitLog/FitLogTests/ICloudBackupTests.swift` `testUploadFailure_everyOfflineOrNetworkError_alsoWrapped_isNoFailure_andNothingElseIs`; review round 1, R1-F-4, scored 1). Owner: `docs/features/settings-export.md`.
- (rc) Only a quota error at the top level means iCloud full. A quota error wrapped inside another error, or FileProvider's own quota error ("NSFileProviderErrorDomain" -1003, insufficientQuota), shows the general "The backup couldn't upload. Please try again later." instead of the iCloud-full message that points to Export. It was the same before this slice. Reported, not built (DON'T BUILD THE UNASKED) (`FitLog/FitLog/Repository/ICloudBackup.swift` `uploadFailure(from:)`; review round 1, R1-F-5, scored 4). Owner: `docs/features/settings-export.md`.

**Found 2026-11-21, iCloud backup you can watch finish, slice 3 (the main screen's Backup and Restore row value) — the review**
- (qu) Each time Settings opens it builds a new row model (`@State … = ICloudBackupRowModel.forSettings()`) whose state starts as `.hidden`, so the Backup and Restore row first shows no value and the value pops in when `follow()`'s first reading returns. That reading goes through `ubiquityContainerURL()` off the main thread, and the first call can be slow: a visible pop-in or layout shift on the row when Settings opens for a signed-in user (`FitLog/FitLog/Views/SettingsView.swift`, `FitLog/FitLog/Utilities/ICloudBackupRowModel.swift` `follow()`; review round 1, R1-F2, scored 5). Since 2026-11-21 (automatic iCloud backup, slice 1, a57140d) the model is built once per app launch (`ICloudBackupRowModel.shared`), not each time Settings opens: the value pops in from no value only on the first open after a launch; later opens first show the model's last state instead, which is (re). Owner: `docs/features/settings-export.md`.
- (qv) While the Backup and Restore screen shows, two polling loops run on the same model at once: the sheet's `follow()` and the screen's `watch()`. That doubles the iCloud readings (two `ubiquityContainerURL()` lookups and two resource-value reads each second). An older reading that returns after a newer one also overwrites it, because `refresh()` drops a stale reading only across a backup start (the generation) or a tick, not between two loops, so the Back Up to iCloud row can briefly step back, e.g. "Uploading… 41%" to "Uploading… 40%", until the next reading. The tick is protected by the `tickOwner` check after the await (`FitLog/FitLog/Utilities/ICloudBackupRowModel.swift` `follow()`, `watch()`, `refresh()`; review round 1, R1-F3, scored 3). Owner: `docs/features/settings-export.md`.
- (qw) No test checks the "!" itself on screen. The UI tests read the failed row only through its VoiceOver label "Last backup failed", so a missing or wrong mark that keeps the label passes; the unit test checks only the constant `backupFailedMark == "!"`, not that the label view draws it. Like the orange colour, it rests on the picture settings-21 (`FitLog/FitLog/Views/SettingsBackupRowLabel.swift`; review round 1, R1-F4, scored 2). Owner: `docs/features/settings-export.md`.
- (qx) `SettingsMainScreenUITests` adds a private `tapBackUpToICloud` that copies `SettingsBackupScreenUITests`' private helper of the same name nearly line for line, instead of moving it into the shared Settings helpers in `ScreenshotVisibility.swift`. Two comment slips: `ICloudBackupRowModel.Seams.sleep` still says "the watch's poll interval" (the loop is now `follow()`), and the rewritten `dataGroup` doc comment in `SettingsView` runs far past the file's usual line length (`FitLog/FitLogUITests/SettingsMainScreenUITests.swift`, `FitLog/FitLog/Utilities/ICloudBackupRowModel.swift`, `FitLog/FitLog/Views/SettingsView.swift`; review round 1, R1-F6, scored 1). Seen again 2026-11-21 (automatic iCloud backup, slice 1, review round 1, R1-F7, scored 1): several changed comment and doc lines are no longer wrapped to the files' usual width (`FitLog/FitLog/Utilities/ICloudBackupFakeStatus.swift`, `FitLog/FitLog/Utilities/ICloudBackupRowModel.swift`, `FitLog/FitLog/Views/SettingsBackupView.swift`, `docs/features/settings-export.md`). Owner: `docs/features/settings-export.md`.
- (qy) The label works out "Today" and "Yesterday" from `Date()` only when it redraws. If the Settings sheet stays open across midnight and the state does not change (or Observation skips notifying on an equal value), the row can keep showing "Today" for a backup that is now yesterday's (`FitLog/FitLog/Views/SettingsBackupRowLabel.swift`; review round 1, R1-F7, scored 4). Owner: `docs/features/settings-export.md`.

**Found 2026-11-05, the inputs follow the "Last time" highlight — the Reader's code review (SAFE TO GATE; eight findings,
all below 8), /capture, ui-reviewer and the gate**
- (lo) `.claude/agents/ui-reviewer.md`'s new line says the inputs ALWAYS match the highlighted set, without the approved
  exceptions — a delete, a warm-up log, the Working / Warmup toggle, a failed save — so the reviewer would flag approved
  behaviour (scored 6). Owner: `.claude/agents/ui-reviewer.md`.
- (lp) No view-level guard that an exercise switch seeds the NEW exercise's key: `InputSeedSetTests` covers only the
  repository, and `testLastTimeBlock` asserts nothing about the inputs after switching to Pull-up (scored 6). Owner:
  `docs/features/logger.md`.
- (ls) `inputSeedSet` repeats fetches: past last time's count `lastWorkingSet` refetches what was already fetched, and an
  exercise change runs `previousWorkoutSets` three times (scored 1). Owner: `docs/features/logger.md`.
- (lt) `testLastTimeBlock`'s weight assertions after a log and after Cancel expect 175, which the old behaviour also
  gives; only the reps checks tell the rule apart — give last time's set 2 its own load in the fixture (scored 2).
  Owner: `docs/features/logger.md`.
- (lu) CLAUDE.md rule #5 says the fallback applies "with no history"; the code and logger.md fall back with no LAST TIME,
  even when today already has sets — "no last time" is the accurate wording (scored 1). Owner: CLAUDE.md.
- (lv) QUESTION for the operator: `Views/CustomExercisesView.swift` ~:277 lists a dimension's options with commas —
  "Stance: Narrow, Wide" — alternatives, not one set's elements; CLAUDE.md's separator rule ("Not a hyphen, comma, or
  period") could be read to cover it (ui-reviewer, unscored). Owner: CLAUDE.md, Conventions.

**Found 2026-11-05, bundle B6 — the Reader's code review (fix first once, scored 20, fixed: the rule version), the replay,
captures, gate and /plant**
- (lh) No test of a strain shift that meets its minimum but stays inside the 0.5 band (scored 6). Owner:
  `docs/features/healthkit.md`.
- (li) `StrainSignalReading.isOff`'s and `ReadinessStrain.offSignals`' doc comments still describe the band alone
  (scored 1). Owner: `docs/features/healthkit.md`.
- (lj) healthkit.md ~:474 carries change history ("raised from 1 bpm on 2026-11-05") inside Current behaviour (scored 1).
  Owner: `docs/features/healthkit.md`.
- (lk) `strainMinimumShift` sits on `ReadinessLogic` beside the strain constants rather than on `ReadinessSignal` with
  `spreadFloor` (scored 1). Owner: `docs/features/healthkit.md`.
- (ll) Audit CLAUDE.md's own length — Anthropic's guidance targets under 200 lines (`docs/decisions.md` 2026-11-05,
  file-size limits). Owner: CLAUDE.md.
- (lm) Thin HRV nights — a night with few HRV samples counts as fully as a well-sampled one (the replay's F4, scored 2);
  the B6 minimums were tuned on a small sample. Owner: `docs/features/healthkit.md`.

**Found 2026-11-04, Progress (PR1), the bar weight and "Last time" — the Reader's code reviews (Progress: eight findings;
the bar weight and "Last time": ten; all below 8), captures, ui-reviewer, gate and /plant**
- (ki) A chosen key that lacks a dimension or holds a value no longer in the catalog: the row's subtitle names the
  default-filled variation while it charts that key, and the detail rebuilds a different key and opens on another
  variation (the Reader, scored 5; the build's own estimate 4). Owner: `docs/features/progress.md`.
- (kj) The Progress overview's all-time `@Query` of working sets re-runs the whole overview — chooser and every row's
  reads — on every set or session save (scored 6; not confirmed that the hidden tab re-renders). Owner:
  `docs/features/progress.md`.
- (kk) No test fails if a row's series, delta or headline go back to the default key while its subtitle stays on the
  chosen one; the chooser's range-start boundary is untested (scored 5). Owner: `docs/features/progress.md`.
- (kl) The chooser and each row take their own `Date()` for the range, so their windows can differ at the start
  boundary (scored 2). Owner: `docs/features/progress.md`.
- (km) Small, Progress: the chooser rescans every working set once per exercise (scored 2); `chosenAttributes` is
  computed twice per row (scored 2); the detail's `onAppear` empty-attributes fallback is now dead (scored 1). Owner:
  `docs/features/progress.md`.
- (kn) The Pull-up overview row sits behind the tab bar in both `progress-01` and `progress-02`, so no picture shows a
  row on a non-default grip (scored 1). Owner: `docs/features/progress.md`.
- (ko) PR tiles credit a different tied session depending on fetch order, so displayed dates depend on load order
  (seen in the re-captured `progress-03b` / `progress-06b`; unscored). Owner: `docs/metrics.md`.
- (kv) A wrapped "Last time" line can end with a dangling " ·" (`logger-13`; scored 4). Owner: `docs/features/logger.md`.
- (kw) The "Last time" block is hard-coded blue, as the old banner was, not the app accent (unscored). Owner:
  `docs/features/logger.md`.
- (kx) `logger-01`'s RIR is tapped after the log, and `logger-07` ("edit-sheet-rir") shows "+ RIR" — the tests'
  intent doesn't match the shots; no logger shot shows a filled RIR pill (unscored). EXTENDED (ui-reviewer, the
  inputs-follow-the-highlight gate): `LoggerScreenshotTests.testRecaptureLogger` taps RIR "2" AFTER Log Set (~:98), so it
  selects the next set's pre-log chip and no logged row carries RIR 2, while its comment (~:94) and the shot names claim
  one — fix the test (set RIR before logging) and its comment. Owner: `docs/features/logger.md`.
- (ky) No screenshot shows "Last time · Today", a band exercise, an edit in progress or a large-text wrap (unscored).
  Owner: `docs/features/logger.md`.
- (kz) Sessions are ordered by local day before start time, so after travel across time zones the wrong session can
  count as last time; identical start times fall to fetch order (scored 3). Owner: `docs/features/logger.md`.
- (la) Each exercise switch now looks history up twice (`selectExercise` and the `.task` re-seed; scored 3). Owner:
  `docs/features/logger.md`.
- (lb) The block's heading (the session's start) and the variation sheet's recap (its finish) can show different days
  for a session crossing midnight (scored 2). EXTENDED (ui-reviewer, the B6 gate): the sheet's recap dates by FINISH with
  a relative "3 Days Ago · Nov 1" (`RelativeDateTimeFormatter`, capitalized), while the "Last time" block dates by START
  with the shared date line (`ActiveWorkoutView` ~:1088-1094, ~:1370-1371). Owner: `docs/features/logger.md`.
- (lc) `LastTimeRecap.doneCount` is used only by tests (scored 1). Owner: `docs/features/logger.md`.
- (ld) An OLDER force-unwrap, `set.bandLabel!` at `SetFormatting.swift` ~:17, which CLAUDE.md forbids — and the gate's
  force-unwrap check (verify-fitlog 4a) did not catch it (unscored). Owner: `docs/features/load-model.md` and
  `.claude/agents/verify-fitlog.md`.
- (le) The logger card's and History card's subtitles and History's delete dialog read `set.attributes` through
  `SetFormatting.variationSubtitle(for:)`, not the `variationKey` (`ActiveWorkoutView` ~:1574, `HistoryView` ~:617,
  ~:467) (unscored). Owner: `docs/features/history.md`.
- (lf) A question for the operator: LM8 (`docs/features/load-model.md`, LOCKED) still calls the hand-captured
  `screenshots/load-model/` frames "the reference", while ui-reviewer now treats their drift as an observation only.
- (lg) TOOLING: the pre-commit hook's check (c) — HEAD must equal the marker's `headSha` — blocks a second gated
  commit from one gate even when every staged blob equals the tested tree, so /stage step 5's "separate gated commits
  per concern" can't work; fix the hook, or /stage's text (2026-11-04, three slices committed together). Owner:
  `.claude/hooks/guard-core.sh` and `.claude/commands/stage.md`.

**Found 2026-11-02, variation titles — the Reader's code review (two rounds), captures, gate and /plant** ((jy) and (ka) are closed — see "Closed follow-up labels")
- (jx) The "marker never cut off" rule has no line in history.md's guard list or the ui-reviewer checklist, and the UI
  test checks only the full text — only the screenshots prove it (scored 6). Owner: `docs/features/history.md`.
- (jz) Custom exercises are looked up from the database several times per title (scored 5). Owner:
  `docs/features/exercise-catalog.md`.
- (kb) An unrecognised variation value shows as the default option, for example "Barbell" (scored 3); an exercise
  missing from the catalog is hidden on Today but shown by raw id in History — older than this slice (scored 2).
  Extended 2026-11-26 (warmup-set-counts, slice 3, 4146735): since that slice Today's in-progress and stale cards name
  an exercise missing from the catalog by its fallback name (`VariationFormatting.exerciseName`, the raw exercise id),
  as History does, instead of hiding it. No Today surface hides such an exercise any more — the Last Workout card and
  the earlier sessions' rows name it through `repo.exerciseNames`, and the routine offer counts a routine's entries
  without a catalog check — so the Today half is settled. Its other half, an unrecognised variation value shown as the
  default option, is unchanged and stays open. (tg) tracks the matching doc wording.
  Owner: `docs/features/history.md`.
- (kc) At the largest accessibility sizes with very many exercises, the names can shrink to "…" (scored 4). Owner:
  `docs/features/history.md`.
- (kd) Small: `seedCappedTitle` has no `return` and repeats the launch wipe; history.md still says the active card
  draws through `exerciseTitle`; `history-09` lacks the "-dark" suffix; the finish sheet repeats a bare-name helper
  (scored 1–2). Owner: `docs/features/history.md`.
- (ke) CHECK AGAINST THE METRICS LOCK: Today's "Top:" compares raw kg across exercises and variations (`TodayView`
  ~:615–619) (unscored). Owner: `docs/metrics.md`.
- (kf) History's delete-variation confirmation names the variation without its exercise — "Delete Flat · Barbell?"
  (scored 4). Owner: `docs/features/history.md`.
- (kg) A question for the operator: a capped title joins a variation part to "+N more" with the same " · ", as in
  "Pull-up, Bench Press · Dumbbell · +1 more". Owner: `docs/features/history.md`.
- (kh) `load-model-04d` now shows an outdated title its README doesn't mention; no screenshot shows the finish chips,
  a capped stale card or a capped detail header. Owner: `docs/features/history.md` and `screenshots/load-model/README.md`.

**Found 2026-11-01, routines linked to weekdays — the Reader's code review (eight findings, all below 8), captures and gate**
- (jm) The v13→v14 migration test skips `WorkoutSet.attributes` (the per-set variation store), though it claims
  every field — the same gap as (jf) (scored 6). Owner: `docs/data-model.md`.
- (jn) A newer backup restored on an older app drops the weekdays — format unchanged by design; one sentence in
  settings-export.md's "What payload.json carries" would say so (scored 3). Owner: `docs/features/settings-export.md`.
- (jo) Today's routine row is chosen at render, so an app left open across midnight shows yesterday's routine until
  it redraws; the date eyebrow too (scored 4 by the review; 2 in the operator's list). Owner: `docs/features/routines.md`.
- (jq) During a workout Today rebuilds the offers every second, over all finished sessions, only to return none
  (scored 3). Owner: `docs/features/routines.md`.
- (jr) The not-a-Coach-write test would stay green if a Coach tool for the days were added — it matches the word
  "weekday", not the command (scored 2). Owner: `docs/features/agent-layer.md`.
- (js) No test feeds a backup with weekdayMask 0 or a stray bit, so the restore's clean-up through `storedMask` is
  unguarded (scored 2). Owner: `docs/features/settings-export.md`.
- (jt) `testRoutineShape` pins the MODEL's fields, not the DTO's — only the round trip catches a field dropped from
  `RoutineBackup` (unscored). Owner: `docs/features/settings-export.md`.
- (ju) No screenshot of the Days section on an empty routine, of two routines offered on Today, or of the row hidden
  during a workout (unscored). Owner: `docs/features/routines.md`.
- (jv) `ReadinessDayMigrationTests`' method name still says V13, though it now migrates under the current schema
  (unscored). Owner: `docs/data-model.md`.

**Found 2026-11-01, Phase 5.4 — the daily readiness history, its code review, captures and gate**
- (jc) RAISED PRIORITY (scored 6) — the store's file protection class is still the deferred default
  (`docs/security.md`, "Deferred hardening — SwiftData store file protection"), and the store now also holds a daily
  health-derived summary. Owner: `docs/security.md`.
- (jd) RELEASE — the privacy policy must state that FitLog's data, the readiness history included, rides in the
  iPhone's own device backup: the Apple 5.1.3(ii) release-review risk the operator accepted (`docs/decisions.md`
  2026-11-01). Owner: the App Store release blockers, with (fu).
- (je) A stale refresh can be recorded — if the detail screen or Settings refreshes first, `TodayView` records the
  older result, so a day can end "Waiting" after the card showed a verdict (scored 6). Owner:
  `docs/features/healthkit.md`.
- (jf) The migration test skips `WorkoutSet.attributes`, though it claims every field (scored 6). Owner:
  `docs/data-model.md`.
- (jg) "Last 7 days" heads the strip and also starts the training line just above it, with a different window
  (scored 6). Owner: `docs/features/healthkit.md`.
- (jh) Small (scored 1–2 each): a failed last save before 6 PM loses that day's record; one invalid number fails the
  whole day's save; after an overnight resume the strip can briefly treat yesterday as today; the UI-test seed
  re-implements the writer; every refresh saves even when nothing changed. Owner: `docs/features/healthkit.md`.
- (ji) The empty ring is faint on the card, and the strip pushes content under the tab bar in some screenshots
  (readiness-01's Steps row, readiness-14's More signals card). Owner: `docs/features/healthkit.md` and
  `screenshots/readiness/README.md`.
- (jj) The restore warning "Replaces all current data" (`SettingsView` ~:404, ~:526) is no longer exact — the readiness
  history survives a restore. Owner: `docs/features/settings-export.md`.
- (jk) The logger's weight step (`ActiveWorkoutView` ~:917–919) ignores a custom exercise's increment
  (`defaultIncrementKg`). Owner: `docs/features/logger.md` and `docs/features/exercise-catalog.md`.
- (jl) Internal "raw reading" phrasing in comments and docs could match HK3's "individual samples"; and
  `docs/features/load-model.md` ~:297 still says schema 12. Owner: `docs/features/healthkit.md`.

**Found 2026-10-29, Phase 5.4 slice 3b (signs of strain over several nights), its code review and its gate**
- (iu) Rounding can make a strain line read "averaging 55 bpm …, usual 55" while saying it's up — a small spread and a
  usual ending in .5 (code review, scored 6). Owner: `docs/features/healthkit.md`.
- (iv) Tests — no test checks the card's VISIBLE strain line, only the spoken text, so it could vanish while learning or
  waiting unnoticed (code review, scored 6). Owner: `docs/features/healthkit.md`.
- (iw) When strain alone raises the colour, the detail screen shows "Compared with your last 60 days" with no reason
  beneath it (code review, scored 6). Owner: `docs/features/healthkit.md`.
- (ix) The fixture rebuilds strain with its own copy of the code, so no test covers the real refresh path (code review,
  scored 4). Owner: `docs/features/healthkit.md`.
- (iy) In time zones where daylight saving starts at midnight — the Azores, Havana, Santiago — the window drops its
  seventh night on the change day (code review, scored 3). Owner: `docs/features/healthkit.md`.
- (iz) The per-night averaging is untested, and the temperature-unit choice is worked out in two places (code review,
  scored 2). Owner: `docs/features/healthkit.md`.
- (ja) `ReadinessStrain.none` could raise a compiler warning and upset the gate's warning count (unscored); the detail
  screen works out the verdict twice per draw; each strain reading stores a direction its signal already implies
  (scored 1). Owner: `docs/features/healthkit.md`.
- (jb) Screenshots: none of strain before a verdict, the strain section on Rest today, or "HRV down"; the card's signal
  list wraps inside "Wrist temperature up" (ui-reviewer, the slice 3b capture and gate). Owner:
  `screenshots/readiness/README.md` and `docs/features/healthkit.md`.

**Found 2026-10-29, the (hy) fix and its gate**
- (is) Extends (ce): set-count wording not built through `SetFormatting.setCountLabel` also at `ReadinessVerdict`
  ~:329 (ui-reviewer, the (hy) gate). Owner: `docs/features/healthkit.md`.
- (it) R4 PART 5 EVIDENCE, extending (em): at the (hy) gate, ui-reviewer skipped readiness-02 and -03, saying they
  don't show the green reason — they do. Owner: `.claude/agents/ui-reviewer.md`.

**Found 2026-10-29, Phase 5.4 slice 3a (temperature in the user's own unit, the sleep floor as a note), its code review and its gate**
- (ij) A question for the operator: "How readiness works" says a short night is "always noted", but there is no note
  while waiting, learning or with not enough data — the operator's wording call. Owner: `docs/features/healthkit.md`.
- (ik) Tests — no test checks the detail screen's note, and `docs/features/healthkit.md` doesn't mark it NO GUARD.
  Owner: `docs/features/healthkit.md` ("Rules for changing it").
- (il) A night from 5 h 59 m 30 s up to 6 h reads "Sleep 6h — under 6 hours", since the display rounds to the minute.
  Owner: `docs/features/healthkit.md`.
- (im) HK15 says "beyond its usual range" without "in its worse direction" — not wrong, but could be misread. Owner:
  `docs/features/healthkit.md`.
- (in) One `docs/features/healthkit.md` sentence says both that Apple says the unit follows the Temperature setting and
  that its docs don't — reword. Owner: `docs/features/healthkit.md`.
- (io) Tests — the locale test skips steps and active energy, the only other locale-dependent figures. Owner:
  `docs/features/healthkit.md` ("Rules for changing it").
- (ip) Screenshots — no shot shows a wrist temperature in °C or °F; every fixture has no reading. Owner:
  `screenshots/readiness/README.md`.

**Found 2026-10-28, Phase 5.4 slice 2b (the Readiness card), its code reviews, its gate and its /plant**
- (hx) PRIVACY — git history still holds the old hand-captured `readiness-01-detail-connected-dark.png` and
  `home-06-readiness-connected-dark.png` ((hd) closed them for the working tree
  only). Rewrite history before the repo is ever made public. Owner: `docs/features/healthkit.md` ("Screenshots").
- (hz) Settings' "Connected" row opens the Readiness detail screen without the training load, so the training-context
  line is missing there (`SettingsView.swift` ~:687; ui-reviewer, the slice 2b gate). Owner:
  `docs/features/healthkit.md`.
- (ia) A question for the operator on HK15: an iPhone-only user, with no Watch, has no HRV and no resting heart rate, so
  the card stays on "Learning your normal" for good. Owner: `docs/features/healthkit.md`.
- (ib) The training-load figure can go stale across midnight (it is recomputed on appearing, on foreground, after the
  primer and when a workout finishes), and "waiting" is judged at refresh time, not as the clock moves. Owner:
  `docs/features/healthkit.md`.
- (ic) Duplication — `ReadinessVerdictLogic.isWorseBeyondBand` repeats `ReadinessArrowTint.of`'s band-and-polarity
  test; and the two-signal count (`isMeasured`, over the deviations) and the note (`usedSignals`, over the display
  states) read two different arrays. Owner: `docs/features/healthkit.md`.
- (id) Simplification — `assess` runs twice per render (the card and its accessibility value, the detail screen's
  computed property); an empty summary can leave a gap; and a redundant check at `ReadinessVerdict.swift` ~:178.
  Owner: `docs/features/healthkit.md`.
- (ie) A `.noSpread` core signal counts as used and, as the third signal, leaves no note — unreachable with real
  HealthKit values (only a non-finite input reaches `.noSpread`). Owner: `docs/features/healthkit.md`.
- (if) Tests — no test of the note for a `.noSpread` third signal, nor that "Not enough data" draws grey;
  `testOrder_learningThenWaitingThenNotEnoughData` doesn't guard learning-before-waiting on its own (/plant V9 —
  `testOrder_learningBeforeWaiting` does). Owner: `docs/features/healthkit.md` ("Rules for changing it").
- (ig) Screenshots — no shot of "Not enough data", nor the detail screen's learning or waiting states, nor light mode;
  `readiness-06`'s taller card pushes the empty state's subtitle under the tab bar; `home-06` shows today's date while
  `home-01` to `-05` show a frozen one. Owner: `screenshots/readiness/README.md`.
- (ih) Stale comments — `ReadinessCardView.swift` ~:16, `docs/features/healthkit.md` ~:487, and
  `scripts/regen-screenshots.sh` ~:38, which still calls the connected card device-only. Owner:
  `docs/features/healthkit.md`.

**Found 2026-10-27, Phase 5.4 slice 2a (true night-time values), its code reviews and its gate**
- (ho) Resting heart rate will often read "no reading last night" in the morning until Apple writes the day's value —
  slice 2b, with waiting. Owner: `docs/features/healthkit.md` (Known issues).
- (hp) A question for the operator: naps inside the sleep day feed "last night". Owner: `docs/features/healthkit.md`.
- (hq) A question for the operator: when readings exist and sleep is tracked but no sample falls while asleep, the row
  says "No data". Owner: `docs/features/healthkit.md`.
- (hr) Wrist temperature is dated by its sample's start, so a night starting before 6 PM lands on the previous sleep
  day — no longer dormant: wrist temperature reads on the operator's phone as of 2026-10-29. Owner:
  `docs/features/healthkit.md`.
- (hs) Stale comments — `HealthKitManager` ~:43, `Readiness` ~:229 and ~:400, `UITestSeed` ~:973 ("36-hour"); and
  `fetchDailyHistory`'s blood-oxygen ×100 line is now dead code. Owner: `docs/features/healthkit.md`.
- (ht) Test gaps — the DST 6 PM boundary, the 00:xx waiting edge, the before-sync test's literal nil, and the
  `RefreshGate` test setting the later clock before the queued calls (so it can't prove the re-run reads a fresh
  clock). Owner: `docs/features/healthkit.md`.
- (hu) Efficiency — build the per-day asleep unions once, not per signal, and run the raw fetches concurrently. Owner:
  `docs/features/healthkit.md`.
- (hv) Simplification — the redundant `<= asOf` filter, the duplicated union-length sum, and `currentReading` only
  passing through to `latest`. Owner: `docs/features/healthkit.md`.
- (hw) `screenshots/golden-set/golden-set-01-comparison-dark.png` shows a known-good answer no longer in
  `golden-set.json` (ui-reviewer, the slice 2a gate). Owner: `docs/testing-the-agent.md`.

**Found 2026-10-25, Phase 5.4 slice 1 (the Readiness engine), its code reviews, its gate and its /plant**
- (he) HRV's distance is measured from ln(raw median), while its MAD is centred on median(ln) — slightly different for
  an even count. Owner: `docs/features/healthkit.md`.
- (hf) No test covers HRV at 0 ms (`hrvLogInputFloorMs`). Owner: `docs/features/healthkit.md`.
- (hg) A warm-up-only session counts its week toward the 2-week chronic minimum. Owner: `docs/metrics.md`.
- (hh) `loadSetRows` and `summary` take separate `since` and calendar inputs, so a caller could cut the oldest
  block. Owner: `docs/metrics.md`.
- (hi) Today's partial bucket enters the baseline and spread for steps, active energy and exercise time (true before
  slice 1 too). Owner: `docs/features/healthkit.md`.
- (hk) `loadSetRows` fetches every set in the store. Owner: `docs/metrics.md`.
- (hl) The stack/band-versus-fallback volume loop now exists in three copies (`sessionVolume`, `totalVolume`,
  `TrainingLoadLogic.window`). Owner: `docs/metrics.md`.
- (hm) The new tests force-unwrap figures (`dev.distance!`, `dev.spread!`), so a broken rule crashes a test and hides
  its later assertions — use `XCTUnwrap`. Plus the second review's five small test and scale findings: the chronic
  test doesn't pin the summing across blocks; the nil rule's "both sides used the fallback" case is untested; the
  spread-window test's baseline assertion can't fail and the window's length is unpinned; the chronic excluded count
  is a 28-day sum, not per week, beside per-week figures; and metrics.md numbers days from 1 while the tests count
  from 0. Owner: `docs/metrics.md` and `docs/features/healthkit.md`.
- (hn) TOOLING — `/brief` fails on this Mac's Python 3.9 (a backslash inside an f-string) and cuts a follow-up's first
  sentence at a full stop inside a quote; and its output is over twice its 20 KB limit, from the follow-up list.
  Owner: `.claude/commands/brief.md`.

**Found 2026-10-24, the (du) trust-by-name slice, its code reviews, its gate and its /plant**
- (gv) MEDIUM — if a saved restore's copy can't get its trusted name, "Restore Complete" still shows, and the "Last
  pre-restore backup" line and the Undo offer an OLDER copy without warning. Owner: `docs/features/settings-export.md`.
- (gw) `markForDiscard` replaces an unreadable or malformed discard marker, stranding the copies it named; a briefly
  unreadable marker reads as malformed. Owner: `docs/features/settings-export.md`.
- (gx) A well-formed discard marker naming an unmarked crash copy makes the clean-up delete it — only the marker's
  format is checked. Hardening: a per-copy marker inside the pending folder. Owner: `docs/features/settings-export.md`.
- (gy) Missing tests: `markForDiscard` with an existing marker; the move aside failing while the delete in place
  succeeds; a new copy stepping past a name on the old list; the Undo still passing `protecting:`. Owner: `docs/features/settings-export.md`.
- (gz) The Known issues entry and step 4b don't name a crash AFTER the save but before the trust rename — the one case
  where the pending copy is the only pre-restore data. Owner: `docs/features/settings-export.md`.
- (ha) Trust only a copy name whose suffix is plain DIGITS — names like `inf`, `nan`, `1e300` parse today, needing a
  1e15 special case, and a huge negative name could crash a restore after its save. This retires the docs' NO GUARD
  note, which also states the wrong limit. Owner: `docs/features/settings-export.md`.
- (hb) If listing the snapshots folder fails, the trusted name's stamp falls back to the clock alone — keeping the copy
  untrusted would be safer. Owner: `docs/features/settings-export.md`.
- (hc) The "Last pre-restore backup" line can show a future date after the clock was set ahead. Owner: `docs/features/settings-export.md`.

**Found 2026-10-24, the (ga) test-isolation slice, its code reviews, its gate and its /plant**
- (gi) DEFERRED — one global `XCTestObservation` tripwire for the whole suite, replacing the 18 hand-armed
  `armRealStateTripwire()` calls (registering it needs a test-bundle principal class). Owner:
  `FitLogTests/TestIsolation.swift`.
- (gj) DEFERRED — sandbox the remaining ~36 test files that build a `WriteCommandExecutor` or `CoachModel` without the
  audio seam, so a delete there would use the real recordings folder. Owner: the test suites
  (`docs/features/voice-notes.md` "Rules for changing it").
- (gk) No test proves the tripwire notices a store-recovery set-aside (`*.corrupt-*`, `*.recordings`,
  `*.corrupt-*.VoiceNotes/`). Owner: `FitLogTests/TestIsolation.swift`.
- (gl) `docs/features/settings-export.md` names a guard for `SnapshotLocation`'s pairing check that no test covers — say
  NO GUARD (or add the test). Owner: `docs/features/settings-export.md`.
- (gm) Nothing calls or tests `ICloudBackup`'s new `service:` seam. Owner: `docs/features/settings-export.md`
  ("iCloud").
- (gn) `AgentCopyEndsWithWorkoutTests` ~:266 still uses the real recordings folder — it only finishes a workout. Owner:
  the test suites.
- (go) `SnapshotLocation`'s pairing check compares paths without resolving symlinks. Owner:
  `Repository/BackupService.swift`.
- (gp) A test helper is duplicated in four files — move it into `FitLogTests/TestIsolation.swift`. Owner: the test
  suites.
- (gq) The tripwire lists the real recordings folder twice per test. Owner: `FitLogTests/TestIsolation.swift`.
- (gr) The UI-test seed `-uitestSeedPreRestore` leaves empty, trusted `pre-restore-<ts>` folders in the simulator app,
  never removed (`Utilities/UITestSeed.swift` ~:869). Owner: `docs/features/settings-export.md`.
- (gs) Progress's range total shows "0 lbs" where other screens show "—" when only stack or band sets contributed
  (`ProgressChartView` ~:163-167; ui-reviewer, the (ga) gate). It now reads STALE BY CODE (ui-reviewer, the 2026-11-04
  gate): `totalVolume` sets the fallback for such sets (`WorkoutRepository` ~:501-503) and the strip then shows "—"
  (`ProgressChartView` ~:199-203); unconfirmed on screen, since no seed logs stack or band sets ((cf)). Owner:
  `docs/metrics.md`.
- (gu) A workout with only warm-up sets shows "0 sets" and no exercise on Today's active card (`TodayView` ~:518-529;
  ui-reviewer, the (ga) gate). Owner: `docs/features/history.md`.

**Found 2026-10-24, the (dn) store-location slice, its three code reviews, its gate and its /plant**
- (gb) `openStore`'s preservation test doesn't reach its file-by-file checks for a wrong-location defect (/plant N6
  failed early, when the fresh open threw) — rework it so the fresh open doesn't depend on the real files moving; and
  its "set aside exactly once" check can't catch a second attempt. Owner: `FitLogTests/StoreLocationTests.swift`.
- (gc) `openStore` loses the original load error when the second open also fails, and the crash message says "after
  preservation" even when nothing was preserved. Owner: `docs/features/voice-notes.md` ("Where the store is").
- (gd) The new log line says "no store file" for a folder or a symlink at the store path too, and voice-notes.md
  quotes it. Owner: `docs/features/voice-notes.md`.
- (ge) Three renamed tests keep their old variable names (`unreadable`, `unlistable`) for a folder that doesn't exist.
  Owner: the test suites.
- (gf) `openStore` takes the schema separately from its configuration, so the two could disagree. Owner:
  `docs/features/voice-notes.md`.
- (gg) The sweep reports "can't tell" as "recovery pending", so logs and tests can't tell the two apart; and the test
  helpers (temp folders, defaults, recordings) are duplicated in four test files. Owner: `docs/features/voice-notes.md`
  and the test suites.
- (gh) TOOLING — Xcode updates itself; after an update, a stale CoreSimulator service blocks every simulator run until
  it is replaced — record the remedy in the shared procedure facts. Owner: `.claude/agents/README.md` ("Shared
  procedure facts").

**Found 2026-10-19, the (dm) recovery-list slice, its seven code reviews, its security review, its gate and its /plant**
- (fu) RELEASE BLOCKER — the repo has no `PrivacyInfo.xcprivacy`, which Apple requires for an app that reads file
  timestamps, and FitLog does (the orphan sweep's modification dates, the staged-copy clean-up's change times). Owner:
  `docs/security.md`.
- (fv) A Settings action to discard recovered data — a recovery's copies folders and lists are never cleaned up, by
  design, so every recording present at a recovery stays (even after its note is deleted), invisible in the app, not in
  the app's export, and in device backups. Owner: `docs/features/voice-notes.md`.
- (fw) A recovery's recordings list and its temporary file don't get `.complete` protection — they hold only recording
  ids. Owner: `docs/features/voice-notes.md`.
- (fx) A crash mid-copy leaves a hidden `.partial` file in a copies folder, which the app never touches; a crash can
  also leave a hidden `.tmp` list file beside the store. Owner: `docs/features/voice-notes.md`.
- (fy) A recovery made BEFORE this change has no list, so its sweep stays off and restores neither replace nor remove
  audio — only a discard action, (fv), can resolve it. Owner: `docs/features/voice-notes.md`.
- (fz) A restore can silently keep the device's recording instead of the backup's — logged only; "Restore Complete"
  doesn't say so. Owner: `docs/features/settings-export.md`.

**Found 2026-10-19, the (eo) test-run script slice, its reviews, its gate and its /plant**
- (fn) `scripts/regen-screenshots.sh` trusts xcodebuild's exit code alone, so a renamed suite runs zero tests and still
  exits 0 — route it through `scripts/run-named-tests.sh`. Owner: `scripts/regen-screenshots.sh`.
- (fo) `verify-fitlog`'s on-demand `testRecaptureLogger` run (~:716–718) has no count check. Owner:
  `.claude/agents/verify-fitlog.md`.
- (fp) `.claude/pinned-simulator.sh`'s header list of the files that source it doesn't name `run-named-tests.sh`.
  Owner: `.claude/pinned-simulator.sh`.
- (fq) The schema guard's run folders accumulate in `$TMPDIR`, since the script deletes nothing. Owner:
  `.claude/hooks/schema-guard-clear.sh`.
- (fr) `--no-skips` can't see a test switched off in a scheme or test plan — none is today. Owner:
  `scripts/run-named-tests.sh`.
- (fs) The RIR chip reads "4+" while the set's pill reads "RIR 4" (`ActiveWorkoutView` ~:686, :1845, :1870;
  `HistoryView` ~:628). Owner: `docs/features/logger.md`.
- (ft) A stack or band exercise can show "First time" although it has history (`ActiveWorkoutView` ~:495–497). Owner:
  `docs/features/load-model.md`.

**Found 2026-10-18, the (dt) staging-sweep slice, its reviews and its gates**
- (fg) MEDIUM — an interrupted UNDO leaves recordings unreachable: its newer safety copy becomes the one Undo picks,
  and a second Undo then prunes the source snapshot that still holds them (`BackupService.restoreFromLatestPreRestoreSnapshot`,
  `pruneOldPreRestoreSnapshots`). Owner: `docs/features/settings-export.md`.
- (fh) Nothing proves `importAudioFiles` CALLS `stagedCopyURL` — a staging name built inline there would still pass
  (`testStagedCopyURL_isWhatTheSweepMatches` checks only `stagedCopyURL`). Owner: `docs/features/voice-notes.md`.
- (fi) The staged-copy clean-up's primary protection — running once at launch, with the launch time as the cut-off
  (`AppDelegate.runVoiceNoteOrphanSweep`) — has no test. Owner: `docs/features/voice-notes.md`.
- (fj) With no model container at startup, the once-per-launch gate is now used up and `reprotectAll` runs — not
  documented; resolving `VoiceNoteStore.directory()` once at launch was not done; and the clean-up's folder listing
  reads every recording's attributes at launch, though only staging names need them
  (`VoiceNoteStore.sweepStagedCopies`). Owner: `docs/features/voice-notes.md`.
- (fk) `voice-notes-01`'s seeded session date is relative — two days before today (`UITestSeed` ~:886) — so the
  screenshot changes on every recapture. Owner: the voice-notes screenshot suite.
- (fl) History's detail footnote (`HistoryView` ~:382) omits the dumbbell ×2 and custom bodyweight exercises. Owner:
  `docs/features/history.md`.
- (fm) On Progress, an archived custom exercise's history can't be reached — the exercise list is built from the
  catalog without archived exercises (`ProgressChartView` ~:116–123). Owner: `docs/features/exercise-catalog.md`.

**Found 2026-10-18, the (dy) import slice, the PR-count fix, the four display fixes, their reviews and their gate**
- (et) The import's no-overwrite test (`testImport_existingSameNameRecording_isNeverOverwritten`) would still pass if
  the old check-then-copy code came back — a test hook could create the file mid-import; and the refusing move
  (`FileManager.moveItem`) isn't truly one step inside iOS. Owner: `docs/features/settings-export.md`.
- (eu) A failed import's or restore's logged raw error can include note or memory text — trim the log to the error's
  type and code (`BackupService.applyPayload`, `restoreReplace`). Owner: `docs/security.md`.
- (ev) A stale comment says `placeRecording` is "the one way" a recording is placed — import now has its own; and the
  import copies a recording before finding it will skip it (`BackupService.importAudioFiles`). Owner:
  `docs/features/voice-notes.md`.
- (ew) If iOS refuses access to a picked file, the import silently does nothing — no message
  (`SettingsView.handleImport`, the bare return). Owner: `docs/features/settings-export.md`.
- (ex) The display tests check the functions each screen calls, not that the screen CALLS them; History's detail
  header date isn't checked; the title check accepts a year that's always shown; and the readout check passes without
  a unit (`SessionVolumeDisplayTests`, `HistoryScreenshotTests`, `ProgressScreenshotTests`). Owner:
  `docs/features/history.md`, `docs/features/load-model.md`.
- (ey) A finished workout with NO working sets — warm-ups only, or empty — still shows "0 lbs", while the logger shows
  "—" (`SetFormatting.sessionVolumeText`; History's per-exercise card, `HistoryView` ~:597–599). Owner:
  `docs/metrics.md`.
- (ez) `docs/features/coach.md` (~:279) still shows only the no-year date form. Owner: `docs/features/coach.md`.
- (fa) On a phone set to a non-Gregorian calendar, the year can appear as an era number without its name, and the
  start-time text and the cards use different calendars (`SessionFormatting.dateLabel`, `startTimeLabel`). Owner:
  `docs/features/history.md`.
- (fb) History's detail now shows the same date twice — the title and the header (`HistoryView` ~:313, ~:379). Owner:
  `docs/features/history.md`.
- (fc) In the logger only the variation card's "—" rule is left (`ActiveWorkoutView` ~:1588): since
  logger-strip-warmup-count slice 1 (2026-11-26, e7adaf4) the totals strip has no "—" at all — its line lives in
  `ActiveWorkoutTotalsLine` and only ends early ((tk)). Progress's summary strip and History's per-exercise cards use
  the rule's older form. Owner: `docs/metrics.md`.
- (fd) In January, seeded test dates from the previous year will gain a year on the History and Analytics
  screenshots (`UITestSeed`, relative dates). Owner: the History and Analytics screenshot suites.
- (fe) `logger-07` is mislabelled — its test taps RIR "2" after logging, which selects the NEXT set's choice
  (`LoggerScreenshotTests.testRecaptureLogger` ~:95), so 07 and 07b show the same nil state. Owner:
  `docs/features/logger.md`.
- (ff) A question for the operator: the "Set N target" banner it asked about is gone — the "Last time" block replaced
  it (2026-11-04, 10974b6). Should the block stay visible while a set is being edited? Today it does, with its highlight
  unchanged (`ActiveWorkoutView` `lastTimeBlock`).

**Found 2026-10-17, the (dz) delete slice, its reviews and its gate**
- (ep) VN4's wording still says `deleteVariation` has "both note-delete loops" — it now has one — and names the
  funnel's older form (`deleteAudio(forId:)`, where the repository's deletes call `deleteAudio(forId:in:)`). Lock
  wording, for the operator. Owner: `docs/features/voice-notes.md`.
- (eq) Two optional tests: that the finish sheet's held session is intact after a rolled-back failure
  (`session.isDeleted`, and a read), and that a recording which can't be deleted is logged, not thrown
  (`VoiceNoteStore.deleteAudio(forId:in:)`). Owner: `docs/features/history.md`, `docs/features/voice-notes.md`.
- (er) The finish sheet's Save still ends the workout and closes the sheet when the save fails, losing the typed
  note (`FinishWorkoutSheet.saveWorkout` ~:258-272). Owner: `docs/features/logger.md`.
- (es) The e1RM label reads three ways across screens — "Best e1RM" (logger), "E1RM" (History), "EST. 1RM"
  (Progress); none is locked. Owner: `docs/metrics.md`.

**Found 2026-10-17, the (dc) re-record slice, its reviews and its gate**
- (eg) In Apple's rare replace failure, when the new take goes in instead, the OLD take stays wherever Apple left it —
  outside `VoiceNotes/`, without `.complete` protection, and never cleaned up (`VoiceNoteStore.placeRecording`,
  branch (b)). Owner: `docs/features/voice-notes.md`.
- (eh) A "kept" recording can't actually be recovered — nothing points to it, and the launch's temp sweep removes it
  (`placeRecording` branch (c); `TempFileSweeper`'s recording temps). Owner: `docs/features/voice-notes.md`.
- (ei) The restore's import still deletes its staged copy after a failure (`BackupService.importAudioFiles`, restore
  mode), while `placeRecording`'s contract says callers mustn't — harmless today, since the backup holds the original.
  Owner: `docs/features/settings-export.md`.
- (ej) `placeRecording`'s contract comment sits on the key constant (`originalItemLocationKey`), not on the function.
  Owner: `docs/features/voice-notes.md`.
- (ek) The logger's stop-on-failure (`ActiveWorkoutView.attachRecording`) has no test — moving the attach steps into a
  testable type would allow one, and a gate check could forbid `deleteAudio` inside the two attach functions. Owner:
  `docs/features/voice-notes.md`.
- (el) The recovery logic is nested three branches deep inside one catch (`placeRecording`) — a small helper would
  make it clearer. Owner: `docs/features/voice-notes.md`.
- (em) R4 PART 5 EVIDENCE: ui-reviewer is inconsistent between runs — on an unchanged screenshot it called the
  edit-mode buttons equal, after the previous gate measured Cancel narrower ((dd)); and it reports a different
  screenshot total each run (74, 98, 133). Owner: `.claude/agents/ui-reviewer.md`.
- (en) A question for the operator: the logger marks a warm-up with a "Warmup" caption (`ActiveWorkoutView` ~:1805),
  while History uses a "W" chip (`HistoryView` ~:610); neither is locked.

**Found 2026-10-17, the restore-during-a-workout slice, its review and its gate**
- (eb) If a workout starts during an iCloud restore's download, the refusal comes only after the full download, and
  its alert is set on a Settings sheet already closed, so the user isn't told (`SettingsView.restoreFromICloud`).
  Owner: `docs/features/settings-export.md`.
- (ec) When the in-progress check itself fails, "The backup couldn't be applied. Nothing was changed." reads oddly,
  since no backup has been applied yet (`BackupService.refuseIfWorkoutInProgress`). Needs approved wording. Owner:
  `docs/features/settings-export.md`.
- (ed) `RestoreWorkoutInProgressUITests`' "nothing else opened" checks are instant, so a confirmation appearing a
  moment later wouldn't be caught. Owner: `docs/features/settings-export.md`.
- (ee) Restore from iCloud's entry-point check has no test — the simulator can't reach its button without a
  signed-in iCloud account (SE9). Owner: `docs/features/settings-export.md`.
- (ef) The "Finish Your Workout First" alert has no screenshot. Owner: the settings screenshot suite.

**Found 2026-10-16, the (dk) restore slice, its reviews and its gate**
- (dv) After a successful restore, a recording that fails to copy is only logged — the user still sees "Restore
  Complete". Telling them needs approved wording. Owner: `docs/features/settings-export.md`.
- (dw) LOW — a failed restore's rollback discards any unsaved edit made elsewhere in the app before the restore began;
  and the launch clean-up deletes a leftover full data copy on the main thread before the first screen. Owner:
  `docs/features/settings-export.md`.
- (dx) `screenshots/home/home-05-empty-finish-dialog-dark.png` is stale — it lacks the volume figure Today's
  last-workout line now shows (found by the (dk) gate's ui-reviewer). Owner: the home screenshot suite.
- (ea) `docs/security.md` cites `BackupService.swift` line numbers (`:31-38`, `:160`) that are out of date. Owner:
  `docs/security.md`.

**Found 2026-10-16, the orphan-sweep slice and its code reviews**
- (do) A gate check forbidding any call to the orphan sweep outside the AppDelegate's once-per-launch gate
  (`LaunchSweepGate`) — the call site has NO GUARD today. Owner: `.claude/agents/verify-fitlog.md`.
- (dp) LOW — if the container isn't ready at startup, the `.complete` re-protection pass is skipped too; the startup
  order relies on behaviour Apple doesn't document (the App value's properties initialised before
  didFinishLaunching); and the startup work grows with history (the sweep reads every note and session on the main
  thread). Owner: `docs/features/voice-notes.md`.
- (dq) The "Database Recovery" alert says "on the previous launch", but it appears on the SAME launch the recovery
  happened (`ContentView` ~:87–90). Owner: CLAUDE.md "Data safety" (the store-recovery rule).
- (ds) `docs/features/history.md` says each History row shows set notation, but `SessionRow` (~:50–60) shows only the
  title, date, set count, volume and duration. Owner: `docs/features/history.md`.

**Found 2026-10-14, docs restructure R4 part 4 (batch 4: settings-export, healthkit)**
- (dh) Code comments citing old facts or section names, found by batch 4. `Utilities/Readiness.swift` ~:137
  ("healthkit.md #7", now HK7), ~:63 ("any °F display conversion is Stage 3's job" — the conversion now exists, in the view
  layer's `ReadinessFormat.text` (Phase 5.4 slice 3a); only the "Stage 3" label is stale) and ~:78–79 (`isWatchDependent` "drives the state-4 explanatory copy" — it doesn't;
  `unavailableCopy` switches on the signal). `Views/HealthPrimerView.swift` ~:8, :77 and :89 (backing out "returns to
  Today" — it returns to wherever the primer was opened, Today or Settings). `Repository/BackupService.swift`
  `restoreReplace`'s comment ("Clear all 6 tables" — it clears eight models) and ~:136–139 (the store schema
  is "currently v8" — it is 12; and the build "ships zero networking" — Coach is a network user). `Views/SettingsView.swift`
  ~:987 and ~:1210 (the feedback export "reuses the backup share-sheet path" — it uses a plain
  `UIActivityViewController`, not `ExportShareSheet`) and ~:1286 (points at "iCloud backup", now "iCloud backup and
  restore"). `FitLogTests/BackupCouplingGuardTests.swift` ~:11 ("each of the six models" — it pins eight, plus
  `AgentTurn` as excluded). Comment-only. Owners: `docs/features/healthkit.md`, `docs/features/settings-export.md`.

**Found 2026-10-12, the re-pin gate and the portrait lock**
- (df) A question for the operator: the Progress charts draw smoothed curves (`.catmullRom`,
  `Views/ProgressChartView.swift` ~:287, :460), which can bulge above or below the real points. Owner:
  `docs/features/progress.md`.

**Found 2026-10-12, the (db) fix**
- (dg) LOW — `AgentTurn.errorMessage` stores raw HTTP error bodies, up to 4,000 characters
  (`Agent/OpenAIResponsesProvider.swift` ~:55-60), which may echo a masked fragment of a key; the DEBUG feedback
  export prints it. Consider redacting before storing. Owner: `docs/features/agent-layer.md`.

**Found 2026-10-12, docs restructure R4 part 4 (batch 3: exercise-catalog, voice-notes)**
- (cx) Voice notes: the logger never cancels a recording in progress when it disappears or leaves the foreground (it
  stops only playback — the finish sheet does cancel); and a recognizer that returns neither a final result nor an
  error would leave a card "Transcribing…" (not seen on a device). Owner: `docs/features/voice-notes.md`.
- (cy) Exercise catalog: `ExerciseCatalog.all` never sorts the bundled exercises — it relies on the JSON being written in
  `sortOrder`; and Coach's `create_custom_exercise` does not cap variations at 2 (the limit is only in the tool
  description). Owner: `docs/features/exercise-catalog.md`.
- (da) The voice-note file side of cleanup: the calls that use the real folder (`deleteAudio(forId:)` and the rest)
  have no automated test, because `VoiceNoteStore.directory()` is not injectable (decisions.md 2026-08-01). The
  orphan sweep's logic and `reprotectAll(in:)` are tested on temp folders (2026-10-16), and the delete funnel itself is
  now exercised against a temp folder through `deleteAudio(forId:in:)` (`WorkoutDeleteAllOrNothingTests`, 2026-10-17);
  only the real-folder call stays untested. Owner:
  `docs/features/voice-notes.md`.

**Found 2026-10-12, docs restructure R4 part 4 (batch 2: routines, analytics, load-model)**
- (cr) The start-from-routine queue has no test: nothing references `RoutineQueueEntry`, the seed on appear or the
  "Next in routine" cue, and `RoutinesScreenshotTests.testStartFromRoutineMenu` asserts only that the "Start Workout"
  button exists — not the menu or the queue. Owner:
  `docs/features/routines.md`.
- (cs) The weigh-in log: `UserDefaultsKeys.defaultBodyweightKg` is retired but still defined and set by `UITestSeed`;
  and the Settings weigh-in field is cleared even when the save fails, losing the typed value. Seen again 2026-11-19
  (Settings — safe confirmations and honest weight fields, slice 3, review round 1, R1-F2, scored 2): the clear now
  lives in `BodyWeightField.takeKilogramsToLog()` (`FitLog/FitLog/Utilities/BodyWeightField.swift`), which empties the
  field before `SettingsView.logWeight()` tries the write, so a fix must change both files; no stored data is lost.
  Owner: `docs/features/analytics.md`.
- (ct) Coach's `log_set` on a custom stack or band exercise stores the set with no pin position or band label
  (`ConfirmedAgentWrite` passes nil for both and nothing refuses it). Owners: `docs/features/load-model.md`,
  `docs/features/agent-layer.md`.
- (cu) A dedicated stack/band progress view (for example position over time) — Progress excludes stack and band
  exercises today. Owner: `docs/features/load-model.md`.
- (cw) Bring R4 batch 1's locks (`docs/features/history.md`, `logger.md`, `notifications.md`, `app-lock.md`) to batch
  2's RAW-EXACT block layout — the label, the raw archive text, any amendment with its original beneath, then the
  metadata — so their spacing and list structure match the archives exactly (for example HI7's flattened sub-list). A
  docs-only pass, beside batch 4. Owners: those four docs.

**Found 2026-10-12, docs restructure R4 part 4 (batch 1: history, logger, notifications, app-lock)**
- (cl) Notification permission is fire-and-forget: `NotificationService.requestPermission` ignores the result and
  stores nothing, so there is no in-app hint when notifications are denied. Owner: `docs/features/notifications.md`.
- (cm) Notification categories and actions (for example "Log next set" from the banner) are not designed. Owner:
  `docs/features/notifications.md`.
- (cn) The Face ID reason strings ("Unlock FitLog", "Enable App Lock", "Disable App Lock") are English-only. Owner:
  `docs/features/app-lock.md`.
- (cp) Two source files point at sections the R4 batch-1 restructure renamed: `Utilities/SessionFormatting.swift` ~:6
  (§"Session title" → `docs/features/history.md` HI7) and `FitLogTests/LoggerVariationChoicesTests.swift` ~:12
  ("single representation" → `docs/features/logger.md` "One representation of the current variation"). Also, from R4
  batch 2: `Views/ActiveWorkoutView.swift` ~:285 (a resume "falls back to the normal lastExerciseID seed" — now
  `LoggerResumeSeed`); `Utilities/LoadMode.swift` ~:118–120 ("called from THREE places" — now LM5, one function, every
  caller) and ~:58 ("Write-path invariant" → `docs/features/load-model.md` "The write path"); old routines labels —
  "LOCKED #5" in `FitLogTests/AgentLibraryToolsTests.swift` ~:83 (→ RT5), "LOCKED #6" in `Agent/AgentDomain.swift`
  ~:336 (→ RT6), and "#13" in `FitLogTests/RoutineNameRuleTests.swift` ~:5, ~:33, `Utilities/RoutineNameRule.swift`
  ~:3, `Views/RoutineNameSheet.swift` ~:5 and `Views/RoutinesView.swift` ~:206 (→ RT13). From R4 batch 3:
  `Views/CustomExercisesView.swift` ~:8 (says logging against stack/band is still to come); and old
  section names and labels — `Utilities/CustomExerciseNameRule.swift` ~:3 ("Exercise names are unique" → EC6),
  `Agent/AgentDomain.swift` ~:31 (exercise-catalog's STANDING rule → `docs/features/load-model.md` LM1),
  `FitLogTests/VoiceNoteStoreTests.swift` ~:61 and `FitLogTests/BackupFormatTests.swift` ~:9 ("Testing limitations" →
  voice-notes.md "Rules for changing it"), `FitLogTests/NoteClearRuleTests.swift` ~:9 and
  `Agent/WriteCommandExecutor.swift` ~:367 ("decision #5" → VN5). From the (dz) slice: `Views/FinishWorkoutSheet.swift`
  ~:6-8 (the comment on `onEnded` still says it fires "BEFORE any delete" — LG18 as amended 2026-10-17: only after a
  successful `deleteSession`). Repoint them in the next
  gated slice (a source change needs a compile). Owners: `docs/features/history.md`, `docs/features/logger.md`,
  `docs/features/routines.md`, `docs/features/load-model.md`, `docs/features/voice-notes.md`,
  `docs/features/exercise-catalog.md`.

**Found 2026-10-10, the temp clean-up gate ((bs))**
- (cg) An iCloud backup that fails after building its package leaves `tmp/FitLogBackup.fitlogbackup` behind
  (`ICloudBackup.backUp`); the temp sweep deliberately doesn't match that name. Owner:
  `docs/features/settings-export.md`.
- (ci) On Today, the Resume button covers the end of the Last Workout line (`home-01`, `home-03`).
- (cj) `home-05` is stale: it lacks the Last Workout card's volume figure (`TodayView` ~:535).
- (ck) Test gap: `SettingsView` reverting to a bare share sheet (without `ExportShareSheet`) would not be caught by a
  unit test.

**Found 2026-10-10, the combined gate (the sleep icon + the display fixes)**
- (cd) Teach the git hook's commit guard to accept a HEAD that moved ONLY through commits whose files all match
  the tested tree, so two concerns gated together can be committed separately — and align /stage step 5.6, whose
  two-commit wording predates a working guard (`docs/decisions.md` 2026-10-10, the commit note). Owners:
  `.claude/hooks/guard-core.sh`, `.claude/commands/stage.md`.
- (ce) Move the remaining set-count formatting to `SetFormatting.setCountLabel` — `CustomExerciseInput` ~:63,
  :68–69; Coach's cards in `ConfirmedAgentWrite` ~:537, :588, :1253, :1256, :1259; and `ActiveSessionContext` ~:67.
  Their text is correct today, but the plural logic is duplicated.
- (cf) No test seed logs stack or band sets, so no screenshot shows the excluded-volume note on Progress (or the
  session screens' stack/band notes outside the hand-made load-model shots).

**Found 2026-10-10, the gate before the sleep fix** ((cc), its one follow-up, is closed — see "Closed follow-up labels")

**Found 2026-10-10, the gate before the screenshots slice, and phone sittings 3–4** ((bu) is closed — see "Closed follow-up labels")
- (bv) A failed export shows no message (`SettingsView` ~:1197, `try?`). Owner: `docs/features/settings-export.md`.
- (bx) Cosmetic: a dangling "·" in `logger-09`, and no y-axis ticks on two flat Analytics fixtures
  (`analytics-03`, `analytics-09`).
- (by) A question for the operator: the rest card hides while a set is being edited (`ActiveWorkoutView` ~:162),
  and no doc says whether that is intended. Owner: `docs/features/logger.md`.

**Found 2026-10-09, the git-hooks slice**
- (bq) Consider making the schema token check its CONTENTS as well as its age — that the migration simulation
  passed and the backup was confirmed — so a token written by hand can't pass. Today only
  `schema-guard-clear.sh` writes it, and only after both. Owner: `.claude/hooks/guard-core.sh`.

**Reopened 2026-10-06, the (bk) gate**

## Known limitations, features, deferred work and candidates

- **KNOWN ISSUE — the wrist-temperature read (Phase 2 item c).** Wrist temperature now READS on the operator's
  phone (operator, 2026-10-29), after reading empty since Phase 2, when a direct query returned count=0 while the
  operator's Health export held samples. The probable cause of the change is Phase 5.4 slice
  2a's move to a raw-sample query (`fetchRawSamples`) — not proven. It stays OPEN until the device check passes
  (`docs/device-signoff.md`, "Wrist temperature's sleep day"); with readings arriving, (hr) is no longer dormant.
  Since Phase 5.4 slice 3b wrist temperature also feeds signs of strain (HK16), so its read can change a colour.
  On 2026-10-06 (operator decision) it absorbed, as one item, the four
  wrist-temperature device checks — the read-access check, "Wrist temp reads as a sensible absolute",
  "Wrist temp shows a value…" and the wrist half of the overnight-window check; their wording is kept in
  `docs/device-signoff.md` → "Retired and moved checks". Owner: `docs/features/healthkit.md` (KNOWN ISSUE).
- **KNOWN ISSUE — the primer flash on Deny (Phase 2 item d, cosmetic).** The Health primer briefly re-appears
  for a split second during the Deny transition before landing on Today. Moved from the device checks on
  2026-10-06 (operator decision; wording kept in `docs/device-signoff.md` → "Retired and moved checks"). Owner:
  `docs/features/healthkit.md`.
- **KNOWN LIMITATION — finished sessions are not editable through Coach.** Since 2026-11-29 a finished
  workout can be changed in History, in the session detail's edit mode (`docs/features/history.md` HI8, HI9;
  "FEATURE — Edit finished workouts" below); Coach still can't change one. "Copy as-is and fix it afterwards"
  is therefore not a valid workaround through Coach: the fix is made by hand in History. Copies made before
  2026-09-26 may have stored RIR 0 on sets whose source had no RIR; those need manual correction if they matter.
- **FEATURE (operator-approved 2026-10-05; the operator schedules it) — Edit finished workouts.** Make a
  finished workout editable from BOTH History and Coach through ONE shared write path; Coach's card names the
  workout and its date. Since 2026-11-28 two features, History first and Coach second, sharing one save path
  (`docs/decisions.md` 2026-11-28). **History's half is built** (the feature "history-edit-finished-workout",
  slices 1–7, 2026-11-29; it waits for the operator's iPhone test): an edit mode on the session detail — edit a
  set's load, reps, RIR and kind; delete a set; add a set to a variation already in the workout; an edit never
  moves a workout in time (`docs/features/history.md` HI8, HI9); the History row follows an edit at Back. Its design answered the open questions (`docs/decisions.md`
  2026-11-28): the save methods never treated `finished` as terminal; every metric is computed at read time;
  FitLog never writes to Apple Health; History edits a set in its own sheet, not the logger. **What remains is
  Coach's half:** it requires per-workflow id-source scoping first (below), and Coach's card names the workout
  and its date. Until it ships, Coach must not edit finished workouts.
  - Note for Coach's half: Coach's copy instructions still tell the model "a finished workout can't be
    edited" (`Agent/CoachModel.swift:1047`, the copy overrideGuard; `Agent/WriteToolExecutor.swift:147`,
    `start_session`'s description), which is no longer true for the user in History; to settle with
    `docs/features/coach.md` C19 in Coach's feature.
- **FEATURE (operator-approved 2026-10-31; NEXT item 4, third) — Routines linked to weekdays** ✅ DONE (2026-11-01,
  5f77be9 — schema v14; RT14, `docs/decisions.md` 2026-11-01). A routine can be
  assigned to weekdays, so FitLog knows today's planned exercises — many people follow a fixed weekly
  plan. It unblocks Phase 5.4 slice 4, redesigned. A small Routines feature WITH a schema change, under the usual
  migration routine (sim + JSON backup); its design, locks and wording come to the operator. Owner:
  `docs/features/routines.md`. See `docs/decisions.md` 2026-10-31.
- **DEFERRED — Copy-time overrides (Fix 2).** Apply a requested change during the copy. Sequence it only
  after "Edit finished workouts" is scoped; requires the copy overrideGuard to become conditional first
  (below).
- **LOW-PRIORITY follow-up — tighten write_exercise_note's resolve-and-snap.** With one logged variation, the
  snap maps ANY non-matching key onto it, including a valid but different variation; refuse that case (a
  formatting near-miss can still snap). `docs/decisions.md` 2026-10-01.
- **DEFERRED, from the Coach architecture review (`docs/decisions.md` 2026-09-29):**
  - Write-tool payload reduction — all 24 write schemas (~5,600 tokens) ride every turn; gate the large
    clusters behind a lazy-tool step, or out of read-only turns.
  - Per-workflow id-source scoping — REQUIRED before Coach edits finished sessions (History's edit mode does
    not need it).
  - Make the copy overrideGuard CONDITIONAL — REQUIRED before copy-time overrides.
- **Copy residuals (known, non-blocking):** a copy step can still burn its rounds and end "Stopped before
  finishing"; prose authored during a turn can contradict a correction made at settle (see (bc)); the text
  separator fixes cross-round concatenation only, not two text items within one round.
- **Carried from 5.3 (not blocking):**
  - Surface `variationKey` on `AgentExerciseNote`, so targeting an existing note is first-class.
  - The session-note TEXT as a standalone write (today it rides `finish_session`).
  - Small carried drift: the stale `load-model-04d` screenshot → (v).
  - `GoldenSetScreenshotTests.swift:34` — a single-shot hittable nudge; convert to `scrollUntilFullyVisible`
    only if it ever flakes.
- **Xcode 27 watch-list (pre-flight before the next SDK or toolchain bump):** PreviewProvider → `#Preview`;
  init-accessor ordering under Swift 6.4; the speculative UIScene-lifecycle-mandatory and
  Liquid-Glass-opt-out removal (TN3187).
- **DEFERRED — SwiftData store-file protection class** (Phase 3 security deferral (i)): the store stays at
  `CompleteUntilFirstUserAuthentication`; raising it needs its own investigation of write-while-locked paths.
  Owner: `docs/security.md` → "Deferred hardening".
- **PARKED — History-tab calendar flicker** (Phase 3/4 carry (a)): a one-frame overlap of the day numbers on
  a momentum return to the top; four theories disproven; mechanism measured; reopen conditions and the next
  step (the `.inline` diagnostic) in `docs/decisions.md` 2026-08-10.
- **PARKED — streaming voice-note transcription** (Phase 3/4 carry (c)): live
  `SFSpeechAudioBufferRecognitionRequest` during recording, to fix long/paused-note truncation; its own focused
  effort; stays on-device (`docs/features/voice-notes.md` VN8, formerly LOCKED #8). Owner: `docs/features/voice-notes.md`.
- **CANDIDATE — docs staleness/consistency audit:** find drift (a doc claiming behaviour the code no longer
  has; two docs contradicting; the routing table incomplete), never trim `docs/decisions.md`. R4 parts 4–5
  are its current vehicle.
- **FEATURE candidates (future):** an LLM readiness analysis above the verdict on the Readiness detail screen (HK2),
  with Coach's Health tools (Phase 5.4 slice 5). HK1, as amended 2026-10-28, shows a verdict and no numeric score.
  Owner: `docs/features/healthkit.md`.
- **CANDIDATE — Sign in with ChatGPT, as an optional extra for subscribers (operator, 2026-10-06).** Coach must
  be available to ALL users, so Sign in with ChatGPT — plan usage only for Plus and Pro subscribers, and
  currently gated for paid closed-source apps — is not Coach's path now. The API-key server proxy (p) stays the
  release path. Revisit later as an optional extra for subscribers.

### Carried from earlier phases

- **Phase 3 item 2** — backup inclusion: the app's own backup carries audio, routines and settings (the 4.0
  container); still open per `docs/security.md` review #5, #3(b) — whether voice audio stays in iCloud/Finder
  device backups (`isExcludedFromBackup`).
- **Phase 3/4 carry (d)** — analytics-07/08 shared frame: `analytics-08` re-converges on a full regen;
  optional, low-stakes.
- **Phase 3/4 carry (e)** — the minor untested Tier-1/edge device checks — ✅ settled 2026-10-10: the audio-off
  restore cleared in the simulator (2026-10-08), the single-latest iCloud overwrite on the phone (sitting 4);
  the storage-full (2026-10-06) and download-gate (2026-10-10) checks retired as known limitations (operator
  decisions; `docs/device-signoff.md` → "Retired and moved checks").

## Release readiness

Before an App Store release:
- (p) the API-key server proxy, and (ar) the server-side controls and quota identity.
- **Release-entitlement reconcile** (Phase 3/4 carry (b)): the Release config lacks the iCloud keys the Debug
  config has; confirm a Release/TestFlight build backs up to iCloud — an operator Xcode-GUI task
  (`docs/decisions.md` 2026-08-07). The device check lives here since 2026-10-06 (operator decision): it blocks
  the App Store, not Phase 3; its wording is kept in `docs/device-signoff.md` → "Retired and moved checks".
- **Exercise-library expansion** (Phase 4 carry (f)): growing the catalog past six is a DATA task — edit
  `Resources/exercise-catalog.json`, bump `catalogVersion`; no code, no migration.
- **Store fixtures hold real personal data** (Phase 4 carry (g)): `store-v8.sqlite` / `store-v9.sqlite` are
  the operator's training history — a deliberate re-decision (scrub, synthesize or exclude) if the repo is
  ever made public.

## Scope

v1 shipped the full logging loop for the six exercises, signed bodyweight load, volume/e1RM/PRs, the rest
timer, plate math, per-variation notes and JSON export/import. v2 adds the phases below. Every new capability
is built with a clean callable interface, so the agent layer orchestrates it through tools rather than a
retrofit.

## v2 Phase sequence

One line per phase; the detail is in `docs/decisions.md` under each date, and in the archive.

- **v1 Phase 1 (data layer) and Phase 2 (UI)** — ✅ DONE (before v2). Archive → "v1 Build status".
- **"FitLog v2 — Phase 0 (Foundations)"** — ✅ DONE 2026-07-23 (hardening 2026-07-18; the gate certified).
- **"FitLog v2 — Phase 1 (Analytics)"** — ✅ DONE 2026-07-25 (five read-only metrics; the gate made real).
- **"FitLog v2 — Phase 2 (HealthKit + Notifications)"** — ✅ DONE — built 2026-07-28; device sign-off complete
  2026-10-12 (`docs/archive/device-signoff-phases-2-2b-3-2026-10-12.md`).
- **"FitLog v2 — Phase 2b (Routines/Templates + Voice notes)"** — ✅ DONE — built 2026-08-03 (schema v6–v8);
  device sign-off complete 2026-10-12 (`docs/archive/device-signoff-phases-2-2b-3-2026-10-12.md`).
- **"FitLog v2 — Phase 3 (Security & Backup)"** — built 2026-08-08 (Face ID, local + iCloud backup, CRUD
  toast; its Tier-2 checks signed off); ✅ DONE — device sign-off complete 2026-10-10
  (`docs/archive/device-signoff-phases-2-2b-3-2026-10-12.md`).
- **"FitLog v2 — Phase 4 (Schema expansions)"** — ✅ DONE 2026-08-10 (load mode v9, custom exercises v10, JSON
  catalog; device-migrated).
- **"FitLog v2 — Phase 5 (Agent layer)"** — IN PROGRESS. Owner docs: `docs/features/agent-layer.md`,
  `docs/features/coach.md`.
  - **5.1 — Foundations + note analysis** — ✅ core complete 2026-08-18 (schema v11, `AgentTurn`); its
    deferred hardening shipped in 5.2.
  - **5.2 — Conversational read + learning loop** — ✅ DONE 2026-09-18: feature and docs complete
    2026-08-30 (Coach, golden set, memory, schema v12); its one Tier-2 item, Build 8a, ticked 2026-09-18.
  - **5.3 — Command layer + write tools** — ✅ CLOSED 2026-09-19 (device-signed 2026-09-18).
  - **5.3b — Routines + custom-exercise agent writes (Family 4)** — ✅ DONE 2026-09-19 (device-signed).
  - **5.3c — Coach multi-step continuation + faithful copy + orchestration (Issue A)** — ✅ CLOSED 2026-09-24
    (device-signed).
  - **Since the 5.3c close** — IN PROGRESS: the operator's sequence (NEXT, above; latest done: R4 part 3,
    2026-10-06); its finished items are in
    the archive and `docs/decisions.md`, its device checks in `docs/device-signoff.md`.
  - **5.4 — the Readiness card, with Coach on top** — IN PROGRESS, the first feature (NEXT item 4); slice 1 ✅ DONE
    (2026-10-25, 2dc10dc), slice 2a ✅ DONE (2026-10-27, 36b77cf), slice 2b ✅ DONE (2026-10-28, dd6bc43), slice 3a ✅ DONE
    (2026-10-29, bcf2347), (hy) ✅ DONE (2026-10-29, 2b795bc), slice 3b ✅ DONE (2026-10-29, 313f935), slice 4 PARKED in its RIR form (2026-10-31, `docs/decisions.md` 2026-10-31), the daily history ✅ DONE (2026-11-01, 75b4c48 — schema v13), routines linked to weekdays ✅ DONE (2026-11-01, 5f77be9 — schema v14), variation titles ✅ DONE (2026-11-02, e63467a), Progress's most-trained variation (PR1), the bar weight ((dl)) and the "Last time" block ✅ DONE (2026-11-04, 10974b6), bundle B6 ✅ DONE (2026-11-05, d06811b), the inputs follow the highlighted set ✅ DONE (2026-11-05, 798ce79 — rule #5 amended), the move to the new development Mac ✅ DONE (2026-11-07, e3036ff); Xcode 27.2 with a second gate ✅ DONE (2026-11-07) and the old Mac's git-ignored files checked ✅ DONE (2026-11-07); NEXT the new Mac's two remaining steps (the first phone install after a fresh backup, the old Mac's files deleted), then the file-size limits, then the night-time resting heart rate (design), then the alternation helper, then slice 4 redesigned, then slice 5. REDEFINED 2026-10-25 as a Readiness
    card that connects recovery to training, with Coach on top — the operator's decisions in principle are in
    `docs/decisions.md` 2026-10-25. SLICES, in order: (1) baselines and deviations for all nine signals, plus
    training load — ✅ DONE (2026-10-25, 2dc10dc); (2) the card — 2a ✅ DONE (2026-10-27, 36b77cf): true night-time values, (bz)
    foreground refresh, waiting (logic only) and arrows that follow the engine; 2b NEXT: colour, verdict, reasons,
    suggestion, raw numbers a tap away, the waiting state on the card, the "How readiness works" ⓘ and the HK1
    amendment (NEXT item 4); (3) the strain and illness pattern, after
    fixing wrist temperature reading empty; (4) "ready to push" suggestions from lifting history — PARKED in its RIR form (2026-10-31), to be redesigned on double
    progression for today's planned exercise once routines are linked to weekdays; (5) Coach's
    Health tools and the separate Health permission. The daily stored card ✅ DONE (2026-11-01, 75b4c48) and the AI analysis join where they
    fit. BACKGROUND — the earlier plan (before 2026-10-25): read-only health tools and a per-day aligned
    training-plus-health series; no schema change (health is never stored). CANDIDATES, ranked, from the
    2026-10-10 Health inventory (types and counts only; no values read): (1) sleep stages and wake-ups, from
    the samples FitLog already reads — no new permission; (2) heart rate during logged workouts; (3) Apple's
    PhysicalEffort score as a daily load signal; (4) VO2Max as a slow fitness trend. Each new read type needs a
    new permission prompt, under the LOCKED read-only rule.
  - **5.5 — Rollups** — PLANNED, DEFERRED until data volume justifies it: a monthly rollup store, generated
    lazily, each rollup straight from raw notes (never a summary of a summary), no model-produced number,
    retrieval-by-narrowing, regenerated when an old note is edited (store enough to detect the edit);
    a schema change (v15 or later — v13 is the daily readiness history and v14 routines linked to weekdays, Phase 5.4).

## Closed follow-up labels

Closed — detail in the archive and `docs/decisions.md`; never reused: (f), (h), (o), (r), (s), (aa), (ae), (aj) · (y) (fixed 2026-10-06, 5642db9; device-verified 2026-10-06 — every copy card is tied to its source set) · (aw) (fixed 2026-10-06, 145d5c3; device-verified 2026-10-06 — workout notifications in one shared place) · (bk) (fixed 2026-10-06, 57e96f5; device-verified 2026-10-06 — a copy ends when its workout ends anywhere) · (bg) (fixed 2026-10-06, e8a3dca; device-verified 2026-10-06 — custom-exercise defaults in the user's unit, within the screen's ranges) · (bh) (fixed 2026-10-06, 78639f3; device-verified 2026-10-06 — a workout's start time reads in local time) · (ca) (fixed 2026-10-10, 2700405 — every set count reads "1 set", through one helper) · (bs) (fixed 2026-10-10, a9640e9; device-verified 2026-10-11 — FitLog cleans up its own temporary files) · (bt) (fixed 2026-10-10, a9640e9 — `docs/security.md`'s "self-healing" claim corrected; checked with (bs)'s device check, 2026-10-11) · (db) (fixed 2026-10-14, e556d44; device-verified 2026-10-14 — Coach's OpenAI traffic is never written to disk; the old network cache is removed at launch) · (cz) (fixed 2026-10-12, R4 batch 3 — VN14 (meaning, operator-approved: audio in the backup when opted in), VN4 and VN21 amended in place with the originals kept; unique custom-exercise names promoted to EC6) · (cq) (fixed 2026-10-12, R4 batch 2 — RT7 (meaning, operator-approved: routines always in the backup), RT8, RT9 and LM5 amended in place with the originals kept; its stale code comments moved to (cp)) · (cv) (fixed 2026-10-12, R4 batch 2 — the per-load-mode metric rules' one home is `docs/metrics.md`; load-model.md LM7 points there) · (bm) (fixed 2026-10-12, R4 batch 2 — load-model.md's Current behaviour now follows the code: Progress excludes stack and band exercises) · (co) (fixed 2026-10-12, R4 batch 1 — the out-of-date wording of LG6, LG17, NO9, AK11 and AK12 amended in place, operator-approved, with each original kept) · (di) (fixed 2026-10-14, R4 batch 4 — SE5, HK7, HK8 and HK9 amended in place, operator-approved, with each original kept) · (dk) (fixed 2026-10-16, daa2ff6 — a restore is all-or-nothing: strict fetches, one save, a rollback that also discards the attempt's own safety copy, audio and settings only after the save; SE7 and VN4 amended in place, operator-approved, with the originals kept) · (dc) (fixed 2026-10-17, d45a2d1 — a re-record never loses the existing recording: one shared helper, `VoiceNoteStore.placeRecording`, replaces in one step and never deletes first; VN4 amended in place, operator-approved, with the original kept; device check pending) · (dz) (fixed 2026-10-17, 9cfd7dc — deleting a workout or an exercise is all-or-nothing: one save per delete, a rollback on any failure, the recordings removed only after the save; VN4, VN18, LG18 and data-model's session-note delete rule amended in place, operator-approved, with the originals kept; device check pending) · (dy) (fixed 2026-10-18, c782439 — import-merge is all-or-nothing: strict "existing" fetches, one save with a rollback, audio and settings only after the save, a refusing move so an import never overwrites a recording, "Nothing was changed." on a rolled-back failure) · (dt) (fixed 2026-10-18, 116fe36 — leftover staging files are swept at launch: once per launch, at startup, only exactly-named `.<UUID>.restoring` regular files directly in `VoiceNotes/` whose change time is before the launch; never a symlink or a folder; one shared staging name) · (eo) (fixed 2026-10-19, 7f882e2 — every /plant and /capture test run, and the schema guard's migration run, goes through `scripts/run-named-tests.sh`, which fails a run that executed nothing or not every named test) · (dm) (fixed 2026-10-19, 74caf5f — a store recovery writes a strict, versioned list of every recording and clones each one beside the set-aside store; the sweep and a restore never delete or replace a listed name, and anything that destroys a recording the set-aside store may own clones it first; VN6 and VN4 amended in place, operator-approved, with the originals kept) · (dn) (fixed 2026-10-24, 3f8e46b — the store's configuration is one shared static, opened through `FitLogApp.openStore`, at the location every recovery lookup uses; a proof test reads a probe back through the file at that location; a missing or non-regular store file reads as unsure, never clear; VN6 amended in place, operator-approved, with the original kept) · (ga) (fixed 2026-10-24, 6f36532 — no unit test touches the app's real data: settings, App Lock, untrusted-list, safety-copy and recordings seams that default to the real ones, `SnapshotLocation` pairing a safety-copy folder with its own list, every test's own settings and folders, and a read-only tripwire in 18 test classes) · (du) (fixed 2026-10-24, 42fbaa2 — a pre-restore safety copy is trusted only once the restore's save has succeeded, by its name alone: `pending-pre-restore-<UUID>` until the save, an atomic discard marker for a failed restore's undeletable copy, an unmarked pending copy never deleted, the old untrusted list still honoured and never written, monotonic trusted names, and the Undo's own copy never pruned; SE7 amended in place, operator-approved) · (bz) (fixed 2026-10-27, 36b77cf, Phase 5.4 slice 2a — Today re-reads Health when the app returns to the foreground, one refresh at a time; device check pending) · (hj) (fixed 2026-10-27, 36b77cf, Phase 5.4 slice 2a — the readiness fixture's display states and deviations come from the logic, from synthetic histories) · (hd) (fixed 2026-10-28, dd6bc43, Phase 5.4 slice 2b — the hand-captured readiness-01 and home-06 replaced by test-made shots holding only fixture data, for the working tree; see (hx)) · (hy) (fixed 2026-10-29, 2b795bc — the green reason reads "Sleep, HRV and resting heart rate in your normal range or better", and "How readiness works" paragraph 3 begins "Ready to train: all three are in your normal range or better."; wording operator-approved) · (iq) (fixed 2026-10-29, Phase 5.4 slice 3a's docs commit — `docs/features/healthkit.md`'s Known issues cited the closed (hd) and "a follow-up, labelled at the slice's commit"; they now point at (hx) and (hz)) · (ch) (fixed 2026-10-18, c782439 — Progress's Added-load readout in the locked notation; the axis keeps plain numbers) · (dd) (fixed 2026-10-18, c782439 — the edit-mode buttons equal width) · (dr) (fixed 2026-10-18, c782439 — a session's volume shows "—" when nothing contributed kg, on History, Today and Analytics; AN27 amended in place, operator-approved, with the original kept) · (bw) (fixed 2026-10-18, c782439 — History's detail uses the shared date line, which shows the year only outside the current year; HI7 amended in place, operator-approved, with the original kept) · Q7 (closed 2026-10-06: the deployment target is iOS 26.4 and the docs say so — R1 removed the "docs say iOS 18+" premise) · 5.3c follow-ups (a), (b), (d) · 5.3 SEED items (a)–(d) · Phase 2 item b (fixed 2026-08-22, 3d5c117 — Build 6b: the test-target isolation warnings) · Phase 2 item a (done 2026-10-10, a995219 — the connected-state screenshots, captured by hand) · Phase 2 item e · Phase 2b item a · Phase 3 items 1 and 3, security deferral (ii) · Issue 1, Issue A, Bugs A–D · 5.3 carries: the `AgentToolRegistry.notationWithUnit` hand-roll and `TodayView.activeExerciseNames` cap-at-2 (fixed 2026-09-21, 0f4adbb), the logger's per-exercise volume labels (fixed 2026-09-21, c41644e) · Fix 1 (built 2026-09-24; its device check is pending in `docs/device-signoff.md`) · (jw) (met 2026-11-01 — the Reader's reminder that RT14 and rule #6 cited a decisions entry not yet written, scored 2; `docs/decisions.md` 2026-11-01, routines linked to weekdays, quotes rule #6's previous wording) · (jp) (accepted 2026-11-02 — a workout counts for the day it FINISHES, and few people train past midnight, so the hide check's finish day stays; scored 4 by the review, 1 in the operator's list) · (dl) (fixed 2026-11-04, 10974b6 — the bar-weight field re-expresses its number on a unit flip, so Done saves the shown value in the new unit; stored values not repaired; device check pending) · (ir) (fixed 2026-11-04, 10974b6 — the variation sheet's "LAST TIME · …" header joins the variation's parts with " · ") · (br) (fixed 2026-11-07, e3036ff — the gate's instructions find the repo with `git rev-parse --show-toplevel`; no `/Users/me` path left) · (np) (fixed 2026-11-15, 1ea105b — a unit test, `testDue_matchScoredAgainstEveryRoutine_notOnlyTodays`, proves the match scores a finished workout against every routine, not only today's; the plant went RED; test-only, no device check; a no-weekday routine is (oa)) · (nq) (fixed 2026-11-15, 2922783 — two unit tests, `testDue_scanSkipsAWorkoutThatMatchesNoRoutine_andStillUsesAnOlderMatch` and `testDue_scanSkipsAWorkoutOfARoutineNotOnToday_andStillUsesAnOlderMatch`, prove the scan skips a newer workout that matches no routine, or a routine not on today, and still uses an older match; both plants went RED; test-only, no device check; a scan with a limited number of steps is (of)) · (og) (met 2026-11-15, 2922783 — the slice 2 review's F3, scored 1: the P3 test's comment called the Accessories workout "nobody's last-done on a Monday"; the fix-up round rewrote that comment and the wording is gone; slice 1's same wording is still (oc)) · (oa) (fixed 2026-11-15, 7ca9af6 — a unit test, `testDue_routineWithNoWeekdays_takesPartInTheMatch`, proves a routine with no weekdays takes part in the match: a workout whose best match is one is no last-done for today's routines, even when it scores at least 0.5 against one of them; the plant went RED; test-only, no device check) · (of) (fixed 2026-11-15, 2905f58 — a unit test, `testDue_scanPassesMoreThanOneWorkoutThatMatchesNoRoutine_andStillUsesTheOlderMatches`, proves the scan passes three newer workouts that match no routine, ahead of two candidates, and still uses the older matches; both plants went RED (a scan limited to as many workouts as there are candidates, and one that gives up after as many unmatched workouts); test-only, no device check; a limit of 4 or more is (on)) · (oe) (closed 2026-11-15, the Runner's pilot 2, slice 2 — a note about the Runner's own tooling, not about FitLog; the workflow now covers it: the Runner measures `git status` and `git diff --numstat` itself and gives both to the reviewer, and read-only git works in every form (workflow revision 13, seen for real on 2026-11-15)) · (ok) (closed 2026-11-15, the Runner's pilot 2, slice 2 — repeats (oe), closed with it for the same reason) · (lw) (settled 2026-11-15, d329c2b; AN20 and AN26 amended — "finished" means the status alone for the RIR trend and the note list; the ui-reviewer checklist says the same) · (k) (fixed 2026-11-16, e665f4b; the gate takes ui-reviewer's verdict from scripts/check-ui-review.sh, which computes it from the report's violation lines) · (nl) (fixed 2026-11-18, dff57f5 — the Readiness detail screen's toolbar shows a small spinner, read by VoiceOver as "Refreshing", in the Refresh arrow's place while any readiness refresh runs through `RefreshGate`; device-verified 2026-11-18 — both phone checks good on the operator's phone) · (bp) (fixed 2026-11-19, 185d28c — the three restores and "Delete all Coach data?" are centred alerts with Cancel and a red Restore or Delete, through SwiftUI `.alert`; SE4 amended in wording, operator-approved, with the original kept; device-verified 2026-11-19 — phone check good on the operator's phone) · (kp) (fixed 2026-11-19, 32bf535 — the Settings Bar Weight field reads "," as a decimal point: "20,5" and "20.5" both save 20.5 kg) · (kq) (fixed 2026-11-19, 32bf535 — opening and closing Settings without typing never writes the bar weight; 20.41 kg stays 20.41 kg; a narrower case is (ph)) · (kr) (fixed 2026-11-19, 32bf535 — a unit change re-shows the bar from kilograms, never from the text, so 35 lbs → "16" kg → "35" lbs; device-verified 2026-11-19 — phone check good on the operator's phone) · (ks) (fixed 2026-11-19, 32bf535 — after a successful restore — from a file, from iCloud or the undo — or import, the field reloads through one `BarWeightField.reload()` and drops any unsaved typing) · (cb) (fixed 2026-11-19, 32bf535 — the empty Bar Weight field hints "45" in lbs, "20" in kg; the default bar stays 20.41 kg) · (dj) (fixed 2026-11-19, 32bf535 — a typed bar weight is saved once however Settings closes, Done or a swipe down; device-verified 2026-11-19 — phone check good on the operator's phone) · (ku) (fixed 2026-11-19, 32bf535 — `BarWeightUnitFlipUITests` types a bar different from the saved one and checks it after reopening, and puts back the unit and bar it found) · (kt) (fixed 2026-11-19, c750d60 — the Settings Body Weight field enables Log for "." or "," above 0, and a unit change converts a typed number to kilograms once and keeps it, so Log stores what was typed — 180 lbs, never 180 kg; device-verified 2026-11-19 — phone check good on the operator's phone) · (qs) (fixed 2026-11-21, iCloud backup you can watch finish, slice 3's docs commit — `docs/device-signoff.md`'s retired entry "Phase 3 · iCloud backup Build A" keeps its original wording and now notes that since 9b161de the upload is observed and its failures show in orange in the Back Up to iCloud row, with no toast) · (gt) (moot since 2026-11-21 — Settings' grouped rows carry no icons since the Settings redesign, slice 1 (84efffa), and the main screen's Apple Health Button rows are drawn in the primary and secondary colours with a system-style chevron since iCloud backup you can watch finish, slice 1 (8991475); device-verified 2026-11-21 — phone check 5 good on the operator's phone: "On the fixed build, with Health access off the Apple Health row reads Off in white and grey, not orange.") · (qq) (fixed 2026-11-21, a57140d, automatic iCloud backup, slice 1 — the Back Up to iCloud row's model is the app's one model, `ICloudBackupRowModel.shared`, so a backup still shows "Preparing…" with the button disabled after Settings is closed and opened again, and a start while a backup is built or written does nothing; proven by `SettingsBackupScreenUITests.testBackUp_stillShowsPreparing_andCannotBeTapped_afterSettingsIsClosedAndOpenedAgain` and `ICloudBackupStartTests.testBackupStartedAutomatically_showsPreparing_andATapMeanwhileStartsNoSecondWrite`, whose plants p8-one-model-per-app and p8-no-second-write went RED; no device check) · (ln) (fixed 2026-11-22, 98425fa, logger: a deleted set's numbers, and failed saves, slice 1 — a saved delete of the set being edited, from the edit card or its row trash button, refills the input card from the set the "Last time" block highlights, as Cancel does, never with the deleted set's numbers; proven by `LoggerDeleteRefillUITests`; device-verified 2026-11-22 — phone check good on the operator's phone: "Deleted a set of another variation from the edit card mid-workout: the set was gone and the input boxes went back to the earlier numbers, not the deleted set's. Works.") · (lq) (fixed 2026-11-22, 5adc348, slice 2 — a failed log takes the set back out, so nothing stays pending and a retry stores one set; proven by `WriteCommandExecutorFailedSaveTests` and `LoggerFailedSaveUITests.testFailedLog_keepsTypedNumbers_thenRetryStoresOneSet`; device-verified 2026-11-22 — the normal log, edit and delete, and a set logged by Coach, good on the operator's phone, no set twice; a failed save cannot be made on the phone) · (lr) (fixed 2026-11-22, 5adc348, slice 2 — a failed Update keeps the edit card open with the typed numbers, and the row shows the stored values; proven by `WriteCommandExecutorFailedSaveTests.testUpdateSet_saveFails_putsTheStoredValuesBack` and `LoggerFailedSaveUITests.testFailedUpdate_keepsEditOpen_rowShowsStoredValues_thenRetrySaves`; device-verified 2026-11-22 — the feature's phone checks good on the operator's phone; a failed save cannot be made on the phone) · (sa) (fixed 2026-11-22, 5adc348, slice 2 — a failed delete of the set being edited keeps the edit card open on the set and does not refill; proven by `LoggerFailedSaveUITests.testFailedDeleteFromEditCard_keepsSetAndEditOpen_noRefill`; the row trash path has no UI test of its own ((sg)); device-verified 2026-11-22 — the feature's phone checks good on the operator's phone; a failed delete cannot be made on the phone) · (sn) (closed 2026-11-26, warmup-set-counts slice 1's record round — (cc) is now narrowed to its sort half, so the docs agree; the entry, word for word: docs/roadmap.md — The docs disagree for now. logger.md's known-issues line for (cc) no longer mentions "0 sets", but roadmap (cc), which that line points to, still says "a warm-up-only exercise shows "0 sets" (FinishWorkoutSheet ~:233–243)", and that code was removed. Under CLAUDE.md the roadmap is updated at commit time, so this only matters if the commit forgets to narrow (cc). (score 1)) · (so) (closed 2026-11-26, 66e3a2c, warmup-set-counts slice 1 — the picture `screenshots/logger/logger-15-finish-sheet-warmup-chips-dark.png` was captured and committed with the slice's code in 66e3a2c; the entry, word for word: FitLog/FitLogUITests/FinishWorkoutChipsUITests.swift — The UI test's doc comment says it "Ends with the committed screenshot `logger-15-finish-sheet-warmup-chips-dark`", but that file isn't in screenshots/logger/ yet. Logger shots there run 01 to 14. It's a test-comment and picture-set gap until /capture adds it. No effect on the app. (score 1)) · (sq) (closed 2026-11-26, 66e3a2c, warmup-set-counts slice 1 — the picture `screenshots/logger/logger-15-finish-sheet-warmup-chips-dark.png` was captured and committed with the slice's code in 66e3a2c; the entry, word for word: FitLog/FitLogUITests/FinishWorkoutChipsUITests.swift — The UI test's header and STEP 9 call `logger-15-finish-sheet-warmup-chips-dark` "the committed screenshot", but no such file exists in `screenshots/logger/` or among the untracked files. The new chip look has no picture in the tree yet, for ui-reviewer or for the doc. (score 1)) · (cc) (fixed 2026-11-26, warmup-set-counts — found 2026-10-10, the gate before the sleep fix; slice 1 (66e3a2c) fixed the "0 sets" half: each finish-sheet chip counts its own exercise's working and warm-up sets through `SetFormatting.setCountText`, so a warm-up-only exercise reads "1 warmup set", never "0 sets"; slice 2 (3f78474) fixed the sort half: the chips stand in the order each exercise was first logged, by the lowest `orderIndex` among all its sets, warm-ups counted, not alphabetically; proven by `SetCountTextTests`, `FinishWorkoutChipsTests` and UI `FinishWorkoutChipsUITests`; the active card's working-sets-only title is still (bu)) · (ss) (closed 2026-11-26, 3f78474, warmup-set-counts slice 2 — the picture `screenshots/logger/logger-16-finish-sheet-first-logged-order-dark.png` was captured and committed with the slice's code in 3f78474; the entry, word for word: FitLog/FitLogUITests/FinishWorkoutChipsUITests.swift — The new UI test's header (line 9) and its doc comment (line 112) call `logger-16-finish-sheet-first-logged-order-dark` "the committed screenshot", but there is no such file in `screenshots/logger/` and there are no untracked files. So the new chip order has no picture in the tree yet, for ui-reviewer or the doc. This is the same gap slice 1 had ((so)/(sq)). /capture would close it. No effect on the app. (score 1)) · (st) (closed 2026-11-26, warmup-set-counts slice 2's record round — (cc) is now closed, so the docs agree; the entry, word for word: docs/features/logger.md — The diff removes logger.md's Known-issues line "The finish sheet's exercise chips sort alphabetically. → roadmap: (cc)". But roadmap (cc), at docs/roadmap.md:1421–1423, still says "The finish sheet's exercise chips sort alphabetically (`FinishWorkoutChips.chips(for:)` …)", and the code no longer does that. Under CLAUDE.md the roadmap is updated at commit time, so this only matters if the record round forgets to close (cc). Same pattern as (sn). (score 1)) · (sx) (closed 2026-11-26, warmup-set-counts slice 2's record round — (cc) is now closed, so the docs agree; the entry, word for word: docs/roadmap.md — The docs disagree for now. logger.md drops its Known-issues line "The finish sheet's exercise chips sort alphabetically. → roadmap: (cc)". But roadmap (cc) is still open and still says "The finish sheet's exercise chips sort alphabetically (`FinishWorkoutChips.chips(for:)` …)", which the code no longer does. Under CLAUDE.md the roadmap is updated at commit time, so this only matters if the commit forgets to close (cc). (score 1)) · (sm) (closed 2026-11-26, 3f78474, warmup-set-counts slice 2 — `docs/features/logger.md`'s "Rules for changing it" now names the finish-chip rule and its guards: "The finish sheet's chips: each counts its own exercise's sets through `SetFormatting.setCountText`, and they stand in first-logged order (each exercise's lowest `orderIndex`, warm-ups counted) → `SetCountTextTests`, `FinishWorkoutChipsTests`; UI `FinishWorkoutChipsUITests`"; (ka) no longer says no test protects the finish chips' counts since slice 1's record round; the entry, word for word: docs/features/logger.md — The new chip-count behaviour has no line in "Rules for changing it". Each chip counts only its own exercise's working and warm-up sets; a warm-up-only exercise reads "1 warmup set", never "0 sets"; and the mixed form is "N sets · M warmup". The section lists every invariant with its guard, and this one now has three guards (FinishWorkoutChipsTests, SetCountTextTests, UI FinishWorkoutChipsUITests) that the doc doesn't name. Roadmap (ka) still says no test protects the finish chips' counts. (score 4)) · (sp) (closed 2026-11-26, 3f78474, warmup-set-counts slice 2 — `docs/features/logger.md`'s "Rules for changing it" now names the finish-chip rule and the tests that guard it, `SetCountTextTests`, `FinishWorkoutChipsTests` and UI `FinishWorkoutChipsUITests` (the same line as (sm)); the entry, word for word: docs/features/logger.md — "Rules for changing it" has no entry for the new behaviour. The finish-sheet chips now count each exercise's working and warm-up sets through `SetFormatting.setCountText`, but no line names the tests that guard it: `SetCountTextTests`, `FinishWorkoutChipsTests` and UI `FinishWorkoutChipsUITests`. Every other current-behaviour paragraph in this doc names its guard there, so a later reader can't tell this rule is tested. (score 2)) · (bu) (fixed 2026-11-26, 4146735, warmup-set-counts slice 3 — found 2026-10-10, the gate before the screenshots slice, and phone sittings 3–4; Today's in-progress and stale cards read the active workout's sets through a live per-session query (`TodayActiveSessionSets`), not Today's working-sets-only query, and name every exercise of the workout, warm-up-only ones included, as `VariationFormatting.sessionExerciseEntries` over all its sets, in first-logged order, so Home and History read identically (HI7); the in-progress card counts all its sets through `SetFormatting.setCountText` ("2 sets · 1 warmup") and is current when the logger closes, with no relaunch; a finished workout's surfaces still count working sets only; proven by `TodayActiveCardTests`, `TodayLastWorkoutCountTests` and UI `TodayActiveCardUITests`; the feature's phone items are recorded at its phone close) · (ka) (fixed 2026-11-26, 4146735, warmup-set-counts slice 3 — found 2026-11-02, variation titles, scored 6; its last open part, the active card's working-sets-only behaviour (bu), is now guarded by `TodayActiveCardTests` and UI `TodayActiveCardUITests`; the finish chips' counts since slice 1 (66e3a2c) by `SetCountTextTests`, `FinishWorkoutChipsTests` and UI `FinishWorkoutChipsUITests`; their order since slice 2 (3f78474) by `FinishWorkoutChipsTests` and UI `FinishWorkoutChipsUITests`) · (tc) (closed 2026-11-26, 4146735, warmup-set-counts slice 3 — the picture `screenshots/home/home-09-active-warmup-count-dark.png` was captured and committed with the slice's code in 4146735; the regeneration script's gap it also names is carried by (sr), extended to home-09; the entry, word for word: FitLog/FitLogUITests/TodayActiveCardUITests.swift — The test's header calls `home-09-active-warmup-count-dark` 'the committed screenshot', but there is no such file in screenshots/home/ (it holds home-01 to home-08) and none among the untracked files. `scripts/regen-screenshots.sh` maps the home folder only to HomeScreenshotTests, so a full regeneration would skip this picture. This is the same gap as (so)/(sq)/(ss) and (sr); /capture would add the picture. No effect on the app. (score 1)) · (td) (closed 2026-11-26, warmup-set-counts slice 3's record round — (bu) and (ka) are now closed, so the docs agree; the entry, word for word: docs/features/history.md — history.md removes its Known-issues line for (bu), but roadmap (bu) (docs/roadmap.md:1432) is still open and still says the active title is built from working sets only (`TodayView` ~:518–528). That code is gone. Roadmap (ka) (line 915) also still says no test protects the active card's working-sets-only behaviour. The docs only stay out of step if the record round forgets to close (bu) and update (ka). Same pattern as (sn)/(st). (score 1)) · (jy) (fixed 2026-11-26, 4146735, warmup-set-counts slice 3 — found 2026-11-02, variation titles; Today's active and stale cards no longer re-read the session's sets with a repository fetch on every render (the 1-second ticker): they read them through a live per-session SwiftData query (`TodayActiveSessionSets` in `Views/TodayActiveCard.swift`), and a query cannot fail into a blank exercise line; `TodayView.swift` no longer calls `orderedSets` — its remaining per-render fetches of one session's sets, `repo.exerciseNames` (the title line) and `repo.sessionVolume` (the stat line and the excluded-volume note), are the Last Workout card's, which (jy) did not cover; the entry, word for word: Today's active card re-reads the session's sets every second for the whole workout (scored 7, then unscored); if that read fails, its exercise line goes blank (scored 2). Owner: `docs/features/history.md`.) · (tk) (closed 2026-11-26, logger-strip-warmup-count slice 1's record round — (fc) now says that only the variation card's "—" rule is left in the logger; the entry, word for word: docs/roadmap.md — Follow-up (fc) is now partly out of date. It says the "—" rule is written in two places in the logger (`ActiveWorkoutView` ~:935 and ~:1580). After this slice the strip has no "—" at all: the line lives in `ActiveWorkoutTotalsLine` and only ends early. Only the variation card's rule (~:1588) is left. The roadmap is updated at commit time, so this is a note for the commit prompt. (score 1)) · (qt) (fixed 2026-11-27, 4d47ae4, settings-backup-row-busy-value, slice 1 — found 2026-11-21, iCloud backup you can watch finish, slice 3, scored 4; operator-decided: the main Settings screen's Backup and Restore row reads "Preparing…" while a backup is being built, the tap or the automatic schedule, and during the 3-second tick the fully uploaded copy's own date ("Today", "Yesterday" or the short date), never the moment of the tick; words only, never "Backed up"; proven by `SettingsRowValuesTests`, `ICloudBackupRowModelTests`, UI `SettingsMainScreenUITests` and the screenshot test `testMainBackupRowPreparingDark`; device-verified 2026-11-28 — phone check good on the operator's phone: Back Up to iCloud tapped and the main Settings screen opened at once, the Backup and Restore row never blank, reading "Preparing…", then "Uploading…", then "Today"; signed out, iCloud unavailable and before the first reading are still (tl)) · (tl) (fixed 2026-11-28, 539a340 and d9a8ddb, settings-backup-row-always-value, slices 1 and 2 — found 2026-11-27, settings-backup-row-busy-value, slice 1, an operator decision, unscored; operator-decided: the state `.hidden` replaced by `.iCloudOff`, `.checking` and `.unavailable`, and the main Settings screen's Backup and Restore row reads, in grey, "iCloud Off" signed out, "Checking…" before the first reading and "Unavailable" with no usable answer, so every row of the main screen shows a value; proven by `ICloudBackupRowModelTests`, `ICloudBackupRowTests`, `SettingsRowValuesTests`, `SettingsBackupRowValueTests`, UI `SettingsMainScreenUITests` and the screenshot tests of `settings-26-main-backup-icloud-off-dark`, `settings-27-main-backup-checking-dark` and `settings-28-main-backup-unavailable-dark`; device-verified 2026-11-28 — phone checks 1 and 2 good on the operator's phone: FitLog closed completely while signed into iCloud, then opened and Settings opened straight away, the row never blank, reading "Checking…" and then the backup's date or its state; iCloud Drive switched off for FitLog, or iCloud signed out, the row reading "iCloud Off", and the backup's date again once it was switched back on) · (ab) (closed 2026-11-30 — the gate's UI run uses four simulators after a trial at two, three and four (`docs/decisions.md` 2026-11-30)) · (de) (closed 2026-11-30 — the gate's UI run uses four simulators after a trial at two, three and four (`docs/decisions.md` 2026-11-30)).
