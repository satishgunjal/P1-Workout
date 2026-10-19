---
description: Plant-and-catch — plant each listed defect in the gated tree, prove its test or check goes RED for the intended reason, restore byte-identical. Inline, one plant at a time; never gates or commits.
disable-model-invocation: true
user-invocable: true
argument-hint: "<plant list: per plant — id · the defect and where · the test(s) or check command that must go RED · the intended reason>"
---

# /plant — plant-and-catch

A green test only proves something if it goes RED when the property it guards is broken. This command
plants each listed defect into the tree the last green gate tested, runs only that plant's named test(s)
or check, confirms the failure is the intended one, and restores the file byte-identical before the next
plant.

## The plant list

$ARGUMENTS

**Step 0 — read the list back.** Before anything else, repeat the plant list above back verbatim and check
it against the operator's message. If it is empty, cut short, or missing a plant's test or reason, STOP
and ask — a plant without a named test and intended reason cannot be judged RED or INERT.

Shared facts — the pinned simulator, the tree-hash comparison, the restore-and-verify snippet, where
scratch output goes — are stated once in `.claude/agents/README.md` ("Shared procedure facts"). Use them
from there.

## Preconditions

1. **The tree is the tested tree.** Hash the working tree the way `gate-pass.sh` does and compare it with
   `refs/gate/last-tested`; report both hashes. If they differ, STOP — a plant on an untested tree proves
   nothing about what the gate passed.
2. **The flags are accepted.** Confirm `xcodebuild -help` lists `-parallel-testing-enabled`,
   `-collect-test-diagnostics` and `-only-testing:` — `scripts/run-named-tests.sh` passes all three. WHY:
   parallel workers and post-failure diagnostics make single-test runs slow and non-deterministic.
   Every test named in the plant list is written as a full identifier, `FitLogTests/<Class>[/<method>]`
   or `FitLogUITests/<Class>[/<method>]`. A list that gives a bare class or method name is resolved to
   that form before the first plant, by finding the ONE class (and target) in the source that declares
   it; if none or more than one does, STOP and ask. WHY: a bare word read the wrong way ran zero tests,
   printed "** TEST SUCCEEDED **" and exited 0, three times in one /plant ((eo), 2026-10-18).
3. **One simulator, clean.** If any plant runs tests: boot the pinned simulator ONCE, confirm it is ready,
   and reuse it with its explicit `id=` destination; uninstall the app first so the run starts from a clean
   install.

## The rules

1. **Inline, in the main session — never a subagent.** A subagent can stall on a backgrounded build and
   hand back with the tree still planted. Never invoke `/gate`, touch `.claude/.gate-passed`, or commit.
2. **One plant at a time, strictly in sequence.** Nothing else may touch the tree while a plant is in.
3. **Each plant, in this order:**
   - make the edit as an exact, single-occurrence change, and diff it against the tested blob before running;
   - run ONLY the plant's named test(s), ALWAYS through `scripts/run-named-tests.sh --label <plant id>
     --out <scratch> --derived-data <scratch>/dd <identifier>…` — never a bare `xcodebuild test`, and never a
     helper of your own. The script runs `xcodebuild test` with `-parallel-testing-enabled NO`,
     `-collect-test-diagnostics never`, one `-only-testing:` per identifier and the pinned `id=` destination,
     into a fresh result bundle, and reads that bundle. Or, when the plant names a check command instead
     (for example a device build plus a binary inspection), run exactly that command — but a check command
     that RUNS TESTS still runs them through the script, never through its own `xcodebuild test`;
   - read the script's exit code DIRECTLY. **Never pipe or chain the script in a way that hides its exit
     code** — `… | tail`, `… | grep`, `… || true` all replace it, usually with 0, so a RED or INVALID run
     would read as INERT. Run it on its own, with its output sent to a file (`… > <scratch>/<plant>.out 2>&1`),
     take its exit code from `$?` straight after, then read the file (or the script's own `log=` file). If the
     output must be shortened on screen instead, use `set -o pipefail` AND read the script's own status from
     the pipe — `${PIPESTATUS[0]}` in bash, `$pipestatus[1]` in zsh — never the pipe's. The file is the
     recommended way: nothing stands between the script and its exit code. Then: **1** = the named tests ran
     and at least one FAILED — a RED candidate;
     **0** = they ran and passed — the plant is INERT (rule 6) or a stop (rule 8); **2** = INVALID — zero
     tests executed, the result "unknown", a build error, an identifier rejected or matched nothing, or a
     method that ran other than once — it proves nothing and is NEVER counted as RED or as green; any other
     value = a tool error. Exit 2 or a tool error is a stop (rule 8);
   - on exit 1, confirm it is RED **for the intended reason** (the named assertion or check fails — the
     script prints each failed test with its failure messages — not an unrelated test);
   - restore, verify byte-identity, then move to the next plant.
4. **Rebuild on every plant** (`xcodebuild test`, never `test-without-building` across plants) — a stale
   build would test the previous plant's code.
5. **Restore** with `git restore --source=refs/gate/last-tested --worktree <file>`, then confirm the file
   matches `refs/gate/last-tested:<path>` byte for byte. Never `git checkout --`: it can restore the
   pre-slice HEAD blob instead of the tested one.
6. **Make sure the defect really diverges.** If a plant could produce the same result as the correct code,
   run it and see. If it is INERT (the test stays green), substitute a defect that breaks the SAME property,
   and never count the inert plant as proof.
7. **Shared sites and redundant guards.** When several tests share one defect site, apply it once, run them
   all, restore once. When guards are redundant, plant them all together first, then each alone — one
   guard alone staying green is expected redundancy: report it, but don't count it as proof.
8. **Stop conditions.** An unexpected pass of a NAMED test, an unrelated failure, a build error, a timeout,
   an indeterminate run, the script's exit 2 (INVALID) or a tool error → let it finish (or terminate it),
   restore, verify, STOP and hand back.
   One exception: a SECONDARY test named only as a cross-check may stay green while the named test goes
   RED, provided you identify why (for example, it asserts nothing about that property) — report it as a
   test gap and continue.
9. **Background runs.** If a command goes to the background, follow it to completion before restoring or
   starting another plant.
10. **Screenshots must not change.** After every UI-test run, compare the hashes of `screenshots/**` with
    the tested tree.
11. **Output stays outside the repo.** Logs, result bundles and DerivedData go to scratch (the script
    refuses an `--out` inside the repo). Preserve each command's real exit status, and bring back only
    concise verdicts, the executed count and failure evidence.
12. **Never plant a string-level test** (one that asserts prompt or description text) — it proves only the
    string. If the list includes one, ask before planting it.

## Finish

- Confirm the full working tree matches the tested tree again (same hash as the precondition).
- Run every planted test's CLASS once on the restored tree, through the script, by its full identifier
  (`FitLogTests/<Class>`, one per class the plants named — never a file name or a bare class name): exit 0,
  with the executed count reported.
- Uninstall the app from the pinned simulator and delete the scratch DerivedData and the script's run folders —
  the script deletes nothing itself. Delete ONLY the exact `run_dir=` paths this /plant's runs printed, one by
  one — never by glob or pattern (`…/run-named-tests/*`, `<label>.*`): another session's run folders can sit
  beside them.

## Report

For each plant, one line: **id | violation | test identifier(s) or check | script exit code and executed
count | observed failure | RED or INERT | restoration byte-identical (yes/no)**. Then the finish checks,
with the finish run's executed count. The HANDBACK's Tests line reports the executed counts the script
printed (per plant and for the finish run), never a count from memory.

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
