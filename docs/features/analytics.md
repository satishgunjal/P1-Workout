# Analytics

The Stats tab (named Analytics in code and docs) — five read-only metrics over the workout log — and the standalone
weigh-in log (`BodyweightEntry`) that feeds the bodyweight chart and each new workout's bodyweight.

## Scope

**Owns:** the weigh-in log (the Settings control, `BodyweightEntry`, the one-time bodyweight backfill, the
session-start bodyweight snapshot); the Analytics screen and its five metrics — bodyweight over time, rest time,
workout duration and density, RIR trend, and note ↔ performance — with their queries in `WorkoutRepository`.

**Does not own** (each is a pointer, never restated here):
- The tab's slot and its "Stats" label → `docs/features/coach.md` (C2).
- Volume (`sessionVolume`, the reps-only fallback) and e1RM → `docs/metrics.md`; volume per load mode and the
  excluded-volume note → `docs/features/load-model.md` (LM7).
- The 1M/3M/6M/1Y/All range control, shared with Progress → `docs/features/progress.md`.
- Coach's analysis of notes → `docs/features/coach.md` (C6) and `docs/features/agent-layer.md` (A7).
- Coach's `log_bodyweight` → `docs/features/agent-layer.md`.
- Coach reading the weigh-ins (`get_body_weight`, only weigh-ins above 0) → `docs/features/agent-layer.md` "Read
  tools".
- Display-unit conversion → CLAUDE.md architecture #4.

## Locked decisions

No autonomous process may change these; escalate to the human. Numbered AN1, AN2…; a number is never reused. Each
rule's text is quoted exactly — wording, spacing and line layout — from the original doc
(`docs/archive/features/analytics-2026-10-12.md`). The numbers match the old #1–#28.

### Weigh-in log and bodyweight chart

**AN1**

**LOCKED — Weigh-in log is append-only; log-at-now + delete only.** No edit,
   no backdate in this version. WHY: keeps the log an honest measurement record;
   editing/backdating invites rewriting history and needs its own design pass.

*formerly #1 · decisions.md: 2026-07-25 — v2 Phase 1: weigh-in log + Analytics tab (bodyweight over time)*

**AN2**

**LOCKED — `bodyweightKg` STAYS on `WorkoutSession` (copy, never move).** Lift
   math (volume/e1RM for bodyweight lifts, see [[metrics]]) still reads the
   session's own historical `bodyweightKg`. The backfill copies it forward; it
   does not remove or null it.

*formerly #2 · decisions.md: 2026-07-25 — v2 Phase 1: weigh-in log + Analytics tab (bodyweight over time)*

**AN3**

**LOCKED — session-start weight sources the most recent `BodyweightEntry`**
   (by `loggedAt`), not the retired `defaultBodyweightKg` UserDefaults key. If no
   entry exists, the snapshot is nil (same as the old empty-field behavior).

*formerly #3 · decisions.md: 2026-07-25 — v2 Phase 1: weigh-in log + Analytics tab (bodyweight over time)*

**AN4**

**LOCKED — migration approach: guarded one-time launch pass, NOT a custom
   `SchemaMigrationPlan` stage.** WHY: the app has no `VersionedSchema`/
   `SchemaMigrationPlan` machinery; it uses automatic lightweight migration. A
   flag-gated launch pass matches the existing `runGhostCleanupIfNeeded()`
   precedent and is far less risk than introducing staged-migration
   infrastructure for a purely additive copy.

*formerly #4 · decisions.md: 2026-07-25 — v2 Phase 1: weigh-in log + Analytics tab (bodyweight over time)*

**AN5**

**LOCKED — bodyweight chart plots ALL entries as-is; no averaging.** Two
   same-day weigh-ins = two dots. WHY: averaging hides intraday/measurement
   variation the user chose to record.

*formerly #5 · decisions.md: 2026-07-25 — v2 Phase 1: weigh-in log + Analytics tab (bodyweight over time)*

**AN6**

**LOCKED — no interpolation, no fabricated points, never plot 0.** Only real
   entries are plotted; the line is `.linear` (no smoothing that would imply an
   unmeasured value); missing data is simply absence of points, never a zero.
   Empty state (no entries in range): "No bodyweight data yet. Log it in Settings."

*formerly #6 · decisions.md: 2026-07-25 — v2 Phase 1: weigh-in log + Analytics tab (bodyweight over time)*

### Rest time

**AN7**

**LOCKED — definition.** Rest = `loggedAt(next) − loggedAt(previous)` between
   two CONSECUTIVE sets of the SAME exercise within the SAME session.

*formerly #7 · decisions.md: 2026-07-25 — Analytics #2: rest time; Analytics icon; screenshot convention*

**AN8**

**LOCKED — working sets only.** Filter to `setKind == "working"` FIRST, then
   take consecutive gaps — so warmups are excluded AND never break the chain
   (a warmup between two working sets does not split their gap).

*formerly #8 · decisions.md: 2026-07-25 — Analytics #2: rest time; Analytics icon; screenshot convention*

**AN9**

**LOCKED — clamp 15s–8min, silent.** A gap counts only if
   `15s ≤ gap ≤ 480s`. Gaps outside are silently dropped (v1 — no UI indication).

*formerly #9 · decisions.md: 2026-07-25 — Analytics #2: rest time; Analytics icon; screenshot convention*

**AN10**

**LOCKED — never across sessions.** Gaps are computed strictly within one
    session; the boundary between two sessions is never a gap.

*formerly #10 · decisions.md: 2026-07-25 — Analytics #2: rest time; Analytics icon; screenshot convention*

**AN11**

**LOCKED — finished sessions only** (`status == "finished"`); active/abandoned
    sessions are excluded.

*formerly #11 · decisions.md: 2026-07-25 — Analytics #2: rest time; Analytics icon; screenshot convention*

**AN12**

**LOCKED — per-exercise average.** Average of all valid clamped gaps per
    `exerciseID` across finished sessions in range. UI shows the m:ss average only
    when there is ≥1 valid gap; an exercise with ≥2 working sets in a session but
    0 valid gaps shows "not enough data" (never 0:00); no rest data at all →
    empty state consistent with the bodyweight empty state. **Rest is a DURATION —
    never apply kg/lb conversion to it.**

*formerly #12 · decisions.md: 2026-07-25 — Analytics #2: rest time; Analytics icon; screenshot convention*

### Workout duration and density

**AN13**

**LOCKED — finished sessions only.** Both charts count a session iff
    `status == "finished"` AND `finishedAt != nil`. Active/abandoned/no-finish-time
    sessions are excluded.

*formerly #13 · decisions.md: 2026-07-25 — Analytics #3: workout duration & density (two per-session charts)*

**AN14**

**LOCKED — duration = wall-clock.** `finishedAt − startedAt`, in minutes —
    **intentionally includes rest and idle time** (NOT "active time"). One point per
    finished session at `startedAt`. Duration is minutes and is **never**
    unit-converted.

*formerly #14 · decisions.md: 2026-07-25 — Analytics #3: workout duration & density (two per-session charts)*

**AN15**

**LOCKED — density = total volume ÷ duration-in-minutes** → weight-unit/min,
    using the **existing `sessionVolume`** (Σ working-set moved-load × reps, incl. its
    bodyweight-nil → reps-only fallback). Do NOT invent a new volume path; do NOT
    compute against 0 for nil bodyweight.

*formerly #15 · decisions.md: 2026-07-25 — Analytics #3: workout duration & density (two per-session charts)*

**AN16**

**LOCKED — reps-only understatement is INTENDED (not a bug).** A session whose
    bodyweight-lift volume falls back to reps-only has a **slightly understated**
    density — consistent with how volume behaves everywhere. Documented so it is not
    later mistaken for a defect.

*formerly #16 · decisions.md: 2026-07-25 — Analytics #3: workout duration & density (two per-session charts)*

**AN17**

**LOCKED — 60s density floor.** Sessions shorter than 60s are excluded from
    density (avoid divide-by-tiny blowups); a session with 0 computed volume is also
    skipped (never plot 0). Such sessions may still appear on the **duration** chart.

*formerly #17 · decisions.md: 2026-07-25 — Analytics #3: workout duration & density (two per-session charts)*

**AN18**

**LOCKED — two line charts, gaps not zeroed.** Line + dots, one dot per
    qualifying session; `.linear` (no interpolation across missing/excluded points);
    never plot 0. Empty states are consistent with the bodyweight/rest empty states.

*formerly #18 · decisions.md: 2026-07-25 — Analytics #3: workout duration & density (two per-session charts)*

**AN19**

**LOCKED — units.** Density is weight-unit/min: convert **only the weight part**
    (kg/min → display/min) at render; storage/query stays kg, time always minutes.

*formerly #19 · decisions.md: 2026-07-25 — Analytics #3: workout duration & density (two per-session charts)*

### RIR trend

**AN20** *(Amended 2026-11-15, operator-approved; original kept below.)*

**LOCKED — session-average, working sets only.** One point per finished session
    (`status == "finished"`) at `startedAt`; the value is the mean RIR over that
    session's WORKING sets (warmups excluded). "Finished" here means the status
    ALONE: no finish time is required, unlike AN13 — this chart plots at `startedAt`
    and uses no duration.

Original, verbatim:

> **LOCKED — session-average, working sets only.** One point per finished session
>     (`status == "finished"`) at `startedAt`; the value is the mean RIR over that
>     session's WORKING sets (warmups excluded).

*formerly #20 · decisions.md: 2026-07-25 — Analytics #4: RIR trends (session-average over time) · amended 2026-11-15 by operator decision (wording approved)*

**AN21**

**LOCKED — non-nil only; nil ≠ 0.** Average over working sets that have a NON-NIL
    `rir`; sets with `nil` rir are excluded entirely. **Never treat nil as 0** — nil =
    "not logged", 0 = "zero reps in reserve" (max effort). A logged **`rir == 0` IS
    included**.

*formerly #21 · decisions.md: 2026-07-25 — Analytics #4: RIR trends (session-average over time)*

**AN22**

**LOCKED — no-RIR session = gap.** A finished session with no rir on any working
    set produces NO point. No interpolation; never plot 0.

*formerly #22 · decisions.md: 2026-07-25 — Analytics #4: RIR trends (session-average over time)*

**AN23**

**LOCKED — inverted readability, honest axis.** On this chart **LOWER = closer to
    failure** (inverted vs. the other charts where up = more). Plot RIR **as-is** with
    the caption **"Lower = closer to failure"**; do NOT invert or transform the axis.
    Y-axis is the RIR value (reps in reserve).

*formerly #23 · decisions.md: 2026-07-25 — Analytics #4: RIR trends (session-average over time)*

**AN24**

**LOCKED — RIR is a COUNT, not a weight.** No weight-unit conversion; formatted as
    a number (one decimal is fine for an average). Empty state: "No RIR data yet. Log
    RIR on your sets."

*formerly #24 · decisions.md: 2026-07-25 — Analytics #4: RIR trends (session-average over time)*

### Note ↔ performance

**AN25**

**LOCKED — simple pairing, NO sentiment.** The list pairs each noted session with
    its volume and lets the USER spot patterns. **No computer judgment** of good/bad,
    no keyword tagging, no sentiment/theme analysis. Metric #5's manual note-versus-volume
    pairing stays. Coach can analyse notes too, but never replaces it. (Amended 2026-10-05,
    operator-approved; original in docs/decisions.md.)

*formerly #25 · decisions.md: 2026-07-25 — Analytics #5 (LAST Phase 1): note↔performance (simple pairing); 2026-10-05 — Docs restructure R2b: agent-layer.md holds current truth only, with its locked decisions numbered A1–A48 (the 2026-10-05 amendment)*

**AN26** *(Amended 2026-11-15, operator-approved; original kept below.)*

**LOCKED — finished + noted only; note-centric.** A row appears iff
    `status == "finished"` AND the note is non-empty (nil / empty / whitespace-only
    are excluded, trimmed). "Finished" here means the status ALONE: no finish time
    is required, unlike AN13 — this list uses no duration. Un-noted sessions are
    simply absent — this is a note-centric view, not a full session list.

Original, verbatim:

> **LOCKED — finished + noted only; note-centric.** A row appears iff
>     `status == "finished"` AND the note is non-empty (nil / empty / whitespace-only
>     are excluded, trimmed). Un-noted sessions are simply absent — this is a
>     note-centric view, not a full session list.

*formerly #26 · decisions.md: 2026-07-25 — Analytics #5 (LAST Phase 1): note↔performance (simple pairing) · amended 2026-11-15 by operator decision (wording approved)*

**AN27** *(Amended 2026-10-18, operator-approved; original kept below.)*

**LOCKED — volume as-is via the existing path.** Volume = the existing
    `sessionVolume` (incl. bodyweight-nil → reps-only fallback); no new volume path,
    never computed against 0. Shows "—" only when nothing contributed kg — the volume
    is 0, and some set was stack or band, or used the reps-only fallback (consistent
    with History/Home). Displayed in the user's weight
    unit (convert at render only).

Original, verbatim:

> **LOCKED — volume as-is via the existing path.** Volume = the existing
>     `sessionVolume` (incl. bodyweight-nil → reps-only fallback); no new volume path,
>     never computed against 0. Shows "—" only when the whole session's volume is 0
>     under fallback (consistent with History/Home). Displayed in the user's weight
>     unit (convert at render only).

*formerly #27 · decisions.md: 2026-07-25 — Analytics #5 (LAST Phase 1): note↔performance (simple pairing) · amended 2026-10-18 by operator decision (wording approved)*

**AN28**

**LOCKED — most-recent-first, full note.** Ordered by `startedAt` descending; the
    date uses `SessionFormatting.dateLabel` ("Wed · Jul 22"). The full note is **wrapped,
    not truncated** — the entire note is always visible (nothing hidden). Empty state:
    "No session notes yet. Add a note when you finish a workout."

*formerly #28 · decisions.md: 2026-07-25 — Analytics #5 (LAST Phase 1): note↔performance (simple pairing)*

## Current behaviour

### The weigh-in log
Settings → the **Body Weight** row (in the Workouts group; its value is the last weigh-in in the display unit, or
"None") → the Body Weight screen: the weight field, the unit and a **Log** button. Logging converts the typed value
to kg and inserts `BodyweightEntry(weightKg:, loggedAt: now)` through `WriteCommandExecutor.logBodyweight` (AN1), then
clears the field; the screen stays open. Its footnote reads "Last logged: <weight> · <date, time>" from the most
recent entry, or "No weight logged yet", then "Each weigh-in is added to your history."
Files: `Views/SettingsBodyWeightView.swift`, `Views/SettingsView.swift` (the row),
`Models/BodyweightEntry.swift` (`id`, `weightKg`, `loggedAt`, `note`),
`Agent/WriteCommandExecutor.swift`.

### The session-start bodyweight
A new workout snapshots the most recent entry's weight into `WorkoutSession.bodyweightKg` (AN3) — `SessionFactory`'s
`mostRecentBodyweightKg`, used by Today's start and by Coach's `start_session`; nil with no entries.
`WorkoutSession.bodyweightKg` is never nulled (AN2). `UserDefaultsKeys.defaultBodyweightKg` is no longer read for
this; only `UITestSeed` still sets it.
Files: `Utilities/SessionFactory.swift`, `Models/WorkoutSession.swift`.

### The bodyweight backfill
`BodyweightBackfill.run` copies each session's `bodyweightKg` into one `BodyweightEntry` (at the session's
`startedAt`), once — `FitLogApp.runBodyweightBackfillIfNeeded()`, gated on `didBackfillBodyweight_v5`, which is set
only on success (AN4). UI-test seeds pre-set that flag, so seeded weigh-ins are not duplicated by a launch backfill. The
app has no `SchemaMigrationPlan`; schema changes are lightweight migrations.
Files: `Utilities/BodyweightBackfill.swift`, `FitLogApp.swift`.

### The Analytics screen
Tab label "Stats", icon `chart.bar.xaxis` — distinct from Progress's `chart.line.uptrend.xyaxis` — navigation title
"Analytics"; the range control defaults to 3M.
- **Bodyweight:** one point per entry in range plus a `.linear` line, y-axis not forced to zero (AN5, AN6); a single
  entry is one dot with no line. Below it, "Recent weigh-ins" lists the entries in range, newest first, with
  swipe-to-delete (an older entry is reached by widening the range).
- **Rest time** (`averageRestByExercise`): per-exercise m:ss averages (AN7–AN12) — working sets fetched first,
  grouped by session and exercise, ordered by `loggedAt`, gaps kept when 15 ≤ gap ≤ 480 seconds (inline
  literals). An exercise with no valid gap shows "Not enough data"; with no rest data at all, "No rest data yet. Log a
  few sets."
- **Duration and density** (`sessionDurationSeries`, `sessionDensitySeries`): finished sessions with a `finishedAt`;
  density uses `sessionVolume` and skips sessions under 60 s or with 0 volume (AN13–AN19); density is labelled
  "<unit>/min", duration "min".
- **RIR trend** (`sessionAverageRIRSeries`): finished sessions (status alone — no finish time needed), working sets
  with a non-nil RIR (AN20–AN24), caption "Lower = closer to failure".
- **Note ↔ performance** (`notedSessionsWithVolume`): finished sessions (status alone — no finish time needed) with a
  non-empty trimmed note, ordered by `startedAt`, newest first, each with its date, its volume, the full note,
  and the excluded-volume note when stack or band sets were left out (AN25–AN28). Each row's date is the workout's
  stored day through `SessionFormatting.dateLabel(for:)` (`AnalyticsView.noteDateText(for:)` — the stored `dayKey`, or
  for an unreadable one the moment's day in the phone's zone; `docs/features/history.md` "The date line"): each
  `NotedSession` carries the stored `dayKey`, unchanged, beside `date` (`startedAt`, which orders the list). The volume shows "—" when the session used the reps-only fallback and its
  volume is 0, or when its volume is 0 and some set was stack or band (`SetFormatting.sessionVolumeText`, shared with
  the session surfaces — `docs/features/load-model.md` "The excluded-volume note").
Rest, duration and RIR are never unit-converted; density and note-row volume convert the weight part only. The
screen uses system colours, so it adapts to dark mode, and the orange accent `#FF9F0A` (the app's `AccentColor`); any
minus sign on it is the real minus U+2212 (none appears today — weights, durations, RIR and density are
non-negative).
Files: `Views/AnalyticsView.swift`, `Repository/WorkoutRepository.swift`, `Views/ProgressChartView.swift` (the
range values).

## Rules for changing it

Each invariant and its guard. "NO GUARD" means nothing fails if it breaks.

- **The v5 migration and the backfill copy bodyweight forward, once** (AN2, AN4). → `BodyweightMigrationTests`.
- **Rest time: working sets first, the 15 s–8 min clamp, within a session, finished only, "not enough data"** (AN7–AN12).
  → `RestTimeTests`.
- **Duration and density: finished only, wall-clock, the 60 s floor, the reps-only understatement** (AN13–AN19). →
  `DurationDensityTests`.
- **RIR trend: non-nil only, `rir == 0` included, warm-ups excluded, no-RIR session = no point** (AN20–AN22). →
  `RIRTrendTests`.
- **Note ↔ performance: noted and finished only, newest first** (AN26, AN28). → `NotePerformanceTests`.
- **Note ↔ performance: each row's date is the workout's stored day; the order stays by `startedAt`** (AN28). →
  `WorkoutDayDateLineTests` (`testAnalyticsNoteRow_dateIsTheStoredDay`,
  `testNotedSession_carriesTheStoredDay_orderStaysByTheMoment`).
- **Charts, empty states, captions and the tab icon** (AN5, AN6, AN18, AN23, AN24, AN28). →
  `AnalyticsScreenshotTests`; ui-reviewer checks the Analytics screen against these locks.
- **Append-only weigh-ins, no edit or backdate** (AN1). → NO GUARD (ui-reviewer checks it).
- **No unit conversion on rest, duration and RIR** (AN12, AN14, AN24). → NO GUARD beyond ui-reviewer.

## Known issues

- `UserDefaultsKeys.defaultBodyweightKg` is retired but still defined, and `UITestSeed` still sets it. → roadmap: (cs)
- The weigh-in field is cleared even when the save fails (the toast reports the failure, but the typed value is lost).
  → roadmap: (cs)

## History

The original doc, verbatim and not authoritative: `docs/archive/features/analytics-2026-10-12.md` — including the
removed AI note-analysis card's story and the changelog. The why behind every decision above is in
`docs/decisions.md`. No changelog and no build-by-build narrative here.

### Mapping table — old labels to new homes

| Old label or position | New home |
| --- | --- |
| LOCKED #1–#28 (including #25's 2026-10-05 amendment, kept verbatim) | AN1–AN28 |
| "Conventions" paragraph (kg storage, no conversion of rest/duration/RIR, dark-mode system colours, the `#FF9F0A` accent, U+2212) | Current behaviour "The Analytics screen" (all of it) |
| "What it does", "Key files", "How it works" | Current behaviour |
| "AI note analysis — REMOVED" (shell-gate L7) | retired — fulfilled (the card was removed 2026-08-20); `docs/features/coach.md` C6 and its mapping table |
| "LOCKED #3" (agent-layer's offline principle, cited here) | `docs/features/agent-layer.md` A7 |
| "LOCKED #2" (agent-layer's streaming lock, cited in the changelog) | `docs/features/agent-layer.md` A9 |
| "Edge cases & nuances" | Current behaviour; the retired `defaultBodyweightKg` → Known issues (cs) |
| "Open items" — the card moving off this tab | retired — fulfilled (moved to Coach, then removed) |
| "Open items" — retire `defaultBodyweightKg` | Known issues (cs) |
| "Changelog" | History (the archive) |
