# Analytics & bodyweight log

The Analytics tab and the standalone weigh-in log (`BodyweightEntry`). Read this
before touching the Analytics screen, the Settings weigh-in control, the
bodyweight backfill, or the `BodyweightEntry` model. First Analytics feature
(v2 Phase 1); more metrics land here later.

## What it does
- **Weigh-in log:** the user logs a bodyweight measurement from Settings →
  Profile → Body Weight ("Log" button). Each tap APPENDS a `BodyweightEntry`
  (never overwrites). A confirmation line shows the most recent logged weight +
  its date/time.
- **Analytics tab:** a new top-level tab (alongside Progress). Its first and
  only metric this phase is **bodyweight over time** — a line+dots chart of
  every logged weigh-in, with a 1M/3M/6M/1Y/All range control and a
  "Recent weigh-ins" list.
- **Delete:** swipe-to-delete on the Recent weigh-ins list (Analytics). No edit
  or backdate in this version — log-at-now + delete only.

## Key files
- `Models/BodyweightEntry.swift` — the `@Model` (id, weightKg, loggedAt, note?).
- `Utilities/BodyweightBackfill.swift` — one-time v4→v5 copy of per-session
  `bodyweightKg` into `BodyweightEntry`.
- `FitLogApp.swift` — `fitLogModels` includes `BodyweightEntry` (schema v5);
  `runBodyweightBackfillIfNeeded()` runs the backfill once (flag-gated).
- `Views/AnalyticsView.swift` — the Analytics tab (chart + range + list + delete).
- `Views/SettingsView.swift` — the weigh-in "Log" control + last-logged line.
- `Views/TodayView.swift` — `mostRecentBodyweightKg()` snapshot at session start.
- `Utilities/UITestSeed.swift` — seeds `BodyweightEntry` rows for screenshots.
- `FitLogUITests/AnalyticsScreenshotTests.swift` — screenshot driver.
- `FitLogTests/BodyweightMigrationTests.swift` — migration + backfill proof.

## How it works
- `BodyweightEntry` is stored in kg (like all weights); display converts to the
  user's unit at render only (`UnitConversion`).
- **Schema v5** = adding the `BodyweightEntry` model. That is a SwiftData
  *lightweight* migration (new model → new table, no plan needed). The **data
  copy** (per-session `bodyweightKg` → one entry each) is a **guarded one-time
  launch pass**, `BodyweightBackfill.run`, gated on the UserDefaults flag
  `didBackfillBodyweight_v5` — mirroring `runGhostCleanupIfNeeded()`. The flag is
  set only on success, so a transient failure retries next launch.
- Chart: one `PointMark` per entry at its `loggedAt`; consecutive points joined
  by a `LineMark` with `.linear` interpolation. Range filters entries to the
  selected window; the y-axis auto-scales excluding zero.
- Settings "Log": parses the input, converts display→kg, inserts a
  `BodyweightEntry(loggedAt: now)`, clears the field. The most-recent entry (by
  `loggedAt`) drives both the confirmation line and the session-start snapshot.

## LOCKED decisions
1. **LOCKED — Weigh-in log is append-only; log-at-now + delete only.** No edit,
   no backdate in this version. WHY: keeps the log an honest measurement record;
   editing/backdating invites rewriting history and needs its own design pass.
2. **LOCKED — `bodyweightKg` STAYS on `WorkoutSession` (copy, never move).** Lift
   math (volume/e1RM for bodyweight lifts, see [[metrics]]) still reads the
   session's own historical `bodyweightKg`. The backfill copies it forward; it
   does not remove or null it.
3. **LOCKED — session-start weight sources the most recent `BodyweightEntry`**
   (by `loggedAt`), not the retired `defaultBodyweightKg` UserDefaults key. If no
   entry exists, the snapshot is nil (same as the old empty-field behavior).
4. **LOCKED — migration approach: guarded one-time launch pass, NOT a custom
   `SchemaMigrationPlan` stage.** WHY: the app has no `VersionedSchema`/
   `SchemaMigrationPlan` machinery; it uses automatic lightweight migration. A
   flag-gated launch pass matches the existing `runGhostCleanupIfNeeded()`
   precedent and is far less risk than introducing staged-migration
   infrastructure for a purely additive copy.
5. **LOCKED — bodyweight chart plots ALL entries as-is; no averaging.** Two
   same-day weigh-ins = two dots. WHY: averaging hides intraday/measurement
   variation the user chose to record.
6. **LOCKED — no interpolation, no fabricated points, never plot 0.** Only real
   entries are plotted; the line is `.linear` (no smoothing that would imply an
   unmeasured value); missing data is simply absence of points, never a zero.
   Empty state (no entries in range): "No bodyweight data yet. Log it in Settings."

Conventions: kg storage / display-unit conversion at the view layer; dark-mode
adaptive (system colors); orange accent (#FF9F0A, the app `AccentColor`); U+2212
for any minus (none appear yet — all weights are positive).

## Edge cases & nuances
- `defaultBodyweightKg` UserDefaults key is **retired** — no longer read or
  written by Settings or session start. The constant is left defined (unused) to
  avoid churn; `UITestSeed` still sets it for legacy paths but nothing reads it
  for bodyweight snapshotting. Safe to remove in a later cleanup.
- Single entry in range → one dot, no line (a line needs two points). Correct.
- Recent-weigh-ins list is range-scoped to match the chart; delete an older
  entry by switching to a wider range (e.g. All).
- Backfill is authoritative-once: in UI-test seeds the flag is pre-set so seeded
  `BodyweightEntry` rows are not duplicated by a launch backfill.

## Open items
- Dark-mode screenshot capture: the screen is theme-adaptive, but the screenshot
  harness rendered light on the shared simulator (device-appearance toggle didn't
  win over persisted app appearance). Cosmetic; feature adapts correctly.
- Future metrics on this tab: rest-time, duration/density, RIR trends,
  note↔performance (see [[roadmap]] Phase 1 scope).
- Retire the `defaultBodyweightKg` constant entirely in a later cleanup pass.

## Changelog
- 2026-07-25 — Created. Schema v5 (`BodyweightEntry`) activated + guarded
  backfill; weigh-in log in Settings; Analytics tab with bodyweight-over-time
  chart; swipe-to-delete; session-start snapshot retargeted off
  `defaultBodyweightKg`.
