#!/usr/bin/env bash
# regen-screenshots.sh — regenerate the committed screenshots/ assets from the
# UI-test attachments, in the repo's screenshots/<feature>/<feature>-NN-description-STATE.png
# convention.
#
# WHAT THIS IS: a MANUAL developer utility (run it by hand after a UI change that
# alters a captured screen). It is NOT a Claude Code hook and nothing invokes it
# automatically. It kills the manual export/rename chore that caused screenshot rot.
#
# PIPELINE: run the screenshot UI suites -> export their attachments -> map each
# committed file to its shot() name -> copy the fresh capture onto it -> report.
# It only ever OVERWRITES files that already exist under screenshots/ (it never
# creates new ones), so the committed set is the source of truth for what to keep.
#
# --- The per-suite map (NOT one uniform transform — this is the core structure) ---
#   * Analytics / History / Progress / Settings / VoiceNotes: IDENTITY — a committed
#     file <name>.png is produced by the shot named "<name>". (Settings needs the two
#     shots `settings-01-overview-dark` / `settings-02-overview-light`, added to
#     SettingsScreenshotTests for exactly this; it also emits `settings-03-data-card-dark`
#     for the Phase 3 Data card (Restore row + audio toggle + pre-restore line; Security card
#     shares the frame), seeded with `-uitestSeedPreRestore` so the pre-restore line shows a
#     timestamp. VoiceNotes emits `voice-notes-01-playback-control-dark`, seeded with
#     `-uitestSeedVoiceNote`.)
#   * Logger: EXPLICIT map — testRecaptureLogger emits UN-numbered names; the
#     committed NN order is a frozen human curation (see loggerShot below).
#
# --- Filename-suffix convention (documented so it isn't re-discovered) ---
#   An UNSUFFIXED committed filename means -dark by the CLAUDE.md screenshots rule
#   (the app is dark-mode-first). Explicit `-dark`/`-light` suffixes appear ONLY
#   where a suite ships BOTH modes (Analytics, Settings). Suffixes are NOT being
#   normalized here — unsuffixed = dark is rule-legal.
#
# --- HOME + ROUTINES are now COVERED (Phase 2b close) ---
#   HomeScreenshotTests captures the Today screen (active/empty/stale/with-data) via the
#   existing seeds + -uitestDark. RoutinesScreenshotTests captures the Routines list/detail
#   (+ the start-from-routine menu) via -uitestSeedRoutines. Both are simulator-only.
#   NOTE: the readiness card's CONNECTED triad still needs real HealthKit a simulator can't
#   produce — that specific state remains a device-signoff item; the committed home shots
#   show the honest non-connected Today, which this script DOES regenerate.
#   NoteAnalysisScreenshotTests captures the agent-layer note-analysis card states
#   (run button / consent prompt / running / completed / degraded / failed) via scripted-provider
#   `-uitestAgent…` args (no live network) — identity map, so `agent-layer-NN-…-dark.png` files
#   are regenerated like the other identity features.
#   CoachScreenshotTests captures the Phase 5.2 Coach surface (empty state / running / completed)
#   via `-uitestCoach…` args — identity map, `coach-NN-…-dark.png`. This build has no provider at
#   all, so there is nothing to reach a network with.
#
# Tooling/asset only: no app behavior, no schema. Simulator destination overridable
# via REGEN_DEST.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SHOTS_DIR="$REPO_ROOT/screenshots"
DEST="${REGEN_DEST:-platform=iOS Simulator,name=iPhone 17}"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/fitlog-regen.XXXXXX")"
XCRESULT="$WORK/ui.xcresult"
EXPORT="$WORK/attachments"
MAP="$WORK/map.tsv"
trap 'rm -rf "$WORK"' EXIT

# Logger committed-file -> shot-name (reverse of the frozen NN curation).
loggerShot() {
  case "$1" in
    logger-01-bench-1set)        echo "logger-bench-1set" ;;
    logger-02-deadlift-empty)    echo "logger-deadlift-empty" ;;
    logger-03-dip-empty)         echo "logger-dip-empty" ;;
    logger-04-ohp-empty)         echo "logger-ohp-empty" ;;
    logger-05-pullup-empty)      echo "logger-pullup-empty" ;;
    logger-06-squat-empty)       echo "logger-squat-empty" ;;
    logger-07-edit-sheet-rir)    echo "logger-edit-sheet-rir" ;;
    logger-07b-edit-sheet-rir-nil) echo "logger-edit-sheet-rir-nil" ;;
    *) echo "" ;;
  esac
}

# committed basename (no .png) -> the shot() name that produces it.
shotNameFor() {
  local feature="$1" base="$2"
  if [ "$feature" = "logger" ]; then loggerShot "$base"; else echo "$base"; fi   # identity for the rest
}

echo "== FitLog screenshot regen =="
echo "destination: $DEST"
echo

# --- 1. run ONLY the screenshot suites into a temp .xcresult ---
# Explicitly INCLUDE Logger/testRecaptureLogger (the /gate excludes it) and
# EXCLUDE Logger/testAllExerciseStates (emits uncommitted shots).
echo "[1/4] running screenshot UI suites (boots a simulator; slow)…"
( cd "$REPO_ROOT/FitLog" && xcodebuild -scheme FitLog -destination "$DEST" \
    -only-testing:FitLogUITests/AnalyticsScreenshotTests \
    -only-testing:FitLogUITests/HistoryScreenshotTests \
    -only-testing:FitLogUITests/ProgressScreenshotTests \
    -only-testing:FitLogUITests/LoggerScreenshotTests/testRecaptureLogger \
    -only-testing:FitLogUITests/SettingsScreenshotTests \
    -only-testing:FitLogUITests/HomeScreenshotTests \
    -only-testing:FitLogUITests/RoutinesScreenshotTests \
    -only-testing:FitLogUITests/CustomExercisesScreenshotTests \
    -only-testing:FitLogUITests/VoiceNotesScreenshotTests \
    -only-testing:FitLogUITests/NoteAnalysisScreenshotTests \
    -only-testing:FitLogUITests/AgentKeyScreenshotTests \
    -only-testing:FitLogUITests/CoachScreenshotTests \
    test -resultBundlePath "$XCRESULT" ) >"$WORK/xcodebuild.log" 2>&1 \
  || { echo "ABORT: xcodebuild test failed — see $WORK/xcodebuild.log" >&2; tail -30 "$WORK/xcodebuild.log" >&2; exit 1; }
echo "[1/4] tests done."

# --- 2. export attachments + manifest ---
echo "[2/4] exporting attachments…"
xcrun xcresulttool export attachments --path "$XCRESULT" --output-path "$EXPORT" >/dev/null
[ -f "$EXPORT/manifest.json" ] || { echo "ABORT: no manifest.json in export." >&2; exit 1; }

# --- 3. build shot-name -> exported-file map (last-wins on re-run) ---
# manifest.json is `{ "attachments": [...] }` (older Xcode may wrap it in an array).
# suggestedHumanReadableName is the shot() name SUFFIXED with `_<index>_<UUID>.png`
# (e.g. "history-01-overview_0_<uuid>.png") — strip that suffix to recover the name.
jq -r '(if type=="array" then .[] else . end)
       | .attachments[]?
       | select(.suggestedHumanReadableName != null)
       | [.suggestedHumanReadableName, .exportedFileName] | @tsv' \
  "$EXPORT/manifest.json" \
| awk -F '\t' '{ n=$1; sub(/_[0-9]+_[-0-9A-Fa-f]{36}\.png$/, "", n); print n "\t" $2 }' \
  > "$MAP"
mapped_file_for() { awk -F '\t' -v n="$1" '$1==n{f=$2} END{print f}' "$MAP"; }

# --- 4. place each COMMITTED file from its shot; report both ways ---
echo "[3/4] mapping + placing…"
updated=0; unchanged=0; missing=0
for dir in "$SHOTS_DIR"/*/; do
  feature="$(basename "$dir")"
  for f in "$dir"*.png; do
    [ -e "$f" ] || continue
    base="$(basename "$f" .png)"
    shot="$(shotNameFor "$feature" "$base")"
    if [ -z "$shot" ]; then
      echo "  ⚠ $feature/$base.png — no shot mapping (committed file the script can't resolve)"; missing=$((missing+1)); continue
    fi
    exp="$(mapped_file_for "$shot")"
    if [ -z "$exp" ] || [ ! -f "$EXPORT/$exp" ]; then
      echo "  ⚠ $feature/$base.png — MISSING: no attachment named '$shot' this run"; missing=$((missing+1)); continue
    fi
    if cmp -s "$EXPORT/$exp" "$f"; then unchanged=$((unchanged+1))
    else cp "$EXPORT/$exp" "$f"; echo "  ✓ updated $feature/$base.png"; updated=$((updated+1)); fi
  done
done

# Exported shots that map to no committed file (expected: Settings' extra shots).
committed_shots="$WORK/committed_shots.txt"; : > "$committed_shots"
for dir in "$SHOTS_DIR"/*/; do
  feature="$(basename "$dir")"
  for f in "$dir"*.png; do [ -e "$f" ] || continue; shotNameFor "$feature" "$(basename "$f" .png)"; done
done >> "$committed_shots"
unmapped=$(awk -F '\t' 'NR==FNR{c[$1]=1; next} !($1 in c){n++} END{print n+0}' "$committed_shots" "$MAP")

echo "[4/4] done."
echo
echo "Summary: updated=$updated  unchanged=$unchanged  missing=$missing  unmapped(skipped)=$unmapped"
echo "(unmapped = exported shots with no committed target — expected for Settings' extra shots.)"
[ "$missing" -eq 0 ] || { echo "NOTE: $missing committed file(s) were not regenerated — investigate above." >&2; }
