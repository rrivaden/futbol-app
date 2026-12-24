# Implementation Plan: Futbol Activity Tracker

Scope: Garmin app only. Cross-platform work continues in `.kiro/specs/multi-platform-watch-apps/`.

## Overview
Build the watch-app bottom-up. First set up the project scaffold and prove that the `--unit-test` build compiles and can run (Docker + Xvfb headless simulator, Mac fallback). Then build the test helpers and the pure core modules, each followed by its property tests, then the `MatchController` that ties the core together. After that come the thin platform adapters, the UI views, delegates and menus, and finally `FutbolApp`/`ViewRouter` wiring and a typechecked release build with a memory check. Every step keeps both `monkeyc` builds green.

## Tasks

- [x] 1. Project scaffold and build tooling
  - [x] 1.1 Create the manifest, jungle and resources
    - `manifest.xml`: watch-app, `minApiLevel="3.2.0"`, single product `vivoactive3m`, permissions `Fit`, `Positioning`, `Sensor`, `FitContributor`, `UserProfile` (HR zones, Req 3.3) only; generated app UUID; entry `FutbolApp`
    - `monkey.jungle`: `project.manifest = manifest.xml`, `base.sourcePath = source;test`
    - `resources/strings/strings.xml` (app name and all UI labels: Paused, Resume, Stop, Halftime, End Half, Settings, Lock, Undo Goal, Save, Discard, Saved, No goals, Can't start, Save failed, Discard failed, Not saved, Next match, reminder text "For heat maps set Data Recording to Every Second", "Don't show again?")
    - `resources/drawables/drawables.xml` + `launcher_icon.png` (icon-sized only)
    - Empty placeholder `source/FutbolApp.mc` (AppBase returning a trivial view) so the project compiles
    - _Requirements: 10.1, 10.2, 10.3, 10.5_
  - [x] 1.2 Create `.gitignore` and the build script
    - `.gitignore`: `bin/`, `developer_key.*`, `*.log`
    - `scripts/build.sh` with subcommands `key` (generate `developer_key.der` with openssl if missing), `release` (`monkeyc -d vivoactive3m -f monkey.jungle -o bin/futbol.prg -y developer_key.der -l 2`), `test` (same with `--unit-test -o bin/futbol-test.prg`), `run-tests` (see 1.3); check the `-l` flag spelling against `monkeyc --help` in SDK 9.3.0 and fix the script to match
    - Script fails clearly if the SDK or the `vivoactive3m` device files are missing
    - Verify: `scripts/build.sh release` and `scripts/build.sh test` both produce `.prg` files
    - _Requirements: 10.4_
  - [x] 1.3 Prove the test-run route
    - Add `tools/sim-docker/Dockerfile` (Ubuntu 22.04, Xvfb, SDK 9.3.0 and device files mounted) and a `run-tests` subcommand that runs `connectiq` under `xvfb-run` and then `monkeydo bin/futbol-test.prg vivoactive3m -t`, exiting non-zero on any failed test
    - Add one trivial `(:test)` function in `test/SmokeTest.mc` and confirm the route runs it and reports pass/fail
    - If the headless route fails, document the Mac fallback commands in `scripts/build.sh` help text and note the result in `README.md`; compiling the `--unit-test` build on Linux stays a required gate either way
    - _Requirements: 10.4_
  - [x] 1.4 Write `docs/fit-schema.md`
    - Table of the 7 fixed FIT Schema fields (ids 0–6, names, message, type, units, when written, value range), the never-reuse-ids rule, and the note that no record-level fields are written
    - _Requirements: 9.4, 9.5_

- [x] 2. Test helpers
  - [x] 2.1 Implement `test/Prng.mc`
    - `(:test)` seeded LCG with `next`, `intIn`, `bool`, `pick`, using 64-bit math as in the design
    - _Requirements: 10.4_
  - [x] 2.2 Implement the core ports and the test fakes
    - `source/core/Ports.mc`: `TimeSource`, `MetricsPort`, `RecorderPort`, `GpsPort`, `AlertPort`, `KeyValueStore` base classes with no-op bodies, plus `MetricsSnapshot` (all nullable fields from the design) and `FieldSpec`
    - `test/Fakes.mc`: `FakeTime` (advance), `FakeMetrics` (`timerTimeMs` advances only while the linked `FakeRecorder` is started), `FakeRecorder` (call log, started flag, lap/session field values, configurable save/discard/create failure), `FakeGps` (enabled flag), `FakeAlerts` (call counts), `MemoryStore` (configurable write failure)
    - _Requirements: 10.4_

- [x] 3. Core formatting, units, zones and layout
  - [x] 3.1 Implement `source/core/Format.mc`
    - `mmss` ("--" for null, floor to seconds, minutes ≥ 2 digits, e.g. "105:03"), `plusMmss`, `metric(v, decimals)` ("--" for null), and `periodLabel(period, numPeriods)` (`1H`/`2H` when Number of Periods ≤ 2, else `P1..P4`)
    - _Requirements: 2.4, 3.1, 3.6, 4.3_
  - [x] 3.2 Write property test for time formatting
    - **Property 18: Time formatting**
    - **Validates: Requirements 2.4, 3.6, 4.3**
  - [x] 3.3 Write example tests for Format
    - "105:03", "00:00", "--", Period labels `1H`/`2H`/`P3`
    - _Requirements: 3.1, 3.6_
  - [x] 3.4 Implement `source/core/Units.mc`
    - `distance` and `speed` for `UNIT_METRIC`/`UNIT_STATUTE`; null in, null out
    - _Requirements: 3.9_
  - [x] 3.5 Write property test for unit conversion
    - **Property 19: Unit conversion**
    - **Validates: Requirements 3.9**
  - [x] 3.6 Implement `source/core/HrZones.mc`
    - `zoneFor(hr, zones)` returning 1–5, or null for null hr, invalid zones (not 6 ascending values) or `hr < zones[0]`
    - _Requirements: 3.3_
  - [x] 3.7 Write property test for HR zone lookup
    - **Property 21: HR zone lookup**
    - **Validates: Requirements 3.3**
  - [x] 3.8 Implement `source/core/Layout.mc`
    - `Layout.rows(w, h, round, fontHeights)` returning `Row {y, height, maxWidth}` centred with 2 px gaps and the round-chord `maxWidth` formula, or null when the rows do not fit
    - Add a `vivoactive3m` font-height table constant for the primary, paused and summary layouts
    - _Requirements: 3.7, 3.8, 6.9_
  - [x] 3.9 Write property test for layout fit
    - **Property 20: Layout fits the screen**
    - **Validates: Requirements 3.7, 3.8, 6.9**

- [x] 4. Core clock, settings and score
  - [x] 4.1 Implement `source/core/MatchClock.mc`
    - `reset`, `start`, `stop`, `isRunning`, `valueMs`, `stoppageMs(halfLengthMin)` using a `TimeSource`; `start()` without `reset()` continues from the frozen value
    - _Requirements: 2.2, 4.3, 4.10, 6.8_
  - [x] 4.2 Write property test for the stoppage formula
    - **Property 5: Stoppage Time formula**
    - **Validates: Requirements 2.4, 4.3**
  - [x] 4.3 Implement `source/core/SettingsModel.mc`
    - Keys `halfLen`, `numPeriods`, `position`, `scoreOn`, `remindOff`; `load()` falls back to defaults (45, 2, 0, true, false) on missing, wrong-type or out-of-range values
    - Setters validate with the static `valid*` functions, return false and leave the value unchanged when rejected, update memory, then write to the store; on a store failure keep the value for this run and expose a `lastWriteFailed()` flag for the "Not saved" toast
    - `setNumPeriods(v, minAllowed)`; `dismissReminder()`
    - _Requirements: 4.1, 8.1, 8.2, 8.3, 8.4, 8.5, 8.7, 9.6, 11.1, 11.2_
  - [x] 4.4 Write property test for settings validation
    - **Property 11: Settings validation**
    - **Validates: Requirements 8.1, 8.2, 11.1**
  - [x] 4.5 Write property test for settings round-trip
    - **Property 12: Settings round-trip**
    - **Validates: Requirements 8.3, 9.6, 11.2**
  - [x] 4.6 Write property test for settings defaults on invalid storage
    - **Property 13: Settings defaults on invalid storage**
    - **Validates: Requirements 4.1, 8.4, 11.2**
  - [x] 4.7 Write example tests for settings
    - Defaults 45/2 on an empty store; store write failure still applies the value and sets `lastWriteFailed()`
    - _Requirements: 4.1, 8.3_
  - [x] 4.8 Implement `source/core/ScoreTracker.mc`
    - `addGoal(home)` pushes to the history (capped at 255 per side), `undo()` pops and returns false when empty, `home()`, `away()`
    - _Requirements: 12.2, 12.3, 12.4_

- [x] 5. Core per-Period stats, state guards and FIT constants
  - [x] 5.1 Implement `source/core/PeriodStats.mc` and `source/core/PeriodStatsAccumulator.mc`
    - `beginPeriod`, `sample(m, timerRunning)`, `reopen`, `endPeriod`, `current`, following the design's rules: playing time clamped to `min(clockMs, timerTime − base)`, distance delta or null, HR sum/count, max HR/speed null until the first valid sample, all physical stats null when `playingMs == 0`, at most 4 records kept
    - _Requirements: 5.2, 5.4, 5.5, 5.6_
  - [x] 5.2 Write property test for null-not-zero stats
    - **Property 15: Missing data is null, not zero**
    - **Validates: Requirements 3.6, 5.2, 5.5, 5.6**
  - [x] 5.3 Implement `source/core/MatchState.mc`
    - Enums `Id`, `EndReason`, `Intent`, and `allows(state, intent)` matching the state diagram (End Half only in PLAYING/PAUSED; GOAL/UNDO only in PLAYING/PAUSED; SAVE/DISCARD/RESUME only in SAVE_MENU; and so on)
    - _Requirements: 1.6, 6.4, 7.2_
  - [x] 5.4 Implement `source/core/FitSchema.mc`
    - Constants for field ids 0–6, names, data types, message types and units, plus `stoppageSec(ms)` = `min(65535, ms/1000)`, matching `docs/fit-schema.md`
    - _Requirements: 5.3, 9.4_

- [x] 6. Checkpoint - Ensure all tests pass
  - Run `scripts/build.sh release`, `scripts/build.sh test` and `scripts/build.sh run-tests` (or the Mac fallback). Ensure all tests pass, ask the user if questions arise.

- [x] 7. Core MatchController
  - [x] 7.1 Implement match lifecycle intents in `source/core/MatchController.mc`
    - Constructor takes the ports and `SettingsModel`; it exposes `setOnUpdate(cb)` and `setOnStateChange(cb)` callbacks (no `WatchUi` import)
    - `onButton` dispatch by state: PreMatch → `recorder.create(FieldSpec)` (score fields only if `scoreEnabled`; if create fails, stay in PreMatch and report "Can't start"), set session fields, `start()`, Period 1, clock reset+start, GPS on, stats `beginPeriod`; Playing → `stop()` → Paused; Paused → `start()` → Playing; Halftime → next Period (clock reset+start, `alertFired=false`, GPS on, `start()`, `beginPeriod`); Summary → SaveMenu
    - `onResumeTapped`, `onStopTapped` (Summary, endReason STOPPED, clock keeps running), `onSummaryDone`
    - Each intent is checked with `MatchState.allows` first; side effects run in the design's order, and the state changes last
    - _Requirements: 1.2, 1.5, 2.1, 2.6, 2.7, 2.8, 4.7, 6.1, 6.4, 7.1, 9.1, 9.2_
  - [x] 7.2 Implement End Half, Save/Discard/Resume, tick, lock and exit
    - `onEndHalfConfirmed`: non-last → `setLapFields(k, stoppage)`, `stop()` if running, clock stop, GPS off, record `halftimeStartMs`, `endPeriod` → Halftime; last → clock stop, `stop()` if running, `setLapFields`, `endPeriod` → Summary(FINISHED)
    - `onResumeChosen`: STOPPED → `start()`; FINISHED → clock `start()` without reset, stats `reopen()`, `start()`, no lap; both clear endReason → Playing
    - `onSaveChosen`: set final lap and session fields, `save()`; on success GPS off and reset to PreMatch, on failure stay in SAVE_MENU and return false. `onDiscardConfirmed`: `discard()`, same pattern
    - `tick()`: read metrics, run the end-of-half alert check (`alertFired`; reset when Half Length is raised above the clock), sample stats only while the recorder is running, call the update callback
    - `setLocked`, `isLocked` (cleared on Summary and PreMatch); `onAppExit` (if a Session exists: set fields, `stop()`, `save()`; then GPS off)
    - Read model: `getState`, `getPeriod`, `clockMs`, `stoppageMs`, `periodPlayingMs`, `totalPlayingMs`, `halftimeMs`, `snapshot`, `periodStats`, `endReason`, `minNumPeriods` (k in Playing/Paused/Summary/SaveMenu, k+1 in Halftime, 1 in PreMatch)
    - `applyHalfLength(v)` / `applyNumPeriods(v)` wrappers that call `SettingsModel` with `minNumPeriods()`, re-arm the alert, and push session fields
    - _Requirements: 2.2, 2.3, 4.2, 4.4, 4.6, 4.8, 4.9, 4.10, 5.1, 5.3, 6.5, 6.6, 6.7, 6.8, 7.4, 8.5, 9.3, 10.6_
  - [x] 7.3 Implement goals, undo and position recording in the controller
    - `onGoal(home)`: no-op if score is null or locked; otherwise `addGoal`, `alerts.goalTick()`, `setSessionFields` with the current scores. `onUndoGoal` returns false when there are no goals
    - Position is written to the `position` session field at start and on change (0 = None); it affects nothing else
    - _Requirements: 11.3, 11.4, 11.5, 12.2, 12.3, 12.4, 12.5, 12.7_
  - [x] 7.4 Write property test for state machine validity
    - **Property 1: State machine validity**
    - **Validates: Requirements 1.2, 2.1, 2.6, 2.7, 4.4, 4.7, 4.8, 6.1, 6.4, 7.1**
  - [x] 7.5 Write property test for recorder timer mirroring state
    - **Property 2: Recorder timer mirrors state**
    - **Validates: Requirements 2.1, 2.3, 2.6, 4.4, 4.6, 4.7, 9.2**
  - [x] 7.6 Write property test for Match Clock independence
    - **Property 3: Match Clock independence from pauses**
    - **Validates: Requirements 2.2, 4.6, 4.10, 6.7**
  - [x] 7.7 Write property test for Playing Time bounds
    - **Property 4: Playing Time bounded by Match Clock and frozen while paused**
    - **Validates: Requirements 2.3, 4.6, 5.2**
  - [x] 7.8 Write property test for the end-of-half alert
    - **Property 6: End-of-half alert fires once per crossing**
    - **Validates: Requirements 4.2, 8.5**
  - [x] 7.9 Write property test for laps per Period
    - **Property 7: Exactly one lap per Period played**
    - **Validates: Requirements 5.1, 5.3, 6.8, 9.3**
  - [x] 7.10 Write property test for resume after the last End Half
    - **Property 8: Resume after last End Half continues the clock**
    - **Validates: Requirements 6.7, 6.8**
  - [x] 7.11 Write property test for kickoff resets
    - **Property 9: Kickoff resets**
    - **Validates: Requirements 4.7, 10.6**
  - [x] 7.12 Write property test for GPS enablement
    - **Property 10: GPS enablement by state**
    - **Validates: Requirements 6.5, 6.6, 10.6**
  - [x] 7.13 Write property test for the Number of Periods minimum
    - **Property 14: Number of Periods never below the current Period**
    - **Validates: Requirements 8.5**
  - [x] 7.14 Write property test for score increment and undo
    - **Property 16: Score increment and undo**
    - **Validates: Requirements 12.2, 12.3, 12.4, 12.5, 12.7**
  - [x] 7.15 Write property test for position recording
    - **Property 17: Position recording**
    - **Validates: Requirements 11.3, 11.4, 11.5**
  - [x] 7.16 Write example tests for controller edge cases
    - Create failure stays in PreMatch; save failure stays in SAVE_MENU; "No goals" when undo is empty; End Half is a no-op in Halftime; `onAppExit` mid-match saves; long state-machine tests are split across seed ranges to stay under the watchdog
    - _Requirements: 1.6, 6.5, 6.6, 12.4_

- [x] 8. Core input policy (lock gating)
  - [x] 8.1 Implement `source/core/InputPolicy.mc`
    - Pure functions used by every in-match delegate: `onTap(state, locked, page, x, y, w, h, scoreOn)` → action enum (NONE, RESUME, STOP, GOAL_HOME, GOAL_AWAY, DISMISS_REMINDER), `onSwipe(locked, dir, page, pageCount)` → new page index, and `onBack(locked, state)` → consumed. This keeps the lock rules testable in core; `MatchInputDelegate` (task 11.1) only maps the results to controller calls
    - Paused Screen: y < h/2 → RESUME, otherwise STOP; primary page with score on: left/right half → goal; everything is NONE/unchanged while locked
    - _Requirements: 2.5, 2.9, 3.4, 7.4, 7.6, 12.2, 12.3, 12.7_
  - [x] 8.2 Write property test for lock gating
    - **Property 22: Lock gating**
    - **Validates: Requirements 2.9, 7.4**
  - [x] 8.3 Write example tests for tap halves
    - Paused tap at y = h/2 − 1 → RESUME, y = h/2 and h/2 + 1 → STOP; score taps ignored when score is off
    - _Requirements: 2.5, 12.7_

- [x] 9. Checkpoint - Ensure all tests pass
  - Run both builds and the test route. Ensure all tests pass, ask the user if questions arise.

- [x] 10. Platform adapters
  - [x] 10.1 Implement `source/platform/SystemTime.mc` and `source/platform/StorageStore.mc`
    - `SystemTime.nowMs()` = `System.getTimer()`; `StorageStore` wraps `Application.Storage.getValue/setValue`, catches exceptions, and returns false on failure (logs `E/`)
    - _Requirements: 8.3, 11.2_
  - [x] 10.2 Implement `source/platform/SessionRecorder.mc`
    - `create()`: `ActivityRecording.createSession({:name=>"Soccer", :sport=>SPORT_SOCCER, :subSport=>SUB_SPORT_GENERIC})` and `createField` for each `FitSchema` field in the `FieldSpec` (lap fields with `MESG_TYPE_LAP`, session fields with `MESG_TYPE_SESSION`), all before `start()`; return false on null or an exception
    - `start/stop/addLap` catch and log exceptions; `setLapFields`/`setSessionFields` call `Field.setData`; `save`/`discard` return false on failure; `isRecording`
    - Confirm the `SPORT_SOCCER`/`SUB_SPORT_GENERIC` symbol location compiles at `-l 2` (adjust the import only if needed)
    - _Requirements: 1.2, 1.3, 1.4, 5.1, 5.3, 6.5, 6.6, 9.1, 9.2, 9.4, 9.5, 11.3, 12.5_
  - [x] 10.3 Implement `source/platform/ActivityMetrics.mc`
    - Build `MetricsSnapshot` from `Activity.getActivityInfo()` (all fields null when the info is null), GPS quality from `Position.getInfo().accuracy`, and HR status from `Sensor.getInfo().heartRate`
    - _Requirements: 1.1, 1.5, 3.5, 3.6_
  - [x] 10.4 Implement `source/platform/GpsControl.mc` and `source/platform/Alerts.mc`
    - GPS: idempotent `enable` (`LOCATION_CONTINUOUS` with a no-op callback) and `disable` (`LOCATION_DISABLE`)
    - Alerts: `endOfHalf` double vibe plus `playTone(TONE_ALARM)` only when `Attention has :playTone` and `tonesOn`; `goalTick` 150 ms vibe; silent when `vibeOn` is false
    - _Requirements: 4.2, 10.6, 12.2, 12.3_

- [x] 11. UI views, delegates and menus
  - [x] 11.1 Implement the shared input base and helpers
    - `source/ui/InputDelegates.mc`: `MatchInputDelegate extends WatchUi.InputDelegate` that maps `onKey(KEY_ENTER)` (also `KEY_START`) → `controller.onButton()` even when locked, `onTap`/`onSwipe`/`onKey(KEY_ESC)` through `InputPolicy`, and `onHold`/`onKey(KEY_MENU)` → Match Menu when unlocked, or `setLocked(false)` plus a short vibe when locked
    - `source/ui/Renderer.mc`: helpers to draw text in a `Layout` row, stepping down fonts if too wide but never below `FONT_NUMBER_MEDIUM` for the Match Clock and HR; lock and no-GPS indicators
    - `source/ui/Toast.mc`: a short message view that pops itself with a timer
    - _Requirements: 3.7, 3.8, 7.1, 7.2, 7.4, 7.5, 7.6_
  - [x] 11.2 Implement `source/ui/PreMatchView.mc` and its delegate
    - Title, GPS status (`--`/weak/OK), HR status, "Half Length × Periods", and the Every-Second reminder unless dismissed. Tap on the reminder → `Confirmation("Don't show again?")` → `dismissReminder`; button → start; hold → Settings; back → exit app
    - _Requirements: 1.1, 1.2, 9.6_
  - [x] 11.3 Implement `source/ui/DataPageView.mc` (pages 0 and 1)
    - Page 0: Match Clock, "+mm:ss" stoppage when > 0, Period label, HR + zone (from `UserProfile.getHeartRateZones(HR_ZONE_SPORT_GENERIC)`), distance in device units, score if enabled, no-GPS and lock icons. Page 1: Playing Time, speed, max speed, calories, time of day if `Layout` fits it. All missing values show "--"; layout from `dc` size and `screenShape`
    - _Requirements: 1.5, 3.1, 3.2, 3.3, 3.4, 3.6, 3.7, 3.8, 3.9, 3.10, 4.3, 12.1, 12.7_
  - [x] 11.4 Implement `source/ui/PausedView.mc` and `source/ui/HalftimeView.mc`
    - Paused: "Paused", Match Clock, Period, stoppage when > 0, Playing Time, "Resume" top half and "Stop" bottom half with a line at h/2
    - Halftime: "Halftime", halftime duration, the completed Period's distance and Playing Time
    - _Requirements: 2.4, 2.5, 4.5_
  - [x] 11.5 Implement `source/ui/SummaryView.mc` and its delegate
    - Page 0 totals (Playing Time, Elapsed, distance, avg/max HR, max speed, calories, score if enabled); pages 1..n, one per Period played. Swipe pages; button or back → `onSummaryDone`; taps ignored
    - _Requirements: 6.1, 6.2, 6.3, 6.9, 12.6_
  - [x] 11.6 Implement `source/ui/SaveMenu.mc`
    - `Menu2` Save / Discard / Resume; Save → `onSaveChosen` then toast "Saved" (or "Save failed"); Discard → `Confirmation` → `onDiscardConfirmed` (cancel returns to the menu, toast "Discard failed" on failure); Resume → `onResumeChosen`; `onBack` overridden to do nothing
    - _Requirements: 6.4, 6.5, 6.6, 6.7, 6.8_
  - [x] 11.7 Implement `source/ui/MatchMenu.mc`, `source/ui/SettingsMenu.mc` and `source/ui/NumberPicker.mc`
    - Match Menu: End Half (hidden in Halftime) → `Confirmation("End half?")` → `onEndHalfConfirmed`; Settings; Lock → `setLocked(true)` and pop; Undo Goal when score is enabled → toast "No goals" on false; back pops
    - Settings: Half Length → `NumberPicker(1..60)` → `applyHalfLength`; Number of Periods → `Menu2` of `minNumPeriods()..4` → `applyNumPeriods`; Position → None/GK/DEF/MID/FWD; Score tracking `ToggleMenuItem` with a "Next match" sublabel during a Match; toast "Not saved" when a store write fails
    - _Requirements: 4.4, 4.8, 7.2, 7.3, 7.6, 8.1, 8.2, 8.5, 8.6, 8.7, 11.1, 12.4_

- [x] 12. App wiring
  - [x] 12.1 Implement `source/FutbolApp.mc` and `source/ui/ViewRouter.mc`
    - `onStart`: build the adapters, `SettingsModel.load()`, `MatchController`; start the 1 Hz `Timer.Timer` calling `controller.tick()`; enable GPS for the pre-match status
    - `getInitialView` → `[PreMatchView, PreMatchDelegate]`; `onStop` → `controller.onAppExit()` and stop the timer
    - `ViewRouter` is registered as the controller's state-change callback and calls `WatchUi.switchToView` for each `MatchState.Id` (SaveMenu pushes the menu); the update callback calls `WatchUi.requestUpdate()`
    - Remove `test/SmokeTest.mc`
    - _Requirements: 1.1, 1.2, 3.5, 6.5, 6.6, 10.6, 10.8_
  - [x] 12.2 Add debug logging and the memory check
    - `(:debug)` `Log` helper with `E/W/I/D` prefixes via `System.println`; a once-per-minute `System.getSystemStats().usedMemory` peak log from `tick()` in debug builds
    - Read the memory limit from `~/.Garmin/ConnectIQ/Devices/vivoactive3m/compiler.json`, record it and the 75% budget in `README.md`, and add a `scripts/build.sh` check that warns when the compiled `.prg` size is near the budget
    - _Requirements: 10.5, 10.7_

- [x] 13. Final build and verification
  - [x] 13.1 Run the final typechecked builds and fix every warning and error
    - `scripts/build.sh release` and `scripts/build.sh test` at `-l 2` with zero errors; check that no API above level 3.2 is used and that the manifest has exactly the five permissions (`Fit`, `Positioning`, `Sensor`, `FitContributor`, `UserProfile` for HR zones, Req 3.3) and only `vivoactive3m`
    - Write `README.md` with build, test and sideload instructions
    - _Requirements: 10.1, 10.2, 10.3, 10.4_
  - [x] 13.2 Write the FIT check script `tools/fit-check/`
    - Node script using pinned `@garmin/fitsdk` that decodes an exported FIT file and checks: mean record interval about 1 s with positions, lap count = Periods played, timer stop/start events, FIT Schema fields 0–6 as configured, sport = soccer
    - _Requirements: 9.7_

- [x] 14. Checkpoint - Ensure all tests pass
  - Run both builds and the full test route. Ensure all tests pass, ask the user if questions arise.

## Task Dependency Graph

```json
{
  "waves": [
    { "id": 0, "tasks": ["1.1"] },
    { "id": 1, "tasks": ["1.2", "1.4"] },
    { "id": 2, "tasks": ["1.3"] },
    { "id": 3, "tasks": ["2.1", "2.2"] },
    { "id": 4, "tasks": ["3.1", "3.4", "3.6", "3.8", "4.1", "4.3", "4.8", "5.1", "5.3", "5.4"] },
    { "id": 5, "tasks": ["3.2", "3.3", "3.5", "3.7", "3.9", "4.2", "4.4", "4.5", "4.6", "4.7", "5.2", "7.1"] },
    { "id": 6, "tasks": ["7.2"] },
    { "id": 7, "tasks": ["7.3"] },
    { "id": 8, "tasks": ["7.4", "7.5", "7.6", "7.7", "7.8", "7.9", "7.10", "7.11", "7.12", "7.13", "7.14", "7.15", "7.16", "8.1"] },
    { "id": 9, "tasks": ["8.2", "8.3", "10.1", "10.2", "10.3", "10.4"] },
    { "id": 10, "tasks": ["11.1"] },
    { "id": 11, "tasks": ["11.2", "11.3", "11.4", "11.5", "11.6", "11.7"] },
    { "id": 12, "tasks": ["12.1"] },
    { "id": 13, "tasks": ["12.2"] },
    { "id": 14, "tasks": ["13.1"] },
    { "id": 15, "tasks": ["13.2"] }
  ]
}
```

## Notes
- Tasks marked with `*` are optional and can be skipped for a faster MVP
- Every property test runs at least 100 seeded iterations, logs the failing seed and step, and starts with `// Feature: futbol-activity-tracker, Property N: <title>`
- `source/core/InputPolicy.mc` (task 8) is a small addition to the design. It moves the lock and tap-half rules out of the delegates into core, so that Property 22 can be unit tested
- Not tasks (run by the user on the watch after task 14): sideload `bin/futbol.prg` into `GARMIN/APPS` over MTP and check launch (Req 10.8); input mapping (KEY_ENTER, hold, swipe right, lock); a full 2 × 45 min match with Halftime, stoppage and at least 3 substitution pauses, plus the memory peaks (Req 10.5, 10.7); Summary fit and Save; Export Original + `tools/fit-check` and the Garmin Connect Android map (Req 9.7); the Discard path. Repeat the match and FIT checks after any change to recording code
- Design items to verify on the device (button key code, hold gesture, tone support, `Menu2` `onBack`, FitContributor at API 3.2, pre-match GPS) have fallbacks listed in the design
- Phase 2 (Requirement 13, Android PWA) is out of scope for this plan. The MVP only records the FIT Schema it needs
