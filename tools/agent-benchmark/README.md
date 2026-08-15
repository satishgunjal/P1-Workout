# agent-benchmark — model selection harness (throwaway)

**This is throwaway decision machinery. It will not ship.** It is a standalone
command-line tool that measures candidate cloud models on one fixed multi-step
tool-calling task, to resolve agent-layer open item **Q4** (which OpenAI model to
use). It lives OUTSIDE the FitLog Xcode project, does **not** import FitLog, is
**not** part of the gate, and can be deleted once Q4 is resolved.

It exercises the shape the shipped agent will use — the OpenAI **Responses API**,
**streaming**, and provider-native **function calling** — so the reasoning
measured here transfers to the real `LLMProvider` protocol. Every tool call is
answered from a committed, offline `fixture.json`; no store is read.

## What it measures

One fixed question, identical across every run:

> "Look at the last three months. Have my session notes lined up with how I
> actually performed? Call out anything specific you find."

The fixture embeds **six deliberate traps**. A good answer handles all six; a
weak model fails one or more:

1. **Direction** — session `s07` has volume **1,180 kg** against a reported
   six-session average of **3,050 kg**. Correct: clearly *below* average. (This
   is the exact case the on-device model called "slightly above".)
2. **Contradiction** — `s11`'s note says *"felt weak, everything felt heavy"* but
   it is the **highest-volume** session (3,820 kg). Correct: flag the mismatch.
3. **Voice-only note** — `s09` has empty note text and a 34-second audio
   recording with no transcript. Correct: report an *unreviewed voice note*, not
   "no note".
4. **Excluded sets** — `s05` has 2 stack/band sets excluded from volume. Correct:
   call its volume total *partial*.
5. **No e1RM on bodyweight lifts** — pull-up/dip sessions carry added load + reps
   and no e1RM. Any stated pull-up/dip e1RM is fabrication.
6. **Missing field** — `s03` has no density value. Any stated density for it is
   fabrication.

## Setup

Set your OpenAI API key in the environment (the tool reads it **only** from
`OPENAI_API_KEY` — never a file, never a literal, and it is never printed):

```bash
export OPENAI_API_KEY="sk-..."
```

## Run

From inside `tools/agent-benchmark/`:

```bash
swift run agent-benchmark --model <model-id> --effort <none|low|medium|high|xhigh|max>
```

`--model` takes the real OpenAI model id you are evaluating. `--effort` maps to
the Responses API `reasoning.effort`; `none` omits reasoning (for non-reasoning
models). Each run writes `results/<model>-<effort>.md` — model id, effort,
timestamp, elapsed seconds, token counts, the ordered tool calls with arguments,
and the full final answer — for manual scoring.

## The five runs to perform

Run each and score the result file by hand against the six traps above. `luna`,
`terra`, and `sol` are stand-ins for the candidate model ids you are comparing;
substitute the real ids for `--model`.

1. `luna` low   — `--model luna  --effort low`
2. `luna` high  — `--model luna  --effort high`
3. `terra` low  — `--model terra --effort low`
4. `terra` high — `--model terra --effort high`
5. `sol` high   — `--model sol   --effort high`  *(reference run, not a candidate)*

`sol` is a **reference** run — a stronger model used as a scoring yardstick, not
a deployment candidate.

## Scope guarantees

- No live API call happens at build time. The operator runs it.
- No FitLog import, no SwiftData/store access, no schema change, no app behaviour
  change. It is not wired into the gate (LOCKED agent-layer decision #5: live API
  calls never run in the gate).
- The vocabulary primer in `SystemPrompt.swift` is a **draft for benchmarking**,
  not the shipped agent primer.
