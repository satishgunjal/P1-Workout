---
description: FitLog verification gate — spawns the verify-fitlog and ui-reviewer subagents side by side, waits for both, and merges their verdicts into one pass/fail report. Started by the operator or on an order that names it; single-shot.
user-invocable: true
argument-hint: "[--all] [--ui-classes <file>]"
---

# /gate — FitLog verification gate

Run the FitLog verification gate **once** (single-shot; never loop or auto-repeat).
This orchestration runs **inline in the main session** — you (the main session)
must spawn TWO separate real subagents via the **Agent tool**, side by side, wait for
BOTH, and merge their verdicts. Do NOT run the checklists yourself inline, and
do NOT fork this command into a single subagent — the whole point is that
`verify-fitlog` and `ui-reviewer` each execute in their own subagent context.

**Every /gate you type runs in FULL** — all of verify-fitlog's steps, the whole UI suite
included (operator decision 2026-10-05; changed by the operator 2026-12-15). ONE
EXCEPTION, for the automatic builder only: `--ui-classes <file>` on a branch `run/…` runs
the named UI test classes in step 5 instead of the whole suite. Everything else of the
gate is the same. Such a gate never clears a commit on `main`, and every feature ends
with a FULL gate before the phone test.

Arguments (`$ARGUMENTS`):
- `--all` — **no-op**: ui-reviewer reviews every screen on every run regardless
  (diff-scoping was deliberately not implemented because shared code —
  WorkoutRepository / SetFormatting / models — can't be cleanly mapped to one
  screen, and under-reviewing would defeat the gate). Accept the flag silently
  so scripts that pass it don't error.
- `--ui-classes <file>` — for the automatic builder only. `<file>` holds names of test classes of the
  `FitLogUITests` target, one a line; verify-fitlog's step 5 then runs these classes instead of the
  whole UI suite, and the marker says so (step 3b). Checked and copied in step 0.
- **Anything else** — any other argument, `--ui-classes` with no file after it, or `--ui-classes`
  given twice: the gate is **INCOMPLETE**. Report the argument and spawn nothing. Never run a smaller
  or a full gate by guess.

## Step 0 — the UI class list, then the start time

**Always, and first:** remove the list at its fixed place, so a list that an earlier gate left can
never make this gate smaller:

```bash
rm -f "$TMPDIR/fitlog-gate-ui-classes.txt"
```

**Only then, with `--ui-classes <file>`:** check the branch and the file, and copy the file to that
fixed place. Run this block with `src` set to the file named after `--ui-classes`. It prints `ok` or
`INCOMPLETE — <why>`. INCOMPLETE → the gate is **INCOMPLETE**: report the line, start no checker and
write no marker. The list rule is the same, word for word, as `scripts/gate-ui-start.sh`'s (verify-fitlog's
step 5a), except that awk's whole-line field is written `$(0)` here (the comment in the block says why).

```bash
src='<the file named after --ui-classes>'
dst="$TMPDIR/fitlog-gate-ui-classes.txt"
why=""
# The branch must be run/… — a detached HEAD, or a HEAD git cannot name, is not.
case "$(git symbolic-ref --quiet HEAD 2>/dev/null)" in
  refs/heads/run/?*) : ;;
  *) why="the branch is not run/… ($(git symbolic-ref --quiet --short HEAD 2>/dev/null || echo 'detached HEAD'))" ;;
esac
# THE LIST RULE: a file of one plain Swift class name a line ([A-Za-z_][A-Za-z0-9_]*), not empty, no
# empty line, no name twice. The byte check comes first because awk cuts a line at a NUL byte.
if [ -z "$why" ]; then
  if [ ! -f "$src" ]; then
    why="the list is missing, or is not a file"
  elif [ "$(LC_ALL=C /usr/bin/tr -d 'A-Za-z0-9_\n' < "$src" | /usr/bin/wc -c | /usr/bin/tr -d ' ')" != 0 ]; then
    why="the list holds a byte that is not a letter, a digit, _ or a line end"
  else
    # awk's whole-line field is written $(0) here, not as "dollar zero": Claude Code puts a command's
    # arguments in place of dollar zero in a command file, so the plain form would not reach awk.
    why=$(LC_ALL=C /usr/bin/awk '
      !/^[A-Za-z_][A-Za-z0-9_]*$/ { printf "line %d is not one plain Swift class name: [%s]", NR, $(0); bad = 1; exit }
      seen[$(0)]++                { printf "line %d names %s a second time", NR, $(0); bad = 1; exit }
      END                         { if (!bad && NR == 0) printf "the list is empty" }' "$src" 2>&1) \
      || why="${why:-the list could not be read}"
  fi
fi
[ -z "$why" ] && { cp -- "$src" "$dst" || why="the list could not be copied to $dst"; }
if [ -z "$why" ]; then echo "ok — $(/usr/bin/awk 'END { print NR }' "$dst") named classes"; else rm -f "$dst"; echo "INCOMPLETE — $why"; fi
```

Then note the start time and THIS gate's report path. Run this block as it stands, once, in one Bash
call:

```bash
date +%H:%M:%S
START=$(date +%s)
echo "START=$START"
echo "REPORT=$TMPDIR/fitlog-ui-review.gate-$START.txt"
```

Its first line is the gate's START time (it goes into the timing line, step 3c). `START=` is the START
in epoch seconds. `REPORT=` is THIS gate's ui-reviewer report file, whole (steps 2 and 3a). The shell
builds that path, never you: `$TMPDIR` is not always the Mac's usual temporary folder (the automatic
builder gives each gate a folder of its own), and a path written from memory or built by hand can point
outside it — the report is then not found, and the gate is INCOMPLETE (step 3a). Wherever a later step
names the report path, copy the `REPORT=` value character for character.

## Steps 1 and 2 — spawn BOTH subagents in ONE turn (side by side)

**Before the two calls, run `./scripts/check-ui-review.sh --required`.** It lists the screenshots this
gate REQUIRES ui-reviewer to open, computed from git: every screenshot new or changed in the tree against
HEAD — nothing else (operator decision, 2026-11-16). ANY exit other than 0 → the gate is **INCOMPLETE**
(the tooling is broken); report its output and spawn nothing. Keep its `required:` paths, its `required_count` and its
`sweep_due` / `sweep_reason=` lines for step 2 and the report.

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

The prompt is the same with `--ui-classes` and without it: it does not name the list. verify-fitlog finds
the list at its fixed place by its own definition (its step 5a).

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
**VIOLATIONS FOUND**, and to include every `file:line` finding it reports. Also ask it to write its
report FILE to this gate's report path — the `REPORT=` value that step 0's block printed, copied
character for character, never a path you build yourself — as its own file defines. Give the path as a
neutral fact, the place to write: one path, no second path, and no word about `$TMPDIR`. Reply and file are two
places: the reply's last line is the Verdict; the file's last thing is the result block.

Give it the required screenshots from `--required` as a neutral fact, in words like these: "The gate's
script lists these screenshots as new or changed in this tree. Open every one with Read. You may open any
others." — followed by the paths, one per line. With none required, say so in one neutral sentence ("The
gate's script lists no screenshot as new or changed in this tree."). Add nothing about what to expect in
them.

Capture its verdict and its findings verbatim. The verdict for the merge comes from its report file
(step 3a), never from the reply: the Verdict line in the reply only shows that the reviewer finished.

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

### Step 3a — ui-reviewer's verdict comes from its checked report file (BEFORE the merge)

ui-reviewer's JUDGEMENT is a model's, but the verdict the merge uses is computed by
`scripts/check-ui-review.sh` from the report file the reviewer wrote, which ends in its
`UI-REVIEW-RESULT v1` block. WHY: at the (bk) gate (2026-10-06) it marked a ❌ and still returned
CONSISTENT — follow-up (k). The file is the record, never the reply (in the Claude desktop app the
reply does not reach a hook — probe, 2026-11-15). Run these in order:

1. `./scripts/check-ui-review.sh --self-test`. Not exit 0 → the gate is **INCOMPLETE**: the check
   cannot be trusted. Report its output.
2. `./scripts/check-ui-review.sh --check "$TMPDIR/fitlog-ui-review.gate-<START epoch>.txt" --since <START epoch> --coverage`.
   It writes its result beside the report: `"$TMPDIR/fitlog-ui-review.gate-<START epoch>.result"`. With
   `--coverage` it computes the required screenshots again, at check time, and the report is not valid
   while any of them has no `opened:` line (one `reason=required screenshot not opened: <path>` each).
3. Exit 0, `status=valid` AND a `required=` line in that result (the proof that `--coverage` ran) →
   ui-reviewer's verdict for the merge is its
   `ui_verdict` — NEVER the verdict words in the reviewer's prose or reply. Anything else — no
   report file, exit 1, exit 3, no `required=` line — → the gate is **INCOMPLETE**, not a pass, and no green marker is
   written; report every `reason=` line. The gate session never writes or repairs a report, and
   never asks the reviewer again: the operator runs the gate again (operator decision 2026-11-15).

### The merge (after step 3a)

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
• UI tests: <the whole suite | <n> named classes>

<combined verdict: PASS | PASS (with warnings) | FAIL>
```

Below that block, surface:
- verify-fitlog's checklist lines (build / unit count / ghost-data / invariant / UI smoke),
- `required screenshots: <required_opened> of <required> opened` — from the step 3a result,
- when the result says `sweep_due=yes`: "General rules changed in this tree (<the sweep_reason files>): a
  full screenshot sweep is due. It is not part of this gate.",
- `report file: <path>` — this gate's ui-reviewer report file,
- every ui-reviewer finding, taken from the result's `violation_line` lines (the CHECKED file — not
  the reply), with its `file:line` and the rule it violates,
- the reviewer's coverage notes, from the result's `coverage_note_line` lines,
- when there are any, a heading **"Questions for the operator (UNCLEAR — not violations)"** with
  every `unclear_line` from the result file,
- last, under the heading **"The reviewer's report, as checked"**, the checked report file IN FULL,
  unchanged — so nothing in it (a ⚠️ note with no `coverage-note:` line, say) is lost from the gate's
  report.

### Step 3b — write the gate marker (ADDITIVE — for the commit guard)

After printing the verdict block, record the result for the commit guard — git's
pre-commit hook (`.githooks/pre-commit`, through `.claude/hooks/guard-core.sh`), which
refuses a commit unless its staged content was cleared by a green gate; the Claude Code
hook (`.claude/hooks/gate-commit-guard.sh`) is a second layer, active only in CLI
sessions. Run — with the exact merged verdict string:

```bash
GATE_UNIT_TESTS=<measured unit count> GATE_UI_TESTS=<measured UI count> \
  GATE_COUNT_METHOD=<the countMethod verify-fitlog reported, e.g. dedup-v2> \
  GATE_UI_SCOPE=<classes when --ui-classes was given, else full> \
  ./.claude/hooks/gate-pass.sh "<PASS | PASS (with warnings) | FAIL>"
rm -f "$TMPDIR/fitlog-gate-ui-classes.txt"   # after the marker, whatever the verdict
```

`GATE_UI_SCOPE` is `classes` when the gate was given `--ui-classes`, else `full`. With `classes` the marker
records `"uiScope": "classes"` and `uiTests` as `null` — a count of named classes is never a baseline —
and the commit guard lets such a marker clear a commit only on a branch `run/…`. gate-pass.sh also
records `classes` when it finds the list at its fixed place, whatever `GATE_UI_SCOPE` says. The `rm`
after the call removes the list once the marker is written.

Pass the counts **verify-fitlog actually measured this run** — every gate measures both. They are
recorded in the marker so the NEXT run can
detect a DECREASE in test count (the UI count only after a gate of the whole suite). Never substitute a remembered or estimated number: the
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
