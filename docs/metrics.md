# Metrics

Authoritative reference for FitLog's v1 metrics (volume, e1RM, PRs, plateau)
and the analytics substrate already captured for v2. Read before touching any
volume/e1RM/PR/analytics code.

## Metrics (v1)

- **Volume:** one convention — `Σ (load moved × reps)`. Bodyweight lifts count `(bodyweightKg + externalLoadKg) × reps`. **Dumbbell volume counts both dumbbells** (per-hand × reps × 2). If `bodyweightKg` is nil, flag/fall back to reps-only; never compute against 0. Volume IS summable across variations (the totals strip sums them); this is the ONE metric that aggregates. Dumbbell load is STORED per-hand; the ×2 applies to VOLUME ONLY, never to e1RM or the displayed load.
- **e1RM:** Epley `weight × (1 + reps/30)`, **loaded lifts only**, computed per `variationKey`. **LOCKED — e1RM is NEVER summed, averaged, or compared across variations.** WHY: different variations are different movements; there is no common 1RM across them, so a cross-variation or session-level e1RM is meaningless. Do NOT build a session-mean/aggregate e1RM. **Not shown for pull-up/dip** — use top added-load set / reps progression instead. For dumbbell, e1RM uses the **per-hand** load (NOT doubled).
- **PRs:** best e1RM, heaviest, best volume, most reps — per variation. (Promoted from v2 → v1.) **LOCKED:** PRs are computed LIVE at read time (never stored), use strictly-greater comparison (ties are not new PRs), and include the intra-session LIVE PR (a set logged this session can register as a PR immediately).

### Metrics per load mode (LOCKED, v9 — amends the rules above; the one home for the per-mode rules since 2026-10-12, operator-approved — docs/features/load-model.md LM7 points here)

The v9 explicit `loadMode` (external/bodyweight/added/assisted/stack/band) governs which metrics a set feeds. `external`/`bodyweight`/`added`/`assisted` are **kg-bearing** and behave exactly as above. `stack`/`band` carry NO kilograms:
- **Volume** — kg-bearing sets ONLY. `stack`/`band` contribute NOTHING. `sessionVolume` returns `excludedNonKgSetCount` (count of stack/band working sets) so a mixed kg+stack/band session **never reports a silently-incomplete total**. **DISPLAY RULE (Build 3d, LOCKED):** wherever a volume total that omits stack/band sets is shown — the session totals (SessionRow on Today/History, the Today hero card, History session-detail totals strip, the logger's totals strip and variation cards, Analytics noted-sessions list) AND the Progress screen's range total (its summary strip's Volume cell; `totalVolume(range:)` returns its own `excludedNonKgSetCount`, counted in the same pass as the figure) — when `excludedNonKgSetCount > 0` a plain-language note is appended — `SetFormatting.excludedVolumeNote(_:)` → "N sets not counted (stack/band)". (Amended 2026-10-10, operator-approved: the note applies to EVERY total that excludes stack/band sets; original in docs/decisions.md.) Distinct from `usedRepsOnlyFallback` (a kg-bearing set that merely lacked a bodyweight). Excluded centrally: `movedLoadKg` returns nil for non-kg-bearing modes, so every kg consumer inherits it.
- **e1RM** — unchanged; kg-bearing loaded lifts only; **NEVER for `stack`/`band`** (explicitly guarded, and their nil `externalLoadKg` already yields nil).
- **PRs** — `stack` gets **heaviest** (ordered by the ordinal `stackPosition`, WITHIN its own variation/exercise only — never compared across exercises) and **most reps**. `band` gets **most reps ONLY** — band labels have no inherent order, so there is NO meaningful "heaviest". The `heaviestMagnitude(for:)` helper returns `stackPosition` for `.stack`, nil for `.band`, and `externalLoadKg` for kg modes; per-`variationKey` scoping guarantees a stackPosition is never compared to a kg. Volume/e1RM PRs never register for stack/band (both are non-kg).
- **Plateau/stall** (optional): "flat N weeks," reused on logger nudge + Progress chart.

## Training load (Phase 5.4 slice 1)

- **LOCKED — Training load.** Training load uses rolling days, never calendar weeks: the working-set count of the last 7 days against the average 7-day count of the 4 weeks before it, shown as a plain ratio with no target zone. Kg volume is secondary, and carries the excluded stack/band count. Effort is RIR coverage and the count of sets at RIR 1 or less — a missing RIR is never 0. Days are keyed by the session's start. No e1RM is ever combined into load. *(New lock 2026-10-25, operator-approved.)*

How it is computed today (the readiness verdict's training context reads it — `docs/features/healthkit.md` "The verdict"):
- **The rows** — `WorkoutRepository.loadSetRows(since:calendar:)`, the ONE gatherer: every set of every FINISHED session that started at or after `since` (an active session is not counted), warm-ups flagged, as a `LoadSetRow` — the session, the workout's day — its stored day (`dayKey`) as the first moment of that day in the injected calendar, or for an unreadable stored day `calendar.startOfDay` of the session's start (never the set's own time), working or not, `movedLoadKg` (the volume rules above: the dumbbell ×2, bodyweight + added load, nil for stack/band and for an unweightable set), reps, the RIR as logged (nil stays nil) and `resolvedLoadMode.isKgBearing`.
- **The summary** — `TrainingLoadLogic.summary(rows:asOf:calendar:)` in `Utilities/TrainingLoad.swift` (pure, no SwiftData). Days count back from `asOf`'s day, today = day 1; a row after today is ignored. ACUTE = days 1–7: working sets, kg volume (kg-bearing working sets only, as `sessionVolume`) with `excludedNonKgSetCount` (stack/band working sets — counted as sets, never as kg) and `usedRepsOnlyFallback`, and distinct sessions. CHRONIC = days 8–35, uncoupled from the acute week: four 7-day blocks, each total ÷ 4 — a block with no session counts as 0 — for working sets, kg volume and sessions, carrying — as the acute side does — the four blocks' summed `excludedNonKgSetCount` and whether any used the reps-only fallback, with the number of blocks holding a session; nil when fewer than 2 do. The ratios, acute ÷ chronic, for working sets and for kg volume — no thresholds; nil without a chronic figure or when it is 0. The kg-volume ratio is also nil whenever EITHER side used the reps-only fallback (an unweightable set, so its kg is genuinely understated); a stack/band exclusion alone doesn't blank it — both sides carry their count. Days since the last session (0 = today). Effort, over the acute week's working sets: RIR coverage (logged ÷ working), the mean of the logged RIRs only, and the near-failure count (a logged RIR ≤ 1). No e1RM anywhere.
- **Guards** — `TrainingLoadTests` (the rolling 7-day window, the uncoupled chronic baseline and its 2-week minimum, the chronic side's carried stack/band count and fallback and the kg ratio's nil rule, stack and band in sets but not in kg, the fallback, RIR nil ≠ 0, the near-failure count) and `LoadSetRowsTests` (the gatherer applies the volume, stack/band and RIR rules, finished sessions only, keyed by the workout's stored day in the injected calendar, the start's day only for an unreadable one).

## Agent access (Phase 5.2 Build 7c)

The agent READS personal records via the `get_personal_records` tool (`AgentToolRegistry`), which
calls `WorkoutRepository.personalRecords` LIVE — no arithmetic in the tool layer. It faithfully carries
the LOCKED rules here: the four kinds PER VARIATION, per-load-mode applicability (no e1RM for
bodyweight-added/stack/band; stack heaviest is the `stackPosition` ordinal; band is most-reps only; no
volume/e1RM for stack/band), and — critically — **e1RM is never aggregated across variations** (there is
no "best overall"). Each record carries its VALUE and the DAY it was first set: the day of the workout
whose set first reached that value, the sets compared in one total order (`loggedAt`, then `orderIndex`,
then id), so a later tie never moves the day and the day never depends on fetch order. For a period the
tool also lists the NEW records set in it — the same events the Progress screen counts as "New PRs" for
that period, from one function — and the workout in progress marks the sets that are new records (the
intra-session LIVE PR above). Owner doc for the tool: `docs/features/agent-layer.md` ("Read tools");
scope reasoning: `docs/decisions.md` 2026-08-22 (Build 7c). (Amended 2026-12-29, operator-approved:
records carry their day, and the new records of a period and of the workout in progress are reported;
the original sentence — "It reports PR VALUES only, not the achieving session (that attribution is
fetch-order dependent on ties in the shared method)." — in docs/decisions.md.)

## Analytics substrate (already captured — no schema work needed for v2 analytics)
- Per-set loggedAt (inter-set rest), session startedAt/finishedAt (duration), status (filter "finished" to exclude abandoned), plus captured-but-unused: rir, setKind, bodyweightKg, session note.
- v2 analytics = queries + UI over existing data.
