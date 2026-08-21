#!/usr/bin/env bash
# count-tests.sh — measure HOW MANY TESTS RAN, stably. Used by verify-fitlog steps 2 and 5.
#
# WHY THIS EXISTS. Both of the gate's test counts were measured off `xcodebuild` stdout with
# `grep -c "' passed on '"`, and that quantity is NOT stable. Two defects, both measured on
# 2026-08-20 in the very logs the last green gate recorded:
#
#   1. INTERLEAVING. xcodebuild writes progress lines from another thread into a half-written
#      result line, so the result marker is destroyed:
#        `…testKey_overheadPress()' passe2026-08-20 21:33:21.625 xcodebuild[…]`   (cut AFTER the name)
#        `Test case 'AppRouterTests.te2026-08-20 23:03:07.025 xcodebuild[…]`      (cut INSIDE the name)
#      The first shape made a gate measure 485 on a tree where all 486 passed, and FAIL.
#   2. RE-EXECUTION. `FitLogUITestsLaunchTests.testLaunch()` runs once per worker under the
#      2-worker split — measured 4 executions in one log — so the raw count drifted 42 → 41 → 40
#      against a stable 39 source methods with no code change.
#
# THE QUANTITY THIS SCRIPT REPORTS is the number of DISTINCT tests observed to have run. That is
# what the decrease tripwire actually wants to know ("were tests removed?"), and it is immune to
# both defects: a name survives an interleave that eats the rest of its line, and a name seen
# twice counts once.
#
# TWO SOURCES, cross-checked every run:
#   * PRIMARY — the `.xcresult` bundle via `xcresulttool`. Structural, deduped by construction,
#     and never touched by stdout interleaving. This is the authority when it is available.
#   * FALLBACK / CROSS-CHECK — the log: unique complete test names, PLUS orphan result fragments
#     (a line carrying `' passed on '` / `' failed on '` but NO complete name — that is the tail
#     of a name-splitting interleave, and it is the only way to recover shape 2 from a log).
#     Validated against three real gate logs and six planted corruptions; see
#     docs/decisions.md 2026-08-21 (test-count stability).
#
# RESIDUAL, stated rather than hidden: if an interleave cuts INSIDE the name and the tail never
# resumes, the log loses that test and the log-derived figure is 1 short. Proven by plant. No
# log-only method can recover it — which is exactly why the bundle is the primary and why a
# DISAGREE between the two is reported instead of silently resolved.
#
# USAGE:  scripts/count-tests.sh <log-path> [xcresult-path]
# Prints `key=value` lines. `tests=` is the figure to report and to hand to gate-pass.sh.
# Exit 0 = measured. Exit 2 = could NOT measure (prints tests=UNKNOWN). NEVER prints 0 for an
# unmeasurable run — absent is not zero, and a run that did not happen is not a clean run.

set -u
G=/usr/bin/grep
LOG="${1:-}"
BUNDLE="${2:-}"
# A complete test name as it appears at the HEAD of a result line. The head is what survives an
# interleave (the intruding line eats the TAIL), so anchoring here is the robust choice. The
# closing quote is deliberately NOT required: a cut landing between `()` and `'` still matches.
NAME="Test case '[A-Za-z_][A-Za-z0-9_]*\.[A-Za-z0-9_]+\(\)"

if [ -z "$LOG" ] || [ ! -r "$LOG" ]; then
  echo "tests=UNKNOWN"
  echo "error=log not readable: '${LOG:-<none>}' — the count did NOT run"
  exit 2
fi

# ---- log side ----------------------------------------------------------------
log_unique=$($G -oE "$NAME" "$LOG" | sort -u | wc -l | tr -d ' ')
# ORPHAN TERM — a line carrying the result marker with NO complete name, i.e. the tail of a
# name-splitting interleave. THE DEPENDENCY THIS RESTS ON, verified rather than assumed: `Test
# suite` lines must NOT carry the marker, or every suite would be counted as a test. They say
# `Test suite 'X' started on '…'` — measured 2026-08-21 against a 486-test log, 0 of 60+ suite
# lines match `' passed on '`, and the orphan set was exactly the one real split tail. If a future
# Xcode changes suite lines to `passed on`, THIS TERM OVERCOUNTS — re-verify before trusting it.
log_orphans=$($G -E "' (passed|failed) on '" "$LOG" | $G -cvE "$NAME")
log_total=$((log_unique + log_orphans))
log_old=$($G -c "' passed on '" "$LOG")          # the OLD, unstable figure — reported for contrast only
log_raw=$($G -c 'Test case' "$LOG")              # raw result lines, i.e. EXECUTIONS not tests
log_splits=$($G -cE ".[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]+ xcodebuild" "$LOG")

# ---- bundle side (primary) ---------------------------------------------------
xc_total=""; xc_passed=""; xc_failed=""; xc_skipped=""
if [ -n "$BUNDLE" ] && [ -d "$BUNDLE" ] && command -v jq >/dev/null 2>&1; then
  summary=$(xcrun xcresulttool get test-results summary --path "$BUNDLE" --format json 2>/dev/null)
  if [ -n "$summary" ]; then
    xc_total=$(printf '%s' "$summary"   | jq -r '.totalTestCount // empty' 2>/dev/null)
    xc_passed=$(printf '%s' "$summary"  | jq -r '.passedTests // empty'    2>/dev/null)
    xc_failed=$(printf '%s' "$summary"  | jq -r '.failedTests // empty'    2>/dev/null)
    xc_skipped=$(printf '%s' "$summary" | jq -r '.skippedTests // empty'   2>/dev/null)
  fi
fi

# ---- pick the figure + cross-check ------------------------------------------
if [ -n "$xc_total" ]; then
  tests="$xc_total"; source="xcresult"
  if [ "$xc_total" -eq "$log_total" ]; then cross="AGREE"
  else cross="DISAGREE"; fi
else
  tests="$log_total"; source="log-dedup"
  cross="UNAVAILABLE (no readable .xcresult — figure is log-derived)"
fi

echo "tests=$tests"
echo "countMethod=dedup-v2"
echo "source=$source"
echo "crosscheck=$cross"
echo "xcresult_total=${xc_total:-n/a} xcresult_passed=${xc_passed:-n/a} xcresult_failed=${xc_failed:-n/a} xcresult_skipped=${xc_skipped:-n/a}"
echo "log_unique=$log_unique log_orphan_fragments=$log_orphans log_total=$log_total"
echo "log_executions=$log_raw log_interleaved_lines=$log_splits"
echo "old_method_passed=$log_old   # unstable — for contrast only, never for the baseline"
if [ "$cross" = "DISAGREE" ]; then
  echo "⚠️ CROSS-CHECK DISAGREE — bundle says $xc_total, log says $log_total. Reporting the bundle."
  echo "   A name-splitting interleave whose tail never resumed will do this (log short by 1+)."
fi
if [ "$tests" -eq 0 ]; then
  echo "❌ ZERO tests measured — the suite did NOT run. This is NOT a pass."
  exit 2
fi
exit 0
