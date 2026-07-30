#!/usr/bin/env bash
# schema-guard.sh — FitLog PreToolUse EDIT-TIME interlock for schema files.
#
# HONEST SCOPE (self-documenting — read before trusting this):
#   * This is an EDIT-TIME interlock, NOT a device-build gate. Building to a
#     physical device happens in Xcode, which this hook cannot see. It only
#     enforces the habit "don't edit the schema without clearing the ritual first."
#   * It does NOT prove a real-data backup happened. BackupService.export() is
#     UI-only; the live store isn't scriptable from here. The clear-script REQUIRES
#     the operator to confirm they exported a backup from the app, and RUNS the
#     migration-sim test (real, but only proves migrations that HAVE a test).
#   * It is an ANTI-FORGETTING interlock, not proof-of-work. Residual bypass gaps:
#     edits made via Bash (sed/echo/redirection) skip the Edit-tool matcher; the
#     Xcode device build is invisible here; the token is spoofable by hand.
#
# Contract: wired as PreToolUse, matcher "Edit|Write|MultiEdit". Reads the
# tool-call JSON on stdin. Allows (exit 0) everything EXCEPT edits to the CORE
# schema set:
#     FitLog/FitLog/Data/FitLogSchema.swift
#     FitLog/FitLog/Models/*.swift
# For those, allows iff a fresh (<24h) clearance token exists; else BLOCKS via
# exit code 2 with guidance on stderr (Claude Code feeds PreToolUse stderr back
# to the model). Fails OPEN (allows) if it cannot parse the input path — a
# convenience interlock must never brick editing.

set -u

TOKEN="$(dirname "$0")/../.migration-cleared"
MAX_AGE=86400   # 24h in seconds

# --- extract the target file path from the tool-call JSON on stdin ---
input="$(cat)"
file_path=""
if command -v jq >/dev/null 2>&1; then
  file_path="$(printf '%s' "$input" | jq -r '.tool_input.file_path // empty' 2>/dev/null)"
fi
# Fail OPEN if we could not read a path.
[ -z "$file_path" ] && exit 0

# --- is this one of the CORE schema files? otherwise allow immediately ---
case "$file_path" in
  *FitLog/FitLog/Data/FitLogSchema.swift|*FitLog/FitLog/Models/*.swift) ;;
  *) exit 0 ;;
esac

# --- schema file: require a fresh clearance token ---
if [ -f "$TOKEN" ]; then
  cleared_at="$(sed -n 's/.*"clearedAt"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' "$TOKEN" | head -1)"
  if [ -n "${cleared_at:-}" ]; then
    now="$(date +%s)"
    age=$(( now - cleared_at ))
    if [ "$age" -ge 0 ] && [ "$age" -lt "$MAX_AGE" ]; then
      exit 0   # fresh clearance — allow the edit
    fi
  fi
fi

# --- no fresh token: BLOCK ---
cat >&2 <<EOF
Schema-touching file ($file_path). FitLog data-safety rule: export a JSON backup from the app first, and run the migration simulation before you build this change to a device. Run ./.claude/hooks/schema-guard-clear.sh, then retry. NOTE: building to a device in Xcode is not gated here — that step is on you. Author a per-change migration test; the sim only proves migrations that have one.
EOF
exit 2
