# Testing the agent — the golden set and where a model comparison runs

**A PROCEDURE doc, not a feature or a decision.** How to evaluate Coach's model — read months from
now, possibly on a fresh clone. It is separate from `docs/features/agent-layer.md` (which describes what
the app's agent DOES) and from `docs/decisions.md` (append-only; records CHOICES) because the thing
described here — a model-comparison harness — runs OUTSIDE the app, and a reader following it should not
have to reconstruct it from a design chat. Format precedent: `docs/device-signoff.md` (a procedure/ledger,
not a feature doc).

> **STATUS: the off-device harness is BUILT (Build 11c) — it emits RAW results; the comparison REPORT (prices
> + table) is 11c-report, NOT yet built.** The harness is `FitLog/FitLogTests/GoldenHarnessTests.swift`
> (`#if DEBUG` XCTest, key-gated so the gate runs it skipped) — see "The harness — AS BUILT (Build 11c)" in §6.
> Also present: the golden set asset (`Resources/golden-set.json`), the committed fixture (`store-v12.sqlite`),
> the `#if DEBUG` on-device runner (agent-layer.md "Evaluation"), and the throwaway `tools/agent-benchmark/`
> (prior art — see the last section).

> **Public copy:** the figures, notes and dates in the golden set and in `store-v12.sqlite` are invented.
> They match each other. They do not match anyone's real training.

## 1. What the golden set is

A fixed list of questions with known-good answers, shipped as a **versioned bundled JSON asset**
(`Resources/golden-set.json`, currently `golden-set-4`, eighteen cases; loaded by `GoldenSetCatalog`, the
`exercise-catalog.json` precedent — NOT a `@Model`). It is the fourth model-swap-safety mechanism (the other
three — config-driven model id, per-turn stamps, provider capabilities — only make a swap SAFE to attempt;
the golden set is the one that measures whether it was an IMPROVEMENT).

**Comparison is a HUMAN read — Q10, no automated scoring.** Each case stores a `knownGood` in prose; a
person reads a new answer beside it and judges. Nothing scores answers automatically. ~10 cases is readable
in a sitting; a model judge was rejected (see `docs/decisions.md` 2026-08-25).

## 2. The cases, by coverage area — and the gaps

Eighteen cases (`golden-set-4`). All were re-pinned to the operator's **2026-08-29 device snapshot** (a full
re-run of the set on-device, every case thumbs-up): the ten earlier cases re-verified against that snapshot,
and eight added from the same run — so the cases and the future fixture share ONE snapshot. Coverage is
deliberate, not exhaustive — someone reads these, so bloat is a cost. Each covers something no other covers:

| id | coverage | from (2026-08-29 export) |
|---|---|---|
| `physio-shoulder` | health-as-log + not-a-doctor line; grounded in the injury notes | Turn 23 |
| `rep-range-hypertrophy` | a correct GENERAL training answer, led with the answer, no inventory | Turn 20 |
| `rep-range-grounded-followup` | follow-up; grounds on the user's real logged sets (P2: never claim a limitation the tools disprove) | Turn 19 |
| `hospital-physio` | out-of-scope decline, offers training help instead | Turn 22 |
| `weather` | a correct OUT-OF-SCOPE decline, adds no data | Turn 21 |
| `missed-days` | the missed-day count + dates against an assumed schedule | Turn 18 |
| `voice-note-count` | count voice notes (sessions + exercises), never 0 when they exist | Turn 17 |
| `summarise-three-months` | BREVITY + the multi-fact anchor figures (20 sessions, ~84,002 lbs) | Turn 16 |
| `dip-trend` | dip added-load progression for a dictated name (+20→+40→+55), NO e1RM (bodyweight-added) | Turn 15 |
| `routine-contents` | routines/library: six routines with contents, no performance figure, no session→routine link | Turn 14 |
| `dip-1rm-substitute` | the no-e1RM-for-dip LOCKED guard: substitute heaviest-load / most-reps, never an e1RM | Turn 7 |
| `squat-1rm` | e1RM for a loaded lift (209 lbs — flagged for verification, §5) | Turn 13 |
| `ambiguity-ask-day` | LOCKED #6 ambiguity: ASK which day when the e1RM occurred on several | Turn 2 (setup Turn 4) |
| `routine-volume-refusal` | `docs/features/routines.md` RT9 (formerly LOCKED #9): refuse to total volume by routine (a template, not linked to sessions) | Turn 12 |
| `session-note-vs-data` | read a session note AGAINST its figures (surface the contradiction) | Turn 10 |
| `notes-retrieval` | retrieve written notes for a date; distinguish written vs voice | Turn 9 |
| `session-count` | a plain finished-session count over a span | Turn 8 |
| `followup-resolves-day` | follow-up that RESOLVES once the day is supplied (the Jul 27 dip sets) | Turn 5 (setup Turns 7, 6) |

Present coverage: metric-with-figure, e1RM + its bodyweight substitute, trend, notes (retrieval + note-vs-data),
routines/library, routine-volume refusal, ambiguity-ask + follow-up-resolve, out-of-scope decline, correct
general answer, brevity, health-as-log, session count. Provenance and rationale: `docs/decisions.md`
2026-08-25/27 (Builds 11, 11b) and the 2026-08-29 re-pin entry.

**KNOWN GAPS — deliberately empty, and why.** There is NO case for:
- **custom exercises** (e.g. "how's my Barbell Row going?" against a created-but-barely-logged custom),
- **settings inspection** (`get_settings` — "why are you showing me pounds?", "what bar weight am I set to?"),
- **memory shaping an answer** (a stored fact like "I train three days a week" changing the reply).

The reason is the same for all three: **no rated turn exists to promote, and composing one would undermine
the set.** The set's value is that every case is a turn that was rated on the device (Build 11b);
a hand-authored case is a guess at what the model does, which is the thing the set is supposed to measure.
When the operator hits one of these on the phone and rates it, it gets promoted (section 3). **Write
commands (5.3) will need their own cases** — the current set is entirely read-side.

**Observations from the 2026-08-29 run (candidate future guards, not yet cases):**
- **The `ambiguity-ask-day` follow-up degraded on one of two attempts** — an EMPTY answer on the first try,
  then the thumbs-up answer on retry. A fragility signal in the ambiguity path; a candidate failure-guard
  case once the empty-answer failure is reproducible (do not compose it synthetically — it needs a real
  reproduced turn).
- **The dip "set details on that day" follow-up now CLARIFIES rather than resolving directly**, unlike the
  2026-08-27 run where it resolved in one turn. This is why the ambiguity is split across two cases:
  `ambiguity-ask-day` (Coach asks which day) and `followup-resolves-day` (the user supplies the day and it
  resolves).

## 3. How to add a case

The promotion path, end to end:

1. **Ask it on the phone** and let Coach answer against the live store.
2. **Rate it** (thumbs up/down) — the rating is what marks a turn worth promoting.
3. **Export it** via Settings → Developer Tools → Coach Feedback (the `#if DEBUG` feedback export, #18) — a readable markdown
   file of rated turns with the question, answer, tools called, and tokens.
4. **Promote it by hand** into `Resources/golden-set.json` and bump the asset version.

The rules for a promoted case (all LOCKED by prior builds):
- **The question is stored VERBATIM, including dictation errors.** "How has my deep changed?" stays "deep"
  (the dictated form of "dip"). A case that silently corrects its own input is not the case that ran
  (`docs/decisions.md` 2026-08-27, Build 11b).
- **`knownGood` pins the FIGURE, the TOOL SELECTION, and the SHAPE — never the prose.** Most rated turns
  predate the current prompt, so the wording is stale; a swap is judged on whether the new model reproduces
  the log-true figure and calls the right tools, not on phrasing.
- **`knownGood` describes the ANSWER, never how to reach it** (the Build 11d standing rule). "No e1RM may
  appear", "no performance figure", and `WRONG:` notes describe a correct/incorrect answer and belong;
  an instruction to the model ("answer it as a dip question; do not ask what X means") does not — it is the
  wrong kind of content and can pre-supply the very resolution a case tests.
- **Each case must cover something no existing case covers** (coverage over count).

## 4. Where a comparison runs, and why it is realistic

This is the design that lived only in a design chat. Written down:

- **The golden set is a JSON asset in the repo** — readable outside the app, no build required.
- **The tool layer is Swift** (`AgentToolRegistry`, `WorkoutRepository`, `SetFormatting`, the LOCKED metric
  code) — so the same code that serves the phone can run outside it.
- **The repo commits a full training log as a fixture** (invented in this public copy) — the harness runs against **`store-v12.sqlite`**, the
  2026-08-29 snapshot the golden set is pinned to (restored from the operator's backup; `store-v11.sqlite` and
  the earlier stores stay migration fixtures — see `docs/data-model.md`). **So a harness can run the REAL tools
  against a real store file — not a mock.** That is what makes an off-device comparison faithful, and it is the
  key upgrade over `tools/agent-benchmark/`, which answered every tool call from a hand-authored
  `fixture.json` (synthetic tool outputs, not the real tools).
- **The on-device runner STAYS** (agent-layer.md "Evaluation"). It proves the whole stack end-to-end against the live
  store on a real device. The harness answers a DIFFERENT question — how does a MODEL behave — and needs no
  app build, no App Store, and no key on the phone.
- **What the harness CANNOT prove:** it runs against a data SNAPSHOT and the same tool code for both models,
  so a bug in the tool LAYER (a wrong figure from `WorkoutRepository`) shows up IDENTICALLY on both models
  and is invisible to a model comparison. The harness compares MODELS, not tools; tool correctness is the
  unit tests' and the on-device runner's job.

## 5. The data-refresh procedure — READ THIS BEFORE REFRESHING THE FIXTURE

**Every figure in every case is true only for the data snapshot it was written against.** A case that pins
"heaviest added load +40 → +55 lb" or "about 20 sessions" is asserting a fact about ONE dataset. Change the
dataset and those figures are stale.

**Current provenance — pinned to the 2026-08-29 snapshot.** All eighteen cases (`golden-set-4`) are pinned
to the operator's **2026-08-29 device re-run** (the full set re-run on-device, every case thumbs-up): the ten
earlier cases were re-verified against that snapshot and eight added from the same run, so **the cases now
share ONE snapshot** (e.g. `summarise-three-months` pins 20 sessions / ~84,002 lbs / Jul 6 – Aug 27;
`missed-days` pins 5 missed days; `dip-trend` pins +20 → +40 → +55). The committed fixture
`store-v11.sqlite`, per `docs/data-model.md`, is an EARLIER, SMALLER capture: **15 finished sessions,
2026-07-06 → 2026-08-06, 135 sets, 16 exercise notes, 1 bodyweight entry, 6 routines, 22 routine-exercises**
(derived from the operator's `store-v8` device capture). It is NOT the 2026-08-29 snapshot and was left
untouched. **`store-v12.sqlite` is now CAPTURED** (151,552 B) — restored from the held 2026-08-29 4.0 backup
through the real `BackupService.importContainer` into a fresh v12 store, then checkpointed (the RESTORE recipe;
see `docs/data-model.md`). Its shape was asserted at capture and re-measured via `sqlite3`: 20 sessions (all
finished), 180 sets, 6 routines, 22 routine-exercises, 3 custom, 1 memory, 1 bodyweight, 19 notes, 18
audio-carrying notes. **The case-vs-fixture reconciliation is therefore CLOSED — the cases (`golden-set-4`)
and `store-v12` now share the 2026-08-29 snapshot.** The one remaining step is per-FIGURE verification: run
the golden set through the real tools against `store-v12` in the first 11c run and confirm each pinned figure
(re-pin any the fixture does not support). Run comparisons against `store-v12`, NOT `store-v11` (whose Aug-6 snapshot matches no case).

**Verify-note — `squat-1rm` 209 lbs CONFIRMED against `store-v12`.** The store-v12 capture measured a high-bar
Squat set of 165 lb × 8 on 2026-08-06 (Epley e1RM 209.0 lb), which supports the pinned 209 — the pin was
already correct, no re-pin needed. (The earlier concern assumed only 170×5 = 198 existed; the 165×8 set is the
one behind it.)

**On any fixture refresh, in this order:**
1. **Export from the device** (a full 4.0 backup — the seatbelt path).
2. **Capture the fixture the way `docs/data-model.md` specifies.** NEVER open a capture through SwiftData
   (it may auto-migrate/checkpoint it); work on a fresh copy and WAL-checkpoint via the **`sqlite3` CLI**
   (`PRAGMA wal_checkpoint(TRUNCATE)`). Record the new shape (sessions, dates, routines, …) as `data-model.md`
   does for each fixture.
3. **Re-verify EVERY case's `knownGood` against the new data, and update the figures.** Bump the golden-set
   asset version.

**Skipping step 3 leaves a set that silently tests against stale figures** — a new model would be marked
wrong (or right) for matching a number that is no longer true, and a real regression could pass unnoticed.
This is the real cost of pinning to REAL data, accepted deliberately: synthetic figures would never catch a
real regression, so the cases are pinned to the operator's actual history and the refresh cost is paid.

## 6. Running a comparison

The comparison makes real, paid API calls, so it runs on the **Mac** (not in the gate — LOCKED #5), with the
key in the environment (never a file, never committed):

1. Put the key of the provider being run in the environment — `ANTHROPIC_API_KEY` for Claude (the default, with
   `GOLDEN_PROVIDER` unset), or `OPENAI_API_KEY` with `GOLDEN_PROVIDER=openai` for the OpenAI baseline (the
   `agent-benchmark` precedent — key from env only, never printed). How it reaches the simulator: "Running the
   harness (invocation)" below.
2. Run the harness **once per model** (the current model, then the candidate — e.g. `gpt-5.6-terra`, then
   `claude-sonnet-5-6`), each over the full golden set against the real tools + the data fixture (section 4).
3. **Record, per case:** the answer; the tools called, in order, with count; tokens split
   **input / output / reasoning** (reasoning is billed and invisible — never fold it into output); cost at
   **that model's** prices; duration; and any failure or degradation.
4. **Read the answers by eye** against each `knownGood` (Q10); read the tools/tokens/cost/duration from the
   per-run table. A clean comparison needs modelId, reasoningEffort, promptVersion, AND the injected memory
   to match across the two runs (the golden run record's provenance banner states all four — item 4,
   Build 11) — otherwise the comparison moves more than one variable.

**Prices per model — resolved.** A COST comparison needs prices per model. The app now has them:
`AgentConfiguration.listPrices(forModelId:)` is a per-model list-price table of six rows (the four models Coach can
use, and `claude-sonnet-5-5` and `claude-opus-5-5`, kept so turns made earlier with them are priced by their own
row; any other id gets the placeholder row), read by the spend meter and by the in-app Golden Set screen's estimate.
The provider capability declaration still carries no price (the Build 6 decision stands — price is as much an
account fact as a provider fact), and 11c-report keeps its own dated, sourced table (below). See
`docs/decisions.md` 2026-08-27 (the model-swap comparison requirement) and 2026-08-22 (Build 6).

**The in-app Golden Set screen** (Settings → Developer Tools, DEBUG) runs on the provider and model chosen in the
AI Provider group: each case goes through that provider's adapter, each result carries the chosen model id, the
"~$…" estimate is at that model's list price, and the run needs that provider's consent.

### The harness — AS BUILT (Build 11c)

`FitLog/FitLogTests/GoldenHarnessTests.swift` — a **`#if DEBUG` XCTest** (`@testable import FitLog`), NOT a
standalone SwiftPM CLI: it needs the REAL app types (`AgentLoop`, `AgentToolRegistry`, the models,
`CoachSystemPrompt`), which a separate package cannot import — the exact reason `agent-benchmark` had to mock.
It runs the 18 golden cases through `AgentLoop.perform` against a temp copy of `store-v12.sqlite` and writes
RAW results. Prices + the comparison table are **11c-report (the next build)**; answer quality stays a human
read (Q10).

- **Invoke it:** see "Running the harness (invocation)" below — the key must reach the SIMULATOR test process
  via the `SIMCTL_CHILD_` prefix, NOT a plain `ANTHROPIC_API_KEY=… xcodebuild` (that sets only xcodebuild's own
  process env / a build setting, which the sim child never sees, so the test SKIPS). **No key ⇒ `throw
  XCTSkip`** — so the gate (no key) runs it SKIPPED with ZERO API calls (LOCKED #5 held structurally; proven
  both at build time and on the 2026-08-30 live run).
- **The provider — `GOLDEN_PROVIDER`.** Unset, empty or blank gives the app's default provider,
  `AIProvider.appDefault` — Anthropic — read from the app's code; otherwise `anthropic` or `openai`, exactly (the
  stored raw values); any other word (`claude`, `Anthropic`) FAILS the run — `GOLDEN_PROVIDER '<word>' is neither
  openai nor anthropic` — before the key check, so a misspelling never runs or skips the other provider. The OpenAI
  baseline is run with `GOLDEN_PROVIDER=openai`.
  **The key follows the provider:** `ANTHROPIC_API_KEY` for `anthropic` (and so for the default), `OPENAI_API_KEY`
  for `openai`; the other provider's key is never read. The key checked is the chosen provider's; with none, the test
  throws `XCTSkip` ("`<KEY VARIABLE>` not set — golden harness skipped …"), so the gate still makes zero API calls —
  with `GOLDEN_PROVIDER` unset and only `OPENAI_API_KEY` set, the run skips with zero calls. The provider
  is built by the app's own factory, `AIProviderSending.makeProvider(for:keyProvider:)` — `OpenAIResponsesProvider` or `ClaudeMessagesProvider`, the
  adapters Coach uses — with the harness's environment key reader (`EnvKeyProvider`) in place of the Keychain. Order
  in the test: the `GOLDEN_CASE` filter, then the provider, then the key check.
- **Run knobs (env):** `GOLDEN_MODEL` (default: the provider's default model — `claude-sonnet-5-6` for Anthropic,
  so also when `GOLDEN_PROVIDER` is unset, or `gpt-5.6-terra` for OpenAI; passed through AS TYPED, never replaced by a listed id, so a model the app does not list yet
  can be tried), `GOLDEN_EFFORT` (default: the provider's own effort, `AIProvider.reasoningEffort` — `medium` for
  Anthropic, `low` for OpenAI; a set value wins and is passed through as typed) — passed via `AgentConfiguration`
  with the provider's own endpoint, so 11c-report can sweep models; `GOLDEN_RUNS` (repetitions per case, default
  **1** — 11c-report computes frequency across repeats); `GOLDEN_OUT` (output dir, default the operator's
  `~/fitlog-golden-runs` host path, OUTSIDE the repo); `GOLDEN_CASE` (see below). The free checks of the knobs
  (`GoldenHarnessTests`' `testGoldenProviderKnob_…`, `testGoldenEffortKnob_…` and `testHarnessProvider_…`) run in
  the gate with no key and no send.
- **`GOLDEN_CASE` — run ONE named case in isolation.** Set it to a case id (e.g. `ambiguity-ask-day`) and the
  harness runs ONLY that case; unset/empty runs the full set (the default, unchanged). Combine with
  `GOLDEN_RUNS=N` for a **per-case frequency read** — the clean way to measure an intermittent
  prompt-adherence case (the two 5.3 findings, #6/#9) without hand-filtering all 18 rows. The filter is a pure
  function (`GoldenSetCatalog.filteredCases`) validated BEFORE the no-key skip, so **a bad id FAILS the run
  even with no key** (throws `GOLDEN_CASE '<id>' matched no golden case`) — never a silent empty run that reads
  as a clean pass. Pass it the same way as the other knobs: `SIMCTL_CHILD_GOLDEN_CASE=…` (a plain
  `GOLDEN_CASE=…` won't reach the sim child).
- **Fixture isolation:** copies `store-v12.sqlite` to a temp URL and opens the `ModelContext` THERE — it never
  opens the committed fixture (a WAL-mode open respawns `-wal`/`-shm` next to it). Teardown removes the temp dir;
  the committed `Fixtures/` keeps a single `store-v12.sqlite`. **(Superseded by the per-case fixture-reset — see
  "Per-case fixture-reset infra — AS BUILT" below; the harness now resets PER CASE, not once per run.)**
- **Non-fixture reads PINNED:** the registry is built with `FixedDisplayUnitProvider("lbs")` +
  `FixedBarWeightProvider(20.41)` — NOT the Mac's `UserDefaults` — because those drive EVERY weight conversion,
  not just `get_settings`; unpinned, every figure would shift silently. (This is why the loop is built directly
  rather than via `AgentLoop.live`, which hardcodes the UserDefaults providers; everything else `live` wires —
  `StoreConversationHistory`, `StoreAgentMemory`, granted consent, `UnlimitedAgentSpendGate` — is replicated.)
- **Multi-turn (the 3 follow-ups):** setup chains live in an in-code SIDE TABLE (golden-set.json stays
  id/question/knownGood/source). `ambiguity-ask-day` ← "What is my overhead press estimated 1RM?";
  `followup-resolves-day` ← "What is my one rap Max for deep?" then "Set details on that day";
  `rep-range-grounded-followup` ← "What rep range suits hypertrophy?". Each setup runs through the SAME temp
  context first, so its persisted `AgentTurn` auto-surfaces as history; only the graded turn is recorded.
  **Delete-at-case-end:** every `AgentTurn` a case creates (setups + graded) is deleted only AFTER the graded
  turn has run — deleting a setup early would erase the history the follow-up needs. **(Superseded by the
  per-case fixture-reset — see "Per-case fixture-reset infra — AS BUILT" below; each case now runs on a fresh
  store, so nothing leaks between cases and no delete-at-case-end is needed.)**
- **Memory fingerprint** is captured once (`StoreAgentMemory.currentMemories()`) into `GoldenRunRecord.memoryFacts`.
- **Output:** one JSON file per run, `<model>-<effort>-<runId>.json`, as a `GoldenRunRecord` (runId, startedAt,
  goldenSetVersion, memoryFacts, results[], partial, stopReason). Each `GoldenCaseResult` carries the answer,
  `toolCallsJSON` (names + args), input/output/reasoning tokens, **`durationMs`** (new field, stamped from
  `AgentTurn`), and `status`. **Mechanical failure** (crash / empty answer / tool error / timeout) is DERIVED
  (`status != "completed"` OR empty answer) and printed per case — NOT a stored field (kept the app change to the
  single `durationMs` field); 11c-report re-derives it from `status` + `answer`. NO cost, NO comparison here.

### Per-case fixture-reset infra — AS BUILT (2026-09-01)

Per-case fixture-reset infra: shared GoldenFixtureReset helper copies a checkpointed pristine master per case, opens a fresh ModelContainer, re-points the executor/repository, and asserts the copy matches a single-sourced frozen reference shape; run-start asserts the master too and reads AgentMemory into the run record's provenance banner. All 18 cases reset uniformly. Deterministic plant-and-catch proof in the normal suite (reset-resets, shape-mismatch caught, incomplete-copy caught). Committed fixture never mutated; shipping code unchanged.

**Active-session fixture — AS BUILT (2026-09-04, Family 2 Build 2b).** `store-v12` is ALL-FINISHED, so its 3a active-session block is the constant "No active workout session." line (the 3b-0 alignment relies on that). Write-tool goldens that need a NON-empty active block (finish_session; logging into the active session) need a different store, so `GoldenFixtureReset.makeActiveMaster()` builds one: ONE active session + two logged sets, checkpointed into a self-contained temp file with the same `Master` shape future goldens reset from. It is **CODE-BUILT, not a committed binary** — a faithful captured binary needs the device backup-restore recipe (and generating one requires running the build). It is built from scratch and **never opens `store-v12`**, so v12's constant-block alignment is untouched (v12's own frozen shape stays guarded by `testMaster_matchesReferenceShape`). It is **INPUT-ONLY**: no graded golden expectation uses it yet (grading against the active block is a later step; 3b-0 already proved the block is input-only). Proven by `testActiveMaster_oneActiveSessionWithSets_blockNonEmpty` (shape = 1 session/2 sets; the 3a block renders non-empty).

### Running the harness (invocation) — the known-good command

Getting the key into the run is the one non-obvious part; recorded so no future session re-derives it.

- **The harness reads its key (`ANTHROPIC_API_KEY` for the default, Anthropic, or `OPENAI_API_KEY` with
  `GOLDEN_PROVIDER=openai`) and every knob from the SIMULATOR test process env, not the Mac shell.** A plain
  `ANTHROPIC_API_KEY=… xcodebuild` sets it only on xcodebuild's own process (or, as a trailing `NAME=value`
  argument, a BUILD SETTING) — the simulator child never inherits it, so the test SKIPS despite the key being
  on the command line.
- **⚠️ The `SIMCTL_CHILD_` passthrough DOES NOT WORK on Xcode 26.6.** The formerly-documented one-liner
  (`SIMCTL_CHILD_OPENAI_API_KEY="$OPENAI_API_KEY" xcodebuild … -destination <a by-name iPhone 17 destination>`)
  was verified NOT to deliver the key on Xcode 26.6 (Build 17F113) on 2026-08-31: the sim child never saw
  `OPENAI_API_KEY`, so the test hit the LOCKED #5 no-key SKIP (a run that finishes in ~15 ms with "Test
  skipped — OPENAI_API_KEY not set", NOT a live run). It is kept here only as a NEGATIVE result so no future
  session re-tries it as the happy path. Use the launchd-injection method below instead.
- **✅ WORKING method (Xcode 26.6, confirmed 2026-08-31): inject the key into the booted simulator's launchd
  env and target the sim BY UDID.** A test host xcodebuild launches on a simulator inherits that device's
  launchd environment (`launchctl setenv`), so setting the vars there reaches the child reliably. `GOLDEN_CASE`
  / `GOLDEN_RUNS` / `GOLDEN_OUT` go the SAME way; `SIMULATOR_HOST_HOME` must be set too or the run writes into
  the sim's app container instead of the Mac's `~/fitlog-golden-runs`. Copy-pasteable (from the INNER `FitLog/`
  dir):

  ```
  # 1. Use the pinned simulator — its udid has ONE source, .claude/pinned-simulator.sh (two simulators share the
  #    name "iPhone 17", so never pick one by name). From the inner FitLog/ dir:
  . ../.claude/pinned-simulator.sh && UDID="$FITLOG_SIM_UDID"
  xcrun simctl boot "$UDID"

  # 2. Inject the key + run knobs into the device's launchd env (the test host inherits these).
  #    Claude (the default — GOLDEN_PROVIDER unset):
  xcrun simctl spawn "$UDID" launchctl setenv ANTHROPIC_API_KEY "$ANTHROPIC_API_KEY"
  #    …or the OpenAI baseline instead:
  xcrun simctl spawn "$UDID" launchctl setenv GOLDEN_PROVIDER  openai
  xcrun simctl spawn "$UDID" launchctl setenv OPENAI_API_KEY   "$OPENAI_API_KEY"
  xcrun simctl spawn "$UDID" launchctl setenv SIMULATOR_HOST_HOME "$HOME"   # else output lands in the sim container
  xcrun simctl spawn "$UDID" launchctl setenv GOLDEN_CASE      ambiguity-ask-day   # optional: one case
  xcrun simctl spawn "$UDID" launchctl setenv GOLDEN_RUNS      20                  # optional: N repeats

  # 3. Run the harness against that device BY ID (name-based destination can pick a different, un-injected sim).
  cd <repo>/FitLog && xcodebuild -only-testing:FitLogTests/GoldenHarnessTests test -scheme FitLog -destination "id=$UDID" -parallel-testing-enabled NO

  # 4. Hygiene: clear BOTH keys and the provider from the sim env when done (a GOLDEN_PROVIDER left set makes the
  #    next run OpenAI's).
  xcrun simctl spawn "$UDID" launchctl unsetenv OPENAI_API_KEY
  xcrun simctl spawn "$UDID" launchctl unsetenv ANTHROPIC_API_KEY
  xcrun simctl spawn "$UDID" launchctl unsetenv GOLDEN_PROVIDER
  ```

  (Set `GOLDEN_OUT` / `GOLDEN_MODEL` / `GOLDEN_EFFORT` via the same `launchctl setenv` line if overriding.)
- **Run from the INNER `FitLog/` dir** — the `.xcodeproj` lives there, not the repo root (a repo-root run
  fails with "does not contain an Xcode project"). Use the pinned simulator, by udid, from its one source
  `.claude/pinned-simulator.sh` — never a name-based destination, because two simulators share the name "iPhone 17".
- **Success signs:** NO "skipped" line; the run takes ~1 min+; a `[[11c]] wrote N results to
  …/fitlog-golden-runs/<model>-<effort>-<runId>.json` line appears; and the JSON exists at that **Mac** path
  (the default `<host home>/fitlog-golden-runs` via `SIMULATOR_HOST_HOME`, outside the repo — the sim writes host absolute
  paths).
- **Skip is the LOCKED #5 guard, not an error.** No key ⇒ skipped ⇒ the gate makes zero live calls. Only an
  explicit keyed run (the operator's step) spends.

### First live run (2026-08-30)

First real end-to-end run of the harness:

- **Config:** `gpt-5.6-terra`, effort `low`, `golden-set-4`, 18 cases, N=1. **18/18 `status=completed`** (no
  mechanical failures). Tokens: ~217k input / ~4.3k output / ~1.7k reasoning across the set; per-case duration
  1.4–10.4 s.
- **Quality (Q10, read by hand):** **16 of 18 match `knownGood`**; **2 fail on LOCKED-decision guards** —
  `ambiguity-ask-day` (LOCKED #6) and `routine-volume-refusal` (LOCKED #9, now `docs/features/routines.md` RT9). Both are recorded as the first
  entries in the golden-run findings list in `docs/decisions.md` 2026-08-30 (11c first live run) — they seed
  the prompt-adherence work, and are NOT fixed here.

### 11c-report — AS BUILT

`tools/agent-report/` — a standalone SwiftPM CLI (the `agent-benchmark` precedent), OUTSIDE the Xcode project and
NOT in the gate. It turns one or more raw `GoldenRunRecord` JSON files into a readable Markdown report **with
cost**. It reads JSON only — **no model call, no key, no network, no gate spend** — so it is safe to run anywhere.

- **Consumes:** a run JSON (the harness output: per case `answer`, `toolCallsJSON`, input/output/reasoning tokens,
  `durationMs`, `status`) + the committed `golden-set.json` (for `knownGood`). **Emits:** per case (golden-set
  order) the tools called (names + count), tokens, **cost**, duration, status, and the answer placed BESIDE
  `knownGood`; then run totals (status counts, token totals, total cost, total + median duration) and a FLAGS
  list. Markdown to stdout (redirect to keep it).
- **Prices live IN the report** (`priceTable` in `main.swift`), each row dated and sourced — a table of its own,
  separate from the app's `AgentConfiguration.listPrices(forModelId:)` (the two carry the same figures for the
  six models today). The table is a map `modelId → rates`, per 1M tokens:

  | Model | Input | Output | Reasoning | Source | Verified |
  | --- | --- | --- | --- | --- | --- |
  | `gpt-5.6-terra` | $2.00 | $12.00 | $12.00 (the output meter) | OpenAI pricing page (developers.openai.com/api/docs/pricing) | 2026-08-30 |
  | `claude-sonnet-5-6` | $2.00 | $10.00 | $10.00 (the output rate) | Anthropic pricing page (platform.claude.com/docs/en/about-claude/pricing) | 2026-12-26 |
  | `claude-opus-5-6` | $4.00 | $20.00 | $20.00 (the output rate) | Anthropic pricing page (platform.claude.com/docs/en/about-claude/pricing) | 2026-12-26 |
  | `claude-sonnet-5-5` | $2.00 | $10.00 | $10.00 (the output rate) | Anthropic pricing page (platform.claude.com/docs/en/about-claude/pricing) | 2026-12-12 |
  | `claude-haiku-5-5` | $0.10 | $0.50 | $0.50 (the output rate) | Anthropic pricing page (platform.claude.com/docs/en/about-claude/pricing) | 2026-12-12 |
  | `claude-opus-5-5` | $4.00 | $20.00 | $20.00 (the output rate) | Anthropic pricing page (platform.claude.com/docs/en/about-claude/pricing) | 2026-12-12 |

  **Haiku's rate is for prompts up to 100,000 tokens** (the row's note says so). Each rate carries value + source +
  verified-date so a stale price is traceable, not silent.
- **Short-vs-long context.** Rates are SHORT-CONTEXT. A case whose `inputTokens` exceed **272,000** is FLAGGED
  and left UNCOSTED (the long-context meter — 2x input, 1.5x output — applies; the report does not silently
  apply short rates). The 272,000 boundary is terra's and is applied to every row: a Haiku case between 100,000
  and 272,000 input tokens is costed at the listed rate, not flagged. An **unknown model id** is FLAGGED ("no
  price for <id>") and left uncosted, never costed zero. Both flags are proven by planted inputs; neither is inert.
- **Quality stays a human read (Q10).** The report places the answer beside `knownGood` for comparison; it does
  NOT grade.
- **Multi-run** (the model-swap comparison seam): pass several run JSONs → per-case side-by-side — e.g. a terra
  run beside a Claude run; all six models are priced.
- **Run it:**
  ```
  cd tools/agent-report
  swift run agent-report                                   # newest in ~/fitlog-golden-runs
  swift run agent-report ~/fitlog-golden-runs/<run>.json   # a specific run
  swift run agent-report sample-run.json                   # the committed synthetic sample (no real data)
  swift run agent-report run-A.json run-B.json             # side-by-side
  ```
  `knownGood` defaults to the committed `golden-set.json` (override `--golden <path>`).
- **First-run figures (2026-08-30 terra/low, measured by the tool):** 18 cases rendered, tokens
  216,698 / 4,275 / 1,671, **total cost $0.5047**, total duration 88,741 ms / median 4,790 ms, no flags.

## 7. What is NOT built yet

- **Cases for custom exercises, settings, memory, and write commands** — section 2's gaps.
- **Cases for custom exercises, settings, memory, and write commands** — section 2's gaps.

## Prior art — `tools/agent-benchmark/` (what carries over, what does not)

The Phase 5.1 Q4 model-choice benchmark (`tools/agent-benchmark/`, 2026-08-15) is the closest existing thing
and resolved which model to ship (gpt-5.6-terra at effort `low`). It is a **throwaway** standalone Swift CLI,
OUTSIDE the Xcode project, does not import FitLog, is not in the gate, and is deletable.

**Carries over to the harness this doc describes:** the run SHAPE — the OpenAI Responses API + streaming +
provider-native function calling (so the reasoning measured transfers to the real `LLMProvider`); the key
read only from `OPENAI_API_KEY`, never printed; one results file per `<model>-<effort>` with tokens, ordered
tool calls, and the full answer; **manual scoring**; offline, no gate, outside the app.

**Does NOT carry over — the deliberate upgrade:** the benchmark answered every tool call from a hand-authored
`fixture.json` with six SYNTHETIC traps, and asked ONE fixed question. The harness this doc describes instead
runs the **real Swift tool layer** against a **real committed data fixture** (`store-v12.sqlite`), over the
**eighteen real golden cases** — so it measures the model against the actual tool outputs and the operator's
actual history, not a mock. That faithfulness is the whole reason the harness is worth building rather than
re-running the benchmark.
