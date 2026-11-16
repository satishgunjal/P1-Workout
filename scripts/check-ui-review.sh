#!/usr/bin/env bash
# check-ui-review.sh — /gate step 3a: checks the report file ui-reviewer writes, which must end in a
# UI-REVIEW-RESULT v1 block, and computes the ui-reviewer verdict the gate merges.
#
# HONEST SCOPE (read before trusting this):
#   * It checks FORM and AGREEMENT only: exactly one block, found by its two marker lines alone and last
#     in the file (after END only blank lines or bare code-fence markers); LF line ends; every block line
#     well formed; the verdict COMPUTED from the `violation:` lines equals the stated one; the number of
#     prose lines — EVERY line above the start marker, inside a code box or not — that CONTAIN ❌
#     anywhere (start, bold, heading, quote, table row, mid-sentence) equals the `violation:` lines, and
#     the same for ❓ and `unclear:`; a finding's file field is a path with an optional `:line` (a
#     screenshot has none); every `opened:` path is an existing screenshots/…/*.png, listed once; and, with --since,
#     the file is not older than the gate. It CANNOT judge whether a finding is right, whether a rule was
#     applied to the right screen, or whether the reviewer looked at enough: that is a model's judgement.
#   * The gate's verdict is the one this script COMPUTES (`ui_verdict`), never the reviewer's prose or
#     reply. WHY: at the (bk) gate (2026-10-06) the reviewer marked a ❌ and still returned CONSISTENT —
#     follow-up (k).
#   * The reviewer writes its report ONCE; a report that is not valid makes the gate INCOMPLETE and the
#     operator runs the gate again (operator decision 2026-11-15 — no send-back, no memory of earlier
#     versions).
#   * Why a file: two probes on 2026-11-15 (claude 2.1.322) found that a SubagentStop hook fired in a
#     terminal session and in the Claude desktop app, but in the desktop app its `last_assistant_message`
#     was EMPTY. So the report travels in a file the reviewer writes, and the gate checks it itself.
#
# Usage — two ways in:
#   --check <file> [--since <epoch>]   Check <file>; write the result BESIDE it (X.txt → X.result; a name
#                                      not ending in .txt gets .result appended) and print it. Exit 0
#                                      valid, 1 not valid, 3 tool error. A missing or unreadable file is
#                                      exit 3 and writes no result. With --since, a file modified before
#                                      <epoch> is not valid ("the report is older than this gate").
#   --self-test                        Every sample through the real --check code path, in a temp folder of
#                                      its own. Exit 0 only when every good sample is accepted and every
#                                      bad one rejected.
#
# The result is written as status=tool-error first and then replaced, so a crash part-way never leaves a
# stale pass. Its keys, one key=value per line: status (valid | invalid | tool-error), ui_verdict (only
# when valid), stated_verdict, violations, unclear, coverage_notes, opened, cross_lines, question_lines,
# report, report_mtime, since (when given), checked_at; then one reason= per problem, and one
# violation_line=, unclear_line= and coverage_note_line= per such block line, verbatim — so the gate lists
# findings from the CHECKED file, not from the reply.
#
# It writes only the result beside the report it checks, and its self-test's temp folder; never the repo.
# macOS /bin/bash 3.2: no bash-4 features. awk and grep are pinned (verify-fitlog: the shell's grep here is
# a function resolving to ugrep).

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SELF="$SCRIPT_DIR/$(basename "$0")"
AWK=/usr/bin/awk
GREP=/usr/bin/grep

# ---------------------------------------------------------------------------------------------------------
# THE CHECK. Reads the report; prints status, ui_verdict (valid only), stated_verdict, the counts, then
# reason=, violation_line=, unclear_line= and coverage_note_line= lines. The block is located by its LAST
# start and LAST END line, so an earlier block in the prose is caught by the block count alone.
CHECK_AWK='
function reason(msg) { nr++; R[nr] = msg }
function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
function fieldsok(val, want, what, ln,   k, nf) {
  nf = split(val, F, / \| /)
  for (k = 1; k <= nf; k++) F[k] = trim(F[k])
  if (nf != want) { reason(what " line " ln " has " nf " fields, not " want); return 0 }
  for (k = 1; k <= nf; k++) {
    if (index(F[k], "|") > 0) { reason(what " line " ln ": field " k " holds a \"|\""); return 0 }
    if (F[k] == "") { reason(what " line " ln ": field " k " is empty"); return 0 }
  }
  return 1
}
function emit(   k) {
  print "status=" (nr ? "invalid" : "valid")
  if (!nr) print "ui_verdict=" computed
  if (stated != "") print "stated_verdict=" stated
  print "violations=" vio + 0
  print "unclear=" unc + 0
  print "coverage_notes=" cov + 0
  print "opened=" op + 0
  print "cross_lines=" xc + 0
  print "question_lines=" qc + 0
  for (k = 1; k <= nr; k++) print "reason=" R[k]
  for (k = 1; k <= vio; k++) print "violation_line=" V[k]
  for (k = 1; k <= unc; k++) print "unclear_line=" U[k]
  for (k = 1; k <= cov; k++) print "coverage_note_line=" C[k]
}
{ if ($0 ~ /\r$/) crlf++; sub(/\r$/, ""); t = $0; sub(/[ \t]+$/, "", t); L[NR] = t }
END {
  n = NR
  if (crlf) reason("the file has CR-LF line ends (" crlf " line(s)); write it with LF line ends")
  for (i = 1; i <= n; i++) {
    m = L[i]; sub(/^[ \t]+/, "", m)
    if (m == "UI-REVIEW-RESULT v1") { starts++; s = i }
    if (m == "END UI-REVIEW-RESULT") { ends++; e = i }
  }
  if (starts + 0 == 0) reason("no UI-REVIEW-RESULT v1 block")
  else if (starts > 1 || ends > 1) reason("more than one UI-REVIEW-RESULT v1 block (" starts + 0 " start lines, " ends + 0 " END lines)")
  if (starts > 0 && ends + 0 == 0) reason("no END UI-REVIEW-RESULT line")
  if (starts > 0 && ends > 0 && e < s) reason("the END UI-REVIEW-RESULT line comes before the block start")
  if (starts + 0 == 0 || ends + 0 == 0 || e < s) { emit(); exit }

  # Code fences are not tracked at all: a fence marker is just a line. Every line above the start marker
  # is prose. After the END line only blank lines, or lines holding nothing but a fence marker (three or
  # more backticks or tildes), may follow.
  proseEnd = s - 1
  trailing = 0
  for (i = e + 1; i <= n; i++) {
    if (L[i] ~ /^[ \t]*$/) continue
    if (L[i] ~ /^[ \t]*(````*|~~~~*)$/) continue
    trailing++
  }
  if (trailing) reason("text after the END UI-REVIEW-RESULT line (" trailing " line(s))")

  for (i = s + 1; i < e; i++) {
    x = L[i]; ln = i
    if (x ~ /^[ \t]*$/) { reason("blank line inside the block (line " ln ")"); continue }
    if (substr(x, 1, 9) == "verdict: ") {
      vd++; v = substr(x, 10)
      if (vd == 1) stated = v
      if (v != "CONSISTENT" && v != "MINOR DRIFT" && v != "VIOLATIONS FOUND") reason("unknown verdict \"" v "\" (line " ln ")")
      continue
    }
    if (substr(x, 1, 11) == "violation: ") {
      vio++; V[vio] = x
      if (fieldsok(substr(x, 12), 5, "violation", ln)) {
        if (F[1] !~ /^[A-Z]$/) reason("violation line " ln ": \"" F[1] "\" is not a checklist letter")
        if (F[2] == "behavioral") beh++
        else if (F[2] != "copy") reason("violation line " ln ": kind \"" F[2] "\" is neither behavioral nor copy")
        if (F[3] !~ /^[^ \t:]+(:[0-9]+(-[0-9]+)?)?$/) reason("violation line " ln ": \"" F[3] "\" is not a path with an optional :line")
      }
      continue
    }
    if (substr(x, 1, 9) == "unclear: ") {
      unc++; U[unc] = x
      if (fieldsok(substr(x, 10), 4, "unclear", ln)) {
        if (F[1] !~ /^[A-Z]$/) reason("unclear line " ln ": \"" F[1] "\" is not a checklist letter")
        if (F[2] !~ /^[^ \t:]+(:[0-9]+(-[0-9]+)?)?$/) reason("unclear line " ln ": \"" F[2] "\" is not a path with an optional :line")
      }
      continue
    }
    if (substr(x, 1, 15) == "coverage-note: ") {
      cov++; C[cov] = x
      if (trim(substr(x, 16)) == "") reason("coverage-note line " ln " is empty")
      continue
    }
    if (substr(x, 1, 8) == "opened: ") {
      op++; pth = trim(substr(x, 9))
      if (pth in SEEN) reason("opened line " ln " repeats " pth)
      SEEN[pth] = 1
      if (pth !~ /^screenshots\// || pth !~ /\.png$/ || pth ~ /(^|\/)\.\.(\/|$)/) {
        reason("opened line " ln ": \"" pth "\" is not a screenshots/.../*.png path")
      } else {
        f = root "/" pth
        r = (getline junk < f)
        if (r < 0) reason("opened line " ln ": \"" pth "\" does not exist in the working tree")
        close(f)
      }
      continue
    }
    reason("line " ln " inside the block is not a known line: \"" substr(x, 1, 60) "\"")
  }
  if (vd + 0 != 1) reason("the block has " vd + 0 " verdict lines, not exactly 1")

  # The prose before the block: every line that CONTAINS ❌ or ❓, wherever the mark stands.
  for (i = 1; i <= proseEnd; i++) {
    if (index(L[i], "❌") > 0) xc++
    if (index(L[i], "❓") > 0) qc++
  }
  if (xc + 0 != vio + 0) reason("the prose has " xc + 0 " line(s) with ❌ but the block has " vio + 0 " violation line(s)")
  if (qc + 0 != unc + 0) reason("the prose has " qc + 0 " line(s) with ❓ but the block has " unc + 0 " unclear line(s)")

  if (vio + 0 == 0) computed = "CONSISTENT"
  else if (beh + 0 > 0) computed = "VIOLATIONS FOUND"
  else computed = "MINOR DRIFT"
  if (vd == 1 && (stated == "CONSISTENT" || stated == "MINOR DRIFT" || stated == "VIOLATIONS FOUND") && stated != computed)
    reason("the stated verdict \"" stated "\" does not match the violation lines, which give \"" computed "\"")
  emit()
}'

# write_result <result path> <lines> <report> <mtime> <since> — temp file, then move.
write_result() {
  local res="$1" chk="$2" rep="$3" mt="$4" since="$5" tmp
  tmp="$(mktemp "$res.tmp.XXXXXX")" || return 1
  {
    printf '%s\n' "$chk" | "$GREP" -v -e '^reason=' -e '^violation_line=' -e '^unclear_line=' -e '^coverage_note_line='
    echo "report=$rep"
    echo "report_mtime=$mt"
    if [ -n "$since" ]; then echo "since=$since"; fi
    echo "checked_at=$(date +%s)"
    printf '%s\n' "$chk" | "$GREP" -e '^reason='
    printf '%s\n' "$chk" | "$GREP" -e '^violation_line='
    printf '%s\n' "$chk" | "$GREP" -e '^unclear_line='
    printf '%s\n' "$chk" | "$GREP" -e '^coverage_note_line='
  } > "$tmp"
  mv -f "$tmp" "$res"
}

# check_mode <file> <since or empty> — exits 0 valid, 1 not valid, 3 tool error.
check_mode() {
  local f="$1" since="$2" res mt chk rc
  if [ ! -f "$f" ] || [ ! -r "$f" ]; then
    echo "status=tool-error"
    echo "reason=cannot read the report file $f"
    exit 3
  fi
  case "$f" in *.txt) res="${f%.txt}.result" ;; *) res="$f.result" ;; esac
  mt="$(stat -f %m "$f" 2>/dev/null)"
  case "$mt" in ''|*[!0-9]*) mt="" ;; esac
  write_result "$res" "$(printf 'status=tool-error\nreason=the check did not finish')" "$f" "$mt" "$since" || exit 3
  if [ -z "$mt" ]; then
    write_result "$res" "$(printf 'status=tool-error\nreason=cannot read the report file'"'"'s modification time')" "$f" "" "$since"
    cat "$res"; exit 3
  fi
  if chk="$("$AWK" -v root="$REPO_ROOT" "$CHECK_AWK" "$f" 2>&1)"; then
    case "$chk" in status=valid*) rc=0 ;; status=invalid*) rc=1 ;; *) rc=3 ;; esac
  else
    chk="$(printf 'status=tool-error\nreason=awk failed: %s' "$(printf '%s' "$chk" | head -1)")"; rc=3
  fi
  if [ "$rc" -ne 3 ] && [ -n "$since" ] && [ "$mt" -lt "$since" ]; then
    chk="$(printf '%s\n' "$chk" | sed -e 's/^status=valid$/status=invalid/' -e '/^ui_verdict=/d')"
    chk="$chk"$'\n'"reason=the report is older than this gate (modified $mt, gate started $since)"
    rc=1
  fi
  write_result "$res" "$chk" "$f" "$mt" "$since" || exit 3
  cat "$res"
  exit "$rc"
}

# --------------------------------------------------------------------------------------------- SELF-TEST
# Samples go to files through TOP-LEVEL quoted heredocs (a heredoc inside $(…) breaks bash 3.2's parser).
# @SHOT@ stands for a real screenshot in this repo; @NOSHOT@ for one that does not exist.
write_samples() {
  local d="$1"
  mkdir -p "$d"

cat > "$d/good-01-consistent-no-violation.txt" <<'EOF'
✅ [A] Load notation — every surface uses SetFormatting.
⚠️ No screenshot for Routines — code-only review.

UI-REVIEW-RESULT v1
verdict: CONSISTENT
END UI-REVIEW-RESULT
EOF

cat > "$d/good-02-one-copy-minor-drift.txt" <<'EOF'
❌ [G] Terminology — FitLog/FitLog/Views/HistoryView.swift:212
   Shows "lifts" as a count word.

UI-REVIEW-RESULT v1
verdict: MINOR DRIFT
violation: G | copy | FitLog/FitLog/Views/HistoryView.swift:212 | Terminology | Shows "lifts" as a count word
END UI-REVIEW-RESULT
EOF

cat > "$d/good-03-behavioral-violations-found.txt" <<'EOF'
- ❌ [A] Load notation — FitLog/FitLog/Views/HistoryView.swift:212
  Formats load inline instead of SetFormatting.
1. **❌ [G] Terminology** — FitLog/FitLog/Views/TodayView.swift:40-42
   Shows "lift".

UI-REVIEW-RESULT v1
verdict: VIOLATIONS FOUND
violation: A | behavioral | FitLog/FitLog/Views/HistoryView.swift:212 | A1 | Load formatted inline, assisted minus lost
violation: G | copy | FitLog/FitLog/Views/TodayView.swift:40-42 | Terminology | Shows "lift" as a count word
END UI-REVIEW-RESULT
EOF

cat > "$d/good-04-unclear-coverage-opened.txt" <<'EOF'
✅ [H] Analytics — RIR trend plotted as-is.
❓ UNCLEAR [H] — FitLog/FitLog/Views/AnalyticsView.swift:224
   AN13 names duration and density; does it also cover the RIR chart?

UI-REVIEW-RESULT v1
verdict: CONSISTENT
unclear: H | FitLog/FitLog/Views/AnalyticsView.swift:224 | AN13 | Does AN13's finish-time rule also cover the RIR chart?
coverage-note: no screenshot for Routines, code-only review
opened: @SHOT@
END UI-REVIEW-RESULT
EOF

cat > "$d/good-05-block-in-code-fence.txt" <<'EOF'
❌ [D] RIR — FitLog/FitLog/Views/ActiveWorkoutView.swift:900
   RIR pill shown on a warm-up.

```text
UI-REVIEW-RESULT v1
verdict: VIOLATIONS FOUND
violation: D | behavioral | FitLog/FitLog/Views/ActiveWorkoutView.swift:900 | LG7 | RIR pill shown on a warm-up set
END UI-REVIEW-RESULT
```

EOF

cat > "$d/bad-01-no-block.txt" <<'EOF'
✅ Everything checked.

Verdict: CONSISTENT
EOF

cat > "$d/bad-02-two-blocks.txt" <<'EOF'
✅ [A] Load notation — fine.

UI-REVIEW-RESULT v1
verdict: CONSISTENT
END UI-REVIEW-RESULT

On reflection, the same again:

UI-REVIEW-RESULT v1
verdict: CONSISTENT
END UI-REVIEW-RESULT
EOF

cat > "$d/bad-03-text-after-end.txt" <<'EOF'
✅ [A] Load notation — fine.

UI-REVIEW-RESULT v1
verdict: CONSISTENT
END UI-REVIEW-RESULT

Let me know if you need anything else.
EOF

: > "$d/bad-04-empty-file.txt"

cat > "$d/bad-05-cut-off-before-end.txt" <<'EOF'
❌ [G] Terminology — FitLog/FitLog/Views/HistoryView.swift:212

UI-REVIEW-RESULT v1
verdict: MINOR DRIFT
violation: G | copy | FitLog/FitLog/Views/HistoryView.swift:212 | Terminology | Shows "lifts" as a cou
EOF

cat > "$d/bad-06-consistent-with-violation.txt" <<'EOF'
❌ [G] Terminology — FitLog/FitLog/Views/HistoryView.swift:212

UI-REVIEW-RESULT v1
verdict: CONSISTENT
violation: G | copy | FitLog/FitLog/Views/HistoryView.swift:212 | Terminology | Shows "lifts" as a count word
END UI-REVIEW-RESULT
EOF

cat > "$d/bad-07-violations-found-only-copy.txt" <<'EOF'
❌ [G] Terminology — FitLog/FitLog/Views/HistoryView.swift:212

UI-REVIEW-RESULT v1
verdict: VIOLATIONS FOUND
violation: G | copy | FitLog/FitLog/Views/HistoryView.swift:212 | Terminology | Shows "lifts" as a count word
END UI-REVIEW-RESULT
EOF

cat > "$d/bad-08-minor-drift-no-violation.txt" <<'EOF'
✅ [G] Terminology — fine.

UI-REVIEW-RESULT v1
verdict: MINOR DRIFT
END UI-REVIEW-RESULT
EOF

cat > "$d/bad-09-cross-at-line-start.txt" <<'EOF'
❌ [A] Load notation — FitLog/FitLog/Views/HistoryView.swift:212
   Formats load inline.

UI-REVIEW-RESULT v1
verdict: CONSISTENT
END UI-REVIEW-RESULT
EOF

cat > "$d/bad-10-cross-in-bold.txt" <<'EOF'
**❌ [A] Load notation** — FitLog/FitLog/Views/HistoryView.swift:212

UI-REVIEW-RESULT v1
verdict: CONSISTENT
END UI-REVIEW-RESULT
EOF

cat > "$d/bad-11-cross-in-heading.txt" <<'EOF'
### ❌ [A] Load notation — FitLog/FitLog/Views/HistoryView.swift:212

UI-REVIEW-RESULT v1
verdict: CONSISTENT
END UI-REVIEW-RESULT
EOF

cat > "$d/bad-12-cross-in-quote.txt" <<'EOF'
> ❌ [A] Load notation — FitLog/FitLog/Views/HistoryView.swift:212

UI-REVIEW-RESULT v1
verdict: CONSISTENT
END UI-REVIEW-RESULT
EOF

cat > "$d/bad-13-cross-in-table-row.txt" <<'EOF'
| Area | Result |
| --- | --- |
| A Load notation | ❌ FitLog/FitLog/Views/HistoryView.swift:212 |

UI-REVIEW-RESULT v1
verdict: CONSISTENT
END UI-REVIEW-RESULT
EOF

cat > "$d/bad-14-cross-mid-sentence.txt" <<'EOF'
Load notation is mostly fine, but ❌ HistoryView.swift:212 formats load inline.

UI-REVIEW-RESULT v1
verdict: CONSISTENT
END UI-REVIEW-RESULT
EOF

cat > "$d/bad-15-question-without-unclear-line.txt" <<'EOF'
❓ UNCLEAR [H] — FitLog/FitLog/Views/AnalyticsView.swift:224
   Does AN13 cover the RIR chart?

UI-REVIEW-RESULT v1
verdict: CONSISTENT
END UI-REVIEW-RESULT
EOF

cat > "$d/bad-16-violation-four-fields.txt" <<'EOF'
❌ [G] Terminology — FitLog/FitLog/Views/HistoryView.swift:212

UI-REVIEW-RESULT v1
verdict: MINOR DRIFT
violation: G | copy | FitLog/FitLog/Views/HistoryView.swift:212 | Shows "lifts" as a count word
END UI-REVIEW-RESULT
EOF

cat > "$d/bad-17-wrong-kind.txt" <<'EOF'
❌ [G] Terminology — FitLog/FitLog/Views/HistoryView.swift:212

UI-REVIEW-RESULT v1
verdict: MINOR DRIFT
violation: G | cosmetic | FitLog/FitLog/Views/HistoryView.swift:212 | Terminology | Shows "lifts" as a count word
END UI-REVIEW-RESULT
EOF

cat > "$d/bad-18-unknown-verdict-word.txt" <<'EOF'
✅ [A] Load notation — fine.

UI-REVIEW-RESULT v1
verdict: PASS
END UI-REVIEW-RESULT
EOF

cat > "$d/bad-19-two-verdict-lines.txt" <<'EOF'
✅ [A] Load notation — fine.

UI-REVIEW-RESULT v1
verdict: CONSISTENT
verdict: CONSISTENT
END UI-REVIEW-RESULT
EOF

cat > "$d/bad-20-opened-path-missing.txt" <<'EOF'
✅ [H] Analytics — fine.

UI-REVIEW-RESULT v1
verdict: CONSISTENT
opened: @NOSHOT@
END UI-REVIEW-RESULT
EOF

cat > "$d/bad-21-opened-path-twice.txt" <<'EOF'
✅ [H] Analytics — fine.

UI-REVIEW-RESULT v1
verdict: CONSISTENT
opened: @SHOT@
opened: @SHOT@
END UI-REVIEW-RESULT
EOF

cat > "$d/good-08-fence-opened-above-never-closed.txt" <<'EOF'
✅ [A] Load notation — fine.

```
UI-REVIEW-RESULT v1
verdict: CONSISTENT
END UI-REVIEW-RESULT
EOF

cat > "$d/good-09-finding-in-code-box-above-unfenced-block.txt" <<'EOF'
```
❌ [A] Load notation — FitLog/FitLog/Views/HistoryView.swift:212
   Formats load inline as "\(kg) kg" instead of SetFormatting.loadLabel.
```

UI-REVIEW-RESULT v1
verdict: VIOLATIONS FOUND
violation: A | behavioral | FitLog/FitLog/Views/HistoryView.swift:212 | A1 | Load formatted inline, assisted minus lost
END UI-REVIEW-RESULT
EOF

cat > "$d/good-10-two-findings-in-two-code-boxes.txt" <<'EOF'
```
❌ [A] Load notation — FitLog/FitLog/Views/HistoryView.swift:212
   Formats load inline.
```

```
❌ [G] Terminology — FitLog/FitLog/Views/TodayView.swift:40
   Shows "lift".
```

UI-REVIEW-RESULT v1
verdict: VIOLATIONS FOUND
violation: A | behavioral | FitLog/FitLog/Views/HistoryView.swift:212 | A1 | Load formatted inline
violation: G | copy | FitLog/FitLog/Views/TodayView.swift:40 | Terminology | Shows "lift" as a count word
END UI-REVIEW-RESULT
EOF

cat > "$d/good-11-violation-on-a-screenshot-no-line.txt" <<'EOF'
❌ [H] Analytics — @SHOT@
   The caption is missing in the rendered chart.

UI-REVIEW-RESULT v1
verdict: VIOLATIONS FOUND
violation: H | behavioral | @SHOT@ | AN23 | Caption "Lower = closer to failure" missing in the picture
opened: @SHOT@
END UI-REVIEW-RESULT
EOF

cat > "$d/good-12-unclear-on-a-screenshot-no-line.txt" <<'EOF'
❓ UNCLEAR [H] — @SHOT@
   Does AN6 cover the empty state in this picture?

UI-REVIEW-RESULT v1
verdict: CONSISTENT
unclear: H | @SHOT@ | AN6 | Does AN6 cover the empty state shown here?
opened: @SHOT@
END UI-REVIEW-RESULT
EOF

cat > "$d/bad-23-cross-in-code-box-without-violation-line.txt" <<'EOF'
```
❌ [A] Load notation — FitLog/FitLog/Views/HistoryView.swift:212
   Formats load inline.
```

UI-REVIEW-RESULT v1
verdict: CONSISTENT
END UI-REVIEW-RESULT
EOF

cat > "$d/bad-26-non-marker-text-after-end.txt" <<'EOF'
✅ [A] Load notation — fine.

```
UI-REVIEW-RESULT v1
verdict: CONSISTENT
END UI-REVIEW-RESULT
``` end of report
EOF

cat > "$d/bad-27-violation-empty-third-field.txt" <<'EOF'
❌ [G] Terminology — FitLog/FitLog/Views/HistoryView.swift:212

UI-REVIEW-RESULT v1
verdict: MINOR DRIFT
violation: G | copy |  | Terminology | Shows "lifts" as a count word
END UI-REVIEW-RESULT
EOF
}

result_key() { "$GREP" -e "^$2=" "$1" 2>/dev/null | head -1 | sed "s/^$2=//"; }

self_test() {
  local tmp shot noshot f name out rc good_n=0 good_ok=0 bad_n=0 bad_ok=0 res sp since
  if ! tmp="$(mktemp -d "${TMPDIR:-/tmp}/fitlog-ui-review-selftest.XXXXXX")"; then
    echo "self-test: cannot make a temp folder"; exit 1
  fi
  trap 'rm -rf "$tmp"' EXIT
  # A real screenshot of this repo for the `opened:` samples: --check looks paths up in the real tree.
  shot="$(cd "$REPO_ROOT" && find screenshots -type f -name '*.png' 2>/dev/null | sort | head -1)"
  if [ -z "$shot" ]; then echo "self-test: no screenshots/**/*.png in the repo to test opened: against"; exit 1; fi
  noshot="$(dirname "$shot")/fitlog-selftest-no-such-file-dark.png"
  [ ! -e "$REPO_ROOT/$noshot" ] || { echo "self-test: $noshot unexpectedly exists"; exit 1; }

  write_samples "$tmp/raw"
  mkdir -p "$tmp/s"
  for f in "$tmp"/raw/*.txt; do
    sed -e "s|@SHOT@|$shot|g" -e "s|@NOSHOT@|$noshot|g" "$f" > "$tmp/s/$(basename "$f")"
  done
  sed 's/$/'$'\r''/' "$tmp/s/good-01-consistent-no-violation.txt" > "$tmp/s/bad-22-crlf-line-ends.txt"

  ok()   { echo "  ok   $1"; }
  fail() { echo "  FAIL $1"; }
  reasons() { "$GREP" '^reason=' "$1" 2>/dev/null | head -2 | sed 's/^reason=//' | paste -sd ';' -; }

  for f in "$tmp"/s/good-*.txt; do
    name="$(basename "$f" .txt)"; res="${f%.txt}.result"; good_n=$((good_n + 1))
    "$SELF" --check "$f" >/dev/null 2>&1; rc=$?
    if [ "$rc" -eq 0 ] && [ "$(result_key "$res" status)" = valid ]; then
      good_ok=$((good_ok + 1)); ok "$name: accepted (ui_verdict=$(result_key "$res" ui_verdict))"
    else fail "$name: rejected (exit $rc) — $(reasons "$res")"; fi
  done
  for f in "$tmp"/s/bad-*.txt; do
    name="$(basename "$f" .txt)"; res="${f%.txt}.result"; bad_n=$((bad_n + 1))
    "$SELF" --check "$f" >/dev/null 2>&1; rc=$?
    if [ "$rc" -eq 1 ] && [ "$(result_key "$res" status)" = invalid ]; then
      bad_ok=$((bad_ok + 1)); ok "$name: rejected — $(reasons "$res")"
    else fail "$name: accepted (exit $rc)"; fi
  done

  # A report path that holds a space.
  good_n=$((good_n + 1))
  sp="$tmp/with space"; mkdir -p "$sp"
  cp "$tmp/s/good-02-one-copy-minor-drift.txt" "$sp/fitlog-ui-review.gate 1.txt"
  "$SELF" --check "$sp/fitlog-ui-review.gate 1.txt" >/dev/null 2>&1; rc=$?
  if [ "$rc" -eq 0 ] && [ "$(result_key "$sp/fitlog-ui-review.gate 1.result" status)" = valid ]; then
    good_ok=$((good_ok + 1)); ok "good-06-path-with-a-space: accepted, result beside it"
  else fail "good-06-path-with-a-space: exit $rc"; fi

  # --since with a file written after it.
  good_n=$((good_n + 1))
  since=$(( $(date +%s) - 60 ))
  cp "$tmp/s/good-01-consistent-no-violation.txt" "$tmp/since-ok.txt"
  "$SELF" --check "$tmp/since-ok.txt" --since "$since" >/dev/null 2>&1; rc=$?
  if [ "$rc" -eq 0 ] && [ "$(result_key "$tmp/since-ok.result" since)" = "$since" ]; then
    good_ok=$((good_ok + 1)); ok "good-07-since-before-the-file: accepted"
  else fail "good-07-since-before-the-file: exit $rc — $(reasons "$tmp/since-ok.result")"; fi

  # --since later than the file's modification time.
  bad_n=$((bad_n + 1))
  since=$(( $(date +%s) + 3600 ))
  cp "$tmp/s/good-01-consistent-no-violation.txt" "$tmp/since-late.txt"
  "$SELF" --check "$tmp/since-late.txt" --since "$since" >/dev/null 2>&1; rc=$?
  if [ "$rc" -eq 1 ] && "$GREP" -q '^reason=the report is older than this gate' "$tmp/since-late.result"; then
    bad_ok=$((bad_ok + 1)); ok "bad-24-since-after-the-file: rejected — the report is older than this gate"
  else fail "bad-24-since-after-the-file: exit $rc"; fi

  # A missing file: exit 3, no result written.
  bad_n=$((bad_n + 1))
  "$SELF" --check "$tmp/missing.txt" >/dev/null 2>&1; rc=$?
  if [ "$rc" -eq 3 ] && [ ! -e "$tmp/missing.result" ]; then
    bad_ok=$((bad_ok + 1)); ok "bad-25-missing-file: exit 3, no result written"
  else fail "bad-25-missing-file: exit $rc; result written: $([ -e "$tmp/missing.result" ] && echo yes || echo no)"; fi

  echo "self-test: good $good_ok/$good_n accepted, bad $bad_ok/$bad_n rejected"
  [ "$good_ok" -eq "$good_n" ] && [ "$bad_ok" -eq "$bad_n" ] && exit 0
  exit 1
}

# ------------------------------------------------------------------------------------------------- MAIN
usage() { echo "usage: $0 --check <report file> [--since <epoch>] | --self-test" >&2; exit 3; }
case "${1:-}" in
  --check)
    [ -n "${2:-}" ] || usage
    if [ -n "${3:-}" ]; then
      [ "$3" = "--since" ] || usage
      case "${4:-}" in ''|*[!0-9]*) usage ;; esac
      [ -z "${5:-}" ] || usage
      check_mode "$2" "$4"
    fi
    check_mode "$2" "" ;;
  --self-test) self_test ;;
  *) usage ;;
esac
