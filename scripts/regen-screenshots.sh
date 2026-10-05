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
#   The note-analysis card and its `agent-layer/` shots were REMOVED at Phase 5.2 Build 2c (L7): the
#   Coach surface replaced it, so `NoteAnalysisScreenshotTests` and the `agent-layer` feature are gone
#   from this map. Do not re-add them — the card no longer exists.
#   CoachScreenshotTests captures the Phase 5.2 Coach surface — TEN states (empty / running /
#   completed / consent-prompt / consent-declined / degraded / failed / cancelled / thread /
#   thread-with-ratings) via `-uitestCoach…` args — identity map, `coach-NN-…-dark.png`. The ratings
#   frame also needs `-uitestSeedCoachThread` + `-uitestSeedCoachRatings`, which seed the ratings onto
#   the `AgentTurn` ROWS (Build 3). Coach RUNS REAL TURNS since Build 2b:
#   the loop, registry and consent gate are all live here and only the PROVIDER is scripted (see
#   Agent/CoachComposition.swift), so "no live network" is a wiring guarantee, not the trivial one the
#   shell had.
#   AgentMemoryScreenshotTests (Phase 5.2 Build 9a) captures the Settings Coach-Memory list + the
#   clear-conversation row — identity map, `coach-memory-NN-…-dark.png` under screenshots/coach-memory/.
#   The populated list is seeded through `AgentMemory` ROWS via `-uitestSeedAgentMemory`; the empty/add/
#   clear frames use `-uitestClean`.
#   MemoryProposalScreenshotTests (Phase 5.2 Build 9b) captures the "Remember this?" card under a settled
#   answer — identity map, `coach-proposal-NN-…-dark.png` under screenshots/coach-proposal/. It cannot be
#   seeded through a turn row (loadThread strips the marker by design, the transience invariant), so it
#   drives a LIVE scripted send via `-uitestCoachProposal` whose answer carries the ⟦REMEMBER⟧ marker.
#   FeedbackExportScreenshotTests (Phase 5.2 Build 10) captures the DEBUG "Coach Feedback" export card —
#   identity map, `coach-feedback-NN-…-dark.png` under screenshots/coach-feedback/. Seeded with
#   `-uitestSeedAgentSpend` (turns with tokens + empty toolCallsJSON), so the card's zero-tool-call line
#   is real. The export itself is a share sheet (a file), so the captured evidence is the card.
#
# --- USAGE (selector added 2026-08-20) ---
#   ./scripts/regen-screenshots.sh                  # everything (unchanged default)
#   ./scripts/regen-screenshots.sh coach            # one screenshots/<folder>
#   ./scripts/regen-screenshots.sh CoachScreenshotTests   # one suite (folders resolved for you)
#
# WHY the selector exists: a full run re-captures EVERY mapped shot, and PNG bytes differ run to
# run (the status-bar clock alone changes), so a one-screen fix used to rewrite ~59 unrelated files
# and force a manual revert. Select the folder you actually changed.
#
# --- KNOWN COVERAGE GAPS (documented, not silent) ---
#   * screenshots/load-model/ (6 files) — NO UI test emits these shots. Verified 2026-08-20: no
#     `shot()` name in FitLogUITests mentions stack/band/load, and the Phase 4 Build 3d commit
#     (d51ae8c) that added them added no UI test. They were captured BY HAND from a simulator
#     session. This script therefore CANNOT regenerate them and does not pretend to — passing
#     `load-model` aborts with this explanation. Recapturing them is a manual pass until someone
#     writes a load-model screenshot suite.
#   * logger-08 / logger-09 — they come from `testAllExerciseStates`, which this run EXCLUDES.
#     A mapping was added and then RETRACTED on 2026-08-20: the frames are right but that test
#     captures in LIGHT mode while both files are `-dark`. Fix the test's appearance first — see
#     the note in loggerShot() below. Still not regenerable today, and now says so.
#
# Tooling/asset only: no app behavior, no schema. Simulator destination overridable
# via REGEN_DEST.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SHOTS_DIR="$REPO_ROOT/screenshots"
# --- PINNED CAPTURE DEVICE (2026-08-20) ---------------------------------------------------
# Screenshot dimensions are part of the committed asset, so the capture device is PINNED, not
# defaulted. Eight iPhone simulators spanning several resolutions are installed here; 64 of the
# 70 committed shots were 1206x2622 only by coincidence of which one ran last, and 9 files were
# found at 1320x2868 (iPhone 17 Pro Max) until a regen normalised them.
#   PINNED DEVICE:     iPhone 17, chosen by UDID from .claude/pinned-simulator.sh (its one source —
#                      two simulators share the name "iPhone 17", so a name can pick either)
#   EXPECTED CAPTURE:  1206 x 2622 px
# REGEN_DEST still overrides, deliberately — but an override changes every regenerated PNG's
# dimensions, so use it only when you intend exactly that.
# shellcheck source=../.claude/pinned-simulator.sh
. "$REPO_ROOT/.claude/pinned-simulator.sh"
PINNED_DEVICE="$FITLOG_SIM_NAME ($FITLOG_SIM_UDID)"
EXPECTED_CAPTURE="1206x2622"
DEST="${REGEN_DEST:-$FITLOG_SIM_DEST}"
[ -n "${REGEN_DEST:-}" ] && echo "NOTE: REGEN_DEST overrides the pinned $PINNED_DEVICE — captured sizes may differ from $EXPECTED_CAPTURE." >&2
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
    # 08/09 — MAPPING ATTEMPTED 2026-08-20 AND RETRACTED. `testAllExerciseStates` does emit
    # `logger-bench-default` / `logger-dip-default`, and the frames are correct (bench with its
    # variation chip; dip with none). But that test sets NO appearance, so it captures in the
    # simulator default — LIGHT — while both committed files are dark (measured mean luminance
    # ~20 committed vs ~244 regenerated; 94.9% of pixels changed). Mapping them therefore
    # silently converts two `-dark` files to light-mode captures, which is worse than leaving
    # them unregenerated. THE FIX is in the test, not here: have `testAllExerciseStates` set
    # `XCUIDevice.shared.appearance = .dark` (as every other screenshot suite does), then restore
    # the two lines below. Until then these two files stay hand-frozen.
    #   logger-08-default-selection-bench-dark) echo "logger-bench-default" ;;
    #   logger-09-dip-no-chip-dark)             echo "logger-dip-default" ;;
    *) echo "" ;;
  esac
}

# committed basename (no .png) -> the shot() name that produces it.
shotNameFor() {
  local feature="$1" base="$2"
  if [ "$feature" = "logger" ]; then loggerShot "$base"; else echo "$base"; fi   # identity for the rest
}

# --- selection (optional first argument) -------------------------------------------------
ALL_FEATURES="analytics history progress logger settings home routines exercises voice-notes coach coach-memory coach-proposal coach-feedback coach-data golden-set load-model"

# feature folder -> the UI suite(s) that produce its shots.
suitesFor() {
  case "$1" in
    analytics)   echo "AnalyticsScreenshotTests" ;;
    history)     echo "HistoryScreenshotTests" ;;
    progress)    echo "ProgressScreenshotTests" ;;
    logger)      echo "LoggerScreenshotTests/testRecaptureLogger" ;;   # testAllExerciseStates: see the 08/09 note above
    settings)    echo "SettingsScreenshotTests AgentKeyScreenshotTests" ;;
    home)        echo "HomeScreenshotTests" ;;
    routines)    echo "RoutinesScreenshotTests" ;;
    exercises)   echo "CustomExercisesScreenshotTests" ;;
    voice-notes) echo "VoiceNotesScreenshotTests" ;;
    coach)       echo "CoachScreenshotTests" ;;
    coach-memory) echo "AgentMemoryScreenshotTests" ;;   # Phase 5.2 Build 9a — Settings memory list + clear-conversation
    coach-proposal) echo "MemoryProposalScreenshotTests" ;;   # Phase 5.2 Build 9b — the "Remember this?" card
    coach-feedback) echo "FeedbackExportScreenshotTests" ;;   # Phase 5.2 Build 10 — #18 export card
    coach-data)  echo "CoachDataScreenshotTests" ;;   # Phase 5.2 Build 9d — delete-all card + itemised confirm
    golden-set)  echo "GoldenSetScreenshotTests" ;;   # Phase 5.2 Build 11 — #19 comparison screen
    load-model)  echo "" ;;   # manual capture only — see the header's coverage-gap note
    *)           echo "__UNKNOWN__" ;;
  esac
}

SELECT="${1:-}"
if [ -z "$SELECT" ]; then
  FEATURES="$ALL_FEATURES"
else
  FEATURES=""
  if [ "$(suitesFor "$SELECT")" != "__UNKNOWN__" ]; then
    FEATURES="$SELECT"                       # a folder name
  else
    for f in $ALL_FEATURES; do               # otherwise try it as a suite name
      case " $(suitesFor "$f") " in *" $SELECT "*|*"/$SELECT "*|*" $SELECT/"*) FEATURES="$FEATURES $f" ;; esac
      for sname in $(suitesFor "$f"); do
        [ "${sname%%/*}" = "$SELECT" ] && FEATURES="$FEATURES $f"
      done
    done
    FEATURES="$(printf '%s\n' $FEATURES | sort -u | tr '\n' ' ')"
  fi
  [ -n "$(printf '%s' "$FEATURES" | tr -d ' ')" ] || {
    echo "ABORT: '$SELECT' is not a known screenshots/ folder or screenshot suite." >&2
    echo "Known folders: $ALL_FEATURES" >&2; exit 1; }
fi

SUITES=""
for f in $FEATURES; do
  for sname in $(suitesFor "$f"); do SUITES="$SUITES $sname"; done
done
SUITES="$(printf '%s\n' $SUITES | sort -u | tr '\n' ' ')"
[ -n "$(printf '%s' "$SUITES" | tr -d ' ')" ] || {
  echo "ABORT: '$SELECT' has no UI suite that produces it." >&2
  echo "screenshots/load-model/ was captured BY HAND — no test emits those shots, so this script" >&2
  echo "cannot regenerate them. See the coverage-gap note in this script's header." >&2; exit 1; }

ONLY_TESTING=""
for sname in $SUITES; do ONLY_TESTING="$ONLY_TESTING -only-testing:FitLogUITests/$sname"; done

echo "== FitLog screenshot regen =="
echo "destination: $DEST"
echo "folders:     $FEATURES"
echo "suites:      $SUITES"
echo

# --- 1. run ONLY the screenshot suites into a temp .xcresult ---
# Explicitly INCLUDE Logger/testRecaptureLogger (the /gate excludes it) and
# EXCLUDE Logger/testAllExerciseStates (emits uncommitted shots).
echo "[1/4] running screenshot UI suites (boots a simulator; slow)…"
# shellcheck disable=SC2086  # ONLY_TESTING is a deliberately word-split flag list
( cd "$REPO_ROOT/FitLog" && xcodebuild -scheme FitLog -destination "$DEST" \
    $ONLY_TESTING \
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
for feature in $FEATURES; do
  dir="$SHOTS_DIR/$feature/"
  [ -d "$dir" ] || continue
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
for feature in $FEATURES; do
  dir="$SHOTS_DIR/$feature/"
  [ -d "$dir" ] || continue
  for f in "$dir"*.png; do [ -e "$f" ] || continue; shotNameFor "$feature" "$(basename "$f" .png)"; done
done >> "$committed_shots"
unmapped=$(awk -F '\t' 'NR==FNR{c[$1]=1; next} !($1 in c){n++} END{print n+0}' "$committed_shots" "$MAP")

echo "[4/4] done."
echo
echo "Summary: updated=$updated  unchanged=$unchanged  missing=$missing  unmapped(skipped)=$unmapped"
echo "(unmapped = exported shots with no committed target — expected for Settings' extra shots.)"
[ "$missing" -eq 0 ] || { echo "NOTE: $missing committed file(s) were not regenerated — investigate above." >&2; }
