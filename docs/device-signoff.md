# Device sign-off

What the `/gate` cannot prove, per phase, and where each phase's sign-off stands. The gate proves the build,
the unit tests and the UI smoke tests; it cannot feel a haptic, tap a notification, drive a system permission
sheet, read a real Apple Watch, or show how the model behaves on a real phone. This file holds the CURRENT
state only: the rule, a per-phase summary, every check still pending, and the checks recorded for the work
still in progress. Ticked checklists of signed-off phases live in
[`archive/device-signoff-2026-10-06.md`](archive/device-signoff-2026-10-06.md) (the full file as it stood on
2026-10-06); the reasoning behind each sign-off is in `docs/decisions.md` under its date.

## Two-tier sign-off model (LOCKED)

Adopted 2026-08-06, after a capability spike showed that Claude Code's inbuilt iOS Simulator faithfully
reproduces layout, modal layering, window levels and navigation (it agreed with the physical device on a
known-answer case, the CRUD toast's modal layering), but not hardware behaviour. See `docs/decisions.md`
2026-08-06.

- **Tier 1 — Simulator.** Cleared by Claude Code with the inbuilt simulator and screenshots, no physical
  device: layout, screens and flow — visual layout, modal layering, window levels, tab/present/push
  navigation, new-UI screenshots, light/dark appearance.
- **Tier 2 — Physical device.** The simulator fakes or cannot produce these: real biometrics (passcode
  fallback, the no-passcode refusal, a real match or fail), the file-protection class (the simulator returns
  nil for it), the app-switcher privacy-cover snapshot, real HealthKit and Watch values, haptics, push
  delivery, and model behaviour — how Coach acts on a real phone against real data.

**Classification rules (LOCKED):**

1. **Split an ambiguous item within the item — do not lump.** Face ID: the flow (lock screen, prompt,
   success routes in, cancel stays locked) is Tier 1; the security edges (passcode fallback, no-passcode
   refusal, real match or fail) are Tier 2. The privacy cover: its rendering is Tier 1; whether it actually
   prevents the app-switcher snapshot leak is Tier 2. File protection on `.m4a`: record → lock → unlock →
   play is Tier 1; the `.complete` class value is Tier 2.
2. **Simulator captures default to the DARK theme** (the app is dark-mode-first): set the simulator to Dark
   and/or launch with `-uitestDark`; capture light only where a suite ships both.

**Phase-close rule (LOCKED — CLAUDE.md Conventions):** a phase is not DONE at phase close until its
section here is **fully ticked**. The tiers do not weaken this; they only let Claude Code clear the genuinely
visual items. Tier-2 items still need a real device and still block phase close.

**Item format.** `- [ ] **[T1]**` or `**[T2]**` `<what to try> — <why the gate can't prove it>`. Tick it
`- [x]` and add a line `signed off: <date> / <device or "Simulator …">`. An item spanning both tiers carries
its strictest tier with a split note. Items are pulled from the record (`docs/decisions.md`,
`docs/roadmap.md`), never invented. Phase 2 and 2b items predate the tiers and carry no tier label; apply
the tiers when they are re-verified.

## Phase summary

| Phase | Sign-off | Checklist |
| --- | --- | --- |
| Phase 0 — Foundations | none needed (no device surface) | — |
| Phase 1 — Analytics | none recorded (read-only metrics, gate-verified) | — |
| Phase 2 — HealthKit + Notifications | **built; device sign-off open — 31 checks** (1 ticked, 2026-07-27, simulator). Built 2026-07-28 and closed then on a green gate, before this checklist was seeded | Pending checks below; archive → "Phase 2" |
| Phase 2b — Routines + Voice notes | **built; device sign-off open — 37 checks** (Routines Build 1 signed off 2026-08-02) | Pending checks below; archive → "Phase 2b" |
| Phase 3 — Security & Backup | **built; device sign-off open — 11 checks**. The Tier-2 security and backup checks were signed off 2026-08-08 (Face ID, C1, file protection, local and iCloud backup, CRUD toast, undo). The close named as non-blocking carry (e) — the minor untested Tier-1/edge checks (here the three Backup B2 checks, two iCloud A checks and the iCloud B download-gate) — and carry (b), the Release-entitlement reconcile (the RELEASE-build iCloud check). The four transcription checks were overtaken by the 2026-08-05 root-cause entry (file segmentation confirmed; best-effort accepted, the streaming fix parked) | Pending checks below; archive → "Phase 3" |
| Phase 4 — Schema expansions | signed off 2026-08-10 (the v8→v10 migration on the real device store) | archive → "Phase 4" |
| Phase 5.1 — Foundations + note analysis | signed off by the 5.1 close, 2026-08-18 (a real API turn on an iPhone 16 Pro Max); recorded in `docs/decisions.md` 2026-08-18, no checklist section | — |
| Phase 5.2 — Coach (read) | signed off 2026-09-18 (Build 8a, all 3 checks, iPhone 16 Pro Max, iOS 26.6) | archive → "Phase 5.2" |
| Phase 5.3 — Command layer + write tools | signed off 2026-09-18 (11 checks, iPhone 16 Pro Max, iOS 26.6) | archive → "Phase 5.3" |
| Phase 5.3b — Routines + custom-exercise writes | signed off 2026-09-19 (9 checks) | archive → "Phase 5.3b" |
| Phase 5.3c — Multi-step continuation + copy | signed off 2026-09-24 (6 checks) | archive → "Phase 5.3c" |
| Phase 5 — work since the 5.3c close | **in progress** — 24 verifications recorded, 6 checks pending | Below |

## Pending checks

Every unticked check, grouped by phase and by the build that produced it. Each line says what to try.

### Phase 2 (HealthKit + Notifications)

#### Notifications — Stage 1 (rest-done alert + foreground suppression + permission move)

- [ ] Permission prompt appears at workout start (first time, not cold launch) — gate can't trigger or observe the iOS notification-permission sheet.
- [ ] Background after starting rest → rest-done notification fires with sound — gate can't prove a notification fired.
- [ ] Foregrounded on the rest card → no banner (Option A suppression) — gate can't observe foreground presentation behavior.
- [ ] Adjust rest → rest-done fires at the new time — notification timing/delivery is device-only.
- [ ] Log-next / finish / discard → no stray rest-done notification — cancel behavior is delivery-side, device-only.

#### Notifications — Stage 2 (tap routing + foreground rest-end cue)

- [ ] Tap a backgrounded rest-done notification → opens the active workout (Today fallback if ended) — gate can't tap a notification or prove routing.
- [ ] Tap a stale-session notification → opens the active workout — same; tap routing is device-only.
- [ ] Foreground at rest-countdown zero → ONE haptic + one card pulse (no repeat, no banner) — gate can't feel a haptic or observe the pulse.
- [ ] Adjust rest mid-countdown → cue fires once at the NEW zero — single-fire timing is device-only.

#### Bug fix — black screen after discarding a workout

- [ ] Empty-discard → clean return to Today, no black screen, no force-kill — the defect was a visual/presentation strand the gate can't see.
- [ ] With-sets discard → clean return to Today, no black screen, no force-kill — same visual result.
- [ ] Finish → still returns to Today — visual navigation result.

#### HealthKit — Stage 1 (plumbing + entitlement + auth + primer)

- [ ] Primer opens on Connect (not the old "Coming Soon" alert); Continue triggers the iOS Health sheet — a green gate can't confirm a permission sheet fired.
- [ ] Allow on the system Health sheet → returns to Today with no crash and no fake data — gate can't drive the system Health sheet.
- [ ] Cancel / Not Now → backs out of the primer cleanly — flow result the gate can't observe.

#### HealthKit — Stage 3 (readiness triad card on Today)

- [ ] Granted → real sleep / HRV / resting-HR with correct units and a sensible "vs usual" at ≥14 days (bare values under 14) — needs real Health/Watch data the simulator can't produce.
- [ ] A signal with no reading last night → muted "no reading" state, not a 0 — needs a real missing-reading case.
- [ ] Access off → Settings-guidance line, no silent bounce, no crash, no fake numbers — real read-authorization state is device-only.

#### HealthKit — Stage 4 (readiness detail screen)

- [ ] Granted tap → detail screen (not primer); primer only on first connect — real granted state is device-only.
- [ ] Sleep shows "7h 50m" (value + usual) on card + detail — needs real overnight sleep data.
- [ ] Show-more per-signal direction/tint correct, with load + steps NEUTRAL — needs real multi-signal data.
- [ ] Wrist temp reads as a sensible absolute, no invented comparison — needs real wrist-temp data.

#### HealthKit — Stage 5 (Settings "Apple Health" entry)

- [ ] Granted → Settings card shows Connected + navigates to detail — real granted state is device-only.
- [ ] Access-off → guidance line + iOS Settings deep-link + the Health-path directions — real access-off state is device-only.
- [ ] Connect path opens the SAME primer as Today — visual/navigation result.

#### HealthKit — honest empty-state copy + overnight window (wrist-temp)

- [ ] Wrist temp shows a value, or if still empty the LOGGED query error is captured — real Health reads are device-only.
- [ ] Honest empty-state copy renders correctly on a real empty case — needs a real empty read.
- [ ] Sleep + wrist temp both resolve "last night" for an overnight sample — needs real overnight samples.

#### Carried-forward / open (device+human pass — from `docs/roadmap.md`)

- [ ] HealthKit CONNECTED-state screenshots — `screenshots/home/` readiness triad + the missing `screenshots/readiness/` (triad & detail with real values) — the simulator can't produce real HealthKit values, and Home/Readiness have no capture tests.
- [ ] Wrist-temperature read-access issue — real nightly wrist-temp data exists in Apple Health but a direct query returns count=0 to the app (resting-HR control returns 90 on the identical path) — external read-access/availability, device-only to investigate.
- [ ] Primer-flash-on-Deny (cosmetic) — the primer briefly re-appears for a split second during the Deny transition before landing on Today — a visual transition-timing artifact the gate can't see.

### Phase 2b (Routines/Templates + Voice notes)

#### Tooling — schema-guard edit interlock

- [ ] Editing a `Models/*.swift` (or `Data/FitLogSchema.swift`) file with NO fresh token → the edit is BLOCKED with the guidance message — hook behavior fires only in a live Claude Code session, which `/gate` can't exercise.
- [ ] Run `./.claude/hooks/schema-guard-clear.sh` (migration-sim passes + type EXPORTED) then edit a schema file → the edit is ALLOWED — requires the interactive clear-script + a live session.
- [ ] Token older than 24h → editing a schema file is BLOCKED again — time-window expiry is only observable against a real clock in a live session.

#### Tooling — gate-passed commit guard

- [ ] `git commit` with NO prior green gate (no marker) → BLOCKED with the "no /gate marker" reason — PreToolUse hook behavior fires only in a live Claude Code session, which `/gate` can't self-exercise.
- [ ] Run `/gate` green, then commit the SAME staged content → ALLOWED — requires a real gate run writing the marker + a live commit.
- [ ] Edit a staged file AFTER the gate, then commit it → BLOCKED with the "file … changed since the gate" reason — the per-committed-blob key only proves out against a real edit + commit.
- [ ] `GATE_OVERRIDE=1 git commit …` → ALLOWED, with the loud "gate check overridden by GATE_OVERRIDE" stderr echo — the override path is only observable in a live session.

#### Tooling — screenshots the regen script CANNOT produce (device+human pass)

- [ ] Readiness card CONNECTED triad on Home — STILL device-only: it needs real HealthKit values a
  simulator can't produce, so it is NOT captured by `HomeScreenshotTests` (those show the honest
  non-connected state). Capture by hand on a device if a connected-state shot is ever wanted.

#### Voice notes — Build 1 (capture) — all device-only (mic + Speech)

- [ ] First record tap → mic permission prompt appears, THEN (on mic grant) the speech-recognition prompt — in that order.
- [ ] Mic DENIED → recording does not start; the "Microphone access needed" alert appears.
- [ ] Mic granted, speech DENIED (or on-device unsupported) → recording still works and saves; `text` is left unchanged (transcript skipped).
- [ ] Record → running timer + Stop shown; Stop → brief "Transcribing…" spinner, then the transcript fills the note `text`.
- [ ] Recording on a card with EXISTING note text → "Replace note text?" confirm; Replace overwrites, Keep current leaves text; audio kept either way.
- [ ] Re-record on a card that has audio → old audio discarded, new one attached (one file per note; `VoiceNotes/` has a single `.m4a` for that note id).
- [ ] Voice-only note (record, leave text empty) → persists across exercise-switch/close/reopen (not deleted by the empty-text rule).
- [ ] Delete the set's variation / discard the session → the note's `.m4a` is removed from `VoiceNotes/` (funnel).
- [ ] Relaunch after a mid-record crash (or a stray `.m4a`) → the orphan sweep removes any `VoiceNotes/*.m4a` with no owning note.

#### Voice notes — Build 2 (playback) — all device-only (real audio)

- [ ] Has-audio note shows play/pause + duration; tapping Play plays the recording, tapping again pauses, tapping again resumes.
- [ ] Start playback on note B while note A is playing → A stops immediately, only B is heard (single shared player, no overlap).
- [ ] Switch the variation/exercise chip while playing → audio STOPS (not paused).
- [ ] Tap Finish (or Close) while playing → audio STOPS.
- [ ] Background the app while playing → audio STOPS (does not keep playing in background).
- [ ] A note whose `.m4a` is missing on disk → shows a disabled "Audio unavailable" state (with re-record), no dead play button, no crash.

#### Session-level voice note (v7) — all device-only (mic + Speech + real audio)

- [ ] In the finish sheet, record → stop → transcript fills the session note; play/pause + duration work; re-record replaces.
- [ ] Record a session note, tap **Save Workout** → reopen/inspect: the session persists its audio (plays back) and note text.
- [ ] Record a session note, tap **Discard Workout** → returns cleanly to Today (no black screen) AND the `.m4a` is gone from `VoiceNotes/`.
- [ ] Record a session note, tap **Cancel** (not save/discard) → returns to the active workout; the stray `.m4a` is removed by the orphan sweep on next launch (session-note file not wrongly kept OR a live saved one wrongly deleted).
- [ ] Recording a session note with existing note text → "Replace note text?" confirm; Replace overwrites, Keep current leaves text; audio kept either way.
- [ ] Background the app while recording/playing in the finish sheet → audio STOPS.
- [ ] Regression: empty-discard, with-set-discard, and finish all still return cleanly to Today (the 2026-07-27 black-screen fix is intact with the new sheet `.onDisappear`).

#### Routines — Build 2 (start-from-routine) — gate proves build/unit; device confirms the start flow

- [ ] With ≥1 startable routine, the Today FAB is a menu ("Empty Workout" + one item per routine); with NO startable routines it's the plain "+" start button (no clutter for non-routine users).
- [ ] Start from a routine → the logger opens seeded to the routine's FIRST exercise (right variation; a dip entry seeds as bare `dip`, no variation).
- [ ] "Next in routine" cue advances to the next queued exercise (correct variation), via the normal selection (audio stops on the variation change).
- [ ] Guide-not-lock: you can still pick any exercise, ADD an off-routine exercise, and SKIP queued ones — the queue never blocks the picker.
- [ ] Empty routines are NOT offered in the start menu; if no routines exist, the FAB is unchanged.
- [ ] No regression: finish and discard (empty + with-sets) still return cleanly to Today (no black screen) after a routine-started workout.
- [ ] Resume after logging (close → Resume) does NOT re-jump to the routine's first exercise (seed is gated to the fresh/no-sets state).

### Phase 3 (Security & Backup)

#### Backup restore-replace (Build B2) — first time real data is REPLACED (seatbelt + audio restore + `.complete`)

- [ ] **[T1]** Audio-OFF container restore: text/transcript restored, no audio, no crash. (Functional restore = Tier 1.)
- [ ] **[T1]** Cancel the confirm dialog → nothing changes (no clear, no snapshot needed). (Flow/UI = Tier 1.)
- [ ] **[T1]** Import (add/merge) still works unchanged alongside the new Restore. (Functional = Tier 1.)

#### Voice-note transcription fix (`shouldReportPartialResults = false`) — device-only (genuine on-device recognition)

- [ ] **[T2]** Record a LONG voice note (several sentences, well past the length that previously truncated) → the FULL text transcribes, not just the last few words. (Genuine on-device Speech recognition = Tier 2.)
- [ ] **[T2]** Read the `[FitLog] 🎤 Transcription final` log line: report callbacks, isFinal, textLength. ONE isFinal + full length → fix COMPLETE. Multiple isFinal → flag it (multi-utterance accumulation follow-up needed). (Real recognition callbacks = Tier 2.)
- [ ] **[T2]** A short note still transcribes correctly (no regression). (Real recognition = Tier 2.)
- [ ] **[T2]** Audio still records and plays back (unchanged path — sanity check). (Real mic capture = Tier 2; playback alone is Tier 1, but this pairs with the record path.)

#### iCloud backup — Build A (write) (2026-08-07) — real sync is device-only

- [ ] **[T2]** Single-latest overwrite on device: a second "Back up to iCloud" REPLACES the previous one (one
  `FitLogBackup.fitlogbackup`, not two).
- [ ] **[T2]** Storage-full / write-failure surfacing if inducible (blocking alert for actionable, toast for
  transient).
- [ ] **[T2]** RELEASE build carries the iCloud entitlement (currently only the Debug config does — see
  decisions.md 2026-08-07 "Known infra gap"); confirm a Release/TestFlight build can back up to iCloud.

#### iCloud backup — Build B (restore) + the COMBINED round-trip (2026-08-07) — the definitive iCloud proof

- [ ] **[T2]** Download-gate (if inducible): restore on a device where the backup isn't yet downloaded → the
  "Downloading backup…" path completes before restore runs.

## Phase 5 — work since the 5.3c close (2026-09-24 →)

The operator's sequence after 5.3c (`docs/roadmap.md`) has no sub-phase number yet. Its device checks are
recorded here as they happen; when the stretch closes, this section moves to the archive with its row in the
summary. Every check is on the operator's physical phone; the record does not name the phone model for these. The detail of each is in `docs/decisions.md` under
the build date, and in the roadmap archive.

### Pending

- [ ] **[T2]** Copy-override trust guard (Fix 1, built 2026-09-24): ask Coach for a copy WITH a per-set
  change → Coach says plainly that per-set changes aren't applied, and does not agree, claim success or offer
  a later edit — model behaviour on the real prompt.
- [ ] **[T2]** Confirmed-row legibility (5.3c follow-up (c), confirmed half, built 2026-09-25): confirm a few
  cards → each confirmed row reads verb + summary (for example "Logged — Dip: BW × 7 · warmup"), not a bare
  "Logged" — confirmed on the real tap path.
- [ ] **[T2]** log_set variationKey validation (Issue 1 step 1, built 2026-09-30): sets Coach logs land in
  the right variation, with no phantom bucket in History or Progress; a key that changes meaning is refused,
  not stored — model-supplied keys on the real prompt.
- [ ] **[T2]** Validator consistency (built 2026-10-01): ask Coach to add an exercise to a routine without
  naming a required variation choice → it asks or is refused, and never fills in a default — model
  behaviour on the real prompt.
- [ ] **[T2]** The "already active" card reads local time ((bh), built 2026-10-06): with a workout active, ask
  Coach to start another → the card reads "A workout is already active (started <your local start time>)." —
  never ISO or UTC.
- [ ] **[T2]** Coach repeats the start in local time ((bh), built 2026-10-06): ask Coach "when did I start this
  workout?" → it answers in local time, never UTC or ISO — model behaviour on the real prompt.

### Recorded

- [x] **[T2]** Relative-date anchor (5.3c follow-up (a)): Coach resolves "yesterday" and other relative
  days correctly.
  signed off: 2026-09-25 / operator's physical device
- [x] **[T2]** Write-card detail (5.3c follow-up (b)): log-set, RIR, edit and delete cards lead with the
  variation and show warmup and RIR.
  signed off: 2026-09-25 / operator's physical device
- [x] **[T2]** Copy start card (5.3c follow-up (d)): the card says it is a copy, names the source date and
  lists its contents.
  signed off: 2026-09-25 / operator's physical device
- [x] **[T2]** log_set's nullable rir: a clean copy, with no RIR 0 on a no-RIR set and no stale warning
  prose (recorded in `docs/decisions.md` 2026-09-29).
  signed off: 2026-09-29 / operator's physical device
- [x] **[T2]** Copy-target validation: a copy's logged sets match the source ledger.
  signed off: 2026-09-30 (operator-confirmed) / operator's physical device
- [x] **[T2]** One write proposal per copy turn: no batched duplicate sets in a copy.
  signed off: 2026-09-30 (operator-confirmed) / operator's physical device
- [x] **[T2]** The coach-scope-12 layering cleanup: no regression on device.
  signed off: 2026-09-30 (operator-confirmed) / operator's physical device
- [x] **[T2]** Copy-finish fixes: a copy can be closed — the finish card appears after the last set.
  signed off: 2026-09-30 (operator-confirmed) / operator's physical device
- [x] **[T2]** Logger resume-seed fix (built 2026-10-01): a no-regression check — manual and routine
  logging both correct (the bug itself needs legacy data; the unit tests and the 4d gate check are its proof).
  signed off: recorded 2026-10-02 (c15f5e9) / operator's physical device
- [x] **[T2]** Unique routine names: a duplicate name is blocked on the routines screen and through Coach;
  renaming, including a case-only rename of a routine's own name, works.
  signed off: 2026-10-02 / operator's physical device
- [x] **[T2]** Unique custom-exercise names: built-in and duplicate names are blocked on the screen and
  through Coach.
  signed off: recorded 2026-10-04 (9bd7308) / operator's physical device
- [x] **[T2]** The variation-dimension questions (Issue 1, steps 2–3): Coach asks for each unspecified
  dimension separately; it read "standard pull-up" as a width and said so; it asked when two or more
  variations were logged; it never picked a grip without asking. Issue 1 is complete.
  signed off: 2026-10-04 / operator's physical device
- [x] **[T2]** Coach's error experience (Slice 1): the offline message appeared correctly. The
  out-of-credit message could not be device-tested once credit was topped up; the exact device payload is
  replayed through the real code in the unit and screenshot tests.
  signed off: 2026-10-04 / operator's physical device
- [x] **[T2]** The copy flow (Slices 2 and 3, together): extra sets logged as extras; a typed "continue"
  proposed the exact next set; "Continue copy" stayed after a typed message; no set was doubled after the
  last set. Found on the way: a stale copy card can double a set — roadmap follow-up (y).
  signed off: 2026-10-05 / operator's physical device
- [x] **[T2]** The simulator-only guard for UI-test launch arguments: the Debug build on the phone behaved
  normally — data intact, the Face ID lock applies.
  signed off: 2026-10-05 / operator's physical device
- [x] **[T2]** The finished-workout gap fix (follow-up (aj)): Coach refused to add a set to yesterday's
  workout; normal logging was unaffected; a waiting card whose workout had finished showed "That workout has
  finished, so nothing was changed."
  signed off: 2026-10-05 / operator's physical device
- [x] **[T2]** The copy-card tie fix (follow-up (y), built 2026-10-06): no set logged twice during a copy;
  every copy card shows "Set N of M"; an older card for a set reads "This card is out of date — nothing was
  changed." — the operator confirmed on the phone that the fix works.
  signed off: 2026-10-06 / operator's physical device
- [x] **[T2]** Coach's finish cancels the rest-done alert ((aw), built 2026-10-06): log a working set so the
  rest timer starts, close the logger, finish through Coach, background the app → no "Rest complete". A control
  test first showed that "Rest complete" does arrive when nothing cancels it.
  signed off: 2026-10-06 / operator's physical device
- [x] **[T2]** Coach's discard cancels the rest-done alert ((aw), built 2026-10-06): the same, discarding
  through Coach → no "Rest complete".
  signed off: 2026-10-06 / operator's physical device
- [x] **[T2]** The logger's own finish still cancels it ((aw), built 2026-10-06): the same, finishing in the
  logger → no "Rest complete" (unchanged behaviour, now through the shared executor).
  signed off: 2026-10-06 / operator's physical device
- [x] **[T2]** A copy ends when its workout is finished on a screen ((bk), built 2026-10-06): a copy started
  through Coach, one set confirmed, the workout finished in the logger, a new workout started on Today → Coach
  showed no "Copy paused.", no Continue copy, and offered nothing from the old copy.
  signed off: 2026-10-06 / operator's physical device
- [x] **[T2]** A copy ends when its workout is discarded on a screen ((bk), built 2026-10-06): the same,
  discarding the workout instead of finishing it.
  signed off: 2026-10-06 / operator's physical device
- [x] **[T2]** Custom-exercise increment in the user's unit ((bg), built 2026-10-06): with the app set to lbs,
  increments of 3 and 5 lbs were set through Coach.
  signed off: 2026-10-06 / operator's physical device
- [x] **[T2]** Custom-exercise rest outside the screen's steps ((bg), built 2026-10-06): a 100-second rest was
  refused, and the rest moves in 15-second steps.
  signed off: 2026-10-06 / operator's physical device
