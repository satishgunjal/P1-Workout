# agent-report (11c-report)

Turns raw golden-run JSON (the `GoldenRunRecord` the Build 11c harness writes) into a readable per-run report
with **cost**. Reads JSON only — **no model call, no API key, no network, no gate spend.** Standalone (like
`tools/agent-benchmark`): OUTSIDE the FitLog Xcode project, not in the gate.

**Prices live HERE**, not in `AgentConfiguration` (the app's single-price Build 6 decision is untouched —
reopened for this report's per-model table, not overturned). The table is dated + sourced; rates are
SHORT-CONTEXT. A case whose input tokens exceed 272K is FLAGGED and left uncosted (long-context meter applies);
an unknown model id is FLAGGED ("no price for <id>") rather than costed zero.

Answer **quality stays a human read (Q10)** — the report places each answer beside the case's `knownGood`; it
does NOT grade.

## Run

```
cd tools/agent-report

# newest run in ~/fitlog-golden-runs:
swift run agent-report

# a specific run file:
swift run agent-report ~/fitlog-golden-runs/gpt-5.6-terra-low-<runId>.json

# the committed synthetic sample (reproducible, no real data):
swift run agent-report sample-run.json

# several runs → per-case side-by-side (model-swap comparison; only terra exists today):
swift run agent-report run-A.json run-B.json
```

`knownGood` is read from the committed `FitLog/FitLog/Resources/golden-set.json` (override with
`--golden <path>`). Output is Markdown to stdout — redirect to a file if you want to keep it.

## What it prints

Per case (golden-set order): tools called (names + count), tokens (in/out/reasoning), cost, duration, status,
and the answer beside `knownGood`. Then run totals (status counts, token totals, total cost, total + median
duration) and a FLAGS list (unknown model, >272K long-context case, non-completed status, golden-set-version
mismatch).
