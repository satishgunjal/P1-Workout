#!/usr/bin/env bash
# schema-guard-clear.sh — clears the FitLog schema-edit interlock for 24h.
#
# What it does (ANTI-FORGETTING interlock, NOT proof-of-work — see schema-guard.sh):
#   1. Runs the migration-simulation tests HEADLESSLY on a simulator — the v5 test
#      (BodyweightMigrationTests), the v6 test (VoiceNoteMigrationTests), the v7
#      test (SessionVoiceNoteMigrationTests), AND the v8 test (RoutineMigrationTests).
#      Real, but only proves migrations that HAVE a test — author a per-change test for
#      every NEW migration and add it to this run (each field-add needs its own captured
#      store fixture; the exclude-a-model trick does not generalize).
#   2. Requires the operator to TYPE confirmation that they exported a fresh JSON
#      backup from the app (Settings -> Export). Export is UI-only; this script
#      cannot do it and does not pretend to.
#   3. On both green, writes .claude/.migration-cleared (a 24h time-window token).
#
# It does NOT modify the schema, the live store, or any app data: a read-only
# test run + operator confirmation + writing one local token file. The token is
# gitignored and must NEVER be committed (a stale shared token would false-green).

set -euo pipefail

HOOK_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$HOOK_DIR/../.." && pwd)"
TOKEN="$HOOK_DIR/../.migration-cleared"
# Override the simulator with SCHEMA_GUARD_DEST if the default name is gone.
DEST="${SCHEMA_GUARD_DEST:-platform=iOS Simulator,name=iPhone 17}"

echo "== FitLog schema-guard clear =="
echo "Anti-forgetting interlock, not proof-of-work. Reads/tests only; no data changed."
echo

# --- 1. migration-sim tests (headless, simulator, read-only) — v5, v6 AND v7 ---
echo "[1/3] Running migration-sim tests (v5 Bodyweight + v6 VoiceNote + v7 SessionVoiceNote + v8 Routine)"
echo "      destination: $DEST"
if ! ( cd "$REPO_ROOT/FitLog" && xcodebuild -scheme FitLog \
        -destination "$DEST" \
        -only-testing:FitLogTests/BodyweightMigrationTests \
        -only-testing:FitLogTests/VoiceNoteMigrationTests \
        -only-testing:FitLogTests/SessionVoiceNoteMigrationTests \
        -only-testing:FitLogTests/RoutineMigrationTests test ); then
  echo >&2
  echo "ABORT: a migration-sim test FAILED. Nothing written. Fix the migration first." >&2
  exit 1
fi
echo "[1/3] migration-sim (v5 + v6 + v7 + v8) PASSED."
echo

# --- 2. operator confirms a real backup was exported from the app ---
echo "[2/3] Export a fresh JSON backup from the app now:"
echo "      FitLog -> Settings -> Export workouts -> save the file."
echo "      (BackupService.export() is UI-only; this script cannot do it for you.)"
printf 'Type EXPORTED to confirm you did this (anything else aborts): '
read -r reply
if [ "$reply" != "EXPORTED" ]; then
  echo "ABORT: backup not confirmed. Nothing written." >&2
  exit 1
fi
echo "[2/3] backup confirmed by operator."
echo

# --- 3. write the 24h clearance token (NO schema hash — time-window only) ---
now="$(date +%s)"
cat > "$TOKEN" <<EOF
{ "clearedAt": $now, "simTest": "pass", "backupConfirmed": true }
EOF
echo "[3/3] Wrote clearance token: $TOKEN (valid 24h)."
echo "You may now edit the schema. Remember: the DEVICE build in Xcode is still on you."
