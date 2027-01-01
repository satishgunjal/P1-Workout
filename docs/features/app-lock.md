# App lock

An opt-in Face ID lock, with the device passcode as fallback, that covers the whole app on cold launch and on
return from the background after a 60-second grace window — plus the privacy cover that hides the app in the app
switcher.

## Scope

**Owns:** the lock's state machine (`AppLock`: locked, grace, unlock, enable and disable); the lock and privacy
cover window (`LockWindowManager`); the lock screen and the privacy cover; the root `scenePhase` observer; the
enable/disable rules behind the Settings toggle; and how a notification tapped while locked is handled.

**Does not own** (each is a pointer, never restated here):
- Where the App Lock switch sits in Settings (the main screen's Health and Privacy group) →
  `docs/features/settings-export.md` (the switch's rules are AK1, AK8, AK9 here).
- The failure messages and their window (`ToastWindowManager`), which draws nothing under the lock and the cover and
  keeps what was raised meanwhile for the return → `docs/features/settings-export.md` "Error surfacing".
- Notification tap routing and compare-and-consume → `docs/features/notifications.md` (NO7, NO9).
- File protection on voice notes and the store, and the threat model → `docs/security.md`.
- The per-screen `scenePhase` handlers in `ActiveWorkoutView` and `FinishWorkoutSheet` (audio teardown) →
  `docs/features/voice-notes.md`.

## Locked decisions

No autonomous process may change these; escalate to the human. Numbered AK1, AK2…; a number is never reused. Each
rule's text is quoted from the original doc (`docs/archive/features/app-lock-2026-10-12.md`); an amended rule shows
its new wording with the original quoted beneath it.

- **AK1** — **Toggle = `@AppStorage(UserDefaultsKeys.lockEnabled)`, default `false`.** Matches the `displayUnit`/`appearance` pattern. Off by default so existing behavior + UI tests are unaffected. WHY: opt-in security feature; no surprise gating.
  *formerly #1 · decisions.md: 2026-08-03 — v2 Phase 3 Security gate, Build 2b: opt-in Face ID app-lock (replacement gate)*
- **AK2** — **Mechanism = LocalAuthentication, policy `.deviceOwnerAuthentication`.** Face ID (or Touch ID) with automatic device-passcode fallback. NO `.deviceOwnerAuthenticationWithBiometrics` (that has no passcode fallback and can lock the user out).
  *formerly #2 · decisions.md: 2026-08-03 — v2 Phase 3 Security gate, Build 2b: opt-in Face ID app-lock (replacement gate)*
- **AK3** — **Locks on: cold launch (always) + return-from-background past the grace window.**
  *formerly #3 · decisions.md: 2026-08-03 — v2 Phase 3 Security gate, Build 2b: opt-in Face ID app-lock (replacement gate)*
- **AK4** — **Grace = 60s, in-memory ONLY.** Recorded on `.background`, evaluated on `.active`. NEVER persisted — a cold launch always locks (grace can't survive an app-kill). WHY: convenience for quick app-switches without weakening the kill/cold-launch guarantee.
  *formerly #4 · decisions.md: 2026-08-03 — v2 Phase 3 Security gate, Build 2b: opt-in Face ID app-lock (replacement gate)*
- **AK5** — **Lock is an opaque UIWindow ABOVE the app — NOT a ContentView replacement (REVISED 2026-08-07, C1 — supersedes the original replacement gate).** `ContentView` renders the TabView UNCONDITIONALLY; the lock + the privacy cover live in an opaque, touch-CAPTURING `UIWindow` (`LockWindowManager`, level above `.alert`) driven by the SAME `AppLock` state. **WHY revised:** the original replacement gate rendered `LockScreenView` INSTEAD of the TabView, which UNMOUNTED the tab tree — destroying the active-workout `fullScreenCover` and the logger's transient selection. That was the confirmed root cause of both Issue-1 bugs (unlock landed on Today+Resume; the in-progress variation reverted to default). A window sits ABOVE the still-mounted tree, so unlock just removes it — nothing unmounts, nothing remounts, no `onAppear` re-fire → the live logger (with e.g. squat High bar) is intact on unlock. The original justification for replacement ("a SwiftUI ZStack overlay at `ContentView` can't cover a presented `.sheet`/`.fullScreenCover`") is RESOLVED by using a WINDOW — a window sits above presented modals too. **Do NOT reintroduce ANY `isLocked`-conditional rendering in the app view tree — it would restore the unmount and the bug.** (The state machine — `isLocked`, grace, unlock, toggle — is UNCHANGED; only how its state is PRESENTED changed: window show/hide instead of a SwiftUI branch.)
  *formerly #5 (revised 2026-08-07, C1) · decisions.md: 2026-08-07 — C1: Face ID lock restructured onto an opaque UIWindow (fixes Issue-1; subsumes privacy-cover migration)*
- **AK6** — **Lock screen auto-prompts on appear; failed/cancelled auth STAYS on the Lock screen** (never falls through into the app). Unlock re-prompts.
  *formerly #6 · decisions.md: 2026-08-03 — v2 Phase 3 Security gate, Build 2b: opt-in Face ID app-lock (replacement gate)*
- **AK7** — **Passcode fallback ON** (via `.deviceOwnerAuthentication`) — the user can never lock themselves out.
  *formerly #7 · decisions.md: 2026-08-03 — v2 Phase 3 Security gate, Build 2b: opt-in Face ID app-lock (replacement gate)*
- **AK8** — **Enabling requires (a) an enrolled passcode/biometry AND (b) one successful auth.** If `canEvaluate()` is false (no passcode at all), do NOT enable — show the "Passcode Required" warning and leave the toggle off. (There is no biometrics-without-passcode mode on iOS.)
  *formerly #8 · decisions.md: 2026-08-03 — v2 Phase 3 Security gate, Build 2b: opt-in Face ID app-lock (replacement gate)*
- **AK9** — **Disabling requires a successful auth** — so someone holding a briefly-unlocked phone can't silently switch the lock off.
  *formerly #9 · decisions.md: 2026-08-03 — v2 Phase 3 Security gate, Build 2b: opt-in Face ID app-lock (replacement gate)*
- **AK10** — **Privacy cover is DISTINCT from the lock.** Shown the instant the app is non-active (`.inactive`/`.background`), removed on `.active`. It fires EVEN during the grace window (when the return won't re-lock, the app-switcher preview must still be covered). Opaque (not merely blurred) so nothing shows through. **Hosting moved 2026-08-07 (C1):** the cover no longer lives in a `ContentView` ZStack — it shares the SAME opaque `UIWindow` as the lock (one window, two visual states; precedence: foreground-locked → lock UI, else non-active → cover, else the window hides). This is what lets the cover sit above a presented `.sheet`/`.fullScreenCover` in the app-switcher snapshot (the ZStack cover could not — see Open items, now closed).
  *formerly #10 (hosting moved 2026-08-07, C1) · decisions.md: 2026-08-03 — v2 Phase 3 Security gate, Build 2b: opt-in Face ID app-lock (replacement gate); 2026-08-07 — C1: Face ID lock restructured onto an opaque UIWindow (fixes Issue-1; subsumes privacy-cover migration)*
- **AK11** — **The root `scenePhase` observer is at the root seam.** It drives the grace timestamp + privacy cover. The per-screen scenePhase handlers in `ActiveWorkoutView` and `FinishWorkoutSheet` (audio teardown) are UNTOUCHED and independent. *(Amended 2026-10-12, operator-approved; original kept below.)*
  Original, verbatim: “**The root `scenePhase` observer is net-new at the root seam.** It drives the grace timestamp + privacy cover. The per-screen scenePhase handlers in `ActiveWorkoutView` and `FinishWorkoutSheet` (audio teardown) are UNTOUCHED and independent.”
  *formerly #11 · decisions.md: 2026-08-03 — v2 Phase 3 Security gate, Build 2b: opt-in Face ID app-lock (replacement gate)*
- **AK12** — **Notification route survives the lock (composes with Build 2a).** A rest-done/stale tap that bumps `AppRouter.openActiveWorkoutToken` while locked is not dropped: the tab tree stays mounted while locked (AK5), so `TodayView` applies the token when it sees it (compare-and-consume — see `docs/features/notifications.md` NO9), with no re-mount. The outcome is unchanged: the user lands on the active workout. *(Amended 2026-10-12, operator-approved; original kept below.)*
  Original, verbatim: “**Notification route survives the lock (composes with Build 2a).** A rest-done/stale tap that bumps `AppRouter.openActiveWorkoutToken` while locked is HELD: on unlock the tab tree re-mounts and `TodayView` reconciles the pending token (compare-and-consume — see `docs/features/notifications.md`). The route is applied after unlock, not dropped.”
  *formerly #12 · decisions.md: 2026-08-03 — v2 Phase 3 Security gate, Build 2b: opt-in Face ID app-lock (replacement gate); 2026-08-03 — v2 Phase 3 Security gate, Build 2a: notification route survives an absent consumer (compare-and-consume)*

## Current behaviour

### What the user sees
Off by default. The **App Lock** switch on the Settings main screen (Health and Privacy; its footnote line "App Lock
requires Face ID or your passcode to open Priority One Workout.") turns it on or off; either change asks for Face ID
or the passcode first (AK8, AK9), and with no device passcode a "Passcode Required" alert explains why it can't be
turned on. When on, a cold launch, or a return after at least 60 seconds away, shows the lock screen ("Unlock with
Face ID or your passcode." and an Unlock button), which prompts at once (AK6). Whenever the app leaves the
foreground — even for a moment, even within the grace window — the app switcher shows an opaque cover, not the app
(AK10). Turning the
lock on doesn't lock the current session; it applies at the next cold launch or return past the grace window.

### State
`AppLock.shared` (`@MainActor @Observable`, in memory): `isLocked`, `showPrivacyCover`, `backgroundedAt` (the grace
clock) and `isAuthenticating`. At launch `isLocked` = the persisted `lockEnabled` flag, so an enabled lock is up
before the first frame. The root observer in `ContentView` calls `handleScenePhase`:
- `.active` → clear the cover; if enabled and `backgroundedAt` is at least 60 seconds old
  (`shouldLockOnForeground`), lock; then clear `backgroundedAt`.
- `.background` → show the cover and start the grace clock (once).
- `.inactive` → show the cover, without starting the grace clock — a brief peek that never backgrounds must not lock.
- While authenticating, the cover is not shown: the Face ID sheet itself makes the app `.inactive`.
Files: `Utilities/AppLock.swift`, `ContentView.swift`.

### Unlock and the toggle
`LockScreenView` calls `AppLock.unlock()` on appear and on Unlock: `LABiometricAuth.authenticate` with
`.deviceOwnerAuthentication` and the reason "Unlock Priority One Workout". Success clears `isLocked`;
`LockWindowManager` hides the window and the still-mounted app is exactly where it was. The Settings toggle never
writes `lockEnabled` directly: its setter calls `AppLock.setEnabled(_:)`, which returns `.noChange`, `.refusedNoPasscode` (when
`canEvaluate()` is false), `.authFailed`, `.enabled` or `.disabled`, and writes the flag only on success (reasons
"Enable App Lock" / "Disable App Lock"). The `@AppStorage` toggle reflects the committed flag, so a refusal snaps it
back.
Files: `Views/LockScreenView.swift`, `Utilities/AppLock.swift`, `Views/SettingsView.swift` (the App Lock switch).

### The window
`LockWindowManager` installs one opaque, touch-capturing `UIWindow` at level `.alert + 1` — above the failure
messages' window — on `ContentView`'s first appearance, and `refresh()`es it on every change of `scenePhase`, `isLocked` and
`showPrivacyCover`. What it shows comes from the pure `content(isLocked:showPrivacyCover:)`: the lock screen, the
privacy cover (`PrivacyCoverView`) or nothing (hidden). No failure message shows while `isLocked ||
showPrivacyCover` (`FailureMessageBoard.visible`, drawn by `ErrorToastHost`); one raised meanwhile, or showing before,
is kept and shows when the user is back in the unlocked, active app.
Files: `Utilities/LockWindow.swift`, `Views/PrivacyCoverView.swift`, `Views/FailureMessageBoard.swift`,
`Views/ErrorToastHost.swift`.

### A notification tapped while locked
The tab tree stays mounted under the lock window (AK5), so nothing is lost: Today applies the routed token when it
sees it — on the token change, or on its next appearance (NO9) — opening the active workout's cover, beneath the lock
if it is still up; after unlock the user is in the active workout. With no active workout, Today stays put.
Files: `Utilities/AppRouter.swift`, `Views/TodayView.swift`.

### Tests and screenshots
The lock is off by default, so UI tests launch into the TabView. `AppLock` reads and writes the flag through its
`defaults` (`.standard` in the app; a unit test passes its own suite). In DEBUG simulator builds, `-uitestNoLock` forces
it off for any test that needs a guaranteed unlocked launch; on a device the lock always applies. The App Lock switch
is on the Settings main screen, in the Health and Privacy group; `screenshots/settings/settings-01-overview-dark.png`
and `settings-02-overview-light.png` show the top of that screen. The Face ID usage text is the
`INFOPLIST_KEY_NSFaceIDUsageDescription` build setting in `project.pbxproj`, set in both build configurations.

## Rules for changing it

Each invariant and its guard. "NO GUARD" means nothing fails if it breaks.

- **Cold launch locks when enabled; the grace window and its boundary; `.inactive` shows the cover without starting
  the grace clock; a disabled lock never locks** (AK3, AK4, AK10). → `AppLockTests` (`testColdLaunch_*`,
  `testGrace_*`, `testScenePhase_*`).
- **Enable needs a passcode and an auth; disable needs an auth; no change never prompts** (AK8, AK9). →
  `AppLockTests` (`testEnable_*`, `testDisable_*`, `testSetEnabled_noChange_returnsNoChangeWithoutPrompting`).
- **A failed unlock stays locked** (AK6). → `AppLockTests.testUnlock_failure_staysLocked`, `testUnlock_success_entersApp`.
- **The window's precedence: lock over cover; cover when not locked; hidden otherwise** (AK5, AK10). →
  `LockWindowTests`.
- **No `isLocked`-conditional rendering in the app's view tree** (AK5). → NO GUARD (a comment in `ContentView`
  says so).
- **The policy is `.deviceOwnerAuthentication`** (AK2, AK7). → NO GUARD (the real `LAContext` is device-only).
- **Real Face ID, the passcode fallback, the app-switcher snapshot over a presented sheet, and a tap through the
  lock.** → NO GUARD; device-only (Phase 3 sign-off, 2026-08-08).
- **Tests never read or write the real App Lock flag** ((ga)). Unit tests run inside the app, so `.standard` holds the
  app's own flag — on a phone, the user's, and a test removing it there switches their Face ID lock off. A test builds
  `AppLock(auth:defaults:)` with its own suite (`makeTestDefaults()`, `FitLogTests/TestIsolation.swift`) and never sets
  or removes `lockEnabled` in `.standard`. → `AppLockTests` arms the tripwire (`armRealStateTripwire()`), which fails a
  test that changes a real FitLog key.

## Known issues

- The authentication reason strings ("Unlock Priority One Workout", "Enable App Lock", "Disable App Lock") are
  English-only. →
  roadmap: (cn), closed 2026-12-31, see `docs/archive/roadmap-closed.md`

## History

The original doc, verbatim and not authoritative: `docs/archive/features/app-lock-2026-10-12.md` — including the
"Replacement → window" rationale and the changelog. The why behind every decision above is in `docs/decisions.md`.
No changelog and no build-by-build narrative here.

### Mapping table — old labels to new homes

| Old label or position | New home |
| --- | --- |
| LOCKED #1–#4 | AK1–AK4 |
| LOCKED #5 (revised 2026-08-07, C1) | AK5 |
| LOCKED #6–#9 | AK6–AK9 |
| LOCKED #10 (hosting moved 2026-08-07, C1) | AK10 |
| LOCKED #11 | AK11 |
| LOCKED #12 | AK12 |
| "C1" (the 2026-08-07 restructure) | AK5, AK10; decisions.md 2026-08-07 |
| "What it does", "Key files", "How it works" | Current behaviour |
| "Replacement → window (rationale)" | AK5's WHY; the full comparison → the archive and decisions.md 2026-08-07 |
| "Edge cases & nuances" | Current behaviour "State", "What the user sees", "Tests and screenshots" |
| #12's mechanism wording ("on unlock the tab tree re-mounts and `TodayView` reconciles the pending token") | amended in AK12 (2026-10-12, operator-approved; original quoted there) |
| #11's "net-new" | amended in AK11 (2026-10-12, operator-approved; original quoted there) |
| "Open items" — privacy cover vs. presented modals (RESOLVED) | retired — fulfilled (C1 put the cover in the window; device-verified 2026-08-08) |
| "Open items" — English-only reason strings | Known issues, (cn), closed 2026-12-31, see `docs/archive/roadmap-closed.md` |
| "Screenshots (simulator, dark)" | Current behaviour "Tests and screenshots" |
| "Changelog" | History (the archive) |
