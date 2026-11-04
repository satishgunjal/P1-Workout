# load-model screenshots — read this before judging them stale

These six captures document the **load model** (stack / band / bodyweight / added / assisted /
external) shipped in **Phase 4 Build 3d**. Owner doc: `docs/features/load-model.md`, where the
decision below is LOCKED.

## What they are

- **Captured BY HAND** on 2026-08-10, commit `d51ae8c`, on an **iPhone 17 Pro Max** simulator, dark.
- **1320 × 2868** — not the **1206 × 2622** (iPhone 17) that `scripts/regen-screenshots.sh` pins.

| File | What it documents |
| --- | --- |
| `load-model-01a-logger-stack-position-dark.png` | the stack-position stepper (min 1, no cap) |
| `load-model-02b-logger-band-field-disabled-dark.png` | band free-text with Log Set disabled on an empty label |
| `load-model-03c-logged-stack-notation-dark.png` | a logged set reading `Stack 5 × 5` |
| `load-model-03d-logged-band-notation-and-chip-dark.png` | a logged `Green × 5` plus the carry-forward chip |
| `load-model-04d-session-total-excluded-note-dark.png` | the session total with "2 sets not counted (stack/band)" |
| `load-model-05e-bundled-barbell-unchanged-dark.png` | the bundled barbell control, unchanged |

## Their CONTENT is authoritative. Their SHELL CHROME is not.

The load-mode behaviour in these frames is real and verified, and these are the only committed
captures of it.

**The chrome around it is out of date and will stay out of date.**
`load-model-04d-session-total-excluded-note-dark.png` shows the pre-Phase-5.2 **four-slot** tab bar
(`Today · History · Progress · Analytics`) instead of today's five slots with **Stats** and **Coach**.
Read the load-mode content; ignore the tab bar.
The five logger frames (`01a`, `02b`, `03c`, `03d`, `05e`) also show the logger's old target line ("First time — set
your baseline"), which the "Last time" block replaced on 2026-11-04 (`docs/features/logger.md`) — out of date in the
same way; ignore it.
It also shows History's old long date in the session detail's title and header ("Aug 10, 2026" / "Monday, August 10, 2026"), not HI7's current "Mon · Aug 10" form (recorded 2026-10-18) — out of date like the tab bar, and not what this frame documents; ignore it.

## Why they are not simply regenerated

1. **No UI test emits them.** No `shot()` name in `FitLogUITests` mentions stack, band, or load
   (verified 2026-08-20 and again 2026-08-21). `scripts/regen-screenshots.sh` therefore **aborts** on a
   `load-model` selector rather than silently reporting them missing.
2. **The device differs.** Even with a suite, a run today would produce 1206 × 2622 files — different
   images, not refreshed ones.

**Deleting them was considered and rejected** (`docs/decisions.md` 2026-08-20): they document real
behaviour nothing else captures, and the gap is in the tooling, not the images.

## What would change this

**A load-model UI screenshot suite** that emits these shots. That is the real fix, and it is
**phase-boundary work — deliberately not a Phase 5.2 task**, since 5.2 is the agent layer and this
folder covers the Phase 4 load model.

Until that suite exists, this is a **decided, stable state with a reopen condition** — not an open
question. A reviewer flagging the stale tab bar here is observing something already recorded, not
finding something new.

**These frames are HAND-CAPTURED, so their drift is an OBSERVATION, never a violation** (operator,
2026-11-04; the rule is in `.claude/agents/ui-reviewer.md`): stale chrome or stale content here is
reported as a coverage note, and the load-mode behaviour itself is judged from the code.
