# Analytics & bodyweight log

The Analytics tab and the standalone weigh-in log (`BodyweightEntry`). Read this
before touching the Analytics screen, the Settings weigh-in control, the
bodyweight backfill, or the `BodyweightEntry` model. **Phase 1 (Analytics) is
complete (closed 2026-07-25)** — five metrics live: bodyweight-over-time, rest
time, duration & density, RIR trend, and note↔performance.

## What it does
- **Weigh-in log:** the user logs a bodyweight measurement from Settings →
  Profile → Body Weight ("Log" button). Each tap APPENDS a `BodyweightEntry`
  (never overwrites). A confirmation line shows the most recent logged weight +
  its date/time.
- **Analytics tab:** a top-level tab (alongside Progress). Metrics so far:
  **bodyweight over time** — a line+dots chart of every logged weigh-in — and
  **rest time** — per-exercise average rest between working sets. Both share the
  1M/3M/6M/1Y/All range control. Tab icon is `chart.bar.xaxis` (distinct from
  Progress's `chart.line.uptrend.xyaxis`).
- **Rest time:** below bodyweight, a per-exercise average rest (m:ss). One row
  per exercise that was a rest candidate in range; "not enough data" when an
  exercise has too few valid gaps; empty-state when there's no rest data at all.
- **Workout duration & density:** two line charts below rest time — wall-clock
  duration (minutes) per finished session, and density (weight-unit/min = total
  volume ÷ duration) per finished session, each plotted at `startedAt`.
- **RIR trend:** a line chart of session-average RIR (reps in reserve) over time,
  below duration/density. Lower = training closer to failure (labelled, not
  axis-inverted); nil rir is excluded, never treated as 0.
- **Note ↔ performance (simple pairing):** a recent-first list of finished sessions
  that have a note, each paired with that session's total volume. Deliberately a
  plain pairing — NO sentiment/theme analysis (that's the Phase 5 LLM version, which
  Coach now answers — docs/features/coach.md C6). The user reads the note next to the number and spots patterns.
- **AI note analysis — ✅ REMOVED from this tab (Phase 5.2 Build 2c, shell-gate L7 — now retired; its last clause is coach.md C6).** The on-demand
  card that used to sit at the bottom of Analytics is gone: `NoteAnalysisCard`, `NoteAnalysisModel`,
  `NoteAnalysisComposition`, the `-uitestAgent…` launch arguments, its tests, and its
  `screenshots/agent-layer/` set were all deleted. The **Coach** surface replaced it — same job, over a
  free-text conversation instead of one fixed question. See [[coach]].
  **Metric #5 (the simple note↔volume pairing) is UNAFFECTED and stays** — see the next bullet.
- **Delete:** swipe-to-delete on the Recent weigh-ins list (Analytics). No edit
  or backdate in this version — log-at-now + delete only.

## Key files
- `Models/BodyweightEntry.swift` — the `@Model` (id, weightKg, loggedAt, note?).
- `Utilities/BodyweightBackfill.swift` — one-time v4→v5 copy of per-session
  `bodyweightKg` into `BodyweightEntry`.
- `FitLogApp.swift` — `fitLogModels` includes `BodyweightEntry` (schema v5);
  `runBodyweightBackfillIfNeeded()` runs the backfill once (flag-gated).
- `Views/AnalyticsView.swift` — the Analytics tab (bodyweight chart + range +
  list + delete, and the rest-time section).
- `Repository/WorkoutRepository.swift` — `averageRestByExercise(range:)` +
  `ExerciseRestAverage`; `sessionDurationSeries(range:)` /
  `sessionDensitySeries(range:)` + `SessionMetricPoint`.
- `FitLogTests/RestTimeTests.swift` — rest-time rule coverage.
- `FitLogTests/DurationDensityTests.swift` — duration/density rule coverage.
- `FitLogTests/RIRTrendTests.swift` — RIR-trend rule coverage.
  (`sessionAverageRIRSeries(range:)` lives in `WorkoutRepository.swift`.)
- `FitLogTests/NotePerformanceTests.swift` — note↔performance rule coverage.
  (`notedSessionsWithVolume(range:)` + `NotedSession` in `WorkoutRepository.swift`.)
- `ContentView.swift` — Analytics tab (`chart.bar.xaxis` icon).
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

### Rest time (LOCKED decisions)
7. **LOCKED — definition.** Rest = `loggedAt(next) − loggedAt(previous)` between
   two CONSECUTIVE sets of the SAME exercise within the SAME session.
8. **LOCKED — working sets only.** Filter to `setKind == "working"` FIRST, then
   take consecutive gaps — so warmups are excluded AND never break the chain
   (a warmup between two working sets does not split their gap).
9. **LOCKED — clamp 15s–8min, silent.** A gap counts only if
   `15s ≤ gap ≤ 480s`. Gaps outside are silently dropped (v1 — no UI indication).
10. **LOCKED — never across sessions.** Gaps are computed strictly within one
    session; the boundary between two sessions is never a gap.
11. **LOCKED — finished sessions only** (`status == "finished"`); active/abandoned
    sessions are excluded.
12. **LOCKED — per-exercise average.** Average of all valid clamped gaps per
    `exerciseID` across finished sessions in range. UI shows the m:ss average only
    when there is ≥1 valid gap; an exercise with ≥2 working sets in a session but
    0 valid gaps shows "not enough data" (never 0:00); no rest data at all →
    empty state consistent with the bodyweight empty state. **Rest is a DURATION —
    never apply kg/lb conversion to it.**

### Workout duration & density (LOCKED decisions)
13. **LOCKED — finished sessions only.** Both charts count a session iff
    `status == "finished"` AND `finishedAt != nil`. Active/abandoned/no-finish-time
    sessions are excluded.
14. **LOCKED — duration = wall-clock.** `finishedAt − startedAt`, in minutes —
    **intentionally includes rest and idle time** (NOT "active time"). One point per
    finished session at `startedAt`. Duration is minutes and is **never**
    unit-converted.
15. **LOCKED — density = total volume ÷ duration-in-minutes** → weight-unit/min,
    using the **existing `sessionVolume`** (Σ working-set moved-load × reps, incl. its
    bodyweight-nil → reps-only fallback). Do NOT invent a new volume path; do NOT
    compute against 0 for nil bodyweight.
16. **LOCKED — reps-only understatement is INTENDED (not a bug).** A session whose
    bodyweight-lift volume falls back to reps-only has a **slightly understated**
    density — consistent with how volume behaves everywhere. Documented so it is not
    later mistaken for a defect.
17. **LOCKED — 60s density floor.** Sessions shorter than 60s are excluded from
    density (avoid divide-by-tiny blowups); a session with 0 computed volume is also
    skipped (never plot 0). Such sessions may still appear on the **duration** chart.
18. **LOCKED — two line charts, gaps not zeroed.** Line + dots, one dot per
    qualifying session; `.linear` (no interpolation across missing/excluded points);
    never plot 0. Empty states are consistent with the bodyweight/rest empty states.
19. **LOCKED — units.** Density is weight-unit/min: convert **only the weight part**
    (kg/min → display/min) at render; storage/query stays kg, time always minutes.

### RIR trend (LOCKED decisions)
20. **LOCKED — session-average, working sets only.** One point per finished session
    (`status == "finished"`) at `startedAt`; the value is the mean RIR over that
    session's WORKING sets (warmups excluded).
21. **LOCKED — non-nil only; nil ≠ 0.** Average over working sets that have a NON-NIL
    `rir`; sets with `nil` rir are excluded entirely. **Never treat nil as 0** — nil =
    "not logged", 0 = "zero reps in reserve" (max effort). A logged **`rir == 0` IS
    included**.
22. **LOCKED — no-RIR session = gap.** A finished session with no rir on any working
    set produces NO point. No interpolation; never plot 0.
23. **LOCKED — inverted readability, honest axis.** On this chart **LOWER = closer to
    failure** (inverted vs. the other charts where up = more). Plot RIR **as-is** with
    the caption **"Lower = closer to failure"**; do NOT invert or transform the axis.
    Y-axis is the RIR value (reps in reserve).
24. **LOCKED — RIR is a COUNT, not a weight.** No weight-unit conversion; formatted as
    a number (one decimal is fine for an average). Empty state: "No RIR data yet. Log
    RIR on your sets."

### Note ↔ performance (LOCKED decisions)
25. **LOCKED — simple pairing, NO sentiment.** The list pairs each noted session with
    its volume and lets the USER spot patterns. **No computer judgment** of good/bad,
    no keyword tagging, no sentiment/theme analysis. Metric #5's manual note-versus-volume
    pairing stays. Coach can analyse notes too, but never replaces it. (Amended 2026-10-05,
    operator-approved; original in docs/decisions.md.)
26. **LOCKED — finished + noted only; note-centric.** A row appears iff
    `status == "finished"` AND the note is non-empty (nil / empty / whitespace-only
    are excluded, trimmed). Un-noted sessions are simply absent — this is a
    note-centric view, not a full session list.
27. **LOCKED — volume as-is via the existing path.** Volume = the existing
    `sessionVolume` (incl. bodyweight-nil → reps-only fallback); no new volume path,
    never computed against 0. Shows "—" only when the whole session's volume is 0
    under fallback (consistent with History/Home). Displayed in the user's weight
    unit (convert at render only).
28. **LOCKED — most-recent-first, full note.** Ordered by `startedAt` descending; the
    date uses `SessionFormatting.dateLabel` ("Wed · Jul 22"). The full note is **wrapped,
    not truncated** — the entire note is always visible (nothing hidden). Empty state:
    "No session notes yet. Add a note when you finish a workout."

Conventions: kg storage / display-unit conversion at the view layer (NOT applied
to rest, duration, or RIR — durations and RIR are counts, not weights; density and
note-row volume convert the weight part only); dark-mode adaptive (system colors); orange accent
(#FF9F0A, the app `AccentColor`); U+2212 for any minus (none appear yet — weights
are positive, durations/RIR non-negative, density non-negative).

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
- **✅ CLOSED — the card has MOVED OFF this tab** (Phase 5.2 Build 2c). What follows is the historical
  record of that decision; the card no longer exists.
- **LLM note analysis (ALONGSIDE metric #5, not superseding) — and MOVING OFF this tab in 5.2.**
  The real analysis shipped as the on-demand **AI note analysis card** (Phase 5.1 Build G) at the
  bottom of the tab. Per the offline principle (agent-layer A7) and the pairing rule (#25 above) it sits BESIDE the simple pairing (metric
  #5), which stays whole and offline — the card does NOT replace it. (The earlier note
  here that the LLM version would "supersede" #5 is retracted: offline-first requires #5
  to remain.) **The 2026-08-19 agent-first shell design gate (LOCK L7, now retired — its last clause is coach.md C6) decided the card's fate:
  it MOVES off this tab into the new full-screen agent surface, Coach, in the SAME build that
  ships Coach's answered state** — not before (no gap where a working feature is lost) and not
  after (no window where two agent surfaces run different prompt versions). **Metric #5 STAYS on
  this tab, unchanged** — LOCKED #3 is unaffected; it is the offline baseline, and once the card
  leaves, no agent functionality remains here. The same gate also renames this tab **Analytics →
  Stats**. See [[decisions]] 2026-08-19 + `docs/archive/features/agent-layer-2026-10-05.md` ("Agent surface (#10) — AS DESIGNED").
- Retire the `defaultBodyweightKg` constant entirely in a later cleanup pass.

## Changelog
- 2026-08-20 — **The AI note-analysis card was REMOVED from this tab** (Phase 5.2 Build 2c, L7 — now retired): Coach
  replaced it. Deleted `Views/NoteAnalysisCard.swift`, `Agent/NoteAnalysisModel.swift`,
  `Agent/NoteAnalysisComposition.swift`, `NoteAnalysisModelTests`, `NoteAnalysisScreenshotTests`, the
  `-uitestAgent…` arguments, and `screenshots/agent-layer/`. **Metric #5 — the simple note↔volume
  pairing — is UNTOUCHED and stays**: LOCKED #3 requires it, because it is the only note-versus-
  performance view that works with NO network, and Coach is cloud-only. Removing it would leave this tab
  broken offline. `StreamingTapProvider` and `MarkdownText` were KEPT — Coach uses both. Analytics
  screenshots were regenerated to reflect the card's absence. See [[coach]] and [[decisions]] 2026-08-20.
- 2026-08-19 — **Agent-first shell design gate (docs-only, nothing built): the AI note-analysis card
  will MOVE off this tab.** LOCK L7 (now retired; its last clause is coach.md C6) — the card relocates into **Coach** (the new full-screen agent
  surface, a cover from a fifth tab slot) in the SAME build that ships Coach's answered state; the
  simple note↔volume pairing (metric #5) STAYS here unchanged per the pairing rule (#25 above) and the offline principle (agent-layer A7), so the
  tab keeps working with no network. The gate also renames this tab **Analytics → Stats**. No code,
  layout, or metric change in this commit. Full lock: [[decisions]] 2026-08-19.
- 2026-08-18 — **Scoped the AI note analysis card** (Phase 5.1 Build J): added an exercise Picker
  (no default; run disabled until a pick), a shorter promptVersion-v2 answer (≤3 findings, each citing a
  tool figure), and markdown rendering of the answer (was raw markdown on screen). Metric #5 unchanged.
  Screenshots recaptured in `screenshots/agent-layer/`. Details in `docs/archive/features/agent-layer-2026-10-05.md`.
- 2026-08-17 — Added the **AI note analysis card** (Phase 5.1 Build G) at the bottom of
  the tab, directly below metric #5 (unchanged — LOCKED #3). On-demand (a Run button;
  never on appearance); fixed question stamped promptVersion "v1"; consent prompt for the
  `workout` scope on first tap (decline = no call); seven distinct states (idle / consent
  prompt / running+cancel / completed / degraded / failed / cancelled / consent declined);
  streamed text via a provider tap (LOCKED #2); no token/cost display. New files
  `Agent/NoteAnalysisModel.swift`, `Agent/NoteAnalysisComposition.swift`,
  `Agent/StreamingTapProvider.swift`, `Views/NoteAnalysisCard.swift`; `AnalyticsView`
  gains one trailing section. Details in `docs/archive/features/agent-layer-2026-10-05.md`. Screenshots in
  `screenshots/agent-layer/`.
- 2026-07-25 — Added **note ↔ performance (simple pairing)** — the LAST Phase 1
  metric (read-only over note/status/startedAt + existing `sessionVolume`; no schema
  change): `notedSessionsWithVolume` + `NotedSession` + `NotePerformanceTests`; a
  recent-first list of finished, noted sessions with volume. Deliberately no
  sentiment; the LLM version is a Phase 5 roadmap item.
- 2026-07-25 — Added **RIR trend** (session-average RIR over time, read-only over
  rir/setKind/sessionID/status/startedAt — no schema change): `sessionAverageRIRSeries`
  + `RIRTrendTests`; non-nil working-set rir only (nil≠0, rir=0 included), no-RIR
  session = gap, "Lower = closer to failure" caption, RIR as a count (not converted).
- 2026-07-25 — Added **workout duration & density** (two per-session line charts,
  read-only over startedAt/finishedAt/status + existing `sessionVolume` — no schema
  change): `sessionDurationSeries` / `sessionDensitySeries` + `SessionMetricPoint` +
  `DurationDensityTests`; wall-clock duration, density = volume/min with the 60s
  floor and the intended reps-only understatement.
- 2026-07-25 — Added **rest time** metric (per-exercise average, read-only over
  loggedAt/setKind/sessionID/status — no schema change): `averageRestByExercise`
  + `RestTimeTests` + AnalyticsView rest section. Analytics tab icon changed
  `chart.xyaxis.line` → `chart.bar.xaxis` (no longer shares Progress's icon).
- 2026-07-25 — Created. Schema v5 (`BodyweightEntry`) activated + guarded
  backfill; weigh-in log in Settings; Analytics tab with bodyweight-over-time
  chart; swipe-to-delete; session-start snapshot retargeted off
  `defaultBodyweightKg`.
