#!/bin/bash
# gate-sim-prepare.sh — verify-fitlog's step 1, its last act: make the GATE'S OWN simulator, a copy of the pinned one
# with the app and the UI test runner installed. Steps 2 and 5 run on it; the pinned simulator is not changed.
#
# WHY (2026-12-17, docs/decisions.md). Since Xcode 27.3, `xcodebuild` installs the test app on a fresh test copy
# while the copy's home screen is still starting. A copy that never had the app then often refuses to start it
# ("Busy … Application failed preflight checks") and the suite never runs. A copy made from a simulator that HAS
# the app — any build of it — does not. Starting again does not help (12 refusals in a row), booting alone neither.
# WHY NOT ON THE PINNED SIMULATOR: /plant and /capture run on it directly, and there an installed older test app
# makes the start fail. It stays bare.
#
# USAGE:  ../scripts/gate-sim-prepare.sh <products folder>     (…/Build/Products/Debug-iphonesimulator)
# READS:  .claude/pinned-simulator.sh (the simulator to copy); the two built apps in the products folder.
# WRITES: "$TMPDIR/fitlog-gate-sim.udid" — the copy's udid; removed first, written last, only when all went well.
#         Steps 2 and 5a use the pinned simulator, as before, when it is not there. The simulator "FitLog gate" of the
#         gate before is deleted (by its name) and made new.
# PRINTS one line: "gate simulator ready: …", or "⚠️ gate simulator NOT made: …" (the gate goes on, on the pinned
#         one; a refused start then makes step 2 or 5 ❌ as before). EXIT: 0 always; the printed line is the result.

cd "$(dirname "$0")/../FitLog" || exit 0
. ../.claude/pinned-simulator.sh   # sets FITLOG_SIM_UDID — the pinned simulator, by udid (one source)
P="$1"
NAME="FitLog gate"
OUT="$TMPDIR/fitlog-gate-sim.udid"
rm -f "$OUT"
not() { echo "⚠️ gate simulator NOT made: $1 — steps 2 and 5 use the pinned one; a start may be refused (Busy)"; exit 0; }

# every simctl call has a limit: a simulator that hangs must never hold the gate
limited() {   # limited <seconds> <command…>   (its output goes to this function's output)
  local n=$(( $1 * 2 )) p; shift
  "$@" 2>/dev/null & p=$!
  while [ "$n" -gt 0 ]; do kill -0 "$p" 2>/dev/null || { wait "$p"; return $?; }; sleep 0.5; n=$((n - 1)); done
  kill -TERM "$p" 2>/dev/null; return 124
}

[ -n "$FITLOG_SIM_UDID" ] || not "the pinned simulator's udid is not known"
[ -d "$P/FitLog.app" ] && [ -d "$P/FitLogUITests-Runner.app" ] || not "the built apps are not in '$P'"
for old in $(limited 60 xcrun simctl list devices | /usr/bin/sed -nE "s/^ *$NAME \(([0-9A-F-]{36})\).*/\1/p"); do
  limited 60 xcrun simctl shutdown "$old" > /dev/null; limited 60 xcrun simctl delete "$old" > /dev/null
done
limited 60 xcrun simctl shutdown "$FITLOG_SIM_UDID" > /dev/null   # only a shut-down simulator can be copied
copy="$(limited 120 xcrun simctl clone "$FITLOG_SIM_UDID" "$NAME" | /usr/bin/grep -oE '^[0-9A-F-]{36}$')"
[ -n "$copy" ] || not "the pinned simulator could not be copied"
limited 180 xcrun simctl bootstatus "$copy" -b > /dev/null || not "the copy did not boot"
for app in FitLog FitLogUITests-Runner; do
  limited 60 xcrun simctl install "$copy" "$P/$app.app" > /dev/null || not "$app.app was not installed"
done
limited 60 xcrun simctl shutdown "$copy" > /dev/null || not "the copy did not shut down"
echo "$copy" > "$OUT"
echo "gate simulator ready: $copy, a copy of the pinned one with the app and the UI test runner installed"
