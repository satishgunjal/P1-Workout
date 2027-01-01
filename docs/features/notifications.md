# Notifications

FitLog's two local notifications — the rest-done alert and the stale-workout alert — when they are scheduled and
cancelled, how a tap routes into the active workout, and the in-app cue when rest ends with the app open.

## Scope

**Owns:** the rest-done alert (schedule, reschedule, cancel, foreground suppression); the stale-workout alert; the
notification permission request; tap routing (`AppRouter`, compare-and-consume); the foreground rest-end cue
(haptic and card pulse); the workout-write side effects that touch notifications (`WorkoutNotifying`); and
notifications being inert in test runs.

**Does not own** (each is a pointer, never restated here):
- The rest timer itself — `restEndsAt`, the rest card, −15s / +15s / Skip — → `docs/features/logger.md` (LG12);
  this doc owns only the notification calls its seams make.
- The active-workout cover and Today's safety reset → `docs/features/logger.md` (LG18, LG19).
- How a route survives the Face ID lock → `docs/features/app-lock.md` (AK12); the routing mechanism it relies on is
  NO9 here.
- Which writes exist and who calls them (`WriteCommandExecutor`) → `docs/features/agent-layer.md` "Write tools and
  the command layer"; the notification calls they make are owned here.
- Today's stale-workout card and the stale check (`WorkoutRepository.isSessionStale`, `staleActiveSessionThreshold`)
  → `docs/data-model.md` "Repository (WorkoutRepository)"; this doc owns only the alert that shares the threshold.

## Locked decisions

No autonomous process may change these; escalate to the human. Numbered NO1, NO2…; a number is never reused. Each
rule's text is quoted from the original doc (`docs/archive/features/notifications-2026-10-12.md`); an amended rule
shows its new wording with the original quoted beneath it.

- **NO1** — **LOCKED — rest-done foreground behavior = Option A (per-notification suppression).** Rest-done fires ONLY when the app is backgrounded; when foregrounded, the in-app rest card carries it (no banner). Suppression is scoped to the rest-done id ONLY — the stale-session alert's foreground behavior is unchanged. WHY: a banner over the live rest card is redundant noise; the card is already the in-app signal.
  *formerly LOCKED #1 · decisions.md: 2026-07-27 — v2 Phase 2 Notifications Stage 1: rest-done alert + foreground suppression + permission move*
- **NO2** — **LOCKED — five rest-done schedule/cancel rules:** (1) schedule on `startRest`; (2) reschedule on `adjustRest(±)` (cancel + schedule for the new `restEndsAt`); (3) cancel on `endRest`; (4) cancel when the next set is logged before rest ends (`logSet` cancels FIRST; a new *working* set then reschedules via `startRest`); (5) cancel on finish/discard (`WriteCommandExecutor.finishSession` / `deleteSession` — every caller: Today, the finish sheet and Coach). (Amended 2026-10-06, operator-approved; original in docs/decisions.md.)
  *formerly LOCKED #2 · decisions.md: 2026-07-27 — v2 Phase 2 Notifications Stage 1: rest-done alert + foreground suppression + permission move; 2026-10-06 — Every notification side effect of a workout write runs in one shared place, so the screens and Coach behave identically ((aw))*
- **NO3** — **LOCKED — default sound.** Rest-done uses `.sound = .default` (drives the haptic).
  *formerly LOCKED #3 · decisions.md: 2026-07-27 — v2 Phase 2 Notifications Stage 1: rest-done alert + foreground suppression + permission move*
- **NO4** — **LOCKED — permission at WORKOUT START, no primer (Option B).** `requestPermission()` is called from `WriteCommandExecutor.startSession` (alongside the stale schedule) — every workout start, from Today or Coach — NOT at cold launch. (Amended 2026-10-06, operator-approved; original in docs/decisions.md.) iOS shows the system prompt only once; repeat calls are safe no-ops. WHY: asking in context (when notifications first become useful) beats a cold-launch prompt; a custom primer was judged unnecessary for these two utility alerts.
  *formerly LOCKED #4 · decisions.md: 2026-07-27 — v2 Phase 2 Notifications Stage 1: rest-done alert + foreground suppression + permission move; 2026-10-06 — Every notification side effect of a workout write runs in one shared place, so the screens and Coach behave identically ((aw))*
- **NO5** — **LOCKED — distinct ids.** `com.fitlog.rest_done` vs `com.fitlog.stale_workout` — the two alerts are scheduled, cancelled, and suppressed independently.
  *formerly LOCKED #5 · decisions.md: 2026-07-27 — v2 Phase 2 Notifications Stage 1: rest-done alert + foreground suppression + permission move*
- **NO6** — **LOCKED — local only, no schema.** `UNUserNotificationCenter` only; no push, no entitlement or Info.plist keys; no `@Model`/field/table; no migration.
  *formerly LOCKED #6 · decisions.md: 2026-07-27 — v2 Phase 2 Notifications Stage 1: rest-done alert + foreground suppression + permission move*
- **NO7** — **LOCKED — tap routing (Stage 2).** BOTH ids route a tap to the active workout via the EXISTING cover state (`AppRouter` token → `TodayView` opens `showActiveWorkout` iff a session is active); no session → stay on Today. Do NOT add a competing navigation path.
  *formerly LOCKED #7 · decisions.md: 2026-07-27 — v2 Phase 2 Notifications Stage 2: tap handler + foreground rest-end cue*
- **NO8** — **LOCKED — foreground cue fires exactly ONCE per rest period (Stage 2).** Keyed to `restEndsAt` via `RestCue.shouldFire` + `restCueFiredFor`; detected on the `remaining` zero-crossing, re-armed on start/adjust/end. It is FOREGROUND/in-app only and MUTUALLY EXCLUSIVE with the backgrounded-only OS rest-done alert — never a repeating buzz.
  *formerly LOCKED #8 · decisions.md: 2026-07-27 — v2 Phase 2 Notifications Stage 2: tap handler + foreground rest-end cue*
- **NO9** — **Route delivery = compare-and-consume (LOCKED, 2026-08-03), not edge-only.** `AppRouter` also tracks `lastConsumedOpenToken`; `TodayView` calls `router.consumeOpenRoute(hasActiveSession:)` on BOTH `.onChange(of: openActiveWorkoutToken)` AND `.onAppear`. A token STRICTLY greater than the last consumed is a new route → open iff a session is active, and the marker advances (regardless of session presence, so a handled tap isn't re-evaluated). WHY: the old edge-only `.onChange` dropped a tap that arrived while `TodayView` was **unmounted** — `.onChange` does not replay on re-mount, so the view read the already-bumped token as its initial value and lost the route. The marker lives on the **singleton**, not `TodayView`'s `@State`, deliberately — a view `@State` resets on exactly the unmount this fixes (the Face ID lock screen now lives in its own window and no longer unmounts the tab tree — `docs/features/app-lock.md` AK5 — so `TodayView` applies the token when it next sees it). The pure decision is `AppRouter.decideOpenRoute(...)` (unit-tested, `nonisolated`); see decisions.md 2026-08-03. *(Amended 2026-10-12, operator-approved; original kept below.)*
  Original, verbatim: “**Route delivery = compare-and-consume (LOCKED, 2026-08-03), not edge-only.** `AppRouter` also tracks `lastConsumedOpenToken`; `TodayView` calls `router.consumeOpenRoute(hasActiveSession:)` on BOTH `.onChange(of: openActiveWorkoutToken)` AND `.onAppear`. A token STRICTLY greater than the last consumed is a new route → open iff a session is active, and the marker advances (regardless of session presence, so a handled tap isn't re-evaluated). WHY: the old edge-only `.onChange` dropped a tap that arrived while `TodayView` was **unmounted** — `.onChange` does not replay on re-mount, so the view read the already-bumped token as its initial value and lost the route. The marker lives on the **singleton**, not `TodayView`'s `@State`, deliberately — a view `@State` resets on exactly the unmount this fixes (and Build 2b's Face ID gate unmounts the tab tree while locked). The pure decision is `AppRouter.decideOpenRoute(...)` (unit-tested, `nonisolated`); see decisions.md 2026-08-03.”
  *formerly "Route delivery = compare-and-consume (LOCKED, 2026-08-03)" · decisions.md: 2026-08-03 — v2 Phase 3 Security gate, Build 2a: notification route survives an absent consumer (compare-and-consume)*

## Current behaviour

### The two alerts
- **Rest-done:** "Rest complete" / "Time for your next set.", default sound, one non-repeating time-interval
  trigger at the session's `restEndsAt`, id `com.fitlog.rest_done`. Scheduling first removes any pending rest-done,
  then computes `restDoneInterval(endsAt:now:)` — positive seconds, or nil when the end is now or past, in which
  case nothing is scheduled (never a zero or negative trigger).
- **Stale workout:** "Workout Still in Progress" / "You haven't logged a set in 2 hours. Finish or save your workout
  when you're ready.", default sound, non-repeating, after `WorkoutRepository.staleActiveSessionThreshold` (2
  hours), id `com.fitlog.stale_workout`. Scheduling replaces any pending one.
- **Permission:** `requestAuthorization([.alert, .sound, .badge])`, fire-and-forget — the result is ignored and
  nothing is stored.
Files: `Utilities/NotificationService.swift`.

### When each is scheduled and cancelled
- **Rest-done (NO2), from the logger's rest seams:** `startRest` (working sets only) schedules; `adjustRest`
  reschedules; `endRest` cancels — and deleting the set being rested on calls `endRest`, only after the delete has
  saved, so a failed delete leaves the alert pending. In `logSet`, a new set that SAVED cancels first, then a working
  set reschedules through `startRest`, so a saved warm-up leaves no stale rest-done; a Log Set whose save failed
  cancels nothing, and a running rest keeps its alert. An edit (Update) still cancels before its write.
- **Workout-write side effects, in `WriteCommandExecutor`, after a successful save:** start → request permission,
  then schedule the stale alert (NO4); a set logged or edited in an active session → reschedule the stale alert;
  finish (either overload) or delete → cancel both alerts, but only when the session was active before the write —
  deleting a finished workout from History, or the launch ghost cleanup, leaves the current workout's alerts alone.
  The executor makes these calls through `WorkoutNotifying`; production uses `LiveWorkoutNotifier`; tests inject a
  recorder.
- A scheduled rest-done is a pending OS request: it survives Close, Resume and backgrounding.
Files: `Views/ActiveWorkoutView.swift`, `Agent/WriteCommandExecutor.swift`, `Utilities/NotificationService.swift`.

### Foreground suppression
`AppDelegate.userNotificationCenter(_:willPresent:)` — called only while the app is foregrounded — returns no
presentation for the rest-done id (NO1) and `[.banner, .sound]` for everything else.
Files: `FitLogApp.swift` (`AppDelegate`).

### Tap routing
`AppDelegate.userNotificationCenter(_:didReceive:)` calls `AppRouter.shared.requestOpenActiveWorkout()` for either
id, which bumps `openActiveWorkoutToken`. Today reconciles it with `consumeOpenRoute(hasActiveSession:)` on token
change and on appear (NO9): a new token opens the logger's cover if a workout is active, otherwise Today stays put.
The decision itself is the pure `AppRouter.decideOpenRoute`.
Files: `FitLogApp.swift`, `Utilities/AppRouter.swift`, `Views/TodayView.swift`.

### The foreground rest-end cue
When the rest countdown on screen reaches zero, the logger fires one `.success` haptic and one brief scale pulse of
the rest card (NO8). `RestCue.shouldFire(remaining:restEndsAt:firedFor:)` is true only at zero, with a rest period,
not yet fired for this `restEndsAt`; the logger then records `restCueFiredFor`. Start, adjust and end reset it, so an
adjusted rest fires once at the new zero. A card that reappears already at zero does not fire.
Files: `Views/ActiveWorkoutView.swift`, `Utilities/RestCue.swift`.

### Inert in test runs
In DEBUG simulator builds, `LiveWorkoutNotifier` does nothing — no permission request, schedule or cancel — when
the process is a UI-test launch (any `-uitest…` argument) or a unit-test host (the XCTest runtime is loaded), and
logs one line saying so. WHY: a Coach start card confirmed in a UI test raised the real permission prompt, and the
screenshot captured only the prompt while the test passed. Release and device builds have no guard. The logger's
rest-done calls go to `NotificationService` directly and are not covered. As a backstop, every Coach screenshot
fails if a system alert is showing.
Files: `Utilities/NotificationService.swift`.

## Rules for changing it

Each invariant and its guard. "NO GUARD" means nothing fails if it breaks.

- **The rest-done interval is positive, or nil when past** (never a zero or negative trigger). →
  `NotificationSchedulingTests`.
- **Each workout write makes exactly its notification calls, after the save, and none when the write throws**
  (NO2 rule 5, NO4). → `WorkoutNotificationSideEffectsTests` (start, finish, discard, delete of a finished
  workout, set log and edit, for both the screens and Coach).
- **The cue fires once per rest period and re-arms on adjust** (NO8). → `RestCueTests`.
- **A route is applied once, survives an unmount, and opens only with an active workout** (NO7, NO9). →
  `AppRouterTests`.
- **The rest seams in the logger** (NO2 rules 1–4), and that a failed Log Set or a failed delete cancels nothing. →
  NO GUARD for the notification calls (view code); the rest CARD after a failed Log Set and a failed delete → UI
  `TrustFixesLoggerRestUITests` (`docs/features/logger.md`).
- **Foreground suppression scoped to the rest-done id** (NO1, NO5). → NO GUARD (device-verified, Phase 2 sign-off).
- **Delivery, sound, haptics and tap routing on a real phone.** → NO GUARD; device-only (Phase 2 sign-off, completed
  2026-10-12).
- **Notifications inert in test runs.** → NO UNIT GUARD; the backstop is the system-alert check in
  `CoachScreenshotTests.shot`.

## Known issues

- Only `CoachScreenshotTests` checks for a system alert in its screenshots; the other screenshot suites don't. →
  roadmap: (bl), closed 2026-12-31, see `docs/archive/roadmap-closed.md`
- Permission is fire-and-forget: the result is ignored and there is no in-app hint when it is denied. →
  roadmap: (cl)
- Notification categories and actions (for example "Log next set" from the banner) are not designed. → roadmap:
  (cm)

## History

The original doc, verbatim and not authoritative: `docs/archive/features/notifications-2026-10-12.md` — including
its "Stage 2 — shipped" narrative and changelog. The why behind every decision above is in `docs/decisions.md`. No
changelog and no build-by-build narrative here.

### Mapping table — old labels to new homes

| Old label or position | New home |
| --- | --- |
| LOCKED #1 (Option A) | NO1 |
| LOCKED #2 (five schedule/cancel rules) | NO2 |
| LOCKED #3 (default sound) | NO3 |
| LOCKED #4 (permission at workout start, Option B) | NO4 |
| LOCKED #5 (distinct ids) | NO5 |
| LOCKED #6 (local only, no schema) | NO6 |
| LOCKED #7 (tap routing, Stage 2) | NO7 |
| LOCKED #8 (cue once per rest period, Stage 2) | NO8 |
| "Route delivery = compare-and-consume (LOCKED, 2026-08-03)" | NO9 |
| "What it does", "Key files", "How it works" | Current behaviour |
| "Edge cases & nuances" | Current behaviour "When each is scheduled and cancelled", "The two alerts" |
| "Stage 2 — shipped" (tap handler; foreground cue) | Current behaviour "Tap routing", "The foreground rest-end cue" |
| "Open items" — Stage 2 done | retired — fulfilled (Stage 2 shipped 2026-07-27) |
| "Open items" — notification categories; fire-and-forget permission | Known issues, (cm) and (cl) |
| "Changelog" | History (the archive) |
