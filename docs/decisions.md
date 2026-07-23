# Decision log

Chronological log of design/architecture decisions (newest first). Check this
file — especially Rejected/Reverted entries — before making any architectural
proposal. Entry format: date · title · Status · Decision · Why · Alternatives.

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
