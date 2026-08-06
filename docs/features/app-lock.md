# App lock (Face ID)

Opt-in biometric lock that gates the entire app behind Face ID / passcode. Read before
touching `AppLock`, `LockScreenView`, `PrivacyCoverView`, the root seam in `ContentView`,
the Settings "App Lock" toggle, or any LocalAuthentication use. Shipped Phase 3 (Build 2b).

## What it does

- **Off by default.** A single toggle in Settings → **Security → App Lock** turns it on/off.
- **When on, the whole app is gated.** On cold launch (always) and on return from background
  after a grace window, FitLog shows a **Lock screen** instead of its content; the user unlocks
  with **Face ID**, falling back automatically to the **device passcode**.
- **Grace window (60s).** Returning within 60s of leaving does NOT re-lock (quick glance at
  another app, answering a message). Longer than 60s, or a fresh cold launch, re-locks.
- **Privacy cover.** The instant the app becomes non-active, an opaque cover hides the content
  so the **app-switcher snapshot leaks nothing** — this fires even during the grace window.
- **Never locks you out.** Passcode is always an accepted fallback; if the device has NO
  passcode set, the lock cannot be enabled (a warning explains why).

## Key files

- `Utilities/AppLock.swift` — `@MainActor @Observable` controller (`AppLock.shared`): `isLocked`,
  `showPrivacyCover`, the grace timestamp, `handleScenePhase`, `unlock()`, and the auth-gated
  `setEnabled(_:)`. Plus the `BiometricAuthenticating` protocol + `LABiometricAuth` (real
  `LAContext`, policy `.deviceOwnerAuthentication`) and the pure `shouldLockOnForeground`.
- `Views/LockScreenView.swift` — the replacement Lock screen; auto-prompts on appear, Unlock re-prompts.
- `Views/PrivacyCoverView.swift` — the opaque app-switcher cover.
- `ContentView.swift` — the ROOT seam: the replacement gate (`if lock.isLocked` → Lock screen
  else the TabView), the privacy-cover overlay, and the ONLY root-level `scenePhase` observer.
- `Views/SettingsView.swift` — the Security section toggle (routes through `AppLock.setEnabled`).
- `Utilities/UserDefaultsKeys.swift` — `lockEnabled` (the opt-in flag).
- `FitLogTests/AppLockTests.swift` — grace / cold-launch / toggle transitions / unlock / scenePhase.
- `project.pbxproj` — `NSFaceIDUsageDescription` (both configs).

## How it works

- **State** lives on the `AppLock.shared` singleton (in-memory): `isLocked` drives the root
  replacement gate; `showPrivacyCover` drives the cover; `backgroundedAt` is the grace clock.
- **Cold launch:** `AppLock.init` sets `isLocked = lockEnabledAtLaunch` (the persisted flag,
  minus the DEBUG UITest override). So an enabled lock is up before the first frame.
- **scenePhase (root observer in `ContentView`):** `.active` → clear cover, and if enabled +
  `backgroundedAt` is ≥ 60s old, set `isLocked`; then clear `backgroundedAt`. `.background` →
  show cover + start the grace clock (once). `.inactive` → show cover (no grace clock — a brief
  peek that never backgrounds must not lock). The cover is suppressed while `isAuthenticating`
  so the Face ID sheet (which itself makes the app `.inactive`) doesn't flash the cover.
- **Unlock:** `LockScreenView.task` auto-calls `AppLock.unlock()` → `auth.authenticate` with
  `.deviceOwnerAuthentication`. Success → `isLocked = false` (the TabView mounts). Failure/cancel
  → stays locked; the Unlock button re-invokes.
- **Toggle:** the Settings `Toggle` binding never writes `lockEnabled` directly — its setter
  calls `AppLock.setEnabled(desired)`, which does the auth and writes the flag only on success.
  The `@AppStorage`-backed toggle reflects the committed flag, so a refusal snaps it back.

## LOCKED decisions

1. **Toggle = `@AppStorage(UserDefaultsKeys.lockEnabled)`, default `false`.** Matches the
   `displayUnit`/`appearance` pattern. Off by default so existing behavior + UI tests are
   unaffected. WHY: opt-in security feature; no surprise gating.
2. **Mechanism = LocalAuthentication, policy `.deviceOwnerAuthentication`.** Face ID (or Touch ID)
   with automatic device-passcode fallback. NO `.deviceOwnerAuthenticationWithBiometrics` (that
   has no passcode fallback and can lock the user out).
3. **Locks on: cold launch (always) + return-from-background past the grace window.**
4. **Grace = 60s, in-memory ONLY.** Recorded on `.background`, evaluated on `.active`. NEVER
   persisted — a cold launch always locks (grace can't survive an app-kill). WHY: convenience for
   quick app-switches without weakening the kill/cold-launch guarantee.
5. **Replacement gate at the root seam, NOT an overlay.** While locked, `ContentView` renders the
   Lock screen INSTEAD of the TabView (unmounts the tab tree). WHY: the active-workout
   `fullScreenCover` and the Settings `.sheet` are presented from inside `TodayView`; a SwiftUI
   overlay/ZStack at `ContentView` sits BELOW those presentations and would not cover them.
   Replacement removes the presenter, so nothing is left presented over the lock.
6. **Lock screen auto-prompts on appear; failed/cancelled auth STAYS on the Lock screen** (never
   falls through into the app). Unlock re-prompts.
7. **Passcode fallback ON** (via `.deviceOwnerAuthentication`) — the user can never lock
   themselves out.
8. **Enabling requires (a) an enrolled passcode/biometry AND (b) one successful auth.** If
   `canEvaluate()` is false (no passcode at all), do NOT enable — show the "Passcode Required"
   warning and leave the toggle off. (There is no biometrics-without-passcode mode on iOS.)
9. **Disabling requires a successful auth** — so someone holding a briefly-unlocked phone can't
   silently switch the lock off.
10. **Privacy cover is DISTINCT from the lock.** Shown the instant the app is non-active
    (`.inactive`/`.background`), removed on `.active`. It fires EVEN during the grace window (when
    the return won't re-lock, the app-switcher preview must still be covered). Opaque (not merely
    blurred) so nothing shows through. Net-new root ZStack overlay.
11. **The root `scenePhase` observer is net-new at the root seam.** It drives the grace timestamp
    + privacy cover. The per-screen scenePhase handlers in `ActiveWorkoutView` and
    `FinishWorkoutSheet` (audio teardown) are UNTOUCHED and independent.
12. **Notification route survives the lock (composes with Build 2a).** A rest-done/stale tap that
    bumps `AppRouter.openActiveWorkoutToken` while locked is HELD: on unlock the tab tree
    re-mounts and `TodayView` reconciles the pending token (compare-and-consume — see
    `docs/features/notifications.md`). The route is applied after unlock, not dropped.

## Replacement vs. overlay (rationale)

An overlay (ZStack sibling above the TabView) is simpler but **cannot cover a presented
`.fullScreenCover` or `.sheet`** — SwiftUI presents those on top of the presenter's context,
above any `ContentView`-level overlay. The active workout and Settings are both presented from
inside `TodayView`, so an overlay lock would leave them visible/reachable. **Replacement**
(render the Lock screen instead of the TabView) removes the presenter entirely, so no modal
survives to leak. The trade-off replacement introduces — `TodayView` unmounting resets its
`@State` — is exactly why the notification route was made compare-and-consume in Build 2a
(decision 12); the marker lives on the `AppRouter` singleton, not view `@State`.

## Edge cases & nuances

- **Auth prompt makes the app `.inactive`.** The Face ID sheet drives scenePhase to `.inactive`;
  `isAuthenticating` suppresses the privacy cover during an in-app auth so it doesn't flash over
  Settings, and the grace clock is only started on `.background`, so an in-app prompt never causes
  a spurious re-lock.
- **Enable/disable takes effect at the next lock point.** Turning the lock on in Settings does not
  immediately lock the current session (you're actively using the app); it applies on the next
  cold launch / background-return. Consistent with decision 3.
- **UI tests.** Lock defaults OFF, so the 24 UI smoke tests (which launch into the TabView) are
  unaffected. A DEBUG-only `-uitestNoLock` launch arg force-disables the lock for any future test
  that needs a guaranteed-unlocked launch (matches the `-uitest*` arg style).

## Open items

- **Privacy cover vs. presented modals (KNOWN LIMITATION).** The cover is a `ContentView`-level
  ZStack, so like any such overlay it does not sit above a presented `.fullScreenCover`/`.sheet`.
  When the app is LOCKED this is moot (replacement removes the modal). The only uncovered case is
  the app-switcher snapshot taken **during the grace window while an active-workout cover or the
  Settings sheet is open** — there the snapshot could show that modal's content. Closing this
  fully needs a separate high-level `UIWindow` privacy screen (the classic pattern). Flagged for a
  follow-up; verify the actual snapshot behavior on device (device sign-off). **The mechanism now
  EXISTS** — the CRUD error toast moved to exactly such a passthrough `UIWindow` in Build 3
  (`Utilities/ToastWindow.swift`); the privacy cover can reuse `PassthroughWindow`/`ToastWindowManager`
  when this follow-up is scheduled. Note it needs its OWN security re-test (an opaque cover in a window
  is a stronger guarantee but must be proven not to leak during the scene snapshot).
- **Auth reason strings** are English-only (no localization pass yet).

## Changelog
- 2026-08-06 — The CRUD error toast left the root ZStack for a UIWindow-level passthrough host
  (`ToastWindowManager`, CRUD-UX Build 3) so it renders over sheets/covers. The lock/privacy-cover
  gating moved INTO `ErrorToastHost` (self-suppresses when `isLocked || showPrivacyCover`), so the
  toast still never draws over the lock or privacy cover. The privacy cover itself STAYS in the root
  ZStack this build; its UIWindow migration (reusing `PassthroughWindow`) is the logged follow-up above.
  See docs/decisions.md 2026-08-06.

- 2026-08-04 — Fixed a Swift-6 actor-isolation build warning: `AppLock.init`'s `= LABiometricAuth()`
  default arg (main-actor-inferred via its `BiometricAuthenticating` conformance) was constructed in the
  nonisolated `static let shared = AppLock()` context. Made `LABiometricAuth.init()` `nonisolated`
  (isolation annotation only — no behavior/seam/call-site change). Restored the 0-warning baseline
  (confirmed on a CLEAN build; the warning had hidden behind incremental-build caching at the Build 2b gate).
- 2026-08-03 — **Shipped** (Phase 3, Build 2b): opt-in Face ID app-lock. `AppLock` controller
  (`.deviceOwnerAuthentication`, 60s in-memory grace, cold-launch-locks), replacement gate at the
  `ContentView` root seam, `LockScreenView` (auto-prompt, stay-on-fail), opaque `PrivacyCoverView`
  (app-switcher, fires during grace), Settings Security toggle (auth-gated enable/disable +
  no-passcode warning), `NSFaceIDUsageDescription`, and `-uitestNoLock`. Composes with Build 2a's
  compare-and-consume so a notification tapped while locked routes after unlock. 17 `AppLockTests`.
  Biometric auth + app-switcher snapshots are device-signoff items.

## Screenshots (simulator, dark)

The **Security** card (App Lock toggle) is captured in the refreshed Settings overview shots
(`screenshots/settings/settings-01-overview-dark.png` / `settings-02-overview-light.png`) and shares
the frame of `settings-03-data-card-dark.png` — Tier-1 simulator captures (2026-08-06). The card's
RENDER is Tier 1; the real biometric auth + app-switcher snapshot behaviour stay Tier-2 device-signoff.
