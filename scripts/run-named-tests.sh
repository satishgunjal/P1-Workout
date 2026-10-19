#!/usr/bin/env bash
# run-named-tests.sh — run NAMED tests on the pinned simulator, and refuse to call a run good unless
# every named test really ran. The ONE way /plant, /capture and schema-guard-clear.sh run tests.
#
# WHY THIS EXISTS ((eo), 2026-10-18). xcodebuild's exit code does NOT catch a run that executed zero
# tests. A scratch helper turned the bare word `VoiceNoteStagingSweepTests` into
# `-only-testing:FitLogTests/BackupRestoreAllOrNothingTests/VoiceNoteStagingSweepTests` — a method that
# does not exist — and xcodebuild ran 0 tests, printed "** TEST SUCCEEDED **" and exited 0, three times.
# The result bundle is what tells the truth: `xcresulttool get test-results summary` reports
# totalTestCount 0 and result "unknown" for such a run, and `get test-results tests` lists every test
# that executed. This script reads the bundle and compares it with what was named.
#
# Not for the gate's own test runs: verify-fitlog steps 2 and 5 run whole targets in parallel and are
# measured by scripts/count-tests.sh. Do not reuse count-tests.sh's log matcher here — it knows only the
# parallel-run line format.
#
# USAGE (from anywhere):
#   scripts/run-named-tests.sh [--label NAME] [--out DIR] [--derived-data DIR] [--no-skips] [--dest D]
#                              [--] ID [ID ...]
#
#   ID       Target/Class or Target/Class/method, where Target is FitLogTests or FitLogUITests:
#              FitLogTests/VoiceNoteStagingSweepTests
#              FitLogTests/VoiceNoteStagingSweepTests/testIsStagedCopyName_exactPattern
#            A bare class or method name, a bare target, `()` or any other form is REJECTED (exit 2).
#   --label  names the run: a FRESH folder `<NAME>.XXXXXX` (mktemp -d) inside the script's OWN folder
#            (below) holds <NAME>.xcresult, <NAME>.log and <NAME>.*.json. Default `run`. Letters, digits,
#            `.`, `_` and `-` only. Every run gets a new folder, so the bundle read is always this run's and
#            nothing ever needs deleting — THE SCRIPT DELETES NOTHING (it contains no `rm`). The output
#            prints `bundle=` and `log=`; old run folders are left for the caller to remove.
#   --out    where the script's own folder goes. Default `$TMPDIR/fitlog-named-tests`. Must be OUTSIDE the
#            repo, judged by identity (below); a `.` or `..` component is refused.
#            THE OWN-FOLDER RULE: the script writes ONLY inside a folder it created and marked with the file
#            `.run-named-tests-owned`. If --out bears that marker, it is used. If --out does not exist, the
#            script creates it and marks it. If --out exists WITHOUT the marker, the script uses (creating
#            and marking it) the subfolder `<--out>/run-named-tests` — and if THAT exists without the
#            marker, it refuses (exit 3). Inside it, each run writes only into its own fresh mktemp folder.
#            THE REPO is the checkout this script lives in, confirmed with git, AND — when that checkout is
#            a git worktree — the main checkout too (from `git rev-parse --git-common-dir`).
#   --derived-data  passed to xcodebuild as -derivedDataPath (e.g. a scratch folder deleted afterwards).
#            Made absolute, and held to the same outside-the-repo rule. The script never deletes it.
#   --no-skips  a SKIPPED test makes the run INVALID (exit 2) — "passed" then means ran AND passed, every
#            one. schema-guard-clear.sh passes it. Without it, skipped tests are counted and printed
#            (`skipped=` on the summary, nodes and per-ID lines) but don't change the verdict.
#            LIMIT: it sees only what the bundle reports as skipped. A test switched OFF in the scheme or a
#            test plan never runs and is absent from the bundle, not "skipped", so --no-skips cannot see it
#            (a switched-off METHOD named directly still fails as "matched nothing"; one inside a named class
#            is simply missing from that class's count). Today FitLog has no .xcscheme or .xctestplan in the
#            repo — the scheme is Xcode's auto-created one, which switches off no tests (checked 2026-10-19).
#   --dest D replaces the pinned destination — only for schema-guard-clear.sh's SCHEMA_GUARD_DEST, when the
#            pinned simulator is gone. The output then says loudly that the run is NOT on the pinned
#            simulator. /plant and /capture never pass it.
#
# HOW IT RUNS — exactly as /plant and /capture specify: `xcodebuild test` (always a rebuild, never
# test-without-building), `-parallel-testing-enabled NO`, `-collect-test-diagnostics never`, the pinned
# `id=` destination from .claude/pinned-simulator.sh, one `-only-testing:` per ID, a fresh result bundle.
#
# EXIT CODES:
#   0  PASSED  — every named ID ran, every test that ran passed, and xcodebuild agreed (exit 0).
#   1  FAILED  — every named ID ran, and at least one test FAILED (xcodebuild exit non-zero). This is what
#                a plant expects: RED. Whether it is red for the INTENDED reason is still the caller's
#                judgement — the failure messages are printed for that.
#   2  INVALID — the run proves nothing, and is NEVER green and NEVER red: an ID rejected (or none
#                given); zero tests executed; the result "unknown" or anything but Passed/Failed; the
#                build failed (decided from the log BEFORE the bundle is read, so a build failure is
#                always 2, never 3); no result bundle; a named ID matched nothing; a named method ran
#                other than exactly once; a test ran that no ID names; with --no-skips, any test skipped;
#                or the bundle contradicts itself or xcodebuild.
#   3  TOOL ERROR — this script could not do its job: the repo's own folder could not be found or
#                confirmed with git; .claude/pinned-simulator.sh missing, failing, or setting no destination;
#                an unknown option, a bad --label, --out or --derived-data inside the repo (or with a `.`/`..`
#                component, a dangling symlink or a non-folder on the way), a folder it may not own, a fresh
#                run folder that could not be made, jq/xcrun/xcodebuild/git missing, or a bundle xcresulttool
#                could not read. Prints `executed=unknown` last.
#                ANY EXIT THE SCRIPT DID NOT DELIBERATELY CHOOSE IS ALSO 3: an EXIT trap maps an unplanned
#                status (an unset variable under `set -u`, a sourced file that exits, an interrupt) to 3, so
#                ONLY the verdict path's FAILED can return 1 — a script bug can never read as a plant's RED.
#                Any exit code other than 0, 1 and 2 is a tool error.
#
# OUTPUT: key=value lines, one `id <ID>: executed=…` line per ID, each failed test with its failure
# messages, a `verdict:` line, and LAST `executed=<N>` — the count every caller reports.
# "executed" counts tests whose result is Passed, Failed or Expected Failure; a skipped test did not run.

set -u

# ---- 0. exits: only the ones chosen on purpose ------------------------------------------------------
# Every deliberate exit goes through `leave CODE`. The EXIT trap turns any OTHER exit — bash's own exit 1
# on an unset variable under `set -u`, a sourced file that calls exit, an interrupt — into 3, TOOL ERROR.
# WHY (second code review, 2026-10-19): a missing pinned-simulator.sh made the script die with bash's
# exit 1, and /plant reads exit 1 as RED. Now 1 comes only from the verdict path's FAILED.
chosen=""
leave() { chosen="$1"; exit "$1"; }
on_exit() {
  local rc=$?
  if [ -z "$chosen" ] || [ "$rc" != "$chosen" ]; then
    echo "run-named-tests: TOOL ERROR — unplanned exit (status $rc) — mapped to 3" >&2
    echo "verdict: TOOL ERROR (exit 3)"
    echo "executed=unknown"
    exit 3
  fi
}
trap on_exit EXIT
trap 'exit 130' INT TERM HUP

usage_error() { echo "run-named-tests: TOOL ERROR — $1" >&2; echo "verdict: TOOL ERROR (exit 3)"; echo "executed=unknown"; leave 3; }
invalid_early() { echo "run-named-tests: INVALID — $1" >&2; echo "verdict: INVALID (exit 2) — nothing ran"; echo "executed=0"; leave 2; }

# ---- 0b. the repo's own folder, FAIL CLOSED ----------------------------------------------------------
# WHY (second code review): with an exported CDPATH containing ".", `cd` printed the folder it chose, so
# REPO_ROOT came back with extra text — or empty — and EVERY path then counted as outside the repo.
# So: no CDPATH, cd's output silenced, an empty or unconfirmed REPO_ROOT stops the script, and git must
# agree it is this checkout's top folder.
unset CDPATH
command -v git >/dev/null 2>&1 || usage_error "'git' not found — cannot confirm the repo's own folder"
SCRIPT_DIR="$(cd -- "$(dirname -- "$0")" >/dev/null 2>&1 && pwd -P)" || SCRIPT_DIR=""
[ -n "$SCRIPT_DIR" ] && [ -d "$SCRIPT_DIR" ] || usage_error "cannot find the script's own folder"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/.." >/dev/null 2>&1 && pwd -P)" || REPO_ROOT=""
[ -n "$REPO_ROOT" ] && [ -d "$REPO_ROOT" ] || usage_error "cannot find the repo's own folder"
git_top="$(git -C "$SCRIPT_DIR" rev-parse --show-toplevel 2>/dev/null)" || git_top=""
[ -n "$git_top" ] && [ "$git_top" -ef "$REPO_ROOT" ] \
  || usage_error "git does not confirm '$REPO_ROOT' as this checkout's top folder (git says '${git_top:-nothing}')"
[ -f "$REPO_ROOT/scripts/run-named-tests.sh" ] && [ "$REPO_ROOT/scripts/run-named-tests.sh" -ef "$0" ] \
  || usage_error "'$REPO_ROOT' is not the checkout this script lives in"
# THE MAIN CHECKOUT, when this one is a worktree: the shared git folder and the checkout that owns it.
git_common="$(git -C "$SCRIPT_DIR" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || git_common=""
[ -n "$git_common" ] && [ -d "$git_common" ] || usage_error "git could not report the shared git folder (--git-common-dir)"
PROTECTED=("$REPO_ROOT" "$git_common")
[ "$(basename "$git_common")" = ".git" ] && PROTECTED+=("$(dirname "$git_common")")

label="run"
out="${TMPDIR:-/tmp}/fitlog-named-tests"
dd=""
no_skips=0
dest_override=""
ids=()
while [ $# -gt 0 ]; do
  case "$1" in
    --label)        [ $# -ge 2 ] || usage_error "--label needs a value"; label="$2"; shift 2 ;;
    --out)          [ $# -ge 2 ] || usage_error "--out needs a value"; out="$2"; shift 2 ;;
    --derived-data) [ $# -ge 2 ] || usage_error "--derived-data needs a value"; dd="$2"; shift 2 ;;
    --no-skips)     no_skips=1; shift ;;
    --dest)         [ $# -ge 2 ] || usage_error "--dest needs a value"; dest_override="$2"; shift 2 ;;
    --)             shift; while [ $# -gt 0 ]; do ids+=("$1"); shift; done ;;
    -*)             usage_error "unknown option '$1'" ;;
    *)              ids+=("$1"); shift ;;
  esac
done

# ---- 1. the identifiers: explicit Target/Class[/method] only ----------------------------------------
# WHY: a bare word is ambiguous — xcodebuild reads `Foo` as a TARGET and `A/B` as Class/method of
# whatever target it guesses — and an ambiguous id is how the zero-test run happened.
[ ${#ids[@]} -gt 0 ] || invalid_early "no test identifiers given"
for id in "${ids[@]}"; do
  if ! [[ "$id" =~ ^(FitLogTests|FitLogUITests)(/[A-Za-z_][A-Za-z0-9_]*){1,2}$ ]]; then
    invalid_early "REJECTED identifier '$id' — the form is FitLogTests/<Class>[/<method>] or FitLogUITests/<Class>[/<method>]"
  fi
done

# ---- 2. tools, label, output folder ------------------------------------------------------------------
for tool in xcodebuild xcrun jq; do
  command -v "$tool" >/dev/null 2>&1 || usage_error "'$tool' not found"
done
[[ "$label" =~ ^[A-Za-z0-9._-]+$ ]] || usage_error "bad --label '$label' (letters, digits, . _ - only)"
# OUTSIDE THE REPO, BY IDENTITY. The disk ignores letter case, so comparing path TEXT let
# `/users/…/code/fitlog/x` through (code review, 2026-10-19). `-ef` compares device and inode: walk from the
# folder (symlinks resolved) up to `/`, and refuse if any step IS a protected folder (this checkout, the
# shared git folder, the main checkout) — no spelling, case or link can get past that.
is_in_repo() {   # $1 = an EXISTING directory; 0 = the repo or inside it, 1 = outside, 2 = cannot tell
  local d r
  d="$(cd -- "$1" >/dev/null 2>&1 && pwd -P)" || return 2
  [ -n "$d" ] || return 2
  while :; do
    for r in "${PROTECTED[@]}"; do [ "$d" -ef "$r" ] && return 0; done
    [ "$d" = "/" ] && return 1
    d="$(dirname "$d")"
  done
}
# A path to check before it exists: absolute, no `.`/`..` component (mkdir -p would resolve one AFTER the
# check), and its nearest EXISTING ancestor must be outside the repo — so nothing is ever created inside it.
outside_repo_or_die() {   # $1 = option name, $2 = path; sets $abs_path (no subshell, so exit 3 is real)
  local p="$2" a
  case "$p" in /*) ;; *) p="$PWD/$p" ;; esac
  case "/$p/" in */./*|*/../*) usage_error "$1 '$2' has a '.' or '..' component — give a plain path" ;; esac
  a="$p"
  while [ ! -d "$a" ]; do
    # Something there that is not a folder — a dangling symlink (it could point anywhere once created) or
    # a file — fails closed: refuse rather than guess where it leads.
    if [ -L "$a" ] || [ -e "$a" ]; then
      usage_error "$1 '$2': '$a' is a dangling symlink or not a folder — refusing"
    fi
    a="$(dirname "$a")"
  done
  is_in_repo "$a"
  case $? in
    1) ;;
    0) usage_error "$1 '$2' is inside the repo — scratch output stays outside it" ;;
    *) usage_error "$1 '$2': cannot resolve '$a' to tell whether it is inside the repo — refusing" ;;
  esac
  abs_path="$p"
}

# The pinned destination — before anything is created. A missing or failing settings file, or one that
# sets no destination, is a TOOL ERROR (3), never bash's own exit 1.
pinned="$REPO_ROOT/.claude/pinned-simulator.sh"
[ -f "$pinned" ] && [ -r "$pinned" ] || usage_error "'$pinned' is missing or unreadable"
FITLOG_SIM_DEST=""
# shellcheck source=../.claude/pinned-simulator.sh
. "$pinned" || usage_error "sourcing '$pinned' failed"
[ -n "${FITLOG_SIM_DEST:-}" ] || usage_error "'$pinned' set no FITLOG_SIM_DEST"
dest="${dest_override:-$FITLOG_SIM_DEST}"

outside_repo_or_die --out "$out"; out="$abs_path"
if [ -n "$dd" ]; then outside_repo_or_die --derived-data "$dd"; dd="$abs_path"; fi

# THE OWN-FOLDER RULE (code reviews, 2026-10-19): a clean-up once deleted any <label>.* in --out, including
# a file the script never made. Now the script writes only inside a folder bearing MARK, each run in a fresh
# mktemp folder there — and deletes nothing at all.
MARK=".run-named-tests-owned"
is_owned() { [ -d "$1" ] && [ ! -L "$1" ] && [ -f "$1/$MARK" ] && [ ! -L "$1/$MARK" ]; }
make_owned() {   # creates $1 (plain mkdir: fails if it already exists) and marks it
  mkdir "$1" 2>/dev/null || return 1
  printf 'Created by scripts/run-named-tests.sh, which writes only inside a folder bearing this file.\n' \
    > "$1/$MARK"
}
if is_owned "$out"; then
  work="$out"
elif [ ! -e "$out" ] && [ ! -L "$out" ]; then
  mkdir -p "$(dirname "$out")" && make_owned "$out" || usage_error "cannot create its own folder '$out'"
  work="$out"
else
  work="$out/run-named-tests"
  if is_owned "$work"; then :
  elif [ -e "$work" ] || [ -L "$work" ]; then
    usage_error "'$work' exists but is not this script's own folder (no $MARK) — refusing to write there"
  else
    make_owned "$work" || usage_error "cannot create its own folder '$work'"
  fi
fi
work_abs="$(cd "$work" && pwd -P)" || usage_error "cannot resolve '$work'"
is_in_repo "$work_abs"
[ $? -eq 1 ] || usage_error "'$work_abs' resolves inside the repo, or cannot be checked — scratch output stays outside it"

# A FRESH FOLDER PER RUN (second code review): mktemp -d makes a new, empty folder that did not exist a
# moment ago, so no stale bundle can be read (or make xcodebuild exit 64), two runs with one label never
# meet, and nothing ever needs deleting.
run_dir="$(mktemp -d "$work_abs/$label.XXXXXX" 2>/dev/null)" || run_dir=""
[ -n "$run_dir" ] && [ -d "$run_dir" ] && [ ! -L "$run_dir" ] || usage_error "could not make a fresh run folder in '$work_abs'"
bundle="$run_dir/$label.xcresult"
log="$run_dir/$label.log"
summary_json="$run_dir/$label.summary.json"
tests_json="$run_dir/$label.tests.json"

only=()
for id in "${ids[@]}"; do only+=("-only-testing:$id"); done
dd_args=()
[ -n "$dd" ] && dd_args=(-derivedDataPath "$dd")

echo "run-named-tests: label=$label"
echo "destination=$dest"
[ "$dest" != "$FITLOG_SIM_DEST" ] && echo "⚠️ DESTINATION OVERRIDDEN by --dest — this run is NOT on the pinned simulator ($FITLOG_SIM_DEST)"
[ "$no_skips" -eq 1 ] && echo "no_skips=1 (a skipped test makes the run INVALID)"
for id in "${ids[@]}"; do echo "named=$id"; done
echo "run_dir=$run_dir"
echo "bundle=$bundle"
echo "log=$log"

# ---- 3. the run --------------------------------------------------------------------------------------
( cd -- "$REPO_ROOT/FitLog" >/dev/null 2>&1 && xcodebuild test -scheme FitLog -destination "$dest" \
    -parallel-testing-enabled NO -collect-test-diagnostics never \
    -resultBundlePath "$bundle" ${dd_args[@]+"${dd_args[@]}"} "${only[@]}" ) > "$log" 2>&1
xc=$?
echo "xcodebuild_exit=$xc"
# `error:` lines, minus the app's own CoreData log noise (hundreds per run, none of them build errors).
# Searched ONCE; the count and the excerpt both come from that one result.
error_text="$(/usr/bin/grep 'error:' "$log" | /usr/bin/grep -v 'CoreData:')"
if [ -n "$error_text" ]; then errors=$(printf '%s\n' "$error_text" | wc -l | tr -d ' '); else errors=0; fi
echo "log_error_lines=$errors (CoreData log lines excluded)"
[ "$errors" -gt 0 ] && printf '%s\n' "$error_text" | sort -u | cut -c1-300 | head -8 | sed 's/^/  /'
# A BUILD FAILURE is decided here, from the log, BEFORE the bundle is read — so it is always INVALID (2),
# never a tool error (3) because a build-failed bundle could not be read (code review, 2026-10-19).
if /usr/bin/grep -qE '\*\* (TEST )?BUILD FAILED \*\*|Testing cancelled because the build failed' "$log"; then
  echo "verdict: INVALID (exit 2) — the build failed; a build error is not a test result"
  echo "executed=0"
  leave 2
fi

if [ ! -d "$bundle" ]; then
  echo "verdict: INVALID (exit 2) — no result bundle was written, so nothing is known to have run"
  echo "executed=0"
  leave 2
fi

# ---- 4. read the bundle ------------------------------------------------------------------------------
xcrun xcresulttool get test-results summary --path "$bundle" --format json > "$summary_json" 2>>"$log" \
  || usage_error "xcresulttool could not read the summary of '$bundle'"
xcrun xcresulttool get test-results tests --path "$bundle" --format json > "$tests_json" 2>>"$log" \
  || usage_error "xcresulttool could not read the tests of '$bundle'"

# One fact per line, tab-separated. A test's path is its nodeIdentifierURL minus
# `test://com.apple.xcode/<container>/`, i.e. Target/Class/method — the same form as an ID.
facts=$(jq -r -n --slurpfile s "$summary_json" --slurpfile t "$tests_json" --args '
  ($s[0]) as $sum
  | [$t[0] | .. | objects | select(.nodeType? == "Test Case")
      | { path: ((.nodeIdentifierURL // "") | sub("^test://com\\.apple\\.xcode/[^/]+/"; "")),
          result: (.result // "none"),
          msgs: [.. | objects | select(.nodeType? == "Failure Message") | .name] }] as $nodes
  | def ran: .result == "Passed" or .result == "Failed" or .result == "Expected Failure";
    def covers($id; $p): if ($id | split("/") | length) == 3 then $p == $id else ($p | startswith($id + "/")) end;
  ["summary", ($sum.totalTestCount // -1), ($sum.result // "none"), ($sum.passedTests // -1),
     ($sum.failedTests // -1), ($sum.skippedTests // -1)] ,
  ["nodes", ($nodes | length), ($nodes | map(select(ran)) | length),
     ($nodes | map(select(ran | not) | select(.result != "Skipped")) | length),
     ($nodes | group_by(.path) | map(select(length > 1)) | length),
     ($nodes | map(.path as $p | select(all($ARGS.positional[]; covers(.; $p) | not))) | length),
     ($nodes | map(select(.result == "Skipped")) | length)],
  ($ARGS.positional[] as $id
     | ($nodes | map(select(covers($id; .path)))) as $m
     | ["id", $id, ($m | map(select(ran)) | length), ($m | map(select(.result == "Failed")) | length),
        ($m | map(select(.result == "Skipped")) | length)]),
  ($nodes[] | select(.result == "Failed") | .path as $p
     | (if (.msgs | length) == 0 then ["failed", $p, "(no failure message)"]
        else (.msgs[:4][] | ["failed", $p, (. | gsub("\n"; " ") | .[0:300])]) end))
  | @tsv' "${ids[@]}") || usage_error "jq could not read the bundle's JSON"

total=-1; result=none; passed=-1; failed=-1; skipped=-1
nodes=-1; executed=-1; odd=-1; dups=-1; outside=-1
id_lines=""; fail_lines=""
skipped_nodes=-1
while IFS=$'\t' read -r kind a b c d e f; do
  case "$kind" in
    summary) total=$a; result=$b; passed=$c; failed=$d; skipped=$e ;;
    nodes)   nodes=$a; executed=$b; odd=$c; dups=$d; outside=$e; skipped_nodes=$f ;;
    id)      id_lines="$id_lines$a"$'\t'"$b"$'\t'"$c"$'\t'"$d"$'\n' ;;
    failed)  fail_lines="$fail_lines$a"$'\t'"$b"$'\n' ;;
  esac
done <<< "$facts"

echo "summary: result=$result totalTestCount=$total passed=$passed failed=$failed skipped=$skipped"
echo "nodes: test_cases=$nodes executed=$executed skipped=$skipped_nodes"

invalid=""
add_invalid() { invalid="$invalid  - $1"$'\n'; }

# ---- 5. the checks: each one alone makes the run INVALID ---------------------------------------------
# Zero tests, or an "unknown" result: the run that printed TEST SUCCEEDED having run nothing.
if [ "$total" -le 0 ] || [ "$executed" -le 0 ]; then
  add_invalid "zero tests executed (totalTestCount=$total, executed=$executed)"
fi
if [ "$result" != "Passed" ] && [ "$result" != "Failed" ]; then
  add_invalid "the bundle's result is '$result', not Passed or Failed"
fi
[ "$nodes" -ne "$total" ] && add_invalid "the bundle disagrees with itself: $nodes test cases listed, totalTestCount=$total"
[ "$odd" -ne 0 ] && add_invalid "$odd test case(s) with a result other than Passed / Failed / Expected Failure / Skipped"
[ "$dups" -ne 0 ] && add_invalid "$dups test(s) listed more than once"
[ "$outside" -ne 0 ] && add_invalid "$outside test(s) ran that no named identifier covers"
# --no-skips: a skipped test did not run, so "every test passed" would be false. Both counts are checked —
# the summary's skippedTests and the listed test cases whose result is Skipped.
if [ "$no_skips" -eq 1 ] && { [ "$skipped" -ne 0 ] || [ "$skipped_nodes" -ne 0 ]; }; then
  add_invalid "--no-skips: $skipped_nodes test(s) SKIPPED (summary skippedTests=$skipped) — a skipped test did not run"
fi

# Every named identifier must have run: a class at least once, a method exactly once.
while IFS=$'\t' read -r id n nf ns; do
  [ -n "$id" ] || continue
  echo "id $id: executed=$n failed=$nf skipped=$ns"
  parts=$(printf '%s' "$id" | awk -F/ '{print NF}')
  if [ "$n" -eq 0 ]; then
    add_invalid "named '$id' matched nothing that executed"
  elif [ "$parts" -eq 3 ] && [ "$n" -ne 1 ]; then
    add_invalid "named method '$id' ran $n times, not exactly once"
  fi
done <<< "$id_lines"

if [ -n "$fail_lines" ]; then
  echo "failures:"
  printf '%s' "$fail_lines" | while IFS=$'\t' read -r p m; do echo "  $p — $m"; done
fi

# ---- 6. the verdict ----------------------------------------------------------------------------------
if [ -n "$invalid" ]; then
  echo "verdict: INVALID (exit 2) — this run proves nothing; it is neither green nor RED:"
  printf '%s' "$invalid"
  code=2
elif [ "$result" = "Passed" ] && [ "$failed" -eq 0 ] && [ "$xc" -eq 0 ]; then
  if [ "$skipped_nodes" -gt 0 ]; then
    echo "verdict: PASSED (exit 0) — every named identifier ran and every test that ran passed; $skipped_nodes SKIPPED (did not run)"
  else
    echo "verdict: PASSED (exit 0) — every named identifier ran and passed"
  fi
  code=0
elif [ "$result" = "Failed" ] && [ "$failed" -gt 0 ] && [ "$xc" -ne 0 ]; then
  echo "verdict: FAILED (exit 1) — every named identifier ran; $failed test(s) failed"
  code=1
else
  echo "verdict: INVALID (exit 2) — the bundle (result=$result, failed=$failed) contradicts xcodebuild (exit $xc)"
  code=2
fi
echo "executed=$executed"
leave "$code"
