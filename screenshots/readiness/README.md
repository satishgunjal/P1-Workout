# readiness screenshots — all test-made, with synthetic fixture values

These captures show the Apple Health **connected** state — all but `readiness-16`, the primer, which shows the
never-asked state (`-uitestHealthNotAsked`). The simulator has no real HealthKit or Apple Watch
values, so every shot comes from a UI test launched with the simulator-only `-uitestReadinessFixture` (fixed,
SYNTHETIC values from `UITestSeed`, built through the readiness logic — never the operator's), a named variant
(`-uitestReadinessVariant<Name>`, green by default) and, for the training context, `-uitestSeedReadinessTraining`;
`readiness-18` adds `-uitestReadinessHoldRefresh`, which keeps every refresh after the launch's first one running.
Every detail-screen shot shows the "Last 7 days" strip of the daily readiness history; without
`-uitestSeedReadinessHistory` its six earlier days are empty rings and only today's cell, the live card's, has a colour.
Saved here by `/capture`; 1206 × 2622, the pinned simulator, dark. Owner doc: `docs/features/healthkit.md`.

Until Phase 5.4 slice 2b, `readiness-01` and `home/home-06` were captured BY HAND on the operator's phone ((hd)). Both are now test-made under the same names.

| File | Test (`ReadinessScreenshotTests` unless named) | What it documents |
| --- | --- | --- |
| `readiness-01-detail-connected-dark.png` | `testDetailConnected_readyToTrain` | the detail screen: the green verdict with its reason, suggestion and training context, the "Last 7 days" strip, then the triad and More signals |
| `readiness-02-detail-sleep-info-icon-dark.png` | `testDetailSleepInfoIcon_andExplanation` | the detail screen with the Sleep ⓘ, below the strip |
| `readiness-03-sleep-info-explanation-dark.png` | `testDetailSleepInfoIcon_andExplanation` | the "How FitLog counts sleep" explanation, the strip dimmed behind it |
| `readiness-04-card-ready-dark.png` | `testCard_readyToTrain` | the Today card: Ready to train |
| `readiness-05-card-take-it-easier-dark.png` | `testCard_takeItEasier` | the Today card: Take it easier — "HRV 21% below your usual" |
| `readiness-06-card-rest-dark.png` | `testCard_restToday` | the Today card: Rest today — "HRV 21% below your usual · Resting heart rate up 5 bpm" |
| `readiness-07-card-learning-dark.png` | `testCard_learning` | the Today card: Learning your normal · 10 of 14 nights |
| `readiness-08-card-waiting-dark.png` | `testCard_waiting` | the Today card: Waiting for last night's data |
| `readiness-09-card-partial-dark.png` | `testCard_partial` | the Today card: a verdict without resting heart rate, and its note |
| `readiness-10-detail-verdict-dark.png` | `testDetailVerdict_andHowReadinessWorks` | the detail screen: Take it easier, its reason with figures, the ⓘ, and the strip (today orange) |
| `readiness-11-how-readiness-works-dark.png` | `testDetailVerdict_andHowReadinessWorks` | the "How readiness works" explanation — the nine paragraphs of the rubric (2026-11-08), signs of strain the seventh |
| `readiness-12-card-sleep-under-usual-dark.png` | `testCard_sleepUnderUsual_withANote` | the Today card: Take it easier — the reason "Sleep 1h 40m under your usual" (4h 3m against a usual of 5h 43m), then after the suggestion the note "Resting heart rate slightly up — 3 bpm" |
| `readiness-13-card-signs-of-strain-dark.png` | `testCard_signsOfStrain` | the Today card: Take it easier from signs of strain alone — the line "Signs of strain over the last few nights" and its signals |
| `readiness-14-detail-signs-of-strain-dark.png` | `testDetailSignsOfStrain` | the detail screen: the strip, then the signs-of-strain section — each signal's line over the window, and the reminder that these are signs, not a diagnosis |
| `readiness-15-detail-history-strip-dark.png` | `testDetailHistoryStrip` | the detail screen's "Last 7 days" strip over the history seed: not enough data, waiting, learning, an empty ring for a day with no record, Rest today, Take it easier, and today's Ready to train |
| `readiness-16-health-primer-dark.png` | `testHealthPrimer` | the Health primer, never asked: "FitLog only reads this. It keeps a short daily readiness summary on your iPhone — not your full Health data." |
| `readiness-17-card-allow-heart-rate-dark.png` | `testCard_allowHeartRate` | the Today card, connected, for a user not yet asked about heart rate (`-uitestHeartRateNotAsked`): Ready to train, the rows, then "Allow heart rate for your morning reading" and "Read at 8:00 AM"; its tap opens the primer |
| `readiness-18-detail-refreshing-dark.png` | `testDetailRefreshing_spinnerInPlaceOfTheArrow` | the detail screen while a refresh runs (`-uitestReadinessHoldRefresh`): the small spinner, read by VoiceOver as "Refreshing", in the toolbar's Refresh button's place, over the green fixture's verdict and "Read at 8:00 AM" |
| `../home/home-06-readiness-connected-dark.png` | `HomeScreenshotTests.testHomeReadinessConnected` | Today with the connected card over the history seed |

`screenshots/readiness/` is not in `scripts/regen-screenshots.sh`'s folder map; `home/` is, so a regen of
`home/` now rewrites `home-06` too, by name.
