# Progress

The Progress tab — one overview row per exercise over a shared 1M/3M/6M/1Y/All range, and each exercise's detail view
(its variation, readout, chart, personal records and per-day history).

## Scope

**Owns:** which variation each overview row charts and the detail opens on (PR1); the overview's layout — the range
eyebrow and control, the summary strip's placement, the exercise rows (name, variation subtitle, headline, sparkline,
delta chip, "No data in range"); the detail view's layout and controls; `ProgressRange` and `ProgressUI` in
`Views/ProgressChartView.swift`; the period rule — which workouts a range holds (`WorkoutPeriod`), also read by
Coach's summary.

**Does not own** (each is a pointer, never restated here):
- Every figure's definition — volume, e1RM, PRs, the range total and its excluded-volume note, and which load modes
  feed which metric → `docs/metrics.md` (its "Metrics per load mode" section; `docs/features/load-model.md` LM7 points
  there).
- The catalog — its exercises, dimension order and defaults, custom and archived exercises →
  `docs/features/exercise-catalog.md`.
- The tab's slot → `docs/features/coach.md` (C2).
- The BW / +N / −N notation and the separators → CLAUDE.md "Conventions (LOCKED)".
- Display-unit conversion → CLAUDE.md architecture #4.

## Locked decisions

No autonomous process may change these; escalate to the human. Numbered PR1, PR2…; a number is never reused.

- **PR1 — Each overview row charts ONE variation: the one with the most finished working sets in the selected range; a
  tie goes to the catalog default, then to the most recent. No sets in range → the default, reading 'No data in
  range'. The detail opens on the same variation. Never two variations in one chart (metrics.md).** *(New lock
  2026-11-04, operator-approved.)*

## Current behaviour

**What the user sees.** The overview opens on 3M: the range's eyebrow ("LAST 3 MONTHS"), the range control, the
summary strip (Volume, Workouts, New PRs — `docs/metrics.md`), then "Exercises" — one row per exercise, in catalog
`sortOrder`. Each row shows the exercise's name, the variation it charts ("High bar", "Narrow · Neutral"; none for an
exercise without dimensions), a headline — "EST. 1RM" for a loaded exercise, "TOP ADDED" in the bodyweight notation
for a bodyweight-added one — a sparkline of the primary metric (Est. 1RM, or Added load), and a delta chip when the
range holds two or more days and the value changed; with no data in the range, "No data in range". Tapping a row opens its detail on the
same variation and range.

**Which exercises are listed.** `ExerciseCatalog.all` (built-in, plus active custom exercises) filtered to
`loadKind` `external` or `externalAdded` — stack and band exercises carry no kilograms and have no chartable series,
so they are not listed (they stay in History).

**The row's variation (PR1).** `ProgressUI.chosenVariationKey(for:sets:finishedSessionIDs:range:)` — pure, no
SwiftData. `ProgressChartView` reads the working sets and the finished sessions with `@Query` and passes them in; the
function keeps the exercise's sets that are working sets (`setKind == "working"`), belong to a finished session and
were logged inside the range (each set's own `loggedAt` — unlike the strip and the charts, which take whole workouts
by their day; `.all` has no bound), counts them per `variationKey` and returns:
- the key with the most sets;
- on a tie, the catalog default (`ProgressUI.defaultVariationKey`) when it is among the tied, otherwise the tied key
  whose latest set is the most recent — equal times fall to key order, so the answer never depends on hashing;
- with no such set, the catalog default — so the row reads "No data in range".

It is worked out at every read (CLAUDE.md architecture #5); nothing is stored. The row passes that ONE key to every
per-key repository query it makes. It reads `progressSeries` once per draw and takes from that one result the
sparkline, the delta chip (`ProgressUI.delta(of:)`: the last point minus the first, none under two points) and a loaded
exercise's headline (`ProgressUI.currentValue(of:)`: the last point); a bodyweight-added exercise's headline is
`topAddedLoadSet`. Its subtitle reads the same key's attributes, `ProgressUI.chosenAttributes(for:variationKey:)`
(`VariationFormatting.attributes`, with the catalog default filling any dimension the key lacks). Changing the range
re-chooses.

**Which workouts a range holds.** The strip, the rows' figures and the detail's readout, chart and per-day history
count WHOLE workouts by their day — one rule, `WorkoutPeriod` (`Utilities/WorkoutPeriod.swift`), which Coach's
summary also uses (`docs/features/agent-layer.md` "Read tools"). A range is read as whole days: its first day is the
calendar day of its start, its last day the calendar day of its end, in the phone's time zone; so 1M/3M/6M/1Y
(`ProgressRange.interval`, ending now) reach back to the whole of their first day, and All has no bound. A finished
workout is in the range when its day — its stored `dayKey`, or for an unreadable one the day of its `startedAt`
(`WorkoutDay`) — lies from the first day to the last, both included; every set goes with its workout, whatever its
own `loggedAt`. A workout in progress is in no range. In code: `WorkoutRepository.finishedSessions(range:)`
(`Repository/WorkoutRepository+Period.swift`) returns the range's finished workouts by that rule, and
`totalVolume(range:)`, `finishedSessionCount(range:)`, `newPRCount(range:)` (a record counts when the workout of the
set that made it is in the range; records stay relative to all prior history, the sets compared in one total order —
`loggedAt`, then `orderIndex`, then id; the count is the number of events of the one record walk,
`WorkoutRepository.recordEvents` in `Repository/WorkoutRepository+Records.swift`, which Coach's new records of a
period read too — `docs/features/agent-layer.md` "Read tools"), `progressSeries` and
`topAddedLoadSet` read their workouts from it. Only the row's variation chooser (PR1) still matches each set's `loggedAt`.

**A day's volume.** `progressSeries` gives one point per day. For volume it weighs each set with the body weight its
OWN workout stored, so two workouts of one day each count with their own; a bodyweight set whose workout stored none adds
nothing, and a day with no set that can be weighed has no point. What volume is → `docs/metrics.md`.

**The lines.** The row's sparkline and the detail's chart both draw straight lines between the real points, never
a smoothed curve.

**The strip's Volume cell.** `ProgressUI.volumeCellText` — pure — gives its text from `totalVolume(range:)`'s result:
"—" when the read failed, or when the volume is 0 and some working set of the range brought no kilograms (a stack or
band set, or a bodyweight set whose workout stored no body weight); otherwise the weight in the display unit, so an
empty range reads "0 lbs". It is the rule every session surface uses (`SetFormatting.sessionVolumeText`). The note
"N sets not counted (stack/band)" beneath the strip is unchanged (`docs/metrics.md`).

**The detail.** `ProgressDeepView(exerciseID:initialRange:initialAttributes:)` opens on the row's range and on the
row's variation (`chosenAttributes`, seeding its pickers). From then on the detail's variation pickers, range and
metric are its own state — a change there never flows back to the row. It shows the variation subtitle and one
segmented picker per dimension with more than one option; the readout of the selected metric with its delta chip; the
range control; the metric toggle (Est. 1RM / Volume, or Added load / Volume for a bodyweight-added exercise — never
Est. 1RM); a line chart when the range holds two or more days, otherwise "Not enough data in this range to chart.";
the personal records (all time, per variation — `docs/metrics.md`); and the per-day history inside the range. The
readout (`ProgressUI.currentValue(of:)`), its chip (`ProgressUI.delta(of:)`) and the chart read one `progressSeries`
result per draw; the chart leaves out a point whose day cannot be read, the readout and the chip use every point.

**Files.** `Views/ProgressChartView.swift` (`ProgressRange`, `ProgressUI`, `ProgressChartView`, `LiftOverviewRow`,
`ProgressDeepView`); the per-key queries in `Repository/WorkoutRepository.swift` ("Query 4: Progress Chart",
"Progress metric series", "Progress: top added load, range volume"); the period rule in
`Utilities/WorkoutPeriod.swift` and `Repository/WorkoutRepository+Period.swift`. Seed: `-uitestSeedProgress`
(`UITestSeed.seedProgress`).

## Rules for changing it

- **One variation per row and per chart** — every figure on a row reads the one chosen key, and the detail charts
  one key at a time (`docs/metrics.md` e1RM lock). Guard: `ProgressChosenVariationTests` (the chooser returns one
  key); that every row figure is fed that key is held by the code's shape (`LiftOverviewRow.variationKey`), with no
  separate test.
- **The chooser's rule** (PR1) — guard: `ProgressChosenVariationTests`: `testMostSets_wins`,
  `testTie_withTheDefault_goesToTheDefault`, `testTie_withoutTheDefault_goesToTheMostRecent`,
  `testNothingInRange_theDefault`, `testRange_changesTheAnswer`, `testOneStrayDefaultSet_doesNotTakeOver`,
  `testDip_noDimensions`, `testCustomExercise_sameRule`, `testActiveSessionsSets_ignored`, `testWarmUps_ignored`.
- **The row names its variation and the detail opens on it** — guard:
  `ProgressScreenshotTests/testOverviewRow_andDetail_readTheChosenVariation` (3M and 1Y, the selected segment) and
  `ProgressChosenVariationTests/testChosenAttributes_readFromTheKey`.
- **Whole workouts by their day** — every range figure takes its workouts from `WorkoutPeriod`, never a second copy
  of the rule. Guard: `WorkoutPeriodRangeTests` (a workout on the range's first day counts whole in the volume, the
  workout count and the new PRs, the day before's never; the last day is included; an active workout never; the
  trend follows the same rule; `WorkoutPeriod`'s days, its unreadable-day fallback and no range).
- **Each workout's own body weight in a day's volume** — guard: `WrongNumbersProgressSeriesTests`:
  `testVolume_twoWorkoutsOfOneDay_eachWeighedWithItsOwnBodyWeight`,
  `testVolume_aWorkoutWithoutBodyWeight_addsNothing_besideOneThatHasIt`.
- **The current value and the delta of one series** (the last point; the last minus the first, none under two points) —
  guard: `WrongNumbersProgressSeriesTests` (`testCurrentValueAndDelta_threeDays`, `testCurrentValueAndDelta_oneDay`,
  `testCurrentValueAndDelta_emptySeries`) and `ProgressHelpersTests` (`testWindowDelta_allTimeVsWindow_differ`,
  `testWindowDelta_singlePointIsNil`, `testWindowDelta_emptyIsNil`, `testCurrentValue_isMostRecentInWindow`).
- **One read of the series per draw, and straight lines** — neither has a test of its own; the pictures show the lines.
- **The Volume cell's "—"** — guard: `ProgressVolumeCellTests` (stack-only and unweighable-only ranges read "—", a
  positive volume beside a stack set reads its weight, a failed read "—", an empty range "0 lbs").
- **Nothing stored** (CLAUDE.md #5) — the chooser takes no store and writes nothing; no separate test.
- **Which exercises are listed** (external / externalAdded only) — `LoadKindAuditTests` guards the bodyweight-kind
  check; the list's filter itself has no test.
- **Wording** — "No data in range" and "Not enough data in this range to chart." are unguarded; the screenshots show
  them.

## Known issues

- An archived custom exercise's history can't be reached from Progress. → roadmap: (fm)
- No stack/band progress view. → roadmap: (cu)
- No seed logs stack or band sets, so no screenshot shows Progress's excluded-volume note. → roadmap: (v)

## History

Created 2026-11-04 with the first build of PR1; it has no archived original. The why behind every decision above is in
`docs/decisions.md`.
