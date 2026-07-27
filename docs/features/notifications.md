# Notifications

Local notifications (no push): the **rest-done** alert and the **stale-session** alert.
Read this before touching `NotificationService`, the rest-timer scheduling seams, the
AppDelegate `willPresent` handler, or the workout-start permission request.
**Stage 1 shipped 2026-07-27** (v2 Phase 2).

## What it does

- **Rest-done (NEW):** when a working set starts a rest period, FitLog schedules a local
  notification to fire at `WorkoutSession.restEndsAt`. If the app is **backgrounded** when
  it fires, the user gets a banner **with sound** ("Rest complete" / "Time for your next
  set."). If the app is **foregrounded**, there is **no banner** — the in-app rest card
  already carries it.
- **Stale-session (EXISTING, unchanged):** a 2h non-repeating reminder that the workout is
  still in progress; scheduled on session start and each log, cancelled on finish/discard.
- **Permission** is requested at **workout start**, not at cold launch.

## Key files

- `Utilities/NotificationService.swift` — the local-notification service: `requestPermission`,
  the stale-alert schedule/cancel, and the NEW rest-done `scheduleRestDoneAlert(at:)` /
  `cancelRestDoneAlert()` + the pure `restDoneInterval(endsAt:now:)` seam. `restDoneID` is
  internal (the AppDelegate reads it).
- `FitLogApp.swift` — the `AppDelegate` `willPresent` handler (foreground suppression of
  rest-done); cold-launch permission call REMOVED.
- `Views/ActiveWorkoutView.swift` — the rest-timer seams: `startRest` (schedule),
  `adjustRest` (reschedule), `endRest` (cancel), and `logSet` (cancel-first).
- `Views/TodayView.swift` — session start (permission + stale schedule), finish/discard
  (cancel both alerts).
- `Views/FinishWorkoutSheet.swift` — save/discard (cancel both alerts).
- `FitLogTests/NotificationSchedulingTests.swift` — the pure `restDoneInterval` tests.

## How it works

- **Data:** no new fields. Rest-done fires at the already-persisted
  `WorkoutSession.restEndsAt` (schema v3); stale keys off a fixed 2h interval matching
  `WorkoutRepository.staleActiveSessionThreshold`.
- **Scheduling:** `scheduleRestDoneAlert(at:)` removes any pending rest-done, computes
  `restDoneInterval(endsAt:now:)` (positive seconds, or nil if already past → no-op), and
  adds ONE non-repeating `UNTimeIntervalNotificationTrigger` with id `com.fitlog.rest_done`,
  default sound. The stale alert uses the DISTINCT id `com.fitlog.stale_workout`.
- **Foreground suppression** is in `AppDelegate.willPresent` (which fires only when
  foregrounded): rest-done id → `completionHandler([])` (no banner); everything else →
  `[.banner, .sound]`. So rest-done reaches the user only when the app is backgrounded.
- **Delivery is device-only** and cannot be unit-tested; only the interval decision is.

## LOCKED decisions

1. **LOCKED — rest-done foreground behavior = Option A (per-notification suppression).**
   Rest-done fires ONLY when the app is backgrounded; when foregrounded, the in-app rest
   card carries it (no banner). Suppression is scoped to the rest-done id ONLY — the
   stale-session alert's foreground behavior is unchanged. WHY: a banner over the live rest
   card is redundant noise; the card is already the in-app signal.
2. **LOCKED — five rest-done schedule/cancel rules:** (1) schedule on `startRest`;
   (2) reschedule on `adjustRest(±)` (cancel + schedule for the new `restEndsAt`);
   (3) cancel on `endRest`; (4) cancel when the next set is logged before rest ends
   (`logSet` cancels FIRST; a new *working* set then reschedules via `startRest`);
   (5) cancel on finish/discard (TodayView + FinishWorkoutSheet).
3. **LOCKED — default sound.** Rest-done uses `.sound = .default` (drives the haptic).
4. **LOCKED — permission at WORKOUT START, no primer (Option B).** `requestPermission()`
   is called from `TodayView.startSession` (alongside the stale schedule), NOT at cold
   launch. iOS shows the system prompt only once; repeat calls are safe no-ops. WHY: asking
   in context (when notifications first become useful) beats a cold-launch prompt; a custom
   primer was judged unnecessary for these two utility alerts.
5. **LOCKED — distinct ids.** `com.fitlog.rest_done` vs `com.fitlog.stale_workout` — the
   two alerts are scheduled, cancelled, and suppressed independently.
6. **LOCKED — local only, no schema.** `UNUserNotificationCenter` only; no push, no
   entitlement or Info.plist keys; no `@Model`/field/table; no migration.

## Edge cases & nuances

- **Cancel-first in `logSet`** runs before the edit/new-set branch, so a warmup or an edit
  (neither starts rest) leaves NO stale pending rest-done; only a new *working* set
  reschedules (via `startRest`, which is working-only).
- **Past end time** (`restEndsAt` already elapsed, e.g. adjust rest downward past now):
  `restDoneInterval` returns nil → no notification scheduled (never a zero/negative trigger).
- **Deleting the resting set** calls `endRest` (via the existing logic) → cancels rest-done.
- `restEndsAt` persists across Close/Resume; a scheduled rest-done is a pending OS request
  independent of the view lifecycle (survives backgrounding — that's the point).

## Stage 2 — planned

- **Tap handler (`didReceive`).** Tapping a notification routes into the active workout.
  Not built in Stage 1.
- **Foreground rest-end cue.** Fills the gap that foreground Option A leaves: while the app
  is open the rest-done BANNER is suppressed, so a user who **glances away gets no signal**
  — the "present but not looking" case. This cue is FOREGROUND / in-app only and is
  **independent of the OS notification** (which stays backgrounded-only per Option A).
  - **Haptic:** fire a haptic when the IN-APP rest timer reaches zero
    (`UINotificationFeedbackGenerator` or Core Haptics) so the user *feels* rest is up
    without looking.
  - **Visual:** the rest card gives a brief visual cue at zero (e.g. a pulse/flash) as a
    glanceable confirmation.
  - Ships **alongside the Stage 2 tap handler** (`didReceive` → active workout).

## Open items

- **Stage 2 (planned) — tap handler (`didReceive`) + foreground rest-end cue.** Tapping a
  notification routes into the active workout; and a foreground-only haptic + rest-card
  visual pulse fires when the in-app rest timer hits zero (the "present but not looking"
  gap left by Option A). See "Stage 2 — planned" above. Not built in Stage 1.
- Notification categories / actions (e.g. "Log next set" from the banner) — not designed.
- Permission is still fire-and-forget (completion ignored, no stored auth state); a
  denied-permission in-app hint could be a later polish.

## Changelog

- 2026-07-27 — **Stage 2 planned (recorded, not built):** a **foreground rest-end cue** —
  a haptic + a rest-card visual pulse when the in-app rest timer reaches zero (foreground/
  in-app only, independent of the backgrounded-only OS notification), filling the
  "present but not looking" gap left by foreground Option A. Ships alongside the Stage 2
  `didReceive` tap handler. See "Stage 2 — planned".
- 2026-07-27 — **Stage 1 shipped** (v2 Phase 2): rest-done local alert fired at
  `restEndsAt` with the five schedule/cancel seams; foreground suppression (Option A) of
  rest-done in `AppDelegate.willPresent`; permission moved from cold launch to workout
  start (Option B, no primer); pure `restDoneInterval` seam + 3 tests (baseline 168 → 171).
  Stale-session alert unchanged. Local-only, no schema. Tap handler deferred to Stage 2.
