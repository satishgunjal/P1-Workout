---
description: FitLog build-prompt ritual — expands the fixed boilerplate every build prompt repeats (read-first routing docs, generic data-safety defaults, /gate, update-after, commit+push, HANDBACK). Referenced inline in a build prompt as "Follow /stage."
user-invocable: true
argument-hint: "(referenced inside a build prompt: \"Follow /stage. Scope: … Safety: … BUILD: …\")"
---

# /stage — FitLog build-prompt ritual

This command captures the RITUAL that is byte-identical on every FitLog build
prompt, so a prompt author writes only the change-specific parts and appends
**"Follow /stage."** Expanding `/stage` pastes the fixed steps below and you
execute them in order around the prompt's own BUILD work.

## The split (self-documenting guardrail — do NOT collapse it)

- **In here (the RITUAL):** read-first routing, the GENERIC data-safety defaults,
  `/gate`, update-after, commit+push, and the HANDBACK block. These never change
  prompt to prompt, so they live in one place.
- **Inline in EVERY prompt (NOT here):** the **SCOPE FENCES** and any
  **change-specific SAFETY constraints**. These are written fresh every time and
  must NOT be folded into this command — see the CRITICAL fence at the bottom.

`/stage` is the constant; the prompt supplies the variables. If you ever feel
the urge to add a scope fence or a change-specific safety line to this file,
STOP — it belongs inline in the prompt, not here.

## Usage (one line, inside a build prompt)

```
Follow /stage. Scope: <fences — only this stage; do NOT build X>. Safety: <change-specific constraints, e.g. schema → migration sim + JSON backup before device>. BUILD: <the work>.
```

If the change touches no schema and has no special safety needs, write
`Safety: none (generic /stage defaults only).`

---

## The ritual — run these in order

### 1. READ-FIRST (before editing any code)

Per CLAUDE.md's **Routing table (read-before-touch — MANDATORY)**: for the code
area this prompt touches, READ its `docs/**` doc(s) FIRST. If the work spans
areas, read every matching doc. If it is a NEW capability, follow the
**Feature-doc lifecycle** — create `docs/features/<name>.md` from `_template.md`
and add a routing-table row in the SAME session as the first build work.

### 2. DATA-SAFETY DEFAULTS (generic — quoted verbatim from CLAUDE.md "Data safety (STANDING RULE)")

> - No schema-change build to device until: (1) migration simulated safe against real data, (2) JSON backup exported first.
> - Store-load failure PRESERVES files (renames the SQLite store to `.corrupt-<timestamp>`), NEVER deletes; one-time recovery alert shown. **WHY (LOCKED): a user's workout history is irreplaceable and offline-only.** A transient load failure must never destroy data — rename preserves it for recovery. Do NOT "clean up" or delete a corrupt store to recover app launch.

These are the GENERIC defaults only. Anything specific to THIS change (e.g. the
concrete migration-sim + backup steps for the exact schema being touched) is
written inline in the prompt — `/stage` does not carry it.

### 3. GATE — ask the operator to run `/gate`

At the end of the build work, STOP and ask the operator to run **`/gate`**. It is
operator-only (`disable-model-invocation: true` in `.claude/commands/gate.md`), so Claude
cannot start it. It spawns `verify-fitlog` then `ui-reviewer` and merges them into one
verdict. Do not hand-run the checklists inline.

### 4. UPDATE-AFTER

Per CLAUDE.md's **Session Working Pattern**: update the relevant
`docs/features/*` file(s) for the area touched, and log any decision — **adopted
OR reverted** — in `docs/decisions.md` (newest-first). Update `docs/roadmap.md`
if phase status moved; update CLAUDE.md ONLY if a universal rule or the routing
table changed.

### 5. COMMIT + PUSH

Commit the change and push; report the commit hash. (End commit messages with
the `Co-Authored-By` trailer naming the model ACTUALLY running the session —
`Co-Authored-By: Claude <model name> <noreply@anthropic.com>`. Take the exact line
from the harness's commit-attribution reminder for the current session; NEVER
hardcode or copy a model version from an earlier commit or prompt — the session
model changes over time.)

### 6. HANDBACK — the LAST action

Emit the HANDBACK block as your final output. It is the RESULT, not the process
— no build narration, no file-by-file list:

```
Gate verdict: <PASS | PASS (with warnings) | FAIL>
Tests: <N/N>
Commit hash: <short hash>
Findings: <one line each, or "none">
Deviations from this prompt: <one line each, or "none">
```

---

## CRITICAL — what `/stage` must NEVER contain

These STAY inline in each build prompt, written fresh every time. The command
file names them here so no one is tempted to fold them in:

- **SCOPE FENCES** — "only this stage; do NOT build X." Per-prompt, always
  written fresh. `/stage` has no idea what this prompt's scope is.
- **PROMPT-SPECIFIC SAFETY CONSTRAINTS** — e.g. "this touches schema → run the
  migration simulation + export a JSON backup BEFORE any device build."
  `/stage` carries only the GENERIC data-safety defaults (step 2); the concrete
  constraints for the change at hand are inline every time.
