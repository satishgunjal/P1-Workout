#!/usr/bin/env bash
# schema-guard-clear.sh — clears the FitLog schema-edit interlock for 24h.
#
# What it does (ANTI-FORGETTING interlock, NOT proof-of-work — see schema-guard.sh):
#   1. Runs EVERY migration-simulation test HEADLESSLY on a simulator. The tests are
#      DISCOVERED, not listed: every XCTest class in FitLog/FitLogTests whose name ends in
#      `MigrationTests` (e.g. BodyweightMigrationTests … AgentMemoryMigrationTests). A new
#      migration test named that way is included with no edit here. WHY: a hand-kept list
#      stopped at v8 while the v9–v12 tests existed, so four migrations were never checked.
#      Finding NONE is a FAILURE, never a pass with nothing tested. They run through
#      scripts/run-named-tests.sh --no-skips, and only its exit 0 clears: a class that executed
#      zero tests, or ANY skipped migration test, is a failure too, whatever xcodebuild's own exit
#      code says — "passed" means every test ran and passed. Real, but only proves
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
named=()
for c in $classes; do named+=("FitLogTests/$c"); done
echo "[1/3] Running ${#named[@]} migration-sim test classes:"
for c in $classes; do echo "      - $c"; done
echo "      destination: $DEST"
# Through scripts/run-named-tests.sh ((eo), 2026-10-18), never a bare xcodebuild: xcodebuild exits 0
# and prints "** TEST SUCCEEDED **" for a run that executed ZERO tests, so its exit code alone could
# clear the guard with no migration tested. The script reads the result bundle and returns 0 ONLY when
# every named class ran at least one test and every test passed. `--no-skips` makes a SKIPPED test an
# INVALID run too (code review, 2026-10-19): a skipped migration test proved nothing, so it must never
# clear the guard. The guard clears on 0 and on nothing else: 1 = a test failed, 2 = an INVALID run (zero
# tests, a skipped test, a class that matched nothing, a build error), any other value = the script itself
# failed. (It also runs `-collect-test-diagnostics never` — after a failure Xcode 27 otherwise spends ~10
# minutes on a sysdiagnose — and `-parallel-testing-enabled NO`.) `--dest` is passed only when
# SCHEMA_GUARD_DEST overrides the pinned simulator, so the script says so loudly.
dest_args=()
[ "$DEST" != "$FITLOG_SIM_DEST" ] && dest_args=(--dest "$DEST")
run_rc=0
"$REPO_ROOT/scripts/run-named-tests.sh" --no-skips ${dest_args[@]+"${dest_args[@]}"} \
  --label schema-guard-migration -- "${named[@]}" || run_rc=$?
case "$run_rc" in
  0) ;;
  1) echo >&2
     echo "ABORT: a migration-sim test FAILED. Nothing written. Fix the migration first." >&2
     exit 1 ;;
  2) echo >&2
     echo "ABORT: the migration-sim run was INVALID (exit 2) — it did not prove every migration test ran" >&2
     echo "       and passed (zero tests, a SKIPPED test, a class that matched nothing, or a build error)." >&2
     echo "       Nothing tested is nothing cleared. Nothing written." >&2
     exit 1 ;;
  *) echo >&2
     echo "ABORT: scripts/run-named-tests.sh failed as a tool (exit $run_rc). Nothing written." >&2
     exit 1 ;;
esac
echo "[1/3] migration-sim (all ${#named[@]} classes) PASSED."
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
