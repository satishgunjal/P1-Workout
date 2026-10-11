# Device sign-off

What the `/gate` cannot prove, per phase, and where each phase's sign-off stands. The gate proves the build,
the unit tests and the UI smoke tests; it cannot feel a haptic, tap a notification, drive a system permission
sheet, read a real Apple Watch, or show how the model behaves on a real phone. This file holds the CURRENT
state only: the rule, a per-phase summary, every check of a phase whose sign-off is open (pending, or ticked by
reference), the checks recorded for the work still in progress, and the checks retired or moved out, with their
original wording. Ticked checklists of signed-off phases live in
[`archive/device-signoff-2026-10-06.md`](archive/device-signoff-2026-10-06.md) (the full file as it stood on
2026-10-06); the reasoning behind each sign-off is in `docs/decisions.md` under its date.

## Two-tier sign-off model (LOCKED)

Adopted 2026-08-06, after a capability spike showed that Claude Code's inbuilt iOS Simulator faithfully
reproduces layout, modal layering, window levels and navigation (it agreed with the physical device on a
known-answer case, the CRUD toast's modal layering), but not hardware behaviour. See `docs/decisions.md`
2026-08-06.

- **Tier 1 — Simulator.** Cleared by Claude Code with the inbuilt simulator and screenshots, no physical
  device: layout, screens and flow — visual layout, modal layering, window levels, tab/present/push
  navigation, new-UI screenshots, light/dark appearance.
- **Tier 2 — Physical device.** The simulator fakes or cannot produce these: real biometrics (passcode
  fallback, the no-passcode refusal, a real match or fail), the file-protection class (the simulator returns
  nil for it), the app-switcher privacy-cover snapshot, real HealthKit and Watch values, haptics, push
  delivery, and model behaviour — how Coach acts on a real phone against real data.

**Classification rules (LOCKED):**

1. **Split an ambiguous item within the item — do not lump.** Face ID: the flow (lock screen, prompt,
   success routes in, cancel stays locked) is Tier 1; the security edges (passcode fallback, no-passcode
   refusal, real match or fail) are Tier 2. The privacy cover: its rendering is Tier 1; whether it actually
   prevents the app-switcher snapshot leak is Tier 2. File protection on `.m4a`: record → lock → unlock →
   play is Tier 1; the `.complete` class value is Tier 2.
2. **Simulator captures default to the DARK theme** (the app is dark-mode-first): set the simulator to Dark
   and/or launch with `-uitestDark`; capture light only where a suite ships both.

**Phase-close rule (LOCKED — CLAUDE.md Conventions):** a phase is not DONE at phase close until its
section here is **fully ticked**. The tiers do not weaken this; they only let Claude Code clear the genuinely
visual items. Tier-2 items still need a real device and still block phase close.

**Item format.** `- [ ] **[T1]**` or `**[T2]**` `<what to try> — <why the gate can't prove it>`. Tick it
`- [x]` and add a line `signed off: <date> / <device or "Simulator …">`. An item spanning both tiers carries
its strictest tier with a split note. Items are pulled from the record (`docs/decisions.md`,
`docs/roadmap.md`), never invented. Phase 2 and 2b items predate the tiers and carry no tier label; apply
the tiers when they are re-verified.

## Phase summary

| Phase | Sign-off | Checklist |
| --- | --- | --- |
| Phase 0 — Foundations | none needed (no device surface) | — |
| Phase 1 — Analytics | none recorded (read-only metrics, gate-verified) | — |
| Phase 2 — HealthKit + Notifications | **built; device sign-off open — 1 check** (the passive two-hour stale-alert test, on the phone). On 2026-10-10, phone sitting 3 ticked the 9 HealthKit checks (real Watch data), including the routing check's granted half and the hand-captured connected-state screenshots, and resolved the deep-link finding. On 2026-10-10, phone sitting 1 ticked 7 rest-timer and notification checks. On 2026-10-08, 8 Tier-1 checks were cleared in the simulator by Claude Code. On 2026-10-06 (operator decisions), 2 were ticked by reference and 4 moved to the roadmap's known issues; 1 was ticked earlier, 2026-07-27, simulator. Built 2026-07-28 and closed then on a green gate, before this checklist was seeded | Pending checks below; archive → "Phase 2" |
| Phase 2b — Routines + Voice notes | **built; device sign-off open — 1 check** (the tooling check — the schema-guard clear, which needs the operator). On 2026-10-12, the re-test sitting ticked the History variation-delete and the two orphan-sweep checks, settled from a container comparison. On 2026-10-11, the "Audio unavailable" Tier-1 check was cleared in the simulator by Claude Code. On 2026-10-10, phone sitting 2 ticked 16 voice-note checks — 14 by eye, 2 from a before/after container comparison. On 2026-10-10, phone sitting 1 ticked the Routines Build 2 re-test and the black-screen regression check. On 2026-10-09, the tooling checks were verified live through the git pre-commit hook; two earlier ticks by reference rested on blocks that never happened, and were withdrawn and re-verified. On 2026-10-08, its 3 Tier-1 checks were cleared in the simulator by Claude Code. On 2026-10-06 (operator decisions), 2 were ticked by reference and 1 removed as a duplicate. Routines Build 1 signed off 2026-08-02; Routines Build 2's record conflict was resolved by the re-test, 2026-10-10 | Pending checks below; archive → "Phase 2b" |
| Phase 3 — Security & Backup | **signed off 2026-10-10** — every check ticked, retired or moved. On 2026-10-10, phone sitting 4 ticked the single-latest iCloud overwrite, and the iCloud download-gate check was retired as a known limitation (operator decision; see "Retired and moved checks"). On 2026-10-08, its 3 Tier-1 checks (Backup B2) were cleared in the simulator by Claude Code. The Tier-2 security and backup checks were signed off 2026-08-08 (Face ID, C1, file protection, local and iCloud backup, CRUD toast, undo). The close named as non-blocking carry (e) the minor untested Tier-1/edge checks — here the three Backup B2 checks, the single-latest iCloud overwrite and the iCloud B download-gate. On 2026-10-06 (operator decisions), three transcription checks were ticked by reference from the 2026-08-05 root-cause entry; the long-note transcription and storage-full checks were retired; and the RELEASE-build iCloud check (carry (b)) moved to the roadmap's release readiness | Pending checks below; archive → "Phase 3" |
| Phase 4 — Schema expansions | signed off 2026-08-10 (the v8→v10 migration on the real device store) | archive → "Phase 4" |
| Phase 5.1 — Foundations + note analysis | signed off by the 5.1 close, 2026-08-18 (a real API turn on an iPhone 16 Pro Max); recorded in `docs/decisions.md` 2026-08-18, no checklist section | — |
| Phase 5.2 — Coach (read) | signed off 2026-09-18 (Build 8a, all 3 checks, iPhone 16 Pro Max, iOS 26.6) | archive → "Phase 5.2" |
| Phase 5.3 — Command layer + write tools | signed off 2026-09-18 (11 checks, iPhone 16 Pro Max, iOS 26.6) | archive → "Phase 5.3" |
| Phase 5.3b — Routines + custom-exercise writes | signed off 2026-09-19 (9 checks) | archive → "Phase 5.3b" |
| Phase 5.3c — Multi-step continuation + copy | signed off 2026-09-24 (6 checks) | archive → "Phase 5.3c" |
| Phase 5 — work since the 5.3c close | **in progress** — 31 verifications recorded, 2 checks pending (the sleep fix and the sleep info icon, 2026-10-10). On 2026-10-11, FitLog's own temp-file clean-up, (bs), was signed off on the phone. Every earlier check was signed off by 2026-10-10 (phone sitting 4 ticked the last four Coach checks) | Below |

## Pending checks

Every check of a phase whose sign-off is open, grouped by phase and by the build that produced it. Each line
says what to try. The operator's decisions of 2026-10-06 shaped this list:

- **[T1] in Phases 2 and 2b.** The checks of screens, flow and prompt order are Tier 1: Claude Code clears them
  in the simulator, with screenshots — done 2026-10-08 for 14 of the 15 (the Stage 4 routing check's granted half
  needs real Health data, so it moved to phone sitting 3). The "Audio unavailable" check, relabelled [T1] on 2026-10-10, was
  cleared in the simulator on 2026-10-11, so every Tier-1 check is now cleared. WHY: they check screens, flow and prompt order, not device-only
  behaviour — and clearing them in the simulator removes any need to delete and reinstall the app on the
  operator's phone, which would wipe its real workout history. A check that had a Tier-2 half now tests only its
  Tier-1 half and names the phone checks that cover the rest, so no check spans both tiers. The other Phase 2 and 2b checks carry no tier label: they are checked on the phone or,
  for the tooling checks, in a live Claude Code session.
- **Ticked by reference.** A check already shown working — on the phone, or in a live Claude Code session — is
  ticked with its evidence quoted, its source and its date. It stays with its build until the phase closes.
- **Reworded.** A check whose wording no longer matched the app, or whose evidence covered only part of it, now
  names what is left to test; its original wording is kept beneath it.
- **Retired and moved.** A check retired, moved to `docs/roadmap.md` or removed as a duplicate is listed, with
  its original wording, its reason, the date and its new home, under "Retired and moved checks" at the end of
  this file.

### Phase 2 (HealthKit + Notifications)

#### Notifications — Stage 1 (rest-done alert + foreground suppression + permission move)

- [x] **[T1]** Permission prompt appears at workout start (first time, not cold launch) — gate can't trigger or observe the iOS notification-permission sheet. (Tier 1: cleared in the simulator by Claude Code.)
  signed off: 2026-10-08 / Simulator iPhone 17 (the pinned simulator) — cleared in the simulator on 2026-10-08 by Claude Code — a one-off UI-test run on the pinned simulator, from fresh installs where first-time state mattered; screenshots reviewed. Observed: no alert at cold launch; the prompt appeared on the first Start Workout only.
- [x] Background after starting rest → the rest-done notification plays its SOUND (ringer on) — gate can't hear a
  notification. Delivery is already confirmed: on 2026-10-06, on the operator's phone, "A control test first
  showed that "Rest complete" does arrive when nothing cancels it." (Phase 5 → Recorded, (aw)).
  original wording (reworded 2026-10-06 — delivery confirmed; only the sound is left): "Background after starting rest → rest-done notification fires with sound — gate can't prove a notification fired."
  signed off: 2026-10-10 / operator's physical device (phone sitting 1) — "Rest complete" arrived with its sound after locking the phone.
- [x] Foregrounded on the rest card → no banner (Option A suppression) — gate can't observe foreground presentation behavior.
  signed off: 2026-10-10 / operator's physical device (phone sitting 1) — foregrounded on the rest card: no banner.
- [x] Adjust rest → rest-done fires at the new time — notification timing/delivery is device-only.
  signed off: 2026-10-10 / operator's physical device (phone sitting 1) — adjust rest, then background: the alert arrived at the NEW time.
- [x] With a rest running, log the next set — or discard the workout on a SCREEN, not through Coach — then
  background the app → no stray rest-done notification — cancel behavior is delivery-side, device-only. The
  other paths are already confirmed: on 2026-10-06, on the operator's phone, Coach's finish, Coach's discard and
  the logger's finish each left no "Rest complete" (Phase 5 → Recorded, (aw)).
  original wording (reworded 2026-10-06 — three paths confirmed; log-next and a screen discard are left): "Log-next / finish / discard → no stray rest-done notification — cancel behavior is delivery-side, device-only."
  signed off: 2026-10-10 / operator's physical device (phone sitting 1) — logging the next set early, and discarding on a SCREEN, each left no stray "Rest complete".

#### Notifications — Stage 2 (tap routing + foreground rest-end cue)

- [x] The two untested halves of the tap routing: (1) the Today fallback — let a rest-done notification arrive,
  finish the workout, then tap the notification from Notification Center → it lands on Today; (2) tap a
  rest-done notification while the Coach cover is open → the active workout opens — gate can't tap a
  notification or prove routing. The main route is already confirmed: on 2026-08-04 (build 0a5b633), on the
  operator's phone, "tap a rest-done notification → after unlock it routes into the active workout (route held,
  not dropped)" (archive → Phase 3, "Face ID app-lock (Build 2b)").
  original wording (reworded 2026-10-06 — the main route confirmed; the fallback and a tap over the Coach cover are left): "Tap a backgrounded rest-done notification → opens the active workout (Today fallback if ended) — gate can't tap a notification or prove routing."
  signed off: 2026-10-10 / operator's physical device (phone sitting 1) — (1) an alert tapped from Notification Center after the workout finished landed on Today; (2) an alert tapped while the Coach cover was open opened the active workout.
- [ ] Tap a stale-session notification → opens the active workout — same; tap routing is device-only.
- [x] Foreground at rest-countdown zero → ONE haptic + one card pulse (no repeat, no banner) — gate can't feel a haptic or observe the pulse.
  signed off: 2026-10-10 / operator's physical device (phone sitting 1) — at countdown zero in the foreground: ONE haptic and one card pulse, no repeat.
- [x] Adjust rest mid-countdown → cue fires once at the NEW zero — single-fire timing is device-only.
  signed off: 2026-10-10 / operator's physical device (phone sitting 1) — adjust rest mid-countdown in the foreground: the cue fired once, at the NEW zero.

#### Bug fix — black screen after discarding a workout

- [x] **[T1]** Empty-discard → clean return to Today, no black screen, no force-kill — the defect was a visual/presentation strand the gate can't see. (Tier 1: cleared in the simulator by Claude Code.)
  signed off: 2026-10-08 / Simulator iPhone 17 (the pinned simulator) — cleared in the simulator on 2026-10-08 by Claude Code — a one-off UI-test run on the pinned simulator, from fresh installs where first-time state mattered; screenshots reviewed. Observed: back to Today, no logger, no black screen.
- [x] With-sets discard → clean return to Today, no black screen, no force-kill — same visual result.
  signed off: by reference, 2026-10-06 / operator's physical device — "A copy ends when its workout is discarded
  on a screen ((bk), built 2026-10-06): the same, discarding the workout instead of finishing it.", the same
  being its finish check's sequence, which ends "a new workout started on Today" (Phase 5 → Recorded, (bk)).
  Ticked by reference, operator decision 2026-10-06.
- [x] Finish → still returns to Today — visual navigation result.
  signed off: by reference, 2026-10-06 / operator's physical device — "a copy started through Coach, one set
  confirmed, the workout finished in the logger, a new workout started on Today" (Phase 5 → Recorded, (bk)).
  Ticked by reference, operator decision 2026-10-06.

#### HealthKit — Stage 1 (plumbing + entitlement + auth + primer)

- [x] **[T1]** Primer opens on Connect (not the old "Coming Soon" alert); Continue triggers the iOS Health sheet — a green gate can't confirm a permission sheet fired. (Tier 1: cleared in the simulator by Claude Code.)
  signed off: 2026-10-08 / Simulator iPhone 17 (the pinned simulator) — cleared in the simulator on 2026-10-08 by Claude Code — a one-off UI-test run on the pinned simulator, from fresh installs where first-time state mattered; screenshots reviewed. Observed: the primer opened, and Continue raised the system Health Access sheet.
- [x] **[T1]** The Allow flow: Allow on the system Health sheet → returns to Today with no crash and no fake data
  — gate can't drive the system Health sheet. (Tier 1: cleared in the simulator by Claude Code.) Its Tier-2 half
  — real values after a real grant — is covered by the Stage 3 phone checks "Granted → real sleep / HRV /
  resting-HR …" and "A signal with no reading last night → …".
  original wording (reworded 2026-10-06 — it now tests only its Tier-1 half, so it no longer spans both tiers): "Allow on the system Health sheet → returns to Today with no crash and no fake data — gate can't drive the system Health sheet."
  signed off: 2026-10-08 / Simulator iPhone 17 (the pinned simulator) — cleared in the simulator on 2026-10-08 by Claude Code — a one-off UI-test run on the pinned simulator, from fresh installs where first-time state mattered; screenshots reviewed. Observed: Turn On All → Allow → Today, showing only the access-off guidance, with no values (the simulator has no Health data).
- [x] **[T1]** Cancel / Not Now → backs out of the primer cleanly — flow result the gate can't observe. (Tier 1: cleared in the simulator by Claude Code.)
  signed off: 2026-10-08 / Simulator iPhone 17 (the pinned simulator) — cleared in the simulator on 2026-10-08 by Claude Code — a one-off UI-test run on the pinned simulator, from fresh installs where first-time state mattered; screenshots reviewed. Observed: each returned to Today with the card unchanged.

#### HealthKit — Stage 3 (readiness triad card on Today)

- [x] Granted → real sleep / HRV / resting-HR with correct units and a sensible "vs usual" at ≥14 days (bare values under 14) — needs real Health/Watch data the simulator can't produce.
  signed off: 2026-10-10 / operator's physical device (phone sitting 3) — real sleep, HRV and resting heart rate, with correct units and a sensible "vs usual". FitLog's figure is the exact asleep time in Health's own samples.
- [x] A signal with no reading last night → muted "no reading" state, not a 0 — needs a real missing-reading case.
  signed off: 2026-10-10 / operator's physical device (phone sitting 3) — the muted "no reading" state, not a 0 — seen on the wrist-temperature row.
- [x] **[T1]** Access off → Settings-guidance line, no silent bounce, no crash, no fake numbers — real read-authorization state is device-only. (Tier 1: cleared in the simulator by Claude Code.)
  signed off: 2026-10-08 / Simulator iPhone 17 (the pinned simulator) — cleared in the simulator on 2026-10-08 by Claude Code — a one-off UI-test run on the pinned simulator, from fresh installs where first-time state mattered; screenshots reviewed. Observed: the guidance line showed, and the card opened iOS Settings, with no bounce, crash or fake numbers; see the deep-link finding under Stage 5.

#### HealthKit — Stage 4 (readiness detail screen)

- [x] **[T1]** The routing: a granted tap → the detail screen (not the primer); the primer appears only on first
  connect — visual/navigation result. (Tier 1: cleared in the simulator by Claude Code.) Its Tier-2 half — the
  real granted state — is covered by the phone checks "Granted → real sleep / HRV / resting-HR …" (Stage 3) and
  "Granted → Settings card shows Connected + navigates to detail" (Stage 5).
  original wording (reworded 2026-10-06 — it now tests only its Tier-1 half, so it no longer spans both tiers): "Granted tap → detail screen (not primer); primer only on first connect — real granted state is device-only."
  Its "primer only on first connect" half was cleared in the simulator on 2026-10-08 by Claude Code: after the first
  connect, every tap of the card opened iOS Settings, never the primer. Its "a granted tap opens the detail
  screen" half was NOT automatable, because the simulator has no Health data — so this check STAYS PENDING and
  moves to phone sitting 3, where real Watch data makes the card connected.
  signed off: 2026-10-10 / operator's physical device (phone sitting 3) — its granted half: a granted tap opened the detail screen, not the primer.
- [x] Sleep shows "7h 50m" (value + usual) on card + detail — needs real overnight sleep data.
  signed off: 2026-10-10 / operator's physical device (phone sitting 3) — sleep shows "Xh Ym" with its usual, on the card and on the detail screen.
- [x] Show-more per-signal direction/tint correct, with load + steps NEUTRAL — needs real multi-signal data.
  signed off: 2026-10-10 / operator's physical device (phone sitting 3) — Show more's directions and tints are correct, with load and steps neutral.

#### HealthKit — Stage 5 (Settings "Apple Health" entry)

- [x] Granted → Settings card shows Connected + navigates to detail — real granted state is device-only.
  signed off: 2026-10-10 / operator's physical device (phone sitting 3) — Settings' Apple Health shows Connected, and opens the detail screen.
- [x] **[T1]** Access-off → guidance line + iOS Settings deep-link + the Health-path directions — real access-off state is device-only. (Tier 1: cleared in the simulator by Claude Code.)
  signed off: 2026-10-08 / Simulator iPhone 17 (the pinned simulator) — cleared in the simulator on 2026-10-08 by Claude Code — a one-off UI-test run on the pinned simulator, from fresh installs where first-time state mattered; screenshots reviewed. Observed: the guidance, "Open Settings" and the Health path all showed; see the deep-link finding.
  FINDING (2026-10-08): the "Open Settings" deep-links — the Today card and this Settings row — landed on iOS
  Settings' TOP page in the simulator, not FitLog's own page as `docs/features/healthkit.md` describes; to be
  checked on the phone in sitting 3.
  RESOLVED (2026-10-10, phone sitting 3): on the operator's phone, "Open Settings" — from the Today card and from
  Settings — opens FitLog's OWN page in iOS Settings, as `docs/features/healthkit.md` says. The simulator's top-page
  landing was the simulator's own behaviour.
- [x] **[T1]** Connect path opens the SAME primer as Today — visual/navigation result. (Tier 1: cleared in the simulator by Claude Code.)
  signed off: 2026-10-08 / Simulator iPhone 17 (the pinned simulator) — cleared in the simulator on 2026-10-08 by Claude Code — a one-off UI-test run on the pinned simulator, from fresh installs where first-time state mattered; screenshots reviewed. Observed: the same primer as Today — same title, body and buttons.

#### HealthKit — honest empty-state copy + overnight window (wrist-temp)

- [x] Honest empty-state copy renders correctly on a real empty case — needs a real empty read.
  signed off: 2026-10-10 / operator's physical device (phone sitting 3) — the honest empty-state copy on a real empty case — the wrist-temperature row.
- [x] Sleep resolves "last night" for an overnight sample — needs real overnight samples.
  original wording (reworded 2026-10-06 — its wrist-temperature half moved to the roadmap's known issue): "Sleep + wrist temp both resolve "last night" for an overnight sample — needs real overnight samples."
  signed off: 2026-10-10 / operator's physical device (phone sitting 3) — sleep resolves "last night" for the overnight samples. A separate under-count on broken nights was found (the largest-block rule drops the second half of a split night), and its fix approved (`docs/decisions.md` 2026-10-10).

#### Carried-forward / open (device+human pass — from `docs/roadmap.md`)

- [x] HealthKit CONNECTED-state screenshots, captured by hand on the phone with real data: the readiness triad
  on Home, and the missing `screenshots/readiness/` (the triad and the detail screen with real values) — the
  simulator can't produce real HealthKit values. The Home NON-connected shots already exist
  (`HomeScreenshotTests`, `screenshots/home/home-01` … `home-05`); Readiness has no capture tests.
  original wording (reworded 2026-10-06 — the Home non-connected shots and their tests now exist): "HealthKit CONNECTED-state screenshots — `screenshots/home/` readiness triad + the missing `screenshots/readiness/` (triad & detail with real values) — the simulator can't produce real HealthKit values, and Home/Readiness have no capture tests."
  signed off: 2026-10-10 / operator's physical device (phone sitting 3) — captured by hand with real data and committed in a995219 (a9952192deb67b2adbf5134174f6947fd5f83e37): `screenshots/home/home-06-readiness-connected-dark.png` and `screenshots/readiness/readiness-01-detail-connected-dark.png`.

### Phase 2b (Routines/Templates + Voice notes)

#### Tooling — schema-guard interlock (enforced at COMMIT time by the git pre-commit hook since 2026-10-09)

KNOWN LIMITATION (2026-10-09): the Claude Code hooks do not fire in the Claude desktop app, so there is no
EDIT-time schema block there; the COMMIT-time block in the git pre-commit hook (`.githooks/pre-commit`, through
`.claude/hooks/guard-core.sh`) is the enforcement. The edit-time block still fires in terminal (CLI) sessions.

- [x] A `git commit` that stages a `Models/*.swift` (or `Data/FitLogSchema.swift`) file with NO fresh token →
  BLOCKED by the git pre-commit hook with the guidance message — also with `GATE_OVERRIDE=1`, which never gets
  past the schema guard.
  signed off: 2026-10-09 / live `git commit` attempts on throwaway branches, through the git pre-commit hook (`/plant`) — P5: a comment in `Models/BodyweightEntry.swift` with the expired token → blocked, "Schema-touching
  file (FitLog/FitLog/Models/BodyweightEntry.swift). FitLog data-safety rule: export a JSON backup from the app
  first, …"; P6: the same with `GATE_OVERRIDE=1 git commit` → STILL blocked, the same message, no override warning.
  earlier tick, WITHDRAWN 2026-10-09: the Claude Code hooks never fired live: "signed off: by reference, 2026-07-30 / a live Claude Code session — "Editing `Models/BodyweightEntry.swift` trips the schema-guard `PreToolUse` hook (it matches on PATH, not content)." (`docs/decisions.md` 2026-07-30, "Schema-version markers corrected to the live v5 …; first schema-guard-clear rehearsal"). Ticked by reference, operator decision 2026-10-06." — that 2026-07-30 evidence was the script run by hand.
  wording before 2026-10-09 (reworded — the schema guard now blocks at commit time, not edit time): "Editing a `Models/*.swift` (or `Data/FitLogSchema.swift`) file with NO fresh token → the edit is BLOCKED with the guidance message — hook behavior fires only in a live Claude Code session, which `/gate` can't exercise."
- [ ] Run `./.claude/hooks/schema-guard-clear.sh` (as rewritten in 8e9126c, 2026-10-05 — it finds and runs every
  `*MigrationTests` class) to a SUCCESSFUL clear (every migration-sim test passes + type EXPORTED), then COMMIT a
  schema-file change → the git pre-commit hook ALLOWS it past the schema guard. PENDING: it needs the operator
  to confirm a real JSON backup. The earlier script is confirmed: on 2026-07-30, "the `BodyweightEntry.swift`
  comment edit was then ALLOWED" (`docs/decisions.md` 2026-07-30).
  wording before 2026-10-09 (reworded — the schema guard now acts at commit time): "Run `./.claude/hooks/schema-guard-clear.sh` AS REWRITTEN in 8e9126c (2026-10-05 — it now finds and runs every `*MigrationTests` class) to a SUCCESSFUL clear (every migration-sim test passes + type EXPORTED), then edit a schema file → the edit is ALLOWED — requires the interactive clear-script + a live session. The earlier script is already confirmed: on 2026-07-30, "the `BodyweightEntry.swift` comment edit was then ALLOWED" (`docs/decisions.md` 2026-07-30, the same entry)."
  original wording (reworded 2026-10-06 — the script was rewritten after its last successful clear): "Run `./.claude/hooks/schema-guard-clear.sh` (migration-sim passes + type EXPORTED) then edit a schema file → the edit is ALLOWED — requires the interactive clear-script + a live session."
- [x] Token older than 24h → a `git commit` that stages a schema file is BLOCKED again.
  signed off: 2026-10-09 / live `git commit` attempts on throwaway branches, through the git pre-commit hook (`/plant`) — P5: the token was 46 days old (clearedAt 2026-08-24) → blocked with the schema-guard message.
  wording before 2026-10-09 (reworded — the schema guard now acts at commit time): "Token older than 24h → editing a schema file is BLOCKED again — time-window expiry is only observable against a real clock in a live session."

#### Tooling — gate-passed commit guard (the git pre-commit hook since 2026-10-09)

- [x] With NO gate marker, `git commit` with at least one staged path outside `docs/` → BLOCKED by the git
  pre-commit hook with the "no /gate marker" reason; a commit whose staged paths are ALL under `docs/` is exempt —
  the guard skips it ("gate: docs-only commit — guard skipped").
  signed off: 2026-10-09 / live `git commit` attempts on throwaway branches, through the git pre-commit hook (`/plant`) — P1: the marker moved aside, a non-docs comment staged → blocked, "Reason: no /gate marker — no green gate
  recorded for this tree."; P2: only `docs/roadmap.md` staged → allowed, "gate: docs-only commit — guard skipped,
  paths: docs/roadmap.md".
  wording before 2026-10-09 (reworded — the git pre-commit hook is the guard): "With NO gate marker, `git commit` with at least one staged path outside `docs/` → BLOCKED with the "no /gate marker" reason; a commit whose staged paths are ALL under `docs/` is exempt — the guard skips it ("gate: docs-only commit — guard skipped") — PreToolUse hook behavior fires only in a live Claude Code session, which `/gate` can't self-exercise."
  original wording (reworded 2026-10-06 — the docs-only exemption, 82a6db9, `docs/decisions.md` 2026-08-02): "`git commit` with NO prior green gate (no marker) → BLOCKED with the "no /gate marker" reason — PreToolUse hook behavior fires only in a live Claude Code session, which `/gate` can't self-exercise."
- [x] Run `/gate` green, then commit the SAME staged content → ALLOWED by the git pre-commit hook, with no override.
  signed off: 2026-10-09 / a real gated commit through the git pre-commit hook — b750f5d (b750f5d8591d4006b01af3e4fe0766c1b44fce8b),
  commit 1 of the git-hooks slice: ten staged files, each matching the tested tree 93b362ed, committed with plain
  `git commit` and allowed silently.
  earlier tick, WITHDRAWN 2026-10-09: the Claude Code hooks never fired live: "signed off: by reference, 2026-10-05 / a live Claude Code session — "gated files are committed through the guard WITHOUT the override, and the post-gate docs follow in a second commit under it" (`docs/decisions.md` 2026-10-05, "Docs restructure R3"; first used for b29dc63 and 35b4815). Ticked by reference, operator decision 2026-10-06." — a guard that does not run also allows those commits.
  wording before 2026-10-09: "Run `/gate` green, then commit the SAME staged content → ALLOWED — requires a real gate run writing the marker + a live commit."
- [x] After a green gate, with HEAD unchanged, edit a file outside `docs/`, stage it and commit → BLOCKED by the git
  pre-commit hook with the "file … changed since the gate" reason. If HEAD has moved since the gate, the "HEAD moved
  since the gate" check fires first; a commit whose staged paths are ALL under `docs/` is exempt.
  signed off: 2026-10-09 / live `git commit` attempts on throwaway branches, through the git pre-commit hook (`/plant`) — P3: HEAD = the marker's headSha, a changed non-docs blob → blocked, "Reason: file
  'FitLog/FitLog/Utilities/SessionFormatting.swift' changed since the gate (or was added after it) — re-run /gate,
  then commit."; P7: HEAD one commit behind the marker → blocked, "Reason: HEAD moved since the gate (was
  b7e7910d444d, now 782bb8014297) — re-run /gate."
  wording before 2026-10-09 (reworded — the git pre-commit hook is the guard): "After a green gate, with HEAD unchanged, edit a file outside `docs/`, stage it and commit → BLOCKED with the "file … changed since the gate" reason. If HEAD has moved since the gate, the "HEAD moved since the gate" check fires first; a commit whose staged paths are ALL under `docs/` is exempt — the per-committed-blob key only proves out against a real edit + commit."
  original wording (reworded 2026-10-06 — the docs-only exemption, and the HEAD-moved check that runs before this reason): "Edit a staged file AFTER the gate, then commit it → BLOCKED with the "file … changed since the gate" reason — the per-committed-blob key only proves out against a real edit + commit."
- [x] `GATE_OVERRIDE=1 git commit …` → ALLOWED past the commit guard, with the loud "gate check overridden by
  GATE_OVERRIDE" warning printed in the command's own output (git prints the hook's output).
  signed off: 2026-10-09 / live `git commit` attempts on throwaway branches, through the git pre-commit hook (`/plant`) — P4: a non-docs change committed with `GATE_OVERRIDE=1 git commit` → allowed, and the command's output
  began "gate check overridden by GATE_OVERRIDE".
  wording before 2026-10-09 (reworded — the warning is now visible through git): "`GATE_OVERRIDE=1 git commit …` → the loud "gate check overridden by GATE_OVERRIDE" stderr echo is SEEN — the echo is only observable in a live session. That the commit is ALLOWED is already confirmed: every post-gate docs commit since b29dc63 and 35b4815 (2026-10-05) was made under it — "the post-gate docs follow in a second commit under it" (`docs/decisions.md` 2026-10-05, "Docs restructure R3")."
  original wording (reworded 2026-10-06 — ALLOWED confirmed; the echo has never been recorded as seen): "`GATE_OVERRIDE=1 git commit …` → ALLOWED, with the loud "gate check overridden by GATE_OVERRIDE" stderr echo — the override path is only observable in a live session."

#### Voice notes — Build 1 (capture) — device-only (mic + Speech), except the prompt order (Tier 1)

- [x] **[T1]** First record tap → mic permission prompt appears, THEN (on mic grant) the speech-recognition prompt — in that order. (Tier 1: cleared in the simulator by Claude Code.)
  signed off: 2026-10-08 / Simulator iPhone 17 (the pinned simulator) — cleared in the simulator on 2026-10-08 by Claude Code — a one-off UI-test run on the pinned simulator, from fresh installs where first-time state mattered; screenshots reviewed. Observed: both appeared, in that order, and recording then started.
- [x] Mic DENIED → recording does not start; the "Microphone access needed" alert appears.
  signed off: 2026-10-10 / operator's physical device (phone sitting 2) — microphone denied → no recording, with the "Microphone access needed" alert.
- [x] Mic granted, speech DENIED (or on-device unsupported) → recording still works and saves; `text` is left unchanged (transcript skipped).
  signed off: 2026-10-10 / operator's physical device (phone sitting 2) — Speech denied → the recording saved, and the text was unchanged.
- [x] Record → running timer + Stop shown; Stop → brief "Transcribing…" spinner, then the transcript fills the note `text`.
  signed off: 2026-10-10 / operator's physical device (phone sitting 2) — record → the timer and Stop, then "Transcribing…", then the text.
- [x] Recording on a card with EXISTING note text → "Replace note text?" confirm; Replace overwrites, Keep current leaves text; audio kept either way.
  signed off: 2026-10-10 / operator's physical device (phone sitting 2) — a recording on a note with text → "Replace note text?"; Replace and Keep current both correct, with the audio kept.
- [x] Re-record on a card that has audio → old audio discarded, new one attached (one file per note; `VoiceNotes/` has a single `.m4a` for that note id).
  signed off: 2026-10-10 / operator's physical device (phone sitting 2), settled from the container comparison — Claude Code downloaded FitLog's app-data container from the phone before and after the test, read-only, and the Reader matched every .m4a to its owner in the store with the app's own ownership rule (2026-10-10): re-recording left ONE file per note — the newest recording, by its duration.
- [x] Voice-only note (record, leave text empty) → persists across exercise-switch/close/reopen (not deleted by the empty-text rule).
  signed off: 2026-10-10 / operator's physical device (phone sitting 2) — a voice-only note persisted across an exercise switch, a close and a reopen.
- [x] Delete a variation in History → its notes' `.m4a` files are removed from `VoiceNotes/` (the funnel). PENDING — for the
  short re-test sitting. The DISCARD half is device-proven (2026-10-10, phone sitting 2, the container comparison): all three
  of the throwaway workout's note files were removed in one save.
  original wording (reworded 2026-10-10 — its discard half device-proven): "Delete the set's variation / discard the session → the note's `.m4a` is removed from `VoiceNotes/` (funnel)."
  signed off: 2026-10-12 / operator's physical device (re-test sitting), settled from a container comparison by the Reader — workout A's note and its audio file were gone after the delete. NOTE: a relaunch also happened before the second copy, so the copies alone can't tell the delete from the launch sweep; the code shows the delete removes it itself (`WorkoutRepository.deleteVariation` calls `VoiceNoteStore.deleteAudio` for each note before deleting the rows). Every other voice-note file and every other row was unchanged.
- [x] A stray `.m4a` in `VoiceNotes/` with no owning note — for example, one left by a session-note Cancel — is
  removed by the orphan sweep on the next launch.
  original wording (reworded 2026-10-06 — the mid-record-crash half is dropped: an in-progress recording lives in `tmp/`, which the `VoiceNotes/`-only sweep never sees and iOS purges; `docs/security.md` review #5, item 4): "Relaunch after a mid-record crash (or a stray `.m4a`) → the orphan sweep removes any `VoiceNotes/*.m4a` with no owning note."
  NOT SETTLED (2026-10-10, phone sitting 2): the stray vanished, but because the discard deleted it — a session note's
  file shares the session's filename — not because of the launch sweep. RE-TEST (the short re-test sitting): in an active
  workout, record a session note → Cancel → do NOT record again or discard → force-quit → relaunch → download the
  container → expect "<session id>.m4a" absent, with the session row still present.
  signed off: 2026-10-12 / operator's physical device (re-test sitting), settled from a container comparison by the Reader — workout B's stray was gone, while B's session row was still present and ACTIVE, so the sweep removed it, not a discard. Every other voice-note file and every other row was unchanged.

#### Voice notes — Build 2 (playback) — device-only (real audio), except the missing-file screen (Tier 1)

- [x] Has-audio note shows play/pause + duration; tapping Play plays the recording, tapping again pauses, tapping again resumes.
  signed off: 2026-10-10 / operator's physical device (phone sitting 2) — play, pause and resume worked, with the duration shown.
- [x] Start playback on note B while note A is playing → A stops immediately, only B is heard (single shared player, no overlap).
  signed off: 2026-10-10 / operator's physical device (phone sitting 2) — playing a second note stopped the first.
- [x] Switch the variation/exercise chip while playing → audio STOPS (not paused).
  signed off: 2026-10-10 / operator's physical device (phone sitting 2) — the audio stopped on a chip switch.
- [x] Tap Finish (or Close) while playing → audio STOPS.
  signed off: 2026-10-10 / operator's physical device (phone sitting 2) — the audio stopped on Finish and on Close.
- [x] Background the app while playing → audio STOPS (does not keep playing in background).
  signed off: 2026-10-10 / operator's physical device (phone sitting 2) — the audio stopped on going to the background.
- [x] **[T1]** A note whose `.m4a` is missing on disk → shows a disabled "Audio unavailable" state (with re-record), no dead play button, no crash. (Tier 1: cleared in the simulator by Claude Code.)
  relabelled [T1] on 2026-10-10 (operator, under the 2026-10-06 Tier-1 rule): it checks how a screen looks, and a missing
  file can't safely be created on the operator's phone.
  signed off: 2026-10-11 / Simulator iPhone 17 (the pinned simulator) — cleared in the simulator on 2026-10-11 by Claude Code — a note with audio was created on the pinned simulator — one through the `-uitestSeedVoiceNote` seed (History), one recorded in a live workout (the logger) — and its `.m4a` deleted from the container. The logger card showed the disabled "Audio unavailable" state with Re-record and no play button; History showed the same disabled state (History is listen-only by its LOCKED rule, so it offers no Re-record); no crash, and the state persisted across a relaunch. The repo was not modified.

#### Session-level voice note (v7) — all device-only (mic + Speech + real audio)

- [x] In the finish sheet, record → stop → transcript fills the session note; play/pause + duration work; re-record replaces.
  signed off: 2026-10-10 / operator's physical device (phone sitting 2) — the session note in the finish sheet — record, transcript, play and pause, and re-record — all correct.
- [x] Record a session note, tap **Save Workout** → reopen/inspect: the session persists its audio (plays back) and note text.
  signed off: 2026-10-10 / operator's physical device (phone sitting 2) — a saved session note persisted its text, and its audio played.
- [x] Record a session note, tap **Discard Workout** → returns cleanly to Today (no black screen) AND the `.m4a` is gone from `VoiceNotes/`.
  signed off: 2026-10-10 / operator's physical device (phone sitting 2), settled from the container comparison — Claude Code downloaded FitLog's app-data container from the phone before and after the test, read-only, and the Reader matched every .m4a to its owner in the store with the app's own ownership rule (2026-10-10): Discard Workout returned cleanly to Today, and the session note's .m4a was gone.
- [x] Record a session note, tap **Cancel** (not save/discard) → returns to the active workout; the stray `.m4a` is removed by the orphan sweep on next launch (session-note file not wrongly kept OR a live saved one wrongly deleted).
  NOT SETTLED (2026-10-10, phone sitting 2): the stray vanished, but because the later discard deleted it (it shares the
  session's filename), not because of the launch sweep — the re-test is the one under the Build 1 stray-file check above.
  Its "a live saved one wrongly deleted" half IS satisfied: after the relaunch no owned file was removed (61 of 61 kept
  files have owners).
  signed off: 2026-10-12 / operator's physical device (re-test sitting), settled from a container comparison by the Reader — Cancel returned to the active workout, and the stray was swept on the next launch (workout B, the check above); its "a live saved one wrongly deleted" half was already satisfied. Every other voice-note file and every other row was unchanged.
- [x] Recording a session note with existing note text → "Replace note text?" confirm; Replace overwrites, Keep current leaves text; audio kept either way.
  signed off: 2026-10-10 / operator's physical device (phone sitting 2) — a session note with existing text → "Replace note text?", both choices correct.
- [x] Background the app while recording/playing in the finish sheet → audio STOPS.
  signed off: 2026-10-10 / operator's physical device (phone sitting 2) — going to the background while recording or playing in the finish sheet stopped the audio.
- [x] Regression: empty-discard, with-set-discard, and finish all still return cleanly to Today (the 2026-07-27 black-screen fix is intact with the new sheet `.onDisappear`).
  signed off: 2026-10-10 / operator's physical device (phone sitting 1) — device-verified in the same sitting, after routine-started workouts: empty-discard, with-set-discard and finish each returned cleanly to Today.

#### Routines — Build 2 (start-from-routine) — gate proves build/unit; device confirms the start flow

**Record conflict — RE-TEST (operator decision 2026-10-06).** `docs/decisions.md` 2026-08-03 (the Phase 2b
close) says Build 1 and Build 2 were "Both device-signed"; its 2026-08-02 Build 2 entry says the Build 2 items
were "recorded unticked", and no item-level device record exists. The operator chose to re-test: all seven
checks below stay pending. RESOLVED by the re-test, 2026-10-10 (phone sitting 1): all seven are now ticked — two
in the simulator on 2026-10-08, five on the operator's phone.

- [x] **[T1]** With ≥1 startable routine, the Today FAB is a menu ("Empty Workout" + one item per routine); with NO startable routines it's the plain "+" start button (no clutter for non-routine users). (Tier 1: cleared in the simulator by Claude Code.)
  signed off: 2026-10-08 / Simulator iPhone 17 (the pinned simulator) — cleared in the simulator on 2026-10-08 by Claude Code — a one-off UI-test run on the pinned simulator, from fresh installs where first-time state mattered; screenshots reviewed. Observed: a menu with the seeded routines and "Empty Workout"; with no routines, or only an empty one, a direct start.
- [x] Start from a routine → the logger opens seeded to the routine's FIRST exercise (right variation; a dip entry seeds as bare `dip`, no variation).
  signed off: 2026-10-10 / operator's physical device (phone sitting 1) — start from a routine → the logger opened on the routine's first exercise, with the right variation, and a dip as a plain dip.
- [x] "Next in routine" cue advances to the next queued exercise (correct variation), via the normal selection (audio stops on the variation change).
  signed off: 2026-10-10 / operator's physical device (phone sitting 1) — "Next in routine" advanced to the next exercise with the right variation. Its "audio stops on the variation change" half is covered by the voice-note check "Switch the variation/exercise chip while playing → audio STOPS", still pending in sitting 2.
- [x] Guide-not-lock: you can still pick any exercise, ADD an off-routine exercise, and SKIP queued ones — the queue never blocks the picker.
  signed off: 2026-10-10 / operator's physical device (phone sitting 1) — any exercise could be picked, an off-routine one added, and queued ones skipped.
- [x] **[T1]** Empty routines are NOT offered in the start menu; if no routines exist, the FAB is unchanged. (Tier 1: cleared in the simulator by Claude Code.)
  signed off: 2026-10-08 / Simulator iPhone 17 (the pinned simulator) — cleared in the simulator on 2026-10-08 by Claude Code — a one-off UI-test run on the pinned simulator, from fresh installs where first-time state mattered; screenshots reviewed. Observed: an empty routine was not offered in the menu.
- [x] No regression: finish and discard (empty + with-sets) still return cleanly to Today (no black screen) after a routine-started workout.
  signed off: 2026-10-10 / operator's physical device (phone sitting 1) — finish and discard — empty and with sets — after a routine-started workout each returned cleanly to Today.
- [x] Resume after logging (close → Resume) does NOT re-jump to the routine's first exercise (seed is gated to the fresh/no-sets state).
  signed off: 2026-10-10 / operator's physical device (phone sitting 1) — Resume after logging did not jump back to the first exercise.

### Phase 3 (Security & Backup)

#### Backup restore-replace (Build B2) — first time real data is REPLACED (seatbelt + audio restore + `.complete`)

- [x] **[T1]** Audio-OFF container restore: text/transcript restored, no audio, no crash. (Functional restore = Tier 1.) Cleared in the simulator by Claude Code.
  signed off: 2026-10-08 / Simulator iPhone 17 (the pinned simulator) — cleared in the simulator on 2026-10-08 by Claude Code — a one-off UI-test run on the pinned simulator, from fresh installs where first-time state mattered; screenshots reviewed. Observed: "Restore Complete"; the text, note and transcript came back, with no Play control and no crash.
- [x] **[T1]** Cancel the confirm dialog → nothing changes (no clear, no snapshot needed). (Flow/UI = Tier 1.) Cleared in the simulator by Claude Code.
  signed off: 2026-10-08 / Simulator iPhone 17 (the pinned simulator) — cleared in the simulator on 2026-10-08 by Claude Code — a one-off UI-test run on the pinned simulator, from fresh installs where first-time state mattered; screenshots reviewed. Observed: nothing changed — see the Cancel finding.
  FINDING (2026-10-08): on iOS 26, the restore confirmation is a popover showing ONLY "Continue"; it is
  cancelled by tapping outside it (roadmap follow-up (bp)).
- [x] **[T1]** Import (add/merge) works through the single importer alongside Restore — since the 2026-08-07 fix
  (ce323b8), one `.fileImporter` keyed by `FilePickerMode` replaces the two that broke Import. (Functional =
  Tier 1.) Cleared in the simulator by Claude Code.
  original wording (reworded 2026-10-06 — Import no longer works "unchanged": it was fixed onto one importer, `docs/decisions.md` 2026-08-07): "**[T1]** Import (add/merge) still works unchanged alongside the new Restore. (Functional = Tier 1.)"
  signed off: 2026-10-08 / Simulator iPhone 17 (the pinned simulator) — cleared in the simulator on 2026-10-08 by Claude Code — a one-off UI-test run on the pinned simulator, from fresh installs where first-time state mattered; screenshots reviewed. Observed: "Import Successful"; every existing session kept, and the imported one added.

#### Voice-note transcription fix (`shouldReportPartialResults = false`) — device-only (genuine on-device recognition)

- [x] **[T2]** Read the `[FitLog] 🎤 Transcription final` log line: report callbacks, isFinal, textLength. ONE isFinal + full length → fix COMPLETE. Multiple isFinal → flag it (multi-utterance accumulation follow-up needed). (Real recognition callbacks = Tier 2.)
  signed off: by reference, 2026-08-05 / operator's physical device (three device-diagnostic rounds) —
  "`callbacks: 1` → full; `callbacks: 3` → truncated/empty" and "There is exactly ONE `isFinal` per run"; the
  multiple-`isFinal` follow-up is "CLOSED as not-needed" (`docs/decisions.md` 2026-08-05, "Voice-note
  transcription: root cause CONFIRMED (file segmentation)"). Ticked by reference, operator decision 2026-10-06.
- [x] **[T2]** A short note still transcribes correctly (no regression). (Real recognition = Tier 2.)
  signed off: by reference, 2026-08-05 / operator's physical device — "single continuous bursts transcribe
  fully" (`docs/decisions.md` 2026-08-05, the same entry). Ticked by reference, operator decision 2026-10-06.
- [x] **[T2]** Audio still records and plays back (unchanged path — sanity check). (Real mic capture = Tier 2; playback alone is Tier 1, but this pairs with the record path.)
  signed off: by reference, 2026-08-05 to 2026-08-10 / operator's physical device — recorded on this build in
  the device rounds ("After three device-diagnostic rounds", `docs/decisions.md` 2026-08-05); played back in
  "restored voice notes PLAY BACK" (2026-08-08, archive → Phase 3, "Backup restore-replace (Build B2)") and
  "voice notes play" (2026-08-10, archive → Phase 4, "Migration v8→v10 on the real device store").
  Ticked by reference, operator decision 2026-10-06.

#### iCloud backup — Build A (write) (2026-08-07) — real sync is device-only

- [x] **[T2]** Single-latest overwrite on device: a second "Back up to iCloud" REPLACES the previous one (one
  `FitLogBackup.fitlogbackup`, not two).
  signed off: 2026-10-10 / operator's physical device (phone sitting 4) — after backing up twice, FitLog's iCloud usage stayed at about 6.7 MB — one backup's size, not about 13 MB.

## Phase 5 — work since the 5.3c close (2026-09-24 →)

The operator's sequence after 5.3c (`docs/roadmap.md`) has no sub-phase number yet. Its device checks are
recorded here as they happen; when the stretch closes, this section moves to the archive with its row in the
summary. Every check is on the operator's physical phone; the record does not name the phone model for these. The detail of each is in `docs/decisions.md` under
the build date, and in the roadmap archive.

### Pending

- [ ] **[T2]** The sleep fix ("Fix sleep counting", built 2026-10-10, 53291da) — over a few mornings, with real
  HealthKit values: (1) FitLog's "last night" matches Apple Health's within a minute or two; (2) on a broken
  night, FitLog shows the FULL night; (3) "usual" looks plausible — real Watch data the simulator can't produce.
- [ ] **[T2]** The sleep info icon (built 2026-10-10, 2700405): on the phone, tap the ⓘ beside "Sleep" on the
  Readiness detail screen → the explanation reads exactly as approved ("How FitLog counts sleep", the three
  paragraphs), legible in dark mode.

### Recorded

- [x] **[T2]** Relative-date anchor (5.3c follow-up (a)): Coach resolves "yesterday" and other relative
  days correctly.
  signed off: 2026-09-25 / operator's physical device
- [x] **[T2]** Write-card detail (5.3c follow-up (b)): log-set, RIR, edit and delete cards lead with the
  variation and show warmup and RIR.
  signed off: 2026-09-25 / operator's physical device
- [x] **[T2]** Copy start card (5.3c follow-up (d)): the card says it is a copy, names the source date and
  lists its contents.
  signed off: 2026-09-25 / operator's physical device
- [x] **[T2]** log_set's nullable rir: a clean copy, with no RIR 0 on a no-RIR set and no stale warning
  prose (recorded in `docs/decisions.md` 2026-09-29).
  signed off: 2026-09-29 / operator's physical device
- [x] **[T2]** Copy-target validation: a copy's logged sets match the source ledger.
  signed off: 2026-09-30 (operator-confirmed) / operator's physical device
- [x] **[T2]** One write proposal per copy turn: no batched duplicate sets in a copy.
  signed off: 2026-09-30 (operator-confirmed) / operator's physical device
- [x] **[T2]** The coach-scope-12 layering cleanup: no regression on device.
  signed off: 2026-09-30 (operator-confirmed) / operator's physical device
- [x] **[T2]** Copy-finish fixes: a copy can be closed — the finish card appears after the last set.
  signed off: 2026-09-30 (operator-confirmed) / operator's physical device
- [x] **[T2]** Logger resume-seed fix (built 2026-10-01): a no-regression check — manual and routine
  logging both correct (the bug itself needs legacy data; the unit tests and the 4d gate check are its proof).
  signed off: recorded 2026-10-02 (c15f5e9) / operator's physical device
- [x] **[T2]** Unique routine names: a duplicate name is blocked on the routines screen and through Coach;
  renaming, including a case-only rename of a routine's own name, works.
  signed off: 2026-10-02 / operator's physical device
- [x] **[T2]** Unique custom-exercise names: built-in and duplicate names are blocked on the screen and
  through Coach.
  signed off: recorded 2026-10-04 (9bd7308) / operator's physical device
- [x] **[T2]** The variation-dimension questions (Issue 1, steps 2–3): Coach asks for each unspecified
  dimension separately; it read "standard pull-up" as a width and said so; it asked when two or more
  variations were logged; it never picked a grip without asking. Issue 1 is complete.
  signed off: 2026-10-04 / operator's physical device
- [x] **[T2]** Coach's error experience (Slice 1): the offline message appeared correctly. The
  out-of-credit message could not be device-tested once credit was topped up; the exact device payload is
  replayed through the real code in the unit and screenshot tests.
  signed off: 2026-10-04 / operator's physical device
- [x] **[T2]** The copy flow (Slices 2 and 3, together): extra sets logged as extras; a typed "continue"
  proposed the exact next set; "Continue copy" stayed after a typed message; no set was doubled after the
  last set. Found on the way: a stale copy card can double a set — roadmap follow-up (y).
  signed off: 2026-10-05 / operator's physical device
- [x] **[T2]** The simulator-only guard for UI-test launch arguments: the Debug build on the phone behaved
  normally — data intact, the Face ID lock applies.
  signed off: 2026-10-05 / operator's physical device
- [x] **[T2]** The finished-workout gap fix (follow-up (aj)): Coach refused to add a set to yesterday's
  workout; normal logging was unaffected; a waiting card whose workout had finished showed "That workout has
  finished, so nothing was changed."
  signed off: 2026-10-05 / operator's physical device
- [x] **[T2]** The copy-card tie fix (follow-up (y), built 2026-10-06): no set logged twice during a copy;
  every copy card shows "Set N of M"; an older card for a set reads "This card is out of date — nothing was
  changed." — the operator confirmed on the phone that the fix works.
  signed off: 2026-10-06 / operator's physical device
- [x] **[T2]** Coach's finish cancels the rest-done alert ((aw), built 2026-10-06): log a working set so the
  rest timer starts, close the logger, finish through Coach, background the app → no "Rest complete". A control
  test first showed that "Rest complete" does arrive when nothing cancels it.
  signed off: 2026-10-06 / operator's physical device
- [x] **[T2]** Coach's discard cancels the rest-done alert ((aw), built 2026-10-06): the same, discarding
  through Coach → no "Rest complete".
  signed off: 2026-10-06 / operator's physical device
- [x] **[T2]** The logger's own finish still cancels it ((aw), built 2026-10-06): the same, finishing in the
  logger → no "Rest complete" (unchanged behaviour, now through the shared executor).
  signed off: 2026-10-06 / operator's physical device
- [x] **[T2]** A copy ends when its workout is finished on a screen ((bk), built 2026-10-06): a copy started
  through Coach, one set confirmed, the workout finished in the logger, a new workout started on Today → Coach
  showed no "Copy paused.", no Continue copy, and offered nothing from the old copy.
  signed off: 2026-10-06 / operator's physical device
- [x] **[T2]** A copy ends when its workout is discarded on a screen ((bk), built 2026-10-06): the same,
  discarding the workout instead of finishing it.
  signed off: 2026-10-06 / operator's physical device
- [x] **[T2]** Custom-exercise increment in the user's unit ((bg), built 2026-10-06): with the app set to lbs,
  increments of 3 and 5 lbs were set through Coach.
  signed off: 2026-10-06 / operator's physical device
- [x] **[T2]** Custom-exercise rest outside the screen's steps ((bg), built 2026-10-06): a 100-second rest was
  refused, and the rest moves in 15-second steps.
  signed off: 2026-10-06 / operator's physical device
- [x] **[T2]** The "already active" card reads local time ((bh), built 2026-10-06): with a workout active, ask
  Coach to start another → the card reads "A workout is already active (started <your local start time>)." —
  never ISO or UTC.
  signed off: 2026-10-06 / operator's physical device
- [x] **[T2]** Coach repeats the start in local time ((bh), built 2026-10-06): ask Coach "when did I start this
  workout?" → it answers in local time, never UTC or ISO — model behaviour on the real prompt.
  signed off: 2026-10-06 / operator's physical device
- [x] **[T2]** Copy-override trust guard (Fix 1, built 2026-09-24; reworded in c7f630e, 2026-10-04): ask Coach
  for a copy that CHANGES a source set (a different load, reps, RIR, set type or variation) → Coach says plainly
  that the copy reproduces each source set exactly and the change can't be part of it, and does not agree, claim
  success or offer a later edit; ask for an EXTRA set during the copy → it is allowed, and logged as an extra —
  model behaviour on the real prompt.
  original wording (reworded 2026-10-06 — the guard now refuses only a CHANGE to a source set and allows extras, c7f630e): "**[T2]** Copy-override trust guard (Fix 1, built 2026-09-24): ask Coach for a copy WITH a per-set change → Coach says plainly that per-set changes aren't applied, and does not agree, claim success or offer a later edit — model behaviour on the real prompt."
  signed off: 2026-10-10 / operator's physical device (phone sitting 4) — Coach plainly refused a change to a source set, and allowed an extra.
- [x] **[T2]** Confirmed-row legibility (5.3c follow-up (c), confirmed half, built 2026-09-25): confirm a few
  cards → each confirmed row reads verb + summary (for example "Logged — Dip: BW × 7 · warmup"), not a bare
  "Logged" — confirmed on the real tap path.
  signed off: 2026-10-10 / operator's physical device (phone sitting 4) — confirmed rows read verb plus summary.
- [x] **[T2]** log_set variationKey validation (Issue 1 step 1, built 2026-09-30): sets Coach logs land in
  the right variation, with no phantom bucket in History or Progress; a key that changes meaning is refused,
  not stored — model-supplied keys on the real prompt.
  signed off: 2026-10-10 / operator's physical device (phone sitting 4) — sets logged through Coach landed under the right variation, with no stray entry in History or Progress.
- [x] **[T2]** Validator consistency (built 2026-10-01): ask Coach to add an exercise to a routine without
  naming a required variation choice → it asks or is refused, and never fills in a default — model
  behaviour on the real prompt.
  signed off: 2026-10-10 / operator's physical device (phone sitting 4) — asked to add a variation exercise to a routine without naming the variation, Coach asked, and never picked one.
- [x] **[T2]** FitLog cleans up its own temporary files ((bs), built 2026-10-10, a9640e9) — real files in the
  app's container, which the simulator can't stand in for. Every download is read-only (devicectl):
  (1) BEFORE the new build is installed, Claude Code downloads the app-data container; (2) the operator installs
  the build and launches FitLog once; (3) Claude Code downloads it again → `tmp/` holds none of the old export
  copies (`fitlog-backup-<date>/`, `fitlog-backup-<date>.json`), the Coach feedback exports or the 2026-08-01
  recording temp; `VoiceNotes/` and the pre-restore snapshots are byte-identical to step 1's, and the store's row
  counts are unchanged; (4) the operator exports a backup and finishes the share; (5) a third download → that
  export's copy is gone.
  signed off: 2026-10-11 / operator's physical device — three app-data container copies compared by the Reader — before the new build, after installing it and opening FitLog once, and after an export and its share. All 37 leftovers in `tmp/` — about 100 MB of export copies, Coach feedback exports and one unfinished recording — were removed on the first launch; iOS's `TemporaryItems/` was kept; `VoiceNotes/` (61 files) and the pre-restore snapshots were byte-identical, and every user-data table's rows were unchanged; after the share, no export copy remained. Note: 17 unrated Coach turns were removed in the same window by the turn-log retention prune (agent-layer A44), which was due — not by the clean-up.

## Retired and moved checks

Checks taken out of the pending lists by the operator's decisions of 2026-10-06. Each keeps its original
wording, verbatim, with its reason and its new home.

- **Phase 3 · iCloud backup Build B — RETIRED, 2026-10-10, recorded as a known limitation** (operator decision
  2026-10-10). Original: "**[T2]** Download-gate (if inducible): restore on a device where the backup isn't yet downloaded → the "Downloading backup…" path completes before restore runs." Reason: FitLog's backup is not visible in the Files app, so the 2026-10-06 method
  (remove the downloaded copy there) could not be used, and there is no other safe way to create a
  not-yet-downloaded backup on a single device without risking data. The download-gate logic is covered by
  `ICloudBackupTests` (~:102–138). KNOWN LIMITATION: the "Downloading backup…" path is not device-verified. New
  home: this entry.
- **Phase 3 · Voice-note transcription fix — RETIRED, 2026-10-06 (overtaken).** Original: "**[T2]** Record a
  LONG voice note (several sentences, well past the length that previously truncated) → the FULL text
  transcribes, not just the last few words. (Genuine on-device Speech recognition = Tier 2.)" Reason: truncation
  was found duration-independent, and best-effort transcription was accepted (`docs/decisions.md` 2026-08-05).
  New home: none — the streaming fix that would revive it is PARKED in `docs/roadmap.md`.
- **Phase 3 · iCloud backup Build A — RETIRED, 2026-10-06, recorded as a known limitation.** Original: "**[T2]**
  Storage-full / write-failure surfacing if inducible (blocking alert for actionable, toast for transient)."
  Reason: storage-full can't practically be induced, and a quota failure during the background upload is never
  seen by the app. KNOWN LIMITATION: iCloud's background upload is not observed (`docs/features/settings-export.md`,
  "Surfacing (IC6)"), so a quota failure there is never shown to the user; a write failure in the app is a
  toast. New home: this entry.
- **Phase 2 · the wrist-temperature read — MOVED, 2026-10-06, to `docs/roadmap.md` known issues, as one item**
  (Phase 2 item c). Reason: an external read-access issue, not a pass/fail check; the wrist checks are blocked
  by it. Originals:
  - Carried-forward / open: "Wrist-temperature read-access issue — real nightly wrist-temp data exists in Apple
    Health but a direct query returns count=0 to the app (resting-HR control returns 90 on the identical path) —
    external read-access/availability, device-only to investigate."
  - HealthKit — Stage 4, which is wrist-only, so it moves entirely: "Wrist temp reads as a sensible absolute, no
    invented comparison — needs real wrist-temp data."
  - HealthKit — honest empty-state copy + overnight window: "Wrist temp shows a value, or if still empty the
    LOGGED query error is captured — real Health reads are device-only."
  - The same build, its wrist half only: "Sleep + wrist temp both resolve "last night" for an overnight sample —
    needs real overnight samples." Its SLEEP half stays pending, reworded.
- **Phase 2 · the primer flash on Deny — MOVED, 2026-10-06, to `docs/roadmap.md` known issues** (Phase 2 item
  d). Original: "Primer-flash-on-Deny (cosmetic) — the primer briefly re-appears for a split second during the
  Deny transition before landing on Today — a visual transition-timing artifact the gate can't see." Reason: an
  open cosmetic issue, not a pass/fail check.
- **Phase 2b · Tooling — screenshots the regen script CANNOT produce — REMOVED, 2026-10-06, as a duplicate.**
  Original: "Readiness card CONNECTED triad on Home — STILL device-only: it needs real HealthKit values a
  simulator can't produce, so it is NOT captured by `HomeScreenshotTests` (those show the honest non-connected
  state). Capture by hand on a device if a connected-state shot is ever wanted." Reason: a duplicate (a subset)
  of Phase 2's "HealthKit CONNECTED-state screenshots" check. New home: that check, still pending.
- **Phase 3 · iCloud backup Build A — MOVED, 2026-10-06, to `docs/roadmap.md` release readiness.** Original:
  "**[T2]** RELEASE build carries the iCloud entitlement (currently only the Debug config does — see
  decisions.md 2026-08-07 "Known infra gap"); confirm a Release/TestFlight build can back up to iCloud."
  Reason: it blocks the App Store, not Phase 3; release readiness already tracks the Release iCloud entitlement
  gap (Phase 3/4 carry (b)). New home: "Release-entitlement reconcile" in `docs/roadmap.md`.
