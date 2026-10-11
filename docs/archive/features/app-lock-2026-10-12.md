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
- `ContentView.swift` — the ROOT seam: renders the TabView UNCONDITIONALLY (NO `isLocked` branch —
  C1, 2026-08-07), hosts the ONLY root-level `scenePhase` observer, and drives `LockWindowManager`
  via `.onChange(of: lock.isLocked)` / `.onChange(of: lock.showPrivacyCover)` + `.onAppear` install.
- `Utilities/LockWindow.swift` — `LockWindowManager` + the opaque, touch-CAPTURING lock `UIWindow`
  (C1): ONE window hosting either the lock UI or the privacy cover (precedence via the pure
  `content(isLocked:showPrivacyCover:)`), at a level above `.alert`. Mirrors `ToastWindowManager`'s
  scaffolding (scene lookup / hosting controller / scene-disconnect teardown) but is opaque +
  capturing — the INVERSE of the toast's `PassthroughWindow`.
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
  `.deviceOwnerAuthentication`. Success → `isLocked = false` → `LockWindowManager.refresh()` HIDES
  the lock window, revealing the still-mounted TabView (NO remount, no `onAppear` re-fire — the
  user is exactly where they were). Failure/cancel → stays locked; the Unlock button re-invokes.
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
5. **Lock is an opaque UIWindow ABOVE the app — NOT a ContentView replacement (REVISED 2026-08-07,
   C1 — supersedes the original replacement gate).** `ContentView` renders the TabView
   UNCONDITIONALLY; the lock + the privacy cover live in an opaque, touch-CAPTURING `UIWindow`
   (`LockWindowManager`, level above `.alert`) driven by the SAME `AppLock` state. **WHY revised:**
   the original replacement gate rendered `LockScreenView` INSTEAD of the TabView, which UNMOUNTED
   the tab tree — destroying the active-workout `fullScreenCover` and the logger's transient
   selection. That was the confirmed root cause of both Issue-1 bugs (unlock landed on Today+Resume;
   the in-progress variation reverted to default). A window sits ABOVE the still-mounted tree, so
   unlock just removes it — nothing unmounts, nothing remounts, no `onAppear` re-fire → the live
   logger (with e.g. squat High bar) is intact on unlock. The original justification for replacement
   ("a SwiftUI ZStack overlay at `ContentView` can't cover a presented `.sheet`/`.fullScreenCover`")
   is RESOLVED by using a WINDOW — a window sits above presented modals too. **Do NOT reintroduce
   ANY `isLocked`-conditional rendering in the app view tree — it would restore the unmount and the
   bug.** (The state machine — `isLocked`, grace, unlock, toggle — is UNCHANGED; only how its state
   is PRESENTED changed: window show/hide instead of a SwiftUI branch.)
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
    blurred) so nothing shows through. **Hosting moved 2026-08-07 (C1):** the cover no longer lives
    in a `ContentView` ZStack — it shares the SAME opaque `UIWindow` as the lock (one window, two
    visual states; precedence: foreground-locked → lock UI, else non-active → cover, else the window
    hides). This is what lets the cover sit above a presented `.sheet`/`.fullScreenCover` in the
    app-switcher snapshot (the ZStack cover could not — see Open items, now closed).
11. **The root `scenePhase` observer is net-new at the root seam.** It drives the grace timestamp
    + privacy cover. The per-screen scenePhase handlers in `ActiveWorkoutView` and
    `FinishWorkoutSheet` (audio teardown) are UNTOUCHED and independent.
12. **Notification route survives the lock (composes with Build 2a).** A rest-done/stale tap that
    bumps `AppRouter.openActiveWorkoutToken` while locked is HELD: on unlock the tab tree
    re-mounts and `TodayView` reconciles the pending token (compare-and-consume — see
    `docs/features/notifications.md`). The route is applied after unlock, not dropped.

## Replacement → window (rationale, REVISED 2026-08-07 / C1)

Three options were considered for "cover the whole app while locked":
- **In-tree ZStack overlay** (ZStack sibling above the TabView) — SIMPLE but **cannot cover a
  presented `.fullScreenCover`/`.sheet`** (SwiftUI presents those above any `ContentView`-level
  overlay). The active workout + Settings are presented from inside `TodayView`, so an overlay lock
  would leave them visible/reachable. Rejected.
- **Replacement gate** (render the Lock screen INSTEAD of the TabView) — the ORIGINAL choice (Build
  2b). It removes the presenter so no modal leaks, BUT unmounting the tab tree resets `TodayView`'s
  `@State` — which is why the notification route was made compare-and-consume in Build 2a (decision
  12), and, more seriously, is the confirmed ROOT CAUSE of both Issue-1 bugs (unlock lands on
  Today+Resume; the in-progress logger variation reverts). SUPERSEDED by C1.
- **Opaque UIWindow above the app** (C1, ADOPTED) — a separate window sits above EVERYTHING
  including presented modals (so it covers them, solving the overlay's problem) WITHOUT unmounting
  the tab tree (so it avoids the replacement's state loss). Unlock removes the window, revealing the
  live tree unchanged. This is the classic iOS privacy-screen pattern and the same mechanism the
  CRUD toast uses (`ToastWindowManager`), inverted to opaque + touch-capturing. It subsumed the
  deferred privacy-cover→window migration (both now share the one window). The one residual: a true
  process kill / cold launch still loses transient `@State` (expected — cold launch always locks and
  legitimately starts fresh; grace is in-memory only).

## Edge cases & nuances

- **Auth prompt makes the app `.inactive`.** The Face ID sheet drives scenePhase to `.inactive`;
  `isAuthenticating` suppresses the privacy cover during an in-app auth so it doesn't flash over
  Settings, and the grace clock is only started on `.background`, so an in-app prompt never causes
  a spurious re-lock.
- **Enable/disable takes effect at the next lock point.** Turning the lock on in Settings does not
  immediately lock the current session (you're actively using the app); it applies on the next
  cold launch / background-return. Consistent with decision 3.
- **UI tests.** Lock defaults OFF, so the UI smoke tests (which launch into the TabView) are
  unaffected. A DEBUG-only `-uitestNoLock` launch arg force-disables the lock for any future test
  that needs a guaranteed-unlocked launch (matches the `-uitest*` arg style).

## Open items

- **Privacy cover vs. presented modals — ✅ RESOLVED (C1, 2026-08-07).** The cover (and the lock)
  now live in an opaque high-level `UIWindow` (`LockWindowManager`), which DOES sit above a presented
  `.fullScreenCover`/`.sheet`, so the app-switcher snapshot is covered even with a modal open during
  the grace window (the gap the old `ContentView`-ZStack cover could not close). This closes the
  deferred privacy-cover→`UIWindow` migration. **The opaque-window snapshot guarantee is Tier-2
  device-only** — it cannot be simulator-proven and MUST be re-verified on device (see
  `docs/archive/device-signoff-2026-10-06.md` → C1, signed off 2026-08-08: background with a modal open → app-switcher shows the opaque cover,
  not app content).
- **Auth reason strings** are English-only (no localization pass yet).

## Changelog
- 2026-08-07 — **C1: lock restructured onto an opaque UIWindow** (`Utilities/LockWindow.swift`,
  `LockWindowManager`) above the still-mounted app; `ContentView` now renders the TabView
  UNCONDITIONALLY (both the `if isLocked` replacement branch AND the `showPrivacyCover` ZStack
  removed). Fixes both Issue-1 bugs (unlock lands back in the live logger with the in-progress
  variation intact — root cause was the replacement-gate unmount). Subsumes the deferred
  privacy-cover→UIWindow migration (lock + cover share ONE window, two visual states; level above the
  `.alert` toast window). AppLock state machine UNCHANGED (window show/hide is driven by the same
  `isLocked`/`showPrivacyCover` via ContentView `.onChange`); all LOCKED behaviors preserved;
  `AppLockTests` unchanged + `LockWindowTests` added (content precedence). LOCKED #5 revised
  (replacement → window) and #10's hosting moved. Riskiest part = the Tier-2 device re-test of the
  opaque app-switcher snapshot (+ real Face ID). See docs/decisions.md 2026-08-07.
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
