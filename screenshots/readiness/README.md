# readiness screenshots — hand-captured on a physical device

These captures show the Apple Health **connected** state, which the simulator cannot produce: it has no
real HealthKit or Apple Watch values. Owner doc: `docs/features/healthkit.md`.

## What they are

- **Captured BY HAND** on 2026-10-10 on the operator's **iPhone 16 Pro Max**, dark, with real Watch data.
- **886 × 1926** — not the **1206 × 2622** (iPhone 17) that `scripts/regen-screenshots.sh` pins, and not
  the phone's native 1320 × 2868 (likely scaled down when they were sent to the Mac).
- **No test and no regen script produces or overwrites them.** `screenshots/readiness/` is not in the
  regen script's folder map, and no UI test captures the connected state.

| File | What it documents |
| --- | --- |
| `readiness-01-detail-connected-dark.png` | the Readiness detail screen: the two "Coming later" slots, the triad, and More signals |
| `../home/home-06-readiness-connected-dark.png` | Today with the CONNECTED readiness card (sleep, HRV, resting heart rate, each with its usual) |

**`screenshots/home/home-06-readiness-connected-dark.png` is hand-captured too**, in the same sitting.
The other `home/` shots (01–05) come from `HomeScreenshotTests` and show the non-connected card; a
regen of `home/` rewrites only those five, by name, and leaves 06 alone.

## Personal data

These images are test-made in this public copy, in every version. **Re-check them before the repo is
ever made public** — the same re-decision as the store fixtures in `docs/roadmap.md` release readiness.
