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
# LAYER (2026-10-08): this Claude Code hook is the SECOND layer. It fires only in
# terminal (CLI) sessions — it never fired in the Claude desktop app. The ENFORCEMENT
# is git's pre-commit hook (.githooks/pre-commit), which blocks a COMMIT that stages
# a schema file without a fresh token. Both call .claude/hooks/guard-core.sh, which
# holds the rule and the message.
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

# --- extract the target file path from the tool-call JSON on stdin ---
input="$(cat)"
file_path=""
if command -v jq >/dev/null 2>&1; then
  file_path="$(printf '%s' "$input" | jq -r '.tool_input.file_path // empty' 2>/dev/null)"
fi
# Fail OPEN if we could not read a path.
[ -z "$file_path" ] && exit 0

# --- the decision: the shared core (the same rules the git pre-commit hook applies at commit) ---
exec "$(dirname "$0")/guard-core.sh" schema-edit "$file_path"
