---
description: Produce a phase briefing pack — pastes (verbatim) the docs a phase needs per the routing table, the roadmap status, the last 5 decisions, and git + schema-signal confirmations. Read-only; run at the start of a phase instead of hand-pasting a prompt.
disable-model-invocation: true
user-invocable: true
argument-hint: "[phase-number]"
---

# /brief — phase briefing pack

Produce a **READ-ONLY** briefing pack for a FitLog phase so a phase start doesn't
need a hand-pasted prompt. This command ONLY reads and pastes — **do not edit,
create, or delete any file; do not run builds or tests.** Output raw content:
the verbatim file contents under clear headers, then the two confirmations. No
summaries, no commentary beyond the headers and the confirmations.

## Which phase
`$ARGUMENTS` may name the phase (e.g. `2`, `Phase 2`, `2b`). If it is empty, use
the **CURRENT PHASE** named on the `**CURRENT PHASE: …**` line in
`docs/roadmap.md`. State which phase you're briefing at the top.

## What to output — in this order, each under its own `##` header, VERBATIM

1. **Relevant docs (per CLAUDE.md's routing table).** `Read` each in full and
   paste it verbatim:
   - ALWAYS `docs/data-model.md` and `docs/metrics.md`.
   - The `docs/features/*.md` files for the target phase's area. To find them:
     read the target phase's entry in the roadmap's `## v2 Phase sequence` list
     to see what the phase covers, then use **CLAUDE.md's routing table** to map
     each area → its doc. Include every feature doc the phase's scope names.
   - If the phase names a capability that has **no** `docs/features/<name>.md`
     yet (a not-yet-built feature), say so plainly under that header — e.g.
     "no feature doc yet; it will be created in the first build session per the
     feature-doc lifecycle" — rather than inventing one.

2. **Roadmap.** From `docs/roadmap.md`, paste verbatim: the whole `## Current
   phase` block, the target phase's status line from the `## v2 Phase sequence`
   list, and the FULL `## v2 Phase sequence` list.

3. **Recent decisions.** From `docs/decisions.md`, paste the **last 5 entries**
   (newest first), verbatim. If fewer than 5 exist, paste all and say so.

4. **Two confirmations (one line each).**
   - **Git:** run `git rev-parse --short HEAD` and a clean/dirty check
     (`git status --porcelain`), and report the current origin/HEAD short hash
     plus whether the working tree is CLEAN or DIRTY.
   - **Schema signals:** state whether the data signals this phase needs already
     exist in the schema (from `docs/data-model.md` + the phase's scope). If the
     phase requires NEW fields (e.g. HealthKit readiness), name them explicitly
     and flag that a schema change is expected — do NOT claim they exist.

Paste raw content only. This command changes nothing.
