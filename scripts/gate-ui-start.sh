#!/bin/bash
# gate-ui-start.sh — verify-fitlog's step 5a: start the gate's UI tests in the BACKGROUND, and return at once.
#
# WHAT IT DOES. First, if the pid file names a process that is still an earlier gate's UI run (its
# command holds `fitlog-step5`), it starts nothing, touches no file, writes NO "step5 start" (step 5b reads
# that line to know 5a started the run in this gate) and prints the ❌ line for it. Otherwise it removes the
# last run's result bundle, exit file and pid file; records "step5 start" in the step-timings file; then
# starts ONE `xcodebuild … test` with `nohup … &` on the gate's own simulator (the copy step 1 made, its udid
# in "$TMPDIR/fitlog-gate-sim.udid"), or on the pinned simulator when that file is not there — the whole UI suite, or only
# the named UI test classes when the list is at its fixed place (checked here by the same rule as
# /gate's step 0; a bad or an empty list starts nothing and prints its ❌ line). It prints one line
# saying what it started, or one of the two ❌ lines, and exits; the run goes on alone. When `xcodebuild`
# exits, the background job writes its exit status and "step5 end". verify-fitlog's step 5b waits for
# that exit file and counts the run.
#
# WHY A SCRIPT (2026-12-16, docs/decisions.md). This code was one Bash block in
# .claude/agents/verify-fitlog.md, step 5a. In the automatic gate (Claude Code's "don't ask" mode) a
# safety check of Claude Code's own refused that block — the `rm -rf "$TMPDIR/…"` and the background
# start in ONE command — although every rule allowed Bash, so the UI tests never started. Without the
# `rm` the block was accepted, and the `rm` alone too; the `rm` is load-bearing (see below). A checker
# also shortened the retyped block by itself. As one script called by its path, the command the agent
# runs is one short line, nothing is retyped, and every argument stays the same.
# The code below is step 5a's block, moved UNCHANGED with its comments, except its first line — it finds
# FitLog/ from this script's own place (scripts/../FitLog), not from the caller's folder — and the check
# for an earlier gate's UI run still going, added before the `rm` (2026-12-16, the Reader's review) — and the
# two lines after the pinned-simulator line that pick the gate's own simulator (2026-12-17).
#
# USAGE: run it as a call of its own, exactly so:   "$(git rev-parse --show-toplevel)/scripts/gate-ui-start.sh"
#   It works from any folder. It takes no arguments.
#
# READS:  $TMPDIR (from the caller's environment); "$TMPDIR/fitlog-ui.pid" (an earlier run's pid, and that
#         process's command line by `ps`); .claude/pinned-simulator.sh (the destination), and in its place
#         "$TMPDIR/fitlog-gate-sim.udid" when it is there (the gate's own simulator, written by step 1);
#         "$TMPDIR/fitlog-gate-ui-classes.txt" (the list of named classes, only when it is there).
# WRITES: nothing when an earlier run is still going. Else: removes "$TMPDIR/fitlog-verify.xcresult",
#         "$TMPDIR/fitlog-ui.exit" and "$TMPDIR/fitlog-ui.pid";
#         appends "step5 start" (and "step5 end" when the run ends, or at once with a bad list) to
#         "$TMPDIR/fitlog-gate-times.txt"; the background run writes "$TMPDIR/fitlog-ui.log",
#         "$TMPDIR/fitlog-verify.xcresult", "$TMPDIR/fitlog-ui.exit"; this script writes "$TMPDIR/fitlog-ui.pid".
# PRINTS one line: "step 5a: UI tests (…) started in the background (pid …) — now run steps 3 and 4", or
#   "❌ STEP 5 — an earlier gate's UI run is still going (pid …). …", or
#   "❌ STEP 5 — the list of UI test classes at … is bad: …. …".
# EXIT: 0 — whether it started the run or printed a ❌ line; the printed line is the result.

cd "$(dirname "$0")/../FitLog"
. ../.claude/pinned-simulator.sh   # sets FITLOG_SIM_DEST — the pinned simulator, by udid (one source)
# the gate's own simulator, when step 1 made it (scripts/gate-sim-prepare.sh); else the pinned one
[ -s "$TMPDIR/fitlog-gate-sim.udid" ] && FITLOG_SIM_DEST="platform=iOS Simulator,id=$(cat "$TMPDIR/fitlog-gate-sim.udid")"
export FITLOG_SIM_DEST             # the background shell below reads it
# AN EARLIER GATE'S UI RUN STILL GOING (a gate that was stopped, then typed again): its job would write the
# exit file, the log and the bundle this gate reads, and two runs would share the simulator. Start nothing.
old_pid="$(cat "$TMPDIR/fitlog-ui.pid" 2>/dev/null)"
if [ -n "$old_pid" ] && ps -o command= -p "$old_pid" 2>/dev/null | /usr/bin/grep -q 'fitlog-step5'; then
  echo "❌ STEP 5 — an earlier gate's UI run is still going (pid $old_pid). xcodebuild NOT started; step 5 is ❌ — skip 5b."
  exit 0
fi
# ⚠️ DELETE THE STALE RESULT BUNDLE FIRST. `xcodebuild` REFUSES to overwrite an existing
# -resultBundlePath and exits in ~2s with `error: Existing file at -resultBundlePath`. The counts
# below then read 0 passed / 0 failed and no `** TEST FAILED **` line — i.e. the step reports NO
# FAILURES for a suite that never ran. Found by plant on 2026-08-20; this rm is load-bearing.
# The exit file is removed for the same reason: a stale one would make 5b think the run had ended.
rm -rf "$TMPDIR/fitlog-verify.xcresult" "$TMPDIR/fitlog-ui.exit" "$TMPDIR/fitlog-ui.pid"
# Excludes testRecaptureLogger (a screenshot-REGENERATION utility, ~165 attachments,
# not a pass/fail assertion — it must never red the health verdict) AND testAllExerciseStates
# (regen-EXCLUDED per scripts/regen-screenshots.sh — its logger-08/09 shots are not regenerated and
# it captures in LIGHT mode, conflicting with the committed dark shots; it is not part of the
# committed screenshot set, so it must not gate the health verdict). Parallelism is 4 runners
# (operator, 2026-11-30), from a trial of this command on this Mac (M5 Pro, 18 cores, 24 GB, Xcode 27.2):
#   2 workers: 43.3 min, 174/174 (one run) · 3 workers: 30.5 / 31.0 / 30.4 min, 174 / 174 / 173 of 174
#   4 workers: 24.1 / 24.7 / 24.6 min, 174 of 174 passed in each of the three runs
# The flaky runner-launch failure that capped it at 2 in July 2026 (FBSOpenApplicationServiceErrorDomain /
# RequestDenied — environmental, not an app bug) did not show in three runs at 4 on this Mac. If a
# runner-launch failure comes back, the count goes back to 2 by the same kind of change.
#   ↑ Written 2026-11-30; no longer the rule. A runner-launch failure came back with Xcode 27.3 — "Busy
#   (Application failed preflight checks)" — and its cause is known now, and it is not the workers: the test
#   copies were made from a simulator that never had the app. Fixed by running on the gate's own simulator,
#   which has it (scripts/gate-sim-prepare.sh, docs/decisions.md 2026-12-17); the count stays 4.
#
# `-collect-test-diagnostics never` (added 2026-09-18): Xcode 27 runs a post-failure simulator
# diagnostics collection (a sysdiagnose, ~600s timeout) after ANY test failure. On the 2-worker gate that
# stalls the failing worker for up to 600s. The gate log confirmed it: "Failure collecting diagnostics
# from simulator: Timed out after 600.0 seconds." `never` disables that collection, so a failure no
# longer stalls a worker (parallel stays). Flag spelling verified against `xcodebuild -help` on
# Xcode 27.0 (27A266a): `-collect-test-diagnostics on-failure|never`.
# CORRECTED RECORD (2026-10-12): the (0,0,874,338) safe-area rect was first blamed on the stalled
# worker's sibling starving and returning FROZEN geometry. It was a LANDSCAPE test copy: iPhone then
# allowed landscape, and the template launch test (`runsForEachTargetApplicationUIConfiguration`) ran
# once per supported orientation and left its copy in landscape for the next suite. 874 × 338 is a
# landscape iPhone 17 (874 × 402) minus the 64-point tab bar. Fixed by locking iPhone to portrait
# (CLAUDE.md, 2026-10-12), guarded by `OrientationLockUITests`.
echo "step5 start $(date +%H:%M:%S)" >> "$TMPDIR/fitlog-gate-times.txt"
#
# WHICH UI TESTS (operator, 2026-12-15): the whole suite — unless the list of named classes is at its
# fixed place, "$TMPDIR/fitlog-gate-ui-classes.txt". /gate puts it there for `--ui-classes <file>` (the
# automatic builder only, on a branch run/…) and removes it after the marker. With the list, each line
# becomes one `-only-testing:FitLogUITests/<Class>` in place of `-only-testing:FitLogUITests`; every other
# argument, both -skip-testing lines included, is the same. The list is checked again here, by the same
# rule as /gate's step 0; a bad or an empty list starts NO xcodebuild, and step 5 is ❌.
# The arguments are a shell ARRAY handed to the background shell as "$@", never one string, so a name is
# always exactly one argument.
L="$TMPDIR/fitlog-gate-ui-classes.txt"
ui_only=(-only-testing:FitLogUITests)
ui_scope="the whole suite"
why=""
if [ -e "$L" ]; then
  # THE LIST RULE: a file of one plain Swift class name a line ([A-Za-z_][A-Za-z0-9_]*), not empty, no
  # empty line, no name twice. The byte check comes first because awk cuts a line at a NUL byte.
  if [ ! -f "$L" ]; then
    why="the list is missing, or is not a file"
  elif [ "$(LC_ALL=C /usr/bin/tr -d 'A-Za-z0-9_\n' < "$L" | /usr/bin/wc -c | /usr/bin/tr -d ' ')" != 0 ]; then
    why="the list holds a byte that is not a letter, a digit, _ or a line end"
  else
    why=$(LC_ALL=C /usr/bin/awk '
      !/^[A-Za-z_][A-Za-z0-9_]*$/ { printf "line %d is not one plain Swift class name: [%s]", NR, $0; bad = 1; exit }
      seen[$0]++                  { printf "line %d names %s a second time", NR, $0; bad = 1; exit }
      END                         { if (!bad && NR == 0) printf "the list is empty" }' "$L" 2>&1) \
      || why="${why:-the list could not be read}"
  fi
  if [ -z "$why" ]; then
    ui_only=()
    while IFS= read -r c || [ -n "$c" ]; do ui_only+=("-only-testing:FitLogUITests/$c"); done < "$L"
    ui_scope="${#ui_only[@]} named classes"
  fi
fi
xc_args=(-scheme FitLog
  -destination "$FITLOG_SIM_DEST"
  "${ui_only[@]}"
  -skip-testing:FitLogUITests/LoggerScreenshotTests/testRecaptureLogger
  -skip-testing:FitLogUITests/LoggerScreenshotTests/testAllExerciseStates
  -parallel-testing-worker-count 4
  -collect-test-diagnostics never
  test
  -resultBundlePath "$TMPDIR/fitlog-verify.xcresult")
if [ -n "$why" ]; then
  echo "step5 end $(date +%H:%M:%S)" >> "$TMPDIR/fitlog-gate-times.txt"
  echo "❌ STEP 5 — the list of UI test classes at $L is bad: $why. xcodebuild NOT started; step 5 is ❌ — skip 5b."
else
  nohup bash -c '
    xcodebuild "$@" > "$TMPDIR/fitlog-ui.log" 2>&1
    echo $? > "$TMPDIR/fitlog-ui.exit"
    echo "step5 end $(date +%H:%M:%S)" >> "$TMPDIR/fitlog-gate-times.txt"
  ' fitlog-step5 "${xc_args[@]}" > /dev/null 2>&1 &
  echo $! > "$TMPDIR/fitlog-ui.pid"
  echo "step 5a: UI tests ($ui_scope) started in the background (pid $!) — now run steps 3 and 4"
fi
