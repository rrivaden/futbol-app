# In-Match Focus Loss Hardening Bugfix Design

## Overview

During a real match on a vivoactive 3 Music (product 2988, firmware 6.30, release `bin/futbol.prg`) the player found the clock watch face instead of the Futbol app, could not reopen the app, and felt a vibration around the 45 minute mark. The watch files (bugfix.md, "Evidence from the watch (collected 2026-11-05)"), a code audit and platform research give this picture:

1. **Device close while the Session timer is stopped (1.12 to 1.14, 1.1 to 1.3), likely.** One button press in Playing stops the Session timer at once (`_pause()` calls `_rec.stop()`). Every timer stop in both device FIT files fits this path. Both Sessions end several minutes after a stop with no restart, and there is no crash log. Stretches of 21 to 25 minutes with the timer running and no input were never closed. Garmin reports say a paused native activity closes itself after a while, and that a Connect IQ app that is recording survives a trip to the watch face while one that is not recording is ended.
2. **Sport recorded as Run (1.15), confirmed.** The watch has no soccer profile, so the firmware uses its Run profile, with Run auto-lap and recoveryHr markers.
3. **Empty lap developer fields (1.16), confirmed for the auto-lap lap, likely for the session-end laps.** The app sets `period` / `stoppage_time` only right before `addLap()` / `save()`, and on the device that happens while the Session timer is stopped.
4. **Input and view-stack audit (1.4 to 1.6).** No single accidental input empties the view stack. The audit found two unconsumed input paths and two overlay ordering gaps, fixed as hardening.

Fix strategy (approved 2026-11-05: keep the Session timer running for the whole Match):

- **Session timer lifecycle.** `Session.start()` at kickoff; no `stop()` or `start()` until the Match reaches Summary. `stop()` on entering Summary by any end path; `start()` again on Resume from the Save menu. Discard and `onStop` end the Session as today.
- **Sideline instead of pause.** The button still toggles Playing and Paused (3.11). Paused is now "Sideline": the Session timer keeps running, the Paused screen title reads "Sideline", and each switch gives one buzz (`AlertPort.sideline(on)`), with no reminders. GPS stays on while On pitch and on the Sideline and off in Halftime and the other Breaks, which is today's GPS rule.
- **The app's own Playing Time and Sideline time.** `PeriodStatsAccumulator` gets a pitch stopwatch and a sideline stopwatch (two `MatchClock` instances) driven by state transitions and the `TimeSource`, and an on-pitch odometer for distance. No Playing Time is read from `MetricsSnapshot.timerTimeMs` any more. For the same trace, Playing Time per Period equals today's value.
- **Sideline time on the watch (O3, approved 2026-11-05).** The Summary totals page gets a Sideline row after Playing Time, each Summary Period page gets a Sideline row after the Playing Time bar, and the Halftime / ET Break / ET Halftime screen shows the completed Period's Sideline time under the Playing Time column. All values use `Format.mmss` and come from the same read model as Playing Time. Summary totals for distance, HR and calories stay the Session values over the whole Match (O2, approved).
- **New FIT developer fields** 10 to 13: `playing_time` and `sideline_time` on laps, `total_playing_time` and `total_sideline_time` on the session, all uint16 seconds and always created. FIT_Check and Match_Report read Playing Time from them and fall back to timer time for older files.
- **Kept from the earlier audit.** Sport pair `Activity.SPORT_TRAINING` / `Activity.SUB_SPORT_CARDIO_TRAINING` (native Cardio, confirmed by on-device probe D5); live lap refresh on every tick, so every lap close carries current values; consume every key and hold in Match states; banner guard while a deferred End half or End shootout is pending; Toast timeout stale-callback guard; one `createSession` retry; two small per-frame and release-build costs removed. The `onStop` safe save stays.
- **Dropped.** The pause cue, the 60 s pause reminder, the relaunch "Saved" toast and the exit-outcome bookkeeping. Without a stopped timer before Summary, no unnoticed device close is expected in a Match. A close in Summary or the Save menu still saves the Match through `onStop`, and the next launch opens PreMatch as today.

FIT output changes only as listed in 3.5: the sport pair (2.15), lap `period` / `stoppage_time` values on the device (2.16), the four new fields (2.14), session and lap timer time covering the whole Match up to Summary (2.13), and no timer events at Sideline switches and Breaks (2.13).

## Glossary

- **Bug_Condition (C)**: The set of match traces that trigger a defect in this spec: the union of C_timer, C_cue, C_time, C_sport, C_lap, C_input and C_view in "Bug Details".
- **Property (P)**: The behaviour the fixed app must show for every trace in C (Properties 1 to 8), plus the Sideline time display that follows from the new read model (Property 11).
- **Preservation**: Everything outside C that must stay as today (Properties 9 and 10): Playing Time values, the Match Clock, stoppage, alerts, menus, the view flow and the existing FIT fields.
- **F / F'**: The current code / the fixed code.
- **Match trace**: A timed sequence of events from kickoff to Save, Discard or app stop: inputs, 1 Hz ticks, overlay and deferred-action timers, and system events (`onHide`/`onShow`, `onStop`, device auto-lap).
- **Session timer**: The ActivityRecording timer, started by `Session.start()` and stopped by `Session.stop()`. Today it runs only in Playing. After the fix it runs from kickoff until Summary entry, and again after a Resume from the Save menu.
- **On pitch**: The Playing state. **Sideline**: today's Paused state, renamed on screen. The internal state stays `MatchState.PAUSED`.
- **Summary entry**: Any transition into SUMMARY: Stop (STOPPED), End half on the last regulation half (FINISHED), End match in FULL_TIME (FINISHED), End match in Halftime (ENDED_AT_HALFTIME), End shootout (ENDED_AT_SHOOTOUT).
- **Playing Time**: Time On pitch, per Period and in total. Today: Session timer time within the Period (`PeriodStatsAccumulator.build`, `m.timerTimeMs - _baseTimerMs`, clamped to the Match Clock). After the fix: the pitch stopwatch.
- **Sideline time**: Time in Sideline, per Period and in total. Shown on the watch on the Summary totals page, the Summary Period pages and the Break screens (O3).
- **Sideline additions**: The three display additions above (Fix Implementation, section 5). They are the only layout changes in this spec.
- **Break time**: The Halftime / ET Break / ET Halftime duration (`MatchController.halftimeMs()`), unchanged.
- **Pitch stopwatch, sideline stopwatch**: Two `MatchClock` instances inside `PeriodStatsAccumulator`, one Match long. The pitch stopwatch runs exactly while the state is PLAYING, the sideline stopwatch exactly while it is PAUSED.
- **On-pitch odometer**: Device distance (`elapsedDistance`) summed only over On pitch stretches. It replaces the raw Session distance for per-Period distance, because the Session now keeps counting distance on the Sideline.
- **Legacy reference**: A test-only model of today's rule. A stopwatch runs exactly when today's code has the Session timer started, and per-Period Playing Time is `min(clock, timer(t) - timer(beginPeriod))`.
- **Live refresh**: The new recorder call `RecorderPort.refreshLive(period, stoppageSec, lapPlaySec, lapSideSec, totalPlaySec, totalSideSec)`, made on every tick in a Session, after every state change in a Session, and inside `_setLapFields()`. It is not a lap boundary and is not logged in FakeRecorder `calls`.
- **H-latch**: The working hypothesis that a `setData` value is taken up at the next record write, which happens only while the Session timer runs (Root cause 4).
- **Deferred action**: A Confirmation YES that runs its controller call from a 100 ms one-shot timer: `PausedEndHalf`, `EndShootoutConfirmDelegate`, `MatchMenuDelegate.endHalfConfirmed`, `SaveMenuDelegate.discardConfirmed`.
- **Top-level Match view**: The one view at the bottom of the stack during a Match (DataPage, Paused, Halftime, Break, Shootout, Summary). `switchToView` replaces it; overlays are pushed over it.

## Bug Details

### Bug Condition

The defect is the union of seven sub-conditions. C_timer, C_cue, C_time, C_lap, C_input and C_view can be reproduced with the core fakes. C_sport is a device behaviour, confirmed from the watch files. The device-close part of C_timer is checked on the device (D1, D2).

**Formal Specification:**
```
FUNCTION isBugCondition(X)
  INPUT: X of type MatchTrace (timed events on a vivoactive3m, firmware 6.30)
  OUTPUT: boolean

  RETURN C_timer(X) OR C_cue(X) OR C_time(X) OR C_sport(X)
         OR C_lap(X) OR C_input(X) OR C_view(X)
END FUNCTION

// 1.12-1.14, 1.1-1.3, 1.9-1.11: the Session timer is stopped before the Match is over,
// which opens the window in which the device closes the app
FUNCTION C_timer(X)
  RETURN EXISTS t IN [X.kickoff, X.firstSummaryEntry):
           X.inSession(t) AND NOT X.sessionTimerRunning(t)
         // F: true for every trace with a Paused, Halftime, FULL_TIME or SHOOTOUT stretch
END FUNCTION

// 1.13 / 2.14: an On pitch <-> Sideline switch the player is not told about
FUNCTION C_cue(X)
  RETURN EXISTS t: {X.stateAt(t-), X.stateAt(t)} = {PLAYING, PAUSED}
                   AND X.vibrateOn
                   AND NOT sidelineBuzzAt(t)
END FUNCTION

// 2.14: Playing Time or Sideline time is not available in the FIT file
FUNCTION C_time(X)
  RETURN X.sessionCreated
         AND ( NOT EXISTS lap field playing_time / sideline_time
               OR NOT EXISTS session field total_playing_time / total_sideline_time )
END FUNCTION

// 1.15: the FIT sport is not the one the app asked for
FUNCTION C_sport(X)
  RETURN X.sessionCreated AND X.device = vivoactive3m
         AND fitSportMessage(X).sport <> requestedSport(X)      // soccer requested, running written
END FUNCTION

// 1.16: a lap closed on the device without current lap values
FUNCTION C_lap(X)
  RETURN EXISTS lap IN X.closedLaps:
           lap.closedBy IN {deviceAutoLap, addLap, save, firmwareSave}
           AND NOT lapValuesSetWhileTimerRunning(lap)            // H-latch
END FUNCTION

// 1.4, 1.6 (hardening): an in-match input the top Match delegate does not consume
FUNCTION C_input(X)
  RETURN EXISTS e IN X.inputs:
           X.stateAt(e.t) IN MatchStates
           AND e.kind IN {hold, KEY_MENU, any key other than ENTER/START/ESC}
           AND topIsMatchView(e.t)
           AND topDelegate(e.t).returns(false)   // FULL_TIME and SUMMARY for hold/KEY_MENU; all states for other keys
END FUNCTION

// 1.5 (hardening): an overlay or deferred action leaves the stack with != 1 top-level Match view
FUNCTION C_view(X)
  RETURN ( EXISTS t: bannerPushedAt(t) AND deferredEndHalfOrShootoutPendingAt(t) )
      OR ( EXISTS toast: toastDismissedAt(t1) AND toastTimeoutRunsAt(t2) AND t2 >= t1 )
END FUNCTION
```

`MatchStates` = {PLAYING, PAUSED, HALFTIME, FULL_TIME, SHOOTOUT, SUMMARY, SAVE_MENU}.

### Examples

- **Match 2, `2026-11-01-09-54-39.fit` (most likely the reported match).** Kickoff 16:54:39, timer stop 2 s later (likely a double press), stopped 18 min 23 s, restarted 17:13:04, stopped again 17:34:13 at Match Clock about 39:34. The end-of-half alert falls at 17:39:39 inside the stop. Session end 17:46:02, 11 min 49 s after the stop, no restart. Expected after the fix: each press gives one buzz, the timer keeps running, the screen says "Sideline", and the app stays open; Playing Time shows the same 21:11 as the timer did.
- **Match 1, `2026-11-01-09-16-45.fit`.** Run auto-lap at 16:38:03 (lap_trigger distance), stop at 16:41:53, recoveryHr marker at 16:43:53, Session end 16:47:31 (5 min 38 s after the stop). Expected: no auto-lap, no timer stop, laps carry `period`, `stoppage_time`, `playing_time` and `sideline_time`.
- **Sport.** Both files: sport message `{name "Run", sport running, subSport generic}`, identical to `GARMIN/Sports/RunningRun.fit`. Expected: the Cardio profile, no distance laps, no recoveryHr markers.
- **Lap fields.** Both files describe `period` (lap, uint8) and `stoppage_time` (lap, uint16, "s"), and none of the 3 laps carries developer data, while the session carries `half_length 45, num_periods 2, position 0, home 1, away 0`. Expected: every lap carries its values.
- **Halftime (no device file yet).** Today End half stops the timer for the whole break (15 min on a typical Sunday match). Expected: the timer runs; FIT lap 1 timer time covers Period 1 plus the break; lap 1 `playing_time` still holds Period 1's On pitch time.
- **Edge case, hold on FULL TIME or Summary.** `MatchInputDelegate.onHold` returns false because these screens have no menu callback, so the system default applies (on the vivoactive 3 a hold opens the system options for the current screen). Expected: consumed, nothing happens.
- **Edge case, banner race.** Sideline at 44:50, the player taps the bottom half and the "End 1st half?" Confirmation opens. The end-of-half alert fires at 45:00 while the Confirmation is on top. YES at 45:03: the Confirmation pops, PausedView draws, `halfTimeIfDue` pushes the HALF TIME banner, then 100 ms later `PausedEndHalf.onTimer` ends the half and the router's `switchToView` replaces the banner. The stack is `[Paused, Halftime]` instead of `[Halftime]`.

## Expected Behavior

### Preservation Requirements

**Unchanged Behaviors:**
- The button in every state (3.1, 3.11): Playing to Paused, Paused to Playing, next Period from Halftime, the half prompt once the half is due, the Full-Time Decision in FULL_TIME, "End shootout?" in SHOOTOUT, also while locked. Only the timer semantics and the wording change.
- Taps, swipes up/down, holds and the lock rules (3.2). Back on PreMatch exits the app; back on Summary opens the Save menu (3.3). Save, Discard and GPS handling (3.4).
- Playing Time per Period and in total, on the Data Page, Halftime and Summary: same values as today for the same trace (3.12). Per-Period distance, average and max HR and max speed: same values as today when the device distance only grows On pitch (the reference situation of today's device, where distance stops with the timer).
- The Match Clock, stoppage time, the end-of-half alert and banner once per alert (3.6, 3.12), the goal tick, the shootout decided alert. The end-of-half alert keeps firing in any state while the Match Clock runs.
- The Break timer (`halftimeMs()`) and the Data Page layout. The Halftime and Summary layouts apart from the Sideline additions: every existing row keeps its order, icon, colour, label and value, and the Summary totals for Elapsed, distance, HR, max speed and calories stay the Session values (O2). The additions move rows down and narrow some chords, which can change the font step or label drop of existing rows under today's fit rules (listed per screen in section 5); the Halftime avg HR moves from the centre to the left column of its row. The FULL TIME Break screen is unchanged. The Paused screen layout and its actions are unchanged; only the title string changes to "Sideline".
- Menus, Settings, Save menu, Confirmations, toasts and the GOAL flash: same items, labels, timings and results (3.7). Settings keys round-trip (3.8); `SettingsModel` is not touched.
- Lap boundaries: `addLap()` at the next kickoff only, the final lap closed by `save()`, no lap at End half, Resume or the Shootout. FakeRecorder `closedLaps` values are unchanged.
- FIT output (3.5): the existing developer fields 0 to 9 keep their ids, names, types, units and values; session and lap structure and knockout fields are unchanged.
- `source/core` stays free of UI and device imports, tour code stays `(:tour)`-only, no new class or module in `source/`, and the 288 tests pass with `scripts/build.sh run-tests-batched` apart from the tests named under "Tests that must change (3.9)".

**Scope:**
All traces that do NOT satisfy isBugCondition behave exactly as today. This includes:
- PreMatch and Settings outside a Match.
- All inputs other than the On pitch / Sideline switch, in every state.
- The values the player sees for Playing Time, the Match Clock, stoppage and the Break timer, and every Summary and Halftime value that existed before the Sideline additions.
- Matches ended by Save or Discard, including the Save-menu Resume paths.

## Hypothesized Root Cause

### Evidence used

- **Watch files** in `~/futbol-sim/watch/garmin/GARMIN` (read only, nothing copied into the repo): the two Futbol FIT files of 2026-11-01, the native Run files, the sport profile files in `Sports/`, `APPS/LOGS/CIQ_LOG.BAK`, `EVNTLOGS`. Decoded with `@garmin/fitsdk` 21.218.0 from `tools/fit-check/node_modules`.
- **Code**: `source/` at commit 82eddf2 (the watch PRG has the same sha256 as `bin/futbol.prg`).
- **Platform documentation and reports**, cited inline. Status legend: **Confirmed** (by watch files, code or official docs), **Likely** (fits all evidence and independent reports, not reproduced), **Ruled out**, **Hardening** (no evidence it happened; fixed anyway), **Fixed by design** (removed by the approved timer rule).

### Verdicts at a glance

| Candidate | Verdict | Main evidence | Fix |
|---|---|---|---|
| 1.1 to 1.3 watch face, no reopen, vibration with no UI | Likely, follows from 1.13 + 1.14 | FIT timing; app alive at 17:39:39 | Timer runs for the whole Match; safe close kept |
| 1.4 accidental input empties the stack | Ruled out as a single-input cause; 2 unconsumed paths found | Delegate audit | Consume keys and holds in Match states |
| 1.5 overlay pops one view too many | Ruled out for the empty stack; 2 ordering gaps found | Toast, PausedEndHalf, EndShootout code | Banner guard, timeout guard |
| 1.6 back not consumed | Ruled out | `InputPolicy.onBack`, Summary/Save menu delegates | None |
| 1.7 memory, unhandled exception | Ruled out by evidence | No `CIQ_LOG.YML`; bounded structures | 2 small costs removed |
| 1.8 watchdog | Ruled out by evidence | No log; constant work per callback | None |
| 1.9 Session left open, GPS on | Ruled out for the observed closes | Both Sessions saved; `onAppExit` order | None beyond today's `onStop` save |
| 1.10 timers and alerts with no UI | Confirmed for the end-of-half alert (inferred) | 17:39:39 inside the stop | Kept (3.6); the window closes with 1.14 |
| 1.11 launch with a leftover Session | Hardening (no evidence) | `createSession` returns an unsaved Session (SDK) | Retry once in `create` |
| 1.12 device close in Halftime / Summary | Fixed by design for Halftime, FULL_TIME and SHOOTOUT; Summary still has a stopped timer and a close there is safe | Same timer-stopped condition as 1.14; 21 to 25 min running stretches survived | Timer runs in Breaks; `onStop` save in Summary |
| 1.13 silent single-press pause | Confirmed; fixed by design | `_pause()` stops the timer with no alert; all stops are manual | Sideline: timer keeps running, one buzz per switch, "Sideline" title |
| 1.14 device closes the app while Paused | Likely; fixed by design | 5:38 and 11:49 gaps only after stops; 21 to 25 min running stretches never closed; reports on recording apps | Timer never stopped before Summary |
| 1.15 sport recorded as Run | Confirmed | No soccer profile in `Sports/`; sport message = `RunningRun.fit` | Cardio pair (D5) |
| 1.16 empty lap developer fields | Confirmed (auto-lap lap), Likely (session-end laps) | Values set only while stopped or never | Live refresh while the timer runs |

### Root cause 1: why the device closed the app while Paused (1.12, 1.14)

**Known (from files, code and docs):**

| Fact | Source |
|---|---|
| No crash: there is no `CIQ_LOG.YML`; the 2024 `CIQ_LOG.BAK` lists other apps only | Watch files |
| Every timer stop is `timerTrigger: manual`, so not Auto Pause | FIT `event` messages |
| Both Sessions end long after the last stop (5:38, 11:49), with no restart; `totalElapsedTime` ends at the last stop in both files | FIT `session`, `lap` |
| Match 2 was stopped 18 min 23 s (16:54:41 to 17:13:04) without the app being closed | FIT `event` |
| Stretches of 21 to 25 min with the timer running and no recorded input were never closed | FIT |
| The app calls `WatchUi.requestUpdate()` every tick in every state (`tick()` → `_notifyUpdate()` → `ViewRouter.onUpdate`), so periodic screen updates did not keep the app open | Code |
| Watch-apps launched from the activity menu are documented as not timing out; only glance-launched apps get a timeout | [Application and System Modules](https://developer.garmin.com/connect-iq/articles/core-topics/Application_and_System_Modules.html), quoted in [App Quits Unexpectedly](https://forums.garmin.com/developer/connect-iq/i/bug-reports/app-quits-unexpectedly) |
| On the vivoactive 3 Music the button returns to the watch face from any screen except during an activity, where it pauses | [vivoactive 3 Music manual, Device Overview](https://www8.garmin.com/manuals/webhelp/vivoactive3musicLTE/EN-US/GUID-2DF03D5B-7A4B-4535-A4F0-CFB243336049.html) |
| On the vivoactive 3, native activities left paused for too long close and save themselves, and after a long pause the first button press only wakes the watch | [vivoactive 3 forum thread](https://forums.garmin.com/sports-fitness/sports-fitness/f/vivoactive-3-3-music/253981/vivoactive-3-activity-cancel-automatic-during-running) |
| When a Connect IQ activity app is ended by the system, the firmware saves the Session much like after a crash or `System.exit()`; on older watches going to the watch face kept the app running in the background | [CIQ bug report, Epix 2](https://forums.garmin.com/developer/connect-iq/i/bug-reports/bug-if-user-goes-to-watch-face-glance-carousel-from-activity-app-the-app-exits-session-is-saved-etc) |
| On newer watches a CIQ app that is recording survives a trip to the watch face; one that is not recording is terminated | [CIQ bug report, task switcher](https://forums.garmin.com/developer/connect-iq/i/bug-reports/unclear-whether-app-that-s-recording-an-activity-can-be-suspended-on-devices-that-support-the-task-switcher) |
| A device-side idle exit of a watch-app ran `onHide` then `onStop`, with no crash (fenix 3, about 5 min, later fixed in firmware) | [CIQ forum: app premature exit](https://forums.garmin.com/developer/connect-iq/f/discussion/559/bug---app-premature-exit-and-app-initialize-called-twice-before-and-after-onstart) |

**Assumed (not verified on this watch):**

- The vivoactive 3 Music applies its "paused too long" rule to a Connect IQ Session whose timer is stopped, and does not apply it while the timer runs. The 21 to 25 min running stretches support the second half; D1 and D2 check both in Breaks and on the Sideline.
- `onStop` is called when the device closes the app. The observed saves are consistent with `onStop` → `onAppExit()` and equally with a firmware save; the FIT file cannot tell the two apart.
- The 17:39:39 vibration came from the app's end-of-half alert (two 1 s pulses).

Two hypotheses fit the timings (H1: an idle limit counted while the timer is stopped, reset by input; H2: the watch face appears while the timer is stopped and the Session ends when the player relaunches Futbol). Both require a stopped Session timer, and the approved rule removes every stopped stretch before Summary.

**Levers evaluated:**

| Lever | Verdict |
|---|---|
| Periodic `WatchUi.requestUpdate()` | Ruled out: the app already does it every second and was closed anyway |
| Pause cue and reminders while the timer is stopped | Superseded: shortens an unwanted stopped window but does not remove it, and does not cover Halftime |
| Start/stop the timer briefly every minute as a heartbeat | Rejected: writes timer events into the FIT file and still leaves stopped windows |
| `Attention.backlight(true)` | Not needed with the running timer |
| **Keep the Session timer running from kickoff to Summary** | **Chosen (user approval 2026-11-05).** Removes the condition under which every observed close happened. Cost: FIT timer time no longer equals Playing Time, so the app keeps its own Playing Time and writes it as new fields |
| A Connect IQ API to hold the foreground or reopen the app | None exists for a watch-app at API 3.2 on this device |

**Decision.** From kickoff until Summary the timer runs, so the device sees an ongoing activity. In Summary and the Save menu the Match is over and the timer is stopped (2.13), so a device close there is possible and is handled by the `onStop` save (2.11). The relaunch "Saved" toast is dropped: the player only reaches Summary deliberately, and the saved activity appears in the watch history.

### Root cause 2: why the app may not reopen (1.2, 1.11)

- **App start code: ruled out.** `FutbolApp.onStart` builds the ports, loads settings, enables GPS and starts the 1 Hz timer; `getInitialView` returns PreMatch. No Match state is persisted. A throw would leave a `CIQ_LOG.YML` entry; there is none.
- **`onStop` path: correct order.** `onStop` stops the 1 Hz timer, then `onAppExit()` sets the final lap and session fields, calls `stop()`, `save()`, resets the Match and turns GPS off. `save()` is a synchronous native call whose duration grows with the FIT size.
- **Likely system state at relaunch.** Under H2 the relaunch itself stops the old instance and waits for its `save()`. A Connect IQ report on another watch shows a stopped Session in a backgrounded app blocking new activities until a reboot ([CIQ bug report: session softlock](https://forums.garmin.com/developer/connect-iq/i/bug-reports/activity-session-undocumented-behaviour-and-device-softlock)). The user started activities normally afterwards, so no softlock persisted. With the timer running, the app is not expected to be backgrounded in a Match.
- **Leftover Session at the next kickoff (1.11): hardening.** `ActivityRecording.createSession` returns the existing Session object if one was not saved or discarded ([SDK: ActivityRecording.createSession](https://developer.garmin.com/connect-iq/api-docs/Toybox/ActivityRecording.html)). `createField` with the same ids would then fail, `SessionRecorder.create` would discard it and return false, and the player would see "Can't start". The fix retries once inside `create`.
- **Relaunch.** Stays stateless (2.10, "start cleanly at PreMatch"): the old Session is already saved and cannot be appended to.

### Root cause 3: sport recorded as Run (1.15)

- **Arguments: correct, ruled out as the cause.** `SessionRecorder.create` passes `:sport => Activity.SPORT_SOCCER` (7), `:subSport => Activity.SUB_SPORT_GENERIC` (0), `:name => "Soccer"`. `createSession` accepts `ActivityRecording.Sport` or `Activity.Sport` values ([SDK: ActivityRecording](https://developer.garmin.com/connect-iq/api-docs/Toybox/ActivityRecording.html)); the `Activity` constants are the recommended ones ([CIQ forum: SPORT_VOLLEYBALL](https://forums.garmin.com/developer/connect-iq/i/bug-reports/logging-sport_volleyball-crashes-the-watch?CommentId=8892ae49-e716-4179-8d4b-22168575c5c2)). Both resolve to FIT value 7.
- **Device profiles: confirmed cause.** `GARMIN/Sports` holds one FIT profile per native activity: running (generic "Run", generic "Train", indoorRunning, treadmill), cycling (generic, indoorCycling), fitnessEquipment (elliptical, stairClimbing), floorClimbing, generic/navigate, golf, rowing (generic, indoorRowing), alpineSkiing, snowboarding, standUpPaddleboarding, swimming/lapSwimming, training (cardioTraining "Cardio", strengthTraining, yoga), walking (generic, indoorWalking), crossCountrySkiing. There is no soccer profile and no generic/generic profile. The Futbol sport message `{"4":25,"5":1,"6":0,"10":[null,0,0], name "Run", sport running, subSport generic}` equals the one in `RunningRun.fit`, unknown fields included. The firmware records the Session with its Run profile when it has no profile for the requested pair, and ignores `:name`.
- **Consequences of the Run profile.** Auto Lap by distance closed a lap at 16:38:03 in Match 1, and Run writes recoveryHr markers 2 min after each timer stop. For Connect IQ running sessions auto-lap follows the native Run settings; the known workaround is a sport that is neither running nor cycling ([CIQ forum: Auto Lap triggering in IQ](https://forums.garmin.com/developer/connect-iq/f/discussion/5770/auto-lap-triggering-in-iq), [CIQ forum: how Auto Lap works in Connect IQ](https://forums.garmin.com/developer/connect-iq/f/discussion/1151/how-is-auto-lap-supposed-to-work-in-connect-iq/6436)). The native auto-lap also shows a system lap notification over the app, and on another watch a key press during it exited the Connect IQ app ([CIQ forum: auto notification of LAP](https://forums.garmin.com/developer/connect-iq/f/discussion/1322/session-addlap-stops-activity-gps-other-funky-issues-w-auto-notification-of-lap)).
- **Fix choice.** The pair must exist as a native profile: on some devices an unsupported pair is an uncatchable fatal error in `createSession` ([CIQ bug report: invalid SPORT or SUB_SPORT](https://forums.garmin.com/developer/connect-iq/i/bug-reports/calling-activityrecording-createsession-with-invalid-sport-or-sub_sport-causes-exception)). Default `Activity.SPORT_TRAINING` (10) / `Activity.SUB_SPORT_CARDIO_TRAINING` (26), the native Cardio profile, as confirmed by D5. `:name => "Soccer"` stays. The player can set the type to Soccer in Garmin Connect.
- **Checked by D5:** Cardio still records the app's GPS positions and distance (the app enables location events itself), writes no auto-lap, and stops the timer only when the app does (no Auto Pause stops). Auto Pause matters more now: an automatic stop in a Break would bring back the stopped-timer window.

### Root cause 4: empty lap developer fields (1.16)

- **Field creation: correct, ruled out.** `createField` uses `:mesgType => FitContributor.MESG_TYPE_LAP`, `DATA_TYPE_UINT8` for `period` and `DATA_TYPE_UINT16` for `stoppage_time`. The FIT `field_description` messages match (native message 19, base types 2 and 132, developer data index 0).
- **When values are set (code).** `MatchController._setLapFields()` runs only at End half, right before `addLap()` in `_nextPeriod()`, and right before `save()` in `onSaveChosen()` and `onAppExit()`. Today the Session timer is stopped at `_nextPeriod()`, `onSaveChosen()`, `onAppExit()` from Paused, and End half from Paused.
- **How the device takes values.** A `setData` value is written "at the next opportunity", which may be once per second or when new data is available, and a value set before the previous one is written replaces it ([SDK: FitContributor.Field](https://developer.garmin.com/connect-iq/api-docs/Toybox/FitContributor/Field.html)). Developers report that lap fields must be set continuously while the timer runs, and the SDK MoxyField sample sets its lap field every second ([CIQ forum: FitContributor lifespan](https://forums.garmin.com/developer/connect-iq/f/discussion/259664/fitcontributor-lifespan/1241077), [CIQ forum: MESG_TYPE_LAP values](https://forums.garmin.com/developer/connect-iq/f/discussion/369152/fitcontributor-mesg_type_lap-values-don-t-appear-in-the-garmin-connect-activity-record)).
- **Device laps.** Match 1 lap 0 was closed by the Run auto-lap with no `setLapFields` ever run: **Confirmed**. Match 1 lap 1 and Match 2 lap 0 were closed at session end after a stop: **Likely** (firmware save without `onAppExit`, or values set while stopped and never taken up).
- **H-latch.** A value set while the timer is stopped is held until the next record write after `start()`; a lap closed before that keeps the earlier value or none. It explains all three device laps and why the simulator writes the values.
- **Fix.** Live refresh of the lap values on every tick and inside every `_setLapFields()`, while the Session timer now runs from kickoff to Summary. Every lap close before Summary (next kickoff, device auto-lap, firmware save) happens with the timer running and current values. The final lap closes at `save()` from Summary or the Save menu, with the timer stopped; its values were last refreshed while running, at Summary entry. In Summary(STOPPED) the Match Clock keeps running, so the device's `stoppage_time` for that lap may be the value at Summary entry rather than at Save; this is accepted and documented in `docs/fit-schema.md`.
- **Session and knockout fields.** Goals tapped on the Sideline, `et_length` at FULL_TIME and `pen_home` / `pen_away` during the SHOOTOUT are now set while the timer runs, which removes the earlier H-latch risk for them. Only changes made in Summary or the Save menu (a Position change) are set while stopped; those are pushed again at `save()` as today.

### Root cause 5: accidental inputs and view-stack safety (1.4 to 1.6)

During a Match the stack is one top-level Match view (every state change uses `switchToView`) plus overlays. The app exits only if that view is popped. Every path:

| Path | Where | Verdict |
|---|---|---|
| Button (KEY_ENTER / KEY_START) | `MatchInputDelegate.onKey`, `FullTimeInputDelegate`, `ShootoutDelegate` | Safe: always consumed; maps to today's actions |
| Back (KEY_ESC, swipe right) in Playing, Paused, Halftime, FULL_TIME, SHOOTOUT, or locked | `_back()` → `InputPolicy.onBack` | Safe: consumed |
| Back on Summary | `SummaryDelegate.onBackDefault` → `onSummaryDone` | Safe: consumed, opens the Save menu |
| Back on the Save menu | `SaveMenuDelegate.onBack` (empty override); menu pushed over Summary | Safe |
| Taps | `MatchInputDelegate.onTap` returns true, NONE included | Safe |
| Swipe up/down/left | `onSwipe` returns true | Safe |
| Hold, KEY_MENU on Playing, Paused, Halftime, SHOOTOUT | `_menuOrUnlock` → menu callback or unlock | Safe: consumed |
| **Hold, KEY_MENU on FULL TIME Break and Summary (unlocked)** | `_menuOrUnlock` returns false (no menu callback) | **Gap**: system default applies; on this watch hold is the system "options" gesture. Fix: consume |
| **Any other key code, all Match states** | `onKey` final `return false` | **Gap** (no such key on this watch, but unknown codes reach the system default). Fix: consume |
| Plain toasts (`new WatchUi.InputDelegate()`) | `Toast._plain` | Safe: system back pops only the toast; `onHide` stops its timer |
| GOAL flash, HALF TIME banner, decided banner | `ToastDelegate._dismiss` | Safe: pops only itself |
| **Toast timeout after an early dismiss** | `Toast.onTimeout` pops without checking `_timer` | **Gap, unverified**: a queued expiry callback after a tap dismiss pops the view below. Fix: return when `_timer == null`, as `PausedEndHalf.onTimer` already does |
| Match Menu | `MatchMenuDelegate.onBack`, `onSelect`, `onEndHalfTimer` | Safe |
| Half prompt, Full-Time Decision | `onSelect` pops, then calls the controller in the same handler | Safe |
| Settings, sub-menus, Recording tip | default `onBack`; `SettingsChoiceDelegate.onSelect` pops itself | Safe |
| Confirmations (End half, End match, Discard, End shootout) | deferred 100 ms; system pops the dialog | Safe for pops |
| **HALF TIME banner while `PausedEndHalf` is pending** | `PausedView.onUpdate` → `Toast.halfTimeIfDue` | **Gap**: result `[Paused, Halftime]`. Fix: no banner while pending |
| **Decided banner while `EndShootoutConfirmDelegate` is pending** | `ShootoutView.onUpdate` → `Toast.decidedIfDue` | **Gap**, needs a kick tap within 100 ms of YES. Fix: no banner while pending |
| Router SAVE_MENU exit (pop menu, then switch) | `ViewRouter.onStateChange` | Safe |
| System overlays (notifications, auto-lap screen, controls menu on a 2 s button hold) | firmware | Not app-controlled. The Run auto-lap screen goes away with the sport fix |

Verdict for 1.4: ruled out as a single-input cause. From Sideline, the shortest accidental route out of the app is the Stop quadrant, then the button, then a tap on Save, then back on PreMatch. For 1.5 and 1.6 there is no path to an empty stack; the two gaps can leave a stale view or pop one view too many and are fixed.

### Root cause 6: efficiency and long sessions (1.7, 1.8, 1.10)

| Item | Finding | Change |
|---|---|---|
| Growing structures | `PeriodStatsAccumulator._records` ≤ 4, `ScoreTracker._history` ≤ 510, `Shootout._kicks` ≤ 60. Nothing grows with ticks or frames | None; the two stopwatches and the odometer are fixed-size |
| Per tick | 1 `MetricsPort.read()`, 1 stats sample, 1 update callback | Adds one live refresh (`setData` only for changed values, at most 6 per tick) |
| Per state change | No metrics read today | Adds one `MetricsPort.read()` on an On pitch edge (for the odometer) and at most three live refreshes per intent: `_setLapFields()` refreshes, `_enterSummary` refreshes before `stop()`, and `_setState` refreshes again (all three on End half of the last Regulation Period without Knockout; two on the other Period ends and Summary entries). The extra refreshes repeat values taken at the same instant, so `_setIfChanged` passes only changed values to `setData` |
| **Per frame resource loads** | `PausedView._drawPeriod` loads `Rez.Strings.ClockLeft` every frame, and `Renderer.drawCountDownHint` loads it again on every call | Load once per view in `initialize` and pass it to `Renderer` |
| Timers | 1 Hz app timer; one toast timer at a time; at most one 100 ms deferred timer. Older devices allow 3 concurrent timers ([CIQ forum: timer limit](https://forums.garmin.com/developer/connect-iq/f/discussion/4377/capacity-of-mc-on-va-hr)). The banner race is the only way to reach 3 | No new timer; the banner guard keeps the maximum at 2 |
| Release logging | `_memCheck` and `Log.d` are empty in release. One normal-path string is built in release: `_logDebug("created, " + count + " fields")` at each kickoff | Build that string inside the `(:debug)` helper |
| Watchdog | `DataPageView._computeLayout` is the heaviest callback (bounded font ladders). No callback loops over match length | None |
| 1.10 alerts with no UI | The end-of-half alert runs from the 1 Hz tick in any state while the clock runs | Kept unchanged (3.6) |

## Correctness Properties

Property 1: Bug Condition - Session timer runs for the whole Match

_For any_ match trace, the fixed controller SHALL call `RecorderPort.start()` once at kickoff and SHALL make no `start()` or `stop()` call between kickoff and the first Summary entry, whatever the inputs (Sideline switches, End half, Extra time, Penalties, kicks, overlays, settings). It SHALL call `stop()` exactly once at each Summary entry, `start()` exactly once at each Resume from the Save menu (STOPPED, FINISHED, ENDED_AT_HALFTIME, ENDED_AT_SHOOTOUT), and no other `start()` or `stop()` except the `stop()` in `onAppExit()`. The fake Session timer SHALL be running exactly when a Session exists and the state is not SUMMARY or SAVE_MENU. GPS SHALL be on in PLAYING and PAUSED and off in HALFTIME and FULL_TIME, as today.

**Validates: Requirements 2.13, 2.11, 2.1, 2.2, 2.3**

Property 2: Bug Condition - Sideline switch cue and wording

_For any_ match trace with vibration enabled, every PLAYING → PAUSED transition (button, half prompt "Pause") SHALL call `AlertPort.sideline(true)` exactly once and every PAUSED → PLAYING transition (button, Resume tap) SHALL call `AlertPort.sideline(false)` exactly once; no other transition and no tick SHALL call `sideline`. The Paused screen title SHALL be the "Sideline" string, with the "Resume" and "Stop" labels and the End half action unchanged. With vibration off, `Alerts.sideline` SHALL not vibrate.

**Validates: Requirements 2.14**

Property 3: Bug Condition - Sideline time and the new FIT time fields

_For any_ match trace, `periodStats()[k].sidelineMs` SHALL equal the total time the Match spent in PAUSED during Period k, and `totalSidelineMs()` their sum. At every lap close (`addLap`, `save`) the last live values given to the recorder SHALL be `playing_time = secU16(periodStats()[k].playingMs)` and `sideline_time = secU16(periodStats()[k].sidelineMs)` for the Period k being closed, and `total_playing_time = secU16(totalPlayingMs())`, `total_sideline_time = secU16(totalSidelineMs())` at `save`. Fields 10 to 13 SHALL be created for every FieldSpec.

**Validates: Requirements 2.14, 3.5**

Property 4: Bug Condition - Lap values current while the timer runs

_For any_ match trace, after every tick and every state change while a Session exists, the live lap values last given to the recorder SHALL equal `(getPeriod(), stoppageSec(stoppageMs()), secU16(periodPlayingMs()), secU16(periodSidelineMs()))`. Under the H-latch device model (values taken up only while the timer runs), every lap closed by `addLap`, `save`, a device auto-lap or a firmware save SHALL carry a non-null `period` equal to the Period that lap belongs to. The values `setLapFields` passes at each app lap boundary SHALL be unchanged from today.

**Validates: Requirements 2.16**

Property 5: Bug Condition - Sport pair and Period laps on the device

_For any_ Session created on the vivoactive 3 Music, `createSession` SHALL receive the chosen pair (`SPORT_TRAINING` / `SUB_SPORT_CARDIO_TRAINING` unless D5 says otherwise), and the FIT file SHALL carry a non-running sport message, no `lap_trigger: distance` laps, no recoveryHr events, no automatic timer stops, and exactly the app's Period laps (checked on the device by D5 and D6).

**Validates: Requirements 2.15, 2.12**

Property 6: Bug Condition - In-match input never falls through, one top-level view

_For any_ Match state (Playing, Paused, Halftime, FULL_TIME, SHOOTOUT, Summary), locked or not, and any key, hold, swipe or tap reaching the top-level Match delegate, the delegate SHALL return true, and the action SHALL be one of today's actions for that state. No end-of-half or decided banner SHALL be pushed while a deferred End half or End shootout is pending, and a toast timeout that runs after the toast was dismissed SHALL pop nothing, so exactly one top-level Match view stays at the bottom of the stack.

**Validates: Requirements 2.4, 2.5, 2.6**

Property 7: Bug Condition - Safe close and clean start

_For any_ state in which a Session exists, `onAppExit()` SHALL set the final lap, session and time fields, stop and save the Session, turn GPS off and leave the controller in PreMatch; a second call SHALL make no recorder call. The next app start SHALL open PreMatch, and a kickoff SHALL succeed in one button press even when the first `createSession` returns a stale Session whose `createField` fails.

**Validates: Requirements 2.9, 2.10, 2.11**

Property 8: Bug Condition - Bounded work per tick

_For any_ match trace of any length (up to 120 min plus a 60-kick shootout), each tick SHALL make at most one metrics read, one live refresh and one vibration; each state change SHALL make at most one extra metrics read and a bounded number of live refreshes (at most three: `_setLapFields()`, `_enterSummary` before `stop()` and `_setState` each refresh; all three run on End half of the last Regulation Period without Knockout, and other state changes make one or two), of which only changed values reach `setData`; and the size of every controller structure SHALL be bounded by Number of Periods, goals and kicks, independent of the number of ticks.

**Validates: Requirements 2.7, 2.8**

Property 9: Preservation - Playing Time equal to today's

_For any_ match trace (Knockout on or off, any mix of Sideline switches, End half from either state, Extra time, Shootout, every Summary entry and Resume), the fixed controller's `periodPlayingMs()`, `totalPlayingMs()` and every `periodStats()[k].playingMs` SHALL equal the legacy reference after every step, where the legacy reference is a stopwatch that runs exactly when today's code has the Session timer started and gives `min(clock, timer(now) - timer(beginPeriod))` per Period. When the fake device distance only changes while the legacy timer runs, `periodStats()[k].distanceM` SHALL equal today's `d(end) - d(beginPeriod)`; average HR, max HR and max speed per Period SHALL equal today's values for every trace.

**Validates: Requirements 3.12, 2.14, 3.9**

Property 10: Preservation - Existing match behaviour

_For any_ match trace where the bug condition does NOT hold for the changed parts, the fixed app SHALL produce the same MatchState sequence, the same `closedLaps`, the same lap boundary calls (`addLap`, `save`, `discard`) and field calls (`setLapFields`, `setSessionFields`, `setKnockoutFields`) with the same arguments, the same GPS calls, the same `endOfHalf`, `goalTick` and `shootoutDecided` counts, the same Match Clock, stoppage, Break timer and Elapsed values, the same view flow and labels apart from the Paused title and the Sideline additions (Property 11), the same settings round-trip, and the same FIT fields 0 to 9. Only the `start` / `stop` entries of the FakeRecorder call log move, as stated in Property 1.

**Validates: Requirements 3.1, 3.2, 3.3, 3.4, 3.5, 3.6, 3.7, 3.8, 3.9, 3.10, 3.11, 3.12**

Property 11: Bug Condition - Sideline time shown equals the sideline stopwatch

_For any_ match trace, `periodStats()[k].sidelineMs` SHALL equal the sideline stopwatch's time inside Period k (the time spent in PAUSED between kickoff k and the end of Period k), and `totalSidelineMs()` SHALL equal the sum over k, which is the sideline stopwatch's total from kickoff to the last Summary entry. The Summary totals page SHALL show `Format.mmss(totalSidelineMs())`, Summary Period page k SHALL show `Format.mmss(periodStats()[k].sidelineMs)`, and a HALF TIME, EXTRA TIME or ET HALF TIME Break screen SHALL show `Format.mmss` of the last `periodStats()` record's `sidelineMs`, which stays constant for the whole Break. The value SHALL be `Format.NO_VALUE` only when there is no Period record. Adding these values SHALL leave every existing row's value unchanged.

**Validates: Requirements 2.14**

Note on 3.12: bugfix.md 3.12 says the Summary layout stays as today. The approved O3 adds the Sideline rows, so 3.12 is read as "existing Summary rows and values stay as today"; bugfix.md should be updated to say so.

## Fix Implementation

### Changes Required

Assuming the root cause analysis is correct:

#### 1. Session timer lifecycle

**File**: `source/core/MatchController.mc`

**Functions**: `_startMatch`, `_pause`, `_resume`, `_nextPeriod`, `onEndHalfConfirmed`, `_endToFullTime`, `onStopTapped`, `onFullTimeEndMatch`, `onEndMatchConfirmed`, `onEndShootoutConfirmed`, `onResumeChosen`, `onSaveChosen`, `onDiscardConfirmed`, `onAppExit`, new `_enterSummary`

| Transition | Recorder calls today | After the fix |
|---|---|---|
| Kickoff (`_startMatch`) | create, setSessionFields, [setKnockoutFields], start | unchanged |
| Playing → Paused (`_pause`) | stop | none (`_alr.sideline(true)`) |
| Paused → Playing (`_resume`, button or Resume tap) | start | none (`_alr.sideline(false)`) |
| End half, not last → Halftime | setLapFields, stop (if Playing) | setLapFields |
| End half → FULL_TIME (`_endToFullTime`) | stop (if Playing), setLapFields | setLapFields |
| End half, last → Summary(FINISHED) | stop (if Playing), setLapFields | setLapFields, stop |
| Halftime → next kickoff (`_nextPeriod`) | setLapFields, addLap, start | setLapFields, addLap |
| Extra time, Penalties, kicks | [setKnockoutFields] | unchanged |
| Stop tapped → Summary(STOPPED) | none | stop |
| End match in FULL_TIME → Summary(FINISHED) | none | stop |
| End match in Halftime → Summary(ENDED_AT_HALFTIME) | none | stop |
| End shootout → Summary(ENDED_AT_SHOOTOUT) | [setKnockoutFields] | [setKnockoutFields], stop |
| Resume, STOPPED or FINISHED → Playing | start | unchanged |
| Resume, ENDED_AT_HALFTIME → Halftime | [setSessionFields if Number of Periods raised] | [setSessionFields], start |
| Resume, ENDED_AT_SHOOTOUT → Shootout | none | start |
| Save (from SAVE_MENU) | setLapFields, setSessionFields, [setKnockoutFields], save | unchanged (timer already stopped) |
| Discard | discard | unchanged (`Session.discard()` ends the Session) |
| `onAppExit` | setLapFields, setSessionFields, [setKnockoutFields], stop, save | unchanged (`stop()` now stops a running timer in Playing, Paused and the Breaks; in Summary it returns false and logs one `E/` line, as today from Paused) |

Specific changes:
1. `_pause()`: `_alr.sideline(true)`, then `_setState(PAUSED)`. `_resume()`: `_alr.sideline(false)`, then `_setState(PLAYING)`. No recorder call.
2. `onEndHalfConfirmed()`: drop the `running` flag and both `_rec.stop()` calls. The last-regulation branch calls `_clock.stop(); _setLapFields(); m = _met.read(); _stats.endPeriod(...); _freezeElapsed(m); _enterSummary(FINISHED)`, so the lap values are set while the timer still runs. `_endToFullTime()` loses its parameter.
3. `_nextPeriod()`: remove `_rec.start()`. `addLap()` is called with the timer running.
4. New private `_enterSummary(reason)`: sets `_endReason = reason`, `_locked = false`, calls `_track(SUMMARY)` (stops both stopwatches at this instant), `_refreshLive()` (final lap and session values while the timer still runs), `_rec.stop()`, then `_setState(SUMMARY)`. Used by every Summary entry: `onStopTapped`, the last-regulation End half, `onFullTimeEndMatch`, `onEndMatchConfirmed` (Halftime), `onEndShootoutConfirmed` (after `_pushKnockoutFields()`).
5. `onResumeChosen()`: add `_rec.start()` before `_setState` in the ENDED_AT_HALFTIME branch (after the optional `_pushSessionFields()`) and in the ENDED_AT_SHOOTOUT branch. STOPPED and FINISHED keep their single `_rec.start()`.
6. `ActivityRecording.Session.stop()` and `start()` are called only at these points: `start()` at kickoff and Resume, `stop()` at Summary entry and in `onAppExit()`.

Lap timer time: lap k is opened at kickoff k and closed by `addLap()` at kickoff k+1 (or by `save()`), so its FIT `total_timer_time` now covers Period k plus the Break after it (or up to Summary entry for the last lap, plus any time after a Resume). Its `total_elapsed_time` is unchanged. The FIT session `total_timer_time` covers kickoff to Summary entry plus Resume stretches, so it is close to `total_elapsed_time` minus time spent in Summary and the Save menu. Lap timer time is therefore no longer Playing Time; fields 10 to 13 carry it.

GPS (unchanged rule, now stated): `_gpsEnable()` at kickoff and at every next kickoff; `_gpsDisable()` at End half into Halftime and into FULL_TIME; no GPS call at Sideline switches; on in Summary(STOPPED/FINISHED) and the Save menu until Save or Discard; Resume(FINISHED) re-enables it after FULL_TIME as today.

#### 2. Playing Time and Sideline time in the core

**File**: `source/core/PeriodStatsAccumulator.mc`

**Functions**: `initialize`, new `setPhase`, new `onPitch`, `beginPeriod`, `current`, `endPeriod`, `build`

Specific changes:
1. `initialize(time as TimeSource)`: creates `_pitch` and `_side`, two `MatchClock` instances (no new class, so no new global), plus the on-pitch odometer `_distAcc as Float = 0.0` and `_distFrom as Float?`. The accumulator is already created once per Match (`_resetMatch` builds a new one), so the stopwatches are Match-wide.
2. `setPhase(onPitch as Boolean, sideline as Boolean, m as MetricsSnapshot)`: idempotent. On a rising On pitch edge: `_pitch.start()`, `_distFrom = m.distanceM`. On a falling edge: add `m.distanceM - _distFrom` to `_distAcc` when both are non-null, clear `_distFrom`, `_pitch.stop()`. `sideline ? _side.start() : _side.stop()`.
3. `_pitchDist(m)` (private): `_distAcc` plus the live segment `m.distanceM - _distFrom` while On pitch (0 when either is null).
4. `beginPeriod(n, m)`: baselines `_basePlay = _pitch.valueMs()`, `_baseSide = _side.valueMs()`, `_baseDist = _pitchDist(m)` instead of `m.timerTimeMs` and `m.distanceM`. Signature unchanged.
5. `build(m, clockMs)`: `played = clamp(_pitch.valueMs() - _basePlay, 0, clock)` (today's formula with the pitch stopwatch in place of `timerTimeMs`); `sidelineMs = max(0, _side.valueMs() - _baseSide)`; `distanceM = (m.distanceM != null) ? _pitchDist(m) - _baseDist : null`, still only when `played > 0`. HR and speed are unchanged: `sample(m, onPitch)` still gates on `state == PLAYING`.
6. `reopen()` keeps the baselines, as today, so a Resume(FINISHED) continues the same Period's Playing Time and Sideline time.

**File**: `source/core/PeriodStats.mc`

1. Add `var sidelineMs as Number = 0;` and change the `playingMs` comment to "time On pitch in this Period".

**File**: `source/core/MatchController.mc`

**Functions**: `initialize`, `_setState`, new `_track`, `tick`, `_resetMatch`, new `periodSidelineMs`, new `totalSidelineMs`, `_setLapFields`, new `_refreshLive`

1. `new PeriodStatsAccumulator(_time)` in `initialize` and `_resetMatch`.
2. `_track(s)`: when `(s == PLAYING) != _stats.onPitch()` read `m = _met.read()` (only on an On pitch edge), then `_stats.setPhase(s == PLAYING, s == PAUSED, m)` (a cached snapshot is passed when there is no edge). Called first in `_setState(s)` and in `_enterSummary`. Because every state change goes through `_setState`, the stopwatches follow the state exactly. `onAppExit` resets the Match before setting `_state`, so the old accumulator is dropped.
3. `periodSidelineMs()` (open Period) and `totalSidelineMs()` (sum of `periodStats()[k].sidelineMs`) mirror `periodPlayingMs()` and `totalPlayingMs()`. They feed the live refresh and the watch screens: `SummaryView` reads `totalSidelineMs()` for the totals row and `periodStats()[k].sidelineMs` for the Period pages, so the total always equals the sum of the pages, as for Playing Time; `HalftimeView` reads the last `periodStats()` record. No other read-model addition is needed: in Summary(STOPPED) `periodStats()` already holds the live open Period, and `_enterSummary` stops both stopwatches, so the Summary values are frozen at Summary entry and continue after a Resume.
4. `MetricsSnapshot.timerTimeMs` decision: no code in `source/` reads it after the fix. The field and its copy in `ActivityMetrics.read()` stay, because `FakesTest`, `ActivityMetricsTest` and `MatchControllerP17Test` use it and it costs one assignment per tick. The `Ports.mc` comment says it is not used for Playing Time. A smoke grep in the test plan checks that `source/core` and `source/ui` do not read it.
5. Unchanged: `MatchClock` usage for the Match Clock, `stoppageMs()`, `halftimeMs()`, the end-of-half alert in `tick()`, `summaryElapsedMs()`.

Equivalence argument: today the Session timer runs exactly while the state is PLAYING (started at kickoff, Resume and next kickoff, stopped at pause, End half from Playing, and never running in any other state). The pitch stopwatch runs exactly while the state is PLAYING, with the same `TimeSource` instants, and `beginPeriod` takes its baseline at the same point in `_startMatch` / `_nextPeriod` (the old `_rec.start()` and the new `_track(PLAYING)` happen in the same call, at the same `nowMs`). So `played` is identical for every trace in the fakes. On the device the two clocks are `System.getTimer()` and `Activity.Info.timerTime`; they can differ by the start/stop call latency (milliseconds), which can change a displayed second.

Distance: today's per-Period distance on the device is `elapsedDistance(end) - elapsedDistance(begin)`, and `elapsedDistance` stops with the timer. With the timer running on the Sideline, the raw value would include walking off the pitch, so the on-pitch odometer keeps today's value. Summary totals (Elapsed, distance, HR, max speed, calories) stay the Session values from `snapshot()`, which now cover the whole Match (O2, approved). Per-Period Playing Time, distance, HR and max speed stay On pitch only.

#### 3. New FIT developer fields

**File**: `source/core/FitSchema.mc`

| Id | Name | Message | Type | Units | Value |
|---|---|---|---|---|---|
| 10 | `playing_time` | lap | uint16 | s | `secU16(periodStats()[k].playingMs)` of the lap's Period |
| 11 | `sideline_time` | lap | uint16 | s | `secU16(periodStats()[k].sidelineMs)` |
| 12 | `total_playing_time` | session | uint16 | s | `secU16(totalPlayingMs())` |
| 13 | `total_sideline_time` | session | uint16 | s | `secU16(totalSidelineMs())` |

1. Constants `FIELD_PLAYING_TIME = 10`, `FIELD_SIDELINE_TIME = 11`, `FIELD_TOTAL_PLAYING_TIME = 12`, `FIELD_TOTAL_SIDELINE_TIME = 13`, `FIELD_COUNT = 14`, the four names, and the four entries appended to `NAMES`, `TYPES` (`TYPE_UINT16`), `MESGS` (lap, lap, session, session) and `UNITS` (`UNITS_SECONDS`). Ids 0 to 9 are untouched; no id is reused.
2. `inSpec(id, score, knockout)`: ids 10 to 13 always true. The `id >= FIELD_PLAYING_TIME` test comes before the knockout test.
3. `secU16(ms)`: `min(65535, ms / 1000)`, 0 for `ms <= 0`. `stoppageSec(ms)` returns `secU16(ms)`, so its values and tests are unchanged. uint16 seconds hold 18 h, far above a Match; the unit matches `stoppage_time`.
4. Distinct names for lap and session fields keep FIT_Check and Match_Report lookups by name unambiguous.
5. Field budget: at most 14 fields (score and Knockout on), 4 lap fields (7 bytes) and 10 session fields (14 bytes). Developers report a 16-field limit per app and 256 bytes per message ([CIQ forum: FitContributor field limit](https://forums.garmin.com/developer/connect-iq/f/discussion/353373/fitcontributor-field-limit), [CIQ forum: 256 bytes per message](https://forums.garmin.com/developer/connect-iq/f/discussion/3601/fitcontributor-data_type_string-char-limits/24695)). D6 checks a 14-field Session on the device.

**File**: `source/core/Ports.mc`

**Classes**: `RecorderPort`, `AlertPort`, `MetricsSnapshot`

1. `RecorderPort.refreshLive(period, stoppageSec, lapPlaySec, lapSideSec, totalPlaySec, totalSideSec)`: no-op base, documented as "keep the open lap's and the session's values current; not a lap boundary". `TourRecorder` inherits it.
2. `AlertPort.sideline(on as Boolean)`: no-op base.
3. `MetricsSnapshot.timerTimeMs` comment: diagnostic only.
4. `RecorderPort.create` comment: the sport pair and the always-created time fields.

**File**: `source/core/MatchController.mc`

1. `_refreshLive()`: when `_inSession()`, calls `_rec.refreshLive(_period, FitSchema.stoppageSec(stoppageMs()), secU16(periodPlayingMs()), secU16(periodSidelineMs()), secU16(totalPlayingMs()), secU16(totalSidelineMs()))`. Called in `tick()` after the alert check, at the end of `_setState` while in a Session, in `_enterSummary` before `stop()`, and inside `_setLapFields()` after `setLapFields`, so `_nextPeriod`, `onSaveChosen` and `onAppExit` push final values right before `addLap()` / `save()`. One `periodStats()` pass serves the four time values.
2. In Halftime the open lap is lap k and `periodStats()` returns Period k's closed record, so the lap values stay at Period k's final values through the Break. After the next kickoff they restart at (k+1, 0, 0, 0).

**File**: `source/platform/SessionRecorder.mc`

**Functions**: `create`, new `refreshLive`, `setLapFields`, `_release`, new `_setIfChanged`, `_logDebug`

1. **Sport pair**: class constants `SPORT = Activity.SPORT_TRAINING`, `SUB_SPORT = Activity.SUB_SPORT_CARDIO_TRAINING`; `:name => "Soccer"` stays.
2. **Value cache**: `_last as Array<Number?>` of size `FIELD_COUNT`, cleared in `_release`. `refreshLive` writes each value with `_setIfChanged`; `setLapFields`, `setSessionFields` and `setKnockoutFields` keep calling `setData` every time and update the cache.
3. **Stale Session retry**: if `create` fails after `createSession` returned a Session (null field or throw), `_abandon()` as today and try once more; return false only if the second attempt fails.
4. **Release logging**: `_logDebug(count)` builds "created, N fields" inside the `(:debug)` body.

**File**: `resources/fit/fitContributions.xml`

1. Strings `FitPlayingTimeLabel` "Playing time" and `FitSidelineTimeLabel` "Sideline time" (shared by the lap and session fields); `FitUnitSeconds` reused.
2. `fitField` 10 and 11 with `displayInActivityLaps="true"`, 12 and 13 with `displayInActivitySummary="true"`, `precision="0"`, `sortOrder` = id. Header comment updated (lap ids 0, 1, 10, 11; session ids 2 to 9, 12, 13).

**File**: `docs/fit-schema.md`

1. Rows 10 to 13 in the field and label tables; "Written: live while the Session timer runs, and before each `addLap()` and `save()`" for the lap fields (also for `period` and `stoppage_time`).
2. New "Timer time" section: the Session timer runs from kickoff to Summary, so lap and session timer time include the Sideline and the Breaks; Playing Time is `playing_time` / `total_playing_time`. Files without fields 10 to 13 (before this fix) have Playing Time = timer time.
3. Sport section: Sessions are created as Training / Cardio Training on watches with no soccer profile; the old Soccer note in "Rules" changes.
4. Device note on the last lap's `stoppage_time` after Summary(STOPPED) (Root cause 4).

#### 4. FIT_Check and Match_Report

**File**: `tools/fit-check/check.mjs`

1. `SCHEMA` gets the four fields (min 0, max 65535) and `SCHEMA_TYPES` / `SCHEMA_UNITS` their uint16 / "s".
2. **Sport**: PASS for `soccer` or `training` / `cardioTraining`; FAIL for `running` and anything else. New FAIL when any lap has `lapTrigger: "distance"`.
3. **Time fields**: if none of ids 10 to 13 is described, INFO "no Playing Time fields (file from before this fix); Playing Time = timer time". If some but not all four are described, FAIL. If all four: every lap has `playing_time` and `sideline_time` in range, and `playing_time + sideline_time <= round(lap totalElapsedTime) + 1`; the session totals equal the lap sums within `laps.length` seconds (per-lap truncation); and `session totalTimerTime >= total_playing_time + total_sideline_time - 1` (the timer covered all On pitch and Sideline time).
4. **Timer events**: the existing check (at least one start and one stop) stays for every file. For files with the time fields: FAIL if the number of starts differs from the number of stops, FAIL on any timer stop with `timerTrigger: "auto"`, and INFO "`<starts>` start (kickoff + `<starts - 1>` Resume)". For older files the INFO lists stops as pauses, as today.
5. **Records and positions**: the position share is computed over the Period windows `[lap start, lap start + playing_time + sideline_time]` when the time fields exist (GPS is off in the Breaks, which now have records), and over all records otherwise. The mean-interval check skips gaps at timer stops as today.
6. **Self-test**: `encodeSynthetic` gets an option to write fields 10 to 13 and to run the timer through the break. New cases: new-field file passes; older file passes with the INFO; three of four fields fails; `totalTimerTime` below Playing plus Sideline fails; Cardio sport passes; running fails; a distance lap fails; an auto stop fails.

**File**: `tools/match-report/report.mjs`

1. `buildModel`: lap `play = d.playing_time ?? l.totalTimerTime`, lap `sideline = d.sideline_time ?? null`; session `play = sDev.total_playing_time ?? totalTimerTime`, `sideline = sDev.total_sideline_time ?? null`.
2. "Playing time" stat card and per-Period row use `play`. A "Sideline" stat card and per-Period row are added only when the sideline value is present, so an older file renders exactly as today and `test/regulation.golden.html` stays byte-identical.
3. Timer markers stay; new files simply have fewer.
4. Self-test: a synthetic new-field file shows the field values (not timer time) for Playing time and shows the Sideline row; the golden comparison is unchanged.

#### 5. UI

**File**: `resources/strings/strings.xml`, `source/ui/PausedView.mc`

1. New string `Sideline` "Sideline". `PausedView` loads `Rez.Strings.Sideline` for the title. `SummaryView` reuses the same resource as the label of its two Sideline rows, so no `SumSideline` string is added. If the tour review shows the 8-character label is dropped on the Summary rows, a shorter `SumSideline` can be added later at no globals cost. The Break screen shows no label. `Paused` is removed once nothing references it. `Resume` stays. String resources are `Rez.Strings` resource ids, not globals, so they do not count toward the 253-globals limit (3.10).
2. Header comment: "Sideline" title; rows and quadrants unchanged.
3. `ClockLeft` loaded once in `initialize` (performance fix).

**File**: `source/platform/Alerts.mc`

1. `sideline(on)`: one pulse, 600 ms when going to the Sideline and 300 ms when going back On pitch. Distinct from the goal tick (150 ms), the unlock (100 ms) and the end-of-half alert (two 1 s pulses). Guarded by `System.getDeviceSettings().vibrateOn` and `Attention has :vibrate` like the other methods.

**File**: `source/ui/DataPageView.mc`

1. No layout change. It keeps reading `periodPlayingMs()`, which now comes from the pitch stopwatch with the same value.
2. `DataPageView` and `Renderer`: `ClockLeft` loaded once and passed to `Renderer.drawCountDownHint` / `countDownHintWidth`.

**Sideline additions (O3)**: the three screens below. Common rules: the icon is `:pause` (`Theme.pause`, already in `Theme.icon` and used by the Match Menu "Pause" item, so it reads as the former Paused state) drawn in `Theme.MUTED`, like the other secondary rows; the value is `Format.mmss(ms)` in `Theme.TEXT`, "--" (`Format.NO_VALUE`) only when there is no Period record; drawing goes through `Renderer.iconValue` with each view's existing font ladder, so a value steps down the ladder and then drops its label when the chord is too narrow (Req 6.9). Row geometry below is for the vivoactive3m (240x240 round, the only product in `manifest.xml`), with `Layout.GAP = 2`, `Layout.MARGIN = 4`, FONT_SMALL 22 px and FONT_XTINY 16 px.

**File**: `source/ui/SummaryView.mc`

1. **Label**: new private field `_lSide`, loaded once in `initialize` from `Rez.Strings.Sideline`. It is an instance member, not a global.
2. **Totals page**: a Sideline row right after Playing Time: `:pause`, `Theme.MUTED`, `Format.mmss(_controller.totalSidelineMs())`, label `_lSide`. `onLayout` asks for `[header, t, t, t, t, t, t, t]` (one more `ROW_H`), and `_drawTotals` gets one more entry in `syms`, `colors`, `values` and `labels` at index 1. Row order: header, Playing Time, Sideline, Elapsed, distance, HR, max speed, calories.
   - Budget: 30 + 7 × 24 + 7 × 2 = 212 px of 240, first row at y 14, last row ending at y 226. All 8 rows fit, so `_fitRows` drops nothing. Today the set is 186 px from y 27.
   - Effect on existing rows (values unchanged): the header band's chord goes from 143 px to 104 px, so the score pills shrink from `PILL_W` 56 px to 39 px each (still wide enough for a two-digit FONT_SMALL score), and the Shootout score line ("2-2 (4-3 pen)") steps further down `Renderer.SMALL_LADDER`. The calories row's chord goes from 143 px to 104 px; HR and max speed rows keep at least 170 px.
   - Fallback if the tour review finds the Shootout header or the pills unreadable: drop the separate row and draw Sideline as a second icon + value group in the Playing Time row (no label), which keeps today's row set exactly.
3. **Period pages**: a Sideline row for that Period after the Playing Time comparison bar: `:pause`, `Theme.MUTED`, `Format.mmss(s.sidelineMs)`, label `_lSide`, no comparison bar. `onLayout` asks for `[SMALL, XTINY, t, BAR_H + 4, t, t, BAR_H + 4, t, t]`; `_drawPeriod` draws Sideline at `rows[4]` and shifts distance, its bar, HR and max speed to `rows[5..8]` with the same `n > i` guards. The row goes after the bar, not between Playing Time and its bar, so each bar stays directly under the value it compares.
   - Budget: 22 + 16 + 24 + 10 + 24 + 24 + 10 + 24 + 24 + 8 × 2 = 194 px of 240, first row at y 23, max speed ending at y 217. All 9 rows fit, so `_fitRows` drops nothing and HR and max speed stay. On a shorter screen `_fitRows` would drop max speed first, then HR, then the distance bar, before Sideline; with the vivoactive3m as the only product this does not happen.
   - Effect on existing rows (values unchanged): the max speed row's chord goes from 163 px to 133 px, so "25.9 km/h" + "Max" may step to FONT_XTINY or drop the "Max" label; the HR row goes from 202 px to 185 px; the title band from 163 px to 133 px.
   - Rejected alternative: Sideline next to Playing Time in the Playing Time row (two groups without labels). It saves the row but leaves both values unlabelled, and the extra row fits. It is the fallback if the tour review shows the max speed row unreadable.
4. Header comment: the totals list gains "pause / Sideline" after "play / Playing Time", the Period page list gains the Sideline row after the Playing Time bar, and the Sources paragraph names `totalSidelineMs()` and `periodStats()[k].sidelineMs`.

**File**: `source/ui/HalftimeView.mc`

1. **Placement**: the completed Period's Sideline time goes on a second line under the Playing Time column, on today's avg HR row (`_hrY`, 168 on 240). That row becomes two columns aligned with the row above: left heart + avg HR + "avg" (under distance), right `:pause` + Sideline (under Playing Time). Column width `colW2 = Renderer.chord(dc, _hrY - 11, _hrY + 11) / 2` (100 px on 240), centres `cx ± colW2 / 2`, `maxW = colW2 - 4`, `STAT_LADDER`. The Sideline value has no label, like the Playing Time column; HR keeps its value, colour and "avg" label (about 90 px, inside the 96 px column; `iconValue` drops "avg" first if not).
2. **Hint priority**: the whole row is drawn only when `last != null && _hrY + 11 <= _hintY - hintFh / 2`, today's HR condition (179 ≤ 190 on 240), so the hint keeps its priority and the two columns are dropped together. Within the row, the HR column is drawn only when `last.avgHr != null` (as today), and the Sideline column whenever the row is drawn ("0:00" for a Period with no Sideline). The Sideline column does not re-centre when HR is missing, so it always sits under Playing Time.
3. **Value**: `Format.mmss(last.sidelineMs)`, built next to `played`. The record is closed in a Break, so the value is constant for the whole Break.
4. **Scope**: HALF TIME, EXTRA TIME (ET Break) and ET HALF TIME. The FULL TIME Break (`BREAK_FULL_TIME`) draws no Period stats today and stays unchanged.
5. **Rejected alternatives**: a third column on the distance / Playing Time row would cut each column from 111 px to 74 px (`maxW` 70), which forces "3.21 km" and the Playing Time down `STAT_LADDER` and may not fit even at FONT_XTINY; a separate row has no room, because the stats row ends at y 153 and the HR row starts at y 157.
6. Header comment: the HR line becomes "heart + average HR | pause + Sideline time of the completed Period (y 168)", and the hint-priority sentence covers the whole row.

**Tour**: `source/ui/Tour.mc` stays unchanged. Its first half has two Sideline stretches (steps 5 to 7 and 12 to 15), so Period 1 is expected to show a non-zero Sideline time and the other Periods "0:00". The tour shots of these screens must be reviewed after the change: `halftime`, `et-break`, `et-halftime`, `summary-pens`, `summary-later`, `summary-page1` to `summary-page4`, plus `paused-countdown` and `paused` for the "Sideline" title. The review checks that no value is clipped at the circle edge, the Shootout header and pills (fallback in SummaryView item 2), the max speed row on the Period pages (fallback in item 3), and that the shown Sideline values match the tour's Sideline stretches.

#### 6. Input and view-stack hardening (unchanged from the audit)

**File**: `source/core/InputPolicy.mc`: new pure `consumesUnmapped(state)`: true for every Match state, false for PRE_MATCH.

**File**: `source/ui/InputDelegates.mc`: `onKey`'s final `return false` and `_menuOrUnlock` with no menu callback return `InputPolicy.consumesUnmapped(_controller.getState())`. `PausedEndHalf.isPending()` and `EndShootoutConfirmDelegate.isPending()`: public static, true while `_pending != null`. `onPress` / `onRelease` stay unhandled.

**File**: `source/ui/Toast.mc`: `onTimeout` returns without popping when `_timer == null`. `halfTimeIfDue` returns before updating `_seenAlerts` while `PausedEndHalf.isPending()`; `decidedIfDue` does the same with `EndShootoutConfirmDelegate.isPending()`.

#### 7. Test fakes

**File**: `test/Fakes.mc`

1. `FakeAlerts`: `sidelineOnCount`, `sidelineOffCount`.
2. `FakeRecorder.refreshLive`: stores `livePeriod`, `liveStopSec`, `liveLapPlaySec`, `liveLapSideSec`, `liveTotalPlaySec`, `liveTotalSideSec` and `refreshCount`; not appended to `calls`, so every existing call-log assertion that does not involve `start` / `stop` stays valid. `addLap` and `save` also append `[liveLapPlaySec, liveLapSideSec]` to a new `closedLapTimes`; `closedLaps` stays `[period, stoppageSec]`.
3. H-latch device model (test only): `deviceLaps` takes the lap values from `setLapFields` / `refreshLive` only while `started`; `addLap`, `save` and `externalLapClose()` (device auto-lap or firmware save) append the taken values.
4. The Session timer accounting (`timerMs()`) is unchanged; it now runs for the whole Match because the controller no longer stops it.

**Constraints**: no new class or module in `source/`; new FitSchema constants, functions and resource strings are not globals; the test build gains one module per new test file (two). The release build's global count is checked before and after with the `scripts/build.sh` output. `source/core` changes use only ports and `MatchClock`. Tour code is untouched; the tour build inherits the no-op port methods and its `TourRecorder` timer simply runs longer. The Sideline additions add one private field to `SummaryView`, local variables in `HalftimeView` and reuse the `Sideline` string, so they add no global.

### On-device checks

Use the release build on the vivoactive 3 Music. Create `GARMIN/APPS/LOGS/FUTBOL.TXT` first so log lines are kept. Read each FIT file with `tools/fit-check`.

- **D1 Quiet Halftime.** Kickoff, play 2 min, End half, then 15 min in Halftime with no input and the app open. Expected: the app is still in the foreground at 15 min; no timer event in the FIT file during the break; the next kickoff works.
- **D2 Quiet Sideline.** Kickoff, one press to the Sideline (one 600 ms buzz), then 15 min with no input. Expected: the app is still in the foreground, the Match Clock and the end-of-half alert behave as today, one press back On pitch gives one 300 ms buzz, and the FIT file has no timer stop at either switch.
- **D3 Summary close (informational).** Reach Summary and leave the watch for 15 min. If the device closes the app, the activity must be saved and the next launch must open PreMatch.
- **D4 Relaunch.** After D3 (or a forced close), relaunch at once and 30 s later. Record any refusal or delay.
- **D5 Sport probe.** Temporary builds with (7, 0) soccer as control and (10, 26) Cardio. Record 5 min outdoors with a walk over 1 km and one Sideline switch each. Expected for Cardio: a non-running sport message, GPS positions in the records, distance and speed present, no `lap_trigger: distance` lap, no recoveryHr event, no timer stop with `timerTrigger: auto`. If Cardio drops GPS or distance, see O1.
- **D6 Fields.** Half Length 2 min, score on, Knockout on: half 1 with a Sideline stretch, half 2 ended from the Sideline, Extra time, a shootout with a few kicks, Save. Every lap carries `period`, `stoppage_time`, `playing_time` and `sideline_time`; the session carries all session fields including `total_playing_time`, `total_sideline_time`, `pen_home`, `pen_away`; the 14-field Session was created without "Can't start"; the values match the Summary screen, including each lap's `sideline_time` against the Sideline row of its Period page and `total_sideline_time` against the totals Sideline row (within 1 s, from `secU16` truncation); the Halftime screen showed half 1's Sideline time.
- **D7 Timer coverage.** In D6's file, session `total_timer_time` ≈ elapsed time from kickoff to Summary entry (within 2 s), lap 1 `total_timer_time` ≈ lap 1 `total_elapsed_time`, and `total_playing_time` equals the Summary Playing Time.
- **D8 Input.** Hold, swipe right, button and palm contact on FULL TIME, Summary, the Sideline with the Match Menu open, Shootout, and Playing; the app must never leave.
- **D9 Battery.** Note the battery level at kickoff and at Save for a full 2 × 45 min Match with a 15 min Halftime, and compare with a previous Futbol match. GPS use does not change (GPS was already on while Paused and is off in Breaks as before). The running timer adds records during Breaks and the Sideline (Smart Recording, every few seconds; about 250 records and a few KB per 15 min break), so the expected difference is small.

## Testing Strategy

### Validation Approach

The testing strategy follows a two-phase approach: first, surface counterexamples that demonstrate the bug on unfixed code, then verify the fix works correctly and preserves existing behavior. Core rules are tested with Run No Evil tests and the fakes in `test/Fakes.mc` (`FakeTime`, `FakeRecorder` with the H-latch model, `FakeMetrics`, `FakeGps`, `FakeAlerts`, `MemoryStore`). Device behaviour is validated by D1 to D9 and `tools/fit-check` on real FIT files. All tests run with `scripts/build.sh run-tests-batched`; the FIT tools run with `node tools/fit-check/check.mjs --self-test` and `node tools/match-report/report.mjs --self-test`.

### Exploratory Bug Condition Checking

**Goal**: Surface counterexamples that demonstrate the bug BEFORE implementing the fix. Confirm or refute the root cause analysis. If we refute, we will need to re-hypothesize.

**Test Plan**: Drive `MatchController` with the fakes through Sideline, Break and lap scenarios, asserting the fixed behaviour through observables that exist today (FakeRecorder `started` and `calls`) or through new fake fields, which compile against the unfixed controller because they only extend the fakes. Run on the UNFIXED code to observe failures. The two device FIT files are the device-side counterexamples (already decoded).

**Test Cases**:
1. **Timer stopped on the Sideline**: kickoff, button, 600 ticks; assert `rec.started` (will fail on unfixed code: stopped at the press).
2. **Timer stopped in Halftime**: End half, 900 ticks; assert `rec.started` and `rec.count("stop") == 0` (will fail on unfixed code).
3. **No Sideline cue**: kickoff, button; assert `alr.sidelineOnCount == 1` (will fail on unfixed code: no call).
4. **Session-end lap without values (H-latch)**: kickoff, 600 ticks, button, 60 ticks, `onAppExit()`; assert `deviceLaps[0][0] == 1` (will fail on unfixed code: null, as on the watch).
5. **Device auto-lap in Period 1**: kickoff, 300 ticks, `externalLapClose()`; assert the recorded period is 1 (will fail on unfixed code: null, as Match 1 lap 0).
6. **No time fields**: after kickoff, assert `rec.createdFields` leads to ids 10 to 13 being created (`FitSchema.inSpec(10, false, false)`), and that `liveLapPlaySec` is set after a tick (will fail on unfixed code).
7. **Hold on FULL TIME (simulator)**: reach FULL TIME, close the decision menu, touch-and-hold; observe the delegate's return value in a debug build (may show no visible effect in the simulator).
8. **FIT evidence**: sport `running` and empty lap developer fields in both 2026-11-01 files (confirmed).

**Expected Counterexamples**:
- `stop()` at every Sideline switch and End half, `start()` at every resume and kickoff, and a stopped fake timer in every Break.
- Lap values unset, or stale, when a lap closes while the timer is stopped.
- Possible causes: `_pause` and End half stop the Session timer, lap values written only at boundaries while stopped, firmware profile mapping.

### Fix Checking

**Goal**: Verify that for all inputs where the bug condition holds, the fixed function produces the expected behavior.

**Pseudocode:**
```
FOR ALL X WHERE isBugCondition(X) DO
  result := run_fixed(X)
  ASSERT C_timer(X)  IMPLIES timerRunsKickoffToSummary(result) AND startStopOnlyAtSummaryResumeExit(result)
  ASSERT C_cue(X)    IMPLIES oneSidelineBuzzPerSwitch(result)
  ASSERT C_time(X)   IMPLIES timeFieldsEqualAppTimes(result)
  ASSERT C_lap(X)    IMPLIES liveLapEqualsOpenLap(result) AND everyDeviceLapHasPeriod(result)
  ASSERT C_input(X)  IMPLIES allInMatchInputsConsumed(result)
  ASSERT C_view(X)   IMPLIES exactlyOneTopLevelMatchView(result)
  ASSERT C_sport(X)  IMPLIES deviceFitHasChosenPairAndOnlyPeriodLaps(result)   // D5, D6
END FOR
```

### Preservation Checking

**Goal**: Verify that for all inputs where the bug condition does NOT hold, the fixed function produces the same result as the original function.

**Pseudocode:**
```
FOR ALL X WHERE NOT isBugCondition(X) DO
  ASSERT run_original(X).states            = run_fixed(X).states
  ASSERT legacyPlaying(X)                  = run_fixed(X).playingMs      // per Period and total
  ASSERT withoutStartStop(run_original(X).rec.calls) = withoutStartStop(run_fixed(X).rec.calls)
  ASSERT run_original(X).closedLaps        = run_fixed(X).closedLaps
  ASSERT run_original(X).alerts[endOfHalf, goalTick, shootoutDecided] = run_fixed(X).alerts[...]
  ASSERT run_original(X).gps               = run_fixed(X).gps
  ASSERT run_original(X).clock, stoppage, halftimeMs, summaryElapsedMs = run_fixed(X).(same)
END FOR
```

**Testing Approach**: Property-based testing is recommended for preservation checking because:
- It generates many test cases automatically across the input domain
- It catches edge cases that manual unit tests might miss
- It provides strong guarantees that behavior is unchanged for all non-buggy inputs

**Test Plan**: The existing property tests already hold independent reference models of today's behaviour (`MatchControllerP4Test` models Playing Time as time in Playing; `MatchControllerKnockoutOffPreservationTest` models the call log). Those that do not mention the Session timer pass unchanged. The ones that do are updated to the new timer rule only. A new legacy-reference property proves the Playing Time equivalence.

**Test Cases**:
1. **Playing Time equivalence (Property 9)**: new `test/MatchControllerPlayingTimeEquivalencePropertyTest.mc`. Random traces with Sideline switches, End half from either state, Extra time, Shootout, every Summary entry and Resume, Save, Discard and exit, Knockout on or off. A test-only `LegacyTimer` stopwatch on the same `FakeTime` is started and stopped at today's `start()` / `stop()` points (kickoff, resume, next kickoff, Resume STOPPED/FINISHED; pause, End half from Playing, Save, Discard, exit) and keeps per-Period baselines. After every step `periodPlayingMs()`, `totalPlayingMs()` and every `periodStats()[k].playingMs` equal the legacy values. A second variant changes `FakeMetrics.distanceM` only while the legacy timer runs and checks per-Period distance against `d(end) - d(begin)`.
2. **Playing Time model**: `MatchControllerP4Test` passes unchanged (its model is time in Playing, independent of the recorder).
3. **Recorder call log without start/stop**: `MatchControllerKnockoutOffPreservationTest`'s model drops start/stop at pause, resume and next kickoff and adds them at Summary entry and Resume; every other call and argument stays.
4. **Alerts and input mapping**: `endOfHalf`, `goalTick`, `shootoutDecided` counts unchanged; `InputPolicy` results unchanged; `consumesUnmapped` false only in PRE_MATCH.

### Tests that must change (3.9)

Each change is limited to the Session timer rule (timer runs from kickoff to Summary, `stop()` at Summary entry, `start()` at Resume) or to Playing Time no longer coming from the recorder timer. Expected values for Playing Time, the clock, laps and fields stay as they are.

| File | Test(s) | Today's assertion | New assertion |
|---|---|---|---|
| `MatchControllerP2Test.mc` | Property 2, whole file | `rec.started == (state == PLAYING)`; one start/stop per Playing↔Paused and Halftime→Playing | Rewritten as Property 1: `rec.started` iff a Session exists and state ∉ {SUMMARY, SAVE_MENU}; per-step start/stop deltas from the new table; no start/stop between kickoff and the first Summary entry |
| `MatchControllerLifecycleTest.mc` | `matchControllerPauseResumeByButton`, `matchControllerResumeTap` | stop/start per press; timer frozen while Paused; timer 30000 | no start/stop after kickoff; `rec.started` in Paused; timer = 90000; sideline buzz counts |
| `MatchControllerFlowTest.mc` | `matchControllerEndHalfToHalftimeThenNextPeriod` | calls `["setLapFields","stop"]`, then `["setLapFields","addLap","start"]`; `!rec.started` in Halftime; `recCallsAtDisable == 5`; `calls.size() == 5` | `["setLapFields"]`, then `["setLapFields","addLap"]`; started in Halftime; 4; 4 |
| `MatchControllerFlowTest.mc` | `matchControllerEndHalfLastToSummary` | `["stop","setLapFields"]` | `["setLapFields","stop"]` |
| `MatchControllerEdgeCaseTest.mc` | `matchControllerEdgePausedTapsWhileLocked` | button from Paused while locked gives `["start"]` | gives `[]` |
| `MatchControllerEdgeCaseTest.mc` | `matchControllerEdgeAppExitInHalftimeSavesOneLap` | "Halftime added recorded time": `timerMs()` unchanged over Halftime | `timerMs()` grows by the Halftime time until the exit `stop()`; comment updated |
| `MatchControllerElapsedPropertyTest.mc` | expected call-log model (`endHalf`, `kickoffNext`, `step`, Summary entries) | `stop` at pause / End half from Playing, `start` at resume / next kickoff | no start/stop at those points; `stop` at each Summary entry, `start` at each Resume |
| `MatchControllerKnockoutOffPreservationTest.mc` | reference model `button`, `resumeTap`, End half, Stop, End match, Resume | same as today's controller | model updated to the new timer rule; rest of the model unchanged |
| `MatchControllerBreakInvariantPropertyTest.mc` | `check`: "Session timer running" fails in a Break | `!rec.started` in Breaks | `rec.started` in Breaks and no start/stop call during the Break |
| `MatchControllerEndHalfOutcomePropertyTest.mc` | FULL_TIME outcome | `!rec.started` in FULL_TIME | `rec.started` in FULL_TIME |
| `MatchControllerFullTimeTest.mc` | `knockoutOnFullMatchToShootout` | `!rec.started` in FULL_TIME and SHOOTOUT | `rec.started` in both |
| `MatchControllerShootoutTest.mc` | `kicksDecidedAndUndo` (`"GPS/timer on"`) | `!rec.started` in SHOOTOUT | `rec.started` in SHOOTOUT (GPS still off) |
| `MatchControllerEndMatchTest.mc` | `endMatchAfterOnePeriodSavesOneLap` (`"recorder calls on End Match"`), `resumeAfterEndMatchReturnsToHalftime` (`"recorder touched on Resume"`) | no recorder call on End Match; no call and `!started` after Resume to Halftime | exactly `["stop"]` on End Match; exactly `["start"]` and `started` after Resume to Halftime |
| `MatchControllerEndPathsPropertyTest.mc` | Resume after ENDED_AT_HALFTIME / ENDED_AT_SHOOTOUT (`"port calls on Resume"`) | no recorder or GPS call | exactly one recorder call (`start`) and no GPS call |
| `MatchControllerP8Test.mc` | `endMatchAndResume` | `!rec.started` and no new `start` after Resume to Halftime | `rec.started` and exactly one new `start` |
| `MatchControllerLapsPropertyTest.mc` | `checkStats` | sum of `playingMs` == `rec.timerMs()` | sum of `playingMs` == legacy-reference Playing Time (or the P4-style model); `rec.timerMs()` ≥ the sum |
| `PeriodStatsPropertyTest.mc` | whole file | Playing Time and distance from `m.timerTimeMs` / `m.distanceM` baselines | drives `setPhase(onPitch, sideline, m)` on a `FakeTime`; the same properties (bounded by clock, null rules, reopen) on the pitch stopwatch and odometer; adds `sidelineMs` |
| `PeriodStatsSanityTest.mc` | `snap(timerMs, ...)` examples | Playing Time from `timerTimeMs` | same expected values, produced by `setPhase` and `FakeTime` |
| `FitSchemaTest.mc` | count, tables, `inSpec` table | `FIELD_COUNT == 10`, table sizes 10, `inSpec` over ids −1..10 | 14, sizes 14, ids 10..13 always true, `inSpec` over −1..14; new rows for names, types, mesgs, units |

Tests checked and not affected: `MatchControllerP1Test` (recorder calls compared only for rejected intents), `MatchControllerP4Test`, `MatchControllerP7Test` (laps), `MatchControllerP9Test` (`started` after kickoff still true), `MatchControllerP14Test`, `MatchControllerP16Test`, `MatchControllerP17Test` and `InputPolicyP22Test` / `InputPolicyPausedQuadrantsPropertyTest` (compare two rigs driven alike), `MatchControllerKnockoutFieldsPropertyTest`, `MatchControllerScoreTest` (distance set while Playing; compares rigs), `MatchControllerSummaryElapsedTest`, `FakesTest`, `ActivityMetricsTest`, `MatchControllerLifecycleTest.matchControllerStopTapThenButton` (the call list stays `["create","setSessionFields","start","stop"]`: no stop at the press, one at Stop).

### Unit Tests

- `_pause` / `_resume` call `sideline(true)` / `sideline(false)` once; Resume from the Save menu, next kickoff, End half, Stop and Save never call it; the half prompt's Pause does.
- Each Summary entry makes exactly one `stop()`; each Resume exactly one `start()`; `_nextPeriod` makes no `start()`.
- Sideline time per Period: Sideline 30 s in Period 1 and 45 s in Period 2 give 30000 and 45000; Summary(STOPPED) from the Sideline stops the count.
- Live refresh values after kickoff (1, 0, 0, 0, 0, 0), in stoppage, in Halftime (frozen at Period k), after the next kickoff (k+1, 0, 0, 0, …), at Summary entry (before `stop()`), and no refresh after Save or Discard.
- `closedLapTimes` at `addLap` and `save` equal the Period's Playing Time and Sideline time in seconds.
- `FitSchema.secU16` and `stoppageSec` at 0, 999, 1000, 65535999, 65536000 and negative input.
- `InputPolicy.consumesUnmapped` per state.
- Sideline display values (Property 11, example): Sideline 30 s in Period 1 and 45 s in Period 2; in Halftime the last record's `sidelineMs` is 30000 (`Format.mmss` "0:30") on the first Break tick and after 600 more ticks; in Summary `periodStats()[0].sidelineMs == 30000`, `periodStats()[1].sidelineMs == 45000` and `totalSidelineMs() == 75000` ("1:15"); a Period with no Sideline gives 0 ("0:00"); Summary(STOPPED) entered from the Sideline freezes the value, and Resume(STOPPED) continues it.
- Layout budget (example, `LayoutSanityTest.mc`, pure core): with the vivoactive3m nominal heights, `Layout.rows(240, 240, true, …)` returns all 8 rows for the new totals set `[VA3M_SMALL + 8, 24 × 7]` and all 9 rows for the new Period set `[VA3M_SMALL, VA3M_XTINY, 24, 10, 24, 24, 10, 24, 24]`, so `_fitRows` drops nothing on the target watch.
- Smoke grep: no `timerTimeMs` read in `source/core` or `source/ui`; no `WatchUi` / `Graphics` import in `source/core`; `Rez.Strings.Paused` unused.

### Property-Based Tests

- Property 1 (rewritten `MatchControllerP2Test.mc`): random traces with every intent, failures and exits; start/stop only at kickoff, Summary entry, Resume and exit; `started` iff Session and not Summary/Save menu; GPS calls as today.
- Property 2 and 3 (new `test/MatchControllerSidelinePropertyTest.mc`): random Sideline switches across Periods and Resume paths; buzz counts equal the number of switches in each direction; `sidelineMs` per Period equals the model's PAUSED time; the live values and `closedLapTimes` equal `secU16` of the read model.
- Property 11 (same new file): on the same random traces, after every step `totalSidelineMs()` equals the sum of `periodStats()[k].sidelineMs` and the model's total PAUSED time; in every Break the last record's `sidelineMs` equals the model's PAUSED time of the Period just closed and does not change over the Break's ticks; at each Summary entry the per-Period and total values equal the model. These are exactly the values the three screens pass to `Format.mmss`.
- Property 4: random traces with random `externalLapClose()` events; after every tick and state change the live lap values equal the read model, and every `deviceLaps` entry has a non-null period.
- Property 9 (new `test/MatchControllerPlayingTimeEquivalencePropertyTest.mc`): legacy-reference equivalence as above.
- Property 8: random long traces (up to 120 min plus 60 kicks); port calls per tick ≤ 3, at most three live refreshes per state change, and structure sizes bounded.

### Integration Tests

- Simulator: a full Match with Sideline switches (one buzz each in the simulator's vibration log, "Sideline" title), Halftime, Extra time, Shootout and Save. The FIT file from the simulator passes `tools/fit-check` with one start and one stop, all four time fields, and `total_playing_time` equal to the Summary Playing Time.
- Simulator: in the same Match, the Halftime screen shows half 1's Sideline time under Playing Time, and the Summary totals and Period pages show Sideline values equal to the simulator FIT file's `total_sideline_time` and lap `sideline_time` (within 1 s).
- Tour: `scripts/build.sh tour` and review of the shots listed in Fix Implementation section 5 (Tour) for clipping, the Shootout header, the max speed row, and Sideline values matching the tour script.
- Simulator: holds, swipes and keys on every screen and overlay, including the banner race (alert during the End half Confirmation); the stack ends as `[Halftime]` and the app never exits during a Match.
- Tools: `check.mjs --self-test` and `report.mjs --self-test`, including the unchanged regulation golden HTML.
- Device: D1 to D9.

### Sources

Platform facts above come from the Garmin Connect IQ API documentation, the vivoactive 3 Music manual and the Garmin forums linked inline. Content was rephrased for compliance with licensing restrictions.

## Open Decisions

The design assumes the first option of each open item. O2 and O3 are resolved.

1. **O1 Sport pair.** Default: Cardio (`SPORT_TRAINING` / `SUB_SPORT_CARDIO_TRAINING`), final after D5. If Cardio drops GPS or distance, or writes Auto Pause stops, fall back to soccer (Run profile) and tell the player to turn off Auto Lap and Auto Pause in the watch's Run settings.
2. **O2 Summary totals. Resolved 2026-11-05: default approved.** Per-Period Playing Time stays On pitch only. The Summary totals page shows Session values (Elapsed, distance, avg/max HR, max speed, calories), which now cover the whole Match including the Sideline and the Breaks, the same as Garmin Connect. Default: keep them as Session values (no code change). Alternative: show the on-pitch distance from the odometer and an on-pitch HR average, matching the Period pages.
3. **O3 Sideline time on the watch. Resolved 2026-11-05: shown.** Summary totals row, Summary Period page rows and the Break screens, as specified in Fix Implementation section 5 and Property 11.
4. **O4 Match_Report per-Period distance and HR.** These come from the native lap totals, which now include the Sideline and the following Break. Default: accept and note it in `docs/fit-schema.md`. Alternative: add an on-pitch distance field (id 14) in a later change.
5. **O5 Logging in release (2.7).** Default reading: no Log work on ticks, frames or normal paths; error lines and the existing `onAppExit` warning stay as the only device diagnostics. A literal reading would move them behind `(:debug)`.
