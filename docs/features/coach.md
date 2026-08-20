# Coach (the agent surface)

The one place the user talks to the agent — a full-screen surface reached from a fifth tab slot.
Read this before touching `CoachView`, `CoachModel`, the tab shell, or anything that presents Coach.
Owner doc for agent-layer component **#10 (Agent surface)**; the agent layer as a whole is
`docs/features/agent-layer.md`.

> **STATUS: Phase 5.2 Build 2a — THE SHELL ONLY. Coach does NOT run a turn yet.** The surface exists,
> is reachable, and renders every state, but there is no provider call, no tool call, no consent prompt,
> and no `AgentTurn` read or write. Every non-idle state is reachable only through a `-uitestCoach…`
> launch argument. **Build 2b wires execution** — see Open items, which names a trap it must not fall into.

## What it does

Coach is a full-screen surface with a conversation and a text field. The user asks about their training
in plain language; the agent answers. In this build the surface renders and the input works, but nothing
is sent.

- **Reached from the fifth tab slot**, labelled Coach and always accent-tinted.
- **Empty state** offers four starter groups — ASK (what happened) · ANALYSE (patterns in the data) ·
  PLAN (what to do next) · ACT (change my data). Tapping a live starter puts its text in the field.
- **ACT is visible but inert**, dimmed and tagged **LATER**. Tapping it explains that data changes arrive
  in a later update. It never fills the field and never sends.
- **Two controls only:** close, and a single send/stop button. There is no new-conversation button, no
  microphone, and no attachment control.

## Key files

- `FitLog/FitLog/Views/CoachView.swift` — the full-screen cover: empty state, answer area, input row.
- `FitLog/FitLog/Agent/CoachModel.swift` — `CoachModel` (phase, input, send-button state, starter taps),
  `CoachStarter` + `CoachStarters` (the starter catalogue as DATA), and `CoachUITestState` (launch-argument
  state injection, inert without its argument).
- `FitLog/FitLog/Views/AppShell.swift` — `AppTab` (the five slots) and `AppShellModel` (the interception).
- `FitLog/FitLog/ContentView.swift` — the five-slot `TabView`, the intercepting selection binding, the
  `fullScreenCover`, and the accent-tinted Coach icon.
- `FitLog/FitLog/Views/MarkdownText.swift` — REUSED VERBATIM for answer rendering (not forked).
- `FitLog/FitLogTests/CoachShellTests.swift` — unit tests for the two load-bearing rules.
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

### The single send/stop control

`CoachModel.sendButtonState` has three values: `disabled` (empty or whitespace-only field), `send`
(text entered), `stop` (a turn is running). One control, three states — there is no separate Cancel.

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
4. **L4 — start/stop workout stays on Today, unmoved.** Coach cannot start a workout.
5. **L5 — Coach is UNREACHABLE mid-workout in 5.2.** The logger is a `fullScreenCover` with no tab bar
   over it. Revisit in 5.3 — and note that presenting Coach over the logger is a **cover-over-cover**,
   which must be decided deliberately against the LOCKED dismissal machinery in
   `docs/features/logger.md`, never assumed.
6. **L8 — ONE permanent thread; NO new-conversation button anywhere in this surface.** Exactly two
   controls: close and send.
7. **L15 — four starter groups; ACT is shown, dimmed, tagged LATER, and INERT.** **The inertness is
   enforced in Swift** (`CoachStarter.isEnabled`, checked in `CoachModel.tapStarter`), NOT by the view's
   styling. **WHY:** dimming is a hint a later layout change could silently undo; and a live ACT starter
   would spend real money to be refused, with the model potentially claiming a write it has no tool for.
8. **L16 — send and stop are ONE control**, three states (dim arrow → accent arrow → accent square).
   No separate Cancel.
9. **L17 — closing the cover must NOT cancel a running turn.** The conversation model is owned ABOVE the
   cover. **This is the one genuine architectural requirement of the design** and it constrains Build 2b:
   the model cannot be `@State` inside `CoachView` once turns are real.
10. **L18 — NO microphone.** The system keyboard's dictation key covers it. **WHY:** a custom mic means
    live transcription (the parked `SFSpeechAudioBufferRecognitionRequest` work) for no gain.
11. **L19 — NO attachments (photos or files).** `LLMMessage` is text-only.

## Edge cases & nuances

- **The empty state shows only while idle AND nothing is typed.** Typing replaces the starters.
- **A whitespace-only field is not a question** — the send button stays disabled.
- **The ACT notice is an explanation, not a silent no-op.** A disabled-looking button that does nothing
  reads as a bug; it says plainly that data changes come later.
- **Starter text lives in `CoachStarters.all`**, one place, as data — never inline in the view body.
- **`CoachUITestState` is inert without its launch argument**, mirroring `UITestSeed` and
  `AgentUITestScript`; a unit test pins that production returns nil.
- **Tab access in UI tests must be BY LABEL**, never by index — this build added a fifth slot, so any
  position-based tab access now lands on the wrong screen.

## Open items

- **⚠️ BUILD 2b MUST NOT MISS THIS — `AgentLoop.live` is currently DEAD CODE.** Nothing in production
  constructs it: the note-analysis card builds its own `AgentLoop` directly and therefore gets the EMPTY
  default conversation history. **If Coach's loop is constructed the same way, the Phase 5.2 Build 1
  conversation window silently does nothing** — no prior context is ever sent, and no test fails, because
  the empty default is legitimate for the note-analysis card. Build 2b must either construct Coach's loop
  through `AgentLoop.live(context:)` or pass `StoreConversationHistory(context:)` explicitly, and must
  assert that a Coach turn actually carries prior exchanges.
- **L17 is not yet exercised.** The model is `@State` inside `CoachView` in this build, which is fine
  while nothing runs — but Build 2b must move ownership ABOVE the cover so a running turn survives
  dismissal. Do not treat the current ownership as settled.
- **The Coach tab TITLE is not accent-tinted.** The icon is (via an `.alwaysOriginal` tinted `UIImage`),
  but SwiftUI exposes no per-item control over a tab title's colour. Since the slot is never selected it
  never renders in the SELECTED style — the part of L2 that matters — but the word "Coach" follows the
  system's unselected style. Revisit only if it reads wrong on device.
- **Not built here (Build 2b owns all of it):** turn execution, the consent prompt, streaming, the
  conversation thread rendered from `AgentTurn`, the rating control, and agent memory.
- **Not built here (later still):** the L14 Settings "Clear conversation" cutoff row, and the L7 move of
  the note-analysis card off Analytics into Coach.

## Changelog

- 2026-08-20 — **Created (Phase 5.2 Build 2a — the shell).** Fifth tab slot presenting a full-screen
  cover via an intercepting selection binding (the selected tab never becomes Coach); Analytics displayed
  as "Stats" (label only); the empty state with four starter groups and an inert, Swift-enforced ACT; the
  single three-state send/stop control; the six render states reusing `MarkdownText` verbatim. NO turn
  execution, NO provider/tool/consent/`AgentTurn`, schema stays v11. 13 unit tests, 6 UI tests,
  screenshots in `screenshots/coach/`. See `docs/decisions.md` 2026-08-20 (Build 2a).
