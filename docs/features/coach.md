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
  context window and its visibility predicate, the tools, write safety and validation, the continuation and copy
  MACHINERY (ledger, signals, copy-target validation, status note), the memory marker's parsing, the turn log and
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
  Confirm/Cancel pair. WHY: explaining the UI steps is not an action. It holds today because blocked refusals
  never reach Coach as cards or tool results — agent-layer's known issue (ak). (formerly CU3) · decisions.md:
  2026-08-31 — Confirm UX LOCKED: in-chat tap buttons
- **C16 — Coach may only PROPOSE a memory, which the user confirms on the "Remember this?" card** (Remember / No
  thanks). A memory is never written silently; only the Settings memory list writes a memory directly. WHY: a
  stored fact shapes every later answer, so the user sees it before it persists. (formerly L13; amended
  2026-10-05, original in the archive) · decisions.md: 2026-08-19 — Phase 5.2 agent-first shell DESIGN GATE:
  LOCKED; 2026-08-24 — Phase 5.2 Build 9b: the memory proposal card (L13) — a model marker, Swift renders the card

### Errors

- **C17 — Coach never shows raw provider or network text.** Every failure shows its category's approved line
  (`AgentFailureCopy`); the technical detail stays in the turn record. WHY: on device an out-of-credit account put
  the provider's raw JSON error on screen. (formerly #12) · decisions.md: 2026-10-04 — Coach never shows raw
  provider text: failures are classified, retried correctly, and shown in plain language (Slice 1, Coach error
  experience)

### The copy flow

- **C18 — A copy advances only on its target; a paused copy resumes through "Continue copy".** A copy advances only
  when the card for its next set is confirmed; any other confirmed set is saved and the copy stays put. A
  paused copy shows "Copy paused." with a Continue copy button, which hands Coach the exact next target (or the
  finish step). When the next set can't be copied, "Skip this set" moves past it — the only way the copy advances
  without a matching confirm. While a copy is active, every typed message carries a copy status note (never
  saved), and "Copy paused." and both buttons are derived from state, so they survive a typed message; only Skip
  this set shows when the next set can't be copied. WHY: a typed "continue" once let a copy log a wrong set and
  skip the right one. (formerly #13 and its Slice 3 amendment) · decisions.md: 2026-10-04 — A paused copy resumes
  with a button and can never skip its target (Slice 2); 2026-10-04 — Coach always knows where a copy stands
  (Slice 3) (Amended 2026-10-06, operator-approved; original in docs/decisions.md.)
- **C19 — Copies are faithful.** A copy reproduces each source set exactly; changing a source set as it is copied
  is not supported; an extra set the user asks for is logged as an extra, outside the copy. Coach says plainly
  that a copy is exact, and never agrees to a change in the copy or claims one was made. Coach may say that the
  set can be changed once the copied workout is finished. WHY: on device Coach agreed to a change it could not
  make, then claimed it. (formerly faithful-only copying, held in agent-layer.md) · decisions.md: 2026-09-24 —
  Copy-override trust guard, and the finished-session immutability limitation it exposed; 2026-10-04 — Coach
  always knows where a copy stands (Slice 3); 2026-12-01 — Coach edits a finished workout: a card that names the
  workout's date (Amended 2026-12-01, operator-approved; original kept below.)
  Original, verbatim: “Coach says plainly that a copy is exact, and never agrees to a change, claims one was
  made, or offers to make it after the copy finishes.”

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
- Files: `Agent/CoachModel.swift`, `Agent/StreamingTapProvider.swift`, `Views/MarkdownText.swift`,
  `Views/CoachView.swift`.

### Sending, stopping and input focus

- `sendButtonState` is `disabled` (empty or whitespace-only field), `send` (text entered) or `stop` (a turn
  running). Tapping stop cancels the turn; the loop records it `cancelled` with any partial text.
- `model.input` is the only copy of the field's text. `startTurn` empties it at once. The view resigns the
  keyboard when a turn starts, so it never sits over a streaming answer; this fixed, on device, a symptom where
  typed text stayed in the field after send (device-verified 2026-09-18).
- A cap-blocked send restores the question and re-focuses the field; settle restores `input` before it sets the
  phase, which is what the view keys on. A failed turn restores its question but does not re-focus (the
  keyboard would cover the error line).
- Files: `Agent/CoachModel.swift`, `Views/CoachView.swift`.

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
- Files: `Agent/CoachModel.swift`, `Agent/CoachModelHealthStarter.swift`.

### The consent prompt

- The first send without workout consent shows, inline, "Send workout data to AI?", one sentence that names the
  chosen provider, and **Not now** and **Allow**. The sentence comes from `AgentConsentPrompt.sentence(for:)`, for
  the provider chosen when the prompt shows: with OpenAI, "To answer, Coach sends your logged sets, notes, and dates
  to the OpenAI API. Nothing is sent until you allow it."; with Anthropic, "To answer, Coach sends your logged sets,
  notes, and dates to Anthropic's Claude API. Nothing is sent until you allow it." When nothing was chosen, and in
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
  `Views/CoachView.swift`, `Agent/AgentConsent.swift`.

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
- The screen shows every exchange, while the model receives only the last 10: the window is a cost bound, not a
  reason to hide the user's own conversation. Turns pruned by retention (agent-layer A44) leave the thread.
- A `ScrollViewReader` keeps the newest content in view on open and on every thread, answer or phase change.
- Files: `Agent/CoachModel.swift`, `Views/CoachView.swift`; the re-read line: `Agent/CoachModelHealthRecheck.swift`,
  `Views/CoachHealthRecheckLine.swift`.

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
  value (never `rollback()`), logs, and toasts "Couldn't save — please try again". An injected UI-test exchange has
  no row, so a tap there toasts.
- File: `Agent/CoachModel.swift`, `Views/CoachView.swift`.

### The memory card

- When the model offers a durable fact (the marker, parsed by agent-layer), a "Remember this?" card shows the fact
  under the settled answer, with **Remember** and **No thanks**.
- Remember writes the fact as `confirmedProposal` memory and only then shows "Saved to Coach Memory"; No thanks
  writes nothing. A failed write toasts and leaves the card up. The text is not editable here.
- The card is detected only on settle, from the COMPLETE answer: one proposal per answer, and a malformed or
  truncated marker produces no card. While streaming, the marker is stripped from the displayed text.
- The offer is transient: it exists only on the live settle, so reopening Coach never brings it back.
- No card on an answer whose turn read Health — called `get_readiness` or `get_readiness_history` (agent-layer A49,
  "Memory"): the marker is still hidden, but nothing is offered, so no Health figure can reach Coach Memory.
- Files: `Views/CoachView.swift`, `Agent/CoachModel.swift`.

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
  in the thread with the partial answer.
- A failed copy continuation shows its error first, then "Copy paused." and the copy buttons.
- conversationTooLong points to Settings → Coach → Clear Conversation because Coach has no new-conversation control
  (C7).
- The classifier is agent-layer "Failures"; the retry rules are agent-layer "The loop" (its Retries part).
- Files: `Agent/AgentFailure.swift`, `Agent/CoachModel.swift`, `Views/CoachView.swift`.

### Confirmation cards

A write the model proposes appears as a card under the settled answer: a title, a Swift-built summary in the user's
unit, and **Confirm** / **Cancel**. Several cards in one turn are independent; Cancel removes only its card. Every
line below is displayed copy, owned here; the summaries and refusal lines are built in `ConfirmedAgentWrite` (and
`WriteToolExecutor` for a fresh start), the name-rule lines in `RoutineNameRule` / `CustomExerciseNameRule`, the
variation lines in `VariationKeyValidator`, and the custom-exercise checks in `CustomExerciseCreateValidator`.
`<label>` is the exercise and its variation (`VariationFormatting.entryLabel`, e.g. "Pull-up · Wide · Overhand");
`<date>` of a workout's card (copy-start, finish, discard, a finished workout's card) is the app's date line of the
workout's STORED DAY (`SessionFormatting.dateLabel(for:)` of `WorkoutDay`, e.g. "Mon · Sep 14" — the stored
`dayKey`, never the day of `startedAt`); in "Start workout for today (<date>)" it is the phone's day of now; `<set>`
is the app's set notation with its unit token.

**Titles** (`confirmTitle`): "Log this set?" · "Update this set's RIR?" · "Update this set?" · "Delete this set?" ·
"Start a workout?" · "Finish this workout?" · "Discard this workout?" · "Save this note?" · "Clear this note?" ·
"Log this weigh-in?" · "Create this routine?" · "Rename this routine?" · "Delete this routine?" · "Reorder
routines?" · "Add this exercise?" · "Remove this exercise?" · "Reorder entries?" · "Create this exercise?" ·
"Rename this exercise?" · "Update exercise defaults?" · "Change these variations?" · "Change the load type?" ·
"Delete this exercise?" · "Archive this exercise?" · "Unarchive this exercise?" · "Copy this workout?" (the
one-card copy, `copy_workout`)

**Summaries:**
- log a set: "Log <label>: <load> × <reps>", then " · warmup" for a warm-up and " · RIR <n>" when RIR is given
  (RIR 0 is shown; no RIR is omitted).
- change RIR: "<label>: <set>[ · warmup] · RIR <old> → <new>", or "… · RIR <old> → cleared", "… · Set RIR to <n>",
  "… · Clear RIR".
- edit a set: "Edit <label>: <old set> → <new set>" (only "<set>" when the notation is unchanged), plus " · now
  <kind>" when the set kind changes.
- delete a set: "Delete <label>: <set>[ · warmup][ · RIR n] · set <position>".
- start: "Start workout for today (<date>)".
- copy-start: "Copy of <date> — <n> × <label>[ warmup], …" (the source's sets, grouped); "Copy of <date> — no sets
  to copy" when the source has no sets; "Copy of an earlier workout" when the source is missing — never a
  fresh-start card. The source's note is appended as ". Note: <note>".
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
- save a note: "<label>: “<text>”"; clear a note: "<label>: remove this note", or "<label>: clear the note text · the
  voice recording will be kept" when the note has a recording.
- weigh-in: "Add weigh-in: <weight> · now", plus a second line "This looks unusually low — are you sure?" (under
  20 kg) or "This looks unusually high — are you sure?" (over 120 kg).
- routines: "Create routine “<name>”" · "Rename “<old>” → “<new>”" · "Delete routine “<name>” and its <n>
  entr(y/ies). This cannot be undone." · "New order: 1. <name>  2. <name> …" · "Add to “<routine>”: <label>" ·
  "Remove <label> from “<routine>”" · "New order: 1. <label>  2. <label> …".
- custom exercises: "Create exercise “<name>” (<load kind>)", plus " · Variations: <Label> (<a>/<b>), …", plus — only
  when an increment or a rest was given — " · +<increment>, <n> s rest" with both resulting values · "Rename
  “<old>” → “<new>”" · "Set “<name>” defaults: +<increment>, <n> s rest" — ALWAYS both resulting values, the new one
  and the one kept (e.g. "Set “Cable Row” defaults: +5 lbs, 90 s rest"); `<increment>` is the user's unit, formatted
  as the custom-exercise screen shows it (`UnitConversion.formatWeight`) · "Set “<name>” variations: <Label> (<a>/<b>),
  …", or "Clear all variations on “<name>”" · "Change “<name>” load type: <old> → <new>" · "This permanently
  deletes “<name>”. No sets use it, so no history is affected." · "Hides “<name>” from the picker; your history is
  kept." · "“<name>” will appear in the picker again."

**A copy card's place:** a pending `log_set` card tied to the active copy (see "The copy flow from the user's
side") shows its place as its own line under the summary — "Set <N> of <M>", where N is its source set's 1-based
position and M the source's own set count, un-copyable and skipped sets included (`CoachModel.copySetLine`). The
line is not part of the summary, the confirmed line or anything sent to Coach; an untied card has none.

**After the tap:**
- written → a confirmed line, "<verb> — <summary>", joined by the spaced em dash, with a duplicated leading
  imperative stripped ("Logged — Dip: BW × 7 · warmup", not "Logged — Log …"). The line has no line limit; it wraps
  at the container width.
- a one-card copy written → its own confirmed line, in the same look (`AgentWorkoutCopyScreen.confirmedLine`, the
  words' `confirmedText`): "Copied — {date} — {count} · {minutes} min" (the head line without its "Copy of "), an
  empty line, then the card's blocks, its note line and its "Not copied" lines exactly as the card showed them, in
  the unit the card was built in; never the saved-as line. The card's summary itself is unchanged.
- the target set gone → "That set no longer exists — nothing was changed."
- refused → a rejected card with one of these lines:
  - sets: "That workout has finished, so nothing was changed." (a card with no date, offered while its workout
    was in progress and confirmed after it finished) · "That workout no longer exists, so nothing was changed." (a
    `log_set` whose workout vanished, a finished workout's dated add card included) · "That is the only <label> set
    in that workout, so nothing was changed. You can delete the exercise in History." (a finished workout's delete
    card whose variation has only that set left — the other was deleted in History while the card waited) · "That
    workout has no <label> set, so nothing was changed. A set can only be added to an exercise already in that
    workout." (a finished workout's add card whose variation has no set left — every one was deleted in History
    while the card waited) · "This set is <mode>; I can't change its load type here." · "This set has no
    kilogram load; I can't set a weight on it here." · a variation line (below).
  - sessions: "A workout is already active (started <start time>)." — `<start time>` is the user's LOCAL start time
    (`SessionFormatting.startTimeLabel`): the time of day when it was today ("started 6:42 PM"), or the date in
    `<date>`'s style plus the time for an earlier day ("started Mon · Oct 5 · 6:42 PM"), following the device's
    12/24-hour setting · "That workout is no longer available." ·
    "That workout is already finished."
  - notes: "That workout is no longer available." · "There is no note to clear." · "You have more than one <name>
    variation logged in this workout — which one? <label>, <label>" · "No <name> is logged in this workout yet —
    log a set first, then I can add the note."
  - copy: "This card is out of date — nothing was changed." (a copy card whose set the copy has passed, or whose
    copy has ended or been replaced — retired in the thread, or refused at the tap).
  - a one-card copy, at the tap: "This card is out of date — nothing was changed." (a card made on another day, a
    card with a set whose exercise is no longer in the library or whose variation is no longer valid, and a pending
    copy card put out of date by a newer copy card or a confirmed copy — it stays in the thread with no buttons) ·
    "A workout is already active (started <start time>)." (a workout is in progress at the tap). A failed save
    toasts "Couldn't save — please try again" and leaves the card pending; nothing is stored.
  - weigh-in: "That isn't a weight I can log."
  - routines: "That routine is no longer available." · "That routine entry is no longer available." · "A routine
    needs a name." · "I can only reorder the routines you already have — the new order must list each routine
    exactly once." · "I can only reorder this routine's own entries — the new order must list each of its entries
    exactly once." · "A routine called “<name>” already exists. Coach can add exercises to it instead of creating
    another." · "A routine called “<name>” already exists. Choose a different name, or Coach can add exercises to
    that routine instead."
  - custom exercises: "That custom exercise is no longer available." · "An exercise needs a name." · "“<kind>” isn't
    a valid load type — use one of: external, externalAdded, stack, band." · "That isn't a valid load type — use one
    of: external, externalAdded, stack, band." · "Variation <n> has a name but no options — give it at least one
    option, or remove it." · the defaults, outside the custom-exercise screen's ranges: "The weight increment must be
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
- A save that throws for any other reason toasts "Couldn't save — please try again" and leaves the card pending.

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
"Logged — <date> — <label>: <load> × <reps>" (`CoachView`'s confirmed note passes the proposal's date to
`AgentPastWorkoutWords.confirmedLine`); with no date the line is exactly the confirmed line above. A dated card
whose set is gone at the tap reads "That set no longer exists — nothing was changed."; a dated add card whose
workout is gone reads "That workout no longer exists, so nothing was changed."; a failed save toasts "Couldn't save
— please try again" and leaves it pending. During a copy, a card for a finished workout is offered only when the
user asked for it in their own words (a typed message): it is never a copy card — no "Set <N> of <M>" line — and
never moves the copy, even when it equals the copy's next set. On a turn Coach takes on its own during a copy (a
continuation, or Continue copy) no card for a finished workout is offered: the copy stays where it is and pauses
as usual, with no new text.
**The only set of a variation** in a finished workout is never deleted through Coach: no card is offered, and Coach
relays "That is the only <label> set in that workout, so nothing was changed. You can delete the exercise in
History." (the same line rejects a waiting delete card whose other set went meanwhile — above). **A set is added
only to a variation already in that workout:** for any other variation no card is offered, and Coach relays "That
workout has no <label> set, so nothing was changed. A set can only be added to an exercise already in that
workout." (the same line rejects a waiting add card whose variation lost every set meanwhile — above). The words are
`AgentPastWorkoutWords`.

**An empty workout's finish** offers two cards — finish anyway and discard — and Coach relays "This workout is
empty — nothing was logged. Finish it anyway, or discard it?"

A corrected copy card shows silently: the correction note is never rendered. Cards and confirmed lines are
transient: they are never stored, so a relaunched Coach shows none (known issue).

Files: `Views/CoachView.swift`, `Agent/CoachModel.swift`, `Agent/ConfirmedAgentWrite.swift`,
`Agent/WriteToolExecutor.swift`, `Agent/AgentPastWorkoutWords.swift`, `Agent/AgentPastWorkoutAdds.swift`,
`Agent/AgentWorkoutCopyWords.swift`, `Agent/AgentWorkoutCopyRefusal.swift`, `Agent/AgentWorkoutCopyScreen.swift`,
`Agent/VariationKeyValidator.swift`,
`Agent/CustomExerciseCreateValidator.swift`, `Utilities/RoutineNameRule.swift`, `Utilities/CustomExerciseNameRule.swift`.

### Continuations as the user sees them

- After the user confirms a card, Coach may propose the next step on its own — or say the task is done — with no
  nudge. It never acts without a tap: the next step is another card (agent-layer A11).
- It fires only when no card is pending in the LATEST exchange; a stale card on an older exchange does not block
  it. Cancel, a gone card and a rejected card never continue.
- A continuation keeps running if Coach is closed (C9). The mechanics are agent-layer "Continuations and copy
  machinery".
- File: `Agent/CoachModel.swift`.

### The copy flow from the user's side

- To copy, the user asks in plain language; Coach reads the source and proposes a copy-start card naming what it
  will reproduce. After it is confirmed, Coach proposes one set at a time, each its own card.
- The copy moves on only when the card for its next set is confirmed (C18); an extra the user asks for is saved
  outside the copy (C19).
- When the user asks to change a source set as it is copied, Coach says plainly that the copy reproduces each
  source set exactly and that change can't be part of it; it never agrees to the change or claims it was made. It
  may add that the set can be changed once the copied workout is finished, and it makes that change only then,
  through a card that names the workout's date ("Confirmation cards") — never during the copy (C19). The words are
  the copy guard in every copy signal and `start_session`'s description (agent-layer "Continuations and copy
  machinery").
- A card that changes a finished workout (it names the workout's date) never comes from a turn Coach takes on its
  own during the copy; the user can still ask for one in a typed message, and it never moves the copy ("Confirmation
  cards").
- Each copy card stands for one source set and says which — "Set 2 of 7". A card Coach proposes on its own during
  the copy is that set's card; on a typed turn, a set that exactly matches the copy's next set is its card, and
  anything else is an extra (with no "Set N of M" line).
- A source set has one live card at a time. When Coach offers the same set again (a typed "continue", Continue
  copy, or the continuation after an extra), the older card stays in the thread but reads "This card is out of
  date — nothing was changed." with no buttons. The same happens to a waiting card once its set is logged or
  skipped, or once the copy ends or a new copy starts; a card offered for a set that was logged while Coach was
  still answering arrives already out of date. A source set is therefore logged at most once by the copy.
- When the copy is paused (active, nothing running, no card pending in the latest exchange), "Copy paused." shows
  with **Continue copy** — or, when the next set can't be copied (a stack or band load, an exercise gone, a
  variation no longer valid), **Skip this set** alone. A tap re-checks its visibility, so a double tap starts one
  run.
- A typed "continue" is an ordinary message; the status note it carries tells Coach exactly where the copy stands.
- At an un-copyable set, Coach says plainly that the set can't be copied and points to Skip this set; it proposes
  finishing only if the user asks to stop.
- The copy ends when a finish or discard card is confirmed, or any card is cancelled — and, quietly, when its
  workout is finished or discarded anywhere else, including on the screens: the next time Coach opens (or the
  user sends, taps Continue copy or Skip this set, or a turn settles), "Copy paused." and the buttons are gone,
  any card still waiting for the copy reads out of date, and nothing from the old copy can reach a later
  workout. No message is shown (operator decision 2026-10-06). After the last set Coach
  proposes the finish, stating how many sets were logged and skipped.
- The ledger, signals and validation are agent-layer "Continuations and copy machinery".
- Files: `Agent/CoachModel.swift`, `Views/CoachView.swift`.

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
  runs) or a text answer; once the queue is empty, a short fixed answer.
- Every `-uitest…` launch empties the store first (`UITestSeed`), so tests are order-independent.
  (`-uitestClearAgentTurns` is now redundant.)
- An injected UI-test state must be seeded as a thread entry: a bare `answer` renders a blank body.
- An injected exchange has no `AgentTurn`, so screenshot ratings are seeded on turn rows
  (`-uitestSeedCoachRatings`).
- UI tests address tabs by label, never by index.
- `-uitestCoachCopyCard` (with `-uitestSeedHistory`): one one-card copy card for the newest finished workout, built
  by the real plan and words (`copy_workout`'s handler; 65 minutes, the note kept, the set at orderIndex 2 to RIR 0,
  the last set left out) — `Agent/CoachUITestStateCopyCard.swift`.
- Files: `Agent/CoachComposition.swift`, `Agent/CoachUITestState.swift`, `Agent/CoachUITestStateCopyCard.swift`,
  `Utilities/UITestSeed.swift`,
  `FitLogUITests/CoachScreenshotTests.swift`; screenshots in `screenshots/coach/` and `screenshots/coach-*`.

## Rules for changing it

Each invariant and its guard. "NO GUARD" means nothing fails if it breaks.

- **The cover never switches the tab** (C1). → `CoachShellTests.testSelectingCoach_presentsCover_andLeavesSelectedTabUnchanged`;
  UI `testCoachSlotPresentsCover_andDoesNotSwitchTabs`.
- **The same model on reopen; a turn survives with no view** (C9). →
  `CoachTurnTests.testShellReturnsTheSameCoachModel_soReopeningReattaches`, `testTurnSurvivesWithNoViewAtAll_andCompletes`.
- **Send/stop has three states** (C8). → `CoachShellTests.testSendButton_*`; UI `testRunning`.
- **Stop records a cancelled turn.** → `CoachTurnTests.testStopCancelsARunningTurn`. Partial text kept → NO GUARD.
- **Three live starter groups, no ACT; a tap fills the field** (C12). →
  `CoachShellTests.testStarterGroups_areAllLive_andThereIsNoInertACTGroup`, `testTappingAStarter_fillsTheFieldWithItsPrompt`.
  The empty state → `testEmptyStateShows_onlyWhenIdleAndNothingTyped` (its empty-thread clause → NO GUARD).
- **The Health starter: last in ASK only while Apple Health is connected; never in the catalogue, ANALYSE or
  PLAN; a tap fills the field with exactly its prompt.** → `CoachHealthStarterTests`; UI
  `CoachHealthStarterUITests` (`coach-23`).
- **Plain while running, markdown on settle.** → NO GUARD. Tables → `MarkdownRenderingTests`; UI `testWideTableWraps`.
- **Scrollback exceeds the window, oldest first.** → `CoachTurnTests.testThreadShowsMoreThanTheModelReceives`,
  `testThreadRendersOldestFirst`. Scroll anchoring → NO GUARD.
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
  `CoachProposalTests`, `testProposal_doesNotSurviveReopen_whenUnactioned`. The "Saved to Coach Memory" line → NO UI GUARD.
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
- **A failed copy continuation shows the error, then the paused line.** → `AgentCopyContinuationTests.testCopy_failedContinuation_*`.
- **The copy advances only when the card for its next set is confirmed; Skip moves one; the buttons are derived; a
  double tap is one run** (C18). → `AgentCopyResumeTests` (`testButton_doubleTap_startsOnlyOneContinuation`,
  `testSkip_doubleTap_skipsOnlyOneSet`, `testContinueCopy_hiddenAtAnUncopyableSet_skipShowsAlone`,
  `testOnePendingRule_*`, `testStatusNote_*`, `testButtons_aStaleExtraCardOnAnOlderExchange_doesNotHideThem`); UI
  `testCopyPaused_showsLineAndContinueCopyButton`. The Skip button in the UI → NO GUARD.
- **A source set is logged at most once by the copy: one live card per set; an older card for it is retired with
  the out-of-date line, never cancelled** (C18). → `AgentCopyTieTests`
  (`testDuplicate_extraFirst_theSetIsLoggedOnce_theOldCardIsOutOfDate`, `testDuplicate_oldCardFirst_*`,
  `testTypedContinue_reOfferingAWaitingSet_retiresTheOlderCard`,
  `testIdenticalConsecutiveSets_staleCardRefused_theCopyNeverDrifts`, `testMidRun_*`,
  `testConfirm_aTiedCardOfACopyThatIsNotCurrent_isRefused_noWrite`); `AgentCopyResumeTests`
  `testButtons_aReOfferedSetRetiresTheOlderCard_andTheButtonsShow`; UI `testCopySetCard_retiredCardAndSetNumber`.
- **A copy card's waiting cards are retired when the copy ends or is replaced** (cancel, a confirmed finish or
  discard, a new copy). → `AgentCopyTieTests` `testCancel_retiresPendingTiedCards`,
  `testConfirmedFinish_retiresPendingTiedCards`, `testConfirmedDiscard_retiresPendingTiedCards`,
  `testNewCopy_retiresTheOldCopysPendingCards`.
- **A copy ends when its workout ends anywhere — on the screens too — and an active workout's copy is never
  ended.** → `AgentCopyEndsWithWorkoutTests` (a screen finish or discard, a new workout on Today or through Coach,
  a waiting card, a typed message, a non-copy confirm, a straddling run, and the active-workout regression at every
  call site).
- **An untied card (an extra) is saved but never advances the copy.** → `AgentCopyTieTests`
  `testUntiedCard_neverAdvancesThePointer`; `AgentCopyResumeTests`
  `testConfirm_nonMatchingUserTurnSet_isSaved_pointerStays_andTheSameTargetIsReProposed`.
- **Typed-turn cards are never corrected** (C19). → `AgentCopyValidationTests.testUserDrivenLogDuringCopy_untouched`.
- **"Set N of M": 1-based N, M = the source's set count (un-copyable and skipped included), only on a pending tied
  card.** → `AgentCopyTieTests` `testSetLine_tiedCard_namesItsPlace_countingUncopyableSets`,
  `testSetLine_absentOnAnUntiedExtra`; UI `testCopySetCard_retiredCardAndSetNumber` (coach-16).
- **Copies are faithful** (C19). → the ledger takes no override input (`AgentCopyLedgerTests`); the honesty wording
  is string-level only (`AgentCopyContinuationTests` `testStartSessionDescription_*`,
  `testCopySignal_statesChangingASourceSetUnsupported_extrasLoggedOutsideTheCopy`) — model behaviour is proven on
  device.
- **During a copy Coach never agrees to a change or claims one; it may say the set can be changed once the copied
  workout is finished, and makes the change only then** (C19): neither the copy signal of a running copy nor
  `start_session`'s description says "a finished workout can't be edited" or "do NOT offer"; the signal keeps "never
  during the copy". → `AgentPastWorkoutCopyInstructionsTests` (string-level only; model behaviour is proven on
  device).
- **Confirm/Cancel per card; Cancel removes only its card** (C14). →
  `AgentMultiCardCarryTests.testTwoCards_cancelA_removesA_leavesB`, `testMixedOutcomes_oneConfirmedOneGone`.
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
  deleted through Coach.** → `AgentPastWorkoutSetCardsTests`; `AgentPastWorkoutWordsTests` (the words).
- **The finish, discard and copy cards, a finished workout's card and the copy status note name the workout's stored
  day, never the day of its `startedAt`.** → `AgentFinishSessionTests.testFinishSummary_showsFormattedDateAndSetCount`,
  `AgentDiscardSessionTests.testDiscard_summary_namesCountAndIrreversibility`,
  `AgentConfirmCardDetailTests.testCopyStart_namesDateGroupsWarmupWorkingAndNote`;
  `AgentFinishedWorkoutGuardTests.testSetTools_propose_setInFinishedWorkout_datedCards_onlySetNotDeleted`,
  `testLogSet_propose_finishedWorkout_variationInWorkout_datedCard`;
  `AgentCardStoredDayTests.testCopyStatusNote_namesTheSourcesStoredDay`.
- **A set is added to a finished workout only for a variation already in it, with a dated card; a refused add and a
  waiting add whose variation lost every set give the add line; a dated card is never a copy card, and none is
  offered on a copy continuation turn.** → `AgentPastWorkoutAddSetTests`; `AgentPastWorkoutAddDuringCopyTests`;
  `AgentPastWorkoutCopyTurnTests`.
- **Focus resigns on send and re-focuses on a cap block.** → NO GUARD (device-verified 2026-09-18).
- **Starter copy is displayed copy (no unit).** → NO GUARD (ui-reviewer checks it).
- **Coach is unreachable from the logger** (C5). → NO GUARD.
- **No microphone, no attachments** (C10, C11). → NO GUARD.
- **UI tests address tabs by label.** → NO GUARD (convention).
- **`CoachUITestState` is inert without its argument.** → `CoachShellTests.testUITestState_isNilWithoutALaunchArgument`.
- **Screenshots of Coach's states.** → `CoachScreenshotTests` in verify-fitlog's UI step; ui-reviewer checks drift.

## Known issues

- The Coach tab TITLE is not accent-tinted (the icon is; SwiftUI offers no per-item title colour). → roadmap: (az)
- The error line is not kept when Coach is reopened. → roadmap: (m)
- Cards and confirmed lines vanish on relaunch, so a reopened conversation shows no record of what was approved.
  → roadmap: (ba)
- A cancelled card leaves no row. → roadmap: NEXT sequence, "the cancelled-row summary"
- Discard and delete cards have no destructive styling. → roadmap: "the destructive-red discard card"
- A live one-tap ACT starter is deferred. → roadmap: (bb)
- The model's narration prose around a card is not suppressed. → roadmap: (bc)
- Accepted residual, not an issue (operator decision, 2026-10-06): on a typed turn during a copy, a request for an
  "extra" set that exactly matches the copy's next set is tied to that set and counted as it — the copy moves on,
  and the copy's own card for that set would then read out of date. Pinned by
  `AgentCopyTieTests.testAcceptedResidual_aTypedExactMatchIsTied_andCountedAsTheNextSet`.
- Copy-time overrides. → roadmap: "DEFERRED — Copy-time overrides (Fix 2)"
- A `log_set` card whose custom exercise was deleted before confirm stays pending behind the generic toast. →
  roadmap: (ay)
- Stale code and test comments (`CoachModel.swift:23–24, 98–101, 135–137`; `StreamingTapProvider.swift:10`;
  `CoachView.swift`'s input-focus comment; `CoachScreenshotTests.swift:29–36, 397–400`) and the redundant
  `-uitestClearAgentTurns`. → roadmap: (bd)
- Missing tests: the markdown switch on settle, scroll anchoring, a cancel's partial text, input focus, the "Saved
  to Coach Memory" line, the Skip button in the UI. → roadmap: (be)
- Lock labels in code (L1–L19, "LOCKED #12", "LOCKED #13") that the mapping table below bridges. → roadmap: (at)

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
