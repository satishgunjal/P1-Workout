# Metrics

Authoritative reference for FitLog's v1 metrics (volume, e1RM, PRs, plateau)
and the analytics substrate already captured for v2. Read before touching any
volume/e1RM/PR/analytics code.

## Metrics (v1)

- **Volume:** one convention — `Σ (load moved × reps)`. Bodyweight lifts count `(bodyweightKg + externalLoadKg) × reps`. **Dumbbell volume counts both dumbbells** (per-hand × reps × 2). If `bodyweightKg` is nil, flag/fall back to reps-only; never compute against 0. Volume IS summable across variations (the totals strip sums them); this is the ONE metric that aggregates. Dumbbell load is STORED per-hand; the ×2 applies to VOLUME ONLY, never to e1RM or the displayed load.
- **e1RM:** Epley `weight × (1 + reps/30)`, **loaded lifts only**, computed per `variationKey`. **LOCKED — e1RM is NEVER summed, averaged, or compared across variations.** WHY: different variations are different movements; there is no common 1RM across them, so a cross-variation or session-level e1RM is meaningless. Do NOT build a session-mean/aggregate e1RM. **Not shown for pull-up/dip** — use top added-load set / reps progression instead. For dumbbell, e1RM uses the **per-hand** load (NOT doubled).
- **PRs:** best e1RM, heaviest, best volume, most reps — per variation. (Promoted from v2 → v1.) **LOCKED:** PRs are computed LIVE at read time (never stored), use strictly-greater comparison (ties are not new PRs), and include the intra-session LIVE PR (a set logged this session can register as a PR immediately).
- **Plateau/stall** (optional): "flat N weeks," reused on logger nudge + Progress chart.

## Analytics substrate (already captured — no schema work needed for v2 analytics)
- Per-set loggedAt (inter-set rest), session startedAt/finishedAt (duration), status (filter "finished" to exclude abandoned), plus captured-but-unused: rir, setKind, bodyweightKg, session note.
- v2 analytics = queries + UI over existing data.
