---
description: FitLog verification gate — spawns the verify-fitlog and ui-reviewer subagents side by side, waits for both, and merges their verdicts into one pass/fail report. Manual-only, single-shot.
disable-model-invocation: true
user-invocable: true
argument-hint: "[--all]"
---

# /gate — FitLog verification gate

Run the FitLog verification gate **once** (single-shot; never loop or auto-repeat).
This orchestration runs **inline in the main session** — you (the main session)
must spawn TWO separate real subagents via the **Agent tool**, side by side, wait for
BOTH, and merge their verdicts. Do NOT run the checklists yourself inline, and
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

## Step 0 — note the start time

Run `date +%H:%M:%S` and keep the result as the gate's START time (it goes into the timing line,
step 3c).

## Steps 1 and 2 — spawn BOTH subagents in ONE turn (side by side)

Make the two **Agent tool** calls below in the SAME message, both with `run_in_background: false`,
so they run at the same time. Do not merge, write the marker or report anything until BOTH have
returned.

**WHY side by side is safe** (it replaced "run in order" on 2026-10-05, to save the ~5 minutes
ui-reviewer used to wait):
- **Never two simulator runs at once still holds.** ui-reviewer boots no simulator and runs no
  `xcodebuild` — it reads code and PNGs. verify-fitlog is the only checker that uses the simulator,
  and inside it the unit-test and UI-test runs never overlap (its own run order says so).
- **ui-reviewer reads nothing verify-fitlog writes during the run.** verify-fitlog writes only
  outside the repo — its logs, result bundles and dedicated DerivedData go to `$TMPDIR`, and the UI
  tests' screenshots stay inside the `.xcresult` as attachments (no UI test writes into
  `screenshots/`). The gate marker `.claude/.gate-passed` is written by THIS session in step 3b,
  after both have returned, and ui-reviewer never reads it. The source files and the committed
  screenshots ui-reviewer reads are not changed by a build or a test run.
- **How the gate waits for both:** two foreground Agent calls in one message return only when both
  subagents have finished, so the merge in step 3 always sees both results. A result that arrives
  without its one-line Verdict counts as a stall (below).

### Step 1 — `verify-fitlog` (real subagent)

Call the **Agent tool** with `subagent_type: "verify-fitlog"`. Prompt it to run
its full verification sequence **including the UI smoke step** (i.e. `--full`
semantics — steps 1–5 in its own definition), to report its step timings, and to end with its
one-line **Verdict**. Capture its returned checklist and parse the
verdict line, which is one of: **HEALTHY**, **HEALTHY-WITH-WARNINGS**, **BROKEN**.

Do not modify or re-run its shell steps yourself — the subagent owns them.

### Step 2 — `ui-reviewer` (real subagent, in the same message as step 1)

Call the **Agent tool** with
`subagent_type: "ui-reviewer"`. Prompt it to review **all** FitLog screens —
every view under `FitLog/FitLog/Views/` (Today, Logger, History, Progress, Settings,
Analytics, Routines, Custom Exercises, Coach and the rest) — against
its checklist (sections A–H), reading the screenshots in `screenshots/<feature>/`
as they are in the **working tree** — committed, or captured by `/capture` for this
slice (it must NOT boot a simulator or regenerate them). Ask
it to end with its one-line **Verdict**: **CONSISTENT**, **MINOR DRIFT**, or
**VIOLATIONS FOUND**, and to include every `file:line` finding it reports.

Capture its verdict and its findings verbatim.

Both prompts carry only neutral facts (what changed, where) — never what is out of scope, expected
or already known (CLAUDE.md, gate-subagent independence).

### If EITHER subagent stalls or cannot complete

If either subagent STALLS or cannot complete (e.g. it yields a "pausing — waiting for a
background task" message and does not return a Verdict, or otherwise fails to finish its
sequence): the gate result is **INCOMPLETE**, NOT a pass — even if the other one returned a clean
verdict. Report to the operator that the gate
did NOT run cleanly (which subagent stalled and at which step), and do NOT write a green gate
marker. **Do NOT silently substitute inline execution of the subagent's shell steps** — that
bypasses the independent-context guarantee the gate exists to provide, and a `verify-fitlog` step
run inline can NEVER be reported as a clean `HEALTHY`. Inline execution is permitted ONLY as a
LOUD, explicit emergency fallback the operator has accepted, and it MUST be reported as a
**DEVIATION** (the gate ran degraded, not as designed) — never as a normal PASS. (verify-fitlog
runs its build steps in the foreground with an explicit 600000ms timeout, and its UI-smoke step —
too long for that cap — as a background job it polls to completion itself; if it stalls anyway, the
gate is INCOMPLETE, not PASS.)

## Step 3 — merge and report (only after BOTH have returned)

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

After printing the verdict block, record the result for the commit guard — git's
pre-commit hook (`.githooks/pre-commit`, through `.claude/hooks/guard-core.sh`), which
refuses a commit unless its staged content was cleared by a green gate; the Claude Code
hook (`.claude/hooks/gate-commit-guard.sh`) is a second layer, active only in CLI
sessions. Run — with the exact merged verdict string:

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

### Step 3c — the timing line

After the marker is written, run `date +%H:%M:%S` for the marker time and print the timing line
beneath the report. It is recorded so speed work has numbers, and changes no verdict. One line, clock
times `HH:MM:SS`, elements joined by ` · `, in this order: the gate's START (step 0); verify-fitlog's
start–end; each of its steps 1–5 in NUMBERED order, start–end, as verify-fitlog reported them;
ui-reviewer's start–end; the marker time (step 3b); and the total from START to the marker.
A checker's start is the gate's START (both are spawned together). Its end is START plus the
`duration_ms` the Agent tool reports for it; if no duration is reported, write `end not reported` —
never estimate. Example:

`⏱ start 14:02:10 · verify-fitlog 14:02:10–14:19:40 · step 1 14:02:15–14:02:35 · step 2 14:02:35–14:05:32 · step 3 14:05:40–14:05:52 · step 4 14:05:52–14:07:10 · step 5 14:05:34–14:18:15 · ui-reviewer 14:02:10–14:07:00 · marker 14:20:05 · total 17 min 55 s`

(Step 5 starts before steps 3–4 because verify-fitlog runs them while the UI tests run.)

**Do not fix anything.** /gate only reports. Fixing what it surfaces is a
separate, explicit step. Confirm in your reply that both subagents were actually
spawned via the Agent tool (not executed inline).
