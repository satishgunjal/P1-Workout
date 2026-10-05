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
   `-collect-test-diagnostics` and `-only-testing:`. WHY: parallel workers and post-failure diagnostics
   make single-test runs slow and non-deterministic.
3. **One simulator, clean.** If any plant runs tests: boot the pinned simulator ONCE, confirm it is ready,
   and reuse it with its explicit `id=` destination; uninstall the app first so the run starts from a clean
   install.

## The rules

1. **Inline, in the main session — never a subagent.** A subagent can stall on a backgrounded build and
   hand back with the tree still planted. Never invoke `/gate`, touch `.claude/.gate-passed`, or commit.
2. **One plant at a time, strictly in sequence.** Nothing else may touch the tree while a plant is in.
3. **Each plant, in this order:**
   - make the edit as an exact, single-occurrence change, and diff it against the tested blob before running;
   - run ONLY the plant's named test(s): `xcodebuild test` with `-parallel-testing-enabled NO`,
     `-collect-test-diagnostics never`, `-only-testing:<id>` and the pinned `id=` destination — or, when the
     plant names a check command instead (for example a device build plus a binary inspection), run exactly
     that command;
   - confirm it is RED **for the intended reason** (the named assertion or check fails, not a build error or
     an unrelated test);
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
8. **Stop conditions.** An unexpected pass of a NAMED test, an unrelated failure, a build error, a timeout or
   an indeterminate run → let it finish (or terminate it), restore, verify, STOP and hand back.
   One exception: a SECONDARY test named only as a cross-check may stay green while the named test goes
   RED, provided you identify why (for example, it asserts nothing about that property) — report it as a
   test gap and continue.
9. **Background runs.** If a command goes to the background, follow it to completion before restoring or
   starting another plant.
10. **Screenshots must not change.** After every UI-test run, compare the hashes of `screenshots/**` with
    the tested tree.
11. **Output stays outside the repo.** Logs, result bundles and DerivedData go to scratch. Preserve each
    command's real exit status, and bring back only concise verdicts and failure evidence.
12. **Never plant a string-level test** (one that asserts prompt or description text) — it proves only the
    string. If the list includes one, ask before planting it.

## Finish

- Confirm the full working tree matches the tested tree again (same hash as the precondition).
- Run every planted test FILE once on the restored tree — all green.
- Uninstall the app from the pinned simulator and delete the scratch DerivedData.

## Report

For each plant, one line: **id | violation | test(s) or check | observed failure | RED or INERT |
restoration byte-identical (yes/no)**. Then the finish checks.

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
