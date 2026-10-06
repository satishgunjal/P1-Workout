---
description: Produce a SHORT current-state brief for a new phase or a new design chat — git, the last gate, the current phase and NEXT list, open follow-ups, device sign-off, the docs map and the last five commits. Optional feature names append those docs' Locked decisions. Read-only.
disable-model-invocation: true
user-invocable: true
argument-hint: "[feature …]"
---

# /brief — the current-state brief

The operator runs this at the start of a new phase or a new design chat and pastes the output into the
design session, which has no repo access. It is **SHORT** — a few screens, a hard ceiling of about 20 KB —
and holds **current state only, never whole docs**. **Every figure comes from the tool that owns it**:
git for git, the gate's marker for the gate, the docs for what they hold. Nothing is assumed or recalled.

**READ-ONLY.** Do not edit, create or delete any file; do not build, test, fetch or commit.

## How to run it

Run the script below as ONE shell command from the repo root (a script or `bash -c`, so its `trap` removes
the temporary index). Paste its output verbatim — no summaries, no commentary — then add the HANDBACK
block. `$ARGUMENTS` is the optional list of feature names (`/brief coach agent-layer`): each named
`docs/features/<name>.md` gets its "Locked decisions" section appended, verbatim. With no argument, no doc
content is included.

The brief reads these headings by their EXACT current names: in `docs/roadmap.md`, `## Current phase`
(which holds the `**CURRENT PHASE:` line and the `### NEXT — in order` list) and `## Open follow-ups`; in
`docs/device-signoff.md`, `## Phase summary`. `## v2 Phase sequence` is one line per phase, so it is NOT
used to describe what a phase covers. If a heading is missing, the script prints `MISSING:` for it and the
brief says so plainly — never guess the content.

```bash
FEATURES="$ARGUMENTS"
cd "$(git rev-parse --show-toplevel)" || exit 1

echo "# FitLog brief — $(date '+%Y-%m-%d %H:%M')"

echo; echo "## a. Git"
echo "Local HEAD: $(git log -1 --format='%h %s')"
if [ -z "$(git status --porcelain)" ]; then echo "Tree: CLEAN"; else echo "Tree: DIRTY"; git status --short; fi
local_main="$(git rev-parse main 2>/dev/null)"
remote_main="$(git ls-remote origin refs/heads/main 2>/dev/null | cut -f1)"
if [ -z "$remote_main" ]; then echo "origin/main: UNREACHABLE (ls-remote failed) — sync NOT checked"
elif [ "$local_main" = "$remote_main" ]; then echo "Local main = origin/main (${local_main:0:7}, checked with ls-remote)"
else echo "Local main ${local_main:0:7} ≠ origin/main ${remote_main:0:7} (checked with ls-remote)"; fi

echo; echo "## b. Last gate (.claude/.gate-passed)"
if [ -f .claude/.gate-passed ]; then
  python3 - <<'PY'
import json, datetime
m = json.load(open('.claude/.gate-passed'))
at = datetime.datetime.fromtimestamp(m['gatedAt']).strftime('%Y-%m-%d %H:%M') if m.get('gatedAt') else 'unknown'
print(f"Verdict: {m.get('verdict')} · gated {at} · unit {m.get('unitTests')} · UI {m.get('uiTests')} ({m.get('countMethod')})")
print(f"Written against HEAD {str(m.get('headSha'))[:7]} · tested tree {str(m.get('testedTree'))[:8]}")
PY
  tmp_index="$(mktemp "${TMPDIR:-/tmp}/fitlog-gate-index.XXXXXX")"
  trap 'rm -f "$tmp_index"' EXIT
  export GIT_INDEX_FILE="$tmp_index"
  git read-tree HEAD 2>/dev/null || : > "$tmp_index"
  git add -A
  working_tree="$(git write-tree)"
  unset GIT_INDEX_FILE
  tested="$(git rev-parse 'refs/gate/last-tested^{tree}' 2>/dev/null)"
  if [ "$working_tree" = "$tested" ]; then echo "Current tree MATCHES the tested tree"
  else echo "Current tree does NOT match the tested tree (working ${working_tree:0:8} · tested ${tested:0:8})"; fi
else
  echo "MISSING: .claude/.gate-passed — no green gate on record"
fi

FEATURES="$FEATURES" python3 - <<'PY'
import os, re, glob

def section(text, heading):
    """The lines under an exact '## ' heading, up to the next '## ' heading; None if absent."""
    lines = text.split('\n')
    for i, l in enumerate(lines):
        if l.strip() == heading:
            out = []
            for m in lines[i + 1:]:
                if m.startswith('## '):
                    break
                out.append(m)
            return '\n'.join(out).strip('\n')
    return None

road = open('docs/roadmap.md').read()
sign = open('docs/device-signoff.md').read()

print('\n## c. Current phase and NEXT (docs/roadmap.md, verbatim)')
cur = section(road, '## Current phase')
if cur is None:
    print('MISSING: "## Current phase" in docs/roadmap.md')
else:
    if '**CURRENT PHASE:' not in cur:
        print('MISSING: the **CURRENT PHASE:** line in "## Current phase"')
    print(cur)

print('\n## d. Open follow-ups (label + first sentence; HIGH first)')
fu = section(road, '## Open follow-ups')
if fu is None:
    print('MISSING: "## Open follow-ups" in docs/roadmap.md')
else:
    items, cur_item = [], None
    for l in fu.split('\n'):
        if re.match(r'^- \([a-z]{1,2}\) ', l):
            cur_item = l[2:]; items.append(cur_item)
        elif cur_item is not None and l.startswith('  ') and l.strip():
            items[-1] = items[-1] + ' ' + l.strip(); cur_item = items[-1]
        else:
            cur_item = None
    def first(s):
        m = re.search(r'(?<![A-Z][a-z])\.\s', s)
        return s[:m.start() + 1] if m else s
    lines = [first(s) for s in items]
    high = [s for s in lines if 'HIGH' in s]
    print(f'{len(lines)} open; {len(high)} HIGH')
    for s in high + [s for s in lines if s not in high]:
        print('- ' + s)

print('\n## e. Device sign-off (docs/device-signoff.md, "## Phase summary")')
ps = section(sign, '## Phase summary')
if ps is None:
    print('MISSING: "## Phase summary" in docs/device-signoff.md')
else:
    for l in ps.split('\n'):
        cells = [c.strip() for c in l.strip().strip('|').split('|')]
        if len(cells) >= 2 and cells[0] not in ('Phase', '---'):
            status = cells[1].replace('**', '').split('. ')[0]
            status = status if len(status) <= 110 else status[:109] + '…'
            print(f'- {cells[0]}: {status}')
    # Cross-check: unticked items counted under each phase heading of the file itself.
    counts, phase = {}, None
    for l in sign.split('\n'):
        if l.startswith('### Phase') or l.startswith('## Phase 5 —'):
            phase = l.lstrip('#').strip()
        elif l.startswith('## ') and not l.startswith('## Pending checks'):
            phase = None
        if phase and l.startswith('- [ ]'):
            counts[phase] = counts.get(phase, 0) + 1
    print('Pending, counted in the file: ' + ' · '.join(f'{p} {n}' for p, n in counts.items())
          + f" · total {len(re.findall(r'^- \[ \]', sign, re.M))}")

print('\n## f. Docs map (docs/features/*.md)')
for f in sorted(glob.glob('docs/features/*.md')):
    name = os.path.basename(f)[:-3]
    if name == '_template':
        continue
    t = open(f).read()
    locks = re.findall(r'^- \*\*([A-Z])(\d+) — ', t, re.M)
    lk = (f'locks {locks[0][0]}1–{locks[0][0]}{max(int(n) for _, n in locks)} ({len(locks)})'
          if locks else 'no lock prefix yet')
    print(f'- {name} · {lk} · {t.count(chr(10))} lines')

feats = os.environ.get('FEATURES', '').split()
for name in feats:
    f = f'docs/features/{name}.md'
    print(f'\n## Locked decisions — {name} (verbatim)')
    if not os.path.exists(f):
        print(f'MISSING: {f} does not exist'); continue
    t = open(f).read()
    head = next((l for l in t.split('\n') if re.match(r'^## locked decisions\b', l, re.I)), None)
    print(section(t, head) if head else f'MISSING: no "## Locked decisions" section in {f}')
PY

echo; echo "## g. Last five commits"
git log -5 --format='%h %s'
```

## HANDBACK — the last action

```text
HANDBACK
Gate verdict: NOT RUN (read-only brief; the last gate is in section b)
Tests: NOT MEASURED (owned by /gate; the last counts are in section b)
Commit hash: current HEAD <short hash>; no commit
Findings:
<every MISSING line; the brief's size in bytes, and a note if it is over 20 KB; or none>
Deviations from the prompt:
<one deviation per line, or none>
```
