# readiness screenshots — one hand-captured with real data, two from a test with fixture values

These captures show the Apple Health **connected** state. The simulator has no real HealthKit or Apple Watch
values, so `readiness-01` (and `home/home-06`) were captured BY HAND on a phone with real data, while
`readiness-02` and `readiness-03` come from a UI test that feeds fixed, synthetic values. Owner doc:
`docs/features/healthkit.md`.

## readiness-01 (and home-06) — hand-captured, real data

- **Captured BY HAND** on 2026-10-10 on the operator's **iPhone 16 Pro Max**, dark, with real Watch data.
- **886 × 1926** — not the **1206 × 2622** (iPhone 17) that `scripts/regen-screenshots.sh` pins, and not
  the phone's native 1320 × 2868 (likely scaled down when they were sent to the Mac).
- **No test and no regen script produces or overwrites them.** `screenshots/readiness/` is not in the
  regen script's folder map, and no UI test captures them.

## readiness-02 and readiness-03 — produced by a test, fixture values

- Produced by `ReadinessScreenshotTests/testDetailSleepInfoIcon_andExplanation`, launched with the
  simulator-only `-uitestReadinessFixture` (fixed, SYNTHETIC values from `UITestSeed`, not the operator's), and
  saved here by `/capture`; 1206 × 2622, the pinned simulator, dark.
- `readiness-02-detail-sleep-info-icon-dark.png` — the detail screen with the ⓘ beside "Sleep".
- `readiness-03-sleep-info-explanation-dark.png` — the "How FitLog counts sleep" explanation, open.

| File | What it documents |
| --- | --- |
| `readiness-01-detail-connected-dark.png` | the Readiness detail screen: the two "Coming later" slots, the triad, and More signals (hand-captured, real data) |
| `readiness-02-detail-sleep-info-icon-dark.png` | the detail screen with the Sleep ⓘ (test, fixture values) |
| `readiness-03-sleep-info-explanation-dark.png` | the "How FitLog counts sleep" explanation (test, fixture values) |
| `../home/home-06-readiness-connected-dark.png` | Today with the CONNECTED readiness card (sleep, HRV, resting heart rate, each with its usual) |

**`screenshots/home/home-06-readiness-connected-dark.png` is hand-captured too**, in the same sitting.
The other `home/` shots (01–05) come from `HomeScreenshotTests` and show the non-connected card; a
regen of `home/` rewrites only those five, by name, and leaves 06 alone.

## Personal data

`readiness-01` and `home/home-06` are test-made in this public copy, in every version. **Re-check them before the repo is
ever made public** — the same re-decision as the store fixtures in `docs/roadmap.md` release readiness.
