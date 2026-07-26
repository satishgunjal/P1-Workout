# HealthKit & readiness

Apple Health integration and the pre-training **readiness** view. Read this
before touching any HealthKit code, the readiness card/detail, the Health
permission primer, or the read-set. **Stage 1 shipped 2026-07-26** (v2 Phase 2):
capability + entitlement + authorization + primer. **Stage 2 shipped 2026-07-26:**
the read (FETCH) layer + the pure baseline/state (LOGIC) layer — still NO UI, and
still nothing persisted.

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

- `Utilities/Readiness.swift` — the **LOGIC layer** (no HealthKit import): the
  value types (`ReadinessSignal`, `ReadingSample`, `SleepSegment`,
  `ReadinessDataState`, `SignalDisplayState`) and the PURE functions
  (`ReadinessLogic`: `median`, `baseline`, `displayState`, `lastNightAsleepHours`).
  This is what the unit tests hit.
- `Utilities/HealthKitManager.swift` — the **FETCH layer** (`@Observable`): read-set,
  authorization, thin device-only queries, and `refresh()` which reduces raw samples
  and calls into `ReadinessLogic`. Observed state: `signals`, `lastRefreshed`.
- `FitLogTests/ReadinessLogicTests.swift` — 17 tests over the pure logic (median,
  14-day floor, four states incl. nil-vs-zero, midnight sleep window).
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

## Stage 2 — reads + baseline engine (confirmed identifiers, units, windows)

**FETCH / LOGIC split (LOCKED):** the FETCH layer (`HealthKitManager`) does device-only
HealthKit queries and returns raw samples / reduced values; the LOGIC layer
(`ReadinessLogic`, no HealthKit import) does the baseline math + state selection so it
is unit-testable without a live Health store. No baseline/state logic lives in the
FETCH layer.

### Signals — HK type, unit, aggregation, window

| Signal | HK identifier | Read unit | Aggregation | Window |
| --- | --- | --- | --- | --- |
| Sleep | `HKCategoryTypeIdentifier.sleepAnalysis` (asleep* values) | hours (asleep) | main-session sum | last night |
| HRV | `HKQuantityTypeIdentifier.heartRateVariabilitySDNN` | ms (`.secondUnit(with: .milli)`) | daily average | last night |
| Resting HR | `.restingHeartRate` | bpm (`count/min`) | daily average | last night |
| Respiratory rate | `.respiratoryRate` | br/min (`count/min`) | daily average | last night |
| Wrist temperature | `.appleSleepingWristTemperature` | °C (`.degreeCelsius()`) | daily average | last night |
| Active energy | `.activeEnergyBurned` | kcal (`.kilocalorie()`) | daily **sum** | yesterday |
| Exercise time | `.appleExerciseTime` | min (`.minute()`) | daily **sum** | yesterday |
| Blood oxygen | `.oxygenSaturation` | % (`.percent()` × 100) | daily average | last night |
| Steps | `.stepCount` | steps (`.count()`) | daily **sum** | yesterday |

- **Wrist temperature is carried in °C**; any °F display conversion is Stage 3's job,
  not the logic layer's.
- **Blood oxygen** is stored by Health as a 0–1 fraction; the FETCH layer multiplies by
  100 so the value is a percentage.

### "Last night" / "yesterday" windows

- **Recovery signals** (sleep, HRV, resting HR, respiratory rate, wrist temp, blood
  oxygen) → **last night**: the daily value dated to today's calendar day (the reading
  Health stamps for the night just ended).
- **Load / activity signals** (active energy, exercise time, steps) → **yesterday**:
  the previous full calendar day's total.
- **Sleep = the main overnight session** (LOCKED window): asleep segments overlapping
  `[noon of the day before asOf, asOf]`; segments are grouped into sessions split by a
  gap > 1h; the session with the greatest total asleep duration wins (an afternoon nap
  loses to the night); its asleep segments are summed. Anchoring the window at **noon**
  keeps a night that crosses midnight in one window. `lastNightAsleepHours` is pure and
  is the function the midnight-boundary test exercises.

### Baseline (pure)

Per signal, `ReadinessLogic.baseline` takes the **trailing 60-day** window of history as
of `asOf`, requires **≥ 14 DISTINCT calendar days** of data (the floor), and returns the
**median** of the in-window values (even count → mean of the two middle values). Under
the floor → baseline is **nil** (the value is still returned; there is just no
comparison). Samples outside the 60-day window are excluded.

### Four missing-data states (pure) — `ReadinessDataState`

Selected by `ReadinessLogic.displayState`; a missing reading is **NEVER 0**:
1. `valueWithBaseline` — `latest` present AND baseline exists (≥ 14 days).
2. `valueNoBaseline` — `latest` present, but < 14 days → baseline nil ("no baseline yet").
3. `noReadingLastNight` — `latest == nil` but history is non-empty over the lookback.
4. `signalUnavailable` — `latest == nil` AND history empty over the lookback (device
   can't produce it). Presence is judged over the 60-day lookback (empty ⇒ unavailable).

**nil-vs-zero (LOCKED):** `latest` is a `ReadingSample?`; a value of **0** (e.g. 0
exercise minutes) is a real, present reading → state 1/2, never state 3. Only a genuine
`nil` (no sample) is a missing reading.

### State-4 copy per signal (`ReadinessSignal.unavailableCopy`)

- **Watch-dependent** (HRV, resting HR, respiratory rate, wrist temperature, blood
  oxygen, active energy, exercise time) → **"Needs Apple Watch."** (Finer model
  requirements — wrist temp needs Series 8+, blood oxygen a SpO₂-capable Watch — are
  intentionally not spelled out in-copy to keep it simple.)
- **Sleep** → "No sleep data yet. Track sleep with Apple Watch or bedtime on iPhone."
- **Steps** → "No step data yet." (iPhone pedometer can produce steps.)

### Display-state value type — `SignalDisplayState` (data only)

Carries: `signal` (id), `value: Double?`, `unit: String`, `baseline: Double?` (surfaced
only in state 1), `sampleDays: Int` (distinct in-window days), `state: ReadinessDataState`,
`lastReadingDate: Date?`. **No arrow / color / good-bad judgment** — direction and
presentation are Stage 3's job. Nothing here is persisted.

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

- **Stage 3 (next, UI):** build the front-triad card on Today (replacing the
  placeholder) reading `HealthKitManager.signals`; add direction/presentation
  (arrows/color) on top of the judgment-free `SignalDisplayState`. First device
  sign-off of real Health reads happens here.
- **Stage 4:** the Readiness detail screen (all nine signals, Show more).
- **Stage 5:** the Settings entry.
- **Future phase — readiness score (composite):** blend sleep + HRV + resting-HR
  into one headline shown ABOVE the raw signals (never replacing them); publish
  the formula in-app (viewable under Show more). See [[roadmap]].
- **Future phase — LLM readiness verdict:** an agent that reads all pulled Health
  signals and gives a plain-language pre-training verdict; a placeholder card
  ships where it will land. Part of the Phase 5 agent layer. See [[roadmap]].
- **Agent-native seam:** `HealthKitManager` is the single callable interface for
  Health data, so the Phase 5 agent layer can consume readings through it rather
  than requiring a retrofit.

### Deferred to the Phase 2 end-of-phase cleanup gate (NOT the build stages)

These are scheduled for a **single Phase 2 end-of-phase cleanup gate** — do NOT fix
them during the HealthKit build stages. The full deferred-items ledger (including two
cross-cutting items) lives in `docs/decisions.md` (2026-07-26 cleanup-gate entry).

- **Pristine first-run Deny device test (HealthKit).** Stage 1's deny path was verified
  only via the Settings-toggle route (access revoked *after* a prior allow). The TRUE
  first-run flow — a fresh install tapping **Deny** on the system Health sheet the very
  first time — has **not** been tested, because doing it wipes local data. **TODO before
  phase close:** on a throwaway install (or after a full data export), confirm the real
  sheet's Deny button leaves the app stable with **no fabricated data**.
- Also in the same cleanup gate (tracked in decisions.md): route the logger's live
  input echo through `SetFormatting` (see [[logger]] Open items), and refresh the stale
  committed screenshots after the HealthKit UI stages land.

## Changelog

- 2026-07-26 — **Stage 2 shipped** (v2 Phase 2): the reads + baseline engine, no UI.
  Split into a pure LOGIC layer (`Readiness.swift` — value types + `ReadinessLogic`:
  median, 60d/median/14-day-floor baseline, four-state selection, midnight-aware sleep
  window) and a device-only FETCH layer (`HealthKitManager`, now `@Observable`, with
  `refresh()` orchestrating fetch → pure logic and observed `signals`/`lastRefreshed`).
  Confirmed HK identifiers/units/windows recorded above. `SignalDisplayState` is data
  only (no direction/color). +17 `ReadinessLogicTests`; unit baseline 145 → 162.
  Read-only, nothing persisted, no schema change. No device sign-off this stage (no UI).
- 2026-07-26 — **Stage 1 shipped** (v2 Phase 2): added the HealthKit capability +
  `com.apple.developer.healthkit` entitlement + `NSHealthShareUsageDescription`
  (read only; no update key); created `HealthKitManager` (full read-set +
  authorization request, **no reads/baseline yet**); built `HealthPrimerView`
  (primer → system sheet, Cancel/Not Now back out cleanly, graceful
  device-unavailable handling); rewired the Today `connectHealthCard` Connect
  button to open the primer and removed the "Coming Soon" alert path. Read-only,
  nothing stored, no schema change. Full LOCKED readiness spec recorded above.
