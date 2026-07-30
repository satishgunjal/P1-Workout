#!/usr/bin/env bash
# gate-pass.sh — writes/clears the /gate result marker for the commit guard.
#
# Called by /gate (Step 3) with the merged verdict as $1:
#     gate-pass.sh "PASS"                → marker written (authorizes commits)
#     gate-pass.sh "PASS (with warnings)" → marker written (authorizes commits)
#     gate-pass.sh "FAIL"                → marker + ref DELETED (nothing authorized)
#
# On a green verdict it snapshots the FULL working tree to a git tree object via a
# temp index (includes untracked non-ignored files, respects .gitignore), pins it
# against gc with refs/gate/last-tested, and records it in .claude/.gate-passed.
# The commit guard (gate-commit-guard.sh) later compares each staged blob against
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
# "full" = whether this was a --full gate. Recorded only, NOT enforced.
FULL="${GATE_FULL:-false}"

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
cat > "$MARKER" <<EOF
{ "verdict": "$VERDICT", "headSha": "$head_sha", "testedTree": "$tested_tree", "gatedAt": $now, "full": $FULL }
EOF
echo "[gate-pass] wrote $MARKER (verdict '$VERDICT', tested-tree ${tested_tree:0:12}, full=$FULL)."
