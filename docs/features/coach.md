# Coach

The one place the user talks to the agent: a full-screen cover reached from the fifth tab slot, holding one
permanent conversation, its confirmation cards and its buttons.

## Scope

**Owns:** what the user sees and does — the tab slot and the cover; the screen's states, streaming and markdown;
the send/stop control, input focus and the empty state with its starters; the consent prompt's wording and
buttons; the thread as rendered, including the settle rule (when a turn joins the thread); Clear Conversation;
rating; the memory card; the spend-cap and failure lines; every confirmation card's wording, states and buttons —
including the finished-workout lines and the empty-finish choice; continuations and the copy flow from the user's
side; the screen's streaming wiring (`StreamingTapProvider`); and Coach's UI-test plumbing.

**Does not own** (each is a pointer, never restated here):
- The system prompt and every scope rule in it, the loop, consent and spend gates, failure classification, the
  context window and its visibility predicate, the tools, write safety and validation, the continuation MACHINERY
  and the `copy_workout` tool (its plan, refusals and Confirm checks), the memory marker's parsing, the turn log and
  retention → `docs/features/agent-layer.md`.
- Guidance layering → CLAUDE.md "AGENT GUIDANCE IS LAYERED".
- The Settings → Coach screen's groups (Usage, the Memory row and its Coach Memory list, Data) and the debug-only
  tools on Settings → Developer Tools (Coach Feedback, the API key) → `docs/features/settings-export.md`. Clear
  Conversation is owned here; settings-export.md points to it.
- The golden-set cases → `docs/testing-the-agent.md`.
- The logger's dismissal rules → `docs/features/logger.md` (LG18–LG20).

## Locked decisions

No autonomous process may change these; escalate to the human. Numbered C1, C2…; a number is never reused. Each
entry's decisions.md pointer is its heading's date and title.

### The shell

- **C1 — Coach is a full-screen cover presented from the fifth tab slot, never a tab switch.** The selected tab
  never becomes Coach; closing returns to the tab the user came from. WHY: a cover can be presented from anywhere;
  a tab cannot, and the other four keep their full height. (formerly #1, L1) · decisions.md: 2026-08-19 — Phase
  5.2 agent-first shell DESIGN GATE: LOCKED
- **C2 — Five slots: Today · History · Progress · Stats · Coach.** Analytics is DISPLAYED as "Stats" — a display
  string only; the view, its file, its screenshots and `docs/features/analytics.md` keep the Analytics name. The
  Coach slot is accent-tinted and never renders as selected. WHY: five slots on a narrow phone make label width
  the constraint. (formerly #2, L2) · decisions.md: 2026-08-19 — Phase 5.2 agent-first shell DESIGN GATE: LOCKED
- **C3 — No persistent agent bar anywhere in the app.** WHY: a bar that opens a screen on tap is a button dressed
  as a text field, and one that accepts input must render its answer over another screen. (formerly #3, L3) ·
  decisions.md: 2026-08-19 — Phase 5.2 agent-first shell DESIGN GATE: LOCKED
- **C4 — Start and finish stay on Today**, so logging works even when Coach is unavailable. Coach can also start
  or finish a workout, but only through a confirmation card the user taps. (formerly #4, L4; amended 2026-10-04,
  original in the archive) · decisions.md: 2026-08-19 — Phase 5.2 agent-first shell DESIGN GATE: LOCKED;
  2026-10-05 — Docs restructure R1: Claude Code's instruction files now tell the truth
- **C5 — Coach can't be opened from inside the logger.** Showing Coach over the logger would stack one full-screen
  view on another, which must be decided deliberately against the logger's locked dismissal rules
  (`docs/features/logger.md` LG18–LG20). While a workout is active, Coach is reachable from the tab bar — closing the logger
  leaves the workout running — and can log sets into it. (formerly #5, L5; amended 2026-10-04, original in the
  archive) · decisions.md: 2026-08-19 — Phase 5.2 agent-first shell DESIGN GATE: LOCKED; 2026-10-05 — Docs
  restructure R1: Claude Code's instruction files now tell the truth
- **C6 — Coach is the only place the agent answers.** No agent functionality lives anywhere else in the app;
  Settings hosts Coach's controls (usage, memory, clear conversation, data), not an agent surface. (formerly L7's
  last clause) · decisions.md: 2026-08-19 — Phase 5.2 agent-first shell DESIGN GATE: LOCKED

### The conversation and its controls

- **C7 — One permanent thread; no new-conversation button.** Coach has exactly two controls: close, and
  send/stop. (formerly #6, L8) · decisions.md: 2026-08-19 — Phase 5.2 agent-first shell DESIGN GATE: LOCKED
- **C8 — Send and stop are one control with three states:** dim arrow (empty field) → accent arrow (text
  entered) → accent square (turn running). No separate Cancel. (formerly #8, L16) · decisions.md: 2026-08-19 —
  Phase 5.2 agent-first shell DESIGN GATE: LOCKED
- **C9 — Closing the cover never cancels a running turn.** The conversation model is owned above the cover, so a
  turn survives dismissal and its answer is there on reopen. WHY: this is the design's one genuine architectural
  requirement. (formerly #9, L17) · decisions.md: 2026-08-19 — Phase 5.2 agent-first shell DESIGN GATE: LOCKED;
  2026-08-20 — Phase 5.2 Build 2b: Coach runs a real turn
- **C10 — No microphone.** The system keyboard's dictation key covers it. WHY: a custom mic means live
  transcription for no gain. (formerly #10, L18) · decisions.md: 2026-08-19 — Phase 5.2 agent-first shell DESIGN
  GATE: LOCKED
- **C11 — No attachments (photos or files).** WHY: the request is text-only; images would need a new request
  shape, a second consent and storage. (formerly #11, L19) · decisions.md: 2026-08-19 — Phase 5.2 agent-first
  shell DESIGN GATE: LOCKED
- **C12 — The empty state offers three live starter groups: ASK · ANALYSE · PLAN.** Tapping a starter fills the
  field; there is no ACT group. (formerly #7, L15) · decisions.md: 2026-08-19 — Phase 5.2 agent-first shell
  DESIGN GATE: LOCKED; 2026-09-22 — ACT-starter drift fix + L15 amendment; gate-flake reclassification
- **C13 — Clear Conversation lives in Settings, not in Coach.** It records a cutoff timestamp; Coach then shows
  only turns after it; nothing is deleted (agent-layer A44 keeps rated-negative turns as the feedback corpus).
  WHY: nothing in the chat surface should imply threads are objects to go looking for. (formerly L14) ·
  decisions.md: 2026-08-19 — Phase 5.2 agent-first shell DESIGN GATE: LOCKED; 2026-08-24 — Phase 5.2 Build 9a:
  the memory list + clear-conversation, both in Settings

### Cards and buttons

- **C14 — Confirmable writes are confirmed by tap buttons in the Coach chat** — Confirm / Cancel — never a typed
  yes/no. WHY: decisions.md 2026-08-31 — Confirm UX LOCKED: in-chat tap buttons. (formerly CU1) · decisions.md: 2026-08-31 — Confirm UX
  LOCKED: in-chat tap buttons
- **C15 — Blocked-write redirects stay plain text, with no buttons;** only confirmable writes get the
  Confirm/Cancel pair. WHY: explaining the UI steps is not an action. Coach holds each redirect line in its list of
  what it cannot do (agent-layer.md "System prompt and memory injection") and says it as one plain sentence; a
  blocked command still has no tool and no card. (formerly CU3) · decisions.md: 2026-08-31 — Confirm UX LOCKED:
  in-chat tap buttons; 2026-12-30 — Coach finds things, calculates and talks plainly (Amended 2026-12-30,
  operator-approved; original kept below.)
  Original, verbatim: “Blocked-write redirects stay plain text, with no buttons; only confirmable writes get the
  Confirm/Cancel pair. WHY: explaining the UI steps is not an action. It holds today because blocked refusals
  never reach Coach as cards or tool results — agent-layer's known issue (ak).”
- **C16 — Coach may only PROPOSE a memory, which the user confirms on the "Remember this?" card** (Remember / No
  thanks). A memory is never written silently; only the Settings memory list writes a memory directly. WHY: a
  stored fact shapes every later answer, so the user sees it before it persists. (formerly L13; amended
  2026-10-05, original in the archive) · decisions.md: 2026-08-19 — Phase 5.2 agent-first shell DESIGN GATE:
  LOCKED; 2026-08-24 — Phase 5.2 Build 9b: the memory proposal card (L13) — a model marker, Swift renders the card
- **C21 — Several sets are one card, and a routine with its exercises is one card.** When the user asks for
  several sets in the workout in progress, Coach shows one card that lists every set. When the user asks for a
  routine with exercises, or for several exercises in a routine that exists, Coach shows one card that lists every
  exercise. The app writes the card; one Confirm saves all of it or nothing. One set, an empty routine and one
  exercise keep their own cards. WHY: a request made in one sentence took one card and one tap for each set or
  exercise, with an answer of Coach's between them. · decisions.md: 2026-12-28 — Coach's cards: one card for a
  whole request, and Coach knows what was tapped (new 2026-12-28 by operator decision, wording approved)
- **C22 — Coach deletes a finished workout, or an exercise from one, only through a red card.** The card names the
  workout's date and its exercises, says what is deleted — the sets, and the notes and voice recordings when there
  are any — and says that it cannot be undone. Nothing is deleted before the user taps Confirm; there is no second
  confirmation. One workout per card. The card deletes only what it showed: a workout that changed since the card
  was made is refused. Every card whose title begins "Delete" or "Discard" is red — a red trash icon and a red
  Confirm button — and no other card is. WHY: such a delete takes the notes and recordings with it and cannot be
  undone, so the user sees exactly what goes before the one tap. · decisions.md: 2026-12-28 — Coach's cards: one
  card for a whole request, and Coach knows what was tapped (new 2026-12-28 by operator decision, wording
  approved)

### Errors

- **C17 — Coach never shows raw provider or network text.** Every failure shows its category's approved line
  (`AgentFailureCopy`); the technical detail stays in the turn record. WHY: on device an out-of-credit account put
  the provider's raw JSON error on screen. (formerly #12) · decisions.md: 2026-10-04 — Coach never shows raw
  provider text: failures are classified, retried correctly, and shown in plain language (Slice 1, Coach error
  experience)

### The copy flow

- **C18 — ~~A copy advances only on its target; a paused copy resumes through "Continue copy".~~ SUPERSEDED by
  C20.** The step-by-step copy — one card for each set, "Copy paused.", Continue copy, Skip this set and the copy
  status note — is gone: a copy is one card and one Confirm. (formerly #13 and its Slice 3 amendment) ·
  decisions.md: 2026-10-04 — A paused copy resumes with a button and can never skip its target (Slice 2);
  2026-10-04 — Coach always knows where a copy stands (Slice 3); 2026-12-27 — Coach copies a workout in one card
  (Superseded 2026-12-27, operator-approved; the wording it had is kept below.)
  Wording as amended 2026-10-06, verbatim: “A copy advances only when the card for its next set is confirmed; any
  other confirmed set is saved and the copy stays put. A paused copy shows "Copy paused." with a Continue copy
  button, which hands Coach the exact next target (or the finish step). When the next set can't be copied, "Skip
  this set" moves past it — the only way the copy advances without a matching confirm. While a copy is active,
  every typed message carries a copy status note (never saved), and "Copy paused." and both buttons are derived
  from state, so they survive a typed message; only Skip this set shows when the next set can't be copied. WHY: a
  typed "continue" once let a copy log a wrong set and skip the right one.”
- **C19 — A copy changes only what the user named.** A copy reproduces every source set exactly, except the
  changes the user asked for: a set's reps, load, RIR and working / warm-up kind, and a set left out. Every change
  and every set left out is shown on the copy card before anything is saved (C20), and Coach never claims a change
  the card does not show. A copy adds no set and never changes a set's exercise or variation. WHY: on device Coach
  agreed to a change it could not make, then claimed it; on one card written by the app, the user sees every
  change before the tap. (formerly faithful-only copying, held in agent-layer.md) · decisions.md: 2026-09-24 —
  Copy-override trust guard, and the finished-session immutability limitation it exposed; 2026-10-04 — Coach
  always knows where a copy stands (Slice 3); 2026-12-01 — Coach edits a finished workout: a card that names the
  workout's date; 2026-12-27 — Coach copies a workout in one card (Amended 2026-12-01 and 2026-12-27,
  operator-approved; the previous wording and the original kept below.)
  Previous wording (as amended 2026-12-01), verbatim: “Copies are faithful. A copy reproduces each source set
  exactly; changing a source set as it is copied is not supported; an extra set the user asks for is logged as an
  extra, outside the copy. Coach says plainly that a copy is exact, and never agrees to a change in the copy or
  claims one was made. Coach may say that the set can be changed once the copied workout is finished. WHY: on
  device Coach agreed to a change it could not make, then claimed it.”
  Original, verbatim: “Coach says plainly that a copy is exact, and never agrees to a change, claims one was
  made, or offers to make it after the copy finishes.”
- **C20 — A copy is one card and one Confirm.** Coach copies a FINISHED workout as a new finished workout for
  today. The card is written by the app and lists every set that will be saved, every change (old → new), every
  set left out, the final note and the duration; one Confirm saves all of it or nothing. The final note and the
  duration are the user's: Coach asks for them when the user did not give them, and the app makes no card without
  both. No copy is made while a workout is in progress. WHY: the step-by-step copy took one card and one tap for
  each set while the app already held every set; the model added nothing and could go wrong. · decisions.md:
  2026-12-27 — Coach copies a workout in one card (new 2026-12-27 by operator decision, wording approved)

## Current behaviour

All code paths are under `FitLog/FitLog/` unless stated.

### The shell and presentation

- `AppShellModel.select(_:)` intercepts the `.coach` tag: it sets `isCoachPresented` and never writes `.coach`
  into `selectedTab`, so the tab bar stays on the tab the user was on. The Coach slot's own content is
  `Color.clear` and is never shown.
- `AppShellModel.coach(context:)` creates the `CoachModel` once (through `CoachComposition.makeModel`) and returns
  the same instance every time; `ContentView` passes it to the `fullScreenCover`, and `CoachView` holds it as
  `@Bindable`, never `@State`. So closing Coach mid-answer leaves the turn running, and reopening shows it (C9).
- The slot's icon is `sparkles`, accent-tinted through an `.alwaysOriginal` image; the title "Coach" follows the
  system's unselected style (known issue).
- Coach is presented only from `ContentView`; the logger has no route to it (C5).
- Files: `Views/AppShell.swift`, `ContentView.swift`, `Views/CoachView.swift`, `Agent/CoachComposition.swift`.

### The screen: states, streaming and markdown

- **Eight phases** (`CoachModel.Phase`): `idle` · `consentPrompt` · `running` · `completed` · `degraded` ·
  `failed` · `cancelled` · `consentDeclined`.
- While running, "Thinking…" shows until text arrives. Text streams through `StreamingTapProvider`, which wraps
  the provider and yields each text delta, in order, on the main actor; the deltas are drained before the turn
  settles.
- **Plain text while running, markdown once settled**, so partial markdown never renders half-parsed.
  `Views/MarkdownText.swift` renders inline markdown natively and splits headings, bullets, paragraphs and GFM
  pipe tables itself. A line with a `|` is a table only when the next line is a delimiter row; alignment markers
  are accepted but every column is leading-aligned; ragged rows are padded to the widest; cells wrap rather than
  scroll sideways; a header-only table renders without crashing. No third-party dependency.
- A degraded turn shows "Stopped before finishing — this is the partial answer." A degraded turn is one that ran
  out of rounds or token budget, or — on Claude — a reply stopped at the reply limit (16,000 tokens): the text that
  arrived stays on screen and in the thread, with the same line and no error message (agent-layer.md "The loop").
  That holds for a degraded turn with something to show — answer text, a card or an ask for Health access.
- **The empty stop.** A degraded turn with nothing to show — no answer text, no card, no ask for Health access —
  shows "Coach stopped before it could answer." instead, and does not join the thread. A typed question is put back
  in the field, only into a blank one (never over text typed since send); when it was put back, a second line
  follows: "Your question is back in the box — try asking for less at once." When it was not, or for a continuation
  (no question), the first line shows alone. The phase is `degraded`. The keyboard stays down: an empty stop never
  focuses the field, whether or not the question was put back (`CoachModel.settledAsEmptyStop`).
- **The user's stop.** A turn the user stopped ends `cancelled` with one line at most, no second line and no debug
  line (`CoachModel.stoppedTurnLine`, `Agent/CoachModelStopped.swift`). A typed turn stopped before any text, card or
  ask for Health access shows "Stopped — your question is back in the box." when its question was put back, or
  "Stopped." when newer text in the field kept it out ("Sending, stopping and input focus"); it does not join the
  thread. A stopped turn that left text keeps it in the thread and shows "Stopped before finishing — this is the
  partial answer." — the degraded turn's line, one constant (`CoachModel.partialAnswerLine`). One that left a card or
  an ask for Health access and no text joins the thread with no line; a follow-up the app started (no question) that
  left nothing shows nothing.
- **The debug line (debug builds only).** Under the reason line and its second line, in the same style, a line names
  which limit stopped the turn just settled (accessibility identifier `coachStopCauseDebugLine`): "Debug: stopped by
  the step limit (10).", "Debug: stopped by the token budget (300,000)." or "Debug: stopped by the reply length
  limit (16,000)." The cause is read from the turn's loop (`AgentLoop.lastStopCause`) into `CoachModel.stopCause`,
  only for a turn that ended `degraded` — none after a completed, failed or cancelled turn, a cap-blocked send or a
  consent decline, and none on a state seeded by a `-uitestCoach…` argument. It is cleared when the next turn starts
  and on a resting state; in memory only. The texts are fixed literals; a Release build holds neither them nor the
  view (`CoachModel.stopCauseDebugLine` and `Views/CoachStopCauseDebugLine.swift` are wholly `#if DEBUG`).
- Files: `Agent/CoachModel.swift`, `Agent/CoachModelStopped.swift`, `Agent/StreamingTapProvider.swift`,
  `Views/MarkdownText.swift`, `Views/CoachView.swift`, `Views/CoachTurnInFlight.swift` (the turn in flight and the lines
  under it), `Views/CoachExchangePair.swift` (plain or markdown), `Views/CoachStopCauseDebugLine.swift`.

### Sending, stopping and input focus

- `sendButtonState` is `disabled` (empty or whitespace-only field), `send` (text entered) or `stop` (a turn
  running). Tapping stop cancels the turn; the loop records it `cancelled` with any partial text.
- **A stopped question comes back.** A typed turn stopped before any text, card or ask for Health access puts its
  question back in the field — only into a blank one, never over text typed since send (the rule the failed path, the
  empty stop and the cap path share) — and settle restores `input` before it sets the phase. Its lines are in "The
  screen: states, streaming and markdown".
- **The keyboard stays down after every stop.** The view resigns focus on the move to `cancelled`, as on `running`,
  and never focuses the field for it, also when the question was put back.
- `model.input` is the only copy of the field's text. `startTurn` empties it at once. The view resigns the
  keyboard when a turn starts, so it never sits over a streaming answer; this fixed, on device, a symptom where
  typed text stayed in the field after send (device-verified 2026-09-18).
- A cap-blocked send restores the question and re-focuses the field; settle restores `input` before it sets the
  phase, which is what the view keys on. A failed turn restores its question but does not re-focus (the
  keyboard would cover the error line); neither does an empty stop (above), which keeps the keyboard down — one that
  started and settled before the screen redrew (so the view never saw `running`) resigns it on its settle instead.
- Files: `Agent/CoachModel.swift`, `Agent/CoachModelStopped.swift`, `Views/CoachInputRow.swift` (the field and the
  button), `Views/CoachView.swift` (the focus).

### The empty state and starters

- The empty state shows only while idle, with nothing typed and an empty thread: "Ask about your training" and
  "Coach reads your logged sessions, notes, and progress to answer in plain language.", then the starter groups.
- `CoachStarters.all` holds the starters as data: ASK — "How did my last session go?", "What did I train last
  week?"; ANALYSE — "Is my squat getting stronger over the last 3 months?", "Do my session notes match how I
  actually performed?"; PLAN — "What should I focus on in my next session?", "Which exercises have stalled, and
  what would you change?". Tapping one fills the field; the user sends it.
- A seventh starter, "Am I ready to train today?" (id `ask-ready-today`, `CoachStarters.healthReady`), is its own
  value outside `CoachStarters.all`. `CoachModel.starters(in:)` — what the view lists — appends it at the end of ASK
  only while the readiness source's `accessState` is `connected` (Apple Health connected in FitLog); in any other
  state (`notConnected`, `accessOff`, `loading`, `unavailable`) ASK shows the first two. The state is read on every
  call, so the list follows a change of the source. `CoachStarters.all` still holds the six; ANALYSE and PLAN are
  unchanged. Tapping it fills the field like any starter. Picture: `coach-23-empty-state-health-starter-dark`
  (with `-uitestReadinessFixture`).
- Starter copy is displayed copy: no unit and no invented figure.
- Writes go through the ordinary conversation: the user asks in plain language and confirms the card.
- Files: `Agent/CoachModelStarters.swift` (`CoachStarter`, `CoachStarters`), `Agent/CoachModelHealthStarter.swift`.

### The consent prompt

- The first send without workout consent shows, inline, "Send workout data to AI?", one sentence that names the
  chosen provider, and **Not now** and **Allow**. The sentence comes from `AgentConsentPrompt.sentence(for:)`, for
  the provider chosen when the prompt shows: with OpenAI, "To answer, Coach sends your logged sets, notes, dates, and
  body weight to the OpenAI API. Nothing is sent until you allow it."; with Anthropic, "To answer, Coach sends your
  logged sets, notes, dates, and body weight to Anthropic's Claude API. Nothing is sent until you allow it." The
  workout consent is at version 2 since the sentence named body weight, so a grant given before asks once more
  (agent-layer "Consent and spend"). When nothing was chosen, and in
  every Release build, the provider is the default, Anthropic (agent-layer "Provider"), so the prompt shows the
  Anthropic sentence; it shows the OpenAI sentence only once OpenAI is picked on Settings → Developer Tools in a
  debug build.
- Allow records consent and sends. Not now records the decline, makes no provider call and writes no turn; the
  screen says "Coach needs to send your workout data to answer. You can allow it any time."
- Consent is asked once per provider: it is kept per provider (agent-layer "Consent and spend"), so a grant for
  OpenAI does not count for Anthropic, and switching back to a provider already allowed does not ask again. A
  workout grant stored only for OpenAI does not count while nothing is chosen, so Coach asks once for Anthropic.
- With Anthropic chosen, Allow records Anthropic's consent and the question goes to Claude, with the chosen model
  (agent-layer "Provider", `AIProviderSending`). With no Anthropic key stored, Coach shows "Coach isn't set up — the
  AI key is missing or not working." and sends nothing; the OpenAI key is never used instead.
- The gate itself is agent-layer A10.
- Files: `Views/CoachView.swift`, `Agent/CoachModel.swift`, `Agent/AgentConsent.swift`.

### The Health data card

- **When it shows.** Every Coach turn carries a Health seam (agent-layer "The loop"). When a turn's
  `request_health_access` call records an ask — Apple Health connected or still loading, the Health consent not
  granted (agent-layer "Health tools", A49) — the turn settles with a card under its answer, beside the other cards.
  A turn that asked for nothing has no card. A turn that recorded an ask but produced no text and no write card
  still joins the thread (the settle rule, "The thread"), so its card shows under the question.
- **Its words.** One card in the confirmation card's style: the title "Send Health data to AI?"
  (`coachHealthCardTitle`); one sentence naming where the data goes, for the provider chosen when the card is drawn
  (`AgentConsentPrompt.healthSentence(for:)`, `coachHealthCardSentence`) — with OpenAI, "To answer, Coach sends your
  readiness and the Apple Health figures behind it — sleep, HRV, heart rate, respiratory rate, wrist temperature,
  blood oxygen, active energy, exercise time and steps — to the OpenAI API. Nothing is sent until you allow it.";
  with Anthropic, the same sentence ending "— to Anthropic's Claude API. Nothing is sent until you allow it."; then
  **Not now** (`coachHealthNotNow`, bordered) and **Allow** (`coachHealthAllow`, prominent). The card's container
  carries no identifier. When nothing was chosen, and in every Release build, the card shows the Anthropic sentence
  (the default provider); the OpenAI sentence shows only once OpenAI is picked on Developer Tools in a debug build.
- **Allow** records the Health consent first (the chosen provider's record, through the model's consent store),
  then the card is replaced by "Health data allowed" (`coachHealthAllowedLine`, in the confirmed line's style), so a
  second tap does nothing. Then, only when that exchange is the latest in the thread, has answer text, no turn is
  running and no write card is pending in it, ONE continuation runs (agent-layer "Continuations and copy
  machinery", "The Allow start"): Coach answers the question again, now with the Health tools, as a new answer with
  no question bubble. An exchange with no answer text (its turn failed or was stopped after the ask, or the model
  wrote nothing) is not in the conversation history, so a continuation would not carry its question: Allow there
  starts none. Otherwise Allow only records the consent and shows the line; nothing is sent. Allow also answers every OTHER card
  still pending in the thread — each now shows "Health data allowed", because the consent it asks for is given —
  but only the tapped card's exchange can start the continuation.
- **Not now** records a declined Health consent and replaces the card with "Coach can't read your Health data. You
  can allow it any time." (`coachHealthDeclinedLine`, a footnote in the secondary colour). No continuation, no
  provider call, no turn, nothing added to the thread. The next question's turn offers `request_health_access`
  again, so the card can come back. When the chosen provider's Health consent was granted at the tap (reachable by
  switching provider in a debug build), Not now turns it off, so it also sets the conversation cutoff to now
  (agent-layer A49; the same cutoff as Clear Conversation): earlier answers that may hold Health figures are no
  longer sent. Nothing is deleted. A Not now over a consent that was not granted sets no cutoff.
- **The history after a provider switch.** When the chosen provider's Health consent is not granted (for example after
  the provider is switched in Developer Tools) and the visible conversation holds an answer that read Health, the
  next turn first sets the conversation cutoff, so no earlier Health answer is sent to that provider; nothing is
  deleted (`CoachModel.cutConversationIfHealthAnswersLackConsent`, agent-layer A49). An answer still counts after the
  retention pass trims a thumbs-up turn's stored tool calls (agent-layer A44): when an answered turn that read Health
  settles, Coach keeps its time as a marker beside the conversation cutoff (agent-layer "Consent and spend"), and
  the check cuts whenever that marker is still in the visible conversation. The marker is a time only, never a
  Health figure; a turn that read no Health figure, trimmed or not, sets none.
- **In memory only.** The card's state (`Exchange.healthCard`: pending, allowed, declined) is set only on the live
  settle and the taps; it is never stored and `loadThread` never rebuilds it, so after a relaunch the card and its
  lines are gone. The consent decision itself is kept (agent-layer "Consent and spend").
- **UI test.** `-uitestCoachHealthAsk` (with `-uitestReadinessFixture`, which makes Apple Health connected in memory):
  idle, workout consent granted, Health not; the scripted provider plays three rounds, one queue for the launch — a
  `request_health_access` call, a text answer, and the answer of the continuation Allow starts. The launch starts on
  the default provider, Anthropic, so the card names Anthropic's Claude API. Pictures:
  `coach-18-health-card-dark` (the card), `coach-19-health-allowed-dark` (the allowed line and the new answer),
  `coach-20-health-declined-dark` (the declined line).
- Files: `Agent/CoachModelHealth.swift`, `Agent/CoachModel.swift`, `Views/CoachHealthCard.swift`,
  `Views/CoachSettledRow.swift`, `Agent/AgentConsent.swift`.

### The thread

- `CoachModel.thread` is the one conversation, oldest first, loaded from `AgentTurn` through agent-layer's
  visibility predicate — the same one the prompt window uses, so the screen and the model see the same turns.
- **The settle rule:** a settled turn joins the thread when it produced text, a write card, or an ask for the
  Health consent ("The Health data card") — exactly one exchange either way. A continuation turn has no user text,
  so it shows as an answer with no question bubble.
- **The re-read line** (agent-layer "Health tools"). When a TYPED question's turn read today's readiness from
  memory — `get_readiness` found a reading from today and refreshed nothing — and its exchange joined the thread with
  answer text, the exchange shows "Checking Apple Health again…" under its answer, after any Health data card
  (`coachHealthRecheckLine`, a footnote in the secondary colour), while Coach reads Apple Health once more. The answer
  is never held back for it. When the re-read says the same as what the answer used, the line becomes "Checked again
  at {time} — nothing changed", {time} being the re-read's time in the device's short time style (en_US: "8:00 AM",
  a narrow no-break space before AM), and nothing is sent. When it differs — or Health can no longer be read — the
  line goes and Coach adds ONE short follow-up answer, with no question bubble, saying what changed and whether it
  changes the answer (agent-layer "Continuations and copy machinery", "The re-read start"); it comes only while the
  Health consent is still granted, that exchange is still the latest and the user has typed nothing since, no turn
  is running, no card waits in the latest exchange and the continuation depth allows it. Otherwise the line goes and
  nothing is sent. At most one follow-up per answer: the follow-up, like every continuation, shows no line, nor does
  a turn whose reading had to be refreshed first or one that read only the readiness history.
- **The re-read line is in memory only** (`Exchange.healthRecheck`): never stored, never rebuilt by `loadThread`, gone
  after a relaunch.
- **UI test.** `-uitestCoachHealthRecheck` (with `-uitestReadinessFixture`, whose first refresh reads the fixture at
  08:00 today): idle, workout and Health consent granted; the scripted rounds, one queue for the launch — a
  `get_readiness` call, a text answer, and a text answer for any later request. Pictures:
  `coach-22-health-nothing-changed-dark` ("Checked again at 8:00 AM — nothing changed") and, with
  `-uitestReadinessHoldRefresh` (every later refresh stays running), `coach-21-health-checking-dark` ("Checking Apple
  Health again…").
- `answer` is only the in-flight buffer and `pendingUserText` the question above it; on settle both clear.
- **Which exchanges are built** (`CoachThreadWindow`, a pure value; one per opening of Coach). `CoachModel.thread` holds
  every visible exchange; the screen opens with the newest 20 of them built. Each time the user comes within 300 points of
  the top of the list, the 20 before the first built one are added above it, back to the first exchange; the next 20 come
  only once the list has been more than 300 points from the top again. The exchange that was the first built one keeps its
  place on screen (`CoachEarlierExchanges`: the list moves by exactly the height added). None is hidden for good, and none
  leaves while Coach is open: an exchange that settles joins at the end. Each opening starts again with the newest 20. No
  button and no loading line.
- The model still receives only the last 10 exchanges: that window is a cost bound, not a reason to hide the user's own
  conversation. Turns pruned by retention (agent-layer A44) leave the thread.
- **The conversation's view types.** `CoachSettledList` lists the built settled exchanges and reads only the thread;
  `CoachSettledRow` draws one of them, with its rating control, cards and lines, from the exchange's value;
  `CoachTurnInFlight` draws the turn in flight and the lines under it, and is the only view that reads the streamed
  answer; `CoachInputRow` is the only one whose body reads the field's text in a conversation. So a streamed piece or a
  typed character runs no settled row's code. The list and the turn in flight have no stack of their own: they flatten
  into the conversation's one plain `VStack` (spacing 20, never lazy), held by `CoachView`.
- **Coach follows the newest text only while the user is at the bottom** (`CoachScrollFollow`, a pure value; one per
  opening of Coach). It follows when Coach opens. When the user scrolls so that the end of the conversation lies more
  than 40 points below the list's lower edge, it stops; at 40 points or less it follows again. Sending a question — the
  send button, or Allow on the consent prompt — makes it follow; an automatic follow-up does not. A move the app made
  itself changes nothing, and neither does the content growing under a resting finger.
- **What scrolls.** While following, the list goes to its end when Coach opens (not animated), when the thread changes and
  when the phase changes (0.2 s ease-out), and when the streamed answer grows (not animated) — each after the new text
  has its layout. While not following, only the move that keeps the place when earlier exchanges appear is made; it leaves
  the distance from the end, and so the follow rule, as they were.
- Files: `Agent/CoachModel.swift`, `Views/CoachView.swift`, `Views/CoachSettledList.swift`, `Views/CoachSettledRow.swift`,
  `Views/CoachTurnInFlight.swift`, `Views/CoachExchangePair.swift` (the question-and-answer pair both share),
  `Views/CoachThreadWindow.swift` (which exchanges are built), `Views/CoachEarlierExchanges.swift` (how far from the top,
  and the place kept), `Views/CoachScrollFollow.swift`, `Views/CoachScrollReports.swift` (who scrolled, and how far from
  the end); the re-read line: `Agent/CoachModelHealthRecheck.swift`, `Views/CoachHealthRecheckLine.swift`.

### Clear Conversation

- Settings → Coach → Clear Conversation asks for confirmation, then records a cutoff (`agentConversationCutoff`); Coach
  and the prompt window both hide turns at or before it; nothing is deleted, and there is no un-clear (C13). The
  Health Data switch's Turn Off on the same screen sets the same cutoff (settings-export.md "The Coach screen";
  agent-layer A49).
- **The screen follows the cutoff.** `CoachModel` outlives the cover (L17), so `loadThread` records the cutoff it read
  (`loadedCutoff`), and each time the Coach cover appears `CoachView` calls `CoachModel.screenAppeared()`. When the
  stored cutoff differs from the one the thread was loaded under, the thread is reloaded through `loadThread` (the one
  visibility rule): turns at or before the cutoff leave the screen, and with them their in-memory cards and lines (the
  Health data card, the re-read line, write cards, memory offers). When no turn is running and the consent prompt is
  not showing, the screen also returns to rest — phase idle, the answer buffer and reason lines cleared — so an empty
  thread shows the empty state. A running turn is left to finish, not cancelled; its question and streaming answer
  stay. When the stored cutoff is the one the thread was loaded under, nothing changes — the thread, its cards and its
  lines stay as they are. This holds alike for Clear Conversation, the Health switch's Turn Off and the model's own
  cutoffs (Not now over a grant, the A49 check before a turn). The prompt window reads the cutoff every turn.
- Files: `Views/SettingsCoachView.swift`, `Agent/ConversationCutoff.swift`, `Agent/CoachModel.swift`,
  `Agent/CoachModelCutoffReload.swift`, `Views/CoachView.swift`.

### Rating an answer

- Thumbs up and down sit under EVERY settled answer — the ratings worth having are usually several turns back.
  They write `AgentTurn.rating` (+1, −1, nil). Tapping the active rating clears it; the opposite rating replaces
  it.
- nil is unrated, not neutral: it is never shown as a zero or as a third selected state. The active state is the
  `.isSelected` accessibility trait.
- The in-flight answer has no control: the control lives only on a settled `Exchange`.
- The write goes to the row first and the screen follows only on success. A failed save restores the in-memory
  value (never `rollback()`), logs, and toasts "Couldn't save your rating — please try again". An injected
  UI-test exchange has no row, so a tap there toasts the same.
- File: `Agent/CoachModel.swift`, `Views/CoachSettledRow.swift`.

### The memory card

- When the model offers a durable fact (the marker, parsed by agent-layer), a "Remember this?" card shows the fact
  under the settled answer, with **Remember** and **No thanks**.
- Remember writes the fact as `confirmedProposal` memory and only then shows "Saved to Coach Memory"; No thanks
  writes nothing. A failed write toasts "Couldn't save the memory — please try again" and leaves the card up. The text
  is not editable here.
- The card is detected only on settle, from the COMPLETE answer: one proposal per answer, and a malformed or
  truncated marker produces no card. While streaming, the marker is stripped from the displayed text.
- The offer is transient: it exists only on the live settle, so reopening Coach never brings it back.
- No card on an answer whose turn read Health — called `get_readiness` or `get_readiness_history` (agent-layer A49,
  "Memory"): the marker is still hidden, but nothing is offered, so no Health figure can reach Coach Memory.
- Files: `Views/CoachSettledRow.swift`, `Agent/CoachModel.swift`.

### The spend cap in Coach

- A send at the monthly cap does not start a turn (agent-layer "Consent and spend"). Coach shows the cap message as
  a `degraded` line, puts the question back only if the field is blank, and adds nothing to the thread.
- The allowance itself is on Settings → Coach (the Usage group); the Settings main screen's Coach row shows the
  month's estimate against the limit ("$0.19 of $10", "Paused", "Limit reached").
- File: `Agent/CoachModel.swift`.

### When a turn fails

- Each failure category shows one approved line (`AgentFailureCopy`), read from the loop's classified failure,
  never from the recorded text:

  | Category | On screen |
  | --- | --- |
  | outOfCredit | Coach can't answer right now — the AI service account is out of credit. |
  | rateLimited | Coach is busy right now. Try again in a moment. |
  | serverProblem | The AI service is having problems. Try again in a few minutes. |
  | offline | You're offline. Coach needs an internet connection — the rest of Priority One Workout works without one. |
  | timeout | Coach took too long to answer. Try again. |
  | keyProblem | Coach isn't set up — the AI key is missing or not working. |
  | conversationTooLong | This conversation is too long for Coach. Clear it in Settings to carry on. |
  | unknown | Coach couldn't answer. Try again. |

  `unknown` also covers a failure with no classification in hand, and the no-streaming capability fault.

- A failed USER turn that left no answer and no card puts its question back — only into a blank field — and adds
  "Your question is back in the box — tap send to try again." A failed turn that streamed text keeps its question
  in the thread with the partial answer. A degraded turn is not a failure: its lines, and the empty stop's question
  put back with "Your question is back in the box — try asking for less at once.", are under "The screen: states,
  streaming and markdown".
- A failed continuation shows its error line; text it streamed before failing stays in the thread.
- conversationTooLong points to Settings → Coach → Clear Conversation because Coach has no new-conversation control
  (C7).
- The classifier is agent-layer "Failures"; the retry rules are agent-layer "The loop" (its Retries part).
- Files: `Agent/AgentFailure.swift`, `Agent/CoachModel.swift`, `Views/CoachTurnInFlight.swift`.

### Confirmation cards

A write the model proposes appears as a card under the settled answer: a title, a Swift-built summary in the user's
unit, and **Confirm** / **Cancel**. Several cards in one turn are independent; Cancel ends only its card. Every
line below is displayed copy, owned here; the summaries and refusal lines are built in `ConfirmedAgentWrite` (and
`WriteToolExecutor` for a fresh start), the name-rule lines in `RoutineNameRule` / `CustomExerciseNameRule`, the
variation lines in `VariationKeyValidator`, and the custom-exercise checks in `CustomExerciseCreateValidator`.
`<label>` is the exercise and its variation (`VariationFormatting.entryLabel`, e.g. "Pull-up · Wide · Overhand");
`<date>` of a workout's card (finish, discard, a finished workout's card, a copy card's source) is the app's date line of the
workout's STORED DAY (`SessionFormatting.dateLabel(for:)` of `WorkoutDay`, e.g. "Mon · Sep 14" — the stored
`dayKey`, never the day of `startedAt`); in "Start workout for today (<date>)" it is the phone's day of now; `<set>`
is the app's set notation with its unit token.

**The card speaks.** The card says what will happen, so Coach writes nothing more under it — or at most one short
sentence about something the card does not show: what it assumed or matched. It never restates the card and never
says anything is logged, saved or done before the user taps Confirm. Every proposing tool's result tells Coach so
(the instruction, agent-layer "Write tools and the command layer"); a refusal carries no such instruction.

**Titles** — one pure function of the card, `CoachCardTitle.title(for:)` (`Agent/CoachCardTitle.swift`), read by the
view and by the older-identical-card rule below: "Log this set?" (one set, `log_set` — and `log_sets` with one set) ·
"Log these sets?" (the sets card, `log_sets` with two sets or more) · "Update this set's RIR?" · "Update this set?" · "Delete this set?" ·
"Start a workout?" · "Finish this workout?" · "Discard this workout?" (the workout in progress, `discard_session`) ·
"Delete this workout?" (the workout delete card, `delete_workout` — a FINISHED workout; it shares the command
`deleteSession` with the discard, and its payload tells them apart) · "Delete this exercise from the workout?" (the
exercise delete card, `delete_workout_exercise`) · "Save this note?" · "Clear this note?" ·
"Log this weigh-in?" · "Delete this weigh-in?" (the weigh-in delete card, `delete_weigh_in`; command
`deleteBodyweightEntries`) · "Create this routine?" (an empty routine, and the routine card with its exercises) · "Rename
this routine?" · "Delete this routine?" · "Reorder routines?" · "Add this exercise?" · "Add these exercises?" (the
add-exercises card) · "Remove this exercise?" · "Reorder entries?" · "Create this exercise?" ·
"Rename this exercise?" · "Update exercise defaults?" · "Change these variations?" · "Change the load type?" ·
"Delete this exercise?" · "Archive this exercise?" · "Unarchive this exercise?" · "Copy this workout?" (the
one-card copy, `copy_workout`)

**The red look (C22)** — one pure function of the title, `CoachCardLook.isDestructive(title:)`
(`Agent/CoachCardLook.swift`): a card is red exactly when its title begins "Delete" or "Discard" — seven titles: "Delete
this set?", "Discard this workout?", "Delete this workout?", "Delete this exercise from the workout?", "Delete this
routine?", "Delete this exercise?" and "Delete this weigh-in?"; no other card ("Remove this exercise?", "Clear this
note?" and "Archive this exercise?" among them). A pending red card shows the SF Symbol `trash` in red where every other card shows `square.and.pencil`
in the accent colour, and its Confirm button is tinted red; it still reads "Confirm", Cancel is unchanged and the
buttons keep their order. The icon is one shared view (`Views/CoachWriteCardIcon.swift`) on the pending card and on
the cancelled one, and carries the identifier `coachWriteDestructiveIcon` on a red card and `coachWriteIcon` on every
other — on the icon only, never the card container. A cancelled red card keeps its trash icon, dimmed with the rest
of the card. The lines after a tap (confirmed, refused, gone) look as on every card.

**Summaries:**
- log a set: "Log <label>: <load> × <reps>", then " · warmup" for a warm-up and " · RIR <n>" when RIR is given
  (RIR 0 is shown; no RIR is omitted).
- the sets card (`log_sets` with two sets or more, all for the workout in progress; the words are
  `AgentSetsCardWords`): no head line; one block per variation, the blocks in the order the variations first appear
  among the sets, an empty line between two blocks. A block is the variation's `{label}` on its own line ("Bench Press ·
  Flat · Barbell", "Dip"), then "{i}. {set}" per set of that block in the order given, {i} counting from 1 within the
  block; `{set}` is exactly what the log-a-set summary writes after its "Log <label>: " — "<load> × <reps>" with the
  unit token ("BW", "+N <unit>", the bare magnitude with the unit), then " · warmup" and " · RIR <n>" as there.
  Exactly, in lbs: "Bench Press · Flat · Barbell", "1. 60 lbs × 5 · warmup", "2. 100 lbs × 5", "3. 100 lbs × 5",
  "4. 100 lbs × 5 · RIR 2", one per line. The text wraps with no line limit. `log_sets` with ONE set gives exactly the
  log-a-set card above, under "Log this set?".
- change RIR: "<label>: <set>[ · warmup] · RIR <old> → <new>", or "… · RIR <old> → cleared", "… · Set RIR to <n>",
  "… · Clear RIR".
- edit a set: "Edit <label>: <old set> → <new set>" (only "<set>" when the notation is unchanged), plus " · now
  <kind>" when the set kind changes.
- delete a set: "Delete <label>: <set>[ · warmup][ · RIR n] · set <position>".
- start: "Start workout for today (<date>)" — always: `start_session` never copies.
- copy a workout in one card (`copy_workout`; the words are `AgentWorkoutCopyWords.cardText`), one line each, in
  this order: the head line "Copy of {date} — {count} · {minutes} min" — `{date}` the source's stored day, `{count}`
  "1 set" / "{n} sets" (the sets the copy would save: copied and changed, never one left out or not copied),
  `{minutes}` the copy's duration; the saved-as line "Saved as a finished workout for today ({today})." — `{today}`
  the date line of the moment the card was made; an empty line; the blocks — one per variation with a copied,
  changed or left-out set, in the order the variations first appear in the source, an empty line between two
  blocks: the variation's `<label>` (e.g. "Bench Press · Incline · Barbell", "Dip"), then one line per set in the
  source's order — "{position}. {set}" (copied), "{position}. {old set} → {new set}" (changed) or "{position}. {set}
  — left out", `{position}` the set's place among the source's sets of that variation, `{set}` the app's set
  notation with its unit token, warm-up and RIR included; an empty line; the note line — "Note: “{note}”" (the
  copy's final note) or "No note."; then, only when the source has sets that can't be copied, "Not copied: 1 set of
  an exercise that no longer exists." / "Not copied: {n} sets of an exercise that no longer exists." (every set of
  a missing exercise, one line), and per exercise whose sets' variation is no longer valid "Not copied: 1 {name} set
  whose variation is no longer valid." / "Not copied: {n} {name} sets whose variation is no longer valid." The card's
  text wraps with no line limit.
- finish: "Finish workout for <date> · <n> set(s) logged", plus " — with note: “<note>”" when a note is given.
- discard: "<date> — <n> set(s) will be permanently deleted. This cannot be undone."
- the workout delete card (`delete_workout`, a FINISHED workout; the words are `AgentWorkoutDeleteWords`, the facts
  `AgentWorkoutDeleteFacts`), two lines: "{date} — {exercises}" — `{exercises}` the catalog names of the workout's
  exercises, each once, in order of first appearance by `orderIndex`, joined by ", " and never cut short (a workout
  with no set: "{date}" alone); then "This workout and its {count} will be permanently deleted. This cannot be
  undone." — `{count}` "1 set" / "{n} sets"; with no set "This workout will be permanently deleted. This cannot be
  undone." — with ", with its notes" (a note, no recording), ", with its voice recordings" (a recording, no note) or
  ", with its notes and voice recordings" (both) before the full stop. A note counts when the workout's own note, or
  one of its exercise notes, has text that is not blank; a recording counts when the workout's or an exercise note's
  recording is set. Exactly: "Mon · Dec 21 — Bench Press, Squat, Dip", "This workout and its 14 sets will be
  permanently deleted. This cannot be undone."
- the exercise delete card (`delete_workout_exercise`), two lines: "{date} — {label}" (e.g. "Mon · Dec 21 — Bench
  Press · Flat · Barbell"), then "Its {count} will be permanently deleted. This cannot be undone." — with ", with its
  note" / ", with its voice recording" / ", with its note and voice recording" before the full stop, counted over the
  notes of THAT variation only.
- save a note: "<label>: “<text>”"; clear a note: "<label>: remove this note", or "<label>: clear the note text · the
  voice recording will be kept" when the note has a recording.
- weigh-in: "Add weigh-in: <weight> · now", plus a second line "This looks unusually low — are you sure?" (under
  20 kg) or "This looks unusually high — are you sure?" (over 120 kg).
- the weigh-in delete card (`delete_weigh_in`, one weigh-in per card; the words are `AgentWeighInDeleteWords`), exactly
  two lines: "{weight} · {date} · {time}", then "This weigh-in will be permanently deleted. This cannot be undone." —
  `{weight}` the weigh-in's weight in the user's unit as the Analytics weigh-in log shows it
  (`UnitConversion.formatWeight`, e.g. "80.5 kg", "177.5 lbs"), `{date}` the app's date line of its `loggedAt`
  (`SessionFormatting.dateLabel`, e.g. "Mon · Dec 21", with ", 2025" when not this year), `{time}` its short time of
  day in the phone's zone, as `get_body_weight` gives it (e.g. "7:42 AM"). Exactly: "80.5 kg · Mon · Dec 21 · 7:42 AM",
  "This weigh-in will be permanently deleted. This cannot be undone."
- routines: "Create routine “<name>”" · "Rename “<old>” → “<new>”" · "Delete routine “<name>” and its <n>
  entr(y/ies). This cannot be undone." · "New order: 1. <name>  2. <name> …" · "Add to “<routine>”: <label>" ·
  "Remove <label> from “<routine>”" · "New order: 1. <label>  2. <label> …".
- the routine card (`create_routine` with its exercises; the words are `AgentRoutineCardWords`): "Create routine
  “{name}” with {count}", an empty line, then "{i}. {label}" per exercise in the order given, {i} from 1, one per line
  — `{count}` "1 exercise" or "{n} exercises", `{label}` as `<label>` above, of the key the app built. Exactly:
  "Create routine “Push Day” with 3 exercises", an empty line, "1. Bench Press · Flat · Barbell", "2. Overhead Press ·
  Standing · Barbell", "3. Dip". The text wraps with no line limit. `create_routine` with no exercises keeps
  "Create routine “<name>”".
- the add-exercises card (`add_entries` with two exercises or more): "Add to “{routine}”: {count}", an empty line,
  then the same numbered lines (e.g. "Add to “Push Day”: 2 exercises", an empty line, "1. Bench Press · Flat ·
  Barbell", "2. Dip"). With one exercise it is the plain add card, "Add to “<routine>”: <label>".
- custom exercises: "Create exercise “<name>” (<load kind>)", plus " · Variations: <Label> (<a>/<b>), …", plus — only
  when an increment or a rest was given — " · +<increment>, <n> s rest" with both resulting values · "Rename
  “<old>” → “<new>”" · "Set “<name>” defaults: +<increment>, <n> s rest" — ALWAYS both resulting values, the new one
  and the one kept (e.g. "Set “Cable Row” defaults: +5 lbs, 90 s rest"); `<increment>` is the user's unit, formatted
  as the custom-exercise screen shows it (`UnitConversion.formatWeight`) · "Set “<name>” variations: <Label> (<a>/<b>),
  …", or "Clear all variations on “<name>”" · "Change “<name>” load type: <old> → <new>" · "This permanently
  deletes “<name>”. No sets use it, so no history is affected." · "Hides “<name>” from the picker; your history is
  kept." · "“<name>” will appear in the picker again."

**After the tap:**
- written → a confirmed line, "<verb> — <summary>", joined by the spaced em dash, with a duplicated leading
  imperative stripped ("Logged — Dip: BW × 7 · warmup", not "Logged — Log …"). The line has no line limit; it wraps
  at the container width.
- a one-card copy written → its own confirmed line, in the same look (`AgentWorkoutCopyScreen.confirmedLine`, the
  words' `confirmedText`): "Copied — {date} — {count} · {minutes} min" (the head line without its "Copy of "), an
  empty line, then the card's blocks, its note line and its "Not copied" lines exactly as the card showed them, in
  the unit the card was built in; never the saved-as line. The card's summary itself is unchanged.
- the routine card written → "Created — routine “{name}” with {count}", then the empty line and the numbered lines
  under it; the add-exercises card written → "Added — to “{routine}”: {count}", the empty line and the numbered lines
  (the confirmed line above, its leading "Create" / "Add" stripped).
- the sets card written → its own confirmed line, in the same look (`AgentSetsCardWords.confirmedLine`):
  "Logged — {count}" (`{count}` "{n} sets", e.g. "Logged — 4 sets"), an empty line, then the card's text as it showed
  it. The card's summary itself is unchanged.
- a delete card written → its own confirmed line, in the same look (`AgentWorkoutDeleteWords.confirmedLine`, built
  when the card is made and carried on it), under the verb "Deleted" — never "Discarded" (the discard of the workout
  in progress keeps "Discarded"): the workout card "Deleted — {date} — {exercises} · {count}" (e.g. "Deleted — Mon ·
  Dec 21 — Bench Press, Squat, Dip · 14 sets"), or "Deleted — {date}" for a workout with no set; the exercise card
  "Deleted — {date} — {label}: {count}" (e.g. "Deleted — Mon · Dec 21 — Bench Press · Flat · Barbell: 4 sets").
- the weigh-in delete card written → its own confirmed line, in the same look (`AgentWeighInDeleteWords.confirmedLine`,
  built when the card is made and carried on it): "Deleted — weigh-in: {weight} · {date} · {time}", the same three parts
  as the card (e.g. "Deleted — weigh-in: 80.5 kg · Mon · Dec 21 · 7:42 AM").
- the target set gone → "That set no longer exists — nothing was changed."
- cancelled → the card stays where it stood, drawn dimmed (`CoachWriteCardCancelled`): its icon, its title and its
  whole summary text, with no Confirm and no Cancel button, and under the text the one line "Cancelled — nothing was
  changed." (`coachWriteCancelled`; the text keeps `coachWriteSummary`). Cancel writes nothing, stores nothing,
  starts no turn and no continuation and changes no other card. A cancelled card is not pending: Confirm on it does
  nothing, and it never blocks a continuation. Cancel on a card that is not pending (confirmed, gone, rejected)
  changes nothing.
- out of date → when a new answer offers a pending card with the same title and the same summary text as a card
  still pending in an EARLIER answer, the earlier card reads "This card is out of date — nothing was changed." and
  stays in the thread with no buttons; the new one stays pending (`CoachModel.retireOlderIdenticalCards`, at settle).
  Cards of one answer are never compared with each other, so two identical cards of one answer both stay pending; a
  card that is not pending is never touched; nothing is written. The one-live-copy-card rule below runs beside it.
- refused → a rejected card with one of these lines:
  - sets: "That workout has finished, so nothing was changed." (a card with no date, offered while its workout
    was in progress and confirmed after it finished) · "That workout no longer exists, so nothing was changed." (a
    `log_set` whose workout vanished, a finished workout's dated add card included) · "That exercise no longer
    exists, so nothing was changed." (a `log_set` card whose exercise is no longer in the library at the tap — a
    custom exercise deleted while the card waited; no set is stored and no toast shows) · "That is the only <label> set
    in that workout, so nothing was changed. Ask Coach to delete the exercise instead." (a finished workout's delete
    card whose variation has only that set left — the other was deleted in History while the card waited) · "That
    workout has no <label> set, so nothing was changed. A set can only be added to an exercise already in that
    workout." (a finished workout's add card whose variation has no set left — every one was deleted in History
    while the card waited) · "This set is <mode>; I can't change its load type here." · "This set has no
    kilogram load; I can't set a weight on it here." · a variation line (below).
  - sessions: "A workout is already active (started <start time>)." — `<start time>` is the user's LOCAL start time
    (`SessionFormatting.startTimeLabel`): the time of day when it was today ("started 6:42 PM"), or the date in
    `<date>`'s style plus the time for an earlier day ("started Mon · Oct 5 · 6:42 PM"), following the device's
    12/24-hour setting · "That workout is no longer available." ·
    "That workout is already finished." A failed save toasts "Couldn't start the workout — please try again" (the Start
    card) or "Couldn't save the workout — please try again" (the Finish card) and leaves the card pending; nothing is
    stored — no workout after a failed start; after a failed finish the workout is still in progress with the note it
    had — and a second Confirm starts or finishes the workout once.
  - notes: "That workout is no longer available." · "There is no note to clear." · "You have more than one <name>
    variation logged in this workout — which one? <label>, <label>" · "No <name> is logged in this workout yet —
    log a set first, then I can add the note."
  - a one-card copy, at the tap: "This card is out of date — nothing was changed." (a card made on another day, a
    card with a set whose exercise is no longer in the library or whose variation is no longer valid, and a pending
    copy card put out of date by a newer copy card or a confirmed copy — it stays in the thread with no buttons) ·
    "A workout is already active (started <start time>)." (a workout is in progress at the tap). A failed save
    toasts "Couldn't save the workout — please try again" and leaves the card pending; nothing is stored.
  - weigh-in: "That isn't a weight I can log."
  - the weigh-in delete card, at the tap: "That weigh-in no longer exists, so nothing was changed." (the weigh-in was
    deleted meanwhile); nothing is deleted. A failed save toasts "Couldn't delete the weigh-in — please try
    again" and leaves the card pending; the weigh-in stays stored. Cancel is the usual one; there is no second confirmation.
  - routines: "That routine is no longer available." · "That routine entry is no longer available." · "A routine
    needs a name." · "I can only reorder the routines you already have — the new order must list each routine
    exactly once." · "I can only reorder this routine's own entries — the new order must list each of its entries
    exactly once." · "A routine called “<name>” already exists. Coach can add exercises to it instead of creating
    another." · "A routine called “<name>” already exists. Choose a different name, or Coach can add exercises to
    that routine instead."
  - the routine cards, at the tap: the routine card — "A routine needs a name." · "A routine called “<name>” already
    exists. Coach can add exercises to it instead of creating another." (a routine of that name made since the card)
    · "This card is out of date — nothing was changed." (an exercise of the card no longer in the library, or one whose
    variation is no longer valid); the add-exercises card — "That routine is no longer available." · "This card is out
    of date — nothing was changed." (as above). Nothing is stored. A failed save toasts "Couldn't save the routine —
    please try again" and leaves the card pending; nothing of it is stored, and a second Confirm saves it once.
  - the sets card, at the tap, in this order: "That workout no longer exists, so nothing was changed." (the workout
    was deleted or discarded) · "That workout has finished, so nothing was changed." · "That exercise no longer
    exists, so nothing was changed." (the exercise of one of its sets left the library — a custom exercise deleted) · a
    variation line (below; a set's variation no longer valid). On any of them NONE of the card's sets is stored, the
    still valid ones included, and no toast shows. A failed save toasts "Couldn't save the set — please try again" and
    leaves the card pending; no set of it is stored, and a second Confirm stores each set once.
  - the delete cards, at the tap, in this order (`AgentWorkoutDeleteCheck`): "That workout no longer exists, so
    nothing was changed." (the workout was deleted meanwhile) · "This card is out of date — nothing was changed." —
    THE SNAPSHOT RULE: each delete card holds the ids of every set the workout had when the card was made, and the
    tap deletes only when the workout's sets are still exactly those (a set added or deleted since, of any exercise of
    the workout — also when the card's exercise has meanwhile become the workout's only one — refuses it). Nothing is
    deleted. A delete that throws toasts "Couldn't delete the workout — please try again" (the workout card) or
    "Couldn't delete the exercise — please try again" (the exercise card) and leaves the card pending. Cancel is the
    usual one; there is no second confirmation.
  - custom exercises: "That custom exercise is no longer available." · "An exercise needs a name." · "“<kind>” isn't
    a valid load type — use one of: external, externalAdded, stack, band." · "That isn't a valid load type — use one
    of: external, externalAdded, stack, band." · "Variation <n> has a name but no options — give it at least one
    option, or remove it." · "Variations <n> and <n> have the same name — give each its own name." · the defaults,
    outside the custom-exercise screen's ranges: "The weight increment must be
    a whole number from 1 to 100 lbs." (lbs) / "The weight increment must be from 0.5 to 45 kg, in steps of 0.5."
    (kg) · "The rest timer must be 30 to 600 seconds, in steps of 15." · "“<name>” is used in <n> set(s) —
    its variations can't be changed." · "“<name>” is used in <n> set(s) — its load type can't be changed." ·
    "“<name>” is used in <n> set(s) and can't be deleted — archive it instead to keep the history." · a name line:
    "“<name>” is a built-in exercise." / "An exercise called “<name>” already exists." / "An archived exercise is
    already called “<name>”.", followed by " Coach can use the built-in exercise instead of creating another." / "
    Coach can use that exercise instead of creating another." / " Coach can unarchive it instead of creating
    another." (create) or " Choose a different name." (rename) · "Can't unarchive “<name>” — “<other>” is a built-in
    exercise. Rename this exercise first, then unarchive it." · "Can't unarchive “<name>” — another [archived ]
    exercise is called “<other>”. Rename that exercise first, then unarchive this one."
  - variations (a key refused at confirm, or an `add_entry` refusal): the problem — "I don't recognize that
    exercise." · "That variation isn't one of <name>'s." · "That variation isn't written in a form the app can
    read." · "<name> has no variations." · "<name> has no “<key>” variation." · "<Label> was given more than once." ·
    "<Label> can't be “<value>” for <name>." · "No <Label>[ or <Label>] was chosen." — followed by the requirement:
    "<name> needs one choice for each of its variations: <Label> (<a>, <b>, or <c>) and <Label> (…)." or "<name>
    takes no variation choices." (an unknown exercise gets the problem line alone).
- A save that throws for any other reason toasts the text that names the card's own action — the same one the screens
  show for it, e.g. "Couldn't save the RIR — please try again", "Couldn't discard the workout — please try again" —
  and leaves the card pending. After a failed RIR change the set's RIR is what it was. Which card gives which text:
  `CoachModel.failureText(for:)`, listed in
  `docs/features/agent-layer.md` ("Write tools and the command layer").

**A routine card refused before any card:** a name already taken, an exercise left without an option for one of its
variations, or an exercise the app does not know gives no card — Coach relays the line (the taken-name line above, or
the variation line, naming the exercise); an add-exercises card for a routine that is gone gives no card either, and
Coach relays "That routine is no longer available."

**A sets card refused before any card:** a finished workout's sets, an unknown workout, an exercise the app does not
know, or a set whose variation is missing an option or is not one of the exercise's gives no card at all — not even
one holding the sets that were valid; Coach relays the line or asks for what is missing. A set for a finished
workout goes through the single card, one at a time ("A finished workout's card names its date").

**A delete card refused before any card:** `delete_workout` and `delete_workout_exercise` show no card when they
refuse; Coach relays the line — "That workout no longer exists, so nothing was changed." (no workout with that id) ·
"That workout is still in progress. Coach can discard it, or delete its sets one at a time." (the workout in
progress) · "That exercise isn't in that workout, so nothing was changed." (`delete_workout_exercise` with a key no
set of that workout has — the key is matched exactly, never by exercise id). For the workout's ONLY exercise,
`delete_workout_exercise` shows the workout delete card itself, word for word, and tells Coach so. Nothing is deleted
when a card is offered. `delete_weigh_in` shows no card for a weigh-in that is not stored; Coach relays "That weigh-in
no longer exists, so nothing was changed."

**Deleting a weigh-in.** `delete_weigh_in` offers ONE red card for one weigh-in ("Delete this weigh-in?"); its text,
line and refusals are above. Nothing is deleted before Confirm. Confirm deletes that weigh-in only, through the same
executor method as the Analytics weigh-in log (`WriteCommandExecutor.deleteBodyweightEntries`); a workout keeps the
body weight it stored, so a workout already logged is unchanged.

**A one-card copy refused before any card:** `copy_workout` shows no card when it refuses; Coach relays its line —
"That workout no longer exists, so nothing was copied." (the workout named is gone) · "Only a finished workout can
be copied." (it isn't finished, the workout in progress included) · "That workout has no sets to copy." · "That set
isn't in the workout you're copying, so nothing was copied." (a set named to change or leave out isn't the source's)
· "Nothing would be left to copy." (every set left out or not copyable) · "The duration must be from 1 to 600
minutes." (the minutes given, or the source's for "as long as the source") · "This set has no kilogram load; I can't
set a weight on it here." (a weight asked for a machine-stack or band set) · "A workout is already active (started
<start time>)." (a workout is in progress). A missing duration or note choice gives no card either: Coach asks the
user for everything missing in one question. The lines are `AgentWorkoutCopyRefusal` and
`ConfirmedAgentWrite.alreadyActiveMessage`.

**A finished workout's card names its date.** When Coach changes the RIR of, edits, deletes or adds a set of a
FINISHED workout, the card's title is today's and its summary is "<date> — <summary>" — the change-RIR, edit,
delete or log summary above for that set, after the workout's `<date>` (e.g. "Mon · Nov 23 — Edit Bench Press · Flat ·
Barbell: 135 lbs × 8 → 135 lbs × 9", "Mon · Nov 23 — Bench Press · Flat · Barbell: 135 lbs × 8 · RIR 2 → 1", "Mon ·
Nov 23 — Delete Bench Press · Flat · Barbell: 135 lbs × 8 · RIR 2 · set 2", "Mon · Nov 23 — Log Bench Press · Flat ·
Barbell: 135 lbs × 8", with the log summary's own " · warmup" and " · RIR <n>" endings). The card carries
`WriteProposal.finishedWorkoutDate`, that `<date>`, fixed when the card is offered; a card for the workout in
progress has none and reads exactly as above. After the tap a dated card's line puts the date between the verb and
the summary, with the leading imperative stripped as above — "Updated — <date> — <label>: <old set> → <new set>" ·
"Updated — <date> — <label>: <set> · RIR <old> → <new>" · "Deleted — <date> — <label>: <set> · set <position>" ·
"Logged — <date> — <label>: <load> × <reps>" (`CoachSettledRow`'s confirmed note passes the proposal's date to
`AgentPastWorkoutWords.confirmedLine`); with no date the line is exactly the confirmed line above. A dated card
whose set is gone at the tap reads "That set no longer exists — nothing was changed."; a dated add card whose
workout is gone reads "That workout no longer exists, so nothing was changed."; a failed save toasts its card's
own text — "Couldn't save the set", "Couldn't save the RIR" or "Couldn't delete the set", each with " — please try
again" — and leaves it pending.
**The only set of a variation** in a finished workout is never deleted by `delete_set`: no card is offered, and Coach
relays "That is the only <label> set in that workout, so nothing was changed. Ask Coach to delete the exercise
instead." (the same line rejects a waiting delete card whose other set went meanwhile — above); the exercise goes
with the exercise delete card. **A set is added
only to a variation already in that workout:** for any other variation no card is offered, and Coach relays "That
workout has no <label> set, so nothing was changed. A set can only be added to an exercise already in that
workout." (the same line rejects a waiting add card whose variation lost every set meanwhile — above). The words are
`AgentPastWorkoutWords`.

**Deleting a finished workout, or an exercise from one (C22).** `delete_workout` offers ONE red card for one
finished workout ("Delete this workout?"), `delete_workout_exercise` ONE red card for one variation of one
("Delete this exercise from the workout?"); their texts, lines and refusals are above. Nothing is deleted before
Confirm. Confirm deletes through the same executor methods as History's session detail (`deleteSession`,
`deleteVariation`; docs/features/history.md "Deleting"): one all-or-nothing save, the recordings removed after it;
the exercise card deletes that variation's sets and notes and leaves the workout, its times and its other
variations as they were. Both cards carry the workout's `<date>` (`WriteProposal.finishedWorkoutDate`).

**An empty workout's finish** offers two cards — finish anyway and discard — and Coach relays "This workout is
empty — nothing was logged. Finish it anyway, or discard it?"

Cards and confirmed lines are transient: they are never stored, so a relaunched Coach shows none (known issue).

Files: `Views/CoachSettledRow.swift`, `Views/CoachWriteCardCancelled.swift`, `Views/CoachWriteCardIcon.swift`,
`Agent/CoachModel.swift`, `Agent/CoachCardTitle.swift`, `Agent/CoachCardLook.swift`,
`Agent/CoachModelConfirmedVerb.swift`, `Agent/CoachModelFailureText.swift`, `Agent/CoachModelCardCancel.swift`,
`Agent/CoachModelOlderIdenticalCards.swift`, `Agent/ConfirmedAgentWrite.swift`, `Agent/ConfirmedAgentWriteResolveError.swift`, `Agent/ConfirmedAgentWriteExerciseGone.swift`,
`Agent/AgentWorkoutDeleteWords.swift`, `Agent/AgentWorkoutDeleteFacts.swift`, `Agent/AgentWorkoutDeleteCheck.swift`,
`Agent/AgentWorkoutDeleteArgs.swift`, `Agent/WriteToolExecutorWorkoutDelete.swift`,
`Agent/AgentWeighInDeleteTool.swift`, `Agent/AgentWeighInDeleteWords.swift`, `Agent/ConfirmedAgentWriteBodyweight.swift`,
`Agent/ConfirmedAgentWriteRoutineWords.swift`, `Agent/AgentRoutineCardWords.swift`, `Agent/AgentRoutineCardArgs.swift`,
`Agent/AgentSetsCardWords.swift`, `Agent/AgentSetsCardArgs.swift`, `Agent/ConfirmedAgentWriteSetsCard.swift`,
`Agent/WriteToolExecutor.swift`, `Agent/WriteToolExecutorRoutines.swift`, `Agent/WriteToolExecutorSetsCard.swift`,
`Agent/AgentPastWorkoutWords.swift`, `Agent/AgentPastWorkoutAdds.swift`,
`Agent/AgentWorkoutCopyWords.swift`, `Agent/AgentWorkoutCopyRefusal.swift`, `Agent/AgentWorkoutCopyScreen.swift`,
`Agent/VariationKeyValidator.swift`,
`Agent/CustomExerciseCreateValidator.swift`, `Utilities/RoutineNameRule.swift`, `Utilities/CustomExerciseNameRule.swift`.

### Continuations as the user sees them

- After the user confirms a card, Coach may propose what the request still needs on its own — all of it, in one card
  wherever a tool takes several items — with no nudge; a request that needs a second card still gets it. It never
  acts without a tap: what it proposes is another card (agent-layer A11).
- After Confirm, the card's own line (e.g. "Logged — …", "Confirmation cards") is the confirmation. When the request is done,
  Coach is told to write nothing: the follow-up turn still runs ("Thinking…" shows while it does, then goes), and a
  follow-up with no text, no card and no Health ask shows nothing — no new exchange, no line under the conversation —
  and the phase ends `completed` (agent-layer "Continuations and copy machinery").
- Coach is told what the user did with every card it can still see (agent-layer A50): on every turn — a typed
  message and every continuation — the app sends it a note, never shown and never stored, listing each card of the
  last 10 exchanges with its title, its text and whether it is waiting, saved, cancelled, refused (with the line the
  user saw) or out of date. So Coach does not offer again what was saved or is still waiting. The note lasts while the
  app runs; after a restart the cards are gone, and so is the note (roadmap (ba)).
- A typed "yes" or "ok" is not a tap and confirms nothing (C14). The note tells Coach so: with a card still waiting,
  Coach tells the user to tap Confirm on the card, and does not offer the card again.
- It fires only when no card is pending in the LATEST exchange; a stale card on an older exchange does not block
  it. Cancel, a gone card and a rejected card never continue. Cancel keeps its card (cancelled, "Confirmation
  cards") and still starts nothing; a cancelled card is not pending, so it never blocks the continuation another
  card's Confirm starts.
- A continuation keeps running if Coach is closed (C9). The mechanics are agent-layer "Continuations and copy
  machinery".
- Files: `Agent/CoachModel.swift`, `Agent/CoachModelCardCancel.swift`, `Agent/CoachModelContinuationSignal.swift`,
  `Agent/CoachCardsNote.swift`, `Agent/CoachModelCardsNote.swift`.

### The copy flow from the user's side

- To copy, the user asks in plain language to copy a FINISHED workout. A copy is one card and one Confirm (C20):
  Coach calls `copy_workout`, and the app writes the card — "Copy this workout?" with every set that will be saved,
  every change (old → new), every set left out, the final note and the duration ("Confirmation cards").
- The duration and the final note are the user's. When the user did not give them, Coach asks for everything
  missing in one question and no card appears until both are known (C20).
- A copy changes only what the user named: a set's reps, load, RIR or working / warm-up kind, or a set left out.
  Every change and every set left out is on the card before anything is saved; Coach never claims a change the card
  does not show, and a copy adds no set and never changes a set's exercise or variation (C19).
- No copy is made while a workout is in progress, and only a finished workout can be copied; a refusal shows no
  card, and Coach relays its line ("Confirmation cards", "A one-card copy refused before any card").
- One Confirm saves the whole copy — a new finished workout for today — or nothing; the card then reads "Copied —
  {date} — {count} · {minutes} min" with its list, and Coach may answer once more on its own (a continuation).
  Cancel keeps the card, cancelled, and saves nothing.
- Only one copy card is live at a time: a newer copy card, or a confirmed copy, puts every other waiting copy card
  out of date — it stays in the thread with "This card is out of date — nothing was changed." and no buttons.
- Starting a workout never copies one: "Start a workout?" always starts an empty workout for today.
- The tool, its plan and its Confirm checks are agent-layer "Write tools and the command layer".
- Files: `Agent/CoachModel.swift`, `Agent/CoachModelCopyCard.swift`, `Views/CoachSettledRow.swift`.

### Variation questions

When the user names an exercise without its variation, Coach asks one question listing each dimension
separately, and reuses an exercise's only variation in the current workout. The rules are agent-layer A29–A33.

### UI-test plumbing

- `CoachComposition` wires production (the sending provider for the chosen provider and model, read per turn through
  `AIProviderSending`, with that provider's own Keychain key; UserDefaults consent). Under a
  `-uitestCoach…` launch argument, in DEBUG simulator builds only, `CoachUITestState` picks a starting phase, its
  text and a scripted provider; on a device or in Release it is compiled out. It is inert without its argument.
  A state that is granted grants `workout` on the launch's in-memory consent store; one whose `healthGranted` is set
  grants `health` too (only `-uitestCoachHealthRecheck`). The scripted path keeps the Health-answer marker in memory
  for the launch, like the launch's consent (`UITestLaunchConversationCutoff`); the conversation cutoff stays in
  UserDefaults.
- `ScriptedAgentProvider` answers with text only, except a `rounds` script (DEBUG simulator builds only): rounds
  taken in order from one queue shared by every turn of the launch, each one named tool call (which the loop really
  runs) or a text answer; once the queue is empty, a short fixed answer. Its `degraded` script streams its text, then
  ordinary usage and a reply cut at the reply limit; with an empty text it streams no text at all. Its `stall` script
  streams a little of its text, then hangs until cancelled; with an empty text it streams no text at all.
- `-uitestCoachCancelled`: a settled partial answer the user stopped, with the line production gives it, "Stopped
  before finishing — this is the partial answer." `CoachScreenshotTests.testCancelled` finds the partial text and reads
  `coachReasonLine` exactly. Picture: `coach-08-cancelled-dark`.
- `-uitestCoachStopBeforeAnswer`: idle, granted, question "How did my last session go?", and the `stall` script with
  no text — the sent turn runs with nothing to show until it is stopped.
  `CoachScreenshotTests.testStoppedBeforeAnswer_questionBack_keyboardDown` types the question (a software keyboard on
  screen first), sends, waits for "Thinking…" with the control reading "Stop", taps stop, and reads `coachReasonLine`
  exactly "Stopped — your question is back in the box."; the question back in the field; no
  `coachReasonFollowUpLine`, no `coachStopCauseDebugLine`, no `coachRateUp`; and no keyboard, still none after a
  further two seconds. Picture: `coach-33-stopped-question-back-dark`.
- `-uitestCoachStoppedEmpty`: idle, granted, question "How did my last session go?", and the `degraded` script with
  no text — the sent turn ends degraded, cause reply length, with nothing to show (an empty stop).
  `CoachScreenshotTests.testStoppedEmpty_twoLinesAndDebugLine_questionBack_keyboardDown` types the question (a
  software keyboard on screen first), sends, and reads the three lines exactly, in the order `coachReasonLine`,
  `coachReasonFollowUpLine`, `coachStopCauseDebugLine`; the question back in the field; no `coachRateUp`; and no
  keyboard, still none after a further two seconds. Picture: `coach-31-stopped-empty-dark`.
- Every `-uitest…` launch empties the store first (`UITestSeed`), so tests are order-independent.
  (`-uitestClearAgentTurns` is now redundant.)
- An injected UI-test state must be seeded as a thread entry: a bare `answer` renders a blank body.
- An injected exchange has no `AgentTurn`, so screenshot ratings are seeded on turn rows
  (`-uitestSeedCoachRatings`).
- UI tests address tabs by label, never by index.
- `-uitestCoachCopyCard` (with `-uitestSeedHistory`): one one-card copy card for the newest finished workout, built
  by the real plan and words (`copy_workout`'s handler; 65 minutes, the note kept, the set at orderIndex 2 to RIR 0,
  the last set left out) — `Agent/CoachUITestStateCopyCard.swift`.
- `-uitestCoachRoutineCard`: one pending routine card for "Push Day" with Bench Press (Flat, Barbell), Overhead Press
  (Standing, Barbell) and Dip, recorded by the real `create_routine` handler under a fixture answer —
  `Agent/CoachUITestStateRoutineCard.swift`. Nothing is seeded: the launch's emptied store holds no routine of that name.
  `CoachCardsUITests.testRoutineCard_showsTitle_headLine_numberedLines_confirmAndCancel` reads its title, its head line
  and the lines beginning "1. ", "2. " and "3. ", with Confirm and Cancel. Picture: `coach-27-routine-card-dark`.
- `-uitestCoachSetsCard`: one pending sets card under a fixture answer, with two blocks — Bench Press (Flat, Barbell):
  a warm-up, two working sets and one with RIR 2; then Dip: a bodyweight set and one with added weight — its text
  built by the real words (`AgentSetsCardWords.cardText`) in the display unit the app reads, with loads that read as
  whole numbers in that unit — `Agent/CoachUITestStateSetsCard.swift`. Nothing is seeded in the store; the card's
  workout id names no workout and the test never taps Confirm.
  `CoachCardsUITests.testSetsCard_showsTitle_twoHeadings_warmupAndRIRLines_confirmAndCancel` reads the title
  "Log these sets?" (and no "Log this set?"), the headings "Bench Press · Flat · Barbell" and "Dip", a line ending
  " · warmup" and a line holding " · RIR ", with Confirm and Cancel. Picture: `coach-28-sets-card-dark`.
- `-uitestCoachDeleteWorkoutCard` (with `-uitestSeedHistory`): one pending workout delete card under a fixture answer,
  recorded by the real `delete_workout` handler for the newest seeded finished workout with two exercises or more —
  S2, Squat and Deadlift. `-uitestCoachDeleteExerciseCard` (with `-uitestSeedHistory`): one pending exercise delete
  card, recorded by the real `delete_workout_exercise` handler for the Flat barbell bench
  (`bench_press|angle=flat|equipment=barbell`) of the newest seeded workout, S1, which also has the incline bench —
  `Agent/CoachUITestStateDeleteCards.swift`. The tests never tap Confirm.
  `CoachCardsUITests.testDeleteWorkoutCard_isRed_trashIcon_permanentText_confirmAndCancel` reads the title "Delete this
  workout?", a `coachWriteSummary` holding "will be permanently deleted" and "This cannot be undone.", the icon
  `coachWriteDestructiveIcon` and no `coachWriteIcon`, with Confirm and Cancel; picture
  `coach-29-delete-workout-card-dark`. `testDeleteExerciseCard_isRed_trashIcon` reads the title "Delete this exercise
  from the workout?" and the red icon, no ordinary one; picture `coach-30-delete-exercise-card-dark`.
  `testLogSetCard_ordinaryIcon_noTrash` reads `-uitestCoachWriteProposal`'s "Log this set?" card with `coachWriteIcon`
  and no `coachWriteDestructiveIcon` (no picture). The icons are found by identifier among elements of any type.
- `-uitestCoachDeleteWeighInCard`: the state itself stores ONE weigh-in — 82.4 kg at 07:30 of today, the phone's day;
  reused when already stored, never a second — in the launch's emptied store (`UITestSeed` is unchanged), and seeds ONE
  pending weigh-in delete card for it under the delete cards' fixture answer, recorded by the real `delete_weigh_in`
  handler in the app's display unit — `Agent/CoachUITestStateWeighInDeleteCard.swift`. The test never taps Confirm.
  `CoachWeighInDeleteCardUITests.testDeleteWeighInCard_isRed_trashIcon_twoLines_confirmAndCancel` reads the title
  "Delete this weigh-in?", a `coachWriteSummary` of exactly two lines — the first four parts split by " · ", its weight
  ending " lbs" or " kg", the second exactly "This weigh-in will be permanently deleted. This cannot be undone." — the
  icon `coachWriteDestructiveIcon` and no `coachWriteIcon`, Confirm and Cancel, the whole card in frame; picture
  `coach-32-delete-weigh-in-card-dark`.
- The discard card is red too, so `coach-proposal-02-discard-card-dark` and `coach-proposal-04-empty-finish-offer-dark`
  (`EmptyFinishDiscardScreenshotTests`) are retaken with the red trash icon and the red Confirm.
- `CoachCardsUITests` (how a card ends on screen) opens `-uitestCoachWriteProposal`'s "Log this set?" card, taps
  `coachWriteCancel` and reads the cancelled card: the title, `coachWriteSummary` with its text unchanged, and the line
  `coachWriteCancelled` under it, with no `coachWriteConfirm` or `coachWriteCancel` left. Picture:
  `coach-26-card-cancelled-dark`.
- `-uitestCoachSlowStream`: idle, granted, and a provider of its own (`SlowStreamAgentProvider`) that answers every
  question of the launch with eight pieces 0.3 seconds apart, "Slow stream piece 1." to "Slow stream piece 8.", an empty
  line between two. After the last piece the stream stays open for 8 seconds, so a UI test can look at the whole answer,
  or finish a scroll, while the turn is still in flight; then the turn completes. Stopping it ends the pieces.
- `-uitestSeedCoachLongThread`: 45 settled, completed exchanges as `AgentTurn` rows, two minutes apart, the newest two
  minutes before launch — "Seed question 1", answered "Seed answer 1" and two bullets, to "Seed question 45".
- `-uitestRedrawProbe`: counts how often named places run (`RedrawProbe.count`, in memory no view observes). The clear
  element `redrawProbe`, on the tab screen and on Coach's screen, gives the counts as its accessibility value —
  `coachSettledRow=3 todayBody=3 todayRoot=1 historyRoot=0 progressRoot=0 statsRoot=0` — and refreshes itself twice a
  second. All six are counted: `coachSettledRow`, one per run of a settled row's body; `todayBody`, one per run of
  Today's body; and the four roots, one per run of the view that creates that tab's screen (`Views/TabRoot….swift`).
  A new calendar day runs the History, Progress and Stats roots once (`Views/TabRootDay.swift`); the Stats root also
  runs when a saved workout changed — at once on screen, else when Stats next appears (`Views/TabRootStatsChanges.swift`).
  `SpeedCoachUITests` and `SpeedTabsUITests` read it. Without the argument nothing is counted and the element does not
  exist; on a device and in a Release build `count` is empty.
- `SpeedCoachUITests` uses these three (and `-uitestSeedCoachThread`), and reads what belongs together from one
  `app.snapshot()`. The conversation is a plain stack, so an element of a built exchange is in the tree also when it is off
  screen: "exists" is a frame in the tree, "on screen" a frame in the visible part. An exchange not built is not in the
  tree. Its way to the top of the list is made of equal drags, each held at its end, so that nothing glides. No picture.
- Files: `Agent/CoachComposition.swift`, `Agent/CoachUITestState.swift`, `Agent/CoachUITestStateCopyCard.swift`,
  `Agent/CoachUITestStateRoutineCard.swift`, `Agent/CoachUITestStateSetsCard.swift`,
  `Agent/CoachUITestStateDeleteCards.swift`, `Agent/CoachUITestStateWeighInDeleteCard.swift`,
  `Agent/CoachUITestStateSlowStream.swift`, `Utilities/UITestSeed.swift`, `Utilities/UITestSeed+CoachLongThread.swift`,
  `Utilities/RedrawProbe.swift`, `FitLogUITests/CoachScreenshotTests.swift`, `FitLogUITests/CoachCardsUITests.swift`,
  `FitLogUITests/CoachWeighInDeleteCardUITests.swift`, `FitLogUITests/SpeedCoachUITests.swift`,
  `FitLogUITests/SpeedTabsUITests.swift`; screenshots in `screenshots/coach/` and `screenshots/coach-*`.

## Rules for changing it

Each invariant and its guard. "NO GUARD" means nothing fails if it breaks.

- **The cover never switches the tab** (C1). → `CoachShellTests.testSelectingCoach_presentsCover_andLeavesSelectedTabUnchanged`;
  UI `testCoachSlotPresentsCover_andDoesNotSwitchTabs`.
- **The same model on reopen; a turn survives with no view** (C9). →
  `CoachTurnTests.testShellReturnsTheSameCoachModel_soReopeningReattaches`, `testTurnSurvivesWithNoViewAtAll_andCompletes`.
- **Send/stop has three states** (C8). → `CoachShellTests.testSendButton_*`; UI `testRunning`.
- **Stop records a cancelled turn.** → `CoachTurnTests.testStopCancelsARunningTurn`.
- **The user's stop: a typed turn stopped before any text puts its question back only into a blank field, with "Stopped
  — your question is back in the box.", or keeps newer text with "Stopped.", and joins no thread; a stop after text
  keeps the text in the thread with "Stopped before finishing — this is the partial answer."; a stopped follow-up
  that left nothing shows no line; no debug line after a stop.** → `CoachStoppedQuestionBackTests` (P14:
  `testStopBeforeText_putsTheQuestionBack_withItsLine`, `testStopBeforeText_withNewerText_keepsItAndSaysStopped`,
  `testStopAfterText_keepsThePartialAnswerWithItsLine`, `testStoppedFollowUp_leavingNothing_showsNoLine`). On screen,
  with the keyboard down → UI `testStoppedBeforeAnswer_questionBack_keyboardDown` (`coach-33`); the partial answer's
  line → UI `testCancelled` (`coach-08`). A stop that left only a card or a Health ask (no line) → NO GUARD.
- **Three live starter groups, no ACT; a tap fills the field** (C12). →
  `CoachShellTests.testStarterGroups_areAllLive_andThereIsNoInertACTGroup`, `testTappingAStarter_fillsTheFieldWithItsPrompt`.
  The empty state → `testEmptyStateShows_onlyWhenIdleAndNothingTyped` (its empty-thread clause → NO GUARD).
- **The Health starter: last in ASK only while Apple Health is connected; never in the catalogue, ANALYSE or
  PLAN; a tap fills the field with exactly its prompt.** → `CoachHealthStarterTests`; UI
  `CoachHealthStarterUITests` (`coach-23`).
- **Plain while running, markdown on settle.** → NO GUARD. Tables → `MarkdownRenderingTests`; UI `testWideTableWraps`.
- **Scrollback exceeds the window, oldest first.** → `CoachTurnTests.testThreadShowsMoreThanTheModelReceives`,
  `testThreadRendersOldestFirst`.
- **Which exchanges are built: the newest 20 at opening, the 20 before the first built one at each arrival at the top (from
  more than 300 points away to 300 or less, whoever moved the list), back to the first; one that settles while Coach is
  open joins and none leaves; a new opening starts again with the newest 20.** → `SpeedCoachThreadWindowTests` (the rule);
  UI `SpeedCoachUITests.testOpensWithTheNewest20_earlierOnesComeAtTheTop` (on screen, and that the first built exchange
  keeps its place under a drag). That the text does not visibly jump for a moment while the earlier ones appear, and that
  a glide goes on → NO GUARD (a check for the phone). That rows already built do not run again when earlier ones are
  added → NO GUARD.
- **Coach opens at the newest exchange and follows the newest text only while the user is at the bottom: within 40
  points of the end, or after they sent a question; a move of the app's own changes nothing, and a user who scrolled up
  stays where they are, through the pieces and the settle.** → `SpeedCoachScrollFollowTests` (the rule); UI
  `SpeedCoachUITests.testOpensAtTheNewest_andFollowsTheStream`, `testScrolledUp_staysWhereTheUserIs` (scrolled up, through
  the settle). A pull for a later piece alone, while the user is scrolled up → NO GUARD in the UI tests: XCUITest performs
  the scroll only after the pieces have come. The screen asks the same `CoachScrollFollow` for a piece and for the settle;
  the piece is a check for the phone. Allow on the consent prompt as a send, and a piece arriving under a finger → NO
  GUARD.
- **A streamed piece and a typed character run no settled row.** `CoachSettledRow` reads the model only in button
  actions, and `CoachView`'s body reads neither the streamed answer nor, in a conversation, the field's text. → UI
  `SpeedCoachUITests.testStreamedPieces_runNoSettledRow`, `testTypedCharacters_runNoSettledRow` (the redraw probe).
- **The settle rule (text, a write card or a Health ask joins the thread).** → `AgentCopyContinuationTests` (the
  settle render gap); `AgentMultiCardCarryTests`; `CoachHealthCardTests.testAskOnlyTurnWithNoText_stillJoinsTheThread`.
- **The Health data card: only on a turn that asked; the sentence names the chosen provider; Allow records first,
  shows "Health data allowed" and starts at most one continuation, only from the latest exchange, with answer text
  and no turn running, and answers every other pending card; Not now records a decline, shows its line and sends
  nothing, and sets the conversation cutoff only when it turned a granted consent off; the next turn offers the ask
  again.** → `CoachHealthCardTests` (`testAllow_resolvesEveryOtherPendingHealthCard`,
  `testAllow_onAnAskTurnWithNoAnswerText_recordsAndShowsTheLine_startsNoContinuation`), `CoachHealthDeclineTests`; UI `CoachHealthCardUITests` (`coach-18`, `coach-19`,
  `coach-20`; the Anthropic sentence at launch, nothing picked —
  `testHealthCard_anthropicSentence_thenAllow_showsTheLineAndANewAnswer_dark`,
  `testHealthCard_notNow_showsTheDeclinedLine_dark`; the OpenAI sentence once OpenAI is picked —
  `testHealthCard_withOpenAIChosen_showsTheOpenAISentence`; no card on a turn with no tool call). The sentences,
  exactly → the UI tests
  only. The card gone after a relaunch → NO GUARD.
- **The re-read line: only after a typed turn that read today's readiness from memory, with answer text; "Checking
  Apple Health again…" while the refresh runs, the answer never held back; "Checked again at {time} — nothing
  changed" and nothing sent when the re-read says the same; otherwise the line removed and at most one follow-up,
  only under its five conditions; none after a refreshed reading, a continuation or the history tool.** →
  `CoachHealthRecheckTests` (the two lines and the signal exactly, each condition alone, the one decision); UI
  `CoachHealthRecheckUITests` (`coach-21`, `coach-22`). The line gone after a relaunch → NO GUARD.
- **The consent prompt; a decline makes no call.** → `CoachTurnTests.testConsent*`; UI `testConsentPrompt`,
  `testConsentDeclined`.
- **The prompt's sentence names the chosen provider; consent is asked once per provider.** →
  `AIProviderConsentStoreTests` (the two sentences, exactly; one record per provider), `AIProviderConsentGateTests`
  (switching back to an allowed provider does not ask again; with nothing chosen an OpenAI-only grant does not open
  the gate); UI `AIProviderConsentUITests.testConsentPrompt_sentenceFollowsTheChosenProvider_dark` (the Anthropic
  sentence at launch with nothing picked, pictured as `coach-17`; the OpenAI sentence after OpenAI is picked).
- **The next question goes to the chosen provider with the chosen model; with no key for it, the turn fails as
  "not set up" and nothing is sent.** → `AIProviderSendingTests`.
- **A cap block restores the question only into a blank field; nothing joins the thread.** →
  `CoachTurnTests.testCapBlocked_*`; UI `testCapReached_stopsTheTurnAndSaysWhy`.
- **A rating on every settled answer, toggle-to-clear, none in flight, write before UI.** → `CoachRatingTests`; UI
  `testInFlightAnswerHasNoRatingControl`, `testEveryExchangeCarriesTheControl_notOnlyTheLast`.
- **The memory card: Remember, No thanks, a failed write; the offer never returns on reopen** (C16). →
  `CoachProposalTests`, `testProposal_doesNotSurviveReopen_whenUnactioned`; the failed write's text →
  `CoachCardFailureTextTests`. The "Saved to Coach Memory" line → NO UI GUARD.
  No card from a turn that read Health, the marker still hidden (A49) → `CoachHealthMemoryTests`.
- **No earlier Health answer goes to a provider without the Health consent: the cutoff is set before the turn's first
  request, and only then — a thumbs-up Health answer whose stored tool calls the retention pass trimmed still
  counts; a trimmed answer that read no Health figure does not** (A49). → `CoachHealthProviderSwitchTests`
  (`testTypedSend_afterAThumbsUpHealthAnswerWasTrimmed_andHealthNotGranted_setsTheCutoffBeforeTheRequest`,
  `testTypedSend_afterAThumbsUpAnswerThatReadNoHealthWasTrimmed_setsNoCutoff`,
  `testUserDefaultsCutoffStore_keepsTheHealthAnswerMarker`).
- **The screen follows the cutoff: when Coach appears under a different stored cutoff than its thread was loaded
  under, the thread is reloaded — turns at or before the cutoff are gone with their cards and lines, and an empty
  thread shows the empty state; under the same cutoff nothing is reloaded and the cards stay.** →
  `CoachHealthCutoffReloadTests` (through `CoachModel.screenAppeared()`, with an injected cutoff store). That
  `CoachView` calls it each time the cover appears → NO GUARD (no UI test taps "Clear" or Turn Off: the cutoff lives
  in the simulator's UserDefaults). A running turn left to finish across a reload → NO GUARD.
- **Raw provider text never on screen; each category shows its line** (C17). →
  `AgentFailureClassifierTests.testNoCopyLine_containsRawProviderMarkers`, `testEveryCategory_showsItsApprovedCopy`;
  `CoachTurnTests` (the raw-message regression).
- **A failed question is restored, never over typed text.** → `CoachTurnTests.testFailedUserTurn_*`.
- **The empty stop: its line, the question put back only into a blank field with its second line only when it was,
  nothing in the thread; a stop with text keeps the partial-answer line, restores nothing and joins the thread.** →
  `CoachStoppedTurnTests` (`testEmptyStop_putsTheQuestionBack_withTheTwoLines`,
  `testEmptyStop_neverOverwritesTextTypedDuringTheTurn`, `testStopWithText_keepsThePartialLine_andJoinsTheConversation`).
  On screen, with the keyboard down → UI `testStoppedEmpty_twoLinesAndDebugLine_questionBack_keyboardDown`
  (`coach-31`). A continuation's empty stop (the first line alone) → NO GUARD.
- **The debug line names the cause exactly — steps, budget, reply length; none after a completed turn, a failed turn
  or a cap-blocked send; gone once the next turn starts.** → `CoachStoppedTurnTests.testDebugLine_*` (debug builds);
  on screen → the UI test above. That a Release build holds no debug text → NO GUARD (the `#if DEBUG`).
- **A continuation's settle keeps its card and its error: a card proposed with no text still joins the thread; text
  and a card are one exchange; text alone shows its text; a failed continuation shows its error line, and after
  partial text keeps the text.** → `AgentCopyContinuationTests` (`testContinuation_proposalOnlyEmptyText_stillAppendsItsCard`,
  `testContinuation_textAndProposal_appendsExactlyOneExchange`, `testContinuation_textOnly_stillRendersItsText`,
  `testContinuation_failed_showsTheError`, `testContinuation_failedAfterText_keepsTheText_andShowsTheError`).
- **A follow-up with nothing to say shows nothing: after a confirmed card, a follow-up with no text and no card adds
  no exchange, shows no line and no second line, and ends `completed`.** → `CoachSilentFollowUpTests`. That Coach
  then writes nothing → NO GUARD in the gate (model behaviour, proven on device).
- **The card speaks: every proposing tool's result carries the instruction, its summary the card's own; a refusal and
  the empty-workout finish carry none.** → `AgentCardInstructionTests`. What Coach writes under a card → NO GUARD in
  the gate (model behaviour, proven on device).
- **A copy is one card and one Confirm; it changes only what the user named** (C19, C20). → the one-card copy's
  suites (agent-layer "Rules for changing it": `AgentWorkoutCopyToolTests`, `AgentWorkoutCopyConfirmTests`,
  `AgentWorkoutCopyLiveCardTests`); what Coach says about a change is string-level in `copy_workout`'s description —
  model behaviour is proven on device.
- **Starting a workout never copies one: the start card is always the plain one, and its confirm starts an empty
  workout.** → `AgentWorkoutCopyRemovalTests.testStartSession_*`.
- **A typed message carries no copy status note; with a write card in the last 10 exchanges, the one system message
  after it is the cards note, and with none nothing follows it.** →
  `AgentWorkoutCopyRemovalTests.testTypedMessage_withCardsInTheThread_carriesTheCardsNoteAfterIt`;
  `CoachCardsNoteSendTests.testTypedTurn_*`.
- **Coach is told of every card (A50): the note's words name each state rightly — a waiting card is never called
  saved — and tell Coach that a typed "yes" is not a tap; every continuation (Confirm, Allow, the re-read) carries the
  note after its signal; the note is never stored and never on screen.** → `CoachCardsNoteTextTests`,
  `CoachCardsNoteSendTests`. What Coach then says and proposes → NO GUARD in the gate (model behaviour, proven on
  device).
- **After a confirmed card the signal asks for all that remains, in one card wherever a tool takes several items —
  never one step at a time — and, when the request is done, for no text at all.** → `CoachCardsNoteSendTests.testContinuationSignal_*`;
  `AgentCopyContinuationTests.testContinuationSignal_carriesTheRemainingWorkRule`.
- **Confirm/Cancel per card; Cancel ends only its card** (C14). →
  `AgentMultiCardCarryTests.testTwoCards_cancelA_marksACancelled_leavesBPending`,
  `testConfirmByID_afterASiblingWasCancelled_writesOnlyItsOwnCard`, `testMixedOutcomes_oneConfirmedOneGone`.
- **Cancel keeps the card: a pending card becomes cancelled in its place, its sibling unchanged, nothing written, no
  request; a confirmed card stays confirmed. A cancelled card is not pending: Confirm on it writes nothing, and with
  one card cancelled and the other confirmed exactly one continuation starts.** → `CoachCardCancelTests`;
  `AgentWorkoutCopyConfirmTests.testAfterTap_cancel_marksTheCardCancelled_storesNothing_noContinuation`.
- **The cancelled card on screen: its title and text still shown, the line "Cancelled — nothing was changed." under
  them, no Confirm and no Cancel.** → UI `CoachCardsUITests.testCancelledCard_keepsTitleAndText_showsCancelledLine_noButtons`
  (`coach-26`). Its dimming → NO GUARD (the picture shows it).
- **An older identical card goes out of date at settle: same title and same summary in an EARLIER exchange only;
  two identical cards of one answer both stay pending; another summary, or a card not pending, is untouched; Confirm
  on a retired card writes nothing.** → `CoachCardOlderIdenticalTests` (through real typed turns).
- **The stuck card: a "Log this set?" card whose exercise left the library ends rejected with "That exercise no
  longer exists, so nothing was changed.", no set, no toast.** → `CoachCardStuckCardTests`.
- **A card whose confirm throws names its own action, whichever kind it is.** → `CoachCardFailureTextTests`.
- **A Start or Finish card whose save fails stays pending with its own message and nothing is stored; a second Confirm
  starts or finishes the workout once, and never ends rejected.** → `CoachCardFailureRetryTests` (a Finish card with a
  note included). A failed RIR card's undo → `WriteCommandExecutorSessionFailedSaveTests` (the same `updateSetRIR`);
  through the card itself → NO GUARD of its own.
- **Every card kind keeps its title, from one function.** → `CoachCardTitleTests`. The routine cards' two titles →
  `AgentRoutineCardProposeTests` (P12a, P16b). The sets card's title and verb →
  `AgentSetsCardProposeTests.testLogSetsCard_titleIsLogTheseSets_verbIsLogged`.
- **The routine cards: one card for a routine with its exercises, one for several exercises added to a routine; the
  texts exactly ("Create routine “{name}” with {count}" / "Add to “{routine}”: {count}", an empty line, the numbered
  labels in order; "1 exercise"); the lines after Confirm ("Created — …", "Added — …"); the refusals at the tap (a
  taken name, an exercise gone, a routine gone) and a failed save, nothing stored.** → `AgentRoutineCardProposeTests`,
  `AgentRoutineCardConfirmTests` (agent-layer "Rules for changing it"). On screen: the title, the head line and the
  numbered lines, Confirm and Cancel → UI
  `CoachCardsUITests.testRoutineCard_showsTitle_headLine_numberedLines_confirmAndCancel` (`coach-27`). The
  add-exercises card on screen, and either card's line after Confirm on screen → NO GUARD.
- **The sets card (C21): several sets of the workout in progress are one card ("Log these sets?"); one set keeps
  "Log this set?"; its text exactly (one block per variation in first-appearance order, each counted from 1, "BW",
  "+N {unit}" and " · RIR 0" in the user's unit, keys tidied); a refused call gives no card at all; the line after
  Confirm ("Logged — {count}", an empty line, the text); the refusals at the tap (the workout gone or finished, an
  exercise gone) and a failed save, no set of the card stored.** → `AgentSetsCardProposeTests`,
  `AgentSetsCardConfirmTests` (agent-layer "Rules for changing it"). On screen: the title, the two headings, the
  warm-up and RIR lines, Confirm and Cancel → UI
  `CoachCardsUITests.testSetsCard_showsTitle_twoHeadings_warmupAndRIRLines_confirmAndCancel` (`coach-28`). The line
  after Confirm on screen → NO GUARD.
- **The delete cards (C22): `delete_workout` offers ONE red card for a finished workout ("Delete this workout?",
  command `deleteSession`, payload `deleteWorkout`), `delete_workout_exercise` ONE for one variation of one ("Delete
  this exercise from the workout?", command `deleteVariation`) — or, for the workout's only exercise, the workout card
  itself with its `note`; their texts exactly (the exercise names once each in order, never cut short; "1 set"; the
  notes and recordings words, an exercise card counting only its own variation's notes; the stored day); nothing
  deleted at propose; an unknown workout, the workout in progress and a key not in that workout give no card.** →
  `AgentWorkoutDeleteProposeTests` (P26, P27, P29). **Confirm deletes what the card showed and nothing else, under the
  verb "Deleted" (never "Discarded"), with its line after Confirm exactly; Cancel deletes nothing; a set added or
  deleted since the card was made, or the workout gone, is refused with its line and nothing is deleted; the
  executor's `deleteVariation` refuses `.agent` without a token.** → `AgentWorkoutDeleteConfirmTests` (P28, P30). The
  tools' words → `AgentWorkoutDeleteToolTextTests` (P32, string-level; model behaviour is proven on device). A failed
  delete's text → `CoachCardFailureTextTests`; that it shows at the tap → NO GUARD of its own (the catch every card
  shares).
- **Which cards are red: exactly the titles beginning "Delete" or "Discard" — seven titles, "Delete this weigh-in?"
  among them.** → `CoachCardDestructiveTests` (P33).
  On screen: the red trash icon (`coachWriteDestructiveIcon`) on both delete cards and never the ordinary one, the
  ordinary icon (`coachWriteIcon`) on the "Log this set?" card and never the trash → UI
  `CoachCardsUITests.testDeleteWorkoutCard_isRed_trashIcon_permanentText_confirmAndCancel` (`coach-29`),
  `testDeleteExerciseCard_isRed_trashIcon` (`coach-30`), `testLogSetCard_ordinaryIcon_noTrash`. The red of the icon
  and of Confirm, and the cancelled red card's icon → NO GUARD (the pictures show them).
- **The weigh-in delete card: `delete_weigh_in` offers ONE red card for a stored weigh-in ("Delete this weigh-in?"),
  its two lines exactly (the weight in the user's unit, the date line with the year for another year, the short time;
  "This weigh-in will be permanently deleted. This cannot be undone."), nothing deleted at propose, and its line after
  Confirm exactly ("Deleted — weigh-in: …"); a weigh-in not stored gives no card and "That weigh-in no longer exists, so
  nothing was changed."; Confirm deletes that weigh-in and no other, under "Deleted"; a weigh-in deleted since the card
  is refused with that line; a failed save leaves the card pending with the toast "Couldn't delete the weigh-in
  — please try again".** → `AgentWeighInDeleteTests` (P29, P30, P31; agent-layer "Rules for changing it"). On screen: the title, the
  two lines, the red trash icon and no ordinary icon, Confirm and Cancel → UI
  `CoachWeighInDeleteCardUITests.testDeleteWeighInCard_isRed_trashIcon_twoLines_confirmAndCancel` (`coach-32`). The
  line after Confirm on screen → NO GUARD.
- **The confirmed line.** → `AgentConfirmedRowTests`.
- **The one-card copy on screen: the title "Copy this workout?"; the card's text with its "Copy of …" line, a "→"
  line, a "— left out" line and the note line; after Confirm the line "Copied — …" with the list under it and no
  saved-as line, in the unit the card was built in.** → `AgentWorkoutCopyScreenTests` (the line after Confirm; the
  UI-test state's card built by the real plan and words); UI
  `testCopyCard_pending_showsTitleChangeLeftOutAndNote` (coach-24), `testCopyCard_afterConfirm_showsCopiedLineWithTheList`
  (coach-25).
- **A workout's start time reads local and readable — on the "already active" card and in Coach's active-workout
  block, through one helper.** → `StartTimeLabelTests`; `ActiveSessionContextTests.testFormatter_activeSession_exactBlock`.
- **A card with no date never changes a finished workout: one confirmed after its workout finished, or a `log_set`
  whose workout was deleted, gives a rejected card, never a pending one.** → `AgentFinishedWorkoutGuardTests`.
- **A finished workout's set card names its date, before and after the tap; the only set of a variation is never
  deleted by `delete_set`, whose line names the exercise delete ("Ask Coach to delete the exercise instead.").** →
  `AgentPastWorkoutSetCardsTests`; `AgentPastWorkoutWordsTests` (the words); `AgentWorkoutDeleteOnlySetTests` (P31).
- **The finish and discard cards and a finished workout's card name the workout's stored day, never the day of its
  `startedAt`.** → `AgentFinishSessionTests.testFinishSummary_showsFormattedDateAndSetCount`,
  `AgentDiscardSessionTests.testDiscard_summary_namesCountAndIrreversibility`;
  `AgentFinishedWorkoutGuardTests.testSetTools_propose_setInFinishedWorkout_datedCards_onlySetNotDeleted`,
  `testLogSet_propose_finishedWorkout_variationInWorkout_datedCard`. The copy card's source date → the one-card
  copy's suites (`AgentWorkoutCopyWordsCardTests`).
- **A set is added to a finished workout only for a variation already in it, with a dated card; a refused add and a
  waiting add whose variation lost every set give the add line.** → `AgentPastWorkoutAddSetTests`.
- **Focus resigns on send and re-focuses on a cap block.** → NO GUARD (device-verified 2026-09-18). An empty stop
  keeps the keyboard down → UI `testStoppedEmpty_twoLinesAndDebugLine_questionBack_keyboardDown`. A user's stop keeps
  the keyboard down → UI `testStoppedBeforeAnswer_questionBack_keyboardDown`.
- **Starter copy is displayed copy (no unit).** → NO GUARD (ui-reviewer checks it).
- **Coach is unreachable from the logger** (C5). → NO GUARD.
- **No microphone, no attachments** (C10, C11). → NO GUARD.
- **UI tests address tabs by label.** → NO GUARD (convention).
- **`CoachUITestState` is inert without its argument.** → `CoachShellTests.testUITestState_isNilWithoutALaunchArgument`.
- **Screenshots of Coach's states.** → `CoachScreenshotTests` in verify-fitlog's UI step; ui-reviewer checks drift.

## Known issues

- The Coach tab TITLE is not accent-tinted (the icon is; SwiftUI offers no per-item title colour). → roadmap: (az), closed 2026-12-31, see `docs/archive/roadmap-closed.md`
- The error line is not kept when Coach is reopened. → roadmap: (m)
- Cards and confirmed lines vanish on relaunch, so a reopened conversation shows no record of what was approved,
  and Coach is no longer told of those cards (the cards note, A50, holds only the cards the app still has).
  → roadmap: (ba)
- A live one-tap ACT starter is deferred. → roadmap: (bb), closed 2026-12-31, see `docs/archive/roadmap-closed.md`
- The model's narration prose around a card is not suppressed. → roadmap: (bc)
- Copy-time overrides. → done (2026-12-28), see `docs/archive/roadmap-closed.md`, "DEFERRED — Copy-time overrides (Fix 2)"
- Stale code and test comments (`CoachModel.swift:23–24, 98–101, 135–137`; `StreamingTapProvider.swift:10`;
  `CoachView.swift`'s input-focus comment; `CoachScreenshotTests.swift:29–36, 397–400`) and the redundant
  `-uitestClearAgentTurns`. → roadmap: (bd), closed 2026-12-31, see `docs/archive/roadmap-closed.md`
- Missing tests: the markdown switch on settle, a cancel's partial text, input focus, the "Saved to Coach Memory"
  line. → roadmap: (be)
- Lock labels in code (L1–L19, "LOCKED #12", "LOCKED #13") that the mapping table below bridges. → roadmap: (at), closed 2026-12-31, see `docs/archive/roadmap-closed.md`

## History

The original doc, verbatim and not authoritative: `docs/archive/features/coach-2026-10-05.md` — including its
changelog, the as-built narrative and the golden-set candidate turns. The why behind every decision above is in
`docs/decisions.md`. No changelog and no build-by-build narrative here.

### Mapping table — old labels to new homes

"CB" = a Current behaviour section of this doc; "A…" = `docs/features/agent-layer.md`.

| Old label | New home |
| --- | --- |
| #1 (L1) | C1 |
| #2 (L2) | C2 |
| #3 (L3) | C3 |
| #4 (L4) | C4 |
| #5 (L5) | C5 |
| #6 (L8) | C7 |
| #7 (L15) | C12 |
| #8 (L16) | C8 |
| #9 (L17) | C9 |
| #10 (L18) | C10 |
| #11 (L19) | C11 |
| #12 | C17 |
| #13 (and its Slice 3 amendment) | C18 |
| L6 | retired — fulfilled (the other tabs were unchanged through 5.2) |
| L7 | first half retired — fulfilled (the note-analysis card moved into Coach, then was removed); "metric #5 stays" → `docs/features/analytics.md` AN25; last clause → C6 |
| L9 | A12 |
| L10 | A13 |
| L11 | A14 |
| L12 | A15 |
| L13 | C16 |
| L14 | C13 |
| L20 | retired — fulfilled (the window and result cap shipped; now A13 and agent-layer "The loop") |
| CU1 | C14 |
| CU3 | C15 |
| Faithful-only copying | C19 |
| L7's last clause | C6 |
| "Consent (L15)" | broken label — the consent gate is A10; the prompt's wording is CB "The consent prompt" |
| S3, S4 | A18, A19 |
| S5 | A20 (superseded by A22) |
| S6 | A21 |
| P1, P2, P3 | A23, A24, A25 |
| D1–D10 (the 5.3c continuation and copy design labels, never locks; D3, D5 and D6 were each used for two things) | D1: the trigger (a successful confirm, nothing pending) · D2: routed through the loop · D3: the outcome signal with no fabricated user turn (D3b–D3d), AND the copy pointer advancing on a confirmed set · D5: the continuation cap, AND the finish step after the last set (the ledger clears on finish) · D6: the confirm-only trigger, AND the exact next target · D7: the ledger built on the copy-start confirm · D9: the un-copyable set and its Skip · D10: a cancel clears the ledger · D4, D8: unused. Mechanics → agent-layer "Continuations and copy machinery"; what the user sees → C18 and CB "Continuations as the user sees them" / "The copy flow from the user's side" |
| D1, D2, D4 (the Slice 3 labels) | D1: the copy status note · D2: extras logged outside the copy · D4: one pending-card rule. → C18, C19; agent-layer "Continuations and copy machinery" |
| Agent-layer component #10 (the agent surface) | this doc |
| "the Changelog" | History (the archive) |
