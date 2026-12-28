# FitLog agents & loop harness

Phase 0 (Foundations) deliverables. These are the reusable checking tools the
rest of v2 leans on. Nothing here changes app behavior — they **verify** and
**review**.

## The two agents

| Agent | File | What it does | Edits code? |
|-------|------|--------------|-------------|
| `verify-fitlog` | `verify-fitlog.md` | Runs the health check: build clean (+ source-warning count) → unit tests (count compared to the last green gate) → ghost-data guards → invariant checks (4a force-unwraps, 4b "lift" literals, 4c the kg field, 4d logger single-representation, 4e the git hooks are switched on, 4f no shared URLSession, 4g file-size limits) → (opt) UI smoke. Reports a pass/fail checklist. | No |
| `ui-reviewer` | `ui-reviewer.md` | Audits SwiftUI code + the `screenshots/` in the working tree against the LOCKED decisions in CLAUDE.md + docs/** (notation, ordering, set numbering, RIR, logger layout, terminology, Analytics). Reports violations with `file:line`. | No |

Both are read-only reviewers. Fixing anything they find is a separate, explicit
step done by you or the main session — never by these agents.

### Invoking them

In a Claude Code session, launch via the Agent tool / subagent, e.g.:

- "Run the **verify-fitlog** agent." (fast: build + unit tests + guards)
- "Run **verify-fitlog** with `--full`." (adds the UI screenshot smoke suite)
- "Run the **ui-reviewer** agent on the logger." (code + screenshots for Logger)

### The `/gate` command (the real, merged gate)

`.claude/commands/gate.md` defines **`/gate`** — the single-shot verification
gate that actually spawns both agents as **real subagents** and merges their
verdicts. Use this instead of running the two agents by hand.

- **What it does:** spawns `verify-fitlog` and `ui-reviewer` **side by side** — two
  real subagents started in the same turn — waits for **both**, then merges with the same
  rules as before. A stall in EITHER one makes the gate INCOMPLETE, never PASS. There are
  still never two simulator runs at once: `ui-reviewer` boots no simulator and runs no
  `xcodebuild`, and it reads nothing `verify-fitlog` writes during the run (that writes only
  to `$TMPDIR`; the marker is written after both return). Side by side since 2026-10-05.
- **Inside `verify-fitlog`, the UI suite runs in the background while the text checks run:**
  steps 1 → 2 → 5a (start the UI suite) → 3 → 4 → 5b (wait for it, then count). Steps 3–4
  are text checks that need no simulator and no test output; steps 2 and 5 both use the
  simulator, so 5a starts only after step 2 has finished. The report still lists the steps
  in numbered order.
- **Timing line:** every gate report ends with one `⏱` line — the gate's start, each
  checker's start–end, each `verify-fitlog` step's start–end (from the times it records in
  `$TMPDIR/fitlog-gate-times.txt`), the marker time and the total — so speed work has
  measured numbers. Timings change no verdict.
- **Who starts it:** the operator types `/gate`, or a session starts it on an order that names it,
  the operator's message or the Workshop session's (CLAUDE.md, "Procedures live in
  `.claude/commands/`"; operator, 2026-12-18); it never fires on a session's own judgement. Every
  gate started so runs all of verify-fitlog's steps, the whole UI suite
  included (operator decision 2026-10-05). One exception, for the automatic builder only (operator,
  2026-12-15): `/gate --ui-classes <file>` on a branch `run/…` runs only the UI test classes the file
  names in step 5. The marker then records `"uiScope": "classes"` and no UI count (`uiTests` null), and
  the commit guard lets it clear a commit only on a branch `run/…` — never on `main`. A full gate writes
  `"uiScope": "full"`. Every feature ends with a full gate before the phone test.
- **Scope:** ui-reviewer reviews **all** screens every run. Diff-scoping was
  deliberately not implemented — shared code (WorkoutRepository / SetFormatting /
  models) can't be cleanly mapped to one screen, and under-reviewing would defeat
  the gate. `--all` is accepted as a **no-op** (all screens is already the default).
- **Screenshots:** ui-reviewer reads the PNGs in `screenshots/<feature>/` in the
  **working tree** — committed, or captured by `/capture` for this slice — and does
  not boot a simulator. A missing shot is reported as a ⚠️ coverage note (it does not
  change the verdict), not regenerated.
- **ui-reviewer's verdict is checked, not read (2026-11-15):** the reviewer writes ONE report file —
  for a gate, `$TMPDIR/fitlog-ui-review.gate-<START epoch>.txt`, the path `/gate` gives it — ending in
  a `UI-REVIEW-RESULT v1` block (format in `ui-reviewer.md`, "Reporting format"). `/gate` checks it
  with `scripts/check-ui-review.sh --check … --since <START> --coverage` and takes the verdict from the result's
  computed `ui_verdict`, never from the prose or the reply. A failed `--self-test`, no report file,
  or any result but `status=valid` with a `required=` line makes the gate **INCOMPLETE**; the operator
  runs it again. No hook
  is involved. The gate's report ends with the checked report file in full, unchanged.
- **A floor of screenshots the reviewer must open (2026-11-16):** before spawning, `/gate` runs
  `scripts/check-ui-review.sh --required`, which lists, from git, every screenshot that is new or
  changed in the tree against HEAD — its one source; a changed rule doc requires no screenshot. The gate
  gives the reviewer the list as a neutral fact and checks with `--check … --coverage` that each has an
  `opened:` line; a missing one makes the gate INCOMPLETE. A change to a general-rule file (CLAUDE.md,
  `ui-reviewer.md`, `docs/data-model.md`) requires no screenshot; the gate prints that a full screenshot
  sweep is due — a separate job, not part of the gate. The review's SCOPE is unchanged: all screens'
  code, every run; this is only a floor for screenshots.
- **Merged verdict rule:**
  - **FAIL** if `verify-fitlog = BROKEN` **or** `ui-reviewer = VIOLATIONS FOUND`.
  - **PASS (with warnings)** if neither hard-fails and (`HEALTHY-WITH-WARNINGS`
    **or** `MINOR DRIFT`).
  - **PASS** only if `HEALTHY` **and** `CONSISTENT`.
- **Reports only** — like the agents, `/gate` never fixes what it finds.

### What each check actually guarantees (audited 2026-08-20)

Every automated check was validated by **planting a violation and observing the failure**. Reading
a check is not validation — that reasoning is what let step 4b run inert for its entire life
(it lacked `-E`, so `lifts?` meant a literal `?` and could never match). Status per check:

| Check | Guarantee | Validated by plant |
|---|---|---|
| 1 build verdict | `** TEST BUILD SUCCEEDED **` | ✅ |
| 1b source-warning count | **0 source warnings across ALL THREE TARGETS** (app, unit tests, UI tests), all counted by step 1's CLEAN `build-for-testing`, which recompiles every file; also FAILS on `compiled == 0` (an empty compile is not a pass). Only the toolchain's per-target AppIntents notice is excluded | ✅ planted an unused-variable warning in an app source file (2026-08-30): SOURCE=1 → FAIL; removed → PASS. The test targets are covered because the same clean build compiles them (not separately planted) |
| 2 unit tests | `TEST SUCCEEDED`, 0 failures, the count of **distinct tests** (not result lines) **not lower** than the last green gate's `unitTests` (and only when `countMethod` matches). Counts no warnings — step 1 owns them | ✅ planted a failing test; count method re-validated 2026-08-21 by six log plants + a live planted failure |
| 3.1 discard-test present | fails distinctly on "test missing" (rc 1) vs "path unreadable" (rc 2) | ✅ both planted |
| 3.2 `"discarded"` grep | **PARTIAL — judgement only.** Prints hits; asserts nothing | ✅ surfaces a planted write, but a human must weigh it |
| 3.3 export filter | asserts the `status == "finished"` predicate itself | ✅ planted its removal |
| 4a force-unwraps | catches trailing / chained / bracket / paren forms; ignores `!=`, `!Bool`, `!` in strings, comments | ✅ 7 must-catch + 7 must-not |
| 4b user-facing "lift" | scoped to `Views` + `Agent`; tool RESULTS covered, DESCRIPTIONS excluded | ✅ |
| 4c `externalLoadKg` | fails distinctly on "symbol absent" vs "file unreadable" | ✅ both planted |
| 4d logger single-representation | in `Views/ActiveWorkoutView.swift`, `selectedAttributes` changes ONLY inside `setChoices(_:)` and only by assigning `LoggerVariationChoices.completed(…)`; any hit is a FAIL (verdict BROKEN), not a warning; also fails on a missing file, an awk error or a failed matcher self-test (16 known mutations must fire, 15 legitimate lines must not) | ✅ three violations planted in the real file (2026-10-01), all caught; the restored file passed |
| 4e git hooks on | `git config core.hooksPath` is `.githooks` and `.githooks/pre-commit` exists and is executable; otherwise a FAIL (verdict BROKEN), not a warning | ✅ `docs/decisions.md` 2026-10-09 (the guards in git's pre-commit hook): /plant P1–P8, one of them "the hooks switched off → step 4e failed" |
| 4f no shared URLSession | no `URLSession.shared` and no `URLSession = .shared` in `FitLog/FitLog/` or `tools/*/Sources/` (comments included); any hit is a FAIL (verdict BROKEN); also fails on a grep error or a failed matcher self-test (5 known uses must fire, 5 legitimate lines must not) | `docs/decisions.md` 2026-10-12 ((db)): /plant P1–P6 RED, the last "the shared session added to a source file"; the record does not say which check caught it |
| 4g file-size limits | every Swift file within its limit, every ceiling exact and never above HEAD's; fails on a tool error, zero files or a failed self-test. "Every Swift file" includes git-ignored ones inside the folders Xcode compiles (the synchronized roots listed in the script); ignored files elsewhere, such as `tools/*/.build/`, are not measured | /plant FS-a to FS-g, 2026-11-07 — all RED for the intended rule (a, a, b, c, c, the test limit, e); rule f by the self-test's four cases until the ceiling file is in HEAD |
| 5 UI smoke | `TEST SUCCEEDED`, 0 failures, **non-zero tests ran**, same distinct-test count as step 2. Counts no warnings — step 1 owns them | ✅ planted a failing UI test |

**The 0-warning rule covers all three targets, and step 1 alone enforces it (since 2026-08-30).** Step 1
runs a CLEAN `build-for-testing` into a dedicated DerivedData folder, so every file in the app, unit-test
and UI-test targets recompiles and every warning re-emits; it FAILS on any source warning and on
`compiled == 0`. Steps 2 and 5 do NOT count warnings: a warm count sees only the files it rebuilt, so its
"0" can mean the cache was warm rather than the code clean. WHY: until 2026-08-22 the gate counted the app
target only (a main-actor warning sat in `AgentSpendTests.swift` for two builds while every gate reported
0); the warm per-step counts that followed reported ⏭️ NOT MEASURED when nothing recompiled, so a gate
could pass without having checked — retired 2026-08-30 (`docs/decisions.md` 2026-08-30).

**Test counts measure DISTINCT TESTS, not result lines** (2026-08-21). Both counts were measured off
interleavable `xcodebuild` stdout, which made the unit count ±1 unreliable (a gate read 485 where 486
passed, and FAILED) and the UI count drift 42 → 41 → 40 against 39 stable source methods, because a test
can execute once per parallel worker. `scripts/count-tests.sh` now reports distinct tests from the
`.xcresult` bundle, cross-checked against unique names in the log; the marker records `countMethod` so a
count is never compared against a different quantity. Failure DETECTION was deliberately left alone.
Full reasoning, residual, and plant results: `docs/decisions.md` 2026-08-21.

**Known limits, stated rather than hidden:** 3.2 is the only check with no assertion. 4a and 4b use
documented regex heuristics with named blind spots. `ui-reviewer`'s JUDGEMENT is still a model's —
one `ls` for enumeration, everything else model judgement; its thoroughness varies with how it is
prompted (hence the gate-subagent-independence LOCK in CLAUDE.md). But its VERDICT now comes from
`scripts/check-ui-review.sh` (2026-11-15), which checks that the report file the reviewer writes
ends in a well-formed `UI-REVIEW-RESULT v1` block that agrees with every ❌ and ❓ in it, and computes the
verdict from the block's `violation:` lines. The script cannot judge whether a finding is right or whether enough was looked at.
Since 2026-11-16 it does set a FLOOR — every screenshot new or changed against HEAD must have an
`opened:` line — but it cannot prove an `opened:` line matches a real Read call.

**Two false-greens were removed in the same audit:** a stale `-resultBundlePath` bundle made step 5
abort in ~2s reporting 0 passed / 0 failed (now deleted before the run, and a zero-test run is an
explicit ❌), and the step-1 warning count had no log to count from (now tee'd).

**`grep` is PINNED to `/usr/bin/grep`** in every check, and step 4 opens with a SELF-TEST that
proves the matcher matches a known positive before any "clean" result is trusted. The shell's
`grep` here is a function resolving to ugrep; an unstated regex-mode assumption is exactly what
made 4b inert.

**Long-running subagent steps MUST set an explicit Bash timeout.** A subagent's Bash tool
inherits the DEFAULT 120000ms cap. Any `xcodebuild` that can run longer — the clean build, the
unit build+run — must be run with an explicit generous timeout (verify-fitlog uses **600000ms / 10
min**). The UI-smoke suite takes about 25 minutes (4 workers, measured 2026-11-30), beyond even that maximum, so verify-fitlog runs it
as a background job it polls to completion. WHY: when a
foreground command exceeds the cap the harness backgrounds it and the completion notification
re-invokes the MAIN session, not the ephemeral subagent — so the subagent can never observe it
finish and STALLS. This trap forced inline `verify-fitlog` on four builds (a `gate.md` violation);
the explicit timeout prevents it. Do NOT reintroduce a bare (un-timed) long `xcodebuild` in any
future agent step. If a subagent stalls anyway, `/gate` treats it as **INCOMPLETE** (not PASS) —
see `gate.md`. A truncated UI-smoke run is ⏭️ NOT RUN — never a pass.

Note: `/gate`, not `/loop` — `/loop` is a bundled Claude Code skill (recurring
interval runner) and is intentionally left untouched.

### The `/brief` command (current-state brief)

`.claude/commands/brief.md` defines **`/brief`** — run it at the **start of a new phase or a new design
chat** and paste its output into the design session, which has no repo access.

- **What it does:** prints a SHORT brief of current state only (a few screens; about 20 KB at most), every
  figure taken from the tool that owns it: git (local HEAD, clean or dirty, local `main` against
  `origin/main` by `ls-remote`); the last gate from `.claude/.gate-passed`, and whether the current tree
  matches the tested tree; the CURRENT PHASE and NEXT list from `docs/roadmap.md`, verbatim; the open
  follow-ups, one line each, HIGH first; pending device checks per phase from `docs/device-signoff.md`; a
  one-line-per-doc map of `docs/features/`; and the last five commits. A heading it needs that is missing is
  reported as MISSING, never guessed.
- **Usage:** bare `/brief` includes no doc content; `/brief coach agent-layer` also appends each named
  feature doc's "Locked decisions" section, verbatim.
- **Manual-only** (`disable-model-invocation: true`) and **read-only** — it never edits, builds, tests,
  fetches or commits.

### The procedure commands (operator-invoked)

The design session's Claude Code procedures live in `.claude/commands/`, beside `/gate` and `/brief`, so a
prompt invokes them instead of restating them. The operator starts a message with the command and puts the
specifics after it (`$ARGUMENTS`). `/plant` and `/capture` are started by the operator or on an order that
names the command and gives its list; `/context-check`, `/split-concerns` and `/brief` are manual-only
(`disable-model-invocation: true`); `/stage` is referenced inline by a build prompt ("Follow /stage.").

- **`/plant`** — plant-and-catch: plant each listed defect, prove its test goes RED for the intended reason,
  restore byte-identical. Runs inline, after a green gate.
- **`/capture`** — Tier-1 screenshot capture: run the named UI test(s) one at a time, save only the named
  pictures, hand them to `ui-reviewer`. Runs before the single gate.
- **`/stage`** — the build-prompt ritual plus the full COMMIT procedure.
- **`/context-check`** — the post-compaction read-back: memory first, then git.
- **`/split-concerns`** — two concerns that share files: stash, build and commit the second, restore the
  first region by region.

### Shared procedure facts (used by `/plant`, `/capture`, `/stage`, `/split-concerns`)

These facts are stated ONCE, here, so the commands cannot drift apart.

- **The pinned simulator: iPhone 17, chosen by udid. The udid is written in ONE file,
  `.claude/pinned-simulator.sh`** — the gate's `verify-fitlog`, `schema-guard-clear.sh` and
  `regen-screenshots.sh` all read it, so a recreated simulator is a one-line change there. Source it in
  the same shell command as the tool that needs it (`. .claude/pinned-simulator.sh` from the repo root,
  `. ../.claude/pinned-simulator.sh` from `FitLog/`); it sets `FITLOG_SIM_UDID` and
  `FITLOG_SIM_DEST`. Destination: `-destination "$FITLOG_SIM_DEST"`. WHY a udid: two simulators share
  the name "iPhone 17", so a name-based destination can pick either one.
  - Boot it once and wait until it is ready: `xcrun simctl boot "$FITLOG_SIM_UDID"`
    (an "already booted" error is fine), then `xcrun simctl bootstatus "$FITLOG_SIM_UDID" -b`.
  - Clean app install / leave it clean: `xcrun simctl uninstall "$FITLOG_SIM_UDID" com.satish.FitLog`
    (and `com.satish.FitLogUITests.xctrunner` for the UI-test runner). WHY: a run that leaves app data behind
    can leak into the next run, and the gate's own simulator, a copy of this one, can inherit it (and from it
    the gate's parallel test copies).
  - **The gate's own simulator (2026-12-17).** `verify-fitlog`'s steps 2 and 5 do not run on the pinned simulator
    but on "FitLog gate", a copy of it with the app and the UI test runner installed, which its step 1 makes
    (`scripts/gate-sim-prepare.sh`; its udid in `"$TMPDIR/fitlog-gate-sim.udid"`); only when that copy was not
    made do they run on the pinned one. WHY: since Xcode 27.3 the UI tests often did not start on test copies of a
    simulator that never had the app ("Busy … Application failed preflight checks"). The pinned simulator stays
    bare: /plant and /capture run on it directly, and there an installed older test app makes the start fail.
- **Every named test run goes through `scripts/run-named-tests.sh` ((eo), 2026-10-18)** — every `/plant` and
  `/capture` run, and `schema-guard-clear.sh`'s migration tests. Never a bare `xcodebuild test`, and never a helper
  written in a session scratchpad. Give it full identifiers, `FitLogTests/<Class>[/<method>]` or
  `FitLogUITests/<Class>[/<method>]`; it rejects anything else. It runs `xcodebuild test` with
  `-parallel-testing-enabled NO`, `-collect-test-diagnostics never` and the pinned destination into a fresh result
  bundle, then reads that bundle with `xcresulttool` and prints the executed count, overall and per identifier
  (and the skipped count). Its output stays outside the repo — this checkout, confirmed with git, and the main
  checkout when run from a worktree — judged by IDENTITY (same folder on disk), not by the path's spelling: the
  disk ignores letter case. It writes ONLY inside its own folder, marked with `.run-named-tests-owned` (an unmarked
  `--out` gets a marked `run-named-tests/` subfolder), each run in a FRESH `mktemp -d` folder there, printed as
  `run_dir=` / `bundle=` / `log=`. **It deletes nothing** — the caller removes its own run folders: ONLY the exact
  `run_dir=` paths its runs printed, one by one, never by glob or pattern. **Never pipe or chain it in a way that
  hides its exit code** (`| tail`, `|| true`): send its output to a file and read `$?`; if output must be piped,
  `set -o pipefail` and read the script's own status (`${PIPESTATUS[0]}` in bash, `$pipestatus[1]` in zsh).
  `--no-skips` makes a skipped test INVALID (`schema-guard-clear.sh` passes it); it cannot see a test switched off in the scheme or a test
  plan, which is absent from the bundle rather than skipped — FitLog's auto-created scheme switches off none today.
  **Exit codes:** 0 = every identifier ran and all passed; 1 = they ran and at least one FAILED (a plant's RED) —
  and only that path returns 1; 2 = INVALID — zero tests executed, the result "unknown", a build error, an
  identifier rejected or matching nothing, a named method that ran other than exactly once, or (with `--no-skips`)
  a skipped test — never counted as RED or as green; 3 = TOOL ERROR, including ANY exit the script did not choose
  (an unset variable, a failing settings file, an interrupt — an EXIT trap maps it to 3); any other value = a tool
  error. WHY: xcodebuild exits 0 and prints "** TEST SUCCEEDED **" for a run that executed
  ZERO tests — a scratch helper read a bare class name as a method and did exactly that three times in one
  `/plant`. Not for the gate's own runs: `verify-fitlog` steps 2 and 5 run whole targets in parallel and are counted
  by `scripts/count-tests.sh`, whose log matcher knows only the parallel line format.
- **The guards: git's pre-commit hook is the enforcement (2026-10-08).** `.githooks/pre-commit` runs the schema
  guard, then the commit guard, on every `git commit`, whatever app makes it; both guards' rules and messages
  live in `.claude/hooks/guard-core.sh`. **One-time setup in every fresh clone:** `git config core.hooksPath
  .githooks` (git does not version it) — until then no guard runs, and `verify-fitlog` step 4e FAILS the gate.
  `GATE_OVERRIDE=1` gets a commit past the commit guard, with the loud warning "gate check overridden by
  GATE_OVERRIDE" (git prints it into the command's output), but NEVER past the schema guard. The Claude Code
  `PreToolUse` hooks in `.claude/settings.json` (`schema-guard.sh`, `gate-commit-guard.sh`) are a SECOND layer,
  active only in terminal (CLI) sessions — they never fired in the Claude desktop app (`docs/decisions.md`
  2026-10-08). Not gated: `git commit --no-verify`, and the commits rebase / merge / cherry-pick create.
- **Compare the working tree with the tested tree** — hash it exactly the way `.claude/hooks/gate-pass.sh` does
  (a temporary index, so the real index is untouched). The first ten lines are gate-pass.sh's own code
  (lines 58–67), verbatim; the last line prints the comparison. Run it as ONE shell command (a script or `bash -c`), so the
  `trap` removes the temporary index when it ends:
  ```bash
  tmp_index="$(mktemp "${TMPDIR:-/tmp}/fitlog-gate-index.XXXXXX")"
  trap 'rm -f "$tmp_index"' EXIT
  export GIT_INDEX_FILE="$tmp_index"
  if ! git read-tree HEAD 2>/dev/null; then
    # No HEAD yet (unborn branch) — start from an empty index.
    : > "$tmp_index"
  fi
  git add -A
  tested_tree="$(git write-tree)"
  unset GIT_INDEX_FILE
  echo "working=$tested_tree tested=$(git rev-parse 'refs/gate/last-tested^{tree}')"
  ```
  Equal hashes = the tree is exactly what the last green gate tested.
- **Restore one file from the tested tree and prove it** (never `git checkout --`, which can bring back the
  pre-slice HEAD blob):
  ```bash
  git restore --source=refs/gate/last-tested --worktree -- <path>
  [ "$(git hash-object <path>)" = "$(git rev-parse refs/gate/last-tested:<path>)" ] && echo byte-identical
  ```
- **Scratch output** (logs, result bundles, DerivedData, exported attachments) goes OUTSIDE the repo — the
  session scratchpad or `$TMPDIR` — so nothing a procedure produces can be staged by accident.
- **Personal data never goes to a synced folder (2026-10-11).** App-container copies, Health exports and backups
  are NEVER saved to `~/Desktop` or `~/Documents`, nor anywhere synced to the cloud. Use a folder directly in the home folder — for example `~/FitLog-Private/` — and confirm it
  isn't synced (not a link into `~/Library/CloudStorage/`). Scratch output still goes to the session scratchpad or
  `$TMPDIR`.
- **Commands load when a session starts** (confirmed 2026-10-05). A command added or changed during a session is
  NOT visible to that session — the operator's /plant reached it only as plain text. After a commit that adds or
  changes a command, start fresh Writer and Reader sessions before using it.
- **How to pass a list** (confirmed 2026-10-05): the operator TYPES the command from the menu as the first word of
  the message, then pastes the list on the following lines. A slash that arrives inside pasted text is not
  recognised as a command. Multi-line `$ARGUMENTS` was confirmed in a fresh session: all lines arrived intact.
  A session that starts the command on an order passes the order's list whole as the command's arguments
  (probed by the Workshop on 2026-12-18 in a scratch folder: a two-line list arrived whole in `$ARGUMENTS`).
- **Every CODE slice is reviewed before its gate (adopted 2026-10-16).** After the build and before `/gate`, the
  Reader runs `/code-review` on the uncommitted changes — and `/security-review` too for security work. Real
  findings are fixed in the build and reviewed again before the gate. A docs-only or instruction-only slice has no
  gate and no review. WHY: on its first use, the review caught a HIGH data-loss path that the design, the build and
  the tests had all missed (`docs/decisions.md` 2026-10-16, the voice-note orphan sweep).

### Confirmed-working commands (baseline)

From `FitLog/` (where `FitLog.xcodeproj` lives), destination = the pinned simulator
(see "Shared procedure facts" above):

```bash
. ../.claude/pinned-simulator.sh   # sets FITLOG_SIM_DEST

# Unit tests — currently green (TEST SUCCEEDED). No baseline is written here on purpose:
# the live figure lives in .claude/.gate-passed, written by the last green gate.
xcodebuild -scheme FitLog -destination "$FITLOG_SIM_DEST" \
  -only-testing:FitLogTests test

# UI screenshot suites (slow — boots a sim)
xcodebuild -scheme FitLog -destination "$FITLOG_SIM_DEST" \
  -only-testing:FitLogUITests test -resultBundlePath "$TMPDIR/fitlog-ui.xcresult"

# Export screenshots (attachments live inside the .xcresult, not on disk)
xcrun xcresulttool export attachments \
  --path "$TMPDIR/fitlog-ui.xcresult" --output-path "$TMPDIR/fitlog-shots"
```

**Regenerating committed screenshots (the easy way):** `scripts/regen-screenshots.sh`
runs the screenshot suites, exports the attachments, and copies each fresh capture
onto its committed `screenshots/<feature>/…png` (per-suite map; overwrites existing
files only, never creates new). Simulator via `REGEN_DEST`. See
`docs/decisions.md` 2026-07-30 and 2026-08-20.

- **Pass a selector** (added 2026-08-20): `./scripts/regen-screenshots.sh coach` or
  `… CoachScreenshotTests` regenerates just that folder/suite. No argument = everything,
  as before. Use the selector: a full run re-captures every mapped shot, and PNG bytes
  differ run-to-run (the status-bar clock alone changes), so an unscoped run rewrites
  dozens of unrelated files that then have to be reverted by hand.
- **`home/` IS covered** (since Phase 2b — `HomeScreenshotTests`). The older note that this
  script skips `home/` was stale and has been removed. What still needs a device+human pass
  is only the readiness card's CONNECTED triad, which a simulator cannot produce.
- **`screenshots/load-model/` is NOT covered and cannot be** — no UI test emits those shots
  (they were captured by hand at Phase 4 Build 3d). Passing `load-model` aborts with that
  explanation rather than silently reporting the files missing.

UI-test launch args (DEBUG simulator builds only) — a few EXAMPLES, not the full set:
`-uitestSeedBench`, `-uitestSeedProgress`, `-uitestSeedHistory`,
`-uitestSeedActiveHome`, `-uitestSeedStaleHome`, `-uitestClean`. The full set is defined in
`Utilities/UITestSeed.swift` (the seeds and composing flags) and `CoachUITestState` in
`Agent/CoachModel.swift` (the `-uitestCoach…` states), plus `-uitestNoLock` (`Utilities/AppLock.swift`)
and `-uitestGoldenSet` (`GoldenSetComposition`, `Views/GoldenSetView.swift`).

**Simulator-only rule (data safety, 2026-10-04): every `-uitest…` launch argument has effect ONLY in DEBUG
SIMULATOR builds.** Everything that reads one is compiled under `#if DEBUG && targetEnvironment(simulator)`:
`UITestSeed` (the central reset, the purge and every seed) and its call in `FitLogApp`; the Coach test
states (`CoachUITestState`, compiled out entirely, and its call in `CoachComposition`); the Face ID force-off
`-uitestNoLock` (`AppLock.lockEnabledAtLaunch`); `-uitestGoldenSet` (`GoldenSetComposition`); and the workout
notifier's test-run guard (`LiveWorkoutNotifier`, `Utilities/NotificationService.swift`), which makes it do nothing in
a `-uitest…` launch or a unit-test host, so no test raises the real notification-permission prompt. On a
physical device, or in Release, all of it is compiled out, so test data can never touch real data and the
Face ID lock always applies. WHY: the builds Xcode installs on the operator's phone for device testing are
DEBUG builds, and that phone holds real training data — every UI-test launch empties the store, several flags
delete on their own, and `-uitestCoachCopyCard` offers a copy card whose Confirm saves a real workout. A device DEBUG
build launched with a `-uitest…` argument logs one warning line (`UI-test launch arguments are ignored on
devices`) and does nothing else — that prefix check is the ONLY `-uitest` string a device build keeps; a
Release build has none. Unit tests that reference these types (`UITestLaunchIsolationTests`, one test each in
`CoachShellTests` and `CoachProposalTests`) are wrapped in the same condition. A new `-uitest…` argument goes
under the same condition. Never pass `-uitest…` arguments to a physical device expecting them to work.

**UI-test isolation rule (2026-10-04): every UI-test launch starts from an EMPTY store; seeds add to it.**
Any launch with a `-uitest…` argument first purges every model in `fitLogModels`
(`UITestSeed.purgeAllModels`), THEN applies the seed / composing flags it was given — so no test can
depend on what an earlier test left behind. WHY: the coach-15 copy test of that time left an ACTIVE
workout (the step-by-step copy and its test were removed on 2026-12-28), and
`-uitestSeedRoutines` only replaces routines, so `RoutinesScreenshotTests.testStartFromRoutineMenu`
failed deterministically whenever it ran after coach-15 on the same simulator (passed alone ×2;
coach-15 → routines failed). **`-uitestKeepStore` is the ONLY exception** — pass it on a relaunch
WITHIN one test that needs the first launch's data (today: `SettingsScreenshotTests.testDarkModePersistence`'s
relaunch). `-uitestClean` still works (same purge + its UserDefaults resets). A launch with NO
`-uitest…` argument is never reset (a plain DEBUG run's data is the developer's). **The reset covers
the STORE only** — UserDefaults (appearance, display unit, bar weight, spend cap, conversation
cutoff, consent, lock, last exercise, default bodyweight), the Keychain (agent key) and files
(voice-note audio, pre-restore snapshot folders) still persist across launches; a test that depends
on one of those must set it itself.

## The loop harness

iOS builds need local Xcode + a simulator, so the loop runs **locally** via the
`/loop` skill (not a cloud CronCreate routine — those can't run `xcodebuild`).
`/loop` keeps a prompt running on an interval, or self-paced, within an active
Claude Code session on this Mac.

There are no standing `/loop` recipes for the two agents. A loop on an interval could run them in the
middle of a build — `verify-fitlog` building and testing a half-finished tree, or `ui-reviewer` reviewing
half-written code — so reviews and health checks run through `/gate`.

### Notes

- The loop only runs while a session is open on this machine — it is a
  developer aid, not unattended CI. Stop it with the loop's stop control (or
  ask to end the loop) when you're done.
- `verify-fitlog` is NOT a loop target. It builds and runs tests, so it runs only through `/gate`
  or when the operator asks for it directly (its own description); a build slice never runs tests.
- These agents **report**; they never commit. Committing the *fixes* they
  prompt follows `/stage`'s commit procedure (step 5), including its one-commit-or-two rule.

## Relationship to CLAUDE.md

CLAUDE.md is the source of truth. Both agents read CLAUDE.md first and treat its
LOCKED decisions plus the LOCKED decisions in the routing-table `docs/**` files
as invariants — they flag *departures from* those rules, never the rules
themselves. When a Locked
Decision genuinely needs to change, that's a human decision recorded in
CLAUDE.md, not something an agent "fixes."
