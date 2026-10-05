---
description: Post-compaction context check — answer six state questions from memory, THEN verify them against git and report any mismatch. Read-only; changes nothing.
disable-model-invocation: true
user-invocable: true
argument-hint: "(no arguments)"
---

# /context-check — the post-compaction read-back

After a context compaction, the summary can be wrong in ways that only show up later. This check makes
the gaps visible early: answer from memory first, then compare with what git says. Answering after
looking would hide exactly the gaps this exists to find.

**Read-only — change nothing.** No edits, builds, tests, stashes or commits.

## PART A — from memory only

Do NOT run Part B's commands (or read any file) before answering all six:

1. The current HEAD, and whether the tree is clean.
2. The last three commits, and what each delivered.
3. Which device checks are done, and which are pending.
4. The next three items, in order.
5. Any stash, uncommitted work or planted defect. (There should be none.)
6. The active gotchas.

## PART B — verify

Now run `git status --short`, `git log --oneline -3` and `git stash list`, and report every mismatch with
Part A (or "none").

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
