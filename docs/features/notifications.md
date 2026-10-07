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
  still in progress; scheduled on session start and on each set logged or edited, cancelled on
  finish/discard — whether the user does it on a screen or through Coach.
- **Permission** is requested at **workout start** (from Today or Coach), not at cold launch.

## Key files

- `Utilities/NotificationService.swift` — the local-notification service: `requestPermission`,
  the stale-alert schedule/cancel, and the rest-done `scheduleRestDoneAlert(at:)` /
  `cancelRestDoneAlert()` + the pure `restDoneInterval(endsAt:now:)` seam. `restDoneID` and
  `staleWorkoutID` are internal (the AppDelegate reads them).
- `Utilities/AppRouter.swift` — the tap→SwiftUI bridge (`@Observable`; `openActiveWorkoutToken`).
- `Utilities/RestCue.swift` — the pure `shouldFire` decision for the foreground cue.
- `FitLogApp.swift` — the `AppDelegate` `willPresent` (foreground suppression of rest-done)
  and `didReceive` (tap routing) handlers; cold-launch permission call REMOVED.
- `Views/ActiveWorkoutView.swift` — the rest-timer seams: `startRest` (schedule),
  `adjustRest` (reschedule), `endRest` (cancel), and `logSet` (cancel-first).
- `Agent/WriteCommandExecutor.swift` — the workout side effects, for every caller (Today, the
  finish sheet, the logger, Coach): `startSession` (permission + stale schedule), `finishSession`
  (both overloads) and `deleteSession` (cancel both alerts when the workout was active),
  `logSet` / `updateSet` (stale reschedule in an active workout). Each runs after a successful save.
- `Utilities/NotificationService.swift` also holds `WorkoutNotifying` — the four calls the executor
  makes — and `LiveWorkoutNotifier`, its production implementation; a test injects a recorder.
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
- **Workout side effects (one place).** `WriteCommandExecutor` makes the stale-alert and permission
  calls itself, AFTER the write returns — a write that throws, including a failed save, makes none.
  Start → `requestPermission()`, then `scheduleStaleWorkoutAlert()`. Finish (either overload) or
  delete → `cancelStaleWorkoutAlert()` + `cancelRestDoneAlert()`, but ONLY when the session was
  `active` before the write: deleting a finished workout (History) or a ghost row (the launch
  cleanup, `.system`) leaves the current workout's alerts alone. `logSet` / `updateSet` in an active
  session → `scheduleStaleWorkoutAlert()` (replacing the pending one). The rest-done schedule/cancel
  calls are NOT here — they stay in the logger's rest-timer seams.
- **Inert in test runs (DEBUG simulator builds only).** `LiveWorkoutNotifier` does nothing — no
  permission request, no schedule, no cancel — when the process is a UI-test launch (any `-uitest…`
  argument) or a unit-test host (the XCTest runtime is loaded), and logs one line saying so. WHY: a
  Coach start card confirmed in a UI test raised the real permission prompt, and the copy-paused
  screenshot captured only the prompt while the test passed. Tests that check which calls a write makes
  inject a recording notifier, so they are unaffected; a Release or device build has no guard. As a
  backstop, every Coach screenshot (`CoachScreenshotTests.shot`) fails its test if a system alert is
  showing. The rest-timer calls in the logger go to `NotificationService` directly and are not covered.
- **Delivery is device-only** and cannot be unit-tested; only the interval decision and which calls
  each write makes (`WorkoutNotificationSideEffectsTests`) are.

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
   (5) cancel on finish/discard (`WriteCommandExecutor.finishSession` / `deleteSession` — every
   caller: Today, the finish sheet and Coach). (Amended 2026-10-06, operator-approved; original in
   docs/decisions.md.)
3. **LOCKED — default sound.** Rest-done uses `.sound = .default` (drives the haptic).
4. **LOCKED — permission at WORKOUT START, no primer (Option B).** `requestPermission()`
   is called from `WriteCommandExecutor.startSession` (alongside the stale schedule) — every
   workout start, from Today or Coach — NOT at cold launch. (Amended 2026-10-06, operator-approved;
   original in docs/decisions.md.) iOS shows the system prompt only once; repeat calls are safe no-ops. WHY: asking
   in context (when notifications first become useful) beats a cold-launch prompt; a custom
   primer was judged unnecessary for these two utility alerts.
5. **LOCKED — distinct ids.** `com.fitlog.rest_done` vs `com.fitlog.stale_workout` — the
   two alerts are scheduled, cancelled, and suppressed independently.
6. **LOCKED — local only, no schema.** `UNUserNotificationCenter` only; no push, no
   entitlement or Info.plist keys; no `@Model`/field/table; no migration.
7. **LOCKED — tap routing (Stage 2).** BOTH ids route a tap to the active workout via the
   EXISTING cover state (`AppRouter` token → `TodayView` opens `showActiveWorkout` iff a
   session is active); no session → stay on Today. Do NOT add a competing navigation path.
8. **LOCKED — foreground cue fires exactly ONCE per rest period (Stage 2).** Keyed to
   `restEndsAt` via `RestCue.shouldFire` + `restCueFiredFor`; detected on the `remaining`
   zero-crossing, re-armed on start/adjust/end. It is FOREGROUND/in-app only and MUTUALLY
   EXCLUSIVE with the backgrounded-only OS rest-done alert — never a repeating buzz.

## Edge cases & nuances

- **Cancel-first in `logSet`** runs before the edit/new-set branch, so a warmup or an edit
  (neither starts rest) leaves NO stale pending rest-done; only a new *working* set
  reschedules (via `startRest`, which is working-only).
- **Past end time** (`restEndsAt` already elapsed, e.g. adjust rest downward past now):
  `restDoneInterval` returns nil → no notification scheduled (never a zero/negative trigger).
- **Deleting the resting set** calls `endRest` (via the existing logic) → cancels rest-done.
- `restEndsAt` persists across Close/Resume; a scheduled rest-done is a pending OS request
  independent of the view lifecycle (survives backgrounding — that's the point).

## Stage 2 — shipped (2026-07-27)

### Tap handler (`didReceive`) — route taps to the active workout

`AppDelegate.userNotificationCenter(_:didReceive:withCompletionHandler:)` handles taps for
BOTH ids (`restDoneID`, `staleWorkoutID`). It bridges to SwiftUI via `AppRouter.shared`
(a `@MainActor @Observable` singleton): the tap bumps `openActiveWorkoutToken`; `TodayView`
reconciles it and sets `showActiveWorkout = true` **only if `activeSessions.first != nil`**.
If the session was already finished/discarded, it stays on Today — no jarring nav, no black
screen. This REUSES the existing cover state (`$showActiveWorkout` + the `activeSessions`
@Query) — no competing navigation path — and composes with the discard-fix safety reset.

**Route delivery = compare-and-consume (LOCKED, 2026-08-03), not edge-only.** `AppRouter` also
tracks `lastConsumedOpenToken`; `TodayView` calls `router.consumeOpenRoute(hasActiveSession:)`
on BOTH `.onChange(of: openActiveWorkoutToken)` AND `.onAppear`. A token STRICTLY greater than
the last consumed is a new route → open iff a session is active, and the marker advances
(regardless of session presence, so a handled tap isn't re-evaluated). WHY: the old edge-only
`.onChange` dropped a tap that arrived while `TodayView` was **unmounted** — `.onChange` does
not replay on re-mount, so the view read the already-bumped token as its initial value and lost
the route. The marker lives on the **singleton**, not `TodayView`'s `@State`, deliberately — a
view `@State` resets on exactly the unmount this fixes (and Build 2b's Face ID gate unmounts the
tab tree while locked). The pure decision is `AppRouter.decideOpenRoute(...)` (unit-tested,
`nonisolated`); see decisions.md 2026-08-03.

### Foreground rest-end cue — haptic + card pulse at zero

Fills the gap that foreground Option A leaves (the rest-done banner is suppressed while the
app is open, so a user who **glances away gets no signal**). FOREGROUND / in-app only, and
independent of the backgrounded-only OS notification.

- **Haptic:** `UINotificationFeedbackGenerator().notificationOccurred(.success)` fires ONCE
  when the in-app rest countdown crosses zero.
- **Visual:** the rest card gives one brief scale pulse (`restPulse` → `.scaleEffect`),
  then settles. Subtle, one-shot, not a loop.
- **Fire-exactly-once guard:** the pure `RestCue.shouldFire(remaining:restEndsAt:firedFor:)`
  returns true only when `remaining == 0`, there is a rest period, and we haven't fired for
  THIS `restEndsAt`. `ActiveWorkoutView` detects the crossing via `.onChange(of: remaining)`
  inside the rest-card `TimelineView`, then records `restCueFiredFor = restEndsAt`. The flag
  is reset in `startRest` / `adjustRest` / `endRest`, so an adjusted rest re-arms and fires
  once at the NEW zero. A card that re-appears already at 0 (e.g. resume from background)
  does not re-fire — no `1 → 0` change, and the OS banner already covered the background case.

## Open items

- **Stage 2 — DONE (2026-07-27):** the tap handler (`didReceive` → active workout, fallback
  Today) and the foreground rest-end cue (haptic + card pulse, once per zero-crossing). See
  "Stage 2 — shipped" above.
- Notification categories / actions (e.g. "Log next set" from the banner) — not designed.
- Permission is still fire-and-forget (completion ignored, no stored auth state); a
  denied-permission in-app hint could be a later polish.

## Changelog

- 2026-08-03 — **Route delivery is now compare-and-consume** (Phase 3 Security gate, Build 2a):
  fixed a latent route-loss bug — a notification tap that bumped `openActiveWorkoutToken` while
  `TodayView` was unmounted was dropped (edge-only `.onChange` doesn't replay on re-mount). Added
  `AppRouter.lastConsumedOpenToken` + `consumeOpenRoute(hasActiveSession:)` (pure
  `nonisolated decideOpenRoute`); `TodayView` reconciles on `.onChange` AND `.onAppear`. Marker on
  the singleton (survives unmount), token-bump side unchanged. +5 `AppRouterTests`. No schema. Stands
  alone but surfaced during the Phase 3 Face ID seam investigation (that gate unmounts the tab tree).
  Tap-through-lock is a Build 2b device-signoff item.
- 2026-07-27 — **Stage 2 shipped** (v2 Phase 2): the `didReceive` tap handler routes BOTH
  ids to the active workout (via `AppRouter` → the existing cover state; fallback Today when
  no active session), and the **foreground rest-end cue** — a single `.success` haptic + one
  brief rest-card pulse at the countdown zero-crossing (pure `RestCue.shouldFire` guard, once
  per `restEndsAt`, re-armed on start/adjust/end; foreground-only, mutually exclusive with the
  backgrounded OS alert). New `AppRouter.swift` + `RestCue.swift`; +5 `RestCueTests` (baseline
  171 → 176). No schema. Delivers the previously-planned Stage 2 cue note. Delivery/taps/haptics
  are device-only (gate can't prove them).
- 2026-07-27 — **Stage 1 shipped** (v2 Phase 2): rest-done local alert fired at
  `restEndsAt` with the five schedule/cancel seams; foreground suppression (Option A) of
  rest-done in `AppDelegate.willPresent`; permission moved from cold launch to workout
  start (Option B, no primer); pure `restDoneInterval` seam + 3 tests (baseline 168 → 171).
  Stale-session alert unchanged. Local-only, no schema. Tap handler deferred to Stage 2.
