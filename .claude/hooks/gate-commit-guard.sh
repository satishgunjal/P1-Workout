#!/usr/bin/env bash
# gate-commit-guard.sh — FitLog PreToolUse guard: refuse a git commit unless the
# staged content was cleared by a green /gate.
#
# HONEST SCOPE (self-documenting — read before trusting this):
#   * TIGHT key = per-committed-blob. For every staged path, its blob must equal
#     the blob captured by /gate (gate-pass.sh) in refs/gate/last-tested. So an
#     edit to a file you then commit forces a re-gate. Whole-tree keying is NOT
#     used — a commit may carry only part of the tested tree (two concerns split
#     into separate commits), which would false-block a whole-tree key. (Until
#     2026-10-05 a second reason was .claude/settings.local.json, then tracked and
#     dirty every session; it is now untracked and listed in .gitignore.)
#   * ANTI-FORGETTING interlock with a LOUD override (GATE_OVERRIDE=1), not a hard
#     boundary. The marker is model-written by /gate; a skipped write fails SAFE
#     (no marker → block).
#   * DOCS-ONLY auto-exemption (fail-closed). A commit whose staged paths are ALL
#     under docs/ skips the guard (loud stderr line), so pure-docs commits stop
#     needing a manual GATE_OVERRIDE. Allowlist is docs/ ONLY (anchored on the
#     slash) — .claude/**, CLAUDE.md, README, other root *.md, and ALL code are
#     OFF-allowlist. Fails CLOSED: exempt only when the staged list is NON-EMPTY
#     and EVERY path is on-allowlist; an empty list, an unreadable diff, or a
#     single off-allowlist path falls through to the full gate (one code file in
#     the commit gates the whole commit).
#   * Residual gaps (documented, not chased): rebase / merge / cherry-pick create
#     commits WITHOUT a `git commit` token and are NOT gated; a command we cannot
#     parse fails OPEN (blocking all Bash on parse failure would brick the session).
#
# Contract: wired as PreToolUse, matcher "Bash". Reads the tool-call JSON on stdin.
# Blocks via exit 2 + stderr (Claude Code feeds PreToolUse stderr back to the model).

set -u

HOOK_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$HOOK_DIR/../.." && pwd)"
MARKER="$HOOK_DIR/../.gate-passed"

# --- extract the command string from stdin ---
input="$(cat)"
cmd=""
if command -v jq >/dev/null 2>&1; then
  cmd="$(printf '%s' "$input" | jq -r '.tool_input.command // empty' 2>/dev/null)"
fi
# Narrow, STATED fail-open: if we can't read the command we can't tell it's a
# commit — blocking all Bash on parse failure would brick the session.
[ -z "$cmd" ] && exit 0

# --- is this a git commit? matcher on the command string ---
# Catches: `git commit`, `git -C <path> commit`, `git -c k=v commit`, -q/-m/--amend
# variants, and `git add … && git commit …` chains. Does NOT catch rebase/merge/
# cherry-pick (documented residual gap).
if ! printf '%s' "$cmd" | grep -Eq '(^|[;&|[:space:]])git([[:space:]]+-[Cc][[:space:]]+[^[:space:]]+)*[[:space:]]+commit([[:space:]]|$)'; then
  exit 0   # not a commit → correct scoping, allow
fi

# --- LOUD override escape hatch ---
if printf '%s' "$cmd" | grep -Eq '(^|[[:space:]])GATE_OVERRIDE=1([[:space:]]|$)'; then
  echo "gate check overridden by GATE_OVERRIDE" >&2
  exit 0
fi

cd "$REPO_ROOT" || exit 0   # can't reason about the tree → don't brick (unlikely)

# --- docs-only auto-exemption (fail-closed) ---
# Exempt ONLY when the staged list is non-empty AND every path is under docs/.
# Empty list / unreadable diff / ANY off-allowlist path → fall through to the gate.
staged="$(git diff --cached --name-only 2>/dev/null)"
if [ -n "$staged" ]; then
  all_docs=1
  while IFS= read -r p; do
    [ -z "$p" ] && continue
    case "$p" in
      docs/*) : ;;            # on-allowlist (anchored on the slash)
      *) all_docs=0; break ;; # any off-allowlist path → not exempt
    esac
  done <<EOF
$staged
EOF
  if [ "$all_docs" -eq 1 ]; then
    echo "gate: docs-only commit — guard skipped, paths: $(printf '%s' "$staged" | tr '\n' ' ')" >&2
    exit 0
  fi
fi
# empty / unreadable / any off-allowlist path → fall through to the full gate below

block() {
  cat >&2 <<EOF
Commit blocked: this staged content was not cleared by a green /gate.
Reason: $1
Fix: run /gate until it is green (PASS or PASS with warnings), then commit the SAME staged content.
Escape (loud, deliberate): prefix the command with GATE_OVERRIDE=1 (e.g. GATE_OVERRIDE=1 git commit -m "…").
NOTE: rebase / merge / cherry-pick commit paths are NOT gated by this hook.
EOF
  exit 2
}

# a. marker exists and parses
[ -f "$MARKER" ] || block "no /gate marker — no green gate recorded for this tree."
marker="$(cat "$MARKER" 2>/dev/null)"
get() { printf '%s' "$marker" | jq -r "$1" 2>/dev/null; }
verdict="$(get '.verdict')"
head_sha="$(get '.headSha')"
tested_tree="$(get '.testedTree')"
[ -n "$tested_tree" ] && [ "$tested_tree" != "null" ] || block "gate marker is unreadable — re-run /gate."

# b. verdict is not FAIL
[ "$verdict" = "FAIL" ] && block "the last /gate FAILED — re-run /gate green."

# c. HEAD has not moved since the gate
cur_head="$(git rev-parse HEAD 2>/dev/null || echo "")"
[ "$head_sha" = "$cur_head" ] || block "HEAD moved since the gate (was ${head_sha:0:12}, now ${cur_head:0:12}) — re-run /gate."

# d. every staged path's blob matches the tested tree
staged="$(git diff --cached --name-only 2>/dev/null)"
if [ -n "$staged" ]; then
  while IFS= read -r path; do
    [ -z "$path" ] && continue
    staged_blob="$(git rev-parse ":$path" 2>/dev/null || echo "")"
    tested_blob="$(git rev-parse "$tested_tree:$path" 2>/dev/null || echo "")"
    if [ -z "$staged_blob" ] || [ "$staged_blob" != "$tested_blob" ]; then
      block "file '$path' changed since the gate (or was added after it) — re-run /gate, then commit."
    fi
  done <<EOF
$staged
EOF
fi

# All checks pass — the staged content is exactly what the gate tested.
exit 0
