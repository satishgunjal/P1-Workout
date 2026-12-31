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

## The split

- **In here (the RITUAL):** read-first routing, the GENERIC data-safety defaults,
  docs-in-the-build, `/gate`, commit+push, and the HANDBACK block. These never change
  prompt to prompt, so they live in one place.
- **Inline in EVERY prompt (NOT here):** the **SCOPE FENCES** and any
  **change-specific SAFETY constraints**, written fresh every time.

`/stage` is the constant; the prompt supplies the variables. A scope fence or a
change-specific safety line (for example, a schema change's migration sim + JSON
backup before any device build) belongs inline in the prompt, never in this file,
because `/stage` cannot know a given prompt's scope.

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
if a universal rule or the routing table changed, and then in the build. A feature-doc update edits the
current-rules sections (locked decisions, current behaviour, rules for changing it, known issues) — never
a changelog entry; the why goes in `docs/decisions.md` at commit time (CLAUDE.md "Feature-doc
lifecycle"). After the gate, the only docs
that change are the ones the commit prompt names — usually `docs/decisions.md` (log any decision,
**adopted OR reverted**, newest-first) and `docs/roadmap.md` (if phase status moved) — under step 5's
post-gate rule. WHY: an edit made after the gate is one the gate never saw.

### 4. GATE — stop and ask for `/gate`

At the end of the build work, STOP and ask for **`/gate`** — the operator types it, or the
Workshop session orders it by name (CLAUDE.md, "Procedures live in `.claude/commands/`"); never
start it on your own judgement at the end of a build. It spawns `verify-fitlog` and `ui-reviewer`
side by side and, once both have returned, merges them into one verdict. Do not hand-run the checklists inline.

Steps 5–6 happen AFTER the gate is green, when the operator's commit prompt arrives. A slice with NO gate
(docs-only, or instruction files only) skips this step; its commit prompt goes straight to step 5's
one-commit case.

### 5. COMMIT + PUSH

The commits must contain exactly what the gate tested, plus only the doc edits the commit prompt names —
in one commit or two, per item 2.
Shared facts — the tree-hash comparison and where scratch output goes — are stated once in
`.claude/agents/README.md` ("Shared procedure facts").

**The guard is git's pre-commit hook** (`.githooks/pre-commit`, rules in `.claude/hooks/guard-core.sh`;
switched on per clone by `git config core.hooksPath .githooks`). It runs on every `git commit`: first the
schema guard, then the commit guard. "Through the guard" below means through that hook. The Claude Code
hook in `.claude/settings.json` is only a second layer, active in CLI sessions.

1. **Precondition.** Hash the working tree the way `gate-pass.sh` does and compare it with
   `refs/gate/last-tested`. On any mismatch, STOP — except for the post-gate doc edits the commit prompt
   names. WHY: the commit guard trusts the marker, so a changed file would ship untested. A slice with NO
   gate has no tested tree: confirm instead that no source, test or screenshot file differs from HEAD, plus
   whatever the commit prompt's precondition states.
2. **One commit or two — `GATE_OVERRIDE`.** `GATE_OVERRIDE=1` disables the WHOLE commit guard, for every
   staged path — not only for the docs. So:
   - A **GATED** slice commits **TWICE**. First the gated files, through the guard **WITHOUT** the override,
     so the guard checks each staged blob against `refs/gate/last-tested`. Then the post-gate doc edits the
     commit prompt names (for example `docs/decisions.md`, `docs/roadmap.md`, a feature doc, a README), in a
     second commit under `GATE_OVERRIDE=1`; before it, verify the staged list holds ONLY those docs.
   - A slice with **NO** gate (docs-only, or instruction files only) commits **ONCE**, under
     `GATE_OVERRIDE=1`.
   - Either way, a commit under `GATE_OVERRIDE=1` must NEVER carry a source, test or screenshot change.
   In use since b29dc63 and 35b4815 (2026-10-05). The guard also exempts, on its own, a commit whose staged
   paths are ALL under `docs/`; that does not change this pattern.
   - **`GATE_OVERRIDE` never gets past the schema guard.** A commit that stages a schema file
     (`Data/FitLogSchema.swift`, `Models/*.swift`) is blocked unless `schema-guard-clear.sh` ran in the last
     24 hours — with or without the override. The override's warning, "gate check overridden by
     GATE_OVERRIDE", now appears in the commit command's output.
3. **Explicit paths only** — never `git add -A` or `git add .`. Never stage `.claude/settings.local.json`:
   it holds this machine's own permissions, so it is untracked and listed in `.gitignore`, and only a
   forced add (`git add -f`) could stage it.
4. **`docs/decisions.md` is append-only.** Add the entry newest-first, per precedent; add its index line;
   update the stated count (the `<!-- index: N entries -->` line); verify index lines = dated headings =
   stated count, and that every index anchor resolves to a heading. Quote any original wording from git
   (`git show <commit>:<file>`), never from memory.
5. **Commit trailer.** End the message with the `Co-Authored-By` trailer naming the model ACTUALLY running
   the session — `Co-Authored-By: Claude <model name> <noreply@anthropic.com>`. Take the exact line from the
   harness's commit-attribution reminder for the current session; NEVER hardcode or copy a model version
   from an earlier commit or prompt — the session model changes over time.
6. **One gate, one gated commit.** The guard clears a commit only while HEAD is the commit the gate ran on
   (`.claude/hooks/guard-core.sh`, "HEAD moved since the gate"), so a second gated commit from the same
   gate is blocked. Two or more concerns in one gated tree go into ONE commit, by explicit paths, through
   the guard, without the override; its message names each concern. A concern that must have a commit of
   its own gets a gate of its own. The post-gate docs still come last, under item 2.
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
