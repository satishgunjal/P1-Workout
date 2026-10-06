# Device sign-off checklist

Per-phase list of every item that the `/gate` verification **structurally CANNOT prove** —
permission sheets, haptics, notification delivery, tap routing, real HealthKit values, and
visual navigation results. The gate proves build + unit + UI-smoke; it cannot feel a haptic,
tap a notification, drive a system permission sheet, or read a real Apple Watch. Each item
below must be signed off before its phase can close.

## Two-tier sign-off model (LOCKED)

Sign-off is split into two tiers by what actually verifies the item. This is because we
validated (capability spike, 2026-08-06) that Claude Code's inbuilt iOS Simulator works in
this setup and **faithfully reproduces** visual/layout, modal layering,
window-levels, and tap/present navigation — it agreed with the physical device on a
known-answer case (the CRUD toast's modal-layering class). It does NOT reproduce hardware
behavior. See `docs/decisions.md` 2026-08-06 (two-tier sign-off adoption) for the full
rationale and the boundary.

- **Tier 1 — Simulator sign-off.** Claude Code clears these via the inbuilt simulator panel +
  screenshots, **no physical device**: visual/layout, modal layering, window-levels,
  tab/present/push navigation and flow, new-UI screenshots, light/dark appearance.
- **Tier 2 — Device-only sign-off.** Requires the **physical device** — the simulator fakes or
  cannot produce these: real biometric hardware behavior (passcode fallback, no-passcode-set
  refusal, real biometric match/fail), data file-protection class (simulator returns nil for
  the protection attribute), app-switcher privacy-cover OS snapshot, real HealthKit/Watch
  values, haptics, and push/APNs delivery.

**Classification rules (LOCKED):**

1. **Split ambiguous items WITHIN the item — do not lump.** Worked examples:
   - **Face ID:** the flow/UI (lock screen appears, auth prompt, success routes in, cancel
     stays on lock) = **Tier 1** (simulator Features → Face ID → Matching Face); the security
     edges (passcode fallback works, no-passcode-set refusal, real biometric match/fail) =
     **Tier 2**.
   - **Face ID privacy-cover** (and its parked PassthroughWindow migration): the cover's
     **rendering** = **Tier 1**; whether it actually **prevents the app-switcher snapshot leak**
     = **Tier 2**.
   - **File-protection on `.m4a`:** the functional record→lock→unlock→play behavior can be
     shown = **Tier 1**; the actual `.complete` protection-class **VALUE** = **Tier 2**
     (simulator returns nil — established in Build 1).
2. **Simulator captures default to DARK theme** — matches the app's dark-mode-first design and
   the `-dark`/unsuffixed screenshot convention. Set the simulator Appearance to Dark and/or
   launch with `-uitestDark`. Light captured only where a suite ships both modes.

**Phase-close rule (LOCKED — see CLAUDE.md Conventions):** a phase is NOT marked DONE at
phase-close until its section here is **fully ticked**. The tier split does NOT weaken this —
it only moves genuinely-visual items to a Claude-clearable tier. **Tier-2 hardware items still
require a real device and still block phase close.**

**Item format:**

```
- [ ] **[T1]**/**[T2]** <what to verify> — <why the gate can't prove it>
  signed off: <date> / <device or "Simulator …">   ← fill in ONLY when ticked
```

`- [ ]` = not yet verified · `- [x]` = verified (with the date/device on the sign-off line).
`**[T1]**` = Tier 1 (simulator) · `**[T2]**` = Tier 2 (device-only). An item whose strands
span both tiers carries the tier of its STRICTEST strand plus an inline split note.
Source of each item is the matching `docs/decisions.md` DEVICE SIGN-OFF block or the
`docs/roadmap.md` carried-forward section — items are pulled from the record, never invented.

> **Tier labels are applied to Phase 3 onward** (adopted 2026-08-06). Phase 2 / 2b items above
> predate the model and are left as-was (their sign-off state is unchanged); apply the tiers to
> any future re-verification of them.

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

- [x] **[T2]** After recording a voice note, read the live `NSFileProtectionKey` on that `VoiceNotes/<id>.m4a` on device → it is `NSFileProtectionComplete` — the simulator returns nil, so only a device confirms the class was applied. (Protection-class VALUE = Tier 2 per the file-protection rule.) **ACCEPTED on the strict device-only test + code review** — iOS does not reliably expose the class value back through `attributesOfItem` on-device either (by design), so acceptance rests on the functional lock-behavior test below + the single `setCompleteProtection` write path.
  signed off: operator / 2026-08-04 (build 0a5b633)
- [x] **[T1]** Functional: record a voice note → lock the device → unlock → playback still works; re-record over it; delete it → no regression (the `.complete` class does not break the foreground record/play/re-record/delete flow). (Functional record→lock→unlock→play flow = Tier 1; the simulator can show the flow but does not enforce the protection class — that VALUE is the Tier-2 item above.)
  signed off: operator / 2026-08-04 (build 0a5b633)
- [x] **[T2]** A pre-existing `.m4a` (recorded on a build BEFORE this change, so container-default protection) is upgraded to `.complete` by the launch re-protect sweep — **ACCEPTED on the strict device-only test + code review** (the class value is not exposed on-device by design; the `reprotectAll` launch pass + functional no-regression cover it). (Protection-class VALUE = Tier 2.)
  signed off: operator / 2026-08-04 (build 0a5b633)

### Face ID app-lock (Build 2b) — all device-only (biometric auth + app-switcher snapshots)

> The gate/simulator cannot present a real Face ID prompt or inspect the app-switcher snapshot.
> `AppLockTests` cover the grace/toggle/state-machine logic; these prove the on-device behavior.

- [x] **[T1]** Enable the App Lock toggle → it requires a successful Face ID FIRST before turning on. (Auth-prompt flow → success routes = Tier 1; simulator Features → Face ID → Matching Face.)
  signed off: operator / 2026-08-04 (build 0a5b633)
- [x] **[T2]** On a device/profile with NO passcode set → enabling refuses and shows the "Passcode Required" warning; toggle stays off. (If testable.) (No-passcode-set refusal = security edge = Tier 2.)
  signed off: operator / 2026-08-04 (build 0a5b633)
- [x] **[T1]** Cold launch with lock ON → the Lock screen shows and auto-prompts Face ID; success enters the app. (Lock-screen appears + auth prompt + success routes in = Tier 1.)
  signed off: operator / 2026-08-04 (build 0a5b633)
- [x] **[T1]** Background > 60s → return re-locks (Lock screen). Background < 60s → return does NOT lock. (Grace + lock-screen-on-return is app logic/flow = Tier 1; `AppLockTests` also cover the grace state machine.)
  signed off: operator / 2026-08-04 (build 0a5b633)
- [x] **[T1]** Failed / cancelled Face ID → stays on the Lock screen, does not fall through into the app; Unlock re-prompts. (Cancel / simulated-non-match stays on lock = Tier 1; a REAL biometric match/fail on hardware = Tier 2.)
  signed off: operator / 2026-08-04 (build 0a5b633)
- [x] **[T2]** Passcode fallback works when Face ID fails/unavailable (enter device passcode → unlocks). (Passcode fallback = security edge = Tier 2.)
  signed off: operator / 2026-08-04 (build 0a5b633)
- [x] **[T2]** App-switcher preview shows the privacy cover (opaque), NOT app content — check BOTH during the 60s grace AND while locked. (Known limitation: a snapshot during grace with an active-workout cover / Settings sheet OPEN may still show that modal — deferred, see docs/security.md.) (Cover RENDERING = Tier 1, but whether the OS app-switcher snapshot actually shows the cover instead of app content = Tier 2 — this item is the snapshot behavior.)
  signed off: operator / 2026-08-04 (build 0a5b633)
- [x] **[T2]** Notification-through-lock (carries Build 2a's deferred check): with lock ON and the app locked, tap a rest-done notification → after unlock it routes into the active workout (route held, not dropped). (Notification delivery + tap routing = Tier 2.)
  signed off: operator / 2026-08-04 (build 0a5b633)
- [x] **[T1]** Disabling the App Lock toggle → requires a successful auth (Face ID/passcode) before it turns off. (Auth-prompt flow = Tier 1; the real passcode-fallback strand is the Tier-2 item above.)
  signed off: operator / 2026-08-04 (build 0a5b633)

### Backup restore-replace (Build B2) — first time real data is REPLACED (seatbelt + audio restore + `.complete`)

> The gate proves the restore logic on the simulator; only a device can prove the real
> replace-your-data flow, audio playback of restored recordings, and `.complete` on restored files.

- [x] **[T1]** Restore-replace on device from a real 4.0 container (audio ON): current data is replaced; restored history / routines / settings all present; restored voice notes PLAY BACK (proves the audio files restored correctly). (Functional restore + data-replace + audio playback all show on the simulator = Tier 1; the `.complete` on restored files is the Tier-2 item below.)
  signed off: operator-confirmed (physical device) / 2026-08-08
- [x] **[T2]** Restored `.m4a` carry `.complete` protection — functional: playback works while unlocked (or the accepted-on-strict-test approach from Build 1, since iOS doesn't expose the class value on-device). (Protection-class VALUE = Tier 2; the functional playback strand is Tier 1, covered above.)
  signed off: operator-confirmed (physical device) / 2026-08-08
- [x] **[T1]** Seatbelt: a pre-restore snapshot was written BEFORE the replace — find it at `Application Support/PreRestoreSnapshots/pre-restore-<timestamp>/`. (Deterministic filesystem artifact, inspectable in the simulator container = Tier 1.)
  signed off: operator-confirmed (physical device) / 2026-08-08
- [ ] **[T1]** Audio-OFF container restore: text/transcript restored, no audio, no crash. (Functional restore = Tier 1.)
  signed off: _______ / _______
- [ ] **[T1]** Cancel the confirm dialog → nothing changes (no clear, no snapshot needed). (Flow/UI = Tier 1.)
  signed off: _______ / _______
- [ ] **[T1]** Import (add/merge) still works unchanged alongside the new Restore. (Functional = Tier 1.)
  signed off: _______ / _______

### Voice-note transcription fix (`shouldReportPartialResults = false`) — device-only (genuine on-device recognition)

> The simulator can't run genuine on-device speech recognition against a long file — only a device
> proves the truncation fix. Read the `[FitLog] 🎤` success-path diagnostic from the run log.

- [ ] **[T2]** Record a LONG voice note (several sentences, well past the length that previously truncated) → the FULL text transcribes, not just the last few words. (Genuine on-device Speech recognition = Tier 2.)
  signed off: _______ / _______
- [ ] **[T2]** Read the `[FitLog] 🎤 Transcription final` log line: report callbacks, isFinal, textLength. ONE isFinal + full length → fix COMPLETE. Multiple isFinal → flag it (multi-utterance accumulation follow-up needed). (Real recognition callbacks = Tier 2.)
  signed off: _______ / _______
- [ ] **[T2]** A short note still transcribes correctly (no regression). (Real recognition = Tier 2.)
  signed off: _______ / _______
- [ ] **[T2]** Audio still records and plays back (unchanged path — sanity check). (Real mic capture = Tier 2; playback alone is Tier 1, but this pairs with the record path.)
  signed off: _______ / _______

### CRUD-failure toast — UIWindow host (Build 3) — over-modal layering is device-only

> A UIWindow overlay's layering over a `.fullScreenCover` and its touch-passthrough are device behavior
> the simulator/gate can't prove. The 🐞 debug trigger was on THREE screens (`DebugCRUDTrigger`, the
> Build-2 trigger extended): the bare Today toolbar, the active-workout cover toolbar, AND the Settings
> sheet toolbar — so the over-modal cases were directly firable. All items below device-confirmed
> 2026-08-06; the whole `#if DEBUG` scaffold has since been REMOVED (cleanup build). The toast host, the
> `ErrorReporter`, and every production catch-and-report call site remain in place.

- [x] **[T1]** Start an active workout (fullScreenCover) → tap the 🐞 in the active-workout toolbar → the toast appears OVER the active-workout screen, not hidden behind it. (THE FIX'S PROOF.) (Window-level layering over a fullScreenCover = Tier 1 — the exact class the 2026-08-06 spike validated the simulator reproduces faithfully.)
  signed off: satishgunjal / 2026-08-06
- [x] **[T1]** Open Settings (a .sheet) → tap the 🐞 in the Settings toolbar → the toast appears OVER the sheet. (Window-over-sheet layering = Tier 1.)
  signed off: satishgunjal / 2026-08-06
- [x] **[T1]** Toast still: generic message, ~3s auto-dismiss, does NOT block touches under it (tap-through works), no layout shift. (Window touch-passthrough + timing + layout = Tier 1.)
  signed off: satishgunjal / 2026-08-06
- [x] **[T1]** Face ID: with lock ON, lock the app / background it → NO toast draws over the lock screen or the app-switcher privacy cover. (Toast self-gating off the lock/cover = window-level app logic = Tier 1; the app-switcher OS snapshot itself is the Tier-2 privacy-cover item in the Face ID section.)
  signed off: satishgunjal / 2026-08-06
- [x] **[T1]** Bare-tab toast (Today 🐞) still works as before (no regression). (Overlay render on a bare tab = Tier 1.)
  signed off: satishgunjal / 2026-08-06

### C1 — Face ID lock restructured onto an opaque UIWindow (2026-08-07) — reopens device-signed security work

> C1 moved the lock + privacy cover into an opaque, touch-capturing UIWindow above the still-mounted
> app (see docs/features/app-lock.md #5/#10 revised, docs/decisions.md 2026-08-07). This REOPENS the
> Build-2b Face ID device sign-off: the opaque app-switcher snapshot guarantee (now over modals too),
> real biometric edges, and the Issue-1 fix all need a real device. Tier-1 (simulator) confirmed the
> mechanism as far as sanctioned tools allow: the opaque window stays hidden when nothing should show
> (app renders normally), ContentView renders tabs unconditionally, and a background→foreground
> round-trip keeps the live logger + in-progress variation intact (the window hide reveals the live
> tree — the same teardown unlock uses). The Face ID legs below are Simulator-menu-only, hence Tier-2.

- [x] **[T2]** App-switcher snapshot over a MODAL (the C1 security payoff): with lock ON, open an active workout (or the Settings sheet), background → open the app-switcher → the opaque cover hides app content INCLUDING the modal (the case the old ContentView-ZStack cover could NOT). Prove the opaque UIWindow prevents the OS snapshot leak.
  signed off: operator-confirmed (physical device) / 2026-08-08
- [x] **[T2]** Real Face ID match/fail + passcode fallback + no-passcode-set refusal still behave per Build 2b (state machine unchanged; re-confirm through the window presentation).
  signed off: operator-confirmed (physical device) / 2026-08-08
- [x] **[T2]** Cold launch with lock ON → the lock WINDOW shows (opaque, full-screen) and a successful auth unlocks into the app.
  signed off: operator-confirmed (physical device) / 2026-08-08
- [x] **[T2]** Grace boundary: background >60s → return re-locks (lock window appears); background <60s → return does NOT lock (window stays hidden).
  signed off: operator-confirmed (physical device) / 2026-08-08
- [x] **[T2]** Issue-1 fix on device (the headline): start an active workout, select a NON-default variation (squat High bar), trigger a REAL lock (grace-expiry or Features→Face ID), unlock → land back in the ACTIVE LOGGER (not Today+Resume) with High bar INTACT (not reverted). Proves the window (vs. the old replacement gate) preserves the live tree through a real lock→unlock.
  signed off: operator-confirmed (physical device) / 2026-08-08
- [x] **[T2]** No app-content flash on cold-launch-locked: the opaque lock window covers before any app frame is visible (window installs on ContentView.onAppear — verify no one-frame flash of Today/logger before the cover).
  signed off: operator-confirmed (physical device) / 2026-08-08

### iCloud backup — Build A (write) (2026-08-07) — real sync is device-only

> "Back up to iCloud" writes the 4.0 container to iCloud Documents as the `.fitlogbackup` package (see
> docs/features/settings-export.md "iCloud backup", docs/decisions.md 2026-08-07). Tier-1 (sim) confirmed only
> the UI: the app launches (after the `cloudKitDatabase: .none` fix), and the row renders DISABLED with
> "Sign into iCloud to back up" (the sim has no iCloud account, so ubiquityIdentityToken is nil). Everything
> that proves the backup actually WORKS needs a signed-in real device.

- [x] **[T2]** Signed into iCloud on device → "Back up to iCloud" → the backup reaches iCloud (persists so
  Build B's restore can find `FitLogBackup.fitlogbackup` in the app's iCloud Documents container).
  signed off: operator-confirmed (physical device) / 2026-08-08 (via the combined round-trip below)
- [x] **[T2]** `.complete` × upload-while-locked (IC2, THE key check): back up, then immediately LOCK the
  device → the upload still COMPLETES while locked (the iCloud copy is not `.complete`, so it must upload; a
  stall means IC2 needs revisiting).
  signed off: operator-confirmed (physical device) / 2026-08-08
- [ ] **[T2]** Single-latest overwrite on device: a second "Back up to iCloud" REPLACES the previous one (one
  `FitLogBackup.fitlogbackup`, not two).
  signed off: _______ / _______
- [x] **[T2]** iCloud-unavailable path on device: sign OUT of iCloud → the row disables + shows "Sign into
  iCloud to back up" (and back in → re-enables, via NSUbiquityIdentityDidChange).
  signed off: operator-confirmed (physical device) / 2026-08-08
- [ ] **[T2]** Storage-full / write-failure surfacing if inducible (blocking alert for actionable, toast for
  transient).
  signed off: _______ / _______
- [ ] **[T2]** RELEASE build carries the iCloud entitlement (currently only the Debug config does — see
  decisions.md 2026-08-07 "Known infra gap"); confirm a Release/TestFlight build can back up to iCloud.
  signed off: _______ / _______

### iCloud backup — Build B (restore) + the COMBINED round-trip (2026-08-07) — the definitive iCloud proof

> "Restore from iCloud" locates the FitLogBackup.fitlogbackup package, download-gates it fully local (IC3),
> then feeds it to the existing restoreReplace (seatbelt fires). Tier-1 (sim) confirmed only the UI (row
> renders, disabled with "Sign into iCloud to restore" — no iCloud account on the sim; confirm wording
> matches local restore). The round-trip below is the definitive proof that BOTH iCloud Build A (write) and
> Build B (restore) work end-to-end — it also folds in the outstanding Build-A device checks.

- [x] **[T2]** Combined round-trip: on a device signed into iCloud, "Back up to iCloud" → change/add some
  data locally → "Restore from iCloud" → the data ROUND-TRIPS (restored state matches the backup; the local
  change is replaced). Proves A→B end-to-end (and that the backup reached iCloud).
  signed off: operator-confirmed (physical device) / 2026-08-08
- [x] **[T2]** Audio round-trip (IC3 + import + `.complete`): with the audio-backup toggle ON, back up a
  voice note, restore, and PLAY the restored note (proves the `.m4a` downloaded from iCloud + imported +
  protected — the download-gate working; a placeholder read would have silently dropped it).
  signed off: operator-confirmed (physical device) / 2026-08-08
- [x] **[T2]** Pre-restore seatbelt fired on an iCloud restore: the "Last pre-restore backup" timestamp
  updates after "Restore from iCloud" (source-agnostic seatbelt).
  signed off: operator-confirmed (physical device) / 2026-08-08
- [x] **[T2]** No-backup-found: on a fresh state with nothing in iCloud, "Restore from iCloud" → the
  informational "No iCloud Backup Found — back up first" message (NOT an error).
  signed off: operator-confirmed (physical device) / 2026-08-08
- [ ] **[T2]** Download-gate (if inducible): restore on a device where the backup isn't yet downloaded → the
  "Downloading backup…" path completes before restore runs.
  signed off: _______ / _______
- [x] **[T2]** `.complete` × upload-while-locked (IC2, folds in from Build A): back up then immediately LOCK
  the device → the upload still completes while locked (the iCloud copy is not `.complete`).
  signed off: operator-confirmed (physical device) / 2026-08-08
- [x] **[T2]** Unavailable path: sign OUT of iCloud → BOTH the "Back up to iCloud" and "Restore from iCloud"
  rows disable with their explanations; sign back in → both re-enable (NSUbiquityIdentityDidChange).
  signed off: operator-confirmed (physical device) / 2026-08-08

### Undo — restore from the most-recent pre-restore snapshot (d2f137f, 2026-08-08)

> The undo makes the "Last pre-restore backup" row tappable → restores the MOST-RECENT snapshot via the
> existing `restoreReplace` (its own seatbelt fires; strictly-older snapshots pruned, current recovery
> path kept). Snapshots are LOCAL, so this is largely Tier-1 (no iCloud/hardware needed) — driven via the
> inbuilt simulator in the build session. The operator also confirmed it on a physical device as part of
> settings testing. See docs/features/settings-export.md + docs/decisions.md 2026-08-08.

- [x] **[T1]** Tap "Last pre-restore backup" (snapshot present) → confirm → Continue → data is replaced by
  the snapshot; the timestamp UPDATES (a fresh seatbelt was written, so exactly one snapshot is kept — undo
  the undo possible); no-snapshot → the row is informational, NOT tappable. (Local-snapshot restore flow =
  Tier 1; interactive sim drive at d2f137f, also operator-confirmed on device.)
  signed off: Claude Code (Tier-1 sim, d2f137f) + operator-confirmed (physical device) / 2026-08-08

---

## Phase 4 (Schema expansions)

> Phase 4 shipped schema v9 (explicit load mode) and v10 (CustomExercise) plus the JSON-catalog move,
> stack/band load kinds, custom-exercise CRUD, stack/band logger entry, and the loadType/loadKind audit.
> Every prior Phase 4 migration had run ONLY against captured fixtures + the simulator — the device was
> at v8. These items prove the real **v8→v10** migration and the new features against the operator's
> actual training history on a physical iPhone. All confirmed 2026-08-10.

### Migration v8→v10 on the real device store — Tier-2 (real store + real personal data; the sim only ran fixtures)

- [x] **[T2]** A 4.0 JSON backup was exported BEFORE install (standing schema-change protocol — no schema build reaches the device until a backup exists).
  signed off: operator-confirmed (physical device) / 2026-08-10
- [x] **[T2]** The v8→v10 migration ran on first launch; the app opened without crash. (Real on-device migration of the live store — sim/gate only proved it against captured fixtures.)
  signed off: operator-confirmed (physical device) / 2026-08-10
- [x] **[T2]** Existing data intact after migration: all sessions present; set notation correct (BW × 8, +25 × 5); Progress + Analytics render; voice notes play; all 6 routines present; a new set logs correctly. (Integrity of real migrated personal data is device-only.)
  signed off: operator-confirmed (physical device) / 2026-08-10

### Custom exercises + stack/band against real migrated data — flow is Tier-1-cleared; the real-data strands are Tier-2

- [x] **[T2]** Custom exercise end-to-end: created via Settings → Exercises with 2 dimensions; appears in the logger picker AFTER the bundled six; a set logged; `loadMode` resolved from `loadKind`. (Create/pick/log FLOW = Tier 1, cleared in 3c/3d sim; loadMode RESOLUTION on a real logged set post-migration = Tier 2.)
  signed off: operator-confirmed (physical device) / 2026-08-10
- [x] **[T1]** Stack exercise: created, a set logged, renders `Stack N × R`, excluded from volume with the plain-language "N sets not counted (stack/band)" note, and NO e1RM tile. (Rendering/exclusion = Tier 1, simulator-proven in 3d/3e; also operator-confirmed on device this pass.)
  signed off: Claude Code (Tier-1 sim, 3d/3e) + operator-confirmed (physical device) / 2026-08-10
- [x] **[T2]** Dimension + loadKind FREEZE verified AGAINST REAL DATA: for an exercise that has real logged sets, the edit screen shows the frozen fields with the usage reason; the name is still editable. (Freeze UI = Tier 1; the reference count coming from real logged history = Tier 2.)
  signed off: operator-confirmed (physical device) / 2026-08-10
- [x] **[T2]** Delete-vs-archive against real data: a referenced exercise offered ARCHIVE (not delete); the archived exercise left the logger picker while its already-logged history still rendered its name. (Archive-vs-delete decision keys off real reference count; the retained-history render is real logged data = Tier 2.)
  signed off: operator-confirmed (physical device) / 2026-08-10

### Backup round-trip across the schema bump — Tier-2 (real restore + load-mode resolution)

- [x] **[T2]** A PRE-v9 4.0 backup restored with load modes correctly RESOLVED (not defaulted) — proving restore-resolves survives the v9/v10 additive fields on a real device. (Real restore + per-set load-mode resolution is device-only.)
  signed off: operator-confirmed (physical device) / 2026-08-10

## Phase 5.2 (Agent layer — Coach)

> Coach runs real turns on device (the Phase 5.1 shipped surface was device-signed; see
> `docs/archive/features/agent-layer-2026-10-05.md`). These items cover Coach-specific behaviour the gate/simulator cannot
> prove. **The gate and the simulator CANNOT prove the input-field fix** — tool-injected typing goes
> through the hardware keyboard and clears the field correctly, so the reported symptom only appears with
> the on-screen keyboard on a real device.

### Build 8a — input field resigned on send (2026-08-23) — the fix is UNVERIFIED until this is ticked

- [x] **[T2]** On a physical device, open Coach, type a question with the ON-SCREEN keyboard, tap send → the
      field is EMPTY and the keyboard is dismissed (this is the reported symptom; the simulator clears
      correctly and cannot reproduce it, so this device check is the only verification of the fix). **PASSED** — field cleared + keyboard dismissed on device.
  signed off: 2026-09-18 / physical iPhone 16 Pro Max (iOS 26.6)
- [x] **[T2]** A cap-blocked send still RESTORES the question to the field (set an already-exceeded monthly
      cap in Settings, send) → the typed question reappears in the field and the field is focused for edit-
      and-retry. **PASSED** — typed question restored + field focused for edit-and-retry.
  signed off: 2026-09-18 / physical iPhone 16 Pro Max (iOS 26.6)
- [x] **[T2]** If the field still keeps its text after send on device: the fix did not work and the Build 7c
      investigation REOPENS (the keyboard-editing-session mechanism was inferred, not measured). **N/A — the fix HELD** on device; the field cleared on send, so this reopen branch did NOT trigger.
  signed off: 2026-09-18 / physical iPhone 16 Pro Max (iOS 26.6)

---

## Phase 5.3 (Command layer + write tools)

> Slice 3 shipped the agent WRITE tools + confirm cards — Family 1 (set writes: log / RIR / edit /
> delete), Family 2 (session lifecycle: start / finish / finish-with-note / discard), Family 3 (notes +
> bodyweight) — plus the destructive discard, the empty-finish rule, and the variation-sync logger fixes.
> The `/gate` proves build + unit + UI-smoke, and the inbuilt simulator clears every confirm-card
> FLOW/rendering (Tier-1). What a DEVICE adds is that a confirmed write actually PERSISTS on real hardware
> and the destructive/irreversible paths behave against real data. Many items below are **ticked BY
> REFERENCE** to the on-device testing already logged in `docs/decisions.md` this slice (hand-tested on a
> physical **iPhone 16 Pro Max, iOS 26.6, dark**); items with no such record are the operator's remaining
> hands-on device work. **No haptic item:** the confirm cards trigger NO haptics (verified: no
> `sensoryFeedback`/`UIImpactFeedback`/`UINotificationFeedback` in the Coach/agent path), so there is no
> real-hardware haptic dimension to sign off. Confirm-card COPY/rendering and the empty-finish two-card
> offer are sim-provable (Tier-1, already captured) and are deliberately NOT relisted here as Tier-2.

### Family 1 — set writes (log / RIR / edit / delete)

- [x] **[T2]** Agent `log_set` on device: a set logged via the Coach PERSISTS in the store and — after the resume-seed fix — appears in the logger on the correct exercise. — a confirmed write reaching the real on-disk store + the resume selection is device-observed behaviour the gate can't prove.
  signed off: 2026-09-14 / physical device (by reference: decisions.md 2026-09-14 "Bug fix: logger opened on the wrong exercise after an agent write" — set was in the store on-device; selector fix RE-TESTED PASS on device)
- [x] **[T2]** Agent `change_set_rir` on device: targets an active-session set by its block id and the RIR changes via the confirm card. — targeting a live-session set id + the write landing is device-verified (this was the Bug-C failure at first, then fixed and re-verified).
  signed off: 2026-09-15 / physical device (by reference: decisions.md 2026-09-15 "PROBE-C removed; Bug C + Bug D closed and verified on-device" — TOOL-ENTRY change_set_rir → confirm card → RIR changed)
- [x] **[T2]** Agent `edit_set` on device, incl. the bodyweight-added same-family kg edit (Dip +25 → +100): the edit writes and is accepted (not a false cross-mode reject). — the loadKg-only edit deriving the mode on a real logged set + the set-id targeting are device-verified.
  signed off: 2026-09-14 (edit accepted, Bug B, RE-TESTED PASS on device) + 2026-09-15 (set-id targeting, Bug C) / physical device (by reference: decisions.md 2026-09-14 "agent wrongly rejected editing a bodyweight-added set's added weight" + 2026-09-15 Bug C)
- [x] **[T2]** Agent `delete_set` on device: a targeted active-session set is deleted via the confirm card and stays gone after an app restart. — the Bug-C set-id fix unblocks all Family-1 targeting, but a `delete_set` write was NOT independently exercised on-device in the record; confirm the delete lands + persists. **PASSED** — deleted the exact confirmed set ("set 3"); the Coach correctly ASKED to disambiguate "last set" before the destructive delete rather than guessing (expected safety behaviour).
  signed off: 2026-09-18 / physical iPhone 16 Pro Max (iOS 26.6)

### Family 2 — session lifecycle (start / finish / finish-with-note / discard)

- [x] **[T2]** Agent `start_session` on device: starts a workout via the confirm card. — a session-create write on real hardware.
  signed off: 2026-09-13 / physical iPhone 16 Pro Max (by reference: decisions.md 2026-09-13 "On-device test of Families 1-3 write tools" — start PASS)
- [x] **[T2]** Agent `finish_session` on device (incl. cancel-then-finish): finishes the active session via the confirm card. — a session-finish write + the resolved-no-write branch on real hardware.
  signed off: 2026-09-13 / physical iPhone 16 Pro Max (by reference: decisions.md 2026-09-13 Families 1-3 on-device — finish + cancel-then-finish PASS)
- [x] **[T2]** Agent `finish_session` WITH a session note (shape b) on device: finishing with a note writes the note TEXT (audio/duration nil) and it persists + reads back. — shipped 2026-09-16 AFTER the on-device Families test; only Tier-1 captured, never exercised on a device. **PASSED** — note saved and visible in History.
  signed off: 2026-09-18 / physical iPhone 16 Pro Max (iOS 26.6)
- [x] **[T2]** Agent `discard_session` on device (DESTRUCTIVE): the confirm card conveys irreversibility and confirming HARD-DELETES the active session (its sets + the session are gone, not recoverable). — an irreversible real-data delete on hardware; shipped 2026-09-16, never exercised on a device. The highest-stakes write — do a device pass on a throwaway session. **PASSED** — verified on a throwaway session; fully deleted.
  signed off: 2026-09-18 / physical iPhone 16 Pro Max (iOS 26.6)

### Family 3 — notes + bodyweight

- [x] **[T2]** Agent `write_exercise_note` on device: the note is VISIBLE in the logger under the correct variation (Bug D), and an audio-aware CLEAR wipes the text while KEEPING the voice recording. — the note variationKey targeting + the audio-survives-clear behaviour are device-verified.
  signed off: 2026-09-13 (write + audio-aware clear) + 2026-09-15 (visible under correct vk, Bug D) / physical iPhone 16 Pro Max (by reference: decisions.md 2026-09-13 Families 1-3 + 2026-09-15 Bug D)
- [x] **[T2]** Agent `log_bodyweight` on device: a weigh-in logs via the confirm card. — a bodyweight write on real hardware.
  signed off: 2026-09-13 / physical iPhone 16 Pro Max (by reference: decisions.md 2026-09-13 Families 1-3 on-device — log_bodyweight PASS)

### Agent-write → logger UI sync (variation-sync, Issues 2+3)

- [x] **[T2]** After an agent `log_set`, resuming the logger seeds the SELECTED VARIATION from the set's variationKey AND the per-variation SUBTITLE renders (not blank) on a real device. — the exercise-selector strand is device-proven (Bug A above), but the variation-attributes/subtitle strand (Issues 2+3) was verified only by SIMULATOR plant-and-catch (2026-09-17), never on a device. **PASSED** — BOTH the variation selector AND the logged-set subtitle reflected the agent-logged pull-up variation on resume (the subtitle/attributes strand is now device-confirmed).
  signed off: 2026-09-18 / physical iPhone 16 Pro Max (iOS 26.6)

### Carried from Phase 5.2 — Build 8a (HARD Phase 5.3 CLOSE blocker)

> The three unticked **[T2]** checks under Phase 5.2 → "Build 8a — input field resigned on send" (on-screen-
> keyboard clear-on-send; cap-blocked restore; the reopen-if-failed branch) are recorded as a HARD Phase 5.3
> CLOSE blocker (decisions.md — "Build 8a Tier-2 device sign-off (3 checks, docs/device-signoff.md) — HARD
> Phase 5.3 CLOSE blocker"). They are NOT re-authored here — they remain under the Phase 5.2 section above and
> MUST be ticked before 5.3 closes. Still device-only, still unverified.

---

## Phase 5.3b (Routines + custom-exercise agent writes — Family 4)

> Family 4 shipped 14 confirmable agent WRITE tools for routines + custom exercises over the existing
> command layer — B1 routine-level (create/rename/delete/reorder), B2 routine entries (add/remove/reorder-
> entries + the RoutineEntryKeyBuilder attributes→variationKey pipeline), B3 custom-exercise create + free
> edits (create/rename/set-defaults + CustomExerciseCreateValidator), B4 frozen custom-exercise writes
> (set-dimensions/set-loadKind/delete/archive/unarchive, freeze-first on live referenceCount). The `/gate`
> proves build + unit + UI-smoke, and the inbuilt simulator + plant-and-catch clear every confirm-card
> FLOW/rendering AND the freeze-first LOGIC against in-memory data (permutation guards, freeze rejections,
> validation, the token gate, resolve-fresh) — all Tier-1. What a DEVICE adds is that a confirmed write
> actually PERSISTS on real hardware and the freeze-first / destructive paths behave against REAL logged
> data. **No haptic item:** the confirm path triggers NO haptics (same as 5.3 — no
> `sensoryFeedback`/`UIImpactFeedback`/`UINotificationFeedback` in the Coach/agent write path), so there is
> no real-hardware haptic dimension to sign off. Confirm-card COPY/rendering and the reject flows (frozen
> refusals, permutation/validation rejects) are sim-provable (Tier-1, plant-and-catch-verified) and are
> deliberately NOT relisted here as Tier-2.

### Routines (B1/B2)

- [x] **[T2]** A routine CREATED via Coach on device (`create_routine`, confirmed) PERSISTS — it appears in
      Settings → Routines after the app is backgrounded/reopened. — a confirmed write reaching the real
      on-disk store (surviving a background/reopen) is device-only proof the gate can't give.
  signed off: 2026-09-19 / physical device (iPhone 16 Pro Max, iOS 26.x, dark — all checks passed, no issues)
- [x] **[T2]** A routine ENTRY added via Coach on device (`add_entry`, confirmed) persists with the correct
      exercise + variation and renders via `VariationFormatting.entryLabel` in the routine. — the
      RoutineEntryKeyBuilder-built variationKey matching a real stored entry, rendered on hardware.
  signed off: 2026-09-19 / physical device (iPhone 16 Pro Max, iOS 26.x, dark — all checks passed, no issues)
- [x] **[T2]** A routine DELETED via Coach on device (`delete_routine`, confirmed — the destructive card) is
      actually gone from the store, and its entries with it. — the destructive delete + explicit entry
      cleanup against the real store.
  signed off: 2026-09-19 / physical device (iPhone 16 Pro Max, iOS 26.x, dark — all checks passed, no issues)

### Custom exercises — free edits (B3)

- [x] **[T2]** A custom exercise CREATED via Coach on device (`create_custom_exercise`, confirmed) PERSISTS
      and appears in Settings → Exercises + the logger picker, with the correct loadKind + derived loadType +
      dimensions. — the full create payload landing correctly on hardware.
  signed off: 2026-09-19 / physical device (iPhone 16 Pro Max, iOS 26.x, dark — all checks passed, no issues)

### Custom exercises — frozen writes (B4) — the freeze-first proof against REAL logged data

- [x] **[T2]** FREEZE-FIRST on a REFERENCED exercise: pick a custom exercise that has REAL logged sets on
      device; ask Coach to change its variations (`set_custom_exercise_dimensions`) → REFUSED with the "used
      in N sets" reason, NO change. — the live referenceCount read against genuinely accumulated data is what
      the sim cannot reproduce; this is the core freeze-first guarantee protecting real history.
  signed off: 2026-09-19 / physical device (iPhone 16 Pro Max, iOS 26.x, dark — all checks passed, no issues)
- [x] **[T2]** DELETE-vs-ARCHIVE on a REFERENCED exercise: ask Coach to delete that same referenced exercise
      (`delete_custom_exercise`) → REFUSED, names archive as the alternative, NO delete; then archive it →
      SUCCEEDS (hidden from the picker, history intact). — the refuse-and-offer path + archive-not-gated
      behaviour against real references on hardware.
  signed off: 2026-09-19 / physical device (iPhone 16 Pro Max, iOS 26.x, dark — all checks passed, no issues)
- [x] **[T2]** DELETE at ZERO refs on device: create a throwaway custom exercise with NO logged sets, ask
      Coach to delete it (confirmed) → actually removed from the store. — the real destructive delete
      reaching the store at 0 refs.
  signed off: 2026-09-19 / physical device (iPhone 16 Pro Max, iOS 26.x, dark — all checks passed, no issues)
- [x] **[T2]** `set_custom_exercise_loadKind` on a 0-ref exercise on device: change its load type via Coach →
      both loadKind AND the derived loadType update (verify the logger's load entry reflects the new kind). —
      the paired loadType write landing correctly on real hardware.
  signed off: 2026-09-19 / physical device (iPhone 16 Pro Max, iOS 26.x, dark — all checks passed, no issues)

### Confirm-card tap round-trip (all families)

- [x] **[T2]** The in-chat [Confirm]/[Cancel] buttons work by REAL TOUCH on device: a tapped [Confirm]
      completes the write and the card shows its confirmed state; a tapped [Cancel] dismisses with no write.
      — Tier-1 covers rendering; the tap→write round-trip on hardware is the device bit.
  signed off: 2026-09-19 / physical device (iPhone 16 Pro Max, iOS 26.x, dark — all checks passed, no issues)

> All 9 checks were verified on a physical **iPhone 16 Pro Max, iOS 26.x, dark** on **2026-09-19** — every
> check passed, no issues. **Sub-phase 5.3b device sign-off is COMPLETE**; with this section fully ticked,
> 5.3b satisfies the LOCKED phase-close rule (a phase is not DONE until its `docs/device-signoff.md` section
> is fully ticked) and is DONE.

## Phase 5.3c (Coach multi-step continuation + faithful copy + orchestration)

> 5.3c makes Coach self-drive a multi-step request (start → log each set → finish) without a user nudge:
> after a confirmed write that leaves no pending card, one model turn runs through `perform` and proposes
> the next step or stops. The copy story added a CODE-built per-set ledger (grips/warmup/RIR faithful by
> construction), and the orchestration fix closed two device-only failure modes at exercise/shared-reps
> BOUNDARIES. The `/gate` proves build + unit + UI-smoke, and plant-and-catch clears the settle render-gap
> (Mode 1) as pure code; but the BOUNDARY behaviour is MODEL behaviour on the real prompt, and the
> consent invariant + the assistant-only continuation render are exactly what a device confirms. **No
> haptic item:** the Coach/agent write path triggers no haptics (same as 5.3/5.3b), so there is no
> real-hardware haptic dimension to sign off.

### Multi-step copy — self-driving end to end (the Tier-1 continuation-render item, deferred to Tier-2)

- [x] **[T2]** Copying a workout, Coach self-drives END TO END with NO user nudges — every confirmed set
      produces the next card on its own until it proposes FINISH. — the multi-turn continuation chain firing
      on real hardware against a real store is device-only proof the gate can't give.
  signed off: 2026-09-24 / physical device (iPhone 16 Pro Max, iOS 26.6, dark — all checks passed, no issues)
- [x] **[T2]** Mode 1 (silent stall) FIXED on device: no confirm ever left the user staring at nothing — a
      proposal-bearing, textless continuation still rendered its next card. — the settle render-gap fix
      behaving on hardware end-to-end.
  signed off: 2026-09-24 / physical device (iPhone 16 Pro Max, iOS 26.6, dark — all checks passed, no issues)
- [x] **[T2]** Mode 2 (boundary re-derive) FIXED on device: the copy crossed exercise BOUNDARIES
      (dip→deadlift; pull-up→overhead press) and passed SHARED-REPS sets without stopping to ask the user —
      it used the handed-over exact target, not the ambient session view. — the copy-signal authority +
      `coach-scope-11` base-prompt deferral proven against the real model, which no unit test can prove.
  signed off: 2026-09-24 / physical device (iPhone 16 Pro Max, iOS 26.6, dark — all checks passed, no issues)
- [x] **[T2]** Copy FAITHFUL on device: the logged session carried the correct grips, warmup/working
      set-types, and per-set RIR — matching the source. — the code-built ledger landing faithfully on real
      hardware across a multi-grip source.
  signed off: 2026-09-24 / physical device (iPhone 16 Pro Max, iOS 26.6, dark — all checks passed, no issues)
- [x] **[T2]** The continuation renders as a clean ASSISTANT-ONLY bubble (no fabricated user turn) — the
      Tier-1 continuation-render item explicitly deferred to Tier-2 is satisfied.
  signed off: 2026-09-24 / physical device (iPhone 16 Pro Max, iOS 26.6, dark — all checks passed, no issues)
- [x] **[T2]** Consent invariant VERIFIED INTACT: every logged set went through a real [Confirm] tap; no set
      was written un-prompted. — matches the code proof (the write token's private init has one construction
      site inside `confirmLogSet`, reachable only from `confirmWrite` on a tap; the continuation's `log_set`
      only records a proposal; `run()` throws `confirmationRequired` without a token), confirmed on hardware.
  signed off: 2026-09-24 / physical device (iPhone 16 Pro Max, iOS 26.6, dark — all checks passed, no issues)

> All 6 checks were verified on a physical **iPhone 16 Pro Max, iOS 26.6, dark** on **2026-09-24** — every
> check passed, no issues. **Sub-phase 5.3c device sign-off is COMPLETE**; with this section fully ticked,
> 5.3c satisfies the LOCKED phase-close rule and is DONE. Three device follow-ups were noted during the
> re-run — none an orchestration defect, none blocking this close: (1) relative-date resolution ('yesterday'
> picked the wrong day — no today-anchor is injected anywhere); (2) write-card summaries omit the variation
> subtitle / setKind / RIR (general to all write cards); (3) a confirmed card collapses to a bare 'Logged'
> line (display legibility). Tracked in `docs/roadmap.md` and `docs/decisions.md` (2026-09-24).
