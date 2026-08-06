# Device sign-off checklist

Per-phase list of every item that the `/gate` verification **structurally CANNOT prove** —
permission sheets, haptics, notification delivery, tap routing, real HealthKit values, and
visual navigation results. The gate proves build + unit + UI-smoke; it cannot feel a haptic,
tap a notification, drive a system permission sheet, or read a real Apple Watch. Each item
below must be **physically ticked on a real device** before its phase can close.

**Phase-close rule (LOCKED — see CLAUDE.md Conventions):** a phase is NOT marked DONE at
phase-close until its section here is **fully ticked**.

**Item format:**

```
- [ ] <what to verify> — <why the gate can't prove it>
  signed off: <date> / <device>        ← fill in ONLY when ticked
```

`- [ ]` = not yet verified · `- [x]` = verified (with the date/device on the sign-off line).
Source of each item is the matching `docs/decisions.md` DEVICE SIGN-OFF block or the
`docs/roadmap.md` carried-forward section — items are pulled from the record, never invented.

---

## Phase 2 (HealthKit + Notifications)

> Seeded from the authoritative record: every `DEVICE SIGN-OFF` block in `docs/decisions.md`
> for Phase 2, plus the still-open device-only items in `docs/roadmap.md` →
> "Phase 2 carried-forward / open items". Phase 2 was marked DONE (2026-07-28) on a green
> gate; almost all of these were left to a device pass and the record does NOT show them
> ticked, so they remain unticked here — this checklist is exactly where that gap now lives.

### Notifications — Stage 1 (rest-done alert + foreground suppression + permission move)

- [ ] Permission prompt appears at workout start (first time, not cold launch) — gate can't trigger or observe the iOS notification-permission sheet.
  signed off: _______ / _______
- [ ] Background after starting rest → rest-done notification fires with sound — gate can't prove a notification fired.
  signed off: _______ / _______
- [ ] Foregrounded on the rest card → no banner (Option A suppression) — gate can't observe foreground presentation behavior.
  signed off: _______ / _______
- [ ] Adjust rest → rest-done fires at the new time — notification timing/delivery is device-only.
  signed off: _______ / _______
- [ ] Log-next / finish / discard → no stray rest-done notification — cancel behavior is delivery-side, device-only.
  signed off: _______ / _______

### Notifications — Stage 2 (tap routing + foreground rest-end cue)

- [ ] Tap a backgrounded rest-done notification → opens the active workout (Today fallback if ended) — gate can't tap a notification or prove routing.
  signed off: _______ / _______
- [ ] Tap a stale-session notification → opens the active workout — same; tap routing is device-only.
  signed off: _______ / _______
- [ ] Foreground at rest-countdown zero → ONE haptic + one card pulse (no repeat, no banner) — gate can't feel a haptic or observe the pulse.
  signed off: _______ / _______
- [ ] Adjust rest mid-countdown → cue fires once at the NEW zero — single-fire timing is device-only.
  signed off: _______ / _______

### Bug fix — black screen after discarding a workout

- [ ] Empty-discard → clean return to Today, no black screen, no force-kill — the defect was a visual/presentation strand the gate can't see.
  signed off: _______ / _______
- [ ] With-sets discard → clean return to Today, no black screen, no force-kill — same visual result.
  signed off: _______ / _______
- [ ] Finish → still returns to Today — visual navigation result.
  signed off: _______ / _______

### HealthKit — Stage 1 (plumbing + entitlement + auth + primer)

- [ ] Primer opens on Connect (not the old "Coming Soon" alert); Continue triggers the iOS Health sheet — a green gate can't confirm a permission sheet fired.
  signed off: _______ / _______
- [x] Deny on the system Health sheet → returns to Today cleanly, no crash, honest denied/guidance state, no fabricated data — gate can't drive the system Health sheet.
  signed off: 2026-07-27 / Simulator iPhone 17 (fresh install)
- [ ] Allow on the system Health sheet → returns to Today with no crash and no fake data — gate can't drive the system Health sheet.
  signed off: _______ / _______
- [ ] Cancel / Not Now → backs out of the primer cleanly — flow result the gate can't observe.
  signed off: _______ / _______

_(HealthKit Stage 2 had no device sign-off — reads/baseline, no UI to see; verified on device via Stage 3 below.)_

### HealthKit — Stage 3 (readiness triad card on Today)

- [ ] Granted → real sleep / HRV / resting-HR with correct units and a sensible "vs usual" at ≥14 days (bare values under 14) — needs real Health/Watch data the simulator can't produce.
  signed off: _______ / _______
- [ ] A signal with no reading last night → muted "no reading" state, not a 0 — needs a real missing-reading case.
  signed off: _______ / _______
- [ ] Access off → Settings-guidance line, no silent bounce, no crash, no fake numbers — real read-authorization state is device-only.
  signed off: _______ / _______

### HealthKit — Stage 4 (readiness detail screen)

- [ ] Granted tap → detail screen (not primer); primer only on first connect — real granted state is device-only.
  signed off: _______ / _______
- [ ] Sleep shows "7h 50m" (value + usual) on card + detail — needs real overnight sleep data.
  signed off: _______ / _______
- [ ] Show-more per-signal direction/tint correct, with load + steps NEUTRAL — needs real multi-signal data.
  signed off: _______ / _______
- [ ] Wrist temp reads as a sensible absolute, no invented comparison — needs real wrist-temp data.
  signed off: _______ / _______

### HealthKit — Stage 5 (Settings "Apple Health" entry)

- [ ] Granted → Settings card shows Connected + navigates to detail — real granted state is device-only.
  signed off: _______ / _______
- [ ] Access-off → guidance line + iOS Settings deep-link + the Health-path directions — real access-off state is device-only.
  signed off: _______ / _______
- [ ] Connect path opens the SAME primer as Today — visual/navigation result.
  signed off: _______ / _______

### HealthKit — honest empty-state copy + overnight window (wrist-temp)

- [ ] Wrist temp shows a value, or if still empty the LOGGED query error is captured — real Health reads are device-only.
  signed off: _______ / _______
- [ ] Honest empty-state copy renders correctly on a real empty case — needs a real empty read.
  signed off: _______ / _______
- [ ] Sleep + wrist temp both resolve "last night" for an overnight sample — needs real overnight samples.
  signed off: _______ / _______

### Carried-forward / open (device+human pass — from `docs/roadmap.md`)

- [ ] HealthKit CONNECTED-state screenshots — `screenshots/home/` readiness triad + the missing `screenshots/readiness/` (triad & detail with real values) — the simulator can't produce real HealthKit values, and Home/Readiness have no capture tests.
  signed off: _______ / _______
- [ ] Wrist-temperature read-access issue — real nightly wrist-temp data exists in Apple Health but a direct query returns count=0 to the app (resting-HR control returns 90 on the identical path) — external read-access/availability, device-only to investigate.
  signed off: _______ / _______
- [ ] Primer-flash-on-Deny (cosmetic) — the primer briefly re-appears for a split second during the Deny transition before landing on Today — a visual transition-timing artifact the gate can't see.
  signed off: _______ / _______

---

## Phase 2b (Routines/Templates + Voice notes)

### Tooling — schema-guard edit interlock

- [ ] Editing a `Models/*.swift` (or `Data/FitLogSchema.swift`) file with NO fresh token → the edit is BLOCKED with the guidance message — hook behavior fires only in a live Claude Code session, which `/gate` can't exercise.
  signed off: _______ / _______
- [ ] Run `./.claude/hooks/schema-guard-clear.sh` (migration-sim passes + type EXPORTED) then edit a schema file → the edit is ALLOWED — requires the interactive clear-script + a live session.
  signed off: _______ / _______
- [ ] Token older than 24h → editing a schema file is BLOCKED again — time-window expiry is only observable against a real clock in a live session.
  signed off: _______ / _______

### Tooling — gate-passed commit guard

- [ ] `git commit` with NO prior green gate (no marker) → BLOCKED with the "no /gate marker" reason — PreToolUse hook behavior fires only in a live Claude Code session, which `/gate` can't self-exercise.
  signed off: _______ / _______
- [ ] Run `/gate` green, then commit the SAME staged content → ALLOWED — requires a real gate run writing the marker + a live commit.
  signed off: _______ / _______
- [ ] Edit a staged file AFTER the gate, then commit it → BLOCKED with the "file … changed since the gate" reason — the per-committed-blob key only proves out against a real edit + commit.
  signed off: _______ / _______
- [ ] `GATE_OVERRIDE=1 git commit …` → ALLOWED, with the loud "gate check overridden by GATE_OVERRIDE" stderr echo — the override path is only observable in a live session.
  signed off: _______ / _______

### Tooling — screenshots the regen script CANNOT produce (device+human pass)

- [x] `screenshots/home/*.png` (active / empty / stale / with-data) — ✅ NOW simulator-captured by
  `HomeScreenshotTests` (existing seeds + `-uitestDark`) and in the `regen-screenshots.sh` pipeline
  (2026-08-02, Phase 2b close). Current dark-first 4-tab shots, non-connected Today.
  signed off: n/a — simulator-captured / 2026-08-02
- [ ] Readiness card CONNECTED triad on Home — STILL device-only: it needs real HealthKit values a
  simulator can't produce, so it is NOT captured by `HomeScreenshotTests` (those show the honest
  non-connected state). Capture by hand on a device if a connected-state shot is ever wanted.
  signed off: _______ / _______

### Voice notes — Build 1 (capture) — all device-only (mic + Speech)

- [ ] First record tap → mic permission prompt appears, THEN (on mic grant) the speech-recognition prompt — in that order.
  signed off: _______ / _______
- [ ] Mic DENIED → recording does not start; the "Microphone access needed" alert appears.
  signed off: _______ / _______
- [ ] Mic granted, speech DENIED (or on-device unsupported) → recording still works and saves; `text` is left unchanged (transcript skipped).
  signed off: _______ / _______
- [ ] Record → running timer + Stop shown; Stop → brief "Transcribing…" spinner, then the transcript fills the note `text`.
  signed off: _______ / _______
- [ ] Recording on a card with EXISTING note text → "Replace note text?" confirm; Replace overwrites, Keep current leaves text; audio kept either way.
  signed off: _______ / _______
- [ ] Re-record on a card that has audio → old audio discarded, new one attached (one file per note; `VoiceNotes/` has a single `.m4a` for that note id).
  signed off: _______ / _______
- [ ] Voice-only note (record, leave text empty) → persists across exercise-switch/close/reopen (not deleted by the empty-text rule).
  signed off: _______ / _______
- [ ] Delete the set's variation / discard the session → the note's `.m4a` is removed from `VoiceNotes/` (funnel).
  signed off: _______ / _______
- [ ] Relaunch after a mid-record crash (or a stray `.m4a`) → the orphan sweep removes any `VoiceNotes/*.m4a` with no owning note.
  signed off: _______ / _______

### Voice notes — Build 2 (playback) — all device-only (real audio)

- [ ] Has-audio note shows play/pause + duration; tapping Play plays the recording, tapping again pauses, tapping again resumes.
  signed off: _______ / _______
- [ ] Start playback on note B while note A is playing → A stops immediately, only B is heard (single shared player, no overlap).
  signed off: _______ / _______
- [ ] Switch the variation/exercise chip while playing → audio STOPS (not paused).
  signed off: _______ / _______
- [ ] Tap Finish (or Close) while playing → audio STOPS.
  signed off: _______ / _______
- [ ] Background the app while playing → audio STOPS (does not keep playing in background).
  signed off: _______ / _______
- [ ] A note whose `.m4a` is missing on disk → shows a disabled "Audio unavailable" state (with re-record), no dead play button, no crash.
  signed off: _______ / _______

### Session-level voice note (v7) — all device-only (mic + Speech + real audio)

- [ ] In the finish sheet, record → stop → transcript fills the session note; play/pause + duration work; re-record replaces.
  signed off: _______ / _______
- [ ] Record a session note, tap **Save Workout** → reopen/inspect: the session persists its audio (plays back) and note text.
  signed off: _______ / _______
- [ ] Record a session note, tap **Discard Workout** → returns cleanly to Today (no black screen) AND the `.m4a` is gone from `VoiceNotes/`.
  signed off: _______ / _______
- [ ] Record a session note, tap **Cancel** (not save/discard) → returns to the active workout; the stray `.m4a` is removed by the orphan sweep on next launch (session-note file not wrongly kept OR a live saved one wrongly deleted).
  signed off: _______ / _______
- [ ] Recording a session note with existing note text → "Replace note text?" confirm; Replace overwrites, Keep current leaves text; audio kept either way.
  signed off: _______ / _______
- [ ] Background the app while recording/playing in the finish sheet → audio STOPS.
  signed off: _______ / _______
- [ ] Regression: empty-discard, with-set-discard, and finish all still return cleanly to Today (the 2026-07-27 black-screen fix is intact with the new sheet `.onDisappear`).
  signed off: _______ / _______

### Routines — Build 1 (data + management) — gate proves build/unit; device confirms the CRUD flow + real migration — ✅ DONE (operator, 2026-08-02)

- [x] Settings → Routines opens the management screen; empty state shows "No Routines" + New Routine.
  signed off: operator / 2026-08-02
- [x] Create a routine (name) → appears in the list; create a second → ordering is stable.
  signed off: operator / 2026-08-02
- [x] Rename a routine → the new name shows in the list and detail title.
  signed off: operator / 2026-08-02
- [x] Delete a routine → confirmation alert appears; confirming removes it (and its entries); Cancel keeps it.
  signed off: operator / 2026-08-02
- [x] Reorder routines (Edit → drag) → the new order persists across leaving/reopening the screen.
  signed off: operator / 2026-08-02
- [x] In a routine, Add Exercise → pick an exercise WITH dimensions → variation picker appears → Add creates the entry with the right variation subtitle.
  signed off: operator / 2026-08-02
- [x] Add a zero-dimension exercise (Dip) → added immediately with NO variation step (bare `dip`, empty subtitle).
  signed off: operator / 2026-08-02
- [x] Add a DUPLICATE exercise+variation → allowed (two entries).
  signed off: operator / 2026-08-02
- [x] Remove an entry (swipe) and reorder entries (Edit → drag) → both persist across reopening.
  signed off: operator / 2026-08-02
- [x] An empty routine (no entries) → shows the "add your first exercise" state and persists as empty.
  signed off: operator / 2026-08-02
- [x] v8 migration on a REAL device store: install over a pre-v8 build (or a real v7 store) → existing workouts/notes intact, Routines starts empty, no data loss. (Export a JSON backup FIRST per the schema-change rule.)
  signed off: operator / 2026-08-02

### Routines — Build 2 (start-from-routine) — gate proves build/unit; device confirms the start flow

- [ ] With ≥1 startable routine, the Today FAB is a menu ("Empty Workout" + one item per routine); with NO startable routines it's the plain "+" start button (no clutter for non-routine users).
  signed off: _______ / _______
- [ ] Start from a routine → the logger opens seeded to the routine's FIRST exercise (right variation; a dip entry seeds as bare `dip`, no variation).
  signed off: _______ / _______
- [ ] "Next in routine" cue advances to the next queued exercise (correct variation), via the normal selection (audio stops on the variation change).
  signed off: _______ / _______
- [ ] Guide-not-lock: you can still pick any exercise, ADD an off-routine exercise, and SKIP queued ones — the queue never blocks the picker.
  signed off: _______ / _______
- [ ] Empty routines are NOT offered in the start menu; if no routines exist, the FAB is unchanged.
  signed off: _______ / _______
- [ ] No regression: finish and discard (empty + with-sets) still return cleanly to Today (no black screen) after a routine-started workout.
  signed off: _______ / _______
- [ ] Resume after logging (close → Resume) does NOT re-jump to the routine's first exercise (seed is gated to the fresh/no-sets state).
  signed off: _______ / _______

---

## Phase 3 (Security & Backup)

### File protection on `VoiceNotes/*.m4a` — `.complete` (security review #5, finding #3)

> The `/gate` runs on the simulator, where file protection is NOT surfaced
> (`attributesOfItem[.protectionKey]` returns nil), so the unit tests assert the FUNCTIONAL
> path (move / replace / re-protect) and the `.complete` VALUE only where a platform reports
> it. The real on-disk class is device-only — these items prove it.

- [x] After recording a voice note, read the live `NSFileProtectionKey` on that `VoiceNotes/<id>.m4a` on device → it is `NSFileProtectionComplete` — the simulator returns nil, so only a device confirms the class was applied. **ACCEPTED on the strict device-only test + code review** — iOS does not reliably expose the class value back through `attributesOfItem` on-device either (by design), so acceptance rests on the functional lock-behavior test below + the single `setCompleteProtection` write path.
  signed off: operator / 2026-08-04 (build 0a5b633)
- [x] Functional: record a voice note → lock the device → unlock → playback still works; re-record over it; delete it → no regression (the `.complete` class does not break the foreground record/play/re-record/delete flow).
  signed off: operator / 2026-08-04 (build 0a5b633)
- [x] A pre-existing `.m4a` (recorded on a build BEFORE this change, so container-default protection) is upgraded to `.complete` by the launch re-protect sweep — **ACCEPTED on the strict device-only test + code review** (the class value is not exposed on-device by design; the `reprotectAll` launch pass + functional no-regression cover it).
  signed off: operator / 2026-08-04 (build 0a5b633)

### Face ID app-lock (Build 2b) — all device-only (biometric auth + app-switcher snapshots)

> The gate/simulator cannot present a real Face ID prompt or inspect the app-switcher snapshot.
> `AppLockTests` cover the grace/toggle/state-machine logic; these prove the on-device behavior.

- [x] Enable the App Lock toggle → it requires a successful Face ID FIRST before turning on.
  signed off: operator / 2026-08-04 (build 0a5b633)
- [x] On a device/profile with NO passcode set → enabling refuses and shows the "Passcode Required" warning; toggle stays off. (If testable.)
  signed off: operator / 2026-08-04 (build 0a5b633)
- [x] Cold launch with lock ON → the Lock screen shows and auto-prompts Face ID; success enters the app.
  signed off: operator / 2026-08-04 (build 0a5b633)
- [x] Background > 60s → return re-locks (Lock screen). Background < 60s → return does NOT lock.
  signed off: operator / 2026-08-04 (build 0a5b633)
- [x] Failed / cancelled Face ID → stays on the Lock screen, does not fall through into the app; Unlock re-prompts.
  signed off: operator / 2026-08-04 (build 0a5b633)
- [x] Passcode fallback works when Face ID fails/unavailable (enter device passcode → unlocks).
  signed off: operator / 2026-08-04 (build 0a5b633)
- [x] App-switcher preview shows the privacy cover (opaque), NOT app content — check BOTH during the 60s grace AND while locked. (Known limitation: a snapshot during grace with an active-workout cover / Settings sheet OPEN may still show that modal — deferred, see docs/security.md.)
  signed off: operator / 2026-08-04 (build 0a5b633)
- [x] Notification-through-lock (carries Build 2a's deferred check): with lock ON and the app locked, tap a rest-done notification → after unlock it routes into the active workout (route held, not dropped).
  signed off: operator / 2026-08-04 (build 0a5b633)
- [x] Disabling the App Lock toggle → requires a successful auth (Face ID/passcode) before it turns off.
  signed off: operator / 2026-08-04 (build 0a5b633)

### Backup restore-replace (Build B2) — first time real data is REPLACED (seatbelt + audio restore + `.complete`)

> The gate proves the restore logic on the simulator; only a device can prove the real
> replace-your-data flow, audio playback of restored recordings, and `.complete` on restored files.

- [ ] Restore-replace on device from a real 4.0 container (audio ON): current data is replaced; restored history / routines / settings all present; restored voice notes PLAY BACK (proves the audio files restored correctly).
  signed off: _______ / _______
- [ ] Restored `.m4a` carry `.complete` protection — functional: playback works while unlocked (or the accepted-on-strict-test approach from Build 1, since iOS doesn't expose the class value on-device).
  signed off: _______ / _______
- [ ] Seatbelt: a pre-restore snapshot was written BEFORE the replace — find it on device at `Application Support/PreRestoreSnapshots/pre-restore-<timestamp>/`.
  signed off: _______ / _______
- [ ] Audio-OFF container restore: text/transcript restored, no audio, no crash.
  signed off: _______ / _______
- [ ] Cancel the confirm dialog → nothing changes (no clear, no snapshot needed).
  signed off: _______ / _______
- [ ] Import (add/merge) still works unchanged alongside the new Restore.
  signed off: _______ / _______

### Voice-note transcription fix (`shouldReportPartialResults = false`) — device-only (genuine on-device recognition)

> The simulator can't run genuine on-device speech recognition against a long file — only a device
> proves the truncation fix. Read the `[FitLog] 🎤` success-path diagnostic from the run log.

- [ ] Record a LONG voice note (several sentences, well past the length that previously truncated) → the FULL text transcribes, not just the last few words.
  signed off: _______ / _______
- [ ] Read the `[FitLog] 🎤 Transcription final` log line: report callbacks, isFinal, textLength. ONE isFinal + full length → fix COMPLETE. Multiple isFinal → flag it (multi-utterance accumulation follow-up needed).
  signed off: _______ / _______
- [ ] A short note still transcribes correctly (no regression).
  signed off: _______ / _______
- [ ] Audio still records and plays back (unchanged path — sanity check).
  signed off: _______ / _______

### CRUD-failure toast — UIWindow host (Build 3) — over-modal layering is device-only

> A UIWindow overlay's layering over a `.fullScreenCover` and its touch-passthrough are device behavior
> the simulator/gate can't prove. The 🐞 debug trigger was on THREE screens (`DebugCRUDTrigger`, the
> Build-2 trigger extended): the bare Today toolbar, the active-workout cover toolbar, AND the Settings
> sheet toolbar — so the over-modal cases were directly firable. All items below device-confirmed
> 2026-08-06; the whole `#if DEBUG` scaffold has since been REMOVED (cleanup build). The toast host, the
> `ErrorReporter`, and every production catch-and-report call site remain in place.

- [x] Start an active workout (fullScreenCover) → tap the 🐞 in the active-workout toolbar → the toast appears OVER the active-workout screen, not hidden behind it. (THE FIX'S PROOF.)
  signed off: satishgunjal / 2026-08-06
- [x] Open Settings (a .sheet) → tap the 🐞 in the Settings toolbar → the toast appears OVER the sheet.
  signed off: satishgunjal / 2026-08-06
- [x] Toast still: generic message, ~3s auto-dismiss, does NOT block touches under it (tap-through works), no layout shift.
  signed off: satishgunjal / 2026-08-06
- [x] Face ID: with lock ON, lock the app / background it → NO toast draws over the lock screen or the app-switcher privacy cover.
  signed off: satishgunjal / 2026-08-06
- [x] Bare-tab toast (Today 🐞) still works as before (no regression).
  signed off: satishgunjal / 2026-08-06
