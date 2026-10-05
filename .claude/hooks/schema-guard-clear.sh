#!/usr/bin/env bash
# schema-guard-clear.sh — clears the FitLog schema-edit interlock for 24h.
#
# What it does (ANTI-FORGETTING interlock, NOT proof-of-work — see schema-guard.sh):
#   1. Runs EVERY migration-simulation test HEADLESSLY on a simulator. The tests are
#      DISCOVERED, not listed: every XCTest class in FitLog/FitLogTests whose name ends in
#      `MigrationTests` (e.g. BodyweightMigrationTests … AgentMemoryMigrationTests). A new
#      migration test named that way is included with no edit here. WHY: a hand-kept list
#      stopped at v8 while the v9–v12 tests existed, so four migrations were never checked.
#      Finding NONE is a FAILURE, never a pass with nothing tested. Real, but only proves
#      migrations that HAVE a test — author a per-change test for every NEW migration, named
#      `<Something>MigrationTests` (each field-add needs its own captured store fixture; the
#      exclude-a-model trick does not generalize).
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
# The pinned simulator, by udid, from its one source (.claude/pinned-simulator.sh — two simulators
# share the name "iPhone 17"). Override with SCHEMA_GUARD_DEST if that simulator is gone.
# shellcheck source=../pinned-simulator.sh
. "$HOOK_DIR/../pinned-simulator.sh"
DEST="${SCHEMA_GUARD_DEST:-$FITLOG_SIM_DEST}"

echo "== FitLog schema-guard clear =="
echo "Anti-forgetting interlock, not proof-of-work. Reads/tests only; no data changed."
echo

# --- 1. migration-sim tests (headless, simulator, read-only) — EVERY *MigrationTests class ---
# DISCOVERY RULE: every `class <Name>MigrationTests` declared in a .swift file under FitLog/FitLogTests
# (any `final`/access modifier; one class per line). grep exit 1 (none found) and >1 (path missing or
# unreadable) BOTH abort — an empty list must never read as "all migrations passed".
TEST_DIR="$REPO_ROOT/FitLog/FitLogTests"
rc=0
classes="$(/usr/bin/grep -rhoE --include='*.swift' \
  '(^|[^A-Za-z0-9_])class[[:space:]]+[A-Za-z0-9_]+MigrationTests([[:space:]]|:)' "$TEST_DIR" \
  | /usr/bin/sed -E 's/^.*class[[:space:]]+([A-Za-z0-9_]+MigrationTests).*$/\1/' | sort -u)" || rc=$?
if [ "$rc" -ne 0 ] || [ -z "$classes" ]; then
  echo >&2
  echo "ABORT: found NO migration-sim tests (no 'class …MigrationTests' in $TEST_DIR; exit $rc)." >&2
  echo "       Nothing tested, so nothing is cleared. Nothing written." >&2
  exit 1
fi
only_testing=()
for c in $classes; do only_testing+=("-only-testing:FitLogTests/$c"); done
echo "[1/3] Running ${#only_testing[@]} migration-sim test classes:"
for c in $classes; do echo "      - $c"; done
echo "      destination: $DEST"
# `-collect-test-diagnostics never`: after ANY test failure Xcode 27 otherwise collects simulator
# diagnostics (a sysdiagnose with a 600s timeout), so a failing run stalled ~10 minutes before it could
# abort (seen at the 2026-10-05 plant). It changes no result — a failing test still fails the run.
if ! ( cd "$REPO_ROOT/FitLog" && xcodebuild -scheme FitLog \
        -destination "$DEST" \
        -collect-test-diagnostics never \
        "${only_testing[@]}" test ); then
  echo >&2
  echo "ABORT: a migration-sim test FAILED. Nothing written. Fix the migration first." >&2
  exit 1
fi
echo "[1/3] migration-sim (all ${#only_testing[@]} classes) PASSED."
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
