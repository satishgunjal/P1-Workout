# Decision log

Chronological log of design/architecture decisions (newest first). Check this
file — especially Rejected/Reverted entries — before making any architectural
proposal. Entry format: date · title · Status · Decision · Why · Alternatives.

---

## 2026-07-25 — v2 Phase 1: weigh-in log + Analytics tab (bodyweight over time)
**Status:** Adopted

**Decision:** Shipped the standalone weigh-in log (`BodyweightEntry`, schema v5)
and the first Analytics screen. Details + all locked design defaults live in
`docs/features/analytics.md` (authoritative). Summary:
- New `@Model BodyweightEntry(id, weightKg, loggedAt, note?)`, stored in kg.
- Settings Profile "Body Weight" is now a **log action** (append a weigh-in),
  not a single-value overwrite; shows the last-logged confirmation line.
- New **Analytics** tab (alongside Progress): bodyweight-over-time line+dots
  chart, 1M/3M/6M/1Y/All ranges, Recent-weigh-ins list with swipe-to-delete.

**Four locked design defaults** (see analytics.md for WHY):
1. Weigh-in log is **append-only; log-at-now + delete only** (no edit/backdate).
2. Chart plots **all entries as-is; no averaging** (two same-day = two dots).
3. **No interpolation, no fabricated points, never plot 0**; `.linear` line;
   empty state "No bodyweight data yet. Log it in Settings."
4. Session-start weight now sources the **most recent `BodyweightEntry`**, not
   the retired `defaultBodyweightKg` key.

**Migration approach (chosen):** guarded **one-time launch pass**
(`BodyweightBackfill.run`, flag `didBackfillBodyweight_v5`), NOT a custom
`SchemaMigrationPlan` stage. WHY: adding the model is lightweight; the per-session
`bodyweightKg` → entry copy is purely additive and matches the existing
`runGhostCleanupIfNeeded()` precedent. Designed + simulated + signed off first
(commit `a2c80fc`); activated in Part A (commit `fc1ddf2`). `bodyweightKg` STAYS
on `WorkoutSession` — copy, never move; lift math still reads it.

**Retire-the-old-default change:** `defaultBodyweightKg` UserDefaults key is no
longer read/written for bodyweight snapshotting (Settings + session start). The
constant is left defined but unused (removal deferred to a cleanup pass).

**Also set:** the app `AccentColor` asset was empty (rendered system blue); set it
to the documented **#FF9F0A** orange so `Color.accentColor` is orange app-wide —
realizing the stated accent convention. This is a global visual change (all tabs),
revertible via the one asset file.

**Alternatives rejected:** custom `SchemaMigrationPlan` stage for the copy
(rejected: heavy new machinery for an additive copy); averaging same-day weigh-ins
(rejected: hides recorded variation); edit/backdate in v1 of the log (deferred:
needs its own design pass).

**Deferred gap unchanged:** `docs/metrics.md` was NOT edited this session, so the
working-sets-only-scope relocation noted in the 2026-07-23 reconcile entry stays
open.

---

## 2026-07-23 — Phase 0 (Foundations) closed; verify-fitlog gate certified
**Status:** Adopted

**Decision:** Closed Phase 0. The verify-fitlog `--full` end-to-end dry run passed
(HEALTHY-WITH-WARNINGS; 119/119 unit tests; UI smoke on 2 clones; manifest valid).
Fixed five harness defects found in the first dry run (commit `7010baa`): Step 4a
false-pass grep (quoted glob + exit-code logic so an aborted grep FAILS loudly
instead of printing OK), removed `testRecaptureLogger` from the gate (kept as an
on-demand utility), UI parallelism 4→2 clones (flaky launch), Xcode-26 test count
via `' passed on '` markers, and a cwd note. Advanced CURRENT PHASE to Phase 1.

**Why:** Phase 0's blocking deliverables — the agent-pointer reconcile and a
certified end-to-end gate — are both complete; the gate can now provably fail on
the thing it guards.

**Carried forward (KNOWN, not a blocker):** guarded force-unwrap at
`WorkoutRepository.swift:133` (`finishedSessionMap[set.sessionID]!`) surfaced by
the now-working Step 4a. Guarded/deliberate; the gate is meant to flag it for
review, not fail on it. Revisit in a later phase; no action required to close
Phase 0.

---

## 2026-07-23 — Reconcile agent pointers to docs/ homes
**Status:** Adopted

**Decision:** Repointed `verify-fitlog.md`, `ui-reviewer.md`, and `README.md`
from the dissolved CLAUDE.md "v1 Locked Decisions & Intentional Divergences"
section (and other moved section names — "Load model", "Metrics (v1)", "UI notes
(v1)") to their live homes in CLAUDE.md + `docs/**`. No grep patterns changed. No
code changed.

**Why:** The docs/ restructure dispersed the consolidated invariants section;
the agent pointers still named a dead section.

**Also note (known gap, deferred):** the working-sets-only scope lives in
`docs/features/logger.md` L15 (echoed in `docs/features/history.md` L11–12), not
`docs/metrics.md`, though it is conceptually a metrics rule. Left as-is this
pass; revisit if `docs/metrics.md` is edited.

---

## 2026-07-23 — Adopt authoritative docs/ system; CLAUDE.md becomes lean index + rules
**Status:** Adopted

**Decision:** Restructure the knowledge system. CLAUDE.md becomes a lean index +
rules file (precedence/guardrails, architecture, extensibility, code style,
conventions, data-safety standing rule, session working pattern, a mandatory
routing table, communication style, and the feature-doc lifecycle). Detailed
knowledge moves into an authoritative `docs/` tree: `docs/data-model.md`,
`docs/metrics.md`, `docs/features/*.md`, `docs/decisions.md`, `docs/roadmap.md`,
plus `docs/features/_template.md`. `docs/` is authoritative (except
`docs/archive/`, which is historical only). LOCKED decisions in `docs/**.md`
carry the same precedence as CLAUDE.md; the fix-loop and agents treat them
identically. This was a documentation-only change — no Swift code, tests, or
agent behavior was modified.

**Why:** CLAUDE.md had grown to ~225 lines mixing rules with detailed design,
which degrades retrieval and makes it hard to know what to read before touching
a given area. A lean index + a routing table ("read the docs file for the area
before touching it") keeps rules discoverable while giving detail a stable,
authoritative home.

**Alternatives:**
- Keep everything in CLAUDE.md (rejected: too long; poor retrieval; no
  read-before-touch routing).
- Move detail into code comments only (rejected: not discoverable as design
  intent; scatters LOCKED decisions).
