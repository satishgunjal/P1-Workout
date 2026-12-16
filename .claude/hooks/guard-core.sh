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

# path_in <where> <path> — does <where> hold an entry named exactly <path>? <where> is "index" (the
# index git is about to commit) or a tree-ish (HEAD, the tested tree). Returns 0 = holds it,
# 1 = does not, 2 = git could not answer (a failed git call, an unreadable tree, no temp file).
# Git's output is NUL-separated (-z, so no name is quoted) and each name is compared with <path> as
# a plain string; GIT_LITERAL_PATHSPECS keeps git from reading <path> as a pattern. Used by check d.
path_in() {
  local where="$1" want="$2" out rec rc found=1
  out="$(mktemp "${TMPDIR:-/tmp}/fitlog-guard.XXXXXX" 2>/dev/null)" || return 2
  if [ "$where" = "index" ]; then
    GIT_LITERAL_PATHSPECS=1 git ls-files -z --stage -- "$want" >"$out" 2>/dev/null
  else
    GIT_LITERAL_PATHSPECS=1 git ls-tree -z --full-tree "$where" -- "$want" >"$out" 2>/dev/null
  fi
  rc=$?
  if [ "$rc" -ne 0 ]; then rm -f "$out"; return 2; fi
  # Each record is "<fields><TAB><name>"; the name is everything after the first TAB.
  while IFS= read -r -d '' rec; do
    [ "${rec#*	}" = "$want" ] && found=0
  done <"$out"
  rm -f "$out"
  return "$found"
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

  # b2. a gate that ran named UI test classes only clears a commit only on a branch run/… (2026-12-15).
  #     `/gate --ui-classes <file>` (the automatic builder) runs named UI test classes in step 5 instead
  #     of the whole suite, and gate-pass.sh records "uiScope": "classes". Such a marker clears a commit
  #     only when the present branch is run/…; on main, any other branch, a detached HEAD or a HEAD git
  #     cannot name, it blocks. A marker with no uiScope (or null) was written by the older gate-pass.sh
  #     and reads as "full", as before; any other value that is not "full" blocks off run/….
  #     The branch is read as a FULL ref name (refs/heads/…): git's short name turns into heads/run/… when
  #     a tag of the same name exists, and a full name never changes that way.
  ui_scope="$(get 'if .uiScope == null then "full" else (.uiScope | tostring) end')"
  if [ "$ui_scope" != "full" ]; then
    cur_ref="$(git symbolic-ref --quiet HEAD 2>/dev/null || echo "")"
    case "$cur_ref" in
      refs/heads/run/?*) : ;;
      *) commit_block "the last /gate ran named UI test classes only (uiScope '${ui_scope}'), which clears a commit only on a branch run/…; here HEAD is '${cur_ref:-detached}'. Run /gate in full (no argument), then commit." ;;
    esac
  fi

  # c. HEAD has not moved since the gate
  cur_head="$(git rev-parse HEAD 2>/dev/null || echo "")"
  [ "$head_sha" = "$cur_head" ] || commit_block "HEAD moved since the gate (was ${head_sha:0:12}, now ${cur_head:0:12}) — re-run /gate."

  # d. every staged path matches the tested tree.
  #    A path that IS in the index: its staged blob must equal the tested tree's blob (unchanged
  #    since 2026-07-30).
  #    A path that is NOT in the index (a staged removal, 2026-12-15): it passes only when HEAD
  #    holds the path (so it is a real removal) AND the tested tree does not (so the gate tested
  #    the tree without it). The tested tree still holding it → blocked: removed after the gate.
  #    HEAD not holding it → blocked: the staged list gives a name with special characters in
  #    quotes, and such a name must never count as removed. If git cannot answer, or the tested
  #    tree cannot be read → blocked. Names are compared literally, never as a pattern.
  #    WHY: until 2026-12-15 a removal had no staged blob and so ALWAYS blocked, even when the gate
  #    had tested the tree without the file; a gated slice that removed a file needed an extra
  #    GATE_OVERRIDE commit for the removal alone (roadmap (mx), docs/decisions.md 2026-12-15).
  if [ -n "$staged" ]; then
    while IFS= read -r path; do
      [ -z "$path" ] && continue
      path_in "index" "$path"; in_index=$?
      [ "$in_index" -le 1 ] || commit_block "git could not say whether '$path' is in the index — re-run /gate, then commit."
      if [ "$in_index" -eq 0 ]; then
        staged_blob="$(git rev-parse ":$path" 2>/dev/null || echo "")"
        tested_blob="$(git rev-parse "$tested_tree:$path" 2>/dev/null || echo "")"
        if [ -z "$staged_blob" ] || [ "$staged_blob" != "$tested_blob" ]; then
          commit_block "file '$path' changed since the gate (or was added after it) — re-run /gate, then commit."
        fi
        continue
      fi
      path_in "HEAD" "$path"; in_head=$?
      [ "$in_head" -le 1 ] || commit_block "git could not say whether '$path' is in HEAD — re-run /gate, then commit."
      [ "$in_head" -eq 0 ] || commit_block "'$path' is staged but is neither in the index nor in HEAD, so it is not a removal the guard can clear (a name with special characters is listed in quotes)."
      path_in "$tested_tree" "$path"; in_tested=$?
      [ "$in_tested" -le 1 ] || commit_block "the tested tree cannot be read, so the removal of '$path' cannot be checked — re-run /gate, then commit."
      [ "$in_tested" -eq 1 ] || commit_block "file '$path' was removed after the gate (the tested tree still holds it) — re-run /gate, then commit."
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
