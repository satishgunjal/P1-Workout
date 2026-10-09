#!/usr/bin/env bash
# guard-core.sh — FitLog's ONE implementation of the commit guard and the schema guard.
#
# WHY ONE CORE (2026-10-08): the guards first ran only as Claude Code PreToolUse hooks
# (.claude/settings.json), and those never fired live in the Claude desktop app, where every FitLog
# session runs. The ENFORCEMENT is now git's own pre-commit hook (.githooks/pre-commit), which runs on
# every `git commit` whatever app makes it. The Claude Code hooks stay as a second layer (they fire
# only in terminal / CLI sessions). Both layers call THIS file, so the rules and the messages live in
# one place and cannot drift apart. The rules are the ones the two scripts held before the move,
# unchanged; see docs/decisions.md 2026-07-30 (the schema guard) and 2026-08-02 (the docs-only
# exemption).
#
# Subcommands (each blocks with exit 2 and its message on stderr; allows with exit 0):
#   schema-edit <file_path>  The EDIT-time schema check (the Claude Code wrapper schema-guard.sh).
#   schema-commit            The COMMIT-time schema check: staged paths on stdin, one per line. Blocks
#                            if ANY is a schema file and the token is not fresh. GATE_OVERRIDE is
#                            deliberately NOT read here: no override gets past the schema guard.
#   commit                   The commit guard: staged paths on stdin, one per line; GATE_OVERRIDE from
#                            the environment ("1" = the loud escape hatch).
#
# HONEST SCOPE: an ANTI-FORGETTING interlock, not proof-of-work. The token is spoofable by hand; the
# marker is model-written by /gate; `git commit --no-verify` skips git hooks; rebase / merge /
# cherry-pick create commits without running the pre-commit hook. A skipped marker write fails SAFE
# (no marker → block).

set -u

HOOK_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$HOOK_DIR/../.." && pwd)"
MARKER="$HOOK_DIR/../.gate-passed"
TOKEN="$HOOK_DIR/../.migration-cleared"
MAX_AGE=86400   # 24h in seconds

# ── the schema guard ───────────────────────────────────────────────────────────────────────────

# The CORE schema set — exactly the paths schema-guard.sh has matched since 2026-07-30.
is_schema_path() {
  case "$1" in
    *FitLog/FitLog/Data/FitLogSchema.swift|*FitLog/FitLog/Models/*.swift) return 0 ;;
    *) return 1 ;;
  esac
}

# A fresh (<24h) clearance token, written by schema-guard-clear.sh.
token_fresh() {
  if [ -f "$TOKEN" ]; then
    cleared_at="$(sed -n 's/.*"clearedAt"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' "$TOKEN" | head -1)"
    if [ -n "${cleared_at:-}" ]; then
      now="$(date +%s)"
      age=$(( now - cleared_at ))
      if [ "$age" -ge 0 ] && [ "$age" -lt "$MAX_AGE" ]; then
        return 0
      fi
    fi
  fi
  return 1
}

schema_block() {
  cat >&2 <<EOF
Schema-touching file ($1). FitLog data-safety rule: export a JSON backup from the app first, and run the migration simulation before you build this change to a device. Run ./.claude/hooks/schema-guard-clear.sh, then retry. NOTE: building to a device in Xcode is not gated here — that step is on you. Author a per-change migration test; the sim only proves migrations that have one.
EOF
  exit 2
}

schema_edit() {
  is_schema_path "$1" || exit 0
  token_fresh && exit 0
  schema_block "$1"
}

schema_commit() {
  local paths p
  paths="$(cat)"
  while IFS= read -r p; do
    [ -z "$p" ] && continue
    if is_schema_path "$p"; then
      token_fresh || schema_block "$p"
    fi
  done <<EOF
$paths
EOF
  exit 0
}

# ── the commit guard ───────────────────────────────────────────────────────────────────────────

commit_block() {
  cat >&2 <<EOF
Commit blocked: this staged content was not cleared by a green /gate.
Reason: $1
Fix: run /gate until it is green (PASS or PASS with warnings), then commit the SAME staged content.
Escape (loud, deliberate): prefix the command with GATE_OVERRIDE=1 (e.g. GATE_OVERRIDE=1 git commit -m "…").
NOTE: rebase / merge / cherry-pick commit paths are NOT gated by this hook.
EOF
  exit 2
}

commit_guard() {
  local staged
  staged="$(cat)"

  # --- LOUD override escape hatch ---
  if [ "${GATE_OVERRIDE:-}" = "1" ]; then
    echo "gate check overridden by GATE_OVERRIDE" >&2
    exit 0
  fi

  cd "$REPO_ROOT" || exit 0   # can't reason about the tree → don't brick (unlikely)

  # --- docs-only auto-exemption (fail-closed) ---
  # Exempt ONLY when the staged list is non-empty AND every path is under docs/.
  # Empty list / unreadable diff / ANY off-allowlist path → fall through to the gate.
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

  # a. marker exists and parses
  [ -f "$MARKER" ] || commit_block "no /gate marker — no green gate recorded for this tree."
  marker="$(cat "$MARKER" 2>/dev/null)"
  get() { printf '%s' "$marker" | jq -r "$1" 2>/dev/null; }
  verdict="$(get '.verdict')"
  head_sha="$(get '.headSha')"
  tested_tree="$(get '.testedTree')"
  [ -n "$tested_tree" ] && [ "$tested_tree" != "null" ] || commit_block "gate marker is unreadable — re-run /gate."

  # b. verdict is not FAIL
  [ "$verdict" = "FAIL" ] && commit_block "the last /gate FAILED — re-run /gate green."

  # c. HEAD has not moved since the gate
  cur_head="$(git rev-parse HEAD 2>/dev/null || echo "")"
  [ "$head_sha" = "$cur_head" ] || commit_block "HEAD moved since the gate (was ${head_sha:0:12}, now ${cur_head:0:12}) — re-run /gate."

  # d. every staged path's blob matches the tested tree (a path deleted from the index has no
  #    staged blob, so a deletion always blocks here — unchanged since 2026-07-30)
  if [ -n "$staged" ]; then
    while IFS= read -r path; do
      [ -z "$path" ] && continue
      staged_blob="$(git rev-parse ":$path" 2>/dev/null || echo "")"
      tested_blob="$(git rev-parse "$tested_tree:$path" 2>/dev/null || echo "")"
      if [ -z "$staged_blob" ] || [ "$staged_blob" != "$tested_blob" ]; then
        commit_block "file '$path' changed since the gate (or was added after it) — re-run /gate, then commit."
      fi
    done <<EOF
$staged
EOF
  fi

  # All checks pass — the staged content is exactly what the gate tested.
  exit 0
}

case "${1:-}" in
  schema-edit)   schema_edit "${2:-}" ;;
  schema-commit) schema_commit ;;
  commit)        commit_guard ;;
  *) echo "guard-core.sh: unknown subcommand '${1:-}' (expected schema-edit, schema-commit or commit)" >&2; exit 2 ;;
esac
