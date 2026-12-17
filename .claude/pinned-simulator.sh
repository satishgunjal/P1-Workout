# pinned-simulator.sh — FitLog's pinned simulator, the ONE place its udid is written down.
#
# Sourced (not executed) by every tool that picks a simulator:
#   .claude/hooks/schema-guard-clear.sh, scripts/regen-screenshots.sh, scripts/gate-ui-start.sh (verify-fitlog's
#   step 5a), scripts/gate-sim-prepare.sh (verify-fitlog's step 1), and the xcodebuild steps in
#   .claude/agents/verify-fitlog.md and .claude/agents/README.md ("Shared procedure facts").
#   From the repo root:   . .claude/pinned-simulator.sh
#   From FitLog/:         . ../.claude/pinned-simulator.sh
#   The gate's steps 2 and 5 run on a COPY of this simulator, "FitLog gate", that step 1 makes
#   (scripts/gate-sim-prepare.sh, 2026-12-17); this one stays bare, for /plant and /capture.
#
# WHY a udid, not a name: two simulators share the name "iPhone 17", so a name-based destination can
# pick either one. The udid selects exactly one device. Screenshot dimensions depend on the device, so
# the committed screenshots are captured on this one (1206 x 2622 px).
#
# If the simulator is ever recreated, change the udid HERE and nowhere else.

FITLOG_SIM_NAME="iPhone 17"
FITLOG_SIM_UDID="8A9058C7-1426-43B3-B42E-E337343E967F"
FITLOG_SIM_DEST="platform=iOS Simulator,id=$FITLOG_SIM_UDID"
