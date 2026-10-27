# HealthKit & readiness

Apple Health integration and the pre-training readiness view: FitLog reads recovery and load signals from Health,
read-only and never stored, and shows them raw — a card on Today and a Readiness detail screen — against each
signal's own recent "usual".

## Scope

**Owns:** `HealthKitManager` (the read set, authorization, the fetch layer, `refresh()` and its one-at-a-time guard
`RefreshGate`, `deviations`, `accessState`); the pure logic in `Utilities/Readiness.swift` (`ReadinessLogic`: windows,
the current reading (`currentReading`), the sleep day and its asleep union, the night values (`nightValue`,
`nightHistory`), wrist temperature by sleep day (`sleepDayHistory`), the no-sleep case (`needsSleepTracking`), waiting
(`isWaiting`), the shared baseline window (`baselineWindow`), the baseline, the spread and each
signal's deviation (`spread`, `deviation(from:history:asOf:calendar:)`, `SignalDeviation`), the four states; the signal
metadata — polarity (`ReadinessPolarity`), spread floor — and state-4 copy); the presentation layer
(`ReadinessPresentation.swift`: the arrow tint `ReadinessArrowTint`, the duration formatter, `ReadinessRow`,
`HealthCopy`); Today's foreground refresh; the Today readiness card (`ReadinessCardView`) and its tap routing; the
Readiness detail screen (`ReadinessDetailView`) and its Sleep ⓘ (`SleepCountingExplanation`); the Health primer
(`HealthPrimerView`); the Settings "Apple Health" card's per-state content; the HealthKit entitlement and usage string;
and the readiness UI-test fixture (`-uitestReadinessFixture`). `HealthKitManager` is the single interface for Health
data, so the agent layer can read Health through it rather than needing a retrofit.

**Does not own** (each is a pointer, never restated here):
- Where the "Apple Health" card sits among the Settings cards → `docs/features/settings-export.md` "The Settings
  screen".
- That every `-uitest…` launch argument works only in DEBUG simulator builds → `docs/security.md` (threat model).
- Real-device checks of Health values → `docs/device-signoff.md`.
- Coach's future Apple Health tools (Phase 5.4) → `docs/roadmap.md`; the agent layer → `docs/features/agent-layer.md`.
- Training load (`Utilities/TrainingLoad.swift`, `WorkoutRepository.loadSetRows`) → `docs/metrics.md` "Training load".
- The icon rules the card and placeholders follow → CLAUDE.md Conventions ("Icons").

## Locked decisions

No autonomous process may change these; escalate to the human. Numbered HK1, HK2…; a number is never reused. Each
rule's text is quoted exactly — wording, spacing and line layout — from the original doc
(`docs/archive/features/healthkit-2026-10-14.md`); HK1–HK9 match its old #1–#9. A lock's bold label replaces its own
leading list marker, and any list inside it is kept byte-exact. Each lock's status was checked against the code on
2026-10-14; an amended rule shows its new wording with the original quoted beneath it.

### The design

**HK1**

**LOCKED — raw signals, NO score (Option A).** Readiness shows the raw Health
   signals and lets the user read their own state. No composite score, no verdict
   in this design. WHY: a single number hides what drives it and invites false
   precision; the signals themselves are the honest, debuggable foundation.

*formerly #1 · decisions.md: 2026-07-26 — v2 Phase 2 HealthKit Stage 1: readiness = signals (no score); plumbing + primer · status: TRUE*

**HK2**

**LOCKED — layered principle.** Raw signals are the foundation and **always
   stay visible**. Any future readiness score or LLM verdict is a layer ABOVE
   them (a headline), **never a replacement** and never hiding the raw signals.

*formerly #2 · decisions.md: 2026-07-26 — v2 Phase 2 HealthKit Stage 1: readiness = signals (no score); plumbing + primer · status: TRUE*

**HK3**

**LOCKED — read-only, no storage, no schema.** FitLog requests READ access
   only (`toShare: []`), never writes back to HealthKit, and **never persists any
   Health reading** in SwiftData or UserDefaults. No `@Model`, field, or table is
   added for readiness. WHY: Health owns the data and already keeps its own
   history; a second copy would only drift. Because nothing is stored, there is
   no migration.

*formerly #3 · decisions.md: 2026-07-26 — v2 Phase 2 HealthKit Stage 1: readiness = signals (no score); plumbing + primer · status: TRUE*

**HK4**

**LOCKED — no `NSHealthUpdateUsageDescription`.** The app never writes/shares
   to HealthKit, so the update (write) usage key is deliberately absent; only
   `NSHealthShareUsageDescription` (read) is set.

*formerly #4 · decisions.md: 2026-07-26 — v2 Phase 2 HealthKit Stage 1: readiness = signals (no score); plumbing + primer · status: TRUE*

**HK5**

**LOCKED — front triad.** The first-shown signals are **sleep last night, HRV,
   resting heart rate** — in that order.

*formerly #5 · decisions.md: 2026-07-26 — v2 Phase 2 HealthKit Stage 1: readiness = signals (no score); plumbing + primer · status: TRUE*

**HK6** *(Amended 2026-10-25, operator-approved; original kept below.)*

**LOCKED — baseline = trailing 60-day rolling window, median, 14-day floor.**
   Compare each signal to the median of the trailing 60 days, and to its spread — the
   median absolute deviation, scaled by 1.4826 — over the same days; require ≥14 days of
   data or show "no baseline yet." WHY: median resists outliers; 60 days tracks
   current fitness; the 14-day floor stops a misleading baseline from too little
   data.

Original, verbatim:

> **LOCKED — baseline = trailing 60-day rolling window, median, 14-day floor.**
>    Compare each signal to the median of the trailing 60 days; require ≥14 days of
>    data or show "no baseline yet." WHY: median resists outliers; 60 days tracks
>    current fitness; the 14-day floor stops a misleading baseline from too little
>    data.

*formerly #6 · decisions.md: 2026-07-26 — v2 Phase 2 HealthKit Stage 1: readiness = signals (no score); plumbing + primer; 2026-07-26 — v2 Phase 2 HealthKit Stage 2: reads + baseline engine (fetch/logic split, no UI) · amended 2026-10-25 by operator decision (the spread added, Phase 5.4 slice 1) · status: TRUE (as amended)*

**HK7** *(Amended 2026-10-27, operator-approved; original kept below.)*

**LOCKED — four missing-data states; never blank, never a fake zero:**
   (1) value + baseline (normal);
   (2) value present, **no baseline yet** (< 14 days of history);
   (3) no reading last night — the signal has readings in its history, but none for the
   current night;
   (4) signal unavailable — no reading of that signal in the 60-day history. For HRV,
   respiratory rate and blood oxygen, a reading is a night's value (HK14).
   A missing reading is NEVER shown as 0.

Before this amendment (as amended 2026-10-14), verbatim:

> **LOCKED — four missing-data states; never blank, never a fake zero:**
>    (1) value + baseline (normal);
>    (2) value present, **no baseline yet** (< 14 days of history);
>    (3) signal exists in history but **no reading last night** → a muted
>    "— no reading last night";
>    (4) no sample of that type in the 60-day lookback — the device may not produce it,
>    or the type isn't switched on → one quiet explanatory line; today's copy:
>    "No data. Needs Apple Watch and this type on in Settings > Health." — for sleep,
>    "No sleep data yet. Track sleep with Apple Watch or bedtime on iPhone." — for steps,
>    "No step data yet."
>    A missing reading is NEVER shown as 0.

Original, verbatim:

> **LOCKED — four missing-data states; never blank, never a fake zero:**
>    (1) value + baseline (normal);
>    (2) value present, **no baseline yet** (< 14 days of history);
>    (3) signal exists in history but **no reading last night** → a muted
>    "— no reading last night";
>    (4) device cannot produce the signal at all → one quiet explanatory line.
>    A missing reading is NEVER shown as 0.

*formerly #7 · decisions.md: 2026-07-26 — v2 Phase 2 HealthKit Stage 1: readiness = signals (no score); plumbing + primer; 2026-07-27 — HealthKit: honest empty-state copy + overnight window + surfaced errors (wrist-temp) · amended 2026-10-14 by operator decision (wording only) · amended 2026-10-27 by operator decision (states 3 and 4 reworded: a reading of HRV, respiratory rate or blood oxygen is a night's value, HK14 — Phase 5.4 slice 2a) · status: TRUE (as amended)*

**HK8** *(Amended 2026-10-14, operator-approved; original kept below.)*

**LOCKED — location: Today card → Readiness detail screen.** The readiness
   entry point is a Today card; tapping through opens a dedicated detail screen, which
   also opens from Settings' "Connected" row (the "Apple Health" card). Readiness is
   not a top-level tab.

Original, verbatim:

> **LOCKED — location: Today card → Readiness detail screen.** The readiness
>    entry point is a Today card (replacing the placeholder); tapping through opens
>    a dedicated detail screen. Readiness is not a top-level tab.

*formerly #8 · decisions.md: 2026-07-26 — v2 Phase 2 HealthKit Stage 1: readiness = signals (no score); plumbing + primer; 2026-07-27 — v2 Phase 2 HealthKit Stage 5: Settings "Apple Health" card (entry point) · amended 2026-10-14 by operator decision (wording only) · status: TRUE (as amended)*

**HK9** *(Amended 2026-10-14, operator-approved; original kept below.)*

**LOCKED — permission is primer-then-sheet.** OUR primer screen explains why
   we ask FIRST; only its Continue triggers the system Health sheet. Never present
   the system sheet cold. The full read-set is requested at once. A back-out
   (Cancel / Not Now) returns to wherever the primer was opened from — Today or
   Settings — with nothing changed, and a denial is handled gracefully.

Original, verbatim:

> **LOCKED — permission is primer-then-sheet.** OUR primer screen explains why
>    we ask FIRST; only its Continue triggers the system Health sheet. Never present
>    the system sheet cold. The full read-set is requested at once. A back-out
>    (Cancel / Not Now) returns to Today with nothing changed, and a denial is
>    handled gracefully.

*formerly #9 · decisions.md: 2026-07-26 — v2 Phase 2 HealthKit Stage 1: readiness = signals (no score); plumbing + primer · amended 2026-10-14 by operator decision (wording only) · status: TRUE (as amended)*

### Reading Health

**HK10**

**FETCH / LOGIC split (LOCKED):** the FETCH layer (`HealthKitManager`) does device-only
HealthKit queries and returns raw samples / reduced values; the LOGIC layer
(`ReadinessLogic`, no HealthKit import) does the baseline math + state selection so it
is unit-testable without a live Health store. No baseline/state logic lives in the
FETCH layer.

*formerly "Stage 2" — FETCH / LOGIC split (LOCKED) · decisions.md: 2026-07-26 — v2 Phase 2 HealthKit Stage 2: reads + baseline engine (fetch/logic split, no UI) · status: TRUE*

**HK11**

**Sleep = all asleep time in the SLEEP DAY** (LOCKED rule): the sleep day for date D runs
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

*formerly "Stage 2" — Sleep = all asleep time in the SLEEP DAY (LOCKED rule) · decisions.md: 2026-07-26 — v2 Phase 2 HealthKit Stage 2: reads + baseline engine (fetch/logic split, no UI); 2026-10-10 — Sleep counting: all asleep time in a 6 PM-to-6 PM sleep day, and 'usual' counted the same way (the amendment; its wording above is kept exactly as the original doc had it) · status: TRUE*

**HK12**

**nil-vs-zero (LOCKED):** `latest` is a `ReadingSample?`; a value of **0** (e.g. 0
exercise minutes) is a real, present reading → state 1/2, never state 3. Only a genuine
`nil` (no sample) is a missing reading.

*formerly "Stage 2" — nil-vs-zero (LOCKED) · decisions.md: 2026-07-26 — v2 Phase 2 HealthKit Stage 2: reads + baseline engine (fetch/logic split, no UI) · status: TRUE*

**HK14** *(New lock 2026-10-26, operator-approved.)*

For HRV, respiratory rate and blood oxygen, a night's value is the average of that night's readings taken while
asleep; a night with no sleep tracked has no reading. Resting heart rate is Apple's value for the waking day. 'Last
night' always means the current sleep day — never yesterday's figure.

### Access

**HK13**

**Denied-access heuristic (LOCKED — confirmed):** since read grants are invisible, the
card treats *"asked, refreshed, and EVERY triad signal is `signalUnavailable` across the
60-day lookback"* as the practical signal of no access, and shows the guidance line
instead of three empty rows. **Trade-off (documented):** a genuinely granted but
data-less device (no watch, no sleep tracking, brand-new) would also show the guidance
line — accepted as the honest, non-misleading default.

*formerly "Stage 3" — Denied-access heuristic (LOCKED — confirmed) · decisions.md: 2026-07-26 — v2 Phase 2 HealthKit Stage 3: readiness triad card on Today · status: TRUE (the Settings card reads the same derivation, `HealthKitManager.accessState`)*

## Current behaviour

### What the user sees
- **Today's readiness card** (`ReadinessCardView`, header "Readiness" with `heart.text.square`) shows the front triad —
  sleep, HRV, resting heart rate (HK5) — or, by access state: "Connect Apple Health to see how recovered you are before
  training." (not asked), "Reading Health…" (asked, first refresh not done), the access-off guidance line, or "Apple
  Health isn't available on this device.". The whole card is one tap target (routing below).
- **The Readiness detail screen** (`ReadinessDetailView`, title "Readiness"), top to bottom: a Readiness Score
  placeholder and a Readiness Verdict placeholder (each `hourglass` + "Coming later", no number — HK1, HK2); the
  "Readiness" section (the triad); the "More signals" section (respiratory rate, wrist temperature, active energy,
  exercise time, blood oxygen, steps).
- **The primer** (`HealthPrimerView`): "Connect Apple Health", why FitLog reads Health, **Continue** (→ the system
  Health sheet), **Not Now** and **Cancel** (both just dismiss). With Health unavailable, Continue shows "Health
  Unavailable" — "This device can't provide Apple Health data." — and dismisses (HK9).
- **Settings' "Apple Health" card**, by `accessState`: not connected → "Connect Apple Health" · "Read sleep, HRV, and
  heart rate for readiness." (the same primer); connected → "Connected" · "Used for readiness.", a `NavigationLink` to
  the detail screen; access off → "Health access is
  off", the guidance line, and "Open Settings" (FitLog's page in iOS Settings); loading → "Reading Health…";
  unavailable → "Apple Health isn't available on this device.". It is an entry point over the same authorization and
  state — no query logic of its own, and no per-signal toggles.
- **The access-off guidance**, the single string `HealthCopy.accessOffGuidance`, used verbatim on the card and in
  Settings: "Health access is off. Turn it on in Settings > Privacy & Security > Health > FitLog."

Files: `Views/ReadinessCardView.swift`, `Views/ReadinessDetailView.swift`, `Views/HealthPrimerView.swift`,
`Views/SettingsView.swift` (`healthSection`), `Views/ReadinessPresentation.swift` (`HealthCopy`),
`Views/TodayView.swift`.

### Reading Health
- **Authorization.** `requestAuthorization()` throws `.notAvailable` when `HKHealthStore.isHealthDataAvailable()` is
  false; otherwise it calls `requestAuthorization(toShare: [], read: readTypes)` — read-only, the whole read set in one
  prompt — then sets `hasRequestedAuthorization` and the UserDefaults bit `hasRequestedHealthAuth` (app state, not a
  Health reading). iOS never reveals a per-type READ grant, so completion is not treated as "granted".
- **The read set**: sleep analysis plus eight quantity types —

| Signal | HK identifier | Unit | Daily value | Window |
| --- | --- | --- | --- | --- |
| Sleep | `sleepAnalysis` (asleepUnspecified, Core, Deep, REM) | hours | the sleep day's asleep union (HK11) | last night |
| HRV | `heartRateVariabilitySDNN` | ms | the mean of the raw samples taken while asleep in the sleep day (HK14) | last night (today's sleep day) |
| Resting HR | `restingHeartRate` | bpm | Apple's daily value (the calendar day's average) (HK14) | the waking day |
| Respiratory rate | `respiratoryRate` | br/min | the mean of the raw samples taken while asleep in the sleep day (HK14) | last night (today's sleep day) |
| Wrist temperature | `appleSleepingWristTemperature` | °C | the mean of the raw samples whose start lies in the sleep day | last night (today's sleep day) |
| Active energy | `activeEnergyBurned` | kcal | sum | yesterday |
| Exercise time | `appleExerciseTime` | min | sum | yesterday |
| Blood oxygen | `oxygenSaturation` | % (Health's 0–1 fraction × 100) | the mean of the raw samples taken while asleep in the sleep day (HK14) | last night (today's sleep day) |
| Steps | `stepCount` | steps | sum | yesterday |

- **The fetch layer** (HK10): `fetchAsleepSegments` runs ONE `HKSampleQuery` for asleep segments from
  `sleepFetchStart` (24 hours before the first history sleep day's 6 PM start — the query filters on START date) to
  now, shared by sleep and the three night signals; `fetchRawSamples` runs an `HKSampleQuery` per night signal (HRV,
  respiratory rate, blood oxygen) and for wrist temperature over the same window, one `RawSample` per Health sample,
  dated at its START date, in the signal's unit; `fetchDailyHistory` runs one `HKStatisticsCollectionQuery` for each
  of resting heart rate and the three load signals over the trailing 60 days, in midnight-to-midnight daily buckets
  (`.cumulativeSum` for the three sums, `.discreteAverage` otherwise), each value dated at its day's start. The read
  set is unchanged, so there is no new permission prompt. A query error is logged (`[FitLog][HealthKit] … query
  error`), never shown; an empty result reads as no data.
- **The current reading** (`ReadinessLogic.currentReading`, pure — the one selector `refresh()` uses; it reads
  `latest` over the signal's window). "Last night" always means the current sleep day, never yesterday's figure
  (HK14): for sleep, HRV, respiratory rate, blood oxygen and wrist temperature it is the history point of TODAY's
  sleep day (dated at today's start); for resting heart rate, the daily point dated on today's calendar day — Apple's
  value for the waking day, the average of the resting-HR samples whose START falls between midnight and now; no
  point for today → nil, never yesterday's. There is no lookback: a point dated yesterday is the prior night. The
  three load signals read yesterday — the previous full calendar day's value.
- **Refresh.** `refresh()` builds one `SignalDisplayState` per signal and, on each, one `SignalDeviation` from the same
  history, and sets `signals`, `deviations` and `lastRefreshed`; nothing is persisted (HK3). No view reads
  `deviations` but the arrow tint (below); without Health it is empty. It runs when Today appears, when Today's app
  returns to the foreground (`scenePhase` becomes `.active`), and when its primer closes; when Settings appears and
  when its primer closes; and when the detail screen appears — each only once Health is available and has been asked.
  Only one refresh runs at a time, and a newer request is never dropped (`RefreshGate`): a call that arrives while
  another is still running returns at once, and once that run ends the refresh runs ONCE more, as of a fresh `Date()`
  — several calls during one run coalesce into that one re-run. So a refresh suspended overnight can't leave
  yesterday's night on screen as "last night" after the morning's foreground refresh arrived during it. The clock is
  the gate's (`refresh()` takes no `asOf`).

The `com.apple.developer.healthkit` entitlement is in both `FitLog/FitLog.entitlements` (Release) and
`FitLog/FitLogDebug.entitlements` (Debug). For the simulator it embeds through Xcode's `*-Simulated.xcent`
(`__TEXT __entitlements`); the `codesign` blob is empty under the ad-hoc "Sign to Run Locally" identity — expected,
not a misconfiguration. The read usage string is the build setting `INFOPLIST_KEY_NSHealthShareUsageDescription` (HK4).
Files: `Utilities/HealthKitManager.swift`, `Utilities/Readiness.swift`, `FitLog/FitLog.entitlements`,
`FitLog/FitLogDebug.entitlements`.

### Sleep
"Last night" is all asleep time in today's sleep day — 6 PM yesterday to 6 PM today, wall clock in the device's time
zone — clipped to the day and to now, merged into a union so overlapping readings never count twice (HK11;
`sleepDayBounds`, `asleepSeconds`, `sleepDayAsleepHours`, `lastNightAsleepHours`). No asleep time → nil, never 0.
"Usual" uses the same figure: `sleepHistory` gives one point per sleep day across the 60-day window, dated at the day
the user woke, skipping days with no sleep; today's sleep day, up to now, is part of its own history. Apple's Health
app processes sleep in a way Apple does not publish, so its displayed total can differ from FitLog's by a minute or
two (FitLog's figure is the exact asleep time in the samples
Health shares). The merged intervals are one function, `asleepUnion` (`sleepDayAsleepUnion` for a sleep day, up to
now); `asleepSeconds` is its length, and the night values reuse it.

### Night values (HRV, respiratory rate, blood oxygen)
A night's value is the MEAN of the raw samples taken while asleep (HK14; `nightValue`): those whose date (a sample's
START) lies inside the asleep union of that sleep day, up to now — an interval holds its start, not its end. A
reading in the evening before sleep, in an awake gap or after waking is left out. A sleep day with no sleep tracked
has no reading, and so does a night with no sample inside its union: nil, never 0. `nightHistory` gives one point per
sleep day across the 60-day window, dated as `sleepHistory` dates it (the start of the day the user woke, so a
daylight-saving change can't shift it), skipping nights with no reading; today's sleep day is included, and its
point is "last night" (`currentReading`). So before the Watch syncs, "last night" is NO reading — never yesterday's
night. The baseline is the median of these per-night values (HK6).

### Wrist temperature by sleep day
Wrist temperature is dated by SLEEP DAY, like the night signals, so "last night" is the current sleep day only
(HK14; `sleepDayHistory`). Apple's sleeping wrist temperature is one sample per sleep session, spanning it (Apple's
model of the type — not yet seen in FitLog's own read, which is empty; Known issues). A sample counts for the
6 PM-to-6 PM sleep day its START lies in (the day holds its start, not its end), up to now: a session starting at
11:30 PM and one starting at 12:20 AM both land in the sleep day the user woke on. Each sleep day's value is the mean
of its samples (one, normally), dated at the waking day's start; days with no sample are skipped. It is not limited
to the asleep union, since the session can start before the first asleep segment. Today's point is "last night"; the
prior night's never is, however recent.

### Waiting for last night's data
`ReadinessLogic.isWaiting` (pure, the injected clock and calendar; no screen reads it yet — the card, in the rest of Phase 5.4
slice 2): a
core signal — sleep, HRV, resting heart rate (`waitingSignals`) — is WAITING when it has no reading in today's sleep
day (display state 3), its most recent reading is from the PREVIOUS sleep day, and it is before 12:00 noon local time
(`waitingCutoffHour`); otherwise a state-3 signal is "no reading last night". The four display states (HK7) are
unchanged: waiting is a card-level outcome built on state 3.

### Baseline and the four states
`ReadinessLogic.baseline` takes the trailing 60 days of history (`baselineWindowDays`), needs at least 14 DISTINCT
calendar days (`baselineMinimumDays`), and returns their median (an even count → the mean of the middle two); under the
floor → nil, and the value still shows (HK6). The in-window values come from ONE filter, `baselineWindow`, which the
spread shares. `displayState` picks one of four states (HK7, HK12): `valueWithBaseline`;
`valueNoBaseline`; `noReadingLastNight` (no current reading, but history exists); `signalUnavailable` (no current
reading and no history over the lookback — which can mean the device can't produce the signal, the type is off for
FitLog, or the query failed). A 0 is a real reading. `SignalDisplayState` carries the value, unit, baseline (only in
state 1), distinct sample days, state and last reading date; the signal's polarity and its deviation from usual live
beside it, below.

**Deviation from usual** (Phase 5.4 slice 1; no screen reads it yet). `ReadinessLogic.spread` is the robust spread over
the SAME in-window values and 14-day floor as the baseline: the median absolute deviation × 1.4826
(`madToStandardDeviation`), never below the signal's `spreadFloor`, at its measurement resolution — sleep 1 minute
(1/60 h), HRV 0.02 on the ln scale (about 1 ms at a 50 ms usual), resting heart rate 1 bpm, respiratory rate
0.5 br/min, wrist temperature 0.1 °C, active energy 1 kcal, exercise time 1 min, blood oxygen 0.5 %, steps 1 step;
nil under the floor or when not finite (HK6). HRV's spread and distance are computed on ln(value), each value raised to
at least 1 ms first (`hrvLogInputFloorMs`, so a 0 has a logarithm); its baseline is the median, unchanged.
`deviation(from:history:asOf:calendar:)` is built ON a display state, so the two never disagree: state 1 → `.measured`,
with the state's own value and baseline, the spread, the signed delta in the signal's unit, the percent of usual (nil for
wrist temperature, whose °C has no true zero, and for a baseline of 0 or less) and the standardized distance —
(value − baseline) ÷ spread, signed robust standard deviations; state 2 → `.noBaseline(sampleDays:)`; state 3 →
`.noReading`; state 4 → `.unavailable`; state 1 with a spread or distance that isn't finite → `.noSpread`, reached only by
a non-finite input, since every floor is positive. Every number is nil unless `.measured`. Today's reading is part of
its own baseline and spread, as in `displayState`. The engine returns the continuous distance; the single-day band —
1.0 robust SD — is one named constant, `singleDayDeviationBand`, which the arrow tint reads. Each signal's polarity
(`ReadinessSignal.polarity`): lower is worse — sleep, HRV, blood oxygen; higher is worse — resting heart rate; either way —
respiratory rate, wrist temperature; contextual — active energy, exercise time, steps.
State-4 copy (`SignalDisplayState.unavailableCopy`, which the rows read): a night signal — HRV, respiratory rate, blood
oxygen (`nightSignals`) — that HAS readings (a raw sample in the trailing 60 days) but no sleep tracked in its 60-day
history (no asleep time in any history sleep day) → "Needs sleep tracking on Apple Watch and Sleep on in Settings"
(`needsSleepTracking`, kept only in state 4; operator-approved wording, 2026-10-27 — the same case arises when
FitLog's Sleep access is off or the sleep read fails). Every other case keeps the signal's own copy
(`ReadinessSignal.unavailableCopy`): sleep → "No sleep data yet. Track sleep with Apple Watch or bedtime on iPhone.";
steps → "No step data yet."; every other signal → "No data. Needs Apple Watch and this type on in Settings > Health."

### How a row reads
`ReadinessRow` (card and detail) takes the signal's display state and its deviation (`HealthKitManager.deviations`):
state 1 → value, "· usual N" and a direction arrow; state 2 → the value only, no arrow; state 3 → "— no reading last
night", muted (`.secondary`); state 4 → its state-4 copy (`SignalDisplayState.unavailableCopy`), also muted. These are Health signals, not set or
load notation, so `SetFormatting` deliberately does not apply. The arrow shows the honest direction against "usual"
(none when equal); only its small glyph is tinted, and the tint follows the engine: `ReadinessArrowTint.of(deviation)`
is a pure function of the logic's polarity (`ReadinessSignal.polarity`, the one polarity table) and the
`SignalDeviation`. It is tinted ONLY when the deviation is measured and its distance lies beyond the single-day band
(more than 1.0 robust SD either side; the edge is inside the band); otherwise grey (`.secondary`):

| Signal | Polarity | Beyond the band, higher | Beyond the band, lower | Within the band |
| --- | --- | --- | --- | --- |
| Sleep, HRV, blood oxygen | lower is worse | green | orange | grey |
| Resting HR | higher is worse | orange | green | grey |
| Respiratory rate | either way | grey | grey | grey |
| Active energy, exercise time, steps | contextual | grey | grey | grey |
| Wrist temperature | either way, but shown absolute (`isAbsoluteOnly`) — no arrow | — | — | — |

Wrist temperature shows its absolute °C value labelled "(sleeping)", with no "usual" and no arrow
(`isAbsoluteOnly`): HealthKit exposes only the absolute value, not Apple Health's own deviation, so FitLog does not
layer a second baseline on it (the logic layer still computes one; it is not shown). The switch in
`ReadinessFormat.text` decides each signal's format: sleep and exercise time read as "7h 50m"
(`ReadinessFormat.duration`, rounded to the nearest minute, an empty part omitted — "8h", "45m"), for the value and
the "usual", with no unit appended. (`isDurationSignal` names the same two signals, but nothing reads it.) Any future signed value uses the real minus `−`.
Files: `Views/ReadinessPresentation.swift`.

### Access state and tap routing
`HealthKitManager.accessState`, derived once from the fetched `signals` and read by both the card and Settings:
unavailable (no Health on the device) → not connected (never asked) → loading (asked, not refreshed) → access off
(every triad signal is `signalUnavailable`, HK13) → connected. The card turns it into a `ReadinessCardTapIntent`:
not connected → `.connect` (the primer — its only path, so it appears once, before the first grant); connected →
`.openDetail` (`navigationDestination` to the detail screen); access off → `.openSettings`
(`UIApplication.openSettingsURLString`, the closest public entry point — iOS has no URL to the Health page itself);
loading or unavailable → `.none`.
Files: `Utilities/HealthKitManager.swift`, `Views/ReadinessCardView.swift`, `Views/TodayView.swift`.

### The Sleep ⓘ
The detail screen's Sleep row has an ⓘ (`info.circle`, accessibility label "How FitLog counts sleep", a 44 × 44 pt
target; the row itself has no action). Today's card has none — the whole card is one tap target. It opens
`SleepCountingExplanation`, a `.medium` sheet with a Done button, titled "How FitLog counts sleep", whose three
paragraphs explain HK11 in the operator-approved words (`docs/decisions.md` 2026-10-10, "The sleep explanation: an ⓘ
on the Readiness detail screen"). Change the rule and the text together.
Files: `Views/ReadinessDetailView.swift`, `Views/ReadinessPresentation.swift`.

### The readiness fixture
`-uitestReadinessFixture` (`UITestSeed`, DEBUG simulator builds only) makes `HealthKitManager` behave as connected in
memory and makes `refresh()` return `UITestSeed.readinessFixture`: SYNTHETIC histories — 30 days around each usual
(10 below, 10 at, 10 above it, a step apart; HRV's on the ln scale) plus the current reading — put through the same
pure logic as a real refresh (`currentReading`, `displayState`, `deviation(from:)`), so its display states AND
deviations are never hand-set and the arrows are real: sleep and resting heart rate lie beyond the band (green), HRV
and blood oxygen within it (grey), respiratory rate and the load signals are never tinted, and wrist temperature,
last read 3 days ago, is the one "no reading". No HealthKit call is made and nothing is written to UserDefaults. It
exists so the detail screen and its ⓘ can be captured; the simulator has no real Health data.
Files: `Utilities/UITestSeed.swift`, `Utilities/HealthKitManager.swift`.

### Screenshots
Connected-state shots need real Health data and were captured by hand on the operator's phone
(`screenshots/home/home-06-readiness-connected-dark.png`, `screenshots/readiness/readiness-01-detail-connected-dark.png`;
`screenshots/readiness/README.md`). The ⓘ shots come from `ReadinessScreenshotTests` with the fixture
(`readiness-02-detail-sleep-info-icon-dark.png`, `readiness-03-sleep-info-explanation-dark.png`). The primer has none.

## Rules for changing it

Each invariant and its guard. "NO GUARD" means nothing fails if it breaks.

- **The 60-day median baseline with its 14-distinct-day floor; the four states; a 0 is a reading** (HK6, HK7, HK12). →
  `ReadinessLogicTests` (median, floor, window, each state, nil-vs-zero).
- **The spread — MAD × 1.4826 over the same in-window values and 14-day floor as the baseline (one filter,
  `baselineWindow`), never below each signal's floor, HRV on ln** (HK6). → `ReadinessDeviationTests`
  (`testSpread_sharesTheBaselineWindowAndFloor`, `testSpreadFloor_bloodOxygenWithAMADOfZero_usesTheHalfPercentFloor`,
  `testSpreadFloors_perSignal`, `testHRV_spreadOnTheLogScale_medianUnchanged`).
- **A deviation is measured only in display state 1, built on that state; a 0 is a reading; the percent of usual is
  left out for wrist temperature** → `ReadinessDeviationTests` (`testDeviation_state1_…` to `testDeviation_state4_…`,
  `testDeviation_agreesWithItsDisplayState`, `testDeviation_zeroReading_isMeasured_neverMissing`,
  `testDeviation_nonFiniteReading_isNoSpread`, `testPercentOfUsual_nilForWristTemperature`).
- **Each signal's polarity; the single-day band and the MAD factor** → `ReadinessDeviationTests`
  (`testPolarity_everySignal`, `testConstants_bandAndMADFactor`).
- **`refresh()` fills `deviations` from the same history as `signals`, on each display state, and picks every
  current reading with `currentReading`** → NO GUARD (no test reaches `refresh()`, which needs a live Health store);
  keep the deviation built on the display state, never computed separately, and keep the selection in the pure
  `currentReading`.
- **A night's value is the mean of the samples taken while asleep, in the sleep day's union; a night with no sleep
  has no reading; the night history is dated at the waking day; resting heart rate reads the waking day; "last
  night" is never yesterday's figure** (HK14). → `ReadinessNightTests`
  (`testNightValue_samplesInsideTheAsleepUnionCount_outsideDoNot`, `testNightValue_theUnionHoldsItsStart_notItsEnd`,
  `testNightValue_aNightWithNoSleepTracked_hasNoReading`, `testNightValue_sleepButNoSampleWhileAsleep_hasNoReading`,
  `testNightHistory_datedAtTheWakingDay_acrossDaylightSaving`, `testCurrentReading_beforeTheWatchSyncs_isNotYesterdaysValue`,
  `testNightValues_lastNightNotSyncedYet_noReading_andWaiting`, `testCurrentReading_sleep_equalsLastNightAsleepHours`,
  `testCurrentReading_restingHeartRate_usesOnlyTheWakingDay`).
- **Wrist temperature by sleep day — the prior night never shows as last night, no lookback; yesterday = the
  previous calendar day; each signal's window** → `ReadinessNightTests`
  (`testCurrentReading_wristTemperature_bySleepDay_thePriorNightNeverShowsAsLastNight`,
  `testCurrentReading_loadSignals_readYesterday`), `ReadinessLogicTests` (`testLatest_…`,
  `testSignalMetadata_windowsAndWatchDependence`).
- **The state-4 copy: a night signal with readings but no sleep tracked → "Needs sleep tracking on Apple Watch and
  Sleep on in Settings"; every other case keeps its copy** → `ReadinessNightTests`
  (`testUnavailableCopy_nightSignalWithReadingsButNoSleep_needsSleepTracking`,
  `testUnavailableCopy_everyOtherStateFourCase_keepsItsCurrentCopy`). That `refresh()` passes the flag, and that the
  row reads `SignalDisplayState.unavailableCopy` → NO GUARD.
- **Waiting: a core signal in state 3, its last reading from the previous sleep day, before noon local time** →
  `ReadinessNightTests` (`testIsWaiting_beforeNoonVersusAfter`,
  `testIsWaiting_previousDayVersusOlderData_andOnlyTheCoreSignalsInState3`).
- **The arrow tint: the logic's polarity and deviation, tinted only beyond the band, either way and contextual grey**
  → `ReadinessNightTests` (`testArrowTint_everyPolarity_insideAndBeyondTheBand`, `testArrowTint_unmeasured_isNeutral`).
  That the rows pass each signal's own deviation → NO GUARD.
- **One refresh at a time; a call during a run is queued and runs once after it, with a fresh clock; several
  coalesce** → `ReadinessNightTests.testRefreshGate_aCallDuringARun_isQueued_andRunsOnceAfter_withTheLaterAsOf`
  (`RefreshGate`). That `refresh()` goes through the gate and takes its clock → NO GUARD (no test reaches
  `refresh()`).
- **Today refreshes when the app returns to the foreground** → NO GUARD (`TodayView`'s `scenePhase` observer; a real
  Watch batch arriving later is device-only).
- **The fixture's display states and deviations come from the logic** → `ReadinessNightTests.
  testReadinessFixture_deviationsComeFromTheLogic`.
- **The sleep day and its union, the history dated at the waking day, the fetch margin** (HK11). →
  `ReadinessLogicTests` (`testLastNightSleep_…`, `testSleepDayBounds_…`, `testSleepHistory_…`,
  `testSleepFetchStart_…`). Every date decision takes the injected clock and calendar.
- **The Sleep ⓘ opens "How FitLog counts sleep" from the detail screen** → `ReadinessScreenshotTests.
  testDetailSleepInfoIcon_andExplanation` (the label, the title and Done). The three paragraphs matching the approved
  text, and matching HK11 → NO GUARD; change the rule and the text together.
- **Read-only (`toShare: []`), nothing persisted, no update usage key** (HK3, HK4). → NO GUARD; keep `toShare` empty
  and add no `@Model`, field or UserDefaults key for a reading.
- **No baseline or state logic in the fetch layer** (HK10). → NO GUARD (structural); new logic goes in
  `ReadinessLogic`, where the tests reach it.
- **The access-state derivation, the tap routing and the signals' own state-4 copy** (HK13, HK5, HK9). → NO GUARD
  beyond the state-4 copy tests above; no test reads `accessState` or `ReadinessCardTapIntent`.
- **The fixture stays simulator-only and writes nothing** → NO GUARD beyond its `#if DEBUG && targetEnvironment(simulator)`
  condition (`docs/security.md`).
- **Real Health values on a real phone** — the sleep figure against Apple Health, the Watch signals, the night values
  against Health's own readings, whether Apple has written the waking day's resting heart rate by the morning, and the
  foreground refresh picking up a later Watch batch → device-only (`docs/device-signoff.md`).

## Known issues

- Wrist temperature reads empty: a direct 90-day query returned 0 samples while Health shows nightly readings and
  resting HR, on the same path, returned 90. The cause is REOPENED (2026-10-10): the operator's Health export holds wrist-temperature samples, so the 0 comes from FitLog's own query or its permission, not from Health.
  Starting points: whether the type was in the read set at the FIRST authorization, and a clean reinstall with a fresh
  authorization — only after a JSON export. `authorizationStatus(for:)` reports SHARE status only, so it can't confirm
  read access. The state-4 copy stays until the cause is found. Since Phase 5.4 slice 2a the read is a raw
  `HKSampleQuery` (`fetchRawSamples`), the shape of the direct query that returned 0, so no fix is assumed. → roadmap: "KNOWN ISSUE — the wrist-temperature read
  (Phase 2 item c)"
- On Don't Allow, the primer briefly re-appears before Today shows (cosmetic). → roadmap: "KNOWN ISSUE — the primer
  flash on Deny (Phase 2 item d, cosmetic)"
- Resting heart rate's waking-day value appears only once Apple has written a resting-HR sample that STARTS today;
  when Apple writes it in the morning is unpublished and not yet checked on a phone. Until then it reads "no reading
  last night" (waiting, before noon, once slice 2b shows it) — never yesterday's. The day's value is the average of
  that day's samples so far, so it can move during the day. → device check
- `isWaiting` has no screen yet; the card shows it in the rest of slice 2. → roadmap: Phase 5.4, slice 2
- Code comments citing this doc's old labels or old facts, in `Utilities/Readiness.swift` and
  `Views/HealthPrimerView.swift` (the list is in the follow-up). → roadmap: (dh)
- Not an issue, a planned feature: a composite readiness score above the raw signals, and an LLM verdict in the
  placeholder card (HK1, HK2). → roadmap: "FEATURE candidates (future)"

## History

The original doc, verbatim and not authoritative: `docs/archive/features/healthkit-2026-10-14.md` — including the stage
narrative, the wrist-temperature investigation and the changelog. The why behind every decision above is in
`docs/decisions.md`. No changelog and no build-by-build narrative here.

### Mapping table — old labels to new homes

| Old label or position | New home |
| --- | --- |
| "LOCKED decisions" #1–#9 | HK1–HK9 |
| "Stage 2" — FETCH / LOGIC split (LOCKED) | HK10 |
| "Stage 2" — Sleep = all asleep time in the SLEEP DAY (LOCKED rule), amended 2026-10-10 | HK11 |
| "Stage 2" — nil-vs-zero (LOCKED) | HK12 |
| "Stage 3" — Denied-access heuristic (LOCKED — confirmed) | HK13 |
| "Option A" (raw signals, no score) | HK1 |
| "What it does", "Key files", "How it works" (incl. the simulator-entitlement note) | Scope; Current behaviour |
| "Stage 2" — signals table, "Last night" / "yesterday" windows, the sleep fetch | Current behaviour "Reading Health", "Sleep" |
| "Stage 2" — Apple Health's own screen may differ | Current behaviour "Sleep" |
| "Stage 2" — Baseline (pure), four missing-data states, State-4 copy, `SignalDisplayState` | Current behaviour "Baseline and the four states" |
| "Stage 2" — Surfaced query errors | Current behaviour "Reading Health" |
| "Stage 2" — wrist-temperature diagnosis | Known issues (Phase 2 item c) |
| "Stage 3" — per-signal direction, per-state row rendering, `SetFormatting` not applying | Current behaviour "How a row reads" |
| "Stage 3" — access states | Current behaviour "What the user sees", "Access state and tap routing"; HK13 |
| "Stage 3" — Stage 4 seam | retired — fulfilled (the connected tap opens the detail screen, 2026-07-26) |
| "Stage 3" — Icon note | Current behaviour "What the user sees"; CLAUDE.md Conventions ("Icons") |
| "Stage 4" — the detail screen's layout, future score/verdict slots | Current behaviour "What the user sees"; Known issues (the FEATURE candidates) |
| "Stage 4" — the Sleep ⓘ | Current behaviour "The Sleep ⓘ" |
| "Stage 4" — direction table, wrist temperature as an absolute, the duration formatter | Current behaviour "How a row reads" |
| "Stage 4" — card tap-routing state machine | Current behaviour "Access state and tap routing" |
| "Stage 5" — the Settings "Apple Health" card, shared state, primer and copy, no per-signal toggles | Current behaviour "What the user sees", "Access state and tap routing"; the card's place → `docs/features/settings-export.md` |
| "Edge cases & nuances" — deny is invisible; a device without Health | Current behaviour "Reading Health", "What the user sees" |
| "Edge cases & nuances" — Today card stays neutral until the triad ships | retired — fulfilled (the triad shipped 2026-07-26; the card uses `heart.text.square`) |
| "Open items" — Stages 3, 4, 5 DONE | retired — fulfilled |
| "Open items" — future readiness score; LLM verdict | Known issues → roadmap "FEATURE candidates (future)" |
| "Open items" — agent-native seam (`HealthKitManager` as the one interface) | Scope ("the single interface for Health data"); Coach's Health tools → `docs/roadmap.md` (Phase 5.4) |
| "KNOWN ISSUE — wrist temperature reads empty" | Known issues (Phase 2 item c) |
| "UI polish — DEFERRED" (primer flashes on Deny) | Known issues (Phase 2 item d) |
| "Deferred to the Phase 2 end-of-phase cleanup gate" — first-run Deny test; remove the DEBUG probe; the logger echo; stale screenshots; the connected-state shots | retired — fulfilled (2026-07-27; the connected shots captured by hand 2026-10-10) |
| "Changelog" | History (the archive) |
