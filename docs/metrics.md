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

## Agent access (Phase 5.2 Build 7c)

The agent can now READ personal records via the `get_personal_records` tool (`AgentToolRegistry`), which
calls `WorkoutRepository.personalRecords` LIVE — no arithmetic in the tool layer. It faithfully carries
the LOCKED rules here: the four kinds PER VARIATION, per-load-mode applicability (no e1RM for
bodyweight-added/stack/band; stack heaviest is the `stackPosition` ordinal; band is most-reps only; no
volume/e1RM for stack/band), and — critically — **e1RM is never aggregated across variations** (there is
no "best overall"). It reports PR VALUES only, not the achieving session (that attribution is fetch-order
dependent on ties in the shared method). Owner doc for the tool: `docs/features/agent-layer.md`
("Read tools"); scope reasoning: `docs/decisions.md` 2026-08-22 (Build 7c).

## Analytics substrate (already captured — no schema work needed for v2 analytics)
- Per-set loggedAt (inter-set rest), session startedAt/finishedAt (duration), status (filter "finished" to exclude abandoned), plus captured-but-unused: rir, setKind, bodyweightKg, session note.
- v2 analytics = queries + UI over existing data.
