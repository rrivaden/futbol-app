# Parity checklist

This file is the checklist form of the Parity Matrix in
`.kiro/specs/multi-platform-watch-apps/design.md` (Requirements 1.6, 2.2, 2.3).
The design's table is the source of truth for components, APIs and adaptations.
This file only records which test proves each row on each platform.

## How to fill it

- Rows use the design's IDs and short names: F1 to F28 (Garmin features), G1 to G5
  (Garmin-only items), C1 to C4 (decision 3 C companion features).
- Columns: Core (Kotlin) = Android_Core, Core (Swift) = Apple_Core, Wear = Wear_App,
  watchOS = Watch_App, Android comp. = Android_Companion, iOS comp. = iOS_Companion.
- Each open cell is `[ ]`. When a passing test covers the row on that platform, change it
  to `[x]` followed by the test name, for example `[x] MatchControllerTest.stoppageAfterLengthChange`
  or `[x] vector stoppage-*`. Several tests are separated by `;`.
- An adapted behaviour (footnotes and the design's "adaptation" notes) needs a test of the
  adapted behaviour on that platform (Requirement 2.3).
- `n/a — reason` cells are fixed by the design and need no test. Do not turn an open cell
  into `n/a` without changing the design first.
- A row is done only when every cell is `[x] <test>` or `n/a — reason`. Task 10.4 checks
  that every row is done.
- Who fills what: task 4.14 Core (Kotlin), task 7.8 Core (Swift), task 5.13 Wear,
  task 8.11 watchOS, task 6.7 Android comp., task 9.4 iOS comp.; rows C1 to C4 are filled by
  tasks 6.35 (Android columns) and 9.34 (Apple columns).

## Garmin features (F1 to F28)

| # | Feature | Core (Kotlin) | Core (Swift) | Wear | watchOS | Android comp. | iOS comp. |
|---|---|---|---|---|---|---|---|
| F1 | Pre-match: GPS/HR status, "45 min × 2", start hint, Settings, back exits [^f1] | [ ] | [ ] | [ ] | [ ] | n/a — companion shows nothing live | n/a — companion shows nothing live |
| F2 | Start: Session + Period 1, "Can't start" | [ ] | [ ] | [ ] | [ ] | n/a — watch only | n/a — watch only |
| F3 | Match Clock per Period, Count down display | [ ] | [ ] | [ ] | [ ] | n/a — watch only | n/a — watch only |
| F4 | Stoppage "+mm:ss" | [ ] | [ ] | [ ] | [ ] | [ ] | [ ] |
| F5 | End-of-half alert + banner, re-arm on length change [^f5] | [ ] | [ ] | [ ] | [ ] | n/a — watch only | n/a — watch only |
| F6 | Half prompt on the Primary_Action once due | [ ] | [ ] | [ ] | [ ] | n/a — watch only | n/a — watch only |
| F7 | On pitch / Sideline toggle, Sideline screen, timer keeps running | [ ] | [ ] | [ ] | [ ] | n/a — watch only | n/a — watch only |
| F8 | Playing/Sideline time, on-pitch odometer [^core] | [ ] | [ ] | [ ] | [ ] | [ ] | [ ] |
| F9 | Two Data Pages, cyclic swipe, "--", units [^f9] | [ ] | [ ] | [ ] | [ ] | [ ] | [ ] |
| F10 | HR zone (from the Max HR setting) | [ ] | [ ] | [ ] | [ ] | n/a — zone shown only on the watch | n/a — zone shown only on the watch |
| F11 | End half from Match Menu with confirmation | [ ] | [ ] | [ ] | [ ] | n/a — watch only | n/a — watch only |
| F12 | Break screens with stats and hint | [ ] | [ ] | [ ] | [ ] | n/a — watch only | n/a — watch only |
| F13 | End match in a Break | [ ] | [ ] | [ ] | [ ] | n/a — watch only | n/a — watch only |
| F14 | Knockout, Full-Time Decision, FULL TIME screen | [ ] | [ ] | [ ] | [ ] | n/a — watch only | n/a — watch only |
| F15 | Extra Time (ET1/ET2, ET Length, banners, prompts) | [ ] | [ ] | [ ] | [ ] | [ ] | [ ] |
| F16 | Shootout: quadrants, marks, Undo kick, cap 30, decided, End shootout | [ ] | [ ] | [ ] | [ ] | [ ] | [ ] |
| F17 | Score: goals, cue, GOAL flash, Undo Goal, "Next match" | [ ] | [ ] | [ ] | [ ] | [ ] | [ ] |
| F18 | Lock: input ignored, hold to unlock with cue, Primary_Action still works [^f18] | [ ] | [ ] | [ ] | [ ] | n/a — watch only | n/a — watch only |
| F19 | Back never exits during a Match [^f19] | [ ] | [ ] | [ ] | [ ] | n/a — watch only | n/a — watch only |
| F20 | Summary: totals + per-Period pages, Elapsed, score line | [ ] | [ ] | [ ] | [ ] | [ ] | [ ] |
| F21 | Save menu, Discard confirm, Resume, failure toasts | [ ] | [ ] | [ ] | [ ] | [ ] | [ ] |
| F22 | Settings, persistence, "Not saved" [^f22] | [ ] | [ ] | [ ] | [ ] | [ ] | [ ] |
| F23 | Native activity, one lap per Period, match facts [^f23] | [ ] | [ ] | [ ] | [ ] | [ ] | n/a — the Watch_App writes HealthKit itself |
| F24 | GPS on in Periods, off in Breaks and after Save/Discard | [ ] | [ ] | [ ] | [ ] | [ ] | [ ] |
| F25 | Focus-loss hardening, journal recovery | [ ] | [ ] | [ ] | [ ] | n/a — watch only | n/a — watch only |
| F26 | Toasts and overlays never change state | [ ] | [ ] | [ ] | [ ] | n/a — watch only | n/a — watch only |
| F27 | Broadcast look: palette, team colours, icons | [ ] | [ ] | [ ] | [ ] | [ ] | [ ] |
| F28 | Number of Periods fixed at 2 [^core] | [ ] | [ ] | [ ] | [ ] | n/a — watch only | n/a — watch only |

## Garmin-only items (G1 to G5)

| # | Item | Core (Kotlin) | Core (Swift) | Wear | watchOS | Android comp. | iOS comp. |
|---|---|---|---|---|---|---|---|
| G1 | Recording tip (Every Second) | n/a — not ported | n/a — not ported | n/a — Health Services records at its own rate | n/a — HealthKit records at its own rate | n/a — Garmin only | n/a — Garmin only |
| G2 | FIT file, `tools/fit-check`, `tools/match-report` | n/a — not ported | n/a — not ported | n/a — replaced by Match_Record (F21, F23) | n/a — replaced by Match_Record (F21, F23) | n/a — replaced by the match detail (F20) | n/a — replaced by the match detail (F20) |
| G3 | Memory budget, globals, `(:tour)` rule | n/a — Garmin only | n/a — Garmin only | [ ] [^g3] | [ ] [^g3] | n/a — Garmin only | n/a — Garmin only |
| G4 | Screenshot tour build → demo mode + screenshots | [ ] | [ ] | [ ] | [ ] | n/a — Garmin only | n/a — Garmin only |
| G5 | Layout chord math (`Layout.mc`) | n/a — not ported | n/a — not ported | [ ] [^g5] | [ ] [^g5] | n/a — Garmin only | n/a — Garmin only |

## Decision 3 C companion features (C1 to C4, not on Garmin)

| # | Feature | Core (Kotlin) | Core (Swift) | Wear | watchOS | Android comp. | iOS comp. |
|---|---|---|---|---|---|---|---|
| C1 | Settings editing from the phone (Req 18) | [ ] | [ ] | [ ] | [ ] | [ ] | [ ] |
| C2 | Live match view (Req 19) | [ ] | [ ] | [ ] | [ ] | [ ] | [ ] |
| C3 | Heat_Map (Req 20) | [ ] | [ ] | n/a — nothing computed or shown on the watch | n/a — nothing computed or shown on the watch | [ ] | [ ] |
| C4 | Garmin FIT import (Req 21) | [ ] | [ ] | n/a — import is phone only | n/a — import is phone only | [ ] | [ ] |

## Notes

[^f1]: watchOS has no back on the root screen; the HR status may show `--` until kickoff (S6).
[^f5]: Adaptation: no tone on either platform (design "F5 tone"); test the vibration/haptic only.
[^core]: The design names no platform API here (Core only); the watch columns still need an app-level test of the shown values.
[^f9]: watchOS calories are active + basal = total kcal, no adaptation left. Companion cells are the C2 live view (distance, HR); the C2 test may be cited.
[^f18]: Adaptation: the Action_Bar is ignored while locked; Water Lock on watchOS is independent.
[^f19]: Requirement 3.9: system buttons not delivered to apps (Wear primary crown button, Apple side button, Digital Crown press) are not used.
[^f22]: Adaptation (watchOS): `UserDefaults` cannot report a failed write, so "Not saved" never shows. Companion cells are the C1 settings screen; the C1 test may be cited.
[^f23]: Android_Companion writes Health Connect (design "Health store mapping"); imported Matches are never written (Req 21.6).
[^g3]: Replaced by Requirement 16; cite the Requirement 16 test.
[^g5]: Replaced by Compose (round and square) and SwiftUI layout; cite the screenshot test.
