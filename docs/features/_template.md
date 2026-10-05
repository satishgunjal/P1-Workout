<!--
TEMPLATE: copy to docs/features/<name>.md and replace every <placeholder>. Keep the sections, in this order.
Size aim: short enough to read in full before touching the code. This is guidance, not a hard limit (the
hard limit arrives with the drift checks in R4). A doc that outgrows it is usually carrying history, and
history belongs in docs/decisions.md, not here.
The rules for this shape: CLAUDE.md "Feature-doc lifecycle".
-->
# <Feature name>

<One line: what this feature is.>

## Scope

**Owns:** <what this doc is the authority for.>

**Does not own:** <each neighbouring concern, with a pointer to the doc that owns it — e.g. "the rest timer →
docs/features/logger.md".>

## Locked decisions

<Every LOCKED decision for this feature, gathered here and nowhere else in the doc. No autonomous process may
change one; escalate to the human. Numbered with this doc's prefix plus a sequence (<P>1, <P>2, …). A number
is never reused: a retired decision stays, marked superseded, with a pointer to what replaced it.>

- **<P>1 — <the rule>.** WHY: <one line>. (formerly <old label> — only if renumbered) · decisions.md:
  <YYYY-MM-DD — entry title>
- **<P>2 — ~~<the retired rule>~~ SUPERSEDED by <P>n.** (formerly <old label>) · decisions.md:
  <YYYY-MM-DD — entry title>

## Current behaviour

<How the feature works NOW: what the user sees, then what a builder needs — the files that implement it, data
flow, state, ordering, empty and error states. Current truth only: no build labels, no "AS BUILT (Build N)"
sections, no "previously…" narrative.>

## Rules for changing it

<The invariants a change must keep, and the check that guards each one (a named test, a gate step, a
verify-fitlog check). An invariant with no guard says so.>

## Known issues

- <The issue, in one line.> → roadmap: <the docs/roadmap.md follow-up that tracks it>

## History

<If this doc was restructured: its original, verbatim and not authoritative, is
docs/archive/features/<name>-<YYYY-MM-DD>.md. The why behind every decision above is in docs/decisions.md.
No changelog and no build-by-build narrative here.>
