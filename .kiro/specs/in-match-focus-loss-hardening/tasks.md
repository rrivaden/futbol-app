# Implementation Plan: In-Match Focus Loss Hardening

## Overview

Monkey C (Connect IQ SDK 9.3.0, vivoactive3m), following `bugfix.md` and `design.md` in this directory. All open decisions are resolved: O1 Cardio sport pair (final after on-device check D5), O2 Summary totals stay whole-match Session values, O3 Sideline time is shown on the watch.

Order: exploration tests and preservation tests on the unfixed code first, then the fix area by area. The pitch and sideline stopwatches land before the Session timer change, so Playing Time keeps today's value at every commit. The tests named in design "Tests that must change (3.9)" are updated right after the change that breaks them. Then the FIT fields, sport pair, input hardening, UI, Node tools, docs and tour shots, then verification, the checkpoint and the manual on-device checks.

Conventions for every task:

- Each new test file is wrapped in exactly one `(:test)` module, uses the fakes in `test/Fakes.mc` and the seeded `Prng` in `test/Prng.mc`, and starts each property function with `// Feature: in-match-focus-loss-hardening, Property N: <title>`. Property tests run at least 100 iterations, seed = iteration index plus a fixed base, log seed and step with `logger.error` on failure, and split long loops across several `(:test)` functions to stay under the simulator watchdog. The test build gains exactly two new test modules: `test/MatchControllerSidelinePropertyTest.mc` and `test/MatchControllerPlayingTimeEquivalencePropertyTest.mc`.
- Run the suite with `scripts/build.sh run-tests-batched` (288 tests today, in batches). Never run two `monkeyc` builds (test, release, tour or warnings) at the same time. Save every build and test run to a temp file, for example `scripts/build.sh run-tests-batched > /tmp/hard-tests.log 2>&1`, then inspect it with `tail` and `grep`.
- Warnings check: `monkeyc -d vivoactive3m -f monkey.jungle -o /tmp/hard-warn.prg -y developer_key.der -l 2 -w > /tmp/hard-warn.log 2>&1`, then inspect `/tmp/hard-warn.log`. No new warnings.
- Node tool self-tests: `node tools/fit-check/check.mjs --self-test` and `node tools/match-report/report.mjs --self-test`.
- `source/core` stays pure: no `WatchUi`, `Graphics` or device-only imports, only ports and `MatchClock`. No new class or module in `source/`. The release build stays under 253 globals (read the count from the `scripts/build.sh` output before and after). Tour code stays `(:tour)`-only and `source/ui/Tour.mc` is not changed.
- The repo is git with a baseline commit (82eddf2). Commit at the checkpoints named in the tasks, staging files by name, with the suite green unless the task says otherwise. Never push; ask the user first (there is no remote).
- A task is done when its named files are changed, its stated tests pass, and the suite result matches what the task expects.

## Tasks

- [x] 1. Write bug condition exploration tests
  - **Property 1: Bug Condition** - Session timer stopped before Summary, no Sideline cue, no time fields, lap values not taken up (design C_timer, C_cue, C_time, C_lap; Properties 1 to 4)
  - **CRITICAL**: These tests MUST FAIL on unfixed code - failure confirms the bug exists
  - **DO NOT attempt to fix the tests or the code when they fail**
  - **NOTE**: These tests encode the expected behavior - they will validate the fix when they pass after implementation
  - **GOAL**: Surface counterexamples that demonstrate the bug exists
  - **Scoped PBT Approach**: the defects are deterministic, so scope each property to the concrete failing cases first, then widen with random traces of Sideline switches, End half, Extra time and Shootout
  - Files: `test/Fakes.mc`, new `test/MatchControllerSidelinePropertyTest.mc`
  - `test/Fakes.mc` (fake extensions only, so the tests compile against the unfixed controller): `FakeAlerts.sideline(on)` with `sidelineOnCount` / `sidelineOffCount`; `FakeRecorder.refreshLive(period, stoppageSec, lapPlaySec, lapSideSec, totalPlaySec, totalSideSec)` storing `livePeriod`, `liveStopSec`, `liveLapPlaySec`, `liveLapSideSec`, `liveTotalPlaySec`, `liveTotalSideSec` and `refreshCount`, NOT appended to `calls`; `closedLapTimes` appended with `[liveLapPlaySec, liveLapSideSec]` at `addLap` and `save` (`closedLaps` unchanged); the H-latch device model `deviceLaps`, which takes lap values from `setLapFields` / `refreshLive` only while `started`, appended at `addLap`, `save` and a new `externalLapClose()`. Existing tests must still pass with these fakes
  - Test cases from design "Exploratory Bug Condition Checking": (1) kickoff, button, 600 ticks: `rec.started`; (2) End half, 900 ticks in Halftime: `rec.started` and `rec.count("stop") == 0`; (3) kickoff, button: `alr.sidelineOnCount == 1`; (4) kickoff, 600 ticks, button, 60 ticks, `onAppExit()`: `deviceLaps[0][0] == 1`; (5) kickoff, 300 ticks, `externalLapClose()`: recorded period is 1; (6) after kickoff: `FitSchema.FIELD_COUNT == 14` (use literals for ids 10 to 13, the new constants do not exist yet) and `liveLapPlaySec != null` after one tick
  - Scoped property (C_timer): for random traces from kickoff up to the first Summary entry, `rec.started` holds after every step and no `start` / `stop` is logged after the kickoff `start`
  - C_input and C_view need APIs that do not exist yet (`InputPolicy.consumesUnmapped`, `isPending`); record the evidence from design Root cause 5 instead (`onKey` final `return false`, `_menuOrUnlock` false on FULL TIME and Summary, `Toast.onTimeout` with no `_timer` check, banners pushed while a deferred action is pending). C_sport is device evidence (sport `running` in both 2026-11-01 FIT files). Their tests are written in 3.9 and checked by D5
  - Run `scripts/build.sh run-tests-batched` on UNFIXED code
  - **EXPECTED OUTCOME**: The new tests FAIL (timer stopped at the press and in Halftime; no `sideline` call; `deviceLaps[0][0]` null; auto-lap period null; `FIELD_COUNT == 10`; `liveLapPlaySec` null). The 288 existing tests still pass
  - Document the counterexamples in the task notes; any other failure means a root cause in design.md was missed
  - Mark task complete when the tests are written, run, and failures are documented
  - _Requirements: 1.1, 1.2, 1.3, 1.12, 1.13, 1.14, 1.16_

- [x] 2. Write preservation property tests (BEFORE implementing fix)
  - **Property 2: Preservation** - Playing Time equal to today's, and existing match behaviour (design Properties 9 and 10)
  - **IMPORTANT**: Follow observation-first methodology. F is not kept in the build, so the expected values come from a test-only legacy reference that encodes today's rule, checked against F now and F' after the fix
  - Files: new `test/MatchControllerPlayingTimeEquivalencePropertyTest.mc`
  - Observe on UNFIXED code: Playing Time per Period equals the Session timer time inside the Period, clamped to the Match Clock; per-Period distance is `d(end) - d(beginPeriod)`; the timer starts at kickoff, Resume and next kickoff and stops at the press into Paused, End half from Playing, Save, Discard and exit
  - Test-only `LegacyTimer` stopwatch on the same `FakeTime`, started and stopped by the test at today's `start()` / `stop()` points (by intent, not by reading `rec.calls`, so it stays valid after the fix), with per-Period baselines: Playing Time = `min(clock, timer(now) - timer(beginPeriod))`
  - Property: random traces with Sideline switches, End half from either state, Extra time, Shootout, every Summary entry and Resume, Save, Discard and exit, Knockout on or off. After every step `periodPlayingMs()`, `totalPlayingMs()` and every `periodStats()[k].playingMs` equal the legacy values
  - Distance variant: `FakeMetrics.distanceM` changes only while the legacy timer runs; `periodStats()[k].distanceM` equals `d(end) - d(begin)`; average HR, max HR and max speed per Period match the values sampled in PLAYING
  - On the same traces: the MatchState sequence follows the intents; `rec.closedLaps` equals `[period, stoppageSec]` read from the controller at each boundary; `endOfHalfCount`, `goalTickCount` and `shootoutDecidedCount` equal the counts the trace produces
  - Also run the existing preservation tests as the baseline for Property 10 and record that they pass: `MatchControllerP4Test`, `MatchControllerP1Test`, `MatchControllerP7Test`, `MatchControllerP14Test`, `MatchControllerP16Test`, `MatchControllerP17Test`, `MatchControllerKnockoutFieldsPropertyTest`, `MatchControllerKnockoutOffPreservationTest`, `InputPolicyP22Test`, `InputPolicyPausedQuadrantsPropertyTest`, the Settings tests
  - Run `scripts/build.sh run-tests-batched` on UNFIXED code
  - **EXPECTED OUTCOME**: The new tests PASS (this confirms baseline behavior to preserve); only task 1's tests fail
  - Commit tasks 1 and 2 together ("tests: focus-loss exploration and preservation"), noting the expected task 1 failures in the message
  - Mark task complete when tests are written, run, and passing on unfixed code
  - _Requirements: 3.1, 3.2, 3.4, 3.5, 3.6, 3.9, 3.11, 3.12_

- [x] 3. Fix the in-match focus loss: Session timer, Sideline, time fields, sport, input and display

  - [x] 3.1 Add the pitch and sideline stopwatches and the on-pitch odometer
    - Files: `source/core/PeriodStatsAccumulator.mc`, `source/core/PeriodStats.mc`, `source/core/MatchController.mc`
    - `PeriodStatsAccumulator.initialize(time as TimeSource)` creates `_pitch` and `_side` (two `MatchClock` instances) and the odometer `_distAcc` / `_distFrom`; new idempotent `setPhase(onPitch, sideline, m)` and `onPitch()`; private `_pitchDist(m)`; `beginPeriod` baselines `_basePlay`, `_baseSide`, `_baseDist` from the stopwatches and odometer; `build` computes `played = clamp(_pitch.valueMs() - _basePlay, 0, clock)`, `sidelineMs = max(0, _side.valueMs() - _baseSide)`, distance from the odometer (only when `played > 0`); `reopen()` keeps the baselines; HR and speed sampling unchanged
    - `PeriodStats`: add `var sidelineMs as Number = 0;`, `playingMs` comment "time On pitch in this Period"
    - `MatchController`: pass `_time` to the accumulator in `initialize` and `_resetMatch`; new private `_track(s)` called first in `_setState(s)` (one `_met.read()` only on an On pitch edge); new `periodSidelineMs()` and `totalSidelineMs()` mirroring the Playing Time pair. The Session timer rule is NOT changed in this task
    - Unit test in `test/PeriodStatsSanityTest.mc` or the new Sideline file: Sideline 30 s in Period 1 and 45 s in Period 2 give `sidelineMs` 30000 and 45000 and `totalSidelineMs()` 75000
    - Run the suite. Expected: task 2's equivalence test and `MatchControllerP4Test` pass (Playing Time unchanged); `PeriodStatsPropertyTest`, `PeriodStatsSanityTest` and possibly `MatchControllerLapsPropertyTest` fail until 3.2
    - _Bug_Condition: C_time (app-owned Playing Time and Sideline time exist)_
    - _Expected_Behavior: Property 3 and Property 11 read model (`periodStats()[k].sidelineMs`, `totalSidelineMs()`)_
    - _Preservation: Property 9, Playing Time and per-Period distance equal today's_
    - _Requirements: 2.14, 3.12_

  - [x] 3.2 Update the Playing Time tests that read the recorder timer (3.9, group C)
    - Files: `test/PeriodStatsPropertyTest.mc`, `test/PeriodStatsSanityTest.mc`, `test/MatchControllerLapsPropertyTest.mc`
    - `PeriodStatsPropertyTest`: drive `setPhase(onPitch, sideline, m)` on a `FakeTime`; keep the same properties (bounded by the clock, null rules, reopen) on the pitch stopwatch and odometer; add `sidelineMs` checks
    - `PeriodStatsSanityTest`: the `snap(timerMs, ...)` examples keep their expected values, produced with `setPhase` and `FakeTime`
    - `MatchControllerLapsPropertyTest.checkStats`: sum of `playingMs` equals a P4-style time-in-PLAYING model; `rec.timerMs()` is greater than or equal to the sum
    - Change only what design's 3.9 table lists; expected Playing Time values stay
    - Run the suite. Expected: all pass except task 1's exploration tests
    - Commit ("core: pitch and sideline stopwatches")
    - _Preservation: Property 9_
    - _Requirements: 3.9, 3.12_

  - [x] 3.3 Keep the Session timer running from kickoff to Summary
    - Files: `source/core/MatchController.mc`, `source/core/Ports.mc`
    - `Ports.mc`: `AlertPort.sideline(on as Boolean)` no-op base; `RecorderPort.refreshLive(...)` no-op base (documented "keep the open lap's and the session's values current; not a lap boundary"); `MetricsSnapshot.timerTimeMs` comment "diagnostic only"
    - `MatchController.mc`, per design section 1 table: `_pause()` calls `_alr.sideline(true)` then `_setState(PAUSED)`, `_resume()` calls `_alr.sideline(false)` then `_setState(PLAYING)`, no recorder call; `onEndHalfConfirmed()` drops the `running` flag and both `_rec.stop()` calls, and the last-regulation branch sets the lap fields, ends the Period and calls `_enterSummary(FINISHED)`; `_endToFullTime()` loses its parameter; `_nextPeriod()` drops `_rec.start()`
    - New private `_enterSummary(reason)`: `_endReason = reason`, `_locked = false`, `_track(SUMMARY)`, `_refreshLive()` (stub calling `_rec.refreshLive` added here or in 3.6), `_rec.stop()`, `_setState(SUMMARY)`; used by `onStopTapped`, the last-regulation End half, `onFullTimeEndMatch`, `onEndMatchConfirmed` (Halftime) and `onEndShootoutConfirmed` (after `_pushKnockoutFields()`)
    - `onResumeChosen()`: `_rec.start()` in the ENDED_AT_HALFTIME branch (after the optional `_pushSessionFields()`) and the ENDED_AT_SHOOTOUT branch; STOPPED and FINISHED unchanged. GPS calls unchanged; `onAppExit`, Save and Discard unchanged
    - Update the comments that say the timer stops at pause or End half
    - Run the suite. Expected: task 1 cases (1) to (3) and the C_timer property now pass; the 3.9 tests listed in 3.4 and 3.5 fail until those tasks; no other test fails. Do not commit until 3.5 is green
    - _Bug_Condition: C_timer, C_cue (isBugCondition: inSession(t) AND NOT sessionTimerRunning(t) before the first Summary entry)_
    - _Expected_Behavior: Property 1 (start at kickoff and Resume, stop at Summary entry and exit only) and Property 2 (one `sideline` call per switch)_
    - _Preservation: Property 10, state sequence, laps, field calls and GPS unchanged; only `start` / `stop` entries move_
    - _Requirements: 2.1, 2.11, 2.13, 2.14, 3.1, 3.4, 3.11_

  - [x] 3.4 Update the timer-rule tests, group A (3.9)
    - Files: `test/MatchControllerP2Test.mc`, `test/MatchControllerLifecycleTest.mc`, `test/MatchControllerFlowTest.mc`, `test/MatchControllerEdgeCaseTest.mc`, `test/MatchControllerEndMatchTest.mc`, `test/MatchControllerP8Test.mc`
    - `MatchControllerP2Test`: rewrite as Property 1: `rec.started` iff a Session exists and the state is not SUMMARY or SAVE_MENU; per-step start/stop deltas from design section 1; no start/stop between kickoff and the first Summary entry; GPS calls as today
    - `MatchControllerLifecycleTest`: `matchControllerPauseResumeByButton`, `matchControllerResumeTap`: no start/stop after kickoff, `rec.started` in Paused, timer 90000, sideline buzz counts
    - `MatchControllerFlowTest`: `matchControllerEndHalfToHalftimeThenNextPeriod` calls `["setLapFields"]` then `["setLapFields","addLap"]`, started in Halftime, `recCallsAtDisable == 4`, `calls.size() == 4`; `matchControllerEndHalfLastToSummary` calls `["setLapFields","stop"]`
    - `MatchControllerEdgeCaseTest`: `matchControllerEdgePausedTapsWhileLocked` button gives `[]`; `matchControllerEdgeAppExitInHalftimeSavesOneLap` `timerMs()` grows over Halftime until the exit `stop()`, comment updated
    - `MatchControllerEndMatchTest`: exactly `["stop"]` on End Match; exactly `["start"]` and `started` after Resume to Halftime. `MatchControllerP8Test.endMatchAndResume`: `rec.started` and exactly one new `start`
    - Change only the timer-rule assertions; expected Playing Time, clock, laps and field values stay
    - Run the suite; expected: only group B tests (3.5) still fail
    - _Expected_Behavior: Property 1_
    - _Requirements: 3.9, 2.13_

  - [x] 3.5 Update the timer-rule tests, group B (3.9)
    - Files: `test/MatchControllerElapsedPropertyTest.mc`, `test/MatchControllerKnockoutOffPreservationTest.mc`, `test/MatchControllerBreakInvariantPropertyTest.mc`, `test/MatchControllerEndHalfOutcomePropertyTest.mc`, `test/MatchControllerFullTimeTest.mc`, `test/MatchControllerShootoutTest.mc`, `test/MatchControllerEndPathsPropertyTest.mc`
    - `MatchControllerElapsedPropertyTest` and `MatchControllerKnockoutOffPreservationTest`: the call-log reference models drop start/stop at pause, resume, End half from Playing and next kickoff, and add `stop` at each Summary entry and `start` at each Resume; the rest of each model is unchanged
    - `MatchControllerBreakInvariantPropertyTest.check`: `rec.started` in Breaks and no start/stop during a Break
    - `MatchControllerEndHalfOutcomePropertyTest`: `rec.started` in FULL_TIME. `MatchControllerFullTimeTest.knockoutOnFullMatchToShootout`: `rec.started` in FULL_TIME and SHOOTOUT. `MatchControllerShootoutTest.kicksDecidedAndUndo`: `rec.started` in SHOOTOUT, GPS still off
    - `MatchControllerEndPathsPropertyTest`: exactly one recorder call (`start`) and no GPS call on Resume after ENDED_AT_HALFTIME / ENDED_AT_SHOOTOUT
    - Run the suite. Expected: all pass except task 1 cases (4) to (6), which need 3.6 and 3.7
    - Commit 3.3 to 3.5 together ("core: Session timer runs kickoff to Summary; Sideline")
    - _Expected_Behavior: Property 1_
    - _Preservation: Property 10_
    - _Requirements: 3.9, 2.13, 2.11_

  - [x] 3.6 Add FIT fields 10 to 13 and the live refresh in the core
    - Files: `source/core/FitSchema.mc`, `source/core/MatchController.mc`, `source/core/Ports.mc` (comment on `RecorderPort.create`), `test/FitSchemaTest.mc`
    - `FitSchema`: `FIELD_PLAYING_TIME = 10`, `FIELD_SIDELINE_TIME = 11`, `FIELD_TOTAL_PLAYING_TIME = 12`, `FIELD_TOTAL_SIDELINE_TIME = 13`, `FIELD_COUNT = 14`; names `playing_time`, `sideline_time`, `total_playing_time`, `total_sideline_time` appended to `NAMES`, `TYPES` (uint16), `MESGS` (lap, lap, session, session), `UNITS` (seconds); `inSpec` true for ids 10 to 13, tested before the knockout test; `secU16(ms)` = `min(65535, ms / 1000)`, 0 for `ms <= 0`; `stoppageSec` returns `secU16(ms)`. Ids 0 to 9 untouched
    - `MatchController._refreshLive()`: when `_inSession()`, `_rec.refreshLive(_period, stoppageSec(stoppageMs()), secU16(periodPlayingMs()), secU16(periodSidelineMs()), secU16(totalPlayingMs()), secU16(totalSidelineMs()))` from one `periodStats()` pass; called in `tick()` after the alert check, at the end of `_setState` while in a Session, in `_enterSummary` before `stop()`, and inside `_setLapFields()` after `setLapFields`
    - `FitSchemaTest`: `FIELD_COUNT == 14`, table sizes 14, ids 10 to 13 always in spec, `inSpec` over −1..14, new rows for names, types, mesgs and units; `secU16` and `stoppageSec` at 0, 999, 1000, 65535999, 65536000 and a negative input
    - Unit tests (in `test/MatchControllerSidelinePropertyTest.mc`): live values after kickoff (1, 0, 0, 0, 0, 0), in stoppage, frozen in Halftime at Period k, (k+1, 0, 0, 0, …) after the next kickoff, set at Summary entry before `stop()`, no refresh after Save or Discard; `closedLapTimes` at `addLap` and `save` equal the Period's Playing Time and Sideline time in seconds
    - Run the suite. Expected: task 1 cases (4) to (6) pass; all others pass
    - _Bug_Condition: C_time, C_lap (lap closed without values taken up while the timer runs)_
    - _Expected_Behavior: Property 3 (time fields equal `secU16` of the read model) and Property 4 (live lap values current after every tick and state change)_
    - _Preservation: fields 0 to 9 keep ids, names, types, units and values; `setLapFields` arguments unchanged (Property 10)_
    - _Requirements: 2.14, 2.16, 3.5_

  - [x] 3.7 Write the new fields and live values in SessionRecorder
    - Files: `source/platform/SessionRecorder.mc`, `test/SessionRecorderTest.mc` (only if its field-count or table assertions need the new count)
    - Create fields 10 to 13 for every FieldSpec (the existing create loop over `FIELD_COUNT` and `inSpec`)
    - New `refreshLive(...)`: writes the six values with a private `_setIfChanged(id, v)` backed by `_last as Array<Number?>` of size `FIELD_COUNT`, cleared in `_release`; `setLapFields`, `setSessionFields` and `setKnockoutFields` keep calling `setData` every time and update `_last`; `setLapFields` / `setSessionFields` at Save also write the final time fields
    - Run the suite and the warnings check; commit 3.6 and 3.7 ("fit: playing and sideline time fields, live lap refresh")
    - _Bug_Condition: C_lap, C_time_
    - _Expected_Behavior: Property 3, Property 4_
    - _Preservation: fields 0 to 9 unchanged (3.5)_
    - _Requirements: 2.14, 2.16, 3.5_

  - [x] 3.8 Switch the sport pair and harden Session creation
    - Files: `source/platform/SessionRecorder.mc`, `source/core/Ports.mc` (comment)
    - Class constants `SPORT = Activity.SPORT_TRAINING`, `SUB_SPORT = Activity.SUB_SPORT_CARDIO_TRAINING`, passed to `createSession`; `:name => "Soccer"` stays. Comment that the pair is final after D5 and that the fallback is soccer (7, 0) per O1
    - Stale Session retry: if `create` fails after `createSession` returned a Session (null field or throw), `_abandon()` as today and try once more; return false only if the second attempt fails
    - Release logging: build "created, N fields" only inside the `(:debug)` `_logDebug(count)` body
    - Run the suite and the warnings check; commit ("platform: Cardio sport pair, createSession retry")
    - _Bug_Condition: C_sport (fitSportMessage.sport <> requested sport on vivoactive3m); 1.11 leftover Session (hardening)_
    - _Expected_Behavior: Property 5 (checked on the device by D5, D6) and Property 7 (kickoff succeeds after a stale Session)_
    - _Preservation: `create` result, field set and lap structure unchanged_
    - _Requirements: 2.15, 2.10, 2.7, 2.12_

  - [x] 3.9 Harden input and the view stack
    - Files: `source/core/InputPolicy.mc`, `source/ui/InputDelegates.mc`, `source/ui/Toast.mc`, `test/InputPolicyTest.mc`
    - `InputPolicy.consumesUnmapped(state)`: true for every Match state (PLAYING, PAUSED, HALFTIME, FULL_TIME, SHOOTOUT, SUMMARY, SAVE_MENU), false for PRE_MATCH
    - `InputDelegates`: `onKey`'s final `return false` and `_menuOrUnlock` with no menu callback return `InputPolicy.consumesUnmapped(_controller.getState())`; public static `PausedEndHalf.isPending()` and `EndShootoutConfirmDelegate.isPending()` (true while `_pending != null`); `onPress` / `onRelease` stay unhandled
    - `Toast`: `onTimeout` returns without popping when `_timer == null`; `halfTimeIfDue` returns before updating `_seenAlerts` while `PausedEndHalf.isPending()`; `decidedIfDue` likewise with `EndShootoutConfirmDelegate.isPending()`
    - `InputPolicyTest`: `consumesUnmapped` per state
    - Run the suite and the warnings check; commit ("ui: consume unmapped input, banner and toast guards")
    - _Bug_Condition: C_input (unconsumed hold / KEY_MENU / other keys in Match states), C_view (banner pushed while a deferred action is pending; toast timeout after dismiss)_
    - _Expected_Behavior: Property 6 (every in-match input consumed; exactly one top-level Match view)_
    - _Preservation: every mapped input keeps today's action (3.1, 3.2, 3.3, 3.7); back on PreMatch still exits_
    - _Requirements: 2.4, 2.5, 2.6, 3.1, 3.2, 3.3, 3.7_

  - [x] 3.10 Add the Sideline title and the Sideline buzz
    - Files: `source/platform/Alerts.mc`, `resources/strings/strings.xml`, `source/ui/PausedView.mc`, `source/ui/DataPageView.mc`, `source/ui/Renderer.mc`, `source/core/Layout.mc` (comment only)
    - `Alerts.sideline(on)`: one pulse, 600 ms to the Sideline, 300 ms back On pitch, guarded by `System.getDeviceSettings().vibrateOn` and `Attention has :vibrate`, no reminders
    - `strings.xml`: new `Sideline` "Sideline"; remove `Paused` once nothing references it; `Resume` stays
    - `PausedView`: title from `Rez.Strings.Sideline`; header comment updated; quadrant layout and actions unchanged; load `ClockLeft` once in `initialize`
    - `DataPageView` / `Renderer`: `ClockLeft` loaded once per view and passed to `Renderer.drawCountDownHint` / `countDownHintWidth`
    - Run the suite and the warnings check; commit ("ui: Sideline title and buzz")
    - _Bug_Condition: C_cue (On pitch / Sideline switch with no cue)_
    - _Expected_Behavior: Property 2 (one distinct buzz per switch when vibration is on; "Sideline" title)_
    - _Preservation: Paused layout, labels "Resume" / "Stop" and End half unchanged; other alerts unchanged (3.6, 3.7)_
    - _Requirements: 2.14, 2.7, 3.6, 3.7, 3.11_

  - [x] 3.11 Show Sideline time on Summary and the Break screens
    - Files: `source/ui/SummaryView.mc`, `source/ui/HalftimeView.mc`, `test/LayoutSanityTest.mc`
    - `SummaryView`: private `_lSide` from `Rez.Strings.Sideline`; totals page Sideline row after Playing Time (`:pause`, `Theme.MUTED`, `Format.mmss(totalSidelineMs())`), `onLayout` asks for one more row, `_drawTotals` gets the entry at index 1; Period pages get a Sideline row after the Playing Time bar at `rows[4]`, distance, its bar, HR and max speed shift to `rows[5..8]`; header comment and Sources paragraph updated
    - `HalftimeView`: the avg HR row (`_hrY`) becomes two columns: left heart + avg HR + "avg", right `:pause` + `Format.mmss(last.sidelineMs)` under Playing Time, `colW2 = chord / 2`, `maxW = colW2 - 4`, `STAT_LADDER`; whole row drawn only under today's hint condition; HR column only when `avgHr != null`; Sideline column always ("0:00" with no Sideline), not re-centred; HALF TIME, EXTRA TIME and ET HALF TIME only; FULL TIME Break unchanged; header comment updated
    - `LayoutSanityTest`: `Layout.rows(240, 240, true, …)` returns all 8 rows for the totals set and all 9 rows for the Period set given in design section 5
    - Run the suite and the warnings check; commit ("ui: Sideline time on Summary and Break screens")
    - _Expected_Behavior: Property 11 (shown values are `Format.mmss` of the sideline read model; `NO_VALUE` only with no Period record)_
    - _Preservation: every existing Summary and Halftime row keeps its order, icon, colour, label and value; Summary totals stay Session values (O2); Data Page layout unchanged (3.12)_
    - _Requirements: 2.14, 3.12_

  - [x] 3.12 Write property tests for the Sideline cue, Sideline time and the display values
    - Files: `test/MatchControllerSidelinePropertyTest.mc`
    - **Property 2: Sideline switch cue and wording**: random switches across Periods and Resume paths; `sidelineOnCount` / `sidelineOffCount` equal the switches in each direction; no other transition or tick calls `sideline`
    - **Property 3: Sideline time and the new FIT time fields**: `periodStats()[k].sidelineMs` equals the model's PAUSED time in Period k; live values and `closedLapTimes` equal `secU16` of the read model
    - **Property 11: Sideline time shown equals the sideline stopwatch**: `totalSidelineMs()` equals the sum of the Period values and the model total after every step; in every Break the last record's `sidelineMs` equals the model's value for the Period just closed and does not change over the Break's ticks; values at each Summary entry equal the model; Summary(STOPPED) from the Sideline freezes the value and Resume(STOPPED) continues it
    - **Validates: Requirements 2.14, 3.5**

  - [x] 3.13 Write property tests for live lap values, input consumption and bounded work
    - Files: `test/MatchControllerSidelinePropertyTest.mc`, `test/InputPolicyTest.mc`
    - **Property 4: Lap values current while the timer runs**: random traces with random `externalLapClose()` events; after every tick and state change the live lap values equal `(getPeriod(), stoppageSec(stoppageMs()), secU16(periodPlayingMs()), secU16(periodSidelineMs()))`, and every `deviceLaps` entry has a non-null period equal to its Period
    - **Property 6 (core part): In-match input never falls through**: for every state and lock value, `consumesUnmapped` is true exactly in Match states
    - **Property 8: Bounded work per tick**: random long traces (up to 120 min plus 60 kicks); per tick at most one metrics read, one live refresh and one vibration; per state change at most three live refreshes (`_setLapFields()` and `_enterSummary` each refresh once before the `_setState` refresh; all three on End half of the last Regulation Period; only changed values reach `setData`); structure sizes bounded by Periods, goals and kicks
    - **Validates: Requirements 2.4, 2.7, 2.8, 2.16**

  - [x] 3.14 Update FIT_Check for the new fields, sport and timer rule
    - Files: `tools/fit-check/check.mjs`
    - `SCHEMA` gets fields 10 to 13 (min 0, max 65535), `SCHEMA_TYPES` uint16, `SCHEMA_UNITS` "s"
    - Sport: PASS for `soccer` or `training` / `cardioTraining`; FAIL for `running` and anything else; FAIL when any lap has `lapTrigger: "distance"`
    - Time fields: none described gives the INFO "no Playing Time fields (file from before this fix); Playing Time = timer time"; some but not all four FAIL; all four: per-lap range and `playing_time + sideline_time <= round(lap totalElapsedTime) + 1`, session totals equal the lap sums within `laps.length` s, `session totalTimerTime >= total_playing_time + total_sideline_time - 1`
    - Timer events: the existing start/stop check stays; with the time fields, FAIL when starts ≠ stops or on any stop with `timerTrigger: "auto"`, INFO "`<starts>` start (kickoff + `<starts - 1>` Resume)"; older files keep today's pause INFO
    - Position share over the Period windows `[lap start, lap start + playing_time + sideline_time]` when the fields exist, all records otherwise
    - Self-test fixtures: `encodeSynthetic` option to write fields 10 to 13 and run the timer through the break; cases: new-field file passes; older file passes with the INFO; three of four fields fails; low `totalTimerTime` fails; Cardio passes; running fails; distance lap fails; auto stop fails
    - Run `node tools/fit-check/check.mjs --self-test > /tmp/hard-fitcheck.log 2>&1` and inspect; commit ("tools: fit-check playing and sideline time")
    - _Expected_Behavior: Property 3 and Property 5 checks on files_
    - _Preservation: older files still pass_
    - _Requirements: 2.14, 2.15, 3.5_

  - [x] 3.15 Update Match_Report to read Playing Time from the new fields
    - Files: `tools/match-report/report.mjs`, `tools/match-report/test/` (new synthetic fixture only; `regulation.golden.html` must stay byte-identical)
    - `buildModel`: lap `play = d.playing_time ?? l.totalTimerTime`, `sideline = d.sideline_time ?? null`; session `play = sDev.total_playing_time ?? totalTimerTime`, `sideline = sDev.total_sideline_time ?? null`
    - "Playing time" stat card and per-Period row use `play`; "Sideline" card and per-Period row only when the value is present; timer markers unchanged
    - Self-test: a synthetic new-field file shows the field values (not timer time) and the Sideline row; the golden comparison is unchanged
    - Run `node tools/match-report/report.mjs --self-test > /tmp/hard-report.log 2>&1` and inspect; commit ("tools: match-report playing and sideline time")
    - _Expected_Behavior: Property 3 values reported_
    - _Preservation: older files render exactly as today_
    - _Requirements: 2.14, 3.5_

  - [x] 3.16 Update the FIT docs and fitContributions
    - Files: `docs/fit-schema.md`, `resources/fit/fitContributions.xml`, `resources/strings/strings.xml` (FIT labels)
    - `fitContributions.xml`: strings `FitPlayingTimeLabel` "Playing time" and `FitSidelineTimeLabel` "Sideline time", `FitUnitSeconds` reused; `fitField` 10 and 11 with `displayInActivityLaps="true"`, 12 and 13 with `displayInActivitySummary="true"`, `precision="0"`, `sortOrder` = id; header comment (lap ids 0, 1, 10, 11; session ids 2 to 9, 12, 13)
    - `docs/fit-schema.md`: rows 10 to 13 in the field and label tables; "Written: live while the Session timer runs, and before each `addLap()` and `save()`" for all lap fields; new "Timer time" section (timer kickoff to Summary; Playing Time is `playing_time` / `total_playing_time`; older files: Playing Time = timer time); sport section (Training / Cardio Training on watches with no soccer profile, old Soccer note changed); device note on the last lap's `stoppage_time` after Summary(STOPPED); O4 note that Match_Report per-Period distance and HR come from native lap totals that now include the Sideline and the following Break
    - Run the warnings check (the resource change compiles) and the suite; commit ("docs: FIT schema for time fields and sport")
    - _Requirements: 2.14, 2.15, 3.5_

  - [x] 3.17 Take the tour shots and review them
    - Files: none expected; `source/ui/SummaryView.mc` only if a fallback from design section 5 is needed
    - Run `scripts/build.sh tour-shots > /tmp/hard-tour.log 2>&1` (no other build running); shots land in `~/futbol-sim/tour`
    - Review `halftime`, `et-break`, `et-halftime`, `summary-pens`, `summary-later`, `summary-page1` to `summary-page4`, `paused-countdown` and `paused`: "Sideline" title; no value clipped at the circle edge; Shootout header and score pills readable; max speed row readable on the Period pages; Period 1 shows a non-zero Sideline time matching the tour's two Sideline stretches (steps 5 to 7 and 12 to 15), other Periods "0:00"
    - If the Shootout header or pills are unreadable, apply SummaryView fallback item 2 (Sideline as a second group in the Playing Time row); if the max speed row is unreadable, apply fallback item 3. Re-run the suite and the tour after a fallback
    - Report the reviewed shots and any fallback to the user; commit only if code changed
    - _Expected_Behavior: Property 11 on screen_
    - _Preservation: existing rows unchanged apart from the documented font step and label drop (3.12)_
    - _Requirements: 2.14, 3.12_

  - [x] 3.18 Verify bug condition exploration test now passes
    - **Property 1: Expected Behavior** - Session timer runs kickoff to Summary, one Sideline buzz per switch, time fields, lap values taken up
    - **IMPORTANT**: Re-run the SAME tests from task 1 - do NOT write a new test
    - The tests from task 1 encode the expected behavior
    - When these tests pass, they confirm the expected behavior is satisfied
    - Run `scripts/build.sh run-tests-batched > /tmp/hard-tests.log 2>&1` and inspect the task 1 results
    - **EXPECTED OUTCOME**: Tests PASS (confirms bug is fixed)
    - _Requirements: 2.11, 2.13, 2.14, 2.16_

  - [x] 3.19 Verify preservation tests still pass
    - **Property 2: Preservation** - Playing Time equal to today's, and existing match behaviour
    - **IMPORTANT**: Re-run the SAME tests from task 2 - do NOT write new tests
    - Run preservation property tests from step 2 and the baseline preservation tests listed there
    - **EXPECTED OUTCOME**: Tests PASS (confirms no regressions)
    - Confirm all tests still pass after fix (no regressions)
    - _Requirements: 3.1, 3.2, 3.4, 3.5, 3.6, 3.9, 3.11, 3.12_

- [x] 4. Checkpoint - Ensure all tests pass
  - Full suite: `scripts/build.sh run-tests-batched > /tmp/hard-tests.log 2>&1`; every test passes (288 existing, as updated in 3.2, 3.4 and 3.5, plus the new ones)
  - Warnings check to `/tmp/hard-warn.log`: no new warnings
  - `node tools/fit-check/check.mjs --self-test` and `node tools/match-report/report.mjs --self-test` pass
  - Release build global count under 253 and compared with the count before the fix
  - Smoke greps: no `timerTimeMs` read in `source/core` or `source/ui`; no `WatchUi` / `Graphics` import in `source/core`; `Rez.Strings.Paused` unused; no new class or module in `source/`; `source/ui/Tour.mc` unchanged
  - Optional simulator run: a full Match with Sideline switches, Halftime, Extra time, Shootout and Save; the simulator FIT file passes `tools/fit-check` with one start and one stop and all four time fields
  - Final commit if anything is left; ask the user before any push. Ask the user if questions arise
  - _Requirements: 3.9, 3.10_

- [x] 5. On-device checks D1 to D9 (manual checklist for the user, not a coding task)
  - Use the release build on the vivoactive 3 Music. Create `GARMIN/APPS/LOGS/FUTBOL.TXT` first so log lines are kept, and read each FIT file with `tools/fit-check`
  - D1 Quiet Halftime: kickoff, play 2 min, End half, 15 min in Halftime with no input. The app is still in the foreground, no timer event during the break, the next kickoff works
  - D2 Quiet Sideline: one press to the Sideline (one 600 ms buzz), 15 min with no input. The app stays in the foreground, Match Clock and end-of-half alert as today, one press back gives one 300 ms buzz, no timer stop at either switch
  - D3 Summary close (informational): leave Summary for 15 min. If the device closes the app, the activity is saved and the next launch opens PreMatch
  - D4 Relaunch: after D3 or a forced close, relaunch at once and 30 s later; record any refusal or delay
  - D5 Sport probe: temporary builds with soccer (7, 0) and Cardio (10, 26); 5 min outdoors, a walk over 1 km, one Sideline switch each. Cardio: non-running sport message, GPS positions, distance and speed present, no distance lap, no recoveryHr event, no auto timer stop. If Cardio drops GPS or distance, apply the O1 fallback
  - D6 Fields: Half Length 2 min, score and Knockout on, Sideline stretch in half 1, half 2 ended from the Sideline, Extra time, a short shootout, Save. Every lap has `period`, `stoppage_time`, `playing_time`, `sideline_time`; the session has all fields; no "Can't start"; values match the Summary screen within 1 s; Halftime showed half 1's Sideline time
  - D7 Timer coverage: in D6's file, session `total_timer_time` within 2 s of kickoff-to-Summary time, lap 1 timer time ≈ lap 1 elapsed time, `total_playing_time` equals the Summary Playing Time
  - D8 Input: hold, swipe right, button and palm contact on FULL TIME, Summary, the Sideline with the Match Menu open, Shootout and Playing; the app never leaves
  - D9 Battery: battery at kickoff and at Save for a 2 × 45 min Match with a 15 min Halftime, compared with a previous Futbol match
  - Report the results back; a failed D1, D2, D5 or D6 reopens the design
  - _Requirements: 2.1, 2.2, 2.9, 2.10, 2.11, 2.13, 2.14, 2.15, 2.16_

## Notes

- Tasks marked `*` are optional property tests. The bug-condition exploration (task 1), the preservation tests (task 2) and the Playing Time equivalence property (task 2, re-run in 3.19) are required.
- Between 3.3 and 3.5 the suite is expected to be red in the listed 3.9 tests only; commit after 3.5.
- Every build-running task must wait for the previous build to finish. The Node tool tasks (3.14, 3.15) run no `monkeyc` build and can run alongside a build task.

## Task Dependencies

Tasks run in order. Each task depends on the one before it, except:

- 3.14 and 3.15 (Node tools) depend only on 2 and can run alongside 3.6 to 3.8.
- 3.16 depends on 3.7 (field ids and names final).
- 3.12 depends on 3.11; 3.13 depends on 3.9 and 3.12.
- 3.17 depends on 3.10 and 3.11.
- 3.18 and 3.19 depend on every 3.x task; 4 depends on 3.19; 5 depends on 4.
