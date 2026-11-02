# Match Clock and Labels Fix Bugfix Design

## Overview

Six defects found in the vivoactive3m simulator are fixed with small, targeted changes. Terminology follows `.kiro/specs/futbol-activity-tracker/` and `bugfix.md`.

| # | Defect | Fix in one line |
|---|--------|-----------------|
| 1 | Data Recording reminder crowds the Pre-Match screen | Remove it from `PreMatchView`; add a "Recording tip" info item to the Settings menu |
| 2 | Team colours navy / red; red equals `Theme.BAD` | `Theme.HOME = 0x55AAFF` (sky blue), `Theme.AWAY = 0xFFFF55` (yellow), confirmable at review |
| 3 | "HALF TIME" banner and "Half time?" prompt in the last regulation half | New core decision `MatchState.isLastPeriod`, exposed as `MatchController.isLastPeriod()`; Toast and prompt pick "FULL TIME" / "Full time?" from it |
| 4 | Count down defaults to off | `SettingsModel.DEFAULT_CLOCK_DOWN = true` |
| 5 | Paused screen has only Resume / Stop | Quadrant layout chosen by the user: Resume (top-left), Stop (top-right), End half (whole bottom half) |
| 6 | Summary(STOPPED) Elapsed keeps growing | `MatchController.onStopTapped` freezes Elapsed like FINISHED and ENDED_AT_HALFTIME |

Every decision that can be made without the UI goes into `source/core` (`MatchState`, `MatchController`, `InputPolicy`, `SettingsModel`), so the bug condition and preservation properties run as `(:test)` code with the existing fakes. FIT output, lap handling and the state machine's transitions are unchanged.

## Glossary

- **Bug_Condition (C)**: the set of inputs that trigger one of defects 1.1 to 1.8 in `bugfix.md`. It is the union of six sub-conditions C1..C6 (one per defect), defined in Bug Details.
- **Property (P)**: the correct behaviour for an input in C, from Expected Behavior 2.1 to 2.9 in `bugfix.md`.
- **Preservation**: behaviour for inputs outside C that must stay exactly as today (Unchanged Behavior 3.1 to 3.13).
- **F / F'**: the code before / after the fix.
- **Last regulation half**: the Period whose number equals Number of Periods (`period >= numPeriods`, the same test `onEndHalfConfirmed` already uses to choose Summary(FINISHED) over Halftime).
- **End-of-half banner**: the amber Toast pushed by `Toast.halfTimeIfDue` once per end-of-half alert (`MatchController.alertCount()`).
- **Half prompt**: the Menu2 opened by `HalfPromptDelegate.open` when the button is pressed in Playing and `endHalfDue()` is true.
- **Paused tap areas**: the regions of the Paused screen that `InputPolicy.onTap` maps to actions. In F: top half RESUME, bottom half STOP. In F': top-left quadrant (`x < w/2`, `y < h/2`) RESUME, top-right quadrant (`x >= w/2`, `y < h/2`) STOP, bottom half (`y >= h/2`, any `x`) END_HALF. All divisions are integer `w / 2` and `h / 2`.
- **Frozen Elapsed**: `_elapsedFrozen` / `_frozenElapsedMs` in `MatchController`, returned by `summaryElapsedMs()` in SUMMARY and SAVE_MENU.
- **Palette colour**: an RGB value whose channels are each 00, 55, AA or FF (vivoactive3m 64-colour MIP display).

## Bug Details

### Bug Condition

The defects have independent causes, so C is a union. Each sub-condition names the input, the state it arrives in, and the defective output it produces in F.

- **C1 (reminder)**: `PreMatchView.onLayout/onUpdate` loads `Rez.Strings.Reminder` and draws up to 3 XTINY lines whenever `reminderDismissed()` is false.
- **C2 (team colours)**: `Theme.HOME = 0x0055AA` and `Theme.AWAY = 0xAA0000` are read by `Toast.goal`, `DataPageView._drawPill` and `SummaryView._pill`. AWAY equals `Theme.BAD`.
- **C3 (half vs full time)**: `Toast.halfTimeIfDue` always loads `Rez.Strings.HalfTimeBanner`, and `HalfPromptDelegate.open` always uses `Rez.Strings.HalfPrompt`. Neither checks `period == numPeriods`.
- **C4 (count-down default)**: `SettingsModel.DEFAULT_CLOCK_DOWN = false` is used when the stored `clockDown` value is missing or not a Boolean.
- **C5 (Paused options)**: `InputPolicy.onTap` in PAUSED returns `RESUME` for `y < h/2` and `STOP` otherwise. No action ends the half. With the new quadrant layout, every unlocked Paused tap whose F action differs from the F' action is in C5: the bottom half (F STOP, F' END_HALF) and the top-right quadrant (F RESUME, F' STOP).
- **C6 (Elapsed after Stop)**: `MatchController.onStopTapped` sets `_endReason = STOPPED` and enters SUMMARY without `_freezeElapsed`, so `summaryElapsedMs()` falls through to the live `_snapshot.elapsedTimeMs`.

**Formal Specification:**
```
TYPE Input =
    Render(view, controllerState, settings)          // a view draws
  | Alert(period, numPeriods, clockMs, halfMs)       // end-of-half alert fires (alertCount changed)
  | ButtonDue(period, numPeriods)                    // button in PLAYING with endHalfDue()
  | Load(stored)                                     // SettingsModel load; stored = key -> value map
  | Tap(state, locked, x, y, w, h)                   // tap on an in-match screen
  | StopThenRead(t0, t1)                             // Stop tapped at time t0, Elapsed read at t1 > t0
  | Goal(home)                                       // a goal is scored

FUNCTION isBugCondition(input)
  INPUT: input of type Input
  OUTPUT: boolean

  RETURN C1(input) OR C2(input) OR C3(input) OR C4(input) OR C5(input) OR C6(input)
END FUNCTION

FUNCTION C1(i)  RETURN i is Render AND i.view = PRE_MATCH AND NOT i.settings.reminderDismissed
FUNCTION C2(i)  RETURN i is Goal OR (i is Render AND i.view IN {DATA_PAGE_0, SUMMARY} AND score on)
FUNCTION C3(i)  RETURN (i is Alert AND i.clockMs >= i.halfMs OR i is ButtonDue)
                       AND i.period >= i.numPeriods
FUNCTION C4(i)  RETURN i is Load AND NOT (i.stored["clockDown"] instanceof Boolean)
FUNCTION C5(i)  RETURN i is Tap AND i.state = PAUSED AND NOT i.locked
                       AND ( i.y >= i.h / 2                        // bottom half: F STOP, F' END_HALF
                             OR i.x >= i.w / 2 )                   // top-right: F RESUME, F' STOP
FUNCTION C6(i)  RETURN i is StopThenRead AND state at t1 IN {SUMMARY, SAVE_MENU}
                       AND endReason = STOPPED
```

C5 is every unlocked Paused tap whose action changes: `y >= h/2` (F STOP, F' END_HALF) and, for `y < h/2`, `x >= w/2` (F RESUME, F' STOP). Only top-left taps (`x < w/2`, `y < h/2`) are outside C5 among unlocked Paused taps, and F' must treat them as F does (RESUME). C2 covers every goal and every score-pill render, because the colour constants change everywhere they are used.

### Examples

- **C3, banner**: 2 Periods, 45 min. In Period 2 the Match Clock reaches 45:00. F shows "HALF TIME". F' shows "FULL TIME" with the same amber ring, "45:00" sub-text and 3 s timeout.
- **C3, prompt**: same match at 46:10 in Period 2, button pressed. F opens "Half time?" with Pause / "End 2nd half". F' opens "Full time?" with the same two items.
- **C3, 3 Periods**: in Period 2 of 3 the banner stays "HALF TIME" (not C3). In Period 3 it reads "FULL TIME".
- **C4**: first run, empty storage. F shows "45:00" counting up. F' shows "45:00 ▼ left" counting down, then "+0:12" Stoppage after Half Length.
- **C5, bottom half**: Paused, unlocked, 240x240 screen, tap at (60, 150) or (200, 200). F returns STOP and shows Summary(STOPPED). F' returns END_HALF and pushes the Confirmation "End 1st half?".
- **C5, top-right**: Paused, unlocked, 240x240, tap at (180, 70). F returns RESUME. F' returns STOP and shows Summary(STOPPED).
- **C5, boundaries on 240x240**: (120, 119) is RESUME in F and STOP in F' (x = w/2 is the right quadrant); (119, 120) is STOP in F and END_HALF in F'.
- **Not C5**: Paused, unlocked, tap at (60, 70) or (119, 119). RESUME in F and F'.
- **C6**: Stop at Session elapsed 31:04, Summary left open 20 s. F shows 31:24. F' shows 31:04.
- **C2**: home goal. F rings the GOAL flash in navy 0x0055AA. F' uses sky blue 0x55AAFF. The away score pill changes from 0xAA0000 with white text to 0xFFFF55 with black text.
- **Edge, numPeriods changed mid-match**: Number of Periods raised from 2 to 3 during Period 2 (allowed by `minNumPeriods`). The decision is read when the banner or prompt opens, so Period 2 now gets "HALF TIME", and the label agrees with what End Half will actually do (Halftime).
- **Edge, locked Paused**: taps at (60, 70), (180, 70) and (120, 150) while locked return NONE in F and F' (not C5). The button still resumes.

## Expected Behavior

### Preservation Requirements

**Unchanged Behaviors:**
- Non-last Periods keep the "HALF TIME" banner and the "Half time?" prompt with the same items and actions (3.1, 3.2).
- Summary(FINISHED) and Summary(ENDED_AT_HALFTIME) keep their frozen Elapsed; Resume from the Save menu clears it and returns to the same states with held clocks (3.3, 3.4).
- A stored `clockDown` value wins over the default; toggling persists (3.5). Count-down display rules stay as in `Format.displayClockMs` / `Format.isCountingDown` (3.6).
- Paused: button resumes even when locked; taps are NONE while locked; hold opens the Match Menu; back is consumed (3.7). Top-left taps still resume, as in F. The other Paused tap areas change by design (2.7) and are not preserved.
- Taps in every state other than PAUSED map to the same Action as F (3.7).
- End Half from any entry point, including the new Paused End half button, runs the same `onEndHalfConfirmed()`: lap fields, Session timer stop, GPS off at Halftime, lap closed at the next kickoff, same FIT output (3.8).
- Halftime keeps End Match in the Match Menu and the "HALF TIME" title (3.9).
- GOAL flash: black background, 8 px ring, scorer's number in the team colour, same duration and dismiss input (3.10).
- `Theme.STOPPAGE`, `Theme.ACCENT`, `Theme.BAD` and `Theme.ZONES` keep their values (3.11).
- Every stored settings key still round-trips, including `reminderDismissed` (3.12). Its getter and setter stay in `SettingsModel` even though no screen reads it any more.
- Tour code stays `(:tour)`-only, `source/core` stays free of UI and device imports, and the app stays under 253 globals (3.13).

**Scope:**
All inputs outside C are unaffected by this fix. This includes:
- Alerts and button presses in any Period before the last regulation half.
- Settings loads where `clockDown` is stored as a Boolean.
- Taps in PLAYING, PRE_MATCH, HALFTIME, SUMMARY and SAVE_MENU, all taps while locked, and unlocked Paused taps in the top-left quadrant.
- The Physical Button, hold and back on the Paused screen, locked or not.
- Elapsed reads in Summary(FINISHED) / Summary(ENDED_AT_HALFTIME), and in any state other than SUMMARY / SAVE_MENU.
- All drawing that does not use `Theme.HOME` / `Theme.AWAY`.
- FIT records, laps and session fields for every path.

## Hypothesized Root Cause

The causes were confirmed by reading the code.

1. **No last-Period decision for labels (C3)**: `Toast.halfTimeIfDue` (`source/ui/Toast.mc`) pushes `Rez.Strings.HalfTimeBanner` unconditionally, and `HalfPromptDelegate.open` (`source/ui/MatchMenu.mc`) uses `Rez.Strings.HalfPrompt` unconditionally. The only last-Period test lives inline in `MatchController.onEndHalfConfirmed` (`_period < _settings.numPeriods()`), so the UI has nothing to ask.

2. **Wrong default (C4)**: `SettingsModel.DEFAULT_CLOCK_DOWN = false`, and `test/SettingsExampleTest.mc` line 55 asserts `!s.clockDown()` on fresh settings.

3. **Two-way Paused split (C5)**: `InputPolicy.onTap` returns `(y < h / 2) ? RESUME : STOP` in PAUSED and ignores `x`, `InputPolicy.Action` has no END_HALF, and `PausedView` draws only two actions stacked above and below the clock. The END_HALF intent itself is already allowed from PAUSED in `MatchState` ("Playing|Paused -> Halftime or Summary(FINISHED)"), so only the input path is missing.

4. **Missing freeze on Stop (C6)**: `onStopTapped` never calls `_freezeElapsed`. The comment on `summaryElapsedMs()` records this as intended ("Summary(STOPPED), whose clock still runs"), which conflicts with Req 2.8.

5. **Colour constants (C2)**: `Theme.HOME = 0x0055AA`, `Theme.AWAY = 0xAA0000`.

6. **Reminder on Pre-Match (C1)**: `PreMatchView` lays out and draws `Rez.Strings.Reminder`, with tap-to-dismiss through `ReminderConfirmDelegate`.

## Correctness Properties

Property 1: Bug Condition - Full time in the last regulation half

_For any_ Period `p` and Number of Periods `n` with `1 <= p` and `n >= p`, `MatchState.isLastPeriod(p, n)` SHALL be true exactly when `p >= n`. _For any_ controller reached through a random sequence of intents, `MatchController.isLastPeriod()` SHALL equal `MatchState.isLastPeriod(getPeriod(), numPeriods())`. When it is true and the half is ended, the controller SHALL enter SUMMARY with endReason FINISHED; when it is false, it SHALL enter HALFTIME. The banner text SHALL be "FULL TIME" and the prompt title "Full time?" exactly when `isLastPeriod()` is true.

**Validates: Requirements 2.4, 2.5, 3.1, 3.2**

Property 2: Bug Condition - Count down on by default

_For any_ stored settings map whose `clockDown` value is missing or not a Boolean (other keys random, valid or invalid), a freshly loaded `SettingsModel` SHALL report `clockDown() == true`.

**Validates: Requirements 2.6**

Property 3: Preservation - Stored Count down wins

_For any_ stored settings map with a Boolean `clockDown` value `b`, the loaded `SettingsModel` SHALL report `clockDown() == b`; after `setClockDown(v)` and a reload from the same storage it SHALL report `v`. Every other key, including `reminderDismissed`, SHALL round-trip as in F.

**Validates: Requirements 3.5, 3.12**

Property 4: Bug Condition - Paused quadrant layout

_For any_ screen size `w, h` in [100, 500], `page`, `scoreOn`, and unlocked Paused tap `(x, y)` with `0 <= x < w`, `0 <= y < h` in C5: `InputPolicy.onTap(PAUSED, false, page, x, y, w, h, scoreOn)` SHALL return END_HALF when `y >= h / 2` (any `x`), and STOP when `y < h / 2` and `x >= w / 2`. Feeding END_HALF through the Paused dispatcher and confirming SHALL leave the controller in the same state, Period, end reason, recorder call log and GPS state as confirming End Half from the Match Menu in the same rig; declining SHALL leave the controller unchanged in PAUSED. Feeding the top-right STOP through the dispatcher SHALL give the same controller result as `onStopTapped()` (Summary(STOPPED)).

**Validates: Requirements 2.7, 2.9, 3.8**

Property 5: Preservation - Paused button, lock, hold and back; other states' taps

_For any_ `w, h, page, scoreOn` and Paused tap in the top-left quadrant (`x < w / 2`, `y < h / 2`), `onTap` SHALL return RESUME, as F does. With `locked = true` every tap in every state SHALL return NONE (Property 22 of the base spec, extended to END_HALF). Taps in every non-PAUSED state SHALL return the same Action as F. `onBack` SHALL return true in PAUSED, locked or not. For any random sequence of buttons, taps, swipes, holds and time steps on a locked controller, state, score and page SHALL match an unlocked twin that receives only the buttons and time steps (so the button still resumes from Paused while locked).

**Validates: Requirements 3.7**

Property 6: Bug Condition - Elapsed frozen after Stop

_For any_ Match reaching Paused through a random intent prefix, and _for any_ sequence of fake-time advances and ticks after `onStopTapped()` (including `onSummaryDone()` into SAVE_MENU), `summaryElapsedMs()` SHALL equal the metrics elapsed time read at the Stop. After `onResumeChosen()` it SHALL again equal the live `snapshot().elapsedTimeMs`.

**Validates: Requirements 2.8**

Property 7: Preservation - Elapsed for other end reasons and states

_For any_ random intent sequence, in Summary / SAVE_MENU after FINISHED or ENDED_AT_HALFTIME `summaryElapsedMs()` SHALL equal the value read when the match ended (as in F), and in every other state it SHALL equal `snapshot().elapsedTimeMs`. Resume from the Save menu SHALL return to Playing (STOPPED, FINISHED) or Halftime (ENDED_AT_HALFTIME) with the Match Clock and halftime timer continuing from their held values, and the recorder call log SHALL equal F's for the same sequence.

**Validates: Requirements 3.3, 3.4, 3.8**

Property 8: Bug Condition - Team colours

`Theme.HOME` and `Theme.AWAY` SHALL be palette colours, different from each other and from `Theme.STOPPAGE`, `Theme.ACCENT`, `Theme.BAD` and `Theme.BG`, with Rec. 601 luma >= 128 (readable on black), and `Theme.onColor(HOME)` and `Theme.onColor(AWAY)` SHALL be `Theme.BG` (dark text on the light pills). `Theme.STOPPAGE`, `Theme.ACCENT`, `Theme.BAD` and `Theme.ZONES` SHALL keep their F values.

**Validates: Requirements 2.2, 2.3, 3.10, 3.11**

## Fix Implementation

### Changes Required

Assuming the root cause analysis is correct:

**File**: `source/core/MatchState.mc`

**Function**: new `isLastPeriod(period as Number, numPeriods as Number) as Boolean`

**Specific Changes**:
1. **Pure decision**: `return period >= numPeriods;`. A function inside the existing module adds no global.

**File**: `source/core/MatchController.mc`

**Functions**: new `isLastPeriod()`, `onEndHalfConfirmed`, `onStopTapped`, `summaryElapsedMs` (comment only)

**Specific Changes**:
1. **Expose the decision**: `function isLastPeriod() as Boolean { return MatchState.isLastPeriod(_period, _settings.numPeriods()); }`.
2. **One source of truth**: `onEndHalfConfirmed` replaces `if (_period < _settings.numPeriods())` with `if (!isLastPeriod())`. Same result for every input, so the label can never disagree with the transition.
3. **Freeze on Stop**: in `onStopTapped`, call `_freezeElapsed(_met.read())` before `_setState(MatchState.SUMMARY)`. The metrics port is read-only; the recorder still gets no call, so FIT output is unchanged. `onResumeChosen` already calls `_clearFrozenElapsed()` for all end reasons, and `_resetMatch` clears it on Save / Discard.
4. **Comments**: update the `_elapsedFrozen` and `summaryElapsedMs()` comments to list STOPPED.

**File**: `source/core/SettingsModel.mc`

**Specific Changes**:
1. **Default**: `const DEFAULT_CLOCK_DOWN = true;` (comment unchanged in meaning). The load path (`v instanceof Boolean ? v : DEFAULT_CLOCK_DOWN`) stays as is, so stored values still win.

**File**: `source/core/InputPolicy.mc`

**Function**: `onTap`, `Action` enum

**Specific Changes**:
1. **New action**: `enum Action { NONE, RESUME, STOP, GOAL_HOME, GOAL_AWAY, DISMISS_REMINDER, END_HALF }`. Appended last so existing numeric values do not shift (tests log them).
2. **Quadrants in PAUSED** (integer arithmetic, same as the divider lines drawn by `PausedView`):
   ```
   if (state == MatchState.PAUSED) {
       if (y >= h / 2) { return END_HALF; }       // bottom half, any x
       return (x < w / 2) ? RESUME : STOP;        // top-left / top-right
   }
   ```
   The lock check stays first, so locked taps remain NONE. The header comment ("Paused Screen: ...") is updated to the quadrant rule.
3. **Why this layout**: the user chose it. Resume and Stop sit side by side in the top half, each in its own quadrant, and End half gets the whole bottom half as one button. End half is the only one of the three behind a Confirmation, so its large area is safe: a stray tap there costs one "No". Stop has no confirmation, but its quadrant is now away from the bottom of the screen, where the player's thumb rests when lifting the watch, and the Save menu after Summary still offers Resume. Resume remains reachable with the Physical Button, locked or not, so shrinking its tap area to one quadrant does not slow the common case. On a 240 px round screen each top quadrant is about 100 px wide at the label row (chord about 215 px at y = 80 minus the divider gaps), enough for an icon and "Resume" / "Stop" in FONT_SMALL; the bottom half is 225 px wide just below `h/2`, enough for "End Period 3" in FONT_MEDIUM.

**File**: `source/ui/PausedView.mc`

**Function**: `onLayout`, `onUpdate`

**Specific Changes**:
1. **Layout** (rows computed in `onLayout` from font heights and `Renderer.chord`, as today; y values below are for the 240x240 vivoactive3m and scale with the real size):
   ```
   y  12   lock / no-GPS indicators                     (unchanged)
   y ~30   "Paused"            XTINY, MUTED, centred     (header, spans both quadrants)
   y ~51   Period row          XTINY: "1H  ▼ left" or "2H  +1:12" (moved up from above the clock)
   ------- vertical DIM divider at x = w/2, from below the Period row to h/2
   y ~91   [▶ Resume]  |  [■ Stop]                       one row, each centred in its quadrant
   ======= horizontal DIM divider at y = h/2, full chord, unbroken
   y ~148  [whistle  End 1st half]                       large, centred on w/2
   y ~190  45:00 / 12:34 ▼                               Match Clock, MUTED (dimmed)
   ```
   - **Header**: title and Period row (Stoppage in STOPPAGE when > 0, else the "▼ left" hint when counting down, same `_drawPeriod` logic) are informational and sit above the vertical divider, so no label straddles it.
   - **Resume / Stop row**: two `Renderer.iconValue` calls on the same row. Each gets `maxW = Renderer.chord(dc, top, bottom) / 2 - DIV_GAP` (DIV_GAP about 6 px from the vertical divider) and is centred at `w/2 - DIV_GAP - maxW/2` (Resume: ACCENT play icon, "Resume") or `w/2 + DIV_GAP + maxW/2` (Stop: BAD square, "Stop"). Centring inside the chord, not at `w/4`, keeps the icons clear of the round bezel. Icon 22 px, ladder `[FONT_SMALL, FONT_TINY, FONT_XTINY]`. The row is centred between the Period row and `h/2`.
   - **End half row**: whistle icon (26 px, `Theme.STOPPAGE`) and `Renderer.endHalfLabel(period, numPeriods, false)` in TEXT via `Renderer.iconValue`, ladder `[FONT_MEDIUM, FONT_SMALL, FONT_TINY]`, `maxW` from the chord of its own band. It sits just below `h/2`, the widest part of the lower half, so the named label is the largest text on the screen.
   - **Match Clock**: dimmed MUTED clock (`Format.displayClockMs`, as today) centred below the End half row, `CLOCK_FONT = FONT_NUMBER_MEDIUM`, stepping down to `FONT_NUMBER_MILD` if its chord is too narrow. The clock is not a separate target: taps on it are End half, like the rest of the bottom half.
   - **"Play mm:ss" row**: dropped from the Paused screen. On 240x240 it would sit at about y = 225, where the chord (about 90 px) is narrower than the text plus margins. Period Playing Time is still shown on Halftime and Summary.
2. **Dividers**: one unbroken full-chord DIM divider at `h/2` (the clock no longer straddles it, so the LINE_GAP break goes) and one DIM vertical divider at `x = w/2` from just below the Period row to `h/2`. Both use the same integers as InputPolicy.
3. **Fit check**: `onLayout` stacks the bottom rows from `h/2` down and checks that the clock's bottom stays inside the circle with `Renderer.chord >= clock width`. If not, it steps the clock font down, then the End half ladder. Font ladders and `Renderer.chord` handle the 218x218 and rectangular cases with the same code. The tour screenshot confirms the vivoactive3m layout.
4. **Label refresh**: the End half label is built in `onUpdate` (Period and Number of Periods can change while paused), not cached in `initialize`. `_stopY`, `_playY` and `_playedText` go; `_actionY`, `_endHalfY` and `_clockY` replace them.
5. **Header comment**: rewritten to describe the quadrants and match `InputPolicy.onTap`.

**File**: `source/ui/InputDelegates.mc`

**Function**: `MatchInputDelegate.onTap`

**Specific Changes**:
1. **Dispatch END_HALF**: `case InputPolicy.END_HALF: PausedEndHalf.confirm(_controller); break;`.
2. **New class `PausedEndHalf extends WatchUi.ConfirmationDelegate`** (one global). Its static `confirm(controller)` pushes `WatchUi.Confirmation(Renderer.endHalfLabel(period, numPeriods, true))` with a new `PausedEndHalf` as the delegate, so the confirmation text matches the Match Menu's. On CONFIRM_YES it starts a one-shot `Timer` for `MatchMenuDelegate.END_HALF_DELAY_MS` and, when it fires, calls `controller.onEndHalfConfirmed()` only if the state is still PAUSED and the Period is unchanged. This is the same deferral the Match Menu uses, because the system pops the Confirmation after `onResponse` returns and the router must not switch views under it. CONFIRM_NO does nothing, so the Paused screen returns unchanged.
3. **Banner after confirm**: no change. Ending the last half from Paused goes to Summary(FINISHED), so no FULL TIME banner is pushed there (the banner is tied to the Match Clock alert, which already fired at Half Length).

**File**: `source/ui/Toast.mc`

**Function**: `halfTimeIfDue`

**Specific Changes**:
1. **Pick the text**: `var id = c.isLastPeriod() ? Rez.Strings.FullTimeBanner : Rez.Strings.HalfTimeBanner;`. Ring, sub-text, `BANNER_MS` and the `_seenAlerts` once-per-alert logic are unchanged. The function name stays to avoid touching every caller; the header comment says it shows HALF TIME or FULL TIME.

**File**: `source/ui/MatchMenu.mc`

**Function**: `HalfPromptDelegate.open`

**Specific Changes**:
1. **Pick the title**: `{:title => controller.isLastPeriod() ? Rez.Strings.FullPrompt : Rez.Strings.HalfPrompt}`. Items and `onSelect` unchanged.

**File**: `source/ui/Theme.mc`

**Specific Changes**:
1. **Team colours**: `const HOME = 0x55AAFF; // sky blue` and `const AWAY = 0xFFFF55; // yellow`. The user can switch AWAY to white `0xFFFFFF` at review by editing this one line; both options pass Property 8.
2. **Pill contrast**: no code change. `DataPageView._drawPill` and `SummaryView._pill` already draw text in `Theme.onColor(color)`, which returns `BG` (black) for both new colours (luma 154 for 0x55AAFF, 235 for 0xFFFF55, 255 for 0xFFFFFF). The header comment ("HOME / AWAY ... onColor() gives TEXT") is updated to say team pills get dark text.
3. **Known similarity**: HOME 0x55AAFF is close to HR zone 2 (0x00AAFF). They never share a screen element (score vs HR), so this is acceptable; noted for review.

**File**: `source/ui/PreMatchView.mc`

**Specific Changes**:
1. **Remove the reminder**: drop the reminder block layout, `_reminder`, `_remBlock`, `_hintWith`, `_reminderRow`, `reminderHit`, the deferred "Not saved" toast, the `PreMatchDelegate.onDismissReminder` override and the `ReminderConfirmDelegate` class (-1 global). The hint row always uses the "without reminder" position. `InputPolicy` still returns DISMISS_REMINDER in PRE_MATCH; the base `MatchInputDelegate.onDismissReminder` returns false, so the tap is not consumed, as today when the reminder is dismissed.

**File**: `source/ui/SettingsMenu.mc`

**Specific Changes**:
1. **Info item**: append `ThemeIcon.item(Rez.Strings.RecordingTip, null, :recTip, :gear, Graphics.COLOR_BLACK)` (last item, below Count down). `onSelect` with `:recTip` pushes `new TipView(Rez.Strings.RecordingTipText)` with a plain `new WatchUi.BehaviorDelegate()`, whose default back pops the view. No setting is read or written.
2. **New class `TipView`** (one global, offsets the removed `ReminderConfirmDelegate`): black background, plain text in TEXT (no icon), wrapped to the round screen with the same chord-based wrapping PreMatchView used for the reminder (moved into `Renderer` if it is not already there), FONT_XTINY, centred.

**File**: `resources/strings/strings.xml`

**Specific Changes**:
1. Add `FullTimeBanner` "FULL TIME", `FullPrompt` "Full time?", `RecordingTip` "Recording tip", `RecordingTipText` "For heat maps and sprints, set Settings > System > Data Recording to Every Second." Remove `Reminder` once nothing references it (resource ids are not globals).

**File**: `source/ui/Tour.mc` (all `(:tour)`) and `tools/sim-docker/tour.sh`

**Specific Changes**:
1. **Paused with countdown and End half**: a new step early in the 1st half (before Half Length, Count down on by default) that pauses and marks `paused-countdown`, showing the quadrant layout with "▼ left" in the Period row and the "End 1st half" button. The existing `paused` step (after Half Length) stays and now shows the same layout with Stoppage in the Period row.
2. **Paused End half confirmation**: a step that calls `PausedEndHalf.confirm(_c)` while paused and marks `paused-end-half-confirm`, then pops it with no change.
3. **FULL TIME banner**: the existing step 16 (`_clockTo(halfMs + 40000)` in Period 2) gets `_mark("fulltime-banner")` and keeps its 4 s wait; a `full-time-prompt` step opens `HalfPromptDelegate.open(_c)` before the Match Menu step.
4. **Recording tip**: after `settings`, a step pushes `TipView` and marks `settings-recording-tip`, then pops it.
5. **Remove** the explicit `_c.applyClockDown(true)` in step 15 (now the default), and drop the Pre-Match reminder from the `prematch` shot expectations.
6. **tour.sh**: capture is driven by `TOUR` lines, so no per-shot code is needed. Raise the default `TOUR_TIMEOUT` from 240 to 300 s for the extra steps and update the header comment. Contact sheets pick the new shots up automatically.

**Tests to update** (each file stays wrapped in one `(:test)` module):
- `test/SettingsExampleTest.mc`: "clockDown should default to true".
- `test/InputPolicyTest.mc` `inputPolicyPausedTapHalves`: today's cases tap at x = 120 = w/2 ("paused top" expects RESUME) and in the bottom half (expects STOP); rewrite to the quadrants (e.g. (60, 30) RESUME, (180, 30) STOP, (120, 200) END_HALF). The locked cases stay NONE.
- `test/InputPolicyTapHalvesTest.mc`: replace the halves reference model with the quadrant model (`y >= h/2` END_HALF, else `x < w/2` RESUME, else STOP); boundary cases at `x = w/2 - 1`, `x = w/2` and `y = h/2 - 1`, `y = h/2` on 240x240, 218x218 and the existing odd and rectangular sizes; `controllerPausedTaps` taps (w/2 - 1, h/2 - 1) to resume, (w/2, h/2 - 1) to stop, and (any x, h/2) to reach the End half confirmation path.
- `test/InputPolicyP22Test.mc`: the dispatcher maps END_HALF (to the confirmed End Half intent) and its reference model uses the quadrant rule; locked taps still NONE, the button still resumes.
- Any MatchController test asserting live Elapsed in Summary(STOPPED) (search `summaryElapsedMs` in `test/`).
- Any test that relies on Count down being off by default for clock display (search `clockDown` in `test/`); set it explicitly instead.

**Globals budget**: +`PausedEndHalf`, +`TipView`, −`ReminderConfirmDelegate`, +1 test module per new test file. The release build's globals count is checked with the existing `scripts/build.sh` output before and after.

## Testing Strategy

### Validation Approach

The testing strategy follows a two-phase approach: first, surface counterexamples that demonstrate the bug on unfixed code, then verify the fix works correctly and preserves existing behavior. Core properties run in the Connect IQ test runner (`scripts/build.sh test`) with the fakes in `test/Fakes.mc` and a seeded `Prng`, split across `(:test)` functions to stay under the simulator watchdog, as `MatchClockPropertyTest.mc` and `InputPolicyP22Test.mc` do. UI behaviour (banner text, prompt title, Paused layout, colours, Recording tip) is checked with the tour screenshots.

### Exploratory Bug Condition Checking

**Goal**: Surface counterexamples that demonstrate the bug BEFORE implementing the fix. Confirm or refute the root cause analysis. If we refute, we will need to re-hypothesize.

**Test Plan**: Write core tests against F that encode the expected behaviour. `isLastPeriod` does not exist in F, so the C3 exploration compares `onEndHalfConfirmed`'s outcome with the label the UI would choose (always "half" in F).

**Test Cases**:
1. **Default clock**: load `SettingsModel` from empty fake storage, assert `clockDown()` is true (will fail on unfixed code).
2. **Paused bottom half**: `InputPolicy.onTap(PAUSED, false, 0, 60, 150, 240, 240, false)` is not STOP (will fail on unfixed code: returns STOP).
3. **Paused top-right**: `InputPolicy.onTap(PAUSED, false, 0, 180, 70, 240, 240, false)` is not RESUME (will fail on unfixed code: returns RESUME).
4. **Stop freeze**: reach Paused, `onStopTapped()`, advance fake time 20 s and tick, assert `summaryElapsedMs()` unchanged (will fail on unfixed code: grows by 20 000 ms).
5. **Last half label**: in Period 2 of 2, the half ends in SUMMARY(FINISHED) while the prompt/banner resource chosen by F is the half-time one (will fail on unfixed code; observed via the tour shot `fulltime-banner` reading "HALF TIME").

**Expected Counterexamples**:
- `clockDown() == false` on empty storage; STOP for every Paused tap with y >= h/2; RESUME for every Paused tap with y < h/2 and x >= w/2; Elapsed growing in Summary(STOPPED); "HALF TIME" in the last Period.
- Possible causes: those listed in Hypothesized Root Cause. Any other failure means a cause was missed.

### Fix Checking

**Goal**: Verify that for all inputs where the bug condition holds, the fixed function produces the expected behavior.

**Pseudocode:**
```
FOR ALL input WHERE isBugCondition(input) DO
  result := F'(input)
  ASSERT expectedBehavior(result)
END FOR

FUNCTION expectedBehavior(result)      // by sub-condition
  C1: PreMatch draws no reminder; Settings has "Recording tip" -> TipView; back pops, settings unchanged
  C2: colour = new Theme.HOME / Theme.AWAY; pill text = Theme.BG
  C3: banner text = "FULL TIME", prompt title = "Full time?", items and actions unchanged
  C4: clockDown() = true
  C5: y >= h/2 -> action = END_HALF; confirm => same controller result as Match Menu End Half; decline => unchanged
      y < h/2 AND x >= w/2 -> action = STOP; same controller result as onStopTapped (Summary(STOPPED))
  C6: summaryElapsedMs() = elapsed read at Stop, until Resume
END FUNCTION
```

### Preservation Checking

**Goal**: Verify that for all inputs where the bug condition does NOT hold, the fixed function produces the same result as the original function.

**Pseudocode:**
```
FOR ALL input WHERE NOT isBugCondition(input) DO
  ASSERT F(input) = F'(input)
END FOR
```

**Testing Approach**: Property-based testing is recommended for preservation checking because:
- It generates many test cases automatically across the input domain
- It catches edge cases that manual unit tests might miss
- It provides strong guarantees that behavior is unchanged for all non-buggy inputs

**Test Plan**: Observe behavior on UNFIXED code first for Paused top-left taps, locked taps, the Paused button / hold / back, taps in other states, stored `clockDown` values, Elapsed for FINISHED / ENDED_AT_HALFTIME, and End Half transitions, then write property-based tests capturing that behavior. F is not kept in the build, so the expected values are written as reference-model functions in the test (as `InputPolicyP22Test.mc` does), checked against F before the fix and F' after.

**Test Cases**:
1. **Tap preservation**: random Paused taps in the top-left quadrant return RESUME, and all taps in other states give the same Action as the reference model of F (Property 5). Paused taps in the top-right quadrant and the bottom half are not preserved (they change by design).
2. **Lock, button, hold and back preservation**: the Property 22 twin-rig test extended with END_HALF in the dispatcher; locked taps NONE in every state; `onBack(locked, PAUSED)` true; the button resumes from Paused while locked (Property 5).
3. **Elapsed and Resume preservation**: random intent sequences ending in FINISHED or ENDED_AT_HALFTIME keep the frozen value and Resume targets; recorder call logs match the reference (Property 7).
4. **Stored settings preservation**: random stored maps with Boolean `clockDown` and all other keys round-trip (Property 3).

### Unit Tests

- `MatchState.isLastPeriod` table: (1,2) false, (2,2) true, (2,3) false, (3,3) true, (3,2) true.
- `MatchController.isLastPeriod()` across kickoff, Halftime, Period 2, and after raising Number of Periods mid-match.
- `InputPolicy.onTap` Paused boundaries on 240x240 and 218x218: `x = w/2 - 1` and `x = w/2` at `y = h/2 - 1` (RESUME / STOP), and `y = h/2 - 1` and `y = h/2` at `x = 0`, `w/2 - 1`, `w/2`, `w - 1` (top quadrant / END_HALF).
- `onStopTapped` then `onSummaryDone` then time steps: Elapsed frozen in SUMMARY and SAVE_MENU; `onResumeChosen` returns to the live value.
- `SettingsModel` default `clockDown` true; stored false still loads false.
- `Theme` colours: palette, distinctness, luma and `onColor` checks (Property 8).

### Property-Based Tests

- `MatchStateLastPeriodPropertyTest.mc` (Property 1): random intent sequences on the controller rig; at every step `isLastPeriod()` matches the pure function, and End Half's outcome matches it.
- `SettingsClockDownPropertyTest.mc` (Properties 2, 3): random stored maps with missing, wrong-typed and Boolean `clockDown`.
- `InputPolicyPausedQuadrantsPropertyTest.mc` (Properties 4, 5): random `w, h, x, y, page, scoreOn, locked, state`; plus a twin-rig check that END_HALF confirmed from Paused equals Match Menu End Half and a top-right STOP equals `onStopTapped()`.
- `MatchControllerElapsedPropertyTest.mc` (Properties 6, 7): random prefixes to each end reason, random time steps, Resume and Save / Discard.
- Existing `InputPolicyP22Test.mc` updated for the new action.

### Integration Tests

- Tour run (`scripts/build.sh tour-shots`): check `prematch` (no tip), `goal-home` / `goal-away` (sky blue / yellow ring, dark pill text), `paused-countdown` (Resume left and Stop right in the top half with the vertical divider at w/2, "▼ left" in the Period row, "End 1st half" large in the bottom half, dimmed clock below it, no "Play" row, no text crossing a divider), `paused` (same layout with "+mm:ss" Stoppage), `paused-end-half-confirm` ("End 1st half?"), `fulltime-banner` ("FULL TIME"), `full-time-prompt` ("Full time?"), `settings-recording-tip` (full tip text).
- Mac simulator manual pass: Paused top-left tap resumes, top-right tap stops; locked Paused ignores all three areas and the button still resumes; Paused → End half → No returns to Paused; Paused → End half → Yes in Period 1 goes to Halftime and in Period 2 goes to Summary(FINISHED); Paused → Stop → Summary, Elapsed constant for 30 s, then Save menu → Resume clears it.
- FIT check (`tools/fit-check/check.mjs`) on a match ended from the Paused End half button: same laps and fields as one ended from the Match Menu.
