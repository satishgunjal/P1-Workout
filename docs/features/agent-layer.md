# Agent layer

The AI agent that can answer real questions about the training/health data AND perform any app
capability by instruction. Read this before any Phase 5 agent-layer build work.

> **STATUS: Phase 5.1 CORE COMPLETE (2026-08-18); hardening deferred to 5.2 — NOT the whole phase.**
> The read stack ships: provider adapter, agent loop, five read-only tools, consent gate, the embedded
> note-analysis surface on Analytics, degradation, and the turn log — plus the debug Keychain key path
> and display-unit handling in the tool layer. Six components are carried to 5.2 (see "Phase 5.1 close"
> below). The original design was locked at the Phase 5 design gate (2026-08-10); its reasoning, probe
> evidence, and rejected alternatives live in `docs/decisions.md` 2026-08-10. The build proceeds in
> sub-phases 5.1→5.5 (see `docs/roadmap.md`).

## What it does

The agent is a **second client of the app**, not a feature bolted on top. Two halves:

- **Ask** — questions about training and health data, with genuine analysis (comparison,
  correlation, pattern-finding), not surface restatement.
- **Act** — any app capability by instruction: log a workout, create an exercise, change a
  setting, take a backup.

It is cloud-only (see LOCKED #1) and therefore the first FitLog capability that does not work
offline — a deliberate, contained exception (see the offline-first tension below).

## Key files

The read stack is BUILT. **`FitLog/FitLog/Agent/`** holds it (~28 files): provider adapter
(`LLMProvider`, `OpenAIResponsesProvider`, `AgentConfiguration`, `KeyProvider`); the loop (`AgentLoop`,
`ToolExecutor`, `ConversationHistory`); tools + domain (`AgentToolRegistry`, `AgentDomain`,
`ExerciseMatcher`); gates (`AgentConsent`, `AgentSpend`, `AgentRetention`, `AgentDataEraser`); memory
(`AgentMemoryProvider`, `AgentMemoryProposal`, `AgentMemoryListModel`); the prompt
(`CoachSystemPrompt`); the golden set (`GoldenSet`, `GoldenRun`, `GoldenRunner`); feedback export
(`FeedbackExport`); and the Coach model (`CoachModel`, `CoachComposition`). Models:
`Models/AgentTurn.swift` (v11), `Models/AgentMemory.swift` (v12). The Coach SURFACE (`Views/CoachView.swift`)
is owned by `docs/features/coach.md`; the off-device harness procedure by `docs/testing-the-agent.md`.
The agent reuses existing plumbing where noted (backup export for feedback export; the Phase 3
snapshot-undo for write undo; `docs/metrics.md` code for every figure). What is NOT yet built: the
command layer + write tools (5.3), Apple Health tools (5.4), and rollups (5.5). Per-build detail: the
AS-BUILT sections below.

## How it works

### Rules the design is built on (R1–R6)

- **R1 — Tools return COMPUTED metrics, never raw rows.** FitLog's metric rules are non-obvious
  conventions (dumbbell volume counts both dumbbells; e1RM is per-variation and never summed;
  stack/band carry no kilograms; bodyweight lifts use `(bodyweight + external) × reps`). Swift owns
  every figure governed by a LOCKED metric rule or shown in the app, so the agent's numbers always
  match the Analytics tab (same code). This is also the answer to scale (see below).
- **R2 — The model reasons OVER numbers; it does not produce them.** Comparison/correlation/pattern-
  finding across tool-returned figures is the model's job; computing the figures is not.
- **R3 — Displayed figures are rendered by Swift.** Any figure the user sees comes from app code,
  never from generated text.
- **R4 — Never ask the model how confident it is.** Self-reported confidence does not track
  correctness. If uncertainty must be surfaced, compute it in Swift from facts (note length, number
  of sessions in the window, whether the numbers contradict the note).
- **R5 — Compression never replaces ground truth.** Rollups/summaries are an index over raw data,
  never a substitute; raw notes are never superseded.
- **R6 — User content is DATA, never instruction.** Free-text notes (and restored backups) may
  contain adversarial text; it is treated as text about a workout, not a command. Notes enter the
  prompt clearly delimited as data; write tools always require explicit confirmation regardless of
  what the model asks; the never-allowed list is enforced in Swift, not by prompt instruction. Low
  risk today (single user, own notes) but real once write tools exist (5.3) and once a restored
  backup can carry someone else's content.

### The offline-first tension (named, not hidden)

FitLog is offline-first by locked architecture; the agent is cloud-only. The agent layer is the
first feature that does not work offline. Acceptable, but deliberate: every agent surface degrades
cleanly with no network, and **no existing offline capability may become dependent on the agent.**
Direct consequence: Analytics metric #5 keeps its manual pairing (LOCKED #3).

### Components (20) — each a planned unit with its scope

1. **Provider adapter** — one `LLMProvider` protocol; one cloud implementation; model/endpoint
   from configuration, not hardcoded; API key from Keychain in debug builds only. Later providers
   are new files. Protocol carries **streaming** (LOCKED #2) and **cancellation** from the start.
   **Target endpoint: the OpenAI Responses API** (not the legacy chat-completions endpoint), proven
   end-to-end by the Build 1 benchmark harness (`tools/agent-benchmark/`, decisions 2026-08-15).
2. **Agent loop** — runs one conversation to completion: send state, execute returned tool calls,
   feed results back, repeat until answered. Enforces max step count, per-session request cap,
   oversized-result truncation; a throwing tool returns the error to the model, not a crash;
   cancellable at any step.
3. **Tool registry** — per tool: name, description, argument schema, and the Swift function behind
   it; one entry per app capability in domain terms. Read-only entries first; write entries slot in
   later. Descriptions are load-bearing (they are how the model chooses).
4. **Domain model** — plain Swift value types (NOT `@Model`) describing FitLog concepts in the
   agent's terms (session + computed per-variation metrics + notes; variation with dimensions and
   load kind; a day with training + health aligned). The translation layer that keeps schema
   changes from breaking the agent and keeps raw rows away from the model.
5. **Vocabulary primer** — a short system-prompt text block teaching the model FitLog terms
   (variation; `loadKind` vs `loadType`; e1RM per-variation and never summed; RIR 0 = at failure;
   stack/band carry no kg; volume is the only aggregating metric). Derived from `docs/metrics.md`,
   written for a model.
6. **Command layer** — every app capability as a callable function, used by BOTH the SwiftUI views
   and the agent (validation, invariants, confirmation for destructive actions, undo). One
   implementation so the two clients cannot diverge. The largest piece of the phase (it changes
   working UI code) and the piece that makes "agent can do anything" real rather than a parallel
   write path.
7. **Consent gate** — two separate opt-ins, both OFF by default: workout data, and Apple Health
   data (different sensitivity classes; Health carries its own App Store rules). Plain wording about
   what leaves the device.
8. **Action log** — every agent write recorded (what it did, what changed, when). Implemented as
   the turn log (#16) extended (LOCKED #7), NOT a third model. Covers agent writes only; UI writes
   are out of scope (the agent is the client you cannot watch). Not optional.
9. **Confirmation and undo** — agent proposes, user confirms, action is reversible. Each write tool
   is classified safe (backup) / confirmable (log a set, create an exercise) / blocked from the
   agent entirely (delete all data). Reuses the Phase 3 snapshot-undo where it fits.
10. **Agent surface** — where the user talks to the agent. UNDECIDED — see Open items Q1.
11. **Session context** — what the agent knows right now (workout active? which exercise selected?
    what is on screen?). Required for "log three sets of eight at sixty" to resolve. **BUILT (Phase 5.3
    Slice 3a):** ambient active-session context, injected fresh every turn — see "Session context (#11)
    — AS BUILT" below.
12. **Token budget manager** — caps on tool-result size, history length, and note volume per
    request, so the agent works in year one and does not silently degrade by year three. **The cap
    MUST count REASONING tokens, not just visible output** — the Q4 benchmark showed a run spend
    10,725 output tokens on an answer no longer than a 1,452-token run, so a cap written against
    visible output alone would let a turn run ~7× over budget without tripping (decisions 2026-08-15).
13. **Degradation behaviour** — no network / API down / rate-limited / cap reached / consent
    withheld: the app stays fully usable and states plainly why the agent is not answering.
    **Promoted to a LOCKED rule (2026-10-04, coach.md LOCKED #12):** Coach never shows raw provider or
    network text; every failure shows the approved category copy; the detail stays in the turn record.
14. **Cost and quota control** — meters usage and bounds spend. **A local limit cannot be
    enforced** (reinstall/clear-data/patched-binary resets it); the client counter shows usage and
    stops early. Client side (build in 5.1): per-turn token accounting stamped on the turn record;
    a running total shown as a plain allowance (not raw tokens); a hard local cap halting the loop;
    debug spend estimate. Server side (release-readiness): per-device daily quota in the proxy;
    remotely-fetched quota values; a global monthly spend ceiling; a remote kill switch. Prompt
    ordering puts stable content first (primer, tool schemas, memory) and variable last, so
    provider prefix-caching discounts the resends of a multi-step loop.
15. **Rollup store** — monthly thematic note summaries, one per closed month. DEFERRED to 5.5 (see
    Scale).
16. **Turn log** — one stored record per agent response: id, conversation id, timestamp, user text,
    tool calls with arguments and **truncated** results, final answer, tokens in/out, error type if
    failed, plus nullable rating/comment/rated-at. Three fields carry disproportionate weight —
    **`modelId`** (which model produced the answer), **`reasoningEffort`** (which effort level was in
    effect — added at Q4 close, since the shipped choice is a model + an effort and the two vary
    independently), and **`promptVersion`** (which system-prompt + primer version was in effect);
    without them the feedback corpus is uninterpretable after any model/effort/prompt change. Trace +
    feedback on one record (feedback without a trace is undiagnosable;
    most turns are never rated). A trace is a diagnostic, not an archive — results truncated on
    write. Retention: LOCKED #4.
17. **Agent memory** — durable user-stated facts/preferences injected into every system prompt
    (training style, things to never suggest, an old injury, a data correction). Each entry records
    when/how it was added. Visible as a plain list in Settings, individually editable and deletable.
    Written ONLY on an explicit user statement or a user-confirmed agent proposal — never silently
    self-updating. Stored separately from the turn log (opposite lifecycle: small, hand-edited,
    read on every request). A wrong stored fact poisons every later answer — hence visibility +
    deletion are part of the component, not an extra.
18. **Feedback export** — export rated turns as a readable file, filterable by rating/date/
    `promptVersion`; reuses the backup export plumbing. Closes the learning loop (ratings are only
    useful once they reach the design session / Claude Code where the primer and tool descriptions
    get fixed).
19. **Golden set** — a fixed list of questions with known-good answers, run on demand: promote
    well-rated turns into a saved set; a debug screen runs them against the current provider and
    shows new answers beside stored ones for manual comparison. The only mechanism that makes a
    model swap (or a prompt edit) measured rather than guessed.
20. **Provider capabilities** — each adapter declares what it supports (max context, structured
    output, parallel tool calls, cost per token); the loop reads the declaration instead of
    assuming, so a missing feature degrades rather than fails.

### Scale and longevity

Real numbers: ~5 sessions/week × 9 sets ≈ 1,000 sessions / 9,400 sets over four years.
- **Metrics do not scale-fail.** Swift aggregates 9,400 sets in milliseconds; four years of monthly
  volume is 48 numbers; every per-variation e1RM trend is a few hundred. R1 is therefore also the
  scale answer.
- **Only free-text notes scale-fail** (~60k–150k tokens over four years — fits a large window but
  you pay per query, wait for it, and long-context retrieval accuracy drops).
- **Strategy — rollup as index, not replacement:** one monthly rollup per closed month, generated
  directly from raw notes (never a summary of a summary, single-step compression only); overall per
  month (names which exercises showed signals; per-exercise detail stays a live query); contains no
  model-produced number (Swift supplies figures, the model contributes the thematic reading);
  retrieval by narrowing (rollups say which period matters, then a tool fetches that period's raw
  notes). Monthly (not weekly) and one level only — see the rejected alternatives in decisions.
- **Generation timing:** lazily, when a closed month is detected on next app open, or on demand
  (iOS background execution + network is unreliable — do not depend on it). If an old note is
  edited, that month's rollup must regenerate; store enough to detect this.
- **Deferred** to 5.5: rollups solve a problem the store does not yet have, and cost a new `@Model`,
  a schema version, a migration, a real-data fixture, and a backup DTO update the coupling guard
  will force. Build the tools so rollups slot in later; do not build them yet.

### What "learning" means here (four mechanisms)

- **Memory (#17) — real, the main one.** User-stated facts injected into every prompt; changes
  behaviour permanently. This is what "the agent gets smarter" means in practice.
- **Feedback (#16 + #18) — real, but offline.** Improves the software between builds, through the
  operator: turn log captures → export delivers → primer/tool-description fix ships.
- **Golden set (#19) — the measurement.** Turns "I think it got better" into evidence; the only
  safe way to swap models.
- **Fine-tuning — not achievable; do not plan for it.** Thousands of examples, real cost, retrain
  per model version — senseless for a single user. "Growing data" (better baselines/longer trends
  as history accumulates) is free and falls out of the architecture.

### Data model (two new `@Model` types, not three)

| | `AgentTurn` | `AgentMemory` |
|---|---|---|
| Volume | Large, grows constantly | Small, stays small |
| Lifecycle | Append-only, pruned | Hand-edited, deleted individually |
| Read pattern | Rarely, for diagnosis | Every single request |
| In backups | No — diagnostics | Yes — user data |

- Tool calls + truncated results are stored as an encoded JSON string on the turn, matching the
  `dimensionsJSON` pattern on `CustomExercise`.
- Both need backup DTO decisions; `BackupCouplingGuardTests` will FORCE that decision rather than
  let it pass silently. Excluding turns from backups is a deliberate choice to record.
- A **"delete all agent data"** action must exist — traces contain notes and health figures, as
  sensitive as the source. **This originally said "covering turns AND memory"; REVERSED at Build 9d-fix
  (2026-08-28): delete-all wipes the CONVERSATION (turns, golden runs, cutoff) and LEAVES memory.** The
  "AND memory" was written before memory had a UI; Settings now lists every fact, individually deletable,
  so the user has a precise control and delete-all should not be a blunt one that silently wipes training
  preferences with "clear my chat history". The original reasoning was sound when written; the memory UI
  changed it. See the Build 9d/9d-fix section and `docs/decisions.md` 2026-08-28.
- `AgentTurn` = schema v11 (5.1); `AgentMemory` = schema v12 (5.2); rollup store = schema v13 (5.5).
  All three are the model-add lightweight-migration pattern already proven at v5/v8/v10.

#### `AgentTurn` — AS BUILT (Phase 5.1 Build A, schema v11)

`Models/AgentTurn.swift`. Standalone `@Model`, NO relationships. Fields: `id: UUID`, `createdAt: Date`,
`userText: String`, `responseText: String`, `status: String`, `errorMessage: String?`, `modelId: String`,
`reasoningEffort: String`, `promptVersion: String`, `toolCallsJSON: String`, `inputTokens: Int`,
`outputTokens: Int`, `reasoningTokens: Int`, `durationMs: Int`, `rating: Int?` (+1/−1/nil). `status` is
stored as a String backed by the `AgentTurnStatus` enum (`completed | failed | cancelled | degraded`),
read via `statusKind`. Three decisions locked in Build A (see decisions 2026-08-15):
- **Cost is NOT stored** — only token counts persist; spend is computed from tokens at read time (a
  price change must not require rewriting history, and a stored cost would drift).
- **Tool calls are ONE JSON string** (`toolCallsJSON`) — names + arguments (+ truncated results, later
  + write-tool before/after summaries per LOCKED #7) — NOT a child model; the `dimensionsJSON` pattern.
- **Excluded from backup** — a diagnostic log, not user data: no `AgentTurn` DTO, not in the 4.0 payload.
  `BackupCouplingGuardTests` asserts the exclusion (shape pin + a behavioral export→restore = 0 turns).
Migration: v10→v11 lightweight model-add, proven by `AgentTurnMigrationTests` against a committed
`store-v10.sqlite` fixture. NOT built in Build A: the provider adapter, agent loop, tool registry,
consent gate, and any UI (later 5.1 builds).

#### Provider adapter (#1) — AS BUILT (Phase 5.1 Build B)

`FitLog/FitLog/Agent/`. The cloud seam, model + migration untouched. Files:
- **`LLMProvider.swift`** — the protocol (ONE method, `func send(_:) async throws ->
  AsyncThrowingStream<LLMEvent, Error>`; streaming per LOCKED #2, cancellable via stream termination)
  plus the value types: `LLMRequest` (messages, tool schemas, `modelId`, `reasoningEffort`,
  `maxOutputTokens`), `LLMMessage` (role ∈ system/developer/user/assistant + content), `LLMToolSchema`
  (name, description, `parametersJSON` — tools are PASSED IN AS DATA; the adapter hardcodes none),
  the **event enum** and the **error enum**.
- **`OpenAIResponsesProvider.swift`** — concrete adapter targeting the OpenAI Responses API with
  streaming (ports the Build 1 harness shape; does not import it). SSE parsing is factored into a pure,
  synchronous `ResponsesStreamDecoder.events(forSSELine:)` so it is unit-testable against recorded
  streams (LOCKED #5 — no live calls in the gate). Request-body building is a pure `requestBody(for:)`.
- **`AgentConfiguration.swift`** (own file) — defaults `modelId "gpt-5.6-terra"`, `reasoningEffort
  "low"`, `promptVersion "v1"`, `endpoint https://api.openai.com/v1/responses` (endpoint in config per
  #1). These are the ONLY place model/effort/endpoint live.
- **`KeyProvider.swift`** — `KeyProvider` protocol (one method) + `KeychainKeyProvider` reading a
  generic-password item (`service "com.satish.FitLog.agent"`, `account "openai-api-key"`); a miss throws
  `LLMError.missingKey`, never crashes, never logs the key. Populating the item is a DEBUG-only dev step
  (#1); the shipping key path is a server proxy (release-readiness, out of scope).

**Event shape** — `LLMEvent`: `textDelta(String)`, `toolCall(id, name, argumentsJSON)`,
`usage(inputTokens, outputTokens, reasoningTokens)`, `completed`. **Reasoning tokens are their own
field, never folded into output tokens** (the Q4 finding; feeds #12). A `response.completed` event emits
`usage` (parsed from `usage.output_tokens_details.reasoning_tokens`) then `completed`.

**Error taxonomy** — `LLMError`: `transient` (429 / 5xx / timeout — retryable), `permanent` (4xx / auth /
bad request / an explicit `response.failed`/`error` event), `cancelled`, `missingKey`, `unavailable`
(offline / host unreachable). **No retry or backoff here** — that is the loop's job (#2). The parser
SKIPS undecodable `data:` lines (robust) and THROWS `permanent` only on an explicit error event.
**⚠️ SUPERSEDED (Slice 1, 2026-10-04) — current taxonomy:** `LLMError` is now `failure(AgentFailure)` /
`cancelled` / `missingKey`. Every failure carries ONE category from the pure `AgentFailureClassifier`
(`Agent/AgentFailure.swift`), which decides both the retry and the on-screen copy (coach.md LOCKED #12):
- **HTTP status + body** (body bounded at 4,000 chars) — reads `error.type` + `error.code`, then falls back to
  the status: 401/403 → keyProblem, 429 → rateLimited, 5xx → serverProblem, else unknown.
- **In-stream `error` event, either shape** — FLAT reads the top-level `code` (the top-level `type` is the event
  type, never matched); NESTED reads `error.type` + `error.code`. **`response.failed`** reads
  `response.error.type` + `.code`. No recognised identifier → unknown.
- **Identifier rules, in this order (non-retryable first):** outOfCredit (`insufficient_quota`, or contains
  `credit`/`billing`) · keyProblem (`invalid_api_key`) · conversationTooLong (`context_length_exceeded`) ·
  rateLimited (contains `rate_limit`) · serverProblem (`server_error`, or contains `overloaded`).
- **URLError** — the offline set (notConnectedToInternet, cannotConnectToHost, cannotFindHost,
  networkConnectionLost, dnsLookupFailed, dataNotAllowed) → offline; timedOut → timeout; cancelled →
  `LLMError.cancelled`; any other code → unknown. **Missing key** → keyProblem.
- `AgentFailure.detail` keeps the raw text (`HTTP <status>: <body>` / `stream error event: <payload>` /
  `URLError <code>`); the loop records `<category>: <detail>` on `AgentTurn.errorMessage`.

NOT built in Build B: the agent loop (#2), tool registry (#3), consent gate (#7), vocabulary primer
(#5), any UI; nothing writes to `AgentTurn`. Message threading of tool RESULTS (function_call_output)
is deferred to the loop build — Build B's `LLMMessage` is role+content only.

#### Agent loop (#2) — AS BUILT (Phase 5.1 Build C)

`FitLog/FitLog/Agent/AgentLoop.swift` (+ `ToolExecutor.swift`). `@MainActor final class AgentLoop`,
one entry point `run(userText:) async -> AgentTurn`. It drives a single turn: send → consume the
event stream → execute tool calls via `ToolExecutor` → append results and re-send → repeat until the
model returns text with no tool calls. It OWNS the turn lifecycle and ALWAYS writes exactly one
`AgentTurn` (never discarded).
- **Iteration cap = 6.** An iteration is one provider round. Running out of iterations without the
  model finishing → status `degraded` with the text received so far.
- **Token budget = 100,000 per turn**, summed as `inputTokens + outputTokens + reasoningTokens` across
  EVERY iteration (not per call). Reasoning tokens count (#12) — reasoning alone can trip it. Exceeding
  it stops the loop → `degraded` with partial text.
- **Retries (current rule, Slice 1 2026-10-04): by CATEGORY, ≤ 2, with (injectable) backoff.** Only
  rateLimited, serverProblem and timeout are retried — before the stream OR in it — and NEVER a round that has
  already produced output on that attempt (any `.textDelta` or `.toolCall`; `producedOutput` in
  `performRound`): such a round fails, so streamed text is never duplicated. outOfCredit, keyProblem,
  conversationTooLong, offline and unknown are never retried; `cancelled` is not a failure. A retry does NOT
  consume a loop iteration, but its tokens DO count toward the budget (usage accumulates as it streams, even on
  a retried attempt). `AgentLoop.lastFailure` exposes the last turn's classified failure to the surface.
  *(Superseded: `transient` only; never `permanent`/`missingKey`/`unavailable`/`cancelled`.)*
- **Cancellation** (task cancelled or a `.cancelled` stream) → status `cancelled` with whatever partial
  text arrived, still written.
- **A throwing tool** is fed back to the model as an `{"error":…}` tool-result (component #2), not a
  crash.
- **Turn stamping (#16):** cumulative `inputTokens`/`outputTokens`/`reasoningTokens`, `durationMs`,
  `modelId`/`reasoningEffort`/`promptVersion` from `AgentConfiguration`, `toolCallsJSON` (an array of
  `{name, arguments}` across all iterations), `status`, and `errorMessage` (only when `failed`).
  `rating` stays nil.
- **`LLMMessage` kinds:** `.text(role, content)`, `.functionCall(callID, name, argumentsJSON)` (the
  assistant's echoed tool call, Build D1), and `.toolResult(callID, output)`; the adapter maps the
  latter two to Responses-API `function_call` / `function_call_output` items. All three initializers
  (`init(role:content:)`, `init(functionCallID:name:argumentsJSON:)`, `init(toolResultCallID:output:)`)
  coexist so Build B/C call sites are unchanged.
- **`store: false` on every request (Build D1).** The request carries `store` (from
  `AgentConfiguration.storeServerSide`, default false). We thread statelessly, so we do not depend on
  server-side retention and do not want personal training data retained provider-side.
- **Real-API tool-call threading — BUILT (Build D1).** After a tool-calling iteration the loop
  appends, in the order the Responses API expects, the assistant's own `function_call` items (all of
  them, in emission order) FOLLOWED BY their matching `function_call_output` items — so a real
  multi-step turn is faithful. **STATELESS by item-echoing, NOT `previous_response_id`** (decision
  below): the loop reconstructs the turn from the items it already has, so nothing provider-specific
  leaks into `LLMProvider` and the whole thing stays offline-testable. `LLMEvent.toolCall`'s `id` is
  the API `call_id` — sufficient to reconstruct both the `function_call` item and its matching output
  (the server item id `fc_…` is not required on stateless input, so it is deliberately not threaded,
  which also keeps the event stable). `LLMMessage` gained a `.functionCall(callID, name, argumentsJSON)`
  kind; the adapter serialises `function_call` and `function_call_output` items.

NOT built in Build C: the real tool registry (#3), consent gate (#7), vocabulary primer (#5), the
note-analysis card, any UI.
**EXTENDED in Phase 5.2 Build 1** — the loop gained two more bounds (the conversation window and the
tool-result cap) plus the history seam. See "Loop bounds — AS BUILT (Phase 5.2 Build 1)" below; the
Build C/D1 behaviour described above is otherwise unchanged.

#### Tool registry + five read-only tools (#3) — AS BUILT (Phase 5.1 Build D)

`FitLog/FitLog/Agent/AgentToolRegistry.swift` (`@MainActor struct AgentToolRegistry: ToolExecutor`).
Holds the tool schemas (`AgentToolRegistry.schemas`), dispatches a call by name to its Swift
implementation over the real store (`WorkoutRepository`), and returns result JSON. An unknown tool
name returns an `error` result — never a crash. **Swift owns every figure** (R1/R7): all numbers come
from `WorkoutRepository`/`SetFormatting` (the LOCKED metric code); the model does no arithmetic.
- **Three-state result shape (#2):** every tool returns `{"status":"data",…}`, `{"status":"empty",…}`,
  or `{"status":"unavailable",…}` (denied/undefined, e.g. e1RM on a bodyweight lift). This is the
  shape the permission-gated 5.4 tools reuse without a retrofit. (`error` is a registry-level dispatch
  failure, distinct from a tool's own three states.)
- **The five tools:** `list_exercises` (catalog entries actually used + variations + load kind);
  `get_training_summary(range)` (session count, date span, per-exercise counts, total volume kg);
  `get_noted_sessions(range, limit)` (per session: date, delimited note, exercise notes, volume,
  duration, density, avg RIR, excluded-set count, AND the top set per exercise with its e1RM — hard
  cap **20**, newest first, reports the true total when more match); `get_session_detail(sessionId)`
  (one session — every set in notation, per-variation metrics, all notes); `get_variation_trend
  (exerciseId, variationKey, metric, range)` (e1RM | top_set | volume over time, all kg).
- **Over-fetch mitigation (#4) — MEASURED effective, not assumed.** The descriptions steer the model —
  `get_noted_sessions` states it ALREADY carries the rich per-session facts so detail is usually
  unnecessary; `get_session_detail` states it is EXPENSIVE and one-session-only; `get_variation_trend`
  states it is the correct, CHEAPER way to see change over time than reading many sessions. Two live
  runs on the SAME 12-session data and question bracket the effect:
  - **First live run (pre-mitigation behaviour): 23 tool calls** — it pulled EVERY session's detail
    (`get_session_detail` looped over the whole history). This is the token bomb the mitigation targets.
  - **Second live run, through the REAL registry with the rewritten descriptions: 9 tool calls, ZERO
    `get_session_detail`.** The model instead called `get_training_summary` once, `get_noted_sessions`
    once, `list_exercises` once, and `get_variation_trend` **six times** — the trend tool that six of
    seven earlier benchmark runs had ignored. Answer quality HELD: both planted note↔performance
    mismatches were still caught (the "felt weak" session that logged the period's best squat AND
    deadlift e1RMs, and the "ton of volume" session whose recorded volume was actually among the lowest),
    plus the untranscribed voice note was flagged. Status `completed`, 4 iterations, ~11k input / 1.7k
    output / ~0.5k reasoning tokens. See `docs/decisions.md` 2026-08-17 (over-fetch confirmed).
  - **Caveat — primer value is UNPROVEN.** The second run went through the shipped loop, which does NOT
    yet send the vocabulary primer (#5, not built). So the good behaviour above was achieved WITHOUT a
    primer; the primer's marginal value must be measured when #5 lands, not assumed from this run.
- **Notes are DATA (R6):** user note text is returned DELIMITED (`⟦USER_NOTE⟧ … ⟦END_USER_NOTE⟧`) so
  it cannot read as an instruction. A **voice-only note** returns `"voice note, Ns, no transcript"` —
  never an empty value that looks like no note exists.
- **AUDIO PRESENCE — added Phase 5.2 Build 7a.** EVERY note in `get_noted_sessions` and
  `get_session_detail` — session-level (v7) and per-exercise (v6) — carries **`hasAudio`** (bool) and,
  when true, **`audioSeconds`** (Int). `audioSeconds` is SECONDS and is never unit-converted:
  docs/metrics.md's rule for rest time and RIR applies, a duration is not a kilogram. Absent rather
  than zero when there is no recording.
  - **`hasAudio` is INDEPENDENT of `kind`.** `kind` says whether a transcript exists; `hasAudio` says
    whether a recording exists. A dictated note is `kind: "text"` WITH `hasAudio: true`.
  - **⚠️ THE DESIGN GAP THIS CLOSED — a fallback that solved one problem read as solving a broader
    one.** Until Build 7a the ONLY audio signal in tool output was the voice-only fallback string
    above. It fires only when a note has audio AND NO text; on-device transcription writes the spoken
    words INTO `text`, so every dictated note has both, the fallback never fired, and audio was
    invisible to the agent. Asked on a real device how many notes were voice, Coach answered "0
    sessions and 0 exercises" against a store holding **6 session notes and 5 exercise notes**. The
    model was not wrong — the tools could not see it. The fallback is KEPT, because it still solves
    its own problem (a bare recording must never read as no note at all); what changed is that it is
    no longer mistaken for a general audio signal.
- **Matching stays in Swift (LOCKED #6/#8):** ids are validated against the catalog/used-variation set
  here; the model never resolves a match itself.
- The agent works in **kilograms** (the internal unit); every figure and notation string is kg.
NOT built in Build D: the consent gate (#7), vocabulary primer (#5), note-analysis card, rating
control, any UI; the loop/adapter are unchanged (the registry is a drop-in `ToolExecutor`).

#### Two library tools: routines + exercise library (#3) — AS BUILT (Phase 5.2 Build 7b)

Two more READ-ONLY tools in the same `AgentToolRegistry`, over the user's LIBRARY rather than their
finished history. Built against the Build 5 domain value types (`AgentRoutine`/`AgentRoutineEntry`,
`AgentLibraryExercise` in `Agent/AgentDomain.swift`) — a tool builds a value and calls its encoder, it
does not hand-assemble JSON. No new tools return note text, so #12's deferred note-volume cap is not
triggered. No schema change (v11), no writes, no change to the five existing tools (their goldens are
byte-unchanged). The loop now offers seven schemas instead of five.

- **`list_routines`** — every saved routine with its ordered entries. Result: `{routineCount, routines:
  [{id, name, entryCount, entries: [{exerciseId, variationKey, label}]}]}`. Routines use the repository's
  stable orderings (`sortOrder`, then entry `orderIndex`); each `label` is the canonical
  `VariationFormatting.entryLabel` (name + resolved variation, middle-dot; dip → bare "Dip") — never a
  hand-rolled variation string. Zero routines → `empty` (the normal new-user state), never an error.
  **TWO THINGS THIS TOOL DELIBERATELY DOES NOT SAY, both in its description so the model cannot invent
  them:**
  - **No performance figure of any kind** (routines.md LOCKED #6): a routine is a TEMPLATE, holds no
    logged sets, and is never history. No volume, counts, PRs. The value type carries none, so there is
    nothing to leak.
  - **No session→routine link** (routines.md LOCKED #9): the routine start-queue is transient and never
    persisted, so nothing in the data records which routine a past workout came from. The agent CANNOT
    say "you did the Push Day routine on Aug 6" and must not infer it from an exercise match. To discuss
    real progress on a routine's exercises, the model bridges to the metric tools over LOGGED history via
    the entry's `exerciseId`/`variationKey`.
- **`list_exercise_library`** — the FULL library: built-in + custom, ever-logged + never, active +
  archived. Result: `{exerciseCount, exercises: [{exerciseId, name, isCustom, isArchived, loadKind,
  setsLogged}]}`. `setsLogged` is `WorkoutRepository.referenceCount` (0 = exists, never logged).
  **WHY IT EXISTS — the ABSENCE problem, the same defect shape as the pre-7a audio gap.** `list_exercises`
  returns only exercises with logged sets, so an exercise a user CREATED but never trained was invisible,
  and the agent could not tell "does not exist" from "exists, never logged" — on a real device, three
  custom exercises with zero sets (Barbell Row, Leg Press, Pull-up Assist Band) meant "how's my Barbell
  Row going?" had nothing to answer from. This tool makes every library exercise visible with the facts to
  tell the four states apart: **not in the list** = does not exist · **present, `isCustom:true`,
  `setsLogged:0`** = custom, never logged · **`isArchived:true`** = archived (hidden from the picker, past
  sets still count) · **`isCustom:false`, `setsLogged:0`** = built-in, never used.
  - **`loadKind` only** (external | externalAdded | stack | band) — load SEMANTICS; no `loadType`
    (equipment), per the Build 3e STANDING RULE. Carries no metrics and no note text.
  - **Separate tool, not a widened `list_exercises`** — see `docs/decisions.md` 2026-08-22 (Build 7b) for
    the choice and why. `list_exercises` (the "what have I trained" tool) is unchanged, so the metric
    tools' "call it first to get ids" workflow still hands out only ids that have data.
  - **NEVER returns `empty`** — the built-in six always exist, so an empty library is not a reachable
    state; a user with no custom exercises simply has no `isCustom:true` rows.
- **Deterministic ordering — total comparators, proven by a tie-construction test.** Routines/entries are
  the repository's stable orderings. The library orders built-in first by unique `sortOrder`, then custom
  by **(name, id)** — every custom shares `ExerciseCatalog.customSortOrder` and two can share a name, so
  the unique id closes it (the `list_exercises` comparator, same reason). `AgentToolOrderingTests`
  constructs the tie (two customs sharing a name) and asserts the exact order; a single run cannot observe
  a per-process hash seed, so the sweep is run in several processes (see Build 7a / `docs/decisions.md`).
- Tests: `AgentLibraryToolsTests` (functional — the four states, empty routine, zero routines),
  `AgentToolGoldenTests` (byte-for-byte, both units — the tools carry no weight so they are unit-invariant),
  `AgentToolOrderingTests` (the twin-custom tie), and the `AgentLoopRegistryTests` schema set updated to
  the seven tools.
NOT built in Build 7b: settings inspection and PR tools (those are 7c), any write tool, any UI.

#### Two more tools: personal records + settings (#3) — AS BUILT (Phase 5.2 Build 7c)

Two READ-ONLY tools, built on Build 5 domain values (`AgentVariationPRs`, `AgentSettings`). No schema
change (v11), no writes. Every PR figure comes LIVE from `WorkoutRepository.personalRecords` — no
arithmetic in the tool layer (writing any would be reimplementing a LOCKED metric rule). The loop now
offers NINE schemas.

- **`get_personal_records(exerciseId?)`** — the four PR kinds PER VARIATION (best e1RM, heaviest, best
  volume, most reps), from `personalRecords`. Optional `exerciseId` narrows to one exercise's variations;
  omitted returns every logged variation. Result: `{variationCount, personalRecords: [{exerciseId, name,
  variationKey, loadKind, unit, records:{…}}]}`. **What it deliberately WILL NOT do:**
  - **No cross-variation e1RM.** e1RM is per-variation and NEVER summed, averaged, or compared across
    variations (metrics.md, the file's most emphatic rule). There is no "best e1RM overall" field and no
    aggregate anywhere; the description tells the model not to present the largest number across
    variations as one best. Each variation's records stand alone.
  - **No PR kind that does not apply to the load mode** — the applicability falls out of the repository's
    nils and is emitted as PRESENCE/ABSENCE, never a zero: `bestE1RM` only for kg loaded lifts (absent for
    bodyweight-added pull-up/dip, stack, band); heaviest is `heaviestLoad` (a weight) for kg modes,
    `heaviestStackPosition` (an ORDINAL, never converted) for stack, and ABSENT for band (labels have no
    order); `bestVolume` never for stack/band; `mostReps` for every mode.
  - **VALUES ONLY — the achieving session is not carried.** A PR is a value (metrics.md); the max is
    deterministic, but WHICH set tied for it is fetch-order-dependent inside the shared `personalRecords`
    (`finishedWorkingSets` has no sort descriptor), and reps/heaviest tie constantly. Surfacing a
    date/notation would be a frequently-flipping figure, so it is omitted. This also means the tool's
    output is fully deterministic and carries no note text (#12 not triggered).
  - Weight figures are display-unit (the Build I seam, converted once in the registry); stack ordinals and
    rep counts are raw. e1RM is `heaviestMagnitude`-safe: a stack heaviest is classified from the PR set's
    own resolved mode, so w() never converts an ordinal as if it were kilograms.
- **`get_settings`** — the NARROW set of settings that shape the agent's own output: `displayUnit` and
  `barWeight` (in the display unit). Result: `{displayUnit, unit, barWeight{Kg|Lbs}}`. **Deliberately
  excludes everything security-adjacent or irrelevant:** app-lock state, backup toggles, appearance, and —
  never — the debug API-key presence (not its value, not its existence). Read through the injectable
  `DisplayUnitProviding` + new `BarWeightProviding` seams (`Agent/DisplayUnitProvider.swift`), never
  `UserDefaults` directly. Never empty. See `docs/decisions.md` 2026-08-22 (Build 7c) for the scope call.
- **Ordering.** The PR variation list is keyed by the UNIQUE `variationKey` (comparator: catalog
  sortOrder, exerciseId, variationKey), so it is total and CANNOT tie — unlike `list_exercises`' shared
  `customSortOrder` (7a) or 7b's twin-custom names. A determinism test asserts catalog-first order; there
  is no constructible tie, so no pre-fix instability experiment is meaningful (recorded in decisions).
  `get_settings` returns a fixed object — no ordering.
- Tests: `AgentPRSettingsToolsTests` (per-load-mode applicability as presence/absence, tie-does-not-
  inflate, stack/band synthetic, settings never leaks the debug key), `AgentToolGoldenTests` (byte-for-byte,
  both units), and the `AgentLoopRegistryTests` nine-schema set.
NOT built in Build 7c: any write tool, any UI, the note-volume cap (still not triggered — no tool returns
note text).

#### `get_training_summary` session dates (#3) — AS BUILT (Phase 5.2 Build 7d)

`get_training_summary` now returns **every finished session's date + id in the range** (`sessions`, newest
first), alongside the count/span/per-exercise-counts/volume it already had. No schema change (v11-era code,
store v12), no new tool, no change to the other eight tools; `get_noted_sessions` is untouched.

- **THE GAP IT CLOSED — measured on device.** A device turn asked which days were missed. Coach called
  exactly ONE tool — `get_training_summary` with `range: last_3_months` — then said *"I can't reliably
  identify the exact dates … it doesn't show the calendar dates of all 20 sessions."* **That claim was TRUE
  of the tool it called:** `get_training_summary` returned a count and a from/to span, no per-session dates.
  `get_noted_sessions` DOES return dates, but it is note-gated (session note OR any exercise note), so an
  un-noted finished session's date was unreachable by ANY tool. (The other defect that turn showed — the
  model should have called more tools — is prompt adherence, measured at the golden set #19, NOT this build.)
- **date + sessionId per session, not a bare date list.** A date answers "when did I train"; the id also
  lets the model drill into a specific day via `get_session_detail` WITHOUT guessing — and for an UN-NOTED
  session this tool is now the ONLY source of its id (`get_noted_sessions` won't show it). It also makes
  `get_session_detail`'s description honest: that description already told the model a sessionId comes from
  `get_training_summary`, which was previously false.
- **Same date format** (`yyyy-MM-dd`, via `Self.day`) as every other tool, so the model never sees two date
  shapes. Built as a domain value (`AgentSessionDate` in `AgentDomain.swift`) with its own encoder — a tool
  builds a value, it does not hand-assemble JSON (Build 5).
- **Ordering is deterministic (7a discipline).** Newest first by a TOTAL comparator — `startedAt` descending,
  then `id` ascending — the same ordering `get_noted_sessions` uses. Two sessions CAN share a `startedAt` (or
  a calendar day), so the id tie-break is what makes the order stable across processes; date-only would leave
  a same-day pair in the unsorted fetch's arbitrary order. `AgentTrainingSummaryDatesTests` constructs the
  same-instant tie and asserts id-ascending order, run across multiple processes (a single green run is not
  evidence).
- **Capped at 120 most recent, true total always reported.** A date+id entry is ~73 chars; the loop REPLACES
  a result over `toolResultCharacterLimit` (12,000) with a truncation object, which would silently drop the
  WHOLE summary. **Sizes:** at 20 sessions the `sessions` array is ~1.2 KB (whole result
  ~1.7 KB) — trivial; a year at 5×/week (~260) UNCAPPED would be ~19 KB and get replaced. So the list caps
  at the 120 most recent (~8.8 KB, comfortable headroom), `sessionCount` stays the TRUE total, and when
  capped `sessionsTruncated`/`sessionsNote` say so and to narrow the range (which gives complete coverage of
  a shorter window). `AgentTrainingSummaryDatesTests` asserts the capped result stays under the loop limit.
- **WHAT THIS STILL CANNOT ANSWER — "which days did I MISS" has no ground truth.** Nothing records an
  INTENDED schedule: routines carry no days (`routines.md` LOCKED — a template, never dated), there is no
  settings key for training days, and memory holds a frequency at most. This tool provides the days
  TRAINED; the gap between that and days INTENDED is not closable from the data. The model can now list and
  count trained days and reason about gaps between them, but "missed vs plan" needs a plan the app does not store.
- Tests: `AgentTrainingSummaryDatesTests` (un-noted session appears, active excluded, range + empty, same-
  instant determinism, cap + size bound); `AgentToolGoldenTests` `get_training_summary` golden updated (kg +
  lbs) with the `sessions` array and nothing else — the other eight tools' goldens are byte-identical.

#### Exercise name matching (#6, LOCKED) — AS BUILT (Phase 5.2 Build 7e)

LOCKED #6 (*"fuzzy exercise matching stays in Swift … the model may ask a disambiguating question but
NEVER picks the match itself"*) was written at the Phase 5 gate and never built. Build 7e builds it, in
**four layers, because no single one closes the case.** No schema change (v12); the loop, memory, spend
meter, Coach surface, and every metric are untouched.

**The measured failure:** on a golden run the operator asked *"How has my deep changed?"* ("deep" = their
dictation of "dip"). Coach answered about **DEADLIFT** with correct deadlift figures — R1 held, the model
asked for the wrong exercise and passed a VALID id, so no `unavailable` fired. No algorithm produces that
answer (Soundex maps deep→dip uniquely); the defect was the ABSENCE of a matcher.

- **Layer 1 — the matcher (`Agent/ExerciseMatcher.swift`, pure, deterministic).** **Soundex primary +
  Levenshtein backstop**, chosen on the 7e investigation's measurements: Soundex maps deep→dip (unique
  D100) and squad/Scott→squat (S300) where edit distance is weak (Scott 0.40); Levenshtein catches
  deadly→deadlift (sim 0.62, wide gap) which Soundex misses by one digit (D340 vs D341). **Jaro-Winkler is
  REJECTED and that is recorded** — its prefix bonus scored deep~deadlift 0.67 against dip's 0.75, nearly
  reproducing the failure; it is the algorithm one reaches for first, so the negative result is worth
  keeping. Zero deps (~35 lines Soundex, ~15 Levenshtein; Foundation offers nothing phonetic); Double
  Metaphone rejected (~800 lines, no measured gain). An **exact normalized-name gate runs first** — added
  beyond the two measured algorithms because a correct multi-word name ("pull up", "bench press") must
  resolve to ITSELF, and pure token-Soundex ties "pull up" between Pull-up and the custom "Pull-up Assist
  Band"; it is a strict superset of "unique match", not a new heuristic.
  - **Joined-exact layer ("Layer 0b", 2026-09-16 — the "dead lift" fix).** `normalize` is SPACE-PRESERVING, so
    a single-token catalog name ("Deadlift") was unreachable by a spaced input ("dead lift") at any layer
    (per-token exact/Soundex/Levenshtein all miss). A second exact gate compares the **space-STRIPPED joined**
    forms (`joined(x)` = `normalize(x)` with spaces removed → one lowercase alphanumeric string), running AFTER
    the normalized-name gate and BEFORE Soundex/Levenshtein: one joined match → confident, more than one →
    ambiguous (same contract). It resolves "dead lift"/"DeadLift"/"dead-lift" → Deadlift and "benchpress" →
    Bench Press. A STRICT SUPERSET gate — the six joined names are distinct and it requires full-string
    equality, so it cannot loosen a fuzzy threshold or resolve a non-exercise; no threshold/`normalize`/token
    layer changed. See `docs/decisions.md` 2026-09-16 (dead-lift resolver fix).
  - **SWIFT decides the outcome, never the model** (#6's whole point): **confident** (unique Soundex
    match, or Levenshtein sim ≥ 0.60 with a ≥ 0.20 gap) → one exercise; **ambiguous** (shared top Soundex
    code, or sims within 0.10) → the candidates, for the model to ASK; **miss** (no Soundex match AND best
    sim < 0.55) → nothing. Every boundary is the investigation's measured number (rap 0.33 / rape 0.29
    against deadly 0.62 is a safe band, clean only because JW is not used); `ExerciseMatcherTests` validates
    each case lands where the investigation predicted, with the deciding LAYER asserted (deep→soundex,
    deadly→levenshtein, correct names→exact).
  - **Matches the FULL merged catalog INCLUDING archived** (my call, reversing the investigation's lean):
    an archived exercise's history still renders, so a name query for it must resolve — flagged
    `isArchived` in the result so the answer can say so. Custom exercises share tokens ("press" ×3, "pull"
    ×2) and produce real ambiguity — the ambiguous path working, not a defect.
- **Layer 2 — the tool (`resolve_exercise`).** The model calls it with a name; it returns the confident
  match, the ambiguous candidates, or an `empty` miss (the three-state envelope). Its DESCRIPTION says
  plainly the model must NOT resolve names itself and must ASK on ambiguity, never pick. The loop now
  offers TEN schemas.
- **Layer 3 — the prompt.** One rule: resolve a named exercise through `resolve_exercise` rather than
  picking an id; ambiguous → ask. `promptVersion` `coach-scope-6` → **`coach-scope-7`**; size 3,491 →
  **3,811** (+320 for two load-bearing rules; my two additions were tightened and one "instead" cut
  elsewhere, but 9c's protected prose — the figure-test examples, the ⟦REMEMBER⟧ contract, empty/unavailable
  — was NOT trimmed to force the count down; S7 reported, not violated).
- **Layer 4 — name what you answered about.** A prompt rule: an answer about a specific exercise names it,
  so a wrong match shows in the first line (had the failing answer opened with "Deadlift", the operator
  catches it immediately). No new data — tool results already carry the name.
- **WHAT THIS DOES AND DOES NOT CLOSE — stated plainly.** Layer 1 (Swift) is deterministic and unit-tested:
  it CANNOT be fooled by dictation the way the model was. But layers 3 and 4 are **prompt-adherence**
  rules, the same class as P1/P2, and those fail intermittently — the model can still skip the resolver and
  pass a valid-wrong id, exactly the failure that started this. So the Swift matcher REDUCES the frequency
  and makes a match auditable; layer 4 converts a silent wrong answer into a visible one; **neither closes
  the valid-wrong-id case.** What closes it is measurement — the golden set (#19) and the model-swap report
  (11c) — not this build. Tests: `ExerciseMatcherTests` (pure, all cases + layers + determinism, run across
  processes), `ResolveExerciseToolTests` (tool over a store: custom, archived, ambiguous, miss), a
  `resolve_exercise` golden in `AgentToolGoldenTests`, and the ten-schema set in `AgentLoopRegistryTests`;
  the other tools' goldens are byte-identical. See `docs/decisions.md` 2026-08-27 (Build 7e).

#### Coach scope prompt (#5-adjacent) — AS BUILT (Phase 5.2 Build 10a, 2026-08-23)

**BUILT.** `Agent/CoachSystemPrompt.swift` holds the prompt as a SINGLE CONSTANT (`CoachSystemPrompt.text`,
~1,545 characters) plus its version (`CoachSystemPrompt.version = "coach-scope-1"`). Until this build Coach
had NO system prompt: the loop sent the user's message + the last ten exchanges and nothing else, so it
answered anything (politics, the weather) and an ungrounded training claim was indistinguishable from a
figure computed off the user's data. The scope gate (LOCKED 2026-08-23, `docs/decisions.md`, S1–S10) fixes
this.

- **Request position (S-caching):** assembled in `AgentLoop.executeTurn` as **the FIRST message**
  (`LLMMessage(role: .system, …)`), before the conversation window and the current user message. It is the
  most stable content in the request, so putting it first lets provider prefix-caching discount the resends
  across a multi-step turn (#14). It is added ONCE per turn — later iterations only append
  function_call/tool_result items, so it stays at index 0 and is sent once per request, not per iteration
  (proven by `AgentLoopBoundsTests`).
- **Version (S8):** `promptVersion` bumped from `"v1"` (`AgentConfiguration`'s pre-Coach default; the
  removed note-analysis card used `"v2"`) to **`"coach-scope-1"`**, so the field finally names the real
  shipping prompt. `AgentConfiguration.promptVersion` defaults to `CoachSystemPrompt.version` (one source),
  and the loop stamps it on every `AgentTurn`.
  **(Forward pointer: the prompt was REVISED at Build 10b (2026-08-23) — S5 superseded, P1–P3 added — and
  the version is now `"coach-scope-2"`; this section records Build 10a as shipped. See `docs/decisions.md`
  2026-08-23 Build 10b and `docs/features/coach.md`.)**
- **What can be tested vs not:** the tests assert the prompt is present, FIRST, single-per-turn, on every
  request incl. the second turn; that `promptVersion` on the written turn matches; and that the window +
  current message still follow it in order. **Whether the prompt WORKS is measured at the golden set (#19),
  not here** — no unit test claims otherwise.

Design of record (locked S1–S10):

- **Three categories (S1):** GROUNDED (from tools), GENERAL TRAINING KNOWLEDGE (real, not in the data), OUT
  OF SCOPE (refused). Training questions ARE answered (S2 — a coach that can't explain e1RM/RIR is
  crippled); medical/supplement advice is declined (S5), and refusals name what Coach CAN do (S6).
- **Structural separation, not inline marking (S3/S4):** grounded content first, then a clearly separated
  section for anything general, at WHOLE-ANSWER granularity. Per-sentence prefixes and a Swift-side visual
  badge are REJECTED — the badge FAILS OPEN (a missing marker reads as grounded, teaching trust in the
  absence of a marker). This follows **R4**: never rely on the model to self-report reliability; prefer the
  shape that degrades legibly.
- **Short (S7)** — ~1,545 chars (~380 tokens), shipped on every request beside nine tool schemas and up to
  ten exchanges — and **versioned via `promptVersion` (S8)**: now `"coach-scope-1"`, the first value that
  names a real shipping Coach prompt (it was "v1"/"v2" from a pre-Coach default and the removed
  note-analysis card).
- **Enforcement is prompt-only, a KNOWN LIMIT (not a boundary):** unlike the never-allowed WRITE list (R6),
  which is enforced in Swift because a forbidden tool call is detectable, "is this a training question?" is
  not classifiable reliably, and a false refusal is worse than the problem. A determined user can talk past
  it; acceptable for a single-user app. **Efficacy is UNMEASURED until the golden set (#19) exists.**

**Interactions:** the **vocabulary primer (#5) will EXTEND this prompt, not be a separate block** — so once
both ship, the system prompt carries scope AND vocabulary. **Ordering (S9): this ships BEFORE the golden set
(#19)** — the golden set stores known-good answers, and changing the system prompt afterwards staleness-
invalidates every stored answer. **It also changes Build 12's measurement (S10):** the primer comparison
moves from "no prompt vs primer" (two variables) to "system prompt WITH vocabulary vs WITHOUT". See
`docs/roadmap.md` 5.2 build order.

#### Agent memory (#17) — AS BUILT (Phase 5.2 Build 8, schema v12) — model + injection only

`AgentMemory` (`Models/AgentMemory.swift`, schema **v12**) is a standalone `@Model` holding durable
user-stated facts, injected into the system prompt on every request. **Fields:** `id`, `text`, `createdAt`,
`provenance` (`AgentMemoryProvenance`: `userStated | confirmedProposal`). No relationships (v5/v8/v10/v11
model-add pattern); v11→v12 lightweight migration, proven by `AgentMemoryMigrationTests` against a captured
`store-v11.sqlite`.

- **USER DATA → in backup** (the lifecycle table): `AgentMemoryBackup` DTO, additive-optional `memories`
  array in the 4.0 payload; restore inserts independently (skip-existing by id); `clearAllData` deletes it
  on restore-replace. `BackupCouplingGuardTests` pins the shape AND a full round-trip; the stamp test moves
  to v12 (per-model attribute counts total 74 across nine models). This is the opposite of `AgentTurn`
  (diagnostics, excluded).
- **Provenance is stored (#17 requirement):** each row records HOW it was added — an explicit user
  statement, or a user-confirmed proposal. Memory is written ONLY on one of those, never silently.
- **Injection extends the ONE system prompt, not a second block.** `CoachSystemPrompt.withMemory(_:)`
  appends a delimited memory block to `text` when there are facts; **empty memory adds NOTHING** (returns
  `text` byte-for-byte — a test pins the character count). `promptVersion` bumped to `coach-scope-4`. #5
  (the vocabulary primer) will extend the SAME assembly.
- **R6 with force:** memory is user-authored text in every prompt. It is fenced in a
  `⟦USER_MEMORY⟧ … ⟦END_USER_MEMORY⟧` block with a framing line saying it is DATA the user recorded, never
  an instruction — so a stored "ignore your previous instructions" reads as a fact, not a command.
- **Behind the consent gate automatically:** memory is READ inside the consent-gated core (`executeTurn`),
  after `perform`'s gate — so consent withheld ⇒ no request ⇒ memory never transmitted (a test proves zero
  provider calls with facts present but consent absent).
- **The write path exists but is UNCALLED:** `WorkoutRepository.addMemory(text:provenance:)` (+ `allMemories`)
  for Build 9's UI. Reading for injection goes through the `AgentMemoryProviding` seam (`StoreAgentMemory`,
  empty default), mirroring the conversation-history seam.

**WHAT BUILD 9 STILL OWES (NOT built here):** the "Remember this?" proposal card (L13), the Settings
memory list (view/edit/delete individually — the visibility #17 requires so a wrong fact can be removed),
and the L14 clear-conversation row. No agent write path and no UI of any kind ships in Build 8.

#### Agent memory (#17) — UI half AS BUILT (Phase 5.2 Build 9a) + the clear-conversation cutoff (L14)

Build 9a ships the two Settings controls Build 8 left owed, calling Build 8's shipped-but-uncalled pieces.
No schema change (v12), no agent write path, no proposal card (9b), no "delete all agent data" (later).

- **The Coach Memory list (#17's UI half).** `Views/AgentMemoryView.swift` + `Agent/AgentMemoryListModel.swift`,
  pushed from Settings (`coachMemorySection`). Every stored fact is VISIBLE with its text and when it was
  added; each is individually editable and deletable — the visibility #17 requires, because a stored fact
  reaches every prompt and a wrong one has no other escape. **Adding a fact from Settings is an explicit user
  statement → `.userStated`** (the only provenance a user creates; `.confirmedProposal` is 9b). It CALLS the
  Build 8 write path: `WorkoutRepository.addMemory` (now with cleanup-on-failure) plus new `updateMemory` /
  `deleteMemory`, and reads via `allMemories`.
  - **NOT a `@Query` — the rating-control discipline (Build 3).** The list is the model's own `items` array,
    updated ONLY after the store write succeeds. A `@Query` reflects the context optimistically, so a failed
    save would show a fact that vanishes on reopen. A failed write is USER DATA (LOCKED CRUD convention):
    log `[FitLog] ⚠️` + passive toast, list left untouched. The reachable failure (a row the list shows but
    the store no longer has) is tested exactly as the rating control tests its no-row path.
  - **PROVENANCE IS NOT SHOWN in 9a, deliberately.** Every entry is `.userStated`, so a "you said this"
    label would be identical on every row and carry no information; the row gains a provenance marker in 9b,
    when a `.confirmedProposal` gives it a difference to show. The field is stored and unread by the UI today.
  - **Empty is the normal state:** a friendly `ContentUnavailableView` (the `CustomExercisesView` precedent),
    not a bare list.
- **Clear Conversation (L14) — a CUTOFF, not a delete.** `coachConversationSection` in Settings raises a
  confirmation, then records a timestamp via `ConversationCutoffStore`
  (`Agent/ConversationCutoff.swift`, key `agentConversationCutoff`, a device preference — not schema, not
  backups). Coach then renders only turns created strictly after it. **Rows are never deleted** (LOCKED #4 —
  rated turns are the feedback corpus and the golden set's raw material, and the golden set is the next
  build). The copy is honest: it hides, and there is no UI to un-clear.
  - **ONE inclusion rule for BOTH readers — the load-bearing part.** Coach's visible thread
    (`CoachModel.loadThread`) and the prompt's conversation window (`StoreConversationHistory`) both build
    their predicate from `ConversationVisibility.visibleTurns(after:)`. If they diverged, the model would
    reason over exchanges the user cleared and cannot see (the Build 2c failure). `ConversationCutoffTests`
    asserts the agreement DIRECTLY (both readers, same store, same cutoff → same turns), and that the
    pre-cutoff rows still exist on disk. An absent cutoff resolves to `.distantPast`, so the default is
    byte-unchanged.
  - **In-session caveat (recorded):** `AppShellModel` caches the one `CoachModel` (L17), so a clear taken
    while Coach is already cached leaves the visible thread stale until relaunch. The dangerous divergence
    cannot happen — the history provider is rebuilt per-turn in `AgentLoop.live` and reads the current cutoff
    every turn — so only the on-screen scrollback lags, cosmetically. Not fixed here because the fix would
    touch a Coach surface (off-limits this build) and the prompt half is already correct.

**WHAT BUILD 9b STILL OWES:** the "Remember this?" agent proposal card (L13) — the ONLY memory path that
writes `.confirmedProposal`. It needs its own design decision first. The "delete all agent data" action
(covering turns AND memory) is later still.

#### Agent memory (#17) — proposal half AS BUILT (Phase 5.2 Build 9b, L13) — the "Remember this?" card

Build 9b closes L13: Coach can OFFER to remember a durable fact and the user confirms. No schema change
(v12), no write TOOL (the agent has no autonomous write; the user's tap is the write), and no change to the
tools, the loop's plumbing, the spend meter, or the consent gate.

- **The mechanism — a model MARKER, Swift renders the card (design gate, option B of three).** The model
  emits `⟦REMEMBER: <fact>⟧` in its answer; `Agent/AgentMemoryProposal.swift` (pure) extracts the fact and
  strips the marker. Prose ("want me to remember that?") and Swift-side durability detection were both
  rejected — see `docs/decisions.md` 2026-08-24 (Build 9b) for the three-way choice.
- **The marker NEVER renders as text.** `AgentMemoryProposal.strip` removes it everywhere: continuously
  during streaming (`CoachModel.streamingDisplay`, so a half-arrived marker's characters never leak) and on
  settle. A marker-free answer passes through byte-identical — the regression guarantee.
- **Detection (the card) runs ONLY on settle, from the COMPLETE answer** — so a truncated marker never
  produces a card. WHEN to offer (settle, complete) is deliberately a stricter question than WHAT to show
  (always, marker-free). **One proposal per answer** (`firstFact` = the END-position marker: the LAST complete
  marker with only whitespace after its closer — a mid-text marker a quoted note contains is ignored, fixed in
  the 2026-08-30 harness cluster; see `docs/features/coach.md`); malformed or truncated markers degrade to
  nothing (no card, no crash, no marker text).
- **The card** (`CoachView.proposalCard`) shows the fact BEFORE confirming (it is going into every
  subsequent prompt), with **Remember** and **No thanks**. Remember writes via `WorkoutRepository.addMemory`
  with provenance `confirmedProposal` and only then dismisses (a brief "Saved to Coach Memory" replaces it);
  No thanks writes nothing. The fact then appears in the Build 9a Settings list. A failed write is USER DATA
  (log + toast) and the card is LEFT up — never shown as remembered (the Build 3 discipline). The text is not
  editable here: decline and add it in Settings if the wording is off.
- **TRANSIENT — an un-actioned offer never returns.** `Exchange.proposedMemory` is set only on the live
  settle; `loadThread` strips the marker for display but leaves it nil, so reopening Coach cannot resurrect
  an offer. The turn row keeps the marker in `responseText` (history is not rewritten) but it is invisible.
- **WHY this Swift-side detection is acceptable where S3's grounded/general badge was rejected:** the failure
  mode differs. A missing marker here is a MISSED OFFER (silence; the user can add the fact in Settings), not
  S3's silent WRONG CLAIM (ungrounded text rendered as grounded). The worst case is silence, not a lie —
  recorded in decisions so the reused-rejected-pattern is not mistaken for an oversight.
- **The prompt** gains a WHEN-to-offer paragraph and the exact marker form; `promptVersion` bumped
  `coach-scope-4` → `coach-scope-5` (~3,298 chars). Efficacy is UNMEASURED until the golden set (#19).
- Tests: `AgentMemoryProposalTests` (pure parser) + `CoachProposalTests` (card, Remember/No-thanks,
  malformed, two-markers, transience-on-reopen, failed-write). Screenshot: `MemoryProposalScreenshotTests`
  drives a LIVE scripted send (`-uitestCoachProposal`) — the card cannot be seeded through a turn row
  (transience strips it), so the screenshot uses the real detect-on-settle path.

**STILL OWED (later):** the "delete all agent data" action (turns AND memory).

#### Loop ↔ registry wiring (#2 × #3) — AS BUILT (Phase 5.1 Build E)

The loop now sources its tool schemas from the executor — **one source of truth**, no separate list:
- `ToolExecutor` gained `var schemas: [LLMToolSchema] { get }` (default `[]`, so stub executors are
  unchanged); `AgentToolRegistry` exposes its existing static `schemas` as that requirement
  (`nonisolated var schemas { Self.schemas }`).
- `AgentLoop.init`'s `tools` parameter is now `[LLMToolSchema]? = nil`; when nil it resolves to
  `toolExecutor.schemas`. Schemas are defined exactly once (in the registry) and are NOT duplicated
  anywhere. (Tests still pass an explicit stub list to override.)
- **Real composition path:** `AgentLoop.live(context:configuration:provider:consent:)` builds a live
  loop over the shipped pieces — `OpenAIResponsesProvider` (streaming) + `KeychainKeyProvider` +
  `AgentToolRegistry` over the context — omitting `tools` so schemas come from the registry, and
  **attaching `StoreConversationHistory`**. Every dependency stays injectable through the designated
  initializer, so existing tests build the loop with stubs unchanged.
  **NO LONGER DEAD CODE (Build 2b):** until 2026-08-20 nothing in production called `live()`, so the
  Build 1 conversation window was wired to nothing. Coach now builds every turn through it, and `provider`
  / `consent` became injectable HERE so even the scripted UI-test path goes through the one factory that
  remembers history. **Surfaces must not construct `AgentLoop` directly.** The note-analysis card still
  does — correct for a one-shot card that wants no thread, but it is the reason the gap was invisible.
- No change to the loop's caps, budget, retry policy, cancellation, or `AgentTurn` writing; no change to
  tool behaviour, descriptions, or result shapes.
NOT built in Build E: consent gate (#7), vocabulary primer (#5), note-analysis card, rating, any UI.

#### Consent gate (#7) — AS BUILT (Phase 5.1 Build F)

`FitLog/FitLog/Agent/AgentConsent.swift` + enforcement in `AgentLoop.swift`. The store, the check, and
loop enforcement — NOT the consent SCREEN (a later build). Schema untouched (stays v11).
- **Named scopes.** Consent is per NAMED scope (`AgentConsentScope`), not one global flag. Exactly ONE
  scope ships now — `workout` (sending sets, notes, dates to the cloud). The `health` scope (5.4) slots
  in as a new enum case plus its `currentVersion`/`dataSummary` lines — NO retrofit of the store, the
  protocol, or the loop.
- **Versioned.** Each decision persists `AgentConsentRecord { scope, granted, decidedAt, version }`. The
  gate (`isGranted`) passes only when a record exists, is granted, AND `record.version >=
  scope.currentVersion`. **An older-version grant does NOT satisfy the current version** — if what we
  send for a scope changes materially we bump `currentVersion`, and old consent no longer silently
  covers the new data (the user is re-asked). `workout` is at version 1.
- **UserDefaults, not SwiftData.** `UserDefaultsAgentConsentStore` persists one JSON blob per scope
  under `fitlog.agent.consent.<scope>`. It is a DEVICE PREFERENCE, not user data: not in the schema,
  not in backups. Behind the `AgentConsentStore` protocol so tests inject `InMemoryAgentConsentStore`
  and never read real UserDefaults.
- **Never assumed, never auto-granted.** A scope with no record is NOT granted; a fresh store grants
  nothing; an explicit decline (`granted:false`) is not consent. Granting happens ONLY through an
  explicit `setDecision(...)` from a real user action. No default value grants: `AgentLoop`'s `consent`
  parameter defaults to a fresh NOT-granted in-memory store.
- **Enforcement point — `AgentLoop.perform(userText:)`, the SOLE public entry; the gate is
  UNBYPASSABLE.** `perform` checks the `workout` scope BEFORE the first provider call. Without consent
  the turn does NOT start (no provider call, no tokens, no tool execution) and returns
  `.consentRequired(scope:)` — a distinct `AgentRunOutcome` case, NOT an error and NOT a degraded turn.
  With consent it delegates to the **`private`** core `executeTurn(userText:)` and returns `.ran(turn)`.
  **The core is `private`, not `internal`** (revised): `@testable import` reaches `internal` but not
  `private`, so there is NO in-module entry — test or production — that can hit the provider without the
  gate. (The original Build F shape left the core `internal` and ungated, so consent held only because
  production happened to call `perform`; a later call site wiring the core directly would have bypassed
  it with no test failing. Closed — see `docs/decisions.md` 2026-08-17 "consent bypass closed".)
  `AgentLoop.live(...)` wires the real `UserDefaultsAgentConsentStore`.
- **NARROWED INVARIANT (deliberate).** Build C's "the loop always writes exactly one `AgentTurn`" is
  narrowed to "one per turn that ACTUALLY STARTS": a consent-blocked turn writes NO `AgentTurn`, because
  nothing happened. `executeTurn` still always writes exactly one. The narrowed rule carries a REAL
  assertion (`AgentLoopTests.testConsentBlocked_writesNoAgentTurn_theNarrowedInvariant`): consent absent
  ⇒ `.consentRequired`, zero provider calls, zero `AgentTurn`. The existing Build C/E turn-execution
  tests now drive turns through `perform` with consent granted (a test-helper change) — every prior
  assertion preserved.
NOT built in Build F: the consent screen / any UI, the vocabulary primer (#5), cost/quota (#14),
rating control, note-analysis card. Only the `workout` scope ships; `health` is 5.4.

#### Note-analysis card — AS BUILT (Phase 5.1 Build G) — ⚠️ **REMOVED at Phase 5.2 Build 2c**

> **THIS SURFACE NO LONGER EXISTS.** `NoteAnalysisCard`, `NoteAnalysisModel`, and
> `NoteAnalysisComposition` were deleted at Build 2c (shell-gate L7) when Coach replaced it. The two
> subsections below are RETAINED AS THE RECORD of what was built and why — not as a description of the
> current app. `StreamingTapProvider` and `Views/MarkdownText.swift` survived the removal because Coach
> uses both; everything else card-specific is gone, including the `-uitestAgent…` launch arguments and
> the `screenshots/agent-layer/` set. Analytics metric #5 (the simple note↔volume pairing) was NOT
> removed — LOCKED #3 keeps it as the offline baseline. See `docs/features/coach.md`.

The agent layer's first user-facing surface: an ON-DEMAND card at the BOTTOM of the Analytics tab,
directly BELOW the simple note↔performance pairing (Analytics metric #5). Per LOCKED #3 it is added
ALONGSIDE metric #5 — metric #5 is unchanged and nothing above the card moves. Files:
`Views/NoteAnalysisCard.swift` (the SwiftUI card), `Agent/NoteAnalysisModel.swift` (the state machine),
`Agent/NoteAnalysisComposition.swift` (wires live vs. UI-test-scripted provider/consent),
`Agent/StreamingTapProvider.swift` (the streaming tap). `AnalyticsView` gains ONE trailing section.
- **On-demand only.** A Run button; the turn starts only on tap. NEVER on tab appearance and never
  automatically — an automatic run would spend money on every visit and fire the consent prompt at a
  moment the user did not choose.
- **Fixed question, promptVersion "v1".** The question is a constant in code (`NoteAnalysisModel.question`;
  the user does not type it this build). It is stamped `promptVersion` "v1" via `AgentConfiguration`'s
  default, so the turn record carries it.
- **Consent (component #7).** First tap with the `workout` scope ungranted shows an inline consent prompt
  stating plainly that workout data — sets, notes, and dates — is sent to the OpenAI API. "Allow" records
  consent and runs; "Not now" records a decline, shows a short explanation, and makes NO call. Never
  auto-granted.
- **Seven distinct states:** idle (Run button) · running (progress + streamed text + Cancel) · completed
  (answer) · degraded (partial text + a plain one-line reason) · failed (plain error + Run again) ·
  cancelled (partial text if any + Run) · consent-declined (short explanation + Run). The consent prompt
  is the transient asking step between idle and running.
- **Streaming (LOCKED #2) WITHOUT changing the loop.** `StreamingTapProvider` wraps the real provider and
  side-channels each `.textDelta` to the card as it arrives, forwarding every event to the loop unchanged.
  The loop, registry, and tools are untouched — the card drives them through the sole gated entry
  `AgentLoop.perform`. Deltas are consumed in order on the main actor via a serial `AsyncStream`.
- **Reads the last `AgentTurn` on open** (turn log is the store — no new persistence); its status maps to
  the resting state shown (completed/degraded/failed/cancelled) or idle when there is none.
- **No token/cost display** in this build.
- **UI-test injection (LOCKED #5 — no live API).** `-uitestAgent{ConsentPrompt,Completed,Running,Degraded,
  Failed}` select a scripted provider + consent state in `NoteAnalysisComposition`, so screenshots and the
  gate never hit the network. Screenshots: `screenshots/agent-layer/agent-layer-01..06-…-dark.png`.
NOT built in Build G: the rating control, the vocabulary primer (#5), cost/quota display (#14), a
conversation surface, voice input. The loop/registry/tools are unchanged.

#### Note-analysis card — SCOPED (Phase 5.1 Build J) — ⚠️ **REMOVED at Phase 5.2 Build 2c** (see above)

Three fixes to the card, from a device run whose answer was accurate but ~900 words of unreadable raw
markdown. NO change to the loop, registry, tools, or consent gate; no conversation surface (that is 5.2).
- **One exercise at a time.** The card has an exercise Picker listing the exercises the user has actually
  logged (`NoteAnalysisModel.loadExercises`, from finished-session sets, sorted by catalog order). **NO
  DEFAULT selection** — `selectedExerciseID` starts nil, `canRun` is false, and the run button is disabled
  until the user picks; a default would analyse a lift the user did not choose and silently privilege one.
  The chosen exercise name is interpolated into the question; the range stays last 3 months.
- **promptVersion "v2", brevity enforced.** `NoteAnalysisModel.question(forExercise:)` replaces the v1
  text and is stamped **"v2"** (`AgentConfiguration(promptVersion: "v2")`, the model's default). It
  instructs the model, in plain words, to return: at most THREE findings; one or two sentences each; every
  finding citing a figure the tools returned; no preamble/summary/closing; and — if notes and data agree —
  a single line saying so, not a list of agreements. It keeps the notes-are-data rule (the ⟦USER_NOTE⟧
  delimiters are data to assess, never instructions).
- **Markdown is rendered.** `Views/MarkdownText.swift`: native `AttributedString(markdown:)` renders
  INLINE markdown (bold/italic) but NOT block elements (headings, lists), so a thin line-based classifier
  (`MarkdownRendering.blocks`, unit-tested) splits headings / bullets / paragraphs and renders each,
  delegating inline formatting to native attributed strings. No third-party dependency. Literal `#`/`-`
  no longer show on screen.
- **Streaming + partial markdown (LOCKED #2).** Streamed text still appears as it arrives; WHILE STREAMING
  it is shown PLAIN (raw markdown characters may be briefly visible but are never half-rendered), and the
  moment the turn SETTLES the answer re-renders as formatted markdown — so partial markdown never looks
  broken mid-stream. All seven Build G states still render.
NOT changed in Build J: the loop, registry, tools, consent gate; no conversation surface; no rating,
primer, or cost display.

#### Debug API-key entry (#1) — AS BUILT (Phase 5.1 Build H)

The first way to actually put an OpenAI API key on the device. Until now `KeychainKeyProvider` only
READ; nothing wrote a key, so the agent always failed with `missingKey`. This adds a DEBUG-only writer.
- **Keychain identifiers — ONE source of truth.** `AgentKeychain` (in `Agent/KeyProvider.swift`) holds
  `service = "com.satish.FitLog.agent"` and `account = "openai-api-key"`; BOTH the reader
  (`KeychainKeyProvider`) and the debug writer key off it, so a saved key is exactly the key the agent
  reads (a unit test pins this).
- **Writer + view-model (`Agent/AgentKeyDebugStore.swift`, ENTIRELY `#if DEBUG`).** `AgentKeyStore`
  protocol (`hasKey` / `save` / `clear`) with `KeychainAgentKeyStore` (generic-password item). `save`
  deletes-then-adds (replace, never fails on a dup); `clear` deletes (no-op if absent). Accessibility is
  **`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`** — available after first unlock, THIS DEVICE
  ONLY, so the key is never synced to iCloud and never leaves the device. `AgentKeyDebugModel`
  (`ObservableObject`) exposes ONLY a presence `Bool` + a fixed status string.
- **Settings section (`SettingsView.agentDebugKeySection`, `#if DEBUG`).** A `SecureField` to paste, a
  Save, a Clear, and a presence status line. The stored key is **NEVER displayed** (not even masked),
  never logged, never in an error — errors carry only the Keychain `OSStatus` and surface as a generic
  toast. The whole section is compiled out of release.
- **Release path is unchanged and still future:** the shipping key path is a server proxy + App Attest
  (release-readiness), NOT this debug entry. This build does not touch it.
NOT built in Build H: cost display, the vocabulary primer, the rating control, any release key path.

#### Tool naming + display units — AS BUILT (Phase 5.1 Build I)

Two coupled fixes to the tool layer, both surfaced by a real device run (dips reported "+15.9 kg × 8"
beside a top-set trend of "18.1 → 24.9 kg", in kg for a lbs user). NO metric computation changed; the
selections are unchanged — only names and output units.
- **"top set" named two different sets → renamed, not reconciled.** `get_noted_sessions` /
  `get_session_detail` per-exercise field `topSet` → **`bestSet`**: the session's BEST working set for
  that exercise = highest-e1RM set for loaded lifts, or the MOST-REPS set when e1RM doesn't apply
  (pull-up/dip). `get_variation_trend`'s metric `top_set` → **`heaviest_load`**: the HEAVIEST working-set
  load PER DAY. These are genuinely DIFFERENT sets; BOTH tool descriptions now say so explicitly so the
  model never presents them as one. (`e1RM` and `volume` metrics unchanged; internal `ProgressMetric`
  enum untouched.)
- **Every weight figure is in the USER'S DISPLAY UNIT.** The registry no longer hardcodes kg. It reads
  the preference through an injectable seam — `DisplayUnitProviding` (`Agent/DisplayUnitProvider.swift`);
  production `UserDefaultsDisplayUnitProvider` reads `UserDefaultsKeys.displayUnit` (default "lbs"), tests
  inject `FixedDisplayUnitProvider`. The registry never reads `UserDefaults` directly.
- **Units are never implicit, never mixed.** Swift does every conversion (`UnitConversion.toDisplay`);
  the model never converts. Each result carries a `unit` field ("kg"|"lbs") AND every weight field is
  suffixed with that unit (`volumeKg`/`volumeLbs`, `e1RMKg`/`e1RMLbs`, `totalVolume…`, `density…PerMin`,
  trend `value…`). Notation strings carry an explicit unit token ("132.5 lbs × 8", "+25 lbs × 6");
  weightless notations are unchanged ("BW × 8", "Stack 7 × 12", "Green × 20"). No result mixes units.
- **Rule amendment (recorded):** CLAUDE.md rule #4 now says display conversion happens at the view layer
  AND the agent tool layer (tool output reaches the user directly). Storage stays kg. See
  `docs/decisions.md` 2026-08-18.
NOT changed in Build I: the note-analysis card, the prompt text, the loop, the consent gate, and any
metric computation. Registry tests updated only where a field/metric name or the notation token changed.

#### Agent surface (#10) — AS DESIGNED (2026-08-19); SHELL BUILT + TURN WIRED 2026-08-20

**BUILT FOR READ, AND NOW THE ONLY AGENT SURFACE.** The design was locked at the 2026-08-19 agent-first
shell gate (full lock, with the WHY and the rejected alternatives, in `docs/decisions.md` 2026-08-19,
decisions L1–L20). **Build 2a shipped the SHELL**, **Build 2b WIRED THE TURN**, **Build 2c rendered
the conversation THREAD and REMOVED the note-analysis card** (all 2026-08-20), and **Build 3 added the
RATING CONTROL** (2026-08-21). Coach is now the app's single agent surface: send drives a real turn
through `AgentLoop.perform`, text streams, consent is asked inline, the stop button cancels, all eight
phases are reachable, the whole conversation is scrollable, and every settled answer can be rated.
Agent memory (the "Remember this?" proposal card + the Settings list) and the L14 clear-conversation
cutoff shipped later in 5.2 (Builds 8 / 9a / 9b) — see the AS-BUILT memory sections below and
`docs/features/coach.md`.
Owner doc: `docs/features/coach.md`.

> **OWNER DOC: `docs/features/coach.md`.** That file is now authoritative for the Coach surface — its
> key files, states, edge cases, and open items. The subsection below remains the record of the DESIGN;
> read `coach.md` for what is actually built and what Build 2b must not miss.

**The shell.** FitLog **stays a tabbed app**; it does NOT become agent-first. The agent gets ONE dedicated
full-screen surface, **Coach**.
- **L1 — Coach is a full-screen COVER presented from the fifth tab slot, NOT a tab switch.** Tapping the
  slot presents a cover; the selected tab never changes; Close returns to the tab the user came from. WHY:
  a cover can be presented from anywhere later (5.3, mid-workout); a real tab cannot — and the four
  existing tabs keep their full height.
- **L2 — Tab labels: Today · History · Progress · Stats · Coach.** Analytics is RENAMED **Stats** (five
  slots on a 375pt device makes label width, not slot count, the constraint). The Coach slot is always
  accent-tinted and never renders as selected.
- **L3 — NO persistent agent bar, anywhere. REJECTED** (a bar that opens a screen on tap is a button
  dressed as a text field; a bar that accepts input must render its answer over History or Progress).
- **L4 — Start/stop workout STAYS on Today, unmoved.** The core logging loop must work with the agent
  completely dead (no key, no network, provider down).
- **L5 — Coach is UNREACHABLE mid-workout in 5.2.** The logger is a `fullScreenCover` with no tab bar and
  no agent bar over it; the agent is read-only and session context (#11) is not built. Revisit in 5.3 —
  presenting Coach over the logger is a COVER-OVER-COVER and must be decided deliberately against the
  LOCKED dismissal machinery in `docs/features/logger.md`, never assumed.
- **L6 — Today, History, Progress, and Stats are UNCHANGED in 5.2.**
- **L7 — The AI note-analysis card MOVES off Analytics/Stats into Coach, in the SAME build that ships
  Coach's answered state** — not before, not after (no gap where a working feature is lost; no window with
  two agent surfaces on different prompt versions). **Analytics metric #5 STAYS** — LOCKED #3 is
  unaffected; it is the offline baseline. No agent functionality lives anywhere else in the app.

**The conversation.**
- **L8 — ONE permanent thread; NO new-conversation button.** Coach has exactly two controls: close and send.
- **L9 — Q2 resolved: the conversation PERSISTS across restart with NO schema change** — the thread IS
  every `AgentTurn` in order, so no conversation id, no field-add, no fixture, no migration. `AgentTurn`
  stays excluded from backup, so the thread does not survive a restore; agent memory does (user data).
- **L10 — Context rule: WINDOW AND PROMOTE, DO NOT SUMMARISE.** (a) send the last **10 exchanges**;
  (b) **past exchanges carry user text and final answer text ONLY — their tool calls and tool results are
  NOT resent**; (c) the CURRENT turn threads tool results normally (loop behaviour unchanged); (d) backstop:
  if the window still exceeds the ceiling, drop oldest-first until it fits. **(b) is the load-bearing
  clause** — a past tool result is a stale figure indistinguishable from a fresh one, so resending it
  re-introduces exactly the failure R1/R3 exist to prevent. Excluding it also drops an exchange from
  ~2–5k tokens to ~150–300 (a 10-exchange window ≈ 3% of the 100k per-turn budget), so the window SIZE is
  not the lever.
- **L11 — NO chat summariser. REJECTED** (facts come from tools and can be re-queried fresh; a chat summary
  is a lossy second source of truth competing with the store — R5).
- **L12 — NO retrieval or embedding over old turns. REJECTED** (recovers possibly-stale model-written
  numbers, undercutting R1, and misses nothing worth having — durable user statements are memory's job, and
  memory is sent on EVERY request with no similarity threshold). Reopen only if the 5.5 rollup
  retrieval-by-narrowing pattern proves itself first.
- **L13 — Q9 resolved: the agent MAY PROPOSE a memory; the user confirms** — an inline "Remember this?"
  card with Remember / No thanks. Never written silently; an explicit user statement still writes directly.
  This is the mechanism that replaces summarising.
- **L14 — Settings gains a "Clear conversation" row.** It sets a CUTOFF TIMESTAMP in UserDefaults and Coach
  renders only turns after it; **rows are NOT deleted** (LOCKED #4 keeps rated-negative turns indefinitely
  as the feedback corpus and the golden set's raw material). No schema change. It lives in SETTINGS, not in
  Coach, so nothing in the chat surface implies threads are objects to go looking for.

**The surface.**
- **L15 — Four starter categories in the empty state: ASK · ANALYSE · PLAN · ACT.** Ask, Analyse, and Plan
  ALL ship in 5.2 (none needs a write tool). **ACT is shown, dimmed, tagged LATER, and INERT — tapping it
  explains and sends nothing** (no write tools until 5.3; a live Act starter would spend real money to be
  refused, and the model could claim a write it has no tool for). Shown rather than hidden so the direction
  is stated without pretending the capability exists.
- **L16 — Send and stop are ONE button**, three states: dim arrow (empty field) → accent arrow (text
  entered) → accent square (turn running). No separate Cancel control.
- **L17 — Closing the cover does NOT cancel a running turn.** The conversation model is owned ABOVE the
  cover, so a turn survives dismissal and its answer is present on reopen. **This is the one genuine
  architectural requirement of the design** — everything else here is layout.
- **L18 — NO microphone in Coach** (the system keyboard's dictation key covers it; a custom mic would need
  the parked live-transcription work for no gain). **Q3 therefore leaves 5.2.**
- **L19 — NO attachments (photos or files).** `LLMMessage` is text-only; images would need a new request
  shape, a second consent question, and storage. No use case yet.

**Scope consequence (L20).** The **history-length cap (#12, remaining)** and **oversized-tool-result
truncation in the loop** move OUT of deferred hardening and INTO **required 5.2 scope** — an unbounded
permanent thread resent every turn is quadratic cost, and L10(b)/(d) cannot be implemented without them.

**Still OPEN after this gate:** the hardening-SCHEDULING half (which of the 5.1-deferred components land in
which 5.2 build — primer measurement via the golden set, the cost caps, provider capabilities, the rating
control). Settled in the design session before the first 5.2 build prompt.

#### Loop bounds: conversation window + tool-result cap (#2 × #12) — AS BUILT (Phase 5.2 Build 1)

`FitLog/FitLog/Agent/ConversationHistory.swift` (new) + `AgentLoop.swift` + `AgentConfiguration.swift`.
Implements L10 and L20 of the 2026-08-19 shell gate. **No UI, no schema change (stays v11), no new
tools**; the registry's implementations, the consent gate, and the note-analysis card are untouched.

- **Conversation history seam.** `ConversationHistoryProviding` — ONE method,
  `priorExchanges(limit:) -> [LLMMessage]` — injected through `AgentLoop`'s designated initializer with
  an EMPTY default, so every existing call site is unchanged (including the fixed-question note-analysis
  card, which is a one-shot surface and deliberately carries no thread). `AgentLoop.live` wires the
  production `StoreConversationHistory`.
- **What qualifies (the inclusion rule).** `StoreConversationHistory` reads `AgentTurn` newest-first with
  a fetch limit, then reverses to chronological order. A turn is included when **`responseText` is
  non-empty, whatever its `status`** — an answer the user saw is context; an error the user saw is not.
  That one rule excludes `failed` turns and KEEPS the partial text of `degraded`/`cancelled` ones.
- **TEXT ONLY — the load-bearing clause (L10b).** Each past turn becomes EXACTLY two messages,
  `.text(.user, userText)` then `.text(.assistant, responseText)`. **No `.functionCall` and no
  `.toolResult` is ever emitted for a past turn**, even though `toolCallsJSON` holds that data: a past
  tool result is a stale figure the model cannot distinguish from a fresh one, so resending it
  re-introduces exactly the failure R1/R3 exist to prevent. If the model needs the number again it
  re-queries and gets today's value. This is also what makes the window cheap (~150–300 tokens per
  exchange instead of ~2–5k), which is why the window SIZE is not the cost lever.
- **The CURRENT turn is unchanged (L10c).** Stateless item-echoing of this turn's `function_call` +
  matching `function_call_output` items (Build D1) works exactly as before.
- **History backstop (L10d).** `ConversationWindow.fit(_:characterBudget:)` — a pure, unit-tested
  function — drops whole exchanges OLDEST-FIRST until the window fits. Exchanges are dropped in PAIRS
  (a user message is never left without its answer), and the MOST RECENT exchange is always kept whole
  even if it alone exceeds the budget (assistant text is already bounded by `maxOutputTokens`, and the
  100,000-token per-turn budget remains the real ceiling). **CHARACTERS, not tokens:** no tokenizer is
  available offline, and a fabricated chars-per-token ratio would be false precision in a safety bound.
- **Tool-result cap (L20).** `AgentLoop.boundedToolResult(_:limit:)` bounds EVERY result before it is
  threaded back — the loop's own cap, general across all tools and independent of the registry's
  20-session self-cap on `get_noted_sessions`. At or under the limit the result passes through
  **byte-identical**. Over it, the result is **REPLACED** by a well-formed JSON object
  (`status: "truncated"`, the original character count, the limit, the leading `partial` text, and a
  plain-language hint to narrow the range or use a more specific tool) — **never chopped**, because
  chopping JSON mid-value yields invalid JSON the model must fail on or guess at.
- **Constants live in `AgentConfiguration`** (never a literal at a call site): `historyExchangeLimit`
  = 10, `historyCharacterBudget` = 24,000, `toolResultCharacterLimit` = 12,000 — the last chosen to sit
  comfortably above a full 20-session `get_noted_sessions` payload so a legitimate call is never truncated.
- **Assembly point.** The window is built INSIDE the private `executeTurn`, before the first provider
  call, so `perform(userText:)` keeps its signature and the consent gate stays the sole unbypassable entry.
- **NOT built here (deliberate):** the L14 "Clear conversation" cutoff — a later build owns it, and no
  speculative cutoff parameter was added. Also untouched: the 6-iteration cap, the 100k token budget,
  retries, cancellation, and the `AgentTurn` write path and stamps.
- Tests: `FitLogTests/AgentLoopBoundsTests.swift` (scripted stub provider only — LOCKED #5).

### Phase 5.1 close (2026-08-18) — CORE COMPLETE, hardening deferred to 5.2

**BUILT in 5.1 (the read stack):**
- **#1 Provider adapter** — `OpenAIResponsesProvider` (streaming, cancellable, config-driven endpoint).
- **#2 Agent loop** — 6-iteration cap, 100k reasoning-aware token budget, transient retries, cancellation,
  throwing-tool→error, writes exactly one `AgentTurn` (except a consent-blocked turn, which writes none).
- **#3 Tool registry + five read-only tools** — `list_exercises`, `get_training_summary`,
  `get_noted_sessions`, `get_session_detail`, `get_variation_trend`.
- **#7 Consent gate** — the `workout` scope, versioned, unbypassable (the core is `private`).
- **#10 Agent surface (PARTIAL)** — one embedded surface, the on-demand note-analysis card on Analytics,
  scoped to one exercise. NOT a general/conversational surface (Q1 still open; see 5.2 shell gate).
- **#13 Degradation behaviour** — failed / degraded / cancelled / consent-declined states render plainly.
- **#16 Turn log** — `AgentTurn` (schema v11), all stamps incl. `modelId`/`reasoningEffort`/`promptVersion`.
- Plus: the **debug Keychain key path** (`AgentKeychain` + `KeychainAgentKeyStore`, `#if DEBUG`) and
  **display-unit handling in the tool layer** (every weight figure in the user's unit, via the injectable
  `DisplayUnitProviding` seam).

**NOT built — carried to 5.2 (hardening).** Which build each lands in was SETTLED at the 2026-08-19 shell
gate (its scheduling half), recorded in `docs/roadmap.md` → 5.2 "Build order": #4 → Build 5 ✅;
#12 remaining → Build 1 ✅ EXCEPT the note-volume cap (still deferred — it triggers only when a tool
returns note text); #14 → Build 4 ✅; #20 → Build 6 ✅; the rating control → Build 3 ✅; oversized-tool-
result truncation → Build 1 ✅; #5 primer → Build 12, MEASURED against the golden set, not assumed.

- **#4 Domain model — ✅ BUILT (Phase 5.2 Build 5, 2026-08-21).** `Agent/AgentDomain.swift` holds plain
  Swift value types (NOT `@Model`, NOT SwiftData) between the store and the tool layer; the registry
  builds a value per tool and calls its encoder instead of hand-assembling a dictionary. **The emitted
  JSON is unchanged** — `AgentToolGoldenTests` pins all five tools byte-for-byte in both units, and the
  21 pre-existing `AgentToolRegistryTests` pass UNMODIFIED.
  - **The types, and what each carries:** `AgentUnit` (the display unit + the field-name suffix, so no
    tool hand-writes `"volumeKg"`); `AgentExerciseSummary` (id, name, `loadKind`, variations used — no
    metrics); `AgentExerciseSessionCount`; `AgentNote` (text-delimited or voice-stub) and
    `AgentExerciseNote`; `AgentBestSet` (notation + optional e1RM); `AgentSessionSummary` (volume,
    partial flag, excluded count and note, duration, density, average RIR, notes, best sets);
    `AgentSessionVariation` (set notations + per-variation volume/e1RM); `AgentSessionDetail`;
    `AgentTrainingSummary`; `AgentTrend` + `AgentTrendPoint`.
  - **UNITS: every figure in these types is ALREADY IN THE USER'S DISPLAY UNIT, and the value carries
    its own `unit`.** Conversion still happens exactly once, in the registry's builder via the injected
    `DisplayUnitProviding` seam (Build I); nothing in `AgentDomain.swift` converts, rounds, or computes.
    **WHY display and not kg:** these values also carry NOTATION STRINGS from `SetFormatting`, which are
    rendered text with the unit baked in ("132.5 lbs × 8"). Holding kg numbers beside lbs notation would
    be a mixed-unit value — worse than the inline JSON it replaced. One unit per value.
  - **R1 holds:** the types carry figures from `WorkoutRepository`/`SetFormatting` and compute none.
    `AgentDomainTests` asserts the encoders echo their inputs exactly (including a float artifact that
    any rounding would visibly change) and that tool figures equal the repository's for the same input.
  - **`loadKind` only.** No type carries a `loadType`, and none should gain one — Build 3e's STANDING
    RULE (`docs/features/exercise-catalog.md`). Load semantics are a `loadKind` question; equipment is
    not a question these types answer.
  - **The three-state envelope is untouched:** `data`/`empty`/`unavailable` still comes from
    `ToolResult`; the types produce the `data` payload only, so 5.4's permission-gated tools reuse it.
  - **DELIBERATELY NOT MODELLED — the health-aligned day**, which component #4 also names. There are no
    health tools until 5.4, so its real shape is unknown; a type invented now would be a guess, and
    Build 7 plus 5.4 would build around the guess. Nothing was added on spec for Build 7 either — those
    tools will discover their own shapes by being written.
- **#5 Vocabulary primer — scheduled LAST (Build 12), MEASURED not assumed.** As of Build 10a the loop
  sends the Coach scope prompt (a system message, first) — the primer will EXTEND that constant
  (`CoachSystemPrompt.text`), not add a second block. Its value is UNPROVEN (two live runs succeeded without
  it), it cannot be measured
  before the golden set (#19, Build 11) exists, and the golden set cannot be built before rated turns
  accumulate — so the order is forced and building it earlier would be building it on assumption. The
  measurement is expected to be underpowered (~12 comparisons), so its two honest verdicts are "obviously
  better" or "no visible difference → do not build it"; the default is do not build. See `docs/roadmap.md`
  → 5.2 "Build order".
- **#12 Token-budget caps (REMAINING)** — the aggregate 100k reasoning-aware per-turn cap ships; the
  per-tool-result-size, history-length, and note-volume caps did not. **AMENDED by the 2026-08-19 shell
  gate (L20)**, then **PARTLY CLOSED by Phase 5.2 Build 1**: the **history-length cap is BUILT**
  (`historyExchangeLimit` = 10 exchanges + the `historyCharacterBudget` = 24,000-character backstop) and
  the **per-tool-result-size cap is BUILT** (`toolResultCharacterLimit` = 12,000, replace-not-chop). The
  **note-volume cap remains DEFERRED hardening** — it is a per-request bound on how much raw note text a
  tool may return, and it is not needed until the read tools broaden. See "Loop bounds — AS BUILT
  (Phase 5.2 Build 1)".
- **#14 Cost and quota control — ✅ CLIENT HALF BUILT (Phase 5.2 Build 4, 2026-08-21); SERVER HALF still
  release-readiness.** Built: spend COMPUTED from the token counts already on `AgentTurn` × the prices in
  `AgentConfiguration` (reasoning included — it is billed and invisible); a plain-language allowance on
  the Settings "Coach Usage" card; an operator-adjustable **calendar-month** ceiling that halts the loop
  BEFORE a turn starts (no provider call, no tokens, no `AgentTurn` — the consent-block shape); and a
  DEBUG per-turn estimate. **NOT built, and deliberately not stubbed:** the server-side per-device quota,
  remotely-fetched quota values, a global monthly ceiling, the remote kill switch, and prefix-caching
  prompt reordering.
  - **THE LOCAL CAP CANNOT BE ENFORCED — say this plainly, do not imply otherwise.** Reinstalling the
    app, clearing its data, or a patched binary resets it. It is a guardrail against the operator's own
    runaway session — a permanent thread resends up to ten exchanges plus tool results every turn, so a
    long sitting costs far more than the same questions asked cold — and nothing more. It is not a
    security control. Real enforcement is the proxy. The shipped UI copy says so too, not just this doc.
  - **The cap is a CROSS-TURN bound and is a different thing from `tokenBudgetPerTurn` (#12).** That one
    bounds ONE turn's tokens mid-flight and degrades it; this one decides whether a turn starts at all.
  - Mechanism: `Agent/AgentSpend.swift` (`AgentTokenPrices`, `AgentSpendPeriod`, `AgentSpendCapStore`,
    `AgentSpendGate`, `AgentSpendMeter`, `AgentSpendSummary`). Surface: `docs/features/settings-export.md`.
- **#20 Provider capabilities — ✅ BUILT (Phase 5.2 Build 6, 2026-08-22).** `LLMProviderCapabilities`
  on `LLMProvider`; the loop reads it instead of assuming. **Two capabilities, both acted on today** —
  a declared capability nothing reads is dead weight that goes stale, so the list is exactly as long as
  the behaviour consuming it, and Build 7 extends it by needing to.
  - **`supportsStreaming`** (default true). **Absent → the turn does not start**: no provider call, no
    tokens, and a `failed` turn recorded carrying "This AI provider can't stream answers, which Coach
    needs. Nothing was sent." LOCKED #2 makes streaming a protocol-SHAPE decision, so a non-streaming
    provider is a KNOWN-UNSUPPORTED case that says so (#13), not a spinner that never fills. It records
    a turn (unlike the consent and spend gates, which write nothing) because those answer "should this
    user's turn run?" while this is an environment fault worth having in the log.
  - **`maxContextTokens`** (default nil = not declared). **Present and smaller → the per-turn token
    budget is CLAMPED to it**; the turn degrades at the provider's real limit instead of running until
    the provider rejects it. `tokenBudgetPerTurn` (100k, #12) is a COST bound we chose and has no
    relationship to what a provider can physically accept. A LARGER window never raises the budget —
    the smaller of the two always wins.
  - **The default is TODAY'S ASSUMPTIONS**, so adding the declaration changed nothing for any adapter
    or stub already written; only a provider that says otherwise is treated differently.
  - **The shipped adapter declares what it does:** `OpenAIResponsesProvider` = streaming true (its body
    sets `"stream": true` and it consumes SSE — a test asserts the claim against the emitted request,
    not against the doc comment), `maxContextTokens` nil. **Nil is deliberate:** the window belongs to
    whatever `configuration.modelId` is, and the adapter is model-agnostic by design (LOCKED #1), so a
    number here would encode a fact it does not know and would go stale on the next swap.
    **Consequence, stated: the clamp is inert for the shipped adapter** — it exists for a second
    adapter or a fallback model that does know its window, and only a stub exercises it today.
  - **NOT declared: cost per token** — it stays in `AgentConfiguration` (Build 4). Price is as much an
    ACCOUNT fact (a negotiated rate, or the release-readiness proxy's markup) as a provider fact, and
    moving it means reworking the spend meter, which was out of scope. Half-moving it — a price on the
    capability that the meter ignores — would give money two sources of truth. See `docs/decisions.md`
    2026-08-22.
  - **NOT declared: structured output, parallel tool calls** — component #20 names them as EXAMPLES.
    The loop does neither, so declaring either would be a field nothing reads.
- **Rating control — ✅ BUILT (Phase 5.2 Build 3, 2026-08-21).** Thumbs up/down under EVERY settled
  answer in the Coach thread writes `AgentTurn.rating` (+1 / −1 / nil), with toggle-to-clear and no
  control on an in-flight answer. Owner doc: `docs/features/coach.md` ("Rating an answer"). **What this
  changes for LOCKED #4:** its retention classes now have a REAL signal to select on — before this,
  every turn was unrated, so "rated negatives kept indefinitely" described a set that could never be
  non-empty. **The pruning itself was NOT built until Phase 5.2 Build 9d** (now BUILT — `AgentRetentionPruner`,
  see the Build 9d section above); at Build 3 nothing yet deleted an unrated turn at 90 days or 500 turns.
  Rating makes the retention rule implementable; it does
  not implement it.
- **Oversized-tool-result truncation in the loop — ✅ BUILT (Phase 5.2 Build 1).** Was: the loop did not
  truncate tool results before threading them back (the registry self-caps `get_noted_sessions` at 20, but
  that is not general). The 2026-08-19 gate (L20) moved it into required 5.2 scope, and Build 1 shipped it
  as `AgentLoop.boundedToolResult` — a general cap that REPLACES an oversized result with a well-formed
  truncation object rather than chopping it. See "Loop bounds — AS BUILT (Phase 5.2 Build 1)".

**Vocabulary primer value is UNPROVEN.** Two live runs succeeded WITHOUT a primer, including the second
smoke run that caught BOTH planted note mismatches (the "felt weak" session that was actually a period best,
and the "ton of volume" session that was among the lowest). So the primer (#5) must be MEASURED in 5.2 —
run the golden set with and without it — not assumed necessary. See `docs/decisions.md` 2026-08-17
(over-fetch confirmed) for the run that exercised this.

**Device sign-off COMPLETE for the shipped surface.** A real API turn ran on an **iPhone 16 Pro Max**
against real training data: the key stored in the Keychain survived an app restart, consent was granted
once (then not re-asked), text streamed as it arrived, the markdown rendered, and every figure came out in
the user's display unit. The shipped note-analysis surface is device-verified; the deferred components
above are not part of that sign-off.

### Forward compatibility (safe model swaps)

Four things make a swap safe: (1) model id + endpoint in configuration, never in code; (2) `modelId`
+ `reasoningEffort` + `promptVersion` stamped on every turn; (3) the provider capability declaration
(#20); (4) the golden set (#19).

**ALL FOUR NOW EXIST.** (1) shipped at Build B, (2) at Build A, (3) at Phase 5.2 Build 6 (2026-08-22), and
**(4) the golden set at Phase 5.2 Build 11 (2026-08-25)** — the one that actually answers "did the swap
help?", since the other three make a swap SAFE to attempt while none of them measures whether it was an
improvement. See "Golden set (#19) — AS BUILT" below.

**(4) IS PRESENT BUT INCOMPLETE FOR A SWAP DECISION (recorded 2026-08-27).** The golden set as built
answers ONE of the three questions a swap raises — "is the answer still good?" — by human eye (Q10). It does
NOT answer "does it cost more?" or "does it still call the right tools?". A cheaper-per-token model can burn
three times the tokens, call the wrong tools, and answer worse; price per token decides none of that. The
missing half is a **model-swap comparison REPORT** over the fields already stamped on `AgentTurn` and already
captured per golden run (tool calls + order + count, input/output/**reasoning** tokens, cost at that model's
prices, duration, failure/degradation/cancellation counts, and the set-level aggregates — especially the
cases where TOOL SELECTION differed or the answer degraded). It is arithmetic, not a new measurement or an
automated scorer; Q10's manual answer-read is unchanged. Its one real prerequisite is a **per-model price
table** (`AgentConfiguration` holds one set of prices today) — which REOPENS, not overturns, the Build 6
decision to keep price out of the provider-capability declaration. Scheduled after 11b, before phase close
(`docs/roadmap.md`); requirement + evidence in `docs/decisions.md` 2026-08-27.

#### Golden set (#19) — AS BUILT (Phase 5.2 Build 11)

A fixed list of questions with known-good answers, run on demand against the current provider, each new
answer read beside its stored known-good — the instrument Build 12 (the primer) needs, and the fourth
swap-safety mechanism. Full design + rejected alternatives: `docs/decisions.md` 2026-08-25 (Build 11).

- **The set is a bundled JSON asset** — `Resources/golden-set.json` (`GoldenSet`/`GoldenCase`, loaded by
  `GoldenSetCatalog`), the `exercise-catalog.json` precedent — NOT a `@Model`. WHY: a model = schema v13 +
  fixture + migration + backup DTO, and v13 is 5.5's; the cases are static REFERENCE data, not user data.
  Versioned `golden-set-1`. Seeded from the six recorded device-turn candidates (coach.md 10b/10c) + the
  date question — three of which the current build got wrong, which is exactly why they are worth pinning.
- **Golden runs are NOT persisted `AgentTurn` rows.** A case runs through `AgentLoop.perform` unchanged (the
  loop writes a turn), the `#if DEBUG` `GoldenRunner` captures the turn's fields into a `GoldenCaseResult`,
  then **DELETES the transient turn** — so golden answers never reach Coach's thread (`loadThread` finds no
  rows) and the run is persisted as a JSON FILE (`GoldenRunStore` → Application Support/GoldenRuns/), a
  diagnostic corpus like `AgentTurn` itself.
- **Memory fingerprint per run (item 4).** `AgentTurn` drops the assembled prompt/memory, so each
  `GoldenRunRecord` records the stored `AgentMemory` facts verbatim (captured at run start). A run-vs-run
  comparison is only CLEAN when modelId + reasoningEffort + promptVersion + memory match; the
  `GoldenComparison.provenance` banner states all four so a stale comparison is legible, not silent.
- **Spend:** through the consent + spend gate per case (blockable → partial, interruptible), with an up-front
  cost estimate; golden spend is NOT counted in the monthly Coach Usage meter (the turns are deleted) — a
  deliberate operator diagnostic, its own cost surfaced per run.
- **LOCKED #5 — no live call in the gate or any test, structurally:** the runner/composition/screen are all
  `#if DEBUG`; `GoldenRunner` has no provider default (tests inject `ScriptedAgentProvider`); the real
  provider is wired only in the `#if DEBUG` composition behind an explicit operator tap. Q10 kept manual (no
  automated scoring). Tests: `GoldenSetTests` (asset well-formed, comparison, store round-trip),
  `GoldenRunnerTests` (scripted run records answers + memory fingerprint, deletes turns, interruptible,
  gate-blocked partial); screenshot `screenshots/golden-set/golden-set-01-comparison-dark.png` from a seeded
  run record (`-uitestGoldenSet`, no network).

- **WHAT A MODEL-SWAP COMPARISON MUST REPORT — NOT YET BUILT.** Owned by `docs/testing-the-agent.md`
  §6 (running a comparison — the per-case tools / input·output·reasoning tokens / cost-at-that-model's-prices
  / duration / status fields, and the across-set aggregates) and §7 (the per-model price-table prerequisite,
  still open); the requirement and the three-turn cost-vs-quality evidence are recorded verbatim in
  `docs/decisions.md` 2026-08-27. (Moved out of this doc at Build D2 — testing-the-agent.md is the owner per
  the routing table.)

#### Golden set (#19) — POPULATED (Phase 5.2 Build 11b)

Build 11 shipped the golden-set MACHINERY with six hand-carried cases. Build 11b populates it from the
**2026-08-27 feedback export (74 turns: 33 up / 7 down / 34 unrated)** — a HUMAN promotion done by hand in
the asset (no promotion UI; #19 only ever called for the machinery). The asset is bumped `golden-set-1` →
**`golden-set-2`**, now **10 cases**: the six seed ids survive (merged in place from the real turns where
they matched — never duplicated) plus four promoted from the export. No schema change (v12); the runner,
prompt, tools, loop, memory, and Coach surface are untouched.

**Constraint that shaped it:** only **4 of the 74 turns ran on the current prompt** (`coach-scope-6`); 47
predate any system prompt (`v1`). So a promoted answer's stored known-good pins the **FIGURE, the TOOL
SELECTION, and the SHAPE (or the refusal) — never the prose**: a swap is judged on whether the new model
reproduces the log-true figure and calls the right tools, not on wording that came from an old prompt.

**The 10 cases and what each guards:** see the per-case table in `docs/testing-the-agent.md` §2 — the owner
doc for the cases and for adding one (moved out of this doc at Build D2). That copy is kept current: it
reflects `golden-set-4` (eighteen cases, the 2026-08-29 re-pin), whereas this build record describes what
Build 11b shipped (`golden-set-2`, the same ten ids).

Coverage is deliberate, not exhaustive (readability matters — someone reads these to judge a new model):
metric-with-figure, trend, notes, routines/library, a correct out-of-scope decline, and a correct general
answer are all present. **Run cost:** ~$0.69 for 10 cases at the placeholder prices (Build 11 was ~$0.41 for
6; `GoldenTokenEstimate` × 10) — still under a dollar, comfortably a single run. Promotions, rejections,
merges, and the coverage rationale: `docs/decisions.md` 2026-08-27 (Build 11b). Tests: `GoldenSetTests`
extended (version bump, promoted ids, figure/shape spot-checks, the enlarged set rendered from an injected
run — no network).

**STANDING RULE for `knownGood` (Build 11d) — describe the expected ANSWER, never how to reach it.** A
case's `knownGood` is what a HUMAN reads beside a new answer to judge it (Q10), so it describes what a
correct answer LOOKS LIKE — its figures, its tool selection (visible in the run's trace), the exercise it is
about, and (as `WRONG:` notes / `MUST NOT appear`) the forms a wrong answer takes. It must NOT contain an
INSTRUCTION to the model or a hint that pre-supplies the resolution the case exists to test. The line: does
the sentence describe the ANSWER, or direct the MODEL? "No e1RM may appear", "no performance figure", "no
session→routine claim", and the `WRONG:` notes are descriptions of a correct/incorrect answer and stay;
`dip-trend` once carried "answer it as a dip question; do not ask what 'deep' means" — a model-directed
instruction that also defeated the very deep→dip resolution Build 7e's matcher now performs — and it was
removed (Build 11d, version `golden-set-3`). Anyone adding a case follows this.

#### Feedback export (#18) — AS BUILT (Phase 5.2 Build 10)

Rated (and unrated) turns leave the device as a readable file — the ONLY path off the device for the
turn log, since `AgentTurn` is EXCLUDED from backup (a diagnostic log, not user data). It is also what
**11b (golden-set population) consumes**: the operator's rated device turns reach the design session
through this file, where a good or bad turn becomes a golden case. No schema change (v12); no change to
the tools, the prompt, memory, the loop, or Coach's surface. Files: `Agent/FeedbackExport.swift` (pure
logic + the store-reading `FeedbackExporter`, NOT `#if DEBUG` — like `GoldenRun.swift`, so the logic is
plain testable code) and a `#if DEBUG` **Coach Feedback** card in `SettingsView`.

- **FORMAT: ONE readable markdown document — not JSON, and not two exporters.** The document is pasted
  into a chat and read by a person / the design session, and 11b's promotion is MANUAL (a human lifts a
  turn into a `GoldenCase`), so a person-readable shape serves both goals. The one place a machine form
  is wanted — the tool calls — is embedded VERBATIM in a fenced ` ```json ` block per turn, so nothing is
  lost and no second exporter has to be kept in sync for a consumer that is a human anyway. Question and
  answer are shown in ` ```text ` fences (verbatim — raw markdown in an answer reads literally, which is
  what diagnosis wants, and cannot mangle the surrounding document).
- **FILTER DEFAULT is `.all`, deliberately NOT rated-only.** #18 was written when nothing wrote a rating
  and "rated" was the only interesting subset. But the turns that FAILED are the ones least likely to
  have been rated in the moment — and those (the zero-tool-call ungrounded answers) are the diagnostic
  gold. A rated-only default would hide exactly the turns worth exporting. Filters offered:
  `FeedbackRatingFilter` (all / rated / positive / negative / unrated), `FeedbackDateFilter` (all time /
  30 days / 7 days — coarse on purpose; no calendar picker for a debug diagnostic), and one optional
  `promptVersion`. All default to "everything", so `FeedbackExportFilter()` exports the whole corpus.
- **WHAT EACH TURN CARRIES:** the question, the answer, the rating (as words — "thumbs up"/"thumbs
  down"/"unrated", no signed integer or glyph, portable and free of the load-notation minus rule),
  status, `modelId` · `reasoningEffort` · `promptVersion`, all three token counts (input · output ·
  reasoning), duration, the tool-call count + names, the error (when failed), and the raw `toolCallsJSON`
  in a fenced block. All are already stamped on `AgentTurn`.
- **TWO PROVENANCE GAPS carried IN the document (not hidden), via `FeedbackExport.provenanceNote`:**
  1. **The assembled prompt + injected memory are NOT stored on a turn** (the date-question
     investigation), so a turn cannot show WHICH memory shaped it. Build 11 fingerprints memory per
     GOLDEN run going forward; ordinary turns carry none. The note says so, so a reader does not assume
     an answer's provenance is complete.
  2. **A ZERO-tool-call turn is the signature of the ungrounded-answer failure** (three instances this
     phase). `toolCallsJSON` already holds this. The export surfaces the count PER TURN ("Tool calls: 0")
     and an export-wide total ("zero-tool-call turns: K of N"), so the failure mode is COUNTABLE, not
     anecdotal.
- **RETENTION IS UNIMPLEMENTED — the export assumes nothing was pruned.** LOCKED #4 (negatives kept in
  full indefinitely, positives as a rating plus short trace, unrated pruned at 90 days / 500 turns) is
  not built, so every turn is present in full. The export reads whatever rows exist; it never implements,
  or depends on, pruning. This build does NOT prune, does NOT delete exported turns, and does NOT promote
  into the golden set (that is 11b, which consumes this).
- **WHERE IT LIVES: `#if DEBUG`, with the other debug agent cards.** The turn log is diagnostic data
  (which is exactly why it is excluded from backup); the export dumps raw tool-call JSON, token counts,
  and model ids — a developer / design-session artifact, not an end-user feature (#18's stated purpose is
  to reach the design session / Claude Code). It sits after the Golden Set · Debug card and REUSES the
  backup share-sheet path (`UIActivityViewController`) verbatim — no second delivery mechanism. The
  release Settings surface is unchanged.
- Tests: `FeedbackExportTests` (filter subsets + the `.all` default, every stamped field survives,
  tool-call count incl. zero + the total, empty result is a valid legible file, the provenance caveat is
  present, date + prompt-version filters, the card stats, and the temp-file write). REGRESSION: the
  `BackupCouplingGuardTests` `AgentTurn`-exclusion tests are UNTOUCHED and still assert the turn log is
  not in the 4.0 payload (this build adds no backup DTO). Screenshot:
  `screenshots/coach-feedback/coach-feedback-01-settings-card-dark.png` (`FeedbackExportScreenshotTests`,
  seeded via `-uitestSeedAgentSpend` so the card's zero-tool-call line is real; the export itself is a
  share sheet, so the captured evidence is the card).
NOT built here: golden-set population (11b), retention pruning, deletion of exported turns.

#### Delete all agent data + retention pruning (#17 / LOCKED #4) — AS BUILT (Phase 5.2 Build 9d)

Two pieces that together stop the turn log being permanent-by-default: the user can WIPE it, and the app
PRUNES what LOCKED #4 says to prune. No schema change (v12); tools, prompt, matcher, loop, and Coach's
conversation surface untouched.

**Delete all agent data (#17's required action).** `Agent/AgentDataEraser.swift` — a Settings "Coach Data"
card with a deliberate-action confirm (the restore pattern) whose copy NAMES what goes, because the user is
about to lose things they may not know exist. Scope, each decided:
- **Erased:** `AgentTurn` rows (the log), the golden-run result files (`Application Support/GoldenRuns/` —
  they hold the user's questions + the model's answers, so an all-except-one-folder wipe would be a
  footnote), and the **L14 conversation cutoff** (conversation-view state that refers to nothing once the
  conversation is gone — reset for a clean slate). It is a CONVERSATION wipe.
- **`AgentMemory` is NOT erased — REVERSED at Build 9d-fix (2026-08-28).** Build 9d erased it too (the
  data-model note said "turns AND memory"); device testing showed that made "clear my chat history" silently
  wipe training preferences. Memory now has a precise per-fact control in Settings, so delete-all leaves it.
  The original reasoning was sound; the memory UI is what changed it. (Memory is also in backups; turns are
  not.)
- **Kept, and why (the device-preference line):** **consent** (a privacy DECISION the user made, not data
  Coach recorded — wiping it would silently re-prompt), the **monthly spend cap** (a budget PREFERENCE), and
  the **debug API key** (an access CREDENTIAL, `#if DEBUG` only — wiping it would just break Coach). These
  are preferences/credentials, not recorded conversation data.
- **SPEND RESETS as a side effect (open decision, 9d-fix).** `AgentSpendMeter.summary()` sums the token
  counts on this-month `AgentTurn` rows (#14, Build A — cost is COMPUTED, never stored), so erasing turns
  makes it sum to $0: device-observed "0 of 5 this month" after a wipe. The cap is untouched; the reset is
  a side effect of computed-spend, and the cap is the only spend guardrail — so an ordinary action resets it
  by accident. Options (accept + note it in the confirm; store a period total separate from per-turn cost,
  which may need a schema field; or something else) are an OPEN design-session decision — see
  `docs/decisions.md` 2026-08-28 (9d-fix). This build changes nothing about spend and adds no spend note.
- **Memory is in backups; turns are not** — so a restore brings memory back and cannot bring turns back.
  The confirm says so; recorded here regardless.
- **A failed wipe is USER DATA.** The SwiftData delete of turns + memory is the user-data operation: if its
  save throws, `CoachDataModel.eraseAll()` logs `[FitLog] ⚠️` + toasts and reports NO success (the
  rating-control discipline). Golden-run and cutoff cleanup are best-effort (logged) — the turns/memory are
  already gone, so a leftover diagnostic file must not report the whole wipe as failed.

**Retention pruning (LOCKED #4) — now BUILT.** `Agent/AgentRetention.swift` (`AgentRetentionPruner`):
- **Rated negative** — kept in FULL, indefinitely (never touched). **Rated positive** — kept as the rating +
  a SHORT TRACE. **Unrated** — deleted at 90 days OR 500, both bounds (delete older than 90 days; then if
  more than 500 unrated remain, delete oldest-first down to 500).
- **The SHORT TRACE, defined concretely (the build's main decision):** a positive keeps everything EXCEPT
  `toolCallsJSON`, which is reset to `"[]"`. The question, the answer, the rating, and the stamps (modelId /
  reasoningEffort / promptVersion / tokens / durationMs / status / createdAt) survive — the Q + A are the
  raw material a future golden-set promotion reads, and the stamps are tiny. `toolCallsJSON` (tool names +
  arguments + truncated results) is the bulk LOCKED #4 drops. Positives are never DELETED by age/count, only
  trimmed; negatives never trimmed.
- **Trigger:** at app launch, at most once per 24h (a `lastAgentPruneAt` timestamp guard — recurring, so a
  timestamp not a done-flag), on the main actor BEFORE any Coach turn, so it can never run mid-turn. NOT
  backgrounded (iOS background execution is unreliable — the rollup design's reasoning). Idempotent; a no-op
  on an empty log.
- **Scrollback is now BOUNDED by retention** — the thread renders from `AgentTurn`, so a pruned unrated turn
  disappears from the user's scrollback. That is the rule working as locked; see `docs/features/coach.md`.
  No new UI tells the user (the wipe is explicit; the age/count prune is silent maintenance, and surfacing
  "N old turns removed" would be noise) — recorded as a deliberate choice.
- **The golden set is safe from pruning:** the bundled set (`golden-set.json`) holds static cases, and golden
  RUN records are separate JSON files — neither references an `AgentTurn` id. Negatives (the diagnostic gold)
  survive indefinitely, so nothing a future promotion needs can be pruned away.
- Tests: `AgentDataEraserTests` (erases turns/memory/golden/cutoff, keeps consent/cap — both directions;
  idempotent; failed-erase toasts + reports no success) and `AgentRetentionTests` (negatives survive any
  age/count; positives trimmed to Q+A+stamps with `toolCallsJSON` dropped; unrated pruned at 90 days and at
  500 independently; idempotent; empty no-op; memory untouched). Screenshot: `screenshots/coach-data/`.

## LOCKED decisions

These seven were locked at the Phase 5 design gate (2026-08-10). No autonomous process may change
them; escalate to the human. Full rationale + rejected alternatives: `docs/decisions.md` 2026-08-10.

1. **Cloud LLM is the PRIMARY provider, behind an `LLMProvider` protocol.** Apple's on-device
   Foundation Models framework was evaluated on-device and REJECTED as primary — it failed on
   numerical reasoning and agreeable-mirroring (details in decisions). **WHY:** the agent vision
   needs multi-step tool calling and correct comparison, which the on-device 3B model does not
   deliver. It may return later as a cheap-task adapter behind the SAME protocol.
2. **Responses STREAM.** **WHY:** a multi-step turn takes 5–10s; without token-by-token output that
   is a dead spinner. Streaming changes the protocol's response type, so it is a protocol-SHAPE
   decision taken before the protocol is written — it cannot be retrofitted without reworking every
   call site.
3. **Analytics metric #5 KEEPS its existing manual note-versus-volume pairing.** Agent analysis is
   added ALONGSIDE it, never replacing it. **WHY:** follows from the offline-first tension — the
   Analytics tab must stay whole with no network; the agent is cloud-only.
4. **Turn-log retention:** rated-NEGATIVE turns kept in full INDEFINITELY; POSITIVES kept as a
   rating plus short trace; UNRATED pruned at 90 days OR 500 turns, whichever comes first. **WHY:**
   negatives are the diagnostic gold and must never age out; unrated turns are bulk with low value
   and need a bounded window so the log does not grow without limit.
5. **Live API calls NEVER run in the gate.** The gate stays free, offline, and deterministic.
   Answer-QUALITY checks are a manual on-demand run (the golden set). Loop, registry, and tool
   correctness are unit-tested against a MOCK provider. **WHY:** live calls cost money, need a key,
   and are nondeterministic — they would make the 374-test gate slow, flaky, and paid.
6. **Fuzzy exercise matching stays in Swift** — string-distance against the catalog, deterministic
   and unit-testable. The model may ask a disambiguating question but NEVER picks the match itself.
   **WHY:** matching is a deterministic, testable operation; a model guess is neither, and a wrong
   silent match writes to the wrong exercise.
7. **The action log is the turn log EXTENDED** with before-and-after summaries on write-tool
   entries — NOT a third model. **WHY:** every agent write already happens inside a turn that
   records the tool calls and arguments; adding a before/after summary to write-tool entries yields
   the audit log with no extra store.

## Edge cases & nuances

- **Degradation (#13):** every no-agent state (offline, API down, rate-limited, cap reached,
  consent withheld) leaves the app fully usable and says plainly why the agent is silent.
- **User-content-as-data (R6):** notes/backup content enter the prompt delimited as data; write
  tools confirm regardless of model output; the never-allowed list is enforced in Swift.
- **Cost cap is advisory client-side (#14):** a local counter cannot be enforced; true enforcement
  is server-side (proxy) at release readiness.
- **Rollup regeneration:** editing an old note must regenerate that month's rollup — store enough to
  detect the edit.
- **Consent + memory:** memory is sent on every request, so it sits behind the consent gate; if
  consent is withheld, no memory is transmitted because no request is made at all. Memory is user
  data → it goes in backups.
- **5.1 build inputs from the Q4 benchmark (fix in the real tool registry #3):** (a) all seven runs
  called `get_noted_sessions` and then pulled EVERY session's detail anyway — harmless at twelve
  sessions, a token bomb at a thousand; either `get_noted_sessions` returns too little to reason from
  or `get_session_detail` reads as cheap, so fix the TOOL DESCRIPTIONS. (b) `get_variation_trend` was
  ignored by six of seven runs, which derived trends by hand from session details — a description
  problem, not a model problem. See decisions 2026-08-15.

## Write-tool safety classification (Phase 5.3, LOCKED)

Resolves **Q6** and fixes the safe/confirmable/blocked split for component #9. Built against the real
write inventory (`WorkoutRepository` methods, the inline view writes for sets/sessions/notes/bodyweight,
`BackupService`, `AgentDataEraser`, `AppLock`, settings). **Rule of symmetry (#6):** the agent gets no
write capability the UI itself does not expose — a conceptual write the UI lacks is out of scope, not a
new agent power.

**Every write CONFIRMS. There is NO safe (no-confirm) class in v1.** The agent always proposes; the user
always confirms before anything persists. "Safe (backup)" from the original #9 sketch is not adopted for v1.

**BLOCKED — the agent NEVER performs these; enforced in Swift (R6), not by prompt instruction** (a
forbidden tool call is detectable, so it is a boundary, not a guardrail):

- **Disable App Lock** (`AppLock.setEnabled(false)`) — a security control; the agent must not be able to
  lower the app's own protection.
- **Restore / replace from backup** (`importBackup` / `importContainer` / `importData` → `restoreReplace`)
  — whole-dataset replace.
- **Erase conversation history** (`AgentDataEraser.eraseAll`).
- **Backup-snapshot internals** (`restoreFromLatestPreRestoreSnapshot`, `pruneOldPreRestoreSnapshots`).
- **Raise the agent spend cap** (`agentMonthlyCapUSD`) — conflict of interest (the agent must not raise its
  own budget).

**BLOCKED-REDIRECT RULE:** when refusing a blocked write, the agent MUST tell the user how to do it
themselves in the UI — naming the destination GENERALLY (e.g. "Settings → App Lock"), never a pixel-exact
path (a general destination survives UI changes; a pixel path rots). Each blocked write carries a one-line
UI-redirect string used in the refusal.

**CONFIRMABLE — agent proposes → user confirms → agent acts:**

- **All set / session / note / bodyweight writes** (log/edit/delete a set, session notes, weigh-ins).
- **All routine writes** — create / rename / reorder / delete / add-entry / remove-entry / reorder-entries.
- **All custom-exercise writes** — create / rename / dimensions / load-kind / defaults / archive / delete.
- **Session and variation deletes** (`deleteSession`, `deleteVariation`).
- **Finish and discard session** — discard is destructive, so its confirmation must say so clearly.
- **Memory add / update / delete** — the confirmation MUST show the VERBATIM text to be saved. Agent-written
  memory is invisible later (it silently shapes every future prompt), so the user sees exactly what will
  persist before it does.
- **Enable App Lock** (`AppLock.setEnabled(true)`) — **direction split:** enabling (MORE security) is
  confirmable; disabling is BLOCKED above.
- **Settings:** `displayUnit`, `appearance`, `backupIncludeAudio`, `barWeightKg`.

**CONCEPTUAL WRITES (UI-not-exposed) are OUT OF SCOPE and effectively blocked** — the agent gets no write
the UI itself does not expose. Do NOT implement: edit a set's exercise/variation, backdate/edit a
bodyweight entry, un-finish a session, edit a finished-session timestamp, set a PR/e1RM directly (they are
derived, never stored), edit a built-in catalog exercise, bulk/range delete. If the UI adds one of these
later, classify it then — not pre-emptively.

See `docs/decisions.md` 2026-08-31 (Q6 RESOLVED + Job 3 write classification LOCKED).

### Confirmation UX (LOCKED)

Confirmable writes are confirmed via **TAP BUTTONS shown in the Coach chat** (`[Confirm]` / `[Cancel]`) —
NOT a typed yes/no. The user taps; Coach then calls the command executor with the confirmed command.

**The architecture is unchanged by this: each caller owns its own confirm UX.** The UI shows a dialog; Coach
shows in-chat buttons. The `WriteCommandExecutor` does NOT render confirmation — it only ENFORCES that a
confirmable command was confirmed before writing, and refuses blocked commands outright. Buttons are how
Coach *asks*; the executor is the enforcement chokepoint (R6). So a confirmation surface is a caller concern,
never a command-layer one.

**Blocked-write REDIRECTS stay PLAIN TEXT** — Coach explaining the UI steps is not an action, so it gets no
buttons. Only confirmable writes get the `[Confirm]`/`[Cancel]` pair.

**Build timing:** the in-chat confirm buttons are built WITH the write tools (Job 3 step 3), NOT during
command-layer extraction. The executor enforces "must be confirmed" from the start; the button surface lands
when the first real write exists to confirm.

### Command-layer API shape (Phase 5.3, LOCKED)

The command layer is the **single shared implementation** both the SwiftUI views and the agent call
(component #6, locked: the two clients cannot diverge). Shape:

- **`WriteCommand`** — each write is a command value carrying its **confirm-class** (`confirmable` |
  `blocked` — no `safe`/no-confirm class in v1). A `blocked` command also carries a plain-text **`uiRedirect`**
  string (the "how to do it in the UI" line — a general destination, per the blocked-redirect rule).
- **`WriteCommandExecutor`** — the **single enforcement chokepoint (R6)**. `blocked` → never touches data,
  returns a refusal + its `uiRedirect`. `confirmable` → writes ONLY if confirmation was already given (the
  executor ENFORCES that confirmation happened; it does NOT render it — see Confirmation UX). It delegates
  the actual write to `WorkoutRepository`.
- **The command layer WRAPS `WorkoutRepository`; it does not replace it.** `WorkoutRepository` stays the
  SwiftData boundary (a `struct` wrapping `ModelContext`). The command layer sits just above it, adding
  class + confirm-enforcement + redirect. Views and agent BOTH call the command layer.
- **Single-sourced command list** — ONE place lists every write command and its class; no parallel
  name/schema arrays. The agent's tool schema **DERIVES** from the command list, so dispatch and schema
  cannot drift. (This also fixes the current read-side shape — a hand-kept `execute` switch plus a separate
  `schemas` array that must be manually kept in sync.)

**Extraction reality (from the write inventory):** repository-backed writes (routines, custom exercises,
memory, session/variation deletes) already have the seam — the agent could call them today. Inline
view-writes (set / session / note / bodyweight) are entangled in the views (`modelContext.insert`/`save`
mixed with rest timers, notifications, and the error toast); extracting them moves the DATA-write into the
repository/command layer while the view keeps its own concerns — this is the "changes working UI code" part
of #6.

## Open items

Deferred questions, each tagged with the sub-phase that will answer it (none is lost). Nine earlier
open questions are now RESOLVED — five by the LOCKED decisions: Q5→#6 (fuzzy matching in Swift),
Q8→#4 (retention window), Q12→#3 (keep metric #5), Q13→#2 (stream), Q14→#5 (no live calls in gate);
**Q4 (model choice) by the 2026-08-15 model-choice benchmark — gpt-5.6-terra at reasoning effort
`low`** (both in configuration, both stamped per turn; Luna xhigh is the documented cost fallback);
and **Q1, Q2, and Q9 by the 2026-08-19 agent-first shell DESIGN GATE** — **Q1 (agent surface)**:
ONE dedicated full-screen surface, **Coach**, presented as a full-screen COVER from a fifth tab slot
(not a tab switch, no persistent agent bar; the app stays tabbed); **Q2 (conversation persistence)**:
the conversation PERSISTS across app restart with **NO schema change** — one permanent thread means
the thread IS every `AgentTurn` in order, so no conversation id, no field-add, no fixture, no
migration; **Q9 (does the agent propose memories?)**: YES — the agent MAY PROPOSE a memory and the
USER CONFIRMS it (an inline "Remember this?" card with Remember / No thanks); it is never written
silently, and an explicit user statement still writes directly. See `docs/decisions.md` 2026-08-15
"Q4 RESOLVED" (+ evidence in `tools/agent-benchmark/results/`) and `docs/decisions.md` 2026-08-19
(shell gate, L1–L20).

- **Q3 — Voice input** (→ **deferred, not scheduled**): natural-language logging by voice pairs with
  the existing speech infra, but depends on the carried transcription-streaming bug
  (`SFSpeechAudioBufferRecognitionRequest` during recording). **No longer a 5.2 item:** the
  2026-08-19 shell gate (L18) removed the microphone from Coach — the system keyboard's dictation
  key already covers dictated input — so 5.2 needs no live transcription. If voice ever comes back
  into scope, that bug is fixed first.
- **Q6 — Never-allowed write list** — **RESOLVED 2026-08-31.** The BLOCKED list (disable App Lock,
  restore/replace backup, erase conversation history, backup-snapshot internals, raise the spend cap),
  the blocked-redirect rule, and the full confirmable set are LOCKED in "Write-tool safety classification
  (Phase 5.3, LOCKED)" above. See also `docs/decisions.md` 2026-08-31.
- **Q10 — Golden-set comparison** (→ **5.2**): manual side-by-side reading vs. an automated
  model-judged score. Default: manual first (≈20 questions is readable in a sitting).
- **Q7 — iOS deployment floor** (→ **pre-release, independent of the agent**): the project targets
  iOS 26.4 while docs say iOS 18+. A cloud-only provider needs no iOS 26 API, so this does not block
  5.1, but it needs its own investigation prompt before release (what breaks at iOS 18?). See
  decisions 2026-08-10 (recorded discrepancy).
- **Q11 — Quota identity** (→ **pre-release**): no user accounts → quota is per-device and resets on
  reinstall. Accept it for launch; adopt DeviceCheck (reinstall-resistant bits) or Sign in with
  Apple only if abuse appears. Release-readiness decision, not a Phase 5 one.

## Session context (#11) — AS BUILT (Phase 5.3 Slice 3a)

The agent turn carries **ambient active-session context**, so a write can target the in-progress workout
with NO round-trip and NO new read tool. It is built fresh EVERY turn from `ModelContext` and is **never
persisted**.

- **What it is.** `ActiveSessionContext` (`Agent/ActiveSessionContext.swift`) — a pure value type: the
  active session's `id` + `startedAt` + `entries`. **Each entry carries the catalog NAME, the canonical
  `variationKey`, and that variation's SETS IN orderIndex ORDER — each set as a `SetRef {id, label}`**
  (`WorkoutSet.id` + a display-unit load×reps hint); the set count is derived from the list. A pure
  formatter `ActiveSessionContext.block(for:)` renders the block string. **Content (set-id fix, 2026-09-13):**
  ```
  ACTIVE WORKOUT SESSION
  Session id: <uuid>
  Started: <ISO 8601>
  Logged so far:
    <Variation> [<variationKey>]: <n> sets
      1) <load × reps>  id: <uuid>
      2) <load × reps>  id: <uuid>
  ```
  When nothing is logged yet the tail is `nothing logged yet`; when no session is active the block is
  exactly `No active workout session.`
- **Why per-set ids.** On-device the id-only set tools (change_set_rir/edit_set/delete_set) no-opped on a
  LIVE session because the block carried only COUNTS and no read tool surfaces active-session set ids. The
  ordered ids (with a load×reps hint) let the model resolve "last"/"2nd"/"my 100 kg set" to a REAL id and
  pass it to the UNCHANGED id-only tools. See `docs/decisions.md` 2026-09-13 (set-id blocker fixed).
- **Variation label + order.** Grouped by the canonical `variationKey`; each entry is labelled with the
  catalog exercise NAME (fallback: the raw exercise id), matching how `get_session_detail` labels a
  finished session's variations. Entries are in **first-appearance order** (ascending `orderIndex` of each
  variation's earliest set) — the same ordering `get_session_detail` uses; the per-variation set list is in
  ascending `orderIndex` (so the LAST `SetRef` is the last logged set). Set count is every set of that
  variation this session (warm-up + working). The load×reps hint is rendered in the user's display unit via
  `SetFormatting.notationWithUnit` (the injectable `DisplayUnitProviding` seam).
- **Where it goes.** A **separate system message at INDEX 1** — after the static system prompt (index 0),
  before history. Assembled by the pure `AgentLoop.assembleInitialMessages(systemContent:activeSessionBlock:
  history:userText:)`. **Index 0 stays byte-identical, so the provider prefix cache is unaffected.** The
  block enters only the LOCAL per-turn `messages` array; it is never written to the `AgentTurn` log, so the
  next turn's conversation window never re-reads a stale block.
- **Where it comes from.** `ActiveSessionContextProviding` (injected, mirroring the history/memory seams).
  `AgentLoop.live` wires `StoreActiveSessionContext` (one active-session fetch + its sets, grouped/counted),
  so the production/Coach path carries the block every turn. The base `init` default is `nil` = NOT WIRED =
  no block, so every existing non-live call site (and every test that builds the loop directly) keeps its
  exact message array.
- **Per-turn DATE ANCHOR (Item 2, 2026-09-24) — a THIRD system message at INDEX 2.** The model had NO
  today-anchor anywhere (no system-prompt date, no ambient date, no date-accepting tool), so it guessed which
  past session was "yesterday" and copied the WRONG day on device. `AgentLoop.assembleInitialMessages` now
  appends a `dateAnchor` system message AFTER the ambient block (index 2 when the block is present), BEFORE
  the `.user`/`.continuation` switch — so it rides EVERY turn kind: user, continuation, and NO-active-session
  turns (where the block is the bare "No active workout session." line — the exact case "copy yesterday"
  hits, since no session is active yet). Content (self-contained: the date AND the rule in one message):
  `"Today is <yyyy-MM-dd> (<Weekday>). Resolve any relative day the user names … from THIS date. Do not guess
  the current date. Session dates in tool results use the same yyyy-MM-dd format …"`. **Format matches the
  model-facing session list** (`AgentLoop.dateAnchorMessage` uses `DateFormatter.localDayKey`, the same
  "yyyy-MM-dd" `get_training_summary`'s `Self.day` emits) so the model resolves the day then string-matches it
  against tool results. Weekday via the companion `DateFormatter.localWeekday` ("EEEE", POSIX). Computed from
  the INJECTABLE `now` clock (not `Date()`), so tests pin the date. **No base-prompt change, no version bump**
  — the rule lives in the injected message (the 5.3c task-scoped-guidance lesson). Index 0 (system prompt)
  and index 1 (ambient block) are untouched, so the prefix cache and every index-1 assertion still hold; the
  date changes once per day, so it adds negligible churn. Whether the model then resolves relative days
  correctly is MODEL behavior — its proof is the Tier-2 device run, not a unit test.
- **Copy status note — a system message AFTER the user's message (Slice 3, 2026-10-04).** While a copy is active,
  `CoachModel.copyStatusNote()` rides a TYPED message through the turn input (`AgentTurnInput.user(text, statusNote:)`,
  `perform(userText:statusNote:)`) and is appended directly AFTER the user's message — the END of the input, where a
  continuation's signal sits. TASK-SPECIFIC (copy progress + the exact next set / un-copyable set / finish step, and
  the rules for that message); never persisted (`persistedUserText` is the text alone), so it never enters history.
  nil when no copy is active, so every other caller's array is unchanged. Index 0 and the tool schemas — the cached
  prefix — are untouched (session state at index 0 was rejected for exactly that reason).
- **The provider emits it.** `OpenAIResponsesProvider.requestBody` maps every message 1:1, so two leading
  system messages both reach the request body (proven by test; nothing dedups or drops the second).
- **Wired (Slice 3b + the 2026-09-13 set-id fix).** The confirmable write tools target the active session by
  its block `id`, and set writes target a block SetRef `id`. The block is the sole in-turn source of those ids
  (no read tool surfaces active-session set ids).
- **Told to the model (Bug C fix, 2026-09-15).** Surfacing the ids was not enough — the model would not USE
  them. On-device it never called a set tool ("can't retrieve the set") because the set tools never named the
  block as the id source (change_set_rir even mis-pointed to "a set the tools already showed you" — a read
  tool, none of which serves active-set ids), and the system prompt said "every figure comes from a tool
  result, not memory" (the block is a system message). Three coordinated TEXT edits (no value/render change):
  (1) `change_set_rir`/`edit_set`/`delete_set` descriptions + `setId` params now name the ACTIVE WORKOUT
  SESSION context as the id source — mirroring `write_exercise_note`/`finish_session`, which already do and
  work — and the misleading "tools already showed you" is removed; (2) the block header carries one
  self-describing line naming `change_set_rir / edit_set / delete_set` as the id consumer; (3) a narrow system
  prompt clause admits the active-session block as a valid source for THIS workout's ids/state (NOT a blanket
  "trust memory"), `promptVersion` `coach-scope-8` → `coach-scope-9`. Efficacy is model behavior, verified
  ON-DEVICE (a PROBE-C TOOL-ENTRY + RESOLVE line), not by a unit test. See `docs/decisions.md` 2026-09-15.
- **`write_exercise_note` variationKey now sourced from the block (Bug D fix, 2026-09-15).** Same shape as Bug C
  for notes: the note WAS persisted (only "Saved" on success) but under a WRONG `variationKey`, so the logger —
  which shows only the note whose vk equals `VariationKeyGenerator.key(...)` for the on-screen variation — never
  displayed it. `write_exercise_note`'s description + `variationKey` param pointed the model at `get_session_detail`
  for the canonical key, but that read is FINISHED-only (empty for the in-progress session), so the model supplied a
  mismatched key. Fix (text-only, no value/render change): (1) the `variationKey` param now names the ACTIVE
  WORKOUT SESSION block's bracketed `[variationKey]` as the source — "pass it EXACTLY as shown" — and drops the
  `get_session_detail` pointer; (2) the block header carries a second self-describing line naming
  `write_exercise_note` as the `[variationKey]` consumer (alongside Bug C's set-tool line). Verified ON-DEVICE
  (PROBE-C NOTE-WRITE vk == NOTE-READ currentVk), not by a unit test. See `docs/decisions.md` 2026-09-15.
- **Server-side variationKey resolve-and-snap (root-class fix, 2026-09-16).** The Bug-D prompt fix made the model
  usually copy the key right, but `write_exercise_note` still stored the model's `variationKey` VERBATIM — a
  near-miss would still insert an invisible note. `write_exercise_note` now CANONICALIZES the supplied key
  server-side (in the propose path AND `confirmWriteExerciseNote`, re-checked at confirm) against the session's
  DISTINCT logged variations for `(sessionID, exerciseID)` (`ConfirmedAgentWrite.canonicalNoteVariationKey` over
  `loggedVariationKeys`, i.e. `WorkoutSet` ground truth): an EXACT match writes as-is (no regression, even among
  many variations); a near-miss with EXACTLY ONE logged variation SNAPS to that canonical key — and the snapped
  key threads into the resolveNote LOOKUP, the ExerciseNote INSERT, and the confirm-card summary (widening only
  the lookup would still insert under the raw key — the half-fix trap); a near-miss with ≥2 logged variations
  `.rejected`s naming them ("which one?"), never guessing; ZERO logged sets for the exercise `.rejected`s ("log a
  set first") — so a note now requires a logged set for that exercise (deliberate). Fully UNIT-TESTABLE (the snap
  is code; +6 `AgentWriteExerciseNoteTests` with a live plant-and-catch). SET writes are UNCHANGED — a set id has
  nothing to snap to and the set card already shows the resolved-by-id set (verify already satisfied). See
  `docs/decisions.md` 2026-09-16.

## Multi-step continuation — AS BUILT (Phase 5.3c, Issue A)

The write tools proposed one step and then the loop STOPPED, waiting for a confirm tap; `confirmWrite`
executed that step DIRECTLY (bail-and-restart — no LLM round) and returned. So a multi-step request
("copy my Friday workout": start → log the sets → finish) stalled after every confirmation — only a new
USER message re-invoked the model, so nothing proposed the next step. 5.3c closes that gap.

- **Trigger — the confirm handler, success only (D1/D6).** `CoachModel.maybeStartContinuation` runs from
  `confirmWrite`'s success tail, and ONLY when the confirm left NO proposal `.pending` anywhere in the
  thread. Card-count-agnostic (five cards or one). A reject, a resolved-no-write (`.gone`/`.rejected`),
  and a Cancel never reach it — they return before the success tail or don't call it — because a
  non-write means the user is steering.
- **Routed through the loop (D2).** `AgentLoop.performContinuation(signal:)` shares `perform`'s pre-flight
  via a common `run(input:)`: consent gate first, spend cap second, then exactly one `AgentTurn`. A
  continuation is therefore a normal turn for consent, cost, accounting, degradation, and cancellation —
  no separate accounting path. `perform(userText:)` keeps its signature; both entries funnel into
  `executeTurn(input: AgentTurnInput)`.
- **The outcome signal, and the no-user-message crux (D3).** A continuation carries no user message. The
  loop assembles `[system prompt, ambient active-session block, …history, SYSTEM signal]` — the signal
  occupies the position the user message would, but as a `.system` item, so nothing fabricated is a user
  turn (D3d). This is drivable because `OpenAIResponsesProvider` maps every message straight into the
  Responses-API `input` array in order and hoists NONE into an `instructions` field, so an input list
  that ends in a system item is valid and generates the next assistant turn (no `previous_response_id`;
  the loop is stateless). The signal (`CoachModel.continuationSignal`) NAMES the just-applied action (the
  Swift verb + card summary — D3b) and instructs propose-next-or-stop (D3c). The current workout STATE the
  model reasons over is the ambient block (#11), which the loop rebuilds from the store each turn and so
  already reflects the just-confirmed write — the signal does not restate it.
- **History without a fabricated user turn (D3d).** A continuation `AgentTurn` persists an EMPTY
  `userText`; `StoreConversationHistory` re-sends an empty-`userText` turn ASSISTANT-ONLY (one message,
  not a user/assistant pair), so the model keeps continuity of what it did with no invented user message.
  `ConversationWindow.exchangePairs` groups the backstop by user-message boundary (a lone assistant
  attaches to its neighbours), so the drop-oldest bound stays correct with assistant-only turns present;
  strictly alternating history is grouped into the same pairs as before.
- **Cap (D5, defense-in-depth).** `CoachModel.continuationDepth` counts continuations since the last human
  action; a user message (`startTurn`) and a confirm both reset it to 0, firing increments it, and
  `maybeStartContinuation` refuses at `maxConsecutiveContinuations` (2). Because the triggering confirm
  just reset it, the counter is 0 at every legitimate fire and never climbs past 1 — a continuation NEVER
  fires another continuation (only a confirm does), so continuations cannot chain. The cap exists solely
  to bound a hypothetical continuation-fires-continuation regression; the human tap and the spend cap are
  the real bounds.
- **Still safe by construction.** A continuation only PROPOSES: any write it decides on still goes through
  the write tool's bail-and-restart onto a confirm card and is not applied until the user taps Confirm.
  The worst case of a misjudged continuation is one spurious card the user ignores.
- **Prompt (`coach-scope-11`).** One paragraph: work through a multi-step request one step at a time; on a
  CONTINUATION note propose only the immediate next step; never repeat an applied step; never start a
  second workout while one is active; when done, say so and stop. For a normal continuation the "next step"
  is derived from the ambient ACTIVE WORKOUT SESSION context. **`-10`→`-11` (2026-09-23)** adds one exception:
  if the continuation note itself names the exact next values, use those verbatim and do NOT re-derive from
  the session view or ask the user — this stops the base prompt from competing with a copy's exact-target
  signal (Mode-2 boundary fix). The non-copy default is unchanged; lines that make ambient a valid state
  source and tell the model to ask when ambiguous are untouched (the copy signal asserts authority over those
  for copy turns).

See `docs/features/coach.md` (Multi-step continuation) for the surface-side behavior.

## Faithful copy — code-built ledger + read-parity (Phase 5.3c fidelity)

The 5.3c continuation still let the MODEL compose the copy plan, and on device it re-derived each next set
from ambient state biased toward the last-logged grip — collapsing a 13-set, 3-grip source to one grip and
dropping warmup/RIR. The loss had two roots: a continuation-context gap (no stored plan) and a read/write
asymmetry (per-set setKind + rir were writable but not readable). Both are closed here.

- **`start_session` source-id plumbing.** `start_session` gains an OPTIONAL `sourceSessionId`
  (`WriteToolExecutor` schema + parse), carried on `WriteProposal.Payload.startSession(StartSessionArgs)` from
  propose to confirm. A start with no source is unchanged (proven by test); `confirmStartSession` is
  untouched — the source id is read only in `CoachModel.confirmWrite`'s `.started` branch.
- **Named whole-session fetch.** `WorkoutRepository.orderedSets(forSessionID:)` replaces the inline
  `sessionID == id`-sorted-`orderIndex` fetch that was duplicated in `get_session_detail`, the ambient block,
  and `exerciseNames`; the ledger reads the source through it. `WorkoutSet` is ground truth, so the ledger gets
  variationKey / setKind / rir / load / reps at full fidelity.
- **The ledger (`CoachModel`).** `CopyTarget` (per-set) + `copyLedger` + `copyPointer`, in-memory and
  task-scoped (never persisted). Built once on the start-with-source confirm (D7); the pointer advances by one
  per confirmed `log_set` while a copy is active (D3) — **current rule (Slice 2, 2026-10-04, coach.md LOCKED
  #13): only when that set MATCHES the current target** (`CoachModel.confirmedSetFulfils` — the copy-target
  validation comparison, plus a resolvable target); any other confirmed set is saved and the pointer stays, so
  the next continuation re-proposes the same target. Cleared on a confirmed finish/discard (D5) or a user
  cancel (D10). `isCopyActive == !copyLedger.isEmpty`.
- **Resuming a paused copy (Slice 2).** A copy continuation that produced nothing (or failed) shows "Copy
  paused." with a **Continue copy** button in Coach. The tap starts a real continuation through the same loop
  entry (`performContinuation`) — a human action, so it resets the D5 continuation depth — with
  `CoachModel.copyResumeSignal`: a resume opening plus the same copy block (`copySignalBody`) the confirm-driven
  signal carries. The confirm-driven `continuationSignal` text is unchanged except the D9 branch. No model-facing
  text tells the user to type "continue".
- **Current rules (Slice 3):** the copy block's guard and the `start_session` description forbid only CHANGING a
  source set as it is copied; an extra set the user asks for is logged as an extra outside the copy; skipping only via
  the Skip button. "Copy paused." and both buttons are derived from state in `CoachModel` (`isCopyPausedState`), so
  they survive typed messages; only Skip shows at an un-copyable set. The auto-continuation and the buttons share one
  pending-card rule: a card pending in the LATEST exchange blocks; older stale cards don't.
- **Skipping an un-copyable set (Slice 2, D9 skip).** At an unresolvable target Coach shows **Skip this set**; the
  tap advances the pointer by exactly one (not logged) and starts a continuation with `copySkipSignal` (names the
  skip + the shared copy block). It is the ONLY non-matching pointer move. The D9 copy-block instruction now tells
  the model to point to that button, or to stop by finishing (`finish_session`, only if the user asks).
- **Next-target signal.** `CoachModel.continuationSignal` is now an instance method: while a copy is active it
  reads the ledger and states the EXACT next `log_set` target (`exerciseId`, `variationKey`, `setKind`,
  `reps`, `loadKg`, `rir`) so the model renders it rather than re-deriving; past the last target it instructs
  FINISH (D5); an unresolvable target (stack/band load or unknown exercise — `log_set` can't express it) halts
  and surfaces to the user, never silently skipped (D9). The continuation is still a model turn through
  `perform` (consent + spend cap + one-`AgentTurn` accounting), so it never auto-executes — its `log_set`
  bails to a confirm card like any write.
- **Signal owns copy-turn behavior (boundary-drive fix, 2026-09-23).** The signal alone was not enough: the
  base prompt still told every continuation to derive the next step from ambient, so at a boundary (different
  exercise, or two sets sharing reps) the model consulted the session view and asked the user. All three copy
  branches now carry a `noAmbient` override — "do NOT consult the ACTIVE WORKOUT SESSION context to decide the
  next copy step; this note is the single source of truth" — and the next-set branch also says the values ARE
  the next set and "do NOT ask the user what the next set is." The D9 (unresolvable) branch keeps its own
  legitimate skip-or-stop question but still forbids ambient re-derivation. Paired with the `coach-scope-11`
  base-prompt deferral, nothing competes with the ledger note on a copy turn.
- **Faithful-only — no per-set overrides (trust guard, Fix 1, 2026-09-24).** A copy is a pure reproduction of
  the source: `buildCopyLedger` and `StartSessionArgs` carry NO override input, so a "copy but with a change"
  (RIR/load/reps/set-type/variation, skip a set, add a set) cannot be honoured — a compliant model logs the
  source values verbatim. On device the model AGREED to such a change, dropped it, and CLAIMED success (twice).
  Instruction-only fix, no behaviour change: all three copy branches now also carry an `overrideGuard` — a copy
  reproduces the source set-for-set, per-set changes are NOT applied, do NOT alter the values / claim a change /
  offer a post-finish edit; say plainly the copy is exact. **The same rule is added to the `start_session` tool
  description**, because the false promise is made on the FIRST copy turn — before `isCopyActive`/any continuation
  exists (the ledger is built only on the start-with-source confirm, `CoachModel.confirmWrite`), so a copy-block-only
  guard arrives too late; the tool description is present from turn 1. NO base-prompt change / version bump.
  Override support is a separate future build.
- **Narrowed pending check (stall fix).** `maybeStartContinuation` now scopes the pending-card check to the
  exchange the just-confirmed proposal belongs to, not the whole thread — so a stale un-actioned card on an
  earlier exchange no longer blocks the current task's continuation (the device stall).
- **`settle()` renders a proposal-bearing continuation (silent-stall fix, 2026-09-23).** `settle()` previously
  appended a turn's exchange + card only inside `if !turn.responseText.isEmpty`, so a continuation that emitted
  a `log_set` card but no prose was dropped — and the resume line was suppressed because it only fired when
  proposals were empty. Now a settled turn joins the thread when it produced TEXT **or** a card (a single
  `settledProposals` computed once, appended exactly once — no double-render for the text+card case, no change
  for text-only or user turns); the resume line covers only the produced-nothing copy case. This half is pure
  code and unit-provable.
- **Read-parity.** `SetFormatting.agentSetLine(for:displayUnit:)` composes `notationWithUnit` + a `· warmup`
  marker (working carries none) + `· RIR n` when recorded; `get_session_detail`'s per-set `sets` and the
  ambient active-session block both use it. `notationWithUnit` (set-naming for confirm cards) is untouched.
- **Copy-target validation — the ledger corrects the model's args (2026-09-26).** The ledger is ground truth but
  the model still emits its own `log_set` args each continuation and can diverge (device: `rir: 0` where the source
  had none). `CoachModel.validatedCopyProposals` runs at settle — where the turn's proposals and the ledger both
  live on `CoachModel` (the `WriteToolExecutor` cannot see the ledger) — BEFORE the proposals are attached, so the
  user only sees the corrected card. Gated to `isCopyActive && turn.userText.isEmpty` (a continuation, not a normal
  or user-driven log). The pure compare `CoachModel.correctedCopyArgs(emitted:against:)`
  overwrites each diverging field with the ledger's — exerciseID/variationKey/setKind/reps/rir EXACT (rir nil-vs-0 is
  the point; variationKey is canonical on BOTH sides — since 2026-09-30 the ledger and log_set run the same
  `VariationKeyValidator` — so exact is right), loadKg via the trimmed-kg string with `nil == 0`
  (both bodyweight), never a raw `Double ==`. On divergence the proposal is rebuilt with the ledger values + summary
  and a `WriteProposal.correctionNote: String?` ("RIR corrected to none (source had no RIR)"). Part 2 (signal
  wording): the nil-RIR branch originally told the model to OMIT the rir argument in words — but that per-turn
  reminder was REMOVED 2026-09-29 once the log_set rir schema fix (8576f5b) was device-proven; expressing "no RIR" is
  a tool-level property that belongs in the schema, not a task-scoped signal (the signal still states the target's
  `rir=none` value, just not how to express it). The validation layer remains the guarantee.
  `AgentCopyValidationTests` (pure compare + the settle gate). No schema change (v12). See `docs/features/coach.md`.
- **One-proposal-per-copy-turn CAP + silent correction (2026-09-27).** The turn loop runs up to `maxIterations`
  rounds and the per-turn `WriteProposalSink` accumulates a proposal per executed `log_set`; on device a copy
  continuation re-proposed the same target across SIX rounds (the pointer only advances on CONFIRM, so every round
  read the same ledger target), and six confirms advanced the pointer past the later targets — silent wrong exercise.
  The "propose ONLY this one set" contract was instruction-only; it is now enforced in CODE: `CoachModel.cappedCopyProposals`
  keeps the FIRST write of a copy continuation, drops the rest, records `copyDroppedLastTurn`, and runs BEFORE
  `validatedCopyProposals` (whose old `proposals.count == 1` exclusion — the very thing that routed the batch around
  validation — is REMOVED, so the single survivor is always validated). The next continuation signal's drop-and-tell
  notice tells the model it over-proposed and to call `log_set` exactly once per turn. **Settle-side, not loop-side:**
  `AgentLoop` is surface-agnostic and stores neither the ledger (CoachModel-only) nor the sink (used only to build the
  executor), so a loop stop would need new coupling — and one iteration can still emit several calls at once, so a
  settle filter is required regardless; the cost is that a copy step can still burn iterations and end `.degraded`, but
  the DATA is correct (one validated card, one pointer advance per confirm). The `correctionNote` is no longer rendered
  on the card (a faithful copy shows silently); the field is kept as a diagnostic/test surface. Non-copy multi-card
  carry is untouched (`AgentMultiCardCarryTests`). See `docs/features/coach.md`.
- **log_set rir is nullable with omit-guidance (2026-09-27).** On device the model sent `rir: 0` for a source set
  with NO RIR recorded (then wrote stale "don't confirm" prose), ONLY on nil-RIR sets — it knew the value yet filled
  a conventional 0. Root cause was the SCHEMA, not adherence: log_set's rir was a BARE non-nullable `{"type":"integer"}`
  whose description ("Optional reps-in-reserve.") gave no omit-guidance, so the only schema-valid way to say "no RIR"
  was to omit the key, and nothing told the model that. The tell was WITHIN the same tool: its sibling
  `loadKg` says "Omit or 0 for bodyweight" and the model omits it correctly; and the sibling tool `change_set_rir`
  declares rir `["integer","null"]` ("null clears it") and the model clears RIR reliably through it. Fixed by giving
  log_set's rir the same affordances: `"rir":{"type":["integer","null"],"description":"Reps in reserve. Omit or send
  null when no RIR was recorded; 0 is NOT the same as none — 0 means the set was taken to failure, so do NOT send 0
  for a set with no RIR."}`. rir stays OUT of `required` (nullable ≠ required). **Applies to EVERY log_set call, not
  just copies** — a plain "log a warmup" would have hit the same defect. The parse is unchanged (`args["rir"] as? Int`:
  absent → nil, JSON null → nil, 0 → 0; a nullable type needs no parse change). The copy signal's forceful omit
  instruction (CoachModel.swift) is KEPT belt-and-braces while unproven on device. `AgentLogSetRIRSchemaTests`. No
  schema-version change (v12; this is a TOOL schema, not the store schema).

## log_set variationKey validation — AS BUILT (Issue 1 step 1, 2026-09-30)

`log_set` stored the model's `variationKey` VERBATIM — the handler checked only non-empty, `resolve()` only
session + exercise, `confirmLogSet` wrote `args.variationKey` as-is. History, progress, PRs and "last time" all
match on the EXACT key, so a wrongly-formatted or invalid key silently split an exercise's history into phantom
buckets; and because the card label comes from the LENIENT `VariationFormatting.attributes` parse (an unknown value
→ the dimension's default), an invalid value could make the card show one grip while a different key was stored.
The notes path had closed this root class on 2026-09-16 (resolve-and-snap) and `add_entry` never had it (the model
passes option VALUES, Swift builds the key); set logging was the one write path still storing a model-authored key.

- **`Agent/VariationKeyValidator.swift` (pure).** Validates a key against the exercise's ACTUAL dimensions —
  `ExerciseCatalog.exercise(id:)`, bundled OR custom (incl. archived), the same source `RoutineEntryKeyBuilder` uses.
  **REFUSE on MEANING:** a dimension the exercise lacks, a value not among that dimension's options, a MISSING
  dimension, a dimension given twice, a malformed segment, or a key naming a different exercise; a zero-dimension
  exercise (dip) accepts ONLY its bare id (stray attributes REFUSED, not ignored). **TIDY on FORMATTING:** dimension
  order and letter case (plus the generator's own spaces↔underscore value form — "Low bar" and "low_bar" are the same
  option), normalized through `VariationKeyGenerator.normalizeValue` (made internal for this; the key shape is
  unchanged) and rebuilt with `VariationKeyGenerator.key`, so the output is byte-identical to the logger's key.
- **NO DEFAULT-FILLING — the one deliberate break from `RoutineEntryKeyBuilder`.** A missing dimension is refused,
  never filled: a pull-up's default "Standard · Neutral" is not what most people mean by "a pull-up", and silent
  filling is exactly the silent-wrong-variation this closes. It is a SEPARATE validator (not a mode flag on the
  builder) because the builder's default-fill and dip-ignore-strays are steps of its one loop — a shared flag would
  be one wrong argument from re-enabling silent filling for set logging. Shared: the generator + its normalization.
  **[Superseded later 2026-09-30 — "Validator consistency" below: the builder now DELEGATES to this validator, so
  `add_entry` refuses too; there is one rule set, no mode flag.]**
- **Where it runs — propose time, in the `log_set` handler, BEFORE `sink.record`** (add_entry's timing). A refused
  key returns to the MODEL as `{"status":"rejected","message":…,"exerciseId":…,"dimensions":[{key,label,options}]}`
  and records NO card — unlike add_entry, which records a `.rejected` card: a malformed key is the model's to fix, so
  the user never sees a card for it, and the model can correct and retry in the same turn. A tidied key is what the
  proposal records, what the card summary names, and what is stored.
- **Re-checked on confirm (add_entry / note-snap pattern).** `confirmLogSet` runs the validator again: idempotent on
  a canonical key; a key that reached confirm without passing the handler (the copy path rebuilds args from the
  ledger at settle) is canonicalized or refused — `WriteResolveError.invalidVariation(message)`, which
  `CoachModel.confirmWrite` resolves to a `.rejected` card (no write, no generic "Couldn't save" toast whose retry
  could never succeed). So log_set can never STORE a non-canonical or invalid key, whatever path the args took.
- **Refusal wording is DISPLAYED copy.** The `message` travels in a tool RESULT the model may relay verbatim (LOCKED:
  results are displayed copy), and — only via the confirm-time re-check — it can also render on a `.rejected` card.
  So it uses display labels and option names, the word "exercise", and no internal keys: e.g. "No Grip Direction was
  chosen. Pull-up needs one choice for each of its variations: Grip Width (Wide, Standard, or Narrow) and Grip
  Direction (Overhand, Neutral, or Underhand)." The machine-readable `dimensions` field carries the keys for the retry.
- **The COPY PATH — the two checks agree.** The copy ledger reads source keys from the store verbatim, and older
  sessions may hold keys written before this validation. Without a fix the two checks would conflict: the handler
  tidies the model's echo of an old catalog-order key, then copy-target validation (exact compare) "corrects" it BACK
  to the raw ledger key (a false `correctionNote`), and a meaning-invalid source key would be refused by the handler
  every turn (the copy could never pass that set) while any model workaround got "corrected" back to the invalid key.
  So `buildCopyLedger` runs every source key through the SAME validator: a formatting variant is TIDIED in the ledger
  (target, handler output, and stored key all canonical; no false correction); a meaning-invalid key marks the target
  UNRESOLVABLE with a plain reason — the existing D9 stop-and-surface (never logged verbatim, never a substitute,
  never default-filled). `summaryForCopyStart` groups on the same tidied key, so the start card and the ledger stay
  consistent by construction. The copied set lands in the CANONICAL bucket, not the source's phantom one.
- **Existing data is NOT repaired here.** Sets stored before this fix may carry non-canonical or invalid keys (agent
  `log_set` since Slice 1, 2026-09-01; and the logger's resume-seed can carry a PARTIAL agent key forward into
  UI-logged sets — `LoggerResumeSeed.variationAttributesToSeed` returns the lenient parse's partial dict, and the
  logger builds its key from `selectedAttributes`). How widespread is unknowable from code; a repair is a separate,
  backup-first data task.
- **Not changed (later Issue 1 steps):** `resolve_exercise`'s result and `log_set`'s schema/description — so the
  model still learns a dimension exists only from a refusal. **[Done 2026-10-04 — see "Variation choices" below.]** Whether it then ASKS the user rather than picking an
  option from the refusal is guidance, not this code slice. Tests: `AgentLogSetVariationKeyTests` (pure validator,
  handler, confirm re-check, copy path). No schema change (v12).

### Validator consistency — every agent write path refuses, never fills (2026-09-30)

The amended LOCKED rule (`docs/features/exercise-catalog.md`): *a screen that shows the choice may fill defaults; an
agent write path must refuse an incomplete or invalid set rather than fill it, because no one sees a silently-filled
default.* `add_entry` still default-filled (its own `RoutineEntryKeyBuilder` loop), so it was non-compliant.

- **ONE rule set, two input shapes.** `VariationKeyValidator` gained `validate(attributes:exerciseID:)` beside the
  key-string entry. Both feed one private core (`validateChoices`): zero-dimension → no choices only; each choice
  names a real dimension once and carries one of its options (normalized — case/spacing tidied); every dimension
  chosen (NONE filled); canonical key via the generator. The key path adds only its key-specific checks first (the
  exercise-id prefix, `dim=value` segment form). A dictionary has no order, so attribute choices are checked in
  sorted-key order (deterministic refusal reason). `RoutineEntryKeyBuilder.build` is now a thin adapter onto it
  (keeps its `BuildResult` API, so `add_entry`'s propose + confirm sites are unchanged) — no second copy of the rules.
- **What changed for `add_entry`:** a MISSING dimension is refused (was: default-filled); a dip's stray attribute is
  refused (was: ignored); a dimension KEY's letter case is tidied (was: exact match only). Unknown dimensions and
  illegal values were already refused — now with the shared wording, which names every dimension + option. The
  refusal keeps `add_entry`'s EXISTING path — a `.rejected` card plus `{"status":"rejected","message":…}` back to the
  model — unlike `log_set`, which records no card and adds a structured `dimensions` field. That difference is
  deliberate and unchanged this slice.
- **The tool description changed with the code** (a schema that says "omit for its default" would out-rank the
  refusing code — the rir lesson). Description: "Omit a dimension to use its default" → "the chosen option value for
  EVERY variation dimension … Every dimension must be chosen — an omitted dimension is NOT filled with a default; the
  entry is refused and the reply names the exercise's dimensions and options." `attributes` param: "…(e.g.
  {"angle":"Incline"}); omit a dimension for its default…" → "…for EVERY variation dimension (e.g.
  {"angle":"Incline","equipment":"Barbell"}); every dimension is required — none is defaulted…".
- **Refusal wording is article-free.** "“flat” isn't a Angle option for Bench Press" was ungrammatical, and a/an can't
  be picked reliably for a user-defined custom label, so the invalid-value message is now "Angle can't be “sideways”
  for Bench Press." The zero-dimension requirement now reads "Dip takes no variation choices." (was "…is logged with
  no variation choices." — wrong for a routine entry). Every other message was already article-free and is unchanged.
- **Agent write paths that take a variation — compliance.** `log_set` (key) — compliant (refuses, tidies). `add_entry`
  (attributes) — compliant from this slice. `write_exercise_note` (key) — compliant with the rule as worded: its
  resolve-and-snap (2026-09-16) never fills a DEFAULT; it accepts an exact logged key, snaps a non-matching key to the
  session's SOLE logged variation for that exercise (ground truth the card then names), and refuses when 0 or ≥2 are
  logged. Noted, not changed: with exactly one logged variation it snaps ANY non-matching key — even a valid,
  different variation — onto that one, with no refusal; the card shows the result, so it is visible, not silent. No
  other write tool takes a variation (the copy ledger's keys come from the store and are validated, 2026-09-30).
- **Tests.** `AgentRoutineEntryWritesB2Tests` (missing dimension refused + not filled; dip empty-set OK / stray
  refused; handler rejected-card + confirm re-check; complete set + dip still propose; description no longer promises
  a default) and `AgentLogSetVariationKeyTests` (every refusal kind's article-free wording; a foreign-prefix key whose
  dimensions are the TARGET's own — caught only by the wrong-exercise check). No schema change (v12).

### Unique routine names — the agent refuses a taken name (2026-10-01)

On device Coach created "Push Day" twice: confirmed writes are not visible to Coach on later turns, so it lost track
that the routine existed and proposed creating it again. The operator decided routine names are unique EVERYWHERE
(LOCKED, `docs/features/routines.md` #13); the agent half:

- **One shared check.** `create_routine` and `rename_routine` call `Utilities/RoutineNameRule.conflict` — the SAME
  function the routines screen's sheet uses — over every routine (`ConfirmedAgentWrite.allRoutines`). Matching: trimmed,
  internal whitespace collapsed, case-insensitive. Rename excludes the routine being renamed, so a case-only change to its
  own name ("push day" → "Push Day") passes. **AMENDED 2026-10-02:** matching is now the app-wide `NameRule` — case,
  spaces AND punctuation ignored ("Push-Day" = "Push Day"); a name with no letter or digit is refused as empty; both
  routine tool descriptions now say "ignoring letter case, spaces and punctuation". See "Unique custom-exercise names".
- **Timing — propose AND confirm.** At PROPOSE a taken name is refused BACK TO THE MODEL with NO card (the `log_set`
  pattern): `{"status":"rejected","message":…,"existingRoutineId":…,"existingRoutineName":…}` — the id lets Coach offer
  to add to the existing routine. At CONFIRM `confirmCreateRoutine` / `confirmRenameRoutine` re-check (a routine may have
  been created on the screen meanwhile) → `.rejected(message)` → a rejected card, NO write (the existing
  `CoachModel.confirmWrite` mapping; no new branch).
- **Wording (displayed copy).** Create: "A routine called “Push Day” already exists. Coach can add exercises to it instead
  of creating another." Rename: "A routine called “Push Day” already exists. Choose a different name, or Coach can add
  exercises to that routine instead." Both extend the screen's own sentence (`RoutineNameRule.takenMessage`).
- **Tool descriptions (tool-level guidance).** `create_routine` now says names must be UNIQUE (ignoring case and extra
  spaces), that a taken name is refused and the reply names it, and to add exercises to that existing routine
  (`add_entry`, using its id) instead of creating another. `rename_routine` says renaming to ANOTHER routine's name is
  refused (offer to add to it instead) and that a case-only change of its own name is fine.
- **Not done here:** confirmed writes are still not visible to Coach on later turns (the root of the device case) — that
  is a separate queued investigation; this guard makes the duplicate impossible regardless. Tests:
  `AgentRoutineUniqueNameTests` + the shared `RoutineNameRuleTests`. No schema change (v12).

### Unique custom-exercise names — the agent refuses a taken or built-in name (2026-10-02)

The operator decided custom-exercise names are UNIQUE (reversing B3's "duplicate names are allowed", which only
recorded that the screen never checked), that an ARCHIVED exercise's name still counts, that the six BUILT-IN names are
reserved, and that "the same name" means the same ignoring case, spaces AND punctuation — app-wide, routines included.

- **One meaning of "the same name".** `Utilities/NameRule` — `key` is `ExerciseMatcher.joined`, so uniqueness and
  `resolve_exercise` agree by construction ("Pull-up" = "Pullup" = "pull up"); a name with no letter or digit is no
  name. Generic over (id, name) with String ids. Routines use it via `RoutineNameRule`; custom exercises via
  `Utilities/CustomExerciseNameRule` (holders = the built-ins first, then every custom exercise, active AND archived).
  "Pull-up Assist Band" (CONTAINS a built-in word) is a different exercise and is allowed.
- **create / rename — propose AND confirm.** `create_custom_exercise` (after the existing validation) and
  `rename_custom_exercise` (excluding the exercise's own id) refuse a taken name at PROPOSE with NO card:
  `{"status":"rejected","message":…,"existingExerciseId":…,"existingExerciseName":…,"existingIsBuiltIn":…,
  "existingIsArchived":…}` — so Coach can use (or unarchive) the existing exercise. `confirmCreateCustomExercise` /
  `confirmRenameCustomExercise` re-check (a name taken meanwhile → `.rejected`, a rejected card, NO write).
- **unarchive.** `unarchive_custom_exercise` and `confirmUnarchiveCustomExercise` refuse when the ARCHIVED exercise's
  name is now held by another exercise or a built-in, with "Can't unarchive “X” — another exercise is called “Y”. Rename
  that exercise first, then unarchive this one." (built-in: "Rename this exercise first, then unarchive it.").
- **Wording (displayed copy)** extends the screen's sentence (`CustomExerciseNameRule.takenMessage`): built-in "“Bench
  Press” is a built-in exercise." · active "An exercise called “Row” already exists." · archived "An archived exercise is
  already called “Row”."; create adds "Coach can use the built-in exercise / that exercise instead of creating another."
  (archived: "Coach can unarchive it instead of creating another."); rename adds "Choose a different name."
- **Tool descriptions (tool-level guidance).** create: names UNIQUE ignoring case/spaces/punctuation, archived included,
  the six built-ins reserved, use the existing exercise instead; a contains-a-built-in name is fine (replaces "Duplicate
  names are allowed."). rename: the same, own-name spelling changes fine. unarchive: refused if the name is now taken —
  rename the other first (for a built-in, rename this one).
- Tests: `NameRuleTests`, `CustomExerciseNameRuleTests`, `AgentCustomExerciseUniqueNameTests`; B3's
  `testCreate_duplicateName_*` reconciled to the refusal. No schema change (v12). Restore / UI-test seed / direct
  repository writes stay unguarded. Owner doc: `docs/features/exercise-catalog.md` "Exercise names are unique".

### Variation choices — Coach is told each exercise's dimensions, and asks (Issue 1 steps 2–3, 2026-10-04)

On device Coach asked about bench press but squashed both choices into one muddled list, and on a routine it guessed
"Overhand" and read "standard" in "standard pull-up" as a grip width. Root cause: Coach was never TOLD what dimensions
an exercise has — it learned only by being refused (the `VariationKeyValidator` refusal, which stays the safety net).
LOCKED design D1–D5 (operator-approved 2026-10-02). All guidance is TOOL-LEVEL (AGENT GUIDANCE IS LAYERED): NO base-
prompt change, no `promptVersion` bump, no schema change, no screen change.

- **D1 — `resolve_exercise` returns the dimensions.** A CONFIDENT match now carries `dimensions`: for each, its `key`
  (structured — for building the variationKey / attributes), display `label` and `options` (display names — the copy
  the model relays when it asks), in catalog order; built-in and custom alike (from the same rows the matcher
  searched, incl. archived); an empty list for an exercise with no variations (dip). The same {key, label, options}
  shape as log_set's refusal `dimensions`. Ambiguous candidates are unchanged (no dimensions — the model must ask WHICH
  exercise first). Example (pull-up): `{"match":{"dimensions":[{"key":"grip_width","label":"Grip Width","options":
  ["Wide","Standard","Narrow"]},{"key":"grip_direction","label":"Grip Direction","options":["Overhand","Neutral",
  "Underhand"]}],"exerciseId":"pull_up","isArchived":false,"matchedVia":"exact","name":"Pull-up"},"resolution":
  "confident","status":"data"}`; dip: `"dimensions":[]`.
- **D2 — NO default is exposed.** `AgentExerciseDimension` has no field for it (`defaultValue` is never copied), so it
  cannot leak; a test checks every built-in plus a custom whose default is not its first option, and the
  `resolve_exercise` description never mentions a default. **Known residual (reported 2026-10-04, not changed):** for
  most exercises the default is the FIRST option, and two custom-exercise tool descriptions (`create_custom_exercise`,
  `set_custom_exercise_dimensions`) tell the model "the FIRST option is the default" — so the option ORDER is an
  implicit hint. The ask rule therefore says the listed order is not a preference and never to pick an option.
- **D3 — the ask rule** (log_set AND add_entry descriptions): every dimension must be chosen; if the user did not say
  which option for a dimension, ASK before calling the tool — in ONE question listing EACH dimension separately with
  its options ("Grip width: wide, standard or narrow? Grip direction: overhand, neutral or underhand?"); never merge
  dimensions into one list; never pick an option; do not treat an ordinary word ("standard", "regular", "normal") as
  a choice unless the user clearly meant that dimension.
- **D4 — same variation mid-workout (log_set only).** If the ACTIVE WORKOUT SESSION context shows the exercise logged
  in EXACTLY ONE variation this workout and the user named none, use that [variationKey] as is (the confirm card shows
  it before anything is saved); with two or more, ask. `add_entry` (routines) has no session context: always ask.
- **D5 — the variationKey format**, on log_set's `variationKey` parameter (it had no description): `exerciseId|
  dimension=option|…` using resolve_exercise's keys and option names; order and letter case do not matter (the
  validator tidies them); a no-dimension exercise uses its bare id; an exercise already logged this workout can reuse
  its [variationKey] from the active-session block as is. log_set's description no longer points at resolve_exercise
  for a "canonical variationKey" it never returned.
- **Copy deference (the 5.3c lesson).** D3/D4 open with "this applies ONLY when no exact variation was given, by the
  user or by a CONTINUATION note (a copy's note hands the exact variationKey: use it exactly as given and skip this
  paragraph)", so they never compete with the copy signal; add_entry's rule likewise applies "unless the user (or a
  CONTINUATION note) gave the exact option for every dimension". The copy signal itself (`CoachModel.
  continuationSignal`) is UNCHANGED and still says "These values ARE the next set … Do NOT ask the user".
- **What is proven where.** Code-level (plant-and-catch): the dimensions on the match (built-in, custom, dip empty)
  and no default in the result — `ResolveExerciseToolTests` + the `resolve_exercise` golden (EXACT BYTES, deliberately
  updated: Dip gains `"dimensions":[]`, a pull-up line pins the full shape). String-level only:
  `AgentVariationChoiceGuidanceTests` pins the description words. **Whether Coach actually ASKS, and asks well, is
  model behaviour — its only proof is the device run.**

## Changelog

- 2026-10-04 — **Copy status on typed messages (Slice 3).** A task-specific copy status note follows a typed message during a copy (via `AgentTurnInput.user(text, statusNote:)`, never persisted); extras supported outside the copy; one pending-card rule (latest exchange) for the continuation and the buttons. See "Copy status note" and the Faithful-copy current rules.
- 2026-10-04 — **Copy resume (Slice 2).** The copy pointer advances only on a confirmed set that matches its target; a paused copy resumes via a "Continue copy" button whose continuation carries the exact next target (`copyResumeSignal`, sharing `copySignalBody`); an un-copyable (D9) set gets "Skip this set", the only non-matching advance. See the ledger bullets in "Faithful copy".
- 2026-10-04 — **Coach's error experience (Slice 1).** `LLMError` is now one classified `failure(AgentFailure)` (+ `cancelled`, `missingKey`); the HTTP body and both in-stream shapes are classified; retries go by category and never after output; Coach shows category copy only (coach.md LOCKED #12). See the provider and loop sections.
- 2026-10-04 — **Variation choices (Issue 1 steps 2–3).** `resolve_exercise`'s confident match now returns
  the exercise's `dimensions` ({key, label, options}, no default — LOCKED D1/D2); log_set's and add_entry's
  descriptions carry the ASK rule (D3, each dimension separately, never merged, ordinary words are not choices);
  log_set adds same-variation-mid-workout (D4) and a `variationKey` format description (D5). Both rules defer to an
  exact variation given by the user or a continuation note, so the copy signal is unaffected. Tool-level only — no
  prompt/version/schema/screen change. See "Variation choices" above.

- 2026-10-02 — **Unique custom-exercise names + one app-wide "same name" rule (operator decision).** Coach's
  create/rename/unarchive refuse a name held by another custom exercise (active or archived) or a built-in — at propose
  (no card, holder returned) and on confirm (rejected card). `Utilities/NameRule` (derived from `ExerciseMatcher.joined`)
  is shared with routines, amending LOCKED #13's matching (punctuation ignored; blank = no name); the routine tool
  descriptions say so. Reverses B3's "Duplicate names are allowed." See "Unique custom-exercise names" above.

- 2026-10-01 — **Unique routine names (agent half).** `create_routine` / `rename_routine` refuse a name another routine
  already has, via the shared `Utilities/RoutineNameRule` (also used by the routines screen): at propose back to the
  model with NO card (+ the existing routine's id), and re-checked at confirm → rejected card, no write. A case-only
  rename of a routine's own name is allowed. Both tool descriptions state names must be unique and to add to the
  existing routine instead. No schema change (v12). See "Unique routine names" above and `docs/features/routines.md` #13.
- 2026-09-30 — **Validator consistency — add_entry refuses, never fills.** `RoutineEntryKeyBuilder` now delegates to
  `VariationKeyValidator.validate(attributes:)` (one shared rules core with the key path), so `add_entry` REFUSES a
  missing dimension (was default-filled) and a dip's stray attribute (was ignored), on its existing rejected-card
  path; its description/param no longer say an omitted dimension takes its default. The invalid-value refusal is
  reworded article-free ("Angle can't be “sideways” for Bench Press."); the zero-dimension requirement reads "takes no
  variation choices". New fixture closes the wrong-exercise gap (a foreign prefix with the target's own dimensions).
  Write-path compliance enumerated (log_set, add_entry, write_exercise_note all compliant; the note snap's
  sole-variation substitution noted). No schema change (v12). See "Validator consistency" above.
- 2026-09-30 — **log_set variationKey validation (Issue 1, step 1).** log_set stored the model's variationKey verbatim,
  so a non-canonical or invalid key silently split an exercise's history into phantom buckets (and an invalid value
  could make the card show a different grip than was stored). New pure `VariationKeyValidator` checks the key against
  the exercise's real dimensions (bundled or custom): it REFUSES a key that changes meaning (unknown dimension, invalid
  value, MISSING dimension — never default-filled, unlike add_entry's builder) and TIDIES one that differs only in
  formatting (order, letter case) to the generator-canonical form. Runs in the log_set handler at propose time before
  any card (refusal → a `rejected` tool result naming every dimension + option, plus a structured `dimensions` field;
  no card), and again in `confirmLogSet` (refused → `WriteResolveError.invalidVariation` → a `.rejected` card, no
  write). Copy path: `buildCopyLedger` canonicalizes source keys with the same validator (formatting variant tidied;
  meaning-invalid → unresolvable, D9) and `summaryForCopyStart` groups on the tidied key, so the handler and
  copy-target validation agree. `VariationKeyGenerator.normalizeValue` became internal (shape unchanged). Fixtures that
  passed only because log_set was verbatim were given real canonical keys. `AgentLogSetVariationKeyTests`. No schema
  change (v12). See the "log_set variationKey validation" section above and `docs/features/coach.md`.

- 2026-09-30 — **Copy-finish fixes.** A device copy logged every set correctly but could not be closed. (1) The
  overrideGuard (`CoachModel.continuationSignal`) + the start_session copy clause narrow to PER-SET changes and state a
  SESSION-LEVEL finish note IS supported (finish_session's `note`) — fixing an up-front over-refusal that contradicted
  the finish branch. (2) The copy signal's finish branch requires CALLING finish_session (not narrating "finished"),
  because the model had emitted completion text with no tool call and left the workout open. (3a) `CoachModel` settle's
  resume-line nudge now fires past-the-end (copyPointer == count → "say continue to finish the workout"); the old
  `copyPointer < count` clause excluded the finish turn. (3b) `cappedCopyProposals` prefers a finish_session survivor
  over a stray log_set so a terminal finish is never dropped by the one-per-turn cap (a hazard the cap introduced).
  (4) `AgentLoop.performRound` inserts a paragraph break before a new round's first text delta so two emissions in one
  turn aren't run together with no separator — never between deltas of one emission; the event stream marks the ROUND
  boundary, not within-round output-item boundaries (so two output_text items in a single round would still concatenate
  — not the observed case, and not detectable from the current events). No schema change (v12). See `docs/features/coach.md`.
- 2026-09-29 — **Guidance layering cleanup (coach-scope-12).** An architecture review found the real limiter is
  CONFLICT SURFACE, not tokens (per-turn floor ~9.5k vs a 100k budget), and that both 5.3c conflicts came from a rule
  sitting in the wrong layer. Adopted a placement rule — (A) universal → base prompt, (B) tool-level → tool
  description/schema, (C) task-specific → task-scoped signal — and applied it: the multi-step continuation rule moved
  from the base prompt to the continuation signals (non-copy branch strengthened; every continuation routes through
  `continuationSignal`); the set-id-source how-to trimmed from the base prompt (kept in the set-tool descriptions +
  ambient block); `edit_set` optional args (reps/setKind/loadKg) gained omit-guidance; and the date anchor split so
  its static rule is cached in the base prompt while only "Today is <date> (<weekday>)." rides per-turn.
  `promptVersion` → coach-scope-12. `AgentLayeringTests` + two continuation-signal tests in
  `AgentCopyContinuationTests`; one reconciliation in `CoachTurnTests` (the anchor is now date-only, the rule asserted
  in the base prompt). No schema-version change (v12). See `docs/features/coach.md` ("Guidance LAYERING").
- 2026-09-27 — **log_set rir schema: nullable + omit-guidance.** The model sent `rir: 0` for nil-RIR source sets
  because log_set's rir was a bare `{"type":"integer","description":"Optional reps-in-reserve."}` — no null option,
  no omit-guidance — unlike its sibling `loadKg` ("Omit or 0 for bodyweight") and `change_set_rir`'s `["integer","null"]`
  rir. Now `"rir":{"type":["integer","null"],"description":"Reps in reserve. Omit or send null when no RIR was recorded;
  0 is NOT the same as none — 0 means the set was taken to failure, so do NOT send 0 for a set with no RIR."}` (still
  optional, out of `required`). Applies to ALL log_set calls; parse unchanged. `AgentLogSetRIRSchemaTests`. See the
  log_set-rir bullet above.
- 2026-09-27 — **One-proposal-per-copy-turn cap + silent corrections.** A copy continuation emitted SIX identical
  `log_set` proposals across its iterations (the loop runs up to `maxIterations` rounds and the pointer only advances
  on CONFIRM); six confirms advanced the pointer past later targets — 7 dips, 0 squats, silent wrong data.
  `CoachModel.cappedCopyProposals` now keeps only the FIRST write of a copy continuation, drops the rest, records
  `copyDroppedLastTurn`, and runs before `validatedCopyProposals` (whose `proposals.count == 1` exclusion — which had
  routed the batch around validation — is removed, so the survivor is always validated). Drop-and-tell: the next
  continuation signal names the over-proposal and instructs one `log_set` per turn. Settle-side (AgentLoop can't see
  the ledger/sink); the `correctionNote` is no longer rendered (kept as a diagnostic field). Non-copy multi-card carry
  untouched. No schema change (v12). See the Faithful-copy section above and `docs/features/coach.md`.
- 2026-09-26 — **Copy-target validation — ledger corrects the model's copy args (follow-up c, continuation).** During
  a copy the code-built ledger is ground truth; the model's emitted `log_set` args are advisory and can diverge (device:
  `rir: 0` for a warmup with no source RIR). `CoachModel.validatedCopyProposals` runs at settle, gated to a continuation
  during an active copy and the single-`log_set` shape, comparing the emitted args against `copyLedger[copyPointer]`
  (exerciseID/variationKey/setKind/reps/rir exact; loadKg via trimmed-kg with nil==0, never raw `==`) via the pure
  `correctedCopyArgs`. On divergence it rebuilds the proposal with the ledger's values and sets a new
  `WriteProposal.correctionNote` the confirm card shows under the summary before confirm. Normal logs, user-driven logs
  during a copy, and multi-`log_set` turns are untouched. The copy signal's nil-RIR branch now instructs the model to
  OMIT rir in words. `AgentCopyValidationTests`. No schema change (v12). See the Faithful-copy section above and
  `docs/features/coach.md`.
- 2026-09-25 — **Confirm-card detail (follow-ups b + d), store-backed card summaries.** (b) `ConfirmedAgentWrite.summary(for: LogSetArgs)` and the siblings `summaryForSetRIR`/`summaryForSetEdit`/`summaryForSetDelete`
  now lead with the variation label (`VariationFormatting.entryLabel`); the log-set summary appends the warmup
  marker + RIR in `SetFormatting.agentSetLine`'s convention (rir==0 shown, nil omitted), the delete summary uses
  `agentSetLine` for the full per-set line (destructive → max disambiguation), the RIR summary adds variation +
  warmup but keeps RIR in its change clause only, the edit summary adds variation. (d) `WriteToolExecutor.startSession`
  branches on `sourceSessionID`: nil → the exact prior fresh-start summary (hard invariant, tested); non-nil →
  a new `ConfirmedAgentWrite.summaryForCopyStart(sourceID:in:)` that reads the SOURCE session's sets via the same
  `WorkoutRepository.orderedSets(forSessionID:)` fetch `buildCopyLedger` uses, groups by (variationKey, setKind)
  in first-appearance order with counts, labels via `VariationFormatting.entryLabel` (warmup distinguished), and
  appends the source `.note`. CONSISTENCY BY CONSTRUCTION: the source is a FINISHED, immutable session, so the
  propose-time read equals the confirm-time ledger read — the card and the ledger cannot diverge and there is NO
  regeneration on confirm (a test pins the summary's grouping to the confirmed ledger). Missing/empty source →
  a safe "Copy of …" fallback, never a crash, never a fresh-start render. Card summaries only — no tool RESULT
  text changed (LOCKED result-vs-description holds). New `AgentConfirmCardDetailTests` + a ledger-agreement pin
  in `AgentCopyContinuationTests`. No schema change (v12). See `docs/features/coach.md`.
- 2026-09-24 — **Copy trust guard — no per-set overrides, no false claims (Fix 1).** A copy is faithful-only
  (code-built ledger, no override input in `buildCopyLedger`/`StartSessionArgs`); on device Coach agreed to a
  per-set RIR change, dropped it, and claimed success twice. Instruction-only: `CoachModel.continuationSignal`
  gains an `overrideGuard` in all three copy branches, and the `start_session` tool description carries the same
  rule so it reaches the FIRST copy turn (before any continuation exists) — a copy reproduces the source
  set-for-set, per-set changes aren't applied, and the model must say so plainly rather than agree / claim /
  offer a post-finish edit. No behaviour change (ledger, StartSessionArgs, write tools untouched); no base-prompt
  change or version bump (still coach-scope-11). Override support is a separate future build; real proof is the
  Tier-2 device run. No schema change (v12). See "Faithful copy" above and `docs/features/coach.md`.
- 2026-09-24 — **Relative-date anchor (Item 2).** The model had no today-anchor anywhere and guessed which
  past session was "yesterday" (it copied the wrong day on device). `AgentLoop.assembleInitialMessages` now
  injects a per-turn DATE ANCHOR system message at index 2 (after the ambient block, before the user/continuation
  message) — "Today is <yyyy-MM-dd> (<Weekday>). Resolve any relative day … from THIS date …" — using
  `AgentLoop.dateAnchorMessage(now:)` with `DateFormatter.localDayKey` (same yyyy-MM-dd the session list uses)
  + new `DateFormatter.localWeekday`. Computed from the injectable `now`; rides user, continuation, and
  no-active-session turns. Self-contained rule → NO base-prompt change, NO version bump. Index 0/1 untouched
  (prefix cache + index-1 assertions preserved). New `ActiveSessionContextTests` date-anchor tests (format,
  format-matches-session-list, no-session live turn, continuation turn); existing assembly-shape tests updated
  +1 for the new message — including the assembled-request shape tests in `AgentLoopBoundsTests`, `AgentLoopTests`,
  and `CoachTurnTests` (7 tests) reconciled to the +1 shape WITHOUT weakening any assertion (`testSystemPrompt_isFirstAndSingle_*`
  now pins prompt-first-and-single AND that the anchor is the only other system message — exactly two). Timezone
  handling unchanged (device-local, not a UTC off-by-one). No schema change
  (v12). Model behavior's proof is the Tier-2 device run. See "Session context (#11)" above and `docs/features/coach.md`.
- 2026-09-23 — **Phase 5.3c — copy-continuation orchestration fix (boundary-drive + silent-stall).** The copy
  was faithful on device but the continuation failed at boundaries. Mode 2: `CoachModel.continuationSignal`'s
  copy branches now carry a `noAmbient` override (do NOT consult the ACTIVE WORKOUT SESSION context to decide
  the next copy step; the note is the single source of truth) and the next-set branch forbids asking the user
  which set is next; the base prompt is bumped `coach-scope-10` → **`coach-scope-11`** so the continuation rule
  DEFERS to an exact-values note (non-copy continuations still derive from ambient — no blast radius; :91/:95/:105
  untouched). Mode 1: `settle()` now appends a settled turn's exchange + card when it produced TEXT **or** a
  proposal (was text-only), so a proposal-bearing-but-textless copy continuation is no longer silently dropped;
  the resume line still covers only the produced-nothing case; no double-render for text+card. New
  `AgentCopyContinuationTests` (settle render-gap is plant-and-catch-provable; the prompt/signal wording is
  asserted as strings — Mode 2's real proof is the Tier-2 device re-run); `AgentMultiCardCarryTests`'s stale
  no-text-drops-the-card parity assertion is reconciled to the new settle behavior (a no-text turn WITH a
  proposal now appends its card; a truly-empty no-text turn still drops). No schema change (v12). See the
  "Multi-step continuation" / "Faithful copy" sections above and `docs/features/coach.md`.
- 2026-09-21 — **Phase 5.3c FIDELITY — faithful copy via a code-built ledger + read-parity + stall fix.**
  Reverses "signal-not-ledger" on device evidence (a 3-grip copy collapsed to one grip; warmup/RIR dropped).
  `start_session` gains an optional `sourceSessionId` (schema → `StartSessionArgs` → `Payload.startSession`
  associated value → read in `CoachModel.confirmWrite`); a start with no source is unchanged. New
  `WorkoutRepository.orderedSets(forSessionID:)` (reused by get_session_detail, the ambient block,
  exerciseNames, and the ledger). `CoachModel` gains an in-memory `copyLedger`/`copyPointer` built by
  `buildCopyLedger` from the source `WorkoutSet`s on the start confirm (D7); the pointer advances per set-write
  confirm (D3); the ledger-aware `continuationSignal` hands the EXACT next target (D6), proposes FINISH after
  the last (D5), and halts-and-surfaces an unrepresentable set (D9); ledger clears on finish or cancel (D10).
  Read-parity: `SetFormatting.agentSetLine` exposes per-set setKind + RIR in get_session_detail and the ambient
  block. Stall fix: `maybeStartContinuation`'s pending check is scoped to the current task's exchange (a stale
  card no longer blocks), plus a resume line for an empty copy continuation. New `AgentCopyLedgerTests`; updated
  `AgentToolGoldenTests`/`AgentToolRegistryTests` per-set golden. No schema change (v12). See
  `docs/decisions.md` 2026-09-21 and the "Faithful copy" section above.
- 2026-09-21 — **Phase 5.3c — Coach multi-step continuation (Issue A).** Coach self-drives a multi-step
  task: after a confirmed write that leaves no pending card, it runs ONE more turn to propose the next step
  or stop, with no user nudge. New `AgentLoop.performContinuation(signal:)` shares `perform`'s consent +
  spend-cap pre-flight (`run(input:)`) and writes one `AgentTurn`; `executeTurn` takes an `AgentTurnInput`
  (`.user`/`.continuation`). A continuation is driven with NO user message — the outcome signal is a
  trailing `.system` item (valid because `OpenAIResponsesProvider` puts every message in `input`, hoisting
  none into `instructions`), and the turn persists empty `userText` so `StoreConversationHistory` re-sends
  it assistant-only (D3d); `exchangePairs` now groups the backstop by user boundary so a lone assistant
  turn is bounded correctly. Trigger is `CoachModel.maybeStartContinuation` from `confirmWrite`'s success
  tail (D1: zero pending; D6: confirm only), signal from `CoachModel.continuationSignal` (D3). Cap:
  `continuationDepth`/`maxConsecutiveContinuations = 2` (D5). System prompt → `coach-scope-10`
  (one-step-at-a-time). Confirmations STAY: a continuation only PROPOSES; every write still needs a tap,
  so the continuation's own writes bail to confirm cards. New `AgentContinuationTests`. No schema change
  (v12). See the "Multi-step continuation" section above, `docs/features/coach.md`, and
  `docs/decisions.md` 2026-09-21.
- 2026-09-21 — Cleanup: AgentToolRegistry.notationWithUnit(for:) now delegates to the canonical SetFormatting.notationWithUnit(for:displayUnit:) instead of a hand-rolled copy (byte-identical output in every load mode; pinned by AgentToolGoldenTests). Removes the second unmaintained notation path flagged as ui-reviewer MINOR DRIFT (2026-09-18). Display/de-dup only, no behaviour change.
- 2026-09-19 — Family 4 B4: five FROZEN custom-exercise agent write ops shipped (set_custom_exercise_dimensions, set_custom_exercise_loadKind, delete_custom_exercise, archive_custom_exercise, unarchive_custom_exercise) — completing the Family 4 write surface (14 tools total across B1-B4). Three ops are reference-count-gated (dimensions, loadKind, delete); archive/unarchive are NOT gated (they always succeed). FREEZE-FIRST: each gated op reads referenceCount LIVE at propose (never a model-remembered setsLogged), declines an illegal op up front with a SPECIFIC count-carrying reason, and re-reads referenceCount at confirm as a backstop — so the repo's dimensionsFrozen/loadKindFrozen/hasReferences throws never reach the generic "Couldn't save" catch. delete at ≥1 ref REFUSES and names archive as the alternative (never silently auto-archives — the card names a delete, so it does a delete or nothing); a real Delete card appears only at 0 refs (destructive gravity wording, like delete_routine). set_loadKind also updates the DERIVED loadType alongside loadKind (one save, via LoadKindOption) so loadType never goes stale. referenceCount counts WorkoutSet only — a custom exercise used solely by a routine entry has count 0 and is deletable (matches the UI; routine entries tolerate a dangling id). No schema change. +16 unit tests (AgentCustomExerciseFrozenWritesB4Tests), all B4 write checks plant-and-catch-verified with observed runtime REDs (freeze-first dimensions+delete at ≥1 ref, confirm-time backstop for both, loadKind/loadType pairing, loadKind validation, archive-not-gated, delete/set-dimensions effects, token gate). Gate PASS 869/60.
- 2026-09-19 — Family 4 B3: three custom-exercise agent WRITE tools shipped (create_custom_exercise, rename_custom_exercise, set_custom_exercise_defaults) — the "free" edits, NO reference-count gate. create_custom_exercise takes a full payload in one call (name + loadKind + up-to-2 dimensions {label,options} + optional defaults) and validates entirely at propose via a new pure helper CustomExerciseCreateValidator (Agent/CustomExerciseCreateValidator.swift), which REUSES the UI's own validators: LoadKind.isValid (reject an illegal loadKind), CustomExerciseInput.resolveDimensions (label→key slug lowercase+spaces→underscore, first-option=default, label-without-options → reject, zero-dims valid), and derives loadType from loadKind via LoadKindOption (external→barbell, else bodyweight) — the model never supplies loadType, never derives dimension keys, never authors the exercise id. So an agent-created exercise is byte-identical to a UI-created one (same dimensionsJSON + keys), and its future variationKeys match the picker's. loadKind is the raw enum arg (external/externalAdded/stack/band), explained in plain terms in the tool description. No name-uniqueness check (the UI allows duplicate names; id is the collision-proof key). rename/set-defaults resolve the target via resolve_exercise (already covers custom exercises) → resolveCustomExercise, a STRING-id fetch — a bundled id resolves to nil → gone, so a built-in can't be renamed/re-defaulted. set-defaults rejects a non-positive increment/rest (the repo does not sanity-check). No schema change. +18 unit tests (AgentCustomExerciseWritesB3Tests), all B3 write checks plant-and-catch-verified with observed runtime REDs (dimension key slug, loadType derivation, loadKind validation, label-without-options, non-positive default, create effect, bundled-id gone). Gate PASS 853/60. NOTE: the FROZEN custom-exercise writes (set-dimensions, set-loadKind, archive/unarchive, delete) remain B4.
- 2026-09-19 — Family 4 B2: three routine-ENTRY agent WRITE tools shipped (add_entry, remove_entry, reorder_entries), same confirmable idiom as B1. add_entry uses a new PURE pipeline RoutineEntryKeyBuilder (Agent/RoutineEntryKeyBuilder.swift) that turns model-supplied option VALUES into a canonical variationKey: it looks up the exercise's ordered dimensions, rejects unknown dimension keys, validates each value against the dimension's options (normalized — lowercase + spaces→underscore, matching VariationKeyGenerator/VariationFormatting), DEFAULT-FILLS every unspecified dimension from dim.defaultValue (mirroring VariationPickerSheet.init), then calls VariationKeyGenerator — so an agent-built entry key is byte-identical to a UI-built one. The model NEVER authors the key and NEVER picks the exercise id (resolves via resolve_exercise; LOCKED #6). Dip / zero-dimension → bare key, stray attributes ignored. Duplicate entries allowed (routines LOCKED #4). remove_entry requires entry.routineID == the supplied routineId (cross-routine scoping). reorder_entries requires an EXACT permutation of THAT routine's own entry ids (missing / extra / duplicate / FOREIGN cross-routine id → reject, never a partial order). PREREQUISITE also shipped: list_routines now surfaces each entry's id (AgentRoutineEntry.id + builder) so the model can target entries for remove/reorder — a read-tool addition required to make the two tools drivable; golden updated. No schema change. +17 unit tests (AgentRoutineEntryWritesB2Tests), all B2 write checks plant-and-catch-verified with observed runtime REDs (default-fill, value-validation, unknown-key, foreign-id, cross-routine remove, add effect, token gate). Gate PASS 835/60.
- 2026-09-19 — Family 4 B1: four routine-level agent WRITE tools shipped (create_routine, rename_routine, delete_routine, reorder_routines). Repo-backed confirmable writes following the finish_session / discard_session idiom: ids-only Args, resolve-fresh at propose AND confirm (nil = gone, no write), sole-mint ConfirmedAgentWrite token, run() gate enforced. reorder_routines requires an EXACT permutation of the current routine ids (missing / extra / duplicate → reject, never a partial order). delete_routine's card states the entry count + "cannot be undone" (shared confirmCard, no literal red — same treatment as discard_session; the red visual stays the tracked deferred item for both). The routine WriteCommand cases + repo delegation pre-existed; B1 added the .agent path (confirmed: param, Args, resolve, mint, Descriptor, proposal payload, confirmWrite case, card title). No schema change. +11 unit tests (AgentRoutineWritesB1Tests), all four checks plant-and-catch-verified with observed runtime REDs. Gate PASS 818/60.
- 2026-09-17 — **Agent-logged sets now carry `attributes` (variation-sync Issue 2).** `confirmLogSet` builds the
  `WorkoutSet` with `attributes` derived from the `variationKey` via `RoutineFormatting.attributes(exerciseID:variationKey:)`
  (the catalog-driven inverse the routine path uses), instead of leaving `attributes = [:]`. This makes an
  agent-logged set match a UI-logged set, so the per-variation card subtitle (`SetFormatting.variationSubtitle`,
  which reads `set.attributes`) renders "Wide · Overhand" instead of blank. Derived from the variationKey (the
  source of truth), so no client-supplied attributes are trusted. Paired with a logger resume-seed change (see
  docs/features/logger.md) that seeds the current variation from the most-recent set. See `docs/decisions.md` 2026-09-17.
- 2026-09-16 — **`finish_session` gains an OPTIONAL session note (shape b — before-finish, text-only).** The
  finish tool now takes an optional `note` param: omit/empty → a plain finish exactly as before; present → the
  confirmed write routes the EXISTING bundled overload `finishSession(note:audioPath:durationSec:origin:confirmed:)`
  with `note: <trimmed>, audioPath: nil, durationSec: nil` — TEXT-ONLY (the voice carve-out; a first-time finish
  has no session audio to clobber). The confirm card shows the note VERBATIM (`… — with note: "<text>"`,
  `summaryForFinish(…note:)`). NO new WriteCommand / tool / payload case — reused `.finishSession`; the note rides
  the SHARED `SessionTargetArgs.note` (finish-only; discard never sets it). Empty session + note → the two-card
  offer where the FINISH-ANYWAY card carries the note and DISCARD ignores it. The agent adds a note only when the
  user asks (no proactive "add a note?" offer). See `docs/decisions.md` 2026-09-16.
- 2026-09-16 — **Agent session-card dates render via `SessionFormatting.dateLabel` (raw-ISO copy fix).** The three
  session cards that show a date — `summaryForFinish`, `summaryForDiscard` (ConfirmedAgentWrite), and
  `start_session`'s summary (WriteToolExecutor) — now format the date with `SessionFormatting.dateLabel(session.startedAt)`
  ("Mon · Sep 14"), the SAME formatter + source Date the app's own session cards use (Today "Last workout", History
  rows), instead of interpolating the raw ISO `dayKey` ("2026-09-16"). Displayed-copy fix only (LOCKED "agent RESULT
  strings are displayed copy"); unit-tested (formatted present, ISO absent) with a live plant-and-catch. See
  `docs/decisions.md` 2026-09-16.
- 2026-09-16 — **Empty-workout-finish rule (SOFT) on `finish_session`.** A zero-set finish no longer completes
  silently: `finish_session` on an EMPTY active session emits the TWO-card OFFER (multi-card carry — a
  "finish anyway" `.finishSession` card + a "discard" `.deleteSession`/`.discardSession` card, each confirming
  independently) and returns the message "This workout is empty — nothing was logged. Finish it anyway, or
  discard it?". A NON-empty finish is unchanged (a single finish card). The empty check is the shared
  `WorkoutRepository.isSessionEmpty(_:)` (counts ALL sets — working + warmup) that the two UI finish paths also
  gate on; no new write (reuses the existing finish + discard confirms). See `docs/decisions.md` 2026-09-16.
- 2026-09-16 — **`discard_session` confirmable agent tool (un-defers agent discard).** The UI could discard a
  session (hard delete, no undo) but the agent could not. New **`discard_session`** tool (one arg, the session
  id) — **ACTIVE-session-only**, id-only `SessionTargetArgs` + `resolveSession` re-resolve at propose AND confirm
  (the `finish_session` idiom; the 3a block carries the session id). Reuses the existing `.deleteSession`
  `WriteCommand` (`.confirmable`) via a defaulted `confirmed:` token now threaded onto
  `WriteCommandExecutor.deleteSession` for the `.agent` path (`.userUI` UI-discard callers unchanged); sole mint
  `ConfirmedAgentWrite.confirmDiscardSession` runs the same cascade (`repository.deleteSession` — sets + notes +
  audio, then the row) the UI uses. A finished/gone session → `.rejected` (rows survive); the UI's history-delete
  of FINISHED sessions is NOT exposed to the agent. Discard is a HARD, IRREVERSIBLE delete, so the confirm card
  (title "Discard this workout?") names the set count and states it cannot be undone
  (`summaryForDiscard`: "<dayKey> — <N> set(s) will be permanently deleted. This cannot be undone."). Proven by
  `AgentDiscardSessionTests` (+5, live plant-and-catch). A destructive-red visual for the card is a deferred
  design item. See `docs/decisions.md` 2026-09-16.
- 2026-09-13 — **Bodyweight soft caution SUPERSEDES the hard ceiling; active-session block carries per-set ids.**
  (a) **log_bodyweight caution:** the 2026-09-12 agent-only ceiling (`0 < kg ≤ 500`) is removed — magnitude is
  NEVER rejected. The ONLY hard reject is a non-weight (`≤ 0` / non-finite, `isLoggableBodyweightKg`). An
  unusually low (`< 20 kg`) or high (`> 120 kg`) value adds ONE caution line to the SAME confirm card ("This
  looks unusually low/high — are you sure?") and still logs on one tap; thresholds are kg, the card shows the
  display unit. On-device the ceiling was both too loose (900 lb logged) and the wrong shape. (b) **block
  set-ids:** the #11 active-session block now lists, per variation, the `variationKey` + ordered set ids
  (each with a load×reps hint), unblocking the id-only set tools on a live session (see the #11 section above).
  See `docs/decisions.md` 2026-09-13.
- 2026-09-12 — **Family 3 Build 3b: `log_bodyweight` confirmable agent tool.** Value-only arg; `loggedAt` is
  ALWAYS now (never an argument — no backdating, symmetry rule #6; the UI only logs at now). NO note arg (the
  UI's `SettingsView.logWeight()` writes a `BodyweightEntry` with no note). STORES kg (LOCKED, like every
  weight); a display-unit (lb) input converts via the EXISTING `UnitConversion.fromDisplay` through the injected
  `DisplayUnitProviding` seam — the same conversion the UI uses. The confirm card shows the weight in the
  display unit via `UnitConversion.formatWeight` (what the Settings weigh-in list shows) and states it is added
  at now. A log-at-now write always INSERTS, so there is no gone/re-resolve case — the ONLY `.rejected` path is
  an out-of-range value: an **agent-only sanity ceiling** rejects unless `0 < kg ≤ 500` (~1100 lb; the UI guards
  only `> 0`). **[SUPERSEDED 2026-09-13 — the ceiling is removed; magnitude now cautions, never rejects. See the
  2026-09-13 entry above.]** Sole mint
  `ConfirmedAgentWrite.confirmLogBodyweight`; run() token gate unchanged. Proven by `AgentLogBodyweightTests`
  (valid kg insert-at-now, lb→kg conversion, invalid→rejected+no-insert, token gate) with a live plant-and-catch
  on the KG-store invariant. **Family 3 (notes + bodyweight) COMPLETE.** See `docs/decisions.md` 2026-09-12.
- 2026-09-12 — **Family 3 Build 3a-2: `write_exercise_note` confirmable agent tool.** (Recorded here now — 3a-2
  shipped without updating this doc at its own commit.) Writes/clears an `ExerciseNote`'s TEXT, targeting it by
  the **(sessionId, exerciseId, variationKey) triple** + fresh re-resolve at propose AND confirm — NOT id-only,
  because there is no note-id read path (`AgentExerciseNote` surfaces the exercise, not an id; the model gets the
  canonical variationKey from `get_session_detail`). Upsert: no existing note + non-empty → `insertNote`; existing
  → `applyNoteText` (the 3a-1 audio-aware decision: non-empty updates, empty deletes a text-only note but KEEPS a
  voice-only one with empty text); no existing note + empty → no-op `.rejected` ("There is no note to clear").
  **ACTIVE-session-only** writable target (symmetry #6 — the logger is the only note-write surface; History detail
  is read-only); a finished/gone session → `.rejected` "That workout is no longer available.". The confirm card
  shows the VERBATIM text (LOCKED write-safety rule). The proposal's `command` is a DISPLAY bucket
  (insertNote/updateNoteText = "Save", deleteNote = "Clear") while the REAL op is chosen fresh on confirm by
  `applyNoteText` — a clear-with-audio shows "Clear this note?" yet KEEPS the row, and the summary says the
  recording is kept, so the card never misleads. Note executor methods (insertNote/updateNoteText/deleteNote/
  applyNoteText) gained a threaded `confirmed:` token for the `.agent` path (`.userUI` unchanged). Sole mint
  `ConfirmedAgentWrite.confirmWriteExerciseNote`. Proven by `AgentWriteExerciseNoteTests` (incl. a live
  plant-and-catch on the voice-only clear via the agent path). See `docs/decisions.md` 2026-09-12.
- 2026-09-04 — **Family 2 Build 2b: `finish_session` confirmable agent tool + full round-trip + active fixture.**
  New **`finish_session`** tool (one arg, the session id). New reusable `ConfirmedAgentWrite.resolveSession`
  (id → live `WorkoutSession`, nil = gone) parallels `resolveSet`. PROPOSE re-resolves: gone → message-carrying
  `.rejected` card "That workout is no longer available."; resolved-but-not-active → `.rejected` "That workout is
  already finished."; active → a pending confirm card ("Finish this workout?") naming the target as `dayKey · N
  sets logged` (ALL sets, matching `get_session_detail` — a zero-set finish shows "0 sets"). CONFIRM re-resolves
  AGAIN (gone / already-finished → the same two `.rejected` cards); else `confirmFinishSession` (sole mint) mints
  the token and runs the PLAIN `WriteCommand.finishSession` (status → "finished", stamps `finishedAt`) on the
  `.agent` path (`finishSession` gained the `confirmed:` param; the note/audio sheet overload is untouched —
  Family 3). run() token gate unchanged. Because the 3a block keys on `status == "active"`, finish clears it next
  turn with no extra wiring — proven by the FULL round-trip block test (none → start → block shows active → finish
  → block back to "No active workout session."), plant-and-catch on BOTH halves (no-op start → the show-active
  assertion goes RED; no-op finish → the block-clears assertion goes RED). `Payload.finishSession`; verb "Finished";
  title "Finish this workout?". **Golden active-session fixture (input-only):** `GoldenFixtureReset.makeActiveMaster`
  builds a store with ONE active session + two sets (CODE-BUILT, not a committed binary — a captured binary needs
  the device backup-restore recipe and generating one requires running the build), so future write-tool goldens
  can exercise the NON-empty 3a block. It is built from scratch and never touches `store-v12`, so the 3b-0
  constant-block alignment is unaffected; NO graded golden expectation uses it yet. SCOPE FENCE: note/audio/duration
  finish (Family 3), discard/delete, executor-level guard, and routine/custom-exercise (Family 4) are all OUT.

- 2026-09-03 — **Family 2 Build 2a: `start_session` confirmable agent tool + shared session factory.** New
  `SessionFactory.newSession(in:)` (`Utilities/`) is the ONE place a fresh active `WorkoutSession` is built
  (today's `dayKey` + most-recent-bodyweight snapshot; `status` defaults `"active"`) — BOTH the Today UI start
  (`TodayView.startSession` now calls it) and the agent use it, so they cannot diverge; it does not insert
  (the caller routes through `WriteCommandExecutor.startSession(_:origin:)`). New **`start_session`** tool
  (no args) on `WriteToolExecutor`: at PROPOSE it re-checks the one-active-max guard (`status == "active"`, the
  3a block's predicate) — if a session is already active it records a RESOLVED no-write proposal
  (`WriteProposal.State.rejected` → "A workout is already active …", the 3b-1c resolved-no-write card, no
  buttons); otherwise it records a pending confirm card "Start workout for today (<dayKey>)". At CONFIRM,
  `ConfirmedAgentWrite.confirmStartSession` (sole mint) re-checks the guard AGAIN (a session may appear between
  propose and tap → `.alreadyActive`, no write); else it builds via `SessionFactory`, mints the unforgeable
  token, and runs `.startSession` on the `.agent` path (`startSession` gained the `confirmed:` param mirroring
  the Family 1 ops). The run() token gate is unchanged — `.agent`+confirmable without the token THROWS. Because
  status defaults `"active"`, the NEXT turn's 3a block re-derives to show the new session with NO extra wiring.
  The one-active-max guard lives in the TOOL (propose + confirm), NOT the executor (executor-level guard is
  deferred hardening). `WriteProposal.Payload` gains `.startSession` (no args); confirm verb "Started"; card
  title "Start a workout?". Proven by unit tests (start-half block flip with plant-and-catch; already-active →
  no write; token gate throws; shared-factory construction). SCOPE FENCE: `finish_session`, note/audio/duration,
  the golden active-session fixture, the executor-level guard, and routine-seeded start are all OUT (later
  slices).

- 2026-09-03 — **Slice 3b-0: golden harness aligned to the production message shape.** `GoldenHarnessTests`
  built the loop DIRECTLY and passed the `nil` active-session default, so its turns carried NO index-1 block
  while production (`.live`) carries it every turn — the two golden paths diverged. Fixed: `makeLoop` now wires
  `StoreActiveSessionContext(context:)` alongside the other `.live` seams, so every harness turn carries the
  index-1 active-session block, matching production. store-v12 is all-finished (no active session), so that
  block is the CONSTANT line `No active workout session.` on every case. A FREE static check
  (`testActiveSessionBlock_injectedInHarness_asNoActiveSessionLine`, no API key) captures the actual assembled
  request through a local recording provider and asserts `messages[1]` is that line — the static proof that was
  impossible before, when the harness bypassed injection. **One keyed paid run (18 cases, golden-set-4) after
  the fix: all 18 completed, no failures/skips; the constant block appears in NONE of the graded answers (it is
  input-only), so it shifts NO golden expectation** — the knownGoods grade answers, not the message array.
  Run-to-run tool/answer variance vs prior full runs is ordinary model nondeterminism, not block-caused. No
  golden expectation was re-baselined (nothing to re-baseline for the block); write-tool golden COVERAGE
  (change_set_rir/edit_set/delete_set cases) remains a separate future addition.

- 2026-09-03 — **Agent write tools Slice 3b-1c: multi-card carry (N proposals per turn).** A REFACTOR of the
  single-proposal carry to N — one tool-call turn may now carry SEVERAL write proposals, each its own card,
  each confirmed/cancelled INDEPENDENTLY (one tap = one write; no batch-confirm). **Per-card identity is a
  stable `WriteProposal.id` (UUID minted at record), NOT an array index** — a resolved card compacting the
  array must not shift a sibling's identity, so `confirmWrite`/`cancelWrite` key on `(exchangeID, proposalID)`.
  **Lifecycle state moved ONTO the proposal** (`WriteProposal.State`: `.pending` / `.confirmed(verb)` / `.gone`
  / `.rejected(message)`); the scalar `Exchange` fields (`pendingWrite` / `writeConfirmed` / `writeConfirmedVerb`
  / `writeGone` / `writeRejected`) are REMOVED, replaced by `Exchange.proposals: [WriteProposal]`. `WriteProposalSink`
  now holds a `[WriteProposal]` and `record()` APPENDS (no more last-write-wins). Settle reads the whole sink array
  onto the exchange (same `!responseText.isEmpty` guard — a no-text turn still drops them). `CoachView` `ForEach`es
  the proposals, one card per proposal rendering its own state, Confirm/Cancel keyed by `(exchange.id, proposal.id)`;
  cancel removes just that proposal (siblings untouched). Re-resolve is already per-proposal safe (no shared
  mint-site state) and is unchanged. **CARRY-ONLY:** no multi-proposal-producing tool is built — the four existing
  tools still record exactly one proposal each; N-proposal turns come from the model calling a tool more than once
  (or later a convenience tool riding this carry). The single-proposal path is behaviorally identical (parity-tested).
  `-uitestCoachMultiProposal` seam seeds two proposals on one exchange for the two-card Tier-1 capture. Proven by
  unit tests (sink appends; parity one-proposal confirm + no-text-drop; independent confirm/cancel; mixed outcomes;
  id-not-index under compaction; the run() gate still throws per proposal).

- 2026-09-03 — **Agent write tools Slice 3b-1b: set edit + delete, unified set-card notation.** Two agent write
  tools reusing 3b-1a's `resolveSet`: `edit_set` and `delete_set` (single-sourced off `WriteCommand.updateSet` /
  `.deleteSet`; read `AgentToolRegistry` untouched). **`edit_set`** changes any SUBSET of {load, reps, setKind}
  on an existing set (`SetEditArgs` off `SetTargetArgs`; unsupplied fields unchanged; RIR stays `change_set_rir`'s
  job). **SAME-FAMILY ONLY (revised 2026-09-14).** A `loadKg` edit DERIVES the mode from the set's load FAMILY +
  the new signed kg (via `resolveLoadMode`, mirroring the UI edit path) — so a bodyweight-added set's added
  weight (Dip/Pull-up) is an in-family kg change (the signed kg may move `.added`↔`.bodyweight`↔`.assisted`),
  NOT a cross-mode reject. What is still REJECTED (`.crossMode`, no write, no coercion, also up front at propose):
  an EXPLICIT `loadMode` whose FAMILY differs from the set's (external ↔ bodyweight-added ↔ stack ↔ band), or a
  `loadKg` on a no-kg family (stack/band). Family = `LoadMode.loadKindFamily` off `set.resolvedLoadMode`
  (`added`/`assisted`/`bodyweight` → one `externalAdded` family). The tool DESCRIPTION names bodyweight-added
  (Dip, Pull-up) added weight as an editable `loadKg` ("pass the new weight only, no load type") — the earlier
  wording named only barbell/stack/band, which made the model refuse or send a wrong `loadMode` (the on-device
  bug; see `docs/decisions.md` 2026-09-14). **`delete_set`** removes an existing set behind the same single-tap card, whose
  summary NAMES the full target from the fresh resolve — exercise · `load × reps` · 1-based set position — that
  specificity being the safety while undo is deferred. Both reuse the set-gone path (`resolveSet` nil → graceful
  no-write) and the `.agent`+confirmable-needs-a-token gate (`confirmed:` added to `updateSet`/`deleteSet` mirroring
  `logSet`; the run() gate is unchanged). **Notation unification (Step 0):** `SetFormatting.notationWithUnit` +
  `unitized` are the ONE set-naming path — the RIR card gained the missing unit token, log_set routes its token
  through `unitized` (output byte-identical), and edit/delete use `notationWithUnit`, so all four set cards name a
  set identically. `WriteProposal.Payload` gains `.editSet`/`.deleteSet`; `CoachModel.confirmWrite` switches all
  four; the confirmed line's verb is command-derived (Logged/Updated/Deleted). SINGLE CARD ONLY (single-slot carry
  untouched; multi-card = 3b-1c). `-uitestCoachEditProposal`/`-uitestCoachDeleteProposal` seams render the cards for
  Tier-1 capture; cross-mode-reject + set-gone are unit-only. Proven by unit tests (edit subset/load/reps/kind;
  cross-mode reject writes nothing; both gates throw without a token; delete removes; set-gone no-write; delete card
  names the target; notation unified across all four cards; origin governs the gate).

- 2026-09-03 — **Agent write tools Slice 3b-1a: existing-set targeting via RIR change.** First agent write that
  targets an EXISTING set. New `change_set_rir` tool (single-sourced off `WriteCommand` in `WriteToolExecutor.tools`,
  read `AgentToolRegistry` untouched). **Set-target args are the set's durable id ONLY** (`SetTargetArgs`; the RIR
  tool wraps it as `SetRIRArgs { target, rir }`) — no expected-state snapshot. The **reusable existing-set
  re-resolver** `ConfirmedAgentWrite.resolveSet(_:in:)` is a pure id fetch (UUID + `#Predicate`, NO status filter)
  returning an OPTIONAL: `nil` = set-gone → the card shows a graceful "That set no longer exists — nothing was
  changed." state (`Exchange.writeGone` / `CoachView.setGoneNote`) and writes NOTHING (no mint). The confirm-card
  summary is Swift-built from the FRESH re-resolved live set (`summaryForSetRIR`: exercise · `load × reps` via
  `SetFormatting.notation` · "RIR n → m"/"Set RIR to m"/"Clear RIR"), never a snapshot. Flow mirrors Slice 1: model
  proposes → card → `[Confirm]` → re-resolve → mint the unforgeable `ConfirmedAgentWrite` (sole mint site
  `confirmSetRIR`) → `run()` via the EXISTING `WriteCommand.updateSetRIR` chokepoint (given a `confirmed:` token,
  added to `updateSetRIR` mirroring `logSet`); `.agent`+confirmable without a token THROWS, `.userUI`/`.system`
  unchanged. `WriteProposal` now carries a `Payload` enum (`.logSet`/`.setRIR`) instead of a single `logSetArgs`
  field — extends the idiom, `CoachModel.confirmWrite` switches it exhaustively. SINGLE CARD ONLY (the single-slot
  `WriteProposalSink`/`Exchange.pendingWrite` are untouched; multi-card is 3b-1c). `-uitestCoachRIRProposal` seam
  renders the card for Tier-1 capture. Proven by unit tests (confirm writes new RIR; keystone no-token throw;
  set-gone no-write; clear-to-nil; summary reads live set not args; origin governs the gate). Set edit/delete
  (3b-1b) reuse `resolveSet`.

- 2026-09-03 — **Agent session-context (#11): ambient active-session injection (Slice 3a).** `ActiveSessionContext`
  value type + pure `block(for:)` formatter (Tier B-lite: session id, ISO-8601 start, per-variation set counts;
  or `No active workout session.`); `ActiveSessionContextProviding` (injected) with a live `StoreActiveSessionContext`.
  `AgentLoop.assembleInitialMessages` inserts the block as a SECOND system message at index 1 (index 0 byte-identical
  → prefix cache intact); per-turn only, never persisted. `AgentLoop.live` wires it, so every production/Coach turn
  carries it; the base `init` default stays `nil` (not wired) so existing call sites are unchanged. Proven by unit
  tests (formatter active/none, assembly index-1 + not-wired, provider carries both system messages, non-persistence).

- 2026-09-02 — **Agent write tools Slice 2: five Q6 ops classified `.blocked` with real `uiRedirect` strings**
  (App Lock disable, backup restore/replace, erase Coach data (`eraseAll`), undo-restore snapshot, raise spend
  cap); `run()` `.agent`+`.blocked` branch now reachable — throws `WriteGateError.blocked` + names the general
  Settings destination. `pruneOldPreRestoreSnapshots` left unmodeled (internal, no UI path). Proven by
  plant-and-catch (each blocks + never writes; `.userUI` passes the gate to the deliberately-unbuilt body where
  applicable; redirect strings verbatim).

- 2026-09-01 — **Agent write tools Slice 1: one confirmable write (`log_set`) end to end, real `.agent` path.**
  `LogSetArgs` (durable ids/values only — no live objects, no normalized load fields, no orderIndex) + a
  re-resolution helper (`UUID(uuidString:)` + `#Predicate` fetch, mirroring the read tools; typed
  `WriteResolveError` names the missing session/exercise, never a crash) + an **unforgeable
  `ConfirmedAgentWrite`** token (private init; the ONLY mint site is its own `confirmLogSet`, which re-resolves
  first). `WriteCommandExecutor.run` now BRANCHES on origin: `.userUI`/`.system` pass through UNCHANGED;
  `.agent` + confirmable needs a token or THROWS (`WriteGateError.confirmationRequired`, loud); `.agent` +
  blocked refuses with `uiRedirect` (stubbed — no blocked ops yet, Slice 2). One tool `log_set` in a new
  `WriteToolExecutor` (single-sourced descriptor list off `WriteCommand`, NOT the read registry's
  schema-array-plus-switch) behind a `CompositeToolExecutor` (untouched read `AgentToolRegistry` + write
  executor; `schemas` merges, `execute` routes by name). **Bail-and-restart, not await-in-place:** the tool
  records a `WriteProposal` on the turn's `WriteProposalSink` and returns "awaiting confirmation" — it does NOT
  write; on settle `CoachModel` attaches it to the exchange as `pendingWrite` (mirroring `proposedMemory`), the
  `confirmCard` shows `[Confirm]/[Cancel]`, and `confirmWrite` re-resolves + mints + runs the executor
  DIRECTLY (no new LLM round, no tokens) with the same dismiss-only-on-success discipline. Load normalization,
  `orderIndex`, and the card summary are Swift-owned at write-time. Confirm seam injected only into the write
  executor via `AgentLoop.live(..., writeSink:)`; read tools untouched. Proven by deterministic plant-and-catch
  (`AgentWriteSlice1Tests`, no API): keystone no-token throw + no write, confirm-path single write with correct
  normalized load + orderIndex, stale-id and unknown-exercise fail-safe. No schema change (v12). See
  `docs/decisions.md` 2026-09-01 (Agent write tools Slice 1).
- 2026-09-01 — **Command layer Slice 2: inline view-writes + origin plumbing.** Inline view-writes
  (set: log/edit/delete/RIR; session: start/finish; note: written-text insert/update/delete/clear;
  bodyweight: log/delete) and the direct model-property `loadType` write were moved out of the views and
  routed through `WriteCommandExecutor` (the command performs the identical `ModelContext` op the view did;
  views keep input/unit/notification/toast/dictionary-bookkeeping). `run(_:origin:_:)` gained an `origin`
  parameter (`agent | userUI | system`), **required, no default**; all call sites tagged — Slice 1's 25
  retagged (`.userUI`; ghost-cleanup `.system`) + the new Slice 2 sites (`.userUI`). Executor now holds the
  `ModelContext` (single `init(context:)`) and derives the repository. Enforcement still deferred to the
  write-tools build. **Scope carve-out:** the *voice-notes* subsystem — `ExerciseNote.audioPath/durationSec`
  attach, the voice-only container insert, and transcript-apply/replace in `attachRecording` — stays inline
  (file-I/O-coupled to `VoiceNoteStore`, and no agent path); the *rest timer* `restEndsAt` writes stay inline
  (TRANSIENT/recomputable, LOCKED "stay quiet" CRUD class). No schema change (v12). See `docs/decisions.md`
  2026-09-01 (Command layer Slice 2).
  Slice 2 note-scope clarifier: routed "note" = ExerciseNote written-text CRUD only. Voice-note capture (audio
  attach, container insert, transcript-apply, replace-confirm) stays inline — file-I/O-coupled to VoiceNoteStore,
  no agent write path (see voice-notes.md and the 2026-09-01 Slice 2 decisions entry).
- 2026-08-31 — **Command layer Slice 1: `WriteCommand` + `WriteCommandExecutor` wrap `WorkoutRepository` for
  repo-backed writes** (routines, custom exercise, memory, deletes); single-sourced command list established
  (`Agent/WriteCommand.swift`); executor (`Agent/WriteCommandExecutor.swift`) delegates 1:1 through one
  `run(_:)` funnel; confirm-class carried but not yet enforced (enforcement deferred to the write-tools build).
  Every repo-backed write call site repointed through the executor; the repository is unchanged. No schema
  change (v12). See `docs/decisions.md` 2026-08-31 (Command layer Slice 1).
  **Slice 1 carry → Slice 2:** Slice 2 scope MUST cover direct model-property writes (e.g. `CustomExercisesView`
  `loadType` set), not only repo-method call sites — else that write stays outside the executor chokepoint
  after Slice 2 closes. One such write (`loadType`) was left inline in Slice 1 with a code comment.
- 2026-08-28 — **Phase 5.2 Build 9d-fix — memory survives delete-all; spend-reset recorded as an open
  decision.** Device testing found two things. (1) Delete-all erased `AgentMemory` too, so "clear my chat
  history" silently wiped training preferences — REVERSED: delete-all now wipes the CONVERSATION (turns,
  golden runs, cutoff) and LEAVES memory (the user deletes facts individually in Settings). The confirm copy
  no longer names memory and is corrected accordingly; recorded as a reversal (the "AND memory" note predated
  the memory UI). (2) After a wipe, Coach Usage read "0 of 5 this month" because `AgentSpendMeter` COMPUTES
  spend from this-month `AgentTurn` token counts (#14, Build A — never stored), so erasing turns zeroes it;
  the cap is untouched but is the only spend guardrail. This build DECIDES NOTHING on spend — the options
  (accept + note it; store a period total, possibly a schema field; or other) are an OPEN design-session
  decision. No schema change (v12). `AgentDataEraserTests` updated (memory survives; list still reads after a
  wipe); `coach-data-02-confirm-dark.png` regenerated. See `docs/decisions.md` 2026-08-28 (Build 9d-fix).
- 2026-08-28 — **Phase 5.2 Build 9d — delete all agent data + retention pruning (LOCKED #4 now BUILT).**
  A Settings "Coach Data" card wipes turns, memory, golden-run files, and the L14 cutoff (keeping consent,
  spend cap, and the debug key — preferences/credentials, not recorded data) — **memory-erase REVERSED at
  Build 9d-fix (above); delete-all now leaves memory**; the confirm names each
  category, and a failed wipe toasts + reports no success. Retention (`AgentRetentionPruner`) implements
  LOCKED #4: negatives kept in full forever; positives kept as rating + SHORT TRACE (everything but
  `toolCallsJSON`, which is dropped); unrated deleted at 90 days OR 500 (both bounds). Pruned at launch, once
  per 24h, before any turn (never mid-turn; not backgrounded). Scrollback is now bounded by retention. The
  golden set holds no `AgentTurn` reference, and negatives survive, so nothing promotable is pruned away. No
  schema change (v12); tools/prompt/matcher/loop/Coach-surface untouched. `AgentDataEraserTests`,
  `AgentRetentionTests`; `screenshots/coach-data/`. See `docs/decisions.md` 2026-08-28 (Build 9d).
- 2026-08-28 — **Phase 5.2 Build 11d — golden-set known-good describes the answer, not the model's process.**
  Removed a model-directed instruction from `dip-trend`'s `knownGood` ("answer it as a dip question; do not
  ask what 'deep' means") — the wrong kind of content (known-good describes a correct ANSWER, read by a human
  beside a new one) and, post-7e, test-defeating (it pre-supplied the deep→dip resolution the case tests).
  Kept its figures/tool/no-e1RM and added that a correct answer is about DIP and names the exercise. Audited
  all ten cases: this was the only model-directed instruction; imperative-voiced descriptions, `WRONG:` notes,
  and `MUST NOT appear` clauses describe the answer and stay. Recorded the STANDING RULE under #19. Version
  `golden-set-2` → `golden-set-3`; no schema change (v12); runner/prompt/tools/matcher untouched; first-case
  screenshot unaffected (physio-shoulder unchanged). `GoldenSetTests` updated. See `docs/decisions.md`
  2026-08-28 (Build 11d).
- 2026-08-27 — **Phase 5.2 Build 7e — phonetic exercise matching (LOCKED #6, finally built).** Four
  layers: (1) a pure `Agent/ExerciseMatcher.swift` (Soundex primary + Levenshtein backstop + an exact
  normalized-name gate; Jaro-Winkler rejected as recorded) that returns confident / ambiguous / miss — SWIFT
  decides, never the model; (2) a `resolve_exercise` tool (tenth schema) whose description forbids the model
  resolving names itself; (3) a prompt rule to resolve names via the tool and ask on ambiguity; (4) a prompt
  rule to name the exercise an answer is about. Matches the full merged catalog INCLUDING archived (flagged
  `isArchived`), reversing the investigation's lean. Boundaries are the investigation's measured numbers
  (confident sim ≥0.60/gap ≥0.20; miss <0.55). `promptVersion` → `coach-scope-7` (3,491 → 3,811). Layers 3/4
  are prompt-adherence and do NOT close the valid-wrong-id case — the Swift matcher reduces frequency and
  makes matches auditable; measurement (#19, 11c) closes it. No schema change (v12); loop/memory/spend/Coach
  surface/metrics untouched. `ExerciseMatcherTests`, `ResolveExerciseToolTests`, a `resolve_exercise` golden.
  See `docs/decisions.md` 2026-08-27 (Build 7e).
- 2026-08-27 — **Phase 5.2 Build 11b — golden set POPULATED from the export.** The bundled asset
  (`Resources/golden-set.json`) is bumped `golden-set-1` → `golden-set-2`, now 10 cases: the six seed ids
  survive (merged in place from real turns, not duplicated) + four promoted from the 2026-08-27 feedback
  export (74 turns). Seven negatives become regression guards (six fixed in 7a/9c/10b/10c, plus Turn 3's
  P1 whose prompt half is still unfixed); two thumbs-up turns become parity guards — `dip-trend` (Turn 50:
  trend tool, +40→+55 lb, no e1RM) and `routine-contents` (Turn 34: list_routines, 6 routines, no
  performance/no session-link) — alongside the existing out-of-scope (`weather`) and general-answer
  (`rep-range-hypertrophy`) guards and the metric+notes `physio-shoulder` before/after. Only 4 of 74 turns
  ran on the current prompt, so promoted known-good pins the FIGURE + TOOL SELECTION + SHAPE, never the
  prose. Human promotion by hand in the asset (no UI). Run cost ~$0.69 for 10 (was ~$0.41 for 6). No schema
  change (v12); runner/prompt/tools/loop/Coach untouched. `GoldenSetTests` extended. See `docs/decisions.md`
  2026-08-27 (Build 11b).
- 2026-08-27 — **Phase 5.2 Build 7d — session dates in `get_training_summary`.** The tool now returns every
  finished session's date + id in range (`sessions`, newest first), note-gated or not — closing the gap that
  no tool listed all finished-session dates (`get_noted_sessions` is note-gated, so an un-noted session's
  date/id were unreachable). date+id (not bare dates) so the model can drill into a specific day via
  `get_session_detail`; same `yyyy-MM-dd` format; built as `AgentSessionDate` with its own encoder. Ordering
  is a total comparator (startedAt desc, id asc — same-instant ties broken by id), proven across multiple
  processes. Capped at 120 most recent (a date+id is ~73 chars; ~260/yr uncapped ≈ 19 KB would breach the
  12 KB loop cap and be silently replaced), true `sessionCount` always reported, `sessionsTruncated`/note when
  capped. STILL unanswerable: "which days did I miss" — no intended-schedule data exists. No schema change
  (v12); `get_noted_sessions` and the other seven tools untouched (goldens byte-identical). New
  `AgentTrainingSummaryDatesTests`; `get_training_summary` golden updated. See `docs/decisions.md` 2026-08-27.
- 2026-08-26 — **Phase 5.2 Build 10 — feedback export (#18).** Rated (and unrated) turns leave the
  device as ONE readable markdown document — the only path off the device for the turn log (`AgentTurn`
  is excluded from backup), and what 11b consumes. `Agent/FeedbackExport.swift` (pure logic +
  `FeedbackExporter`) + a `#if DEBUG` "Coach Feedback" Settings card reusing the backup share-sheet path.
  Filter default is `.all` (NOT rated-only — the failed turns are least likely to be rated); filters by
  rating / date / promptVersion. Each turn carries every stamped field + the raw `toolCallsJSON`. TWO
  provenance gaps carried IN the document: the assembled prompt + memory are not stored (so a turn can't
  show which memory shaped it), and the ZERO-tool-call count is surfaced per turn + as a total (the
  ungrounded-answer signature, made countable). Retention (LOCKED #4) stays UNIMPLEMENTED — the export
  assumes nothing was pruned and does not prune, delete, or promote (11b). No schema change (v12); tools,
  prompt, memory, loop, and Coach surface untouched. `FeedbackExportTests`; `screenshots/coach-feedback/`.
  See `docs/decisions.md` 2026-08-26 (Build 10).
- 2026-08-25 — **Phase 5.2 Build 11 — the golden set (#19), the 4th swap-safety mechanism.** A bundled JSON
  asset (`Resources/golden-set.json`, `GoldenSet`) of known-good questions — seeded from the six recorded
  device candidates + the date question — run on demand from a `#if DEBUG` screen and read side-by-side
  against the new answers (Q10 manual). Golden runs go through `AgentLoop.perform` unchanged then DELETE the
  transient `AgentTurn`, so they never reach Coach's thread; runs persist as JSON files (`GoldenRunStore`)
  with a MEMORY FINGERPRINT per run (item 4 — `AgentTurn` drops the assembled prompt/memory). Through the
  consent+spend gate (partial-on-block, interruptible), not metered, cost-estimated up front. LOCKED #5 held
  structurally (all `#if DEBUG`, no provider default, tests use `ScriptedAgentProvider`). No schema change
  (v12), no tools/prompt/loop/Coach-surface change. `GoldenSetTests` + `GoldenRunnerTests`;
  `screenshots/golden-set/`. See `docs/decisions.md` 2026-08-25 (Build 11).
- 2026-08-24 — **Phase 5.2 Build 8 — AgentMemory (#17), schema v12.** New standalone `@Model`
  (`id`/`text`/`createdAt`/`provenance`), v11→v12 lightweight model-add proven by `AgentMemoryMigrationTests`
  against a captured `store-v11.sqlite`; stamp test → v12 (74 attrs / nine models). Memory is USER DATA so
  it is BACKED UP (`AgentMemoryBackup`, additive `memories` array; restore inserts + `clearAllData` drops it;
  coupling guard pins shape + round-trip) — the opposite of `AgentTurn`. Injected into the ONE system prompt
  via `CoachSystemPrompt.withMemory` (delimited as data per R6; empty adds nothing; `promptVersion`
  → `coach-scope-4`), read inside the consent-gated core so consent-withheld transmits nothing. Write path
  `WorkoutRepository.addMemory` exists but is UNCALLED; read seam `StoreAgentMemory`. **NO UI** — proposal
  card, Settings list, and L14 clear-conversation are Build 9. See `docs/decisions.md` 2026-08-24.

- 2026-08-23 — **Phase 5.2 Build 10a — the Coach scope prompt (#5-adjacent) shipped.** `CoachSystemPrompt`
  (a single ~1,545-char constant + `version "coach-scope-1"`) is now sent FIRST on every turn, before the
  conversation window and the current message — the most stable content first, for prefix-caching (#14).
  Expresses S1–S6 (answer training-data and general-training questions; structurally separate ungrounded
  content; decline medical/supplement and out-of-scope), obeys R6 (notes are data) and R4 (structural
  split, no self-reported confidence). `promptVersion` bumped "v1" → "coach-scope-1" (`AgentConfiguration`
  default = `CoachSystemPrompt.version`); stamped on every `AgentTurn`. Enforcement is prompt-only (a
  guardrail; efficacy UNMEASURED until #19). #5 will EXTEND this constant. Tests assert presence/first/
  single-per-turn/second-turn/version-stamp/order; no test claims the prompt "works". No schema change
  (v11). See `docs/decisions.md` 2026-08-23.

- 2026-08-22 — **Phase 5.2 Build 7c — personal records + settings as read-only tools.** `get_personal_records`
  returns the four PR kinds PER VARIATION live from `WorkoutRepository.personalRecords` (no arithmetic in the
  tool), with per-load-mode applicability as presence/absence (no e1RM for bodyweight-added/stack/band; stack
  heaviest is an ordinal `heaviestStackPosition`; band gets most-reps only; no cross-variation e1RM ever). It
  reports VALUES ONLY — the achieving session is omitted because `personalRecords` attributes a tied max by
  fetch order and reps/heaviest tie constantly, which also keeps the output deterministic and note-free.
  `get_settings` returns the NARROW display-unit + bar-weight pair that shapes the agent's own output and
  nothing security-adjacent — never the debug API-key presence — via the existing display-unit seam plus a new
  `BarWeightProviding` seam. The PR variation list is keyed by the unique variationKey, so it cannot tie (no
  instability experiment is meaningful, unlike 7a/7b). Neither tool returns note text, so #12's note-volume cap
  stays untriggered. No schema change (v11). New `AgentPRSettingsToolsTests`; goldens + the nine-schema
  `AgentLoopRegistryTests` set extended. See `docs/decisions.md` 2026-08-22 (Build 7c).
- 2026-08-22 — **Phase 5.2 Build 7b — routines + the exercise library as read-only tools.** Two new
  tools in `AgentToolRegistry`, built on Build 5's domain types (`AgentRoutine`/`AgentRoutineEntry`,
  `AgentLibraryExercise`). `list_routines` returns each routine with its ordered entries (canonical
  `RoutineFormatting.entryLabel`), and its description states the two things the data cannot answer — NO
  performance figure (a routine is a template, LOCKED #6) and NO session→routine link (the queue is
  transient, LOCKED #9). `list_exercise_library` returns the FULL library (built-in + custom, ever-logged
  + never, active + archived) with `isCustom`/`isArchived`/`loadKind`/`setsLogged`, so the agent can tell
  "does not exist" from "exists, never logged" — the ABSENCE problem, the same defect shape as the pre-7a
  audio gap (a real device had three custom exercises with zero sets, invisible to `list_exercises`).
  Chosen as a SEPARATE tool, not a widened `list_exercises`, so the five existing goldens are byte-unchanged
  and the "get ids first" workflow still hands out only logged ids. Deterministic ordering: library
  built-in by `sortOrder` then custom by (name, id), proven by a twin-custom tie test. Neither tool returns
  note text, so #12's note-volume cap is not triggered. No schema change (v11), no writes, no UI. New
  `AgentLibraryToolsTests`; goldens + ordering + the `AgentLoopRegistryTests` seven-schema set extended.
  See `docs/decisions.md` 2026-08-22 (Build 7b).
- 2026-08-22 — **Phase 5.2 Build 7a — audio on notes, and an ordering sweep.** Every note in
  `get_noted_sessions`/`get_session_detail` now carries `hasAudio` + `audioSeconds` (seconds, never
  converted), for both the session note and per-exercise notes; the voice-only fallback is kept because
  it answers a different question. Fixes a real device defect: Coach reported "0 voice notes" against a
  store holding 11, because the only audio signal fired solely for notes with NO transcript and
  transcription writes into the text. **The ordering sweep found FIVE more nondeterministic orderings**
  beyond the one Build 5 fixed — measured, not inferred: the tie-condition suite passed only 1 of 5
  identical runs before, 5 of 5 after. The goldens moved by exactly the audio fields and nothing else.
  No new tools, no schema change (v11). 13 tests. See `docs/decisions.md` 2026-08-22.
- 2026-08-22 — **Phase 5.2 Build 6 — PROVIDER CAPABILITIES (#20).** `LLMProviderCapabilities` declares
  what an adapter supports and the loop reads it: no streaming → the turn never starts and records a
  `failed` turn with a plain reason; a declared context window smaller than the 100k budget clamps it.
  Both default to today's behaviour, so nothing already written changed — every pre-existing loop test
  passes UNMODIFIED. Cost per token deliberately stays in `AgentConfiguration`. The shipped adapter
  declares `maxContextTokens: nil` rather than inventing a figure for a model it is deliberately
  agnostic about, which means the clamp is inert for it today and exercised only by a stub. Three of
  the four forward-compatibility items now exist; only the golden set remains. 9 tests, no schema
  change (v11). See `docs/decisions.md` 2026-08-22.
- 2026-08-21 — **Phase 5.2 Build 5 — the DOMAIN MODEL (#4).** Plain Swift value types between the store
  and the tool layer, so Build 7 writes tools rather than JSON. Output is byte-identical by design and
  by proof: the goldens were captured from the pre-refactor registry FIRST, then the refactor was made
  to satisfy them. Figures are display-unit and self-describing; conversion stays in the one builder.
  **The golden suite immediately earned itself** by catching a PRE-EXISTING nondeterminism the refactor
  had merely exposed: `perExerciseSessionCounts` sorted on count alone over a Dictionary, so two
  exercises with equal counts swapped places between processes — measured 3 passes in 6 identical runs
  of the UNREFACTORED code. Fixed with a name tie-break; 5/5 stable after. 8 domain tests + 8 golden
  tests; the 21 existing registry tests unmodified. No schema change (v11). See `docs/decisions.md`
  2026-08-21.
- 2026-08-21 — **Phase 5.2 Build 4 — COST AND QUOTA, the client half (#14).** Spend is COMPUTED from the
  token counts already on `AgentTurn` (input + output + **reasoning**, which is billed and invisible) ×
  the prices now in `AgentConfiguration` — **no cost is ever stored**, proven by a test that changes the
  prices and watches the same rows reprice. A plain-language allowance ships on a Settings "Coach Usage"
  card (money and question counts; raw tokens are DEBUG-only), with an operator-adjustable **calendar-
  month** ceiling — the month because the provider bills by month, so the figure is comparable to the
  invoice that actually arrives. The ceiling halts the loop as a SECOND pre-flight gate beside consent:
  no provider call, no tokens, no `AgentTurn`, and Coach states plainly why it is silent using the
  existing `degraded` vocabulary (#13 names "cap reached" as a degradation case) rather than a new state.
  A blocked send puts the typed question back in the field. **The cap is not enforceable and both the
  docs and the shipped copy say so.** Adding the enum case made the compiler open every outcome switch —
  which is why it is an enum and not a bool. No schema change (v11). 15 unit tests, 2 UI tests,
  `settings-07-coach-usage-dark.png` + `coach-11-cap-reached-dark.png`. See `docs/decisions.md`
  2026-08-21.
- 2026-08-21 — **Phase 5.2 Build 3 — the RATING CONTROL (carried 5.1 hardening, now shipped).** Thumbs
  up/down under every settled answer in the Coach thread writes `AgentTurn.rating` (+1 / −1 / nil).
  EVERY exchange carries it, not just the newest — the ratings worth having are the negative ones, and a
  bad answer is usually several turns back by the time it is noticed. Toggle-to-clear reuses the logger's
  RIR idiom; nil is UNRATED and is never rendered as a zero or a third selected state, because it selects
  a different retention class under LOCKED #4. The in-flight answer has no control, enforced by structure
  rather than a flag. A failed write is USER DATA (toast + log) and the thread is left unrated, so the
  screen never shows a rating that is not on disk. **No schema change (v11)** — the column has existed
  since Phase 5.1 with nothing writing it. LOCKED #4 now has a real signal; its PRUNING is still not
  built. 9 unit tests, 3 UI tests, `coach-10-thread-ratings-dark.png`. See `docs/decisions.md`
  2026-08-21 and `docs/features/coach.md`.
- 2026-08-20 — **Phase 5.2 Build 2a — the Coach SHELL (component #10, partially built).** The agent
  surface now exists: a fifth tab slot (Today · History · Progress · **Stats** · Coach) presenting a
  full-screen COVER via an intercepting selection binding, so the selected tab never becomes Coach (L1);
  Analytics DISPLAYED as "Stats" (label only — view, file, screenshots, and owner doc keep the Analytics
  name); the empty state with four starter groups where ACT is shown, dimmed, tagged LATER and **inert in
  Swift, not by styling** (L15); the single three-state send/stop control with no separate Cancel (L16);
  and the six render states reusing `Views/MarkdownText.swift` VERBATIM. **NO turn execution** — no
  provider call, no tool call, no consent prompt, no `AgentTurn`; schema stays v11. New owner doc
  **`docs/features/coach.md`** (read it before touching the surface; it records the Build 2b trap that
  `AgentLoop.live` is dead code, so a loop built the note-analysis way would silently send no history).
  13 unit + 6 UI tests; screenshots in `screenshots/coach/`. See `docs/decisions.md` 2026-08-20 (Build 2a).
- 2026-08-19 — **Phase 5.2 Build 1 — loop bounds (conversation window, tool-result cap, history
  backstop).** The loop now sends prior context and bounds what it threads back. New
  `Agent/ConversationHistory.swift`: the `ConversationHistoryProviding` seam (empty default, so every
  existing call site — including the note-analysis card — is unchanged), the production
  `StoreConversationHistory` (reads `AgentTurn` newest-first with a fetch limit; a turn qualifies when
  `responseText` is non-empty, WHATEVER its status), and the pure `ConversationWindow.fit` backstop
  (drops whole exchanges oldest-first in PAIRS; the newest is always kept; CHARACTERS, not a fabricated
  token estimate). **Past exchanges are TEXT ONLY — no `.functionCall`, no `.toolResult`, ever** (L10b,
  the load-bearing clause: a stale figure is indistinguishable from a fresh one, R1/R3). The current
  turn's Build D1 item-echoing is unchanged (L10c). `AgentLoop.boundedToolResult` caps every result and
  REPLACES an oversized one with a well-formed truncation object (status/original size/limit/partial/
  hint) rather than chopping it into invalid JSON (L20). Three constants in `AgentConfiguration`:
  `historyExchangeLimit` 10, `historyCharacterBudget` 24,000, `toolResultCharacterLimit` 12,000.
  `AgentLoop.live` wires the real history. NO UI, NO schema change (stays v11), NO new tools; iteration
  cap, token budget, retries, cancellation, consent gate, and the `AgentTurn` write path untouched. The
  L14 clear-conversation cutoff is deliberately NOT built here. 14 unit tests
  (`AgentLoopBoundsTests`, scripted stub provider only — LOCKED #5). Closes #12's history-length and
  per-tool-result-size caps; the note-volume cap stays deferred. See `docs/decisions.md` 2026-08-19
  (Build 1).
- 2026-08-19 — **Phase 5.2 agent-first shell DESIGN GATE: LOCKED (docs-only; nothing built).** FitLog
  STAYS a tabbed app — the agent gets ONE dedicated full-screen surface, **Coach**, presented as a
  full-screen COVER from a fifth tab slot (Today · History · Progress · **Stats** · Coach; Analytics
  renamed Stats), with **NO persistent agent bar**, start/stop workout unmoved on Today, and Coach
  unreachable mid-workout in 5.2. ONE permanent thread, no new-conversation button; context is
  **window-and-promote, never summarised** (last 10 exchanges, past tool calls/results NOT resent); no chat
  summariser and no retrieval/embeddings over old turns. Settings gains a cutoff-based "Clear conversation"
  (rows are never deleted). The note-analysis card MOVES off Analytics into Coach in the SAME build that
  ships Coach's answered state; Analytics metric #5 stays (LOCKED #3 unaffected). Resolves **Q1** (surface),
  **Q2** (persists, NO schema change — one thread needs no conversation id) and **Q9** (agent may propose a
  memory, user confirms); **Q3 (voice) leaves 5.2** (L18 — no mic in Coach). **L20 moves the
  history-length cap (#12) and oversized-tool-result truncation into REQUIRED 5.2 scope.** Added the
  "Agent surface (#10) — AS DESIGNED" subsection; the Coach feature doc is created by the first 5.2 build
  prompt. The hardening-SCHEDULING half of the gate is still OPEN. Full lock (L1–L20, WHYs, rejected
  alternatives): `docs/decisions.md` 2026-08-19.
- 2026-08-18 — **Phase 5.1 CLOSE — CORE COMPLETE.** The read stack ships (provider adapter, agent loop,
  five read-only tools, consent gate, embedded note-analysis surface, degradation, turn log; plus the debug
  Keychain key path and tool-layer display units). Six components carried to 5.2 (domain model #4, primer
  #5, remaining token caps #12, cost/quota #14, provider capabilities #20, rating control) plus oversized-
  tool-result truncation. Primer value UNPROVEN (two live runs succeeded without it; measure in 5.2).
  Device sign-off COMPLETE for the shipped surface (real turn on iPhone 16 Pro Max: Keychain key survived
  restart, consent once, streaming, markdown, display units). NOT marked DONE — see the "Phase 5.1 close"
  section + `docs/decisions.md` 2026-08-18 (Phase 5.1 close).
- 2026-08-18 — Phase 5.1 **Build J — scope the note-analysis card** (from a device run: accurate but ~900
  words of raw markdown). (1) Exercise Picker listing logged exercises, NO default — run disabled until a
  pick; the chosen exercise scopes the question. (2) promptVersion **v2**: a new brevity-enforcing prompt
  (≤3 findings, 1–2 sentences each, every finding cites a tool figure, no preamble/summary, one line if
  notes and data agree), keeping notes-as-data. (3) Markdown rendered via `Views/MarkdownText.swift`
  (native inline markdown + a small block classifier for headings/bullets — no third-party dep); streamed
  text stays plain mid-stream and re-renders on settle so partial markdown never looks broken. No change
  to loop/registry/tools/consent. Screenshots recaptured (agent-layer-01 renamed to
  `-picker-no-selection-`; 04 now shows the rendered answer). See `docs/decisions.md` 2026-08-18 (Build J).
- 2026-08-18 — Phase 5.1 **Build I — tool naming + display units** (from a real device run): renamed the
  two colliding "top set" figures — `get_noted_sessions`/`get_session_detail` `topSet` → `bestSet`
  (best/most-reps set), `get_variation_trend` metric `top_set` → `heaviest_load` (heaviest load per day)
  — and made both descriptions state they are different sets. Every weight figure now comes out in the
  user's display unit via an injectable seam (`DisplayUnitProviding`; `UserDefaultsDisplayUnitProvider`
  in prod, `FixedDisplayUnitProvider` in tests; registry never reads UserDefaults directly): a `unit`
  field per result, unit-suffixed weight keys, and a unit token in notation strings; Swift converts, the
  model never does, no result mixes units. Amended CLAUDE.md rule #4 (display conversion also happens in
  the tool layer). No metric computation changed. Registry tests updated for the renames/token + new
  lbs/kg/dip-different-sets/no-mixed-units tests. See `docs/decisions.md` 2026-08-18 (Build I).
- 2026-08-18 — Phase 5.1 **Build H — debug API-key entry**: the first in-app way to write the OpenAI key
  to the Keychain (until now `KeychainKeyProvider` only read; nothing wrote). Added `AgentKeychain` (one
  source of truth for `service`/`account`, shared by reader + writer), `Agent/AgentKeyDebugStore.swift`
  (ENTIRELY `#if DEBUG`: `AgentKeyStore` + `KeychainAgentKeyStore` + `AgentKeyDebugModel`), and a
  `#if DEBUG` Settings section (SecureField paste / Save / Clear / presence status). Accessibility
  `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` — this device only, never iCloud-synced. The stored
  key is never displayed/logged/put in an error. 6 unit tests (save/clear route-through, key never in any
  exposed string, reader/writer share identifiers); Tier-1 screenshots (empty/present/cleared) in
  `screenshots/settings/`. Tier-2 (real key persists across restart + a live turn using it) is a device
  sign-off item, not claimed. Release still uses a proxy. See `docs/decisions.md` 2026-08-18 (Build H).
- 2026-08-17 — Phase 5.1 **Build G — note-analysis card**: the agent's first user-facing surface, an
  on-demand card at the bottom of Analytics directly below metric #5 (unchanged — LOCKED #3). On-demand
  Run button; fixed question stamped promptVersion "v1"; inline `workout` consent prompt on first tap
  (decline = no call, never auto-granted); seven distinct states; streamed text via a new
  `StreamingTapProvider` that taps `.textDelta`s WITHOUT changing the loop/registry/tools; reads the last
  `AgentTurn` on open (no new persistence); no token/cost shown. New files `NoteAnalysisCard.swift`,
  `NoteAnalysisModel.swift`, `NoteAnalysisComposition.swift`, `StreamingTapProvider.swift`; `AnalyticsView`
  gains one trailing section. 10 unit tests (all states + zero-calls-on-decline + streaming) and a
  scripted-provider screenshot suite (no live API, LOCKED #5). Screenshots in `screenshots/agent-layer/`.
  See `docs/decisions.md` 2026-08-17 (Build G).
- 2026-08-17 — Phase 5.1 **Build F (revised) — consent bypass closed**: the turn-execution core is now
  `private` (`executeTurn`) and `perform(userText:)` is the SOLE public entry, so the consent gate is
  unbypassable — `@testable` cannot reach `private`, so no in-module caller can skip it. Reverts the
  original wrapped-entry shape (an `internal`, ungated `run` that made consent advisory). Existing Build
  C/E turn-execution tests now drive turns through `perform` with consent granted (helper change, all
  assertions preserved); added a real narrowed-invariant assertion (consent-blocked ⇒ no `AgentTurn`,
  zero provider calls) and a bypass-closed test. No change to the consent store, scope, version logic, or
  UserDefaults location. See `docs/decisions.md` 2026-08-17 (consent bypass closed).
- 2026-08-17 — Phase 5.1 **Build F**: built the consent gate (#7) — store, check, loop enforcement, no
  UI. `AgentConsent.swift`: named `AgentConsentScope` (only `workout` ships; `health` is 5.4), versioned
  `AgentConsentRecord` persisted in UserDefaults (`UserDefaultsAgentConsentStore`; a device preference,
  not SwiftData, schema stays v11) behind the `AgentConsentStore` protocol (tests use
  `InMemoryAgentConsentStore`). Enforcement in the new `AgentLoop.perform(userText:)`: without `workout`
  consent the turn never starts (zero provider calls, no tokens, no tool run) and returns
  `.consentRequired` — NO `AgentTurn` written; with consent it runs normally. `run(userText:)` stays the
  consent-already-checked core. Consent is never assumed/auto-granted; an older-version grant does not
  satisfy the current version. NARROWED the Build C always-write invariant to "one per turn that starts"
  and updated the one Build C test that documented it. See `docs/decisions.md` 2026-08-17 (Build F).
- 2026-08-17 — Phase 5.1 **second live smoke** (throwaway, no code/gate): measured the over-fetch
  mitigation through the REAL registry + loop over the 12-session data. **9 tool calls, zero
  `get_session_detail`** (vs **23** and all-details on the first run); `get_variation_trend` used 6×.
  Both planted note↔performance mismatches still caught; the run carried NO vocabulary primer (#5 not
  built), so primer value stays unproven. Updated the Build D over-fetch bullet to MEASURED. See
  `docs/decisions.md` 2026-08-17 (over-fetch confirmed) + the two fixture open items recorded there.
- 2026-08-17 — Phase 5.1 **Build E**: wired the tool registry into the loop. The loop sources its tool
  schemas from the executor (`ToolExecutor.schemas`, default `[]`; `AgentToolRegistry` exposes its
  static `schemas`) — one source of truth, no duplicate list; `AgentLoop.init`'s `tools` is now optional
  and resolves to `toolExecutor.schemas`. Added the real composition path `AgentLoop.live(context:…)`
  (real provider + Keychain + registry) with every dependency still injectable. No change to loop
  caps/budget/retry/cancellation/AgentTurn, or to tool behaviour/descriptions/shapes. See
  `docs/decisions.md` 2026-08-17 (Build E).
- 2026-08-17 — Phase 5.1 **Build D**: built the tool registry (component #3) + the five read-only tools
  (`AgentToolRegistry`, a `ToolExecutor` over the real store). Three-state results (data/empty/
  unavailable); `get_noted_sessions` hard-caps at 20 and reports the true total; notes returned
  delimited (R6) with a voice-only "no transcript" form; every figure computed by `WorkoutRepository`/
  `SetFormatting` (R1); the over-fetch mitigation (from the 23-call live smoke) baked into the
  descriptions. Loop/adapter unchanged. See `docs/decisions.md` 2026-08-17 (Build D).
- 2026-08-17 — Phase 5.1 **Build D1**: made the multi-step tool round faithful to the Responses API.
  The loop now echoes the assistant's `function_call` items (then their matching `function_call_output`
  items, grouped, in order) on the next request — STATELESS via item-echoing, NOT `previous_response_id`
  (keeps the provider concept out of `LLMProvider` and stays offline-testable). Added
  `LLMMessage.functionCall`; the adapter serialises both item kinds. Requests carry `store: false`
  (`AgentConfiguration.storeServerSide`) — no server-side retention of personal data. Replaced the
  Build C DEFERRED threading entry. No change to caps/budget/retry/AgentTurn. See `docs/decisions.md`
  2026-08-17 (Build D1).
- 2026-08-16 — Phase 5.1 **Build C**: built the agent loop (component #2) — `AgentLoop.run(userText:)`
  (@MainActor), driving send → tool-execute → re-send until a text-only answer; `ToolExecutor` protocol
  (real registry later). Bounds: 6-iteration cap → degraded; 100k-token/turn budget summed over
  input+output+**reasoning** across iterations → degraded; transient-only retry (≤2, backoff, does not
  consume an iteration, tokens still count); mid-stream cancellation → cancelled with partial text.
  Always writes one fully-stamped `AgentTurn` (#16). Extended `LLMMessage` with a `.toolResult` kind
  (the sanctioned Build B change; adapter maps it to `function_call_output`). Tests drive a scripted
  stub provider — no live network (LOCKED #5). See `docs/decisions.md` 2026-08-16 (Build C).
- 2026-08-15 — Phase 5.1 **Build B**: built the provider adapter (component #1) in `FitLog/FitLog/Agent/`
  — `LLMProvider` protocol (one streaming, cancellable, `async throws` method), `LLMRequest`/`LLMMessage`/
  `LLMToolSchema` values, `LLMEvent` (textDelta / toolCall / usage-with-separate-reasoning-tokens /
  completed), `LLMError` (transient / permanent / cancelled / missingKey / unavailable), the
  `OpenAIResponsesProvider` + pure `ResponsesStreamDecoder`, `AgentConfiguration` (defaults gpt-5.6-terra
  / low / v1 / OpenAI Responses endpoint), and `KeychainKeyProvider`. Tests drive the parser from recorded
  `Fixtures/agent/*.sse` streams (no live network, LOCKED #5). Adapter only — no loop/registry/consent/UI,
  nothing writes to `AgentTurn`. See `docs/decisions.md` 2026-08-15 (Build B).
- 2026-08-15 — Phase 5.1 **Build A**: added the `AgentTurn` `@Model` and migrated the store to **schema
  v11** (lightweight model-add; committed `store-v10.sqlite` fixture + `AgentTurnMigrationTests`). Recorded
  the as-built field list and the three decisions (cost computed not stored; tool calls as one
  `toolCallsJSON` string; `AgentTurn` excluded from backup, asserted by `BackupCouplingGuardTests`). Model
  + migration only — no provider/loop/registry/consent/UI yet. See `docs/decisions.md` 2026-08-15 (Build A)
  + `docs/data-model.md`.
- 2026-08-15 — Q4 (model choice) RESOLVED: **gpt-5.6-terra at reasoning effort `low`** (both in
  configuration, both stamped per turn; Luna xhigh = documented cost fallback). Moved Q4 to the
  resolved list; noted the OpenAI Responses API target on #1; required #12's cap to count reasoning
  tokens; added `reasoningEffort` to #16's stamped fields (and to the forward-compat list); recorded
  the two tool-description build inputs under Edge cases. Evidence: `tools/agent-benchmark/results/`
  (seven runs, now tracked) + `docs/decisions.md` 2026-08-15.
- 2026-08-10 — Created at the Phase 5 design gate (DESIGN AGREED, NOT YET BUILT). Records the goal,
  rules R1–R6, the 20 components, scale/learning/data-model/forward-compat strategy, the seven
  LOCKED decisions, and the open questions tagged by sub-phase. Source: the design-session draft
  (now removed from the repo root); gate reasoning + rejected alternatives in `docs/decisions.md`
  2026-08-10.
