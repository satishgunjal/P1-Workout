#!/usr/bin/env bash
# check-file-sizes.sh — gate step 4g: every Swift file within its size limit.
#
# The rule (LOCKED, CLAUDE.md "Code style", operator 2026-11-07; docs/decisions.md 2026-11-05):
#   - "Every Swift file" = every tracked or untracked-not-ignored *.swift in the repo, PLUS the git-ignored
#     *.swift inside the folders Xcode compiles (SYNC_ROOTS below — Xcode compiles ignored files there too).
#     Ignored files elsewhere (e.g. tools/*/.build/, SwiftPM's dependency sources) are not measured.
#   - Each is measured in ALL lines (awk NR — a file with no final newline still counts its
#     last line; `wc -l` would not).
#   - APP files (every Swift file outside FitLog/FitLogTests/ and FitLog/FitLogUITests/, UITestSeed.swift
#     and tools/ included): soft limit 500 (information only), hard limit 1,000 (a violation).
#   - TEST files (under FitLog/FitLogTests/ or FitLog/FitLogUITests/): hard limit 2,000, no soft limit.
#   - App files already over 1,000 are listed in scripts/file-size-ceilings.txt at their exact size; they
#     may only shrink. The ceiling file lives outside docs/ on purpose: the commit guard exempts a commit
#     whose staged paths are all under docs/, and a ceiling change must never ride that exemption.
#
# Rules — each violation is one ❌ line naming the file, the figures and the rule:
#   a. a listed file is longer than its ceiling
#   b. an unlisted app file is over 1,000, or a test file is over 2,000
#   c. a listed file is shorter than its ceiling — lower the ceiling to its size
#   d. a listed file is at or under 1,000 — remove its entry
#   e. a listed path doesn't exist; a line can't be read; a path listed twice; a test file listed
#   f. against HEAD's copy of the ceiling file: a ceiling is higher, or an entry is new; HEAD's copy can't
#      be read. When HEAD has no ceiling file (the first run), rule f is skipped with one ℹ️ line.
#
# Exit codes: 0 clean · 1 at least one violation · 2 tool error or self-test failure.
# The last line is the summary. The self-test runs on EVERY invocation, before the real check, and drives
# the SAME function the real check uses (the 4a lesson: a self-test of a copy tests nothing). Only the
# self-test passes other limits; no environment variable or flag changes the real ones.

set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

AWK=/usr/bin/awk
GIT=/usr/bin/git
GREP=/usr/bin/grep

# The real limits. Fixed here, never read from the environment or a flag.
SOFT_LIMIT=500
HARD_LIMIT=1000
TEST_LIMIT=2000
CEILING_REL="scripts/file-size-ceilings.txt"

# The folders Xcode COMPILES, repo-relative: the PBXFileSystemSynchronizedRootGroup entries in
# FitLog/FitLog.xcodeproj/project.pbxproj (paths there are relative to FitLog/, the project's folder).
# Xcode compiles every file in a synchronized folder, git-ignored or not, so ignored Swift files inside
# these are measured too. A NEW synchronized root group must be added here, or its ignored files go unmeasured.
SYNC_ROOTS=(FitLog/FitLog FitLog/FitLogTests FitLog/FitLogUITests)

ST_PASS=0
ST_TOTAL=0
summary_tool_error() {
  echo "File sizes (4g): tool error · self-test $ST_PASS/$ST_TOTAL"
  exit 2
}

# The repo is found from the script's own folder, so it runs from any working directory.
ROOT="$("$GIT" -C "$(dirname "$0")" rev-parse --show-toplevel 2>/dev/null)"
if [ -z "$ROOT" ]; then
  echo "❌ STEP 4g tool error — not inside a git repository (git rev-parse --show-toplevel failed)"
  summary_tool_error
fi

OWN="$(mktemp -d "${TMPDIR:-/tmp}/fitlog-4g.XXXXXX")" || OWN=""
if [ -z "$OWN" ] || [ ! -d "$OWN" ]; then
  echo "❌ STEP 4g tool error — could not create a temporary folder"
  summary_tool_error
fi
# Removes only its own folder.
trap 'case "$OWN" in */fitlog-4g.*) rm -rf "$OWN" ;; esac' EXIT

# ── The check ──────────────────────────────────────────────────────────────────────────────────────
# check_sizes ROOT CEILING_REL SOFT HARD TEST_HARD SYNC_ROOT...
# Prints ❌ / ℹ️ lines, then one machine line `#4g-counts <violations> <at ceiling> <soft>`.
# Returns 0 clean, 1 violations, 2 tool error.
check_sizes() {
  local root="$1" rel="$2" soft="$3" hard="$4" thard="$5"
  shift 5
  local w p n rc mode out specs sr
  w="$(mktemp -d "$OWN/run.XXXXXX")" || { echo "❌ STEP 4g tool error — could not create a work folder"; return 2; }

  # (a) every tracked or untracked-not-ignored Swift file.
  "$GIT" -C "$root" ls-files -z --cached --others --exclude-standard -- '*.swift' > "$w/list"
  rc=$?
  if [ "$rc" -ne 0 ]; then echo "❌ STEP 4g tool error — git ls-files failed (exit $rc)"; return 2; fi
  # (b) plus the IGNORED Swift files inside the folders Xcode compiles (never elsewhere: tools/*/.build/ holds
  # SwiftPM's copies of dependency sources, which are not ours). Duplicates are dropped in the awk below.
  if [ "$#" -gt 0 ]; then
    specs=()
    for sr in "$@"; do specs+=("$sr/*.swift"); done
    "$GIT" -C "$root" ls-files -z --others --ignored --exclude-standard -- "${specs[@]}" >> "$w/list"
    rc=$?
    if [ "$rc" -ne 0 ]; then echo "❌ STEP 4g tool error — git ls-files (ignored files in the compiled folders) failed (exit $rc)"; return 2; fi
  fi

  : > "$w/sizes"
  while IFS= read -r -d '' p; do
    [ -f "$root/$p" ] || continue          # listed by the index but gone from disk: nothing to measure
    n="$("$AWK" 'END{print NR}' "$root/$p")"
    rc=$?
    if [ "$rc" -ne 0 ] || [ -z "$n" ]; then echo "❌ STEP 4g tool error — awk could not count $p (exit $rc)"; return 2; fi
    printf '%s\t%s\n' "$n" "$p" >> "$w/sizes"
  done < "$w/list"

  if [ ! -s "$w/sizes" ]; then
    echo "❌ STEP 4g tool error — zero Swift files counted; the check did NOT run (this is never a pass)"
    return 2
  fi

  if [ ! -f "$root/$rel" ] || [ ! -r "$root/$rel" ]; then
    echo "❌ STEP 4g tool error — the ceiling file $rel is missing or unreadable"
    return 2
  fi

  # HEAD's copy, for rule f. "Absent from HEAD" is told apart from a git error.
  : > "$w/head"
  if "$GIT" -C "$root" cat-file -e "HEAD:$rel" 2>/dev/null; then
    "$GIT" -C "$root" show "HEAD:$rel" > "$w/head"
    rc=$?
    if [ "$rc" -ne 0 ]; then echo "❌ STEP 4g tool error — git show HEAD:$rel failed (exit $rc)"; return 2; fi
    mode=present
  else
    if ! "$GIT" -C "$root" rev-parse --verify --quiet 'HEAD^{commit}' > /dev/null; then
      echo "❌ STEP 4g tool error — HEAD can't be read, so rule f can't be checked"
      return 2
    fi
    out="$("$GIT" -C "$root" ls-tree --name-only HEAD -- "$rel")"
    rc=$?
    if [ "$rc" -ne 0 ]; then echo "❌ STEP 4g tool error — git ls-tree HEAD failed (exit $rc)"; return 2; fi
    if [ -n "$out" ]; then echo "❌ STEP 4g tool error — HEAD holds $rel but git cat-file can't read it"; return 2; fi
    mode=absent
  fi

  "$AWK" -v soft="$soft" -v hard="$hard" -v thard="$thard" -v rel="$rel" -v mode="$mode" \
         -v SIZES="$w/sizes" -v CUR="$root/$rel" -v HEADF="$w/head" '
    function viol(msg) { print "❌ STEP 4g — " msg; v++ }
    function istest(p) { return (p ~ /^FitLog\/FitLogTests\// || p ~ /^FitLog\/FitLogUITests\//) }
    function skip(l)   { return (l ~ /^#/ || l ~ /^[ \t]*$/) }
    function valid(l)  { return (l ~ /^[0-9]+ [^ ]/) }
    FILENAME == SIZES {
      split($0, f, "\t"); p = substr($0, length(f[1]) + 2)
      if (!(p in size)) order[++nf] = p
      size[p] = f[1] + 0
      next
    }
    FILENAME == CUR {
      if (skip($0)) next
      if (!valid($0)) { viol("line " FNR " of " rel " can not be read: \"" $0 "\" — it must be <lines> <path> (rule e)"); next }
      sp = index($0, " "); n = substr($0, 1, sp - 1) + 0; p = substr($0, sp + 1)
      if (p in ceil) { viol(p " is listed twice in " rel " (rule e)"); next }
      ceil[p] = n; corder[++nc] = p
      next
    }
    FILENAME == HEADF {
      if (skip($0)) next
      if (!valid($0)) { if (!headbad) headbad = "line " FNR ": \"" $0 "\""; next }
      sp = index($0, " "); n = substr($0, 1, sp - 1) + 0; p = substr($0, sp + 1)
      if (p in hceil) { if (!headbad) headbad = p " listed twice"; next }
      hceil[p] = n
      next
    }
    END {
      for (i = 1; i <= nc; i++) {
        p = corder[i]; m = ceil[p]
        if (istest(p))      { viol(p " is a test file — test files have no ceilings; remove its entry (rule e)"); continue }
        if (!(p in size))   { viol(p " is listed in " rel " but no such Swift file exists (rule e)"); continue }
        n = size[p]
        if (n <= hard)      viol(p " is " n " lines — remove its ceiling entry (rule d)")
        else if (n > m)     viol(p " is " n " lines, ceiling " m " (rule a)")
        else if (n < m)     viol(p " is " n " lines, ceiling " m " — lower the ceiling to " n " (rule c)")
        else                atc++
      }
      softlist = ""
      for (j = 1; j <= nf; j++) {
        p = order[j]
        if (p in ceil) continue
        n = size[p]
        if (istest(p)) {
          if (n > thard) viol(p " is " n " lines, over the test-file limit of " thard " (rule b)")
        } else if (n > hard) {
          viol(p " is " n " lines, over the app-file hard limit of " hard " with no ceiling entry (rule b)")
        } else if (n > soft) {
          s++; softlist = softlist (softlist == "" ? "" : ", ") p " (" n ")"
        }
      }
      if (mode == "absent") {
        print "ℹ️ STEP 4g — rule f skipped: HEAD has no " rel " (the first run), so there is nothing to compare against"
      } else if (headbad != "") {
        viol("HEAD'\''s copy of " rel " can not be read (" headbad ") (rule f)")
      } else {
        for (i = 1; i <= nc; i++) {
          p = corder[i]
          if (istest(p) || !(p in size)) continue
          if (!(p in hceil))          viol(p " — a new ceiling entry, not in HEAD'\''s ceiling file (rule f)")
          else if (ceil[p] > hceil[p]) viol(p " — ceiling " ceil[p] " is above HEAD'\''s " hceil[p] " (rule f)")
        }
      }
      if (s > 0) print "ℹ️ STEP 4g — " s " app files over the soft limit of " soft " lines (information only; never a failure): " softlist
      printf "#4g-counts %d %d %d\n", v, atc, s
    }
  ' "$w/sizes" "$root/$rel" "$w/head"
  rc=$?
  if [ "$rc" -ne 0 ]; then echo "❌ STEP 4g tool error — awk failed (exit $rc)"; return 2; fi
  return 0
}

# Runs check_sizes and turns its counts line into the exit code (1 when any violation).
run_check() {
  local out rc v
  out="$(check_sizes "$@")"; rc=$?
  printf '%s\n' "$out"
  [ "$rc" -ne 0 ] && return "$rc"
  v="$(printf '%s\n' "$out" | "$AWK" '/^#4g-counts /{print $2}')"
  [ -z "$v" ] && return 2
  [ "$v" -gt 0 ] && return 1
  return 0
}

# ── Self-test ──────────────────────────────────────────────────────────────────────────────────────
# Each case is its own small git repo under $OWN, committed as selftest, checked with limits 5 / 10 / 20.
# The roots are passed to the function exactly as the real run passes SYNC_ROOTS; only the list differs.
ST_ROOTS=(FitLog/FitLog FitLog/FitLogTests)
ST_FAIL_LINES=""
fgit() { "$GIT" -C "$1" -c user.name=selftest -c user.email=selftest@invalid -c commit.gpgsign=false \
           -c core.hooksPath=/dev/null "${@:2}"; }
lines() { mkdir -p "$(dirname "$2")"; "$AWK" -v n="$1" 'BEGIN { for (i = 1; i <= n; i++) print "// line " i }' > "$2"; }
fx_commit() { fgit "$1" add -A > /dev/null 2>&1 && fgit "$1" commit -q -m fixture > /dev/null 2>&1; }
# The clean base: a small app file, a 12-line app file at its ceiling, a 15-line test file.
# $2 = "tracked" commits the ceiling file; "untracked" leaves it out of HEAD (the first-run shape).
fx_base() {
  local d="$OWN/fx-$1"
  mkdir -p "$d" && fgit "$d" init -q > /dev/null 2>&1 || return 1
  lines 3  "$d/FitLog/FitLog/A.swift"
  lines 12 "$d/FitLog/FitLog/Big.swift"
  lines 15 "$d/FitLog/FitLogTests/T.swift"
  mkdir -p "$d/scripts"
  printf '# a comment\n\n12 FitLog/FitLog/Big.swift\n' > "$d/scripts/file-size-ceilings.txt"
  if [ "$2" = "untracked" ]; then
    # Committed without the ceiling file, which is then put back untracked (not ignored).
    mv "$d/scripts/file-size-ceilings.txt" "$d/ceil.tmp"
    fx_commit "$d" || return 1
    mv "$d/ceil.tmp" "$d/scripts/file-size-ceilings.txt"
  else
    fx_commit "$d" || return 1
  fi
  printf '%s\n' "$d"
}
# st NAME DIR EXPECTED_EXIT EXPECTED_COUNTS_PREFIX EXPECTED_SUBSTRING
st() {
  local name="$1" d="$2" xrc="$3" xcounts="$4" xsub="$5" out rc ok=1
  ST_TOTAL=$((ST_TOTAL + 1))
  if [ -z "$d" ] || [ ! -d "$d" ]; then ok=0; out="(fixture could not be built)"; rc=-1
  else
    out="$(run_check "$d" "$CEILING_REL" 5 10 20 "${ST_ROOTS[@]}")"; rc=$?
    [ "$rc" = "$xrc" ] || ok=0
    if [ -n "$xcounts" ]; then printf '%s\n' "$out" | "$GREP" -qF -- "#4g-counts $xcounts" || ok=0; fi
    if [ -n "$xsub" ];    then printf '%s\n' "$out" | "$GREP" -qF -- "$xsub" || ok=0; fi
  fi
  if [ "$ok" -eq 1 ]; then ST_PASS=$((ST_PASS + 1))
  else ST_FAIL_LINES="$ST_FAIL_LINES
  ✗ $name: expected exit $xrc, counts '$xcounts', text '$xsub' — got exit $rc:
$(printf '%s\n' "$out" | sed 's/^/      /')"
  fi
}

d=$(fx_base clean tracked)
st "clean fixture — no violations" "$d" 0 "0 1 0" ""

d=$(fx_base a tracked) && lines 13 "$d/FitLog/FitLog/Big.swift"
st "rule a — longer than its ceiling" "$d" 1 "1 0 0" "Big.swift is 13 lines, ceiling 12 (rule a)"

d=$(fx_base b tracked) && lines 11 "$d/FitLog/FitLog/C.swift" && fgit "$d" add FitLog/FitLog/C.swift
st "rule b — unlisted app file over the hard limit" "$d" 1 "1 1 0" "C.swift is 11 lines, over the app-file hard limit of 10 with no ceiling entry (rule b)"

d=$(fx_base testlimit tracked) && lines 21 "$d/FitLog/FitLogTests/T.swift"
st "test-file limit" "$d" 1 "1 1 0" "T.swift is 21 lines, over the test-file limit of 20 (rule b)"

d=$(fx_base untracked-new tracked) && lines 11 "$d/FitLog/FitLog/D.swift"
st "untracked new app file over the hard limit" "$d" 1 "1 1 0" "D.swift is 11 lines, over the app-file hard limit of 10"

d=$(fx_base c tracked) && lines 11 "$d/FitLog/FitLog/Big.swift"
st "rule c — shorter than its ceiling" "$d" 1 "1 0 0" "Big.swift is 11 lines, ceiling 12 — lower the ceiling to 11 (rule c)"

d=$(fx_base d tracked) && lines 9 "$d/FitLog/FitLog/Big.swift"
st "rule d — at or under the hard limit" "$d" 1 "1 0 0" "Big.swift is 9 lines — remove its ceiling entry (rule d)"

d=$(fx_base e-missing untracked) && printf '20 FitLog/FitLog/Nope.swift\n' >> "$d/scripts/file-size-ceilings.txt"
st "rule e — listed path doesn't exist" "$d" 1 "1 1 0" "Nope.swift is listed in scripts/file-size-ceilings.txt but no such Swift file exists (rule e)"

d=$(fx_base e-badline untracked) && printf '12  FitLog/FitLog/A.swift\n' >> "$d/scripts/file-size-ceilings.txt"
st "rule e — a line can't be read" "$d" 1 "1 1 0" "can not be read"

d=$(fx_base e-dup untracked) && printf '12 FitLog/FitLog/Big.swift\n' >> "$d/scripts/file-size-ceilings.txt"
st "rule e — a path listed twice" "$d" 1 "1 1 0" "Big.swift is listed twice"

d=$(fx_base e-test untracked) && printf '15 FitLog/FitLogTests/T.swift\n' >> "$d/scripts/file-size-ceilings.txt"
st "rule e — a test file listed" "$d" 1 "1 1 0" "T.swift is a test file — test files have no ceilings"

d=$(fx_base f-higher tracked) && lines 13 "$d/FitLog/FitLog/Big.swift" \
  && printf '13 FitLog/FitLog/Big.swift\n' > "$d/scripts/file-size-ceilings.txt"
st "rule f — a ceiling above HEAD's" "$d" 1 "1 1 0" "ceiling 13 is above HEAD's 12 (rule f)"

d=$(fx_base f-new tracked) && lines 11 "$d/FitLog/FitLog/E.swift" \
  && printf '11 FitLog/FitLog/E.swift\n' >> "$d/scripts/file-size-ceilings.txt"
st "rule f — a new entry" "$d" 1 "1 2 0" "E.swift — a new ceiling entry, not in HEAD's ceiling file (rule f)"

d=$(fx_base f-first untracked)
st "rule f — skipped on the first run" "$d" 0 "0 1 0" "rule f skipped: HEAD has no"

d=$(fx_base f-headbad tracked) && printf 'abc\n' >> "$d/scripts/file-size-ceilings.txt" && fx_commit "$d" \
  && printf '12 FitLog/FitLog/Big.swift\n' > "$d/scripts/file-size-ceilings.txt"
st "rule f — HEAD's copy can't be read" "$d" 1 "1 1 0" "copy of scripts/file-size-ceilings.txt can not be read"

d=$(fx_base nofinalnewline tracked) \
  && "$AWK" 'BEGIN { for (i = 1; i <= 12; i++) printf "%s// line %d", (i > 1 ? "\n" : ""), i }' > "$d/FitLog/FitLog/Big.swift"
st "no final newline — the last line still counts" "$d" 0 "0 1 0" ""

d=$(fx_base soft tracked) && lines 7 "$d/FitLog/FitLog/F.swift"
st "soft list — reported, never a failure" "$d" 0 "0 1 1" "1 app files over the soft limit of 5 lines"

d=$(fx_base ignored-in-root tracked) && printf 'IgnoredBig.swift\n' > "$d/.gitignore" \
  && lines 11 "$d/FitLog/FitLog/IgnoredBig.swift"
st "an ignored app file inside a compiled folder is measured" "$d" 1 "1 1 0" "IgnoredBig.swift is 11 lines, over the app-file hard limit of 10 with no ceiling entry (rule b)"

d=$(fx_base ignored-outside tracked) && printf 'tools/x/.build/\n' > "$d/.gitignore" \
  && lines 11 "$d/tools/x/.build/Big.swift"
st "an ignored file outside every compiled folder is not measured" "$d" 0 "0 1 0" ""

d="$OWN/fx-zero" && mkdir -p "$d/scripts" && fgit "$d" init -q > /dev/null 2>&1 \
  && printf '# none\n' > "$d/scripts/file-size-ceilings.txt" && fx_commit "$d"
st "zero files — a tool error" "$d" 2 "" "zero Swift files counted"

if [ "$ST_PASS" -ne "$ST_TOTAL" ]; then
  echo "❌ STEP 4g SELF-TEST FAILED — $ST_PASS/$ST_TOTAL cases matched; the check's result is NOT trustworthy (verdict BROKEN until fixed):$ST_FAIL_LINES"
  summary_tool_error
fi

# ── The real check, with the fixed limits ──────────────────────────────────────────────────────────
out="$(check_sizes "$ROOT" "$CEILING_REL" "$SOFT_LIMIT" "$HARD_LIMIT" "$TEST_LIMIT" "${SYNC_ROOTS[@]}")"; rc=$?
printf '%s\n' "$out" | "$GREP" -v '^#4g-counts '
if [ "$rc" -ne 0 ]; then summary_tool_error; fi
counts="$(printf '%s\n' "$out" | "$AWK" '/^#4g-counts /{print $2, $3, $4}')"
if [ -z "$counts" ]; then
  echo "❌ STEP 4g tool error — the check printed no counts"
  summary_tool_error
fi
set -- $counts
echo "File sizes (4g): $1 violations · $2 at ceiling · ℹ️ $3 over $SOFT_LIMIT · self-test $ST_PASS/$ST_TOTAL"
[ "$1" -gt 0 ] && exit 1
exit 0
