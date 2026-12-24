# Design Document

Scope: Garmin app only. Cross-platform work continues in `.kiro/specs/multi-platform-watch-apps/`.

## Overview

Futbol Activity Tracker is a Connect IQ watch-app in Monkey C for the `vivoactive3m` (API 3.2, 240×240 round MIP touchscreen, one button, about 124 KB app memory). It records a native `SPORT_SOCCER` activity through `Toybox.ActivityRecording` and layers match structure on top: Periods, Halftime, a Match Clock independent of the Session timer, end-of-half alerts, Stoppage Time, substitution pauses, per-Period stats, a Summary Screen, settings, optional Position and optional score tracking. It writes a small fixed FIT Schema of lap- and session-level developer fields so the Phase 2 Android PWA (Requirement 13) can split stats by Period without any change to recording.

The design separates the code into three layers:

- **Core** (`source/core/`): pure Monkey C with no `WatchUi`, `ActivityRecording`, `Position`, `Attention` or `Application.Storage` calls. It holds the match state machine, Match Clock, per-Period stats, settings validation, formatting, unit conversion, HR-zone lookup, score tracking and layout math. Time, activity metrics and storage reach it as plain values or through small port classes. Everything with a correctness property lives here, so it can be unit-tested with Run No Evil.
- **Platform adapters** (`source/platform/`): thin wrappers around `ActivityRecording.Session`, `FitContributor`, `Position`, `Activity.getActivityInfo()`, `Attention` and `Application.Storage`. Each one subclasses a core port, so tests can swap in a fake.
- **UI** (`source/ui/`): `WatchUi.View` and `InputDelegate`/`Menu2InputDelegate` classes. They render state that the controller exposes and turn input into controller calls. They hold no match logic.

Technology stack (locked): Monkey C, Connect IQ SDK 9.3.0 `monkeyc` CLI, `minApiLevel="3.2.0"`, product `vivoactive3m` only, permissions `Fit`, `Positioning`, `Sensor`, `FitContributor`, `UserProfile` (HR zones, Req 3.3). Unit tests use the SDK's Run No Evil framework (`(:test)` annotations, `Toybox.Test`). No third-party Monkey C libraries. Phase 2 (outline only) is TypeScript, `@garmin/fitsdk`, Leaflet + Leaflet.heat, OSM tiles, static hosting, with fast-check for property tests.

### Key decisions

**Two clocks, two sources of truth.** The Match Clock is app-owned and measured with `System.getTimer()` (monotonic milliseconds). It runs from kickoff until the user ends the Period, regardless of pauses (Req 4.10, 2.2). Playing Time is the Session timer, read from `Activity.Info.timerTime` (ms). It advances only while the Session is started (Req 2.3, 4.6). The App never re-implements the Session timer. It only snapshots `timerTime` at Period boundaries to get per-Period Playing Time. Because the two values come from different sources, `PeriodStatsAccumulator` clamps per-Period Playing Time to at most the Period's Match Clock value. That is where the invariant "Playing Time ≤ Match Clock" is enforced.

**Pause = `session.stop()`, resume = `session.start()`.** Stopping the session timer writes FIT timer stop/start events and stops record writing (Req 2.3, 9.2). Discard is used only for the user's explicit Discard.

**Lap marking: `addLap()` only at the kickoff that follows a non-last Period.** End Half of a non-last Period *k* sets the lap fields and stops the Session timer but writes no lap boundary; Period *k*'s lap stays open through Halftime. The Button in Halftime first sets the lap fields again for Period *k* (from its frozen clock) and calls `addLap()`, which closes lap *k*, and only then starts Period *k+1*. The final Period's lap is closed by `session.stop()`/`save()`, and so is lap *k* if the app exits during Halftime. This gives exactly one lap per Period played (Req 5.1, 9.3), with no empty extra lap on an exit in Halftime. Lap *k*'s elapsed time includes the halftime break; its timer time does not. It also makes "Resume after End Half in the last Period" (Req 6.8) work without a stray extra lap, since no lap boundary was written. Lap fields `period` and `stoppage_time` are set right before each `addLap()` and before `save()`.

**One 1 Hz `Timer.Timer`, owned by `MatchController`.** Each tick it reads `Activity.getActivityInfo()`, updates the Match Clock alert check, samples per-Period stats (only while the Session timer runs) and calls `WatchUi.requestUpdate()` (Req 3.5). It keeps running in Paused and Halftime so the clock, the halftime duration and the end-of-half alert stay live.

**Input mapping on `vivoactive3m`.** Views use `WatchUi.InputDelegate` (not `BehaviorDelegate`), because on touch devices a tap can also be reported as `onSelect`, which would confuse the button with a tap (verify on device). Mapping:

| Input | Callback | Use |
|---|---|---|
| Physical Button press | `onKey` with `KEY_ENTER` | start / pause / resume / next Period / leave Summary. In Playing once `endHalfDue()` (clock ≥ Half Length): "Half time?" prompt (Pause / End Half) instead of pausing, also when locked (Req 7.7) |
| Tap | `onTap(ClickEvent)` | Paused Screen Resume/Stop halves, score halves, reminder dismiss |
| Touch-and-hold | `onHold(ClickEvent)` | open Match Menu (unlocked), unlock (locked) |
| Swipe up / down | `onSwipe` with `SWIPE_UP`/`SWIPE_DOWN` | next / previous Data Page or Summary page |
| Swipe right | `onSwipe` `SWIPE_RIGHT` and `onKey` `KEY_ESC` | back: consumed (no-op) during a Match on top-level screens |

The `vivoactive3m` has no menu button, so the Match Menu opens with touch-and-hold (Req 7.2). `onKey(KEY_MENU)` is also handled, in case the device delivers a menu key for hold. Holding the physical button is the system controls menu and is not used.

**GPS enablement.** Location events (`Position.LOCATION_CONTINUOUS`) are enabled while in a Period (Playing or Paused). They are disabled in Halftime, on Save, on Discard and in `onStop` (Req 10.6, 6.5). Pre-match also enables them, so the GPS status on the pre-match screen (Req 1.1) can show a real fix and the fix is usually ready at kickoff. This is an interpretation: Req 10.6 says "only while a Session is in a Period". The literal reading would make the pre-match GPS status always "no fix". Flagged for design review (see Assumptions).

### Assumptions and items to verify

These are things the design depends on that could not be confirmed without device files, the simulator or a watch. Each one has a fallback.

1. **Button key code.** The vívoactive 3 Music button is expected to arrive as `onKey` `KEY_ENTER`. Verify with a debug build that logs `KeyEvent.getKey()`. Fallback: also accept `KEY_START` if it is reported.
2. **Hold gesture.** `onHold` is expected to fire on touch-and-hold, and the system is expected not to intercept it. Fallback: open the Match Menu with a double-tap detected in `onTap`, using a 400 ms window.
3. **Tone support.** The va3 Music may have no speaker or buzzer. `Alerts` calls `Attention.playTone` only if `Attention has :playTone` and `System.getDeviceSettings().tonesOn`. Otherwise it only vibrates, which Req 4.2 allows.
4. **FitContributor limits.** Seven fields totalling 8 bytes are well under the documented per-app limits. Verify that `createField` works for `MESG_TYPE_LAP`/`MESG_TYPE_SESSION` at API 3.2 and that fields are created before `session.start()`.
5. **Memory limit.** About 124 KB is unverified. Read `~/.Garmin/ConnectIQ/Devices/vivoactive3m/compiler.json` once device files are installed, and set the 75% budget from it (Req 10.5).
6. **Run No Evil execution.** `monkeyc --unit-test` compiles on Linux, but tests run inside the simulator (`monkeydo … -t`). See Testing Strategy.
7. **`Menu2InputDelegate.onBack` override.** Overriding it to do nothing is expected to keep the Save/Discard/Resume menu open. Verify on device. Fallback: re-push the menu from `onHide` while the state is still `SAVE_MENU`.
8. **Pre-match GPS** (Decision above), and **min Number of Periods during Halftime**: while in Halftime after Period *k*, the minimum allowed Number of Periods is *k+1*, because Period *k* was ended as a non-last Period (its lap is closed at the next kickoff). This is stricter than Req 8.5, which only requires ≥ current Period. Both are flagged for review.
9. **Score tracking toggle mid-match.** The FIT score fields are created only if score tracking is on at match start. A change during a Match is saved and takes effect at the next Match. The Settings item shows a "Next match" sublabel during a Match. This keeps the FIT field set fixed for the whole Session.

## Architecture

```mermaid
flowchart TB
  subgraph UI["UI layer (source/ui)"]
    PMV[PreMatchView + Delegate]
    DPV[DataPageView x2 + Delegate]
    PSV[PausedView + Delegate]
    HTV[HalftimeView + Delegate]
    SMV[SummaryView + Delegate]
    MENUS[MatchMenu / SettingsMenu / SaveMenu / Pickers / Confirmations]
    LAY[Renderer helpers]
  end
  subgraph CORE["Core (source/core) - pure, unit-tested"]
    MC[MatchController]
    MS[MatchState + transition guards]
    CLK[MatchClock]
    PSA[PeriodStatsAccumulator]
    SET[SettingsModel + Validator]
    SCO[ScoreTracker]
    FMT[Format / Units / HrZones]
    LYT[Layout]
    FSC[FitSchema constants]
  end
  subgraph PORTS["Ports (core) / Adapters (source/platform)"]
    REC[RecorderPort -> SessionRecorder]
    MET[MetricsPort -> ActivityMetrics]
    GPS[GpsPort -> GpsControl]
    ALR[AlertPort -> Alerts]
    KV[KeyValueStore -> StorageStore]
    TIME[TimeSource -> SystemTime]
  end
  APP[FutbolApp : AppBase] --> MC
  APP --> PMV
  UI -->|user intents| MC
  UI -->|reads view model| MC
  UI --> LYT
  UI --> FMT
  MC --> MS
  MC --> CLK
  MC --> PSA
  MC --> SET
  MC --> SCO
  MC --> REC
  MC --> MET
  MC --> GPS
  MC --> ALR
  MC --> TIME
  SET --> KV
  REC --> FSC
  REC -.-> ACT[(Toybox.ActivityRecording + FitContributor)]
  MET -.-> AI[(Toybox.Activity.getActivityInfo)]
  GPS -.-> POS[(Toybox.Position)]
  ALR -.-> ATT[(Toybox.Attention)]
  KV -.-> STO[(Toybox.Application.Storage)]
```

```mermaid
stateDiagram-v2
  [*] --> PreMatch
  PreMatch --> Playing: Button / createSession, start, Period=1, clock start
  Playing --> Paused: Button / session.stop
  Paused --> Playing: Button or tap Resume / session.start
  Paused --> Summary: tap Stop / endReason=STOPPED (clock keeps running)
  Playing --> Halftime: End Half confirmed, not last / set lap fields, session.stop, clock stop, GPS off (no addLap)
  Paused --> Halftime: End Half confirmed, not last / set lap fields, clock stop, GPS off (no addLap)
  Halftime --> Playing: Button / set lap fields (Period k), addLap, Period+1, clock reset+start, GPS on, session.start
  Playing --> Summary: End Half confirmed, last / clock stop, session.stop, endReason=FINISHED
  Paused --> Summary: End Half confirmed, last / clock stop, endReason=FINISHED
  Halftime --> Summary: End Match confirmed / halftime timer frozen, endReason=ENDED_AT_HALFTIME (no port calls, lap k stays open)
  Summary --> SaveMenu: Button or back
  SaveMenu --> Playing: Resume / session.start (STOPPED: clock still running; FINISHED: clock continues from frozen value)
  SaveMenu --> Halftime: Resume after ENDED_AT_HALFTIME / no port calls, halftime timer continues from its frozen value
  SaveMenu --> DiscardConfirm: Discard
  DiscardConfirm --> SaveMenu: Cancel
  DiscardConfirm --> PreMatch: Confirm / session.discard, GPS reset
  SaveMenu --> PreMatch: Save / set final fields, session.save, "Saved", GPS reset
```

The Match Menu, End Half / End Match confirmations, the "Half time?" button prompt, Settings and pickers are UI overlays pushed on top of Playing/Paused/Halftime. Playing's Button edge depends on `endHalfDue()`: before the half is due it pauses; after, the delegate opens the prompt, whose Pause runs the Button edge and whose End Half runs the End Half edge without a further confirmation. They do not change `MatchState`, and the clock and timer keep their current behaviour while they are open. Lock is an orthogonal flag (`locked`), valid in Playing, Paused and Halftime and cleared on entering Summary.

### Phase 2 (Requirement 13) outline

A static, client-only PWA (`phase2/`, built later) that reads a `.fit` through `<input type="file">`, decodes it with `@garmin/fitsdk` `Decoder.read()` (developer fields included), splits `record` messages by `lap` time ranges, and renders Leaflet.heat layers (whole Match and per Period) on OSM tiles. Stats come from `lap` messages and from the FIT Schema fields. Sprint and high-speed counts come from `enhanced_speed` thresholds and are labelled as estimates. HR-zone time uses zones in the file or a max HR the user enters. It shows a Smart-recording warning when the mean record interval is over 2 s. It has no backend and no upload (Req 13.3). It is not part of the MVP. The only MVP dependency is the FIT Schema in Data Models, documented in `docs/fit-schema.md`.

## Components and Interfaces

Project layout:

```
manifest.xml                 watch-app, minApiLevel 3.2.0, product vivoactive3m, 4 permissions
monkey.jungle                project.manifest = manifest.xml; base.sourcePath = source;test
resources/strings/strings.xml
resources/drawables/drawables.xml, launcher_icon.png (icon only)
source/FutbolApp.mc
source/core/{MatchController,MatchState,MatchClock,PeriodStats,PeriodStatsAccumulator,
             SettingsModel,ScoreTracker,Format,Units,HrZones,Layout,FitSchema,Ports}.mc
source/platform/{SessionRecorder,ActivityMetrics,GpsControl,Alerts,StorageStore,SystemTime}.mc
source/ui/{PreMatchView,DataPageView,PausedView,HalftimeView,SummaryView,InputDelegates,
           MatchMenu,SettingsMenu,SaveMenu,Toast}.mc
test/{Prng,Fakes,*Test}.mc     all (:test)-annotated; stripped from release builds
docs/fit-schema.md
```

`developer_key.*` and `bin/` are listed in `.gitignore`.

### App entry — `FutbolApp extends Application.AppBase`

```monkeyc
function onStart(state as Dictionary?) as Void      // builds adapters, SettingsModel.load() (then forces Number of Periods to 2), MatchController
function getInitialView() as [Views] or [Views, InputDelegates]   // [PreMatchView, PreMatchDelegate]
function onStop(state as Dictionary?) as Void       // controller.onAppExit()
```

### Ports (core, `Ports.mc`)

These are base classes with no-op bodies. Adapters and test fakes override them.

```monkeyc
class TimeSource   { function nowMs() as Number; }                          // System.getTimer()
class MetricsPort  { function read() as MetricsSnapshot; }                  // from Activity.Info + Sensor/Position
class RecorderPort {
  function create(fields as FieldSpec) as Boolean;  // createSession(SPORT_SOCCER, SUB_SPORT_GENERIC) + createField(s)
  function start() as Void;  function stop() as Void;  function addLap() as Void;
  function setLapFields(period as Number, stoppageSec as Number) as Void;
  function setSessionFields(halfLen as Number, numPeriods as Number, position as Number,
                            home as Number?, away as Number?) as Void;
  function save() as Boolean;  function discard() as Boolean;  function isRecording() as Boolean;
}
class GpsPort      { function enable() as Void; function disable() as Void; }
class AlertPort    { function endOfHalf() as Void; function goalTick() as Void; }
class KeyValueStore{ function getValue(k as String) as PropertyValueType?;
                     function setValue(k as String, v as PropertyValueType) as Boolean; }  // false on failure
```

`MetricsSnapshot` holds plain nullable values: `timerTimeMs`, `elapsedTimeMs`, `distanceM`, `hr`, `avgHr`, `maxHr`, `speedMps`, `maxSpeedMps`, `calories`, `gpsQuality` (Number, `Position.QUALITY_*`) and `hrSensorOk` (Boolean). `ActivityMetrics.read()` fills these from `Activity.getActivityInfo()` (`timerTime`, `elapsedTime`, `elapsedDistance`, `currentHeartRate`, `averageHeartRate`, `maxHeartRate`, `currentSpeed`, `maxSpeed`, `calories`). It uses `Position.getInfo().accuracy` for GPS quality, and in PreMatch it uses `Sensor.getInfo().heartRate` for HR status. A null `Activity.Info` gives a snapshot with all fields null.

### `MatchController` (core)

This is the single owner of match state and the only caller of ports.

```monkeyc
function initialize(rec as RecorderPort, met as MetricsPort, gps as GpsPort, alr as AlertPort,
                    time as TimeSource, settings as SettingsModel)
// intents from UI
function onButton() as Void            // dispatch by state: start / pause / resume / nextPeriod / leaveSummary
function onResumeTapped() as Void      // Paused -> Playing
function onStopTapped() as Void        // Paused -> Summary(STOPPED)
function onEndHalfConfirmed() as Void  // Playing|Paused -> Halftime | Summary(FINISHED)
function onEndMatchConfirmed() as Void // Halftime -> Summary(ENDED_AT_HALFTIME)
function endHalfDue() as Boolean       // Playing and clock >= Half Length (button prompt)
function onSummaryDone() as Void       // Summary -> SaveMenu
function onSaveChosen() as Boolean     // false = save failed, stay in SaveMenu
function onDiscardConfirmed() as Boolean
function onResumeChosen() as Void      // SaveMenu -> Playing (Halftime after ENDED_AT_HALFTIME)
function onGoal(home as Boolean) as Void
function onUndoGoal() as Boolean       // false = no goals
function setLocked(on as Boolean) as Void
function onAppExit() as Void
function tick() as Void                // 1 Hz; also called directly by tests
// read model for views
function getState() as MatchState.Id;  function getPeriod() as Number;
function clockMs() as Number;  function stoppageMs() as Number;
function periodPlayingMs() as Number;  function totalPlayingMs() as Number?;
function halftimeMs() as Number;  function snapshot() as MetricsSnapshot;
function periodStats() as Array<PeriodStats>;  function score() as ScoreTracker;
function isLocked() as Boolean;  function endReason() as MatchState.EndReason?;
function minNumPeriods() as Number     // used by SettingsMenu (Req 8.5)
```

Each intent first checks that it is valid in the current state (`MatchState.allows(state, intent)`). An intent that is not valid is a no-op and is logged at debug level. The controller then performs the port side effects in the order shown in the state diagram and changes the state last. It calls `WatchUi.requestUpdate()` through a callback set by `FutbolApp`. Screen switching, via `WatchUi.switchToView`, happens in a `ViewRouter` callback on state change, so the core never imports `WatchUi`.

### `MatchState` (core)

```monkeyc
module MatchState {
  enum Id { PRE_MATCH, PLAYING, PAUSED, HALFTIME, SUMMARY, SAVE_MENU }
  enum EndReason { STOPPED, FINISHED, ENDED_AT_HALFTIME }
  enum Intent { BUTTON, RESUME_TAP, STOP_TAP, END_HALF, SUMMARY_DONE, SAVE, DISCARD, RESUME, GOAL, UNDO, END_MATCH }  // END_MATCH: Halftime only
  function allows(s as Id, i as Intent) as Boolean
}
```

`DiscardConfirm` in the diagram is a `WatchUi.Confirmation` overlay on `SAVE_MENU`, not a separate `Id`.

### `MatchClock` (core)

```monkeyc
function initialize(time as TimeSource)
function reset() as Void                 // value 0, stopped
function start() as Void                 // startMs = now
function stop() as Void                  // accumulatedMs += now - startMs
function isRunning() as Boolean
function valueMs() as Number             // accumulatedMs + (running ? now - startMs : 0)
function stoppageMs(halfLengthMin as Number) as Number   // max(0, valueMs - halfLengthMin*60000)
```

When the user resumes after End Half in the last Period, the clock calls `start()` without `reset()`, so it continues from its frozen value (Req 6.8). `System.getTimer()` wraps after about 24.8 days, which is irrelevant for a single match.

The end-of-half alert state lives in the controller as `alertFired as Boolean`. On each `tick()`: if `!alertFired && clock.valueMs() >= halfLen*60000`, the controller calls `alerts.endOfHalf()` and sets `alertFired = true`. The flag resets at every kickoff, and also when Half Length is changed to a value greater than the current clock value. This gives exactly one alert per crossing, in any state that has the clock running (Req 4.2).

### `PeriodStatsAccumulator` (core)

```monkeyc
function beginPeriod(n as Number, m as MetricsSnapshot) as Void     // snapshot timerTime & distance baselines
function sample(m as MetricsSnapshot, timerRunning as Boolean) as Void  // HR sum/count, max HR, max speed
function reopen() as Void                                             // Req 6.8: continue the same record
function endPeriod(m as MetricsSnapshot, clockMs as Number, halfLenMin as Number) as PeriodStats
function current(m as MetricsSnapshot, clockMs as Number) as PeriodStats  // live, for Halftime/Summary
```

- `playingMs = min(clockMs, m.timerTimeMs - baseTimerMs)`. A null `timerTimeMs` is treated as no progress.
- `distanceM = m.distanceM - baseDistanceM`, or null if either value is null.
- `sample` ignores samples when `timerRunning` is false (Req 5.2) and ignores null HR or speed values.
- `avgHr = round(hrSum / hrCount)`, or null if `hrCount == 0`. `maxHr` and `maxSpeed` are null until the first valid sample (Req 5.5).
- Missing data is null, never zero. When `playingMs == 0`, distance, average HR, max HR and max speed are reported as null (Req 5.6).
- At most Number of Periods records are kept. Records are allocated as Periods start, up to 4 (Req 5.4).

### `SettingsModel` (core, uses `KeyValueStore`)

```monkeyc
function initialize(store as KeyValueStore)
function load() as Void                                  // invalid/missing -> default (Req 8.4, 11.2)
function halfLength() as Number;  function setHalfLength(v) as Boolean      // false = rejected, unchanged
function numPeriods() as Number;  function setNumPeriods(v, minAllowed as Number) as Boolean
function position() as Number;    function setPosition(v) as Boolean
function scoreEnabled() as Boolean; function setScoreEnabled(v as Boolean) as Boolean
function reminderDismissed() as Boolean; function dismissReminder() as Void
function clockDown() as Boolean;  function setClockDown(v as Boolean) as Boolean  // "clockDown", default false (Req 8.8)
static function validHalfLength(v) as Boolean     // v instanceof Number && 1 <= v <= 60
static function validNumPeriods(v, min) as Boolean// v instanceof Number && max(1,min) <= v <= 4
static function validPosition(v) as Boolean       // v instanceof Number && 0 <= v <= 4
```

A setter validates the value, updates memory and then calls `store.setValue`. If the store write fails, the in-memory value is still used for this run and a "Not saved" toast is shown (see Error Handling).

### `ScoreTracker` (core)

```monkeyc
function addGoal(home as Boolean) as Void     // pushes to history (Array<Boolean>), capped at 255 per side
function undo() as Boolean                    // pops last; false if empty
function home() as Number;  function away() as Number
```

### `Format`, `Units`, `HrZones`, `Layout` (core)

```monkeyc
Format.mmss(ms as Number?) as String          // "--" for null; floor to seconds; "mm:ss", minutes >= 2 digits (e.g. "105:03")
Format.plusMmss(ms as Number) as String       // "+" + mmss(ms)
Format.displayClockMs(clockMs, halfMs, countDown) as Number  // countDown && clockMs < halfMs: ceil-to-second(halfMs - clockMs), else clockMs (Req 3.11)
Format.isCountingDown(clockMs, halfMs, countDown) as Boolean // countDown && halfMs > 0 && clockMs < halfMs: show the "▼ left" marker
Format.metric(v as Numeric?, decimals as Number) as String  // "--" for null
Units.distance(m as Float?, units as Number) as Float?   // UNIT_METRIC: km = m/1000; UNIT_STATUTE: mi = m/1609.344
Units.speed(mps as Float?, units as Number) as Float?    // km/h = mps*3.6; mph = mps*2.2369363
HrZones.zoneFor(hr as Number?, zones as Array<Number>?) as Number?  // zones = getHeartRateZones(HR_ZONE_SPORT_GENERIC)
Layout.rows(w as Number, h as Number, round as Boolean, fontHeights as Array<Number>) as Array<Row>
```

- `HrZones.zoneFor` returns 1–5, or null when `hr` is null, `zones` is null, `zones` is not 6 ascending values, or `hr < zones[0]`. HR above `zones[5]` returns 5.
- `Layout.rows` stacks rows vertically, centred, using the given font heights with 2 px gaps. For a round screen each `Row {y, height, maxWidth}` gets `maxWidth = 2·sqrt(r² − d²) − 2·margin`, where `d` is the distance from the centre to the row's furthest edge. For a rectangular screen it is `w − 2·margin`. If the rows do not fit, it returns null and the caller drops the lowest-priority row (time of day first, Req 3.10).
- Renderers draw text with `dc.getTextWidthInPixels`. If a value is wider than `maxWidth`, they drop to the next smaller font, but never below `FONT_NUMBER_MEDIUM` for the Match Clock and HR (Req 3.8). Screen shape comes from `System.getDeviceSettings().screenShape` (Req 3.7).

### `FitSchema` (core constants) and `SessionRecorder` (platform)

`FitSchema` defines the field ids, names, types and units listed in Data Models. `SessionRecorder.create()` calls `ActivityRecording.createSession({:name => "Soccer", :sport => ActivityRecording.SPORT_SOCCER, :subSport => ActivityRecording.SUB_SPORT_GENERIC})`. It then calls `session.createField(name, id, FitContributor.DATA_TYPE_UINT8|UINT16, {:mesgType => Fit.MESG_TYPE_LAP|MESG_TYPE_SESSION, :units => …})` for each field. The score fields are created only when score tracking is enabled. The values are set with `Field.setData()`.

`SPORT_SOCCER` and `SUB_SPORT_GENERIC` constant names come from `api.debug.xml` in SDK 9.3.0. Verify that they compile with `-l` typecheck. Some SDKs expose them as `Activity.SPORT_SOCCER`; in that case, adjust the import only.

### `Alerts` (platform)

`endOfHalf()` calls `Attention.vibrate([new Attention.VibeProfile(100, 1000), new Attention.VibeProfile(0, 300), new Attention.VibeProfile(100, 1000)])`. If `Attention has :playTone` and `tonesOn`, it also calls `Attention.playTone(Attention.TONE_ALARM)`. `goalTick()` is a single 150 ms vibration (Req 12.2/12.3). If `vibeOn` is false, both are silent.

### `GpsControl` (platform)

`enable()` calls `Position.enableLocationEvents(Position.LOCATION_CONTINUOUS, method(:onPosition))`, where `onPosition` is a no-op. The session records positions itself; the callback only keeps the GPS running. `disable()` calls `enableLocationEvents(Position.LOCATION_DISABLE, null)`. Both are idempotent and track an `enabled` flag.

### Views and delegates (UI)

| View | Shows | Delegate behaviour |
|---|---|---|
| `PreMatchView` | Title, GPS status (`--`/weak/OK from `gpsQuality`), HR status, Half Length × Periods, Every-Second reminder unless dismissed | Button → `onButton` (start). Tap on the reminder → `Confirmation("Don't show again?")` → `dismissReminder`. Hold → Settings menu. Back → exit app (no Session). |
| `DataPageView(page 0)` | Match Clock (count down before Half Length when the setting is on, with "▼ left" on the Stoppage row, Req 3.11), Stoppage "+mm:ss" when > 0, Period label (`1H`/`2H` when Number of Periods ≤ 2, else `P1..P4`), HR + zone, distance, score (if enabled), no-GPS and lock icons | Button → pause, or the "Half time?" prompt (Pause / End Half) once the half is due. Swipe up/down → page 1 (cyclic). Tap left/right half → `onGoal` (only if score enabled and unlocked). Hold → Match Menu, or unlock when locked. Back → consumed. |
| `DataPageView(page 1)` | Playing Time, speed, max speed, calories, time of day if it fits | Same as page 0, without goal taps. |
| `PausedView` | "Paused", Match Clock (via `Format.displayClockMs`; "▼ left" after the Period label while counting down, Req 3.11), Period, Stoppage, Playing Time. Top half "Resume", bottom half "Stop", separated by a horizontal line at h/2 | Button → resume. Tap y < h/2 → resume, else Stop (ignored if locked, Req 2.9). Hold → Match Menu, or unlock. Back → consumed. |
| `HalftimeView` | "Halftime", halftime duration (now − halftime start), completed Period's distance and Playing Time, avg HR when it fits; bottom hint: ACCENT play icon + "Press for 2nd half" ("Press for Period n" with more than 2 Periods) | Button → next Period. Hold → Match Menu (End Match, Settings, Lock; "End Half" hidden). Back → consumed. |
| `SummaryView(page i)` | Page 0: totals (Playing Time, Elapsed from `controller.summaryElapsedMs()`: frozen when the Match entered Summary via FINISHED or ENDED_AT_HALFTIME, live after STOPPED, cleared on Resume/reset (Req 6.11), distance, avg/max HR, max speed, calories, score if enabled). Pages 1..n: one per Period played (duration, Playing Time, distance, avg/max HR, max speed) | Swipe up/down → pages. Button or back → `onSummaryDone`. Taps ignored. |
| `SaveMenu` (`Menu2`) | Save / Discard / Resume | Save → `onSaveChosen`, then `Toast("Saved")` and switch to PreMatch. Discard → `Confirmation` → confirm `onDiscardConfirmed` / cancel stays. Resume → `onResumeChosen`. `onBack` overridden to do nothing. |
| `MatchMenu` (`Menu2`) | End Half (Playing/Paused), End Match (Halftime), Settings, Lock, Undo Goal (if score enabled) | End Half (labelled "End 1st half" / "End 2nd half", "End Period n" with more than 2 Periods; `Renderer.endHalfLabel`) → `Confirmation("End 1st half?")` → `onEndHalfConfirmed`. End Match → `Confirmation("End match?")` → `onEndMatchConfirmed` (same deferred pop). Button prompt (`Menu2` "Half time?"): Pause → pop, `onButton`; End Half → pop, `onEndHalfConfirmed`; back → pop. Undo Goal → `onUndoGoal`, toast "No goals" on false. Lock → `setLocked(true)`, then pop. Back → pop (Req 7.6). |
| `SettingsMenu` (`Menu2`) | Half Length, Position, Score tracking, Count down (`ToggleMenuItem`s) | Half Length → `Menu2` with the values 1..60 ("45 min"), focus on the current value. Position → `Menu2` None/GK/DEF/MID/FWD. Count down → `controller.applyClockDown(v)` (display only, no session fields; "Not saved" toast on a failed write). Back → pop. |

Half Length uses the `Menu2` list fallback: the earlier `WatchUi.Picker` could not be changed in the vivoactive3m simulator. Number of Periods is fixed at 2 and not user-settable in this version (`FutbolApp.onStart` corrects an older stored value); `SettingsModel` and `MatchController` keep 1–4 support. Out of scope / future: extra time / more Periods as a setting. The menus list only valid values, and the `SettingsModel` setter re-validates them (defence in depth, Req 8.2).

Lock handling is shared by every in-match delegate through a base class `MatchInputDelegate`:

- If `controller.isLocked()`, `onTap`, `onSwipe` and `onKey(KEY_ESC)` return `true` without acting (Req 7.4).
- `onKey(KEY_ENTER)` still calls `onButton()` in Playing and Paused, so pause and resume work while locked (Req 2.9, 7.4). In Halftime the button also starts the next Period.
- `onHold` while locked calls `setLocked(false)` with a short vibration. That is the deliberate unlock action (Req 7.5). It is tolerant of accidental taps because a tap is never a hold.

## Data Models

### Controller state

| Field | Type | Notes |
|---|---|---|
| `state` | `MatchState.Id` | Initial `PRE_MATCH` |
| `period` | Number | 0 in PreMatch, 1..numPeriods during a Match |
| `endReason` | `EndReason?` | Set on entering Summary; cleared on Resume, Save or Discard |
| `clock` | `MatchClock` | `accumulatedMs`, `startMs`, `running` |
| `alertFired` | Boolean | Per Period |
| `halftimeStartMs` | Number? | Set while in Halftime |
| `locked` | Boolean | Cleared on Summary and PreMatch |
| `stats` | `PeriodStatsAccumulator` | Holds an `Array<PeriodStats>`, size ≤ 4 |
| `score` | `ScoreTracker?` | Null if score tracking was off at match start |
| `fieldsCreated` | Dictionary | Which FIT fields exist in this Session |

### `PeriodStats`

| Field | Type | Unit | Null meaning |
|---|---|---|---|
| `period` | Number | — | never null |
| `durationMs` | Number | ms (Match Clock at end, includes stoppage) | never null |
| `stoppageMs` | Number | ms | never null (0 if none) |
| `playingMs` | Number | ms | never null (0 if paused throughout) |
| `distanceM` | Float? | m | no distance data, or `playingMs == 0` |
| `avgHr`, `maxHr` | Number? | bpm | no HR sample while the timer ran |
| `maxSpeedMps` | Float? | m/s | no speed sample while the timer ran |

### Settings (`Application.Storage` keys)

| Key | Type | Valid | Default |
|---|---|---|---|
| `halfLen` | Number | 1–60 | 45 |
| `numPeriods` | Number | 1–4 | 2 |
| `position` | Number | 0 None, 1 GK, 2 DEF, 3 MID, 4 FWD | 0 |
| `scoreOn` | Boolean | true/false | true |
| `remindOff` | Boolean | true/false | false |

A stored value that is missing, of the wrong type or out of range falls back to the default on `load()`. The stored value is left as it is and is overwritten on the next successful set.

### FIT Schema (`FitSchema.mc`, documented in `docs/fit-schema.md`)

The ids and names are fixed forever. A new field gets a new id, and an id is never reused.

| Id | Name | FIT message | Type | Units | Written | Value |
|---|---|---|---|---|---|---|
| 0 | `period` | lap | uint8 | — | before each `addLap()` and before `save()` | 1..4 |
| 1 | `stoppage_time` | lap | uint16 | s | same as above | `min(65535, stoppageMs/1000)` |
| 2 | `half_length` | session | uint8 | min | at start and on change | 1..60 (value at save) |
| 3 | `num_periods` | session | uint8 | — | at start and on change | 1..4 (value at save) |
| 4 | `position` | session | uint8 | — | at start and on change | 0 = not set, 1..4 |
| 5 | `home_score` | session | uint8 | — | on each goal or undo, if score was on at start | 0..255 |
| 6 | `away_score` | session | uint8 | — | same as `home_score` | 0..255 |

No record-level developer fields are written (Req 9.5). Native record fields (position, `enhanced_speed`, `heart_rate`, distance) come from the Session itself. The Session is created with `SPORT_SOCCER`/`SUB_SPORT_GENERIC` (Req 9.1).

## Correctness Properties

All properties are over the core layer, driven by fakes (`FakeTime`, `FakeMetrics`, `FakeRecorder`, `FakeGps`, `FakeAlerts`, `MemoryStore`). "Any sequence" means a generated sequence of intents and time advances. Each step advances fake time by 0–600 s and updates the fake metrics so that `timerTimeMs` advances only while `FakeRecorder` is started.

### Property 1: State machine validity

For any sequence of intents applied from PreMatch, the controller's state after each step is the target given by the state diagram, if `MatchState.allows(state, intent)` was true; otherwise state, period, clock and recorder calls are unchanged.
**Validates: Requirements 1.2, 2.1, 2.6, 2.7, 4.4, 4.7, 4.8, 6.1, 6.4, 7.1**

### Property 2: Recorder timer mirrors state

For any sequence, the fake recorder is started exactly when the state is Playing, and stopped in Paused, Halftime, Summary and SaveMenu. Every Playing↔Paused and Playing/Paused→Halftime transition produces exactly one stop or start call, and no `discard()` call is made unless Discard was confirmed.
**Validates: Requirements 2.1, 2.3, 2.6, 4.4, 4.6, 4.7, 9.2**

### Property 3: Match Clock independence from pauses

For any sequence in which a Period is in progress (Playing or Paused, or Summary/SaveMenu with endReason STOPPED), the Match Clock advances by exactly the elapsed fake time, whatever the number of pause/resume steps. In Halftime, and in Summary/SaveMenu with endReason FINISHED, it does not advance.
**Validates: Requirements 2.2, 4.6, 4.10, 6.7**

### Property 4: Playing Time bounded by Match Clock and frozen while paused

For any sequence and any Period, `0 ≤ periodPlayingMs ≤ clockMs`, and between any two steps where the state is not Playing, `periodPlayingMs` and `totalPlayingMs` do not change.
**Validates: Requirements 2.3, 4.6, 5.2**

### Property 5: Stoppage Time formula

For any clock value `c ≥ 0` and Half Length `L ∈ [1,60]`, `stoppageMs(L) = max(0, c − L·60000)`, and the stoppage counter is displayed iff the result is > 0.
**Validates: Requirements 2.4, 4.3**

### Property 6: End-of-half alert fires once per crossing

For any sequence within one Period (including pauses), `alerts.endOfHalf()` is called exactly once if the clock reached `L·60000` and never otherwise. After a Half Length change to a value above the current clock, it is called once more when that value is reached.
**Validates: Requirements 4.2, 8.5**

### Property 7: Exactly one lap per Period played

For any sequence ending in Save, or in an app exit during Halftime, `addLap()` is called `p − 1` times, where `p` is the last Period reached, and the saved FIT File has exactly `p` laps, Periods 1..p in order. Each `addLap` is preceded by `setLapFields(k, s)` with `k` the Period being closed. A Resume after End Half in the last Period adds no lap.
**Validates: Requirements 5.1, 5.3, 6.8, 9.3**

### Property 8: Resume after last End Half continues the clock

For any clock value `c` at End Half in the last Period, after Resume the clock reads `c` and then advances with time, the Period number is unchanged and the recorder is started.
**Validates: Requirements 6.7, 6.8**

### Property 9: Kickoff resets

For any transition Halftime→Playing, the Period number increments by 1, the clock reads 0 and runs, `alertFired` is false, and GPS is enabled.
**Validates: Requirements 4.7, 10.6**

### Property 10: GPS enablement by state

For any sequence, the fake GPS is enabled in Playing and Paused, disabled in Halftime and after Save, Discard or `onAppExit`.
**Validates: Requirements 6.5, 6.6, 10.6**

### Property 11: Settings validation

For any integer `v`, `setHalfLength(v)` succeeds iff `1 ≤ v ≤ 60`, and on failure the previous value is unchanged. The same holds for `setNumPeriods(v, min)` with `max(1,min) ≤ v ≤ 4`, and for `setPosition(v)` with `0 ≤ v ≤ 4`.
**Validates: Requirements 8.1, 8.2, 11.1**

### Property 12: Settings round-trip

For any valid settings values set on a `SettingsModel` backed by a `MemoryStore`, a new `SettingsModel` loaded from the same store returns the same values (half length, number of periods, position, score tracking, reminder dismissal, count down).
**Validates: Requirements 8.3, 9.6, 11.2**

### Property 13: Settings defaults on invalid storage

For any stored value per key that is missing, the wrong type (String, Float, Boolean or Array where a Number is expected) or out of range, `load()` yields that key's default (45, 2, None, on, not dismissed, count up).
**Validates: Requirements 4.1, 8.4, 11.2**

### Property 14: Number of Periods never below the current Period

For any Match state with current Period `k`, `minNumPeriods()` is `k` in Playing, Paused, Summary and SaveMenu and `k+1` in Halftime, and no successful `setNumPeriods` call leaves `numPeriods < k`.
**Validates: Requirements 8.5**

### Property 15: Missing data is null, not zero

For any sequence of metric samples in which HR (or speed, or distance) is null for every sample taken while the timer ran, the Period's `avgHr`/`maxHr` (or `maxSpeedMps`, or `distanceM`) is null. When `playingMs = 0`, all physical stats are null and `playingMs` formats as "00:00". When any valid sample exists, `avgHr` equals the rounded mean and `maxHr`/`maxSpeed` equal the maximum of the valid samples taken while the timer ran.
**Validates: Requirements 3.6, 5.2, 5.5, 5.6**

### Property 16: Score increment and undo

For any sequence of goals and undos, `home()` and `away()` equal the counts in the remaining history, and `undo()` on an empty history returns false and changes nothing. After each step the recorder's last `setSessionFields` call carries the current home and away values. With score tracking off, taps change nothing and no score field is created.
**Validates: Requirements 12.2, 12.3, 12.4, 12.5, 12.7**

### Property 17: Position recording

For any valid position `p`, the session `position` field written before `save()` equals `p` (0 for None), and no other controller output (clock, alerts, stats) differs between runs that differ only in `p`.
**Validates: Requirements 11.3, 11.4, 11.5**

### Property 18: Time formatting

For any `ms ≥ 0`, `Format.mmss(ms)` matches `^\d{2,}:[0-5]\d$`, and parsing it back gives `floor(ms/1000)` seconds. `Format.plusMmss(ms)` is `"+" + mmss(ms)`, and `Format.mmss(null)` is `"--"`.
**Validates: Requirements 2.4, 3.6, 4.3**

### Property 19: Unit conversion

For any `m ≥ 0` and `mps ≥ 0`, metric conversion gives `m/1000` km and `mps·3.6` km/h, and statute conversion gives `m/1609.344` mi and `mps·2.2369363` mph, within 1e-4 relative error. A null input gives null.
**Validates: Requirements 3.9**

### Property 20: Layout fits the screen

For any `w = h ∈ [208, 454]` with a round shape (and any `w, h ∈ [148, 454]` rectangular), and font heights in `[10, h/4]`, every row returned by `Layout.rows` satisfies: its rectangle `[(w − maxWidth)/2, y, maxWidth, height]` has all four corners inside the screen's circle (or rectangle), rows do not overlap, and `maxWidth > 0`. If no fit exists, the result is null. For the `vivoactive3m` font-height table (240×240 round), the primary and paused layouts are non-null.
**Validates: Requirements 3.7, 3.8, 6.9**

### Property 21: HR zone lookup

For any ascending 6-element zone array and any `hr`, `zoneFor` returns `z ∈ 1..5` with `zones[z−1] ≤ hr ≤ zones[z]` (5 when above the top). It returns null for `hr < zones[0]`, a null hr, or invalid zones.
**Validates: Requirements 3.3**

### Property 22: Lock gating

For any sequence of taps and swipes while `locked` is true, controller state, score and page index are unchanged. For any Physical Button press while locked in Playing or Paused, the transition is the same as unlocked.
**Validates: Requirements 2.9, 7.4**

## Error Handling

| Operation | Failure | Recoverable? | Caller gets | Log |
|---|---|---|---|---|
| `createSession` / `createField` | Throws (for example, another recording is active) or returns null | Recoverable | `create()` returns false. State stays PreMatch, toast "Can't start", GPS stays as it was | E |
| `session.start/stop/addLap` | Throws | Recoverable | Exception caught in the adapter. The controller still changes state, so the UI stays consistent; the FIT may miss one event | E |
| `session.save()` | Returns false or throws | Recoverable | `onSaveChosen` returns false. State stays SAVE_MENU, toast "Save failed", user can retry or Discard | E |
| `session.discard()` | Returns false or throws | Recoverable | Same pattern, toast "Discard failed" | E |
| `Activity.getActivityInfo()` | Returns null, or fields are null | Recoverable | Snapshot fields null. Views show "--" (Req 3.6), and stats skip the sample | none |
| `Position` no fix | `accuracy < QUALITY_POOR` | Recoverable | "no GPS" icon on Data Pages; recording continues (Req 1.5) | none |
| HR zones unavailable | `getHeartRateZones` returns null or invalid | Recoverable | `zoneFor` returns null; only HR is shown (Req 3.3) | none |
| `Storage.getValue` | Missing, wrong type or out of range | Recoverable | Default used (Req 8.4) | W |
| `Storage.setValue` | Throws (for example, storage full) | Recoverable | Setter returns true (the value applies for this run), and a "Not saved" toast is shown | E |
| Invalid setting from the UI | Out of range | Recoverable | Setter returns false, value unchanged (Req 8.2). The value menus never offer such values | W |
| Intent not valid in the current state | For example, End Half in Halftime | Recoverable | No-op | D |
| `Attention.playTone` missing or tones off | — | Recoverable | Vibrate only | none |
| App stopped by the system mid-match (`onStop`) | Low battery or another app | Fatal for the Match | `onAppExit`: if the Session is recording or paused, set the final fields, `stop()`, then `save()`, so the match is kept rather than lost. Then disable GPS | W |
| Out of memory, watchdog | Uncatchable in Monkey C | Fatal | App crash; the watch keeps the partial FIT as an unsaved activity (device behaviour, unverified) | — |

Logging is via `System.println` with an `E/`, `W/`, `I/` or `D/` prefix. It reaches `GARMIN/APPS/LOGS/<APP>.TXT` only when that file exists on the watch. `D/` lines are compiled only in debug builds (`(:debug)` annotation). A debug build also logs `System.getSystemStats().usedMemory` peaks each minute, for the Req 10.5 check.

Invariant ownership:

- **State transition validity**: `MatchController` with `MatchState.allows`. It is the single writer of state.
- **Settings ranges**: `SettingsModel`, which is the only path to storage. The UI pre-filters values too, but is not trusted.
- **Playing Time ≤ Match Clock and null-not-zero stats**: `PeriodStatsAccumulator`, the only producer of `PeriodStats`.
- **FIT field ids**: `FitSchema` constants, the only source used by `SessionRecorder`.

## Testing Strategy

**Build gates (Linux, every change).**

```
monkeyc -d vivoactive3m -f monkey.jungle -o bin/futbol.prg -y developer_key.der -l 2
monkeyc -d vivoactive3m -f monkey.jungle -o bin/futbol-test.prg -y developer_key.der -l 2 --unit-test
```

`-l 2` is the informative typecheck level, which is stricter than the default (Req 10.4). Verify the flag spelling against `monkeyc --help` in SDK 9.3.0. API-level compliance (Req 10.2) is enforced by the compiler with `minApiLevel="3.2.0"` and the device's API level. Calls guarded by `has` are listed in the code. A grep in review confirms that no 3.3+ symbols are used.

**Unit and property tests (Run No Evil).** Tests live in `test/`, and every test function is annotated `(:test)` with the signature `function name(logger as Test.Logger) as Boolean`. Release builds strip them. They cover only the core layer plus fakes. `Fakes.mc` holds `FakeTime`, `FakeMetrics`, `FakeRecorder` (records the call log and fields), `FakeGps`, `FakeAlerts` and `MemoryStore`.

Monkey C has no property-based testing library, so `test/Prng.mc` provides a seeded generator:

```monkeyc
(:test) class Prng {
  private var _s as Long;
  function initialize(seed as Number) { _s = seed.toLong(); }
  function next() as Number {               // LCG, mod 2^31, 64-bit math to avoid overflow
    _s = (_s * 1103515245l + 12345l) % 2147483648l; return _s.toNumber();
  }
  function intIn(lo as Number, hi as Number) as Number { return lo + next() % (hi - lo + 1); }
  function bool() as Boolean { return next() % 2 == 0; }
  function pick(a as Array) as Object { return a[intIn(0, a.size() - 1)]; }
}
```

Each property test:

- runs at least 100 iterations, with seed = iteration index plus a fixed base, so it is reproducible;
- generates its inputs or intent sequences (up to 40 steps);
- on failure, logs the seed and step with `logger.error` and returns false.

Every test starts with the tag comment `// Feature: futbol-activity-tracker, Property N: <title>`. Long state-machine properties (1–4, 7, 8, 10, 14) are split into several `(:test)` functions over different seed ranges, so each stays under the simulator watchdog limit. Example-based tests cover the specific cases: defaults 45/2, Paused Screen tap halves at y = h/2 ± 1, "No goals", the Period labels `1H`/`2H`/`P3`, and "105:03".

**Running the tests.** Tests execute inside the Connect IQ simulator (`connectiq &` then `monkeydo bin/futbol-test.prg vivoactive3m -t`), and it cannot run natively on this host (glibc 2.26, no display). Primary route: an Ubuntu 22.04 Docker container with Xvfb, the SDK and the device files mounted, run headless (`xvfb-run`). This is unverified; the first implementation task proves or rejects it. Fallback: run the same two commands on the user's Mac with the macOS SDK. Either way, compiling the `--unit-test` build on Linux is a required gate.

**What is not unit tested.** Views, delegates, `Menu2` flows and the platform adapters are kept thin and are covered by the on-device checklist below. Layout correctness is unit tested through `Layout.rows` (Property 20). A visual check on the watch confirms there is no clipping (Req 3.8, 6.9).

**On-device field test checklist** (sideload `bin/futbol.prg` into `GARMIN/APPS` over MTP; delete the old `.prg` first):

1. Req 10.8: the app appears in the apps list and launches to PreMatch, showing GPS and HR status.
2. Input mapping: confirm the button arrives as `KEY_ENTER`, that hold opens the Match Menu, and that swipe right during a Match does not exit. Lock blocks taps and swipes, the button still pauses, and hold unlocks.
3. Req 10.7: a full 2 × 45 min match with Halftime, at least 1 minute of Stoppage Time per half and at least 3 substitution pauses. There is no crash. The alert vibrates at 45:00 while paused. Check `usedMemory` peaks in the log are ≤ 75% of the `compiler.json` limit (Req 10.5).
4. Summary pages fit the screen, then Save shows "Saved", and the app returns to PreMatch.
5. Req 9.7: sync, then Export Original from connect.garmin.com, then decode with a small Node script using `@garmin/fitsdk` (kept in `tools/fit-check/`). Assert: the mean record interval is about 1 s with positions while playing; the lap count equals the Periods played; there are timer stop/start events at each substitution and at Halftime; fields 0–6 are present as configured; sport is soccer. The activity shows a map (heat map expected) in Garmin Connect Android.
6. Discard path: confirm and cancel both behave as specified, and no activity appears after a confirmed discard.
7. Repeat steps 3 and 5 after any change to `SessionRecorder`, `GpsControl` or `MatchController` recording calls.

**Phase 2 (later).** The PWA's pure functions (lap splitting, sprint detection, zone time, Smart-recording detection) are tested with Vitest plus fast-check properties, using real exported FIT fixtures from the field test as golden inputs.
