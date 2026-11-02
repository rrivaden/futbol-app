# Implementation Plan: Extra Time and Penalties

## Overview

Monkey C (Connect IQ SDK 9.3.0, vivoactive3m), following `design.md` in this directory. Core rules land first with their property tests (`Periods`, `Shootout`, `Format.scoreLine`, `SettingsModel`, `MatchState`, `InputPolicy`, ports, `FitSchema`, `SessionRecorder`, `MatchController`), then the UI, then the Node tools and docs, then the tour steps for the new screens.

Conventions for every task:

- Each test file is wrapped in exactly one `(:test)` module, uses the fakes in `test/Fakes.mc` and the seeded `Prng` in `test/Prng.mc`, and starts each property function with `// Feature: extra-time-and-penalties, Property N: <title>`. Property tests run at least 100 iterations, seed = iteration index plus a fixed base, log seed and step with `logger.error` on failure, and split long loops across several `(:test)` functions to stay under the simulator watchdog.
- `source/core` imports no `WatchUi`, `Graphics` or device-only modules. New screen colours are palette colours only. Tour code stays in `(:tour)`-annotated code.
- Build checks: `scripts/build.sh run-tests`; warnings check under bash with output to a temp file: `monkeyc -d vivoactive3m -f monkey.jungle -o /tmp/etp-warn.prg -y developer_key.der -l 2 -w > /tmp/etp-warn.log 2>&1`, then inspect the log. The full unit suite may also be run with `scripts/build.sh run-tests-batched`, which builds and runs the tests in batches with a fresh simulator per batch and reports aggregate totals; use it once the single test .prg nears its size budget.

## Tasks

- [x] 1. Core rule modules: Periods, Shootout and score line
  - [x] 1.1 Create `source/core/Periods.mc` and switch compact labels to it
    - Module `Periods` (imports `Toybox.Lang` only) with enums `Kind`, `BreakKind`, `EndKind` and functions `isEt`, `isLastRegulation`, `isLastEt`, `kind`, `label`, `lengthMin`, `breakKind`, `endKind` exactly as in the design's `Periods` section
    - `label(p, n)` returns "1H"/"2H" (n <= 2), "P1".."P4" (n > 2), "ET1"/"ET2" for ET Halves, and equals today's `Format.periodLabel` for `p <= n`
    - Remove `Format.periodLabel`; update its callers (`DataPageView`, `PausedView`) to use `Periods.label`
    - Update `test/FormatExampleTest.mc` (`formatPeriodLabelHalves`, `formatPeriodLabelNumbered`) to call `Periods.label` with the same expected strings, so the suite keeps building
    - _Requirements: 4.2, 4.8, 2.5, 12.2_

  - [x]* 1.2 Write property test for Period naming in `test/PeriodsPropertyTest.mc`
    - **Property 2: One Period-naming rule**
    - Copy today's `periodLabel` / `periodName` kind rules into the test as the reference for `p <= n`; n in 1..4, p in 1..n+2; examples "1H", "2H", "P3" (n = 3), "ET1", "ET2"; `endKind` and `breakKind` tables; `lengthMin` returns ET Length iff `p > n`
    - **Validates: Requirements 2.1, 2.4, 4.1, 4.2, 4.3, 4.4, 4.5, 4.6, 4.7, 4.8, 11.3**

  - [x] 1.3 Create `source/core/Shootout.mc`
    - Class `Shootout` with `MAX_KICKS = 30`, `enum Winner { NONE, HOME, AWAY }`, `add`, `undo`, `kicks`, `score`, `size`, `kickAt`, `isDecided`, `winner`
    - Storage: one `Array<Number>` in Kick order (team bit | scored bit) plus counters `_kh`, `_ka`, `_sh`, `_sa` kept in step by `add` and `undo`; `add` returns false and changes nothing at 30 Kicks for that team; any team order accepted
    - Decided rule: first-5 branch `sh > sa + (5 - ka) || sa > sh + (5 - kh)` when `kh <= 5 && ka <= 5`, else `kh == ka && sh != sa`
    - _Requirements: 5.5, 5.6, 5.7, 5.8, 5.12, 5.13, 6.8, 12.2_

  - [x]* 1.4 Write property tests for Shootout in `test/ShootoutPropertyTest.mc`
    - **Property 5: Kick then undo restores the Shootout** (one test function)
    - **Property 6: Shootout invariants** (second test function, reference list kept by the test, random `undo` calls mixed in, sequences up to 70 Kicks so caps are reached)
    - Examples: `undo()` on an empty Shootout returns false; the 31st Kick for a team is ignored
    - **Validates: Requirements 5.5, 5.6, 5.7, 5.8, 5.12, 5.13**

  - [x] 1.5 Write the decided-rule model-based property test in `test/ShootoutDecidedModelTest.mc`
    - **Property 7: Decided rule matches the reference model**
    - Brute-force reference: when `kh <= 5` and `ka <= 5`, enumerate every outcome of each team's remaining Kicks up to 5 and return true exactly when the same team wins strictly in all of them; otherwise `kh == ka` and scores differ. Check `isDecided()` and `winner()` for random Kick sequences with `kh, ka` in 0..30, split across `(:test)` functions
    - Examples: 3-0 after 3 Kicks each decided; 4-3 after 5 each decided; 6-5 after 6 each decided; 6-5 with 6 home and 5 away Kicks not decided
    - **Validates: Requirements 6.8**

  - [x] 1.6 Add `Format.scoreLine(home, away, penHome, penAway)` to `source/core/Format.mc`
    - "2-2" (score on, no Shootout), "2-2 (4-3 pen)" (both), "Pens 4-3" (Shootout only), null (neither); ASCII "-" only
    - _Requirements: 7.3, 7.4_

  - [x]* 1.7 Write property test for the score line in `test/FormatScoreLinePropertyTest.mc`
    - **Property 15: Score line format**
    - **Validates: Requirements 7.3, 7.4**

- [x] 2. Settings: ET Length and Knockout
  - [x] 2.1 Extend `source/core/SettingsModel.mc`
    - `KEY_ET_LEN = "etLen"`, `DEFAULT_ET_LEN = 15`, `KEY_KNOCKOUT = "knockout"`, `DEFAULT_KNOCKOUT = false`; `etLength()`, `setEtLength(v)`, `knockout()`, `setKnockout(v)`, `static validEtLength(v)` (`v instanceof Number && 5 <= v <= 30`)
    - `load()` falls back to the default for missing or invalid values; rejected `setEtLength` keeps the previous value and writes nothing; setters follow today's `lastWriteFailed` rule
    - Keep `SettingsRoundTripPropertyTest.mc`, `SettingsDefaultsPropertyTest.mc` and `SettingsExampleTest.mc` passing with the new keys present (adjust any assertion the new keys break)
    - _Requirements: 3.1, 3.2, 3.3, 3.4, 3.8, 3.9, 3.10_

  - [x]* 2.2 Write property test for settings round-trip in `test/SettingsEtKnockoutPropertyTest.mc`
    - **Property 1: Settings round-trip with ET Length and Knockout**
    - All keys random and valid round-trip through `MemoryStore`; invalid/missing `etLen` loads 15; invalid/missing `knockout` loads off; examples: defaults, boundaries 4/5/30/31, `15.0` and `"15"` rejected
    - Extend the generators of `SettingsRoundTripPropertyTest.mc`, `SettingsDefaultsPropertyTest.mc` and `SettingsExampleTest.mc` with the new keys
    - **Validates: Requirements 3.1, 3.2, 3.3, 3.4, 3.7, 3.8, 3.9, 3.10, 3.12**

- [x] 3. Match states and input policy
  - [x] 3.1 Extend `source/core/MatchState.mc`
    - Append `FULL_TIME`, `SHOOTOUT` to `Id`; `ENDED_AT_SHOOTOUT` to `EndReason`; `EXTRA_TIME`, `PENALTIES`, `KICK`, `UNDO_KICK`, `END_SHOOTOUT` to `Intent` (existing numeric values unchanged)
    - Update `allows`: `END_MATCH` in HALFTIME and FULL_TIME; `EXTRA_TIME`, `PENALTIES` in FULL_TIME; `KICK`, `UNDO_KICK`, `END_SHOOTOUT` in SHOOTOUT; `GOAL`/`UNDO`/`BUTTON` unchanged
    - `isLastPeriod(p, n)` delegates to `Periods.isLastRegulation(p, n)`; keep `MatchStateLastPeriodPropertyTest.mc` passing for its `p <= n` inputs
    - In `test/MatchStateLastPeriodPropertyTest.mc` (`lastPeriodTable`), the case `[3, 2]` flips from true to false (`isLastRegulation` is `p == n`); update the expected value and the file's header comment ("true exactly when p >= n")
    - Update `test/MatchStateTest.mc` for the new `allows` rows (FULL_TIME, SHOOTOUT) and intent columns (`EXTRA_TIME`, `PENALTIES`, `KICK`, `UNDO_KICK`, `END_SHOOTOUT`)
    - _Requirements: 1.8, 5.9, 6.7, 11.3_

  - [x] 3.2 Extend `source/core/InputPolicy.mc`
    - Append `KICK_HOME_SCORED`, `KICK_HOME_MISSED`, `KICK_AWAY_SCORED`, `KICK_AWAY_MISSED` to `Action`
    - In `onTap`, after the lock check, map SHOOTOUT taps to the four quadrants (`x < w / 2` home, `y < h / 2` scored); FULL_TIME taps return NONE; `onBack` returns true in FULL_TIME and SHOOTOUT
    - _Requirements: 5.2, 5.10, 6.9, 11.6, 11.7_

  - [x]* 3.3 Write property test for Shootout taps in `test/InputPolicyShootoutPropertyTest.mc`
    - **Property 14: Shootout tap quadrants and lock**
    - w, h in 100..500; locked taps NONE in every state including FULL_TIME and SHOOTOUT; locked swipes keep the page; `onBack` true in PLAYING, PAUSED, HALFTIME, FULL_TIME, SHOOTOUT; non-SHOOTOUT taps match the existing reference model; boundaries at `x = w/2 - 1`, `w/2`, `y = h/2 - 1`, `h/2` on 240x240 and 218x218
    - **Validates: Requirements 5.2, 5.10, 6.9, 11.6, 11.7**

- [x] 4. Ports, FIT Schema and Recorder
  - [x] 4.1 Extend `source/core/Ports.mc`, `source/platform/Alerts.mc` and `test/Fakes.mc`
    - `FieldSpec` gains `knockoutFields`; `initialize(scoreFields, knockoutFields)`; update every `new FieldSpec(x)` caller (`MatchController._startMatch` passes `false` for now; `test/FakesTest.mc` and `test/SessionRecorderTest.mc` pass `false`)
    - `RecorderPort.setKnockoutFields(etLen, penHome, penAway)` and `AlertPort.shootoutDecided()` as no-op bases; `Alerts.shootoutDecided` is one vibration like `endOfHalf`, no tone
    - `FakeRecorder` logs `setKnockoutFields`; `FakeAlerts` counts `shootoutDecided`; update `FakesTest.mc`
    - _Requirements: 6.1, 8.2, 8.3_

  - [x] 4.2 Extend `source/core/FitSchema.mc` and `source/platform/SessionRecorder.mc` together
    - One task so `FIELD_COUNT` never grows while `SessionRecorder.create` still uses `spec.scoreFields ? FIELD_COUNT : FIELD_HOME_SCORE` (that would create the knockout fields in every score-on Session)
    - `FitSchema`: `FIELD_ET_LENGTH = 7` "et_length" (uint8, "min", session), `FIELD_PEN_HOME = 8` "pen_home", `FIELD_PEN_AWAY = 9` "pen_away" (uint8, session), `FIELD_COUNT = 10`, `PEN_NOT_PLAYED = 255`; extend `NAMES`, `TYPES`, `MESGS`, `UNITS`; add `inSpec(id, score, knockout)` (0..4 always, 5..6 iff score, 7..9 iff knockout); ids 0..6 unchanged
    - `SessionRecorder`: `create(spec)` type-check and creation loops run over `0..FIELD_COUNT - 1`, skipping ids where `!FitSchema.inSpec(...)`, so Knockout off with score on creates ids 0..6 in today's order; `setKnockoutFields(et, ph, pa)` makes three `_set` calls; `_set` ignores fields that were not created
    - Update `test/FitSchemaTest.mc` so it passes with ids 0..9: list all ten ids, `FIELD_COUNT == 10`, `seen` sized 10, ids in 0..9, `NAMES`/`TYPES`/`MESGS`/`UNITS` size 10
    - Keep `test/SessionRecorderTest.mc` passing (its `create(new FieldSpec(true, false))` / `(false, false)` cycle from 4.1 must still create, record and discard)
    - _Requirements: 8.2, 8.3, 8.4, 8.5, 8.6, 8.7, 11.1_

  - [x]* 4.3 Extend `test/FitSchemaTest.mc` and `test/SessionRecorderTest.mc`
    - ids 7..9 names, types, units, messages, `PEN_NOT_PLAYED == 255`, full `inSpec` table; recorder creates ids per spec, including a Knockout-on create with `setKnockoutFields`
    - _Requirements: 8.2, 8.3, 8.6, 8.7_

- [x] 5. MatchController transitions
  - [x] 5.1 Add Period Length to `source/core/MatchController.mc`
    - `periodLengthMin()` = `Periods.lengthMin(_period, n, halfLength(), etLength())`, `periodLengthMs()`; switch every match-logic Half Length read (`tick()` alert, `endHalfDue()`, `stoppageMs()`, `_stats.endPeriod` length) to it; `_pushSessionFields` still writes `half_length` from `halfLength()`
    - `applyEtLength(v)` (re-arms `_alertFired` in an ET Half when the new length is above the clock); `applyHalfLength(v)` re-arms only in a Regulation Period; `applyKnockout(v)` sets the value and calls the update callback
    - _Requirements: 2.5, 2.6, 2.7, 2.9, 3.6_

  - [x]* 5.2 Write property test for Period Length in `test/MatchControllerPeriodLengthPropertyTest.mc`
    - **Property 3: Period Length rules the clock logic**
    - **Validates: Requirements 2.5, 2.6, 2.7, 2.9, 3.6**

  - [x] 5.3 Add FULL_TIME, Extra time and knockout fields to `MatchController`
    - State `_koFields`, `_etPlayed`, `_gpsOff` (set on every in-match `_gps.disable()`, cleared on `enable()`); `_startMatch` captures Knockout At Kickoff, passes `new FieldSpec(scoreOn, _koFields)` and calls `_pushKnockoutFields()` after `_pushSessionFields()`
    - `onEndHalfConfirmed` three outcomes per the design, reading Knockout at the call; `_endToFullTime(running)` stops clock and recorder, sets lap fields, ends Period stats, disables GPS, enters FULL_TIME without `addLap`
    - `onFullTimeEndMatch()` (FINISHED, freeze Elapsed, unlock, SUMMARY) with `onEndMatchConfirmed()` dispatching to it in FULL_TIME; `onExtraTimeChosen()` (only when `p == n`: `_etPlayed`, `_halftimeStartMs`, push knockout fields, HALFTIME); `onPenaltiesChosen()` stub entering SHOOTOUT with a new `Shootout`
    - `_pushKnockoutFields()` only when `_koFields`: `(etPlayed ? etLength() : 0, pen or 255, pen or 255)`; called at kickoff, Extra time, ET Length change, `onSaveChosen`, `onAppExit` (also in FULL_TIME/SHOOTOUT)
    - Read model: `etPlayed()`, `shootout()`, `offersExtraTime()`, `breakKind()`; `applyNumPeriods` rejected when `_etPlayed` or in FULL_TIME/SHOOTOUT; Resume(FINISHED) re-enables GPS when `_gpsOff`; Resume(ENDED_AT_HALFTIME) raises Number of Periods only when `!_etPlayed`; `_resetMatch` clears the new fields
    - _Requirements: 1.1, 1.3, 1.4, 1.8, 1.9, 1.10, 1.11, 2.2, 2.3, 2.10, 7.6, 7.7, 8.2, 8.3, 8.4, 8.8, 10.1, 11.8_

  - [x]* 5.4 Write property test for the end-half outcome in `test/MatchControllerEndHalfOutcomePropertyTest.mc`
    - **Property 4: End-half outcome**
    - Random Knockout toggles and score on/off; examples: `offersExtraTime()` true after Period 2 and false after Period 4; `onExtraTimeChosen()` ignored after Period 4
    - **Validates: Requirements 1.1, 1.2, 1.9, 1.10, 1.11, 2.3, 10.1**

  - [x] 5.5 Add Shootout intents to `MatchController`
    - `onKick(home, scored)`: ignored while locked or when `add` returns false; `_alr.goalTick()`; on an undecided-to-decided change `_decidedCount++` and `_alr.shootoutDecided()`; push knockout fields; update callback
    - `onUndoKick() as Boolean`: false with no Kick; same decided-change check; `onEndShootoutConfirmed()`: freeze Elapsed, push knockout fields, `ENDED_AT_SHOOTOUT`, unlock, SUMMARY; Resume(ENDED_AT_SHOOTOUT) returns to SHOOTOUT with Kicks kept and no port call
    - `setLocked(true)` accepted in SHOOTOUT; `decidedCount()` read model, never reset
    - _Requirements: 5.4, 5.5, 5.6, 5.7, 5.9, 5.10, 6.1, 6.3, 6.5, 6.7, 7.8, 8.5, 10.3_

  - [x]* 5.6 Write property test for the decided banner in `test/MatchControllerShootoutPropertyTest.mc`
    - **Property 8: Decided banner once per change**
    - **Validates: Requirements 5.4, 5.10, 6.1, 6.3, 6.7**

  - [x] 5.7 Write the Knockout-off preservation property test in `test/MatchControllerKnockoutOffPreservationTest.mc`
    - **Property 9: Knockout off preserves today's Match**
    - Reference model of today's controller transitions and port call log kept in the test; random regulation-only intent sequences (ET Length changes included) with Knockout off from kickoff to Save, Discard or exit; compare state after every step, the full `FakeRecorder` log (create spec, start, stop, addLap, setLapFields, setSessionFields, save) and `FakeGps` log; assert `knockoutFields == false` and no `setKnockoutFields` call; split across `(:test)` functions over seed ranges
    - **Validates: Requirements 1.10, 11.1, 11.3, 11.4, 11.5, 11.9**

  - [x]* 5.8 Write property test for Break invariants in `test/MatchControllerBreakInvariantPropertyTest.mc`
    - **Property 10: Nothing is recorded outside a Period**
    - **Validates: Requirements 1.8, 2.2, 5.9**

  - [x]* 5.9 Write property test for laps in `test/MatchControllerLapsPropertyTest.mc`
    - **Property 11: One lap and one Period record per Period played**
    - Include the 2 x 45 + 2 x 15 + 30-Kick example
    - **Validates: Requirements 2.2, 7.1, 7.2, 8.1, 8.8, 8.11, 11.8**

  - [x]* 5.10 Write property test for knockout fields in `test/MatchControllerKnockoutFieldsPropertyTest.mc`
    - **Property 12: Knockout fields follow Knockout At Kickoff**
    - Examples: Knockout on, no ET, no Shootout gives (0, 255, 255); 0-0 Shootout gives (et, 0, 0); Knockout turned on after kickoff gives no `setKnockoutFields` call
    - **Validates: Requirements 8.2, 8.3, 8.4, 8.5, 8.6, 10.3, 11.2**

  - [x]* 5.11 Write property test for end paths in `test/MatchControllerEndPathsPropertyTest.mc`
    - **Property 13: Every end path freezes Elapsed and Resume round-trips**
    - **Validates: Requirements 1.3, 2.10, 6.5, 7.5, 7.6, 7.7, 7.8, 7.9, 11.5**

  - [x]* 5.12 Extend existing controller property tests to Periods 3 and 4
    - Allow Knockout on in the generators of the existing state-machine tests (`MatchControllerElapsedPropertyTest.mc`, `MatchControllerP*Test.mc` where they generate end-half intents) and keep their assertions valid for FULL_TIME and SHOOTOUT
    - _Requirements: 2.8, 11.3_

- [x] 6. Checkpoint - core complete
  - Run `scripts/build.sh run-tests` and the `-w` warnings check (output to a temp file); fix failures and new warnings; confirm `source/core` has no `WatchUi`/`Graphics` imports. Ensure all tests pass, ask the user if questions arise.

- [x] 7. UI
  - [x] 7.1 Add strings and naming helpers; wire Period Length into existing views
    - `resources/strings/strings.xml`: `EtHalf1st` "1st ET half", `EtHalf2nd` "2nd ET half", titles "EXTRA TIME", "ET HALF TIME", "END OF ET", prompts "ET half time?", "End of ET?", "Extra time?", "Penalties?", items "Extra time", "Penalties", "End match" (reuse if present), "Undo kick", "End shootout", "End shootout?", "No kicks", "PENALTIES", "Press for options", "HOME WINS %1$s", "AWAY WINS %1$s", "ET length", "Knockout match", "Home", "Away"
    - `source/ui/Renderer.mc`: `periodName(p, n)` switches on `Periods.kind`; `endHalfLabel`, Break hints and Paused End half button go through it; add `endText(kind, prompt)`, `breakTitle(kind)`, `tick`, `cross`
    - `Toast.halfTimeIfDue(c, periodMin)` uses `Renderer.endText(Periods.endKind(...), false)`; `HalfPromptDelegate.open` title from `endText(..., true)`; `DataPageView` and `PausedView` pass `c.periodLengthMs()` to clock display, Count down, Stoppage and the "left" hint
    - _Requirements: 2.6, 2.7, 4.1, 4.2, 4.3, 4.4, 4.5, 4.6, 4.7, 4.8, 11.3_

  - [x] 7.2 Draw all Break kinds in `source/ui/HalftimeView.mc`
    - Title from `Renderer.breakTitle(c.breakKind())`; hint `NextPeriodHint` with `periodName(p + 1, n)`, or "Press for options" for `BREAK_FULL_TIME`; Break duration and completed Period distance and Playing Time for the three HALFTIME kinds; title, Match score (if on) and hint only for FULL TIME
    - _Requirements: 1.6, 2.1, 2.4, 11.4_

  - [x] 7.3 Add the Full-Time Decision and route FULL_TIME
    - New `FullTimeDecisionDelegate` (Menu2InputDelegate): `open(c)` builds "Extra time?" or "Penalties?" with "End match" (focused first), "Extra time" (only when `c.offersExtraTime()`), "Penalties"; `onSelect` pops, re-checks `getState() == FULL_TIME`, calls the controller; back is the default pop
    - `FullTimeInputDelegate` (subclass of `MatchInputDelegate` in `InputDelegates.mc`): button reopens the Decision; back consumed
    - `ViewRouter._viewsFor(FULL_TIME)`: `HalftimeView` + `FullTimeInputDelegate`, then push the Decision after `switchToView`
    - _Requirements: 1.1, 1.2, 1.3, 1.4, 1.5, 1.6, 1.7, 1.9, 10.1, 11.7_

  - [x] 7.4 Create `source/ui/ShootoutView.mc`
    - Layout per the design (rows from font heights and `Renderer.chord` in `onLayout`): lock indicator, "PENALTIES", Match score only when score tracking is on, dividers at w/2 and h/2, quadrant labels "Home"/"Away" with drawn tick and cross in HOME/AWAY colours fitted with the `[FONT_TINY, FONT_XTINY]` ladder, Shootout Score digits centred, last 5 Kick marks per team with "+k" for hidden Kicks, no finish hint (the decided state is shown by the banner and the Shootout Score); palette colours only, no per-frame allocations
    - _Requirements: 5.1, 5.3, 5.10, 6.2, 6.3, 10.2, 12.1_

  - [x] 7.5 Add Shootout input, end confirmation, decided banner and route SHOOTOUT
    - `ShootoutDelegate`: taps via `InputPolicy.onTap(SHOOTOUT, ...)` to `c.onKick(home, scored)`; hold opens the Match Menu while unlocked and unlocks while locked; button (also locked) opens `EndShootoutConfirmDelegate.confirm(c)`; back consumed
    - `EndShootoutConfirmDelegate` (ConfirmationDelegate): "End shootout?"; YES defers via the `END_HALF_DELAY_MS` timer and calls `onEndShootoutConfirmed()` only if still SHOOTOUT; NO leaves the Shootout unchanged
    - `Toast.decidedIfDue(c)`: "HOME WINS 4-3" / "AWAY WINS 4-3", ring ACCENT, `BANNER_MS`, once per `decidedCount()` change
    - `ViewRouter._viewsFor(SHOOTOUT)`: `ShootoutView` + `ShootoutDelegate`
    - _Requirements: 5.2, 5.4, 5.10, 5.11, 6.1, 6.3, 6.4, 6.5, 6.6, 6.9, 11.6, 11.7_

  - [x] 7.6 Update Match Menu items per state in `source/ui/MatchMenu.mc`
    - PLAYING/PAUSED: End `<Period name>` via `Renderer.periodName` (ET included); HALFTIME (all Break kinds): End match, Settings, Lock; SHOOTOUT: "Undo kick" (sub-label Shootout Score), "End shootout" (pops, then `EndShootoutConfirmDelegate.confirm`), Settings, Lock; "Undo kick" false shows `Toast.info("No kicks")`
    - _Requirements: 2.8, 2.10, 4.1, 5.5, 5.6, 5.11, 6.5_

  - [x] 7.7 Update `source/ui/SummaryView.mc` and the Save menu
    - Period page headers from `Renderer.periodName` ("1st ET half", "2nd ET half"); score row from `Format.scoreLine` with the `[FONT_SMALL, FONT_TINY, FONT_XTINY]` ladder and `Renderer.chord`; Elapsed frozen for every end path; Resume label/handling covers `ENDED_AT_SHOOTOUT` in `SaveMenu.mc` if it switches on end reason
    - _Requirements: 7.1, 7.2, 7.3, 7.4, 7.5, 7.8, 7.10_

  - [x] 7.8 Update `source/ui/SettingsMenu.mc`
    - "ET length" after "Half Length" (always shown, sub-label "15 min"), opening a Menu2 list "5 min".."30 min" focused on the current value and calling `controller.applyEtLength(v)`
    - "Knockout match" `ToggleMenuItem` right after "Count down", calling `controller.applyKnockout(item.isEnabled())`; `refresh()` keeps both in step
    - _Requirements: 3.5, 3.6, 3.11_

- [x] 8. Tools and FIT documentation
  - [x] 8.1 Update `tools/fit-check/check.mjs`
    - Decode ids 7..9 by name; if any exists all three exist, `et_length` is 0 or 5..30, pens both "not played" (255, null or missing) or both 0..30; none present passes; `num_periods == 2` only for files that have the knockout fields or ET laps, because regulation files may legitimately have `num_periods` 1..4; lap count equals the highest lap `period`, periods 1..k in order, ET laps only 3 and 4; `et_length > 0` iff ET laps exist (when the field exists)
    - _Requirements: 8.1, 8.6, 8.8, 8.10, 8.11_

  - [x]* 8.2 Add fit-check self-test fixtures
    - No new fields; all three with ET and Shootout; fields with "not played"; failing cases: one pen field only, `et_length` 40, laps 1, 2, 4
    - _Requirements: 8.6, 8.10, 8.11_

  - [x] 8.3 Update `tools/match-report/report.mjs` and its self-test
    - Laps with `period == num_periods + 1` / `+ 2` named "1st ET half" / "2nd ET half" whether or not `et_length` exists; Periods line "2 + ET" with ET laps; "(4-3 pen)" after the scoreboard, Shootout Score alone without `home_score`; 255/null/missing pens mean no Shootout
    - Self-test fixtures: regulation-only without the new fields (golden HTML compared byte for byte with today's output, captured before the change), ET, ET and Shootout, ET laps without the new fields
    - _Requirements: 9.1, 9.2, 9.3, 9.4, 9.5_

  - [x] 8.4 Document the new fields
    - `docs/fit-schema.md`: ids 7..9 with labels "ET length" (min), "Pens home", "Pens away", the 255 "not played" value, `num_periods` stays 2, one lap per Period, fields exist only when Knockout At Kickoff is on
    - `resources/fit/fitContributions.xml`: entries for ids 7..9 with labels and units
    - _Requirements: 8.6, 8.7, 8.9_

- [x] 9. Tour steps for the new screens
  - [x] 9.1 Extend `source/ui/Tour.mc` (`(:tour)` only) and `tools/sim-docker/tour.sh`
    - After the existing 2nd-half steps: `settings-knockout`, `fulltime-decision`, `fulltime-break`, `et-break`, ET1 Data Page with ET countdown, `et1-banner`, `et1-prompt`, `et-halftime`, `et2-banner`, `penalties-decision`, `shootout` (marks), `shootout-decided` (banner, 4-2 after 5 + 4 Kicks), `end-shootout-confirm`, `shootout-menu`, `summary-pens` (ET halves and "(4-2 pen)"), `settings-et-length`
    - Raise the default timeout in `tools/sim-docker/tour.sh` for the extra steps
    - _Requirements: 12.4, 5.1, 5.3, 7.10, 10.2_

- [x] 10. Final checkpoint - full verification and release
  - Run `scripts/build.sh run-tests`, the `-w` warnings check (temp file), `node tools/fit-check/check.mjs --self-test` and the match-report self-test in `tools/match-report/report.mjs`
  - Run `scripts/build.sh tour-shots` and review the new shots in `~/futbol-sim/tour/` for layout and clipping: FULL TIME decision, EXTRA TIME break, ET1 Data Page with ET countdown, ET HALF TIME banner and break, END OF ET, Penalties? decision, Shootout Screen with marks and the decided banner, End shootout? confirm, Summary with ET halves and "(4-2 pen)", Settings with ET length and Knockout match
  - Check the release build's globals count stays under 253 (fold `FullTimeInputDelegate` and `EndShootoutConfirmDelegate` as the design describes if it gets within 7)
  - Run `scripts/build.sh release` last to produce `bin/futbol.prg`
  - Ensure all tests pass, ask the user if questions arise.

## Notes

- Tasks marked with `*` are optional and can be skipped for a faster MVP. The Knockout-off preservation property (5.7, Property 9) and the decided-rule model-based property (1.5, Property 7) are required.
- Each task references requirement clauses for traceability; property tests reference design properties.
- Tasks are run one at a time, not in parallel waves, because every task builds the whole tree with `scripts/build.sh run-tests` into the shared `bin/futbol-test.prg`. The waves below give a valid order only.
- Required tasks carry every update to existing tests that they break, so a required-only run keeps `scripts/build.sh run-tests` green at checkpoint 6.
- The full unit suite may be run with `scripts/build.sh run-tests-batched`. It builds and runs the tests in batches, with a fresh simulator per batch, and reports aggregate totals. Use it once the single test .prg nears its size budget.
- The on-device memory check (2 x 45 + 2 x 15 Match with a 30-Kick Shootout, Req 12.7) is a manual checklist item from the design and is not a coding task.

## Task Dependency Graph

```json
{
  "waves": [
    { "id": 0, "tasks": ["1.1", "1.3", "2.1", "4.1"] },
    { "id": 1, "tasks": ["1.2", "1.4", "1.5", "1.6", "2.2", "3.1", "4.2", "5.1"] },
    { "id": 2, "tasks": ["1.7", "3.2", "4.3", "5.2", "5.3"] },
    { "id": 3, "tasks": ["3.3", "5.4", "5.5"] },
    { "id": 4, "tasks": ["5.6", "5.7", "5.8", "5.9", "5.10", "5.11", "5.12"] },
    { "id": 5, "tasks": ["7.1", "8.1", "8.3", "8.4"] },
    { "id": 6, "tasks": ["7.2", "7.4", "7.7", "7.8", "8.2"] },
    { "id": 7, "tasks": ["7.3"] },
    { "id": 8, "tasks": ["7.5"] },
    { "id": 9, "tasks": ["7.6"] },
    { "id": 10, "tasks": ["9.1"] }
  ]
}
```
