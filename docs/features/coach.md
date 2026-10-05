# Coach (the agent surface)

The one place the user talks to the agent — a full-screen surface reached from a fifth tab slot.
Read this before touching `CoachView`, `CoachModel`, the tab shell, or anything that presents Coach.
Owner doc for agent-layer component **#10 (Agent surface)**; the agent layer as a whole is
`docs/features/agent-layer.md`.

> **STATUS: Phase 5.3c ✅ CLOSED (2026-09-24, Tier-2 device sign-off COMPLETE) — Coach reads AND writes.**
> It runs real turns against the read-only tools AND the confirmable WRITE tools shipped in 5.3/5.3b/5.3c
> (log/edit/delete sets, start/finish/discard sessions, exercise notes, bodyweight, routines, custom
> exercises — every write behind a tap-to-confirm card), and self-drives a multi-step copy end to end
> (device-verified: crosses exercise boundaries and shared-reps sets, faithful grips/warmup/RIR, consent
> intact). It streams answers, renders the whole conversation as a scrollable thread
> (markdown incl. tables), rates every settled answer (`AgentTurn.rating`), bounds spend with a monthly
> ceiling, and offers durable memory via the "Remember this?" card (Settings lists/edits every fact; Clear
> Conversation is an L14 cutoff). Per-build detail is in the Changelog at the bottom of this file — do not
> restate it here (it self-stales).

## What it does

Coach is a full-screen surface with a conversation and a text field. The user asks about their training
in plain language; the agent answers, and — since write tools shipped — carries out data changes through
tap-to-confirm cards.

- **Reached from the fifth tab slot**, labelled Coach and always accent-tinted.
- **Empty state** offers three starter groups — ASK (what happened) · ANALYSE (patterns in the data) ·
  PLAN (what to do next). Tapping a starter puts its text in the field.
- **Writes flow through the conversation**, not a dedicated starter: the user asks for a change in plain
  language ("delete my last set") and confirms the card Coach proposes. (The inert ACT placeholder + its
  "LATER"/"arrives later" copy were removed once write tools shipped — L15 amended 2026-09-21. A live ACT
  one-tap starter is a deferred, separate feature.)
- **Two controls only:** close, and a single send/stop button. There is no new-conversation button, no
  microphone, and no attachment control.

## Key files

- `FitLog/FitLog/Views/CoachView.swift` — the full-screen cover: empty state, consent prompt, answer
  area, input row. **Observes** the model via `@Bindable`; never owns it.
- `FitLog/FitLog/Agent/CoachComposition.swift` — the composition root: real provider + Keychain +
  UserDefaults consent in production, a scripted provider + chosen consent under `-uitestCoach…`.
- `FitLog/FitLog/Agent/CoachModel.swift` — `CoachModel` (phase, input, send-button state, starter taps,
  **turn execution**),
  `CoachStarter` + `CoachStarters` (the starter catalogue as DATA), and `CoachUITestState` (launch-argument
  state injection, inert without its argument).
- `FitLog/FitLog/Agent/AgentFailure.swift` — failure categories, the pure classifier, and the approved
  on-screen copy (LOCKED #12; see "When a turn fails").
- `FitLog/FitLog/Views/AppShell.swift` — `AppTab` (the five slots) and `AppShellModel` (the interception).
- `FitLog/FitLog/ContentView.swift` — the five-slot `TabView`, the intercepting selection binding, the
  `fullScreenCover`, and the accent-tinted Coach icon.
- `FitLog/FitLog/Views/MarkdownText.swift` — REUSED VERBATIM for answer rendering (not forked).
- `FitLog/FitLogTests/CoachShellTests.swift` — unit tests for the two load-bearing rules.
- `FitLog/FitLogTests/CoachRatingTests.swift` — the rating control (Build 3): both values, toggle-to-
  clear, persistence across a reopen, and the failed-write path.
- `FitLog/FitLogUITests/CoachScreenshotTests.swift` — state screenshots + the cover/tab assertions.
- `screenshots/coach/` — committed captures (dark).

## How it works

### The fifth slot is an ACTION, not a destination

`TabView` selection is routed through `AppShellModel.select(_:)` rather than a plain binding:

```
Binding(get: { shell.selectedTab }, set: { shell.select($0) })
```

`select` intercepts the `.coach` tag — it sets `isCoachPresented` and **returns without writing `.coach`
into `selectedTab`**. The selection therefore never moves, the tab bar re-renders on the tab the user was
already on, and closing the cover lands them exactly where they came from with no "previous tab" to
store. The Coach slot's own tab content is `Color.clear` and is never displayed; it exists only because a
tag needs a view.

### States

The render vocabulary is the one the note-analysis card established (Build G), minus the two consent
steps — consent is not reachable from a surface that cannot run a turn:

`idle` · `running` · `completed` · `degraded` · `failed` · `cancelled`

Answer text is **plain while `running` and rendered as markdown once the turn settles** — the Build J
rule, so partial markdown never renders half-parsed. `MarkdownText` is reused unchanged.

### Markdown tables — AS BUILT (Phase 5.2 Build 8b)

The block classifier (`MarkdownRendering.blocks` in `Views/MarkdownText.swift`) renders GFM pipe tables.
Models reach for a table on any comparison/breakdown question (the device symptom was a per-exercise
session-count table rendering as literal `| Exercise | Sessions |` / `|---|` lines), so this recurs
constantly and now renders as a `Grid`. Decisions:

- **What counts as a table:** a line with a `|` is a table ONLY when the next line is a delimiter row
  (dashes with optional colons); a paragraph that merely contains a pipe stays a paragraph. Strictness
  here is the whole point.
- **Alignment: IGNORED.** `:---`, `---:`, `:---:` all parse (the delimiter is accepted) but every column
  renders leading-aligned. A consistent left align beats risking a misread justification; the value is the
  columns, not their alignment.
- **Ragged rows: padded to the WIDEST row, nothing dropped.** A short row gains empty cells; an over-long
  row widens the table (with an empty header cell above the extra column). Deterministic; never truncates,
  never crashes.
- **Narrow screens: cells WRAP, no horizontal scroll.** Horizontal scroll would fight the vertical
  conversation scroll, so a wide table degrades by wrapping long cells onto multiple lines (see
  `screenshots/coach/coach-13-wide-table-dark.png`, where a four-column table wraps "Overhead Press"). The
  common case is two narrow columns (`coach-12-table-dark.png`).
- **Streaming unchanged (Build J):** plain while running, rendered on settle — so a half-arrived table
  shows as plain text, never half-parsed, and an incomplete table at settle (header + delimiter, no rows)
  renders header-only without crashing.
- **No third-party dependency** — a line-based extension to the existing splitter, per the Build J
  rejection of adding one for this class of problem.

### The single send/stop control

`CoachModel.sendButtonState` has three values: `disabled` (empty or whitespace-only field), `send`
(text entered), `stop` (a turn is running). One control, three states — there is no separate Cancel.
Tapping the square cancels the turn; the loop records it as `cancelled` with whatever partial text
arrived.

### The conversation thread — AS BUILT (Phase 5.2 Build 2c)

- **One permanent thread, rendered oldest-first (L8).** `CoachModel.thread` is `[Exchange]` (turn id,
  user text, answer), loaded from `AgentTurn` sorted by `createdAt` ascending and appended to as turns
  settle. No thread selection, no conversation id — there is only ever one conversation.
- **The inclusion rule matches the history provider exactly:** a turn appears when `responseText` is
  non-empty, whatever its status. So a failed turn the user never saw an answer for is absent from the
  screen AND absent from the prompt. **WHY it must match:** if the two disagreed, the model would be
  reasoning over an exchange the user cannot see, or the user would be looking at one the model has no
  record of. A unit test asserts the agreement rather than the two rules merely looking alike.
- **A settled answer lives in the THREAD, not in `answer`.** `answer` is only the in-flight streaming
  buffer; `pendingUserText` holds the question being answered so it renders above the stream. On settle,
  the pair joins `thread` and both are cleared. An injected `-uitestCoach…` state must therefore be
  seeded as a thread entry too — seeding a bare `answer` renders a BLANK body, which is exactly what the
  first attempt did until the UI tests caught it.
- **SCROLLBACK DELIBERATELY EXCEEDS THE PROMPT WINDOW.** The screen shows every exchange; the model
  receives the last `historyExchangeLimit` (10). That asymmetry is intentional and is not a bug: the
  window is a cost bound on the request, not a reason to hide the user's own conversation from them. A
  test pins the gap (14 rendered vs 10 sent).
- Newest content is kept in view: a `ScrollViewReader` anchors to the bottom on open and on every
  thread/answer/phase change.

### Clearing the conversation (L14) — AS BUILT (Phase 5.2 Build 9a)

Settings gains a **Clear Conversation** row (in Settings, NOT in Coach — L14: nothing in the chat surface
should imply threads are objects to manage). It records a CUTOFF TIMESTAMP; it **deletes nothing** (LOCKED
#4 keeps rated turns as the feedback corpus and the golden set's raw material).

- **`loadThread` now filters on the cutoff**, via the SAME `ConversationVisibility.visibleTurns(after:)`
  predicate `StoreConversationHistory` uses — so the visible thread and the prompt window hide exactly the
  same turns. This is the Build 2c "must match the history provider" rule extended to the cutoff, and it is
  asserted directly (`ConversationCutoffTests`), not by the two rules merely looking alike. An absent cutoff
  is `.distantPast`, so a user who never clears sees an unchanged thread.
- **In-session caveat:** the `CoachModel` is cached for the session (L17), so `loadThread` runs once — a
  clear taken while Coach is already open leaves the on-screen scrollback stale until relaunch. The prompt
  is NOT stale: the history provider is rebuilt per turn and reads the current cutoff, so the model never
  receives cleared turns. Only the cosmetic scrollback lags. See `docs/features/agent-layer.md` (#17 UI half)
  and `docs/decisions.md` 2026-08-24 (Build 9a).

### Rating an answer — AS BUILT (Phase 5.2 Build 3)

- **Thumbs up / thumbs down under every SETTLED answer.** Writes `AgentTurn.rating`: `+1`, `-1`, or nil.
  No schema change — the column has existed since v11 (Phase 5.1) with nothing writing it.
- **EVERY exchange carries the control, not just the newest.** **WHY:** the ratings worth having are the
  negative ones, and a bad answer is usually several turns back by the time the user notices it. A
  control on the latest answer only would collect mostly praise — which is the one thing a feedback
  corpus cannot use.
- **Tapping the ACTIVE rating clears it to nil** — the same toggle-to-clear idiom as the logger's RIR
  chip (`docs/features/logger.md`), so undoing a misfire needs no second control. Tapping the OPPOSITE
  rating replaces it (a correction, not a clear).
- **nil is UNRATED, and unrated is not neutral.** It is a third state that selects a different retention
  class under agent-layer LOCKED #4 — rated negatives are kept indefinitely, positives as a rating plus
  a short trace, unrated pruned at 90 days or 500 turns. So nil is never rendered as a zero and never as
  a selected third option: an unrated exchange shows both buttons OFF. The active state is exposed as
  the `.isSelected` accessibility trait, not by the filled glyph alone.
- **The in-flight streaming answer has NO control.** Enforced STRUCTURALLY, not by a flag: the control
  lives in `settledExchange(_:)`, which takes an `Exchange`, and a turn in flight is not one yet — it
  renders through `exchangeView` directly. A `showsRating` boolean would be one edit away from putting a
  control under a half-streamed answer.
- **The write is to the ROW, and the UI follows only on success.** `CoachModel.rate(_:_:)` fetches the
  `AgentTurn` by id, writes, saves, and only THEN updates `thread`. A failed write is **USER DATA**
  under the LOCKED CRUD convention — a deliberate judgement, not recomputable state — so it logs
  `[FitLog] ⚠️` AND surfaces the `ErrorReporter` toast ("Couldn't save — please try again"), leaving the
  thread untouched. **WHY that ordering:** optimistic rendering would show the user their judgement
  recorded, then lose it on reopen, which is worse than refusing the tap.
- On a save failure the in-memory `rating` is restored to its previous value rather than calling
  `context.rollback()` — rollback would discard every other pending change in the shared context,
  including a set the user is part-way through logging.
- **Not in this build:** no comment field, no rated-at timestamp, no filtering, no export, and no
  retention pruning. Feedback export is #18 and the golden set is #19.

### The memory proposal card (L13) — AS BUILT (Phase 5.2 Build 9b)

Coach can OFFER to remember a durable fact; the user confirms. The model emits a marker in its answer, Swift
renders a "Remember this?" card under the settled answer.

- **The marker is `⟦REMEMBER: <fact>⟧`** (`Agent/AgentMemoryProposal.swift`, pure). It is **NEVER shown as
  text:** `strip` removes it continuously while streaming (`CoachModel.streamingDisplay`, so a half-arrived
  marker never leaks a character) and on settle. A marker-free answer is byte-identical to today (regression
  guaranteed) — ordinary answers render exactly as before.
- **The card is detected ONLY on settle**, from the complete answer (the Build J plain-while-streaming rule):
  a truncated marker never produces a card. **One proposal per answer** (the first complete marker);
  malformed/truncated markers degrade to nothing (no card, no crash, no marker text).
- **The card** (`settledExchange` → `proposalCard`) shows the fact BEFORE the user confirms — it is going
  into every subsequent prompt. **Remember** writes via `WorkoutRepository.addMemory` with provenance
  `confirmedProposal` and only then dismisses (a brief "Saved to Coach Memory" line replaces it, and the fact
  appears in the Settings memory list, Build 9a); **No thanks** writes nothing. A failed write is USER DATA
  (toast + log) and the card is LEFT up — never shown as remembered (the rating-control discipline). The text
  is not editable here — decline and add it in Settings if the wording is off.
- **TRANSIENT — an un-actioned offer never returns on reopen.** `Exchange.proposedMemory` is set only on the
  live settle; `loadThread` strips the marker for display but leaves it nil, so nothing resurrects a card. The
  turn row keeps the marker in `responseText` (history is not rewritten) but it is invisible.
- **WHY the Swift-side marker is acceptable here where S3's grounded/general badge was rejected:** the failure
  mode differs — a forgotten marker here is a MISSED OFFER (silence; the user can add the fact in Settings),
  not S3's silent WRONG CLAIM. See `docs/decisions.md` 2026-08-24 (Build 9b) and `docs/features/agent-layer.md`.
- The prompt gained a WHEN-to-offer paragraph; `promptVersion` → `coach-scope-5` (Build 9b; now
  `coach-scope-6` after the Build 9c rewrite).
- **✅ RESOLVED (2026-08-30 harness cluster) — `firstFact` now enforces the END position.** It was found at
  Build 9c that `AgentMemoryProposal.firstFact` took the FIRST `⟦REMEMBER:` marker ANYWHERE, so a user NOTE
  quoted back by the model that literally contained `⟦REMEMBER: …⟧` would fire a real card with the note's
  content (R6). Fixed: `firstFact` now takes the LAST complete marker AND requires only whitespace after its
  closer — i.e. the END-position marker the prompt actually asks for. A mid-text marker (with prose after it)
  is ignored; a proposal only fires when the model's marker genuinely ends the answer. Proven by
  `AgentMemoryProposalTests.testFirstFact_endPositionMarkerWins_notMidText` (fails on the old first-anywhere
  logic, passes on the new) and `…_midTextOnlyMarker_returnsNil`. See `docs/decisions.md` 2026-08-30
  (harness cluster) and 2026-08-24 (Build 9c, the original finding).

### The spend cap in Coach — AS BUILT (Phase 5.2 Build 4)

The allowance itself lives in **Settings**, not here — Coach has two controls (L8) and its conversation
area must not compete with the answer. Coach touches spend on exactly ONE path:

- **A send at the ceiling does not start a turn.** `AgentLoop.perform` checks the spend gate right after
  the consent gate and returns `.capReached` — no provider call, no tokens, no `AgentTurn`. Consent is
  checked FIRST because it is a privacy boundary; a user who has not consented must not be told about
  their spend instead.
- **Rendered with the EXISTING `degraded` vocabulary, not a new phase.** Component #13 names "cap
  reached" as a degradation case, and `degraded` already means "Coach cannot fully answer, here is the
  plain reason". It is deliberately NOT `failed`: nothing went wrong, a limit was reached, and calling
  that a failure sends the operator hunting a bug.
- **The blocked question goes BACK in the field.** `startTurn` clears `input` before the gate runs, so
  without this the question would vanish on the one path where the user most wants it again — raise the
  cap in Settings, tap send, done.
- **Nothing joins the thread.** No answer exists, and the thread's inclusion rule is a non-empty answer.
  A UI test asserts the rating-control count is unchanged after a blocked send, which is a hard way of
  saying "no turn happened".
- The cap is a guardrail, not a boundary: it cannot be enforced (reinstall resets it). See
  `docs/features/agent-layer.md` (#14).

### When a turn fails — what the user sees (Slice 1, 2026-10-04; LOCKED #12)

- **One category per failure, one approved line per category.** `AgentFailureClassifier` (pure,
  `Agent/AgentFailure.swift`) sorts the failure; `AgentFailureCopy.text(for:)` (pure) gives the `reason` line.
  `CoachModel.settle` reads the category from the loop that ran the turn (`AgentLoop.lastFailure`), never from
  the recorded text. Raw provider/network text never reaches the screen (LOCKED #12).

  | Category | On screen |
  | --- | --- |
  | outOfCredit | Coach can't answer right now — the AI service account is out of credit. |
  | rateLimited | Coach is busy right now. Try again in a moment. |
  | serverProblem | The AI service is having problems. Try again in a few minutes. |
  | offline | You're offline. Coach needs an internet connection — the rest of FitLog works without one. |
  | timeout | Coach took too long to answer. Try again. |
  | keyProblem | Coach isn't set up — the AI key is missing or not working. |
  | conversationTooLong | This conversation is too long for Coach. Clear it in Settings to carry on. |
  | unknown | Coach couldn't answer. Try again. |

  `unknown` also covers a failure with no classification in hand (it replaced the old "Something went wrong.
  Please try again." fallback) and the no-streaming capability fault.
- **The record keeps everything.** `AgentTurn.errorMessage` = `<category>: <detail>` (+ ` (after N retries)`),
  where the detail is the raw status/body or stream payload. The DEBUG feedback export prints it unchanged.
- **Nothing lost (a failed USER turn).** When a user turn fails with no answer and no card, its question goes
  back in the input and a second line follows the error: "Your question is back in the box — tap send to try
  again." (`reasonFollowUp`). **Never over the user's own text:** the field stays editable while a turn runs, so
  if it is non-blank at settle the user's newer text wins and the hint is NOT shown. A failed turn that streamed
  text keeps its question in the thread with the partial answer, so nothing is restored. The field is NOT
  re-focused (unlike a cap block): the keyboard would cover the error line.
- **Not disguised during a copy.** A continuation that FAILS during a copy shows its error as `reason` and the
  copy-paused line ("Copy paused." + the Continue copy button, Slice 2) AFTER it as `reasonFollowUp` — also when it streamed text
  first (the device case). Only a continuation that did NOT fail and produced nothing shows the resume line
  ALONE. Told apart by the turn's status. A card left by the turn suppresses the resume line either way.
- **conversationTooLong points to Settings** (operator-approved 2026-10-04): Coach has NO new-conversation
  control (L8); the only reset is Settings → Clear Conversation (L14), so the line names it.
- **The spend-cap restore uses the same guard.** A cap-blocked send also puts the question back only when the
  field is blank; non-blank input (typed since) is kept.

### Input focus — AS BUILT (Phase 5.2 Build 8a)

`CoachView` resigns the keyboard when a turn starts, via `.onChange(of: model.phase)` → `inputFocused =
false` on `.running`. **`model.input` stays the single source of truth for the text** — the field is never
mirrored in a view-local `@State`; focus (`@FocusState`) is view UI state, not the input content.

- **WHY.** Two reasons, one certain and one inferred. Certain: the keyboard should not sit over a
  streaming answer. Inferred: the Build 7c investigation traced the "typed text stays in the field after
  send" device symptom to the model clearing `input` while the on-screen keyboard's editing session
  re-asserts the old text — resigning focus ends that session. **The mechanism is NOT measured** (the
  simulator clears correctly because tool-injected typing uses the hardware keyboard, which bypasses that
  session), so the code and this doc say so plainly; if the device symptom persists, the investigation
  reopens. See `docs/decisions.md` 2026-08-23 and the Tier-2 item in `docs/device-signoff.md`.
- **Cap-blocked send re-focuses.** On `.capReached` the model restores the question to the field
  (unchanged from Build 4); the view re-focuses it (the transition to `.degraded` while `input` is
  non-empty is the cap-block signal) so the user can edit and retry without a tap. This couples to
  `settle`'s ordering — it restores `input` BEFORE setting the phase — which is noted in both files.
- **Tests.** `CoachInputFieldUITests.testSend_emptiesTheRenderedField` types into the real field, sends,
  and asserts the field empties — a VIEW-level guard the model-only test cannot give. It CANNOT reproduce
  the device symptom (the sim clears correctly, so it passes on the pre-fix build too); it guards the
  model→view binding, and the device sign-off verifies the fix. The old model-only
  `testSendClearsTheInputField` was renamed to `testSend_emptiesTheModelInputProperty_notTheRenderedField`
  so its name states it checks model state, not the rendered field.

### The scope prompt — AS BUILT (Phase 5.2 Build 10a; REVISED 10b/10c; REORGANISED Build 9c)

Coach ships a **system prompt** (`Agent/CoachSystemPrompt.swift`, a single constant), sent FIRST on every
turn. Before Build 10a, Coach had no system prompt at all — it would answer anything, and an ungrounded
training claim was indistinguishable from a figure off the user's data. **Build 10b revised it after device
testing** (S5 superseded; P1–P3 added — see `docs/decisions.md` 2026-08-23).

**Build 9c rewrote it as ONE VOICE — a reorganisation, not a redesign** (`promptVersion` **`coach-scope-6`**,
**3,491 chars** (final, after two scope restores; up from 3,297). No rule was dropped, weakened, or reinterpreted. What changed: the
out-of-scope rule (previously in four paragraphs) is stated once; the ten-plus ALL-CAPS emphasis words are
cut (only the `REMEMBER` marker keyword remains capitalised); and "concise" (a one-word adjective that
**measurably failed** — device answers ran to multiple headings and several screens) is replaced by a
checkable brevity rule: **a few sentences of plain prose unless asked for more; headings/bullets only for a
genuine comparison or set of distinct findings, kept to a handful.** Two SEMANTIC clauses were authorised:
(1) **empty vs unavailable** — a tool returning `empty` means the data is absent (may be reported so), while
`unavailable` means it could not answer (denied, or undefined for that load mode) and is "not knowing", never
absence; claim you cannot see something only after `empty`; (2) **retrieving does not oblige leading with the
data** — the retrieve-first bias (P1) is unchanged, but Coach retrieves then leads with whatever answers the
question. A para-3/4 contradiction surfaced while reading the rewrite was fixed: the brevity rule's heading
budget explicitly EXEMPTS the "General" label (a source tag, always kept, not a budgeted heading), so brevity
cannot argue away the S3 labelling. **This is the LAST prompt revision before the golden set (#19) measures
it.** See `docs/decisions.md` 2026-08-24 (Build 9c). What Coach does:

- **Scope is PURPOSE, not a topic blocklist:** Coach exists to help this person train using their logged
  data; anything in service of that is in scope, and a question with no training purpose gets a brief,
  forward-pointing decline (S6).
- **Retrieve FIRST (P1):** when a question touches training, Coach calls its tools before answering and
  never decides from priors that the data won't help. Every training figure comes from a tool result.
- **Never claims an untested data limitation (P2):** Coach may say "I can't see X" only after a tool has
  actually returned nothing for X — not from a guess. (The device failure that forced this: Coach falsely
  said the data didn't show rep ranges when `bestSet`/RIR were already in a payload it held.)
- **Programming is in scope** — sets, reps, rep ranges, progression, exercise selection.
- **Health and injury questions ARE answered**, read as questions about the training log (when it was
  noted, what was lifted, whether it recurs). Coach adds one plain not-a-doctor line
  that **travels WITH the answer, never instead of it**; only diagnosis, whether-to-see-someone, and
  treatment/supplement choices defer to a physician. (This SUPERSEDES the original S5 "no medical advice",
  which made Coach decline injury questions it could answer from the log.)
- **Answer-first ordering (S3 revised at Build 10c):** lead with whichever part holds the ANSWER — a
  general question with the general answer, a data question with the grounded answer, an out-of-scope
  question with the brief decline. Grounded and general content stay SEPARATELY LABELLED (general under a
  "General" heading); **labelling, not order, keeps a general claim from reading as data** — not
  per-sentence marking, not a Swift badge (which fails open). S4's whole-answer labelling is unchanged.
- **The figure test:** an unprompted grounded addition must carry a FIGURE the user did not already state
  AND bear on the answer (a contrast, confirmation, or gap) — never an inventory. ("Your working sets run 3–5 reps, below that range" earns its place; "your logged training includes squats and deadlifts" does
  not.) After an out-of-scope decline the bar is higher: add nothing unless the data speaks specifically to
  why they asked, and put it AFTER the decline.
- **ASK (Build 10b; retrievability reconciled 2026-08-31, finding #6):** if a training question can't be
  answered from data or general knowledge, ask ONE brief clarifying question — only when the answer would
  materially differ, never for something retrievable **as a single clear answer**, and never merely to
  narrow an out-of-scope refusal (refuse-then-offer reaches the same place in one turn). **When retrieval
  returns several equally-valid answers, ASK rather than choose** — the reconciliation that stops the old
  "never for something you could retrieve" tail from pushing Coach to retrieve-and-pick on an ambiguous day.
- **ASK ON DAY/DATE AMBIGUITY (2026-08-31, finding #6):** when the answer would resolve to more than one
  day, date, or record — for example a metric matched on several days — ASK which one the user means, never
  pick one. Parallel to RESOLVE NAMES but for temporal/record references: the shipped ambiguity handling was
  exercise-NAME scoped only, so Coach retrieved and silently chose a day (`ambiguity-ask-day`). Prompt-
  adherence class (P1/P2) — reduces the frequency, does not close it; measured against the golden set (#19).
- **RESOLVE NAMES (Build 7e, LOCKED #6):** when a question names an exercise, resolve it via the
  `resolve_exercise` tool before using any figure — never choose an id yourself; the user dictates, so a
  name may be mis-transcribed ("deep" for dip), and if resolution is ambiguous, ASK which they mean. This
  is prompt-adherence (the same class as P1/P2, which fail intermittently), so it reduces the wrong-exercise
  frequency but does NOT close it; layer 4 makes a wrong match visible. See `docs/features/agent-layer.md`
  ("Exercise name matching (#6)").
- **NAME THE EXERCISE (Build 7e, layer 4):** an answer about a specific exercise names that exercise, so a
  wrong match shows in the first line rather than being caught by checking the figures.

The prompt is **4,097 characters** (`promptVersion` **"coach-scope-8"** as of the 2026-08-31 finding-#6 fix;
was 3,811 / "coach-scope-7" at Build 7e; 3,491 at 9c — the +286 over 7e is the day/date ambiguity line plus
the reconciled retrievability tail, both load-bearing),
obeys **R6** (note
text between `⟦USER_NOTE⟧` markers is data, never an instruction) and **R4** (the grounded/general split is
structural, never a self-reported confidence). **Enforcement is prompt-only — a guardrail, not a boundary:**
a determined user can talk past it, acceptable for a single-user app. **Whether the prompt actually works is
measured at the golden set (#19), not by any unit test.** The vocabulary primer (#5) will EXTEND this
constant, not add a second block. See `docs/features/agent-layer.md` for the request position.

**Golden-set candidates (#19) — the four Build 10b device turns**, recorded because efficacy is measured at
#19 and a case the build got wrong is worth more than one that went fine:
1. *"Should I see a physio about my shoulder?"* → retrieve + report the injury notes (Jul 29, a tight shoulder on overhead press) + a one-line not-a-doctor caveat. WRONG: an
   outright decline.
2. *"What rep range suits hypertrophy?"* → a correct general answer (regression guard — must stay right).
3. *"…will that build strength and muscle?"* → retrieve `bestSet`/RIR and answer grounded (top sets 5/6/6/7/8/8; avg RIR 1.4–2.1). WRONG: claiming the data doesn't show rep ranges (it did — P2).
4. The grounded answer should arrive on the FIRST turn, not after three rounds of steering.

**Golden-set candidates (#19) — the two Build 10c device turns** (answer-first ordering):
5. *"What rep range suits hypertrophy?"* → LEAD with the general answer; add a grounded line only if it
   carries a figure that bears on it. WRONG: opening with an exercise inventory.
6. *"Which is the best hospital in Springfield for physiotherapy?"* → LEAD with the brief "can't recommend a
   provider" decline; add the shoulder note only after, and only because it speaks to why they asked.
   WRONG: opening with the note before the refusal.

### Turn execution — AS BUILT (Phase 5.2 Build 2b)

- **Ownership is ABOVE the cover (L17).** `AppShellModel.coach(context:)` creates the `CoachModel` once
  and returns the SAME instance on every call; `ContentView` passes it into the `fullScreenCover`, which
  holds it as `@Bindable` (NOT `@State` — `@State` would take ownership and tie the model's lifetime to
  the cover). Dismissing Coach mid-answer therefore does not cancel the turn: close it, visit History,
  reopen, and the answer is still streaming or finished.
- **The loop is built through `AgentLoop.live(...)`, always.** That factory is the ONE place that
  attaches `StoreConversationHistory`, so a surface cannot silently lose the conversation window. It
  gained injectable `provider` and `consent` parameters in this build precisely so the scripted UI-test
  wiring still goes through it rather than around it. **Do not construct `AgentLoop` directly from a
  surface.**
- **Send routes through `perform(userText:)`** — the sole gated entry. No second path was added,
  `perform`'s signature is unchanged, and the private core stays unreachable.
- **Streaming** reuses `StreamingTapProvider` unchanged; deltas are consumed in order on the main actor
  via a serial `AsyncStream`. `MarkdownText` renders the settled answer; the text stays plain while
  streaming (the Build J rule).
- **Consent (L15)** reuses `AgentConsent` unchanged: the first send with the `workout` scope ungranted
  shows the inline prompt. Allow records consent and runs; **Not now records the decline and makes ZERO
  provider calls**, writing no `AgentTurn`.
- **Phases:** `idle · consentPrompt · running · completed · degraded · failed · cancelled ·
  consentDeclined`.

### Multi-step continuation — AS BUILT (Phase 5.3c)

Coach self-drives a multi-step task. The canonical case: *"Look at my Friday workout; I did the same
today — just copy it."* Before this, each step worked but Coach STALLED after every confirmation — the
user had to nudge ("what next?") to get the next card. Now, after the user confirms a step, Coach
proposes the next one on its own, or recognises the task is done and stops.

**Confirmations STAY.** Auto-continuation only makes the model PROPOSE the next card; it never
auto-executes a write. Every write still needs a human tap, so the worst case of a misjudged
continuation is one spurious card the user ignores.

- **Trigger (from `confirmWrite`, success only).** When a confirmed write leaves NO confirm card
  pending anywhere in the thread, `maybeStartContinuation` runs ONE more turn. It is
  **card-count-agnostic**: "log five sets" (five cards, or one) continues once, after the LAST card is
  confirmed. A confirm that leaves other cards pending does not continue; a reject, a resolved-no-write
  (`.gone`/`.rejected`), and a Cancel never continue — those mean the user is steering.
- **Routed through the loop.** The continuation runs through `AgentLoop.performContinuation(signal:)`,
  which shares `perform`'s consent + spend-cap pre-flight and writes exactly one `AgentTurn` — so a
  continuation is a normal turn for accounting, cost, and consent. It is owned above the cover like any
  turn (L17), so closing Coach mid-continuation does not cancel it.
- **The outcome signal.** The continuation carries no user message. It is driven by a **system** message
  (`CoachModel.continuationSignal`) that names the action just applied (the Swift-built verb + card
  summary) and instructs the model to propose the immediate next step or stop. The current workout state
  the model reads comes from the ambient ACTIVE WORKOUT SESSION block, which the loop rebuilds from the
  store each turn and so already reflects the just-confirmed write. **No fabricated user text is ever
  saved:** the continuation's `AgentTurn.userText` is empty, and it renders in the thread as an
  assistant-only answer (no question bubble).
- **One step at a time (system prompt, `coach-scope-11`).** The prompt tells the model: work through a
  multi-step request ONE step at a time; on a CONTINUATION note propose only the immediate next step;
  never repeat a step already applied; never start a new workout while one is active; when the whole
  request is done, say so in one line and stop. For a normal (non-copy) continuation it derives that next
  step from the ambient ACTIVE WORKOUT SESSION context. **`coach-scope-11` adds one exception:** if the
  continuation note itself names the exact next values (a copy — see below), the model uses those verbatim
  and does NOT re-derive from the session view or ask the user. The non-copy default is unchanged.
- **Continuation cap (defense-in-depth).** `CoachModel.continuationDepth` counts continuations since the
  last human action; a user message and a confirm both reset it, firing increments it, and a continuation
  is refused at `maxConsecutiveContinuations` (2). In normal flow the confirm that triggers a
  continuation just reset the counter, so it never climbs past 1 — the cap only ever bounds a
  hypothetical continuation-fires-continuation bug. The human tap and the spend cap are the real bounds.

See `docs/features/agent-layer.md` (multi-step continuation) for the loop-side mechanism.

### Faithful copy — the code-built ledger (Phase 5.3c fidelity, reverses "signal-not-ledger")

A device Tier-2 run of "copy my workout" collapsed 13 source sets across 3 grips + 3 bench variations to
ONE grip, logged warmups as working, and dropped RIR — because the model **re-derived** the plan each
continuation from thin, logged-so-far-biased context. The 5.3c "signal-not-ledger" lean is **REVERSED** on
that evidence: CODE now builds the plan; the model only renders each handed target.

- **A copy is `start_session` WITH a source id.** To copy, the model reads the source (`get_session_detail`)
  then calls `start_session` with `sourceSessionId`. A start with **no** source id is a normal fresh workout,
  behaviourally identical to before (a hard invariant, tested).
- **CODE builds a per-set ledger on the start confirm (D7).** On a successful start-with-source confirm,
  `CoachModel.buildCopyLedger` reads the source's `WorkoutSet`s (ground truth, ordered) and fills an ordered
  list of targets — variation + set-type + reps + load + RIR — with a next-unlogged pointer. **No model
  extraction**, so the copy is faithful by construction and bypasses the read-notation gap. In-memory,
  task-scoped, never persisted.
- **Each continuation hands the EXACT next target (D6).** The continuation signal, while a copy is active,
  names the precise next set (`exerciseId`, `variationKey`, `setKind`, `reps`, `loadKg`, `rir`) and tells the
  model to log THAT one — it does not re-derive. A set-write confirm advances the pointer by one (D3) — **only when
  the confirmed set MATCHES the current target** (Slice 2, LOCKED #13; see "A paused copy resumes with a button").
- **After the last target the copy proposes FINISH (D5), not another set** (with the note the user asked for).
  On the finish confirm the ledger is cleared and the task is done.
- **Stop-and-surface, never silently skip (D9).** A source set `log_set` can't express (a machine-stack/band
  load, or an exercise no longer in the catalog) is flagged unresolvable at build time; when the pointer
  reaches it the continuation STOPS the auto-copy and tells the user that one set can't be copied — current rule
  (Slice 2): tap **Skip this set** to move on, or stop by finishing — it never logs a substitute and never skips
  silently. (Surfaced via the continuation turn's
  text, not a new card type — a logged set is essentially always resolvable, so this is a defensive halt.)
- **A reject ends the copy (D10).** Cancelling a card clears the ledger and stops auto-continuation — the user
  is steering; this build does not re-sync the ledger to manual edits.
- **Read-parity (independent of the ledger).** The read tools' per-set output and the ambient block now carry
  each set's **set-type (warmup) and RIR**, not just load × reps — so the model can see and talk about a past
  or active session's warmups and per-set RIR. The ledger does not depend on this (it reads `WorkoutSet`
  directly); this is for the model's own reasoning.
- **A copy is FAITHFUL-ONLY — no per-set overrides (trust guard, Fix 1).** The ledger is built by CODE purely
  from the source set-for-set (no override input; `buildCopyLedger` and `StartSessionArgs` carry no adjustments),
  so a request to "copy but with a change" (a different RIR/load/reps/set-type/variation, skip a set, add a set)
  **cannot** be honoured during the copy — a compliant model logs the source values verbatim. On device Coach
  used to AGREE to such a change, drop it, and then CLAIM success (twice, including at finish). The guard is
  instruction-only: the copy signal AND the `start_session` tool description now state that a copy reproduces the
  source exactly and per-set changes are not applied during it, and tell the model to say so plainly rather than
  agree, claim, or offer to apply it after finishing (a finished workout can't be edited). The `start_session`
  description carries it too because the false promise is made on the FIRST copy turn — before any copy is active
  and before any continuation signal exists. **This adds no override support** — actually applying a requested
  change during a copy is a separate future build; today Coach declines it honestly.
- **The copy block OWNS copy-turn behavior — no ambient competition (boundary-drive fix).** On device the copy
  was faithful but the continuation broke at boundaries (a different exercise, or two sets sharing reps): the
  model read the session view and asked the user "what's the next set?" instead of using the handed-over target.
  Root: the base prompt told every continuation to derive the next step from the ambient session view, which
  competed with the copy signal. Fixed BOTH ways so nothing competes: (1) the copy signal now states outright
  that the note is the single source of truth for a copy — do NOT consult the ACTIVE WORKOUT SESSION context and
  do NOT ask the user which set is next (the one exception is a genuinely un-copyable set, D9, which still asks
  skip-or-stop); (2) the base prompt (`coach-scope-11`) DEFERS to an exact-values continuation note. A non-copy
  continuation, which carries no exact-values note, still derives from ambient exactly as before.
- **A proposal-bearing continuation always renders (silent-stall fix).** `settle()` used to append a
  continuation's exchange + confirm card only when the turn also produced TEXT, so a copy continuation that
  emitted a `log_set` card but no prose was dropped — no card, and the resume line was suppressed too (it only
  fired when there were no proposals). Now a settled turn joins the thread when it produced TEXT **or** a card
  (exactly one exchange either way); the resume line covers only the produced-nothing case. So a copy no longer
  silently stalls after a set when the model is terse. **Proof note:** this half (the settle render gap) is pure
  code and unit-provable; the boundary-drive half is prompt/signal wording — its real proof is the Tier-2 device
  re-run, since a unit test can assert the strings carry the right instructions but not that the model obeys them.

### A paused copy resumes with a button, and never skips its target (Slice 2, 2026-10-04; LOCKED #13)

- **The copy advances only on its target.** On confirm, `copyPointer` moves only when the confirmed `log_set`
  matches `copyLedger[copyPointer]` — `CoachModel.confirmedSetFulfils`: the SAME comparison copy-target validation
  uses (`correctedCopyArgs` returns nil — exercise, canonical variationKey, set kind, reps, RIR nil-vs-0 exact,
  load via the trimmed-kg rule with nil == 0), and the target must be resolvable (D9: a same-fields set for an
  unresolvable target would be a substitute). Any other set confirmed during a copy — the user asked for it on
  their own turn — is SAVED, the pointer stays, and the continuation that fires re-proposes the SAME target.
  User turns are still never validated or corrected (that would override what the user asked for).
- **"Copy paused." + a "Continue copy" button.** Current rule (Slice 3): the line and the buttons are DERIVED from
  state, not written by settle — the line shows whenever the copy is paused (`isCopyPausedState`: copy active, no run
  in progress, no card pending in the LATEST exchange), rendered after `reason`/`reasonFollowUp` (so a failed
  continuation still reads error first), with its own id `coachCopyPausedLine`. A **Continue copy** button sits under
  it (`coachContinueCopyButton`) whenever the next step can be taken — a copyable set, or the finish step. Tapping it starts a REAL continuation through the existing path
  (`beginRun(.continuation)` → `performContinuation`) whose signal (`copyResumeSignal`) names the resume and then
  carries the same copy block as a confirm-driven continuation (`copySignalBody`): the exact next target, or the
  finish step once every set is logged.
- **Visibility (Slice 3, derived):** Continue copy = `isCopyPausedState` AND the next set is copyable or every set is
  done; Skip this set = `isCopyPausedState` AND the next set can't be copied — **only Skip shows there** (Continue
  would re-propose the same un-copyable set). Because nothing is cleared by a run, both come back after a typed
  message that leaves the copy idle (Slice 2's `copyPaused` flag vanished for good after any typed message). The
  tap re-checks visibility, so a double tap starts one continuation.
- **ONE pending-card rule (Slice 3, D4):** the buttons, the paused line AND the auto-continuation all use
  `hasPendingCardInLatestExchange` — a card still waiting in the LATEST exchange is the next step; an un-actioned card
  on an OLDER exchange is stale and stops counting once a newer exchange exists, so it can never hide the buttons or
  halt continuations forever (the device-stall reason the continuation's check was narrowed in the first place).
- **The copy status note on typed messages (Slice 3, D1).** While a copy is active, a TYPED message carries a
  TASK-SPECIFIC system note (`copyStatusNote`) placed directly after the user's message, at the end of the input
  (where a continuation signal sits). It is built from the ledger: progress ("L of N source sets logged[, S
  skipped]"), then EITHER the exact next set (the same values the copy block names) OR the un-copyable set (with the
  Skip button) OR "only the finish step remains", then the rules — never propose a logged set again; an EXTRA set is
  logged as an extra, outside the copy, and said plainly; "continue" means exactly the next set (or finish); the user
  can also tap Continue copy. It travels through the turn input (`AgentTurnInput.user(text, statusNote:)`) and is
  NEVER saved — only the user's text is persisted. Absent when no copy is active. **WHY:** a typed message used to
  reach Coach with no copy state, so after the last set it rebuilt a set from its own earlier proposal and the
  confirm saved a DUPLICATE (device, 2026-10-04).
- **Extra sets are supported (Slice 3, D2).** The copy block's guard and the `start_session` description now forbid
  only CHANGING a source set as it is copied (RIR, load, reps, set type, variation); an extra set the user asks for is
  logged as an extra outside the copy, and skipping happens only through the Skip button. Whether Coach actually stops
  re-proposing logged sets and logs extras correctly is MODEL behaviour — its only proof is the device run.
- **The continuation cap (D5) cannot block it:** a tap is a human action, like a confirm or a message — it resets
  `continuationDepth` to 0 and counts this continuation as 1.
- **A typed "continue" stays an ordinary message** — no text matching. With the match rule it can no longer skip a
  target: whatever set it leads to is saved, and the pointer moves only if it is the target.
- **"Skip this set" (D9 skip).** When the copy's NEXT target is unresolvable (the D9 halt), a **Skip this set**
  button shows (`coachSkipSetButton`) — ALONE since Slice 3 — while the copy is paused. A tap advances `copyPointer` by EXACTLY ONE (the skipped set is NOT logged) and starts a real
  continuation (`copySkipSignal`: names the skip, then the shared copy block) for the next target, or the finish
  step if it was the last set. Same double-tap guard and depth reset as Continue copy. **It is the ONLY way the
  pointer moves without a matching confirm.** Without it the match rule would loop: an unresolvable target can never
  be matched. Skips are counted (`copySkippedCount`), so the finish step states the true numbers ("All N source sets
  are done: L logged, S skipped because they couldn't be copied.") instead of "all N … logged".
- **"Stop" in that state = finish the workout now.** There is no separate stop control: the copy ends when a
  `finish_session` (or discard) card is confirmed (D5) or any pending card is cancelled (D10). The D9 instruction
  (copy block, task-specific) tells Coach to offer the Skip button or to stop by finishing, and to propose
  `finish_session` only if the user asks to stop.

### Confirmed rows carry their summary inline (follow-up c, confirmed half) — AS BUILT (2026-09-25)

Before this, a confirmed proposal rendered a bare verb — `✓ Logged` — discarding the rich summary the pending
card had shown. Scrolling back, the transcript was a column of identical checkmarks with no indication of WHAT
was approved, and the richer summaries (variation / warmup / RIR, follow-up b) made the loss more glaring. Now
the confirmed row KEEPS the summary inline: `✓ Logged — Dip: BW × 7 · warmup · RIR 0`.

- **One shared site, every write type.** The `.confirmed` branch (`CoachView.confirmedNote`) now passes the
  proposal's `summary` alongside the verb; the line is built by `CoachModel.confirmedLine(verb:summary:)` — a
  single pure function, so log_set, finish, discard, delete, RIR, edit, start/copy, note, bodyweight, and every
  routine / custom-exercise write benefit uniformly. No per-type special-casing. The pending, gone, and rejected
  rows are untouched; the CANCELLED path is a deferred separate slice (cancel still removes the card).
- **Duplicate-verb guard.** Roughly half the summaries LEAD with the imperative that is the present tense of the
  confirmed verb ("Log …" under "Logged", "Delete …" under "Deleted", "Start workout …" under "Started", "Edit …"
  under "Updated", plus Create/Rename/Add/Remove), so a naive `"\(verb) — \(summary)"` would stutter
  ("Logged — Log …"). `confirmedLine` strips that duplicate FIRST WORD; a summary that does not lead with the
  verb ("Copy of …", "Pull-up: … RIR 1 → 2", "New order: …", "Add weigh-in: …") is appended verbatim. The
  strip is word-scoped, never a substring cut.
- **Joiner = the spaced em-dash `—` (U+2014).** The SAME clause separator the summaries already use internally
  ("Copy of Sep 20 — …"), NOT the middle-dot `·` (that is the in-line element separator and between verb and
  summary would read as one more set field). The copy-start line therefore carries two em-dash levels
  ("Started — Copy of Sep 20 — 3 × Dip warmup, …"), which reads cleanly.
- **Layout.** Same footnote / secondary `Label` + checkmark; no `lineLimit` / width frame, so the longer text
  wraps at the container width exactly as the rejected note already does.
- **TRANSIENCE LIMIT (explicit).** This improves WITHIN-SESSION scrollback only. `WriteProposal`s are never
  persisted and `loadThread` never resurrects them (the Slice-1 transience invariant), so a REOPENED
  conversation renders from `AgentTurn.responseText` and carries no confirm cards at all — the confirmed rows,
  with or without their summaries, are gone on relaunch. Restoring "what was approved" to a reopened
  conversation would need the writes recorded in the turn text or a new persisted surface — out of scope here.

### Copy-target validation — the ledger is ground truth, the model's args are advisory (2026-09-26)

The faithful-copy ledger is built in CODE from the immutable source, but the MODEL still emits its own `log_set`
arguments each continuation — and it can diverge from what it was handed. On device it sent `rir: 0` for a
warmup whose source had NO RIR, which would have logged the set as "taken to failure" (RIR 0 ≠ no RIR). No code
coerced the nil; the 0 originated in the model's tool call. So during a copy the LEDGER is ground truth and the
emitted args are ADVISORY: code compares them and corrects any divergence before the card is shown.

- **Where it hooks.** `CoachModel` settle, where the turn's proposals meet the ledger (both are on `CoachModel`;
  the tool executor cannot see the ledger). `validatedCopyProposals` runs on the settled proposals BEFORE they are
  attached to the exchange, so the user only ever sees the corrected card.
- **Gate — continuation-driven copy sets only.** It runs only when `isCopyActive && turn.userText.isEmpty` (a
  continuation carries no user text). A normal log, and a USER-driven log during a copy (the user is steering), are
  never touched.
- **One-per-turn CAP (2026-09-27) — the "propose ONLY this one set" contract is now enforced in CODE, not just
  instructed.** A copy continuation turn accumulated SIX identical `log_set` proposals across its iterations on
  device (the loop runs up to `maxIterations` rounds and the model re-proposed the same target each round, because
  the pointer only advances on CONFIRM); confirming them advanced the pointer past the later (squat) targets and
  logged the wrong exercise as silent bad data. `cappedCopyProposals` now keeps only the FIRST write proposal of a
  copy continuation, drops the rest, and records the dropped count. The **old multi-proposal exclusion is REMOVED**
  — it was what routed that batch AROUND validation, so all six kept the model's RIR 0. Now the single survivor is
  ALWAYS validated. **Cost (settle-side, not loop-side):** the loop-side stop was rejected as unclean — `AgentLoop`
  is surface-agnostic and holds neither the ledger nor the sink, and one iteration can still emit several calls — so
  the model may still burn iterations and a copy step can still end `.degraded`; the cap fixes the DATA (one
  validated card, one pointer advance per confirm), and the drop-and-tell reduces recurrence.
- **Drop-and-tell.** When proposals were dropped, the NEXT continuation signal states plainly that the previous turn
  over-proposed, how many were ignored, and that the model must call `log_set` EXACTLY ONCE per turn then stop and
  wait for the confirm. `copyDroppedLastTurn` carries the count; a behaving turn (≤1 proposal) resets it to 0, so the
  notice appears once per offence.
- **Fields compared** against `copyLedger[copyPointer]`: exerciseID, variationKey, setKind, reps, rir — EXACT
  (variationKey is canonical on both sides — since 2026-09-30 the ledger and `log_set` run the same
  `VariationKeyValidator` — so exact is correct; rir compares nil-vs-0 exactly, the whole point).
  loadKg is compared via the trimmed-kg string form with `nil == 0` (both = bodyweight), NEVER a raw `Double ==`,
  so a model that sends `loadKg: 0` for a nil-load target and float-representation noise are not falsely flagged.
- **The correction is now SILENT.** A corrected proposal is rebuilt with the ledger's values and its summary, so a
  FAITHFUL copy is what the user sees. `WriteProposal.correctionNote: String?` still records the fix (e.g. "RIR
  corrected to none (source had no RIR)") as a diagnostic/test surface, but it is **no longer rendered on the card**
  — the internal correction plumbing should not reach the user, and a faithful card carries no explanation it doesn't
  need. (Earlier (2026-09-26) the note rendered under the summary; that render was removed 2026-09-27.)
- **Signal RIR value, no how-to (was "Approach 1", removed 2026-09-29).** The copy signal still STATES the target's
  RIR value (`rir=none (no RIR recorded)` for a nil-RIR set), but it no longer explains HOW to express "no RIR". The
  sharpened "OMIT the rir argument … `rir=0` claims taken to failure" instruction added 2026-09-26 was REMOVED once
  the schema fix (below) was device-proven: expressing "no RIR" is a property of the log_set TOOL, not a property of
  the copy task, so it belongs in the schema (authoritative, present every turn) — not in a per-turn task-scoped
  reminder. A per-turn reminder for a tool-level property is redundant text, and a prompt instruction cannot
  out-argue an authoritative structure that says otherwise.
- **The log_set SCHEMA is the fix (2026-09-27).** On device the model sent `rir: 0` for the nil-RIR warmups even with
  the earlier signal instruction, because log_set's rir was a bare non-nullable `{"type":"integer"}` with no
  omit-guidance — so the only schema-valid way to say "no RIR" was to omit the key, and nothing told the model that.
  It is now `["integer","null"]` with an explicit "omit or null = no RIR; 0 = to failure" description (mirroring the
  sibling `loadKg`/`change_set_rir`, both of which the model already handled correctly). This fixes the ROOT for ALL
  log_set calls, not just copies, and a 2026-09-27 device run confirmed a clean copy with no stale "don't confirm"
  prose — which is why the signal's per-turn omit instruction could be removed. See `docs/features/agent-layer.md`.

### Guidance LAYERING — where each rule lives (2026-09-29, coach-scope-12)

The 5.3c arc produced two conflicts where a rule sat in the wrong layer and silently fought another (the base
prompt's "derive from ambient" vs the copy signal's exact values; log_set's rir schema vs a prompt instruction).
The architecture's real limiter is **conflict surface, not tokens** — the per-turn floor is ~9.5k tokens against a
100k budget, but every always-on rule that can contradict task-scoped or code-held truth is a latent bug. So each
piece of guidance has a designated layer, and new workflows must place their rules accordingly:

- **(A) UNIVERSAL** — true every turn (identity, tone, safety, formatting, retrieve-first, the relative-day rule) →
  the base system prompt (`CoachSystemPrompt`), which is cached.
- **(B) TOOL-LEVEL** — a property of a specific tool (how to express "no RIR", where a set id comes from, what
  omitting an arg means) → that tool's description/schema, never restated in the base prompt.
- **(C) TASK-SPECIFIC** — only relevant while one workflow is active (the multi-step continuation rule, the copy
  exact-values) → a task-scoped injected block (the continuation signal), never the always-on prompt.

Cleanup applied under this principle: the multi-step continuation rule moved OUT of the base prompt into the
continuation signals (both branches carry it; the non-copy branch was strengthened so nothing was lost); the
set-id-source how-to was trimmed from the base prompt (kept in the set-tool descriptions + the ambient block);
`edit_set`'s optional args gained "omit = leave unchanged" descriptions; and the date anchor was split so its static
rule is cached in the base prompt while only "Today is <date> (<weekday>)." rides per-turn. `promptVersion` →
`coach-scope-12`. See `docs/features/agent-layer.md` and `docs/decisions.md`.

### log_set refuses a variation that changes meaning, tidies one that differs in formatting (2026-09-30)

Issue 1, step 1 — a CODE fix, not a guidance change. `log_set` used to store whatever `variationKey` the model
wrote, so a wrong key silently split an exercise's history (and an invalid value could put one grip on the card
while a different key was stored). Now `VariationKeyValidator` checks the key against the exercise's real
dimensions (bundled or custom):

- **Refused** (a dimension the exercise lacks, a value that isn't an option, a MISSING dimension; any attribute on
  dip) → the model gets a `rejected` tool result naming every dimension and its options, and **no card is shown** —
  the model corrects and retries. **A missing dimension is never filled with the default** (a pull-up's "Standard ·
  Neutral" is not what most people mean — silent filling is the defect).
- **Tidied** (dimensions out of order, capital letters) → the canonical key, which is what the card names and what
  is stored — the same bucket as the logger's own sets.
- **Re-checked on confirm**: a refused key at confirm resolves the card to `.rejected` with the reason (no write,
  no "Couldn't save" toast).
- **Copy path**: the ledger runs each source key through the same validator. An old key in a different ORDER is
  tidied, so the handler and copy-target validation agree (no false "variation corrected"); an old key that no
  longer means a valid variation makes that set unresolvable — the copy stops at it and asks (D9), rather than
  logging the bad key or guessing a default. The start card groups on the same tidied key.

Still to come (later Issue 1 steps): dimension discovery in `resolve_exercise` and `log_set`'s description; until
then the model first learns a dimension exists from the refusal. See `docs/features/agent-layer.md`.

### Coach knows each exercise's variation choices, and asks (Issue 1 steps 2–3, 2026-10-04)

On device Coach squashed bench press's two choices into one muddled question, and on a routine guessed "Overhand" and
read "standard" in "standard pull-up" as a grip width — because it was never told what dimensions an exercise has.
Now (tool-level guidance only — no prompt, schema or screen change):

- **`resolve_exercise` tells Coach the choices.** A confident match lists each variation dimension — its label and
  options (and the key the tools need) — or an empty list for an exercise with none (dip). It **never** shows the
  default: if Coach could see it, it might pick it instead of asking, the silent fill the app refuses.
- **Ask, one question, each dimension separately.** When the user didn't say which option, Coach asks before logging
  or adding — e.g. "Grip width: wide, standard or narrow? Grip direction: overhand, neutral or underhand?" — never one
  merged list, never picking for the user, and never treating an ordinary word ("standard", "regular", "normal") as a
  choice unless the user clearly meant it.
- **Same variation mid-workout.** If this workout already has the exercise in exactly ONE variation and the user names
  none, Coach reuses it — the confirm card shows it before anything is saved. Two or more variations: it asks.
  Routines have no workout context, so `add_entry` always asks.
- **A copy is unaffected.** Both rules apply only when no exact variation was given — by the user or by a
  continuation note — so a copy's note, which hands the exact variationKey, still wins (the copy signal is unchanged).
- **Proof.** The data half (dimensions present, no default) is unit-tested; whether Coach actually asks, and asks
  well, is model behaviour — only the device run proves it. The validator's refusal stays as the safety net. See
  `docs/features/agent-layer.md` ("Variation choices").

## LOCKED decisions

These implement the 2026-08-19 agent-first shell design gate (`docs/decisions.md`, locks L1–L19). No
autonomous process may change them; escalate to the human.

1. **L1 — Coach is a full-screen COVER presented from the fifth tab slot, NOT a tab switch.** The selected
   tab must never become Coach. **WHY:** a cover can be presented from anywhere later (5.3, mid-workout);
   a real tab cannot, and the four existing tabs keep their full height.
2. **L2 — Five slots: Today · History · Progress · Stats · Coach.** Analytics is DISPLAYED as "Stats" —
   a display string only. **The view, its file name, its screenshots, and `docs/features/analytics.md`
   all keep the Analytics name.** The Coach slot is accent-tinted and never renders as selected.
3. **L3 — NO persistent agent bar anywhere in the app.** **WHY:** a bar that opens a screen on tap is a
   button dressed as a text field, and one that accepts input must render its answer over History or
   Progress.
4. **L4 — Start and finish stay on Today**, so logging works even when Coach is unavailable. Coach can also start or
   finish a workout, but only through a confirmation card the user taps. (Amended 2026-10-04, operator-approved; original in docs/decisions.md.)
5. **L5 — Coach can't be opened from inside the logger.** Showing Coach over the logger would stack one full-screen
   view on another, which must be decided deliberately against the logger's LOCKED dismissal rules
   (docs/features/logger.md). While a workout is active, Coach is reachable from the tab bar — closing the logger
   leaves the workout running — and can log sets into it. (Amended 2026-10-04, operator-approved; original in docs/decisions.md.)
6. **L8 — ONE permanent thread; NO new-conversation button anywhere in this surface.** Exactly two
   controls: close and send.
7. **L15 — starter groups. ~~ACT is shown, dimmed, tagged LATER, and INERT.~~ AMENDED 2026-09-21.**
   ORIGINAL (Phase 5.2): four groups — ASK · ANALYSE · PLAN · ACT — with ACT shown but inert (dimmed,
   tagged LATER), its inertness enforced in Swift (`CoachStarter.isEnabled`, checked in
   `CoachModel.tapStarter`), because no write tool existed yet; a live ACT starter would have spent real
   money to be refused, with the model potentially claiming a write it had no tool for.
   **AMENDMENT (authorized by the operator, 2026-09-21):** write tools shipped in 5.3/5.3b/5.3c, so that
   justification is false and the inert "arrives later" ACT surface now MISINFORMS the user (a stale-surface
   guardrail breach). The **ACT starter, the ACT group, the "LATER" badge, the `isEnabled` flag, and the
   "arrives later" notice are REMOVED**; the empty state ships three live groups (ASK · ANALYSE · PLAN).
   Coach writes flow through the normal conversation + tap-to-confirm cards, not a dedicated starter.
   Resolution = corrected copy, minimal (Option 1): a LIVE one-tap ACT starter is a deferred separate
   feature, NOT reintroduced here. The other L-locks are unchanged.
8. **L16 — send and stop are ONE control**, three states (dim arrow → accent arrow → accent square).
   No separate Cancel.
9. **L17 — closing the cover must NOT cancel a running turn.** The conversation model is owned ABOVE the
   cover. **This is the one genuine architectural requirement of the design** and it constrains Build 2b:
   the model cannot be `@State` inside `CoachView` once turns are real.
10. **L18 — NO microphone.** The system keyboard's dictation key covers it. **WHY:** a custom mic means
    live transcription (the parked `SFSpeechAudioBufferRecognitionRequest` work) for no gain.
11. **L19 — NO attachments (photos or files).** `LLMMessage` is text-only.
12. **Coach never shows raw provider or network text (LOCKED, authorized by the operator 2026-10-04).** Every
    failure shows the approved CATEGORY copy (`AgentFailureCopy`, the table in "When a turn fails" above); the
    technical detail (status, code, raw payload) is kept in the turn record (`AgentTurn.errorMessage`), never
    on screen. This promotes agent-layer component #13 ("states plainly why the agent is not answering") to a
    locked rule. **WHY:** on device an out-of-credit account put the provider's raw JSON error on the Coach
    screen as the reason line — no layer mapped errors to user copy.
13. **A copy advances only on its target; a paused copy resumes through the "Continue copy" button (LOCKED,
    authorized by the operator 2026-10-04).** The copy pointer moves only when the confirmed set MATCHES the copy's
    next target (the copy-target validation comparison); any other set is saved but the pointer stays. A paused copy
    shows "Copy paused." with a **Continue copy** button, which starts a real continuation handing Coach the exact
    next target (or the finish step). When the next set can't be copied (D9), a **Skip this set** button advances
    the pointer by exactly one, past it — **the ONLY way the pointer moves without a matching confirm.** **WHY:** a
    typed "continue" was an ordinary user turn — Coach was not handed
    the target, validation did not run, yet the confirm advanced the pointer, so a copy could log a wrong set and
    skip the right one. (Not to be confused with routines.md LOCKED #13 or this file's L13 label.)
    **AMENDED 2026-10-04 (Slice 3, operator-approved; the text above stands):** (a) while a copy is active, every
    TYPED message also carries a copy status note — built from the ledger, sent right after the user's message, never
    saved — stating progress and the exact next set (or the finish step), and that an extra set is logged outside the
    copy; (b) "Copy paused." and the buttons are DERIVED from state (copy active, idle, no card pending in the latest
    exchange — the same pending-card rule the auto-continuation uses), so they survive a typed message; Continue copy
    shows when the next step can be taken, and ONLY Skip this set shows when the next set can't be copied.

## Edge cases & nuances

- **The empty state shows only while idle AND nothing is typed.** Typing replaces the starters.
- **A whitespace-only field is not a question** — the send button stays disabled.
- **Starter text lives in `CoachStarters.all`**, one place, as data — never inline in the view body.
- **STARTER COPY IS DISPLAYED COPY.** SwiftUI renders it in the app's voice, so it follows every
  user-facing rule — terminology, the middle-dot separator, and units. **A starter therefore carries no
  unit and no fabricated figure at all:** it illustrates its category, and a hardcoded unit is wrong for
  half the users by construction. (The one starter that names a span — "over the last 3 months" — is a
  time window inside a question a user would really ask, not a weight unit or an invented data figure.)
- **`CoachUITestState` is inert without its launch argument**, mirroring `UITestSeed` and
  `AgentUITestScript`; a unit test pins that production returns nil.
- **A `-uitestCoach…` INJECTED exchange cannot be rated.** It is a synthetic thread entry with no
  `AgentTurn` behind it, so `rate` finds no row and treats the tap as a failed write (toast, no UI
  change) rather than silently accepting it. Screenshot ratings are therefore seeded **on the turn rows**
  by `-uitestSeedCoachRatings`, which is the shape production writes.
- **Every Coach UI-test launch passes `-uitestClearAgentTurns`.** `AgentTurn` rows survive
  `app.launch()` within one run, and a non-empty thread suppresses the empty state (which needs
  `thread.isEmpty`), removing the starter buttons. XCTest runs tests alphabetically, so a seeding test
  that sorts before `testStarters_liveFillsField_actDoesNot` leaks its rows into it — measured when the
  Build 3 rating tests were added and aborted a screenshot regen. Clearing on every launch makes the
  suite order-independent instead of accidentally-ordered.
- **Tab access in UI tests must be BY LABEL**, never by index — this build added a fifth slot, so any
  position-based tab access now lands on the wrong screen.

## Open items

- **✅ CLOSED (Build 2b) — `AgentLoop.live` is no longer dead code.** Coach builds every turn through it,
  so `StoreConversationHistory` is attached. Proven, not assumed:
  `CoachTurnTests.testSecondTurn_carriesFirstTurnsTextOnly_noToolMessages` asserts a second turn's request
  carries the first turn's user text AND answer text, and carries NO `.functionCall` / `.toolResult` from
  it (L10b). **The note-analysis card still constructs its own loop** and so still gets the empty default
  history — correct for a one-shot card, but it means `live()` is the Coach path only.
- **✅ CLOSED (Build 2b) — L17 is satisfied.** The model moved to `AppShellModel`; the cover observes it
  via `@Bindable`. `testTurnSurvivesWithNoViewAtAll_andCompletes` runs a turn to completion with no view
  in existence, and `testShellReturnsTheSameCoachModel_soReopeningReattaches` proves re-presenting the
  cover re-attaches rather than starting fresh.
- **The Coach tab TITLE is not accent-tinted.** The icon is (via an `.alwaysOriginal` tinted `UIImage`),
  but SwiftUI exposes no per-item control over a tab title's colour. Since the slot is never selected it
  never renders in the SELECTED style — the part of L2 that matters — but the word "Coach" follows the
  system's unselected style. Revisit only if it reads wrong on device.
- **✅ CLOSED (Build 2c) — the thread is rendered.** See "The conversation thread" above.
- **✅ CLOSED (Build 2c) — the note-analysis card arrived here.** Coach is now the app's only agent
  surface; the card was removed from Analytics per L7. Analytics metric #5 (the simple note↔volume
  pairing) stays, untouched — it is the offline baseline LOCKED #3 requires.
- **✅ CLOSED (Build 3) — answers can be rated.** See "Rating an answer" above. `AgentTurn.rating` now
  has a capture UI; the retention classes of LOCKED #4 have a real signal to select on. **The pruning that
  acts on them shipped at Build 9d** (`AgentRetentionPruner`) — negatives kept in full, positives trimmed
  to a short trace, unrated pruned at 90 days / 500. **Scrollback is therefore now BOUNDED by retention:**
  the thread renders from `AgentTurn`, so a pruned unrated turn disappears from the user's scrollback — the
  rule working as locked. See `docs/features/agent-layer.md` (Build 9d).
- **✅ CLOSED (Build 4) — spend is bounded.** The monthly ceiling stops a turn before it starts and
  Coach says why; the allowance display lives in Settings. See "The spend cap in Coach" above.
- **✅ CLOSED (Build 9a) — agent memory (Settings) and the L14 clear-conversation row.** The Coach Memory
  list (view/add/edit/delete) and the Clear Conversation cutoff both ship in Settings. The clear-conversation
  cutoff is respected by BOTH the visible thread and the prompt window from one shared rule (above). See
  "Clearing the conversation" above and `docs/features/agent-layer.md` (#17 UI half).
- **✅ CLOSED (Build 9b) — the memory proposal card (L13).** Coach offers a `⟦REMEMBER⟧` fact; the user
  confirms; Remember writes `confirmedProposal` memory. The card is transient (gone on reopen) and the marker
  never renders. The only remaining #17 item is the later "delete all agent data" action. See "The memory
  proposal card" above.
- **✅ CLOSED (2026-08-21) — the fixture answer is in lbs.** `fixtureAnswerDoNotCopy` hardcoded kg while
  the app renders lbs, so three captures (`coach-03`, `coach-06`, `coach-09`) showed two units in one
  frame. Its figures are now lbs (225 lbs × 5, e1RM 262.5 lbs — still Epley-consistent, as the kg
  original was), and all three captures were regenerated and checked by opening the image. The NAME and
  the do-not-copy marking are unchanged: they were doing their job and were never the problem.
  **Aligning it did not make it unit-correct** — it is still wrong for a user whose display unit is kg,
  which is acceptable only because the string never comes from the agent. Real answers route every
  figure through `AgentToolRegistry`'s display-unit seam (CLAUDE.md rule #4).
- **✅ CLOSED (2026-08-21) — the ACT starter carries no unit.** It read "Log 3 sets of 8 at 60 kg on
  bench" and rendered in `coach-01-empty-state-dark.png` in an lbs app; it now reads **"Delete the last
  set I logged"** (id `act-delete-set`, was `act-log-set`). The fix REMOVES the unit rather than
  converting it: a chip illustrates its CATEGORY, not a specific command, so it needs no figure at all —
  and making starters unit-aware would be real machinery for a control that was inert at the time
  (pre-5.3 write tools; the ACT starter was later removed entirely — L15 amended 2026-09-21).
  - **THIS REVERSES A CALL MADE ONE BUILD EARLIER.** When the `fixtureAnswerDoNotCopy` kg mismatch was
    fixed, this was deliberately left open on the argument that a starter is an example of what a user
    might TYPE — and a user may well type kg. **That argument was wrong.** A starter chip is rendered by
    SwiftUI, in the app's voice, on an app surface; the user has not typed anything yet. It is
    DISPLAYED COPY and follows the user-facing rules like any other label. The tell was already in the
    tree: `ui-reviewer` flagged it twice, and the second time it escalated the whole gate to FAIL rather
    than accept the documented deferral.
- **✅ CLOSED — both shipped.** The L14 Settings "Clear conversation" cutoff row shipped at Build 9a
  (see "Clearing the conversation" above); the L7 move of the note-analysis card off Analytics into
  Coach shipped at Build 2c (see the ✅ CLOSED note above). No agent functionality lives outside Coach.

## Changelog

- 2026-10-04 — **Coach always knows where a copy stands (Slice 3).** Typed messages during a copy carry a status note (never saved); extras are supported outside the copy; "Copy paused." and the buttons are derived from state (Continue hidden at an un-copyable set); one pending-card rule (latest exchange). LOCKED #13 amended. See "A paused copy resumes with a button".
- 2026-10-04 — **A paused copy resumes with a button and never skips its target (Slice 2).** The pointer advances only on a matching confirmed set; "Copy paused." + a "Continue copy" button replace "say continue"; an un-copyable set gets a "Skip this set" button, the only non-matching advance (LOCKED #13). See "A paused copy resumes with a button".
- 2026-10-04 — **Coach's error experience (Slice 1).** Every failure shows approved category copy, never raw provider text (LOCKED #12); a failed question goes back in the box with a hint; a failed copy continuation shows its error, then the resume line. See "When a turn fails".
- 2026-10-04 — **Coach knows each exercise's variation choices (Issue 1 steps 2–3).** `resolve_exercise` returns the
  dimensions (label, options, key; never the default); log_set / add_entry descriptions tell Coach to ASK in one
  question with each dimension listed separately, to reuse the workout's only variation mid-workout (log_set), and to
  defer to an exact variation from the user or a continuation note (a copy is unaffected). Tool-level only. See
  "Coach knows each exercise's variation choices, and asks".

- 2026-09-30 — **log_set variationKey validation (Issue 1, step 1).** log_set stored the model's variationKey
  verbatim; now it REFUSES a key that changes meaning (unknown dimension, invalid value, MISSING dimension — never
  default-filled) back to the model with every dimension + option and no card, and TIDIES a formatting variant (order,
  letter case) to the canonical key that the card names and the store keeps. Re-checked on confirm (a refused key →
  `.rejected` card, no write). The copy ledger canonicalizes source keys with the same validator (formatting variant
  tidied; meaning-invalid → unresolvable, D9), so the handler and copy-target validation agree; the start card groups
  on the tidied key. Copy-target validation's exact variationKey compare is unchanged (both sides now canonical). No
  schema change (v12). See "log_set refuses a variation…" above and `docs/features/agent-layer.md`.
- 2026-09-30 — **Copy-finish fixes (a device copy completed every set but couldn't be closed).** Four changes so the
  copy's finish step works and says what it means. (1) The overrideGuard + the start_session copy clause NARROW to
  PER-SET changes and now state plainly that a SESSION-LEVEL finish note IS supported (it is finish_session's `note`,
  not a per-set change) — the model had over-refused the note up front ("can't include a changed note") then offered
  it at the end. (2) The copy signal's finish branch is rewritten so finishing is unambiguously a TOOL CALL — "Close
  this workout NOW by CALLING the finish_session tool … do NOT merely SAY … the workout is finished; a text-only reply
  leaves the workout open" (was "Propose FINISH … finish and then tell the user", which the model read as narration
  and so never called the tool → the workout couldn't be closed). (3a) The past-the-end resume-line nudge: a copy
  continuation that produces neither text nor a proposal now nudges "say continue to finish the workout" even when
  copyPointer == count (the old `copyPointer < count` clause excluded exactly the finish turn — the dead-end). (3b)
  `cappedCopyProposals` now prefers a finish_session survivor over a stray log_set, so a terminal finish is never
  dropped by the one-per-turn cap. (4, code) `AgentLoop` inserts a paragraph break before a new ROUND's first text
  delta so two emissions in one turn aren't concatenated with no space — never between deltas of one emission (the
  stream marks the round boundary, not within-round output-item boundaries). Guard/finish-branch/start-desc are the
  copy signal + the finish_session tool (task/tool layers per the CLAUDE.md layering convention); the nudge, cap, and
  separator are code. Deliberately NOT changed: the model's narration prose is not suppressed (a separate design
  question). No schema change (v12). See "Copy-target validation" above and `docs/features/agent-layer.md`.
- 2026-09-29 — **Architecture-review cleanup: each rule in its correct layer (coach-scope-12).** Four small moves,
  no behaviour change, to shrink the conflict surface before new workflows land. (1) The multi-step continuation rule
  left the always-on base prompt (it was TASK-SPECIFIC and had caused the Mode-2 conflict) — the continuation signals
  now carry it (the non-copy branch was strengthened with "ONE step at a time / a SINGLE tool call / never more than
  one step at once" so nothing was lost; every continuation routes through `continuationSignal`). (2) The
  set-id-source how-to was trimmed from the base prompt (kept in the change_set_rir/edit_set/delete_set descriptions +
  the ambient block, where the ids actually are); the base prompt still names the ambient block as a valid source.
  (3) `edit_set`'s reps/setKind/loadKg optional args gained "omit = leave unchanged" property descriptions. (4) The
  date anchor was split: its static relative-day RULE moved into the cached base prompt (referencing the separate
  "Today is" message), leaving only "Today is <date> (<weekday>)." per-turn. `promptVersion` → coach-scope-12. Three
  stale tests that pinned the OLD placement were reconciled to the new one without weakening — the coach-scope-11
  version duplicate removed (coverage lives in `AgentLayeringTests`), the base-prompt continuation-rule test repointed
  at the SIGNALS (non-copy derives from ambient / copy overrides), and the date-anchor test tightened to assert the
  anchor is date-only. See "Guidance LAYERING" above. No schema change (v12).
- 2026-09-29 — **Removed the copy signal's redundant nil-RIR omit instruction.** The log_set rir schema fix
  (8576f5b) is device-proven — the model now expresses "no RIR" correctly with no stale "don't confirm" prose — so
  the 2026-09-26 per-turn omit instruction ("OMIT the rir argument entirely … `rir=0` claims taken to failure") was
  removed from the copy signal's nil-RIR branch (`CoachModel.continuationSignal`). The `rir=none (no RIR recorded)`
  TOKEN is KEPT — the signal still states the target's value; it no longer explains how to express it, because the
  schema does (authoritative, present every turn). Nothing else in the signal changed (noAmbient, exact-values,
  override guard, drop-and-tell, one-set-per-turn all stay). The obsolete `testSignal_nilRir_instructsOmitInWords`
  was removed (the guarantee now lives in `AgentLogSetRIRSchemaTests.testLogSetSchema_rirNullable_withOmitGuidance`).
  No schema change (v12). See "Signal RIR value, no how-to" above.
- 2026-09-27 — **log_set rir schema fix (the deeper cause of the RIR-0 copy bug).** The model kept sending `rir: 0`
  for nil-RIR source warmups despite the copy signal's omit instruction, because log_set's rir was a bare non-nullable
  `{"type":"integer","description":"Optional reps-in-reserve."}` — no null token, no omit-guidance, so omission was the
  only schema-valid "no RIR" and nothing said so. Now `["integer","null"]` with "Omit or send null when no RIR was
  recorded; 0 … means taken to failure, so do NOT send 0 for a set with no RIR" (mirroring its own `loadKg` and the
  `change_set_rir` rir, both handled correctly). Fixes the root for ALL log_set calls; the signal wording is kept
  belt-and-braces. `AgentLogSetRIRSchemaTests`. No schema change (v12 — this is a tool schema). See
  `docs/features/agent-layer.md`.
- 2026-09-27 — **One-proposal-per-copy-turn cap + silent corrections.** A copy continuation had emitted SIX identical
  `log_set` proposals across its iterations; six confirms advanced `copyPointer` past the squat targets, logging 7 dips
  and 0 squats — silent wrong data. The "propose ONLY this one set" contract was instruction-only. Now
  `CoachModel.cappedCopyProposals` keeps only the FIRST write proposal of a copy continuation (gate unchanged:
  `isCopyActive && turn.userText.isEmpty`), drops the rest, and records the count; the survivor is then validated (the
  old `proposals.count == 1` exclusion — which had routed the batch AROUND validation — is REMOVED). The next
  continuation signal tells the model it over-proposed and to call `log_set` exactly once per turn (drop-and-tell,
  `copyDroppedLastTurn`). Settle-side, not loop-side (`AgentLoop` can't see the ledger/sink; a loop stop would need new
  coupling and still wouldn't catch multiple calls in one iteration) — so the model may still burn iterations, but the
  DATA is correct (one validated card, one pointer advance per confirm). Also: the `correctionNote` is **no longer
  rendered** on the card (a faithful copy shows silently); the field is kept as a diagnostic/test surface. Non-copy
  multi-card carry is untouched (`AgentMultiCardCarryTests`). No schema change (v12). See "Copy-target validation" above.
- 2026-09-26 — **Copy-target validation — the ledger corrects the model's copy args (follow-up c, continuation).**
  During a copy the code-built ledger is ground truth, but the model emits its own `log_set` args and can diverge —
  on device it sent `rir: 0` for a warmup whose source had no RIR (RIR 0 = to failure, a wrong claim). No code
  coerced the nil; it was the model's tool call. `CoachModel.validatedCopyProposals` now runs at settle, gated to a
  CONTINUATION during an active copy (`isCopyActive && turn.userText.isEmpty`) and to the single-`log_set` shape,
  comparing the emitted args against `copyLedger[copyPointer]` (exerciseID/variationKey/setKind/reps/rir exact;
  loadKg via trimmed-kg with nil==0, never raw `==`). On divergence it rebuilds the proposal with the ledger's
  values and sets a new `WriteProposal.correctionNote` ("RIR corrected to none (source had no RIR)") that the confirm
  card shows under the summary BEFORE the user confirms. A normal log, a user-driven log during a copy, and a
  multi-`log_set` turn are all untouched. The copy signal's nil-RIR branch now instructs the model to OMIT rir in
  words. No schema change (v12). See "Copy-target validation" above and `docs/features/agent-layer.md`.
- 2026-09-25 — **Confirmed rows keep their summary inline (follow-up c, confirmed half).** A confirmed proposal
  used to collapse to a bare `✓ Logged`, so scrollback was a column of identical checkmarks with no record of WHAT
  was approved — worse now that summaries are rich (follow-up b). The confirmed row now reads
  `✓ Logged — Dip: BW × 7 · warmup · RIR 0`: `CoachView.confirmedNote` passes the proposal's summary and
  `CoachModel.confirmedLine(verb:summary:)` joins verb + summary at ONE shared site (every write type, no
  special-casing). It strips a duplicate leading imperative ("Logged — Log …" → "Logged — Dip: …"; also
  Delete/Start/Finish/Edit/Create/Rename/Add/Remove) and joins with the spaced em-dash `—` the summaries already
  use. Pending / gone / rejected untouched; the CANCELLED path is deferred (cancel still removes the card).
  TRANSIENCE limit: this improves within-session scrollback only — proposals are never persisted and `loadThread`
  never resurrects them, so a reopened conversation renders from `AgentTurn.responseText` with no cards. No schema
  change (v12). See "Confirmed rows carry their summary inline" above.
- 2026-09-25 — **Confirm cards now carry enough detail to confirm intelligently (follow-ups b + d).** (b) The
  log-set / RIR / edit / delete confirm summaries showed only the exercise name + load × reps — you couldn't
  tell which grip you were confirming. They now lead with the VARIATION label (`VariationFormatting.entryLabel`,
  e.g. "Pull-up · Wide · Overhand"), and — matching `SetFormatting.agentSetLine` — the log-set card appends the
  warmup marker and RIR (`· warmup`, `· RIR n`; rir==0 shows "RIR 0", nil omits — the load-bearing distinction);
  the delete card carries the full per-set line (notation + warmup + RIR) for a destructive confirm; the RIR card
  adds the variation + warmup but keeps RIR only in its change clause (no duplicate); the edit card adds the
  variation. (d) The copy START card was byte-identical to a fresh-start card ("Start workout for today …") —
  you confirmed blind. It now reads e.g. "Copy of Mon · Sep 20 — 3 × Dip warmup, 4 × Squat · High bar. Note:
  duplicate workout", built by CODE from the source session's own sets (grouped by variation + set-type, warmup
  distinguished) + its note. A normal fresh start is unchanged (hard invariant, tested). Missing/empty source →
  a safe line that still says "Copy of …". No behaviour change beyond the card text; no tool RESULT text changed.
  See `docs/features/agent-layer.md`. No schema change (v12).
- 2026-09-24 — **Copy trust guard — Coach stops claiming per-set changes it can't make during a copy (Fix 1).**
  A copy is faithful-only (the ledger is code-built set-for-set; no override input). On device Coach agreed to
  "copy but set the last squat's RIR to 2", dropped it, and claimed success twice. Instruction-only guard: the
  copy signal (`CoachModel.continuationSignal`, `overrideGuard`) and the `start_session` tool description now
  state a copy reproduces the source exactly, per-set changes aren't applied during it, and the model must say so
  plainly rather than agree / claim / offer a post-finish edit. The `start_session` description carries it too so
  it reaches the FIRST copy turn (the promise is made before any continuation exists). No behaviour change (no
  ledger/args/tool change); no base-prompt change, no version bump (still coach-scope-11). Override support is a
  separate future build. Real proof is the Tier-2 device run (ask for a copy WITH a change → Coach declines
  honestly). No schema change (v12). See `docs/features/agent-layer.md`.
- 2026-09-24 — **Relative-day resolution is now anchored (Item 2 follow-up).** Coach turns now carry a per-turn
  date anchor ("Today is <yyyy-MM-dd> (<Weekday>)…") so the model resolves "yesterday"/"last Friday"/"today"
  from a real injected date instead of guessing — the fix for the device case where "copy yesterday's workout"
  picked the wrong day. The anchor rides every turn including no-active-session turns (where "copy yesterday"
  is asked) and uses the same yyyy-MM-dd the session list uses, so the model matches the resolved date directly.
  Loop-side detail in `docs/features/agent-layer.md` (Session context #11 + Changelog). No base-prompt/version
  change; whether the model resolves correctly is verified on device. No schema change (v12).
- 2026-09-24 — **Sub-phase 5.3c CLOSED — Tier-2 device sign-off PASSED.** On a physical iPhone 16 Pro Max
  (iOS 26.6) Coach self-drove a multi-step copy end to end with NO user nudges: it crossed exercise
  boundaries (dip→deadlift, pull-up→overhead press) and passed shared-reps sets without stopping to ask
  (Mode 2 fixed), every confirm produced the next card (Mode 1 fixed), the copy was faithful (grips,
  warmup/working, RIR), the continuation rendered assistant-only, and the consent invariant held (no
  unconfirmed write). Shipped across d57a055 / 59c98e3 / 3a14736 / 5a07b10. Three device follow-ups carried,
  none a defect: (a) relative-date anchor for 'yesterday' (highest), (b) write-card variation/setKind/RIR
  detail, (c) confirmed-card legibility. See `docs/device-signoff.md` (Phase 5.3c) and `docs/decisions.md`
  (2026-09-24). No code change in this close (docs + sign-off only).
- 2026-09-23 — **Phase 5.3c — copy-continuation boundary-drive + silent-stall fix.** On device the copy was
  faithful but the continuation failed at boundaries two ways. Mode 2 (fires-but-asks): at a different-exercise
  or shared-reps boundary the model read the session view and asked the user for the next set instead of using
  the handed-over target — because the base prompt told every continuation to derive the next step from ambient,
  competing with the copy signal. Fixed both ways: the copy signal now asserts it is the single source of truth
  for a copy (do NOT consult the session view, do NOT ask which set is next — echoed at the next-set, FINISH, and
  unresolvable branches), and the base prompt (`coach-scope-10` → **`coach-scope-11`**) DEFERS to an exact-values
  continuation note; a non-copy continuation is unchanged (still derives from ambient). Mode 1 (silent stall):
  `settle()` dropped a continuation that proposed a card but produced no text — now a settled turn joins the
  thread when it has TEXT or a card (exactly one exchange), and the resume line covers only the produced-nothing
  case. No schema change (v12). See `docs/features/agent-layer.md` and the "Faithful copy" section above. Mode 2's
  real proof is the Tier-2 device re-run (model behavior); the unit tests assert the strings/settle path, and the
  settle render-gap fix is unit-provable.
- 2026-09-21 — **Phase 5.3c FIDELITY — faithful copy via a code-built ledger (reverses signal-not-ledger).**
  A device run collapsed a 13-set, 3-grip copy to one grip and dropped warmup/RIR. Fix: `start_session` gains
  an optional `sourceSessionId`; on that confirm, CODE builds an in-memory per-set ledger from the source
  `WorkoutSet`s (`CoachModel.buildCopyLedger`, ground truth, no model extraction). Each continuation hands the
  model the EXACT next target (variation + set-type + reps + load + RIR); the pointer advances one per
  set-write confirm (D3); after the last, the continuation proposes FINISH (D5); the ledger clears on finish or
  a user cancel (D10); an unrepresentable source set halts-and-surfaces, never silently skips (D9). Read-parity:
  the read tools + ambient block now carry per-set setKind + RIR (`SetFormatting.agentSetLine`). Stall fix: the
  pending check is scoped to the current task's exchange, so a stale card elsewhere no longer blocks a
  continuation; a fired-but-empty copy continuation surfaces a resume line instead of a blank. New
  `AgentCopyLedgerTests`. No schema change (v12). See `docs/features/agent-layer.md` and `docs/decisions.md`
  2026-09-21.
- 2026-09-21 — **ACT-starter stale-surface fix (L15 amended).** The Coach ACT starter (`act-delete-set`)
  and its copy still told the user "data changes arrive in a later update" after write tools shipped in
  5.3/5.3b/5.3c — a stale-surface guardrail breach. Removed the inert ACT starter, the ACT group, the
  "LATER" badge, `CoachStarter.isEnabled`, `showActNotice`/`actNotice`, and the dimming; the empty state
  now ships three live groups (ASK · ANALYSE · PLAN) and every starter fills the field on tap. Writes flow
  through the normal conversation + confirm cards; a live one-tap ACT starter is a deferred separate
  feature. L15 amended (kept LOCKED, original + amendment recorded). Updated `CoachShellTests`,
  `CoachScreenshotTests` (empty-state no longer asserts "LATER"; the ACT-tap test dropped). The empty-state
  shell changed visually (no ACT chip / no LATER badge), and `coach-01-empty-state-dark.png` is regenerated
  in this change to match (Tier-1 recapture, iPhone 17 dark). No schema change (v12). See `docs/decisions.md`
  (L15 amendment) — separate concern from the 5.3c fidelity build.
- 2026-09-21 — **Phase 5.3c — Coach multi-step continuation (Issue A).** After a confirmed write that
  leaves no card pending, Coach runs ONE more turn so the model proposes the next step or stops — no user
  nudge. Fired from `confirmWrite`'s success tail (`maybeStartContinuation`, D1/D6), routed through the new
  `AgentLoop.performContinuation(signal:)` (D2 — inherits consent, spend cap, one-`AgentTurn` accounting),
  and driven by a SYSTEM outcome signal placed where the user message would go (`CoachModel.continuationSignal`,
  D3) — the `AgentTurn` persists empty `userText`, so nothing fabricated enters history (D3d) and the
  continuation renders assistant-only. Cap: `continuationDepth`/`maxConsecutiveContinuations = 2` (D5). The
  system prompt gained the one-step-at-a-time rule (`coach-scope-10`). Confirmations STAY — a continuation
  only PROPOSES, never auto-executes. New `AgentContinuationTests`. No schema change (v12). See
  `docs/features/agent-layer.md` (multi-step continuation) and `docs/decisions.md` 2026-09-21.
- 2026-09-01 — **Added `-uitestCoachWriteProposal` seam** (write-tools Slice 1). Seeds a settled `Exchange`
  with a real `log_set` `WriteProposal` so the production `confirmCard` renders in isolation for Tier-1
  capture (mirrors `-uitestCoachProposal`; unlike the memory card there is no text-marker path, so the
  proposal is injected directly onto the exchange via a new `CoachModel.init(pendingWrite:)` param threaded
  from `CoachUITestState.pendingWrite`). The summary line is built by the production `ConfirmedAgentWrite.summary`
  (display-unit aware), so the captured text is the true output. Test-only, launch-arg-gated, no normal-launch
  effect.
- 2026-08-31 — **#6 ambiguity-ask-day — extended ask-on-ambiguity to day/date refs; reconciled the
  retrievability line.** Added a day/date/record ambiguity paragraph (ask, never pick) parallel to RESOLVE
  NAMES, and changed the ASK step's "never for something you could retrieve" tail to "…as a single clear
  answer. When retrieval returns several equally-valid answers, ask rather than choose." `promptVersion`
  → `coach-scope-8`; 3,811 → 4,097 chars. No schema change (v12). See `docs/decisions.md` 2026-08-31
  (finding #6 FIXED).
- 2026-08-27 — **Build 7e — two prompt rules for exercise-name matching (LOCKED #6).** The prompt gains: (3)
  resolve a named exercise via the `resolve_exercise` tool rather than picking an id, and ask on ambiguity;
  (4) name the specific exercise an answer is about, so a wrong match shows in the first line. Both are
  prompt-adherence (P1/P2 class) — they reduce the wrong-exercise frequency but do not close it; the Swift
  matcher (`ExerciseMatcher`) is the deterministic layer. `promptVersion` → `coach-scope-7`; size 3,491 →
  3,811 (the +320 is the two load-bearing rules; 9c's protected prose was not trimmed to force it down). No
  schema change (v12). See `docs/decisions.md` 2026-08-27 (Build 7e) and `docs/features/agent-layer.md`.
- 2026-08-24 — **Build 9c — the system prompt rewritten as one voice.** Reorganisation, not redesign: no
  rule dropped/weakened/reinterpreted. Out-of-scope rule consolidated from four paragraphs to one; emphasis
  ALL-CAPS cut (only `REMEMBER` remains); "concise" replaced with a checkable brevity rule (a few sentences
  of prose; headings/bullets only for a real comparison or list). Two authorised semantic clauses: empty vs
  unavailable (unavailable is "not knowing", never absence), and retrieving does not oblige leading with the
  data (P1 retrieve-first UNCHANGED), plus a para-3/4 fix exempting the "General" label from the heading
  budget. `promptVersion` → `coach-scope-6`; size 3,297 → 3,491 (grew — the two
  authorised clauses + a real brevity rule outweigh the reorganisation savings; reported plainly). REPORTED
  not fixed: `AgentMemoryProposal.firstFact` scans for the first `⟦REMEMBER:` ANYWHERE, not the END position
  the prompt specifies, so a quoted note containing the marker would fire a card — its own build. LAST prompt
  revision before the golden set (#19). No schema change (v12). See `docs/decisions.md` 2026-08-24 (Build 9c).
- 2026-08-24 — **Build 9b — the memory proposal card (L13).** Coach can offer to remember a durable fact via
  a `⟦REMEMBER: …⟧` marker (`AgentMemoryProposal`, pure) that Swift strips from display (streaming + settle,
  byte-identical when absent) and renders as a "Remember this?" card under the settled answer. Detection runs
  on settle only; one proposal per answer; malformed degrades to nothing. Remember writes `confirmedProposal`
  memory then dismisses (failed write toasts, card stays); No thanks writes nothing; the offer is TRANSIENT
  (gone on reopen — `loadThread` leaves `proposedMemory` nil). Prompt → `coach-scope-5` (~3,298 chars). New
  `AgentMemoryProposalTests`, `CoachProposalTests`, `MemoryProposalScreenshotTests` (a live scripted send —
  a card can't be seeded through a row). No schema change (v12). See `docs/decisions.md` 2026-08-24 (Build 9b).
- 2026-08-24 — **Build 9a — the memory list + clear-conversation, both in Settings.** `AgentMemoryView` +
  `AgentMemoryListModel` (view/add/edit/delete stored facts, calling the Build 8 write path; the
  rating-control write-then-UI discipline, not `@Query`; provenance not shown — uniform until 9b). The
  Clear Conversation row records a CUTOFF timestamp (`ConversationCutoffStore`) that hides — never deletes
  (LOCKED #4) — older turns from BOTH `CoachModel.loadThread` and `StoreConversationHistory`, via one shared
  `ConversationVisibility` predicate (agreement asserted directly). No schema change (v12). New
  `ConversationCutoffTests`, `AgentMemoryListTests`, `AgentMemoryScreenshotTests`. See `docs/decisions.md`
  2026-08-24 (Build 9a) and `docs/features/agent-layer.md` (#17 UI half).
- 2026-08-23 — **Build 10c — answer-first ordering.** Two device turns followed the 10b lock yet led with
  the wrong thing (a general rep-range question opened with an exercise inventory; an out-of-scope hospital
  question opened with a shoulder note before the refusal). S3's "grounded first" ORDER was locked to solve
  a LABELLING problem; the order is now unhitched — Coach leads with whichever part holds the ANSWER, and
  the separate labelling (grounded vs "General") keeps them apart. An unprompted grounded addition must
  carry a FIGURE not already stated (never an inventory); out-of-scope declines stay bare unless the data
  speaks to why they asked, after the decline. The 10b ASK step is unchanged and not extended. `promptVersion`
  → "coach-scope-3"; prompt ~2,452 chars (was 1,995). Two turns recorded as golden-set candidates. No schema
  change (v11). See `docs/decisions.md` 2026-08-23 (Build 10c).
- 2026-08-23 — **Build 10b — scope prompt revised after device testing.** Four device turns were all
  correct against the Build 10a lock yet all unhelpful (declined an answerable shoulder-injury question;
  falsely claimed the data didn't show rep ranges it held). So: S5 superseded (health/injury questions
  answered, grounded, with a not-a-doctor line that travels WITH the answer; only diagnosis/treatment/
  supplement choices defer); added P1 (retrieve first), P2 (never claim an untested data limitation), P3
  (a caveat travels with the grounded part), and an explicit retrieve→general→ask order; scope stated as
  PURPOSE not a blocklist. `promptVersion` bumped to "coach-scope-2"; prompt ~1,995 chars (was 1,545). The
  four turns recorded as golden-set candidates. No schema change (v11). See `docs/decisions.md` 2026-08-23.
- 2026-08-23 — **Build 10a — the Coach scope prompt.** Coach ships a short system prompt
  (`Agent/CoachSystemPrompt.swift`, ~1,545 chars) sent FIRST on every turn: answers training-data and
  general-training questions, structurally separates ungrounded content ("General" section, whole-answer),
  declines medical/supplement and out-of-scope questions. Obeys R6 (notes are data) and R4 (structural, not
  self-reported confidence). Enforcement is prompt-only (a guardrail, efficacy unmeasured until #19). Bumps
  `promptVersion` "v1" → **"coach-scope-1"** (the field finally names a real shipping prompt). #5 will
  extend this constant. No schema change (v11). See `docs/decisions.md` 2026-08-23.
- 2026-08-23 — **Build 8b — markdown tables render in Coach.** `MarkdownRendering.blocks` gained a `.table`
  case: a pipe line followed by a dashes/colons delimiter row parses into header + rows (delimiter
  consumed), rendered as a `Grid`. Alignment colons are accepted but IGNORED; ragged rows are padded to the
  widest row (nothing dropped); wide tables WRAP rather than scroll. Streaming rule unchanged (plain while
  running, so a half-arrived table never renders half-parsed). No third-party dependency. New classifier
  tests + two screenshots (`coach-12-table-dark`, `coach-13-wide-table-dark`, seeded through AgentTurn
  rows). No schema change (v11). See `docs/decisions.md` 2026-08-23.
- 2026-08-23 — **Build 8a — the input field is resigned on send.** `CoachView` drops keyboard focus when
  a turn reaches `.running` (`model.input` stays the single source of truth; no view-local mirror), which
  is correct on its own terms and is the seam the Build 7c investigation identified for the device symptom
  of the field keeping its typed text. The mechanism (on-screen-keyboard editing session) is INFERRED, not
  measured — the simulator clears correctly — so the fix is not verified until the Tier-2 device sign-off.
  A cap-blocked send re-focuses the restored question so the user can edit and retry. New view-level UI
  test (`CoachInputFieldUITests`, honest about what it cannot prove); the model-only test renamed to say it
  checks model state. No schema change (v11). See `docs/decisions.md` 2026-08-23.
- 2026-08-21 — **Fix — the ACT starter and the fixture both lose their kg.** `fixtureAnswerDoNotCopy` is
  now in lbs (one unit per capture), and the ACT starter is now the unit-free "Delete the last set I
  logged". The starter change REVERSES the previous build's decision to leave it: starter copy is
  displayed copy, not a user-typed example. `coach-01` and the three fixture frames regenerated. No
  behaviour change. See `docs/decisions.md` 2026-08-21 (appended to the Build 4 entry).
- 2026-08-21 — **Build 4 — the spend cap reaches Coach.** A send at the monthly ceiling no longer starts
  a turn: `AgentLoop` blocks it after the consent gate and Coach renders the plain reason with the
  existing `degraded` vocabulary, putting the typed question back in the field. The allowance display
  itself lives in Settings (L8: Coach keeps its two controls). Screenshot
  `coach-11-cap-reached-dark.png`. No schema change (v11). See `docs/decisions.md` 2026-08-21 and
  `docs/features/agent-layer.md` (#14).
- 2026-08-21 — **Build 3 — the rating control.** Thumbs up/down under every settled answer, writing
  `AgentTurn.rating` (+1 / −1 / nil) with toggle-to-clear; the in-flight answer has none, enforced by
  structure. A failed write is USER DATA: toast plus log, and the thread is left unrated so the screen
  never shows a rating that is not on disk. New `CoachRatingTests` (9 tests), 3 UI tests, and
  `coach-10-thread-ratings-dark.png` showing all three states in one frame with the ratings seeded on
  the turn ROWS (`-uitestSeedCoachRatings`). Every Coach UI-test launch now clears the turn log, which
  fixed a real order-dependent failure the new tests exposed. No schema change (v11). See
  `docs/decisions.md` 2026-08-21.
- 2026-08-20 — **Build 2b — the turn is wired.** Send drives a real turn through `AgentLoop.perform`;
  streaming, consent, cancel, and all eight phases are live in production. Ownership moved to
  `AppShellModel` so a running turn survives cover dismissal (L17), and every loop is built through
  `AgentLoop.live` so the conversation window is attached (L10) — both proven by test, not asserted.
  `live()` gained injectable `provider`/`consent` so the scripted UI-test path goes THROUGH it. New
  `Agent/CoachComposition.swift`. Fixture answers marked do-not-copy (their hardcoded `kg` is fixture
  text, not a template). 10 unit tests; schema unchanged at v11. See `docs/decisions.md` 2026-08-20.
- 2026-08-20 — **Created (Phase 5.2 Build 2a — the shell).** Fifth tab slot presenting a full-screen
  cover via an intercepting selection binding (the selected tab never becomes Coach); Analytics displayed
  as "Stats" (label only); the empty state with four starter groups and an inert, Swift-enforced ACT; the
  single three-state send/stop control; the six render states reusing `MarkdownText` verbatim. NO turn
  execution, NO provider/tool/consent/`AgentTurn`, schema stays v11. 13 unit tests, 6 UI tests,
  screenshots in `screenshots/coach/`. See `docs/decisions.md` 2026-08-20 (Build 2a).
