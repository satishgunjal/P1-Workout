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
# LAYER (2026-10-08): this Claude Code hook is the SECOND layer. It fires only in
# terminal (CLI) sessions — it never fired in the Claude desktop app. The ENFORCEMENT
# is git's pre-commit hook (.githooks/pre-commit), which runs the same rules on every
# `git commit`. Both call .claude/hooks/guard-core.sh, which holds the rules and the
# messages; this wrapper only decides WHETHER a Bash command is a commit, and whether
# it carries the GATE_OVERRIDE=1 prefix.
#
# Contract: wired as PreToolUse, matcher "Bash". Reads the tool-call JSON on stdin.
# Blocks via exit 2 + stderr (Claude Code feeds PreToolUse stderr back to the model).

set -u

HOOK_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$HOOK_DIR/../.." && pwd)"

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

# --- the override is read from the COMMAND STRING here (unchanged): an exported GATE_OVERRIDE in
# Claude Code's own environment does not count — only a `GATE_OVERRIDE=1` prefix on this command. ---
override=""
if printf '%s' "$cmd" | grep -Eq '(^|[[:space:]])GATE_OVERRIDE=1([[:space:]]|$)'; then
  override=1
fi

# --- the decision: the shared core (the same rules the git pre-commit hook applies) ---
CORE="$HOOK_DIR/guard-core.sh"
if [ -n "$override" ]; then
  printf '' | GATE_OVERRIDE=1 "$CORE" commit
  exit $?
fi
cd "$REPO_ROOT" || exit 0   # can't reason about the tree → don't brick (unlikely)
git diff --cached --name-only 2>/dev/null | GATE_OVERRIDE= "$CORE" commit
exit $?
