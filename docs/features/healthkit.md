# HealthKit & readiness

Apple Health integration and the pre-training readiness view: FitLog reads recovery and load signals from Health,
read-only, never storing a raw reading, and shows them raw — a card on Today and a Readiness detail screen — against
each signal's own recent "usual"; it keeps one short record per sleep day of what the card showed (the daily readiness
history, HK3).

## Scope

**Owns:** `HealthKitManager` (the read set, authorization, the heart-rate permission flag `needsHeartRatePermission`,
the fetch layer, `refresh()` and its one-at-a-time guard `RefreshGate` (`Utilities/RefreshGate.swift`) with the running
state it reports (`isRefreshing`), `deviations`, `accessState`); the engine (`Utilities/ReadinessEngine.swift`:
`ReadinessEngine`, `ReadinessReads`, `ReadinessResults`), which works out a refresh's results — every signal's display
state and deviation, signs of strain and the trends — from what the refresh read, off the main thread; the history's
nights (`Utilities/ReadinessNights.swift`, pure: `ReadinessNights`, `ReadinessNight`, `DateOrderedSamples`), built once
per refresh — each sleep day's asleep stretches, the histories worked out in them and the spans the heart-rate read is
bounded to; the night-time resting heart rate
(`Utilities/ReadinessNightHeartRate.swift`: `ReadinessNightHeartRate`, the bounded read's per-night spans,
`ReadinessHeartRatePermission` and `ReadinessHeartRatePermissionSession`); the refresh-and-record
step both readiness screens call (`Utilities/ReadinessRefresh.swift`: `ReadinessRefresh`, `ReadinessRefreshTrigger`,
`ReadinessCardInputs`, and `ReadinessRefreshSource`, what the step needs of the manager); the freshness rule (`Utilities/ReadinessFreshness.swift`, pure: `ReadinessFreshness`, and the
manager's question to it, `freshnessAnswer`), which lets a fresh reading, or a read still running, serve a screen that
comes on screen; the pure logic in `Utilities/Readiness.swift` (`ReadinessLogic`: windows,
the current reading (`currentReading`), the sleep day and its asleep union, the night values (`nightValue`,
`nightHistory`), wrist temperature by sleep day (`sleepDayHistory`), the no-sleep case (`needsSleepTracking`), waiting
(`isWaiting`), the shared baseline window (`baselineWindow`), the baseline, the spread and each
signal's deviation (`spread`, `deviation(from:history:asOf:calendar:)`, `SignalDeviation`), the four states; the signal
metadata — polarity (`ReadinessPolarity`), spread floor — and state-4 copy); signs of strain over several nights (`ReadinessLogic.strain`,
`strainReading`, `ReadinessStrain`, `StrainSignalReading`, `StrainDirection`, and `HealthKitManager.strain`); the verdict
(`Utilities/ReadinessVerdict.swift`, pure: `ReadinessVerdictLogic.assess`, `ReadinessAssessment`, its approved copy
`ReadinessVerdictCopy`); the presentation layer (`ReadinessPresentation.swift`: the arrow tint `ReadinessArrowTint`, the
duration formatter, `ReadinessRow`, the verdict's headline `ReadinessSummaryView` with its icons and colours,
`HealthCopy`); Today's foreground refresh and the training load it passes in; the Today readiness card
(`ReadinessCardView`) and its tap routing; the Readiness detail screen (`ReadinessDetailView`), its Sleep ⓘ
(`SleepCountingExplanation`) and its "How readiness works" ⓘ (`ReadinessExplanationSheet`); the Health primer
(`HealthPrimerView`); the Settings "Apple Health" row's per-state content; the HealthKit entitlement and usage string;
the daily readiness history — the `ReadinessDay` model's meaning, its record coding and stable code table
(`Utilities/ReadinessRecord.swift`: `ReadinessRecordCoding`, `ReadinessRecordCodes`, `ReadinessRecordDetail`), its write
window and its one writer (`Utilities/ReadinessHistoryStore.swift`: `ReadinessHistoryPolicy`, `ReadinessHistoryStore`,
called through `ReadinessRefresh` from `TodayView` and the detail screen), and the detail screen's "Last 7 days" strip
(`ReadinessHistoryStrip`, `Views/ReadinessHistoryStripView.swift`); and the readiness UI-test fixture
(`-uitestReadinessFixture`, its named variants, the training and history seeds, `-uitestHealthNotAsked`,
`-uitestHeartRateNotAsked`, `-uitestReadinessHoldRefresh` and `-uitestReadinessAccessOffUntilBackground`).
`HealthKitManager` is the single interface for Health
data, so the agent layer can read Health through it rather than needing a retrofit.

**Does not own** (each is a pointer, never restated here):
- Where the "Apple Health" row sits on the Settings main screen (the Health and Privacy group) →
  `docs/features/settings-export.md` "The Settings screen".
- That every `-uitest…` launch argument works only in DEBUG simulator builds → `docs/security.md` (threat model).
- Real-device checks of Health values → `docs/device-signoff.md`.
- `ReadinessDay`'s fields, schema version and migration → `docs/data-model.md`; its exclusion from FitLog's backup
  (SE5) → `docs/features/settings-export.md`.
- Coach's Health tools, which read the readiness source and the stored daily records and own nothing here →
  `docs/features/agent-layer.md` "Health tools"; the agent layer → `docs/features/agent-layer.md`.
- Training load (`Utilities/TrainingLoad.swift`, `WorkoutRepository.loadSetRows`) → `docs/metrics.md` "Training load".
- The icon rules the card and the verdict follow → CLAUDE.md Conventions ("Icons").

## Locked decisions

No autonomous process may change these; escalate to the human. Numbered HK1, HK2…; a number is never reused. Each
rule's text is quoted exactly — wording, spacing and line layout — from the original doc
(`docs/archive/features/healthkit-2026-10-14.md`); HK1–HK9 match its old #1–#9. A lock's bold label replaces its own
leading list marker, and any list inside it is kept byte-exact. Each lock's status was checked against the code on
2026-10-14; an amended rule shows its new wording with the original quoted beneath it.

### The design

**HK1** *(Amended 2026-10-28, operator-approved; original kept below.)*

FitLog shows a readiness verdict — one of three colours, with a label, its reasons and a suggestion — worked out on
the phone from the core signals. No numeric score. The verdict never replaces the raw signals (HK2).

Original, verbatim:

> **LOCKED — raw signals, NO score (Option A).** Readiness shows the raw Health
>    signals and lets the user read their own state. No composite score, no verdict
>    in this design. WHY: a single number hides what drives it and invites false
>    precision; the signals themselves are the honest, debuggable foundation.

*formerly #1 · decisions.md: 2026-07-26 — v2 Phase 2 HealthKit Stage 1: readiness = signals (no score); plumbing + primer · amended 2026-10-28 by operator decision (a readiness verdict from the core signals, HK15 — Phase 5.4 slice 2b) · status: TRUE (as amended)*

**HK2**

**LOCKED — layered principle.** Raw signals are the foundation and **always
   stay visible**. Any future readiness score or LLM verdict is a layer ABOVE
   them (a headline), **never a replacement** and never hiding the raw signals.

*formerly #2 · decisions.md: 2026-07-26 — v2 Phase 2 HealthKit Stage 1: readiness = signals (no score); plumbing + primer · status: TRUE*

**HK15** *(Amended 2026-11-08 and again 2026-11-08, operator-approved; the previous wordings and the original kept below.)*

The core signals are sleep, HRV and resting heart rate, each judged against its usual (the 60-day median) on the whole
numbers the card shows. Resting heart rate counts at 5 bpm or more above usual; HRV counts at 20% or more below usual,
or when its 7-night average (at least 3 nights) is 10% or more below usual; sleep counts at 90 minutes or more under
usual. Smaller changes — resting heart rate 3–4 bpm up or 10 or more below, HRV 10–19% below — are notes and never
change the colour; a resting heart rate rising over the last 5 nights is a message only. Rest today: resting heart rate
10 bpm or more above usual, or 5 or more above together with HRV 20% or more below; any other counting signal → Take
it easier; none → Ready to train; signs of strain (HK16) raise the colour to at least Take it easier. Fewer than two
core signals with a baseline → learning; sleep or HRV waiting → waiting; fewer than two core signals measured last
night → 'Not enough data from last night', no verdict; one core signal not measured → the verdict uses the other two,
and the note names it. Training load never changes the colour.

Previous wording (the fifth amendment, 2026-11-08 — the readiness rubric), verbatim:

> The core signals are sleep, HRV and resting heart rate, each judged against its usual (the 60-day median) on the whole
> numbers the card shows. Resting heart rate counts at 5 bpm or more above usual; HRV counts at 20% or more below usual,
> or when its 7-night average (at least 3 nights) is 10% or more below usual; sleep counts at 90 minutes or more under
> usual. Smaller changes — resting heart rate 3–4 bpm up or 10 or more below, HRV 10–19% below — are notes and never
> change the colour; a resting heart rate rising over the last 5 days is a message only. Rest today: resting heart rate
> 10 bpm or more above usual, or 5 or more above together with HRV 20% or more below; any other counting signal → Take
> it easier; none → Ready to train; signs of strain (HK16) raise the colour to at least Take it easier. Fewer than two
> core signals with a baseline → learning; sleep or HRV waiting → waiting; fewer than two core signals measured last
> night → 'Not enough data from last night', no verdict; one core signal not measured → the verdict uses the other two,
> and the note names it. Training load never changes the colour.

Previous wording (the fourth amendment, 2026-10-29, Phase 5.4 slice 3a), verbatim:

> The core signals are sleep, HRV and resting heart rate. A signal flags when it is beyond its usual range in its worse
> direction; sleep under 6 hours is shown as a note, and changes the colour only when sleep is also beyond its usual
> range. HRV and resting heart rate flagged together → Rest today; any other flag → Take it easier; none → Ready to
> train; signs of strain (HK16) raise the colour to at least Take it easier. Fewer than two core signals with a baseline
> → learning; sleep or HRV waiting → waiting; fewer than two core signals measured last night → 'Not enough data from
> last night', no verdict; one core signal not measured → the verdict uses the other two, and the note names it.
> Training load never changes the colour.

Previous wording (the third amendment, 2026-10-29, Phase 5.4 slice 3a), verbatim:

> The core signals are sleep, HRV and resting heart rate. A signal flags when it is beyond its usual range in its worse
> direction; sleep under 6 hours is shown as a note, and changes the colour only when sleep is also beyond its usual
> range. HRV and resting heart rate flagged together → Rest today; any other flag → Take it easier; none → Ready to
> train. Fewer than two core signals with a baseline → learning; sleep or HRV waiting → waiting; fewer than two core
> signals measured last night → 'Not enough data from last night', no verdict; one core signal not measured → the
> verdict uses the other two, and the note names it. Training load never changes the colour.

Previous wording (the second amendment, 2026-10-28), verbatim:

> The core signals are sleep, HRV and resting heart rate. A signal flags when it is beyond its usual range in its worse
> direction; sleep under 6 hours also flags. HRV and resting heart rate flagged together → Rest today; any other flag →
> Take it easier; none → Ready to train. Fewer than two core signals with a baseline → learning; sleep or HRV waiting →
> waiting; fewer than two core signals measured last night → 'Not enough data from last night', no verdict; one core
> signal not measured → the verdict uses the other two, and the note names it. Training load never changes the colour.

Previous wording (the first amendment, 2026-10-28), verbatim:

> The core signals are sleep, HRV and resting heart rate. A signal flags when it is beyond its usual range in its worse
> direction; sleep under 6 hours also flags. HRV and resting heart rate flagged together → Rest today; any other flag →
> Take it easier; none → Ready to train. Fewer than two core signals with a baseline → learning; sleep or HRV waiting →
> waiting; fewer than two core signals measured last night → no verdict, with a note; resting heart rate missing → the
> verdict uses the other two. Training load never changes the colour.

Original, verbatim:

> The core signals are sleep, HRV and resting heart rate. A signal flags when it is beyond its usual range in its worse
> direction; sleep under 6 hours also flags. HRV and resting heart rate flagged together → Rest today; any other flag →
> Take it easier; none → Ready to train. Fewer than two core signals with a baseline → learning; sleep or HRV waiting →
> waiting; resting heart rate missing → the verdict uses the other two. Training load never changes the colour.

*new lock 2026-10-28 (Phase 5.4 slice 2b) · amended 2026-10-28 by operator decision (a verdict needs at least two core signals measured against their usual last night — sleep's 6-hour floor alone never counts; fewer → "Not enough data from last night") · amended again 2026-10-28 by operator decision (fewer than two measured → 'Not enough data from last night', no verdict; one core signal not measured → the verdict uses the other two and the note names it — the lock now matches the code) · amended 2026-10-29 by operator decision (sleep under 6 hours is a note, and changes the colour only when sleep is also beyond its usual range — Phase 5.4 slice 3a) · amended again 2026-10-29 by operator decision (signs of strain, HK16, raise the colour to at least Take it easier — Phase 5.4 slice 3b) · amended 2026-11-08 by operator decision (the readiness rubric — Phase 5.4) · amended 2026-11-08 by operator decision (F3 — wording) · status: TRUE (as amended)*

**HK16** *(Amended 2026-11-05 and 2026-11-08, operator-approved; the previous wording and the original kept below.)*

Signs of strain read four signals over several nights: resting heart rate UP, HRV DOWN, respiratory rate UP, wrist
temperature UP. For each, the mean of its last 7 sleep days — the existing night histories — needing at
least 4 of those 7 nights with readings; last night is not required. A signal is OFF when its 7-night mean is beyond
0.5 × its spread (HK6) from its usual, in that worse direction; HRV on ln; and for resting heart
rate and wrist temperature, the 7-night shift must also be at least +2 bpm and +0.2 °C.
Signs of strain = two or more signals off. A signal without its baseline, or without 4 nights, is not counted, and never treated as off. Strain adds its own line,
and raises the verdict to AT LEAST Take it easier — never lowering it. It shows even when the card is learning,
waiting or 'Not enough data' — the line alone, no colour change. Training load still never changes the colour.
Respiratory rate's and wrist temperature's arrows stay grey: their 'up' direction is for strain only.

Previous wording (the first amendment, 2026-11-05), verbatim:

> Signs of strain read four signals over several nights: resting heart rate UP, HRV DOWN, respiratory rate UP, wrist
> temperature UP. For each, the mean of its last 7 sleep days — the existing night and daily histories — needing at
> least 4 of those 7 nights with readings; last night is not required. A signal is OFF when its 7-night mean is beyond
> 0.5 × its spread (HK6) from its usual, in that worse direction; HRV on ln; and for resting heart
> rate and wrist temperature, the 7-night shift must also be at least +2 bpm and +0.2 °C.
> Signs of strain = two or more signals off. A signal without its baseline, or without 4 nights, is not counted, and never treated as off. Strain adds its own line,
> and raises the verdict to AT LEAST Take it easier — never lowering it. It shows even when the card is learning,
> waiting or 'Not enough data' — the line alone, no colour change. Training load still never changes the colour.
> Respiratory rate's and wrist temperature's arrows stay grey: their 'up' direction is for strain only.

Original, verbatim:

> Signs of strain read four signals over several nights: resting heart rate UP, HRV DOWN, respiratory rate UP, wrist
> temperature UP. For each, the mean of its last 7 sleep days — the existing night and daily histories — needing at
> least 4 of those 7 nights with readings; last night is not required. A signal is OFF when its 7-night mean is beyond
> 0.5 × its spread (HK6) from its usual, in that worse direction; HRV on ln. Signs of strain = two or more signals off. A
> signal without its baseline, or without 4 nights, is not counted, and never treated as off. Strain adds its own line,
> and raises the verdict to AT LEAST Take it easier — never lowering it. It shows even when the card is learning,
> waiting or 'Not enough data' — the line alone, no colour change. Training load still never changes the colour.
> Respiratory rate's and wrist temperature's arrows stay grey: their 'up' direction is for strain only.

*new lock 2026-10-29 (Phase 5.4 slice 3b) · amended 2026-11-05 by operator decision (bundle B6, from a replay of past days: for resting heart rate and wrist temperature the 7-night shift must also be at least +2 bpm and +0.2 °C — signs of strain had fired on very small shifts; resting heart rate's spread floor raised to 2 bpm with it) · amended 2026-11-08 by operator decision (F3 — wording) · status: TRUE (as amended)*

**HK3** *(Amended 2026-11-01 and 2026-12-14, operator-approved; the previous wording and the original kept below.)*

FitLog requests read access only, never writes back to HealthKit, and never stores Health's individual samples. It
stores exactly one record per sleep day — what the Readiness card showed: its outcome, verdict, flagged signals and
strain signals, with the figures behind each reason — on the iPhone and in the iPhone's own backup, never in FitLog's
backup file or its iCloud backup; the daily summary holds only the figures behind each reason. One more place can
hold a Health-derived figure: with the user's Health consent for Coach (agent-layer A49), Coach's answers may state
such figures, and an answer is saved with the conversation on the iPhone — in the iPhone's own backup, never in
FitLog's backup file or its iCloud backup. Coach's Health tools store nothing. WHY: Health owns the readings and
keeps their history; this record keeps only what the card told the user, and the conversation only what Coach told
the user.

Previous wording (as amended 2026-11-01), verbatim:

> FitLog requests read access only, never writes back to HealthKit, and never stores Health's individual samples. It
> stores exactly one record per sleep day — what the Readiness card showed: its outcome, verdict, flagged signals and
> strain signals, with the figures behind each reason — on the iPhone and in the iPhone's own backup, never in FitLog's
> backup file or its iCloud backup; the daily summary holds only the figures behind each reason. WHY: Health owns the
> readings and keeps their history; this record keeps only what the card told the user.

Original, verbatim:

> **LOCKED — read-only, no storage, no schema.** FitLog requests READ access
>    only (`toShare: []`), never writes back to HealthKit, and **never persists any
>    Health reading** in SwiftData or UserDefaults. No `@Model`, field, or table is
>    added for readiness. WHY: Health owns the data and already keeps its own
>    history; a second copy would only drift. Because nothing is stored, there is
>    no migration.

*formerly #3 · decisions.md: 2026-07-26 — v2 Phase 2 HealthKit Stage 1: readiness = signals (no score); plumbing + primer · amended 2026-11-01 by operator decision (the daily readiness history: one record per sleep day of what the card showed, never a raw reading — Phase 5.4, schema v13) · amended 2026-12-14 by operator decision (Coach's saved answers may state Health-derived figures, with the Health consent — the feature "coach-health-readiness") · status: TRUE (as amended)*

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

**HK7** *(Amended 2026-10-27 and 2026-11-08, operator-approved; the previous wordings and the original kept below.)*

**LOCKED — four missing-data states; never blank, never a fake zero:**
   (1) value + baseline (normal);
   (2) value present, **no baseline yet** (< 14 days of history);
   (3) no reading last night — the signal has readings in its history, but none for the
   current night;
   (4) signal unavailable — no reading of that signal in the 60-day history. For HRV,
   respiratory rate, blood oxygen and resting heart rate, a reading is a night's value (HK14).
   A missing reading is NEVER shown as 0.

Previous wording (as amended 2026-10-27), verbatim:

> **LOCKED — four missing-data states; never blank, never a fake zero:**
>    (1) value + baseline (normal);
>    (2) value present, **no baseline yet** (< 14 days of history);
>    (3) no reading last night — the signal has readings in its history, but none for the
>    current night;
>    (4) signal unavailable — no reading of that signal in the 60-day history. For HRV,
>    respiratory rate and blood oxygen, a reading is a night's value (HK14).
>    A missing reading is NEVER shown as 0.

Before the 2026-10-27 amendment (as amended 2026-10-14), verbatim:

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

*formerly #7 · decisions.md: 2026-07-26 — v2 Phase 2 HealthKit Stage 1: readiness = signals (no score); plumbing + primer; 2026-07-27 — HealthKit: honest empty-state copy + overnight window + surfaced errors (wrist-temp) · amended 2026-10-14 by operator decision (wording only) · amended 2026-10-27 by operator decision (states 3 and 4 reworded: a reading of HRV, respiratory rate or blood oxygen is a night's value, HK14 — Phase 5.4 slice 2a) · amended 2026-11-08 by operator decision (F3, the night-time resting heart rate — Phase 5.4) · status: TRUE (as amended)*

**HK8** *(Amended 2026-10-14 and 2026-11-19, operator-approved; the previous wording and the original kept below.)*

**LOCKED — location: Today card → Readiness detail screen.** The readiness
   entry point is a Today card; tapping through opens a dedicated detail screen, which
   also opens from the "Apple Health" row in Settings when it reads Connected. Readiness is
   not a top-level tab.

Previous wording (as amended 2026-10-14), verbatim:

> **LOCKED — location: Today card → Readiness detail screen.** The readiness
>    entry point is a Today card; tapping through opens a dedicated detail screen, which
>    also opens from Settings' "Connected" row (the "Apple Health" card). Readiness is
>    not a top-level tab.

Original, verbatim:

> **LOCKED — location: Today card → Readiness detail screen.** The readiness
>    entry point is a Today card (replacing the placeholder); tapping through opens
>    a dedicated detail screen. Readiness is not a top-level tab.

*formerly #8 · decisions.md: 2026-07-26 — v2 Phase 2 HealthKit Stage 1: readiness = signals (no score); plumbing + primer; 2026-07-27 — v2 Phase 2 HealthKit Stage 5: Settings "Apple Health" card (entry point) · amended 2026-10-14 by operator decision (wording only) · amended 2026-11-19 by operator decision (wording only), the Settings redesign: the "Apple Health" row · status: TRUE (as amended)*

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

**HK14** *(New lock 2026-10-26, operator-approved; amended 2026-11-08, operator-approved — the original kept below.)*

For HRV, respiratory rate and blood oxygen, a night's value is the average of that night's readings taken while
asleep; for resting heart rate it is the lowest 30-minute average of that night's heart-rate readings within one
stretch of sleep (at least 5 readings). A night with no sleep tracked has no reading. 'Last night' always means the
current sleep day — never yesterday's figure.

Original, verbatim:

> For HRV, respiratory rate and blood oxygen, a night's value is the average of that night's readings taken while
> asleep; a night with no sleep tracked has no reading. Resting heart rate is Apple's value for the waking day. 'Last
> night' always means the current sleep day — never yesterday's figure.

*new lock 2026-10-26 · decisions.md: 2026-10-27 — Phase 5.4, slice 2a: true night-time values, foreground refresh, waiting, and arrows that follow the engine · amended 2026-11-08 by operator decision (F3, the night-time resting heart rate — Phase 5.4) · status: TRUE (as amended)*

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
- **Today's readiness card** (`ReadinessCardView`, header "Readiness" with `heart.text.square`) shows, connected, the
  verdict's headline — its icon and label in its colour, the reasons on one line, any signs of strain (their line and
  the signals off), the suggestion, any notes and any "Based on…" note, or the learning, waiting or not-enough-data line, with
  any signs of strain beneath it ("The verdict", "Signs of strain", below) — with the front triad beneath it — sleep, HRV, resting
  heart rate, its row labelled "Resting Heart Rate (asleep)" (HK5, HK2); then, while heart rate has never been asked
  (F3, `needsHeartRatePermission`), "Allow heart rate for your morning reading" (`HealthCopy.allowHeartRate`, in the
  accent colour); then "Read at <time>" (`ReadinessFormat.readAt`: the last completed refresh,
  `HealthKitManager.lastRefreshed`, in the locale's short time style — "Read at 7:42 AM"; nothing before a completed
  refresh), a grey caption. Pulling Today down refreshes (`.refreshable`). Or, by access state: "Connect Apple Health to see how recovered you are before
  training." (not asked), "Reading Health…" (asked, first refresh not done), the access-off guidance line, or "Apple
  Health isn't available on this device.". The whole card is one tap target (routing below).
- **The Readiness detail screen** (`ReadinessDetailView`, title "Readiness", a toolbar Refresh button at the top right —
  `arrow.clockwise`, accessibility label "Refresh"; while any readiness refresh runs — this screen's, or one Today or
  Settings started — the app's small spinner (`ProgressView().controlSize(.small)`, as on the Today card) takes its
  place, read by VoiceOver as "Refreshing" and shown on screen with no text, and there is no button to tap until the
  refresh ends; then the arrow comes back. Nothing else on the screen changes while it spins, and it has no minimum
  time on screen), top to bottom: the verdict card — its
  icon and label with the "How readiness works" ⓘ beside it, "Compared with your last 60 days", each reason with its
  figures, the suggestion, any notes with their figures, any "Based on…" note and the training context (no number —
  HK1, HK2) — or, without a
  verdict, the learning, waiting or not-enough-data line with the ⓘ and the training context; "Read at <time>" beneath
  it, as on the card; the "Last 7 days" strip
  ("The daily readiness history", below); with signs of strain,
  their section (the line, each signal off with its figures, and the reminder beneath); the "Readiness" section (the
  triad); the "More signals" section (respiratory rate, wrist temperature, active energy,
  exercise time, blood oxygen, steps).
- **The primer** (`HealthPrimerView`): "Connect Apple Health", why FitLog reads Health — "Priority One Workout reads
  your sleep, HRV, and heart rate to show how recovered you are before training. It only reads this. It keeps a short
  daily readiness summary on your iPhone — not your full Health data." (the second and third sentences
  operator-approved 2026-11-01) — **Continue** (→ the system
  Health sheet), **Not Now** and **Cancel** (both just dismiss). With Health unavailable, Continue shows "Health
  Unavailable" — "This device can't provide Apple Health data." — and dismisses (HK9).
- **Settings' "Apple Health" row** (the main screen's Health and Privacy group), by `accessState`, its value on the
  right and the state's line in the group's footnote (`SettingsRowValues.health` and `.healthFootnote`): not connected →
  "Not Connected", footnote "Read sleep, HRV, and heart rate for readiness.", a tap opens the same primer; connected →
  "Connected", footnote "Used for readiness.", a `NavigationLink` to the detail screen; access off → "Off", footnote the
  guidance line, a tap opens FitLog's page in iOS Settings; unavailable → "Unavailable", footnote "Apple Health isn't
  available on this device.", not tappable; loading → "Reading…", no footnote line, not tappable. Only the three
  tappable states show a chevron. It is an entry point over the same authorization and state — no query logic of its
  own, and no per-signal toggles.
- **The access-off guidance**, the single string `HealthCopy.accessOffGuidance`, used verbatim on the card and in
  Settings' footnote: "Health access is off. Turn it on in Settings > Privacy & Security > Health > P1 Workout."

Files: `Views/ReadinessCardView.swift`, `Views/ReadinessDetailView.swift`, `Views/HealthPrimerView.swift`,
`Views/SettingsView.swift` (`appleHealthRow`), `Utilities/SettingsRowValues.swift`,
`Views/ReadinessPresentation.swift` (`HealthCopy`), `Views/TodayView.swift`.

### Reading Health
- **Authorization.** `requestAuthorization()` throws `.notAvailable` when `HKHealthStore.isHealthDataAvailable()` is
  false; otherwise it calls `requestAuthorization(toShare: [], read: readTypes)` — read-only, the whole read set in one
  prompt — then sets `hasRequestedAuthorization` and the UserDefaults bit `hasRequestedHealthAuth` (app state, not a
  Health reading). iOS never reveals a per-type READ grant, so completion is not treated as "granted". **The heart-rate
  permission (F3).** Users who connected before the night-time resting heart rate were never asked for heart rate.
  Each refresh, once `hasRequestedAuthorization` is true, asks iOS `statusForAuthorizationRequest(toShare: [], read:
  readTypes)`; `.shouldRequest` sets the in-memory `needsHeartRatePermission`
  (`ReadinessHeartRatePermission.needsPermission`: the asked bit AND `.shouldRequest`; a failed check leaves it unset).
  While it is set the card shows "Allow heart rate for your morning reading" and its tap opens the primer; the primer's
  Continue requests the full set (HK9) — iOS shows only the type not yet asked. Dismissing Today's primer by ANY route
  — Continue, Not Now, Cancel or a swipe (`TodayView`'s `showHealthPrimer` closing →
  `HealthKitManager.heartRatePrimerDismissed`) — clears the flag for the rest of the app session
  (`ReadinessHeartRatePermissionSession`, in memory only, HK3): later refreshes in that session never set it again, so the
  card reaches the detail screen; a later launch sets it again while iOS still says `.shouldRequest`. The
  primer's text and the usage string are unchanged (both already name heart rate). No Settings row. A declined heart-rate
  read simply returns no samples — resting heart rate then reads as unavailable, with the signal's own state-4 copy.
- **The read set**: sleep analysis, heart rate (`heartRate`, added directly in `makeReadTypes` — not a signal row; the
  source of the night-time resting heart rate) and seven quantity types (`quantityIdentifiers`; Apple's own
  `restingHeartRate` type is no longer read or requested) —

| Signal | HK identifier | Unit | Daily value | Window |
| --- | --- | --- | --- | --- |
| Sleep | `sleepAnalysis` (asleepUnspecified, Core, Deep, REM) | hours | the sleep day's asleep union (HK11) | last night |
| HRV | `heartRateVariabilitySDNN` | ms | the mean of the raw samples taken while asleep in the sleep day (HK14) | last night (today's sleep day) |
| Resting HR | `heartRate` | bpm | the lowest 30-minute mean of the heart-rate samples within one asleep stretch of the sleep day, at least 5 samples (HK14; "The night-time resting heart rate", below) | last night (today's sleep day) |
| Respiratory rate | `respiratoryRate` | br/min | the mean of the raw samples taken while asleep in the sleep day (HK14) | last night (today's sleep day) |
| Wrist temperature | `appleSleepingWristTemperature` | °C (shown in the user's unit — "How a row reads") | the mean of the raw samples whose start lies in the sleep day | last night (today's sleep day) |
| Active energy | `activeEnergyBurned` | kcal | sum | yesterday |
| Exercise time | `appleExerciseTime` | min | sum | yesterday |
| Blood oxygen | `oxygenSaturation` | % (Health's 0–1 fraction × 100) | the mean of the raw samples taken while asleep in the sleep day (HK14) | last night (today's sleep day) |
| Steps | `stepCount` | steps | sum | yesterday |

- **The fetch layer** (HK10): `fetchAsleepSegments` runs ONE `HKSampleQuery` for asleep segments from
  `sleepFetchStart` (24 hours before the first history sleep day's 6 PM start — the query filters on START date) to
  now, shared by sleep and the three night signals; `fetchRawSamples` runs an `HKSampleQuery` per night signal (HRV,
  respiratory rate, blood oxygen) and for wrist temperature over the same window, one `RawSample` per Health sample,
  dated at its START date, in the signal's unit; `fetchHeartRateSamples` runs ONE `HKSampleQuery` for heart rate whose
  predicate is an `NSCompoundPredicate(orPredicateWithSubpredicates:)` of one `predicateForSamples(withStart:end:options:
  .strictStartDate)` per sleep day (the `heartRateReadSpans` of the refresh's nights, the same spans as
  `ReadinessNightHeartRate.readIntervals`: for each of the 61 history sleep days that
  holds sleep, one span from its asleep union's first start to its last end, today's up to now — about 61 terms however
  often brief awakenings split a night), sorted by start — never an unbounded 61-day heart-rate query, and no fallback;
  no sleep → no query. A span may hold an awake gap: its readings are read but never counted, since the measure assigns
  each sample to its stretch; `fetchDailyHistory` runs one `HKStatisticsCollectionQuery` for each
  of the three load signals over the trailing 60 days, in midnight-to-midnight daily buckets (`.cumulativeSum`), each
  value dated at its day's start. A query error is logged (`[FitLog][HealthKit] … query
  error`), never shown; an empty result reads as no data.
- **The current reading** (`ReadinessLogic.currentReading`, pure — the one selector `ReadinessEngine` uses; it reads
  `latest` over the signal's window). "Last night" always means the current sleep day, never yesterday's figure
  (HK14): for sleep, HRV, resting heart rate, respiratory rate, blood oxygen and wrist temperature it is the history
  point of TODAY's sleep day (dated at today's start); no point for today → nil, never yesterday's. There is no
  lookback: a point dated yesterday is the prior night. The
  three load signals read yesterday — the previous full calendar day's value.
- **Refresh.** `refresh()` makes its reads on the manager, one after another: the asleep segments, HRV, heart rate,
  respiratory rate, wrist temperature, active energy, exercise time, blood oxygen, steps. After the HRV read,
  `ReadinessEngine.nights` builds the refresh's nights from the asleep segments (`ReadinessNights`): each of the 61
  history sleep days' asleep stretches, built ONCE and shared by sleep, the three night signals and resting heart rate;
  the spans the heart-rate read is bounded to are theirs (`heartRateReadSpans`, worked out with them and stored). Then
  `ReadinessEngine.results` works out the results from those reads (`ReadinessReads`) OFF THE MAIN THREAD: per signal its
  history, its current reading, one `SignalDisplayState` and, on it, one `SignalDeviation` from the same history; then
  signs of strain and the trends, from those same histories. The manager then sets `signals`, `deviations`, `strain`,
  `trends` and `lastRefreshed` together, on the main actor, with no suspension point between them. Both engine functions
  are `@concurrent`, and the pure types they use (`ReadinessNights`, `ReadinessLogic`, `ReadinessNightHeartRate`,
  `ReadinessRubric` and the value types in their signatures) are `nonisolated`, since the app target's default isolation
  is the main actor; the pure functions stay synchronous. The manager persists nothing (HK3, HK10) — after
  each of Today's refreshes and each user-started one, and when a request of Today's is served by a finished read not
  recorded yet, `ReadinessRefresh.run` records the card's assessment ("The daily
  readiness history", below). No view reads
  `deviations` but the arrow tint (below); without Health it is empty. It is asked for when Today appears, when Today's
  app returns to the foreground (`scenePhase` becomes `.active`), when its primer closes, and when the user pulls Today
  down; when Settings appears and when its primer closes; and when the detail screen appears and when its Refresh
  button is tapped — each only once Health is available and has been asked (Today and the detail screen through
  `ReadinessRefresh.run`, which also writes the day's record — "When it is written", below).
  **A fresh reading serves a passive request** (`ReadinessFreshness.answer`, pure; asked through
  `HealthKitManager.freshnessAnswer`, with the real time and the device's calendar). Four requests are PASSIVE — a
  screen came on screen, the user asked for nothing: Today appearing, Today returning to the foreground, the detail
  screen appearing (`ReadinessRefreshTrigger.isPassive`) and Settings appearing. A passive request is skipped in two
  cases: a read is running that began LESS than 5 minutes ago (`ReadinessFreshness.window`; exactly 5 reads), and the
  day has not changed since its clock; or, with none running, the last read FINISHED less than 5 minutes ago, and the
  day has not changed since that read's CLOCK (the gate's `asOf`, not the finish). The day has changed when the
  calendar day differs or 6 PM (`ReadinessLogic.sleepDayBoundaryHour`) lies between the two. Never skipped: a read the
  user starts (pull-to-refresh, the Refresh button); the read after a primer closes, Today's or Settings'; every read
  Coach starts (it calls `refresh()` itself and never asks the rule); any request while the card is left waiting for
  last night's data (`ReadinessFreshness.leavesCardWaiting`: a signal of `signals` is waiting as of now), also while a
  read runs; any request while the last read left Health access off (`accessState` is `.accessOff`), also while a read
  runs — so a user who turns access on in iOS Settings and comes back sees it at once, on the card and in Settings'
  row; a request after midnight or 6 PM passed; and the first request after a launch. A skipped request starts
  nothing and queues nothing: the figures and "Read at <time>" stay, and it puts no spinner in the arrow's place. It
  writes no record either, with one exception: a request of Today's, served by a finished read that has not been
  recorded yet, records that reading ("When it is written", below). Today still reads its training load on every
  request. Every read that ends, whoever started it,
  counts: `refresh()` sets the running read's clock and the last finished read around each one
  (`runningReadClock`, `lastFinishedRead`), in memory only.
  Only one refresh runs at a time, and a newer request is never dropped (`RefreshGate`): a call that arrives while
  another is still running returns at once, and once that run ends the refresh runs ONCE more, as of a fresh `Date()`
  — several calls during one run coalesce into that one re-run. So a refresh suspended overnight can't leave
  yesterday's night on screen as "last night" after the morning's foreground refresh arrived during it. The clock is
  the gate's (`refresh()` takes no `asOf`). The gate's running state, `RefreshGate.isRunning`, is both its own check
  and what it reports, and it is observable (`@Observable`): true from the moment the first operation starts until no
  queued re-run is left, false before and after. `HealthKitManager.isRefreshing` passes it on, read-only, and the
  detail screen's toolbar reads it — whichever screen started the refresh — so the spinner shows and goes by itself.
  With Health unavailable or never asked no refresh runs (`ReadinessRefresh.run` returns at once), so the arrow shows.

The `com.apple.developer.healthkit` entitlement is in both `FitLog/FitLog.entitlements` (Release) and
`FitLog/FitLogDebug.entitlements` (Debug). For the simulator it embeds through Xcode's `*-Simulated.xcent`
(`__TEXT __entitlements`); the `codesign` blob is empty under the ad-hoc "Sign to Run Locally" identity — expected,
not a misconfiguration. The read usage string is the build setting `INFOPLIST_KEY_NSHealthShareUsageDescription` (HK4),
the same in Debug and Release, shown on the system Health sheet after the primer's Continue: "P1 Workout reads your sleep,
heart rate, and recovery data to show how recovered you are before training. It's only read — P1 Workout keeps a short
daily readiness summary on your iPhone, not your full Health data." (its second sentence operator-approved
2026-11-01, matching the primer and HK3). Change it with the primer and HK3, in both configurations.
Files: `Utilities/HealthKitManager.swift`, `Utilities/ReadinessEngine.swift`, `Utilities/ReadinessNights.swift`,
`Utilities/Readiness.swift`, `Utilities/ReadinessFreshness.swift`, `Utilities/ReadinessRefresh.swift`,
`Utilities/RefreshGate.swift`, `FitLog/FitLog.entitlements`, `FitLog/FitLogDebug.entitlements`.

### Sleep
"Last night" is all asleep time in today's sleep day — 6 PM yesterday to 6 PM today, wall clock in the device's time
zone — clipped to the day and to now, merged into a union so overlapping readings never count twice (HK11;
`sleepDayBounds`, `asleepSeconds`, `sleepDayAsleepHours`, `lastNightAsleepHours`). No asleep time → nil, never 0.
"Usual" uses the same figure: `sleepHistory` gives one point per sleep day across the 60-day window, dated at the day
the user woke, skipping days with no sleep; today's sleep day, up to now, is part of its own history. Apple's Health
app processes sleep in a way Apple does not publish, so its displayed total can differ from Priority One Workout's by a
minute or two (FitLog's figure is the exact asleep time in
the samples Health shares). The merged intervals are one function, `asleepUnion` (`sleepDayAsleepUnion` for a sleep day, up to
now); `asleepSeconds` is its length. A `ReadinessNight` holds one sleep day's union (its `stretches`) and gives its hours
(`asleepHours`), behind "last night" and "usual" alike; the night values read the same stretches.

### Night values (HRV, respiratory rate, blood oxygen)
A night's value is the MEAN of the raw samples taken while asleep (HK14; `nightValue`): those whose date (a sample's
START) lies inside the asleep union of that sleep day, up to now — an interval holds its start, not its end. A
reading in the evening before sleep, in an awake gap or after waking is left out. A sleep day with no sleep tracked
has no reading, and so does a night with no sample inside its union: nil, never 0. `nightHistory` gives one point per
sleep day across the 60-day window, dated as `sleepHistory` dates it (the start of the day the user woke, so a
daylight-saving change can't shift it), skipping nights with no reading; today's sleep day is included, and its
point is "last night" (`currentReading`). So before the Watch syncs, "last night" is NO reading — never yesterday's
night. The baseline is the median of these per-night values (HK6). A history's samples are put in date order once
(`DateOrderedSamples`), and each stretch's samples are found in them by binary search, never by going through the other
nights'. The mean is one function, `ReadinessNight.mean`, behind `nightValue`, `nightHistory` and the engine.

### The night-time resting heart rate (F3)
Resting heart rate is a night value too (HK14 as amended 2026-11-08; `Utilities/ReadinessNightHeartRate.swift`, pure,
the injected clock and calendar, no `Date()`), replacing Apple's daily resting heart rate, which is no longer read:
Apple writes it after the next midnight on most days, so the morning card almost never had it. For a sleep day, each
interval of its asleep union (`sleepDayAsleepUnion`, up to now) is a STRETCH; only heart-rate samples whose START lies
inside a stretch count (a stretch holds its start, not its end). A window starts at a counted sample's start t and
covers [t, t + 30 min) (`windowLength`); it is valid only if t + 30 min is at or before the end of the SAME stretch —
so it never crosses an awake gap — and it holds at least 5 counted samples (`minimumSamples`); its value is the mean
of the samples whose start lies in it. The night's value is the LOWEST valid window's mean (`lowestWindowMean`,
`nightValue`); no valid window, or no sleep tracked → no reading (nil, never 0). A stretch's samples are found as the
night values' are (`DateOrderedSamples`), in the same shared nights. `history` dates each night at the
waking day's start, as `nightHistory` does; today's point is "last night". It feeds the `.restingHeartRate` signal,
which keeps its case, its record code and every use — the row, the rubric's bpm tiers (HK15), resting heart rate
rising, signs of strain (HK16) and the record — with its own 60-day usual under the same baseline rules (HK6), the
same 2 bpm spread floor and strain's same +2 bpm minimum shift. The row is labelled "Resting Heart Rate (asleep)"
(`ReadinessSignal.displayName`); Apple's own daily value is shown nowhere. Because the read is bounded to the asleep
stretches, heart rate with no sleep tracked is never read, so resting heart rate's state 4 keeps the signal's own copy
(it is not in `nightSignals`, and `needsSleepTracking` never names it).

### Wrist temperature by sleep day
Wrist temperature is dated by SLEEP DAY, like the night signals, so "last night" is the current sleep day only
(HK14; `sleepDayHistory`). Apple's sleeping wrist temperature is one sample per sleep session, spanning it (Apple's
model of the type; FitLog's read returns readings on the operator's phone as of 2026-10-29, not yet device-checked —
Known issues). A sample counts for the
6 PM-to-6 PM sleep day its START lies in (the day holds its start, not its end), up to now: a session starting at
11:30 PM and one starting at 12:20 AM both land in the sleep day the user woke on. Each sleep day's value is the mean
of its samples (one, normally), dated at the waking day's start; days with no sample are skipped. It is not limited
to the asleep union, since the session can start before the first asleep segment. Today's point is "last night"; the
prior night's never is, however recent.

### Waiting for last night's data
`ReadinessLogic.isWaiting` (pure, the injected clock and calendar; the verdict reads it — "The verdict", below): a
core signal — sleep or HRV (`waitingSignals`; resting heart rate never waits since F3: the night-time measure arrives
with the sleep stages) — is WAITING when it has no reading in today's sleep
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
(1/60 h), HRV 0.02 on the ln scale (about 1 ms at a 50 ms usual), resting heart rate 2 bpm (raised from 1 bpm on
2026-11-05, on Apple's whole-bpm daily value, whose spread had fallen to ~1.5 bpm, so +2 bpm flagged; kept unchanged for
the night-time measure, F3; the one floor, read by both the single-day deviation and signs of strain), respiratory rate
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
`SignalDeviation`. Only a measured deviation is tinted. For **sleep, HRV and resting heart rate** the worse-direction
(orange) tint shows ONLY when that night counts toward the colour (`ReadinessRubric.countsWorse`, HK15 as amended
2026-11-08: resting heart rate Up or Well up, 5 bpm or more above usual; HRV Low, 20% or more below; sleep 90 minutes
or more under) — whatever the band says; a night beyond the band the worse way that doesn't count stays grey, and the
HRV week trend never tints the row (a row is one night). Every other tint — those three the better way included — is
shown only when the distance lies beyond the single-day band (more than 1.0 robust SD either side; the edge is inside
the band); otherwise grey (`.secondary`):

| Signal | Polarity | Better way | Worse way | Otherwise |
| --- | --- | --- | --- | --- |
| Sleep, HRV | lower is worse | green beyond the band (higher) | orange only when it counts (lower) | grey |
| Resting HR | higher is worse | green beyond the band (lower) | orange only when it counts (higher) | grey |
| Blood oxygen | lower is worse | green beyond the band (higher) | orange beyond the band (lower) | grey |
| Respiratory rate | either way | grey | grey | grey |
| Active energy, exercise time, steps | contextual | grey | grey | grey |
| Wrist temperature | either way, but shown absolute (`isAbsoluteOnly`) — no arrow | — | — | — |

Wrist temperature shows its absolute value labelled "(sleeping)", with no "usual" and no arrow
(`isAbsoluteOnly`): HealthKit exposes only the absolute value, not Apple Health's own deviation, so FitLog does not
layer a second baseline on it (the logic layer still computes one; it is not shown). It is shown in the user's own
unit (CLAUDE.md rule #4): the engine reads, stores in memory and computes it in °C — every baseline, spread and floor
stays in °C — and `ReadinessFormat.text` converts the °C figure ONCE, with `UnitTemperature(forLocale:usage: .person)`
for the locale it is given (`Locale.current` by default; injected by the tests), to one decimal, formatted in the unit
it converted to: "34.8°C", "94.6°F". Apple says the locale's unit follows the user's Temperature setting (Settings >
General > Language & Region); its docs don't, so that is a device check. There is no FitLog setting. The switch in
`ReadinessFormat.text` decides each signal's format: sleep and exercise time read as "7h 50m"
(`ReadinessFormat.duration`, rounded to the nearest minute, an empty part omitted — "8h", "45m"), for the value and
the "usual", with no unit appended. (`isDurationSignal` names the same two signals, but nothing reads it.) Any future signed value uses the real minus `−`.
Files: `Views/ReadinessPresentation.swift`, `Utilities/ReadinessRubric.swift`.

### Access state and tap routing
`HealthKitManager.accessState`, derived once from the fetched `signals` and read by both the card and Settings:
unavailable (no Health on the device) → not connected (never asked) → loading (asked, not refreshed) → access off
(every triad signal is `signalUnavailable`, HK13) → connected. The card turns it into a `ReadinessCardTapIntent`:
not connected → `.connect` (the primer, before the first grant); connected → `.openDetail` (`navigationDestination` to
the detail screen) — except while `needsHeartRatePermission` is set (F3), when it is `.connect` too: the primer appears
once more, for an existing user not yet asked about heart rate, and iOS's sheet then shows only heart rate; once that
primer is dismissed by any route, the flag stays clear for the rest of the session and the card opens the detail screen; access off → `.openSettings`
(`UIApplication.openSettingsURLString`, the closest public entry point — iOS has no URL to the Health page itself);
loading or unavailable → `.none`.
Files: `Utilities/HealthKitManager.swift`, `Utilities/ReadinessNightHeartRate.swift`, `Views/ReadinessCardView.swift`,
`Views/TodayView.swift`.

### The verdict
`ReadinessVerdictLogic.assess` (pure, `Utilities/ReadinessVerdict.swift`; HK1, HK15) turns the engine's display states
and deviations, signs of strain (HK16) and trends (`ReadinessRubric.trends`, below) into ONE `ReadinessAssessment`, which both the Today card and the
detail screen show (`ReadinessSummaryView`, `.card` and `.detail`), as of the refresh they were computed at
(`HealthKitManager.lastRefreshed`). Today's refreshes and every user-started one record it as the day's `ReadinessDay`
("The daily readiness history", below; HK3). After the card's access states, in order:
1. **Learning** — fewer than two core signals (`coreSignals`: sleep, HRV, resting heart rate) have a baseline's worth of
   days (`sampleDays` ≥ 14): "Learning your normal · N of 14 nights", N the second-highest day count among them (when it
   reaches 14, two have a baseline).
2. **Waiting** — sleep or HRV is waiting (`ReadinessLogic.isWaiting`: no reading in today's sleep day, last read the
   previous one, before noon): "Waiting for last night's data". Resting heart rate never waits (F3).
3. **Not enough data** — fewer than two core signals are MEASURED against their usual last night (a `.measured`
   deviation; `minimumMeasured`): "Not enough data from last night", grey (`moon.zzz`), with the raw rows beneath it
   (HK2) and no reasons, suggestion or note. Learning counts days of history; this counts last night's comparisons — so
   one signal alone, or a reading with no baseline beside it, never makes a verdict. It also covers no core reading at
   all.
4. **The verdict**, from the core signals measured against a baseline (display state 1; `usedSignals`), judged by the
   rubric (`Utilities/ReadinessRubric.swift`, HK15 as amended 2026-11-08) on the WHOLE numbers the card shows — the
   reading and the usual (the 60-day median, HK6) as the rows show them, each rounded half away from zero
   (`Double.rounded()`) before it is compared, so the words and the colour can never disagree:
   - **Resting heart rate** (the night-time resting heart rate, HK14 as amended 2026-11-08): Δ = round(last night) −
     round(usual), whole bpm. Δ ≥ +10 →
     **Well up** (a reason); +5 to +9 → **Up** (a reason); +3 to +4 → Slightly up (a note); −9 to +2 → Normal; ≤ −10
     → Unusually low (a note).
   - **HRV**: P = Int(((usual − last night) ÷ usual × 100).rounded()), the whole-percent drop (a rise gives P ≤ 0).
     P ≥ 20 → **Low** (a reason); 10 to 19 → Slightly low (a note); ≤ 9 → Normal. And the **week trend**
     (`ReadinessRubric.hrvWeekTrend`): the mean of the night values of the last 7 sleep days ending last night
     (today's sleep day and the six before; last night not required), needing at least 3 nights, against the same
     usual — its whole-percent drop ≥ 10 → a reason. It counts only while HRV is itself used, so a verdict that names
     HRV as left out never judges it.
   - **Sleep**: M = round(usual minutes) − round(last night's minutes). M ≥ 90 → a reason. Otherwise sleep never
     changes the colour, and there is no "under 6 hours" note or reason any more.
   - **Resting heart rate rising** (`ReadinessRubric.restingHeartRateRise`) — a message only, never the colour: the mean
     of the night-time resting heart rate over the last 7 sleep days (at least 4 with a value) ≥ usual + 3 bpm, AND the
     least-squares slope of the last 5 sleep days' values (at least 4 with a value) ≥ +0.5 bpm a day (the rule unchanged
     by F3; only its source and its copy, "nights") — on the exact values,
     no rounding (with a 1e-9 allowance on "at least"). Because 4 of the last 5 days are also 4 of the last 7, the
     5-day minimum is the one that binds. It needs a usual, from the same history; last night's reading is not
     required.
   **Rest today**: resting heart rate Well up; or Up together with HRV Low. **Take it easier**: any other reason (Up,
   HRV Low, the HRV week trend, sleep M ≥ 90). None → **Ready to train**. Signs of strain (HK16, below) raise Ready
   to train to Take it easier, and never lower Take it easier or Rest today. The trends come from the same histories a
   refresh builds (`HealthKitManager.trends`, beside `strain`; the fixture's from its own). With two of three
   measured, at most ONE core signal is left out, so the note has one clause. A core signal with no reading is left
   out and named ("Based on sleep and HRV — no resting heart rate last night" — resting heart rate included, since it
   never waits; a computed night with no valid window reads the same); "Based on sleep and HRV — resting heart rate not
   in yet" is drawn only for a record of rule versions 1–3 that carries it, never by `assess` now; a core signal with a reading but no baseline yet
   (`learningSignals`) — sleep included — is not judged and is named the same way ("Based on sleep and HRV — still
   learning your normal resting heart rate"; "Based on HRV and resting heart rate — still learning your normal
   sleep"). So with resting heart rate not used, Rest today is impossible.
Training load never changes the verdict: it only fills the training context, from `TrainingLoadLogic.summary` over
FitLog's finished sets, which `TodayView` computes on appearing, on returning to the foreground, after the primer and
when a workout finishes, and passes to the card and the detail screen.

| Verdict | Icon | Colour | Suggestion |
| --- | --- | --- | --- |
| Ready to train | `checkmark.circle.fill` | green | "Train as planned" |
| Take it easier | `arrow.down.circle.fill` | orange | "Keep your top set — cut the back-off sets" |
| Rest today | `pause.circle.fill` | red | "Rest, or keep it to a short walk" |

Learning shows `hourglass` and waiting `clock`, both grey. The colour is never alone: each verdict has its icon and its
label, and the system green, orange and red clear 4.5:1 on the card's dark background. **The copy**
(`ReadinessVerdictCopy`; the rubric's wording operator-approved 2026-11-08, exactly; every figure the whole number the
rubric judged, formatted by `ReadinessFormat`). The card's reasons, joined by " · ", in the front-triad order (HRV's own
night before its week trend): green "Sleep, HRV and resting heart rate in your normal range or better" (operator-approved
2026-10-29; only when all three deviations are `.measured` — a real comparison with their usual, not merely display
state 1 — none counts, none carries a one-night note, and there are no signs of strain, so it never shows under a
colour strain raised; the rising message does not withhold it), "Resting heart rate up 6 bpm", "Resting heart rate
well up — 11 bpm", "HRV 21% below your usual", "HRV down over the last week", "Sleep 1h 40m under your usual". The
detail screen's reasons, one per line with their figures, beneath "Compared with your last 60 days": "Resting heart rate
61 bpm — up 6 from your usual 55" (Up and Well up alike; the usual a whole number without its unit), "HRV 46 ms — 21%
below your usual 58 ms", "HRV — averaging 51 ms over 6 nights, 12% below your usual 58 ms", "Sleep 4h 3m — 1h 40m
under your usual 5h 43m". The notes — never reasons, never the colour — below the suggestion and before any "Based on…"
note, one grey caption line each, resting heart rate rising last (`cardNotes`, `detailNotes`): on the card "Resting
heart rate slightly up — 3 bpm", "Resting heart rate unusually low — 11 bpm under", "HRV slightly below your usual —
12%", "Resting heart rate rising over the last 5 nights · worth watching"; on the detail screen "Resting heart rate 58 bpm
— slightly up from your usual 55", "Resting heart rate 44 bpm — 11 under your usual 55", "HRV 51 ms — 12% below your
usual 58 ms", "Resting heart rate — averaging 59 bpm over 7 nights, usual 55, rising over the last 5 nights" (F3,
2026-11-08: "nights" for "days" — a record of rule version 3 with a rising note now redraws "nights" too). A record of
rule version 1 or 2 (below) still redraws with the copy of its own time — "HRV well below your usual", "Resting heart
rate well above your usual", "Sleep well below your usual", "Sleep under 6 hours"; on the detail screen "HRV 38 ms —
well below your usual 52 ms", "Sleep 5h 40m — under 6 hours"; and its short-sleep note, "Sleep under 6 hours" / "Sleep
4h 19m — under 6 hours", first among the notes — but `assess` never produces them now. The training context, a plain
fact, "Last 7 days · N working sets · usual M" (M the chronic mean, rounded; "1 working set" for one; left out without a
chronic baseline).
**VoiceOver**: the card is one element labelled "Readiness" whose value reads the headline, reasons, suggestion and
notes (`ReadinessSummaryView.spokenText`); on the detail screen each line reads in turn, and the ⓘ is its own button.
**"How readiness works"**: the detail screen ONLY, beside the verdict (`info.circle`, accessibility label "How readiness
works", 44 × 44 pt), opens `ReadinessExplanationSheet` — the Sleep ⓘ's form, with a Done button, at FULL height
(`.large` only, so all nine paragraphs can be read in one sheet) — titled "How readiness works", with the nine
operator-approved paragraphs (`howItWorksParagraphs`, 2026-11-08; 1 and 6 again for F3), in order: (1) "Readiness
compares last night's sleep, HRV and resting heart rate with your own usual — the middle value of your last 60 days.
Resting heart rate is your calmest 30 minutes while asleep." (2) "Resting heart rate:
within 2 bpm of your usual is normal. 3–4 bpm up is noted. 5–9 bpm up suggests taking it easier. 10 or more up — common
when you're getting ill — suggests rest." (3) "HRV is the small variation in time between heartbeats; higher than your
usual means you've recovered well. Up to 9% below usual is normal. 10–19% below is noted. 20% or more below, or a week
averaging 10% or more below, suggests taking it easier." (4) "Sleep counts only when you slept 90 minutes or more under
your usual." (5) "Ready to train: nothing past those limits. Take it easier: one thing past them. Rest today: resting
heart rate 10 or more up, or 5 or more up together with HRV 20% or more below." (6) "Trends: when your resting heart
rate has been rising over the last 5 nights and averages 3 bpm or more above usual, Priority One Workout tells you.
It's worth watching, but it doesn't change the colour." (7) the signs-of-strain paragraph, operator-approved
2026-10-29, unchanged: "Signs of strain: when two or more of resting heart rate, HRV, respiratory rate and wrist
temperature stay off your usual for several nights, Priority One Workout says so — and the card is at least Take it
easier." (8) "Priority One Workout needs 14 days of data to learn your normal. Everything is worked out on your
iPhone." (9) "These are signs, not a diagnosis. If you feel unwell, rest. Chest pain, fainting, or a resting heart rate
above 100 at rest — see a doctor." Change the rule and the text together.
Files: `Utilities/ReadinessVerdict.swift`, `Utilities/ReadinessRubric.swift`, `Utilities/HealthKitManager.swift`,
`Views/ReadinessPresentation.swift`, `Views/ReadinessCardView.swift`, `Views/ReadinessDetailView.swift`,
`Views/TodayView.swift`.

### Signs of strain over several nights
`ReadinessLogic.strain` (pure, HK16, the injected clock and calendar) reads the strain signals (`strainSignals`, in the
card's order) — resting heart rate UP, HRV DOWN, respiratory rate UP, wrist temperature UP (`strainDirection`; NOT the
polarity, so the arrow tint is unchanged and respiratory rate's and wrist temperature's arrows stay grey) — each from
the SAME history a refresh builds (`nightHistory`, `sleepDayHistory`, the daily history). `strainReading`, per signal:
its points dated on today's sleep day or the six before it (`strainWindowNights` = 7; every history point is dated at
the start of its day, so a daylight-saving change can't move the edge, and the 6 PM boundary is the history's own), at
or before `asOf`; at least `strainMinimumNights` = 4 nights with a reading, last night not required; the mean of its
nights' values (each night's own mean if it holds more than one); its usual and spread are the HK6 baseline and slice
1's spread of the same history; its distance is (mean − usual) ÷ spread, HRV on ln, as the deviation computes it. It
is OFF beyond `strainBand` = 0.5 in its strain direction — the edge is inside; a move the better way never counts —
and, for resting heart rate and wrist temperature, only when its 7-night shift (mean − usual, in the signal's own unit;
°C, never converted) is ALSO at least `strainMinimumShift`: +2 bpm and +0.2 °C, "at least" so the edge counts, with a
1e-9 rounding allowance (`strainShiftTolerance`) so a computed +0.2 °C that lands a hair short still counts; HRV and
respiratory rate have no minimum (HK16 as amended 2026-11-05).
No baseline, no spread, or fewer than 4 nights → not counted (nil), never off. Signs of strain (`ReadinessStrain.isStrain`)
= `strainMinimumSignals` = 2 or more off. Because it is a mean, one extreme night can move one signal off on its own;
one signal off is never strain. `ReadinessEngine` builds it from the strain signals' histories and `HealthKitManager`
keeps it in memory (`strain`); only the card's summary of it — each off signal's mean, nights and usual — is recorded, in the
day's `ReadinessDay` (HK3). The fixture builds it the same way.

`ReadinessVerdictLogic.assess(…, strain:)` carries the off signals (`ReadinessAssessment.strainSignals`, only with signs
of strain) in EVERY outcome, and raises Ready to train to Take it easier — never lowering Take it easier or Rest today.
Strain is not a flag: a colour raised by strain alone has no reason and no green reason; its suggestion is the
verdict's own. Before a verdict — learning, waiting, not enough data — the line shows alone, with no colour. Training
load never changes the colour.

**The copy** (`ReadinessVerdictCopy`, operator-approved 2026-10-29, exactly): on the card, after the reasons (or after
the learning, waiting or not-enough-data line), "Signs of strain over the last few nights" and beneath it the signals
off, joined by " · " — "Resting heart rate up", "HRV down", "Respiratory rate up", "Wrist temperature up"; both also in
the card's VoiceOver value, after the reasons. On the detail screen, their own section between the verdict and the
triad (`ReadinessDetailView.strainSection`), headed by the same line: one line per signal off with its figures —
"Resting heart rate — averaging 59 bpm over 5 nights, usual 55"; "HRV — averaging 52 ms over 5 nights, usual 61";
"Respiratory rate — averaging 14.6 over 5 nights, usual 13.8"; "Wrist temperature — averaging 0.6 °F above your usual
over 5 nights" — then "These are signs, not a diagnosis — they can come from illness, poor sleep, stress, alcohol or
travel." The figures (`ReadinessFormat.strainDetailLine`): resting heart rate's and HRV's mean in the rows' format
(`ReadinessFormat.text`, "59 bpm"), their usual a whole number with no unit (`wholeNumber`); respiratory rate's mean and
usual to one decimal with no unit (`oneDecimal`) — both as the approved wording shows them, unlike the rows; wrist
temperature as a CHANGE in the user's unit (`ReadinessFormat.temperatureChange`): the °C change, in the unit
`UnitTemperature(forLocale:usage: .person)` picks for a reading, × 1.8 with NO offset for °F, to one decimal with a
space before the unit — "0.3 °C", "0.6 °F" (CLAUDE.md rule #4: converted once, at display).
Files: `Utilities/Readiness.swift`, `Utilities/ReadinessEngine.swift`, `Utilities/ReadinessVerdict.swift`,
`Utilities/HealthKitManager.swift`, `Views/ReadinessPresentation.swift`, `Views/ReadinessCardView.swift`,
`Views/ReadinessDetailView.swift`.

### The daily readiness history
**What is stored** (HK3 as amended 2026-11-01; schema v13 — `ReadinessDay`, its fields in `docs/data-model.md`): ONE
record per sleep day (HK11), keyed by its waking day (`dayKey`, local "yyyy-MM-dd", unique; `day`, that day's start),
holding what the Readiness card showed — its MEANING, as codes and figures in internal units (°C, hours, ms, bpm): the
outcome, the verdict, the learning nights, and one JSON detail (`ReadinessRecordDetail`) with the flags — the reasons —
and, from rule version 3, the notes (each: signal, reason, value, usual, and nights for the HRV week trend and resting
heart rate rising), the used, missing and learning signals, the old short-sleep note's hours (rule versions 1–2 only;
never written now), resting-heart-rate-not-in-yet, allInUsualRange and the strain readings (signal, direction, mean,
nights, usual); plus when it was written (`recordedAt`, the refresh time) and the rule version
(`ReadinessRecordCoding.ruleVersion`, now 4 — 1: the rules of HK15 and HK16 as of 2026-11-01; 2: bundle B6, 2026-11-05
— resting heart rate's 2 bpm spread floor and signs of strain's +2 bpm and +0.2 °C minimum shifts; 3: the rubric,
2026-11-08 — HK15 as amended, with its own reason and note codes: `restingHeartRateUp`, `restingHeartRateWellUp`,
`hrvLow`, `hrvWeekLow`, `sleepUnderUsual`, `restingHeartRateSlightlyUp`, `restingHeartRateUnusuallyLow`,
`hrvSlightlyLow`, `restingHeartRateRising`; 4: the night-time resting heart rate, 2026-11-08 — HK14 as amended, F3: no
new codes, and resting-heart-rate-not-in-yet never written again; a stored record keeps its version, never rewritten
once final). A future screen that redraws old reasons must label resting heart rate by version: rule version 3 or below
is Apple's daily value. Records of
versions 1 and 2 keep decoding and redraw their OLD codes (`wellBelowUsual`, `wellAboveUsual`, `sleepUnderSixHours`,
the short-sleep note) with the strings of their time; a new record never writes them. A record without `notes` (every
one before version 3) reads back as having none. No schema change: the detail is JSON. NOT stored: a raw
reading, the training context (recomputed), a strain reading's spread and distance (nothing draws them), any score, the
AI analysis. Every code goes through ONE stable table written out literally (`ReadinessRecordCodes`), never an enum's
raw value. A record is read back (`ReadinessRecordCoding.outcome`, `.assessment(from:)`) and redrawn with today's
`ReadinessVerdictCopy` and `ReadinessFormat`, so a temperature is converted only at display (CLAUDE.md rule #4). An
unknown code, a rubric reason stored without the usual (or the nights) it is drawn with, or a detail that won't decode,
reads as nil — an empty cell, never a crash.

**When it is written.** The ONE writer is `ReadinessHistoryStore.record`, reached through ONE shared step,
`ReadinessRefresh.run` (`Utilities/ReadinessRefresh.swift`), with the same `assess` the card runs, as of
`HealthKitManager.lastRefreshed` — never the fetch layer (HK10). Which requests write is one table,
`ReadinessRefreshTrigger.writesRecord`: every one of Today's (on appearing, on returning to the foreground, after the
primer) and EVERY refresh the user starts — Today's pull-to-refresh and the detail screen's Refresh button, which writes
even when the detail screen was opened from Settings (it reads the app's container from the environment; the record
never stores the training context, so a detail screen without one records the same). The detail screen's refresh on
appearing and Settings' refreshes never write. A request served from memory ("Refresh.", above) runs no refresh. When it
is Today's (on appearing, on returning to the foreground), served by the last FINISHED read, and that read has not been
recorded yet — the detail screen's found the night the card was waiting for, say — the same step records what the card
now shows, as of that reading, with no Health read: so the day's record follows the card. Each finished read is recorded
at most once this way: the manager keeps, in memory only, which one was last handed to the writer
(`HealthKitManager.lastRecordedRead`, set by `ReadinessRefresh` alone, and told by the read's own two clocks, never by
`lastRefreshed`); a record written after a refresh marks its read too, so an ordinary served request costs no database
work. A write that failed leaves the read unmarked, and the next request tries again; one the policy refused marks it. A
served request of the detail screen's or Settings' never writes, and none does while a read RUNS.
`ReadinessHistoryPolicy.dayToWrite` allows a write only while connected (`accessState` is `.connected` — never while not
connected, loading, off or unavailable) and only before 6 PM local on the waking day — the sleep day's own end
(`ReadinessLogic.sleepDayBoundaryHour`, wall clock, so daylight saving can't move it); from 6 PM that day's record is
final. Each refresh before then upserts: the day's record is overwritten, never duplicated. Learning, waiting and
not-enough-data days are recorded. The store writes through its OWN `ModelContext` on the app's container (autosave
off), so a failed write leaves nothing pending in the main context; a failure is logged (`[FitLog] ⚠️ readiness history
write failed …`), with no toast — it is recomputable, and the next refresh writes it again (CLAUDE.md "CRUD-failure
surfacing", the transient class).

**Where it lives.** On the iPhone, in the app's store — and so in the iPhone's own device backup. It is excluded from
FitLog's backup (no DTO; SE5): never in the export, the iCloud backup or the pre-restore safety copy, and a restore
(`clearAllData`) or an import never touches it. The UI-test launch reset clears it (UI-test store only). Besides the
strip, one reader: Coach's `get_readiness_history`, with the user's Health consent, reads the records read-only and
redraws them with the same copy and formatting, labelling a record of rule version 3 or below `restingHeartRate`
"daily" (agent-layer "Health tools"); it writes nothing.

**The strip.** On the detail screen, between the verdict card and the strain section, a card headed "Last 7 days" with
seven cells — the last seven sleep days, oldest first, by calendar day (`ReadinessHistoryStrip.cells`): the six before
today from their records, and today's from the live card (its assessment, only while connected). Each cell shows the
verdict's icon in its colour (the table in "The verdict"), or the learning (`hourglass`), waiting (`clock`) or
not-enough-data (`moon.zzz`) icon in grey, above the weekday's short name (today's in bold); a day with no record — or
one this app can't read — is an EMPTY ring, never a colour it didn't have. The cells are not tappable. VoiceOver reads
each cell as one element, "<weekday>, <the headline's own words>" — "Monday, Take it easier", "Saturday, Learning your
normal · 9 of 14 nights" — or "Tuesday, no record". The Today card is unchanged.
Files: `Models/ReadinessDay.swift`, `Utilities/ReadinessRecord.swift`, `Utilities/ReadinessHistoryStore.swift`,
`Utilities/ReadinessRefresh.swift`, `Views/ReadinessHistoryStripView.swift`, `Views/ReadinessDetailView.swift`,
`Views/TodayView.swift`.

### The Sleep ⓘ
The detail screen's Sleep row has an ⓘ (`info.circle`, accessibility label "How Priority One Workout counts sleep", a
44 × 44 pt target; the row itself has no action). Today's card has none — the whole card is one tap target. It opens
`ReadinessExplanationSheet` with `SleepCountingExplanation`'s text, a `.medium` sheet with a Done button, titled "How
Priority One Workout counts sleep", whose three paragraphs explain HK11 in the operator-approved words
(`docs/decisions.md` 2026-10-10, "The sleep explanation: an ⓘ on the Readiness detail screen"). Change the rule and
the text together.
Files: `Views/ReadinessDetailView.swift`, `Views/ReadinessPresentation.swift`.

### The readiness fixture
`-uitestReadinessFixture` (`UITestSeed`, DEBUG simulator builds only) makes `HealthKitManager` behave as connected in
memory and makes `refresh()` return `UITestSeed.readinessFixture`: SYNTHETIC histories — 30 days around each usual
(10 below, 10 at, 10 above it, a step apart; HRV's on the ln scale) plus the current reading — put through the same
pure logic as a real refresh (`currentReading`, `displayState`, `deviation(from:)`, and `ReadinessRubric.trends` for
its trends), so its display states, deviations and trends are never hand-set and the arrows and the verdict are real. It runs on its own clock, 08:00 today
(`readinessFixtureClock`), recorded as the refresh time, so waiting and every screenshot are the same whenever the test
runs. Named variants (`ReadinessFixtureVariant`, `-uitestReadinessVariant<Name>`; none → green) change only the core
signals: **green** — sleep and resting heart rate (53 bpm against 56, at its 2 bpm floor) beyond the band the better
way, HRV and blood oxygen within it →
Ready to train; **orange** — HRV 46 ms against 58 (21% below, Low) → Take it easier, "HRV 21% below your usual";
**red** — that and resting heart rate 61 bpm against 56 (+5, Up) → Rest today; **learning** — HRV and resting heart rate with 10 nights each → "Learning your normal · 10 of
14 nights"; **waiting** — no HRV last night, last read yesterday → "Waiting for last night's data"; **partial** — no
resting heart rate last night, last read 2 days ago → Ready to train, "Based on sleep and HRV — no resting heart rate
last night"; **shortsleep** (`-uitestReadinessVariantShortSleep`) — sleep 4h 3m against a usual of 5h 43m (100 minutes
under, so it counts) and resting heart rate 59 bpm against 56 (+3, Slightly up), HRV as green → Take it easier, with the
reason "Sleep 1h 40m under your usual" and the note "Resting heart rate slightly up — 3 bpm" — the one variant with a
note; **strain** (`-uitestReadinessVariantStrain`) — the five most recent past nights of resting
heart rate (+3 bpm), respiratory rate (+0.8) and wrist temperature (+0.3 °C) shifted up, last night's resting heart
rate 57 against 56 (within the single-day band) → resting heart rate (a 7-night shift of +2.29 bpm), respiratory rate
and wrist temperature (+0.26 °C) off over 7 nights, Take it easier raised by strain alone. The fixture's signs of strain come from the logic
(`ReadinessLogic.strain`, on the same histories); only the strain variant has them. Its trends come from the logic too;
no variant's HRV week trend counts and none is rising. In every variant respiratory rate
and the load signals are never tinted, and wrist temperature, last read 3 days ago, is "no reading" — except in the
strain variant, where it has a reading last night and a 30-night history. `-uitestSeedReadinessTraining` seeds finished bench workouts for the training context —
"Last 7 days · 18 working sets · usual 12". `-uitestSeedReadinessHistory` (composing) seeds the daily readiness
history over the six days before today through the real record coding, with the rubric's codes — 1 day back Take it
easier (HRV Low), 2 Rest today (HRV Low and resting heart rate Up), 3 no record, 4 learning (9 nights), 5 waiting, 6 not enough data — so the strip shows every kind of cell and a gap; with the
fixture's own refresh, Today also writes today's record. `-uitestHealthNotAsked` makes Health read as never asked, in
memory only, so the Today card opens the primer. `-uitestHeartRateNotAsked` (with the fixture) sets
`needsHeartRatePermission`, in memory only, so the connected card shows "Allow heart rate for your morning reading"
and its tap opens the primer. `-uitestReadinessHoldRefresh` (with the fixture) lets the launch's first refresh
complete as usual — so Today and the detail screen show the fixture's values and "Read at 8:00 AM" — and keeps every
later refresh RUNNING for the rest of the launch, whatever happens to the task that started it
(`UITestSeed.holdReadinessRefresh` awaits a task of its own; a real Health read doesn't end with its screen either), so
the detail screen's toolbar shows the spinner for a UI test to capture, and any read a screen should not have started
shows there; the check is synchronous (`lastRefreshed` set, then the argument), so
without the argument a fixture refresh still starts and ends in one main-actor turn, with no suspension point.
`-uitestReadinessAccessOffUntilBackground` (with the fixture) plays the user who turns Health access on in iOS Settings:
every fixture read gives all nine signals as never read — from empty histories, through the same logic functions
(`UITestSeed.readinessNeverRead`), so `accessState` is `.accessOff` — until the app has been in the background once
(`UIApplication.didEnterBackgroundNotification`, observed from the launch's first fixture read); from then on the reads
give the launch's variant (`UITestSeed.readinessFixtureRead`, the manager's one call). The
fixture pins `lastRefreshed` to 08:00, so the card and the detail screen read "Read at 8:00 AM". The freshness rule
("Refresh.", above) takes the age and the day of a fixture read from REAL time, like any read's, never from that 08:00;
only its waiting question is asked on the fixture's 08:00 clock, so the waiting variant is never served from memory,
at any hour of a test run. Its resting heart
rate history is synthetic per-night values, put through the same logic as the others —
not built from heart-rate samples. No HealthKit call is made and nothing is written to UserDefaults beyond the
seeds' usual bodyweight default. It exists so the card, the detail screen and their ⓘs can be captured; the simulator
has no real Health data.
Files: `Utilities/UITestSeed+ReadinessFixture.swift` (moved out of `Utilities/UITestSeed.swift` unchanged on
2026-11-08, for its size ceiling; it uses that file's `makeSession` and `addSets`), `Utilities/HealthKitManager.swift`.

### Screenshots
Every connected-state shot is test-made with the fixture — none holds real data (`screenshots/readiness/README.md`).
`ReadinessScreenshotTests`: the detail screen, green, with the training context (`readiness-01-detail-connected-dark`);
the Sleep ⓘ and its explanation (`readiness-02`, `readiness-03`); the Today card in each variant (`readiness-04` to
`readiness-09`: ready, take it easier, rest, learning, waiting, partial; `readiness-12`: Take it easier with sleep 1h 40m
under its usual and the resting-heart-rate note (`readiness-12-card-sleep-under-usual-dark`,
`testCard_sleepUnderUsual_withANote`); `readiness-13`: Take it easier with signs of strain); the detail screen with an orange verdict and
the "How readiness works" explanation (`readiness-10`, `readiness-11`); the detail screen's strain section
(`readiness-14`); the detail screen's "Last 7 days" strip over the history seed (`readiness-15`,
`testDetailHistoryStrip`); the Health primer (`readiness-16`, `testHealthPrimer`); the connected card with "Allow heart
rate for your morning reading" (`readiness-17-card-allow-heart-rate-dark`, `testCard_allowHeartRate`, through
`-uitestHeartRateNotAsked`; not yet captured); the detail screen while a refresh runs — the small spinner in the
Refresh button's place, over the green fixture's values and "Read at 8:00 AM"
(`readiness-18-detail-refreshing-dark`, `testDetailRefreshing_spinnerInPlaceOfTheArrow`, through
`-uitestReadinessHoldRefresh`). Every other detail-screen shot shows the Refresh button, as once a refresh ends. Every
detail-screen shot shows the strip. `HomeScreenshotTests.testHomeReadinessConnected`:
Today with the connected card over the history seed (`screenshots/home/home-06-readiness-connected-dark.png`).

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
- **A refresh's calculation runs off the main thread, once** →
  `SpeedReadinessEngineTests.testResults_runOnceOffTheMainThread` (RED if `ReadinessEngine.results` loses its
  `@concurrent`). That `ReadinessEngine.nights` runs off it too, and that `performRefresh` leaves every figure to the
  engine and sets the results together → NO GUARD; keep both functions `@concurrent`, and the five assignments last, with
  no `await` between them.
- **Shared nights, the same night figures: sleep, HRV, respiratory rate, blood oxygen and resting heart rate worked out
  in a refresh's shared nights equal the figures worked out by hand, `sleepHistory`, `nightHistory` and
  `ReadinessNightHeartRate.history` called alone, and the single-day functions, day for day — for samples in any order, a
  sample exactly at a stretch's start or end, overlapping sources, a nap across 6 PM, a night cut short by now, a night
  with no sample and the history's oldest day** → `SpeedReadinessEngineTests`
  (`testNights_awkwardNights_equalTheLogicAndTheHandFigures`, `testResults_awkwardNights_lastNightsValues`). The logic
  functions and the engine share their helpers, so only the hand figures catch a wrong helper: keep them written out.
  That each night's stretches are built once in a refresh → NO GUARD; take every night figure from
  `ReadinessReads.nights`.
- **The engine gives each signal the history of its own reads, fills `deviations` from the same history as `signals`, on
  each display state, and picks every current reading with `currentReading`** →
  `SpeedReadinessEngineTests.testResults_everySignal_equalTheStepByStepLogic`. That `performRefresh` hands each read to
  the engine in its right place → NO GUARD (no test reaches `refresh()`, which needs a live Health store); keep the
  deviation built on the display state, never computed separately, and keep the selection in the pure
  `currentReading`.
- **A night's value is the mean of the samples taken while asleep, in the sleep day's union; a night with no sleep
  has no reading; the night history is dated at the waking day; resting heart rate reads today's sleep day; "last
  night" is never yesterday's figure** (HK14). → `ReadinessNightTests`
  (`testNightValue_samplesInsideTheAsleepUnionCount_outsideDoNot`, `testNightValue_theUnionHoldsItsStart_notItsEnd`,
  `testNightValue_aNightWithNoSleepTracked_hasNoReading`, `testNightValue_sleepButNoSampleWhileAsleep_hasNoReading`,
  `testNightHistory_datedAtTheWakingDay_acrossDaylightSaving`, `testCurrentReading_beforeTheWatchSyncs_isNotYesterdaysValue`,
  `testNightValues_lastNightNotSyncedYet_noReading_andWaiting`, `testCurrentReading_sleep_equalsLastNightAsleepHours`,
  `testCurrentReading_restingHeartRate_usesOnlyTodaysSleepDay`).
- **The night-time resting heart rate (HK14 as amended 2026-11-08, F3): the LOWEST 30-minute window mean; at least 5
  samples (4 never); a window never crossing an awake gap, ending inside its own stretch; a stretch under 30 minutes
  giving none and one of exactly 30 giving one; a stretch holding its start, not its end; dated at the waking day across
  daylight saving; no sleep or no samples → nil** → `ReadinessNightHeartRateTests` (`testLowestWindow_wins`,
  `testWindow_fourSamplesVersusFive`, `testWindow_neverCrossesAnAwakeGap`, `testStretchUnderThirtyMinutes_givesNone`,
  `testSampleAtTheStretchStartCounts_atItsEndDoesNot`, `testHistory_datedAtTheWakingDay_acrossDaylightSaving`,
  `testNoSleepOrNoSamples_givesNil`).
- **The bounded heart-rate read: one span per sleep day, from its asleep union's first start to its last end, over the
  61 history sleep days, today's clipped to now; a reading in an awake gap inside a span read but never counted; heart
  rate in the read set directly, Apple's resting heart rate not read** → `ReadinessNightHeartRateTests`
  (`testReadIntervals_onePerSleepDay_theSixtyOneDayWindow`, `testSampleInAnAwakeGap_isInsideTheReadSpan_butNeverCounts`,
  `testReadTypes_holdHeartRate_notApplesRestingHeartRate`); the spans of the engine's nights are `readIntervals`', and the
  ones worked out by hand → `SpeedReadinessEngineTests` (`testHeartRateReadSpans_equalReadIntervals`,
  `testNights_heartRateReadSpans_equalReadIntervalsAndTheHandSpans`). That `fetchHeartRateSamples` ORs one
  `.strictStartDate` predicate per span and never runs unbounded or falls back → NO GUARD (no test reaches a live Health
  store); keep the read built from the `heartRateReadSpans` of `ReadinessEngine.nights`.
- **The heart-rate permission flag: set only with the asked bit AND iOS's `.shouldRequest`; once the primer is
  dismissed, clear for the rest of the session, back on a fresh launch while the status is still `.shouldRequest`** →
  `ReadinessNightHeartRateTests` (`testPermissionFlag_onlyWithTheAskedBit_andShouldRequest`,
  `testPermissionFlag_clearForTheSessionAfterADismissal_backOnAFreshLaunch`). That `refresh()` checks it, that every
  route out of Today's primer calls `heartRatePrimerDismissed`, and that the card routes to the primer while it is set →
  NO GUARD beyond `ReadinessScreenshotTests.testCard_allowHeartRate` (the line, and the tap opening the primer, through
  the fixture).
- **Wrist temperature by sleep day — the prior night never shows as last night, no lookback; yesterday = the
  previous calendar day; each signal's window** → `ReadinessNightTests`
  (`testCurrentReading_wristTemperature_bySleepDay_thePriorNightNeverShowsAsLastNight`,
  `testCurrentReading_loadSignals_readYesterday`), `ReadinessLogicTests` (`testLatest_…`,
  `testSignalMetadata_windowsAndWatchDependence`).
- **The state-4 copy: a night signal with readings but no sleep tracked → "Needs sleep tracking on Apple Watch and
  Sleep on in Settings"; every other case keeps its copy** → `ReadinessNightTests`
  (`testUnavailableCopy_nightSignalWithReadingsButNoSleep_needsSleepTracking`,
  `testUnavailableCopy_everyOtherStateFourCase_keepsItsCurrentCopy`); that the engine passes the flag →
  `SpeedReadinessEngineTests.testResults_samplesButNoSleep_nightSignalsNeedSleepTracking`. That `performRefresh` hands
  each read to the engine in its right place, and that the row reads `SignalDisplayState.unavailableCopy` → NO GUARD.
- **Waiting: sleep or HRV in state 3, its last reading from the previous sleep day, before noon local time; resting
  heart rate never waits** → `ReadinessNightTests` (`testIsWaiting_beforeNoonVersusAfter`,
  `testIsWaiting_previousDayVersusOlderData_andOnlyTheCoreSignalsInState3`),
  `ReadinessNightHeartRateTests.testRestingHeartRate_neverWaits`.
- **The arrow tint: the logic's polarity and deviation; sleep, HRV and resting heart rate orange only when the night
  counts (resting heart rate +3 not tinted, +5 tinted, inside the band or not), every other tint only beyond the band,
  either way and contextual grey** → `ReadinessNightTests` (`testArrowTint_everyPolarity_insideAndBeyondTheBand`,
  `testArrowTint_coreSignals_worseOnlyWhenTheNightCounts`, `testArrowTint_unmeasured_isNeutral`).
  That the rows pass each signal's own deviation → NO GUARD.
- **One refresh at a time; a call during a run is queued and runs once after it, with a fresh clock; several
  coalesce** → `ReadinessNightTests.testRefreshGate_aCallDuringARun_isQueued_andRunsOnceAfter_withTheLaterAsOf`
  (`RefreshGate`). That `refresh()` goes through the gate and takes its clock → NO GUARD (no test reaches
  `refresh()`).
- **The gate reports a refresh running from the moment its first operation starts until it has finished every queued
  re-run, and none before or after** → `ReadinessNightTests.
  testRefreshGate_reportsRunning_fromTheFirstOperationThroughEveryQueuedRerun`.
- **The gate's running state is observable, so the toolbar updates by itself** → `ReadinessNightTests.
  testRefreshGate_runningState_isObservable`. That `HealthKitManager.isRefreshing` reads the gate's own
  `isRunning` → NO GUARD beyond the two UI tests below.
- **While a refresh runs, the detail screen's toolbar has the spinner, labelled "Refreshing", and no Refresh button;
  the first refresh's values stay beneath it** → `ReadinessScreenshotTests.testDetailRefreshing_spinnerInPlaceOfTheArrow`
  (through `-uitestReadinessHoldRefresh`; the test taps Refresh, since opening the screen starts no read).
- **With no refresh running, the toolbar has the Refresh button, hittable, and no spinner — and both again once a tapped
  refresh ends** → `ReadinessScreenshotTests.testDetailNotRefreshing_refreshButtonIsBack`. That a refresh Today or
  Settings started shows the spinner on this screen too → NO GUARD beyond the shared gate (the held refresh in the test
  above is this screen's own).
- **The freshness rule: a passive request is skipped while the last read finished less than 5 minutes ago, or a read
  running began less than 5 minutes ago, on the same day; it reads at exactly 5 minutes, with no read at all, with the
  card left waiting (also while a read runs), and once midnight or 6 PM lies between the read's clock — not its finish —
  and now; a request that is not passive always reads; waiting is asked as of now** → `SpeedReadinessFreshnessTests`
  (`testFinishedRead_freshSameDayNotWaiting_skips_andEveryOtherCaseReads`,
  `testRunningRead_servesAPassiveRequest_onlyWhileFreshAndSameDay`, `testNotPassive_readsInEveryCase`,
  `testLeftCardWaiting_asOfNow`).
- **A last read that left Health access off serves no passive request, also while a read runs; once connected, the next
  is served again** → `SpeedReadinessServedRecordTests` (`testAccessOff_aPassiveRequestAlwaysReads`,
  `testAccessTurnedOn_theForegroundReads_andRecords`). On the screens, back from the background: the card shows its
  verdict with no pull and no tap, and Settings' Apple Health row reads "Connected", also with Settings left open →
  `SpeedReadinessAccessOnUITests` (`testBackOnToday_theCardReadsHealthAgain`,
  `testBackWithSettingsOpen_theRowReadsConnected`, through `-uitestReadinessAccessOffUntilBackground`). Access turned on
  in the real iOS Settings → device-only.
- **Which requests are passive: exactly Today appearing, Today returning to the foreground and the detail screen
  appearing, of `ReadinessRefreshTrigger`'s six** → `SpeedReadinessFreshnessTests.testPassiveTriggers_exactlyThree`.
- **The screens ask the rule: inside 5 minutes the detail screen, and Settings opened and closed before it, start no
  read; a tap on Refresh does, and so does the detail screen over a waiting card** → `SpeedReadinessFreshUITests`
  (`testDetail_insideFiveMinutes_showsRefresh_andTheButtonStillReads`,
  `testSettingsOpenedAndClosed_thenDetail_startsNoRead`, `testWaitingCard_detailReads`, through
  `-uitestReadinessHoldRefresh`; over the waiting card the held read may be Today's own, from the app becoming active,
  or the detail screen's). That `refresh()` sets the two clocks with a live Health store, that Today passes its
  own trigger, that Settings' refresh after its primer always reads, and that Coach's refreshes don't ask the rule → NO
  GUARD; keep the question out of `refresh()` itself.
- **Today refreshes when the app returns to the foreground, unless a fresh reading serves it** → with access left off,
  `SpeedReadinessAccessOnUITests` (`TodayView`'s `scenePhase` observer, also under an open Settings sheet); otherwise NO
  GUARD (a real Watch batch arriving later is device-only).
- **The fixture's display states and deviations come from the logic** → `ReadinessNightTests.
  testReadinessFixture_deviationsComeFromTheLogic`.
- **The sleep day and its union, the history dated at the waking day, the fetch margin** (HK11). →
  `ReadinessLogicTests` (`testLastNightSleep_…`, `testSleepDayBounds_…`, `testSleepHistory_…`,
  `testSleepFetchStart_…`). Every date decision takes the injected clock and calendar.
- **The verdict (HK1, HK15 as amended 2026-11-08): every branch of the rule — Rest today from Well up, or Up with HRV
  Low, and never from Up with HRV only Slightly low or with only the week trend; any other reason Take it easier —
  every tier boundary on both sides (resting heart rate Δ +2/+3, +4/+5, +9/+10, −9/−10; HRV P 9/10, 19/20; sleep M
  89/90; the HRV week trend at 9/10% and 2 versus 3 nights, counting only while HRV is used), the rounded whole
  numbers the card shows (never the exact figures), resting heart rate rising a message only that never changes the
  colour (its edges, and the 4-of-5-day minimum that binds), a better-way move never counting, no "under 6 hours"
  reason or note, a short night under 90 minutes never changing the colour, the card's order (reasons, suggestion,
  notes with rising last, "Based on…"), the green reason needing every core deviation measured and no one-night note,
  an unbaselined core signal (sleep included) not used and named in the note, a verdict needing two core signals
  measured last night, the order learning → waiting → not enough data → verdict, learning before waiting, waiting for
  sleep or HRV but never resting heart rate (no reading last night is missing, never "not in yet" — which only an old
  record still draws), a missing resting heart rate making Rest today impossible, no verdict without a
  core reading, training load never changing the
  colour, the training context, and every approved string — the rubric's, and rule versions 1–2's still drawn for old
  records** → `ReadinessVerdictTests` (`testVerdict_noFlag_readyToTrain_withTheUsualRangeReason`,
  `testVerdict_restingHeartRateUpWithHRVLow_restToday`, `testVerdict_restCombinations`,
  `testVerdict_anyOtherCountingSignal_takeItEasier`,
  `testSleep_countsAtNinetyMinutesUnderItsUsual_noUnderSixHoursReasonOrNote`,
  `testSleepUnderNinetyMinutesShort_neverChangesTheColour`, `testRestingHeartRate_everyTierBoundary_bothSides`,
  `testHRV_everyTierBoundary_bothSides`, `testSleep_boundary_eightyNineAndNinetyMinutes`,
  `testHRVWeekTrend_boundaries_threeNights_andOnlyWhileHRVIsUsed`,
  `testClassification_usesTheRoundedNumbersTheCardShows`, `testRestingHeartRateRising_aMessageOnly_neverTheColour`,
  `testRestingHeartRateRising_fromTheHistory_minimumDays`, `testFlag_aBetterDirectionMove_neverFlags`,
  `testShortNightWithinItsUsual_readyToTrain_noNote`, `testCardOrder_reasonsSuggestionNotesThenBasedOn`,
  `testGreenReason_needsEveryCoreDeviationMeasured_noSpreadWithholdsIt`,
  `testUnbaselinedCoreSignal_notUsed_andNamedInTheNote`, `testVerdict_needsTwoCoreSignalsMeasuredLastNight`,
  `testOrder_learningThenWaitingThenNotEnoughData`,
  `testLearning_zeroOneAndTwoBaselines`, `testWaiting_sleepOrHRV_restingHeartRateNeverWaits`,
  `testOrder_learningBeforeWaiting`, `testRestingHeartRateMissing_restTodayImpossible_andTheNoteNamesTheSignalsUsed`,
  `testNoCoreReading_noVerdict`, `testTrainingLoad_neverChangesTheColour`,
  `testTrainingContext_wording_andOmittedWithoutAChronicBaseline`, `testApprovedStrings_…`).
  The 7-day minimum of 4 for rising can't bind on its own (4 of the last 5 days are 4 of the last 7) → NO GUARD by
  design.
- **The fixture variants each give their headline through the logic, only shortsleep carries a note, none is rising or
  has a counting HRV week trend, and only strain has signs of strain** →
  `ReadinessVerdictTests.testFixtureVariants_eachGivesItsHeadline_throughTheLogic`.
- **Signs of strain (HK16): the four signals and their strain directions (not the polarity); the 7-night window —
  today's sleep day and the six before it, by calendar day across daylight saving, the 6 PM boundary the sleep day's
  own; 4 nights, last night not required; the band's edge (exactly 0.5) inside; each signal's worse way, a better
  move never counting; HRV on ln; a signal with no baseline or no history never counted; one, two and three signals;
  one extreme night moving a mean** → `ReadinessStrainTests` (`testConstants_andTheFourSignalsWithTheirStrainDirections`,
  `testWindow_todayAndTheSixNightsBefore_theSeventhBackIsOut`, `testWindow_acrossDaylightSaving_isSevenCalendarDays`,
  `testWindow_theSixPMBoundary_throughTheSleepDayHistory`, `testMinimumNights_threeAreNotCounted_fourAre`,
  `testBand_exactlyHalfASpreadIsInside_justBeyondIsOff` (on respiratory rate, which has no minimum shift),
  `testReading_meanUsualAndSpread_areTheEnginesOwn`,
  `testDirection_eachSignalsWorseWay_aBetterMoveNeverCounts`, `testUncounted_noBaselineOrNoHistory_neverOff`,
  `testStrain_oneSignalIsNot_twoAndThreeAre`, `testOneExtremeNight_movesItsSignalsMean_butOneSignalIsNeverStrain`).
- **Signs of strain's minimum shifts (HK16 as amended 2026-11-05): resting heart rate off only at +2 bpm or more over
  usual (+1.9 not, +2.0 yes), wrist temperature only at +0.2 °C or more (+0.19 not, +0.20 yes, and a +0.2 the arithmetic
  lands a hair under), HRV and respiratory rate with none** → `ReadinessStrainTests`
  (`testMinimumShift_constants_onlyRestingHeartRateAndWristTemperature`,
  `testMinimumShift_restingHeartRate_onePointNineIsNotOff_twoIs`,
  `testMinimumShift_wristTemperature_pointOneNineIsNotOff_pointTwoIs`, `testMinimumShift_hrvAndRespiratoryRate_unchanged`).
- **Resting heart rate's spread floor is 2 bpm (a 1.48 bpm MAD-spread raised to it), and on that history the verdict
  reads whole bpm — +2 Normal, +3 a note, +5 a reason; every signal's floor** → `ReadinessDeviationTests`
  (`testRestingHeartRate_spreadFloor_twoBpm_andTheVerdictReadsWholeBpm`, `testSpreadFloors_perSignal`).
- **Strain raises Ready to train to Take it easier, never lowers a colour, never comes from training load, withholds
  the green reason, and shows its line alone during learning, waiting and not enough data; every strain string** →
  `ReadinessVerdictTests` (`testStrain_raisesReadyToTrain_toTakeItEasier_withItsLine_andNoGreenReason`,
  `testStrain_neverLowersTheColour`, `testStrain_trainingLoadNeverRaisesTheColour`,
  `testStrain_shownDuringLearningWaitingAndNotEnoughData_withNoColour`, `testApprovedStrings_signsOfStrain`,
  `testApprovedStrings_howReadinessWorks`).
- **A temperature change: × 1.8 for °F with no offset, one decimal, the same unit as the reading** →
  `ReadinessFormatTests` (`testTemperatureChange_celsiusAndFahrenheit_noOffset`,
  `testTemperatureChange_followsTheSameUnitAsTheReading`).
- **The engine builds `strain` and `trends` from the same histories as `signals`** →
  `SpeedReadinessEngineTests.testResults_everySignal_equalTheStepByStepLogic`. That `performRefresh` hands each read to
  the engine in its right place, and that the card, the detail screen and Today's record pass both to `assess` → NO
  GUARD (no test reaches `refresh()`); `ReadinessScreenshotTests` (`testCard_signsOfStrain`,
  `testDetailSignsOfStrain`) show the fixture's strain path end to end. No screenshot shows a trend (no fixture variant
  has one).
- **Temperature is computed in °C and converted once, at display, to the given locale's unit for a person, one decimal,
  formatted in the unit it converted to; no other signal changes with the locale** (CLAUDE.md rule #4) →
  `ReadinessFormatTests` (`testWristTemperature_followsTheInjectedLocale_celsiusAndFahrenheit`,
  `testWristTemperature_oneDecimal_inEitherUnit`, `testWristTemperature_convertedOnce_neverTwice`,
  `testOtherSignals_unchangedByTheLocale`). That the rows pass the user's locale (the default, `Locale.current`) and
  that it follows the Temperature setting on a phone → NO GUARD beyond the device check.
- **The card and the detail screen show the verdict, and the detail's ⓘ opens "How readiness works"** →
  `ReadinessScreenshotTests` (`testCard_…` read the card's VoiceOver value, `testCard_sleepUnderUsual_withANote` the reason, suggestion and note in order; `testDetailConnected_readyToTrain`,
  `testDetailVerdict_andHowReadinessWorks` find the label, a reason with its figures, the suggestion, the training
  context, the ⓘ's label and the sheet's title). That the card and the detail screen run the SAME assessment, and that
  the icons, colours and contrast hold → NO GUARD beyond the screenshots; keep both on `ReadinessVerdictLogic.assess`.
- **The Sleep ⓘ opens "How Priority One Workout counts sleep" from the detail screen** → `ReadinessScreenshotTests.
  testDetailSleepInfoIcon_andExplanation` (the label, the title and Done). The title and the three paragraphs matching
  the approved text → `AppNameTextsTests.testSleepExplanation_titleAndParagraphs_areTheApprovedTexts`; matching HK11 →
  NO GUARD; change the rule and the text together.
- **Read-only (`toShare: []`), no raw reading stored, no update usage key** (HK3, HK4). → NO GUARD; keep `toShare`
  empty and add no `@Model`, field or UserDefaults key for a raw reading.
- **The daily record holds only what the card showed, as stable codes and internal-unit figures, and redraws
  identically: every outcome, flag reason, note and strain line; °C stored, converted at display; the training context
  never stored; the code table pinned (rule version 4, every reason with its own code); an unknown code, or a rubric
  reason without its figures, an empty cell, never a crash; a version-2 record still drawing "Sleep under 6 hours"
  and "well below / well above your usual"; a new record never writing an old code** (HK3) → `ReadinessHistoryTests`
  (`testRoundTrip_everyOutcomeFlagReasonNoteAndStrainLine_identical`,
  `testFields_outcomeVerdictAndLearningNights_trainingContextNeverStored`,
  `testWristTemperature_storedInCelsius_convertedOnlyAtDisplay`, `testCodeTable_isStable_everyCaseBothWays`,
  `testUnknownCodes_degradeToANeutralCell_neverACrash`, `testVersionTwoRecord_stillRendersItsOldStrings`,
  `testNewRecord_neverWritesAnOldCode`). Never write an enum's raw value as a code; add a code, never change one; bump
  `ruleVersion` when a rule that decides the card changes.
- **One record per sleep day, overwritten until 6 PM on its waking day, then final; none while not connected, loading,
  off or unavailable; calendar days across daylight saving** → `ReadinessHistoryTests`
  (`testWritePolicy_oneRecordPerDay_overwrittenByALaterRefresh`, `testWritePolicy_frozenFromSixPM_onItsWakingDay`,
  `testWritePolicy_noRecordInTheExcludedStates`, `testWritePolicy_acrossDaylightSaving`,
  `testDayKey_localDayInTheCalendarsZone`). Rule version 4 → `ReadinessNightHeartRateTests.testRuleVersion_four`.
- **Every user-started refresh — pull-to-refresh and the detail screen's Refresh button — and each of Today's writes the
  day's record after the refresh, as of its time; the detail screen's passive refresh on appearing never does** →
  `ReadinessNightHeartRateTests.testUserStartedRefresh_writesTheRecord_thePassiveOneDoesNot` (the trigger table and
  `ReadinessRefresh.run`). That each view passes its own trigger, that the shared step passes the card's own assessment
  and `lastRefreshed`, and that a failed write is logged only → NO GUARD; keep every write in `ReadinessHistoryStore`
  through `ReadinessRefresh`, never in `HealthKitManager` (HK10), and never change `SettingsView` to write.
- **A request of Today's served by a finished read not recorded yet records it, once, as of that reading, with no Health
  read: "waiting" becomes the verdict the detail screen's read found, and the next day's strip shows it; a reading
  already recorded — by any trigger that writes — is not written again; the detail screen's served request never writes;
  nothing is written while a read runs** → `SpeedReadinessServedRecordTests`
  (`testTodayAppears_servedByTheDetailsRead_recordsItsVerdict_once`,
  `testTodayForeground_servedByTheDetailsRead_recordsItsVerdict`, `testARecordedReading_isNotWrittenAgain`,
  `testServedDetail_writesNothing`, `testServedByARunningRead_writesNothing`), over a fake `ReadinessRefreshSource`. That
  a failed write leaves the read unmarked, and that Today asks again when the detail screen closes → NO GUARD.
- **The strip: seven calendar days, today's from the live card, an empty cell for a day with no record, its VoiceOver
  text** → `ReadinessHistoryTests.testStripCells_sevenDays_todayFromTheLiveCard_aGapIsEmpty`;
  `ReadinessScreenshotTests.testDetailHistoryStrip` (each cell's label, end to end). The icons and colours → NO GUARD
  beyond the screenshot.
- **The history is never in FitLog's backup — not the export, the iCloud backup or the safety copy — and a restore or
  an import never touches it** (SE5) → `BackupCouplingGuardTests` (`testReadinessDayShape_excludedFromBackup`,
  `testReadinessDay_excludedFromBackupRoundTrip_restoreLeavesItUntouched_safetyCopyHoldsNone`,
  `testReadinessDay_importLeavesItUntouched`); the migration → `ReadinessDayMigrationTests` (`docs/data-model.md`).
- **The primer's sentence** → `ReadinessScreenshotTests.testHealthPrimer` (the exact text).
- **F3's strings — the row label "Resting Heart Rate (asleep)", "Read at <time>" in the locale's short time style,
  "Allow heart rate for your morning reading"** → `ReadinessNightHeartRateTests.
  testApprovedStrings_rowLabel_readAt_andAllowHeartRate`; the read time and the Refresh button on screen →
  `ReadinessScreenshotTests` (`testDetailConnected_readyToTrain`, `testCard_readyToTrain`, `testCard_allowHeartRate`).
- **No baseline or state logic in the fetch layer** (HK10). → NO GUARD (structural); new logic goes in
  `ReadinessLogic`, where the tests reach it.
- **The access-state derivation, the tap routing and the signals' own state-4 copy** (HK13, HK5, HK9). → for the
  derivation, `SpeedReadinessAccessOnUITests`, through the screens: every signal never read → "Off" in Settings' row, the
  green fixture → "Connected"; `SettingsMainScreenUITests.
  testAppleHealthRow_notConnected_readsNotConnected_andATapOpensTheHealthPrimer` → never asked. Otherwise NO GUARD beyond
  the state-4 copy tests above; no unit test reads `HealthKitManager.accessState`, and none reads
  `ReadinessCardTapIntent`.
- **The fixture stays simulator-only and writes nothing** → NO GUARD beyond its `#if DEBUG && targetEnvironment(simulator)`
  condition (`docs/security.md`).
- **Real Health values on a real phone** — the sleep figure against Apple Health, the Watch signals, the night values
  against Health's own readings, the night-time resting heart rate against the Watch's heart rate while asleep, the
  heart-rate permission sheet for an existing user, and the foreground refresh (5 minutes or more after the last read, or
  with the card waiting or access off) or a pull-to-refresh picking up a later Watch batch → device-only (`docs/device-signoff.md`).

## Known issues

- Wrist temperature now READS on the operator's phone (operator, 2026-10-29), after reading empty since Phase 2 — a
  direct 90-day query returned 0 samples while the operator's Health export held wrist-temperature samples. The probable cause of the change is Phase 5.4 slice 2a's move to a raw-sample query
  (`fetchRawSamples`); it is not proven — the 2026-10-10 direct query that returned 0 was also a raw sample query. The
  issue stays OPEN until the device check passes (`docs/device-signoff.md`, "Wrist temperature's sleep day"). With
  readings arriving, the sleep-day dating by a sample's start ((hr)) is no longer dormant. Since Phase 5.4 slice 3b
  wrist temperature also feeds signs of strain (HK16), so its read can change a colour, not only a row. → roadmap:
  "KNOWN ISSUE — the wrist-temperature read (Phase 2 item c)"
- On Don't Allow, the primer briefly re-appears before Today shows (cosmetic). → roadmap: "KNOWN ISSUE — the primer
  flash on Deny (Phase 2 item d, cosmetic)"
- Resolved by F3 (2026-11-08): Apple's late resting heart rate. Apple wrote the waking day's value after the next
  midnight on most days, so the morning card almost never had it; FitLog now works out the night-time resting heart
  rate from heart rate read while asleep, which arrives with the sleep stages (HK14 as amended).
- A user who declines heart rate in iOS's sheet gets resting heart rate's general state-4 copy ("No data. Needs Apple
  Watch and this type on in Settings > Health."), not a heart-rate-specific line. → roadmap: a follow-up covers the
  wording
- Settings' "Apple Health" row, when it reads Connected, opens the detail screen without the training context:
  `SettingsView` doesn't pass the training load (`SettingsView` was outside slice 2b). → roadmap: (hz)
- Code comments citing this doc's old labels or old facts, in `Utilities/Readiness.swift` and
  `Views/HealthPrimerView.swift` (the list is in the follow-up). → roadmap: (dh)
- Not an issue, a planned feature: Coach's Health tools exist (agent-layer "Health tools"); the LLM analysis above the
  verdict (the AI readiness note, HK2) is still a planned later feature; there is no numeric score (HK1). → roadmap:
  Phase 5.4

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
