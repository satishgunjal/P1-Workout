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
  (`ReadinessLogic`: `median`, `baseline`, `displayState`, and the sleep day —
  `sleepDayBounds`, `asleepSeconds`, `sleepDayAsleepHours`, `lastNightAsleepHours`,
  `sleepHistory`, `sleepFetchStart`).
  This is what the unit tests hit.
- `Utilities/HealthKitManager.swift` — the **FETCH layer** (`@Observable`): read-set,
  authorization, thin device-only queries, and `refresh()` which reduces raw samples
  and calls into `ReadinessLogic`. Observed state: `signals`, `lastRefreshed`.
- `FitLogTests/ReadinessLogicTests.swift` — tests over the pure logic (median,
  14-day floor, four states incl. nil-vs-zero, the 6 PM-to-6 PM sleep day and its history).
- `Views/ReadinessCardView.swift` — the Today **readiness card** (Stage 3): the
  front-triad card + access-state handling + tap-intent resolution.
- `Views/ReadinessPresentation.swift` — shared PRESENTATION layer (Stage 4):
  `ReadinessDirection` + per-signal `direction`/`isDurationSignal`/`isAbsoluteOnly`,
  the `ReadinessFormat` duration formatter, and the shared `ReadinessRow`.
- `Views/ReadinessDetailView.swift` — the **Readiness detail screen** (Stage 4):
  triad + show-more signals + the future score/verdict placeholder slots.
- `Views/SettingsView.swift` — the **"Apple Health" settings card** (Stage 5): a
  per-access-state entry point (Connect / Connected → detail / access-off → Settings).
- `Views/HealthPrimerView.swift` — the pre-permission primer (why we ask →
  Continue → system Health sheet); Cancel / Not Now return to Today cleanly.
- `Views/TodayView.swift` — hosts `ReadinessCardView` (replaced the placeholder),
  owns the primer sheet, and calls `health.refresh()` on appear + on primer dismiss.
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
| Sleep | `HKCategoryTypeIdentifier.sleepAnalysis` (asleep* values) | hours (asleep) | union of asleep time in the 6 PM sleep day | last night |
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
  oxygen) → **last night**: `ReadinessLogic.latest(.lastNight)` returns the **most recent
  sample within the last 36 h**. WHY 36 h (not "today"): overnight signals are written
  DURING sleep and the daily `HKStatisticsCollectionQuery` buckets them to the PRIOR
  calendar day, so matching only today's date missed last night's reading and showed a
  false "no reading last night" (this was the wrist-temperature bug's secondary half). A
  signal with no sample in 36 h → nil → the caller shows "no reading last night" (never a
  stale value).
- **Load / activity signals** (active energy, exercise time, steps) → **yesterday**:
  `ReadinessLogic.latest(.yesterday)` returns the previous full calendar day's total.
- Both are PURE (`ReadinessLogic.latest`, unit-tested), not in the fetch layer.
- **Sleep = all asleep time in the SLEEP DAY** (LOCKED rule): the sleep day for date D runs
  from **6 PM on D-1 to 6 PM on D**, in the device's time zone (wall-clock 6 PM, so a
  daylight-saving change cannot shift it); "last night" is TODAY's sleep day, up to now.
  Every asleep segment (`asleepUnspecified`, Core, Deep, REM) overlapping the sleep day is
  **clipped** to its bounds and to now, and the clipped intervals are **merged into a
  union**, so overlapping readings (two sources, or overlapping samples) never count twice;
  the total is the union's length. There is **no one-hour session split and no
  main-session selection** — a broken night counts in full; a nap yesterday afternoon (before
  6 PM) and sleep that starts after 6 PM today fall outside; a nap today before 6 PM counts.
  No asleep time in the sleep day → **nil** ("no reading"), never 0. The functions are pure
  (`ReadinessLogic.sleepDayAsleepHours` / `lastNightAsleepHours`); every date decision takes
  the injected clock (`asOf`) and calendar (and so its time zone). (Amended 2026-10-10,
  operator-approved; original in docs/decisions.md.)
- **Apple Health's own screen may differ by a minute or two.** Apple's Health app processes
  sleep in a way Apple does not publish, so its displayed total can differ from FitLog's by a
  minute or two. FitLog's figure is
  the exact asleep time in the samples Health shares.
- **The sleep fetch** reaches **24 hours** (`ReadinessLogic.sleepFetchMargin`) before the first
  history sleep day's 6 PM start: the query filters on START date, so a sample that starts
  before that 6 PM but runs into it is not missed.

### Baseline (pure)

Per signal, `ReadinessLogic.baseline` takes the **trailing 60-day** window of history as
of `asOf`, requires **≥ 14 DISTINCT calendar days** of data (the floor), and returns the
**median** of the in-window values (even count → mean of the two middle values). Under
the floor → baseline is **nil** (the value is still returned; there is just no
comparison). Samples outside the 60-day window are excluded.

**Sleep's history ("usual") uses exactly the "last night" figure** (`ReadinessLogic.sleepHistory`):
one point per sleep day across the window, dated at the start of the day the user WOKE (the
sleep day's own date D), so a night that crosses midnight is never split across two days.
Days with no asleep time are skipped (no 0 points). Today's sleep day, counted up to now, is
part of its own history — and so of today's "usual" — as it was before 2026-10-10.

### Four missing-data states (pure) — `ReadinessDataState`

Selected by `ReadinessLogic.displayState`; a missing reading is **NEVER 0**:
1. `valueWithBaseline` — `latest` present AND baseline exists (≥ 14 days).
2. `valueNoBaseline` — `latest` present, but < 14 days → baseline nil ("no baseline yet").
3. `noReadingLastNight` — `latest == nil` but history is non-empty over the lookback.
4. `signalUnavailable` — `latest == nil` AND history empty over the lookback. Presence
   is judged over the 60-day lookback (empty ⇒ this state). **This empty result is
   AMBIGUOUS** — it can mean the device can't produce the signal, the type is off for
   FitLog in Settings, OR the query failed — so the copy must not blame hardware alone
   (see State-4 copy below), and query errors are now logged (see Surfaced errors).

**nil-vs-zero (LOCKED):** `latest` is a `ReadingSample?`; a value of **0** (e.g. 0
exercise minutes) is a real, present reading → state 1/2, never state 3. Only a genuine
`nil` (no sample) is a missing reading.

### State-4 copy per signal (`ReadinessSignal.unavailableCopy`)

- **Watch-dependent** (HRV, resting HR, respiratory rate, wrist temperature, blood
  oxygen, active energy, exercise time) → **"No data. Needs Apple Watch and this type on
  in Settings > Health."** (Updated 2026-07-27 from the old "Needs Apple Watch." — an
  empty read is AMBIGUOUS, so we no longer assert a hardware-only cause; the copy states
  the requirements AND points to Settings so the user can check the per-type toggle. It
  intentionally does not name a single definitive cause we can't verify. Finer model
  requirements — wrist temp Series 8+, SpO₂-capable Watch — are omitted to keep it short.)
- **Sleep** → "No sleep data yet. Track sleep with Apple Watch or bedtime on iPhone."
- **Steps** → "No step data yet." (iPhone pedometer can produce steps.)

### Surfaced query errors + wrist-temperature diagnosis (2026-07-27)

Both HealthKit queries previously **swallowed** their error parameter, so a failed query
was indistinguishable from "no data" (→ a false state-4). They now **log** the error:
`fetchDailyHistory`'s `initialResultsHandler` (labeled per signal) and `fetchSleep`'s
`HKSampleQuery` handler. Read-only, log-only — no behavior change.

**Wrist-temperature "Needs Apple Watch" while data is visible in Health — investigation.**
Confirmed on device that read permission is ON and the data is visible in Apple Health,
yet the card showed state-4. Code comparison found wrist temperature uses the **identical**
`fetchDailyHistory` path as the working HRV / resting-HR signals: same `.discreteAverage`
aggregation (NOT `cumulativeSum`, which would throw on a discrete type) and a valid
`.degreeCelsius()` unit (a wrong unit would throw an NSException / crash — not observed).
**No code-level difference was found**, so the fetch was left UNCHANGED (no guessing);
the newly-surfaced query error is expected to reveal the true cause on the next device
run. The over-confident "Needs Apple Watch." copy was replaced regardless (above).

### Display-state value type — `SignalDisplayState` (data only)

Carries: `signal` (id), `value: Double?`, `unit: String`, `baseline: Double?` (surfaced
only in state 1), `sampleDays: Int` (distinct in-window days), `state: ReadinessDataState`,
`lastReadingDate: Date?`. **No arrow / color / good-bad judgment** — direction and
presentation are Stage 3's job. Nothing here is persisted.

## Stage 3 — the readiness triad card on Today

`ReadinessCardView` replaces the old placeholder. It shows the **front triad only**
(sleep last night, HRV, resting HR) and consumes the `@Observable` manager's `signals`.
Nothing is persisted. This card shows HEALTH signals (not set/load notation), so
`SetFormatting` intentionally does not apply.

### Per-signal direction meaning (PRESENTATION, not stored data)

The judgment-free `SignalDisplayState` carries no direction; the card decides, per
signal, whether higher or lower is "better" and draws the arrow accordingly:

- **Sleep — higher is better.**
- **HRV — higher is better.**
- **Resting heart rate — LOWER is better.**

The arrow (`arrow.up` / `arrow.down`) always reflects the honest direction of the current
value vs. the "usual" (baseline); only a **subtle colour cue** encodes good/bad —
`favorable → green`, `unfavorable → orange` — on the small glyph only (no full-row
colour-coding). Equal to baseline → no arrow. Rendered like `HRV  45 ms · usual 52 ↓`.
(No signed deltas are shown, so no U+2212 appears in practice; any future signed value
must use U+2212.)

### Per-state row rendering (the four Stage-2 states)

1. `valueWithBaseline` → value + unit + "· usual N" + direction arrow.
2. `valueNoBaseline` (< 14 days) → value + unit only, **no arrow**.
3. `noReadingLastNight` → muted "— no reading last night" (never a 0).
4. `signalUnavailable` → the signal's quiet `unavailableCopy` (e.g. "Needs Apple Watch.").

### Access states (card level)

Because iOS **hides read-authorization status**, the card infers access from two things:
a persisted "have we asked?" bit and whether any data comes back.

- **Not yet asked** (`hasRequestedAuthorization == false`) → a **"Connect Apple Health"**
  prompt; tapping opens the primer. (`hasRequestedAuthorization` is a UserDefaults bit —
  APP UI STATE, **not** a Health reading — set when the primer completes. This does not
  violate the no-storage rule.)
- **Loading** (asked, first `refresh()` not done) → a brief "Reading Health…" row; the
  all-empty heuristic is NOT applied until a refresh has completed (avoids a false
  "access off" flash).
- **Access denied / off** → **do not silently bounce.** The card shows the shared
  guidance line `HealthCopy.accessOffGuidance` (see Stage 5 — same string in Settings):
  *"Health access is off. Turn it on in Settings > Privacy & Security > Health > FitLog."*
- **Granted** → the triad (values or the per-signal missing states above). Screenshot, hand-captured on the
  operator's phone with real data (the simulator can't produce it):
  `screenshots/home/home-06-readiness-connected-dark.png`.

**Denied-access heuristic (LOCKED — confirmed):** since read grants are invisible, the
card treats *"asked, refreshed, and EVERY triad signal is `signalUnavailable` across the
60-day lookback"* as the practical signal of no access, and shows the guidance line
instead of three empty rows. **Trade-off (documented):** a genuinely granted but
data-less device (no watch, no sleep tracking, brand-new) would also show the guidance
line — accepted as the honest, non-misleading default.

### Stage 4 seam — RESOLVED (2026-07-26)

The Stage 3 interim (connected-state tap opened the primer) is **closed** in Stage 4:
the connected tap now navigates to `ReadinessDetailView` and the primer opens only on a
first connect. See "Card tap-routing state machine" below.

### Icon note

The card header now uses `heart.text.square` (accent-tinted). This is the **sanctioned
transition** away from the Stage-1 neutral `hourglass`: that neutral icon existed only
while readiness was a placeholder ("do not imply a feature the app lacks"); the feature
is real now, so an honest Health glyph is correct (CLAUDE.md Icons rule satisfied).

## Stage 4 — Readiness detail screen + routing fix + duration formatting

`ReadinessDetailView` is reached by tapping the Today card when access is **granted**.
Layout, top → bottom (the layered principle: future layers ABOVE the raw signals):

1. **Readiness Score placeholder** — headline slot, "Coming later", **no fake number**.
2. **Readiness Verdict placeholder** — labeled empty slot (the future LLM verdict).
3. **Readiness** section — the front triad (sleep, HRV, resting HR).
4. **More signals** section — respiratory rate, wrist temperature, active energy,
   exercise time, blood oxygen, steps.

Placeholders use a neutral `hourglass` + a "Coming later" tag — no metric/AI glyph and
no number, so they don't imply a shipped feature (CLAUDE.md Icons rule).

Screenshot, hand-captured on the operator's phone with real data (the simulator can't produce it; see
`screenshots/readiness/README.md`): `screenshots/readiness/readiness-01-detail-connected-dark.png`.

**The Sleep ⓘ (2026-10-10, operator-approved).** The detail screen's Sleep row carries an ⓘ beside its label
(accessibility label "How FitLog counts sleep"; a 44 × 44 pt tap target; the row itself has no action). Today's
card has none — the whole card is already one tap target. The ⓘ opens a short sheet (the `.medium` detent, a
Done button) titled **"How FitLog counts sleep"**, whose three paragraphs explain the LOCKED sleep rule above,
in the operator-approved words, verbatim (`docs/decisions.md` 2026-10-10, "Sleep counting: all asleep time in a 6
PM-to-6 PM sleep day"): what counts as asleep, from 6 PM yesterday to 6 PM today; that "usual" is the middle
value of recent nights, counted the same way; and that Apple's Health app may differ by a minute or two. Change
the rule and the text together. Screenshots, from `ReadinessScreenshotTests` with the simulator-only
`-uitestReadinessFixture` (fixed, synthetic values): `readiness-02-detail-sleep-info-icon-dark.png`,
`readiness-03-sleep-info-explanation-dark.png`.

### Per-signal direction (PRESENTATION — `ReadinessPresentation.swift`)

Direction lives in the view layer (`ReadinessSignal.direction`), never in the data layer.
The arrow always shows the honest direction vs. "usual"; only the **subtle tint** encodes
good/bad, and ONLY for signals that have a good/bad direction:

| Signal | Direction | ↑ tint | ↓ tint |
| --- | --- | --- | --- |
| Sleep | higher better | green | orange |
| HRV | higher better | green | orange |
| Resting HR | lower better | orange | green |
| Respiratory rate | lower better | orange | green |
| Blood oxygen (SpO₂) | higher better | green | orange |
| Active energy | **contextual** | neutral (`.secondary`) | neutral |
| Exercise time | **contextual** | neutral | neutral |
| Steps | **contextual** | neutral | neutral |
| Wrist temperature | absolute (see below) | — | — |

**Contextual = show, don't judge (Option A).** Yesterday's load (active energy, exercise
minutes) and activity (steps) still show the value, the "usual" baseline, and a direction
arrow — but with a **neutral tint, never green/orange**. Rationale: more or less load is
not inherently good or bad for readiness, so a good/bad colour would be an unsupported
judgment.

### Wrist temperature — deviation handling (what we did)

HealthKit's `appleSleepingWristTemperature` exposes only the **absolute** sleeping wrist
temperature in °C; it does **not** expose Apple Health's own deviation-from-baseline. To
avoid **double-baselining** (layering our crude 60-day median on top of Apple's baseline
concept and mislabeling it "vs baseline"), the detail row shows the **absolute value with
a clear "(sleeping)" label and NO arrow / no "usual"** — even though the data layer still
computes a generic baseline for it (that baseline is intentionally not shown). We do not
invent a comparison. (`ReadinessSignal.isAbsoluteOnly == true` for wrist temperature.)

### Shared duration formatter

`ReadinessFormat.duration` renders any time-based signal as **"7h 50m"** (whole hours +
whole minutes, rounded to the NEAREST minute; omits an empty part → "8h" / "45m") — for
BOTH the current value and the "usual" baseline, on BOTH the card and the detail. This
replaces sleep's old "7.8h". Applies to **sleep** and **exercise time**
(`ReadinessSignal.isDurationSignal`); the formatted string carries its own h/m unit, so
the signal's `unit` is not also appended.

### Card tap-routing state machine (resolves the Stage 3 interim)

The card resolves a `ReadinessCardTapIntent` from its access state; `TodayView` owns the
actions. **The primer appears ONCE — first connect only — never again after grant:**

| Card state | Tap intent | Action |
| --- | --- | --- |
| Not asked (`notConnected`) | `.connect` | open the primer (the ONLY primer path) |
| Granted (`connected`) | `.openDetail` | `navigationDestination` → `ReadinessDetailView` (no primer) |
| Access off (`accessOff`) | `.openSettings` | deep-link to iOS Settings via `UIApplication.openSettingsURLString` |
| `unavailable` / `loading` | `.none` | do nothing |

**Access-off deep-link choice:** iOS provides no public URL straight to
*Settings > Privacy > Health > FitLog*; `openSettingsURLString` (FitLog's own Settings
page) is the closest clean entry point, chosen over doing nothing so the tap is useful and
not jarring. The guidance line stays on the card regardless.

### Future score / verdict slots

The two placeholders reserve where the **composite readiness score** (a headline above the
signals) and the **LLM verdict** will land — both future phases (see [[roadmap]]), both
ABOVE the raw signals, never replacing them.

## Stage 5 — Settings "Apple Health" card (entry point)

A second entry point in Settings, a new **"APPLE HEALTH"** card inserted **between the
PROFILE and DATA cards** (it relates most closely to Profile's Body Weight), built with
the existing `settingsCard(header:)` helper so it matches the other cards. It is a UI
entry point over the auth from Stages 1–4 — **no new query logic, no re-implemented auth,
no per-signal toggles**.

### Shared state + shared primer + shared copy (the reuse)

- **State:** both the Today card and this Settings card read the SAME
  `HealthKitManager.accessState` (`ReadinessAccessState`), derived once on the manager
  from the already-fetched `signals`. `ReadinessCardView` was refactored to use it too, so
  there is a single derivation.
- **Primer:** the "Connect" path presents the SAME `HealthPrimerView` (one shared primer,
  not a second copy).
- **Access-off copy:** the single `HealthCopy.accessOffGuidance` string is used **verbatim
  in BOTH** the Today card and this Settings card (resolves the parked access-off copy
  item). It names the real toggle path: *"Settings > Privacy & Security > Health > FitLog."*

### Per-state content

- **`notConnected`** → a "Connect Apple Health" row → opens the shared primer.
- **`connected`** → a "Connected — used for readiness" row that is a `NavigationLink` to
  the Stage 4 `ReadinessDetailView` (clean reuse: Settings is already in a NavigationStack).
- **`accessOff`** → a "Health access is off" row: the shared guidance line (with the path
  directions) PLUS a tap that deep-links to iOS Settings (`openSettingsURLString`).
- **`loading`** → a brief "Reading Health…" row; **`unavailable`** → a neutral
  "Apple Health isn't available on this device." line.

Settings refreshes readiness on appear and after the primer dismisses (reusing
`health.refresh()`), so the card reflects the current state. Icon is `heart.text.square`
(consistent with the card/primer; the feature is real — Icons rule satisfied).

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

- **Stage 3 — DONE (2026-07-26):** the front-triad card on Today ships
  (`ReadinessCardView`); direction/presentation + the four access states + the
  denied-access guidance line are built. First device sign-off of real Health reads
  is now required (see the deferred cleanup-gate ledger for the pristine first-run
  Deny check; live-read checks noted in the Stage 3 decisions entry).
- **Stage 4 — DONE (2026-07-26):** the Readiness detail screen (triad + show-more,
  all nine signals), the primer-once card routing fix, and the shared "Xh Ym" duration
  formatter. Future score/verdict placeholder slots are in place.
- **Stage 5 — DONE (2026-07-27):** the Settings "Apple Health" card (entry point) ships —
  per-access-state (Connect / Connected → detail / access-off → Settings deep-link),
  reusing the shared `accessState`, the shared primer, and the shared access-off copy.
- **Future phase — readiness score (composite):** blend sleep + HRV + resting-HR
  into one headline shown ABOVE the raw signals (never replacing them); publish
  the formula in-app (viewable under Show more). See [[roadmap]].
- **Future phase — LLM readiness verdict:** an agent that reads all pulled Health
  signals and gives a plain-language pre-training verdict; a placeholder card
  ships where it will land. Part of the Phase 5 agent layer. See [[roadmap]].
- **Agent-native seam:** `HealthKitManager` is the single callable interface for
  Health data, so the Phase 5 agent layer can consume readings through it rather
  than requiring a retrofit.

### KNOWN ISSUE — wrist temperature reads empty (DEFERRED; cause REOPENED 2026-10-10)

- **Symptom:** the readiness card/detail shows no wrist-temperature value.
- **Current status — cause REOPENED (2026-10-10):** the operator's Apple Health export holds **wrist-temperature samples**, so the data exists; FitLog's count of 0
  therefore comes from **its own query or its permission**, not from Health. The 2026-07-27
  conclusion below ("external to FitLog's code") no longer holds. Tracked in
  `docs/roadmap.md` (Phase 2 item c).
- **Confirmed via a DEBUG probe (commit `ac11c55`) on a real iPhone + Apple Watch:**
  - A direct `HKSampleQuery` over 90 days returned **COUNT = 0** for
    `appleSleepingWristTemperature`, while the IDENTICAL query for `restingHeartRate`
    (the control) returned **90 real samples**. Same code path → this is **NOT a FitLog
    query bug**.
  - `authorizationStatus(for:)` is **uninformative** here: it reports SHARE/write status
    (we never write), returning `sharingDenied` for ALL types — including the
    working resting-HR — so it can neither confirm nor deny READ access. **Ignore it.**
  - Raw nightly wrist-temperature readings ARE present and viewable in the Apple Health
    app. So the data exists; it simply is not reaching FitLog.
- **Earlier conclusion (2026-07-27; superseded 2026-10-10 — see "Current status" above):** a
  **READ-ACCESS / availability issue for the `appleSleepingWristTemperature` type
  specifically, external to FitLog's code** — NOT missing data and NOT a query bug.
- **Future investigation starting points (when revisited):**
  - Verify `appleSleepingWristTemperature` was in the read set at the **FIRST**
    `requestAuthorization` call — a type added to the set *after* the initial auth may not
    be effectively granted even if its Settings toggle now appears ON.
  - Try a **clean reinstall + fresh authorization** to clear any stale/partial read grant
    — **only AFTER a JSON data export** (data-safety rule). Can be combined with the
    already-deferred pristine first-run test below.
- **Current UX:** the honest neutral empty-state copy ("No data. Needs Apple Watch and
  this type on in Settings > Health.") **stays as-is.** NOTE: even this wording cannot
  fully explain THIS case (watch present, data present, toggle on) — it remains the best
  honest copy until the read-access cause is resolved.

### UI polish — DEFERRED (later polish pass)

- **Primer flashes on Deny.** On tapping **Don't Allow** on the system Health sheet, the
  primer ("Connect Apple Health / Continue / Not Now") briefly **re-appears for a split
  second** during the transition before landing on Today. **Cosmetic only** — no crash,
  correct final state (Today with the honest denied state). Likely a view-dismissal /
  transition-timing issue on the primer (`HealthPrimerView` dismissal ordering after the
  async authorization call). **Deferred to a later UI-polish pass.**

### Deferred to the Phase 2 end-of-phase cleanup gate (NOT the build stages)

These are scheduled for a **single Phase 2 end-of-phase cleanup gate** — do NOT fix
them during the HealthKit build stages. The full deferred-items ledger (including two
cross-cutting items) lives in `docs/decisions.md` (2026-07-26 cleanup-gate entry).

- **Pristine first-run Deny test — ✅ DONE (2026-07-27).** Verified on a **fresh Simulator
  install (iPhone 17)**: tapping **Don't Allow** on the system Health sheet the very first
  time returns to Today **cleanly — no crash**, and the honest denied/guidance state is
  shown with **no fabricated data**. The parked deny-path concern is closed.
- **Remove the temporary DEBUG wrist-temp probe (commit `ac11c55`) — ✅ DONE (2026-07-27).**
  The `#if DEBUG` block in `HealthKitManager.swift` (`runWristTempDiagnostic` + `authName`
  + `directSampleProbe`) and its `.task` trigger in `ReadinessDetailView.swift` were
  removed cleanly; production fetch/state/copy untouched. The **KNOWN ISSUE finding above
  is retained**; the probe is recoverable from git history at `ac11c55` if the
  investigation resumes.
- Also in the same cleanup gate (tracked in decisions.md, now CLOSED): ~~route the logger's
  live input echo through `SetFormatting`~~ (✅ 2026-07-27, see [[logger]]); ~~refresh the
  stale committed screenshots~~ (✅ 2026-07-27 for the 5 testable screens
  logger/history/progress/analytics/settings). ~~**Residual:** the HealthKit CONNECTED-state
  shots (`home` readiness card + a `readiness/` folder) need real Health data~~ (✅ 2026-10-10 — captured
  by hand on the operator's phone: `screenshots/home/home-06-readiness-connected-dark.png` and
  `screenshots/readiness/readiness-01-detail-connected-dark.png`).

## Changelog

- 2026-07-27 — **Removed the temporary DEBUG wrist-temp probe** (cleanup): deleted the
  `#if DEBUG` `runWristTempDiagnostic`/`authName`/`directSampleProbe` block from
  `HealthKitManager.swift` and its `.task` trigger from `ReadinessDetailView.swift`.
  Production fetch/state/copy untouched. The KNOWN ISSUE finding stays in Open items;
  the probe is recoverable from git history at `ac11c55`.
- 2026-07-27 — **Stage 5 shipped** (v2 Phase 2): the Settings "Apple Health" card, a
  second entry point inserted between the Profile and Data cards. Per-access-state:
  Connect (shared primer) / Connected (→ Stage 4 detail via NavigationLink) / access-off
  (shared guidance + iOS Settings deep-link) / loading / unavailable. Extracted the
  card-level state into a shared `HealthKitManager.accessState` (`ReadinessAccessState`)
  now used by BOTH the Today card and Settings (ReadinessCardView refactored to it), and a
  shared `HealthCopy.accessOffGuidance` string used verbatim in both (finalized to
  "Privacy & Security", resolving the parked copy item). No new query logic, no
  re-implemented auth, no per-signal toggles. Read-only, no schema. Unit baseline 168
  (no new unit tests — UI entry point).
- 2026-07-27 — **Wrist-temp / empty-read fixes** (v2 Phase 2, post-Stage-4): surfaced the
  previously-swallowed error on both HealthKit queries (daily-history + sleep); replaced
  the over-confident state-4 "Needs Apple Watch." copy with honest, Settings-pointing
  wording (empty reads are ambiguous); moved the `.lastNight`/`.yesterday` latest-lookup
  into a pure, tested `ReadinessLogic.latest` and broadened `.lastNight` to the most
  recent sample within 36 h (fixes overnight samples bucketed to yesterday reading as
  "no reading last night"; sleep already handled overnight via its noon-anchored window,
  unchanged). Wrist-temp root cause NOT found in code (identical path to working discrete
  signals) → fetch left unchanged, diagnosis deferred to the surfaced error. +6
  `ReadinessLogicTests` (latest-window); unit baseline 162 → 168. Read-only, no schema.
- 2026-07-26 — **Stage 4 shipped** (v2 Phase 2): the Readiness detail screen +
  card-routing fix + duration formatting. New `ReadinessDetailView` (score + verdict
  placeholder slots above; triad; show-more signals). New shared
  `ReadinessPresentation.swift` (per-signal direction incl. the **contextual/neutral**
  carve-out for load + steps; **wrist-temperature absolute** handling to avoid
  double-baselining; the shared **"Xh Ym"** duration formatter for value AND baseline,
  on card + detail — fixes sleep's old "7.8h"; the shared `ReadinessRow`). Card tap now
  branches on access state (`ReadinessCardTapIntent`): first-connect → primer (once),
  granted → detail, access-off → iOS Settings deep-link — resolving the Stage 3 interim.
  Read-only, nothing persisted, no schema change. No new unit tests (UI stage); device
  sign-off required for real reads/routing.
- 2026-07-26 — **Stage 3 shipped** (v2 Phase 2): the readiness triad card on Today.
  `ReadinessCardView` replaces the placeholder — front triad (sleep/HRV/resting HR)
  driven by the `@Observable` manager; per-signal direction as PRESENTATION (sleep &
  HRV higher-better, resting HR lower-better; honest arrow + subtle green/orange cue);
  the four per-signal states; access states (not-connected → primer / loading /
  granted → triad / denied → Settings-guidance line). Added `hasRequestedAuthorization`
  (a UserDefaults app-state bit, not a reading) + the empty-across-history =
  no-access heuristic (both because iOS hides read grants). Card taps through with a
  `TODO(Stage 4)` detail-screen seam. Icon transitioned hourglass → `heart.text.square`
  (feature is real now). Read-only, nothing persisted, no schema change. No new unit
  tests (UI stage); device sign-off required for real reads.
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
