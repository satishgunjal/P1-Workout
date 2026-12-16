#!/usr/bin/env bash
# gate-pass.sh — writes/clears the /gate result marker for the commit guard.
#
# Called by /gate (Step 3) with the merged verdict as $1:
#     gate-pass.sh "PASS"                → marker written (authorizes commits)
#     gate-pass.sh "PASS (with warnings)" → marker written (authorizes commits)
#     gate-pass.sh "FAIL"                → marker + ref DELETED (nothing authorized)
# Environment: GATE_UNIT_TESTS, GATE_UI_TESTS, GATE_COUNT_METHOD (below) and GATE_UI_SCOPE ("classes" when
# the gate ran named UI test classes only, else "full"; recorded as the marker's "uiScope").
#
# On a green verdict it snapshots the FULL working tree to a git tree object via a
# temp index (includes untracked non-ignored files, respects .gitignore), pins it
# against gc with refs/gate/last-tested, and records it in .claude/.gate-passed.
# The commit guard — git's pre-commit hook (.githooks/pre-commit, through
# .claude/hooks/guard-core.sh; the Claude Code hook gate-commit-guard.sh is a second
# layer, active only in CLI sessions) — later compares each staged blob against
# that tree, so "you commit what was tested" holds per-file.
#
# HONEST SCOPE: this is an ANTI-FORGETTING interlock with a LOUD override, not a
# hard security boundary. The marker is model-written by /gate (a skipped write
# fails SAFE → commits block). Tooling only: reads git state, writes one local
# marker file + one local ref. Never touches app data, schema, or the store.

set -u

VERDICT="${1:-}"
HOOK_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$HOOK_DIR/../.." && pwd)"
MARKER="$HOOK_DIR/../.gate-passed"
REF="refs/gate/last-tested"
# Test counts MEASURED by verify-fitlog this run, recorded so the NEXT run can detect a
# DECREASE (tests silently removed). Empty = not supplied; the consumer must treat a missing
# value as "no baseline", never as "zero". A hardcoded baseline was tried and went stale by
# 339 tests without anyone noticing — see docs/decisions.md 2026-08-20.
UNIT="${GATE_UNIT_TESTS:-}"
UI="${GATE_UI_TESTS:-}"
# The METHOD those counts were measured by, recorded so a count can never be compared against a
# count of a DIFFERENT quantity. When the method changed on 2026-08-20 (raw result lines →
# distinct tests, see scripts/count-tests.sh) the stored 486/40 became INCOMPARABLE: 40 was a
# count of executions, and a deduped run measures 38 for the same suite. Without this field the
# next gate would have read that as "2 tests removed". Absent/unknown = the consumer treats the
# stored counts as NO BASELINE (fails safe, never as a decrease). Never hand-edit the numbers in
# the marker to make a comparison pass — re-gate instead.
METHOD="${GATE_COUNT_METHOD:-}"
# WHICH UI TESTS the gate's step 5 ran (operator, 2026-12-15): "full" = the whole UI suite; "classes" =
# only the classes named by `/gate --ui-classes <file>` (the automatic builder, on a branch run/…). It is
# "classes" when /gate says so OR when the list still lies at its fixed place — the list is what makes
# verify-fitlog's step 5 smaller, so its presence alone can never yield a "full" marker. With "classes"
# the UI count is recorded as null: a count of named classes is not a baseline for the whole suite. The
# commit guard lets a marker that is not "full" clear a commit only on a branch run/… (guard-core.sh).
UI_LIST="${TMPDIR:-/tmp}/fitlog-gate-ui-classes.txt"
if [ "${GATE_UI_SCOPE:-}" = "classes" ] || [ -e "$UI_LIST" ]; then UI_SCOPE=classes; else UI_SCOPE=full; fi

cd "$REPO_ROOT" || exit 1

# --- FAIL (or empty/unknown verdict): clear everything, authorize nothing ---
case "$VERDICT" in
  PASS|"PASS (with warnings)") : ;;   # green — fall through to write
  *)
    rm -f "$MARKER"
    git update-ref -d "$REF" 2>/dev/null || true
    echo "[gate-pass] verdict '$VERDICT' — cleared marker + $REF (no commit authorized)."
    exit 0
    ;;
esac

# --- green: snapshot the full working tree without touching the real index ---
tmp_index="$(mktemp "${TMPDIR:-/tmp}/fitlog-gate-index.XXXXXX")"
trap 'rm -f "$tmp_index"' EXIT
export GIT_INDEX_FILE="$tmp_index"
if ! git read-tree HEAD 2>/dev/null; then
  # No HEAD yet (unborn branch) — start from an empty index.
  : > "$tmp_index"
fi
git add -A
tested_tree="$(git write-tree)"
unset GIT_INDEX_FILE

if [ -z "$tested_tree" ]; then
  echo "[gate-pass] ERROR: could not compute tested-tree; marker NOT written." >&2
  exit 1
fi

# Pin the tree so gc cannot prune it between gate and commit.
git update-ref "$REF" "$tested_tree"

head_sha="$(git rev-parse HEAD 2>/dev/null || echo "")"
now="$(date +%s)"
# Counts are emitted as JSON numbers when supplied, else `null` (never 0 — absent is not zero).
unit_json="${UNIT:-null}"; ui_json="${UI:-null}"
case "$unit_json" in ''|*[!0-9]*) unit_json=null ;; esac
case "$ui_json"   in ''|*[!0-9]*) ui_json=null ;; esac
[ "$UI_SCOPE" = "classes" ] && ui_json=null   # named classes only — never a UI baseline
# Method is a JSON string when supplied, else `null` (absent = no comparable baseline).
if [ -n "$METHOD" ]; then method_json="\"$METHOD\""; else method_json=null; fi
cat > "$MARKER" <<EOF
{ "verdict": "$VERDICT", "headSha": "$head_sha", "testedTree": "$tested_tree", "gatedAt": $now, "unitTests": $unit_json, "uiTests": $ui_json, "countMethod": $method_json, "uiScope": "$UI_SCOPE" }
EOF
echo "[gate-pass] wrote $MARKER (verdict '$VERDICT', tested-tree ${tested_tree:0:12}, unit=$unit_json, ui=$ui_json, method=$method_json, uiScope=$UI_SCOPE)."
