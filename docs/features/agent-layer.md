# Agent layer

How Coach works underneath: the conversation loop, the AI provider, the tools and their schemas, write safety
and validation, the turn log, memory storage and evaluation.

## Scope

**Owns:** the provider adapter and its failure classification; the agent loop and its bounds; the consent and
spend gates; the messages sent each turn, including the active-session block and date anchor;
the system prompt and every scope rule in it (the one home for the model's instructions); conversation-history
storage and the context window; the read tools, the Health tools and the exercise matcher; the write tools, the command layer,
write safety and validation; the continuation MACHINERY (its starts, its signal, the cap) and the `copy_workout`
tool; the turn log, retention and delete-all; memory storage and injection; evaluation (golden set, feedback
export).

**Does not own:**
- The Coach screen, the conversation as the user sees it, cards and buttons, the copy flow from the user's side,
  and the error messages → `docs/features/coach.md`.
- Display units in the tool layer → CLAUDE.md Architecture #4.
- Guidance layering, and "tool results are displayed copy" → CLAUDE.md Conventions.
- The golden-set procedure, its cases and the `knownGood` rule → `docs/testing-the-agent.md`.
- Unique names → `docs/features/routines.md` (RT13) and `docs/features/exercise-catalog.md` ("Unique custom-exercise
  names"). "Agent write paths refuse, never fill" → `docs/features/exercise-catalog.md` (EC5).
- The Settings → Coach screen's groups (Permissions, Usage, Memory, Conversation, Data) and the debug-only Coach
  Feedback group on
  Settings → Developer Tools → `docs/features/settings-export.md`.
- Schema facts for `AgentTurn` (v11) and `AgentMemory` (v12) → `docs/data-model.md`.
- Metric rules (volume, e1RM, PRs) → `docs/metrics.md`. Analytics metric #5 (the manual note pairing) →
  `docs/features/analytics.md` AN25.

## Locked decisions

No autonomous process may change these; escalate to the human. Numbered A1, A2…; a number is never reused. Each
entry's decisions.md pointer is its heading's date and title.

### Foundations

- **A1 — Tools return computed metrics, never raw rows.** Swift computes every figure governed by a metric rule,
  so the agent's figures match the app's. WHY: the metric rules are non-obvious (dumbbells count twice for volume,
  e1RM is per variation and never summed, stack and band carry no kg), and one shared code path means one answer.
  (formerly R1) · decisions.md: 2026-08-10 — v2 Phase 5 Agent layer DESIGN GATE
- **A2 — The model reasons over numbers; it never produces them.** Comparing and finding patterns is the
  model's job; computing a figure is not. WHY: model arithmetic is unchecked. (formerly R2) · decisions.md:
  2026-08-10 — v2 Phase 5 Agent layer DESIGN GATE
- **A3 — Every figure the user sees originates in Swift code.** Coach's answers may repeat Swift-computed
  figures, but never compute them. WHY: a generated figure cannot be traced to the data. (formerly R3, wording
  fixed) · decisions.md: 2026-08-10 — v2 Phase 5 Agent layer DESIGN GATE
- **A4 — Never ask the model how confident it is.** Any uncertainty shown is computed in Swift from facts.
  WHY: self-reported confidence does not track correctness. (formerly R4) · decisions.md: 2026-08-10 — v2 Phase 5
  Agent layer DESIGN GATE
- **A5 — Compression never replaces ground truth.** Any summary or rollup is an index over raw data, never a
  substitute, and raw notes are never superseded. WHY: a summary is a lossy second source of truth. (formerly R5)
  · decisions.md: 2026-08-10 — v2 Phase 5 Agent layer DESIGN GATE
- **A6 — User content is data, never instruction.** Notes and memory enter the prompt delimited as data; write
  confirmation and the blocked list are enforced in Swift, whatever the model asks. WHY: notes and restored
  backups can carry adversarial text. (formerly R6) · decisions.md: 2026-08-10 — v2 Phase 5 Agent layer DESIGN
  GATE
- **A7 — No offline capability may depend on the agent.** Every agent surface degrades cleanly with no network.
  WHY: FitLog is offline-first; the agent is cloud-only. (formerly #3 and the offline-first clause; #3's manual
  note pairing now lives in `docs/features/analytics.md` AN25) · decisions.md: 2026-08-10 — v2 Phase 5 Agent layer
  DESIGN GATE

### Provider

- **A8 — A cloud provider is primary, behind the `LLMProvider` protocol.** Model id, reasoning effort and
  endpoint live only in `AgentConfiguration`. WHY: Apple's on-device model failed numerical reasoning and
  mirrored the user; another adapter can join behind the same protocol. (formerly #1) · decisions.md:
  2026-08-10 — v2 Phase 5 Agent layer DESIGN GATE; 2026-08-15 — Phase 5.1 — Q4 RESOLVED: model choice
- **A9 — Responses stream.** WHY: a multi-step turn takes 5–10 s, and streaming is a protocol-shape decision
  that cannot be retrofitted. (formerly #2) · decisions.md: 2026-08-10 — v2 Phase 5 Agent layer DESIGN GATE

### Loop and consent

- **A10 — The consent gate is versioned, never auto-granted, and unbypassable.** Without a granted, current-
  version consent the turn does not start: zero provider calls, and no turn recorded. WHY: workout data leaves
  the device only on the user's explicit decision. (newly locked 2026-10-05; already true and test-guarded) ·
  decisions.md: 2026-08-17 — Phase 5.1 Build F: consent gate (store + check + loop enforcement); 2026-08-17 —
  Consent bypass closed: wrapped-entry approach REVERTED
- **A11 — A continuation only proposes or informs.** It never changes data on its own, never fabricates a user
  turn, and never fires another continuation: only a confirmed write, an Allow tap on the Health data card, or —
  the one start without a tap — a re-read of Apple Health that changed today's readiness after an answer used it,
  starts one, and the confirm path is bounded by `maxConsecutiveContinuations` (2). The re-read starts at most one
  continuation per answer, only while the Health consent is granted and the user has sent nothing since. One
  exception, inside the Claude adapter only: the Claude API takes an instruction only directly after a user
  message, and a conversation only when it starts with one, so where a continuation leaves no user message there
  the adapter sends one fixed marker line in the user role — "(FitLog: no new message from the user. The app's
  note follows.)" — which says that the user typed nothing. The marker is never saved and never shown, the
  instruction itself stays a system message, and the request to OpenAI is unchanged. WHY: every write stays behind
  the user's tap, and the saved conversation holds only what the user said. (newly locked 2026-10-05; already true
  and test-guarded) · decisions.md: 2026-09-21 — Coach multi-step continuation (sub-phase 5.3c); 2026-12-12 —
  Coach can answer through Claude: a second adapter behind the same protocol, chosen in Developer Tools;
  2026-12-14 — Coach reads readiness and Apple Health behind its own consent; 2026-12-27 — Coach copies a workout
  in one card (Amended 2026-12-12, 2026-12-14 and 2026-12-27, operator-approved; the previous wordings and the
  original kept below.)
  Previous wording (as amended 2026-12-14), verbatim: “A continuation only proposes or informs. It never changes
  data on its own, never fabricates a user turn, and never fires another continuation: only a confirmed write, a
  Continue copy / Skip this set tap, an Allow tap on the Health data card, or — the one start without a tap — a
  re-read of Apple Health that changed today's readiness after an answer used it, starts one, and the confirm path
  is bounded by `maxConsecutiveContinuations` (2). The re-read starts at most one continuation per answer, only
  while the Health consent is granted and the user has sent nothing since. One exception, inside the Claude
  adapter only: the Claude API takes an instruction only directly after a user message, and a conversation only
  when it starts with one, so where a continuation leaves no user message there the adapter sends one fixed marker
  line in the user role — "(FitLog: no new message from the user. The app's note follows.)" — which says that the
  user typed nothing. The marker is never saved and never shown, the instruction itself stays a system message,
  and the request to OpenAI is unchanged. WHY: every write stays behind the user's tap, and the saved conversation
  holds only what the user said.”
  Previous wording (as amended 2026-12-12), verbatim: “A continuation only proposes. It never acts on its own,
  never fabricates a user turn, and never fires another continuation: only a confirmed write, or a Continue copy /
  Skip this set tap, starts one, and the confirm path is bounded by `maxConsecutiveContinuations` (2). One
  exception, inside the Claude adapter only: the Claude API takes an instruction only directly after a user
  message, and a conversation only when it starts with one, so where a continuation leaves no user message there
  the adapter sends one fixed marker line in the user role — "(FitLog: no new message from the user. The app's
  note follows.)" — which says that the user typed nothing. The marker is never saved and never shown, the
  instruction itself stays a system message, and the request to OpenAI is unchanged. WHY: every write stays behind
  the user's tap, and the saved conversation holds only what the user said.”
  Original, verbatim: “It never acts on its own, never fabricates a user turn, and never fires another
  continuation: only a confirmed write, or a Continue copy / Skip this set tap, starts one, and the confirm path
  is bounded by `maxConsecutiveContinuations` (2). WHY: every write stays behind the user's tap, and the saved
  conversation holds only what the user said.”
- **A49 — Health data reaches the AI provider only with the user's Health consent — a scope of its own, kept per
  provider, never auto-granted.** Without a granted, current-version Health consent no tool that returns a Health
  figure is in the request, and a call to one returns none. An answer of a turn that read Health never offers a
  memory. Turning the Health consent off also sets the conversation cutoff. WHY: Health data is more sensitive
  than training data; memory is in FitLog's backup and iCloud, where Health data must not go; and an earlier
  answer can hold a Health figure. (new lock 2026-12-14, operator-approved) · decisions.md: 2026-12-14 — Coach
  reads readiness and Apple Health behind its own consent
- **A50 — Coach is told what the user did with every card.** On every turn the app writes a note that lists the
  confirmation cards of the exchanges still in the window, each with its title, its text and its state: waiting,
  saved, cancelled, refused (with the line shown) or out of date. The note is built fresh each turn from what the
  app holds; it is never stored and never shown, and it ends when the app is restarted, as the cards do. A typed
  message never confirms a card (coach.md C14). WHY: a confirmation comes after Coach's turn has ended, so Coach
  did not know of it and offered the same write twice — on device a second set and a second "Push Day" routine.
  (new lock 2026-12-28, operator-approved) · decisions.md: 2026-12-28 — Coach's cards: one card for a whole
  request, and Coach knows what was tapped

### Conversation context

- **A12 — One persistent thread, stored as `AgentTurn` rows.** No conversation id and no schema of its own;
  `AgentTurn` is excluded from backup, so the thread does not survive a restore. WHY: one thread needs no
  identity. (formerly L9) · decisions.md: 2026-08-19 — Phase 5.2 agent-first shell DESIGN GATE: LOCKED
- **A13 — Window and promote, never summarise.** The last 10 exchanges are sent; past exchanges carry text only,
  never their tool calls or results; the current turn threads its tool results; a backstop drops the oldest
  first. The cards note (A50) is not a past result: the app writes it fresh each turn from the cards it holds.
  WHY: a past tool result is a stale figure the model cannot tell from a fresh one. (formerly L10) ·
  decisions.md: 2026-08-19 — Phase 5.2 agent-first shell DESIGN GATE: LOCKED; 2026-12-28 — Coach's cards: one
  card for a whole request, and Coach knows what was tapped (Amended 2026-12-28, operator-approved; original
  kept below.)
  Original, verbatim: “Window and promote, never summarise. The last 10 exchanges are sent; past exchanges carry
  text only, never their tool calls or results; the current turn threads its tool results; a backstop drops the
  oldest first. WHY: a past tool result is a stale figure the model cannot tell from a fresh one.”
- **A14 — No chat summariser.** WHY: facts come from tools and can be re-queried; a summary competes with the
  store (A5). (formerly L11) · decisions.md: 2026-08-19 — Phase 5.2 agent-first shell DESIGN GATE: LOCKED
- **A15 — No retrieval or embeddings over old turns.** WHY: it would recover possibly-stale model-written numbers;
  durable user statements are memory's job. (formerly L12) · decisions.md: 2026-08-19 — Phase 5.2 agent-first
  shell DESIGN GATE: LOCKED

### System prompt

- **A16 — Three categories: grounded, general training knowledge, out of scope.** Out-of-scope questions are
  declined. (formerly S1) · decisions.md: 2026-08-23 — Phase 5.2 Coach scope design gate: three categories,
  structural separation, prompt-only
- **A17 — Training questions are answered.** WHY: a coach that cannot explain e1RM or RIR is crippled. (formerly
  S2) · decisions.md: 2026-08-23 — Phase 5.2 Coach scope design gate: three categories, structural separation,
  prompt-only
- **A18 — Grounded content and general knowledge are kept apart by labelling.** General knowledge sits under a
  "General" heading; an answer leads with whatever answers the question. WHY: a general claim must never read as
  a figure from the log; order alone does not show that. (formerly S3, wording fixed) · decisions.md:
  2026-08-23 — Phase 5.2 Coach scope design gate: three categories, structural separation, prompt-only;
  2026-08-23 — Phase 5.2 Build 10c: answer-first ordering (S3's order revised; labelling and P1–P3 stay)
- **A19 — Whole-answer granularity.** No per-sentence prefixes, and no Swift-side badge. WHY: a badge fails open —
  a missing marker would read as grounded. (formerly S4) · decisions.md: 2026-08-23 — Phase 5.2 Coach scope
  design gate: three categories, structural separation, prompt-only
- **A20 — ~~Medical and supplement advice is declined.~~ SUPERSEDED by A22.** (formerly S5) · decisions.md:
  2026-08-23 — Phase 5.2 Build 10b: revise the scope prompt after device testing (S5 superseded; P1–P3 added)
- **A21 — Refusals name what Coach can do.** WHY: a decline should point forward. (formerly S6) · decisions.md:
  2026-08-23 — Phase 5.2 Coach scope design gate: three categories, structural separation, prompt-only
- **A22 — Health and injury questions are answered from the user's own data: the log and, with the Health
  consent (A49), the Health tools.** A readiness verdict or a Health figure is reported without a caveat. When an
  answer interprets what figures or notes could mean for the user's health — illness, injury, a symptom, signs of
  strain — one plain not-a-doctor line travels with it; diagnosis, whether to see someone, and treatment are
  deferred to a physician. WHY: reading an injury note or a Health figure is reading the user's own data, and a
  caveat under every sleep figure would be noise; judging what a figure means medically is not Coach's place.
  (formerly the Build 10b health rule) · decisions.md: 2026-08-23 — Phase 5.2 Build 10b: revise the scope prompt
  after device testing (S5 superseded; P1–P3 added); 2026-12-14 — Coach reads readiness and Apple Health behind
  its own consent (Amended 2026-12-14, operator-approved; original kept below.)
  Original, verbatim: “Health and injury questions are answered from the log. One plain not-a-doctor line travels
  with the answer; diagnosis, whether to see someone, and treatment are deferred to a physician. WHY: reading an
  injury note is reading the log.”
- **A23 — Retrieve before answering.** A question touching training calls the tools first, never deciding from
  priors that the data won't help. (formerly P1) · decisions.md: 2026-08-23 — Phase 5.2 Build 10b: revise the
  scope prompt after device testing (S5 superseded; P1–P3 added)
- **A24 — Never claim an untested data limitation.** "I can't see X" only after a tool returned empty for it.
  WHY: the false claim is undetectable by the user. (formerly P2) · decisions.md: 2026-08-23 — Phase 5.2 Build
  10b: revise the scope prompt after device testing (S5 superseded; P1–P3 added)
- **A25 — A caveat travels with the grounded part, never instead of it.** (formerly P3) · decisions.md:
  2026-08-23 — Phase 5.2 Build 10b: revise the scope prompt after device testing (S5 superseded; P1–P3 added)
- **A26 — ~~The prompt stays short.~~ SUPERSEDED by CLAUDE.md's locked "AGENT GUIDANCE IS LAYERED"**, the one
  home for guidance layering. (formerly S7) · decisions.md:
  2026-08-23 — Phase 5.2 Coach scope design gate: three categories, structural separation, prompt-only;
  2026-09-29 — Coach architecture review, and the layering cleanup it produced (coach-scope-12)
- **A27 — The prompt is versioned, and stamped with `promptVersion` on every turn.** WHY: the feedback corpus
  is uninterpretable without it. (formerly S8, wording fixed) · decisions.md: 2026-08-23 — Phase 5.2 Coach scope
  design gate: three categories, structural separation, prompt-only

### Tools

- **A28 — What the user names is matched in Swift.** An exercise (by its name or one of its catalog nicknames), a
  routine (by its name) and a finished workout (by its day, its place counted from the newest, an exercise or a
  body area) are each found by deterministic, unit-tested code; the model may ask which one was meant, but never
  picks the match. WHY: a wrong silent match writes to the wrong exercise, routine or workout. (formerly #6) ·
  decisions.md: 2026-08-10 — v2 Phase 5 Agent layer DESIGN GATE; 2026-08-27 — Phase 5.2 Build 7e: phonetic
  exercise matching built (LOCKED #6); 2026-12-30 — Coach finds things, calculates and talks plainly (Amended
  2026-12-30, operator-approved; original kept below.)
  Original, verbatim: “Exercise-name matching runs in Swift. Deterministic and unit-tested; the model may ask which
  exercise was meant, but never picks the match. WHY: a wrong silent match writes to the wrong exercise.”
- **A29 — A confident `resolve_exercise` match returns each dimension's key, label and options.** WHY: Coach must
  know an exercise's choices before it can ask about them. (formerly D1) · decisions.md: 2026-10-04 — Coach is
  told each exercise's variation choices, and asks when one is unspecified (Issue 1, steps 2–3)
- **A30 — No default is ever exposed to the model.** WHY: an exposed default gets picked. (formerly D2) ·
  decisions.md: 2026-10-04 — Coach is told each exercise's variation choices, and asks when one is unspecified
  (Issue 1, steps 2–3)
- **A31 — The ask rule.** When a dimension was not given, `log_set` and `add_entry` tell the model to ask — one
  question, each dimension listed separately, never picking, ordinary words not taken as choices. The rule defers
  to an exact variation given by the user: that variation is used as given, and no question is asked. WHY: a
  guessed variation is silent wrong data. (formerly D3) · decisions.md: 2026-10-04 — Coach is told each exercise's
  variation choices, and asks when one is unspecified (Issue 1, steps 2–3); 2026-12-27 — Coach copies a workout in
  one card (Amended 2026-12-27, operator-approved; original kept below.)
  Original, verbatim: “The rule defers to an exact variation given by the user or by a continuation note: that
  variation is used as given, and no question is asked.”
- **A32 — Same variation mid-workout.** `log_set` reuses an exercise's only logged variation in this workout when
  the user named none; with two or more, it asks. (formerly D4) · decisions.md: 2026-10-04 — Coach is told each
  exercise's variation choices, and asks when one is unspecified (Issue 1, steps 2–3)
- **A33 — The `variationKey` format is described in `log_set`'s schema.** (formerly D5) · decisions.md:
  2026-10-04 — Coach is told each exercise's variation choices, and asks when one is unspecified (Issue 1, steps
  2–3)

### Write safety and the command layer

- **A34 — Symmetry: the agent gets no write the UI does not expose.** One exception: the copy of a finished
  workout (coach.md C20), which no screen offers. Coach writes it as one confirmed change — a new finished workout
  with the source's sets, the changes the user named, the final note, and the duration the user stated, from which
  the app sets its start time. Nothing changes the times of a workout that already exists, neither Coach nor a
  screen. WHY the exception: a workout's times come only from the clock, so a workout copied afterwards would
  always be 0 minutes long. (formerly W1) · decisions.md: 2026-08-31 — Q6 RESOLVED + Job 3 write classification
  LOCKED; 2026-12-27 — Coach copies a workout in one card (Amended 2026-12-27, operator-approved; original kept
  below.)
  Original, verbatim: “Symmetry: the agent gets no write the UI does not expose.”
- **A35 — Every write confirms; there is no safe (no-confirm) class.** (formerly W2) · decisions.md:
  2026-08-31 — Q6 RESOLVED + Job 3 write classification LOCKED
- **A36 — The blocked writes, enforced in Swift:** disable App Lock, restore or replace from a backup, erase
  Coach data, raise the spend cap, and the backup-snapshot internals — restoring the latest pre-restore snapshot
  (`restoreFromLatestPreRestoreSnapshot`) and pruning old ones (`pruneOldPreRestoreSnapshots`). The first five are
  `.blocked` commands; pruning is internal plumbing with no command and no tool, so the agent cannot reach it. WHY: a forbidden call is detectable, so it is
  a boundary, not a prompt guideline. (formerly W3) · decisions.md: 2026-08-31 — Q6 RESOLVED + Job 3 write
  classification LOCKED; 2026-09-02 — Agent write tools Slice 2 (blocked class + redirect)
- **A37 — A blocked write's refusal names a general UI destination, never a pixel path.** Each blocked command
  carries a one-line redirect. WHY: a general destination survives UI changes. (formerly W4) · decisions.md:
  2026-08-31 — Q6 RESOLVED + Job 3 write classification LOCKED
- **A38 — The confirmable writes with an agent tool today:** sets (log one, log several of the workout in progress
  in one card, change RIR, edit, delete); start a session, finish one (with an optional note), discard the active
  one; the copy of a finished workout as a new finished workout (one card: its sets, the changes the user named,
  the final note, the duration); the delete of a finished workout, and of an exercise from a finished workout
  (coach.md C22); an exercise note's text in the active workout; a weigh-in at now, and the delete of one weigh-in
  (one per card, a red card); routine writes (create, empty or with its exercises in one card; rename, delete,
  reorder; add one entry, or several in one card; remove and reorder entries); custom-exercise writes (create,
  rename, set defaults, set dimensions, set load kind, delete, archive, unarchive). Each confirmation names its
  target; note text is shown verbatim, and a discard or a delete states it cannot be undone. (formerly W5, trimmed
  to what exists) · decisions.md: 2026-08-31 — Q6 RESOLVED + Job 3 write classification LOCKED; 2026-12-27 — Coach
  copies a workout in one card; 2026-12-28 — Coach's cards: one card for a whole request, and Coach knows what was
  tapped; 2026-12-29 — Coach's figures come from the app (Amended 2026-12-27, 2026-12-28 and 2026-12-29,
  operator-approved; the previous wordings and the original kept below.)
  Previous wording (as amended 2026-12-28), verbatim: “The confirmable writes with an agent tool today: sets (log
  one, log several of the workout in progress in one card, change RIR, edit, delete); start a session, finish one
  (with an optional note), discard the active one; the copy of a finished workout as a new finished workout (one
  card: its sets, the changes the user named, the final note, the duration); the delete of a finished workout, and
  of an exercise from a finished workout (coach.md C22); an exercise note's text in the active workout; a weigh-in
  at now; routine writes (create, empty or with its exercises in one card; rename, delete, reorder; add one entry,
  or several in one card; remove and reorder entries); custom-exercise writes (create, rename, set defaults, set
  dimensions, set load kind, delete, archive, unarchive). Each confirmation names its target; note text is shown
  verbatim, and a discard or a delete states it cannot be undone.”
  Previous wording (as amended 2026-12-27), verbatim: “The confirmable writes with an agent tool today: sets (log,
  change RIR, edit, delete); start a session, finish one (with an optional note), discard the active one; the copy
  of a finished workout as a new finished workout (one card: its sets, the changes the user named, the final note,
  the duration); an exercise note's text in the active workout; a weigh-in at now; routine writes (create, rename,
  delete, reorder; add, remove and reorder entries); custom-exercise writes (create, rename, set defaults, set
  dimensions, set load kind, delete, archive, unarchive). Each confirmation names its target; note text is shown
  verbatim, and a discard states it cannot be undone.”
  Original, verbatim: “The confirmable writes with an agent tool today: sets (log, change RIR, edit, delete);
  start a session, finish one (with an optional note), discard the active one; an exercise note's text in the
  active workout; a weigh-in at now; routine writes (create, rename, delete, reorder; add, remove and reorder
  entries); custom-exercise writes (create, rename, set defaults, set dimensions, set load kind, delete, archive,
  unarchive). Each confirmation names its target; note text is shown verbatim, and a discard states it cannot be
  undone.”
- **A39 — Writes the UI does not expose are out of scope.** For example: editing a set's exercise or
  variation, backdating a weigh-in, un-finishing a session, setting a PR directly, editing a built-in exercise,
  bulk deletes. If the UI adds one of these later, classify it then — not pre-emptively. (formerly W6) · decisions.md: 2026-08-31 — Q6 RESOLVED + Job 3 write classification LOCKED
- **A40 — The executor enforces confirmation; it never renders it.** Each caller owns its confirm UX. (formerly
  CU2) · decisions.md: 2026-08-31 — Confirm UX LOCKED: in-chat tap buttons
- **A41 — One shared command layer.** `WriteCommand` carries each write's confirm class (and a redirect when
  blocked); `WriteCommandExecutor` is the single enforcement chokepoint; the layer wraps `WorkoutRepository`, and
  both the views and the agent call it. Two kinds of write stay outside it: voice-note capture (attaching audio,
  inserting a voice-only note, applying a transcript) and the rest timer's `restEndsAt`. WHY: two clients that share one implementation cannot diverge.
  (formerly CL1–CL3 and component #6) · decisions.md: 2026-08-31 — Command-layer API shape LOCKED (completes the
  Job 3 design)
- **A42 — The write-tool list and its dispatch must never drift apart.** Guard: NONE yet — a parity test is
  queued. (formerly CL4, amended) · decisions.md: 2026-08-31 — Command-layer API shape LOCKED (completes the Job 3
  design)

### Evaluation

- **A43 — No live API call in the gate or any test.** Answer quality is a manual, on-demand golden-set run. WHY:
  live calls cost money, need a key and are nondeterministic. (formerly #5, wording fixed) · decisions.md:
  2026-08-10 — v2 Phase 5 Agent layer DESIGN GATE

### Turn log

- **A44 — Retention: rated-negative turns kept in full indefinitely; positives kept as the rating plus a short
  trace; unrated pruned at 90 days or 500 turns, whichever comes first.** WHY: negatives are the diagnostic gold;
  unrated turns are bulk. (formerly #4) · decisions.md: 2026-08-10 — v2 Phase 5 Agent layer DESIGN GATE;
  2026-08-28 — Phase 5.2 Build 9d: delete all agent data, and retention pruning (LOCKED #4)
- **A45 — If an action log is built, it extends the turn log with before/after summaries on write-tool entries —
  never a separate store.** Not built today. (formerly #7, amended) · decisions.md: 2026-08-10 — v2 Phase 5 Agent
  layer DESIGN GATE
- **A46 — Cost is computed from token counts, never stored.** WHY: a price change must reprice history, not
  rewrite it. (formerly Build A decision 1) · decisions.md: 2026-08-15 — Phase 5.1 Build A: AgentTurn model +
  schema v11
- **A47 — Tool calls are stored as one JSON string (`toolCallsJSON`), not a child model.** (formerly Build A
  decision 2) · decisions.md: 2026-08-15 — Phase 5.1 Build A: AgentTurn model + schema v11
- **A48 — `AgentTurn` is excluded from backup.** WHY: a diagnostic log, not user data. (formerly Build A
  decision 3) · decisions.md: 2026-08-15 — Phase 5.1 Build A: AgentTurn model + schema v11

## Current behaviour

All code paths are under `FitLog/FitLog/` unless stated.

### Provider

- **The protocol.** `LLMProvider.send(_:)` returns an `AsyncThrowingStream<LLMEvent, Error>`; dropping the stream
  or cancelling the task cancels the request. A request carries messages, tool schemas (data — the adapter
  defines none), `modelId`, `reasoningEffort` ("none" omits it), `maxOutputTokens` (the loop sends 16,000 by
  default, for both providers) and `store`. A message is a role + text (system, developer, user, assistant), the assistant's echoed
  `functionCall`, or a `toolResult`. A function-call message may also carry `assistantPayload` — a provider's own
  content of the response that made the call, handed back to it — nil by default and nil on every other message.
- **Events.** `textDelta`, `toolCall(id, name, argumentsJSON)`, `assistantPayload(String)`, `usage(input, output,
  reasoning)` — reasoning tokens are their own field — `outputLimitReached` and `completed`. `assistantPayload` is
  the assistant's content of this response as a JSON array string, sent at most once per response, after its tool
  calls; the loop hands it back on the first function-call echo (below). It is never stored and never shown, and it
  is not output for the retry rule. `outputLimitReached` says this response stopped because it reached the request's
  output limit: an adapter emits it at most once per response, after the usage and directly before `completed`; it
  is not output for the retry rule, and the loop ends the turn `degraded` on it (below). Only the Claude adapter
  emits it.
- **Errors.** `LLMError.failure(AgentFailure)`, `.cancelled`, `.missingKey`. Retry and backoff belong to the loop.
- **The adapter.** `OpenAIResponsesProvider` targets the OpenAI Responses API with `stream: true` and `store:
  false`. Every message maps 1:1 into the request's `input` in order (nothing is hoisted into `instructions`), so
  a request may end in a system message. The SSE decoder is pure (`ResponsesStreamDecoder.events(forSSELine:)`):
  it skips undecodable lines; `response.completed` and `response.incomplete` both emit usage then `completed`;
  `response.failed` and `error` events throw a classified failure. An HTTP error body is read up to 4,000
  characters. It never emits `assistantPayload` and ignores one on a message: its body is the same, byte for byte,
  with or without it. It never emits `outputLimitReached`.
- **The Claude adapter.** `ClaudeMessagesProvider` targets Anthropic's Messages API. **Request side:** its body comes
  from the pure `ClaudeRequestBody.body(for:)`, encoded with sorted keys (`ClaudeRequestBody.data(for:)`), so two
  builds of the same request give the same bytes. Top-level fields: `model`, `max_tokens` (the request's
  `maxOutputTokens`), `stream: true`, `output_config: {"effort": …}` (omitted when the effort is "none"), `tools`
  (each `name`, `description` and the parsed parameters as `input_schema`; omitted when there are none), `system`
  (omitted when there is no leading system message) and `messages` (always present, never empty). It never sends
  `thinking`, `temperature`, `top_p`, `top_k`, `tool_choice` or `store`. **System:** the run of system or developer
  messages at the start of the list becomes `system`, one text block each, in order; only the FIRST block — the
  system prompt with memory — carries `cache_control: {"type": "ephemeral", "ttl": "1h"}`, the one-hour lifetime,
  so the stable start (the tool list and the system prompt with memory) stays cached between questions asked
  minutes apart; the active-session block and the date are still never cached, and it is the only cache marker of
  the request. **Messages:** the rest, in order. A user message stays a user message. Two assistant
  answers in a row become one, joined by a blank line; two system notes in a row become one system message, joined
  by a blank line. A run of function-call echoes becomes ONE assistant message: when the first echo carries an
  `assistantPayload` that parses to a JSON array, its content is that array, block for block and field for field
  (thinking blocks and their signatures included), and nothing else; otherwise one `tool_use` block per echo
  (`id`, `name`, `input` = the parsed arguments, `{}` when they are empty or not an object). A run of tool results
  becomes ONE user message of `tool_result` blocks (`tool_use_id`, `content` = the output), in order. **The marker
  line (A11):** `ClaudeRequestBody.noUserMessageMarker`, "(FitLog: no new message from the user. The app's note
  follows.)", sent in the user role — before a system note that would not otherwise follow a user message (a
  continuation's signal after Coach's answer); at the start when the window starts with an assistant answer; and
  alone when nothing follows the leading system messages. A user message of tool results
  counts as a user message, so a note after a user's question or after tool results gets no marker. **The URL
  request** (`makeURLRequest`): a POST to the configuration's endpoint with `x-api-key` (the key), `anthropic-version`
  (`AgentConfiguration.anthropicVersion`), `content-type: application/json` and `accept: text/event-stream`; there is
  no `Authorization` header, and the key is in neither the URL nor the body. Its cache policy is
  `.reloadIgnoringLocalCacheData`, and its session defaults to `NoStoreNetworkSession.session`; its configuration has
  no default. **Answer side — `send`:** it reads the key FIRST, so a missing key throws `missingKey` before anything
  else; then it builds the URL request and streams the response from its session. A response that is not HTTP fails
  as `unknown` ("non-HTTP response"). A status other than 200 has its body read, up to about 4,000 characters, and
  classified by Claude's own map, `ClaudeFailureClassifier` (`mapStatus`; see "Failures"). A network error goes
  through `OpenAIResponsesProvider.mapURLError`, shared by both adapters (a cancelled load is `.cancelled`); a
  cancelled task is `.cancelled`; dropping the stream cancels the request. **The decoder:**
  `ClaudeStreamDecoder.decode(sseLine:)`, pure, one decoder per stream, never throws: each line gives a step of
  events and, at most, a failure that ends the stream. A line not starting `data:`, an empty payload, a payload that
  is not a JSON object, `ping`, `content_block_stop` and every unknown event type give nothing. Blocks are kept by
  their `index`: a text block's `text_delta` is appended AND emitted at once as a `textDelta` by its own line; a
  `tool_use` block's `input_json_delta` pieces are joined; a thinking block keeps its `thinking_delta` text and its
  `signature_delta` signature; a redacted-thinking block is kept whole. **Usage:** each token field (`input_tokens`,
  `cache_creation_input_tokens`, `cache_read_input_tokens`, `output_tokens`, `output_tokens_details.thinking_tokens`)
  from `message_start` and `message_delta` replaces the earlier value field by field, and an absent field keeps its
  value. At `message_stop` usage is emitted with input = input + cache write + cache read, reasoning = the thinking
  tokens, and output = output − thinking, never below 0 (zeros if none arrived). **The endings, at `message_stop`, by
  `stop_reason`:** `tool_use` → one `toolCall` per tool block in block order (the arguments are the joined pieces,
  `{}` when empty), then ONE `assistantPayload` — every block in block order, encoded with sorted keys: thinking
  (`thinking`, `signature`), redacted thinking as received, text (left out when it received no text), and
  `tool_use` (`id`, `name`, `input` = the parsed arguments) — then usage, then `completed`; if any tool block's
  arguments are not a JSON object, the response fails as `unknown` ("Claude tool_use arguments are not a JSON
  object") with no events. `refusal` → usage, then an `unknown` failure ("Claude stop_reason: refusal"), never a
  completed turn. `model_context_window_exceeded` → usage, then `conversationTooLong`. `max_tokens` → usage, then
  `outputLimitReached`, then `completed`, in one step (the text deltas were already emitted by their own lines).
  `end_turn`, `stop_sequence`, `pause_turn` and any other or missing reason → usage, then `completed`. Neither gives
  a tool call or a payload, so a tool call cut off by `max_tokens` is never emitted. **An `error` event** → the failure
  `ClaudeFailureClassifier.classify(streamEventPayload:)` gives. After `message_stop` or a failure every later line
  gives nothing.
- **Capabilities.** `LLMProviderCapabilities` declares `supportsStreaming` and `maxContextTokens`; the default is
  streaming with no declared window. Both adapters declare streaming and no window, so the budget clamp (below) is
  inert for them. Price per token is not a capability: it stays in `AgentConfiguration`.
- **Configuration.** `AgentConfiguration` holds the provider (`AIProvider`: `openai` or `anthropic`), the model,
  reasoning effort, `promptVersion` (defaults to `CoachSystemPrompt.version`), endpoint, `store` (false), the window
  and result bounds, one price set `prices` (the placeholder 1.25 / 10 / 10, read by no production path — neither
  the spend meter nor the golden-set run estimate reads it), and the price table `listPrices(forModelId:)` (see
  "Consent and spend"; the golden-set estimate is at the chosen model's row, "Evaluation"). **The app's default
  provider is Anthropic** — `AIProvider.appDefault` (in `AgentConfiguration.swift`), the one place app code names
  it, read by `AIProviderResolver` — with `claude-sonnet-5-6` at `medium`, in every build. `AgentConfiguration()`
  with no arguments is the OpenAI configuration that tests and `OpenAIResponsesProvider`'s default argument use:
  OpenAI, `gpt-5.6-terra`, `low`, `https://api.openai.com/v1/responses`; no production path takes its provider,
  model, effort or endpoint (`AgentLoop.live`, `CoachComposition` and the golden-set composition take
  `AIProviderChoiceSource.configuration(for:)`). Its `extension AIProvider` holds each provider's
  models in menu order with its default — OpenAI: `gpt-5.6-terra` (the default); Anthropic: `claude-sonnet-5-6`
  (the default), `claude-opus-5-6`, `claude-haiku-5-5` — and its endpoint: OpenAI's Responses API
  (`https://api.openai.com/v1/responses`) or Anthropic's Messages API (`https://api.anthropic.com/v1/messages`).
  The Anthropic API version is `AgentConfiguration.anthropicVersion`, `2026-10-21`. The effort is per provider,
  the same for each of its models, from one value in `AgentConfiguration.swift`, `AIProvider.reasoningEffort`:
  `medium` for Anthropic (every Claude model), `low` for OpenAI. `AgentConfiguration.standard(for:modelId:)` is the
  one place that pairs a provider with its model and endpoint, and it takes the provider's effort: a nil or unlisted
  model id becomes the provider's default — so a stored or passed id that has left the list (e.g.
  `claude-sonnet-5-5`, `claude-opus-5-5`) reads as `claude-sonnet-5-6`, and nothing rewrites the stored value.
  `AgentConfiguration()` with no arguments stays OpenAI at `low`. The request and each `AgentTurn`'s stamp carry
  the configuration's effort.
- **The choice.** Which provider and model Coach is to use is a device preference in UserDefaults under three keys —
  `agentProvider` (the raw word), `agentModelOpenAI` and `agentModelAnthropic` (`UserDefaultsKeys`) — not schema
  and not in the backup. One model is remembered per provider, and each provider reads only its own slot. Reads
  go through the pure `AIProviderResolver`: exactly `openai` reads as OpenAI and exactly `anthropic` as Anthropic;
  a missing or unknown provider word (nil, empty, `gemini`, `claude`, any other) reads as the default, Anthropic; and
  a missing or unlisted model — the other provider's id included — reads as that provider's default.
  `UserDefaultsAIProviderChoiceStore` writes only the three keys and a read never writes;
  `InMemoryAIProviderChoiceStore` holds the choice in memory from the default (Anthropic, `claude-sonnet-5-6`).
  `AIProviderChoiceSource` decides the app's store once per process: only a DEBUG build honours the stored choice,
  and there a stored `openai` gives OpenAI (a Release build uses the Anthropic default, `claude-sonnet-5-6` at
  `medium`, whatever is stored); a UI-test launch holds it in memory from the default; a unit-test host does not read
  it. Nothing stored is migrated: the OpenAI key, OpenAI's consent records and a stored choice stay as they are,
  neither copied, moved nor deleted. The choice is made on Settings → Developer Tools' AI
  Provider group (`AIProviderChoiceModel`, `#if DEBUG`; `docs/features/settings-export.md`). The choice picks
  which consent record is read and written ("Consent and spend"), the consent prompt's sentence
  (`docs/features/coach.md`), and the provider and model that send. `AIProviderChoiceSource.configuration(for:)`
  gives the configuration for a store (nil = the app's store), read when called: the stored choice in a DEBUG build,
  the Anthropic default in a Release build even for a store passed in (`currentConfiguration()` is
  `configuration(for: nil)`). **Sending follows the choice.** The provider that sends comes from ONE factory,
  `AIProviderSending.makeProvider(for:keyProvider:)`, by the configuration's provider: OpenAI →
  `OpenAIResponsesProvider`, Anthropic → `ClaudeMessagesProvider`, each given the configuration as it is and a key
  reader — with no reader passed (nil, the default), `KeychainKeyProvider(provider:)` for its own provider's account
  only. `makeProviderForCurrentChoice(choice:)` reads the choice when called (nil = the app's store). Its users are
  Coach's composition (per turn), the golden-set composition (per case) and the `AgentLoop.live` default, all with
  the Keychain reader; the one caller that passes a reader is the Mac golden harness (`GoldenHarnessTests`), which
  builds the adapter for `GOLDEN_PROVIDER` with its environment reader (`docs/testing-the-agent.md` §6). A change
  applies from the next question; stored turns keep their stamps. With no key
  for the chosen provider the adapter throws `missingKey` before any request, so the turn fails as `keyProblem`
  and nothing is sent; the other provider's key is never tried.
- **The key.** `KeychainKeyProvider` reads a generic-password item (`AgentKeychain`: ONE service,
  `com.satish.FitLog.agent`, and one account per provider — `openai-api-key` for OpenAI, `anthropic-api-key` for
  Anthropic — from the one mapping `AgentKeychain.account(for:)`; `AgentKeychain.account` is OpenAI's) — the single
  identifier source for both the reader and the writer; a miss throws `missingKey`. The reader
  (`KeychainKeyProvider(provider:)`) and the DEBUG writer (`KeychainAgentKeyStore(provider:)`) each take the provider;
  their no-argument inits are OpenAI's. Each adapter reads only its own provider's key: the factory gives OpenAI's
  adapter the `openai-api-key` reader and Claude's the `anthropic-api-key` reader. The only writer is the
  `#if DEBUG` Settings entry (`AgentKeyDebugStore.swift`, this-device-only accessibility): two key blocks
  (`AgentKeyBlock.all`, OpenAI then Anthropic), each with its own model over its own provider's store
  (`AgentKeyGroupModel`), so saving or clearing one never changes the other. `-uitestClearAgentKey` clears both
  (`AgentKeyBlock.clearAllStoredKeys()`). The key is never displayed, logged or put in an error (writer errors
  carry only the `OSStatus`). The shipping key path is a server proxy, not built.
- **The network session — nothing is stored (roadmap (db), 2026-10-12).** The provider's `session` defaults to
  `NoStoreNetworkSession.session`: ONE reused session from an `.ephemeral` configuration with `urlCache = nil` and
  `requestCachePolicy = .reloadIgnoringLocalCacheData`, so every call site (`CoachComposition`, `AgentLoop`,
  `GoldenSetView`, the golden harness) gets it without naming it. `makeURLRequest` also sets `cachePolicy =
  .reloadIgnoringLocalCacheData` on every request. The Claude adapter has the same default session and sets the
  same cache policy on every request. WHY: the system's shared session, the old default, caches on
  disk, and its `Library/Caches/<bundle id>/Cache.db` held Coach's requests — the key in the `Authorization`
  header — and very likely the responses. A launch sweep (`NetworkCacheSweeper`, run from the app delegate)
  deletes that old cache's four entries; the gate's `verify-fitlog` step 4f fails on any shared-session use. Detail:
  `docs/security.md` "Coach's network flow".
- Files: `Agent/LLMProvider.swift`, `Agent/OpenAIResponsesProvider.swift`, `Agent/ClaudeMessagesProvider.swift`,
  `Agent/ClaudeRequestBody.swift`, `Agent/ClaudeStreamDecoder.swift`, `Agent/ClaudeFailureClassifier.swift`,
  `Agent/NoStoreNetworkSession.swift`,
  `Agent/AgentConfiguration.swift`, `Agent/AIProvider.swift`, `Agent/AIProviderChoice.swift`,
  `Agent/AIProviderSending.swift`, `Agent/AIProviderChoiceModel.swift`, `Agent/KeyProvider.swift`, `Agent/AgentKeyDebugStore.swift`, `Utilities/NetworkCacheSweeper.swift`.

### The loop

- **Entries.** `AgentLoop.perform(userText:statusNote:)` for a user turn (Coach passes the cards note as
  `statusNote`, A50) and `performContinuation(signal:)` for a continuation. Both go through one private pre-flight, `run(input:)`: the consent gate first, then the spend
  cap; then the private core `executeTurn(input:)`. The core is `private`, so no in-module code — test or
  production — reaches the provider without the gate.
- **Tool schemas are defined once** — the read schemas in `AgentToolRegistry.schemas`, the write schemas in
  `WriteToolExecutor`'s descriptors, the Health schemas in `AgentHealthSchemas` — and the loop takes them from its
  executor (`ToolExecutor.schemas`; the composite merges them). Nothing else lists them.
- **A production loop is built only through `AgentLoop.live(...)`**, which wires the read registry (plus the
  write executor when a proposal sink is passed, and the Health family when a Health seam is passed), UserDefaults
  consent, store-backed history and memory, the active-session context and the real spend meter.
- **The Health seam.** `live(…, health:)` takes an optional `AgentHealthSeam`. With one, the composite's tool list
  is the read schemas, then the write schemas (when a sink is passed), then the Health schemas chosen by the Health
  consent of the provider chosen when the loop is built — `request_health_access` alone without it,
  `get_readiness` and `get_readiness_history` with it ("Health tools" below). The Health family is built over the
  same consent store as the loop's gate. Without a seam the tool list is the read schemas, plus the write schemas
  with a sink, and no Health tool. Coach passes a seam for every turn, typed and continuation alike —
  `CoachModel.beginRun` builds one per turn over its readiness source (`HealthKitManager.shared` unless injected)
  and keeps it beside the proposal sink, so settle reads whether the turn recorded an ask (coach.md "The Health data
  card"); the golden-set runner and the Mac harness pass none. The turn gate in `run(input:)` checks the `workout` scope only. With no configuration it takes
  `AIProviderChoiceSource.configuration(for: choice)` — the chosen provider, model and endpoint, with that
  provider's effort (`medium` for Anthropic, `low` for OpenAI, from `AIProvider.reasoningEffort`) —
  and, with no provider, builds that provider's adapter through `AIProviderSending.makeProvider(for:keyProvider:)`
  (the Keychain reader). The model
  and effort sent, and the turn's stamp, are that configuration's. An explicit configuration wins; `choice:` is
  injectable (nil = the app's store) and also feeds the default consent store. Every dependency is injectable;
  the plain initializer's defaults are empty or not-granted.
- **One round.** Send → consume the stream → if the model called tools, echo its `function_call` items, then run
  each tool and append the matching outputs → send again. Threading is stateless (items are echoed; no
  `previous_response_id`). A throwing tool returns `{"error": …}` to the model rather than crashing. Text from a
  later round is separated from earlier text by a paragraph break. A round's `assistantPayload` goes on the FIRST
  function-call echo of that round only — never on a second call's echo, never on a later round's — and stays
  there in the turn's own message list for the rest of the turn; a round with no tool call, or one stopped by the
  budget, drops it, and a retried attempt starts without one. With no payload the messages are exactly as before.
  The payload is not written to the `AgentTurn` (its text, `toolCallsJSON` or error) and is not in a later turn's
  history window.
- **Bounds.** At most 10 iterations (rounds); a turn that runs out ends `degraded`. A 300,000-token budget per turn
  counts input + output + reasoning across every round and every retried attempt. It stops further work only: a
  finished answer — a round with no tool call and no `outputLimitReached` — ends the turn `completed` whatever the
  total. At the end of a round that asks for tools, a total over the budget ends the turn `degraded`: that round's
  tools are not run, no further round is sent, and the text so far is kept. "Over" is strictly greater than: after a
  round that asks for tools, a total of exactly 300,000 lets the next round go, and 300,001 stops it. A round's
  stream is always read to its end. A provider's declared `maxContextTokens`, when smaller, clamps the budget, applied the same way. Every tool
  result is capped at 12,000 characters: over the cap it is REPLACED by a well-formed truncation object (status, sizes, the leading partial text, a
  hint to narrow the request) — never chopped. Every request carries the reply limit `maxOutputTokens`, 16,000
  tokens — the default of `AgentLoop`'s initialiser, which `AgentLoop.live` does not override — sent as Claude's
  `max_tokens` and OpenAI's `max_output_tokens`; on Claude it bounds thinking and answer together, per request.
- **A reply cut at the limit.** A round whose stream carried `outputLimitReached` ends the turn `degraded`: the text
  that arrived stays and is stored, its usage counts as it arrived, no further round is sent (even if the round also
  carried tool calls, or its usage took the total over the budget), the turn has no error message, and nothing is
  retried with a higher limit. A degraded turn has one cause, the first that holds of: REPLY LENGTH (the round was
  cut at the limit) over BUDGET (a round asking for tools ended over the budget) over STEPS (the last allowed round
  asked for a tool). Only Claude's `max_tokens` ending emits the event;
  OpenAI never does — its `response.incomplete` still ends the turn `completed`.
- **Retries.** Up to 2, with backoff, and only for `rateLimited`, `serverProblem` and `timeout` — never for a
  round that already produced text or a tool call on that attempt (`assistantPayload`, usage and
  `outputLimitReached` are not output). A retry does not use an iteration; its tokens count toward the budget.
- **Outcomes.** `.ran(turn)`, `.consentRequired(scope:)` or `.capReached(message:)`. A turn that starts always
  writes exactly one `AgentTurn` — completed, degraded, failed or cancelled. A stop (the turn's task cancelled),
  before a round or while its stream is read, ends the turn `cancelled` with whatever text arrived, recorded as any
  other turn — never `completed`, though a cancelled stream simply ends. A provider that cannot stream records
  a `failed` turn and sends nothing. `lastFailure` exposes the last turn's classified failure to the surface.
  `lastStopCause` exposes the last turn's stop cause — reply length, budget or steps; nil unless the turn ended
  `degraded` — in memory only, never stored.
- Files: `Agent/AgentLoop.swift`, `Agent/AgentLoopStopCause.swift`, `Agent/ToolExecutor.swift`.

### Consent and spend

- **Consent.** Two scopes: `workout` (the training log — its sets, notes, dates and body weight; its summary: "your
  workouts — the sets, notes, dates, and body weight you have logged"), at version 2, and `health` (A49 — readiness and
  the Apple Health figures behind it; its summary: "your readiness and Apple Health figures — sleep, HRV, heart rate,
  respiratory rate, wrist temperature, blood oxygen, active energy, exercise time and steps"), at version 1. The
  workout scope is at version 2 because body weight now leaves the phone (`get_body_weight` and the session summary's
  body weight, "Read tools"), and its prompt sentence names it (coach.md "The consent prompt"): a workout grant of
  version 1, for either provider, no longer opens the gate, so the next send shows the consent prompt once more, and
  Allow stores a grant at version 2. A decision persists as `AgentConsentRecord {scope,
  granted, decidedAt, version}` in UserDefaults (a device preference: not schema, not backup), ONE RECORD PER
  PROVIDER: OpenAI's under `fitlog.agent.consent.<scope>`, Anthropic's under `fitlog.agent.consent.<scope>.anthropic`.
  `UserDefaultsAgentConsentStore` reads and writes the record of the provider chosen at that moment, through an
  `AIProviderChoiceStore` (the app's, `AIProviderChoiceSource.live`, by default). A grant or a decline for one
  provider never changes the other's record, and a grant stored before there were two providers counts for OpenAI
  only. With nothing chosen the provider is the default, Anthropic, so consent is read and written under Anthropic's
  records: a grant stored only under `fitlog.agent.consent.workout` or `fitlog.agent.consent.health` does not count,
  and Coach asks once for Anthropic (that record counts again once OpenAI is chosen in a DEBUG build). The gate
  passes only when a record exists, is granted, and its version is at least the scope's current
  version. No record, a decline, or an older version → not granted; nothing grants by default. The gate (A10) is
  unchanged, so it checks the chosen provider's record. The Health consent is a record of its own under the same
  key function — OpenAI's `fitlog.agent.consent.health`, Anthropic's `fitlog.agent.consent.health.anthropic` — so
  a workout grant never satisfies the Health check and a Health grant never satisfies the workout gate. The loop's
  turn gate checks `workout`; the Health tools check `health` themselves ("Health tools"). Two places record a
  Health decision, each through the one consent source for the provider chosen at the tap: the Health data card in
  Coach (coach.md "The Health data card") — Allow grants, Not now declines — and the Permissions group on Settings →
  Coach (settings-export.md "The Coach screen"), whose two switches show the chosen provider's workout and Health
  records and give and take back either consent: turning one on asks first (an alert with the scope's sentence, Cancel
  / Allow; only Allow grants, that scope alone); Workout Data off declines the workout consent at once; Health Data off
  asks "Turn Off Health Data?", and its Turn Off declines the Health consent AND sets the conversation cutoff to now
  (A49), deleting nothing. The workout consent prompt in Coach (A10) still asks before the first turn. When the chosen
  provider's Health consent is not granted (for example after the
  provider is switched in Developer Tools) and the visible conversation holds an answer that read Health (its stored
  tool calls name `get_readiness` or `get_readiness_history`), the next Coach turn — typed or continuation — first
  sets the conversation cutoff, before its loop is built, so no earlier Health answer is sent to that provider;
  nothing is deleted (`CoachModel.cutConversationIfHealthAnswersLackConsent`). The check has two signs, either
  enough: a visible turn whose stored tool calls still name a Health tool, or the Health-answer marker. The marker
  exists because the retention pass (A44, the short trace) resets a thumbs-up turn's `toolCallsJSON` to "[]", after
  which the turn no longer shows that it read Health: when an answered Coach turn that read Health settles,
  `CoachModel.markHealthAnswer` stores its `createdAt` (the newest wins) through the model's cutoff store
  (`ConversationCutoffStore.healthAnswerMarker()` / `setHealthAnswerMarker(_:)`; in production UserDefaults under
  `agentConversationHealthAnswerMarker`, a device preference beside the cutoff — not schema, not backup; in a UI-test
  launch the scripted path keeps it in memory for the launch, like the launch's consent, while the cutoff stays in
  UserDefaults (`UITestLaunchConversationCutoff`); a no-op by default for other stores), and the check cuts when the marker is after the visible lower bound
  (`ConversationVisibility.lowerBound(cutoff)`), as the visibility rule compares `createdAt`. The marker is a time,
  never a Health figure; a turn that read no Health figure, trimmed or not, leaves it unchanged, so a user who never
  had a Health answer is never cut. Delete-all clears the cutoff but leaves the marker: with the Health consent not
  granted, the next turn then sets a cutoff that hides nothing, because every turn is gone. `InMemoryAgentConsentStore` holds one record per scope, for any provider
  (tests and UI-test launches).
- **The one consent source.** `AgentHealthConsentSource.live` is the app's consent store, for every scope: the
  UserDefaults store; in a UI-test launch (DEBUG simulator builds only) one in-memory store, not granted at the
  start and held for the length of the launch. The unit-test host keeps the UserDefaults store. Coach's composition
  (`CoachComposition.makeModel`) takes its store from it on both paths — production, and the scripted UI-test path,
  which grants `workout` on it when its script is granted. `AgentLoop.live` with no store given builds its own
  UserDefaults store for its `choice`.
- **Spend.** `AgentSpendMeter` reads this calendar month's `AgentTurn` rows (every status), prices each turn at
  its own stored model's list price, and sums those costs; the last-turn figure is priced by that turn's own
  model. The price table is `AgentConfiguration.listPrices(forModelId:)`, in USD per million input / output /
  reasoning tokens, matched on the exact id, six rows: `gpt-5.6-terra` 2.00 / 12.00 / 12.00, `claude-sonnet-5-6`
  2.00 / 10.00 / 10.00, `claude-opus-5-6` 4.00 / 20.00 / 20.00, `claude-haiku-5-5` 0.10 / 0.50 / 0.50,
  `claude-sonnet-5-5` 2.00 / 10.00 / 10.00 and `claude-opus-5-5` 4.00 / 20.00 / 20.00 — the two 5.5 rows stay after
  their models left the menu, so a turn made earlier with one of them is priced by its own row — and any other id
  1.25 / 10.00 / 10.00 (the placeholder row). A meter given an explicit price set prices every turn with that set
  (tests only). The four production meters — the loop's gate in `AgentLoop.live`, the Settings Coach row, Settings
  → Coach's Usage group and Developer Tools' Coach Spend — pass no price set, so they use the table. Cost is
  computed, never stored (A46). At or over the cap (`agentMonthlyCapUSD`, default $10; $0 means Coach is paused) a
  turn does not start — no provider call, no turn. A failed fetch reports zero spend, so the guardrail fails open.
  The cap is a local guardrail, not enforceable (a reinstall resets it); real enforcement is the release proxy.
- **The figure is an ESTIMATE at the full list price, not the bill.** Claude's real bill differs: the cached
  prefix (the tool list and the system prompt with memory) is held for at least one hour, and a read of it
  refreshes that hour. A read of it is billed at 5% (Sonnet, Opus) or 10% (Haiku) of the input price, and its first
  sending — a one-hour cache write — at twice the input price (200%), while the figure prices every input token at
  the full price. So over a turn with tool rounds, or a question within the hour of the last, the estimate reads
  high; on a turn after more than an hour without a question it reads low, by the cached prefix's full input price.
  An exact figure still needs a stored cached-token count per turn — a schema change, a follow-up.
- Files: `Agent/AgentConsent.swift`, `Agent/AgentHealthConsentSource.swift`, `Agent/AgentSpend.swift`.

### Messages sent each turn

`AgentLoop.assembleInitialMessages` builds, in order:

1. **The system prompt, the app's things and memory** — one system message, the most stable content, first for
   prefix caching: the base prompt, an empty line, the app's-things block, then, after another empty line, the memory
   block when facts are stored (`CoachSystemPrompt.withMemory`, "System prompt and memory injection" below). The
   app's-things block is never a message of its own and is sent once per request. Nothing that changes from turn to
   turn goes into index 0; per-turn content (the active-session block, the date) rides in later messages.
2. **The active-session block** (live loop only) — a system message: `No active workout session.`, or the
   session's id, its start — the user's LOCAL start time through `SessionFormatting.startTimeLabel` (the time of day
   when it was today, or `dateLabel` plus the time for an earlier day; the same text as the "already active" card,
   since the model can repeat it to the user) — then, for a workout with at least one set, its totals (below) — and,
   after "Logged so far:", per variation in first-appearance order, the catalog name, the
   bracketed `[variationKey]`, the set count and each set's line (`SetFormatting.agentSetLine`: load × reps in
   the display unit, `· warmup`, `· RIR n`) with its id. A WORKING set that newly sets records — strictly greater
   than every finished working set of its variation and every earlier working set of this workout
   (`WorkoutRepository.newPRs(for:)`; a tie never, a warm-up never, a failed read gives none) — carries
   " · new PR: {kinds}" after its line and before the two spaces and `id:`, the kinds' words joined by ", " in the
   fixed order "best e1RM", "heaviest", "best volume", "most reps" (e.g. `2) 62.5 kg × 5 · new PR: best e1RM,
   heaviest, best volume  id: …`); the set's line itself (`SetRef.label`) never carries the mark, which the formatter
   adds from `SetRef.newPRKinds`. Guarded by `ActiveSessionContextNewPRTests` (P22) and
   `ActiveSessionContextTests.testFormatter_activeSession_exactBlock`. Two header lines name `change_set_rir`, `edit_set` and
   `delete_set` as the consumers of set ids, and `write_exercise_note` as the consumer of `[variationKey]`. It is
   the only in-turn source of active-session set ids. Built fresh each turn; never stored.
   **The totals lines** sit between "Started:" and "Logged so far:", in this order: `Totals so far: {set count} ·
   {volume} · {m} min`, where the set count is `ActiveWorkoutTotalsLine.countText` of the whole workout's working and
   warm-up counts, the volume is `ActiveWorkoutTotalsLine.volumeText` (left out together with its " · " exactly when
   that is nil — no working sets, or 0 kg with some working set unweighable) and m is the whole minutes from the
   start to the formatter's injected `now`; when stack or band working sets are left out of the volume, one line of
   exactly `SetFormatting.excludedVolumeNote` (e.g. "1 set not counted (stack/band)"); the line `By exercise:`; and,
   per EXERCISE (all its variations together, what the logger's strip sums for it) in the order of its first set, two
   spaces and exactly `ActiveWorkoutTotalsLine.line` for that exercise's sets, under the same name the entries use.
   Every figure comes from the logger's shared function `WorkoutTotals.of` (`Utilities/WorkoutTotals.swift`, the one
   the totals strip and the variation cards' volume call), over the session's sets with its stored body weight, in
   the display unit; `StoreActiveSessionContext.current()` fills `ActiveSessionContext.totals`, `exerciseTotals` and
   `displayUnit`, and `block(for:)` writes the lines. A workout with no set keeps `Logged so far: nothing logged yet`
   and has none of these lines, and a context built without totals renders none. Guarded by
   `ActiveSessionContextTotalsTests` and `WorkoutTotalsTests` (P23).
3. **The date anchor** — `Today is <yyyy-MM-dd> (<Weekday>).`, from the injectable clock, in the same date
   format the tools use. The rule for using it lives in the base prompt.
4. **The conversation window** (below).
5. **The input** — the user's message; or, for a continuation, the signal as a system message. Nothing fabricated
   enters as a user message. **The cards note** (A50, "Continuations and copy machinery") rides every Coach turn
   whose window holds a write card: after a typed message it is the ONE system message after the user's message,
   through the loop's optional note (`perform(userText:statusNote:)`, `AgentTurnInput.user(_, statusNote:)`, whose
   one caller is Coach); on a continuation it follows the signal in the same system message, after an empty line.
   With no write card in the window no note is sent, and a typed message ends the request. The note rides that
   request only and is never stored — the turn's `userText` is the typed text alone.

**On Claude** (`ClaudeRequestBody`, "Provider" above): the leading system messages (1 to 3 above) go to the request's
top-level `system`, the first one alone marked for caching; the rest go to `messages`, where a continuation's signal
(and the cards note after a user message) stays a system message. Where a system message would not follow a user message, or the
list would not start with one, the fixed marker line "(FitLog: no new message from the user. The app's note
follows.)" goes in the user role (A11). The marker is never saved and never shown, and OpenAI's request never
holds it.

Files: `Agent/AgentLoop.swift`, `Agent/ActiveSessionContext.swift`, `Agent/CoachModel.swift` (`beginRun`, where the
note is read and sent), `Agent/CoachCardsNote.swift` (the note's text), `Agent/CoachModelCardsNote.swift` (when it is
sent), `Agent/CoachModelContinuationSignal.swift` (the signal after a confirmed card), `Agent/ClaudeRequestBody.swift`.

### System prompt and memory injection

- `CoachSystemPrompt.text` is one constant, version `coach-scope-17`, about 6,700 characters, in fifteen
  paragraphs, each one source line, in this order: scope; tools first; earlier answers; no arithmetic; the app's
  finders; several days or records; the "Today is" message; answer first; brevity; tone; volunteering; health and
  injury; one clarifying question; the `⟦REMEMBER: …⟧` marker; notes as data. It sets Coach's
  scope as purpose; tools first, figures from tools only, with the active-session block as the one other valid
  source for this workout's ids and state; `empty` (absent) versus `unavailable` (could not answer); no
  worked-out one-rep max for a bodyweight exercise such as pull-up or dip — Coach speaks of the top added-load set
  or the reps instead (a universal rule in the base prompt); earlier answers written from the data as it stood
  then — when a tool result now differs, Coach gives the current figure and carries on, without announcing a
  correction or apologising, and points out an earlier mistake, in one short sentence, only when the user would
  otherwise act on a wrong figure (a universal rule in the base prompt); no arithmetic in the head — no sums,
  averages, differences, percentages or unit conversions: Coach uses the app's figure exactly as given, and when
  there is none and the user asks for a calculation, the `calculate` tool, saying which figures went into it, and
  never uses it to build a figure the app refuses to give (a bodyweight exercise's estimated one-rep max, or
  different variations' one-rep maxes added or averaged); names and days found by the app — an exercise, a routine
  or a workout, named by its name, its day or as "my last one", goes to `resolve_exercise`, `resolve_routine` or
  `find_workouts`, never an id chosen from a list by Coach, and Coach asks which one when the app finds more than
  one; asking when an answer would match several days or records; the "Today is" message for saying what day it
  is (never a guessed date) — a day the user names is passed, in their words, to `find_workouts` and a span of time
  as a period to the tool that takes one, never resolved by Coach; answer-first with general knowledge under
  "General", and naming the exercise; brevity; the tone — a training partner who knows the log, speaking to the
  user as "you", giving the answer and stopping, never announcing a lookup, never ending with an offer or a
  sign-off ("want me to…", "let me know"), a question only when the answer is needed to go on, no filler praise (a
  real record or a clear gain earns one plain sentence), "exercise" never "lift", and a set written as the app
  writes it, 225 × 5; volunteering a figure only as a contrast, confirmation or gap; health and injury
  questions in scope — injury and symptoms read from the log, readiness and Apple Health figures only from the
  Health tools, a figure or the readiness verdict reported with no caveat, and the not-a-doctor line only when an
  answer interprets what figures or notes could mean for health; one clarifying question only when it matters;
  the `⟦REMEMBER: …⟧` marker contract; and notes as data.
- `withMemory(_:)` returns the whole first system message: `CoachSystemPrompt.text`, an empty line, the app's-things
  block, and — when there are stored facts (trimmed, blank ones dropped) — an empty line and the memory block: the
  facts fenced `⟦USER_MEMORY⟧ … ⟦END_USER_MEMORY⟧` with a line saying they are data. With no facts it returns the
  base text, an empty line and the block, nothing more. `text` itself does not hold the block, and its version does
  not change with it. Memory is read inside the gated core, so with consent missing nothing is sent. Guarded by
  `AgentLoopBoundsTests` (P9: the block is in the first message only, once, before the memory, on every request of a
  multi-step turn; the message count and order are as without it).
- **The app's-things block** (`AgentThings.block`, `Agent/AgentThings.swift`) is a heading, "THE APP'S THINGS — what
  each word means in this app:", and one line each for workout, set, exercise, body area, load kind, variation,
  routine, weigh-in, personal record, unit and period, joined with line breaks. Four values in it are read from the
  app, never typed: the built-in exercises' names (`ExerciseCatalog.bundled`, sorted by `sortOrder`); the body areas
  `lower`, `upper_push`, `upper_pull`, each followed in brackets by the built-in exercises whose `category` it is; the
  four load kinds by their own names (`LoadKindOption.allCases`), each with fixed words written in an exhaustive switch
  in `AgentThings.swift` (external — a weight, logged as a total; externalAdded — bodyweight, with weight added or
  assistance; stack — a machine's pin position, no weight; band — a band, no weight); and the most kinds of choice a
  custom exercise has, `CustomExerciseVariationLimit.maxDimensions` (2). It holds nothing that changes from turn to
  turn or user to user — no custom exercise, no memory, no date — and never a variation's default value (A30), so it
  is the same text on every request. Guarded by `AgentThingsTests` (P8).
- **What Coach cannot do.** The things block ends, after an empty line, with the list of what Coach cannot do
  (`CoachLimits.list`, `Agent/CoachLimits.swift`): a heading, "WHAT YOU CANNOT DO — when asked for one of these, say
  its line as one sentence, name the place, and stop: no long apology, and no workaround that does not exist.", then
  twelve "I can't" lines, each after "- ", in this order — App Lock; restore a backup or undo a restore; export or
  back up; delete all Coach data or clear the conversation; the spending limit; units, appearance or bar weight; what
  Coach remembers; a routine's days; backdating or editing a weigh-in; a set's exercise or variation; a voice note;
  Apple Health. Each line is one constant, a single string literal, and names a section or screen of today's Settings
  ("Settings, under Coach") or a screen of the app, never a row (A37). The same constants are the blocked commands'
  redirect lines ("Write tools and the command layer"), so no line is written twice. Guarded by `CoachLimitsTests`
  (P10: the first system message holds the heading and the twelve lines exactly, in order, once each, before the
  memory block).
- The loop stamps `AgentConfiguration.promptVersion` (= `CoachSystemPrompt.version`) on every turn.
- Enforcement is prompt-only — a guardrail, not a boundary; whether it works is measured by the golden set.
- Files: `Agent/CoachSystemPrompt.swift`, `Agent/AgentThings.swift`, `Agent/CoachLimits.swift`.

### Conversation history and the cutoff

- `StoreConversationHistory` fetches the newest `historyExchangeLimit` (10) visible turns and returns them oldest
  first, text only: a normal turn as user + assistant; a continuation turn (empty `userText`) as assistant only.
- **Visibility** is one predicate, `ConversationVisibility.visibleTurns(after:)`: a non-empty `responseText`
  created strictly after the clear-conversation cutoff (absent cutoff = distant past). Coach's visible thread and
  the prompt window both use it, so they cannot disagree. Failed turns carry no answer and drop out; the partial
  text of degraded and cancelled turns stays.
- The cutoff is a timestamp under `agentConversationCutoff` in UserDefaults; clearing hides turns and deletes
  nothing. Clear Conversation and the Health Data switch's Turn Off (Settings → Coach) set it, as do Coach's own A49
  cuts; Coach's screen reloads its thread when it appears under a different cutoff (coach.md "Clear Conversation").
  Delete-all removes the key. Beside it the same store keeps the Health-answer marker
  (`agentConversationHealthAnswerMarker`, "Consent and spend"); it changes no turn's visibility. In a UI-test launch
  the scripted path keeps the marker in memory for the launch, like the launch's consent; the cutoff stays in
  UserDefaults.
- **Backstop.** `ConversationWindow.fit` drops whole exchanges oldest-first until the window fits 24,000
  characters (characters, not tokens — there is no offline tokenizer); a user message starts each drop unit, and
  the newest unit is always kept.
- A failed history fetch logs and sends no history.
- Files: `Agent/ConversationHistory.swift`, `Agent/ConversationCutoff.swift`.

### Read tools

Fourteen tools in `AgentToolRegistry`. Eleven of them are each a domain value (`Agent/AgentDomain.swift`) encoded to
JSON with sorted keys; the twelfth, `calculate`, and the thirteenth, `find_workouts`, are the exceptions described at
the end of this paragraph; the fourteenth, `resolve_routine`, names routines and carries no figure (below). Every result is `data`, `empty` or `unavailable`; an unknown tool name returns `error`,
`calculate` also returns `error` for a malformed call (an unknown operation, an input that is no number, too many
values, a wrong unit), and `find_workouts` for a `position` that is no whole number of 1 or more. In
those eleven tools every weight is in the display unit (one conversion point, `w(_:)`, through
`DisplayUnitProviding`: it is `UnitConversion.toDisplay` in the display unit with no further rounding, so a tool's
weight is the very number the screens print for the same kilograms — 61.25 kg is 61.25 in both; the session summary's
density and a body weight are the same rule's numbers, a body weight read through `shownWeighInWeight`, below, which
gives the number `w(_:)` gives), each result carries `unit`, and weight fields are unit-suffixed. Only an average and the
difference of two averages are rounded further, to one decimal. Guarded by `WrongNumbersCoachFiguresTests`
(`testToolWeights_equalTheScreensNumber_kgAndLbs`, `testSessionDetail_e1RM_100KgTimes5_is116Point75`) and
`AgentDomainTests.testToolFigures_matchTheRepository_inBothUnits`. Notes are fenced `⟦USER_NOTE⟧ … ⟦END_USER_NOTE⟧`. Orderings are total (tie-broken by id).
**`calculate` is the exception** to the domain-value, display-unit and `unit` rules: it is a pure function in
`Agent/AgentCalculator.swift` with no domain type, rendering the same sorted-key envelope itself. Its numbers are the
ones the call passed, never a weight read from the store. Its `convert` result is in the call's `toUnit`, which may
differ from the user's display unit, and carries that `toUnit` as `unit`. Its other results carry no `unit`.
**`find_workouts` is the other exception**: it names workouts and carries no weight, no figure and no `unit`; its pure
part, `Agent/AgentWorkoutFinder.swift`, renders the same sorted-key envelope itself, and each workout it lists is the
value `AgentFoundWorkout` (`Agent/AgentDomainFoundWorkout.swift`).

- `list_exercises` — exercises with logged finished sets: id, name, load kind, variation keys used. Its description
  does not tell the model to call it first: a name the user says is resolved with `resolve_exercise`.
- `get_training_summary(range | from+to, weekly, compareRange | compareFrom+compareTo)` — for one period (see
  "Coach's periods" below): session count, date span, per-exercise figures, total volume, the period figures, and
  every finished session's date and id, newest first, capped at 120 (`sessionCount` stays the true total; a capped
  list carries `sessionsTruncated` and `sessionsNote`, "Showing the {n} most recent of {total} sessions (cap 120). Ask
  for an earlier period to see older dates."). It takes the workouts of its period by their day (the period rule
  below) and reads EVERY figure from those same workouts and their WORKING sets, fetched once
  (`WorkoutRepository.workingSetsBySession(of:)`) — the count, the span, `sessions`, the per-exercise figures, the
  total volume and the period figures — never a second filter; volume follows the one rule,
  `WorkoutRepository.workingSetVolume(_:)`, the pass `workingVolume(of:)` also uses. An exercise counts a workout only
  when the workout holds at least one WORKING set of it; a warm-up alone does not count it. `volumeIsPartial` is true
  only when a kg-bearing working set could not be weighed (a bodyweight set whose workout stored no body weight); a
  stack or band set never sets it. `excludedSetCount` — always present, 0 included — is the stack/band working sets of
  those workouts, and `excludedVolumeNote`, present only when it is above 0, is exactly
  `SetFormatting.excludedVolumeNote(count)` ("1 set not counted (stack/band)").
  - **The period figures.** `workingSetCount` — every working set of the period's workouts (stack/band included,
    warm-ups never); `trainedMinutes` — the sum of each workout's `WorkoutRepository.durationMinutes(for:)`, a workout
    with no end counting 0; `averagesPerWorkout` — `workingSets`, `minutes` and the unit-named `volumeKg`/`volumeLbs`,
    each the figure AS THE RESULT SHOWS IT (the count, the minutes, the converted total volume) divided by
    `sessionCount` and rounded to one decimal; the volume average is left out when `volumeIsPartial` is true. Each
    entry of `perExerciseSessionCounts` (order unchanged: sessions descending, then name, then id) carries `sessions`,
    `workingSets`, the unit-named volume of that exercise's working sets — left out when it is 0 and a working set of
    the exercise brought no kilograms (stack/band, or a bodyweight set with no body weight) — and `excludedSetCount`
    only when above 0. Weights convert through `w(_:)`; the estimated one-rep max is in none of these.
  - **Week by week.** `weekly` true over a period with a first and a last day adds `weeks`: one entry per week that
    touches the period, oldest first — a week is the seven days from the calendar's `firstWeekday` — the first and
    last entries cut to the period, each `{from, to, sessionCount, workingSetCount, trainedMinutes, volumeKg|Lbs}`; a
    week with no workout is listed with zeros. Weeks are of the first period only. For `all` there is no `weeks` but
    `weeksNote`: "A week-by-week split needs a period with a first and a last day." Without `weekly`, neither key.
  - **Two periods side by side.** A second period — `compareRange`, or `compareFrom` + `compareTo`, read and refused
    exactly like the first — adds `comparison` (the second period's `period`, `sessionCount`, `workingSetCount`,
    `trainedMinutes`, total volume, `volumeIsPartial`, `excludedSetCount` and `averagesPerWorkout`; with no workout in
    it every figure is 0, the volume average present as 0) and `change`: for `sessionCount`, `workingSetCount`,
    `trainedMinutes`, the total volume and each average, `{difference, percent}`. `difference` is the first period's
    figure minus the second's, from the two figures AS SHOWN (a whole number for counts and minutes; the total volume's
    the exact difference of the two shown totals, rounded no further — 100.25 against 100 is 0.25; an average's rounded
    to one decimal, as the averages are); `percent` is that difference as a whole-number percentage of the SECOND
    period's shown figure, rounded half away from zero, left out when that figure is 0. The total-volume and
    average-volume entries are left out when either period's volume is partial. With no workout in the FIRST period
    the result is `empty`, as without a second period. The description tells the model to repeat every difference,
    percent and average as given and never work one out, and that an absent change could not be worked out.
  Built in `Agent/AgentToolRegistry+Summary.swift`; the values are in `Agent/AgentDomainPeriod.swift`. Guarded by
  `AgentPeriodSummaryTests`, `AgentPeriodFiguresTests` (P14–P16),
  `WrongNumbersCoachFiguresTests.testTotalVolumeDifference_keepsTheQuarter_averagesKeepOneDecimal` and the summary golden
  in `AgentToolGoldenTests`.
- `get_noted_sessions(range | from+to, limit)` — finished sessions with a note in the period, newest first, hard cap
  20 with the true total (a capped list carries `truncated` and `note`, "Showing the {n} most recent of {total} noted
  sessions (hard cap 20). Ask for an earlier period to see older ones."): notes, volume, duration, density, average
  RIR, excluded-set count and `bestSetsPerVariation`. Every note carries
  `hasAudio` and, when recorded, `audioSeconds` — `hasAudio` is independent of `kind` (a dictated note is
  `kind: "text"` with `hasAudio: true`), and `audioSeconds` is seconds, never converted. A voice note with no
  transcript says so. `bestSet` is a different set from `get_variation_trend`'s `heaviest_load` (best e1RM or most
  reps versus heaviest load per day); both descriptions say so. Its description names `bestSet` per VARIATION
  (`bestSetsPerVariation`, each with its variation's `label`).
  **The session summary's figures** (this tool and `get_session_detail` share one builder, `sessionSummary`):
  - `bestSetsPerVariation` — one entry per VARIATION of the workout that has a working set (the working sets grouped
    by exerciseId + variationKey), never one per whole exercise: `exerciseId`, `name` (catalog name), `variationKey`,
    `label` (`VariationFormatting.entryLabel(exerciseID:variationKey:)`), `bestSet` (the notation with its unit) and,
    for a loaded lift, the e1RM under its unit-named key (`e1RMKg`/`e1RMLbs`, through `w(_:)`; absent, never 0, when
    e1RM does not apply). Inside one variation the best set is the highest e1RM, else the most reps, a tie going to
    the later `loggedAt` and then to the id; the e1RM of two variations is never compared. Entries are ordered by
    `label`, then `variationKey` (then exerciseId). The value is `AgentBestSet` (`Agent/AgentDomain.swift`).
  - Density (`densityKgPerMin`/`densityLbsPerMin`) — the workout's volume in kg divided by its EXACT length in minutes
    (seconds from `startedAt` to `finishedAt` ÷ 60); none without an end, under 60 seconds or with 0 volume. It is the
    value of the one function the Analytics density chart reads, `WorkoutRepository.sessionDensityKgPerMinute(for:)`
    (`Repository/WorkoutRepository+SessionFigures.swift`), converted with `UnitConversion.toDisplay` ONLY — no
    `round1`, no whole minutes — so it is the very number the chart shows for that workout. `durationMinutes` stays
    whole minutes (`durationMinutes(for:)`).
  - `averageRIR` — the value of the one function the Analytics RIR chart reads, `WorkoutRepository.averageRIR(of:)`
    (the mean RIR of the WORKING sets that have one; a missing RIR left out, a logged 0 kept), rounded to one
    decimal; absent when no working set has an RIR.
  - `bodyweightKg`/`bodyweightLbs` — the body weight the workout stored when it started (`WorkoutSession.bodyweightKg`,
    the one inside a pull-up's or a dip's volume), as the number the Analytics weigh-in log shows — the very helper
    `get_body_weight` uses for a weigh-in's weight (`shownWeighInWeight`, below) — so one stored value gives one number
    in both tools (80.25 kg is 80.25 in each); absent — never 0, never null — when the workout stored none.
    `get_session_detail`'s description says what it is. Guarded by `AgentToolSessionBodyweightTests` (P28;
    `testSessionBodyweight_isTheNumberGetBodyWeightGives` the one number) and the goldens in `AgentToolGoldenTests`.
  Guarded by `AgentToolSessionFiguresTests` (P17 `testDensity_isTheAnalyticsFigure_inKgAndLbs`,
  `testDensity_shorterThan60Seconds_isAbsent`; P18 `testAverageRIR_leavesOutMissing`, `testAverageRIR_noRIR_isAbsent`;
  P19 `testBestSets_onePerVariation_notPerExercise`; P34 `testNotedSessionsDescription_bestSetPerVariation`),
  `DurationDensityTests.testDensitySeries_isVolumeOverExactMinutes`,
  `RIRTrendTests.testAverageRIRSeries_missingLeftOut_isFiveThirds`, `AgentToolOrderingTests` (the order of
  `bestSetsPerVariation`) and the goldens in `AgentToolGoldenTests`.
- `get_session_detail(sessionId)` — one finished session: every set's line, per-variation metrics, all notes, and
  the session summary's figures exactly as `get_noted_sessions` gives them (`bestSetsPerVariation`, density, average
  RIR, the stored body weight — above). Each variation also carries `setRefs`: one entry per set, in the order of `sets` (ascending `orderIndex`), each
  with exactly `position` (1-based, counted within that variation only, never over the whole workout), `set`
  (the same line as `sets` at that index, built from the one line list) and `id` (the stored `WorkoutSet.id`).
  WHY: Coach can address a set of a finished workout only by its id, so the tool that shows the set also names
  it; the description tells the model to pass that id as the `setId` of `change_set_rir` / `edit_set` /
  `delete_set` and never to show an id to the user. Every other key of the result is unchanged. Guarded by
  `AgentPastWorkoutSetRefsTests` (interleaved variations inserted out of order, kg and lbs, plus the description)
  and the two `get_session_detail` goldens in `AgentToolGoldenTests`. The ref value is `AgentPastWorkoutSetRef`
  (`Agent/AgentPastWorkoutSetRefs.swift`).
- `get_variation_trend(exerciseId, variationKey, metric, range | from+to)` — `e1RM`, `heaviest_load` or `volume`
  over the period's days; an unknown exercise id or e1RM on a bodyweight-added exercise returns `unavailable`, and
  those checks (and the metric's) come BEFORE the period is read. The unknown-id line, here and in
  `get_personal_records`, is exactly "Unknown exercise id '{id}'. Resolve the exercise's name with resolve_exercise." The series reads exactly the period's days
  (`WorkoutRepository.progressSeries(variationKey:metric:period:)` with the `WorkoutPeriod` built from them).
- `list_routines` — routines with ordered entries (each with its id and label); no performance figure, and no
  link from a session to a routine. Zero routines → `empty`, never an error. Since v14 a routine the user linked to
  weekdays carries `weekdays` — FULL English day names in week order ("Monday, Thursday", `RoutineWeekdays.fullNames`),
  never mask bits; the key is absent for a routine with none, so output for routines without days is unchanged. The
  description says weekdays are not a schedule and that Coach can't set them yet (no write tool does —
  `setRoutineWeekdays` is a UI command; routines.md RT14).
- `list_exercise_library` — built-in and custom, logged or not, active or archived, with `isCustom`,
  `isArchived` and `setsLogged`. Never `empty` (the built-in six always exist).
- `get_personal_records(exerciseId?, range | from+to)` — the four PR kinds per variation from
  `WorkoutRepository.personalRecords`; a kind that does not apply to the load mode is absent, never zero; a stack's
  heaviest is `heaviestStackPosition`, an ordinal, never converted. **Each record carries the day it was first set**,
  yyyy-MM-dd, under its own key in the same `records` object — `bestE1RMDate`, `heaviestLoadDate` or
  `heaviestStackPositionDate` (whichever heaviest key is present), `bestVolumeDate`, `mostRepsDate` — present exactly
  when its value key is: the day (`WorkoutDay(session).dayKey`) of the workout whose set first reached the value. All
  records come from ONE walk, `WorkoutRepository.recordEvents` (`Repository/WorkoutRepository+Records.swift`): every
  finished workout's WORKING sets per variation in one total order — `loggedAt`, then `orderIndex`, then id — each
  weighed with its own workout's stored body weight, an event each time a set STRICTLY beats the running best of a kind
  (a first-ever value counts). So a later tie never moves a record or its day, and nothing depends on fetch order.
  **The period is optional.** With none of `range`, `from`, `to` the result is the records alone — no default period,
  no `period`, `newRecordCount` or `newRecords`. With any, it is read exactly as the three period tools read it
  (`readPeriod`, refused with the same two lines, after the `exerciseId` check), and the result gains `period` (as
  theirs), `newRecordCount` and `newRecords`: the record events whose workout is in the period (`recordEvents` with the
  period's `WorkoutPeriod`; the history before it still sets the running best) — the very events Progress's "New PRs"
  counts (`newPRCount(range:)` is the number of that walk's events, so with no `exerciseId` the count equals it for the
  same days); with an `exerciseId` both are narrowed to that exercise's variations. `newRecordCount` is the true
  number; `newRecords` lists them NEWEST FIRST — the event's day descending, then its set in the total order
  descending, several kinds of one set in the order bestE1RM, heaviest, bestVolume, mostReps — at most the 50 newest,
  each `{exerciseId, name, variationKey, label, kind, date}` plus the value: `valueKg`/`valueLbs` through `w(_:)` for
  `bestE1RM`, `heaviestLoad` and `bestVolume`; `value`, a whole number never converted, for `mostReps` and
  `heaviestStackPosition` (heaviest is a stack position when the set's own `resolvedLoadMode` is stack). Only when the
  list is cut, `newRecordsNote` is exactly "Showing the 50 most recent of {n} new records. Ask for a shorter period to
  see the others." ({n} the true count). A period with no new records gives `newRecordCount` 0 and `newRecords` [];
  the `empty` answers (no logged working sets, or none for that exercise) are unchanged. The schema carries `range`,
  `from` and `to` as the period tools' do (none required); the description says a record carries its first day (a
  later tie never moves it) and that a period adds `newRecords`. Built in `Agent/AgentToolRegistry+Records.swift`; the
  values are in `Agent/AgentRecords.swift`. Guarded by `AgentRecordsTests` (P20 the first day whichever workout is
  stored first, P21 the period's new records equal `newPRCount`, newest first, a tie in neither, P34 the cut at 50 and
  its note, P35 the refusals and no default period) and the records golden in `AgentToolGoldenTests`.
- `get_settings` — display unit and bar weight only; never App Lock or backup settings, and never even whether a
  debug API key is present.
- `resolve_exercise(name)` — see Exercise matching.
- `get_body_weight(range | from+to)` — the user's weigh-ins (`BodyweightEntry`), read under the workout consent like
  every tool here. Only weigh-ins whose `weightKg` is above 0 count (as the Analytics weigh-in log); they are ordered
  newest first by `loggedAt`, then by id. A weigh-in is `{id, weightKg|weightLbs, date, time}`: the weight exactly
  the number the Analytics weigh-in log shows for it — `UnitConversion.formatValue(UnitConversion.toDisplay(kg, unit:))`,
  the number part of `formatWeight`, read back as a number (`shownWeighInWeight`; 80.25 kg is 80.25 in the log and in
  Coach, the number `w(_:)` gives too); every weight of `latest`,
  `entries` and `change` is this one, `date` the yyyy-MM-dd day of `loggedAt` in the registry's calendar's zone (the phone's day), `time` the short
  time of day (a `DateFormatter` with no date and the short time style, in the calendar's zone and locale). Every
  result carries `unit`. **The period is optional**, read and refused exactly as the period tools read it
  (`readPeriod`, the same two lines). With none of `range`, `from`, `to` — no default period is taken — the result is
  `latest` (the newest weigh-in) alone. With a period it is `latest`, `period` (as the period tools'), `entryCount`
  (the true number of weigh-ins whose day lies from the period's first day to its last, both included; every day for
  `all`) and `entries` — those weigh-ins, newest first, at most the 60 newest; only when the list is cut,
  `entriesNote` is exactly "Showing the 60 most recent of {n} weigh-ins. Ask for a shorter period to see the others."
  ({n} the true count). With two weigh-ins or more in the period it also carries `change`: `first` and `last` (the
  oldest and the newest of the period, each `{weightKg|weightLbs, date}`), `differenceKg`/`differenceLbs` — the last
  weight minus the first, the exact difference of the two weights AS SHOWN (82 then 80.25 is −1.75) — and `lowest` and `highest` (each
  `{weight, date}`, compared as shown; on equal weights the earlier weigh-in). With one weigh-in there is no `change`.
  No weigh-in above 0 at all → `empty`, exactly "No weigh-ins logged yet." (with or without a period); weigh-ins but
  none in the period → `empty`, exactly "No weigh-ins in this period.", still carrying `latest` and `unit` (the
  envelope's `AgentReadOutcome.emptyWithFields`, used by this tool alone). The schema carries `range`, `from` and `to`
  as the period tools' do (none required); the description tells the model to report the numbers as given, never to
  work out a difference or an average or call a trend good or bad, that an entry's `id` is for the weigh-in delete
  only and never shown, and that a weigh-in is the user's own entry, not an Apple Health figure. Built in
  `Agent/AgentToolRegistry+BodyWeight.swift`; the values are in `Agent/AgentBodyWeight.swift`. Guarded by
  `AgentBodyWeightToolTests` (P27; `testKgWeighInOnAQuarterStep_isTheNumberTheLogShows` the log's number and the
  exact difference).
- `calculate(operation, a, b, percent, value, from, to, values, fromUnit, toUnit)` — arithmetic done by the app, so
  the model never works a figure out itself. `operation` is one of nine: `add`, `subtract` (a minus b), `multiply`,
  `divide` (a divided by b), each of two numbers `a` and `b`; `percent_of` (`percent` × `value` ÷ 100);
  `percent_change` (from `from` to `to`: (to − from) ÷ from × 100); `sum` and `average` of `values`, a list of 1 to
  50 numbers; and `convert` of `value` from `fromUnit` to `toUnit`, each exactly "kg" or "lbs". Every `result` but
  `convert`'s is rounded to one decimal, half away from zero, and is never minus zero. `convert` goes through
  `UnitConversion`, so its result is the number every card and read tool shows — pounds to the nearest half,
  kilograms to the nearest quarter: kg to lbs is `UnitConversion.toDisplay(value, unit: "lbs")`, lbs to kg is
  `UnitConversion.toDisplay(UnitConversion.fromDisplay(value, unit: "lbs"), unit: "kg")`, the same unit gives
  `value`; it is not rounded again (60 kg gives 132.5 lbs, never the plain factor's 132.3). A result is `data` with
  `operation`, that operation's own inputs exactly as passed (a and b; percent and value; from and to; values;
  value, fromUnit and toUnit), `result` and, for `convert`, `unit` (the `toUnit`). A number is a JSON number; a
  boolean, a string, null or an absent key is not. The refusals, checked in this order — the operation, the inputs'
  types, the 50-value bound, the unworkable cases: an unknown or missing operation → `error`, exactly "Unknown
  operation '{value}'. Use add, subtract, multiply, divide, percent_of, percent_change, sum, average or convert."
  ({value} the operation as passed, empty when absent); a missing input or one that is no number → `error`,
  exactly "{name} must be a number." ({name} the argument's name; `values` absent, not a list or holding a
  non-number gives "values must be a number."); more than 50 values → `error`, exactly "values holds at most 50
  numbers."; a unit other than "kg" or "lbs" → `error`, exactly "{name} must be kg or lbs." (`fromUnit` or
  `toUnit`); a division by zero, a `percent_change` from 0 and an empty `values` → `unavailable`, exactly "That
  can't be worked out.". The description tells the model to use it for any sum no other tool answers, to pass the
  numbers exactly as given, to repeat the result as given and name the figures that went into it, and never to
  build a figure the app refuses to give (an estimated one-rep max for a bodyweight exercise, or the one-rep maxes
  of different variations added or averaged). A pure function — no store, no clock, no settings — in
  `Agent/AgentCalculator.swift`, which renders the registry's envelope itself. Guarded by `AgentCalculatorTests`
  (P1 the calculator computes, P2 it converts as the app does).
- `find_workouts(day, position, exerciseName, bodyArea)` — the APP finds a workout the way the user names it, so the
  model never works out a date or picks a workout from a list. Over FINISHED workouts only
  (`WorkoutRepository.finishedSessions(range: nil)`, their working sets through `workingSetsBySession(of:)`): a
  workout in progress is never found and never counted. Four arguments, none required; a key absent or JSON null is
  not passed. They combine, each keeping the workouts it matches:
  - `day` — "today", "yesterday", a weekday's full English name in any letter case, or a date written yyyy-MM-dd
    (read strictly, `WorkoutDay.stored`). A weekday is the most recent such day, TODAY INCLUDED ("tuesday" on a
    Tuesday is today, never the Tuesday before). Today is the registry's clock in its calendar's zone (`today`, as
    "Coach's periods"); days are counted with `WorkoutDay.adding(days:)` in `WorkoutDay.fixedCalendar`, never through a
    zone. A workout belongs to a day by its STORED day, `WorkoutDay(session, timeZone: calendar.timeZone)` — the
    stored `dayKey` when readable, never the day of `startedAt` then.
  - `exerciseName` — matched exactly as `resolve_exercise` matches that name: the tool calls the registry's own
    `resolve_exercise` with `{"name": <value>}`. When its `resolution` is "confident", it keeps the workouts holding at
    least one WORKING set of that `match.exerciseId`; otherwise (ambiguous, no match, no name) it returns
    `resolve_exercise`'s result UNCHANGED and no workout.
  - `bodyArea` — lower, upper_push or upper_pull: keeps the workouts holding at least one WORKING set of a BUILT-IN
    exercise (`ExerciseCatalog.bundled`) whose catalog `category` is that area. A custom exercise has no body area and
    counts for none; a warm-up never counts.
  - `position` — a whole number, 1 for the newest of the workouts the other arguments leave, 2 for the one before, and
    so on. A boolean, 0, a negative, a fraction (1.5) or a string is no whole number of 1 or more.
  Order: newest first — `startedAt` descending, then the id ascending, as the summary orders its sessions. The
  refusals are checked before any matching, in the order day, bodyArea, position (then the exercise name): an
  unreadable `day` → `unavailable`, exactly "Unknown day '{value}'. Use today, yesterday, a weekday's name or a date
  written yyyy-MM-dd."; an unknown `bodyArea` → `unavailable`, exactly "Unknown body area '{value}'. Use lower,
  upper_push or upper_pull."; a bad `position` → `error`, exactly "position must be a whole number, 1 or more." A
  result is `data` with `matchCount` — the TRUE number of workouts that match, before `position` and before the
  limit — and `workouts`: with `position` that one workout; without it every match, at most the 20 newest. Each
  workout is exactly `{sessionId, date, weekday, startTime, exercises}`: `date` the stored day, yyyy-MM-dd
  (`WorkoutDay(…).dayKey`); `weekday` that STORED day's weekday as a full English name ("Monday", the words of the
  "Today is" message — en_US_POSIX "EEEE" of the day placed in `WorkoutDay.fixedCalendar`), never the weekday of
  `startedAt`; `startTime` the short time of day of `startedAt` (a `DateFormatter` with no date and the short time
  style, in the calendar's zone and locale, as a weigh-in's `time`); `exercises` the names of the exercises it holds a
  WORKING set of, each once, in the order of their first working set by `orderIndex` — the bundled catalog's name,
  else the user's custom exercise row, else the id. No weight and no figure is in it: those are
  `get_session_detail`'s, given the `sessionId`. `note`, exactly: without `position`, when `matchCount` is above the
  number returned, "Showing the 20 most recent of {n} workouts. Name a day to see an older one." ({n} = matchCount);
  when `day` was passed, without `position`, and more than one workout is returned, "More than one workout matches.
  ASK the user which one, naming each by its start time and exercises." (this one wins should both apply). No workout
  — also a `position` past the matches — is `empty`: exactly "No workout on {date}." when `day` was the ONLY argument
  passed ({date} = `SessionFormatting.dateLabel(for: <that day>, now:, timeZone: calendar.timeZone)`, "Mon · Dec 28"),
  and exactly "No workout matches that." otherwise. Never the nearest workout. The schema carries `day` (string),
  `position` (integer), `exerciseName` (string) and `bodyArea` (string, enum lower, upper_push, upper_pull), none
  required, no other property; it is the thirteenth entry of `AgentToolRegistry.schemas`, right after `calculate`. The
  description tells the model to pass the user's words and never work out a date or pick a workout itself, what each
  argument means and how they combine ("my last leg day" is bodyArea lower with position 1; "Monday's workout" is day
  monday), to pass the sessionId to `get_session_detail` for sets and figures, that `matchCount` is always the true
  number, to ASK when `note` says more than one workout matches, that a workout in progress is in the ACTIVE WORKOUT
  SESSION context, and never to show an id. **`get_training_summary` is unchanged** — its `sessions` keep `date` and
  `sessionId` only, capped at 120, and its description is as before: a workout's weekday and exercises come from
  `find_workouts` alone, because the summary's 120 entries carrying them would pass the tool-result limit of 12,000
  characters. Built in `Agent/AgentToolRegistry+FindWorkouts.swift` (the store, the name match, each workout's words)
  and `Agent/AgentWorkoutFinder.swift` (pure: the arguments, the day, the filters, the order, the envelope). Guarded by
  `AgentWorkoutFinderDayTests` (P3 the day: a weekday is the most recent, today included; an empty day's line, never
  the nearest workout; two workouts on one day and the ask note; the stored day's weekday),
  `AgentWorkoutFinderFilterTests` (P4: position, the exercise and body-area filters on working sets of built-in
  exercises, the limit of 20 with the true `matchCount`, no workout in progress) and `AgentWorkoutFinderArgumentsTests`
  (the refusals and their order, the exercise name answered as `resolve_exercise` answers it, the no-match line, the
  keys and no weight, the schema word for word).
- `resolve_routine(name)` — the APP matches a routine's name as the user said it (A28), so the model never picks a
  routine from `list_routines`. The matching is `AgentRoutineMatcher` (pure, `Agent/AgentRoutineMatcher.swift`), over
  the stored routines in `WorkoutRepository.allRoutines()` order (`list_routines`' order), in two steps: (1) THE SAME
  NAME, the app-wide meaning (NameRule) — equal `ExerciseMatcher.normalize` forms, or equal `ExerciseMatcher.joined`
  forms ("pullday" is "Pull Day"); (2) BY WORDS — a routine is a candidate when EVERY word of the normalised input
  matches at least one word of its normalised name, by sound (equal Soundex codes, never an empty one: a word with no
  letters, like "2", never sound-matches) or by spelling (`ExerciseMatcher.similarity` ≥ 0.60), so "pool day" is
  "Pull Day" and a word shared by several routines ("day") never makes a match alone. In each step one routine is
  confident and several are ambiguous (all of them, in that order — never the first); step 2 runs only when step 1
  finds none. Results, in this order: a `name` absent or blank after trimming → `unavailable`, exactly "Provide the
  routine name to resolve (the word the user used)."; no routine stored → `empty`, exactly "No routines saved yet.";
  one routine → `data` with `resolution` "confident" and `match`, that routine's object exactly as `list_routines`
  gives it (id, name, entryCount, entries, `weekdays` when it has any — both built by the registry's one
  `agentRoutine(_:)`); several → `data` with `resolution` "ambiguous", `candidates` (each exactly `{id, name}`) and
  `note`, exactly "Ambiguous — ASK the user which routine they mean; do not pick one yourself."; none → `empty`,
  exactly "No routine matches '{name}'." ({name} the name as passed, trimmed). The schema carries one property,
  `name` (string, required), and no other; it is the LAST entry of `AgentToolRegistry.schemas`, right after
  `find_workouts`. The description says the app does the matching as `resolve_exercise` does for exercises, the three
  outcomes (ASK on ambiguous, never pick), to call it whenever the user names a routine before any tool that takes a
  routineId, never to choose a routine from `list_routines`, and never to show an id. Built in
  `Agent/AgentToolRegistry+ResolveRoutine.swift`. Guarded by `AgentRoutineMatcherTests` and `AgentRoutineMatchToolTests`
  (P5: "pull day", "pullday" and "pool day" confident for Pull Day; "leg day" no match; two close names ambiguous; the
  lines word for word; the schema).

**A workout's date in the read tools is its day.** The dates `get_training_summary` (each entry of `sessions`, and
`dateSpan`'s `from` and `to` — the earliest and the latest of the workouts' days in range, taken over every session in
range, not the day of the earliest or latest `startedAt`), `get_noted_sessions` and `get_session_detail` (the session
summary's `date`) return are the workout's day as "yyyy-MM-dd": the stored `dayKey` text when it is readable, otherwise
the day of `startedAt` in the phone's zone of now — read through `WorkoutDay` (`WorkoutDay(session).dayKey`), never an
empty date. So after travel Coach names the same day as the History list. The order of every list stays by `startedAt`
descending then id ascending. Guarded by `AgentToolStoredDayTests`.

**A range holds whole workouts by their day.** `get_training_summary`, `get_noted_sessions` and `get_variation_trend`
take the workouts of their period through the one period rule, `WorkoutPeriod` (owned by `docs/features/progress.md`
"Which workouts a range holds"), built from the period's resolved DAYS — `WorkoutPeriod(first:last:timeZone:)`, read
through `WorkoutRepository.finishedSessions(period:)` and `progressSeries(variationKey:metric:period:)` — so the days a
tool uses are exactly the period's days, never re-read from a moment: a finished workout is in when its day (as above)
lies from the first day to the last, both included, with every one of its sets, whatever a set's own `loggedAt`; a
workout in progress never. Guarded by `AgentPeriodSummaryTests` (`testSummary_oneSetOfWorkouts_byDay`,
`testNotedSessions_byDay`).

**Coach's periods.** The three tools take `range` — exactly one of this_week, last_week, this_month, last_month,
this_year, last_year, last_7_days, last_30_days, last_90_days, last_365_days, all — or `from` and `to`; with neither,
the period is last_90_days (no value is required). "Today" is the phone's day of now, `WorkoutDay.today(now:timeZone:)`
with the registry's clock and its calendar's zone. this_week is the seven days beginning on the calendar's
`firstWeekday` that hold today, up to today; last_week the seven days before those, whole; this_month the 1st of this
month to today; last_month the WHOLE calendar month before this one; this_year 1 January to today; last_year the whole
calendar year before; last_7_days / last_30_days / last_90_days / last_365_days today and the 6 / 29 / 89 / 364 days
before it; all every day. `from` and `to` are both required together, each written yyyy-MM-dd and a real date
(`WorkoutDay.stored`, so "2026-12-1" and "2026-02-30" are refused), both included. Every count is done on `WorkoutDay`
values in `WorkoutDay.fixedCalendar` (`adding(days:)`, `weekStart(firstWeekday:)`), never through a zone. The
calendar is injectable: `AgentToolRegistry.init(context:now:calendar:…)` takes `calendar: Calendar = .current`, whose
`firstWeekday` and `timeZone` the periods use. Reading and refusing is `AgentPeriodReader` (`Agent/AgentPeriod.swift`).
- **Refused, never guessed.** An unknown `range` value returns `unavailable` with exactly "Unknown period '{value}'.
  Use this_week, last_week, this_month, last_month, this_year, last_year, last_7_days, last_30_days, last_90_days,
  last_365_days or all — or pass from and to." ({value} as passed); `range` with `from` or `to`, one date without the
  other, a date not written yyyy-MM-dd or not a real date, or `from` after `to` return exactly "Pass either range, or
  from and to together: two dates written yyyy-MM-dd, from on or before to." The summary's second period
  (`compareRange` / `compareFrom` / `compareTo`) is refused by the same two lines and rules. In `get_variation_trend`
  the exercise-id and metric checks come first. last_3_months and last_6_months no longer exist (no alias).
- **Every result says which days it used.** A `data` result of the three tools carries `period`: `{"name": <the range
  value, or "custom" for from/to>, "from": "yyyy-MM-dd", "to": "yyyy-MM-dd"}` — the first and last day used; for all
  only `{"name": "all"}`. The `empty` results are unchanged and carry no period ("No finished sessions in this
  range.", "No sessions with notes in this range.", "No {metric} data for that variation in this range.").
- **The schemas.** In all three, `range` is `{"type":"string","enum":[the eleven values in that order],"description":"A
  named period: see get_training_summary."}`, with `from` and `to` strings beside it and `range` not required (the
  trend keeps exerciseId, variationKey and metric required); the summary also has `weekly` (boolean), `compareRange`
  (the same enum), `compareFrom` and `compareTo`. `get_training_summary`'s description names the periods, `period`,
  `weekly`, the comparison and that every difference, percent and average is the app's to repeat, never the model's
  to work out; the other two descriptions add nothing about periods.
Guarded by `AgentPeriodNamedTests` (P12 the named periods and the first weekday, P13 from/to and the exact refusals),
`AgentPeriodFiguresTests` (P14–P16) and `AgentPeriodDescriptionTests` (P34: the summary description word for word, the
three schemas, the two capped notes' last sentences).

`get_variation_trend` checks its exercise id against the catalog (its `variationKey` is not checked). The descriptions steer the model away from
over-fetching (`get_session_detail` is labelled expensive; the trend tool cheap).
Files: `Agent/AgentToolRegistry.swift`, `Agent/AgentToolRegistry+Summary.swift`,
`Agent/AgentToolRegistry+Records.swift`, `Agent/AgentToolRegistry+BodyWeight.swift`, `Agent/AgentPeriod.swift`,
`Agent/AgentDomain.swift`, `Agent/AgentDomainPeriod.swift`, `Agent/AgentRecords.swift`, `Agent/AgentBodyWeight.swift`,
`Agent/AgentPastWorkoutSetRefs.swift`, `Agent/AgentCalculator.swift`, `Agent/AgentToolRegistry+FindWorkouts.swift`,
`Agent/AgentWorkoutFinder.swift`, `Agent/AgentDomainFoundWorkout.swift`,
`Agent/DisplayUnitProvider.swift`, `Utilities/WorkoutPeriod.swift`, `Utilities/WorkoutDay.swift`,
`Repository/WorkoutRepository+Period.swift`, `Repository/WorkoutRepository+Records.swift`.

### Health tools

Three tools over the user's readiness and Apple Health (A49), in their own family, `AgentHealthToolExecutor`, behind
the loop's `ToolExecutor` seam — not in `AgentToolRegistry`. The composite carries them only when `AgentLoop.live` is
given a Health seam ("The loop"). Results use the read tools' envelope, built by the family's own helper
(`AgentHealthResult`): JSON with sorted keys, `status` `data`, `empty` or `unavailable` with a `message`; an
unknown name returns `error`.

- **The readiness source.** The tools read today's readiness through `AgentHealthReadinessSource` — exactly what the
  Readiness detail screen reads (`accessState`, `signals`, `deviations`, `strain`, `trends`, `lastRefreshed`,
  `isRefreshing`) and its `refresh()`. `HealthKitManager` conforms, with no change to its queries, read set, refresh
  rule or access state; tests inject a fake.
- **The Health seam.** `AgentHealthSeam`, one per turn like the write tools' proposal sink, holds the readiness
  source (`HealthKitManager.shared` by default); the clock, calendar and display locale (the device's by default) —
  every date, "today", "Read at" and figure the two figure tools produce uses them, and the calendar's time zone; the
  turn's record of asks for the Health consent, `accessAsks` (0 or 1); and whether a re-read is due,
  `recheckBaseline` (below). Recording an ask grants nothing.
- **Schemas by consent.** Decided once, when the family is built, from the Health consent of the provider chosen
  then: not granted → exactly `request_health_access`; granted → exactly `get_readiness`, then
  `get_readiness_history`. Never all three, and never a figure tool without the consent.
- **The gate at the call.** `get_readiness` and `get_readiness_history` check the Health consent again when they
  run, whatever the schemas carried. Without it they read nothing — not the readiness source, not the store — and
  return `unavailable` with "Coach can't read your Health data yet. Priority One Workout is asking for your
  permission now."
- `request_health_access` — no parameters. By the source's access state: `unavailable` → "Apple Health isn't
  available on this device."; `notConnected` → "Apple Health isn't connected in Priority One Workout. Connect it
  from the Readiness card on Today."; `accessOff` → `HealthCopy.accessOffGuidance`; none of these records an ask. `loading` or
  `connected` → records one ask on the seam if the turn has none yet (a second call records nothing more) and returns
  `unavailable` with the gate's sentence. Its description tells the model to call it once, answer what it can from
  the training log, pass the message on in one sentence and never guess a Health figure.
- `get_readiness` — no parameters; today's readiness as the Readiness detail screen shows it
  (`AgentHealthReadiness`). **Which reading:** when the source's `lastRefreshed` lies on today (the clock's day in
  the seam's calendar), the values in memory are used at once — no refresh, no wait, even while a refresh runs.
  Otherwise (no reading, or one from an earlier day) the source's `refresh()` is awaited once, and if a refresh is
  then still running (one already running queued ours, `RefreshGate`) its end is awaited, looking every 100 ms; only
  then is any figure read, so "last night" is never an earlier night's figure (HK14). A cancelled wait reads nothing.
  **Access**, read after that: `unavailable` → "Apple Health isn't available on this device."; `notConnected`, or
  still `loading` after the refresh → "Apple Health isn't connected in Priority One Workout. Connect it from the
  Readiness card on Today."; `accessOff` → `HealthCopy.accessOffGuidance` — each `unavailable` with exactly `status` and `message`, no
  figure. `connected` → `data`, every string made by the screen's own function, with the seam's locale: `readAt`
  (`ReadinessFormat.readAt`); `headline` (the verdict's label, or the learning, waiting or not-enough-data line), from
  `ReadinessVerdictLogic.assess` over the source's signals, deviations, strain and trends as of `lastRefreshed`, with
  the training load computed as Today computes it for the card (a failed read is logged and the context left out);
  only with a verdict, `comparedWith`, `reasons` (the green reason, then each flag's detail reason), `suggestion`,
  `notes` and `basedOn`; `trainingContext` with any outcome; `strain` — `line`, `signals` (one
  `ReadinessFormat.strainDetailLine` per signal off) and `reminder` — with signs of strain; and `signals`, one entry
  per signal the source has, in the screen's order (Sleep, HRV, Resting Heart Rate (asleep), Respiratory Rate, Wrist
  Temperature, Active Energy, Exercise Time, Blood Oxygen, Steps): `name`, `period` ("yesterday" for the day signals,
  "last night" for the rest), `value` and, with a baseline, `usual` — "no reading last night" with no reading, the
  display state's own copy when the signal is unavailable, and wrist temperature's value followed by "(sleeping)",
  never with a usual. A key with nothing to say is absent, never empty or null; a missing reading is never 0; no key
  holds a raw sample, a spread, a distance, a delta, a percent or a score.
- `get_readiness_history(days)` — the stored daily readiness records (`AgentHealthHistory`). `days`: an integer, read
  as 1 below 1 and as 90 above 90; missing or not an integer, 7. One read-only fetch on the loop's context — no
  insert, change or save — of the `ReadinessDay` records whose stored day key (`dayKey`, "yyyy-MM-dd") is on or after
  the key (`ReadinessRecordCoding.dayKey`) of the start of today less `days − 1` days in the seam's calendar (the last
  `days` local days, today included); the key, never the stored instant `day`, decides, so a record written in
  another time zone keeps its own day. A failed fetch is logged and thrown. No record → `empty` with
  "Priority One Workout has no readiness record for those days." Otherwise `data`: `days` (the number used), `daysWithRecord`,
  `verdictCounts` (exactly "Ready to train", "Take it easier" and "Rest today", 0 included, counting the listed
  readable records whose outcome is a verdict), `detailedRecords` and `records`, newest first by day key — each `date`
  (its day key), `weekday` (the full English day name of that date, from the key alone — parsed and named in
  Gregorian, en_US_POSIX and UTC, so never shifted by a time zone; absent when the key does not parse), then
  `headline`; with a verdict `reasons`, `suggestion`, `notes` and
  `basedOn`, built as `get_readiness` builds them from the record's own figures; `strain` with `line` and `signals`
  (no reminder) when it had strain readings; and `restingHeartRate` — "daily" for rule version 3 or below (Apple's
  daily value), else "asleep". A record the coding cannot read is listed with only `date`, `weekday` and `headline`
  "no readable record" and counts in no verdict. A day without a record is not listed; a past day never carries a
  training context. **The limit:** the result never runs over the loop's tool-result limit
  (`toolResultCharacterLimit`, read from `AgentConfiguration()`), so the loop never cuts it — when it would, the
  detail keys (`reasons`, `suggestion`, `notes`, `basedOn`, `strain`) are left out of the oldest records first, one
  record at a time, until it fits. Every readable record keeps `date`, `weekday`, `headline` and `restingHeartRate`
  (one the coding cannot read has only `date`, `weekday` and `headline`), and `daysWithRecord` and `verdictCounts`
  stay whole; `detailedRecords` is how many of the newest records keep their detail — `daysWithRecord` when
  everything fits.
- **The re-read after an answer.** A `get_readiness` call that used today's reading from memory (the first branch of
  "Which reading", no refresh) and returned `data` marks a re-read due on its seam, with that result
  (`recheckBaseline`; the latest such call wins). A call that awaited a refresh, an `unavailable` result and
  `get_readiness_history` mark nothing. Coach acts on the mark only for a TYPED turn — a continuation has no user
  text — whose exchange joined the thread with answer text (`CoachModel.startHealthRecheckIfDue`,
  `Agent/CoachModelHealthRecheck.swift`, called by settle). Settle completes first; then, in a task the model owns,
  the exchange shows the line "Checking Apple Health again…" (coach.md "The thread") and `AgentHealthReadiness.reread`
  awaits ONE `refresh()` of that seam's source and, while a refresh is still running, its end (as "Which reading"
  does), then builds `get_readiness`'s `data` result again with the same function, the same seam (source, clock,
  calendar, locale) and the model's context. `sameReading` compares it with the marked result, `readAt` left out; a
  source that is then not connected (an `unavailable` result) counts as different. **Equal:** the line becomes
  "Checked again at {time} — nothing changed", {time} the source's `lastRefreshed` in the seam's locale's short time
  style and its calendar's time zone, as `ReadinessFormat.readAt` formats its time; no provider call, no turn,
  nothing stored. **Different:** the line is removed, and at most one follow-up continuation starts ("Continuations
  and copy machinery", "The re-read start"). The re-read sends nothing itself and checks no consent; it stores
  nothing. The follow-up is a continuation, so its own `get_readiness` marks no re-read: one follow-up per answer at
  most, and never a second refresh from it.

Files: `Agent/AgentHealthToolExecutor.swift`, `Agent/AgentHealthSchemas.swift`, `Agent/AgentHealthSeam.swift`,
`Agent/AgentHealthReadiness.swift`, `Agent/AgentHealthHistory.swift`, `Agent/WriteToolExecutorComposite.swift`,
`Agent/CoachModelHealthRecheck.swift` (the re-read).

### Exercise matching

`ExerciseMatcher.match` runs over the full merged catalog, archived included: (0) exact normalized name; (0b)
the same with spaces removed ("dead lift" → Deadlift; reported as `exact`); (0c) NICKNAMES — a candidate whose
catalog nickname (`ExerciseDefinition.aliases`, carried on `ExerciseMatcher.Candidate.aliases`; a custom exercise
has none) equals the input normalized, or else joined ("ohp", "chin-up", "bench" → reported as `exact`; a nickname
two candidates share is ambiguous). The nickname step comes after both exact steps over the names, so an exercise's
own name always beats another's nickname (a custom named "Chins" wins "chins"), and before Soundex, so a nickname is
never a sound match; nicknames take part in no other step, so "press" stays ambiguous; (1) Soundex per token — the candidate
matched by the most input tokens wins, a tie is ambiguous; (2) Levenshtein — confident at similarity ≥ 0.60 with a
gap ≥ 0.20 to the next, or when it is the only candidate within 0.10 of a top ≥ 0.55; ambiguous when several are
within 0.10; below 0.55, a miss. Two candidates with the same name are ambiguous. `resolve_exercise` returns
`confident` (one match: id, name, `isArchived`, `matchedVia`, and `dimensions` — key, label, options, no default),
`ambiguous` (candidates; ask), or `empty`; its bundled candidates carry their catalog nicknames, its custom ones
none, and its result's shape is unchanged (`find_workouts` matches an exercise name through it, nicknames included).
Files: `Agent/ExerciseMatcher.swift`, `Agent/AgentToolRegistry.swift`. The nickname step is guarded by
`ExerciseMatcherNicknameTests` (P6, with the bundled catalog's own nicknames).

### Write tools and the command layer

**The command layer.** `WriteCommand` lists every write (41 cases) with its confirm class: 36 confirmable and 5
blocked (`disableAppLock`, `restoreReplaceBackup`, `eraseCoachData`, `restorePreRestoreSnapshot`,
`raiseSpendCap`), each blocked case with a redirect line (`uiRedirect`) taken from `CoachLimits` (the list of what
Coach cannot do, "System prompt and memory injection"), never typed in `WriteCommand`: `disableAppLock` the App Lock
line, `restoreReplaceBackup` and `restorePreRestoreSnapshot` the restore line, `eraseCoachData` the Coach-data line,
`raiseSpendCap` the spending-limit line; every confirmable command has none. The five stay blocked with no write
tool — `WriteToolExecutor.commands`, the command each write tool proposes, holds none of them and only confirmable
ones; guarded by `AgentWriteSlice2Tests` (P10). `WriteCommandExecutor` funnels every write through one
private `run(_:origin:confirmed:_:)`: `.userUI` and `.system` write unchanged (a tap is its own confirmation);
`.agent` + blocked throws `WriteGateError.blocked`; `.agent` + confirmable without a token throws
`confirmationRequired`. The one-card copy's write, `copyWorkout(session:sets:origin:confirmed:)` (command
`copyWorkout`), inserts the new finished workout and all its sets and saves once; a failed save takes every
inserted object back out and rethrows, so nothing of the copy is stored; it calls no notifier. The routine cards'
two writes save once each, through the one injectable save `saveBatchWrite` (an executor init parameter, default nil →
the context's own `save()`): `createRoutineWithEntries(name:entries:origin:confirmed:)` (command
`createRoutineWithEntries`) inserts the routine — its `sortOrder` the highest existing plus 1, as
`WorkoutRepository.createRoutine` gives it — and one `RoutineExercise` per entry (exercise id + canonical key) with
`orderIndex` 0, 1, 2 … in the card's order; `addRoutineEntries(to:entries:origin:confirmed:)` (command
`addRoutineEntries`) inserts one `RoutineExercise` per entry, `orderIndex` continuing after the routine's highest (0
when it has none), in the card's order. When the save throws, each takes every object it inserted back out (deletes
it from the context) and rethrows, so nothing of the card is stored, then or by a later save; `.agent` without a
token throws `confirmationRequired` and inserts nothing. Their bodies are `WriteCommandExecutorRoutineCards`, run only
inside `run`. The sets card's write, `logSets(_:in:origin:confirmed:)` (command `logSets`), saves once through the same
`saveBatchWrite`: it inserts every set it is given, stamps the session's `lastInteractionAt` once (an active session
only, as `logSet`), and saves; when the save throws it takes every inserted set back out (`context.delete`), puts
`lastInteractionAt` back and rethrows, so no set of the card is stored, then or by a later save. After a save that
worked it reschedules the stale-workout alert ONCE (`notifier.scheduleStaleWorkoutAlert()`, an active session, as
`logSet` does for one set); after a failed save it calls no notifier; it runs no rest timer. `.agent` without a token
throws `confirmationRequired(.logSets)` and inserts nothing. Its body is `WriteCommandExecutorSetsCard`, run only
inside `run`. The two delete cards (coach.md C22) add no command: the workout card uses `deleteSession` and the
exercise card `deleteVariation`, told apart from a discard (also `deleteSession`) by their payloads (`deleteWorkout`,
`deleteWorkoutExercise`). `deleteVariation(variationKey:from:origin:confirmed:)` takes the token as
`deleteSession` does — `confirmed: ConfirmedAgentWrite? = nil`, passed to `run` — so the session detail's `.userUI`
call is unchanged and `.agent` without a token throws `confirmationRequired(.deleteVariation)` and deletes nothing.
The token, `ConfirmedAgentWrite`, has a private initializer and is minted only inside
its own `confirm…` functions. Each re-resolves its target before minting; where there is no target to resolve, it
re-validates instead (`create_routine`, `create_custom_exercise` — the name rule and the validator run again);
`confirmStartSession` re-checks the one-active guard. `confirmCopyWorkout` re-checks the day, the one-active guard
and the card's exercises and keys, and never reads the source again (below). `confirmLogBodyweight` re-validates
nothing: the weight was checked at propose. `origin` is required at every call site. The blocked commands have no agent tool and no
executor body: `runBlocked` refuses an `.agent` caller with the redirect, and any other caller hits
`BlockedWriteError.hasNoExecutorBody` — only tests call it. Two kinds of write bypass the executor: voice-note
capture (attaching audio, inserting a voice-only note, applying a transcript), written in `VoiceNoteCapture` (the
logger's) and `VoiceNoteSessionCapture` (the finish screen's transcript after Save), and the rest timer's `restEndsAt`,
written in `ActiveWorkoutView`.

**Propose, then confirm.** A write tool never writes. It records a `WriteProposal` (stable id, command, payload,
Swift-built summary, state) on the turn's `WriteProposalSink` and returns `awaiting_confirmation` with the summary.
**The card's instruction.** Every `awaiting_confirmation` result also carries `instruction`, exactly: "The card is on
screen and says what will happen. Write nothing more, or at most ONE short sentence that says something the card does
not show: what you assumed or matched. Never restate the card. Never say anything is logged, saved or done: nothing
is saved until the user taps Confirm. No lead-in." It is added by ONE function, `AgentCardInstruction.attach(to:)`
(`Agent/AgentCardInstruction.swift`, the text its one constant `AgentCardInstruction.text`), at the one place every
write tool's result passes on its way back to the loop: `WriteToolExecutor.execute`, which wraps its private
`dispatch`. So every write tool carries it — `copy_workout` and `delete_weigh_in` too, and any write tool added
later — and no tool handler writes `instruction` itself. The existing result text is kept byte for byte (`summary`
and every other key unchanged) and the key is appended before the closing brace. Any other status (`error`,
`unavailable`, `rejected`, `empty_choice`, `ask_user`, …) and a result that is not a JSON object gain nothing. It
is TOOL-LEVEL guidance (CLAUDE.md "AGENT GUIDANCE IS LAYERED"): it rides the tool's result and stands in no
paragraph of the base prompt. Guarded by `AgentCardInstructionTests` (P11).
A `WriteProposal` also has `finishedWorkoutDate: String?` — the stored-day line of the FINISHED workout a set card is
offered for (`AgentPastWorkoutWords.dateLabel(for:)`), fixed at propose; nil on every other card. `change_set_rir`, `edit_set` and `delete_set` set it for a
set of a finished workout, `log_set` for a set added to one, and the two delete cards for theirs (below). The pure words of such a card (its dated summary, the
dated line after the tap, two refusal lines) are in `AgentPastWorkoutWords`, and their wording is owned by coach.md
"Confirmation cards".
The user's Confirm runs `CoachModel.confirmWrite`, which re-resolves through the matching `confirm…` function and
writes through the executor — no model round. `.gone` is used only by the three
set-target tools (`change_set_rir`, `edit_set`, `delete_set`); for every other tool a target gone or failing its
re-check at confirm → `.rejected(message)`. Neither writes anything. A `WriteResolveError` thrown at confirm
(before any write) resolves the card to `.rejected` with its line: a refused key → the validator's reason; an
undated card whose workout has finished → the approved finished-workout line; a `log_set` whose workout no longer
exists → the approved workout-gone line; a dated `delete_set` card whose set has become its variation's only set →
the only-set line (`WriteResolveError.onlySetOfVariation`); a dated `log_set` card whose variation has no set left in
its workout → the add line (`WriteResolveError.variationNotInWorkout`); a `log_set` card whose exercise is no longer
in the library at the tap (a custom exercise deleted while the card waited) → "That exercise no longer exists, so
nothing was changed." (`WriteResolveError.unknownExercise`'s `confirmRejectionMessage`), with no set stored and no
toast (all five lines: coach.md "Confirmation cards"). What the model hears at propose for an unknown exercise is
unchanged (`unknownExercise`'s `description`, an `"unavailable"` result — "Refusals" below). Any other
thrown error logs, toasts the text that names the card's own action and leaves the card pending; when it is a failed save
of a set write, an RIR change, a start or a finish, nothing is stored (below), so a second Confirm writes once. **Each card's text comes from
`CoachModel.failureText(for:)`** (`CoachModelFailureText.swift`), a pure, exhaustive switch over the card's PAYLOAD —
never its command, since the workout delete card shares `deleteSession` with a discard — onto the constants of
`FailureText` (`docs/features/settings-export.md` SE2), the same text the screens use for that action; each reads
"Couldn't … — please try again":
- `logSet`, `logSets`, `editSet` → "save the set"; `deleteSet` → "delete the set"; `setRIR` → "save the RIR";
- `startSession` → "start the workout"; `finishSession`, `copyWorkout` → "save the workout"; `discardSession` →
  "discard the workout"; `deleteWorkout` → "delete the workout";
- `deleteWorkoutExercise`, `deleteCustomExercise` → "delete the exercise"; every other custom-exercise card → "save the
  exercise";
- `deleteRoutine` → "delete the routine"; every other routine card → "save the routine";
- `writeExerciseNote` → "save the note"; `logBodyweight` → "save the weigh-in"; `deleteWeighIn` → "delete the weigh-in".

Several proposals in one turn are separate cards, each confirmed on its own. The cards' WORDING — titles,
summaries and refusal lines — is owned by `docs/features/coach.md` ("Confirmation cards").

**Refusals.** A tool refuses in one of two ways. Back to the model with NO card:
- missing or malformed arguments → `status: "error"` (every tool);
- the four set tools (`log_set`, a set of `log_sets`, `edit_set`, a change of `copy_workout`), their load read by
  `AgentLoadArgument` in this order: the old `loadKg` passed (any value) → `"error"` with "loadKg is not accepted: pass
  load, and loadUnit only when the user named a unit."; a `loadUnit` that is not exactly `kg` or `lbs` → `"error"` with
  "loadUnit must be kg or lbs."; a `load` that is not a JSON number (the string "225" is not) → `"error"` with "load
  must be a number." (`log_sets`: after its shape errors, for the first set refused, no card for any set; `copy_workout`:
  its malformed-argument answer, before every other);
- `log_set` with an unknown session or exercise → `"unavailable"`; its key refused by the validator →
  `"rejected"` with every dimension and its options; on a FINISHED workout, a valid key that no set of that workout
  has (matched by `variationKey`, never by `exerciseID`) → `"unavailable"` with the add line for that label (a
  variation already in the workout gets a dated card — below);
- `change_set_rir` / `edit_set` / `delete_set` on a set that does not exist → `"unavailable"`; `delete_set` on the
  only set of its `variationKey` in a FINISHED workout (`FinishedWorkoutEdit.deleteQuestion` answers `.exercise` or
  `.workout`) → `"unavailable"` with the only-set line for that set's label (a set of a finished workout otherwise
  gets a dated card — below);
- `edit_set` with an explicit load mode from another family, or a kg load on a stack or band set → `"error"`;
- `log_bodyweight` with a non-numeric weight → `"error"`;
- a taken routine or custom-exercise name (create, rename, unarchive) → `"rejected"`, naming the holder;
- `create_routine` with `entries` and `add_entries`: an entry without `exerciseId` → `"error"`; the first entry the
  key builder refuses → `"rejected"` with the builder's message, `entryIndex` (from 1) and `exerciseId`;
  `add_entries` on a routine that is gone → `"unavailable"` with "That routine is no longer available." (below);
- `log_sets`: a missing `sessionId`, `sets` missing, empty or not a list of objects, or a set without `exerciseId`,
  `variationKey` or `reps` → `"error"`; a FINISHED workout's id → `"error"` with a model-facing message naming
  `log_set` (several sets go only into the workout in progress; a set for a finished workout goes through `log_set`,
  one at a time); then each set in order as `log_set` checks one — an unknown session or exercise → `"unavailable"`
  with `log_set`'s message and `setIndex` (from 1), a key the validator refuses → `"rejected"` with its message,
  `exerciseId`, `dimensions` and `setIndex`. No card is recorded for any of them, not even one holding the valid sets
  (below);
- `copy_workout`: every answer but its one card — `"unavailable"`, `"ask_user"` and `"error"` (below);
- `delete_workout` and `delete_workout_exercise`: a missing parameter → `"error"`; no workout with that id →
  `"unavailable"` with "That workout no longer exists, so nothing was changed."; the workout in progress →
  `"unavailable"` with "That workout is still in progress. Coach can discard it, or delete its sets one at a time.";
  `delete_workout_exercise` with a key no set of that workout has (matched EXACTLY against the stored
  `variationKey`, never by `exerciseID`) → `"unavailable"` with "That exercise isn't in that workout, so nothing was
  changed." (below);
- `delete_weigh_in`: a missing or empty `entryId` → `"error"`; an `entryId` that names no stored weigh-in (an unknown
  UUID, or not a UUID) → `"unavailable"` with exactly "That weigh-in no longer exists, so nothing was changed."
  (below).

Every other refusal records a `.rejected` card the user sees (and returns its message to the model).

**A set of a finished workout: a card that names its date.** `change_set_rir`, `edit_set` and `delete_set`
re-read the set by its id at propose (`AgentPastWorkoutSets.proposeTarget`). When its workout is ACTIVE the card is
exactly today's, with no date. When its workout has FINISHED the card's summary is "{date} — " + the summary the
same tool builds today (`AgentPastWorkoutWords.datedSummary`; the date is the workout's stored-day line,
`AgentPastWorkoutWords.dateLabel(for:)` → `SessionFormatting.dateLabel(for:)` of `WorkoutDay` — the stored `dayKey`,
never the day of `startedAt`), the proposal carries that date in `finishedWorkoutDate`, and the `awaiting_confirmation`
result returns the dated summary; every other rule of each tool is unchanged, and nothing is stored at propose.
At confirm, `CoachModel.confirmWrite` passes `finishedWorkout: proposal.finishedWorkoutDate != nil` to
`confirmSetRIR` / `confirmSetEdit` / `confirmSetDelete` and on to `resolveSet`. A dated card writes only into a
finished workout: the set or its workout gone, or the workout active, → `.gone`, nothing written; a `delete_set` whose
set has become its variation's only set → `.rejected` with the only-set line, nothing written; otherwise the write
goes through the same `WriteCommandExecutor.updateSetRIR` / `updateSet` / `deleteSet`, origin `.agent`, with the
token minted in the same confirm function as before — so the workout never moves in time by the executor's own rule
(`docs/features/history.md` HI9: the set's `loggedAt`, the session's times and status unchanged, no notification
scheduled or cancelled, a deleted set takes nothing else). An undated card always writes only into the ACTIVE
workout: one that finished while it waited → `.rejected` with the approved finished-workout line. WHY: a card that
changes a finished workout must say WHICH workout, so it names the date; a card without the date was offered for the
workout in progress and never changes a finished one. A set card never deletes an exercise or a whole finished
workout — the only set of a variation is refused and the exercise delete named ("Ask Coach to delete the exercise
instead.") — because those deletes take the note and recording too (`docs/features/history.md` HI3, HI4): only the
red delete cards below delete them.

**The delete cards: a finished workout, or one exercise of it (coach.md C22).** `delete_workout(sessionId)` and
`delete_workout_exercise(sessionId, variationKey)` (`WriteToolExecutorWorkoutDelete.swift`) re-read the workout by its
id at propose and answer the refusals above with NO card. Otherwise `AgentWorkoutDeleteFacts` reads the workout's
sets (by ascending `orderIndex`) and notes STRICTLY — a fetch that fails gives NO card and `"error"` ("The app could
not read that workout, so no card was shown. Try again."), never a card whose words could leave out notes or
recordings that Confirm would still delete (the tap's snapshot holds set ids only) — and builds ONE pending card: the
workout card — command `deleteSession`,
payload `deleteWorkout(DeleteWorkoutArgs)` — or the exercise card — command `deleteVariation`, payload
`deleteWorkoutExercise(DeleteWorkoutExerciseArgs)`, its sets those whose stored `variationKey` is exactly the one
given. When EVERY set of the workout has that key, `delete_workout_exercise` records exactly the workout card
`delete_workout` would (same command, payload and summary) and adds `"note": "This is that workout's only exercise,
so the card deletes the whole workout."` to its `awaiting_confirmation` result. Each payload carries the session id,
THE SNAPSHOT — the ids of every set of the workout at propose (all variations, for the exercise card too) — and the
line after Confirm, built at propose; the proposal's `finishedWorkoutDate` is the workout's date line. The words are
`AgentWorkoutDeleteWords` (wording owned by coach.md "Confirmation cards"). Nothing is deleted at propose. At confirm,
`CoachModel.confirmWrite` calls `ConfirmedAgentWrite.confirmDeleteWorkout` / `confirmDeleteWorkoutExercise`, which
first run `AgentWorkoutDeleteCheck.check` — the workout gone → `.rejected` with the workout-gone line; its set ids now
not exactly the snapshot (a set added or deleted since, also one that made the card's exercise the only one) →
`.rejected` with "This card is out of date — nothing was changed."; it reads strictly, a failed fetch throwing — and
only then mint the token and delete through `WriteCommandExecutor.deleteSession` / `deleteVariation`, origin `.agent`:
History's own deletes, one all-or-nothing save, the recordings removed after it (`docs/features/history.md`
"Deleting"). Because the snapshot still holds the other variations' sets, the exercise card never cascades into the
whole workout. The card ends `.confirmed(verb: "Deleted")` — `CoachModel.confirmedVerb(for: WriteProposal)` gives
"Deleted" for the two delete payloads and the command's verb otherwise, so a discard still reads "Discarded"; the
continuation signal uses the same verb. A delete that throws goes to the last catch (the card's toast, above;
card pending).

**The weigh-in delete card (`delete_weigh_in`).** `delete_weigh_in(entryId)` (`AgentWeighInDeleteTool`,
`Agent/AgentWeighInDeleteTool.swift`) re-reads the weigh-in by the `id` `get_body_weight` gave it and answers the
refusals above with NO card. Otherwise it records ONE pending card per call — command `deleteBodyweightEntries`,
payload `deleteWeighIn(DeleteWeighInArgs)`: the entry's id and the line after Confirm, built at propose — and returns
`awaiting_confirmation` with the card's text; nothing is deleted at propose. The card names the weigh-in by its weight
in the display unit (`UnitConversion.formatWeight`, the Analytics weigh-in log's text), its date
(`SessionFormatting.dateLabel` of `loggedAt`) and its short time of day (formed as `get_body_weight` forms `time`); the
handler takes the display unit (the dispatch passes the executor's `displayUnitProvider`), the time zone, the locale
and the clock as parameters with the device's defaults. The words are `AgentWeighInDeleteWords` (wording owned by
coach.md "Confirmation cards"); the title "Delete this weigh-in?" makes the card red (`CoachCardLook`). At confirm,
`CoachModel.confirmWrite` calls `ConfirmedAgentWrite.confirmDeleteWeighIn`, the sole mint site: it re-reads the
weigh-in by id — gone → `.rejected` with "That weigh-in no longer exists, so nothing was changed.", nothing deleted —
and only then mints the token and calls `WriteCommandExecutor.deleteBodyweightEntries([entry], origin: .agent,
confirmed: token)`; the card ends `.confirmed(verb: "Deleted")`. **The token on the executor's delete:**
`deleteBodyweightEntries(_:origin:confirmed:)` from `.agent` without a token throws `confirmationRequired` and deletes
nothing; the Analytics log's `.userUI` swipe passes none, unchanged. **A failed save deletes nothing**, for every origin,
as `deleteSet` does it: first the context's own save stores its other pending changes; then the deletes; then the
delete's own save through the injectable `saveBatchWrite` (Coach passes `batchConfirmSaveFault`); when that save
throws, `context.rollback()` takes the deletes back and the error is rethrown, so the weigh-in stays stored and no later
save removes it. At Confirm the card then stays pending and the toast reads "Couldn't delete the weigh-in — please try
again", with the `[FitLog] ⚠️` log line. No workout is touched: a workout
keeps the body weight it stored when it started.

**A set added to a finished workout.** `log_set` resolves the session and the exercise and validates and
canonicalises the `variationKey` exactly as for the active workout (a missing session, an unknown exercise and a
refused key are answered as there). When the session has FINISHED (`AgentPastWorkoutAdds.finishedDate`) and at least
one set of that workout has the canonical `variationKey`, it records ONE pending card whose summary is "{date} — " +
today's log summary (`AgentPastWorkoutSets.summary`), carrying the date in `finishedWorkoutDate`, and the
`awaiting_confirmation` result returns the dated summary; when no set has that key — matched by `variationKey`
only, never by `exerciseID` (Flat and Incline bench are two) — there is NO card and `unavailable` with the add line
(`AgentPastWorkoutAdds.notInWorkoutLine`). Nothing is stored at propose. For an ACTIVE session `log_set` is
unchanged. At confirm, `CoachModel.confirmWrite` passes `finishedWorkout: proposal.finishedWorkoutDate != nil` to
`confirmLogSet` and on to `resolve`: with it, the workout gone → `.rejected` with the workout-gone line
(`sessionNotFound`); the workout ACTIVE → the same (it cannot happen in practice); no set of the variation left →
`.rejected` with the add line (`WriteResolveError.variationNotInWorkout`); otherwise the set is built by
`FinishedWorkoutEdit.addedSet` unchanged, through `AgentPastWorkoutAdds.addedSet` — its session, exercise,
`variationKey`, `attributes` and `loggedAt` from that variation's LAST set (highest `orderIndex`), `orderIndex` = the
workout's highest over ALL its sets + 1 — with the load fields `confirmLogSet` works out for every card
(`AgentBodyweightLoad` — a left-out load on a bodyweight exercise is 0 — then `resolveLoadMode`, then
`normalizedLoadFields`) and the card's reps, kind and RIR, and stored through the same
`executor.logSet(set, in: session, origin: .agent, confirmed: token)` call, the token minted in `confirmLogSet` as
before. The executor stamps no time and calls no notifier for a session that is not active, so the session changes
in no field (HI9); no rest timer runs. A failed save behaves as for every set write (toast, card pending, nothing
stored). `AgentPastWorkoutAdds` reads and builds only: no token, no clock, no write.

**The one-card copy: propose.** `copy_workout` (`AgentWorkoutCopyTool`; its schema `AgentWorkoutCopyToolSchema`)
parses its call into an `AgentWorkoutCopyRequest`: `durationMinutes` → those minutes, `durationSameAsSource` true →
the source's whole minutes, both → `"error"`, neither → not given; `noteMode` `keep` / `replace` (with `noteText`,
empty when absent) / `none`, absent → not given, any other value → `"error"`; a change without `setId` → `"error"`; a
change's `rir` as JSON null → cleared, an integer → that RIR, absent → unchanged; a missing or blank
`sourceSessionId` → `"error"`. It plans with `AgentWorkoutCopyPlanner` and answers in this order — the first that
fails is the answer, and NO proposal is recorded for any answer but the card:
1. the planner's source refusals — no such workout, not finished (the workout in progress named as the source is
   answered here), no set → `"unavailable"` with the planner's line;
2. a workout in progress (`ConfirmedAgentWrite.activeSession`) → `"unavailable"` with `alreadyActiveMessage`;
3. the planner's other answers, in its own order: a refusal → `"unavailable"` with its line; an error → `"error"`;
   an ask → `"ask_user"` with `missing` (`"duration"` and/or `"note"`, duration first), `sourceNote` (the source's
   trimmed text note, delimited exactly as `get_session_detail` delimits a note — "⟦USER_NOTE⟧ … ⟦END_USER_NOTE⟧" —
   or null), `sourceDurationMinutes` (whole minutes, or null) and a model-facing `message` to ask the user in ONE
   question for everything missing;
4. a plan → ONE pending card: command `copyWorkout`, payload `.copyWorkout(AgentWorkoutCopyCard)` — the plan and
   `madeAt`, the moment the card was made — and summary `AgentWorkoutCopyWords.cardText(for:today:displayUnit:)` for
   `madeAt` in the user's unit; the result is `"awaiting_confirmation"` with the same text. Nothing is stored at
   propose.

**The one-card copy: confirm.** `CoachModel.confirmWrite` (through `CoachModelCopyCard.swift`) calls
`ConfirmedAgentWrite.confirmCopyWorkout` — the only mint site for the copy — with the card, the moment of the tap,
the context and an executor. It checks in this order, writing nothing on a refusal: the local day of `madeAt`
differs from the local day of the tap (`DateFormatter.localDayKey`) → `.rejected` with the out-of-date line; a
workout is in progress → `.rejected` with the already-active line; a row to save whose exercise is no longer in the
library (`ExerciseCatalog.exercise(id:)`, built-in and custom, archived included) or whose key
`VariationKeyValidator` now refuses → `.rejected` with the out-of-date line. Otherwise it builds the objects from the
card's plan at the moment of the tap (`AgentWorkoutCopyBuilder.build(plan:now:in:)`), mints the token and calls
`WriteCommandExecutor.copyWorkout(session:sets:origin: .agent, confirmed:)`. Confirm never reads the source workout
again: what the card carries is what is saved. The confirmed verb is "Copied". A save that throws reaches the
last catch: the toast "Couldn't save the workout — please try again", the card stays pending, nothing is stored (the executor
takes its inserts back out), and a second Confirm writes once. `CoachModel` has two test seams, both
production-neutral: `copyConfirmClock` (the moment of the tap; production: the clock) and `copyConfirmSaveFault`
(handed to the executor's `saveCopyWrite`; production: nil).

**One live copy card.** At settle, right after a new exchange is attached, when it holds a pending copy card its
LAST one stays pending and every other pending copy card in the thread — in an earlier exchange, or earlier in the
same turn — becomes `.rejected` with the out-of-date line and stays in the thread. After a confirmed copy, every
other pending copy card does the same, before the continuation check. Pending cards of every other kind are never
touched. A retired card is no longer pending, so Confirm on it writes nothing. A confirmed copy then starts the usual
continuation (its signal "Copied: " + the card's summary, whose first line is "Copy of …"). Cancel, like on every
card, runs `cancelWrite`: a PENDING card becomes `.cancelled` and stays in its exchange, dimmed, with "Cancelled —
nothing was changed." (coach.md "Confirmation cards"); a card that is not pending is left as it is; Cancel writes
nothing and starts no turn and no continuation. A cancelled card is not pending, so Confirm on it does nothing and
the one pending-card rule does not count it. Its words are `AgentWorkoutCopyWords`. It is the only copy
Coach makes (coach.md C20).

**The routine cards: propose.** `create_routine` takes an optional `entries` — objects of `exerciseId` and
`attributes` (option by dimension key, as `add_entry` takes them). With `entries` absent or empty the tool is exactly
as before (its checks; command `createRoutine`, payload `.createRoutine`, "Create routine “{name}”"). With one entry
or more it answers in this order — the first failure is the answer, and NO card is recorded for any answer but the
last: a missing `name` → `"error"`; a blank name → the `.rejected` card with "A routine needs a name." as before; a
taken name → `"rejected"` with `RoutineNameRule.agentCreateTakenMessage`, `existingRoutineId` and
`existingRoutineName`, no card; an entry without `exerciseId` → `"error"`; each entry in order through
`RoutineEntryKeyBuilder.build(exerciseID:attributes:)` — the first it refuses → `"rejected"` with its message,
`entryIndex` and `exerciseId`; otherwise ONE pending card: command `createRoutineWithEntries`, payload
`.createRoutineWithEntries(CreateRoutineWithEntriesArgs)` (the trimmed name and the entries in order), summary
`AgentRoutineCardWords.routineCardText`, and `"awaiting_confirmation"` with the same text. `add_entries(routineId,
entries)` (both required) answers in this order, NO card for any answer but the last two: a missing `routineId`,
`entries` missing or empty, or an entry without `exerciseId` → `"error"`; the routine gone → `"unavailable"` with the
routine-gone line and NO card (unlike `add_entry`, which records its refused card); each entry through the key builder
→ `"rejected"` as above; exactly ONE entry → exactly `add_entry`'s pending card (command `addRoutineEntry`, payload
`.addEntry`, `summaryForAddEntry`); two or more → ONE pending card: command `addRoutineEntries`, payload
`.addRoutineEntries(AddRoutineEntriesArgs)` (the routine id and the entries in order), summary
`AgentRoutineCardWords.addCardText`, and `"awaiting_confirmation"` with that text. Nothing is stored at propose. The
cards' words are owned by coach.md "Confirmation cards".

**The routine cards: confirm.** `CoachModel.confirmWrite` has one branch per payload, mapping outcomes as the other
routine branches do, and checks at the tap, writing nothing on a refusal. The routine card
(`ConfirmedAgentWrite.confirmCreateRoutineWithEntries`): a blank name → `.rejected` with the empty-name line; the name
taken meanwhile → `.rejected` with the taken line; an entry whose exercise is no longer in the library
(`ExerciseCatalog.exercise(id:)`, built-in and custom, archived included) or whose key the builder now refuses →
`.rejected` with "This card is out of date — nothing was changed." (`AgentRoutineCardEntry.keyedAtTap`). The
add-exercises card (`confirmAddRoutineEntries`): the routine gone → `.rejected` with the routine-gone line; an entry no
longer valid → the out-of-date line. Otherwise the function mints and calls ONE executor method above, origin
`.agent`; the verbs are "Created" and "Added", then the usual continuation. A save that throws reaches the last
catch: the toast "Couldn't save the routine — please try again", the card stays pending, nothing is stored, and a second Confirm
writes once. `CoachModel` has one production-neutral seam, `batchConfirmSaveFault` (handed to the executor's
`saveBatchWrite`; production: nil), used by the sets card (below) and the weigh-in delete card (above) too.

**The sets card: propose.** `log_sets(sessionId, sets)` (both required; `WriteToolExecutorSetsCard.swift`) takes each
set as `log_set` takes one — `exerciseId`, `variationKey` and `reps` required, `rir` (integer or null), `setKind`
(`working` / `warmup`, default working) and `load` and `loadUnit` optional, each meaning what it means in `log_set` (the
load converted to kilograms once, per set, as `log_set` converts it) — and answers in this order, NO card for any answer
but the last two: the shape errors, a set's load refusal, the finished workout, and each set's resolve and key (all
under "Refusals" above); a key that differs only in formatting is tidied to the canonical key. Exactly ONE set
→ exactly `log_set`'s pending card for it (command `logSet`, payload `.logSet(LogSetArgs)` with the canonical key,
`ConfirmedAgentWrite.summary(for:displayUnit:)`, no `finishedWorkoutDate`); two or more → ONE pending card: command
`logSets`, payload `.logSets(LogSetsArgs)` (the session id and the sets in the given order, each with its canonical
key), summary `AgentSetsCardWords.cardText(sets:displayUnit:)` in the user's unit, and `"awaiting_confirmation"` with
that text. Each set's text is cut from the single card's summary, so the two never drift. Nothing is stored at
propose. The card's words are owned by coach.md "Confirmation cards".

**The sets card: confirm.** `CoachModel.confirmWrite`'s `.logSets` branch calls `ConfirmedAgentWrite.confirmLogSets` —
the sets card's only mint site. At the tap, in this order, writing NOTHING on a refusal (not even the sets still valid):
`resolve` for every set — the workout gone (`sessionNotFound`), no longer in progress (`sessionNotActive`), a set's
exercise no longer in the library (`unknownExercise`; `ExerciseCatalog.exercise(id:)`, built-in and custom) — then
every set's key through `VariationKeyValidator` (`invalidVariation`); each `WriteResolveError` reaches `confirmWrite`'s
catch, which resolves the card to `.rejected` with its `confirmRejectionMessage` and no toast. Every set is checked
before any is built. Otherwise `setsCardSets` builds one `WorkoutSet` per set of the card exactly as `confirmLogSet`
builds one for the workout in progress (`AgentBodyweightLoad` — a left-out load on a bodyweight exercise is 0 —
then `resolveLoadMode(loadKind:externalLoadKg:)`, `normalizedLoadFields`, `attributes` from the canonical key, the
exercise, key, reps, RIR, kind, load mode, stack and band fields), with
`orderIndex` the workout's highest (0 when none) plus 1, plus 2 … in the card's order; the function mints ONE token
and calls `WriteCommandExecutor.logSets` once, origin `.agent`. The verb is "Logged"; the line after Confirm is
`AgentSetsCardWords.confirmedLine` (coach.md), the summary unchanged; a second tap writes nothing. A save that throws
reaches the last catch: the toast "Couldn't save the set — please try again", the card stays pending, no set is stored,
and a second Confirm stores each set once.

**A failed set write is undone.** When the save of `WriteCommandExecutor.logSet`, `updateSet` or `deleteSet` throws,
the method undoes its OWN change before rethrowing the same error — for every origin, so the logger's taps and
Coach's `log_set`, `edit_set` and `delete_set` confirms alike: a log takes the new set back out (`context.delete` of
the unsaved set, which discards it) and puts the session's `lastInteractionAt` back only when it stamped it (an
active workout; a log into a finished one leaves it untouched, `docs/features/history.md` HI9); an edit of an active
workout puts back the nine values it changed (`loadMode`, `externalLoadKg`, `stackPosition`, `bandLabel`, `reps`,
`setKind`, `rir`, `loggedAt` and the session's `lastInteractionAt`), an edit of a finished workout changes and puts
back only the seven field values (no `loggedAt`, no `lastInteractionAt`), as they were in memory just before the
write; a delete first saves the context's other pending changes with the context's own `save()` (if that fails, the
error is rethrown and nothing was deleted), then deletes and saves through `saveSetWrite`, and when that save throws
it calls `context.rollback()`, which then has only the delete to discard, so the set stays. A log and an edit never roll back. Every other pending
change of the context survives each of the three, and no later save — another write's, or SwiftData's autosave — stores the
failed change. The three methods save through an injectable `saveSetWrite` (default nil → the context's own
`save()`); no other method uses it. At a failed `log_set`, `edit_set` or `delete_set` confirm the card stays pending
and nothing is stored. The screens' side is owned by `docs/features/logger.md` ("Failures").

**A failed start, finish or RIR change is undone.** When the save of `WriteCommandExecutor.startSession`, of either
`finishSession` or of `updateSetRIR` throws, the method undoes its OWN change by hand before rethrowing the same error,
for every origin — the screens' taps and Coach's `start_session`, `finish_session` and `change_set_rir` confirms alike:
a start takes the new workout back out (`context.delete` of the unsaved session); the plain finish puts `status` and
`finishedAt` back to what they were before the call; the finish with a note and a recording also `note`, `audioPath` and
`durationSec`; an RIR change puts the set's `rir` back. None of them rolls back, so every other pending change of the
context survives, and no later save stores the failed change; no notifier call follows a failed save. The four methods —
and no other — save through one injectable save, `saveSessionWrite` (an executor init parameter, default nil → the
context's own `save()`). `CoachModel` hands it its production-neutral seam `sessionConfirmSaveFault` (production: nil);
the screens' simulator-only fail-once seam is owned by `docs/features/logger.md` ("Failures"). At a failed
`start_session` or `finish_session` confirm the card stays pending, and because nothing is left behind — no workout in
progress after a failed start, no finished one after a failed finish — the re-check of a second Confirm passes and it
starts or finishes the workout once, never `.rejected`.

**Notification side effects come with the write.** A confirmed `start_session`, `finish_session`,
`discard_session`, `log_set` or `edit_set` goes through the same `WriteCommandExecutor` method the screens
use, and that method carries the screens' notification side effects: a start asks for notification
permission (as Today's start does) and schedules the stale-workout alert; a finish or discard of the active
workout cancels the stale-workout and rest-done alerts; a set logged or edited in the active workout
reschedules the stale-workout alert. A confirmed sets card (`logSets`) reschedules it ONCE for all its sets. Each
runs only after the save succeeds. The rules are owned by
`docs/features/notifications.md` (NO2, NO4).

**The set tools' load: as the user said it, converted once by the app.** The four set tools (`log_set`, each set of
`log_sets`, `edit_set`, each change of `copy_workout`) take the load as the user said it: `load` (a number; omitted or
0 = bodyweight on a bodyweight-added exercise, positive = added load, negative = assistance; for `edit_set` and a copy
change omitted = unchanged) and `loadUnit` (`kg` or `lbs`), passed ONLY when the user named a unit. The app converts it
ONCE, at propose, when the card is made (`AgentLoadArgument`): `UnitConversion.fromDisplay(load, unit:)` in `loadUnit`
when it was passed, else in the user's display unit — no other rounding or conversion. The card's arguments still carry
kilograms (`loadKg` inside the app: `LogSetArgs`, `SetEditArgs`, `AgentWorkoutCopyChange`), and nothing after
propose converts again. **A left-out load on a bodyweight exercise is bodyweight:** for `log_set` (the workout in
progress or a finished one) and `log_sets`, `load` left out or null on an exercise of load kind `externalAdded`
(Pull-up, Dip, a custom exercise of that kind) is 0 kilograms, by the one rule `AgentBodyweightLoad`
(`Agent/AgentBodyweightLoad.swift`). The card's `loadKg` stays nil, as the model gave it; the rule is applied to the
card's text ("BW × 8") and again at Confirm, which stores `externalLoadKg` 0 and `loadMode` `bodyweight` — so a card
kept from before the rule stores the same. On an `external` exercise a left-out load stays no load: the card reads
"— × 5", stored nil and `external`. On stack and band exercises it changes nothing. Each schema holds `load` and
`loadUnit` (enum `kg`, `lbs`) and no `loadKg`; each description tells the model to pass the number as the user said it,
the unit only when they named one, and NEVER to convert a load itself. The old `loadKg` is refused ("Refusals" above).

**The tools** (`WriteToolExecutor`, behind `CompositeToolExecutor` with the read registry; 29 in all):
- **`log_set(sessionId, exerciseId, variationKey, reps, rir?, setKind?, load?, loadUnit?)`** — checks the session and
  exercise exist, then `VariationKeyValidator`: a key that changes meaning (missing, unknown or doubled dimension,
  invalid value, wrong exercise, strays on a no-dimension exercise) is refused with every dimension and its
  options; a formatting variant is tidied to the canonical key. Re-checked on confirm. Load mode, normalized load
  fields, `orderIndex` and `attributes` are computed by Swift at confirm. `rir` is nullable; 0 means failure. On a
  FINISHED workout it adds a set only to a variation already in it, with a dated card (above). Its description
  offers a finished workout ONLY when the user asked to add a set to a past workout they named, with that workout's
  session id and a `variationKey` as `get_session_detail` shows it, and says never to pick a finished workout
  because none is active (offer `start_session`); its `sessionId` parameter names both. It ends by pointing to
  `log_sets` for two or more sets in the workout in progress (ONE card), never several `log_set` calls.
- **`log_sets(sessionId, sets)`** — several sets of the ACTIVE workout in ONE card (one set: `log_set`'s card); each
  set `{exerciseId, variationKey, reps, rir?, setKind?, load?, loadUnit?}`, its fields described as `log_set`'s. Its checks, its
  card and its Confirm: above ("The sets card"). Its description says it never writes but shows ONE card that lists
  every set, one tap saving all or none; to use it whenever the user asks for two or more sets, passing `sets` in the
  order they were done, with `log_set`'s variation rules for every set (ask when a dimension was not given; reuse an
  exercise's only variation in this workout); and that a set for a FINISHED workout goes through `log_set`, one at a
  time.
- **`change_set_rir(setId, rir)`**, **`edit_set(setId, load?, loadUnit?, reps?, setKind?, loadMode?)`**,
  **`delete_set(setId)`** — the target is the set's id only, re-read at propose and confirm: for the workout in
  progress, the `id:` in the ACTIVE WORKOUT SESSION context; for a FINISHED workout, the `id` in
  `get_session_detail`'s `setRefs`, and the card names the workout's date (above). The descriptions say both, and
  `delete_set`'s that a finished workout's only set of a variation cannot be deleted there and that
  `delete_workout_exercise` takes it, with a card for the whole exercise. `edit_set`
  changes only the fields supplied, leaves the rest unchanged and never
  touches RIR (that is `change_set_rir`'s job). It keeps the set's load family: a kg change re-derives the mode within the family (a dip or pull-up's added weight is in
  family); an explicit mode from another family, or kg on a stack or band set, is refused. A same-family mode that
  differs from the set's, or an unknown mode string, is not refused (known issue). The delete card names exercise,
  load × reps and position.
- **`start_session()`** — no parameter (`{"type":"object","properties":{},"additionalProperties":false}`;
  `StartSessionArgs` has no field). One active session at most, checked at propose and confirm; built by
  `SessionFactory`, as the UI does. Always a plain fresh start with no set: a call that still passes
  `sourceSessionId` is not refused — the argument is ignored, the card is the plain "Start workout for today
  ({date})", and its confirm reads no source. Its description ends "To copy a past workout use copy_workout, never
  this tool."
- **`copy_workout(sourceSessionId, durationMinutes?, durationSameAsSource?, noteMode?, noteText?, changes?,
  leaveOut?)`** — only `sourceSessionId` is required; `noteMode` is one of `keep`, `replace`, `none`; each change is
  `{setId, reps?, load?, loadUnit?, setKind?, rir?}` (`load` and `loadUnit` as in `edit_set`, converted to the change's
  kilograms at propose; `rir` null clears it);
  `leaveOut` lists set ids; the ids come from `get_session_detail`'s `setRefs`. Its description says the duration and
  the final note are the user's — passed only when the user said them, never chosen or assumed; called without a
  missing one, then the user asked for everything missing in ONE question — that a copy cannot add a set or change a
  set's exercise or variation, and never to say a change was made unless the card shows it. One card, its answers
  and their order: above.
- **`finish_session(sessionId, note?)`** — active only; the card names date and set count, and the note verbatim.
  The note is text only (no recording) and is added only when the user asks for one. An empty workout gets two
  cards, finish anyway and discard; the empty check is the shared `WorkoutRepository.isSessionEmpty`, which the
  two UI finish paths (`TodayView`, `FinishWorkoutSheet`) also use.
- **`discard_session(sessionId)`** — active only; a hard delete through the UI's cascade; the card says it cannot
  be undone. Its description says a FINISHED workout is deleted with `delete_workout`, never with this tool.
- **`delete_workout(sessionId)`** — ONE red card for ONE FINISHED workout; its checks, card and Confirm: above ("The
  delete cards"). Its description says it never deletes but shows one red card naming the workout and saying it
  cannot be undone; to use it only when the user asked to delete a past workout and it is clear which (its session id
  from `get_training_summary` or `get_session_detail`), to ASK when more than one could be meant, one workout per
  call; and that the workout in progress goes through `discard_session`. Parameters: `sessionId` only, required.
- **`delete_workout_exercise(sessionId, variationKey)`** — ONE red card for one exercise variation of a FINISHED
  workout (its only exercise: the workout card); both parameters required. Its description says it never deletes but
  shows one red card; to pass the `variationKey` exactly as `get_session_detail` shows it, deleting only the variation
  the user named (flat and incline bench are two) and ASKING when unclear; and that for the workout's only exercise
  the card deletes the whole workout and says so.
- **`write_exercise_note(sessionId, exerciseId, variationKey, text)`** — active session only. The key is snapped
  to the session's logged variations: an exact match is used; with one logged variation any other key snaps to
  it; with several it refuses; with none it refuses (a note needs a logged set). Empty text clears; empty text
  with no existing note is refused (a `.rejected` card); clearing a note with a
  recording keeps the recording. The card shows the text verbatim.
- **`log_bodyweight(weight)`** — weight in the display unit, stored in kg, dated now; only a non-positive or
  non-finite value is refused; below 20 kg or above 120 kg the card adds a caution line. Its description says a past
  weigh-in cannot be backdated or edited, and that `delete_weigh_in` deletes one.
- **`delete_weigh_in(entryId)`** — ONE red card for ONE weigh-in; its checks, card and Confirm: above ("The weigh-in
  delete card"). Parameters: `entryId` only, required (the `id` of a weigh-in from `get_body_weight`). Its description
  says it never writes but shows one red card naming the weigh-in's weight, date and time and saying it cannot be
  undone; to read the weigh-ins with `get_body_weight` first and pass that entry's `id`, never guessing one and never
  showing one to the user; one weigh-in per call, ASKING when more than one could be meant; and that a workout keeps
  the body weight it stored when it started, so deleting a weigh-in does not change a logged workout's volume.
- **Routines:** `create_routine(name, entries?)`, `rename_routine`, `delete_routine`, `reorder_routines`, `add_entry`,
  `add_entries(routineId, entries)`, `remove_entry`, `reorder_entries`. Names follow `RoutineNameRule` (case, spaces
  and punctuation ignored; a blank name refused). `add_entry` builds the key from option values through the shared
  validator, refusing a missing dimension; its description's ask rule opens "Unless the user gave the exact option
  for every dimension:" — it names no continuation note (A31). `create_routine`'s optional `entries` (each `exerciseId` and `attributes`,
  as `add_entry` takes them) makes ONE card that creates the routine with every exercise; `add_entries` makes ONE card
  that adds several exercises to one routine (one entry: `add_entry`'s card) — both above ("The routine cards"). Their
  descriptions tell the model to pass every exercise the user named in one call and to ask ONE question covering every
  exercise when an option was not given; `add_entry`'s ends by pointing to `add_entries` for two or more. Reorders need
  an exact permutation; `remove_entry` checks the entry belongs to the routine. The `delete_routine` card states the
  entry count and that it cannot be undone. **Where a routine's id comes from:** the descriptions of
  `rename_routine`, `delete_routine`, `add_entry` and `add_entries` say "the routine's id (from resolve_routine when
  the user named the routine, or from create_routine's reply for a routine just created — never picked from
  list_routines yourself)", and their `routineId` parameter ends "from resolve_routine or list_routines.";
  `remove_entry`'s says both ids come from `resolve_routine` when the user named the routine, else from
  `list_routines` (each entry carries its own id), and `reorder_entries`' the same of the entry ids. `reorder_routines`
  (every routine's id, from `list_routines`) and `create_routine` are unchanged. Guarded by `AgentRoutineIdWordsTests`
  (P17, string-level).
- **Custom exercises:** `create_custom_exercise` (validated by `CustomExerciseCreateValidator`; the load type is
  derived from the load kind; the model never authors the id or dimension keys), `rename_custom_exercise`,
  `set_custom_exercise_defaults`, `set_custom_exercise_dimensions` and `set_custom_exercise_loadKind`
  (refused once any set uses the exercise; the load-kind change also updates the derived load type, in the same
  save), `delete_custom_exercise` (refused once used, naming archive),
  `archive_custom_exercise`, `unarchive_custom_exercise` (refused when its name is now taken). Names follow
  `CustomExerciseNameRule`; built-in ids resolve to nothing. "Used" means `WorkoutRepository.referenceCount`, which
  counts `WorkoutSet` rows only: a custom exercise used only in a routine is deletable, and its routine entries
  keep the id (their label falls back to the raw id).
- **Two variations at most** (`create_custom_exercise`, `set_custom_exercise_dimensions`): a call with more than
  `CustomExerciseVariationLimit.maxDimensions` (2) dimension rows returns `"unavailable"` with exactly "An exercise
  can have up to two variations." and records NO card, not even a rejected one. The check
  (`CustomExerciseVariationLimit.refusal(dimensionCount:)`, `Agent/CustomExerciseVariationLimit.swift`) counts the
  rows the call passed and runs right after they are read, before anything else — before the fractional-rest check
  on create; before the gone and frozen checks on set-dimensions. With two or fewer both tools go on as before. The
  rule holds on Coach's path only; the custom-exercise screen is unchanged (exercise-catalog.md). Guarded by
  `AgentCustomExerciseVariationLimitTests` (P7).
- **Variation rows that can't be used** (`create_custom_exercise`, `set_custom_exercise_dimensions`): a variation with a
  name but no options, and two variations with the same name (the rule is `CustomExerciseInput.resolveDimensions`, the
  custom-exercise screen's own; exercise-catalog.md "The Exercises screens") → a `.rejected` card with the line, returned
  to the model as `"rejected"`, at propose; checked again at confirm → `.rejected`, nothing written. A name without
  options is reported first. Both lines come from one function, `CustomExerciseCreateValidator.dimensionRefusal(_:)`,
  rows counted from 1: "Variation 1 has a name but no options — give it at least one option, or remove it." and
  "Variations 1 and 2 have the same name — give each its own name." Guarded by `WrongNumbersCoachVariationNamesTests`.
- **Custom-exercise defaults** (`create_custom_exercise`, `set_custom_exercise_defaults`): `increment` is given in
  the user's DISPLAY unit, exactly as `log_bodyweight` takes its weight, and Swift converts it to the stored kg with
  `UnitConversion.fromDisplay` — the custom-exercise screen's own conversion — so the model does no unit arithmetic;
  `restSeconds` is in seconds. On `set_custom_exercise_defaults` both are optional, at least one required (neither →
  `"error"`, no card), and an omitted field keeps its STORED value, read again at confirm — never a default, never a
  guess. Both tools accept only the screen's ranges, checked in the display unit at propose and again at confirm: an
  increment of 1–100 lb in whole pounds or 0.5–45 kg in steps of 0.5, a rest of 30–600 s in steps of 15 (a
  fractional rest is refused, never truncated). Outside them → a `.rejected` card with the exact line, returned to the
  model as `"rejected"`. The cards' wording is owned by coach.md.

Files: `Agent/WriteCommand.swift`, `Agent/WriteCommandExecutor.swift`,
`Agent/WriteCommandExecutorRoutineCards.swift` (the routine cards' one-save bodies),
`Agent/WriteCommandExecutorSetsCard.swift` (the sets card's one-save body), `Agent/WriteToolExecutor.swift`,
`Agent/WriteToolExecutorSetsCard.swift` (`log_sets`), `Agent/WriteToolExecutorArgumentNumbers.swift` (the
custom-exercise tools' number readers), `Agent/CustomExerciseVariationLimit.swift` (the two-variation limit and its
line), `Agent/AgentSetsCardArgs.swift` (the sets card's payload and its `sets`
argument), `Agent/AgentSetsCardWords.swift` (its words), `Agent/ConfirmedAgentWriteSetsCard.swift` (its sets, built at
the tap), `Agent/ConfirmedAgentWriteGateErrors.swift` (`WriteGateError`, `BlockedWriteError`),
`Agent/ConfirmedAgentWriteResolveError.swift` (`WriteResolveError`), `Agent/WriteToolExecutorWorkoutDelete.swift`
(`delete_workout`, `delete_workout_exercise`), `Agent/AgentWorkoutDeleteArgs.swift` (the delete cards' payloads),
`Agent/AgentWorkoutDeleteFacts.swift` (what a delete card reads, and the cards it builds),
`Agent/AgentWorkoutDeleteWords.swift` (their words), `Agent/AgentWorkoutDeleteCheck.swift` (their checks at the tap),
`Agent/CoachModelConfirmedVerb.swift` (the confirmed verbs),
`Agent/CoachModelFailureText.swift` (each card's failure text),
`Agent/WriteToolExecutorRoutines.swift` (`add_entry`, `remove_entry`, `reorder_entries`, the routine card's propose and
`add_entries`), `Agent/AgentRoutineCardArgs.swift` (the routine cards' payloads, entries and their tap-time keys),
`Agent/AgentRoutineCardWords.swift` (their words), `Agent/ConfirmedAgentWriteRoutineWords.swift` (the routine-entry
lookup, lines and summaries), `Agent/WriteToolExecutorProposal.swift` (`WriteProposal`),
`Agent/WriteToolExecutorComposite.swift` (`CompositeToolExecutor`), `Agent/WriteToolExecutorSink.swift`
(`WriteProposalSink`), `Agent/AgentPastWorkoutWords.swift`, `Agent/AgentPastWorkoutAdds.swift`,
`Agent/ConfirmedAgentWriteArgs.swift` (the set, session, note and weigh-in args),
`Agent/ConfirmedAgentWriteBodyweight.swift` (the weigh-in log card's checks and words),
`Agent/AgentWeighInDeleteTool.swift` (`delete_weigh_in`'s handler and its payload, `DeleteWeighInArgs`),
`Agent/AgentWeighInDeleteWords.swift` (its words),
`Agent/ConfirmedAgentWriteCustomExerciseArgs.swift` (the custom-exercise args),
`Agent/AgentWorkoutCopyTool.swift` (`copy_workout`'s schema and handler), `Agent/AgentWorkoutCopyCard.swift` (the
card's payload and the confirm outcome), `Agent/CoachModelCopyCard.swift` (the copy's confirm and one live copy
card), the one-card copy's planner, words and builder (`Agent/AgentWorkoutCopy*.swift`),
`Agent/ConfirmedAgentWrite.swift`, `Agent/VariationKeyValidator.swift`, `Agent/RoutineEntryKeyBuilder.swift`,
`Agent/CustomExerciseCreateValidator.swift`, `Utilities/NameRule.swift`, `Utilities/SessionFactory.swift`.

### Continuations and copy machinery

- **Continuations.** After a confirmed write, `CoachModel.maybeStartContinuation` runs one continuation turn —
  unless a card is still pending in the latest exchange, a run is in progress, or `continuationDepth` has reached
  `maxConsecutiveContinuations` (2). A confirm and a typed message reset the depth (an Allow tap too, below);
  firing a continuation increments it. Rejects, gone cards and cancels never continue; cancelling a pending card
  turns it `.cancelled` in its place (it stays in its exchange) and does nothing else, and a cancelled card is not
  pending, so it never blocks the continuation another card's Confirm starts. The continuation goes through `performContinuation`, so it has the same
  consent, spend and turn accounting as a user turn; it persists an empty `userText`. Its signal
  (`CoachModel.continuationSignal(forConfirmed:)`, `Agent/CoachModelContinuationSignal.swift`) is the same after
  every confirmed card, {verb} being `confirmedVerb(for:)` and {summary} the card's summary, exactly:
  "CONTINUATION — there is no new user message. The user just tapped Confirm on a card and the app saved it:
  {verb}: {summary}
  The user's request is earlier in this conversation. Check the current state in the ACTIVE WORKOUT SESSION context
  and in the CARDS note below, then do exactly ONE of these: if the request still needs something that no card
  shows as SAVED or WAITING, propose ALL of it now — in ONE card wherever a tool takes several items, never one card
  for each item — never proposing again what a card shows as SAVED or WAITING, and never starting a new workout
  while one is active; or, if the request is now fully done, write NOTHING: reply with no text at all and propose
  nothing." (three lines). There is no one-step rule: Coach proposes all that remains.
- **A silent follow-up shows nothing.** The continuation still runs after every confirmed card that leaves no card
  waiting. When it returns no text, no card and no Health ask, the loop ends it `completed` (a round with no tool
  calls is a finished answer, even with empty text) and `settle` adds nothing: no exchange joins the thread (the
  thread's rule needs text, a card or a Health ask), `reason` and `reasonFollowUp` stay nil, and the phase is
  `completed`. Its `AgentTurn` is still recorded, with an empty `userText` and an empty answer. Guarded by
  `CoachSilentFollowUpTests` (P13).
- **The cards note (A50).** On EVERY turn `CoachModel.beginRun` starts — a typed message and every continuation (a
  confirmed card, Allow, a re-read) — it reads `CoachCardsNote.text(for: thread, window:)` from the thread as it
  stands at that moment (`Agent/CoachCardsNote.swift`, pure; `Agent/CoachModelCardsNote.swift`). The window is the
  loop's `historyExchangeLimit` (the injected configuration's, else `AgentConfiguration()`'s 10): the note lists
  every WRITE card of those last exchanges, in thread order and then in each exchange's card order — the Health data
  card and the memory card are not in it. No write card there → no note (nil, never an empty string), and the
  request is exactly what it was before the note existed. After a typed message the note is the one system message
  after the user's message; on a continuation the one system message is the signal, an empty line, then the note
  (`CoachModel.continuationMessage(signal:cardsNote:)`; no note → the signal alone). The note is never stored and
  never shown; it lasts as long as the cards, which the app holds in memory only. Its text (model-facing): six head
  lines — "CARDS — written by the app just now, not by the user. …", then the meaning of WAITING (with "A typed
  "yes" or "ok" is NOT a tap and saves nothing: tell the user to tap Confirm on the card, and do NOT call the tool
  again for it."), SAVED, CANCELLED, REFUSED and OUT OF DATE — then for each card an empty line, "Card {n} — {title}
  — {state}" ({title} from `CoachCardTitle.title(for:)`) and the card's summary, whole. The state: pending →
  WAITING; confirmed → SAVED; cancelled → CANCELLED; refused with "This card is out of date — nothing was changed."
  → OUT OF DATE; refused with any other line → "REFUSED: {line}"; gone → "REFUSED: That set no longer exists —
  nothing was changed." The LOST QUESTION: before the first card of an exchange with no answer text and a user
  message, the line "The user's message for this card was: “{message}”" — such a turn is not in the conversation
  history (the visibility rule needs an answer), so the model would not otherwise see what was asked. A continuation's
  exchange (no user message) and an answered one get no such line.
- **The Allow start.** An Allow tap on the Health data card (coach.md "The Health data card";
  `CoachModel.allowHealthTapped`, `Agent/CoachModelHealth.swift`) acts only while that card is pending. It first
  records the Health consent (the chosen provider's record, current version), then marks the card allowed, and only
  then — when that exchange is the latest in the thread, has answer text, no turn is running and no write card is
  pending in it (the one pending-card rule, `hasPendingCardInLatestExchange`) — resets `continuationDepth` to 0,
  counts one, and starts ONE continuation through `beginRun(.continuation(…))` → `performContinuation`. Its loop is
  built after the grant, so its request offers `get_readiness` and `get_readiness_history`. An exchange with no
  answer text is not in the conversation history (the visibility rule needs an answer), so a continuation's request
  would not carry the question its signal points to; there Allow starts none. Otherwise Allow only records the
  consent and shows the allowed line: no continuation, no provider call. Its signal, `CoachModel.healthAllowedSignal`, exactly:
  "CONTINUATION — there is no new user message. The user just tapped Allow on the Health data card, so you may now
  read their readiness and Apple Health figures with the Health tools. Answer the user's last question now."
- **The re-read start — the one start without a tap.** When Coach's re-read of Apple Health after a typed answer
  finds today's readiness different from what the answer used ("Health tools", "The re-read after an answer";
  `Agent/CoachModelHealthRecheck.swift`), it removes the line and starts ONE continuation through
  `beginRun(.continuation(…))` → `performContinuation` — only while ALL five hold, decided in one pure function,
  `CoachModel.healthRecheckStartsFollowUp`: (a) the chosen provider's Health consent is still granted; (b) that
  exchange is still the latest in the thread and the user has sent nothing since (every typed send marks the
  exchanges whose re-read is running, `noteTypedSendForHealthRecheck`, so one that left no exchange counts too);
  (c) no turn is running; (d) no card is pending in the latest exchange (`hasPendingCardInLatestExchange`); (e)
  `continuationDepth` is under `maxConsecutiveContinuations`. Otherwise nothing is sent. No human acted, so the depth
  is NOT reset: it is checked, then counted one, as on the confirm path. The continuation is built after the
  re-read, with the Health consent granted, so its request offers `get_readiness`. As a continuation it marks no
  re-read, so an answer gets at most one follow-up. Its signal, `CoachModel.healthRecheckSignal`, exactly:
  "CONTINUATION — there is no new user message. Priority One Workout read Apple Health again and today's readiness
  differs from what your last answer used. Call get_readiness, then tell the user in two or three sentences what changed and
  whether it changes your answer. Do not repeat what stayed the same."
- **A typed message** carries the cards note when the window holds a write card, and nothing else after it:
  `startTurn` resets the depth and `beginRun` calls `perform(userText:statusNote:)` with the note (nil → none, so the
  request ends with the user's message; "Messages sent each turn"). A typed "yes" or "ok" confirms nothing — only a
  tap on Confirm does (coach.md C14); the note tells Coach so. The Allow and re-read continuations above carry the
  note after their signal, in the same one system message, as the confirm path does; their signals' words are
  unchanged.
- **Copying a workout.** A copy is the `copy_workout` tool — one card, one Confirm ("Write tools and the command
  layer": "The one-card copy: propose", "The one-card copy: confirm", "One live copy card"; coach.md C19, C20).
  There is no copy state in `CoachModel` between turns, no copy branch in the continuation signal and no copy note
  on a typed message; `start_session` never copies. "This card is out of date — nothing was changed."
  (`CoachModel.copyCardOutOfDateLine`) is used only by the one-card copy's Confirm checks and its one-live-copy-card
  rule.
- File: `Agent/CoachModel.swift`; `Agent/CoachModelContinuationSignal.swift` (the signal after a confirmed card);
  `Agent/CoachCardsNote.swift` and `Agent/CoachModelCardsNote.swift` (the cards note); `Agent/CoachModelHealth.swift`
  (the Allow start); `Agent/CoachModelHealthRecheck.swift` (the re-read start); `Agent/CoachModelCopyCard.swift` (the
  copy's confirm and one live copy card).

### Failures

Every failure is sorted into one category: `outOfCredit`, `rateLimited`, `serverProblem`, `offline`, `timeout`,
`keyProblem`, `conversationTooLong` or `unknown`. The category alone decides the retry and the copy, whichever
adapter failed.

**OpenAI's map — `AgentFailureClassifier`.** An HTTP body's `error.type`/`error.code`
wins; otherwise 401/403 → keyProblem, 429 → rateLimited, 5xx → serverProblem. Stream `error` events (flat or
nested) and `response.failed` are read the same way. Identifier rules run non-retryable first: `insufficient_quota`
or anything containing `credit` or `billing` → outOfCredit; `invalid_api_key` → keyProblem;
`context_length_exceeded` → conversationTooLong; `rate_limit` → rateLimited; `server_error` or `overloaded` →
serverProblem. URL errors (both adapters): the offline set → offline; timed out → timeout. A missing key →
keyProblem. File: `Agent/AgentFailure.swift`.

**Claude's map — `ClaudeFailureClassifier`.** An HTTP status with its body (detail `HTTP <status>: <trimmed body>`,
or `(no body)`) and a stream `error` event (detail `stream error event: <payload>`) are both read in Anthropic's
shape, `{"type":"error","error":{"type","message","details":{"error_code"}}}`; a body that is not JSON gives no
fields. The type and the code are compared lowercased and exactly, the message lowercased. The first rule that
matches wins:
1. the message contains "credit balance is too low" → outOfCredit;
2. type `billing_error`, or status 402 → outOfCredit;
3. code `enforced_spend_limit_reached`, or the message begins "you have reached your specified api usage limits" →
   outOfCredit;
4. type `authentication_error` or `permission_error`, or status 401 or 403 → keyProblem;
5. type `request_too_large`, or status 413, or the message contains "prompt is too long" → conversationTooLong;
6. type `rate_limit_error`, or status 429 → rateLimited;
7. type `timeout_error`, or status 504 → timeout;
8. type `overloaded_error` or `api_error`, or a status from 500 to 599 → serverProblem;
9. anything else → unknown.

So the credit message wins over a 403 or a 429, and a reached spend limit is never retried. A stream event has no
status, so only the type, code and message decide. The decoder's own endings add `refusal` → unknown and
`model_context_window_exceeded` → conversationTooLong ("Provider"). File: `Agent/ClaudeFailureClassifier.swift`.

The turn records `<category>: <detail>` (plus the retries spent) on `errorMessage`; the on-screen copy per category
(`AgentFailureCopy`) is owned by coach.md.

### Turn log, retention and delete-all

- `AgentTurn` stores the user text, response, status, error, `modelId`, `reasoningEffort`, `promptVersion`,
  `toolCallsJSON` (`[{name, arguments}]` — no results), input, output and reasoning tokens, duration, and a rating
  (+1, −1 or nil). No relationships.
- **Retention.** `AgentRetentionPruner.prune` runs at launch, at most once per 24 hours (`lastAgentPruneAt`),
  before any Coach turn: positives keep everything but `toolCallsJSON` (reset to `[]`); unrated turns older than
  90 days are deleted, then the oldest beyond 500; negatives are untouched. A failure logs and retries next
  launch. Pruned turns leave the thread.
- **Delete all agent data.** `AgentDataEraser.eraseAll` deletes every turn, the golden-run files and the cutoff.
  It keeps memory, consent, the spend cap and the debug key. This month's spend therefore resets; the confirm
  copy says so. A failed delete toasts and reports no success.
- Files: `Models/AgentTurn.swift`, `Agent/AgentRetention.swift`, `Agent/AgentDataEraser.swift`, `FitLogApp.swift`.

### Memory

- `AgentMemory` holds `id`, `text`, `createdAt` and `provenance` (`userStated` or `confirmedProposal`). It is user
  data: in backup, deleted on restore-replace.
- `StoreAgentMemory` reads every fact oldest first for injection; a failed read logs and sends none.
- Writes go through the executor with origin `.userUI`: the Settings list adds `userStated`; Remember on a
  proposal card adds `confirmedProposal`. No agent tool writes memory.
- The marker. `AgentMemoryProposal.strip` removes every `⟦REMEMBER: …⟧` (and a trailing half-arrived one) from
  displayed text; `firstFact` takes only the last complete marker with nothing but whitespace after it. The card
  and its buttons are owned by coach.md.
- **No memory from a turn that read Health (A49).** At settle Coach takes the offered fact through
  `CoachModel.proposedMemory(in:toolCallsJSON:)`: when the turn's stored tool calls (`AgentTurn.toolCallsJSON`, read
  by `FeedbackExport.toolCallNames`) name `get_readiness` or `get_readiness_history` (`readHealth(toolCallsJSON:)`),
  the exchange's `proposedMemory` is nil whatever the answer holds, so no Remember card shows and nothing can reach
  `AgentMemory`; the marker is still stripped from the shown text, in flight and settled. A turn that called only
  `request_health_access` (which reads nothing) or no Health tool offers its fact as before. The Settings memory list
  is unchanged.
- Files: `Models/AgentMemory.swift`, `Agent/AgentMemoryProvider.swift`, `Agent/AgentMemoryProposal.swift`,
  `Agent/AgentMemoryListModel.swift`, `Agent/CoachModelHealth.swift` (the Health rule).

### Evaluation

- **Golden set.** `Resources/golden-set.json` (`golden-set-4`, 18 cases), bundled, not a model. The `#if DEBUG`
  `GoldenRunner` runs each case through `AgentLoop.perform` (consent and spend gates apply), records the result
  with a fingerprint of the memory in force, then deletes the transient turn, so golden answers never reach the
  thread or the spend meter. Runs persist as JSON files (`GoldenRunStore`). The runner has no provider default.
  **The in-app golden set follows the choice** (feature "coach-claude-provider", decision 29): the screen's
  composition (`GoldenSetComposition`, `Views/GoldenSetView.swift`) builds the chosen provider's adapter per case
  through `AIProviderSending` (with that provider's Keychain reader); each case's loop is `AgentLoop.live` with the
  choice's configuration, so each result carries the chosen model id; the screen's "~$…" estimate is
  `GoldenTokenEstimate.estimatedUSD` for the case count at the chosen model's list price
  (`GoldenSetComposition.estimateUSD`, through `listPrices(forModelId:)`); and the consent the run needs is the
  chosen provider's. The screen's words do not change with the choice — only the figure.
  The procedure, cases, off-device harness and comparison report are owned by `docs/testing-the-agent.md`.
- **Feedback export.** The only path off the device for the turn log (`AgentTurn` is not in backups).
  `FeedbackExport` writes one markdown document of turns (default filter: all, not
  rated-only), each with every stamp, the tool-call count and the raw `toolCallsJSON`, plus a zero-tool-call
  total and a note that the assembled prompt and memory are not stored. Its control, the Coach Feedback group on
  Settings → Developer Tools, is `#if DEBUG`.
- Files: `Agent/GoldenSet.swift`, `Agent/GoldenRun.swift`, `Agent/GoldenRunner.swift`, `Agent/FeedbackExport.swift`.

## Rules for changing it

Each invariant and its guard. "NO GUARD" means nothing fails if it breaks.

- **Consent blocks everything** (A10): no record, a decline or an older version ⇒ `.consentRequired`, zero provider
  calls, no turn. → `AgentConsentGateTests.testConsentAbsent_returnsConsentRequired_noProviderCall_noAgentTurn`,
  `testFreshStore_grantsNothing`, `testOlderVersionConsent_doesNotSatisfyCurrentVersion`;
  `AgentLoopTests.testConsentBlocked_writesNoAgentTurn_theNarrowedInvariant`.
- **Consent is kept per provider; the gate checks the chosen provider's record.** One record per provider, a grant
  or decline for one never changes the other, a grant stored before counts for OpenAI only — and only once OpenAI is
  chosen: with nothing chosen consent is read and written under Anthropic's records, the default's. →
  `AIProviderConsentStoreTests` (with nothing chosen:
  `testNothingChosen_workoutGrantWritesOnlyAnthropicsRecord_oldRecordCountsOnlyOnceOpenAIIsChosen`,
  `testNoChoiceGiven_inTheUnitTestHost_usesAnthropicsKey`); `AIProviderConsentGateTests` (another provider's grant
  does not open the gate; `testNothingChosen_onlyOpenAIGranted_consentRequired_noRequest_noTurn`);
  `AgentHealthConsentTests.testNothingChosen_healthGrantWritesOnlyAnthropicsRecord_oldRecordCountsOnlyOnceOpenAIIsChosen`
  (the Health scope).
- **The Permissions switches on Settings → Coach give and take back consent per provider: only an alert's Allow
  grants, that scope alone; Workout Data off declines workout and leaves Health; Turn Off declines Health and sets
  the conversation cutoff (A49), leaving workout; Cancel changes nothing; after Turn Off the next loop offers
  `request_health_access`, not `get_readiness`; the switches read the chosen provider's records.** →
  `CoachHealthPermissionsTests`; on screen `SettingsCoachPermissionsUITests` (settings-export.md).
- **The next question uses the choice:** the adapter, the key it reads, the model sent and the turn's stamp all
  follow the chosen provider and model; with nothing chosen they are the default's — the Claude adapter, the
  `anthropic-api-key` reader, `claude-sonnet-5-6` at `medium`; with no key for the chosen provider the turn fails as
  `.keyProblem` and no request is made. → `AIProviderSendingTests`
  (`testLive_noConfiguration_nothingChosen_sendsAndStampsSonnet56_atMedium`,
  `testCurrentChoice_inTheUnitTestHost_givesTheClaudeAdapter`, `testLive_noProviderGiven_buildsTheChosenProvidersAdapter`).
- **The in-app golden set follows the choice:** with Anthropic chosen, or nothing chosen, the composition builds the
  Claude adapter with the `anthropic-api-key` reader, a run records the chosen model on each result
  (`claude-sonnet-5-6` and `medium` with nothing chosen), the estimate is at the chosen model's list price (never the
  placeholder), and without the chosen provider's consent the run stops with "consent not granted" and nothing is
  sent. → `AIProviderGoldenSetTests` (`testNothingChosen_compositionBuildsTheClaudeAdapter_withTheAnthropicKeyReader`,
  `testScriptedRun_anthropicChosen_recordsSonnetOnEachResult` — the run made with nothing chosen);
  `AIProviderGoldenSetUITests` (the screen's figure, at launch and after picking OpenAI).
  The runner the screen gets from `GoldenSetComposition.makeRunner` builds that adapter and key reader →
  `AIProviderGoldenSetTests.testAnthropicSonnetChosen_screensRunner_buildsTheClaudeAdapter_withTheAnthropicKeyReader`,
  `testOpenAIChosen_screensRunner_buildsTheOpenAIProvider_withTheOpenAIKeyReader`.
- **Consent before spend; at the cap nothing runs.** → `AgentSpendTests.testConsentIsCheckedBeforeTheCap`,
  `testAtTheCap_theLoopMakesZEROProviderCalls_andWritesNoTurn`.
- **Cost is computed, never stored** (A46). → `AgentSpendTests.testChangingThePrices_repricesTheSameStoredTurns`.
- **Each turn is priced at its own model's list price; the production meters use the table.** →
  `AIProviderPricesTests.testPriceTable_givesEachModelItsOwnRow`,
  `testPriceTable_newClaudeModels_haveTheirOwnRows_oldRowsUnchanged` (the `claude-sonnet-5-6` and `claude-opus-5-6`
  rows, the four older rows unchanged, and the golden estimate at `claude-sonnet-5-6`'s row),
  `testPriceTable_anyOtherIdGetsThePlaceholderRow`,
  `testMeterWithNoPrices_sumsEachTurnAtItsOwnModelsPrice`, `testMeterWithNoPrices_lastTurnIsPricedByItsOwnModel`,
  `testMeterWithExplicitPrices_pricesEveryTurnWithThatSet`, `testSeededSpendTurns_readAtListPrices`,
  `testLive_withNoSpendGate_stopsAtTheCapAnOpusTurnReaches` (control:
  `testLive_withNoSpendGate_runsWhenTheSameTokensAreNotOpus`); `AIProviderSpendUITests` (the Coach row, the
  Usage headline and the Coach Spend group).
- **Iteration cap, reasoning-aware budget, window clamp.** → `AgentLoopTests.testIterationCap_yieldsDegraded`,
  `testTokenBudget_exceeded_yieldsDegraded_andStops`, `testReasoningTokensAlone_exceedBudget`;
  `AgentCapabilityTests.testSmallerContextWindow_clampsTheBudget`. A finished answer completes whatever the total,
  the budget stops only a round that asks for tools, and the stop cause → `AgentLoopStopTests`.
- **Retries only for the three categories, never after output.** →
  `AgentLoopTests.testRetryableError_afterTextStreamed_isNotRetried_andTextIsNotDuplicated`,
  `testOutOfCredit_isNeverRetried`;
  `AgentFailureClassifierTests.testRetryableCategories_areExactlyRateLimitedServerProblemTimeout`. A retry not
  using an iteration → NO GUARD (only indirect).
- **Tool results are replaced, never chopped.** →
  `AgentLoopBoundsTests.testOversizedToolResult_replacedByWellFormedTruncationObject`,
  `testResultAtLimit_passesThroughByteIdentical`.
- **Past turns are text only** (A13). →
  `AgentLoopBoundsTests.testPastTurnWithToolCalls_emitsTextOnly_noFunctionCall_noToolResult`;
  `CoachTurnTests.testSecondTurn_carriesFirstTurnsTextOnly_noToolMessages`.
- **The thread and the prompt window use one visibility rule.** →
  `ConversationCutoffTests.testCutoff_hidesSameTurnsFromThreadAndHistory_assertedTogether`.
- **Continuations only propose, never fabricate a user turn, never chain** (A11). →
  `AgentContinuationTests.testContinuationWriteTool_bailsToProposal_doesNotAutoExecute`,
  `testContinuation_persistsEmptyUserText_andHistoryReSendsAssistantOnly`,
  `testContinuationRequest_endsWithSystemSignal_neverAUserMessage`,
  `testOneConfirmFiresAtMostOneContinuation_andCannotChain`.
- **An Allow tap on the Health data card records the consent first, then starts at most one continuation — only
  from the latest exchange, with answer text, no turn running and no write card pending — whose signal is the
  approved text and whose request offers the figure tools** (A11). → `CoachHealthCardTests`
  (`testAllow_recordsTheGrant_showsTheLine_runsOneContinuationWithTheApprovedSignal`,
  `testAllow_recordsTheConsentBeforeTheContinuationStarts`, `testAllow_aSecondTapStartsNothing`,
  `testAllow_whileATurnRuns_*`, `testAllow_withALaterExchange_*`,
  `testAllow_onAnAskTurnWithNoAnswerText_recordsAndShowsTheLine_startsNoContinuation`,
  `testHealthAllowedSignal_isTheApprovedText`). A write card pending in the latest exchange → NO GUARD.
- **The re-read start: a re-read that changed today's readiness after a typed answer starts exactly one
  continuation with the approved signal, offering `get_readiness`, counted against the depth — and none when the
  Health consent was taken back, the user sent anything since, a turn is running, a card is pending in the latest
  exchange or the depth is at the maximum; a re-read that changed nothing sends nothing; no re-read after a refreshed
  reading, a continuation or `get_readiness_history`** (A11). → `CoachHealthRecheckTests` (each condition alone
  through the model, the depth through the one decision `healthRecheckStartsFollowUp`).
- **The A49 history check catches a Health answer after the retention trim; a trimmed answer that read no Health
  figure sets no cutoff.** → `CoachHealthProviderSwitchTests`
  (`testTypedSend_afterAThumbsUpHealthAnswerWasTrimmed_andHealthNotGranted_setsTheCutoffBeforeTheRequest`,
  `testTypedSend_afterAThumbsUpAnswerThatReadNoHealthWasTrimmed_setsNoCutoff`,
  `testUserDefaultsCutoffStore_keepsTheHealthAnswerMarker`).
- **Coach passes a Health seam for every turn, typed and continuation.** → `CoachHealthCardTests`
  (`testAskedTurn_settlesWithAPendingHealthCard_aTurnWithNoToolHasNone` — the typed turn's request carries
  `request_health_access`; `testAllow_recordsTheGrant_showsTheLine_runsOneContinuationWithTheApprovedSignal` — the
  continuation's carries the figure tools).
- **On Claude, the marker line only where no user message would precede the note or start the list; the signal
  stays a system message; OpenAI never gets the marker** (A11). → `ClaudeRequestBodyTests`
  (`testContinuation_*_markerThenTheSignalAsSystem`, `testUserTurn_withTheCopyStatusNote_isUserThenSystem_andNoMarker`,
  `testMessages_areNeverEmpty_andNeverStartWithAnAssistantOrSystemMessage`).
- **The Claude body and URL request: the fields, the one-hour cache marker on the first system block only, the
  payload handed back verbatim, one user message of tool results, the key in `x-api-key` only, the no-store session,
  the missing key first (and, with a key, exactly one request).** → `ClaudeRequestBodyTests`;
  `ClaudeMessagesProviderTests`.
- **The Claude stream: text deltas emitted as their lines arrive; usage with the cache tokens in the input and the
  thinking tokens out of the output; a tool call only at `stop_reason` `tool_use`, its arguments joined, with ONE
  payload of every block in block order (signatures kept, an empty text block left out); `max_tokens` gives usage,
  `outputLimitReached`, `completed` and never emits a cut-off call; `end_turn` and `tool_use` give no
  `outputLimitReached`; a refusal never completes.** → `ClaudeStreamDecoderTests`
  (`testMaxTokens_afterAToolUseBlockBegan_emitsNoToolCallAndNoPayload`,
  `testMaxTokens_textInTwoDeltas_givesTheDeltasAsTheyArrive_thenUsageOutputLimitReachedCompleted`,
  `testEndTurnAndToolUse_emitNoOutputLimitReached`).
- **A round that carried `outputLimitReached` ends the turn `degraded` — one `AgentTurn` with the text and the usage,
  no error message, no further round; the same stream without the event completes.** → `AIProviderCutOffTurnTests`
  (`testCutOff_firstRound_isOneDegradedTurn_keepingTheTextAndTheUsage`,
  `testCutOff_afterAToolRound_isDegraded_withTheText_twoRequests`, `testSameStreamWithoutTheEvent_isCompleted`).
- **Claude's failure map: the nine rules in order — the credit message wins over the status; a spend limit is
  outOfCredit, never rateLimited; a refused key is keyProblem; a stream event gives the same category as the same
  type over HTTP; the provider's `mapStatus` uses Claude's map.** → `ClaudeFailureClassifierTests`.
- **Message order: one system prompt first (the base prompt and the app's-things block, then any memory), the
  active-session block at index 1, a date-only anchor.** →
  `ActiveSessionContextTests.testAssembly_activeSession_blockAtIndex1_dateAnchorAtIndex2_historyFollows`;
  `AgentLayeringTests.testDateAnchor_isDateOnly`; `AgentLoopBoundsTests` `testSystemPrompt_isFirstAndSingle_*`.
- **Layering: no continuation or set-id rule in the base prompt** (CLAUDE.md "AGENT GUIDANCE IS LAYERED"). →
  `AgentLayeringTests.testBasePrompt_hasNoContinuationRule`, `testBasePrompt_hasNoSetIdSourceClause`.
- **Prompt content (the A16–A25 rules, the marker contract, resolve and ask rules).** → NO GUARD (decisions.md
  2026-08-31 — Coach prompt is UNGUARDED (deferred)); measured only by the golden set.
- **The health paragraph (A22, decision 37): exactly once, the old log-only paragraph gone, every other paragraph
  unchanged, no caveat for a reported figure, the not-a-doctor line only with an interpreting answer.** →
  `AgentHealthPromptTests` (strings only; whether Coach follows it is measured by the golden set).
- **The one-rep-max sentence (coach-scope-15): exactly once, in the second paragraph after the `unavailable`
  sentence and before "Retrieving does not oblige…", every other paragraph unchanged.** →
  `AgentHealthPromptTests.testOneRepMaxSentence_exactlyOnce_afterTheUnavailableSentence`,
  `testEveryOtherParagraph_isUnchanged` (strings only; whether Coach follows it is measured on the phone and by the
  golden set).
- **The earlier-answers paragraph (coach-scope-16): exactly once, the third paragraph, between the tools-first
  paragraph and the arithmetic paragraph.** → `CoachPromptEarlierAnswersTests`,
  `AgentHealthPromptTests.testEveryOtherParagraph_isUnchanged` (strings only; whether Coach follows it is measured on
  the phone).
- **Decisions 20–23 (coach-scope-17): the tone paragraph exactly once, the tenth; the arithmetic paragraph exactly
  once, the fourth; the finders paragraph and the date paragraph exactly as reworded, the fifth and the seventh, the
  old two gone; fifteen paragraphs in order, every other one unchanged.** → `CoachPromptToneAndArithmeticTests`,
  `AgentHealthPromptTests.testEveryOtherParagraph_isUnchanged` (strings only; whether Coach follows them is measured
  on the phone).
- **`promptVersion`.** → `AgentLayeringTests.testPromptVersion_isCoachScope17`. Bump it with any prompt change.
- **Memory is fenced; empty memory adds nothing.** →
  `AgentLoopBoundsTests.testMemory_injectedDelimited_onEveryTurnIncludingSecond` (the empty-memory check is a
  self-comparison — weak).
- **The app's-things block: written from the app (P8), in the first system message only, once, after the base prompt
  and before the memory (P9).** → `AgentThingsTests`;
  `AgentLoopBoundsTests.testBlock_ridesTheFirstSystemMessageOnce_beforeTheMemory_onEveryRequestOfAMultiStepTurn`.
- **Two variations at most on Coach's path (P7).** → `AgentCustomExerciseVariationLimitTests`.
- **Two variations with the same name, and a variation with a name but no options, are refused on both custom-exercise
  tools with their exact lines: one rejected card at propose, `.rejected` at confirm, nothing written.** →
  `WrongNumbersCoachVariationNamesTests`.
- **The provider choice: the resolver's rules, a provider always paired with its own model and endpoint, honoured
  only when told to.** → `AIProviderResolverTests` (the catalog literals included: Anthropic's list exactly
  `claude-sonnet-5-6`, `claude-opus-5-6`, `claude-haiku-5-5` and its default `claude-sonnet-5-6`; an id that left
  the list, `claude-sonnet-5-5` or `claude-opus-5-5`, passed or stored, reads `claude-sonnet-5-6` →
  `testStandardForAnthropic_unlistedIdsReadSonnet56_listedIdsAreKept`). **The default provider is Anthropic:
  nothing stored, an unknown word and a choice not honoured give Anthropic, `claude-sonnet-5-6`, `medium`; only a
  stored, honoured `openai` gives OpenAI.** → `AIProviderResolverTests.testNothingStored_resolvesToTheAnthropicDefault`,
  `testUnknownProviderWord_resolvesToAnthropic`, `testHonourStoredChoiceNo_returnsTheOpenAIDefault_whateverIsStored`
  (its name kept; it asserts the Anthropic default), `testAppDefault_isAnthropic_storedOpenAIStillReadsOpenAI`.
  **One remembered model per provider, kept across two stores, only the three keys written; a fresh store reads
  Anthropic; the store in each build and test run.** → `AIProviderChoiceStoreTests`
  (`testFreshInMemoryStore_readsAnthropicAndSonnet56`). The `#if DEBUG` and simulator checks that feed the source's mode → NO GUARD (the
  pure `mode` is tested, and the unit-test host's own source).
- **One Keychain account per provider under the one service; the reader and the DEBUG writer built for a provider
  name that provider's account; `-uitestClearAgentKey` clears both; a save or clear in one key block reaches only
  that block's store, trimmed, and no presence line holds the value.** → `AIProviderKeyTests`;
  `AIProviderKeyUITests.testClearAgentKeyArgument_clearsBothKeys`,
  `testAPIKeyGroup_twoBlocksInOrder_anthropicSaveAndClear_dark`;
  `AgentKeyDebugStoreTests.testWriterAndReaderShareIdentifiers` (OpenAI's defaults).
- **`store: false` and stateless echo.** → `AgentLoopTests.testStoreFalse_onEveryRequest`,
  `testSecondRequest_echoesFunctionCall_thenMatchingOutput_inOrder`.
- **A provider's payload is handed back on its round's first function-call echo only, the messages are otherwise
  today's, and it is never stored or in a later turn's history.** → `AIProviderPayloadHandBackTests`. **OpenAI's
  body is the same with or without the payload, and no field holds it.** → `AIProviderOpenAIBodyUnchangedTests`.
- **No live API call in the gate** (A43). → structural only (`#if DEBUG` runner, no provider default, key-gated
  harness); NO explicit check.
- **Tool output is byte-stable, deterministic and three-state.** → `AgentToolGoldenTests` (both units),
  `AgentToolOrderingTests`, `AgentTrainingSummaryDatesTests`.
- **One display unit per result.** → `AgentToolRegistryTests.testNoMixedUnits_inOneResult`. The "lbs" default →
  NO GUARD.
- **Caps 20 and 120 with true totals.** → `AgentToolRegistryTests.testNotedSessions_capsAt20_andReportsTrueTotal`;
  `AgentTrainingSummaryDatesTests.testCap_boundsPayloadAndReportsTrueTotal`.
- **Notes are delimited** (A6). → `AgentDomainTests.testNote_textIsDelimited_voiceIsAStub_andAbsentIsNil`.
- **Swift decides matches; boundaries hold** (A28). → `ExerciseMatcherTests.testBoundaries_matchTheInvestigation`;
  `ResolveExerciseToolTests`; `ExerciseMatcherNicknameTests` (nicknames); `AgentRoutineMatcherTests` and
  `AgentRoutineMatchToolTests` (routines); the `AgentWorkoutFinder…Tests` (workouts).
- **No default exposed** (A30). → `ResolveExerciseToolTests.testResult_exposesNoDefaultAnywhere`.
- **Tool-description wording (ask rule, rir).** → `AgentVariationChoiceGuidanceTests` (the ask rule defers only to
  an exact variation the user gave; no "CONTINUATION note"), `AgentLogSetRIRSchemaTests` (strings only — the model's
  behaviour is proven on device).
- **`start_session` never copies: no parameter in its schema; a call that still passes `sourceSessionId` records
  the plain card, and its confirm starts an empty workout and changes nothing else; its description ends "To copy a
  past workout use copy_workout, never this tool." and holds no old copy words.** →
  `AgentWorkoutCopyRemovalTests.testStartSession_*`.
- **The cards note's text (A50): the six head lines word for word; per card an empty line, "Card {n} — {title} —
  {state}" and the whole summary; waiting, saved, cancelled, refused with its line (a gone card with the set-gone
  line) and out of date each named right; only the write cards of the last 10 exchanges; no note with none; the lost
  question before the first card of an unanswered exchange with a user message only.** →
  `CoachCardsNoteTextTests` (P7). A change to the note's words is a change to this doc and to that test together.
- **A typed message with a write card in the window ends with the user's message and then ONE system message, the
  cards note; with none it ends with the user's message; the stored `userText` is the typed text alone; never a copy
  status note.** → `CoachCardsNoteSendTests.testTypedTurn_*` (P8);
  `AgentWorkoutCopyRemovalTests.testTypedMessage_withCardsInTheThread_carriesTheCardsNoteAfterIt`.
- **The continuation's signal is the generic one after every confirmed card (verb + summary, the rule for what the
  request still needs — propose ALL of it, in one card wherever a tool takes several items, never again what a card
  shows as SAVED or WAITING — and the ACTIVE WORKOUT SESSION context, and, when the request is done, to write
  nothing), with no one-step rule; every continuation sends the signal, an empty line and the cards note (the signal
  alone with no write card in the window), the Health ones included.** → `CoachCardsNoteSendTests.testContinuationSignal_*`,
  `testConfirmedCardContinuation_endsWithSignalEmptyLineNote` (P9), `testHealthAllowContinuation_*` (P10);
  `AgentCopyContinuationTests.testContinuationSignal_carriesTheRemainingWorkRule`,
  `testSignals_nonCopyDerivesFromAmbient_copyOverridesWithExactValues`;
  `AgentWorkoutCopyRemovalTests.testContinuationSignal_afterConfirmedStartAndLogSet_isTheGenericOne`.
- **A follow-up with no text, no card and no Health ask adds no exchange, shows no line and ends `completed`.** →
  `CoachSilentFollowUpTests` (P13).
- **Every `awaiting_confirmation` result carries `instruction`, exactly its text, added at `WriteToolExecutor.execute`
  only; every other status gains nothing; `summary` is unchanged.** → `AgentCardInstructionTests` (P11). A change to
  the text is a change to this doc and to that test together.
- **The cards note is never stored and never shown; it ends when the app is restarted, as the cards do (A50).** A
  change that saves it, renders it or rebuilds it from the turn log must amend A50 first.
- **An agent write needs a token; blocked commands never write** (A35, A36). →
  `AgentWriteSlice1Tests.testKeystone_agentWriteWithoutToken_throws_andWritesNothing`;
  `AgentWriteSlice2Tests.testClassification_onlyTheFiveAreBlocked_withVerbatimRedirects`,
  `testEachBlockedOp_agentBlocksVerbatim_writesNothing_userUIPassesGate`.
- **A card without the date never changes a finished workout: any card offered while its workout was active and
  confirmed after it finished is `.rejected` with the finished-workout line (and `confirmLogSet` without the flag
  throws `sessionNotActive`); a deleted workout at a `log_set` confirm gives the workout-gone line, never a pending
  card.** → `AgentFinishedWorkoutGuardTests` (`testLogSet_confirm_*`, `testConfirmLogSet_*`,
  `testSetTools_confirm_afterWorkoutFinished_*`, plus the active-workout regression).
- **`log_set` on a FINISHED workout, for a canonical `variationKey` a set of that workout has (also passed in another
  order or letter case), records ONE card whose summary is "{date} — " + today's log summary and which carries the
  date — the workout's stored-day line, never the day of its `startedAt`; for a valid key no set of that workout has,
  NO card and `unavailable` with the add line (matched by `variationKey`, never `exerciseID`); on the ACTIVE workout,
  today's card with no date; nothing stored at propose.** → `AgentPastWorkoutAddSetTests.testPropose_*`;
  `AgentFinishedWorkoutGuardTests.testLogSet_propose_finishedWorkout_variationInWorkout_datedCard`.
- **A dated `log_set` card's confirm stores exactly one set built by `FinishedWorkoutEdit.addedSet` — the `loggedAt`
  and `attributes` of its own variation's last set, `orderIndex` = the workout's highest + 1, the load fields
  `confirmLogSet` gives for the same arguments, the card's reps, kind and RIR — through the same `logSet` call; the
  session's `startedAt`, `finishedAt`, `dayKey`, `lastInteractionAt` and `status` unchanged, no notifier call;
  `.confirmed` "Logged". Confirmed after every set of its variation was deleted → `.rejected` with the add line;
  after the workout was deleted → the workout-gone line; nothing stored.** →
  `AgentPastWorkoutAddSetTests.testConfirm_finishedAdd_*`. A dated `log_set` card whose workout is ACTIVE at confirm
  → NO GUARD (it cannot happen in practice).
- **`log_set`'s description offers a finished workout only when the user named a past workout to add to, and never
  because none is active; it still names the ACTIVE workout session.** →
  `AgentPastWorkoutAddSetTests.testLogSetDescription_namesThePastWorkoutLimits_andStillTheActiveSession` (strings
  only — the model's behaviour is proven on device).
- **`change_set_rir`, `edit_set` and `delete_set` on a set of a FINISHED workout record ONE card whose summary is
  "{date} — " + today's summary and which carries the date — the workout's stored-day line, never the day of its
  `startedAt`; on the ACTIVE workout, today's card with no date; nothing stored at propose.** →
  `AgentPastWorkoutSetCardsTests.testPropose_*`;
  `AgentFinishedWorkoutGuardTests.testSetTools_propose_setInFinishedWorkout_datedCards_onlySetNotDeleted`.
- **A dated card's confirm writes through the same executor method: the new reps or RIR stored, or exactly that set
  deleted; the set's `loggedAt`, the session's `startedAt`, `finishedAt`, `dayKey`, `lastInteractionAt` and `status`,
  the note and the other set's `orderIndex` unchanged.** → `AgentPastWorkoutSetCardsTests.testConfirm_finished*`.
- **`delete_set` never deletes the only set of a variation in a finished workout: no card at propose; `.rejected` with
  the only-set line ("… Ask Coach to delete the exercise instead.") at confirm when the other set went meanwhile; a
  dated card whose set is gone ends `.gone`.** → `AgentWorkoutDeleteOnlySetTests`;
  `AgentPastWorkoutSetCardsTests.testProposeDelete_*`, `testConfirm_finishedDelete_otherSetDeletedMeanwhile_*`,
  `testConfirm_finishedSetCards_setDeletedBeforeConfirm_*`. A dated card whose workout is ACTIVE at confirm ending
  `.gone` → NO GUARD.
- **The set tools' descriptions name both id sources (the ACTIVE WORKOUT SESSION context and
  `get_session_detail`'s `setRefs`) and `delete_set`'s the only-set refusal.** → `AgentPastWorkoutDescriptionsTests`
  (strings only); `AgentLayeringTests.testSetTools_stillCarrySetIdSource`.
- **A failed set write is undone, per write — a log and an edit never roll back; a failed delete keeps the set by
  saving the other pending changes first and rolling back the delete alone: a failed log stores nothing (also after a
  later save) and a retry stores once; a failed edit puts the stored values back; a failed delete keeps the set; the
  context's other pending changes survive; Coach's `log_set` and `delete_set` confirms alike.** A failed log and a
  failed delete are proven also when the context processed its pending changes before the save threw. →
  `WriteCommandExecutorFailedSaveTests`. Coach's `edit_set` confirm → NO GUARD of its own (it calls the same
  `updateSet`).
- **A failed start, finish or RIR change is undone, by hand and never by a rollback: a failed start stores no workout
  (also after a later save, and when the context processed its pending changes before the save threw) and a second start
  stores one; a failed finish, either overload, puts back every field it changed; a failed RIR change puts the old RIR
  back; no notifier call; the context's other pending changes survive each.** →
  `WriteCommandExecutorSessionFailedSaveTests`. **Coach's Start and Finish cards stay pending after a failed save, and a
  second Confirm starts or finishes the workout once, never `.rejected`.** → `CoachCardFailureRetryTests`. Coach's
  `change_set_rir` confirm → NO GUARD of its own (it calls the same `updateSetRIR`).
- **Coach's start, finish, discard, log_set and edit_set carry the screens' notification side effects, after
  the save, through the executor.** → `WorkoutNotificationSideEffectsTests` (every case for `.userUI` and
  `.agent`). Delivery → device only.
- **Custom-exercise defaults: the increment in the user's unit, converted as the screen converts it; an omitted field
  kept; only the screen's ranges, at propose and at confirm.** → `AgentCustomExerciseDefaultsUnitTests`;
  `AgentCustomExerciseWritesB3Tests.testSetDefaults_changesBoth_incrementStoredInKgFromTheDisplayUnit`.
- **Re-resolve at confirm (gone, already active, name taken ⇒ no write).** → the per-tool suites, e.g.
  `AgentStartSessionTests.testConfirm_whenAlreadyActive_writesNothing_reportsAlreadyActive`,
  `AgentSetEditDeleteTests`, `AgentDiscardSessionTests`, `AgentRoutineUniqueNameTests`,
  `AgentCustomExerciseUniqueNameTests`. The one-active check at propose → NO GUARD.
- **The one-card copy: one card carrying its plan, nothing stored at propose; the ask with exactly what is missing;
  each refusal with its line and no card, in decision 8's order; the description's four sentences and the schema.**
  → `AgentWorkoutCopyToolTests`. **Its Confirm: the card's rows stored once, never the source re-read; out of date
  on another local day or with an exercise gone; already active; a failed save leaves the card pending and stores
  nothing; one continuation after the tap, none after Cancel.** → `AgentWorkoutCopyConfirmTests`. **One live copy
  card, other card kinds untouched.** → `AgentWorkoutCopyLiveCardTests`. A key the validator refuses only at confirm
  → NO GUARD.
- **The routine cards: `create_routine` without entries (absent or empty) is exactly today's card; with entries ONE
  pending card, its text exact, nothing stored at propose; a taken name, a refused entry (`entryIndex`) and an unknown
  exercise answer with NO card; `add_entries` with one entry is exactly `add_entry`'s card, with two ONE card, and a
  routine gone gives NO card and `unavailable`.** → `AgentRoutineCardProposeTests`. **Their Confirm: the routine and
  its entries stored in the card's order in one save, or the new entries after the old; a second Confirm stores nothing
  more; a failed save leaves the card pending and stores nothing, also after a later save; a name taken meanwhile, an
  exercise gone and a routine gone refuse with their lines; both executor methods throw `confirmationRequired` on the
  `.agent` path without a token and store nothing.** → `AgentRoutineCardConfirmTests`. **Their descriptions (decision
  17's sentences; `entries` with `exerciseId` and `attributes`, only `name` required; no "weekday").** →
  `AgentRoutineCardDescriptionTests` (strings only — whether Coach sends every exercise in one call is proven on
  device). A key the builder refuses only at confirm on the add-exercises card → NO GUARD of its own (the same check as
  the routine card's).
- **The sets card: `log_sets` with one set is exactly `log_set`'s card; with two or more ONE pending card, its text
  exact (blocks in first-appearance order, each counted from 1, in the user's unit, keys tidied), the sets in the given
  order, nothing stored at propose; a finished workout (`error`), an unknown session (`unavailable`), a refused key
  (`rejected`, `dimensions`, `setIndex`) and an unknown exercise (`unavailable`, `setIndex`) answer with NO card.** →
  `AgentSetsCardProposeTests`. **Its Confirm: every set stored in the card's order after the workout's sets, each with
  the fields `log_set`'s Confirm gives it; the line "Logged — {count}"; a second Confirm stores nothing more; the
  stale-workout alert rescheduled once, never after a failed save; a failed save leaves the card pending, stores no
  set, puts `lastInteractionAt` back; the workout finished or gone, or one set's exercise gone, refuse with their lines
  and store none of the card's sets; `logSets` throws `confirmationRequired` on the `.agent` path without a token and
  stores nothing.** → `AgentSetsCardConfirmTests`. **Its descriptions (decision 21's sentence ending `log_set`'s,
  every other word of it unchanged; `log_sets`' three sentences; its parameters).** → `AgentSetsCardDescriptionTests`
  (strings only — whether Coach sends every set in one call is proven on device). A set's key refused only at the tap
  → NO GUARD of its own (the same check and line as `log_set`'s, `AgentLogSetVariationKeyTests`).
- **A left-out load on a bodyweight exercise is a bodyweight set, for `log_set` (the workout in progress and a finished
  one) and `log_sets`: the card reads "BW × {reps}", never "—", and Confirm stores `externalLoadKg` 0 and `bodyweight`,
  also for a card that holds no load from before the rule; a bench press with no load still reads "— × 5" and stores nil
  and `external`.** → `WrongNumbersCoachBodyweightTests`. Stack and band exercises with no load → NO GUARD.
- **The delete cards: `delete_workout` on a finished workout records ONE pending card (command `deleteSession`,
  payload `deleteWorkout`, the snapshot of every set), its text exact; `delete_workout_exercise` ONE card (command
  `deleteVariation`) for the sets whose stored key is exactly the one given, its note words counted over that key's
  notes only — for the workout's only exercise exactly `delete_workout`'s card and the `note`; an unknown workout,
  the workout in progress and a key not in that workout answer with NO card; nothing deleted at propose.** →
  `AgentWorkoutDeleteProposeTests`. **Their Confirm: the workout with every set and note, or that variation's sets and
  notes only, the workout's times unchanged and another workout untouched; "Deleted", never "Discarded"; the line
  after Confirm exact; Cancel deletes nothing; a set added or deleted since the card, or the workout gone, refuses with
  its line and deletes nothing; `deleteVariation` throws `confirmationRequired` on the `.agent` path without a token.**
  → `AgentWorkoutDeleteConfirmTests`. **Their descriptions, and `delete_set`'s and `discard_session`'s new
  sentences.** → `AgentWorkoutDeleteToolTextTests` (strings only — whether Coach asks which workout is meant is proven
  on device). A delete that throws at the tap → NO GUARD of its own beyond its text (`CoachCardFailureTextTests`). A
  fetch that fails in the tap's check → NO GUARD (it throws to the same catch).
- **A card whose confirm throws names its own action, for every payload kind; a failed Remember says "Couldn't save the
  memory — please try again" and leaves the offer.** → `CoachCardFailureTextTests`. Through `CoachModel` with a failing
  save → the Start and Finish cards `CoachCardFailureRetryTests`, the routine cards `AgentRoutineCardConfirmTests`, the
  sets card `AgentSetsCardConfirmTests`, the copy card
  `AgentWorkoutCopyConfirmTests`, the weigh-in delete card `AgentWeighInDeleteTests`.
- **The weigh-in delete card: `delete_weigh_in` for a stored weigh-in records ONE pending red card ("Delete this
  weigh-in?", command `deleteBodyweightEntries`), its two lines exact in the display unit with the year for another
  year, nothing deleted at propose, and its line after Confirm exact; it is dispatched by `WriteToolExecutor.execute`;
  an unknown or malformed `entryId` answers `unavailable` with the gone line and NO card, a missing one `error`.** →
  `AgentWeighInDeleteTests` (P29, P31). **Its Confirm: that weigh-in deleted and every other stored, "Deleted"; a
  weigh-in deleted since the card refuses with the gone line, nothing else deleted; a failed save leaves the card
  pending, toasts "Couldn't delete the weigh-in — please try again" and the weigh-in stored; `deleteBodyweightEntries` throws
  `confirmationRequired` on the `.agent` path without a token.** → `AgentWeighInDeleteTests` (P30, decision 34). **A
  failed save of `deleteBodyweightEntries` deletes nothing, also after a later save; a save that succeeds deletes only
  the named weigh-ins.** → `WriteCommandExecutorWeighInDeleteTests` (P32). **Its description and `log_bodyweight`'s
  new clause.** → `AgentWeighInDeleteTests.testDescriptions_deleteWeighInExact_logBodyweightPointsToIt_entryIdRequired`
  (strings only — whether Coach asks which weigh-in is meant is proven on device).
- **Variation keys refused, never filled; re-checked on confirm.** →
  `AgentLogSetVariationKeyTests.testRefuse_missingDimension_neverDefaultFilled`,
  `testConfirm_reChecksKey_refusesWithNoWrite`; `AgentRoutineEntryWritesB2Tests`.
- **One meaning of "the same name".** → `NameRuleTests.testKey_agreesWithTheExerciseMatcher`.
- **The write-tool list and its dispatch agree; the offered write tools exclude memory, settings and the blocked
  commands** (A42). → NO GUARD (`AgentLoopRegistryTests` pins only the read tools).
- **Retention classes.** → `AgentRetentionTests`. The launch trigger and 24-hour guard → NO GUARD.
- **Delete-all keeps memory, consent and the cap.** →
  `AgentDataEraserTests.testEraseAll_removesConversation_andLeavesMemoryAndPreferences`. The debug key surviving →
  NO GUARD.
- **`AgentTurn` out of backup; memory in** (A48). → `BackupCouplingGuardTests.testAgentTurnShape_excludedFromBackup`,
  `testAgentTurn_excludedFromBackupRoundTrip`, `testAgentMemory_survivesBackupRoundTrip_everyFieldIntact`.
- **The memory marker is the end-position one** (A6). →
  `AgentMemoryProposalTests.testFirstFact_endPositionMarkerWins_notMidText`.
- **Golden runs never reach the thread.** → `GoldenRunnerTests.testRun_recordsAnswersAndMemory_andDeletesGoldenTurns`.
- **Feedback export defaults to all turns.** → `FeedbackExportTests.testDefaultFilter_isAll_notRatedOnly`.
- **The API key is never shown or leaked.** → `AgentKeyDebugStoreTests`; `AIProviderKeyTests`
  (`testStatusLines_neverContainTheValue`); `AgentPRSettingsToolsTests` (`get_settings`).
- **No production force-unwraps in `Agent/`.** → verify-fitlog step 4a.
- **Tool RESULT strings follow the displayed-copy rules.** → verify-fitlog step 4b.
- **Schema v11 and v12 migrations.** → `AgentTurnMigrationTests`, `AgentMemoryMigrationTests`, and the
  schema-guard hook.

## Known issues

- The action log (A45) is not built; 5.3's scope listed it and agent undo, and closed without either. →
  roadmap: (ag)
- Agent writes have no undo (former component #9's "reversible"). → roadmap: (ag)
- The write-tool list and its dispatch are kept by hand and can drift (A42); the read registry is a switch plus a
  schema list. → roadmap: (ah) (the parity test)
- Writes the UI exposes that Coach has no tool for: memory add, update and delete; settings; enabling App Lock;
  deleting a variation; deleting a finished session. → roadmap: (ai), closed 2026-12-31, see `docs/archive/roadmap-closed.md`
- Deleting a wrong weigh-in does not correct the body weight a workout already stored: a workout keeps the body
  weight it stored when it started, so the volume of a workout already logged (a pull-up's or a dip's) is unchanged
  by `delete_weigh_in` — its description tells Coach to say so. → by design (decisions.md 2026-12-29 — Coach's
  figures come from the app)
- `edit_set` accepts a same-family load mode that differs from the set's, and ignores an unknown one, although
  its schema says a given mode must equal the current one. → roadmap: (ax)
- The note-volume cap (former component #12) is not built. → roadmap: (al), closed 2026-12-31, see `docs/archive/roadmap-closed.md`
- A valid but wrong exercise id passed by the model cannot be caught in code; only the golden set measures it. →
  roadmap: (an)
- Write tools have no golden cases. → roadmap: (ao)
- The vocabulary primer's reopen condition for write-scope vocabulary (decisions.md 2026-08-30) has no
  follow-up. → roadmap: (ap), closed 2026-12-31, see `docs/archive/roadmap-closed.md`
- The one-active-session guard lives in the tool, not the executor. → roadmap: (aq)
- The server-side controls beyond the key proxy — per-device quota, a global ceiling, a kill switch, prefix-cache
  ordering — and quota identity (former Q11). → roadmap: (p) for the proxy; (ar) for the rest
- `response.incomplete` is counted as completed. → roadmap: (l), closed 2026-12-31, see `docs/archive/roadmap-closed.md`
- A failed turn's partial text stays in history and is re-sent. → roadmap: (n)
- An API-key server proxy is required before release. → roadmap: (p)
- What the user did with a card (confirmed, cancelled, refused) is visible to Coach on later turns only while the
  app runs, through the cards note (A50); after a restart the cards, and so the note, are gone. → roadmap: (ba)
- `write_exercise_note`'s snap maps a valid but different key onto the sole logged variation. → roadmap:
  "LOW-PRIORITY follow-up — tighten write_exercise_note's resolve-and-snap"
- Stale code comments, code comments citing old section names of this doc, and "agent-layer #N" / "LOCKED #N"
  labels in code that the mapping table below bridges. → roadmap: (at), closed 2026-12-31, see `docs/archive/roadmap-closed.md`
- Missing tests: the launch prune and 24-hour guard, the debug key surviving delete-all, the one-active check at
  propose, non-finite bodyweight. → roadmap: (au)
- Test names `testTransientError…` / `testPermanentError…` use the retired error taxonomy (cosmetic). →
  roadmap: (av), closed 2026-12-31, see `docs/archive/roadmap-closed.md`
- Accepted residual, not an issue: the option order can hint at the default (A30) — decisions.md 2026-10-04.

## History

The original doc, verbatim and not authoritative: `docs/archive/features/agent-layer-2026-10-05.md`. The why
behind every decision above is in `docs/decisions.md`. No changelog and no build-by-build narrative here.

### Mapping table — old labels to new homes

"CB" = a Current behaviour section of this doc.

| Old label | New home |
| --- | --- |
| Component #1 provider adapter | CB "Provider"; A8 |
| Component #2 agent loop | CB "The loop" |
| Component #3 tool registry | CB "Read tools", "Write tools and the command layer" |
| Component #4 domain model | CB "Read tools" (`AgentDomain.swift`) |
| Component #5 vocabulary primer | retired — measured, don't build (decisions.md 2026-08-30 — Phase 5.2 item 5) |
| Component #6 command layer | A41, A42; CB "Write tools and the command layer" |
| Component #7 consent gate | A10; CB "Consent and spend" |
| Component #8 action log | A45 (not built); Known issues |
| Component #9 confirmation and undo | A35–A38; CB "Write tools…"; undo → Known issues |
| Component #10 agent surface | `docs/features/coach.md` |
| Component #11 session context | CB "Messages sent each turn" |
| Component #12 token budget manager | CB "The loop" (budget, result cap), "Conversation history…" (window); note-volume cap → Known issues |
| Component #13 degradation | CB "Failures"; the on-screen copy → coach.md |
| Component #14 cost and quota | CB "Consent and spend"; the server half → Known issues |
| Component #15 rollup store | not built — `docs/roadmap.md` 5.5 |
| Component #16 turn log | CB "Turn log, retention and delete-all" |
| Component #17 agent memory | CB "Memory"; the proposal card → coach.md C16 |
| Component #18 feedback export | CB "Evaluation" |
| Component #19 golden set | CB "Evaluation"; `docs/testing-the-agent.md` |
| Component #20 provider capabilities | CB "Provider" |
| LOCKED #1 | A8 |
| LOCKED #2 | A9 |
| LOCKED #3 | A7; the manual note pairing → `docs/features/analytics.md` AN25 |
| LOCKED #4 | A44 |
| LOCKED #5 | A43 |
| LOCKED #6 | A28 |
| LOCKED #7 | A45 |
| R1–R6 | A1–A6 |
| Offline-first clause | A7 |
| S1, S2 | A16, A17 |
| S3 | A18 |
| S4 | A19 |
| S5 | A20 (superseded by A22) |
| S6 | A21 |
| S7 | A26 (superseded by CLAUDE.md "AGENT GUIDANCE IS LAYERED") |
| S8 | A27 |
| S9 | retired — fulfilled (the prompt shipped before the golden set) |
| S10 | retired — moot (the primer was measured, don't build) |
| Build 10b health rule | A22 |
| P1, P2, P3 | A23, A24, A25 |
| L1, L2, L3, L8, L15, L16, L17, L18, L19 | coach.md C1, C2, C3, C7, C12, C8, C9, C10, C11 |
| L4, L5 | coach.md C4, C5 (this doc's pointers dropped) |
| L6 | retired — fulfilled (the other tabs were unchanged through 5.2) |
| L7 | first half retired — fulfilled (the card moved into Coach, Build 2c); "metric #5 stays" → analytics.md AN25; last clause → coach.md C6 |
| L9 | A12 |
| L10 | A13 |
| L11 | A14 |
| L12 | A15 |
| L13 | coach.md C16 |
| L14 | coach.md C13 |
| L20 | retired — fulfilled (the window and result cap shipped in 5.2 Build 1; now A13 and CB "The loop") |
| "Hardening-scheduling half still OPEN" | retired — fulfilled (decisions.md 2026-08-22 — Phase 5.2 build order recorded) |
| W1–W4 | A34–A37 |
| W5 | A38 |
| W6 | A39 |
| CU1 | coach.md C14 |
| CU2 | A40 |
| CU3 | coach.md C15 |
| CU4 | retired — fulfilled (the buttons were built with the write tools) |
| CL1–CL3 | A41 |
| CL4 | A42 |
| Build A decisions 1, 2, 3 | A46, A47, A48 |
| D1–D5 (variation choices, LOCKED) | A29–A33 |
| D1–D10 (the 5.3c continuation and copy design labels, never locks; D3, D5 and D6 were each used for two things) | D1: the trigger (a successful confirm, nothing pending) · D2: routed through the loop · D3: the outcome signal with no fabricated user turn (D3b–D3d), AND the copy pointer advancing on a confirmed set · D5: the continuation cap, AND the finish step after the last set (the ledger clears on finish) · D6: the confirm-only trigger, AND the exact next target · D7: the ledger built on the copy-start confirm · D9: the un-copyable set and its Skip · D10: a cancel clears the ledger · D4, D8: unused. Mechanics → CB "Continuations and copy machinery"; what the user sees → coach.md C18 and its "Continuations as the user sees them" / "The copy flow from the user's side" |
| D1, D2, D4 (the Slice 3 labels) | D1: the copy status note · D2: extras logged outside the copy · D4: one pending-card rule. → coach.md C18, C19; CB "Continuations and copy machinery" |
| Faithful-only copying | coach.md C19 |
| Q1, Q2, Q9 | coach.md C1; A12; coach.md C16 |
| Q3 voice input | not scheduled (Coach has no microphone — coach.md C10) |
| Q4 | A8 (`AgentConfiguration`) |
| Q5, Q6, Q8, Q12, Q13, Q14 | A28; A34–A39; A44; A7; A9; A43 |
| Q7 iOS floor | closed 2026-10-06 — `docs/roadmap.md` "Closed follow-up labels" (its premise, "docs say iOS 18+", was removed by R1) |
| Q10 | manual comparison — `docs/testing-the-agent.md` |
| Q11 quota identity | Known issues (roadmap (ar)) |
| "R7" | dropped — a broken reference with no decision behind it (R1 is meant) |
| "LOCKED #8" | dropped — a broken reference with no decision behind it (#6 is meant) |
