---
description: FitLog build-prompt ritual — expands the fixed boilerplate every build prompt repeats (read-first routing docs, generic data-safety defaults, docs in the build, /gate, the full commit procedure, HANDBACK). Referenced inline in a build prompt as "Follow /stage."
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
  docs-in-the-build, `/gate`, commit+push, and the HANDBACK block. These never change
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

### 3. DOCS — in the build, so the gate checks them

Update the relevant `docs/features/*` file(s) for the area touched DURING the build, before asking for
the gate, so the gate reviews them together with the code. The same goes for CLAUDE.md — change it ONLY
if a universal rule or the routing table changed, and then in the build. After the gate, the only docs
that change are the ones the commit prompt names — usually `docs/decisions.md` (log any decision,
**adopted OR reverted**, newest-first) and `docs/roadmap.md` (if phase status moved) — under step 5's
post-gate rule. WHY: an edit made after the gate is one the gate never saw.

### 4. GATE — ask the operator to run `/gate`

At the end of the build work, STOP and ask the operator to run **`/gate`**. It is
operator-only (`disable-model-invocation: true` in `.claude/commands/gate.md`), so Claude
cannot start it. It spawns `verify-fitlog` then `ui-reviewer` and merges them into one
verdict. Do not hand-run the checklists inline.

Steps 5–6 happen AFTER the gate is green, when the operator's commit prompt arrives.

### 5. COMMIT + PUSH

The commit must contain exactly what the gate tested, plus only the doc edits the commit prompt names.
Shared facts — the tree-hash comparison and where scratch output goes — are stated once in
`.claude/agents/README.md` ("Shared procedure facts").

1. **Precondition.** Hash the working tree the way `gate-pass.sh` does and compare it with
   `refs/gate/last-tested`. On any mismatch, STOP — except for the post-gate doc edits the commit prompt
   names. WHY: the commit guard trusts the marker, so a changed file would ship untested.
2. **Post-gate edits.** Only the doc files the commit prompt names (for example `docs/decisions.md`,
   `docs/roadmap.md`, a feature doc, a README), committed under `GATE_OVERRIDE=1`. `GATE_OVERRIDE` must NEVER
   carry a source, test or screenshot change. Before committing, verify every staged blob that is not one of
   those docs is byte-identical to `refs/gate/last-tested`.
3. **Explicit paths only** — never `git add -A` or `git add .`. Never stage `.claude/settings.local.json`
   (it is local and not git-ignored, so a blanket add would pick it up).
4. **`docs/decisions.md` is append-only.** Add the entry newest-first, per precedent; add its index line;
   update the stated count (the `<!-- index: N entries -->` line); verify index lines = dated headings =
   stated count, and that every index anchor resolves to a heading. Quote any original wording from git
   (`git show <commit>:<file>`), never from memory.
5. **Commit trailer.** End the message with the `Co-Authored-By` trailer naming the model ACTUALLY running
   the session — `Co-Authored-By: Claude <model name> <noreply@anthropic.com>`. Take the exact line from the
   harness's commit-attribution reminder for the current session; NEVER hardcode or copy a model version
   from an earlier commit or prompt — the session model changes over time.
6. **Two or more concerns in one gated tree** → separate commits by explicit paths, in the order the prompt
   gives, re-verifying each commit's files against the tested tree before staging it. (Concerns that share
   a file are `/split-concerns`' job, not this step's.)
7. **Push**, then report the full and short hash, and confirm local `main` = `origin/main` and a clean tree.

### 6. HANDBACK — the LAST action

Emit the HANDBACK block as your final output. It is the RESULT, not the process
— no build narration, no file-by-file list:

```text
HANDBACK
Gate verdict: <actual verdict, or NOT RUN with the reason>
Tests: <runner-reported count and result, or NOT MEASURED with the owning tool named>
Commit hash: <git-reported hash; current HEAD versus a new commit>
Findings:
<one finding per line, or none>
Deviations from the prompt:
<one deviation per line, or none>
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
