---
description: FitLog verification gate — spawns the verify-fitlog and ui-reviewer subagents (in that order) and merges their verdicts into one pass/fail report. Manual-only, single-shot.
disable-model-invocation: true
user-invocable: true
argument-hint: "[--all]"
---

# /gate — FitLog verification gate

Run the FitLog verification gate **once** (single-shot; never loop or auto-repeat).
This orchestration runs **inline in the main session** — you (the main session)
must spawn TWO separate real subagents via the **Agent tool**, one after the
other, and merge their verdicts. Do NOT run the checklists yourself inline, and
do NOT fork this command into a single subagent — the whole point is that
`verify-fitlog` and `ui-reviewer` each execute in their own subagent context.

**Every /gate runs in FULL** — all of verify-fitlog's steps, including UI smoke (operator decision
2026-10-05). There is no lighter gate and no `--full` argument.

Arguments (`$ARGUMENTS`):
- `--all` — **no-op**: ui-reviewer reviews every screen on every run regardless
  (diff-scoping was deliberately not implemented because shared code —
  WorkoutRepository / SetFormatting / models — can't be cleanly mapped to one
  screen, and under-reviewing would defeat the gate). Accept the flag silently
  so scripts that pass it don't error.

Run the steps strictly in order. Do not start step 2 until step 1's subagent has
returned.

## Step 1 — spawn `verify-fitlog` (real subagent)

Call the **Agent tool** with `subagent_type: "verify-fitlog"`. Prompt it to run
its full verification sequence **including the UI smoke step** (i.e. `--full`
semantics — steps 1–5 in its own definition) and to end with its one-line
**Verdict**. Wait for it to finish; capture its returned checklist and parse the
verdict line, which is one of: **HEALTHY**, **HEALTHY-WITH-WARNINGS**, **BROKEN**.

Do not modify or re-run its shell steps yourself — the subagent owns them.

**If the subagent STALLS or cannot complete** (e.g. it yields a "pausing — waiting for a
background task" message and does not return a Verdict, or otherwise fails to finish its
sequence): the gate result is **INCOMPLETE**, NOT a pass. Report to the operator that the gate
did NOT run cleanly (which subagent stalled and at which step), and do NOT write a green gate
marker. **Do NOT silently substitute inline execution of the subagent's shell steps** — that
bypasses the independent-context guarantee the gate exists to provide, and a `verify-fitlog` step
run inline can NEVER be reported as a clean `HEALTHY`. Inline execution is permitted ONLY as a
LOUD, explicit emergency fallback the operator has accepted, and it MUST be reported as a
**DEVIATION** (the gate ran degraded, not as designed) — never as a normal PASS. (verify-fitlog
runs its build steps in the foreground with an explicit 600000ms timeout, and its UI-smoke step —
too long for that cap — as a background job it polls to completion itself; if it stalls anyway, the
gate is INCOMPLETE, not PASS.)

## Step 2 — spawn `ui-reviewer` (real subagent)

After verify-fitlog returns, call the **Agent tool** with
`subagent_type: "ui-reviewer"`. Prompt it to review **all** FitLog screens —
every view under `FitLog/FitLog/Views/` (Today, Logger, History, Progress, Settings,
Analytics, Routines, Custom Exercises, Coach and the rest) — against
its checklist (sections A–H), reading the screenshots in `screenshots/<feature>/`
as they are in the **working tree** — committed, or captured by `/capture` for this
slice (it must NOT boot a simulator or regenerate them). Ask
it to end with its one-line **Verdict**: **CONSISTENT**, **MINOR DRIFT**, or
**VIOLATIONS FOUND**, and to include every `file:line` finding it reports.

Wait for it to finish; capture its verdict and its findings verbatim.

## Step 3 — merge and report

Combine the two sub-verdicts into ONE verdict using this rule:

- **FAIL** if verify-fitlog = `BROKEN` **OR** ui-reviewer = `VIOLATIONS FOUND`.
- **PASS (with warnings)** if neither hard-fails **and** (verify-fitlog =
  `HEALTHY-WITH-WARNINGS` **OR** ui-reviewer = `MINOR DRIFT`).
- **PASS** only if verify-fitlog = `HEALTHY` **AND** ui-reviewer = `CONSISTENT`.

Then print a single block in this shape:

```
FitLog /gate — <date>
• verify-fitlog: <HEALTHY | HEALTHY-WITH-WARNINGS | BROKEN>
• ui-reviewer:   <CONSISTENT | MINOR DRIFT | VIOLATIONS FOUND>

<combined verdict: PASS | PASS (with warnings) | FAIL>
```

Below that block, surface:
- verify-fitlog's checklist lines (build / unit count / ghost-data / invariant / UI smoke),
- every ui-reviewer finding with its `file:line` and the rule it violates.

### Step 3b — write the gate marker (ADDITIVE — for the commit guard)

After printing the verdict block, record the result for the commit guard
(`.claude/hooks/gate-commit-guard.sh`, which refuses a commit unless its staged
content was cleared by a green gate). Run — with the exact merged verdict string:

```bash
GATE_UNIT_TESTS=<measured unit count> GATE_UI_TESTS=<measured UI count> \
  GATE_COUNT_METHOD=<the countMethod verify-fitlog reported, e.g. dedup-v2> \
  ./.claude/hooks/gate-pass.sh "<PASS | PASS (with warnings) | FAIL>"
```

Pass the counts **verify-fitlog actually measured this run** — every gate measures both. They are
recorded in the marker so the NEXT run can
detect a DECREASE in test count. Never substitute a remembered or estimated number: the
previous hardcoded baseline drifted from 145 to an actual 484 without the tripwire ever firing.

`GATE_COUNT_METHOD` is the `countMethod=` line `scripts/count-tests.sh` printed (today
`dedup-v2`). Copy what the subagent reported — do not type a method id it did not report. **WHY it
exists:** on 2026-08-20 the counting method changed from raw result lines to distinct tests, which
made the stored `uiTests=40` a count of a DIFFERENT quantity than the 38 the same suite now
measures. Recording the method means the next gate reads a mismatch as **"no baseline"** rather
than as "2 tests removed". Omitting it records `null`, which also reads as no baseline — it fails
safe, it just throws the baseline away. **Never hand-edit the numbers in `.claude/.gate-passed`**
to make a comparison pass; a decrease is accepted by a human decision and a re-gate, never by
editing the marker.

On PASS / PASS (with warnings) this snapshots the tested working tree and writes
`.claude/.gate-passed`; on FAIL it deletes the marker so a now-red gate authorizes
nothing. This does NOT change the verdict logic or the subagents — it only persists
the result already computed above.

**Do not fix anything.** /gate only reports. Fixing what it surfaces is a
separate, explicit step. Confirm in your reply that both subagents were actually
spawned via the Agent tool (not executed inline).
