# HealthKit & readiness

Apple Health integration and the pre-training **readiness** view. Read this
before touching any HealthKit code, the readiness card/detail, the Health
permission primer, or the read-set. **Stage 1 shipped 2026-07-26** (v2 Phase 2):
capability + entitlement + authorization + primer only — no readings displayed yet.

## What it does

Readiness shows how recovered the user is before training, built from Apple
Health data. The design is **raw signals, no score** (Option A): the app pulls
Health signals and displays them as-is, letting the user read their own state.
A composite score and an LLM verdict are FUTURE phases layered ABOVE the raw
signals — never replacing them.

- **Front triad** (shown first): sleep last night, HRV, resting heart rate.
- **Show more** (later stages): respiratory rate, wrist temperature (sleeping),
  yesterday's load (active energy / exercise minutes), blood oxygen,
  activity / steps.
- **Location:** a card on the **Today** screen (it replaces the current
  "Connect Apple Health" placeholder) that opens a **Readiness detail** screen.
- **Permission:** tapping the Today card opens OUR **primer** first (explains
  why we ask), then **Continue** triggers the system Health sheet. The full
  read-set is requested at once, **read-only**, and a denial is handled
  gracefully (no data, never fabricated).

## Key files

- `Utilities/HealthKitManager.swift` — the HealthKit access point: defines the
  full read-set and performs the authorization request. **Stage 1 = authorization
  only** (no read/query methods, no baseline logic — that is Stage 2).
- `Views/HealthPrimerView.swift` — the pre-permission primer (why we ask →
  Continue → system Health sheet); Cancel / Not Now return to Today cleanly.
- `Views/TodayView.swift` — the readiness card (`connectHealthCard`); its
  "Connect" button presents `HealthPrimerView` (was a "Coming Soon" alert).
- `FitLog/FitLog.entitlements` — `com.apple.developer.healthkit` (read capability).
- `FitLog.xcodeproj/project.pbxproj` — `CODE_SIGN_ENTITLEMENTS` +
  `INFOPLIST_KEY_NSHealthShareUsageDescription` on the app target
  (`GENERATE_INFOPLIST_FILE = YES`, so the usage string is a build setting).

## How it works

- **Read types (requested together, one prompt):** sleep analysis
  (`HKCategoryTypeIdentifier.sleepAnalysis`); and the quantity types HRV
  (`.heartRateVariabilitySDNN`), resting HR (`.restingHeartRate`), respiratory
  rate (`.respiratoryRate`), wrist temperature sleeping
  (`.appleSleepingWristTemperature`), active energy (`.activeEnergyBurned`),
  exercise time (`.appleExerciseTime`), blood oxygen (`.oxygenSaturation`),
  step count (`.stepCount`).
- `HealthKitManager.requestAuthorization()` calls
  `store.requestAuthorization(toShare: [], read: readTypes)` — **empty share
  set** = read-only. It throws `HealthKitError.notAvailable` when
  `HKHealthStore.isHealthDataAvailable()` is false (e.g. iPad without Health) so
  the primer backs out cleanly.
- iOS never reveals a per-type READ grant/deny (a privacy design), so the app
  does NOT treat the request's completion as "granted." Denials surface only at
  read time (Stage 2) as absent data — never a fabricated value.
- **Baseline (Stage 2, recorded now):** each signal is compared to a **trailing
  60-day rolling window, median, with a 14-day minimum floor** (fewer than 14
  days of history → show the value with "no baseline yet," never a fake baseline).
- The entitlement embeds correctly for the simulator via Xcode's
  `*-Simulated.xcent` (`__TEXT __entitlements` section); the `codesign` blob is
  empty for the ad-hoc "Sign to Run Locally" identity — that is expected, not a
  misconfiguration.

## LOCKED decisions

1. **LOCKED — raw signals, NO score (Option A).** Readiness shows the raw Health
   signals and lets the user read their own state. No composite score, no verdict
   in this design. WHY: a single number hides what drives it and invites false
   precision; the signals themselves are the honest, debuggable foundation.
2. **LOCKED — layered principle.** Raw signals are the foundation and **always
   stay visible**. Any future readiness score or LLM verdict is a layer ABOVE
   them (a headline), **never a replacement** and never hiding the raw signals.
3. **LOCKED — read-only, no storage, no schema.** FitLog requests READ access
   only (`toShare: []`), never writes back to HealthKit, and **never persists any
   Health reading** in SwiftData or UserDefaults. No `@Model`, field, or table is
   added for readiness. WHY: Health owns the data and already keeps its own
   history; a second copy would only drift. Because nothing is stored, there is
   no migration.
4. **LOCKED — no `NSHealthUpdateUsageDescription`.** The app never writes/shares
   to HealthKit, so the update (write) usage key is deliberately absent; only
   `NSHealthShareUsageDescription` (read) is set.
5. **LOCKED — front triad.** The first-shown signals are **sleep last night, HRV,
   resting heart rate** — in that order.
6. **LOCKED — baseline = trailing 60-day rolling window, median, 14-day floor.**
   Compare each signal to the median of the trailing 60 days; require ≥14 days of
   data or show "no baseline yet." WHY: median resists outliers; 60 days tracks
   current fitness; the 14-day floor stops a misleading baseline from too little
   data.
7. **LOCKED — four missing-data states; never blank, never a fake zero:**
   (1) value + baseline (normal);
   (2) value present, **no baseline yet** (< 14 days of history);
   (3) signal exists in history but **no reading last night** → a muted
   "— no reading last night";
   (4) device cannot produce the signal at all → one quiet explanatory line.
   A missing reading is NEVER shown as 0.
8. **LOCKED — location: Today card → Readiness detail screen.** The readiness
   entry point is a Today card (replacing the placeholder); tapping through opens
   a dedicated detail screen. Readiness is not a top-level tab.
9. **LOCKED — permission is primer-then-sheet.** OUR primer screen explains why
   we ask FIRST; only its Continue triggers the system Health sheet. Never present
   the system sheet cold. The full read-set is requested at once. A back-out
   (Cancel / Not Now) returns to Today with nothing changed, and a denial is
   handled gracefully.

## Edge cases & nuances

- **Deny is invisible up front.** iOS hides per-type read authorization; do not
  build UI that claims "connected/granted." Treat absence of data at read time
  (Stage 2) as the signal, showing the appropriate missing-data state.
- **Device without Health** (e.g. some iPads): `isHealthDataAvailable` is false →
  the primer shows a brief "Health Unavailable" note and dismisses; no crash.
- **Today card stays neutral until the triad ships.** In Stage 1 only the
  Connect action changed (now opens the primer); the card keeps the neutral
  `hourglass` icon so it does not imply live readings it does not yet show
  (CLAUDE.md LOCKED Icons rule). The primer screen itself may use a heart glyph —
  its sole purpose IS to connect Health, so the icon is honest there.

## Open items

- **Stage 2:** implement the read/query methods and the 60d/median/14d baseline;
  build the front-triad card + Readiness detail screen with the four missing-data
  states; add a Settings entry.
- **Future phase — readiness score (composite):** blend sleep + HRV + resting-HR
  into one headline shown ABOVE the raw signals (never replacing them); publish
  the formula in-app (viewable under Show more). See [[roadmap]].
- **Future phase — LLM readiness verdict:** an agent that reads all pulled Health
  signals and gives a plain-language pre-training verdict; a placeholder card
  ships where it will land. Part of the Phase 5 agent layer. See [[roadmap]].
- **Agent-native seam:** `HealthKitManager` is the single callable interface for
  Health data, so the Phase 5 agent layer can consume readings through it rather
  than requiring a retrofit.

## Changelog

- 2026-07-26 — **Stage 1 shipped** (v2 Phase 2): added the HealthKit capability +
  `com.apple.developer.healthkit` entitlement + `NSHealthShareUsageDescription`
  (read only; no update key); created `HealthKitManager` (full read-set +
  authorization request, **no reads/baseline yet**); built `HealthPrimerView`
  (primer → system sheet, Cancel/Not Now back out cleanly, graceful
  device-unavailable handling); rewired the Today `connectHealthCard` Connect
  button to open the primer and removed the "Coming Soon" alert path. Read-only,
  nothing stored, no schema change. Full LOCKED readiness spec recorded above.
