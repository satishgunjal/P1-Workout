# Device sign-off

What the `/gate` cannot prove, per phase, and where each phase's sign-off stands. The gate proves the build,
the unit tests and the UI smoke tests; it cannot feel a haptic, tap a notification, drive a system permission
sheet, read a real Apple Watch, or show how the model behaves on a real phone. This file holds the CURRENT
state only: the rule, a per-phase summary, every check of a phase whose sign-off is open (pending, or ticked by
reference), the checks recorded for the work still in progress, and the checks retired or moved out, with their
original wording. Ticked checklists of signed-off phases live in
[`archive/device-signoff-2026-10-06.md`](archive/device-signoff-2026-10-06.md) (the full file as it stood on
2026-10-06) and, for Phases 2, 2b and 3,
[`archive/device-signoff-phases-2-2b-3-2026-10-12.md`](archive/device-signoff-phases-2-2b-3-2026-10-12.md); the
reasoning behind each sign-off is in `docs/decisions.md` under its date.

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
| Phase 2 — HealthKit + Notifications | **signed off 2026-10-12** — every check ticked, retired or moved. On 2026-10-12, the passive two-hour stale-alert test passed on the phone. On 2026-10-10, phone sitting 3 ticked the 9 HealthKit checks (real Watch data), including the routing check's granted half and the hand-captured connected-state screenshots, and resolved the deep-link finding. On 2026-10-10, phone sitting 1 ticked 7 rest-timer and notification checks. On 2026-10-08, 8 Tier-1 checks were cleared in the simulator by Claude Code. On 2026-10-06 (operator decisions), 2 were ticked by reference and 4 moved to the roadmap's known issues; 1 was ticked earlier, 2026-07-27, simulator. Built 2026-07-28 and closed then on a green gate, before this checklist was seeded | [archive](archive/device-signoff-phases-2-2b-3-2026-10-12.md) → "Phase 2" |
| Phase 2b — Routines + Voice notes | **signed off 2026-10-12** — every check ticked, retired or moved. On 2026-10-12, the schema-guard clear was verified live through the git pre-commit hook, after a real JSON export. On 2026-10-12, the re-test sitting ticked the History variation-delete and the two orphan-sweep checks, settled from a container comparison. On 2026-10-11, the "Audio unavailable" Tier-1 check was cleared in the simulator by Claude Code. On 2026-10-10, phone sitting 2 ticked 16 voice-note checks — 14 by eye, 2 from a before/after container comparison. On 2026-10-10, phone sitting 1 ticked the Routines Build 2 re-test and the black-screen regression check. On 2026-10-09, the tooling checks were verified live through the git pre-commit hook; two earlier ticks by reference rested on blocks that never happened, and were withdrawn and re-verified. On 2026-10-08, its 3 Tier-1 checks were cleared in the simulator by Claude Code. On 2026-10-06 (operator decisions), 2 were ticked by reference and 1 removed as a duplicate. Routines Build 1 signed off 2026-08-02; Routines Build 2's record conflict was resolved by the re-test, 2026-10-10 | [archive](archive/device-signoff-phases-2-2b-3-2026-10-12.md) → "Phase 2b" |
| Phase 3 — Security & Backup | **signed off 2026-10-10** — every check ticked, retired or moved. On 2026-10-10, phone sitting 4 ticked the single-latest iCloud overwrite, and the iCloud download-gate check was retired as a known limitation (operator decision; see "Retired and moved checks"). On 2026-10-08, its 3 Tier-1 checks (Backup B2) were cleared in the simulator by Claude Code. The Tier-2 security and backup checks were signed off 2026-08-08 (Face ID, C1, file protection, local and iCloud backup, CRUD toast, undo). The close named as non-blocking carry (e) the minor untested Tier-1/edge checks — here the three Backup B2 checks, the single-latest iCloud overwrite and the iCloud B download-gate. On 2026-10-06 (operator decisions), three transcription checks were ticked by reference from the 2026-08-05 root-cause entry; the long-note transcription and storage-full checks were retired; and the RELEASE-build iCloud check (carry (b)) moved to the roadmap's release readiness | [archive](archive/device-signoff-phases-2-2b-3-2026-10-12.md) → "Phase 3" |
| Phase 4 — Schema expansions | signed off 2026-08-10 (the v8→v10 migration on the real device store) | archive → "Phase 4" |
| Phase 5.1 — Foundations + note analysis | signed off by the 5.1 close, 2026-08-18 (a real API turn on an iPhone 16 Pro Max); recorded in `docs/decisions.md` 2026-08-18, no checklist section | — |
| Phase 5.2 — Coach (read) | signed off 2026-09-18 (Build 8a, all 3 checks, iPhone 16 Pro Max, iOS 26.6) | archive → "Phase 5.2" |
| Phase 5.3 — Command layer + write tools | signed off 2026-09-18 (11 checks, iPhone 16 Pro Max, iOS 26.6) | archive → "Phase 5.3" |
| Phase 5.3b — Routines + custom-exercise writes | signed off 2026-09-19 (9 checks) | archive → "Phase 5.3b" |
| Phase 5.3c — Multi-step continuation + copy | signed off 2026-09-24 (6 checks) | archive → "Phase 5.3c" |
| Phase 5 — work since the 5.3c close | **in progress** — 38 verifications recorded, 2 checks pending. On 2026-11-09, the alternation helper added two checks (Today offers only the due routine and it alternates week to week; VoiceOver reads "Due today" in the + menu). On 2026-10-26, the last five were signed off on the phone: the sleep fix, the sleep info icon, the portrait lock, the re-record and deleting a workout with a voice note. On 2026-10-17, the fail-safe orphan sweep was signed off on the phone. On 2026-10-14, (db) — Coach's traffic never written to disk — was signed off on the phone. On 2026-10-11, FitLog's own temp-file clean-up, (bs), was signed off on the phone. Every earlier check was signed off by 2026-10-10 (phone sitting 4 ticked the last four Coach checks) | Below |
| Phase 5.4 — the Readiness card | **in progress** — 180 verifications recorded, 25 checks pending. On 2027-01-02, the operator's phone test signed off all ten of wrong-numbers' section-12 checks: a quarter kilogram shown exactly in the field, the row, History and Progress with the unit in kg; a barbell set edited with Dumbbell picked, the card not saying "Per hand" and the weight kept when only the reps changed; the variation sheet's "Last time" line with the same words as the block on the logger; Coach logging bodyweight pull-ups without a number as "BW × 8", with that day's point on the added-load chart; the repair of an older workout's "— × 8" to "BW × 8" with its volume unchanged; Progress with straight lines, the same numbers and no wait; Stats with the same rest and notes lists; the alert "Rename a variation" shown for "Grip" and "grip" in Settings; Coach refusing two variations with the same name in plain words; and a restore of the latest backup with no "— × …" on bodyweight pull-ups and dips. On 2027-01-02, wrong-numbers added its ten section-12 checks at its last slice (a quarter kilogram shown exactly in the field, the row, History and Progress with the unit in kg; a barbell set edited with Dumbbell picked, the card not saying "Per hand" and the weight kept when only the reps change; the variation sheet's "Last time" line with the same words as the block on the logger; Coach logging bodyweight pull-ups without a number as "BW × 8", with today's point on the added-load chart; an older workout's "— × 8" reading "BW × 8" with its volume unchanged; Progress with straight lines, the same numbers and no wait; Stats with the same rest and notes lists; the alert "Rename a variation" for "Grip" and "grip" in Settings; Coach refusing two variations with the same name in plain words; and a restore of the latest backup with no "— × …" on bodyweight pull-ups and dips). On 2027-01-02, the operator's phone test signed off all eight of speed-health-coach-tabs' section-12 checks: the recording of three launches, the blocked time at opening and no long freeze; the recording of two minutes of taps, Coach opening and closing and the way back to Today with no long freeze, and no Health calculation on the main thread; the Readiness detail showing the same verdict and figures as before the build; a fresh card in the morning, "Read at" staying within five minutes and moving on a pull and after ten minutes away; Coach opening at the newest message, the earlier exchanges coming at the top, back to the very first; Coach following a long answer at the bottom and staying put when scrolled up; the elapsed time on Today right at once and counting every second, and how quick the logger feels; and the tabs keeping an open detail and a picked range through Coach, and the logger through a lock. On 2027-01-02, speed-health-coach-tabs added its eight section-12 checks at its last slice (the recording of three launches, the blocked time at opening and no long freeze; the recording of two minutes of taps, Coach opening and closing and the way back to Today with no long freeze, and no Health calculation on the main thread; the Readiness detail showing the same verdict and figures as before the build; a fresh card in the morning, "Read at" staying within five minutes and moving on a pull and after ten minutes away; Coach opening at the newest message, the earlier exchanges coming at the top, back to the very first; Coach following a long answer at the bottom and staying put when scrolled up; the elapsed time on Today right at once and counting every second, and how quick the logger feels; and the tabs keeping an open detail and a picked range through Coach, and the logger through a lock). On 2027-01-01, the operator's phone test signed off all eleven of trust-fixes' section-12 checks: with the debug switch "Fail the next save" on, a Log Set that failed, the message staying, no rest, the RIR kept, and the second tap saved; the message still there after Control Center and after a lock, gone by a tap, the operator naming no problem; a Save Workout and a Start that failed once each, then worked; a finish through Coach that failed once, the card staying, then worked; a recording stopped before another exercise was picked, staying on its own exercise; a recording stopped just before Save Workout, playing in History with its text; a recording kept after Close, after Finish and after the Home screen; Control Center leaving a recording running, and the real reason shown when a recording could not start during a phone call; another app's music normal after a voice note had played; the line under a gray Log Set and Update for a band set with no label; and VoiceOver reading the message and closing it. On 2027-01-01, trust-fixes added its eleven section-12 checks at its last slice (with the debug switch "Fail the next save" on, a Log Set that fails: the message that stays, no rest, the RIR kept, and the second tap saved; the message still there after Control Center and after a lock, gone by a tap, and whether it bothers the operator that it covers Close and Finish; a Save Workout and a Start that fail once each, then work; a finish through Coach that fails once, the card staying, then works; a recording stopped before another exercise is picked, staying on its own exercise; a recording stopped just before Save Workout, playing in History with its text; a recording kept after Close, after Finish and after the Home screen; Control Center leaving a recording running, and the real reason when a recording cannot start during a phone call; another app's music normal after a voice note has played; the line under a gray Log Set and Update for a band set with no label; and VoiceOver reading the message and closing it). On 2026-12-30, the operator's phone test signed off all ten of coach-finds-things-and-talks' section-12 checks: "what is 85% of my bench one-rep max?" and then "what is twice that?", both answered, the starting figure named and no refusal; "what is 60 kilos in pounds?", 132.5 lbs, the number the app shows for that weight everywhere else; "how was Monday's workout?", "show my last leg day" and "my last workout with squats", each time the workout meant, and a question on a day with two workouts; "add dips to push day" with two routines whose names begin "Push Day", Coach asking which and not picking, and a routine the operator does not have, Coach saying there is none; "log ohp 95 for 5" and "log chins, bodyweight, for 8", the cards naming Overhead Press and Pull-up and Coach still asking the pull-up's grip; a set asked for, no sentence above the card or one short one saying what it assumed, nothing saying "logged" before the tap; Confirm on a one-card request, the card turning into "Logged — …" and Coach adding nothing, then "start a workout and log three sets", the second card still coming after the first Confirm — the bet of the feature; "how was Monday's workout?" and three more questions, no "Let me check" opening and no "Want me to…" ending, a record said in one plain sentence; App Lock off, a restore, the units and Apple Health asked for, each time one sentence saying Coach can't and naming the right place in Settings; and a question stopped while it says "Thinking…", the question back in the box with "Stopped — your question is back in the box." and the keyboard down. On 2026-12-30, coach-finds-things-and-talks added its ten section-12 checks at its last slice ("what is 85% of my bench one-rep max?" and then "what is twice that?", both answered, the starting figure named and no refusal; "what is 60 kilos in pounds?", 132.5 lbs, the number the app shows for that weight everywhere else; "how was Monday's workout?", "show my last leg day" and "my last workout with squats", each time the workout meant, and a question on a day with two workouts; "add dips to push day" with two routines whose names begin "Push Day", Coach asking which and not picking, and a routine the operator does not have, Coach saying there is none; "log ohp 95 for 5" and "log chins, bodyweight, for 8", the cards naming Overhead Press and Pull-up and Coach still asking the pull-up's grip; a set asked for, no sentence above the card or one short one saying what it assumed, nothing saying "logged" before the tap; Confirm on a one-card request, the card turning into "Logged — …" and Coach adding nothing, then "start a workout and log three sets", the second card still coming after the first Confirm — the bet of the feature; "how was Monday's workout?" and three more questions, no "Let me check" opening and no "Want me to…" ending, a record said in one plain sentence; App Lock off, a restore, the units and Apple Health asked for, each time one sentence saying Coach can't and naming the right place in Settings; and a question stopped while it says "Thinking…", the question back in the box with "Stopped — your question is back in the box." and the keyboard down). On 2026-12-30, the operator's phone test signed off all nine of coach-figures-from-the-app's section-12 checks: in a workout, "log bench 225 for 5" and then "log 100 kilos for 5", the cards reading 225 lbs and 220.5 lbs and no sum in Coach's answer; after the update, any question, the consent asked once more with its sentence naming body weight, and the answer after Allow; "how does December compare with November?", the two periods' dates, the change in percent and December's workout count as History shows it; "how many sets did I do each week this month?", the weeks matching what the operator trained; "where am I?" mid-workout, the working sets and the volume the logger's totals strip shows; a set heavier than ever and "was that a record?", yes and which kind, and no after a set that only equals it; "when did I set my bench record?", the first day the operator reached that weight; "what has my weight done since November?", the first and last weight and the difference with no judgement, then "delete the weigh-in from this morning", a red card with the weight, date and time and the weigh-in gone from Analytics after Confirm; and Progress on 1M, 3M and 1Y looking as before, the Workouts figure for 1M one the operator can count in History. On 2026-12-30, coach-figures-from-the-app added its nine section-12 checks at its last slice (in a workout, "log bench 225 for 5" and then "log 100 kilos for 5", the cards reading 225 lbs and 220.5 lbs and no sum in Coach's answer; after the update, any question, the consent asked once more with its sentence naming body weight, and the answer after Allow; "how does December compare with November?", the two periods' dates, the change in percent and December's workout count as History shows it; "how many sets did I do each week this month?", the weeks matching what the operator trained; "where am I?" mid-workout, the working sets and the volume the logger's totals strip shows; a set heavier than ever and "was that a record?", yes and which kind, and no after a set that only equals it; "when did I set my bench record?", the first day the operator reached that weight; "what has my weight done since November?", the first and last weight and the difference with no judgement, then "delete the weigh-in from this morning", a red card with the weight, date and time and the weigh-in gone from Analytics after Confirm; and Progress on 1M, 3M and 1Y looking as before, the Workouts figure for 1M one the operator can count in History). On 2026-12-29, the operator's phone test signed off all four of coach-stops-ghost-screen-corrections' section-12 checks: a finished workout opened from History, deleted through Coach's red card and Coach closed, the History list showing with the workout gone and no empty workout screen, and the same once more from Today's Last Workout card; a big question in a long conversation, no "Stopped before finishing" line under a finished answer; a set logged between two questions about one exercise and about ten questions in all, Coach giving the new figure without announcing a correction where nothing was wrong; and Developer Tools' "Last turn" after the big question, an ordinary question still about 5 cents and the big one not costing too much. On 2026-12-29, coach-stops-ghost-screen-corrections added its four section-12 checks at its last slice (a finished workout opened from History, deleted through Coach's red card and Coach closed, the History list showing with the workout gone and no empty workout screen, and the same once more from Today's Last Workout card; a big question in a long conversation, no "Stopped before finishing" line under a finished answer, and the "Debug: stopped by …" line read if one shows; a set logged between two questions about one exercise and about ten questions in all, Coach giving the new figure without announcing a correction where nothing was wrong; and Developer Tools' "Last turn" after the big question, an ordinary question still about 5 cents and whether the big one cost too much). On 2026-12-28, the operator's phone test signed off all thirteen of coach-cards-whole-request's section-12 checks: a routine with three exercises asked for at once, one card in the user's order and one short sentence after Confirm; a routine named without its variations, one question for both exercises and no card before the answer; a warm-up and three sets asked for at once, one card with four numbered lines and the four sets in the logger; a typed "yes" to a set card, Coach saying to tap Confirm and no second card; a Cancel and then "do it with 105 instead", the first card dimmed with "Cancelled — nothing was changed." and a new card with 105; a workout started and three sets asked for, one sets card after the start card; three sets and a note asked for together, two cards, the sets card and the note card; a real workout with a note or a recording deleted, the red card's date, exercises, set count and notes or recordings, still there after Cancel and gone with its recording after Confirm; one exercise of a workout of two or more deleted, the red card naming only it and the other exercises kept; the only set of an exercise in a finished workout, the red exercise card offered and no pointer to History; a day with two workouts, Coach asking which before any card; a red card in dark mode at the operator's text size, the trash icon and red Confirm reading as a delete and every other card as before; and a long cancelled card in the conversation. On 2026-12-28, coach-cards-whole-request added its thirteen section-12 checks at its last slice (a routine with three exercises asked for at once, one card in the user's order and one short sentence after Confirm; a routine named without its variations, one question for both exercises and no card before the answer; a warm-up and three sets asked for at once, one card with four numbered lines and the four sets in the logger; a typed "yes" to a set card, Coach saying to tap Confirm and no second card; a Cancel and then "do it with 105 instead", the first card dimmed with "Cancelled — nothing was changed." and a new card with 105; a workout started and three sets asked for, one sets card after the start card; three sets and a note asked for together, two cards, and whether two cards bother the operator; a real workout with a note or a recording deleted, the red card's date, exercises, set count and notes or recordings, still there after Cancel and gone with its recording after Confirm; one exercise of a workout of two or more deleted, the red card naming only it and the other exercises kept; the only set of an exercise in a finished workout, the red exercise card offered and no pointer to History; a day with two workouts, Coach asking which before any card; a red card in dark mode at the operator's text size, the trash icon and red Confirm reading as a delete and every other card as before; and a long cancelled card, whether it clutters the conversation). On 2026-12-28, the operator's phone test signed off all ten of coach-copy-one-card's section-12 checks: "copy Monday's workout" alone, one question about the final note and the minutes and no card yet; everything said at once, one card with the right set changed, History showing the copy under today and Monday unchanged; a skipped set marked "— left out" and missing after Confirm; "keep the note, same as Monday" giving Monday's note and minutes; a correction to the wrong set, a new card and the old one out of date with no buttons; no card while a workout is active; an extra set or a grip change refused and never claimed; the longest workout's card readable at the operator's text size, Confirm and Cancel reachable and the "Copied — …" line reading well; one short sentence and nothing unasked after a Confirm; and Stats and Progress counting the copy on today with the stated minutes, Monday unchanged. On 2026-12-28, coach-copy-one-card added its ten section-12 checks at its last slice ("copy Monday's workout" alone, one question about the final note and the minutes and no card yet; everything said at once, one card with the right set changed, History showing the copy under today and Monday unchanged; a skipped set marked "— left out" and missing after Confirm; "keep the note, same as Monday" giving Monday's note and minutes; a correction to the wrong set, a new card and the old one out of date with no buttons; no card while a workout is active; an extra set or a grip change refused and never claimed; the longest workout's card readable at the operator's text size, Confirm and Cancel reachable and the "Copied — …" line reading well; one short sentence and nothing unasked after a Confirm; and Stats and Progress counting the copy on today with the stated minutes, Monday unchanged). On 2026-12-27, the operator's phone test signed off all nine of coach-claude-default's section-12 checks: Developer Tools' Provider reading "Anthropic" and Model `claude-sonnet-5-6`, or one pick of "Anthropic" over an earlier stored OpenAI pick; a question about the operator's own training, the prompt once naming Anthropic's Claude API if Anthropic was never allowed on the phone, and the answer streaming in with real numbers; a question that needs several look-ups, with no "Coach couldn't answer"; a long question, the answer arriving whole; "What is my pull-up one-rep max?" with no worked-out figure and the best set named; two questions about ten minutes apart, the second showing cache-read tokens in the Anthropic Console; a copy with "Skip this set" once, Coach offering the next set by itself; "how ready am I today?", Health data allowed for Anthropic on the card if asked, the earlier conversation perhaps no longer used by Coach and nothing deleted from the screen; and OpenAI chosen on Developer Tools and one question, then Anthropic again and one more. On 2026-12-27, coach-claude-default added its nine section-12 checks at its last slice (Developer Tools' Provider reading "Anthropic" and Model `claude-sonnet-5-6`, or one pick of "Anthropic" over an earlier stored OpenAI pick; a question about the operator's own training, the prompt once naming Anthropic's Claude API if Anthropic was never allowed on the phone, and the answer streaming in with real numbers; a question that needs several look-ups, with no "Coach couldn't answer"; a long question, the answer arriving whole; "What is my pull-up one-rep max?" with no worked-out figure and the best set named; two questions about ten minutes apart, the second showing cache-read tokens in the Anthropic Console; a copy with "Skip this set" once, Coach offering the next set by itself; "how ready am I today?", Health data allowed for Anthropic on the card if asked, the earlier conversation perhaps no longer used by Coach and nothing deleted from the screen; and OpenAI chosen on Developer Tools and one question, then Anthropic again and one more). On 2026-12-18, the operator's phone test signed off all eight of workout-stored-day's section-12 checks: the new build installed over the old app in its own time zone, History's day matching the calendar for one known workout; the first two workouts reading their stored days; the session detail, Today's "Last Workout" card and "Earlier" rows and Analytics' notes saying the same day as History; History's "This Week" and Today's "N workouts this week" agreeing with the calendar's week dots; no History row's day later than the row above it; the logger's "Last time · …" naming the same day as History, "Today" only for today's row; and Coach naming each workout by History's day, its card for a change carrying that same day. On 2026-12-18, workout-stored-day added its eight section-12 checks at its last slice (the new build installed over the old app in its own time zone, History's day matching the calendar for one known workout; the first two workouts reading their stored days; the session detail, Today's "Last Workout" card and "Earlier" rows and Analytics' notes saying the same day as History; History's "This Week" and Today's "N workouts this week" agreeing with the calendar's week dots; no History row's day later than the row above it; the logger's "Last time · …" naming the same day as History, "Today" only for today's row; and Coach naming each workout by History's day, its card for a change carrying that same day). On 2026-12-18, the operator's phone test signed off all eleven of priority-one-workout-name's section-12 checks: a backup exported and the new build installed over the old app, the data all there; "P1 Workout" whole under the icon; Today's "Priority One Workout" whole on one line at the operator's text size, and "P1 Workout" at the largest; "Priority One Workout is locked" whole with App Lock, Face ID or the passcode opening it; the version line at the bottom of Settings whole; Coach naming the app "Priority One Workout", never "FitLog", with no new permission asked; Back Up to iCloud ending with today's date; the pre-update backup added with nothing doubled; iOS Settings listing "P1 Workout" and the app's paths right; and one look at the History calendar, staying still. On 2026-12-18, priority-one-workout-name added its eleven section-12 checks at its last slice (a backup exported and the new build installed over the old app, the data all there; "P1 Workout" whole under the icon; Today's "Priority One Workout" whole on one line at the operator's text size, and "P1 Workout" at the largest; "Priority One Workout is locked" whole with App Lock, Face ID or the passcode opening it; the version line at the bottom of Settings whole; Coach naming the app "Priority One Workout", never "FitLog", with no new permission asked; Back Up to iCloud ending with today's date; the pre-update backup added with nothing doubled; iOS Settings listing "P1 Workout" and the app's paths right; and one look at the History calendar's known flicker). On 2026-12-15, the operator's phone test signed off all eleven of coach-health-readiness's section-12 checks: with Health Data not yet allowed, "Am I ready to train today?", the card naming the provider and, after Allow, the Readiness screen's verdict, reasons and figures; a second "How did I sleep last night?" starting as fast as a workout answer, its re-read line settling; one short follow-up when a late Watch sync changed the card; the last week's "take it easier" days matching the "Last 7 days" strip; no not-a-doctor line on a reported figure and one on an answer that interprets; no "Remember this?" card after a Health answer; Not now answering from workouts only; Turn Off emptying the conversation at once; Workout Data off bringing back the first prompt; the Health consent kept per provider; and the third ASK starter, the card and the Permissions group at the operator's text size. Slice 3's two checks stay open. On 2026-12-15, coach-health-readiness added its eleven section-12 checks at its last slice (with Health Data not yet allowed, "Am I ready to train today?", the card naming the provider and, after Allow, the Readiness screen's verdict, reasons and figures; the speed of a second "How did I sleep last night?" and its re-read line settling; one short follow-up when a late Watch sync changes the card; the last week's "take it easier" days matching the "Last 7 days" strip; no not-a-doctor line on a reported figure and one on an answer that interprets; no "Remember this?" card after a Health answer; Not now answering from workouts only; Turn Off emptying the conversation at once; Workout Data off bringing back the first prompt; the Health consent kept per provider; and the third ASK starter, the card and the Permissions group at the operator's text size). On 2026-12-15, coach-health-readiness added two checks, run in this order (with Apple Health connected and the Health consent for the chosen provider not yet given, "Am I ready to train today?": the Health data card under the answer with the provider's sentence, Not now showing "Coach can't read your Health data. You can allow it any time." with nothing more sent; then the question again: the card again, Allow showing "Health data allowed" and a new answer that uses today's real readiness). On 2026-12-13, the operator's phone test signed off all nine of coach-claude-provider's checks: a question on Claude with the operator's Anthropic key and `claude-sonnet-5-5`, the prompt once, naming Anthropic's Claude API, and the answer streaming in with the operator's real numbers; a copy on Claude with "Skip this set" and "Continue copy", Coach offering the next set by itself, never answering the marker nor saying the skipped set was logged; one conversation of six or more questions on Claude with a confirmed card in the middle, no "Coach couldn't answer"; a switch to OpenAI and back, no consent prompt either way; Clear under Anthropic with Anthropic chosen, "Coach isn't set up — the AI key is missing or not working." and the OpenAI line still saying a key is stored; `claude-haiku-5-5` and `claude-opus-5-5` each answering; a long table answer on Claude, complete, not stopping in the middle; Developer Tools → Coach Spend's "Last turn" with input, output and reasoning counts above zero and the figure on Settings → Coach gone up; and Developer Tools at the operator's text size, the AI Provider group, both key blocks with their labels and the footnotes readable, nothing cut off. On 2026-12-13, coach-claude-provider added nine checks (a question on Claude with the operator's Anthropic key and `claude-sonnet-5-5`: the prompt once, naming Anthropic's Claude API, and the answer streaming in with the operator's real numbers; a copy on Claude with "Skip this set" and "Continue copy": Coach offering the next set by itself, never answering the marker nor saying the skipped set was logged; one conversation of six or more questions on Claude with a confirmed card in the middle: no "Coach couldn't answer"; a switch to OpenAI and back: no consent prompt either way; Clear under Anthropic with Anthropic chosen: "Coach isn't set up — the AI key is missing or not working." and the OpenAI line still saying a key is stored; `claude-haiku-5-5` and `claude-opus-5-5` each answering; a long table answer on Claude: complete, not stopping in the middle; Developer Tools → Coach Spend's "Last turn" with input, output and reasoning counts above zero and the figure on Settings → Coach gone up; and Developer Tools at the operator's text size: the AI Provider group, both key blocks with their labels and the footnotes readable, nothing cut off). On 2026-12-02, the operator's phone test signed off all eight of coach-edit-finished-workout's checks: a real past workout fixed through Coach in the operator's own words, the card's line starting with that workout's date and showing the right set's old values, the date kept after Confirm, History showing the change and Progress keeping the point on the workout's own day; "log bench 135 for 8" with no workout in progress, no dated card and Coach offering to start a workout; "change set 2 to 9 reps" during a workout, no date and the workout in progress changed as before; a set added to Monday's bench, the dated card, the set last under its exercise in History and the workout keeping its date and its minutes; deleting the only set of an exercise in a past workout, then adding an exercise that workout does not have, no card each time, the answer saying nothing was changed and the first pointing to History; a copy with a change asked mid-copy, no change and no claim of one, the copy keeping its place and finishing exact, then the dated card after the finish; the dated card at the operator's text size, the longer line wrapping, the date readable and Confirm and Cancel in place; and nothing unasked proposed after a past-workout Confirm, two changes asked at once each getting its own dated card. On 2026-12-01, coach-edit-finished-workout added eight checks (a real past workout fixed through Coach in the operator's own words: the card's line starting with that workout's date and showing the right set's old values, the date kept after Confirm, History showing the change and Progress keeping the point on the workout's own day; "log bench 135 for 8" with no workout in progress: no dated card, Coach offering to start a workout; "change set 2 to 9 reps" during a workout: no date, the workout in progress changed as before; a set added to Monday's bench: the dated card, the set last under its exercise in History and the workout keeping its date and its minutes; deleting the only set of an exercise in a past workout, then adding an exercise that workout does not have: no card each time, the answer saying nothing was changed and the first pointing to History; a copy with a change asked mid-copy: no change and no claim of one, the copy keeping its place and finishing exact, then the dated card after the finish; the dated card at the operator's text size, the longer line wrapping, the date readable and Confirm and Cancel in place; and nothing unasked proposed after a past-workout Confirm, two changes asked at once each getting its own dated card). On 2026-11-29, the operator's phone test signed off all eight of history-edit-finished-workout's checks: a real mistake in a past workout fixed in History's edit mode, the card and its totals changing at once, the History row showing the new figures at Back, and Progress's point on the workout's own day, not today; the feel of the path Edit → the set → the sheet → Update → Done for a one-number fix; the sheet with the keyboard up at the operator's text size, the field, the reps and Update reachable and nothing cut off; a pull-up or dip set changed between BW, Added and Assisted and back, the row reading BW, +N or −N; a forgotten set added with "Add Set", landing last in its exercise, the workout keeping its date and its minutes and the History row counting one set more; one set deleted, then the last set of an exercise, "Delete Set?" then "Delete Exercise?" taking the note with it; a weight edited in the most recent workout, Today's Last Workout card showing the new figures at once, and the training-load card; and Coach changing a set during a workout as before, but offering no card for yesterday's workout and saying it has finished. On 2026-11-29, history-edit-finished-workout added eight checks (a real mistake in a past workout fixed in History's edit mode: the card and its totals changing at once, the History row showing the new figures at Back, and Progress's point on the workout's own day, not today; the feel of the path Edit → the set → the sheet → Update → Done for a one-number fix; the sheet with the keyboard up at the operator's text size, the field, the reps and Update reachable and nothing cut off; a pull-up or dip set changed between BW, Added and Assisted and back, the row reading BW, +N or −N; a forgotten set added with "Add Set", landing last in its exercise, the workout keeping its date and its minutes and the History row counting one set more; one set deleted, then the last set of an exercise, "Delete Set?" then "Delete Exercise?" taking the note with it; a weight edited in the most recent workout, Today's Last Workout card showing the new figures at once and the training-load card perhaps catching up only when Today reappears; and Coach changing a set during a workout as before, but offering no card for yesterday's workout and saying it has finished). On 2026-11-28, the operator's phone test signed off all three of settings-backup-row-always-value's checks: FitLog closed completely while signed into iCloud, then opened and Settings opened straight away, the Backup and Restore row never blank, reading "Checking…" and then the backup's date or its state; iCloud Drive switched off for FitLog, or iCloud signed out, the row reading "iCloud Off", and the backup's date again once it was switched back on; and Back Up to iCloud tapped and the main Settings screen opened, the row reading "Preparing…", then "Uploading…", then "Today", as before the feature. On 2026-11-28, settings-backup-row-always-value added three checks (FitLog closed completely while signed into iCloud, then opened and Settings opened straight away: the Backup and Restore row never blank, reading "Checking…" and then the backup's date or its state, with "Checking…" not flashing by too fast to read and no flicker; iCloud Drive switched off for FitLog, or iCloud signed out: the row reading "iCloud Off", and the backup's date again once it is switched back on; and Back Up to iCloud tapped and the main Settings screen opened: the row reading "Preparing…", then "Uploading…", then "Today", as before the feature). On 2026-11-28, the operator's phone test signed off settings-backup-row-busy-value's one check: Back Up to iCloud tapped and the main Settings screen opened at once, the Backup and Restore row never blank, reading "Preparing…", then "Uploading…", then "Today". On 2026-11-27, settings-backup-row-busy-value added one check (Back Up to iCloud tapped on the Backup and Restore screen and the main Settings screen opened at once: its Backup and Restore row never blank, reading "Preparing…", then "Uploading…", then "Today", with no word flashing by too fast to read and no jump). On 2026-11-27, the operator's phone test signed off logger-strip-warmup-count's one check: one warm-up set of Bench Press logged, the line under Log Set reading "Bench Press · 1 warmup set" and ending there, with no dot and dash; then one working set logged, the line reading "Bench Press · 1 set · 1 warmup · " and the volume, on one line at the operator's text size. On 2026-11-26, logger-strip-warmup-count added one check (one warm-up set of Bench Press logged: the line under Log Set reading "Bench Press · 1 warmup set" and ending there, with no dot and dash; then one working set logged: the line reading "Bench Press · 1 set · 1 warmup · " and the volume, on one line, not cut off at the operator's text size). On 2026-11-26, the operator's phone test signed off all three of warmup-set-counts' checks: one warm-up set of Squat logged and the logger closed, Today's "Workout in Progress" card naming Squat and saying "1 warmup set" at once, without reopening FitLog; two working sets of Squat and one warm-up set of Bench Press added, the card naming Squat first, then Bench Press, and "2 sets · 2 warmup" on one line at the operator's text size; and the finish sheet's chips, Squat with "2 sets · 1 warmup" first, then Bench Press with "1 warmup set", the words reading right. On 2026-11-26, warmup-set-counts added three checks (one warm-up set of Squat logged and the logger closed: Today's "Workout in Progress" card naming Squat and saying "1 warmup set" at once, without reopening FitLog; two working sets of Squat and one warm-up set of Bench Press added: the card naming Squat first, then Bench Press, and "2 sets · 2 warmup" on one line, not cut off or wrapped at the operator's text size; and the finish sheet's chips, Squat with "2 sets · 1 warmup" first, then Bench Press with "1 warmup set", the words reading right, then Discard Workout). On 2026-11-22, the operator's phone test signed off all three of logger: a deleted set's numbers, and failed saves' checks: a set of another variation deleted from the edit card mid-workout, the set gone and the input boxes back to the earlier numbers, not the deleted set's; several sets logged, edited and deleted as normal, every save working and no set appearing twice; and a set Coach logged from a confirmed card appearing exactly once, with those numbers. On 2026-11-22, logger: a deleted set's numbers, and failed saves added three checks (a set of another variation or a warm-up deleted from the edit card mid-workout, the input boxes then showing the numbers they had before it was tapped; a few sets logged, edited and deleted as usual, every save working and no set twice; and a set Coach logs from a confirmed card appearing exactly once, with its numbers). On 2026-11-21, the operator's phone test answered all four of automatic iCloud backup's checks "later" (0 good, 4 later), in his words: "This feature will take 3 days to test. I'll update in case any issue. We will sort that later. But let's merge and continue with adding the other features." — all four stay open, `docs/roadmap.md` follow-up (rw). On 2026-11-21, automatic iCloud backup added four checks (Frequency "Daily" with a backup due, then Automatic Backup off and on: a backup starting at once, through "Preparing…", the upload and the tick; FitLog opened from the home screen with a backup due: no lag, and a few seconds later the main Settings screen's Backup and Restore row reading "Today"; scrolling Today straight away for about 10 seconds with "Include voice recordings" on and a backup due: no stutter or freeze; and a workout started with a backup due: no backup until it is finished and FitLog is opened again). On 2026-11-21, the operator's phone test signed off all five of iCloud backup you can watch finish's checks, on the build with its fix round 1 (47820b3): a normal backup watched through "Preparing…", the progress bar and the tick to "Last backed up: Today"; leaving Settings mid-upload and coming back to the upload's progress, then the date; Airplane Mode showing "Waiting to upload", not the orange error, and the upload and the date back online; the main screen's Backup and Restore row reading "Today" after a backup; and the Apple Health row reading "Off" in white and grey, not orange. On 2026-11-21, iCloud backup you can watch finish added five checks (a normal backup watched through "Preparing…", the progress bar and the tick to "Last backed up: Today at …"; leaving Settings during an upload with voice recordings on and coming back; Airplane Mode's "Waiting to upload" and the upload after it; the main screen's Backup and Restore row reading "Today" after a backup; and the Apple Health row reading "Off" in white and grey like the rows around it). On 2026-11-20, the operator's phone test signed off four of the Settings redesign's five checks: the main screen grouped like the iPhone's Settings; Coach, Backup and Restore, Body Weight and Developer Tools each opening and returning smoothly, nothing missing; the Units and Appearance menus feeling natural, the app changing straight away; and Apple Health opening Readiness, as before. The Backup and Restore wording check was answered "later" and stays open — `docs/roadmap.md` follow-up (qj). On 2026-11-20, the Settings redesign added five checks (the main screen's look, grouped like the iPhone's own Settings; tapping into Coach, Backup and Restore, Body Weight and Developer Tools and back; the Units and Appearance menus; the Backup and Restore groups and their footnotes; and Apple Health opening what it opened before). On 2026-11-19, the operator's phone test signed off all four of Settings — safe confirmations and honest weight fields' checks: the restore and Coach-data alerts, each with Cancel and a red action button, Cancel doing nothing; the bar weight staying 35 lbs through a switch to kg and back; a bar typed and closed with a swipe down, still there on reopening; and a body weight typed in lbs, logged after a switch to kg, showing as typed in "Last logged". On 2026-11-19, Settings — safe confirmations and honest weight fields added four checks (the restore and Coach-data alerts on the phone, the bar weight staying 35 lbs through a switch to kg and back, a bar typed and closed with a swipe down, and a body weight typed in lbs and logged after a switch to kg). On 2026-11-18, the operator's phone test signed off both of the detail screen's Refresh spinner checks: a Refresh tap shows the spinner, then the arrow and the new "Read at"; and the short spin as the screen opens feels good. On 2026-11-18, the detail screen's Refresh spinner added two checks (a Refresh tap shows the spinner, then the arrow and the new "Read at"; and how the short spin as the screen opens feels). On 2026-11-09, F3 added six checks (the heart-rate permission line and primer, "Not Now" lasting the session, the night-time resting heart rate on most mornings against Apple Health's, "Read at" with pull-to-refresh and Refresh, how fast the card appears, and how the "(asleep)" row reads), and B6's two verdict checks were retired, superseded by the readiness rubric (see "Retired and moved checks"). On 2026-11-08, the operator's phone checks signed off seven checks: every card state and the "How readiness works" sheet in dark mode, no history in an exported backup, a restore leaving the history in place, the strip with VoiceOver, the Days picker and Today's row following the first day of the week, "+1 more" whole, and the inputs following the "Last time" highlight; the verdicts check was observed (they did not match) and replaced by the readiness rubric's two-week check; the temperature-unit check moved to `docs/roadmap.md` follow-up (mk); and the two checks on when Apple's resting heart rate arrives were retired, answered by a replay (see "Retired and moved checks"). On 2026-11-04, the operator's phone testing of build f9ddaff signed off six checks (recorded afterwards): Today offering a real weekday's routine, the Days picker and Today's row at large text (the locale order stays pending), History's barbell and dumbbell weeks, Squat and Pull-up on their trained variations, the bar field on a unit flip, and the "Last time" block (slice 2a, built 2026-10-27, 36b77cf: the night values, resting heart rate in the morning, the overnight foreground refresh, and wrist temperature's sleep day; slice 2b, built 2026-10-28, dd6bc43: the verdicts against how the operator feels, waiting turning into a verdict, and every card state and the "How readiness works" sheet on the phone; slice 3a, built 2026-10-29, bcf2347: wrist temperature following the iPhone's °C/°F setting; slice 3b, built 2026-10-29, 313f935: signs of strain against how the operator feels, and how often they fire; the daily readiness history, built 2026-11-01, 75b4c48: the v13 migration on the real store (signed off 2026-11-01), a record each morning and after a relaunch, a late Watch sync before 6 PM, no history in an exported backup, a restore leaving it in place, and the strip with VoiceOver; routines linked to weekdays, built 2026-11-01, 5f77be9: the v14 migration on the real store (signed off 2026-11-03), Today offering a real weekday's routine, Today left open across midnight, and the Days picker and Today's row across locales and large text; variation titles, built 2026-11-02, e63467a: History's barbell and dumbbell weeks on the phone, and "+1 more" whole on a three-exercise session; Progress, the bar weight and "Last time", built 2026-11-04, 10974b6: Squat and Pull-up on their trained variations with the details matching, the bar field converting on a unit flip with the stored bar weight checked, and the "Last time" block, its highlight and the seeded weight; bundle B6, built 2026-11-05, d06811b: the strain line only at the new minimum shifts, a +2 bpm day with low HRV reading Take it easier, a big jump still Rest today, when Apple's resting heart rate arrives, and past history days unchanged; the inputs follow the "Last time" highlight, built 2026-11-05, 798ce79: the weight and reps matching the highlighted set and moving with it; the readiness rubric, built 2026-11-08, 3478873: its yellow days against how the operator feels over two weeks; F3, built 2026-11-09, 9ed58a3: the heart-rate permission line, "Not Now" for the session, the night-time resting heart rate on most mornings, "Read at" and refresh, how fast the card appears, and the "(asleep)" row; the Refresh spinner, built 2026-11-18, dff57f5: the spinner on a Refresh tap, and the short spin as the screen opens; Settings — safe confirmations and honest weight fields, built 2026-11-19, 185d28c, 32bf535 and c750d60: the four alerts, the bar weight through a unit change, the swipe-down save, and the body weight through a unit change; the Settings redesign, built 2026-11-19 and 2026-11-20, 84efffa, 1e3d3a5 and 6cc53d2: the main screen's look, the navigation into its four screens and back, the Units and Appearance menus, the Backup and Restore wording, and the Apple Health row; iCloud backup you can watch finish, built 2026-11-21, 8991475, 9b161de and f308d9e: a normal backup watched to its date, leaving Settings during an upload, Airplane Mode, the main screen's Backup and Restore row after a backup, and the Apple Health row's colours when Off; automatic iCloud backup, built 2026-11-21, a57140d, a8cda96 and ac682b7: a backup starting at once from the switch, how the opening feels, scrolling Today during a backup with voice recordings, and no backup during a workout; logger: a deleted set's numbers, and failed saves, built 2026-11-22, 98425fa and 5adc348: a deleted set's numbers mid-workout, the normal log, edit and delete with no set twice, and a set logged by Coach appearing once; warmup-set-counts, built 2026-11-26, 66e3a2c, 3f78474 and 4146735: Today's in-progress card current with one warm-up when the logger closes, the longer count on one line at the operator's text size, and the finish sheet's chips in the order trained, their words reading right; logger-strip-warmup-count, built 2026-11-26, e7adaf4: the strip's line with one warm-up ending after the count, and the line with a warm-up and a working set whole on one line at the operator's text size; settings-backup-row-busy-value, built 2026-11-27, 4d47ae4: the main Settings screen's Backup and Restore row never blank through a backup; settings-backup-row-always-value, built 2026-11-28, 539a340, d9a8ddb and bc7bb70: the row never blank after a cold open, "iCloud Off" with iCloud switched off and the date back once it is on, and a backup's words unchanged; history-edit-finished-workout, built 2026-11-29, a217faf, 2eb5288, c85d02b, 927fd57, 405025f, ac7aeda and 3c94b16: a real past mistake fixed with its date kept, the feel of the edit path, the sheet with the keyboard up, the bodyweight modes in the sheet, a forgotten set added, the two delete questions, Today's cards after an edit, and Coach refusing a finished workout; coach-edit-finished-workout, built 2026-12-01, 97130fb, 1acb06a, 03e5f79, a6b4210 and 1a7173c: a real past workout fixed through Coach with its date kept, no dated card for a plain "log" with no workout in progress, an undated card during a workout, a set added to a past workout, the two refusals, a change asked during a copy, the dated card at the operator's text size, and nothing unasked after a Confirm; coach-claude-provider, built 2026-12-12 to 2026-12-13, aa6692e, 1902782, 1de5e97, f14de51, 007ff67, 1368232, 57e148a, 5f4d9d2, fe515b8 and 1486553: a real answer on Claude with the operator's own numbers after one prompt, a copy on Claude through "Skip this set" and "Continue copy", a long conversation with a confirmed card in the middle, consent kept per provider, the missing-key line after Clear under Anthropic, Haiku and Opus each answering, a long table answer complete, real token counts in Coach Spend, and Developer Tools at the operator's text size) | Below |

## Pending checks

Twenty-seven checks are pending: twenty-five for Phase 5.4, the one open phase sign-off (below), and two for the work since the 5.3c close (in its section). Phases 2 and 2b were signed off on
2026-10-12 and Phase 3 on 2026-10-10; their
completed checklists are archived verbatim in
[`archive/device-signoff-phases-2-2b-3-2026-10-12.md`](archive/device-signoff-phases-2-2b-3-2026-10-12.md). The
checks of the work since the 5.3c close are recorded in the next section. A check retired or moved out of a phase
is listed, with its original wording, its reason, the date and its new home, under "Retired and moved checks" at
the end of this file.

### Phase 5.4 — the Readiness card

Slice 2a (true night-time values, foreground refresh, waiting, and arrows that follow the engine — built 2026-10-27,
36b77cf; `docs/decisions.md` 2026-10-27). Every check is on the operator's physical phone, against real Health data
the simulator can't produce. Its resting-heart-rate-in-the-morning check was retired 2026-11-08 — see "Retired and
moved checks".

- [ ] **[T2]** The night values: over a few nights, FitLog's night HRV, respiratory rate and blood oxygen look right
  against Apple Health and Vitals.
- [ ] **[T2]** The foreground refresh: with FitLog left open overnight, returning to it in the morning picks up the
  night's data after the Watch syncs.
- [ ] **[T2]** Wrist temperature's sleep day: once wrist temperature reads, a real night lands on the right sleep day.

Slice 2b (the Readiness card: colour, verdict, reasons, suggestion and "How readiness works" — built 2026-10-28,
dd6bc43; `docs/decisions.md` 2026-10-28). Every check is on the operator's physical phone, against real Health data.
Its "verdicts plausible over a week" check was observed 2026-11-08 and replaced by the readiness rubric's check below —
see "Retired and moved checks".

- [ ] **[T2]** Waiting: a morning "Waiting for last night's data" turns into a verdict once the Watch syncs.
- [x] **[T2]** Every card state and the "How readiness works" sheet read well on the phone, in dark mode.
  signed off: 2026-11-08 / operator's physical device — the operator's phone checks of 2026-11-08

Slice 3a (temperature in the user's own unit, and the sleep floor as a note — built 2026-10-29, bcf2347;
`docs/decisions.md` 2026-10-29). On the operator's physical phone.

Its temperature-unit check moved to `docs/roadmap.md` follow-up (mk), 2026-11-08 — see "Retired and moved checks".

Slice 3b (signs of strain over several nights — built 2026-10-29, 313f935; `docs/decisions.md` 2026-10-29). On the
operator's physical phone, against real Health data.

- [ ] **[T2]** Signs of strain over real nights: they appear when the operator feels run-down or unwell, and not
  otherwise.
- [ ] **[T2]** False alarms: over an ordinary fortnight, how often signs of strain fire.

The daily readiness history (schema v13 — built 2026-11-01, 75b4c48; `docs/decisions.md` 2026-11-01). The T2 checks
are on the operator's physical phone, against the real store and real Health data.

- [x] **[T2]** After installing, the v13 migration ran on the real store — every workout, routine, note and recording
  still there.
  signed off: 2026-11-01 / operator's physical device — every workout, routine and voice note was still there
- [ ] **[T2]** A record appears each morning and survives a relaunch.
- [ ] **[T2]** A late Watch sync updates that day's record before 6 PM.
- [x] **[T2]** An exported FitLog backup holds no history — inspect `payload.json`.
  signed off: 2026-11-08 / operator's physical device — the operator's phone checks of 2026-11-08
- [x] **[T2]** A FitLog restore leaves the history in place.
  signed off: 2026-11-08 / operator's physical device — the operator's phone checks of 2026-11-08
- [x] **[T1]** The strip, its cells and VoiceOver.
  signed off: 2026-11-08 / operator's physical device — the operator's phone checks of 2026-11-08 — the "Last 7 days" strip reads well with VoiceOver

Routines linked to weekdays (schema v14 — built 2026-11-01, 5f77be9; `docs/decisions.md` 2026-11-01). The T2 checks are
on the operator's physical phone, against the real store.

- [x] **[T2]** After installing this build, the v14 migration ran on the real store — the six routines open with no
  days, and everything else is intact.
  signed off: 2026-11-03 / operator's physical device — all routines present, with their days
- [x] **[T2]** On a real weekday, Today offers the routine assigned to it.
  signed off: 2026-11-04 / operator's physical device — the operator's phone testing of build f9ddaff, reported 2026-11-04 ("everything worked"), recorded afterwards; Start opened it on the routine's first exercise
- [ ] **[T2]** Today left open across midnight.
- [x] **[T1]** The Days picker and Today's row at large Dynamic Type sizes.
  signed off: 2026-11-04 / operator's physical device — the operator's phone testing of build f9ddaff, reported 2026-11-04 ("everything worked"), recorded afterwards; split from the original check "The Days picker and Today's row, in Monday-first and Sunday-first locales, and
  at large Dynamic Type sizes" — the locale order was not checked and stays pending below
- [x] **[T1]** The Days picker and Today's row in Monday-first and Sunday-first locales (the weekday order).
  signed off: 2026-11-08 / operator's physical device — the operator's phone checks of 2026-11-08 — they follow the first day of the week

Variation titles (each exercise's shared variation parts in session titles — built 2026-11-02, e63467a;
`docs/decisions.md` 2026-11-02). On the operator's physical phone, against the real store.

- [x] **[T2]** History shows "Bench Press · Dumbbell" and "Bench Press · Barbell" for the right weeks.
  signed off: 2026-11-04 / operator's physical device — the operator's phone testing of build f9ddaff, reported 2026-11-04 ("everything worked"), recorded afterwards
- [x] **[T2]** A session with three exercises shows "+1 more" whole.
  signed off: 2026-11-08 / operator's physical device — the operator's phone checks of 2026-11-08

Progress, the bar weight and the logger's "Last time" block (built 2026-11-04, 10974b6; `docs/decisions.md` 2026-11-04).
On the operator's physical phone, against the real store.

- [x] **[T2]** Progress shows Squat on High bar and Pull-up on Narrow · Neutral, and each detail opens on the same
  variation.
  signed off: 2026-11-04 / operator's physical device — the operator's phone testing of build f9ddaff, reported 2026-11-04 ("everything worked"), recorded afterwards
- [x] **[T2]** Flipping kg ↔ lbs in Settings converts the bar-weight field, and the operator's stored bar weight is
  checked (it may have been saved in the wrong unit before the fix).
  signed off: 2026-11-04 / operator's physical device — the operator's phone testing of build f9ddaff, reported 2026-11-04 ("everything worked"), recorded afterwards
- [x] **[T2]** The logger's "Last time" block shows the last session's sets, the highlight moves as sets are logged,
  and the weight opens seeded — never 0.
  signed off: 2026-11-04 / operator's physical device — the operator's phone testing of build f9ddaff, reported 2026-11-04 ("everything worked"), recorded afterwards

Bundle B6 — the Readiness method tuned on the operator's real history (built 2026-11-05, d06811b; `docs/decisions.md`
2026-11-05). On the operator's physical phone, against real Health data, over one to two weeks. Its check on when
Apple's resting heart rate arrives was retired 2026-11-08, and its two verdict checks 2026-11-09, superseded by the
readiness rubric — see "Retired and moved checks".

- [ ] **[T2]** The strain line appears only when its detail lines show resting heart rate at least +2 bpm or wrist
  temperature at least +0.2 °C (+0.4 °F) beside another signal.
- [ ] **[T2]** Past days in the history strip are unchanged.

The logger's inputs follow the "Last time" highlight (built 2026-11-05, 798ce79; `docs/decisions.md` 2026-11-05). On the
operator's physical phone, against the real store.

- [x] **[T2]** Opening bench, the weight and reps match the highlighted set, and move with it after each log.
  signed off: 2026-11-08 / operator's physical device — the operator's phone checks of 2026-11-08

The readiness rubric (built 2026-11-08, 3478873; `docs/decisions.md` 2026-11-08). On the operator's physical phone,
against real Health data.

- [ ] **[T2]** Over two weeks, the rubric's yellow days match how you feel (the bet in `docs/decisions.md` 2026-11-08; if they don't, HRV Low's 20% is the next lever).

F3 — the night-time resting heart rate (built 2026-11-09, 9ed58a3; `docs/decisions.md` 2026-11-09). On the operator's
physical phone, against real Health data.

- [ ] **[T2]** After installing, the card shows "Allow heart rate for your morning reading"; tapping it opens the
  primer, and Apple's sheet asks only for heart rate. After allowing, the line is gone.
- [ ] **[T2]** "Not Now" on the primer returns the card to normal for the rest of that session; the line comes back
  after the app is closed and reopened, until heart rate is allowed.
- [ ] **[T2]** On most mornings the resting-heart-rate row has a value by the time you check, and it sits a few bpm
  below Apple Health's own resting heart rate.
- [ ] **[T2]** "Read at" shows the time of the last read; pulling down on Today and the detail screen's Refresh both
  update it.
- [ ] **[T2]** The card appears quickly after opening, even with a long history (follow-up (nm)).
- [ ] **[T2]** The "Resting Heart Rate (asleep)" row reads well, or the taller row bothers you (follow-up (nj)).

The detail screen's Refresh spinner (the Runner's version-2 pilot, (nl) — built 2026-11-18, dff57f5; `docs/decisions.md` 2026-11-18). On the operator's physical phone, against real Health data.

- [x] **[T2]** Open Readiness from the Today card and tap Refresh: the arrow turns into a small spinner, then the arrow comes back and "Read at" shows the new time; if the spinner only flickers and looks like a glitch, say fix now — the simulator's test data refreshes at once or is held forever, so only real Health on the iPhone shows how long a real refresh takes
  signed off: 2026-11-18 / operator's physical device — "Hey, I tested it. It works great. So whenever I uh, click on the my readiness card in the full screen, that detail view, once I create a click on that refresh arrow, yeah, it shows that uh, uh, progress animation and time is getting updated. So it works great."
- [x] **[T2]** Open Readiness from the Today card a few times: the short spin as the screen opens should feel normal, not distracting — how it feels is yours to judge; a test can only prove the spinner is there
  signed off: 2026-11-18 / operator's physical device — "feels good"

Settings — safe confirmations and honest weight fields ((bp), (kp)–(kt), (cb), (dj), (ku) — built 2026-11-19, 185d28c, 32bf535 and c750d60; `docs/decisions.md` 2026-11-19). On the operator's physical phone.

- [x] **[T2]** Settings → Restore from a File: a centred alert "Restore from a File?" with Cancel and a red Restore; tap Cancel and nothing happens. Do the same with Delete All Coach Data and Cancel — the bubble was an iOS 26 look, and only your iPhone shows how the new alert really looks there
  signed off: 2026-11-19 / operator's physical device — "Restore from a File and Delete All Coach Data each showed a centred alert with Cancel and a red action button; Cancel did nothing."
- [x] **[T2]** Set the bar weight to 35 lbs and tap Done; open Settings, switch to kg (it reads 16), tap Done; open Settings again and switch back to lbs: it reads 35, not 35.5 — the gate proves the rule with fixed test values; this is the real flow on your phone
  signed off: 2026-11-19 / operator's physical device — "Bar weight 35 lbs → 16 kg after a switch and Done → back to lbs reads 35, not 35.5."
- [x] **[T2]** Type a new bar weight and close Settings by swiping it down; open Settings again: the new number is there — the swipe on a real phone is yours to feel; the gate only proves a simulated swipe
  signed off: 2026-11-19 / operator's physical device — "A new bar weight closed by swiping Settings down was still there on reopening."
- [x] **[T2]** In Body Weight type your weight in lbs, switch to kg before tapping Log: the number converts; tap Log, switch back to lbs, and "Last logged" shows the weight you typed — the gate proves the rule; this is your real weigh-in flow
  signed off: 2026-11-19 / operator's physical device — "Body weight typed in lbs converted on the switch to kg; after Log, back in lbs, Last logged showed the weight typed."

The Settings redesign — grouped rows, sub-screens, Developer Tools (PRIORITIES.md item 1(b) — built 2026-11-19 and 2026-11-20, 84efffa, 1e3d3a5 and 6cc53d2; `docs/decisions.md` 2026-11-19 and 2026-11-20). On the operator's physical phone.

- [x] **[T2]** Open Settings: one short screen grouped like the iPhone's own Settings, each row's value on the right, and the version line at the bottom — how professional it looks is yours to judge; a test proves only what is on the screen
  signed off: 2026-11-20 / operator's physical device — "The main Settings screen looks good: grouped like the iPhone's Settings."
- [x] **[T2]** Tap into Coach, Backup and Restore, Body Weight and Developer Tools, and back each time: each opens and returns smoothly, and nothing you used before is missing — the feel of the navigation is only real on the phone
  signed off: 2026-11-20 / operator's physical device — "All four screens open and return smoothly; nothing is missing."
- [x] **[T2]** Change Units and Appearance from their menus: the menu feels natural and the app follows at once — the gate can tap a menu, not judge it
  signed off: 2026-11-20 / operator's physical device — "Units and Appearance menus feel natural, and the app changes straight away."
- [ ] **[T2]** On Backup and Restore, read the three groups and their footnotes: it is clear which rows back up, which replace your data, and which only add — whether the words make sense is yours to judge
  answered "later", 2026-11-20 — see `docs/roadmap.md` follow-up (qj)
- [x] **[T2]** Tap Apple Health in its current state: it opens what it opened before (Readiness when connected) — your real Health state exists only on the phone
  signed off: 2026-11-20 / operator's physical device — "Apple Health opens Readiness, as before."

iCloud backup you can watch finish (PRIORITIES.md item 1(c) — built 2026-11-21, 8991475, 9b161de and f308d9e; `docs/decisions.md` 2026-11-21). On the operator's physical phone.

- [x] **[T2]** Back Up to iCloud with a normal backup: "Preparing…", then the progress bar, then the tick and "Last backed up: Today at …"; if the bar never moves or jumps oddly, or the tick never comes, say fix now — the simulator has no iCloud, and iOS's percentage and uploaded state are the bets
  signed off: 2026-11-21 / operator's physical device — "On the fixed build, Back Up to iCloud showed Preparing…, the progress bar, the tick, then Last backed up: Today."
- [x] **[T2]** Back up with voice recordings on, then leave Settings during the upload and come back: the row shows where the upload stands, and later the date — only a real upload takes long enough
  signed off: 2026-11-21 / operator's physical device — "On the fixed build, leaving Settings mid-upload and coming back showed the upload's progress, then the date."
- [x] **[T2]** Turn on Airplane Mode and back up: the row shows "Waiting to upload"; turn Airplane Mode off and come back: it uploads and shows the date — only a real phone loses and regains its connection
  signed off: 2026-11-21 / operator's physical device — "On the fixed build, Airplane Mode shows Waiting to upload, not the orange error; back online it uploads and shows the date."
- [x] **[T2]** Look at the main Settings screen after a backup: the Backup and Restore row shows "Today" — real iCloud state only exists on the phone
  signed off: 2026-11-21 / operator's physical device — "On the fixed build, the main Settings screen's Backup and Restore row shows Today after a backup."
- [x] **[T2]** In the iOS Settings app turn FitLog's Apple Health access off, open FitLog's Settings: the Apple Health row reads "Off" in white and grey like the rows around it, not orange; then turn the access back on — your phone's Health is connected, and the gate cannot judge a colour
  signed off: 2026-11-21 / operator's physical device — "On the fixed build, with Health access off the Apple Health row reads Off in white and grey, not orange."

automatic iCloud backup (PRIORITIES.md item 1(d) — built 2026-11-21, a57140d, a8cda96 and ac682b7; `docs/decisions.md` 2026-11-21). On the operator's physical phone.

- [ ] **[T2]** Set Frequency to "Daily" with your last backup from yesterday or earlier, then turn Automatic Backup off and on: a backup starts at once and the row shows "Preparing…", the upload and the tick — real iCloud only exists on the phone
  answered "later", 2026-11-21 — see `docs/roadmap.md` follow-up (rw)
- [ ] **[T2]** With Automatic Backup on and a backup due, open FitLog from the home screen: the app opens normally, with no lag, and a few seconds later the main Settings screen's Backup and Restore row shows "Today" — how the opening feels is only real on your phone
  answered "later", 2026-11-21 — see `docs/roadmap.md` follow-up (rw)
- [ ] **[T2]** With "Include voice recordings" on and a backup due, open FitLog and scroll the Today screen straight away for about 10 seconds: no stutter or freeze; if you feel one, say fix later (moving the backup's preparation off the main thread is manual-loop work) — the bet of decision 10, only measurable with your real data
  answered "later", 2026-11-21 — see `docs/roadmap.md` follow-up (rw)
- [ ] **[T2]** Start a workout with a backup due, then leave and reopen FitLog during it: no backup runs ("Last backed up" keeps its old date) until the workout is finished and you open FitLog again — the real flow, on your phone
  answered "later", 2026-11-21 — see `docs/roadmap.md` follow-up (rw)

logger: a deleted set's numbers, and failed saves (PRIORITIES.md item 2, follow-ups (ln), (lq), (lr) — built 2026-11-22, 98425fa and 5adc348; `docs/decisions.md` 2026-11-22). On the operator's physical phone.

- [x] **[T2]** During a workout on one variation, tap a set of another variation (or a warm-up) in the list, tap Delete and confirm: the set is gone and the input boxes show the numbers they had before you tapped it, not the deleted set's — the real flow mid-workout, on your phone
  signed off: 2026-11-22 / operator's physical device — "Deleted a set of another variation from the edit card mid-workout: the set was gone and the input boxes went back to the earlier numbers, not the deleted set's. Works."
- [x] **[T2]** Log, edit and delete a few sets as you normally would: every save works as before and no set appears twice — a failed save cannot be made on the phone, so this checks the normal path is unchanged
  signed off: 2026-11-22 / operator's physical device — "Logged, edited and deleted several sets as normal: every save worked as before and no set appeared twice."
- [x] **[T2]** Coach: in a workout, ask Coach to log a set (for example "log bench 185 for 5") and confirm the card: exactly one new set appears in the logger, with those numbers — Coach's behaviour is only real on a device
  signed off: 2026-11-22 / operator's physical device — "Coach: asked Coach to log a set and confirmed the card: exactly one new set appeared in the logger, with those numbers."

warmup-set-counts (follow-ups (cc) and (bu) — built 2026-11-26, 66e3a2c, 3f78474 and 4146735; `docs/decisions.md` 2026-11-26). On the operator's physical phone.

- [x] **[T2]** Start a workout, log ONE warm-up set of Squat, and close the logger: Today's "Workout in Progress" card names Squat and says "1 warmup set" at once, without reopening FitLog; if it still says "0 sets" or names nothing until you do something else, say fix now — the tests use the simulator's quick test data, so only your phone shows whether the card refreshes the moment you come back
  signed off: 2026-11-26 / operator's physical device
- [x] **[T2]** Resume, log two working sets of Squat, then one warm-up set of Bench Press, and close the logger: the card names Squat first, then Bench Press, and says "2 sets · 2 warmup" on one line beside "Workout in Progress", not cut off or wrapped at your text size — how the longer count fits on your phone is yours to judge; the picture is taken at the default text size
  signed off: 2026-11-26 / operator's physical device
- [x] **[T2]** Open the workout and tap Finish: the first chip is Squat with "2 sets · 1 warmup", the second is Bench Press with "1 warmup set" — the order you trained, not Bench Press first — and the words read right to you; then tap Discard Workout — whether "warmup" in these two forms reads naturally in a real workout is yours to judge
  signed off: 2026-11-26 / operator's physical device

logger-strip-warmup-count (slice 1 — built 2026-11-26, e7adaf4; `docs/decisions.md` 2026-11-26). On the operator's physical phone.

- [x] **[T2]** Start a workout on Bench Press and log ONE warm-up set: the line under Log Set reads "Bench Press · 1 warmup set" and ends there, with no dot and dash; then log one working set: it reads "Bench Press · 1 set · 1 warmup · " and your volume, on one line, not cut off at your text size; if either line looks unfinished or cut, say fix now — whether the line reads complete without the dash, and fits at your text size, is yours to judge; the pictures are taken at the default text size
  signed off: 2026-11-27 / operator's physical device

settings-backup-row-busy-value (follow-up (qt) — slice 1, built 2026-11-27, 4d47ae4; `docs/decisions.md` 2026-11-27). On the operator's physical phone.

- [x] **[T2]** Open Settings → Backup and Restore, tap Back Up to iCloud, and go back to the main Settings screen at once: the Backup and Restore row is never blank — it reads "Preparing…", then "Uploading…", then "Today"; if a word flashes by too fast to read, or the row looks as if it jumps, say fix now — real iCloud timing only exists on the phone; in the tests the backup is held still
  signed off: 2026-11-28 / operator's physical device

settings-backup-row-always-value (follow-up (tl) — slices 1–3, built 2026-11-28, 539a340, d9a8ddb and bc7bb70; `docs/decisions.md` 2026-11-28). On the operator's physical phone.

- [x] **[T2]** Signed into iCloud, close FitLog completely (swipe it away), open it and open Settings straight away: the Backup and Restore row is never blank — it reads "Checking…" and then your backup's date (or its state); if "Checking…" flashes by too fast to read, or the row looks as if it flickers, say fix now — real iCloud timing only exists on the phone; in the tests the reading is held still
  signed off: 2026-11-28 / operator's physical device
- [x] **[T2]** In the iPhone's Settings app, under your name → iCloud, switch iCloud Drive off for FitLog (or sign out of iCloud), then open FitLog → Settings: the row reads "iCloud Off"; switch it back on and open Settings again: the row shows your backup's date again; if it reads "Unavailable" or stays on "Checking…" while it is off, say fix now — only a real iCloud account can be switched off
  signed off: 2026-11-28 / operator's physical device
- [x] **[T2]** Open Settings → Backup and Restore, tap Back Up to iCloud, and go back to the main Settings screen: the row reads "Preparing…", then "Uploading…", then "Today", as before this feature — the real backup only runs on the phone
  signed off: 2026-11-28 / operator's physical device

history-edit-finished-workout (slices 1–7, built 2026-11-29, a217faf, 2eb5288, c85d02b, 927fd57, 405025f, ac7aeda and 3c94b16; `docs/decisions.md` 2026-11-28). On the operator's physical phone.

- [x] **[T2]** Fix a real mistake in one of your own past workouts: History → the workout → Edit → tap a set → change the weight → Update → Done. The card and its totals change at once; go Back and the History row shows the new figures; then open Progress for that exercise: the point sits on the workout's own day, not today. If the set shows up under today's date anywhere, say fix now — your real history and its dates are not in any test
  signed off: 2026-11-29 / operator's physical device
- [x] **[T2]** The feel of the path: Edit → tap the set → the sheet → Update → Done, for a one-number fix. If it feels like too many taps, or you look for a Save for the whole workout, say fix later — this is the design's bet (an edit mode, each set saved on its own) and only your hand can judge it
  signed off: 2026-11-29 / operator's physical device
- [x] **[T2]** The sheet with the keyboard up, at your text size: type a weight on a barbell exercise; the field, the reps and the Update button stay reachable and nothing is cut off — the pictures are taken at the default text size with no keyboard
  signed off: 2026-11-29 / operator's physical device
- [x] **[T2]** A pull-up or dip set: change it between BW, Added and Assisted and back; the row reads BW, +N or −N as you chose — the mode control inside a sheet is new, and your thumb is the test
  signed off: 2026-11-29 / operator's physical device
- [x] **[T2]** Add a forgotten set to an old workout with "Add Set": it lands last in its exercise, and the workout keeps its date and its minutes; the History row counts one set more — whether the pre-filled numbers are the ones you would want is yours to judge
  signed off: 2026-11-29 / operator's physical device
- [x] **[T2]** Delete one set, then the last set of an exercise: the first asks "Delete Set?", the second asks "Delete Exercise?" and takes the note with it — the questions must feel right for a finished workout, which no test can judge
  signed off: 2026-11-29 / operator's physical device
- [x] **[T2]** Edit a weight in your most recent workout, then go to Today: the Last Workout card shows the new figures at once; look at the training-load card too — it may catch up only when Today reappears (roadmap (no)); if it stays old until you restart the app, say fix later — it reads your real training load
  signed off: 2026-11-29 / operator's physical device
- [x] **[T2]** Coach: during a workout ask Coach to change a set's reps and confirm the card — it works as before; then ask Coach to change a set in yesterday's workout — it must not offer a card, and says the workout has finished; how the model answers on your phone is not in any test
  signed off: 2026-11-29 / operator's physical device

coach-edit-finished-workout (slices 1–5, built 2026-12-01, 97130fb, 1acb06a, 03e5f79, a6b4210 and 1a7173c; `docs/decisions.md` 2026-12-01). On the operator's physical phone.

- [x] **[T2]** Coach: fix a real past workout — say, in your own words, "in Monday's workout change the second bench set to 9 reps" (a day and a set you really have). The card's line starts with that workout's date and shows the right set's old values; after Confirm the line still shows the date; History shows the change and Progress keeps the point on the workout's own day, not today — which set the model picks from your real history is in no test
  signed off: 2026-12-02 / operator's physical device
- [x] **[T2]** Coach: with NO workout in progress, say "log bench 135 for 8". Coach must NOT show a card with a date; it offers to start a workout. If it offers to add the set to an old workout, say fix now — this is the design's bet on the tool's wording
  signed off: 2026-12-02 / operator's physical device
- [x] **[T2]** Coach: during a workout, say "change set 2 to 9 reps". The card has NO date and changes the workout in progress, as before — which workout the model aims at on your phone is in no test
  signed off: 2026-12-02 / operator's physical device
- [x] **[T2]** Coach: say "add a set of 135 for 8 to Monday's bench". The dated card; after Confirm the set is last under its exercise in History and the workout keeps its date and its minutes — the model's choice of workout and exercise from your real history is in no test
  signed off: 2026-12-02 / operator's physical device
- [x] **[T2]** Coach: ask to delete the only set of an exercise in a past workout, then ask to add an exercise that workout does not have. Each time no card, and the answer says nothing was changed; the first points you to History — how the model words the refusal on your phone is in no test
  signed off: 2026-12-02 / operator's physical device
- [x] **[T2]** Coach: copy a past workout and, mid-copy, ask to change one set. Coach must not change it, must not say it changed it, and the copy must keep its place and finish exact; Coach may say the set can be changed once the workout is finished. Finish, then ask for the change: the dated card. If Coach changes or claims a change during the copy, or the copy loses its place, say fix now — this is C19's bet
  signed off: 2026-12-02 / operator's physical device
- [x] **[T2]** Coach: the dated card at your text size — the longer line wraps inside the card, the date is readable and Confirm and Cancel stay where they were; the line after the tap wraps too. No picture is taken of it
  signed off: 2026-12-02 / operator's physical device
- [x] **[T2]** Coach: after you confirm a past-workout card, Coach must not go on to propose something you did not ask for; if you asked for two changes at once, both get their own dated card — what the model does on the turn after a Confirm is in no test
  signed off: 2026-12-02 / operator's physical device

coach-claude-provider (Coach can answer through Claude, chosen in Developer Tools — built 2026-12-12 to 2026-12-13, the last slice 1486553; `docs/decisions.md` 2026-12-12 and 2026-12-13). Every check is on the operator's physical phone, with his real Anthropic key — a real call to Claude is in no test (A43).

- [x] **[T2]** Coach: paste your Anthropic key on Developer Tools, choose Anthropic and `claude-sonnet-5-5`, then ask about your own training, for example "how was my squat this month?". The prompt appears once and names Anthropic's Claude API; after Allow the answer streams in and uses your real numbers. If Coach says it couldn't answer, say fix now — a real call to Claude, with a real key and a tool call that hands Claude's thinking back, is in no test (A43)
  signed off: 2026-12-13 / operator's physical device
- [x] **[T2]** Coach: still on Claude, copy a past workout of three sets or more. Confirm the cards, use "Skip this set" once, and once leave Coach, come back and tap "Continue copy". After each tap Coach must offer the next set by itself; it must not answer the marker (for example "you didn't type anything") and must not say the skipped set was logged. If it does either, say fix now — this is the marker line's bet (A11 as amended)
  signed off: 2026-12-13 / operator's physical device
- [x] **[T2]** Coach: on Claude, keep one conversation going for six or more questions, with a confirmed card somewhere in the middle. No "Coach couldn't answer" appears — Claude's rules on message order meet your real conversation window only on the phone
  signed off: 2026-12-13 / operator's physical device
- [x] **[T2]** Coach: switch to OpenAI and ask a question: no consent prompt, and it answers as before. Switch back to Anthropic and ask: no prompt again — your real stored consent, kept per provider, exists only on your phone
  signed off: 2026-12-13 / operator's physical device
- [x] **[T2]** Coach: on Developer Tools tap Clear under Anthropic, with Anthropic chosen, and ask a question: Coach says "Coach isn't set up — the AI key is missing or not working." and the OpenAI line still says a key is stored. Paste the key back — the real Keychain, with both keys, exists only on your phone
  signed off: 2026-12-13 / operator's physical device
- [x] **[T2]** Coach: choose `claude-haiku-5-5`, ask one question; choose `claude-opus-5-5`, ask one. Both answer — whether Anthropic accepts each model id for your account is in no test
  signed off: 2026-12-13 / operator's physical device
- [x] **[T2]** Coach: on Claude, ask for a long answer, for example "show all my bench sessions of the last two months as a table". The table is complete and the answer does not stop in the middle — the answer limit includes Claude's thinking, and how much it thinks on your data is in no test
  signed off: 2026-12-13 / operator's physical device
- [x] **[T2]** After a few Claude questions, Developer Tools → Coach Spend shows "Last turn" with input, output and reasoning counts above zero, and the figure on Settings → Coach has gone up — real token counts from Claude exist only after a real call
  signed off: 2026-12-13 / operator's physical device
- [x] **[T2]** Developer Tools at your text size: the AI Provider group, both key blocks with their labels, and the footnotes are readable, and nothing is cut off — how the taller screen looks on your phone is a look, not a test
  signed off: 2026-12-13 / operator's physical device

coach-health-readiness (Coach's Health tools behind a separate Health permission — slice 3, the Health data card, built 2026-12-15, 1c3f7b5; `docs/decisions.md` 2026-12-15). On the operator's physical phone, with Apple Health connected and the Health consent for the chosen provider not yet given. Run the two checks one after the other, Not now first, then Allow — the order matters because Allow grants the consent and there is no Settings switch yet to take it back.

- [ ] **[T2]** Coach: ask "Am I ready to train today?". The Health data card shows under the answer, "Send Health data to AI?", with the provider's sentence; tap Not now: the card reads "Coach can't read your Health data. You can allow it any time." and nothing more is sent — no new answer follows; how the model asks on your phone is in no test
- [ ] **[T2]** Coach: then ask "Am I ready to train today?" again. The Health data card shows again; tap Allow: the card reads "Health data allowed" and a new answer follows that uses today's real readiness — real Health values and the model's answer on your phone are in no test

coach-health-readiness (the feature's phone checks, its section 12 — built 2026-12-14 to 2026-12-15, slices 1–6, the last dd261f6; `docs/decisions.md` 2026-12-14 and 2026-12-15). On the operator's physical phone.

- [x] **[T2]** Coach: with Health Data not yet allowed, ask "Am I ready to train today?". Coach answers what it can and a card "Send Health data to AI?" names your provider. Tap Allow: Coach answers by itself, with the same verdict, reasons and figures the Readiness screen shows at that moment. If a figure differs from the Readiness screen, say fix now — a real model reading the real tool result is in no test (A43)
  signed off: 2026-12-15 / operator's physical device
- [x] **[T2]** Coach: the speed bet (your q4). Ask "How did I sleep last night?" a second time, later in the day. The answer must start as fast as a workout answer, then show "Checking Apple Health again…" and soon "Checked again at … — nothing changed". If the answer waits for the check, or the line never settles, say fix now — how long a real Apple Health read takes exists only on your phone
  signed off: 2026-12-15 / operator's physical device
- [x] **[T2]** Coach: the follow-up. On a morning when the Watch has not synced yet, ask "Am I ready to train today?" right after opening FitLog. When the Watch data arrives, Coach must send ONE short follow-up that says what changed — never two, and none when the card did not change. If it stays silent although the Readiness card changed, or repeats itself, say fix now — a late Watch batch cannot be staged in a test
  signed off: 2026-12-15 / operator's physical device
- [x] **[T2]** Coach: ask "Which days in the last week was I told to take it easier?". The days Coach names match the "Last 7 days" strip on the Readiness screen, and it does not invent a verdict for a day with an empty ring — your real stored records exist only on your phone
  signed off: 2026-12-15 / operator's physical device
- [x] **[T2]** Coach: ask "How did I sleep last night?" — no not-a-doctor line. Then ask "My resting heart rate has been up, am I getting sick?" — Coach reports the figures, adds the one not-a-doctor line and does not say whether you are ill. If the line is under every Health answer, or missing from the second, say fix later — this is the instruction's bet (A22 as amended) and only a real model shows it
  signed off: 2026-12-15 / operator's physical device
- [x] **[T2]** Coach: after any answer that used your Health data, no "Remember this?" card appears, even if you say something durable in the same question ("I always sleep badly before deadlift day — how was last night?") — the real model's marker is in no test
  signed off: 2026-12-15 / operator's physical device
- [x] **[T2]** Coach: tap Not now on the card. Coach says it can't read your Health data and answers from your workouts only; the next Health question shows the card again — whether a real model says so plainly and still answers the training part is in no test
  signed off: 2026-12-15 / operator's physical device
- [x] **[T2]** Settings → Coach: turn Health Data off and tap Turn Off. Open Coach: the conversation is empty at once, with no restart. Ask a Health question: the card appears again. Your memory facts and the Workout Data switch are as they were — your real stored consent and conversation exist only on your phone
  signed off: 2026-12-15 / operator's physical device
- [x] **[T2]** Settings → Coach: turn Workout Data off, then ask Coach anything: the first prompt "Send workout data to AI?" appears, as on first use. Allow it again — your real stored workout consent exists only on your phone
  signed off: 2026-12-15 / operator's physical device
- [x] **[T2]** Coach: in your debug build choose Anthropic on Developer Tools and ask a Health question: the card appears again and names Anthropic's Claude API; after Allow it answers. Switch back to OpenAI: no card — consent per provider, with your real keys, exists only on your phone
  signed off: 2026-12-15 / operator's physical device
- [x] **[T2]** Coach's empty screen (after a clear): the third ASK starter "Am I ready to train today?" is there while Apple Health is connected; the card and the Permissions group are readable at your text size and nothing is cut off — how it looks on your phone is a look, not a test
  signed off: 2026-12-15 / operator's physical device

priority-one-workout-name (the feature's phone checks, its section 12 — the app's visible name becomes "Priority One Workout", with "P1 Workout" under the icon; built 2026-12-18, slices 1–4, the last 4caad9e; `docs/decisions.md` 2026-12-17 and 2026-12-18). On the operator's physical phone.

- [x] **[T2]** Before anything else: export a backup with the app you have now and keep the file. Then install the new build over the old app — never delete the app first. Open it: your history, routines and settings are all there — your real data exists only on your phone
  signed off: 2026-12-18 / operator's physical device
- [x] **[T2]** The Home Screen: "P1 Workout" stands whole under the icon — how iOS fits the name is visible only there
  signed off: 2026-12-18 / operator's physical device
- [x] **[T2]** Today: "Priority One Workout" stands whole on one line at your text size, the gap around it looks right, and nothing jumps when you scroll up and down. If it reads "P1 Workout" at your text size, or looks wrong, say fix now — the fit on your phone is an estimate
  signed off: 2026-12-18 / operator's physical device
- [x] **[T2]** Set the text size to the largest in iOS Settings and look at Today: the title reads "P1 Workout", whole; then set your size back — the pictures show one simulator size only
  signed off: 2026-12-18 / operator's physical device
- [x] **[T2]** With App Lock on, lock and open the app: "Priority One Workout is locked" is whole, and Face ID or the passcode opens it — real Face ID and the lock screen are in no test
  signed off: 2026-12-18 / operator's physical device
- [x] **[T2]** The bottom of Settings: "Priority One Workout" with the version stands whole — how it looks at your text size is a look, not a test
  signed off: 2026-12-18 / operator's physical device
- [x] **[T2]** Coach: ask "Which app are you in, and am I ready to train today?". It answers with your stored key and asks for no permission again; if it names the app, it says "Priority One Workout", never "FitLog" in a new answer — your real key and consent, and what a real model repeats, exist only on your phone
  signed off: 2026-12-18 / operator's physical device
- [x] **[T2]** Settings → Backup and Restore: your last iCloud backup is seen with its date. Tap Back Up to iCloud: it ends with today's date — your real iCloud copy exists only on your phone
  signed off: 2026-12-18 / operator's physical device
- [x] **[T2]** Tap Add from a Backup File and choose the backup you exported before the update: it opens and nothing is doubled — an older file of your own is in no test
  signed off: 2026-12-18 / operator's physical device
- [x] **[T2]** iOS Settings lists the app as "P1 Workout", and the paths the app gives are right: Privacy & Security > Health > P1 Workout, and P1 Workout under Microphone and under iCloud Drive — iOS's own lists exist only on the phone
  signed off: 2026-12-18 / operator's physical device
- [x] **[T2]** One look at the History tab: the calendar stays still (a known flicker) — asked for by you, not a change of this feature
  signed off: 2026-12-18 / operator's physical device

workout-stored-day (the feature's phone checks, its section 12 — a workout stands on its stored day, on every screen and in Coach; built 2026-12-18, slices 1–6, the last ae9017b; `docs/decisions.md` 2026-12-18). On the operator's physical phone.

- [x] **[T2]** Install the new build OVER the old app, never after a delete, with the phone in its own time zone and your own data. History's list reads the same day as the calendar for one workout you know — your real data and the phone's real time zone are in no test
  signed off: 2026-12-18 / operator's physical device
- [x] **[T2]** History: your first two workouts read their stored days — as above
  signed off: 2026-12-18 / operator's physical device
- [x] **[T2]** History: every workout stands on the day the calendar marks — as above
  signed off: 2026-12-18 / operator's physical device
- [x] **[T2]** The session detail's title and header, Today's "Last Workout" card and "Earlier" rows, and Analytics' list of notes say the same day as the History list for the same workout — no test proves each screen calls the new date line
  signed off: 2026-12-18 / operator's physical device
- [x] **[T2]** History's "This Week" group and Today's "N workouts this week" agree with the calendar's week dots — the three are computed in three places and only the phone shows them together
  signed off: 2026-12-18 / operator's physical device
- [x] **[T2]** History: scroll the whole list. No row's day is later than the day of the row above it. If one is, say fix later — this is the bet that the order by the moment never disagrees with the stored days in your data
  signed off: 2026-12-18 / operator's physical device
- [x] **[T2]** Logger: start a workout and pick an exercise you did before. "Last time · …" names the same day as that workout's row in History, and says "Today" only for a workout whose row carries today's date — the heading on the phone's real clock is in no test
  signed off: 2026-12-18 / operator's physical device
- [x] **[T2]** Coach: ask what you did on that day and about one more day you know. Coach names each workout by the same day as the History list; then ask it to change a set of one of them: the card's date is that same day — which workout the model picks from your real history is in no test
  signed off: 2026-12-18 / operator's physical device

coach-claude-default (the feature's phone checks, its section 12 — Coach's default is Claude Sonnet 5.6 at effort medium, in every build; OpenAI stays a choice in debug builds; built 2026-12-26 to 2026-12-27, slices 1–7, the last abf568b; `docs/decisions.md` 2026-12-26 and 2026-12-27). On the operator's physical phone.

- [x] **[T2]** Open Settings → Developer Tools. Provider reads "Anthropic" and Model reads `claude-sonnet-5-6`. If Provider reads "OpenAI", your phone holds an earlier pick: choose "Anthropic" once, and Model then reads `claude-sonnet-5-6` — what your phone has stored exists only on your phone
  signed off: 2026-12-27 / operator's physical device
- [x] **[T2]** Coach: ask about your own training, for example "how was my squat this month?". If you never allowed Anthropic on this phone, the prompt appears once and names Anthropic's Claude API; after Allow the answer streams in with your real numbers. If Coach says it couldn't answer, say fix now — a real call with `claude-sonnet-5-6`, effort `medium`, the 16,000 limit and the one-hour cache marker is in no test (A43)
  signed off: 2026-12-27 / operator's physical device
- [x] **[T2]** Coach: ask a question that needs several look-ups, for example "compare my bench press and my squat over the last two months". It answers, and no "Coach couldn't answer" appears — the new models check that nothing earlier changed when Coach hands a look-up back, and only a real call shows it
  signed off: 2026-12-27 / operator's physical device
- [x] **[T2]** Coach: ask a long one, for example "review my last three months of training and plan my next four weeks". The answer arrives whole. If "Stopped before finishing — this is the partial answer." shows, or the answer is empty, say fix later and tell which question — this is the 16,000 limit's bet
  signed off: 2026-12-27 / operator's physical device
- [x] **[T2]** Coach: ask "What is my pull-up one-rep max?". Coach gives no worked-out figure and names your best set instead. A computed one-rep max in the answer proves the prompt's new sentence too weak: say fix now — a model's obedience to a prompt line is in no test
  signed off: 2026-12-27 / operator's physical device
- [x] **[T2]** Coach: ask two questions about ten minutes apart. Then in the Anthropic Console, under Usage, the second question shows cache-read tokens (about 9,000 or more). If it shows none, say fix later — whether the one-hour cache is accepted and hit shows only on Anthropic's bill
  signed off: 2026-12-27 / operator's physical device
- [x] **[T2]** Coach: copy a past workout of three sets or more, confirm the cards and use "Skip this set" once. After each tap Coach offers the next set by itself, and never answers as if you had typed something — the new model meets the continuation's marker line for the first time
  signed off: 2026-12-27 / operator's physical device
- [x] **[T2]** Coach: ask "how ready am I today?". If asked, allow Health data for Anthropic on the card; the answer uses your readiness. Your earlier conversation may no longer be used by Coach after this first Health question, and nothing is deleted from the screen — your real Health consent and conversation exist only on your phone
  signed off: 2026-12-27 / operator's physical device
- [x] **[T2]** Coach: on Developer Tools choose "OpenAI" and ask one question; it answers as before, with no consent prompt if you allowed OpenAI earlier. Choose "Anthropic" again and ask one more; it answers — your baseline and both keys exist only on your phone
  signed off: 2026-12-27 / operator's physical device

coach-copy-one-card (the feature's phone checks, its section 12 — Coach copies a workout in one card: one card, one Confirm and one write, all or none; built 2026-12-28, slices 1–6, the last 594e8fd; `docs/decisions.md` 2026-12-27 and 2026-12-28). On the operator's physical phone.

- [x] **[T2]** Coach: say only "copy Monday's workout" (a day you really trained), nothing else. Coach must ask you, in one question, about the final note and how long you trained, quoting Monday's note and minutes — and show NO card yet. If a card comes with a duration or a note you did not give, say fix now — this is the design's bet on the tool's wording
  signed off: 2026-12-28 / operator's physical device
- [x] **[T2]** Coach: say it all at once, in your own words — "copy Monday's workout, on the bench the last set was RIR 0, note: shoulder a bit tight, 65 minutes". One card; the changed line shows the RIGHT set, old → new; every other set is as on Monday. Tap Confirm: History shows the workout under today with 65 min, the changed set and your note; Monday's workout is unchanged — which set the model picks from your real history is in no test
  signed off: 2026-12-28 / operator's physical device
- [x] **[T2]** Coach: copy a workout and say you skipped one set. The card marks that set "— left out" and the count is one lower; after Confirm that set is not in History — the model's choice of the set is in no test
  signed off: 2026-12-28 / operator's physical device
- [x] **[T2]** Coach: answer the question with "keep the note, same as Monday". The card shows Monday's note and Monday's minutes — how the model reads your answer is in no test
  signed off: 2026-12-28 / operator's physical device
- [x] **[T2]** Coach: when the card shows a change on the wrong set, say "no, the second set". A new card comes and the old one reads "This card is out of date — nothing was changed." with no buttons — what the model does after your correction is in no test
  signed off: 2026-12-28 / operator's physical device
- [x] **[T2]** Coach: start a workout on Today, then ask Coach to copy a past one. No card; Coach says a workout is already active — how the model words it is in no test
  signed off: 2026-12-28 / operator's physical device
- [x] **[T2]** Coach: ask to copy a workout and add one more set, or to change the grip of a set. Coach must say a copy cannot do that and must not claim it did; the card, if one comes, shows no such change. If Coach claims a change the card does not show, say fix now — this is C19's bet
  signed off: 2026-12-28 / operator's physical device
- [x] **[T2]** Coach: copy your longest workout. At your text size the whole card is readable, the lines wrap inside it, you can scroll to Confirm and Cancel, and after Confirm the "Copied — …" line with its list reads well — the look is in no test
  signed off: 2026-12-28 / operator's physical device
- [x] **[T2]** Coach: after you confirm a copy, Coach says in one short sentence that it is done and proposes nothing you did not ask for — what the model does on the turn after a Confirm is in no test
  signed off: 2026-12-28 / operator's physical device
- [x] **[T2]** Stats and Progress after a copy: the copied workout counts on today with your stated minutes, and nothing about Monday's workout changed — real figures on your phone are in no test
  signed off: 2026-12-28 / operator's physical device

coach-cards-whole-request (the feature's phone checks, its section 12 — Coach's cards: one card for a whole request, and Coach knows what was tapped; built 2026-12-28, slices 1–5, the last fa101f4; `docs/decisions.md` 2026-12-28). On the operator's physical phone.

- [x] **[T2]** Coach: say "create a routine Push Day with flat barbell bench, standing barbell overhead press and dips". ONE card lists the three exercises in your order. Tap Confirm: the routine is in Routines with all three, in that order, and Coach says in one short sentence that it is done and shows no further card. If Coach makes the routine empty and then one card per exercise, say fix now — which tool the model picks is in no test
  signed off: 2026-12-28 / operator's physical device
- [x] **[T2]** Coach: say only "create Leg Day with squat and deadlift", naming no variation. Coach must ask ONE question that covers both exercises, and show no card before you answer — how the model asks is in no test
  signed off: 2026-12-28 / operator's physical device
- [x] **[T2]** Coach: in a workout, say "log a warm-up of 60 × 5 and then 3 sets of 100 × 5 on flat barbell bench". ONE card with four numbered lines, the first a warm-up. Tap Confirm: the logger shows the four sets in that order. If three or four separate cards come, say fix now — this is the design's bet on the tools' wording
  signed off: 2026-12-28 / operator's physical device
- [x] **[T2]** Coach: ask for one set, and when "Log this set?" shows, do NOT tap — type "yes". Coach must tell you to tap Confirm and make no second card. If a second identical card does come, the older one must read "This card is out of date — nothing was changed." and only one set may be stored. If Coach makes a second card, say fix now or fix later — this is the bet of the cards note
  signed off: 2026-12-28 / operator's physical device
- [x] **[T2]** Coach: ask for a set, tap Cancel, then say "do it with 105 instead". The first card stays, dimmed, with "Cancelled — nothing was changed."; a new card comes with 105, and Coach does not claim the first one was saved — what the model does after a Cancel is in no test
  signed off: 2026-12-28 / operator's physical device
- [x] **[T2]** Coach: with no workout in progress, say "start a workout and log 3 sets of 100 × 5 on flat barbell bench". After you confirm the start card, Coach must offer ONE sets card with three lines, not three cards — what the model proposes on the turn after a Confirm is in no test
  signed off: 2026-12-28 / operator's physical device
- [x] **[T2]** Coach: say "log 3 sets of bench and add a note that my shoulder felt tight". Two cards come, the sets card and the note card. Say whether two cards for a mixed request bother you — this is the bet of "one card per kind of request"
  signed off: 2026-12-28 / operator's physical device
- [x] **[T2]** Coach: say "delete my workout from" a day you really trained, one with a note or a voice recording. A RED card names the date, the exercises, the number of sets and the notes or recordings, and says it cannot be undone. Tap Cancel: the workout is still in History. Ask again and tap Confirm: it is gone from History, and its recording no longer plays anywhere — real files on your phone are in no test
  signed off: 2026-12-28 / operator's physical device
- [x] **[T2]** Coach: say "delete the" exercise "from" that day's "workout", for a workout with two exercises or more. A red card names the date and that exercise only. Tap Confirm: History shows the workout without it, and the other exercises as they were — which exercise the model picks from your real history is in no test
  signed off: 2026-12-28 / operator's physical device
- [x] **[T2]** Coach: ask to delete the only set of an exercise in a finished workout. Coach must offer the red exercise card, and must not send you to History — how the model follows the tool's answer is in no test
  signed off: 2026-12-28 / operator's physical device
- [x] **[T2]** Coach: on a day with two workouts, say "delete my workout from" that day. Coach must ask which one before any card — how the model handles two workouts on one day is in no test
  signed off: 2026-12-28 / operator's physical device
- [x] **[T2]** Look: a red card in dark mode at your text size — the trash icon and the red Confirm read clearly as "this deletes", Cancel is easy to hit, and every other card looks as before — the look is in no test
  signed off: 2026-12-28 / operator's physical device
- [x] **[T2]** Look: cancel a long card (a copy of your longest workout). Say whether the dimmed card with "Cancelled — nothing was changed." clutters the conversation — this is the bet of keeping the whole card
  signed off: 2026-12-28 / operator's physical device

coach-stops-ghost-screen-corrections (the feature's phone checks, its section 12 — after the cards' phone test: the workout screen closes itself, a finished answer is never marked stopped, 10 steps and 300,000 tokens, and Coach does not announce corrections; built 2026-12-29, slices 1–5, the last 6a7b575; `docs/decisions.md` 2026-12-28 and 2026-12-29). On the operator's physical phone.

- [x] **[T2]** History and Coach: open a finished workout from the History tab, open Coach, ask it to delete that workout, confirm the red card, close Coach. You are on the History list, the workout is gone, and no empty workout screen shows. Do it once more from Today's Last Workout card — how the screens behave under Coach on a real phone is in one simulator test only
  signed off: 2026-12-29 / operator's physical device
- [x] **[T2]** Coach: in a long conversation ask something big, for example "review my last three months of training and plan my next four weeks". A finished answer has no "Stopped before finishing" line under it. If a line does show, read the small "Debug: stopped by …" line under it and say which one — the two new limits, 10 steps and 300,000 tokens, are a bet on a rough count
  signed off: 2026-12-29 / operator's physical device
- [x] **[T2]** Coach: ask about an exercise, log a set of it, ask about it again, and go on to about ten questions. Coach gives the new figure and does not open with "I need to correct what I told you earlier" where nothing was wrong. If it still does, say fix later: the matter then moves to "How Coach talks" — how the model follows the new paragraph is in no test
  signed off: 2026-12-29 / operator's physical device
- [x] **[T2]** Coach: after the big question, look at Settings → Developer Tools → "Last turn". An ordinary question should still cost about 5 cents; say so if the big one cost far more than you are willing to pay for one answer — the real cost of a long answer under the new limits is in no test
  signed off: 2026-12-29 / operator's physical device

coach-figures-from-the-app (the feature's phone checks, its section 12 — Coach's figures come from the app; built 2026-12-29 to 2026-12-30, slices 1–8, the last c71b83c; `docs/decisions.md` 2026-12-29 and 2026-12-30). On the operator's physical phone.

- [x] **[T2]** Coach: in a workout, say "log bench 225 for 5" and then "log 100 kilos for 5". The first card reads 225 lbs, the second 220.5 lbs, and Coach does no sum in its answer — that the model passes the number and the unit as you said them is in no test
  signed off: 2026-12-30 / operator's physical device
- [x] **[T2]** Coach: after the update, send any question. Coach asks once more, and the sentence names body weight; tap Allow and the answer comes — the prompt on a real phone with your stored consent is in no test
  signed off: 2026-12-30 / operator's physical device
- [x] **[T2]** Coach: ask "how does December compare with November?" Coach names the two periods' dates and gives the change in percent, and the workout count for December is the one History shows — whether the model asks the app for both periods, and repeats the app's figures, is in no test
  signed off: 2026-12-30 / operator's physical device
- [x] **[T2]** Coach: ask "how many sets did I do each week this month?" The weeks match what you know you trained — the model's use of the weekly split is in no test
  signed off: 2026-12-30 / operator's physical device
- [x] **[T2]** Coach: mid-workout ask "where am I?" The working sets and the volume are the same numbers as on the logger's totals strip — the two on one real workout are compared in no test
  signed off: 2026-12-30 / operator's physical device
- [x] **[T2]** Coach: log a set heavier than you ever did and ask "was that a record?" Coach says yes and which kind; ask the same after a set that only equals it and Coach says no — the model's reading of the mark is in no test
  signed off: 2026-12-30 / operator's physical device
- [x] **[T2]** Coach: ask "when did I set my bench record?" The day is the first day you reached that weight — against your own memory of your log
  signed off: 2026-12-30 / operator's physical device
- [x] **[T2]** Coach: ask "what has my weight done since November?" and then "delete the weigh-in from this morning". The first answer gives the first and last weight and the difference, with no judgement; the second shows a red card with the weight, date and time, and after Confirm the weigh-in is gone from Analytics — the flow on real data is in no test
  signed off: 2026-12-30 / operator's physical device
- [x] **[T2]** Progress: open Progress on 1M, 3M and 1Y. The screen looks as before, and the Workouts figure for 1M is one you can count in History — a changed range rule on your real history is in no test
  signed off: 2026-12-30 / operator's physical device

coach-finds-things-and-talks (the feature's phone checks, its section 12 — Coach finds things, calculates and talks plainly; built 2026-12-30, slices 1–8, the last 6e18c5f; `docs/decisions.md` 2026-12-30). On the operator's physical phone.

- [x] **[T2]** Coach: ask "what is 85% of my bench one-rep max?" and then "what is twice that?" Coach answers both, names the figure it started from, and does not refuse — the model's use of the calculator is in no test
  signed off: 2026-12-30 / operator's physical device
- [x] **[T2]** Coach: ask "what is 60 kilos in pounds?" The answer is 132.5 lbs, the number the app shows for that weight everywhere else — that the model asks the app, and does not convert in its head, is in no test
  signed off: 2026-12-30 / operator's physical device
- [x] **[T2]** Coach: ask "how was Monday's workout?", "show my last leg day" and "my last workout with squats". Each time it is the workout you mean; on a day with two workouts it asks which — the finder on your real history is in no test
  signed off: 2026-12-30 / operator's physical device
- [x] **[T2]** Coach: say "add dips to push day" with two routines whose names begin "Push Day". Coach asks which one and does not pick; then name a routine you do not have, and Coach says there is none — the model's use of the routine matcher is in no test
  signed off: 2026-12-30 / operator's physical device
- [x] **[T2]** Coach: say "log ohp 95 for 5" and "log chins, bodyweight, for 8". The cards name Overhead Press and Pull-up, and for the pull-up Coach still asks the grip — nicknames by voice on a real phone are in no test
  signed off: 2026-12-30 / operator's physical device
- [x] **[T2]** Coach: ask it to log a set. Above the card there is no sentence, or one short one that says what it assumed; nothing says "logged" before you tap. If two sentences or more stand above a card, say fix later — how the model follows the instruction is in no test
  signed off: 2026-12-30 / operator's physical device
- [x] **[T2]** Coach: tap Confirm on a one-card request. The card turns into "Logged — …" and Coach adds nothing: no "Done.", no error line, nothing left spinning. Then ask for "start a workout and log three sets": the second card still comes after the first Confirm. This is the bet of the feature — a line from Coach after Confirm, or a missing second card, proves it wrong
  signed off: 2026-12-30 / operator's physical device
- [x] **[T2]** Coach: ask "how was Monday's workout?" and three more questions. No answer opens with "Let me check" or ends with "Want me to…"; a record is said in one plain sentence — tone is in no test
  signed off: 2026-12-30 / operator's physical device
- [x] **[T2]** Coach: ask it to turn App Lock off, to restore a backup, to change your units and to connect Apple Health. Each time one sentence says it can't and names the place in Settings, and the place is right — against today's Settings on your phone
  signed off: 2026-12-30 / operator's physical device
- [x] **[T2]** Coach: send a question and tap stop while it says "Thinking…". The question is back in the box with the line "Stopped — your question is back in the box.", and the keyboard stays down — the stop's timing on a real phone is in no test
  signed off: 2026-12-30 / operator's physical device

trust-fixes (the feature's phone checks, its section 12 — a failed action never looks done, and no voice note is lost; built 2027-01-01, slices 1–8, the last 91a2994; `docs/decisions.md` 2027-01-01). On the operator's physical phone, with a debug build: the switch "Fail the next save" is in no Release build.

- [x] **[T2]** Developer Tools: turn on "Fail the next save", start a workout, pick an RIR and tap Log Set. A red message at the top names the set, no rest timer starts, and your RIR is still picked. Wait ten seconds: the message is still there. Tap Log Set again: the set is saved with your RIR, the rest starts, and the message goes by itself — a real failed save cannot be made on a phone, and how the message sits and stays on a real screen is in simulator tests only
  signed off: 2027-01-01 / operator's physical device
- [x] **[T2]** With a red message showing, pull down Control Center and close it, then lock the phone and unlock it. The message is still there each time. Tap it: it goes. Say whether it bothers you that it covers Close and Finish until you tap it — that it sits at the top is a bet
  signed off: 2027-01-01 / operator's physical device
- [x] **[T2]** Turn the switch on, finish a workout with a typed note and a recording, and tap Save Workout. The finish screen stays open with your note and recording. Tap Save Workout again: the workout is saved with both. Then turn the switch on and tap Start on Today: no logger opens, and a second tap starts the workout — what the finish screen and Today do after a failed save on a real phone is in simulator tests only
  signed off: 2027-01-01 / operator's physical device
- [x] **[T2]** Coach: turn the switch on and ask Coach to finish your workout, then tap Confirm. The card stays and the message says it could not save the workout. Tap Confirm again: the workout is finished, and Coach does not answer "That workout is already finished." — how a Coach card behaves after a failed save on a real phone is in unit tests only
  signed off: 2027-01-01 / operator's physical device
- [x] **[T2]** Voice: in the logger record a note on one exercise, tap Stop and at once pick another exercise. Go back: the recording and its text are on the first exercise, and the second has none — a real microphone and real speech recognition are in no test
  signed off: 2027-01-01 / operator's physical device
- [x] **[T2]** Voice: on the finish screen record a note, tap Stop and at once tap Save Workout. Open the workout in History: the recording plays, and its text is in the workout's note — a real microphone and real speech recognition are in no test
  signed off: 2027-01-01 / operator's physical device
- [x] **[T2]** Voice: start a recording in the logger and tap Close without Stop. Open the workout again: the recording is on its note. Do the same with Finish, and once more by going to the Home screen while recording and coming back — whether the recording is stopped and stored in the time iOS gives when the app leaves is not measured
  signed off: 2027-01-01 / operator's physical device
- [x] **[T2]** Voice: while recording, pull down Control Center and close it. The recording is still running. Then, during a phone call, tap Record: you see the red message that the recording could not start, and not "Microphone access needed" — what iOS does to a recorder in these moments is in no test
  signed off: 2027-01-01 / operator's physical device
- [x] **[T2]** Voice: play a voice note to its end, then play music from another app. The music plays as normal and is not paused or lowered by Priority One Workout — whether the app's player lets go of the phone's audio needs a phone (the audit's old point 5)
  signed off: 2027-01-01 / operator's physical device
- [x] **[T2]** Band: in a workout pick a band exercise and leave the band label empty. Under the gray Log Set you read "Enter a band label to log this set"; type a label and the line goes. In History, in Edit mode, clear a band set's label: the line shows under Update — no real band exercise of yours is in a test
  signed off: 2027-01-01 / operator's physical device
- [x] **[T2]** VoiceOver: with VoiceOver on, turn the switch on and tap Log Set. VoiceOver reads the message, and a double tap on it closes it — VoiceOver's speech is in no test
  signed off: 2027-01-01 / operator's physical device

speed-health-coach-tabs (the feature's phone checks, its section 12 — Speed: the Health calculation off the main thread, Coach builds the newest 20 exchanges, the tabs are not set up again; built 2027-01-01 to 2027-01-02, slices 1–6, the last 4ffedff; `docs/decisions.md` 2027-01-01 and 2027-01-02). On the operator's physical phone.

- [x] **[T2]** The recording, part 1: with the speed audit session, record three launches of the app as on 2026-12-30. The blocked time at opening is about a tenth of the 2.1 s measured then, and no single freeze is longer than a quarter of a second — a time on your iPhone cannot be a test
  signed off: 2027-01-02 / operator's physical device
- [x] **[T2]** The recording, part 2: record the same two minutes of taps as on 2026-12-30. Opening Coach, closing Coach and going back to Today each show no freeze over a quarter of a second, and the recording names no Health calculation on the main thread. The first tap on Progress and on Stats is not judged here — a time on your iPhone cannot be a test, and that the tabs' setting-up was the cause when Coach opens and closes is a bet
  signed off: 2027-01-02 / operator's physical device
- [x] **[T2]** Readiness, the same figures: on a morning, before you install this build, take a screenshot of the Readiness detail. Install the build, open the detail and pull Today down once: the verdict and all nine figures are the same as in the screenshot — the calculation now searches night by night, and your real Health samples are in no test
  signed off: 2027-01-02 / operator's physical device
- [x] **[T2]** Readiness, fresh and not stale: open the app in the morning once your Watch has synced. The card shows last night, not yesterday and not "Waiting for last night's data". Tap the card within five minutes: the detail shows the same figures at once and the same "Read at" time. Pull Today down: "Read at" moves to now. Leave the app for ten minutes and come back: "Read at" moves by itself — real Health data and a real morning are in no test
  signed off: 2027-01-02 / operator's physical device
- [x] **[T2]** Coach: open Coach with your own long conversation. It opens at the newest message. Scroll up to the top: earlier exchanges appear, and again each time you reach the top, back to the very first. Say whether the text jumps or you lose your place when they appear — that the place is kept is a bet, and a conversation as long as yours is in no test
  signed off: 2027-01-02 / operator's physical device
- [x] **[T2]** Coach: ask something with a long answer and stay at the bottom: the newest text stays in view, and at the end the thumbs and any card are in view. Ask again, and scroll up while it writes: the screen stays where you put it. Scroll back down: it follows again — how the scrolling feels with a real streamed answer is in no test
  signed off: 2027-01-02 / operator's physical device
- [x] **[T2]** Workout: start a workout and close the logger. The card on Today shows the right elapsed time at once and counts every second. Log a few sets in the logger and say whether it feels as quick as before or quicker — the one-second redraw was never measured, and only a real workout shows it
  signed off: 2027-01-02 / operator's physical device
- [x] **[T2]** Tabs: open a workout's detail in History, go to Progress and pick a range, open and close Coach, and come back. The detail is still open and the range still picked. With Face ID lock on, lock the phone during a workout and unlock it: you are back in the logger with your exercise — what the tabs keep on a real phone is in simulator tests only
  signed off: 2027-01-02 / operator's physical device

wrong-numbers (the feature's phone checks, its section 12 — Wrong numbers: every figure is shown as it is stored, and worked out one way; built 2027-01-02, slices 1–6, the last 55c6392; `docs/decisions.md` 2027-01-02). On the operator's physical phone.

- [x] **[T2]** Kilograms: switch the unit to kg in Settings, start a workout, and from a whole weight tap "+" once. The field shows the quarter, for example "60.25"; log it and the row reads "60.25 × 5". Look at History and Progress for that set: the same "60.25". Say whether two decimals look crowded anywhere, then switch back — no test and no picture runs in kg on a real screen, and that two decimals read well is a bet
  signed off: 2027-01-02 / operator's physical device
- [x] **[T2]** In a workout log a barbell set of Bench Press, pick Dumbbell in the variation chip, then tap the barbell set's row: the card says "Weight (lbs)" with the bar hint, not "Per hand". Change only the reps and tap Update: the row shows the same weight — which button calls the new rule is in no unit test
  signed off: 2027-01-02 / operator's physical device
- [x] **[T2]** In a workout open the variation chip of an exercise you did before: under "LAST TIME · …" you read "Last time · <day>", the same words as the block on the logger. Say whether the two lines that both begin with "last time" read well together — how it looks is not a test's to judge
  signed off: 2027-01-02 / operator's physical device
- [x] **[T2]** Coach: in a workout say "log 8 pull-ups, bodyweight" without a number. The card reads "BW × 8"; after Confirm the row reads "BW × 8" and Progress's added-load chart for Pull-up has today's point — what Coach sends on a real phone is in no test (write tools have no golden case)
  signed off: 2027-01-02 / operator's physical device
- [x] **[T2]** The repair: open an older workout in which Coach logged pull-ups or dips and the row read "— × 8". It now reads "BW × 8", and the workout's volume is what it was. If you have no such workout, say so and the check is closed — only your phone holds your real sets
  signed off: 2027-01-02 / operator's physical device
- [x] **[T2]** Progress: open the tab and two exercises' details. The lines are straight from point to point, every number is what it was before, and the tab opens without a wait you notice — a time on your iPhone cannot be a test; the recording is the Workshop's
  signed off: 2027-01-02 / operator's physical device
- [x] **[T2]** Stats: open the tab: the rest list and the notes list show what they showed before — the second read that was removed changes nothing a test can see
  signed off: 2027-01-02 / operator's physical device
- [x] **[T2]** Settings → Exercises → "+": name an exercise, give it two variations "Grip" and "grip" with one option each, and tap Save. The alert "Rename a variation" shows and nothing is saved; rename one and Save works — your own typing on a real keyboard is in simulator tests only
  signed off: 2027-01-02 / operator's physical device
- [x] **[T2]** Coach: ask Coach to create an exercise "Test Row" with two variations both called "Grip". Coach says that two variations have the same name and creates nothing — whether the model passes the refusal on in plain words needs a phone
  signed off: 2027-01-02 / operator's physical device
- [x] **[T2]** Settings → Backup and Restore: restore your latest backup file, then open History: bodyweight pull-ups and dips read "BW × …", none reads "— × …" — a restore of your real data is in no test
  signed off: 2027-01-02 / operator's physical device

## Phase 5 — work since the 5.3c close (2026-09-24 →)

The operator's sequence after 5.3c (`docs/roadmap.md`) has no sub-phase number yet. Its device checks are
recorded here as they happen; when the stretch closes, this section moves to the archive with its row in the
summary. Every check is on the operator's physical phone; the record does not name the phone model for these. The detail of each is in `docs/decisions.md` under
the build date, and in the roadmap archive.

### Pending

- [ ] **[T2]** On a weekday with two routines assigned, Today offers only one, and it alternates: after doing the
  offered routine, the next week's same weekday offers the other (the alternation helper, `docs/decisions.md`
  2026-11-09, 0455571).
- [ ] **[T2]** With VoiceOver on, the due routine in the + menu is read with "Due today" (follow-up (nz)).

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
- [x] **[T2]** Coach's OpenAI traffic is never written to disk ((db), built 2026-10-12, e556d44) — real files in the
  app's container, which the simulator can't stand in for. Every download is read-only (devicectl), compared by names
  and sizes only, never contents: (1) BEFORE the new build is installed, Claude Code downloads the app-data container;
  (2) the operator installs the build, opens FitLog once and asks Coach one question; (3) Claude Code downloads it
  again → `Library/Caches/<bundle id>/` holds none of `Cache.db`, `Cache.db-wal`, `Cache.db-shm` or `fsCachedData/`,
  none came back after the Coach turn, and nothing else changed.
  signed off: 2026-10-14 / operator's physical device — two app-data container copies (`~/FitLog-Private/cache-before/` and `cache-after/`). Before: `Cache.db` (155,648 bytes), `Cache.db-wal` (3,061,192 bytes), `Cache.db-shm` (32,768 bytes) and `fsCachedData/` (1 item). After the install, a launch and a Coach question: all four gone, none returned. iOS's other folders there (`com.apple.DictionaryServices/`, `com.apple.metal/`, `com.apple.metalfe/`) and everything else in `Library/Caches/` were unchanged; the store (`default.store` the same size) and the pre-restore snapshots (the same 2 entries) were unchanged. `VoiceNotes/` went from 63 to 65 files — none missing; the 2 new ones are dated after the install (new recordings).
- [x] **[T2]** The fail-safe voice-note orphan sweep (built 2026-10-16, b8df268): after installing this build on the
  phone, open FitLog → every voice note is still present and plays (session detail, and a logger note) — real
  recordings and a real store, which the simulator can't stand in for. The sweep now runs once per launch, at startup.
  signed off: 2026-10-17 / operator's physical device — after installing that build, the operator played several old voice notes, and every one was still there and played.
- [x] **[T2]** The sleep fix ("Fix sleep counting", built 2026-10-10, 53291da) — over a few mornings, with real
  HealthKit values: (1) FitLog's "last night" matches Apple Health's within a minute or two; (2) on a broken
  night, FitLog shows the FULL night; (3) "usual" looks plausible — real Watch data the simulator can't produce.
  signed off: 2026-10-26 / operator's physical device — over several mornings, FitLog's "last night" was compared with Apple Health's, and matched.
- [x] **[T2]** The sleep info icon (built 2026-10-10, 2700405): on the phone, tap the ⓘ beside "Sleep" on the
  Readiness detail screen → the explanation reads exactly as approved ("How FitLog counts sleep", the three
  paragraphs), legible in dark mode.
  signed off: 2026-10-26 / operator's physical device — the ⓘ was tapped on the phone; the explanation reads as approved, legible in dark mode.
- [x] **[T1]** The portrait lock (built 2026-10-12, 9e8fa46): on the phone, open FitLog and rotate the phone
  sideways → the app stays upright (portrait); iPad is unchanged. The simulator already shows it —
  `OrientationLockUITests` passes and plant P1 went RED with landscape restored — and the operator asked for the
  check on the phone too.
  signed off: 2026-10-26 / operator's physical device — with the phone turned sideways in FitLog, the app stayed upright.
- [x] **[T2]** The re-record that never loses the existing recording ((dc), built 2026-10-17, d45a2d1): on the phone,
  re-record an existing voice note → the new take plays, and the note's text is unchanged unless you chose to replace
  it — a real microphone recording, which the simulator can't make.
  signed off: 2026-10-26 / operator's physical device — an existing voice note was re-recorded; the new take plays.
- [x] **[T2]** Deleting a workout is all-or-nothing ((dz), built 2026-10-17, 9cfd7dc): on the phone, delete a throwaway
  workout that has a voice note → the workout and its recording are both gone — a real recording and a real store,
  which the simulator can't stand in for.
  signed off: 2026-10-26 / operator's physical device — a throwaway workout with a voice note was deleted; the workout and its recording are both gone.

## Retired and moved checks

Checks taken out of the pending lists by the operator's decisions of 2026-10-06. Each keeps its original
wording, verbatim, with its reason and its new home.

- **Phase 5.4 · Bundle B6 — RETIRED, 2026-11-09, superseded by the readiness rubric** (`docs/decisions.md`
  2026-11-08). Original: "**[T2]** A +2 bpm day with low HRV reads Take it easier once Apple's resting heart rate
  arrives." Reason: it tests the pre-rubric verdict rule; the rubric judges resting heart rate in whole bpm (+2 is
  Normal) and HRV in percent tiers, and resting heart rate is now the night-time measure (F3). New home: the rubric's
  two-week check and F3's checks.
- **Phase 5.4 · Bundle B6 — RETIRED, 2026-11-09, superseded by the readiness rubric** (`docs/decisions.md`
  2026-11-08). Original: "**[T2]** A big resting-heart-rate jump with low HRV still reads Rest today." Reason: it tests
  the pre-rubric verdict rule; the rubric's Rest today is resting heart rate +10 bpm, or +5 together with HRV 20% or
  more below, pinned by `ReadinessVerdictTests.testVerdict_restCombinations`. New home: the rubric's two-week check.
- **Phase 5.4 · Slice 2b — OBSERVED and REPLACED, 2026-11-08.** Original: "**[T2]** The verdicts: over a week, the
  card's verdicts look plausible against how the operator feels." Observed 2026-11-08, which led to the readiness rubric (`docs/decisions.md` 2026-11-08). New home: the rubric's pending
  check, "Over two weeks, the rubric's yellow days match how you feel".
- **Phase 5.4 · Slice 3a — MOVED, 2026-11-08, to `docs/roadmap.md` follow-up (mk).** Original: "**[T2]** The
  temperature unit: with the iPhone's Temperature setting switched between °C and °F, FitLog's wrist temperature
  follows it, including after returning to the app." Observed 2026-11-08: FitLog shows °F whatever the iPhone's
  Temperature setting, because it follows the region's body-temperature convention. Reason: the operator's wording
  decision (LOCKED wording in CLAUDE.md rule #4 and `docs/features/healthkit.md`). New home: follow-up (mk).
- **Phase 5.4 · Slice 2a — RETIRED, 2026-11-08, answered by a replay.** Original: "**[T2]** Resting heart rate in the
  morning: when Apple writes the day's value, and what FitLog shows before then." Reason: answered by the read-only
  replay of the operator's history — Apple's value is often written only after the next midnight (`docs/decisions.md` 2026-11-08, F3). New home: none — F3 replaces Apple's value on the card.
- **Phase 5.4 · Bundle B6 — RETIRED, 2026-11-08, answered by a replay.** Original: "**[T2]** The time Apple's resting
  heart rate arrives each day, and how often the morning card says it's not in yet." Reason: the same replay (it is often written only after the next midnight;  `docs/decisions.md` 2026-11-08, F3). New home: none.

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
  "iCloud backup and restore", IC6), so a quota failure there is never shown to the user; a write failure in the app is a
  toast. New home: this entry. Since 2026-11-21 (iCloud backup you can watch finish, slice 2, 9b161de) the upload
  is observed: iCloud full, any other upload error and a failed write show in orange in the Back Up to iCloud row,
  with no toast, so this limitation no longer holds (`docs/roadmap.md` follow-up (qs), closed).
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
