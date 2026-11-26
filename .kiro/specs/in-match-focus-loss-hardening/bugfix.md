# Bugfix Requirements Document

## Introduction

During a real match with the release build (`bin/futbol.prg`) on a vivoactive3m, the player looked at the watch and saw the normal clock watch face instead of the Futbol app. When the player then tried to open the app again, it did not open. Around the 45 minute mark the watch vibrated, which matches the end-of-half alert, so the app (or its timer) may still have been running in the background. This cannot be confirmed yet.

What is not known yet:

- Whether the app crashed. Ruled out by the device logs: there is no `CIQ_LOG.YML`, and the only log (`CIQ_LOG.BAK`, from 2024) has errors from other apps only. See "Evidence from the watch (collected 2026-11-05)" below.
- Whether the activity was saved, and how far it got. Answered by the FIT files in the same subsection: both Futbol activities of 2026-11-01 were saved, each ending several minutes after a pause with no restart.
- Which screen was showing when focus was lost. The FIT files point to Paused (Session timer stopped) in both activities; the exact screen or overlay on top is still unknown.
- Why the app was closed while Paused, and why it did not reopen. The exact device rule is to be confirmed in design.

This document does not assume a single root cause. Section 1 lists the observed defect and the candidate bug conditions to investigate. Each candidate is confirmed or ruled out during design, using the code, simulator reproduction and, once the user provides them, the `CIQ_LOG.YML` and the latest FIT file. Requirements for a candidate that is ruled out still stand as hardening requirements: the app must hold up in real soccer conditions (sweat and wet-screen touches, palm and sleeve contact, accidental button presses, 90+ minute sessions with extra time and penalties, low memory).

Terminology follows `.kiro/specs/futbol-activity-tracker/` and `.kiro/specs/extra-time-and-penalties/`. A "Match" is the time from the first kickoff until Save or Discard completes: the states Playing, Paused, Halftime, FULL_TIME, SHOOTOUT, Summary and the Save menu, plus any overlay pushed over them (Match Menu, half prompt, Full-Time Decision, Confirmation dialogs, toasts, the GOAL flash, Settings sub-menus). A "deliberate, confirmed action" is a menu choice or a Confirmation answered YES that the app offers for ending or leaving the Match (Save, Discard, and their confirmations).

Constraints carried over from the existing specs: `source/core` stays free of UI and device imports, the app stays under the 253-globals limit, tour code stays `(:tour)`-only, and FIT output stays unchanged.

### Root-cause evidence to collect

The user is asked to provide, when available:

1. `GARMIN/APPS/LOGS/CIQ_LOG.YML` from the watch (connect over USB). An entry for the Futbol app around the match time shows the error type (for example "Out Of Memory Error", "Unhandled Exception", "Watchdog Tripped Error"), the file and line, and confirms or rules out a crash.
2. The latest FIT file in `GARMIN/ACTIVITY/` (and whether Garmin Connect shows the activity). Its timestamps, laps and session end show whether a Session was saved, at what elapsed time it stopped, and whether it ended in a normal save or was cut off. `tools/fit-check` can be used to read it.
3. If possible, which screen was last seen, and whether the watch was showing the system activity "recording" indicator on the watch face.

Design must record which candidate(s) the evidence confirms before tasks are written for the confirmed root cause.

### Evidence from the watch (collected 2026-11-05)

The files were copied from the watch to `~/futbol-sim/watch/garmin/GARMIN` (private, not in the repo).

Device and build:

- `file_id` product 2988 (vivoactive 3 Music), firmware 6.30.
- `APPS/futbol.prg` on the watch is byte-identical to the current release `bin/futbol.prg` (same sha256).

Crash and watchdog logs:

- There is no `CIQ_LOG.YML`. The only log is `APPS/LOGS/CIQ_LOG.BAK`, from 2024, with errors from other apps (InstaHiiT, WorkItOut). EVNTLOGS show nothing for these dates.
- Candidates 1.7 (memory or unhandled exception) and 1.8 (watchdog) therefore have no supporting evidence. Their requirements (2.7, 2.8) stay as hardening only.

Futbol activities on 2026-11-01 (times UTC). Both carry the app's session developer fields: half_length 45, num_periods 2, position 0, home 1, away 0.

- `2026-11-01-09-16-45.fit`: start 16:16:45. One timer stop at 16:41:53 (Match Clock about 25:08), never restarted. Session end 16:47:31, 5 min 38 s after the stop. 2 laps: lap 1 ended 16:38:03 with lap_trigger "distance"; lap 2 ended at session end. No Halftime lap.
- `2026-11-01-09-54-39.fit` (most likely the reported match): start 16:54:39. Timer stop 16:54:41, 2 s after kickoff. Timer start 17:13:04, 18 min 23 s later. Timer stop 17:34:13 (Match Clock about 39:34). Session end 17:46:02, 11 min 49 s after the stop, with no restart. 1 lap (trigger sessionEnd). Timer 21:11 of 39:34 elapsed.
- In the second file the end-of-half alert at Match Clock 45:00 falls at 17:39:39, inside the paused window. This matches the vibration the user felt "around 45 minutes": the app was alive and Paused at that time, and the Match Clock keeps running while Paused.
- Both Sessions end several minutes after a timer stop, with no restart and no Summary or Save path visible. This is consistent with the system closing the app while Paused and `onStop` -> `onAppExit()` saving the Session. It is also consistent with the user saving; the file cannot tell the two apart.
- Every timer stop in both files is consistent with a single press of the button in Playing, which pauses. An accidental press during play (wrist flexion, glove, contact) is the most likely trigger. The 2 s pause right after kickoff suggests a double press.

New defects visible in both files:

- The sport is recorded as `running` with sport name "Run" (sport message), not soccer, although `SessionRecorder.create` passes `:sport => Activity.SPORT_SOCCER`, `:subSport => SUB_SPORT_GENERIC` and `:name => "Soccer"`. The Run profile then applies its own auto-lap (lap_trigger "distance") and writes recoveryHr marker events 2 min after each timer stop.
- The lap developer fields `period` and `stoppage_time` are described in the file but have no values on any lap (lap developer fields empty). FIT_Check and Match_Report therefore cannot read Periods from real device files. The simulator-based self-tests did not catch this.

Not defects:

- Records are at 3-4 s intervals (Smart Recording). This is the device setting the Recording tip already covers.
- Native Run activities on the watch (2026-10-22, 10-25, 10-29, 11-04) have no Futbol fields and are unrelated.

Approach chosen (2026-11-05): keep the Session timer running for the whole Match. The user approved this instead of pausing the watch's activity. Rationale from the evidence above:

- The device closed the app only while the Session timer was stopped (gaps of 5:38 and 11:49 from timer stop to session end).
- Stretches of 21 to 25 minutes with the timer running and no input were never closed.
- Reports say the device leaves recording apps running and closes non-recording ones.

The button pause therefore becomes "Sideline": the player toggles between On pitch and Sideline, the Session timer keeps running, and the app keeps its own Playing Time and Sideline time.

Clauses 1.13 to 1.16, 2.13 to 2.16, 3.5, 3.11 and 3.12 come from this evidence. Clauses 2.13, 2.15 and 2.16 change the FIT output on purpose; 3.5 lists exactly what changes, and these clauses are the exception to the "FIT output stays unchanged" constraint above.

## Bug Analysis

### Current Behavior (Defect)

Observed:

1.1 WHEN a Match is in progress on the watch (release build) THEN the system returns to the clock watch face without a deliberate, confirmed action from the player

1.2 WHEN the player tries to open the Futbol app after it has left the foreground during a Match THEN the system does not open the app

1.3 WHEN the app has left the foreground during a Match THEN the system may keep running parts of the app (the 1 Hz timer, the end-of-half vibration around 45:00, the recording Session, GPS) with no visible UI and no way for the player to get back to it

Candidates to investigate (each to be confirmed or ruled out in design):

1.4 WHEN an accidental input arrives during a Match (the button, a back or lap/light key event such as KEY_ESC or KEY_LAP, a swipe right, a palm or wet-screen touch, a hold) on any screen or overlay (Playing, Paused, Halftime, FULL_TIME, SHOOTOUT, Summary, Save menu, Match Menu, half prompt, Full-Time Decision, Confirmation dialogs, toasts, the GOAL flash, Settings sub-menus) THEN the system may pop or switch views so that the view stack becomes empty, which exits the app to the watch face

1.5 WHEN an overlay (toast, GOAL flash, Confirmation, menu) closes itself or is closed by a timer while another view change is in progress (state change, view switch, second overlay) THEN the system may pop one view too many and remove the Match screen, exiting the app

1.6 WHEN a back event is not consumed by the delegate of the top view during a Match THEN the system may apply its default back behaviour, which on the root view exits the app

1.7 WHEN a Match runs for 90 minutes or more (including extra time and a shootout) THEN the system may run out of memory or raise an unhandled exception because of per-frame or per-tick allocations, growing arrays or dictionaries, string building in onUpdate, timers that are created and not released, or Log calls that still do work in the release build, and the crash exits the app

1.8 WHEN a tick, timer callback or view update does more work than the watchdog allows (for example a long computation in one callback) THEN the system may stop the app with a watchdog error

1.9 WHEN the system stops the app during a Match (crash, watchdog, low memory, or the app being closed by the system) THEN the system may leave the recording Session open or unsaved, leave GPS on, and lose the Match, and the open Session or app state may prevent the app from launching again

1.10 WHEN the app's UI is no longer in the foreground THEN the system may keep the 1 Hz timer and the end-of-half alert running, vibrating the watch with nothing to show

1.11 WHEN the app is launched while a previous Session or saved state from an interrupted Match still exists THEN the system may fail to start, crash at start, or start a new Match that conflicts with the old Session

1.12 WHEN the Session is stopped (for example at Halftime, FULL_TIME or in the Summary) and no input arrives for several minutes THEN the system may treat the app as idle and return to the watch face

Observed on the watch (see "Evidence from the watch (collected 2026-11-05)"):

1.13 WHEN the button is pressed once during Playing (including accidentally) THEN the system pauses immediately with no confirmation and no strong cue, and the Match can sit Paused for many minutes unnoticed (observed: 18 min and 12 min)

1.14 WHEN the app stays Paused (Session timer stopped) for several minutes THEN the device returns to the watch face and the app is closed, ending the recording (observed gaps of 5:38 and 11:49 from pause to session end; the exact device rule is to be confirmed in design)

1.15 WHEN a Session is created on the vivoactive 3 Music THEN the FIT file records sport "running" / "Run", with Run auto-lap laps and recoveryHr events, instead of soccer

1.16 WHEN laps are closed on the device THEN the `period` and `stoppage_time` lap developer fields have no values

### Expected Behavior (Correct)

2.1 WHEN a Match is in progress THEN the system SHALL keep the Futbol app in the foreground, and SHALL leave the app only after a deliberate, confirmed action from the player (or by the device's own system controls that the app cannot intercept)

2.2 WHEN the player opens the Futbol app after it left the foreground for any reason THEN the system SHALL open the app

2.3 WHEN the app is not in the foreground THEN the system SHALL NOT run Match timers, alerts or vibrations that belong to a Match the player can no longer see, OR the player SHALL be able to return to that Match

2.4 WHEN an accidental input (button, KEY_ESC, KEY_LAP or any other key, swipe in any direction, tap, palm or wet-screen touch, hold) arrives during a Match on any screen or overlay listed in 1.4 THEN the system SHALL NOT exit the app and SHALL NOT leave the view stack without a Match screen. Any action it triggers SHALL be one the app already offers on that screen (pause, resume, page change, opening a menu or a Confirmation), never leaving the app

2.5 WHEN an overlay closes, by input or by a timer, at any time relative to other view changes THEN the system SHALL leave exactly one top-level Match screen under any remaining overlays, never an empty view stack

2.6 WHEN a back event reaches any view during a Match THEN the system SHALL consume it or close only the overlay on top, and SHALL NOT let the system default exit the app

2.7 WHEN a Match runs for 120 minutes plus a shootout THEN the system SHALL keep memory use bounded (no growth tied to elapsed time or number of ticks or frames beyond fixed-size match data such as goals, laps and kicks), SHALL not raise an unhandled exception from any tick, timer or view update, and SHALL make no Log calls that build strings or allocate in the release build

2.8 WHEN a tick, timer callback or view update runs THEN the system SHALL finish in bounded time with work that does not grow with match length, so the watchdog is never tripped

2.9 WHEN the system stops the app during a Match THEN the system SHALL save the Session (or keep enough state to recover the Match on next launch), stop all app timers, and turn GPS off, so that no Session is left open by the app

2.10 WHEN the app is launched after an interrupted Match THEN the system SHALL start normally, and SHALL either recover the interrupted Match or start cleanly at PreMatch without conflicting with a leftover Session. The design SHALL choose which, based on what the platform allows

2.11 WHEN a Match is in a Break or end-of-play state (Halftime, ET Break, ET Halftime, FULL_TIME, SHOOTOUT) THEN the system SHALL keep the Session timer running, SHALL keep GPS off during Halftime and the other Breaks as today, and the device SHALL NOT close the app during a quiet Break with no input (to be checked on the device with a 15 minute Halftime and no input). WHEN the Match is in Summary or the Save menu (the Match is over and the Session timer is stopped, see 2.13) and the device closes the app THEN the system SHALL behave as in 2.9 and 2.10 (safe save in `onStop`)

2.12 WHEN the root cause is confirmed from `CIQ_LOG.YML`, the FIT file or reproduction THEN the system SHALL include a fix for that cause, and design SHALL record the evidence

2.13 WHEN a Match is in progress, from the first kickoff until the Match ends THEN the system SHALL keep the ActivityRecording Session timer running. The timer SHALL start at kickoff and SHALL NOT be stopped by the Sideline state (the former button pause), Halftime, the ET Break, ET Halftime, FULL_TIME, SHOOTOUT or any overlay. It SHALL stop only when the Match ends: on entering Summary, on Discard, or when the app is stopped (2.9). Resume from the Save menu SHALL restart it. The device SHALL NOT close the app for idleness at any point of a Match before Summary; the FIT session and lap timer time SHALL therefore cover the whole Match up to Summary (on pitch, sideline and Breaks), and no timer start or stop events SHALL be written at Sideline switches or Breaks

2.14 WHEN the button is pressed during Playing or Paused THEN the system SHALL toggle between On pitch (the Playing state) and Sideline (today's Paused state), with the Match Clock running as today and the Session timer running in both, and SHALL:
- give one distinct vibration on each switch, in both directions, only when vibration is enabled in settings, with no periodic reminders;
- show "Sideline" as the title of the Paused screen, keeping the quadrant layout and actions (Resume top-left, with the label "Resume"; Stop top-right; End half at the bottom);
- keep GPS on both On pitch and on the Sideline, off during Halftime and the other Breaks as today, and back on at the next kickoff;
- compute its own Playing Time (time On pitch, per Period and in total) and Sideline time (per Period and in total) instead of reading Playing Time from the Session timer. For the same Match, Playing Time SHALL equal what the current code shows (the Session timer time while Playing);
- write the app's Playing Time per lap and per session, and Sideline time per lap and per session, as new FIT developer fields with new ids after 9 (ids are never reused), documented in `docs/fit-schema.md`;
- make FIT_Check and Match_Report read Playing Time from the new fields, and still accept older files that do not have them;
- show Sideline time on the watch, formatted as mm:ss: the total on the Summary totals page, that Period's value on each Summary Period page, and the completed Period's value on the Halftime, ET Break and ET Halftime screens

2.15 WHEN a Session is created on the device THEN the system SHALL record the soccer sport in the FIT file (or the closest sport the device supports: Cardio, as confirmed in design D5), and SHALL write no laps other than the app's own Period laps (no Run auto-lap)

2.16 WHEN laps are closed on the real device THEN the system SHALL keep one lap per Period (closed at the next kickoff and at save), and SHALL write `period` and `stoppage_time` values on every lap

### Unchanged Behavior (Regression Prevention)

3.1 WHEN the button is pressed during a Match THEN the system SHALL CONTINUE TO pause, resume, start the next Period, show the half prompt once the half is due, reopen the Full-Time Decision on FULL_TIME, and ask "End shootout?" in SHOOTOUT, also while locked

3.2 WHEN taps, swipes up/down and holds arrive during a Match THEN the system SHALL CONTINUE TO map them to the same actions as today (goals, Paused quadrants and End half, shootout kicks, page changes, lock and unlock, Match Menu), including the lock rules

3.3 WHEN a back event arrives on PreMatch or Summary outside a Match, or the player uses Save or Discard THEN the system SHALL CONTINUE TO behave as today, including exiting the app from PreMatch with back

3.4 WHEN a Match ends through Save or Discard THEN the system SHALL CONTINUE TO save or discard the Session, return to PreMatch and handle GPS as today

3.5 WHEN a Match is recorded THEN the system SHALL CONTINUE TO write the same FIT output as today, except for these changes: the sport and sub-sport pair (2.15), the `period` and `stoppage_time` lap values (2.16), the new Playing Time and Sideline time developer fields (2.14), the session and lap timer time covering the whole Match up to Summary (2.13), and no timer start or stop events at Sideline switches and Breaks (2.13). All other messages and fields (session and lap structure, existing developer fields and ids, knockout fields) SHALL stay unchanged

3.6 WHEN the Match Clock reaches Half Length THEN the system SHALL CONTINUE TO vibrate and show the end-of-half banner once per alert, as today, while the app is in the foreground

3.7 WHEN the Match Menu, Settings, Save menu, Confirmation dialogs, toasts and the GOAL flash are used normally THEN the system SHALL CONTINUE TO show the same items, labels, timings and results as today

3.8 WHEN settings are stored and reloaded THEN the system SHALL CONTINUE TO round-trip every existing key

3.9 WHEN the test suite is run with `scripts/build.sh run-tests-batched` THEN the system SHALL CONTINUE TO pass the 288 existing tests, except tests that assert a Session timer stop or start at the pause, Halftime or other Breaks, or that derive Playing Time from the recorder timer. Those tests SHALL be updated to the new rule: the timer runs from kickoff until Summary (2.13), and Playing Time comes from the app's own On pitch time with the same values (2.14). Design SHALL name each updated test

3.10 WHEN the app is built for release THEN the system SHALL CONTINUE TO keep tour code `(:tour)`-only, keep `source/core` free of UI and device imports, and stay under the 253-globals limit

3.11 WHEN the button is pressed during Playing or Paused THEN the system SHALL CONTINUE TO use the existing mapping (Playing to Paused, Paused to Playing, and the other cases in 3.1); only the pause semantics (the Session timer keeps running) and the wording (Sideline, On pitch) change

3.12 WHEN a Match is played THEN the system SHALL CONTINUE TO show and compute the Match Clock, stoppage time, the end-of-half alert and the Break duration display as today, and SHALL keep the existing Summary and Halftime rows in the same order, with the same icons, labels and values. Playing Time SHALL be identical to today's for the same On pitch time. The only layout changes SHALL be the Sideline time additions in 2.14
