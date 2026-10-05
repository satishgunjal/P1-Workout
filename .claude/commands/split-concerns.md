---
description: Two concerns that share files — park the in-flight work in a stash with a manifest, build, gate and commit the second concern on a clean tree, then restore the first region by region.
disable-model-invocation: true
user-invocable: true
argument-hint: "<the two concerns (which is in flight, which comes first) · the files they share>"
---

# /split-concerns — two concerns sharing files

Each commit should hold one concern, and each concern should pass its own gate. When two concerns edit the
SAME files, explicit staging cannot separate them, so the in-flight concern is parked while the other is
built, gated and committed on its own.

## The concerns

$ARGUMENTS

**Step 0 — read it back.** Repeat the concerns and shared files above back verbatim and check them against
the operator's message. If anything is missing, STOP and ask.

**First, check the files really overlap.** If the two concerns touch DISJOINT files, explicit per-file
staging (`/stage`, step 5.6) is enough and this command isn't needed — say so and stop.

Shared facts — the tree-hash comparison and where scratch output goes — are stated once in
`.claude/agents/README.md` ("Shared procedure facts").

## The rules

1. **Manifest first, outside the tree.** Before stashing, save to scratch: the full diff (`git diff`, plus
   the content of any untracked file that belongs to the in-flight work), the file list with line counts
   (`git diff --stat`), and the working-tree hash. WHY: it is the only record to verify the restore against.
2. **Stash** — with `-u` if any untracked file belongs to the in-flight work, so nothing is left behind.
3. **Confirm the tree is clean** and the shared files are back at their committed content.
4. **The second concern** is then built on the clean tree, gated, and committed on its own.
5. **Pop the stash only AFTER that commit lands.**
6. **Verify the restore region by region** against the manifest — every changed region of every file is
   present as recorded — not by whole-tree hash, because the tree now sits on a new base and the hash is
   expected to differ.
7. **Drop the stash only after the restore is verified.** Until then it is the backup.
8. **Never use `git add -p`** to split two concerns out of one file — a hand-picked hunk set is a tree no
   gate has tested.
9. **When both concerns added a top entry to the same doc**, keep both — and check that any LOCKED decision
   amended by the first commit survived the merge.

## Report

The manifest location and hash; the stash ref; the second concern's commit hash; the restore check (each
file and region: present yes/no); whether the stash was dropped.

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
