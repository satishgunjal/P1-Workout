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
#     screenshot has none); every `opened:` path is an existing screenshots/…/*.png (.png in any letter
#     case), listed once; and, with --since,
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
#   * COVERAGE IS A FLOOR (operator decisions, 2026-11-16 — R4 part 5, slice B). The screenshots a gate
#     REQUIRES the reviewer to open are computed here, from git, never chosen by the reviewer: every
#     screenshots/…/*.png (.png in any letter case) that is new or changed in the tree against HEAD —
#     nothing else (the changed set is defined at REQ_AWK). A changed rule
#     doc requires no screenshot: when a slice changes a screen its screenshots are retaken, and git shows
#     which differ. That a changed screen really had its screenshots retaken is checked elsewhere (the
#     feature file, the Runner, the phone test), not here. A change to a GENERAL-rule file (CLAUDE.md,
#     .claude/agents/ui-reviewer.md, docs/data-model.md) requires nothing and sets sweep_due=yes — a full
#     screenshot sweep is a separate job, not part of the gate. It is a floor, not a scope: the reviewer
#     still reviews every screen's code on every run. It CANNOT prove an `opened:` line matches a real
#     Read call — the manual gate cannot see tool records; the reviewer's own word is all it checks.
#     WHY: in eight gates on 2026-11-15 the reviewer opened 3 to 18 of 122 screenshots ((em), (it), (or),
#     (ow)).
#   * LETTER CASE: a required path and an `opened:` path are compared EXACTLY. An `opened:` line that
#     differs from the tree's path only by case does not count toward the floor (the report is not valid:
#     "required screenshot not opened"), even though on macOS's case-insensitive disk its existence check
#     passes.
#   * A repo with no commit yet is a tool error (exit 3): with no HEAD, "new or changed against HEAD" has
#     no answer. A changed path under screenshots/ that holds a line break is a tool error (it cannot be
#     listed one per line); a tab in a path is carried as is.
#
# Usage — three ways in:
#   --check <file> [--since <epoch>] [--coverage]
#                                      Check <file>; write the result BESIDE it (X.txt → X.result; a name
#                                      not ending in .txt gets .result appended) and print it. Exit 0
#                                      valid, 1 not valid, 3 tool error. A missing or unreadable file is
#                                      exit 3 and writes no result. With --since, a file modified before
#                                      <epoch> is not valid ("the report is older than this gate"). With
#                                      --coverage, the required set is computed at check time and the
#                                      report is not valid unless every required screenshot has an
#                                      `opened:` line; a required set that cannot be computed (not a git
#                                      repo, no HEAD, git failing) is exit 3.
#   --required                         Print the required set: one `required: <path> | new or changed` line
#                                      per screenshot, sorted; then required_count=, sweep_due=yes|no and one
#                                      sweep_reason=<path> per general-rule file that changed. Exit 0; exit
#                                      3 (status=tool-error and reason= lines) on a tool error.
#   --self-test                        Every sample through the real code paths, in a temp folder of its
#                                      own: the report samples through --check here; the coverage samples
#                                      through --required and --check --coverage of a COPY of this script
#                                      placed in small git repos it builds in that folder. Exit 0 only when
#                                      every good sample is accepted and every bad one rejected.
#
# The repo root is the folder above this script's own folder (scripts/..). --required and --coverage also
# require that folder to be the top of a git work tree. That is how the self-test points the script at a
# repo of its own: it copies the script into <temp repo>/scripts/, so the copy's root is that repo.
#
# The result is written as status=tool-error first and then replaced, so a crash part-way never leaves a
# stale pass. Its keys, one key=value per line: status (valid | invalid | tool-error), ui_verdict (only
# when valid), stated_verdict, violations, unclear, coverage_notes, opened, cross_lines, question_lines,
# with --coverage required, required_opened and sweep_due; report, report_mtime, since (when given),
# checked_at; then one reason= per problem, and one violation_line=, unclear_line= and
# coverage_note_line= per such block line, verbatim — so the gate lists findings from the CHECKED file,
# not from the reply; with --coverage, then one required_missing_line= per required screenshot not
# opened and one sweep_reason= per general-rule file that changed.
#
# It writes only the result beside the report it checks, and its self-test's temp folder. Its git commands
# are rev-parse and one `git --no-optional-locks status` (see req_compute). What is PROVED, by the self-test
# sample c-good-19: in a fixture repo with a modified, a staged, an untracked and a touched-but-unchanged
# file, `--required` and `--check --coverage` leave `.git/index` with the same size, modification time (to
# the nanosecond), inode and checksum. Nothing else about the index is claimed.
# macOS /bin/bash 3.2: no bash-4 features. awk and grep are pinned (verify-fitlog: the shell's grep here is
# a function resolving to ugrep).

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SELF="$SCRIPT_DIR/$(basename "$0")"
AWK=/usr/bin/awk
GREP=/usr/bin/grep
REQ_LIST=""; REQ_SWEEP=""; REQ_ERR=""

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
# With -v coverage=1: every path in ENVIRON["UIR_REQUIRED"] (one per line, computed by the script from
# git) must have an `opened:` line; each one missing is a reason.
function docov(   k, n, Q) {
  n = split(ENVIRON["UIR_REQUIRED"], Q, "\n")
  for (k = 1; k <= n; k++) {
    if (Q[k] == "") continue
    nreq++
    if (Q[k] in SEEN) ropen++
    else { nmiss++; MISS[nmiss] = Q[k]; reason("required screenshot not opened: " Q[k]) }
  }
}
function emit(   k) {
  if (coverage) docov()
  print "status=" (nr ? "invalid" : "valid")
  if (!nr) print "ui_verdict=" computed
  if (stated != "") print "stated_verdict=" stated
  print "violations=" vio + 0
  print "unclear=" unc + 0
  print "coverage_notes=" cov + 0
  print "opened=" op + 0
  print "cross_lines=" xc + 0
  print "question_lines=" qc + 0
  if (coverage) { print "required=" nreq + 0; print "required_opened=" ropen + 0 }
  for (k = 1; k <= nr; k++) print "reason=" R[k]
  for (k = 1; k <= vio; k++) print "violation_line=" V[k]
  for (k = 1; k <= unc; k++) print "unclear_line=" U[k]
  for (k = 1; k <= cov; k++) print "coverage_note_line=" C[k]
  for (k = 1; k <= nmiss; k++) print "required_missing_line=" MISS[k]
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
      if (pth !~ /^screenshots\// || tolower(pth) !~ /\.png$/ || pth ~ /(^|\/)\.\.(\/|$)/) {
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

# ---------------------------------------------------------------------------------------------------------
# THE REQUIRED SET. Gets git's status records from the environment (UIR_STATUS: `git status --porcelain=v1
# -z` with each NUL turned into a line break and each line break inside a path into \002), one record per
# line: two status letters (index, worktree), a space, the path; a rename or copy record is followed by
# the OLD path as a record of its own. THE CHANGED SET: every untracked record (`??`), and every record
# whose index or worktree letter is A, C, M, R or T (the NEW path of a rename or copy) — except a path whose
# final state is deleted (a D in the worktree column, or `D ` in the index with nothing in the worktree).
# Prints "R <path>" per existing screenshots/…/*.png (any letter case) in it, "S <path>" per general-rule
# file in it, and "E <msg>" per problem. A BEGIN-only program: it reads no input.
REQ_AWK='
function general(p) { return p == "CLAUDE.md" || p == ".claude/agents/ui-reviewer.md" || p == "docs/data-model.md" }
function exists(p,   f, r, junk) { f = root "/" p; r = (getline junk < f); close(f); return r >= 0 }
function letter(c) { return c != " " && index("ACMRT", c) > 0 }
BEGIN {
  n = split(ENVIRON["UIR_STATUS"], A, "\n")
  for (i = 1; i <= n; i++) {
    rec = A[i]
    if (rec == "") continue
    if (length(rec) < 4 || substr(rec, 3, 1) != " ") { print "E git status gave a record this script cannot read: \"" substr(rec, 1, 60) "\""; continue }
    x = substr(rec, 1, 1); y = substr(rec, 2, 1); p = substr(rec, 4)
    if (x == "R" || x == "C" || y == "R" || y == "C") i++
    if (x == "?" && y == "?") take = 1
    else if (y == "D" || (x == "D" && y == " ")) take = 0
    else take = letter(x) || letter(y)
    if (!take || (p in DONE)) continue
    DONE[p] = 1
    if (general(p)) print "S " p
    if (substr(p, 1, 12) == "screenshots/" && tolower(p) ~ /\.png$/) {
      if (index(p, "\002")) { print "E a changed path under screenshots/ holds a line break: \"" substr(p, 1, 60) "\""; continue }
      if (exists(p)) print "R " p
    }
  }
}'

# req_compute — sets REQ_LIST (the required screenshots, sorted, one per line), REQ_SWEEP (general-rule
# files that changed, sorted) and REQ_ERR (one message per line). Returns 0, or 3 on a tool error. The
# changed set comes from ONE read-only command: `git --no-optional-locks status` (no optional lock, so no
# index refresh is written), with `core.fsmonitor=false` (no fsmonitor hook runs) and
# `--ignore-submodules=all` (no git run inside a submodule).
req_compute() {
  local top here there status out
  REQ_LIST=""; REQ_SWEEP=""; REQ_ERR=""
  if ! top="$(git --no-optional-locks -C "$REPO_ROOT" rev-parse --show-toplevel 2>/dev/null)" || [ -z "$top" ]; then
    REQ_ERR="$REPO_ROOT is not inside a git work tree"; return 3
  fi
  here="$(cd "$REPO_ROOT" && pwd -P)"; there="$(cd "$top" && pwd -P)"
  if [ "$here" != "$there" ]; then REQ_ERR="$REPO_ROOT is not the top of its git work tree ($top)"; return 3; fi
  if ! git --no-optional-locks -C "$REPO_ROOT" rev-parse -q --verify HEAD >/dev/null 2>&1; then
    REQ_ERR="the repository has no HEAD commit, so nothing is new or changed against HEAD"; return 3
  fi
  if ! status="$(set -o pipefail; git --no-optional-locks -C "$REPO_ROOT" -c core.fsmonitor=false \
      status --porcelain=v1 -z --untracked-files=all --ignore-submodules=all 2>/dev/null | tr '\n\000' '\002\n')"; then
    REQ_ERR="git status failed"; return 3
  fi
  if ! out="$(UIR_STATUS="$status" "$AWK" -v root="$REPO_ROOT" "$REQ_AWK" 2>&1)"; then
    REQ_ERR="awk failed: $(printf '%s' "$out" | head -1)"; return 3
  fi
  REQ_ERR="$(printf '%s\n' "$out" | sed -n 's/^E //p')"
  [ -z "$REQ_ERR" ] || return 3
  REQ_LIST="$(printf '%s\n' "$out" | sed -n 's/^R //p' | LC_ALL=C sort)"
  REQ_SWEEP="$(printf '%s\n' "$out" | sed -n 's/^S //p' | LC_ALL=C sort)"
  return 0
}

# sweep_lines — sweep_due= and one sweep_reason= per general-rule file that changed (after req_compute).
sweep_lines() {
  if [ -n "$REQ_SWEEP" ]; then
    echo "sweep_due=yes"
    printf '%s\n' "$REQ_SWEEP" | sed 's/^/sweep_reason=/'
  else
    echo "sweep_due=no"
  fi
}

# required_mode — the --required way in.
required_mode() {
  local n=0 p
  if ! req_compute; then
    echo "status=tool-error"
    printf '%s\n' "$REQ_ERR" | sed 's/^/reason=/'
    exit 3
  fi
  if [ -n "$REQ_LIST" ]; then
    while IFS= read -r p; do
      echo "required: $p | new or changed"; n=$((n + 1))
    done <<EOF
$REQ_LIST
EOF
  fi
  echo "required_count=$n"
  sweep_lines
  exit 0
}

# write_result <result path> <lines> <report> <mtime> <since> — temp file, then move.
write_result() {
  local res="$1" chk="$2" rep="$3" mt="$4" since="$5" tmp
  tmp="$(mktemp "$res.tmp.XXXXXX")" || return 1
  {
    printf '%s\n' "$chk" | "$GREP" -v -e '^reason=' -e '^violation_line=' -e '^unclear_line=' -e '^coverage_note_line=' \
      -e '^required_missing_line=' -e '^sweep_reason='
    echo "report=$rep"
    echo "report_mtime=$mt"
    if [ -n "$since" ]; then echo "since=$since"; fi
    echo "checked_at=$(date +%s)"
    printf '%s\n' "$chk" | "$GREP" -e '^reason='
    printf '%s\n' "$chk" | "$GREP" -e '^violation_line='
    printf '%s\n' "$chk" | "$GREP" -e '^unclear_line='
    printf '%s\n' "$chk" | "$GREP" -e '^coverage_note_line='
    printf '%s\n' "$chk" | "$GREP" -e '^required_missing_line='
    printf '%s\n' "$chk" | "$GREP" -e '^sweep_reason='
  } > "$tmp"
  mv -f "$tmp" "$res"
}

# check_mode <file> <since or empty> <coverage: 1 or empty> — exits 0 valid, 1 not valid, 3 tool error.
check_mode() {
  local f="$1" since="$2" coverage="$3" res mt chk rc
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
  if [ -n "$coverage" ] && ! req_compute; then
    write_result "$res" "$(echo 'status=tool-error'; printf '%s\n' "$REQ_ERR" | sed 's/^/reason=/')" "$f" "$mt" "$since"
    cat "$res"; exit 3
  fi
  if chk="$(UIR_REQUIRED="$REQ_LIST" "$AWK" -v root="$REPO_ROOT" -v coverage="${coverage:-0}" "$CHECK_AWK" "$f" 2>&1)"; then
    case "$chk" in status=valid*) rc=0 ;; status=invalid*) rc=1 ;; *) rc=3 ;; esac
  else
    chk="$(printf 'status=tool-error\nreason=awk failed: %s' "$(printf '%s' "$chk" | head -1)")"; rc=3
  fi
  if [ -n "$coverage" ]; then chk="$chk"$'\n'"$(sweep_lines)"; fi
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

# ---- coverage samples: small git repos of the self-test's own (git config isolated by self_test) ----
# sgit <repo> <git args…> — git in a self-test repo, quiet, with a throwaway identity and no hooks.
sgit() {
  local r="$1"; shift
  git -C "$r" -c user.name=fitlog-selftest -c user.email=selftest@example.invalid -c commit.gpgsign=false \
    -c core.hooksPath=/dev/null "$@" >/dev/null 2>&1
}

# mkrepo <dir> [nogit] — three screenshot folders (one PNG path holds spaces), rule docs under docs/features/,
# the three general-rule files, and a COPY of this script in scripts/ — so the copy's repo root is <dir>.
# Committed once unless "nogit".
mkrepo() {
  local r="$1"
  mkdir -p "$r/scripts" "$r/screenshots/alpha" "$r/screenshots/beta" "$r/screenshots/gamma" \
    "$r/docs/features" "$r/.claude/agents" || return 1
  cp "$SELF" "$r/scripts/check-ui-review.sh" || return 1
  printf 'png alpha 01\n' > "$r/screenshots/alpha/alpha-01-one-dark.png"
  printf 'png alpha 02\n' > "$r/screenshots/alpha/alpha-02-two-dark.png"
  printf 'png beta 01\n'  > "$r/screenshots/beta/beta-01-one-dark.png"
  printf 'png gamma 01\n' > "$r/screenshots/gamma/gamma-01-with space-dark.png"
  printf 'notes\n'        > "$r/screenshots/gamma/README.md"
  for d in docs/features/alpha.md docs/features/beta.md CLAUDE.md docs/data-model.md .claude/agents/ui-reviewer.md; do
    printf 'rules of %s\n' "$d" > "$r/$d"
  done
  [ "${2:-}" = nogit ] && return 0
  sgit "$r" init -q && sgit "$r" add -A && sgit "$r" commit -q -m base
}

# cov_report <file> <opened path>… — a valid CONSISTENT report opening exactly the paths given.
cov_report() {
  local f="$1" p; shift
  {
    echo "✅ [A] Load notation — fine."
    echo
    echo "UI-REVIEW-RESULT v1"
    echo "verdict: CONSISTENT"
    for p in "$@"; do echo "opened: $p"; done
    echo "END UI-REVIEW-RESULT"
  } > "$f"
}

self_test() {
  local tmp shot noshot f name out rc good_n=0 good_ok=0 bad_n=0 bad_ok=0 res sp since
  if ! tmp="$(mktemp -d "${TMPDIR:-/tmp}/fitlog-ui-review-selftest.XXXXXX")"; then
    echo "self-test: cannot make a temp folder"; exit 1
  fi
  trap 'rm -rf "$tmp"' EXIT
  # The coverage samples' git runs only in repos under $tmp: no inherited repo pointer, no user or system
  # git config (an ignore rule or hook there would change the samples), and no search above $tmp.
  unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES \
    GIT_TEMPLATE_DIR GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_CEILING_DIRECTORIES="$tmp"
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

  # ---- COVERAGE: --required and --check --coverage, through a copy of this script in repos of its own.
  local cov r out A1 A2 B1 G1 rep i0 i1 T
  cov="$tmp/cov"; mkdir -p "$cov/reports"
  A1=screenshots/alpha/alpha-01-one-dark.png; A2=screenshots/alpha/alpha-02-two-dark.png
  B1=screenshots/beta/beta-01-one-dark.png;   G1="screenshots/gamma/gamma-01-with space-dark.png"

  # req_case <name> <repo> <sweep_due> [<expected required: line>…] — --required exits 0 with exactly
  # these required: lines, a matching required_count and this sweep_due.
  req_case() {
    local name="$1" r="$2" sweep="$3" o rc w g n
    shift 3
    good_n=$((good_n + 1))
    o="$cov/$name.out"
    "$r/scripts/check-ui-review.sh" --required > "$o" 2>&1; rc=$?
    w=""; n=0
    for g in "$@"; do w="$w$g"$'\n'; n=$((n + 1)); done
    g="$("$GREP" -e '^required: ' "$o")"
    [ -z "$g" ] || g="$g"$'\n'
    if [ "$rc" -eq 0 ] && [ "$g" = "$w" ] && [ "$(result_key "$o" required_count)" = "$n" ] \
       && [ "$(result_key "$o" sweep_due)" = "$sweep" ]; then
      good_ok=$((good_ok + 1)); ok "$name: $n required, sweep_due=$sweep"
    else
      fail "$name: exit $rc — got: $(paste -sd '|' - < "$o")"
    fi
  }

  r="$cov/r01"; mkrepo "$r" || { echo "self-test: cannot build a git repo in $r"; exit 1; }
  req_case c-good-01-nothing-changed "$r" no

  r="$cov/r02"; mkrepo "$r"; printf 'changed\n' >> "$r/$A1"
  req_case c-good-02-modified-png "$r" no "required: $A1 | new or changed"

  r="$cov/r03"; mkrepo "$r"; printf 'new\n' > "$r/screenshots/beta/beta-02-new-dark.png"
  req_case c-good-03-untracked-new-png "$r" no "required: screenshots/beta/beta-02-new-dark.png | new or changed"

  r="$cov/r04"; mkrepo "$r"; printf 'new\n' > "$r/screenshots/gamma/gamma-02-staged-dark.png"
  sgit "$r" add -- screenshots/gamma/gamma-02-staged-dark.png
  req_case c-good-04-staged-new-png "$r" no "required: screenshots/gamma/gamma-02-staged-dark.png | new or changed"

  r="$cov/r05"; mkrepo "$r"; sgit "$r" mv -- "$A2" screenshots/alpha/alpha-02-renamed-dark.png
  req_case c-good-05-renamed-png-new-path "$r" no "required: screenshots/alpha/alpha-02-renamed-dark.png | new or changed"

  r="$cov/r06"; mkrepo "$r"; rm -f "$r/$A2"
  req_case c-good-06-deleted-png-not-required "$r" no

  r="$cov/r07"; mkrepo "$r"; printf 'changed\n' >> "$r/$G1"
  req_case c-good-07-png-path-with-spaces "$r" no "required: $G1 | new or changed"

  r="$cov/r08"; mkrepo "$r"; mkdir -p "$r/screenshots/delta"; printf 'png\n' > "$r/screenshots/delta/delta-01-x-dark.png"
  req_case c-good-08-png-in-a-new-folder "$r" no "required: screenshots/delta/delta-01-x-dark.png | new or changed"

  r="$cov/r09"; mkrepo "$r"; printf 'changed\n' >> "$r/CLAUDE.md"
  out="$good_ok"
  req_case c-good-09-general-rules-changed-none-required "$r" yes
  if [ "$good_ok" -gt "$out" ] && ! "$GREP" -q -x -e 'sweep_reason=CLAUDE.md' "$cov/c-good-09-general-rules-changed-none-required.out"; then
    good_ok=$((good_ok - 1)); fail "c-good-09-general-rules-changed-none-required: no sweep_reason=CLAUDE.md line"
  fi

  r="$cov/r10"; mkrepo "$r"; printf 'changed\n' >> "$r/docs/features/beta.md"
  req_case c-good-10-rule-doc-changed-none-required "$r" no

  # --check, on a tree with three modified screenshots.
  r="$cov/r11"; mkrepo "$r"; printf 'changed\n' >> "$r/$A1"; printf 'changed\n' >> "$r/$A2"; printf 'changed\n' >> "$r/$B1"
  good_n=$((good_n + 1)); rep="$cov/reports/c-good-11.txt"
  cov_report "$rep" "$A1" "$A2" "$B1"
  "$r/scripts/check-ui-review.sh" --check "$rep" --coverage >/dev/null 2>&1; rc=$?
  if [ "$rc" -eq 0 ] && [ "$(result_key "${rep%.txt}.result" status)" = valid ] \
     && [ "$(result_key "${rep%.txt}.result" required)" = 3 ] && [ "$(result_key "${rep%.txt}.result" required_opened)" = 3 ]; then
    good_ok=$((good_ok + 1)); ok "c-good-11-report-opens-every-required: accepted, required_opened=3 of 3"
  else fail "c-good-11-report-opens-every-required: exit $rc — $(reasons "${rep%.txt}.result")"; fi

  good_n=$((good_n + 1)); rep="$cov/reports/c-good-12.txt"
  cov_report "$rep" "$A1"
  "$r/scripts/check-ui-review.sh" --check "$rep" >/dev/null 2>&1; rc=$?
  if [ "$rc" -eq 0 ] && [ "$(result_key "${rep%.txt}.result" status)" = valid ] \
     && ! "$GREP" -q -e '^required=' -e '^required_opened=' -e '^required_missing_line=' -e '^sweep_due=' -e '^sweep_reason=' "${rep%.txt}.result"; then
    good_ok=$((good_ok + 1)); ok "c-good-12-check-without-coverage: accepted, no coverage keys"
  else fail "c-good-12-check-without-coverage: exit $rc — $(paste -sd '|' - < "${rep%.txt}.result")"; fi

  bad_n=$((bad_n + 1)); rep="$cov/reports/c-bad-01.txt"
  cov_report "$rep" "$A1" "$B1"
  "$r/scripts/check-ui-review.sh" --check "$rep" --coverage >/dev/null 2>&1; rc=$?
  if [ "$rc" -eq 1 ] && "$GREP" -q -x -F -e "reason=required screenshot not opened: $A2" "${rep%.txt}.result" \
     && "$GREP" -q -x -F -e "required_missing_line=$A2" "${rep%.txt}.result"; then
    bad_ok=$((bad_ok + 1)); ok "c-bad-01-report-misses-a-required-screenshot: rejected — required screenshot not opened: $A2"
  else fail "c-bad-01-report-misses-a-required-screenshot: exit $rc"; fi

  r="$cov/r12"; mkrepo "$r" nogit
  bad_n=$((bad_n + 1)); rep="$cov/reports/c-bad-02.txt"
  cov_report "$rep"
  "$r/scripts/check-ui-review.sh" --check "$rep" --coverage >/dev/null 2>&1; rc=$?
  if [ "$rc" -eq 3 ] && [ "$(result_key "${rep%.txt}.result" status)" = tool-error ]; then
    bad_ok=$((bad_ok + 1)); ok "c-bad-02-coverage-outside-a-git-repo: exit 3 — $(reasons "${rep%.txt}.result")"
  else fail "c-bad-02-coverage-outside-a-git-repo: exit $rc"; fi

  r="$cov/r13"; mkrepo "$r"; printf 'new\n' > "$r/screenshots/beta/beta-02-staged-dark.png"
  sgit "$r" add -- screenshots/beta/beta-02-staged-dark.png "$A1"
  printf 'edited again\n' >> "$r/screenshots/beta/beta-02-staged-dark.png"
  printf 'changed\n' >> "$r/$A1"; sgit "$r" add -- "$A1"; printf 'edited again\n' >> "$r/$A1"
  req_case c-good-13-staged-then-edited-again "$r" no "required: $A1 | new or changed" \
    "required: screenshots/beta/beta-02-staged-dark.png | new or changed"

  r="$cov/r14"; mkrepo "$r"; rm -f "$r/$B1"; ln -s ../alpha/alpha-01-one-dark.png "$r/$B1"
  req_case c-good-14-type-change-png-to-symlink "$r" no "required: $B1 | new or changed"

  T="$(printf 'screenshots/beta/beta-03-with\ttab-dark.png')"
  r="$cov/r15"; mkrepo "$r"; printf 'new\n' > "$r/$T"
  req_case c-good-15-png-path-with-a-tab "$r" no "required: $T | new or changed"

  r="$cov/r16"; mkrepo "$r"; printf 'changed\n' >> "$r/docs/data-model.md"; printf 'changed\n' >> "$r/.claude/agents/ui-reviewer.md"
  out="$good_ok"
  req_case c-good-16-data-model-and-ui-reviewer-are-sweep-files "$r" yes
  if [ "$good_ok" -gt "$out" ] && [ "$("$GREP" -e '^sweep_reason=' "$cov/c-good-16-data-model-and-ui-reviewer-are-sweep-files.out" | paste -sd ' ' -)" \
       != "sweep_reason=.claude/agents/ui-reviewer.md sweep_reason=docs/data-model.md" ]; then
    good_ok=$((good_ok - 1)); fail "c-good-16-data-model-and-ui-reviewer-are-sweep-files: sweep_reason lines wrong"
  fi

  r="$cov/r17"; mkrepo "$r"; printf 'new\n' > "$r/screenshots/beta/beta-04-upper-dark.PNG"
  req_case c-good-17-uppercase-png-suffix "$r" no "required: screenshots/beta/beta-04-upper-dark.PNG | new or changed"

  r="$cov/r18"; mkrepo "$r"; sgit "$r" mv -- "$B1" screenshots/gamma/beta-01-moved-dark.png
  req_case c-good-18-renamed-across-folders-new-path "$r" no "required: screenshots/gamma/beta-01-moved-dark.png | new or changed"

  # The index is not written: a modified, a staged, an untracked and a touched-but-unchanged file (a stale
  # stat that a refresh would rewrite); .git/index's size, mtime (ns), inode and checksum must not change.
  r="$cov/r19"; mkrepo "$r"; sleep 1
  printf 'changed\n' >> "$r/$A1"; printf 'new\n' > "$r/screenshots/beta/beta-02-staged-dark.png"
  sgit "$r" add -- screenshots/beta/beta-02-staged-dark.png
  printf 'new\n' > "$r/screenshots/gamma/gamma-02-untracked-dark.png"; touch "$r/$A2" "$r/docs/features/alpha.md"
  good_n=$((good_n + 1)); rep="$cov/reports/c-good-19.txt"
  cov_report "$rep" "$A1" screenshots/beta/beta-02-staged-dark.png screenshots/gamma/gamma-02-untracked-dark.png
  i0="$(stat -f '%z %Fm %i' "$r/.git/index") $(cksum < "$r/.git/index")"
  "$r/scripts/check-ui-review.sh" --required > "$cov/c-good-19.out" 2>&1; rc=$?
  "$r/scripts/check-ui-review.sh" --check "$rep" --coverage >/dev/null 2>&1; out=$?
  i1="$(stat -f '%z %Fm %i' "$r/.git/index") $(cksum < "$r/.git/index")"
  if [ "$rc" -eq 0 ] && [ "$out" -eq 0 ] && [ "$(result_key "$cov/c-good-19.out" required_count)" = 3 ] && [ "$i0" = "$i1" ]; then
    good_ok=$((good_ok + 1)); ok "c-good-19-index-not-written: .git/index unchanged (size, mtime, inode, checksum)"
  else fail "c-good-19-index-not-written: --required exit $rc, --check exit $out; index before: $i0; after: $i1"; fi

  r="$cov/r20"; mkrepo "$r"; printf 'changed\n' >> "$r/$A1"
  bad_n=$((bad_n + 1)); rep="$cov/reports/c-bad-03.txt"
  cov_report "$rep" "screenshots/alpha/ALPHA-01-one-dark.png"
  "$r/scripts/check-ui-review.sh" --check "$rep" --coverage >/dev/null 2>&1; rc=$?
  if [ "$rc" -eq 1 ] && "$GREP" -q -x -F -e "reason=required screenshot not opened: $A1" "${rep%.txt}.result"; then
    bad_ok=$((bad_ok + 1)); ok "c-bad-03-opened-differs-only-by-case: rejected — required screenshot not opened: $A1"
  else fail "c-bad-03-opened-differs-only-by-case: exit $rc — $(reasons "${rep%.txt}.result")"; fi

  r="$cov/r21"; mkrepo "$r" nogit; sgit "$r" init -q; sgit "$r" add -A
  bad_n=$((bad_n + 1))
  "$r/scripts/check-ui-review.sh" --required > "$cov/c-bad-04.out" 2>&1; rc=$?
  if [ "$rc" -eq 3 ] && "$GREP" -q -e '^reason=the repository has no HEAD commit' "$cov/c-bad-04.out"; then
    bad_ok=$((bad_ok + 1)); ok "c-bad-04-repo-with-no-commit: exit 3 — the repository has no HEAD commit"
  else fail "c-bad-04-repo-with-no-commit: exit $rc — $(paste -sd '|' - < "$cov/c-bad-04.out")"; fi

  r="$cov/r22"; mkrepo "$r"; printf 'new\n' > "$r/screenshots/beta/beta-05-line"$'\n'"break-dark.png"
  bad_n=$((bad_n + 1))
  "$r/scripts/check-ui-review.sh" --required > "$cov/c-bad-05.out" 2>&1; rc=$?
  if [ "$rc" -eq 3 ] && "$GREP" -q -e 'holds a line break' "$cov/c-bad-05.out"; then
    bad_ok=$((bad_ok + 1)); ok "c-bad-05-screenshot-path-with-a-line-break: exit 3 — a changed path under screenshots/ holds a line break"
  else fail "c-bad-05-screenshot-path-with-a-line-break: exit $rc — $(paste -sd '|' - < "$cov/c-bad-05.out")"; fi

  echo "self-test: good $good_ok/$good_n accepted, bad $bad_ok/$bad_n rejected"
  [ "$good_ok" -eq "$good_n" ] && [ "$bad_ok" -eq "$bad_n" ] && exit 0
  exit 1
}

# ------------------------------------------------------------------------------------------------- MAIN
usage() { echo "usage: $0 --check <report file> [--since <epoch>] [--coverage] | --required | --self-test" >&2; exit 3; }
case "${1:-}" in
  --check)
    [ -n "${2:-}" ] || usage
    file="$2"; since=""; coverage=""
    shift 2
    while [ $# -gt 0 ]; do
      case "$1" in
        --since)
          [ -z "$since" ] || usage
          case "${2:-}" in ''|*[!0-9]*) usage ;; esac
          since="$2"; shift 2 ;;
        --coverage)
          [ -z "$coverage" ] || usage
          coverage=1; shift ;;
        *) usage ;;
      esac
    done
    check_mode "$file" "$since" "$coverage" ;;
  --required) [ $# -eq 1 ] || usage; required_mode ;;
  --self-test) self_test ;;
  *) usage ;;
esac
