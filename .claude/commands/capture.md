---
description: Tier-1 screenshot capture — run each named UI test alone on the pinned simulator, save only the named pictures, and hand them to ui-reviewer. Runs before the single gate; never gates or commits.
disable-model-invocation: true
user-invocable: true
argument-hint: "<per capture: the UI test id · the screenshot path it produces; plus anything ui-reviewer should also review from the code>"
---

# /capture — Tier-1 screenshot capture

New or changed UI needs its committed pictures refreshed before the gate, so that ONE gate covers the
code, the tests and the pictures together. This command captures only the pictures the list names and
leaves every other screenshot untouched.

## The capture list

$ARGUMENTS

**Step 0 — read the list back.** Before anything else, repeat the capture list above back verbatim and
check it against the operator's message. If it is empty or cut short, or a capture lacks its test id or
its target path, STOP and ask.

Shared facts — the pinned simulator, where scratch output goes — are stated once in
`.claude/agents/README.md` ("Shared procedure facts"). Use them from there.

## The rules

1. **Capture comes BEFORE the single gate.** This is the one place a test may run before the gate — a
   build slice itself only compile-checks (CLAUDE.md). Never invoke `/gate` or commit here.
2. **Precondition.** Report the tree state (HEAD, the uncommitted files) and confirm there is no stash.
3. **One test at a time.** For each capture: uninstall the app from the pinned simulator (a clean install),
   then run the single test ALWAYS through `scripts/run-named-tests.sh --label <capture> --out <scratch>
   FitLogUITests/<Class>/<method>` — the full identifier (a bare class or method name is resolved first to
   the ONE class that declares it; none or more than one → STOP and ask). Never a bare `xcodebuild test`,
   and never a helper of your own. The script runs `xcodebuild test` with `-parallel-testing-enabled NO`,
   `-collect-test-diagnostics never`, `-only-testing:<id>` and the pinned `id=` destination into a fresh
   result bundle OUTSIDE the repo, and prints the bundle's path. **Never pipe or chain the script in a way
   that hides its exit code** — `… | tail`, `… | grep`, `… || true` all replace it, usually with 0, so a
   failed or INVALID run would let the capture continue. Run it on its own, with its output sent to a file
   (`… > <scratch>/<capture>.out 2>&1`), take its exit code from `$?` straight after, then read the file (or
   the script's own `log=` file). If the output must be shortened on screen instead, use `set -o pipefail`
   AND read the script's own status from the pipe — `${PIPESTATUS[0]}` in bash, `$pipestatus[1]` in zsh —
   never the pipe's. The file is the recommended way. Only its **exit 0** — the named test ran
   exactly once and passed — lets the capture continue. **Exit 2 is INVALID** (zero tests executed, the
   result "unknown", a build error, the identifier rejected or matching nothing): it produced no picture to
   trust, and is a STOP, like exit 1 (the test failed) or any other value (a tool error). Export the
   attachments from the bundle it printed with
   `xcrun xcresulttool export attachments --path <bundle> --output-path <scratch dir>`; the exported
   `manifest.json` maps each `suggestedHumanReadableName` (the test's shot name) to its exported file. Save
   that file to the named path.
   Never use `scripts/regen-screenshots.sh` here — it reruns whole suites and rewrites every screenshot.
4. **Only the named files may change.** Hash every file under `screenshots/` before and after. Any other
   change is a STOP. If a capture is byte-identical to the committed file, leave it and say so.
5. **Dark by default.** Look at each image and confirm it is dark, as the folder's naming convention expects
   (an unsuffixed or `-dark` name — CLAUDE.md's screenshot rule).
6. **Review.** Hand the new images to `ui-reviewer` as a REAL subagent via the Agent tool, with neutral facts
   only (what changed, where the files are — never what is expected, intentional or out of scope, per
   CLAUDE.md's gate-subagent independence rule), plus any code-only review the list requests. If it finds a
   real defect, STOP and report it — fixing it is a separate step.
7. **Leave it clean.** Uninstall the app from the pinned simulator, and delete the scratch result bundles — the
   script's run folders, which it never deletes itself. Delete ONLY the exact `run_dir=` paths this /capture's
   runs printed, one by one — never by glob or pattern (`…/run-named-tests/*`, `<label>.*`): another session's
   run folders can sit beside them.

## Report

Per capture: the test identifier | the script's exit code and executed count | the path | changed /
byte-identical | dark (yes/no). Then the before/after hash comparison (only the named files changed:
yes/no) and ui-reviewer's verdict with its findings. The HANDBACK's Tests line reports the executed count
the script printed for each capture.

The LAST action is this HANDBACK block:

```text
HANDBACK
Gate verdict: <actual verdict, or NOT RUN with the reason>
Tests: <runner-reported count and result, or NOT MEASURED with the owning tool named>
Commit hash: <git-reported hash; current HEAD versus a new commit>
Findings:
<one finding per line, or none>
Deviations from the prompt:
<one deviation per line, or none>
```
