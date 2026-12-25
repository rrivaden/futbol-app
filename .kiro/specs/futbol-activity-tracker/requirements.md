# Requirements Document

Scope: Garmin app only. Cross-platform work continues in `.kiro/specs/multi-platform-watch-apps/`.

## Introduction

Futbol Activity Tracker is a Garmin Connect IQ watch-app, written in Monkey C. Its primary target is the user's Garmin vívoactive 3 Music (SDK product id `vivoactive3m`). It records a soccer match as a native Garmin Soccer activity that syncs to Garmin Connect, the same way the reference app "Soccer Fitness Tracker" does. On top of that it adds soccer-specific match structure: halves, halftime, end-of-half alerts, stoppage time, substitution pauses, per-half physical stats and a post-match summary.

The main goal is to track the player's physical activity during a match: playing time, heart rate, distance, speed, calories and GPS track. Two clocks run side by side. The Match Clock follows the game. The Session timer follows the player and records only the time they are on the pitch. Team score tracking (Requirement 12) and the player Position setting (Requirement 11) are lower priority. They are part of the MVP but can be dropped without affecting the other requirements.

The MVP is the watch app (Requirements 1–12). Phase 2 (Requirement 13) is a post-match analysis view on the user's Android phone, with a heat map and soccer stats. Phase 2 is not part of the MVP, but the MVP records the data it needs (Requirement 9). The approach comes from `.agents/tasks/phase2-heatmap-android-research.md`.

Device constraints for the primary target (from `.agents/tasks/garmin-futbol-feasibility-report.md`): maximum Connect IQ API level 3.2, a 240×240 round MIP 64-color touchscreen, one physical button, GPS, wrist HR, and about 124 KB of watch-app memory (unverified). The app is built with the Connect IQ SDK 9.3.0 `monkeyc` CLI on a remote Linux build host, where no simulator is available. It is sideloaded as a `.prg` into `GARMIN/APPS` over MTP from the user's Mac.

Assumptions:
- `vivoactive3m` is the primary target. It must work first, and it is the only device tested in the MVP. The layout adapts to the screen size and shape, so more devices can be added to the manifest later without redesign.
- Halftime is a pause, not active time. The Session timer is paused, nothing is recorded, and Halftime shows as a gap in Garmin Connect. The activity's elapsed time still includes it.
- When the player is substituted off, they pause the Session timer with the Physical Button, and resume it when they come back on. This can happen any number of times per half. Bench time is not recorded.
- Each new Period starts with the player active. A player who starts a Period on the bench presses the Physical Button once to pause.
- Per-half stats are recorded by marking one lap per half, plus FitContributor fields where a lap field is not enough.
- The watch's user profile (age, weight, max HR, resting HR, HR zones) supplies calorie and HR-zone calculations. The profile comes from the watch and Garmin Connect, so the user should keep max HR and resting HR accurate there. The App does not collect profile data, except the optional Position setting (Requirement 11), which does not affect any calculation.
- The user sets the watch's Data Recording option to "Every Second" once (Settings → System → Data Recording). The App cannot read or change this setting. It is needed for Phase 2 heat maps and sprint detection.

## Glossary

- **App**: the Futbol Activity Tracker Connect IQ watch-app.
- **Primary Target**: the `vivoactive3m` device. The MVP must work and is tested on it.
- **Session**: the `Toybox.ActivityRecording` session the App creates with `sport = SPORT_SOCCER`.
- **Session timer**: the Session's activity timer. It runs only while the player is active and is paused when the player is substituted off and during Halftime.
- **Match**: one recorded game, from first start to save or discard. It consists of one or more Periods.
- **Period / Half**: one regulation segment of play. Its length is the configured Half Length.
- **Half Length**: the configured regulation duration of one Period, in minutes (default 45).
- **Number of Periods**: the configured number of Periods in a Match (default 2).
- **Halftime**: the state between two Periods. The Session timer is paused and the Match Clock is stopped.
- **Match Clock**: the game time of the current Period. It counts up from 00:00 at the Period's kickoff and keeps running whether or not the player is paused, until the user ends the Period.
- **Stoppage Time**: Match Clock time in a Period after its Half Length has elapsed. It is shown as a separate "+mm:ss" counter.
- **Playing Time**: the time the player has been active, which is the Session timer's time. It excludes paused (bench) time and Halftime. It is tracked for the whole Match and for each Period ("minutes played").
- **Period Duration**: the Match Clock value when the Period ends, including Stoppage Time.
- **Elapsed Time**: the total wall-clock time since the Session started, including paused time and Halftime.
- **Paused Screen**: the screen shown while the Session timer is paused within a Period. It has a "Resume" control on the top half and a "Stop" control on the bottom half.
- **Data Page**: one full-screen live-metrics view. The user moves between Data Pages by swiping.
- **Match Menu**: the `WatchUi.Menu2` menu that holds match actions and settings.
- **Physical Button**: the single hardware button on the vívoactive 3 Music.
- **Lock**: a state in which taps and swipes on the touchscreen are ignored.
- **Summary Screen**: the post-match screen that shows totals and per-Period stats before save or discard.
- **FIT File**: the activity file the Session writes. Garmin Connect imports it when the watch syncs.
- **FIT Schema**: the fixed, documented set of FitContributor fields the App writes (Requirement 9).
- **HR Zone**: the heart-rate zone (1–5) from the user's profile zones (`UserProfile.getHeartRateZones`).
- **Position**: the optional player position setting: None, GK, DEF, MID or FWD (Requirement 11).
- **Phase 2**: work after the MVP. It covers the post-match analysis view on the phone (Requirement 13).
- **Analysis View**: the Phase 2 client-side web app (PWA) that reads an exported FIT File and shows a heat map and soccer stats.

## Requirements

### Requirement 1: Record a native Soccer activity

**User Story:** As a player, I want to start and record a Soccer activity on my watch, so that my match appears in Garmin Connect like a built-in activity.

#### Acceptance Criteria

1. WHEN the App starts, THE App SHALL show a pre-match screen. It SHALL show the GPS status and the HR sensor status, and it SHALL NOT start recording.
2. WHEN the user presses the Physical Button on the pre-match screen, THE App SHALL create and start a Session with `sport = SPORT_SOCCER`, start Period 1, and start both the Match Clock and the Session timer.
3. THE Session SHALL record GPS position, heart rate, distance, speed and calories to the FIT File while the Session timer runs.
4. WHEN a saved Match is synced, THE activity SHALL appear in Garmin Connect as a Soccer activity with time, distance, HR, speed, calories and a GPS map.
5. IF the GPS has no fix when the user starts the Match, THEN THE App SHALL still start recording. It SHALL show a "no GPS" indicator until a fix is acquired.
6. THE only ways to end a Match SHALL be "Stop" (Requirement 2), "End Half" in the last Period (Requirement 4) or "End Match" in Halftime (Requirement 7.8), each followed by Save or Discard (Requirement 6).

### Requirement 2: Substitutions, Paused Screen and Stop

**User Story:** As a player who can be substituted in and out at any moment, I want to pause my activity when I go to the bench and resume it when I come back on, so that only my time on the pitch is recorded while the game clock keeps running.

#### Acceptance Criteria

1. WHILE a Period is in progress and the Session timer is running, WHEN the user presses the Physical Button, THE App SHALL pause the Session timer and show the Paused Screen.
2. WHILE the Session timer is paused within a Period, THE Match Clock SHALL keep running.
3. WHILE the Session timer is paused, THE App SHALL NOT record any data to the FIT File, and Playing Time SHALL NOT advance.
4. THE Paused Screen SHALL show a "Paused" label, the running Match Clock, the current Period, the Stoppage Time counter when the Match Clock is past the Half Length, and the Playing Time.
5. THE Paused Screen SHALL show a "Resume" control on the top half of the screen and a "Stop" control on the bottom half.
6. WHEN the user taps "Resume", or presses the Physical Button on the Paused Screen, THE App SHALL resume the Session timer and return to the primary Data Page.
7. WHEN the user taps "Stop", THE App SHALL show the Summary Screen and then the Save / Discard / Resume options (Requirement 6).
8. THE user SHALL be able to pause and resume any number of times in each Period.
9. WHILE the Lock is on, THE App SHALL ignore taps on the Paused Screen. The Physical Button SHALL still resume the Session timer.

### Requirement 3: Live physical-activity Data Pages

**User Story:** As a player, I want to see my physical metrics at a glance during play, so that I can manage my effort.

#### Acceptance Criteria

1. WHILE a Match is in progress, THE App SHALL show a primary Data Page with the Match Clock, the current Period (for example "1H"/"2H", or "P3" when there are more than 2 Periods), the current heart rate and the total distance.
2. WHILE a Match is in progress, THE App SHALL provide at least one more Data Page. It SHALL show the Playing Time, current speed, maximum speed and calories.
3. WHERE profile HR zones are available, THE App SHALL show the current HR Zone next to the heart rate. IF they are not available, THEN THE App SHALL show only the heart rate.
4. WHEN the user swipes up or down on a Data Page, THE App SHALL show the next or previous Data Page, cyclically.
5. THE App SHALL refresh live metrics at least once per second while a Period is in progress, including while paused.
6. IF a metric has no value (for example no HR reading or no GPS speed), THEN THE App SHALL show "--" for that metric and SHALL NOT crash.
7. THE App SHALL compute layout positions from the screen's width, height and shape (`dc.getWidth()`, `dc.getHeight()`, `System.getDeviceSettings().screenShape`) and SHALL NOT hard-code the screen size.
8. ON the Primary Target, THE Data Pages SHALL fit every value inside the 240×240 round display without clipping. Primary values (Match Clock, HR) SHALL use a font no smaller than the device's `FONT_NUMBER_MEDIUM`.
9. THE App SHALL show distance and speed in the unit system from the watch's device settings (metric or statute).
10. WHERE space permits, THE App MAY show the time of day on a Data Page.
11. WHERE the "Count down" setting is on (Requirement 8.8), THE primary Data Page and the Paused Screen SHALL show the Match Clock as the time remaining until Half Length (rounded up to the second, so "45:00" at kickoff), marked so it reads as a countdown (for example "▼ left"). From Half Length on they SHALL show the count-up value with the Stoppage Time counter, as with the setting off. The setting changes the display only: the ring, Halftime, Summary, alerts and FIT data are unchanged.

### Requirement 4: Halves, Halftime, Match Clock and end-of-half alerts

**User Story:** As a player, I want the watch to track halves and tell me when a half's regulation time is up, even when I am on the bench, so that I can follow the match structure without watching the clock.

#### Acceptance Criteria

1. THE App SHALL use a Half Length of 45 minutes unless the user changes it in settings, and a Number of Periods of 2 (fixed in this version, see Requirement 8).
2. WHEN the Match Clock reaches the Half Length, THE App SHALL vibrate the watch and play a tone. If the user has disabled tones on the device, it SHALL only vibrate. THE alert SHALL fire whether or not the Session timer is paused.
3. WHILE the Match Clock is past the Half Length, THE App SHALL keep the Period running and show a Stoppage Time counter ("+mm:ss") next to the Match Clock. Stoppage Time SHALL follow the Match Clock, not the Session timer.
4. WHEN the user chooses "End Half" from the Match Menu, confirms it, and the current Period is not the last, THE App SHALL stop the Match Clock, close the Period's lap, pause the Session timer (if it is running) and enter Halftime.
5. WHILE in Halftime, THE App SHALL show a Halftime screen. It SHALL show the elapsed halftime duration and the completed Period's distance and Playing Time (minutes played).
6. WHILE in Halftime, THE Session timer SHALL stay paused, THE App SHALL NOT record any data, and the Match Clock SHALL stay stopped.
7. WHILE in Halftime, WHEN the user presses the Physical Button, THE App SHALL start the next Period, reset the Match Clock to 00:00 and start it, resume the Session timer and start a new lap.
8. WHEN the user chooses "End Half" during the last Period and confirms it, THE App SHALL stop the Match Clock, close the final lap, stop the Session timer and show the Summary Screen, followed by the Save / Discard / Resume options (Requirement 6).
9. THE App SHALL NOT end a Period automatically. A Period ends only when the user does it.
10. THE Match Clock SHALL run from the kickoff of a Period until the user ends that Period, regardless of whether the Session timer is paused.

### Requirement 5: Per-Period physical stats

**User Story:** As a player, I want my stats split by half, so that I can compare my effort and minutes played in each half.

#### Acceptance Criteria

1. WHEN a Period ends, THE App SHALL mark a lap on the Session, so that each Period is one lap in the FIT File and in Garmin Connect.
2. THE App SHALL compute these values for each Period: Period Duration (including Stoppage Time), Playing Time (minutes played), distance, average HR, maximum HR and maximum speed. These values SHALL cover only the time the Session timer was running.
3. THE App SHALL record each Period's number and Stoppage Time in the FIT File as lap-level FitContributor fields, as defined in the FIT Schema (Requirement 9).
4. THE App SHALL keep per-Period stats in memory for the Summary Screen for up to the configured Number of Periods.
5. IF HR or speed data is missing for a whole Period, THEN THE App SHALL record and show that stat as empty ("--") and SHALL NOT record it as zero.
6. IF the player was paused for a whole Period, THEN THE App SHALL show a Playing Time of 00:00 for that Period and "--" for its other physical stats.

### Requirement 6: Post-match Summary, Save and Discard (MVP, physical-activity focus)

**User Story:** As a player, I want to review my match totals and per-half stats before saving, so that I can check the recording and decide whether to keep it.

#### Acceptance Criteria

1. WHEN the user taps "Stop" on the Paused Screen, ends the last Period with "End Half", or chooses "End Match" in Halftime, THE App SHALL show the Summary Screen before any save or discard.
2. THE Summary Screen SHALL show totals: Playing Time, Elapsed Time, distance, average HR, maximum HR, maximum speed and calories.
3. THE Summary Screen SHALL show each Period's Period Duration, Playing Time, distance, average HR, maximum HR and maximum speed. When they do not fit on one page, they SHALL be on swipeable pages.
4. WHEN the user leaves the Summary Screen, THE App SHALL show "Save", "Discard" and "Resume" options.
5. WHEN the user chooses "Save", THE App SHALL stop the Session, save it, show a "Saved" confirmation message, disable GPS, and return to the pre-match screen.
6. WHEN the user chooses "Discard", THE App SHALL ask for confirmation. WHEN the user confirms, THE App SHALL stop the Session, discard it, write no activity, and return to the pre-match screen. Cancel SHALL return to the Save / Discard / Resume options.
7. WHEN the user chooses "Resume" after "Stop", THE App SHALL resume the Session timer and return to the primary Data Page. The Match Clock SHALL have kept running since the Period was not ended.
8. WHEN the user chooses "Resume" after "End Half" in the last Period, THE App SHALL reopen the last Period: the Match Clock SHALL continue from the value it had when the Period ended, the Session timer SHALL resume, and a new lap SHALL NOT be added for that Period.
9. ON the Primary Target, THE Summary Screen SHALL fit inside the 240×240 round display without clipping.
10. WHEN the user chooses "Resume" after "End Match" in Halftime, THE App SHALL return to Halftime after the same Period: the Session timer and the Match Clock SHALL stay stopped, GPS SHALL stay off, no lap SHALL be added, and the halftime duration SHALL continue from the value it had when "End Match" was chosen.
11. WHEN the Match ended with "End Half" in the last Period or "End Match" in Halftime, THE Summary Screen's Elapsed Time SHALL be the value at the moment the Match ended and SHALL NOT grow while the Summary Screen or the Save / Discard / Resume options are shown. After "Stop" (whose Match Clock keeps running) it SHALL show the live value. "Resume" SHALL clear the frozen value.

### Requirement 7: Controls and accidental-input protection

**User Story:** As a player, I want controls that work with one button and the touchscreen and are hard to trigger by accident, so that contact or sweat does not ruin my recording.

#### Acceptance Criteria

1. THE Physical Button SHALL act as start (pre-match), pause (during a Period while playing, before the half is due; see 7.7), resume (on the Paused Screen) and start next Period (Halftime).
2. THE App SHALL give access to the Match Menu during a Match through an input available on the vívoactive 3 Music. The Match Menu SHALL contain at least "End Half", "Settings" and "Lock". It SHALL also contain "Undo Goal" when Requirement 12 is implemented. Save and Discard SHALL be offered only through the Stop / End Half flow (Requirement 6).
3. WHEN the user chooses "End Half", THE App SHALL ask for confirmation before acting. Cancel SHALL leave the Match unchanged. The Match Menu item, the "Half time?" prompt item and the confirmation SHALL name the Period being ended: "End 1st half" / "End 2nd half" and "End 1st half?" / "End 2nd half?" with 2 Periods, "End Period n" / "End Period n?" with more.
4. THE App SHALL provide a Lock that the user can turn on during a Match. WHILE locked, THE App SHALL ignore taps and swipes, show a lock indicator, and still let the Physical Button pause and resume the Session timer.
5. WHILE locked, THE App SHALL require a deliberate action (for example a long press, or the Physical Button followed by a confirmation) to unlock.
6. WHEN the user swipes right (back) during a Match, THE App SHALL NOT exit, stop or discard the Session. On a Data Page it SHALL do nothing. On a sub-screen (menu, Settings) it SHALL return to the previous screen.
7. WHILE playing, WHEN the Match Clock has reached Half Length and the user presses the Physical Button, THE App SHALL show a "Half time?" prompt with "Pause" and "End Half" instead of pausing, even when locked. "Pause" SHALL pause as in 7.1; "End Half" SHALL end the Period as a confirmed "End Half" (Requirement 4.4, 4.8) with no further confirmation, since choosing it in the prompt is the confirmation; back SHALL close the prompt and leave the Match unchanged. "End Half" in the Match Menu (with confirmation, 7.3) SHALL stay available.
8. WHILE in Halftime, THE Match Menu SHALL contain "End Match" (and not "End Half"). WHEN the user chooses it, THE App SHALL ask "End match?" for confirmation; on confirm it SHALL end the Match after the Period just completed and show the Summary Screen (Requirement 6) with only the Periods played; the recording SHALL have exactly that many laps. Cancel SHALL leave the Match unchanged.

### Requirement 8: Settings

**User Story:** As a player, I want to set the half length, so that the app fits my league's format.

#### Acceptance Criteria

1. THE App SHALL provide a setting for Half Length (whole minutes, 1–60, default 45). Number of Periods is fixed at 2 in this version and is not user-settable; the App SHALL correct any other stored value to 2 at start. (The core still validates 1–4 so extra time can reuse it later.)
2. THE App SHALL reject values outside these ranges and keep the previous value.
3. WHEN the user changes a setting, THE App SHALL save it with `Application.Storage`, and the value SHALL still be there after the App is restarted.
4. IF a stored setting is missing or invalid, THEN THE App SHALL use the default value.
5. WHEN the user changes Half Length during a Match, THE App SHALL apply it to the current and later Periods. WHEN Number of Periods is changed during a Match (core only; no user setting in this version), the new value SHALL NOT be lower than the current Period number.
6. WHERE Requirement 11 is implemented, THE App SHALL provide the Position setting.
7. WHERE Requirement 12 is implemented, THE App SHALL provide a setting to turn score tracking on or off (default on).
8. THE App SHALL provide a "Count down" setting (on/off, default off) for the Match Clock display (Requirement 3.11). It SHALL apply at once, also during a Match, and SHALL NOT change any session field.

### Requirement 9: Recording data for post-match analysis

**User Story:** As a player, I want the watch to record my match in a form that supports a heat map and per-half analysis later, so that Phase 2 can be built without changing how matches are recorded.

#### Acceptance Criteria

1. THE App SHALL create the Session with `sport = SPORT_SOCCER` and `subSport = SUB_SPORT_GENERIC`, and SHALL keep location events enabled while the Session timer runs, so that every FIT record has position, speed, heart rate and distance when available.
2. THE App SHALL use Session timer stop/start (not discard) for substitution pauses and Halftime, so that the FIT File contains timer stop/start events at each pause and resume.
3. THE App SHALL mark exactly one lap per Period (Requirement 5.1).
4. THE App SHALL write this FIT Schema with fixed field ids and names, documented in the repository:
   - lap-level `period` (uint8) and `stoppage_time` (uint16, seconds);
   - session-level `half_length` (uint8, minutes) and `num_periods` (uint8);
   - session-level `position` (uint8 enum, 0 = not set), WHERE Requirement 11 is implemented;
   - session-level `home_score` and `away_score` (uint8), WHERE Requirement 12 is implemented.
5. THE App SHALL NOT write record-level (per-second) FitContributor fields in the MVP.
6. THE App SHALL show a reminder on the pre-match screen: "Tip: set Recording to Every Second" (a short form, so it fits the round screen with "Press to start" below it). WHEN the user dismisses it with "Don't show again", THE App SHALL store that choice with `Application.Storage` and not show it again.
7. WHEN a real Match recorded on the Primary Target with Every Second recording is exported with Export Original from connect.garmin.com and decoded with `@garmin/fitsdk`, THE FIT File SHALL contain: records about every 1 second with positions while playing, one lap per Period, timer stop/start events at each substitution and at Halftime, and every FIT Schema field the App writes. THE same Match SHALL show a map (heat map expected) in Garmin Connect on Android. This field test SHALL be repeated after any change to the recording code.

### Requirement 10: Platform, build and resource constraints (non-functional)

**User Story:** As the developer, I want the app to build with the CLI toolchain and run within the watch's limits, so that the user can sideload and use it on their vívoactive 3 Music, and more devices can be added later.

#### Acceptance Criteria

1. THE App manifest SHALL be a watch-app with `minApiLevel="3.2.0"`. For the MVP its product list SHALL contain `vivoactive3m`. Adding more products later SHALL need only manifest changes and testing, not layout changes (Requirement 3.7).
2. THE App SHALL use no Connect IQ API introduced after API level 3.2.
3. THE App manifest SHALL request only the `Fit`, `Positioning`, `Sensor`, `FitContributor` and `UserProfile` permissions (`UserProfile` reads the HR zones, Requirement 3.3).
4. THE App SHALL build without errors using `monkeyc -d vivoactive3m -f monkey.jungle -o bin/futbol.prg -y developer_key.der` (SDK 9.3.0), and with `monkeyc --typecheck` enabled at least at the default level.
5. THE App SHALL stay within the device's watch-app memory limit throughout a full Match. Peak memory SHALL be at most 75% of the limit given in the device's `compiler.json`. It SHALL use no custom bitmaps larger than icons.
6. THE App SHALL enable GPS location events only while a Session is in a Period (recording or paused). It SHALL disable them during Halftime, when the Session is saved or discarded, and when the App exits.
7. THE App SHALL record a full 2 × 45 minute Match, plus Halftime, Stoppage Time and several substitution pauses, without crashing.
8. WHEN the `.prg` is copied into `GARMIN/APPS` over MTP, THE App SHALL appear in the watch's apps list and launch.

### Requirement 11: Player Position (OPTIONAL, lower priority)

**User Story:** As a player, I want to optionally record the position I played, so that I can compare matches by position later.

#### Acceptance Criteria

1. THE App SHALL provide an optional Position setting with the values None, GK, DEF, MID and FWD. The default SHALL be None.
2. WHEN the user changes Position, THE App SHALL save it with `Application.Storage`, and the value SHALL still be there after the App is restarted. IF the stored value is missing or invalid, THEN THE App SHALL use None.
3. WHERE Position is not None, THE App SHALL write it to the FIT File as the session-level `position` field of the FIT Schema (Requirement 9.4).
4. WHERE Position is None, THE App SHALL NOT write the `position` field, or SHALL write 0 (not set).
5. THE Position setting SHALL NOT affect any calculation, alert or display other than the Settings screen.

### Requirement 12: Team score tracking (NICE-TO-HAVE, lower priority)

**User Story:** As a player, I want to record goals for my team and the opponent, so that the final score is saved with my activity.

#### Acceptance Criteria

1. WHERE score tracking is enabled, THE primary Data Page SHALL show the home–away score.
2. WHERE score tracking is enabled and the Lock is off, WHEN the user taps the left half of the primary Data Page, THE App SHALL add one goal to home, give a short vibration, and update the display.
3. WHERE score tracking is enabled and the Lock is off, WHEN the user taps the right half of the primary Data Page, THE App SHALL add one goal to away, give a short vibration, and update the display.
4. WHEN the user chooses "Undo Goal" from the Match Menu, THE App SHALL remove the most recent goal. IF no goals have been recorded, THEN THE App SHALL do nothing and show "No goals".
5. THE App SHALL write the current home and away scores to the FIT File as the session-level `home_score` and `away_score` fields of the FIT Schema (Requirement 9.4). The final values SHALL be in the saved activity.
6. THE Summary Screen SHALL show the final score WHERE score tracking is enabled.
7. IF score tracking is disabled, THEN taps SHALL NOT change any score and THE App SHALL NOT show score elements.

## Phase 2 Requirements (Phase 2 - not part of MVP)

### Requirement 13: Post-match analysis on the Android phone (Phase 2 - not part of MVP)

**User Story:** As a player with an Android phone, I want to see a heat map of where I played and my soccer stats after a match, so that I can understand my positioning and effort in each half.

Approach (from `.agents/tasks/phase2-heatmap-android-research.md`): a client-side web app (PWA), installable on Android, that reads the FIT File exported with Export Original from connect.garmin.com in the phone's browser, or copied from the watch's `GARMIN/Activity/` folder. It decodes the file with Garmin's `@garmin/fitsdk` and draws the heat map with Leaflet.heat on OpenStreetMap tiles. Garmin Connect's own soccer heat map is a free baseline but does not split by half, count sprints or show HR intensity per half.

#### Acceptance Criteria

1. THE Analysis View SHALL run in a current Android mobile browser and SHALL be installable as a PWA.
2. WHEN the user selects a FIT File with the file picker, THE Analysis View SHALL decode it in the browser with `@garmin/fitsdk`, including the FIT Schema developer fields.
3. THE Analysis View SHALL process the file only on the device. It SHALL NOT upload the file or any derived data to a server.
4. THE Analysis View SHALL show a heat map of the player's recorded positions on OpenStreetMap tiles, for the whole Match and for each Period.
5. THE Analysis View SHALL show, for each Period and for the Match: distance, Playing Time (minutes played), Period Duration, maximum speed and Stoppage Time. Per-Period values SHALL come from the FIT lap messages.
6. THE Analysis View SHALL show the number of high-speed efforts and sprints in each Period, detected from record speed above configurable thresholds. It SHALL label these counts as estimates.
7. THE Analysis View SHALL show HR intensity for each Period as time in each HR Zone, using zones from the FIT File when present or a max HR entered by the user otherwise.
8. WHERE the Position field is present, THE Analysis View SHALL show it.
9. IF the FIT File is not a Soccer activity, cannot be decoded, or lacks FIT Schema fields, THEN THE Analysis View SHALL show a clear message and show whatever stats it can (treating each lap as a Period). It SHALL NOT crash.
10. IF the records are more than about 2 seconds apart on average (Smart recording), THEN THE Analysis View SHALL warn that the heat map and sprint counts are less accurate and suggest Every Second recording.

## Out of Scope

- Yellow/red cards per team.
- Referee mode and match event log (goal times, markers).
- Team substitution tracking. The player's own sub-off/on pauses are in scope (Requirement 2).
- Heat maps, sprint detection and advanced zone analytics on the watch. Phone-side analysis is Phase 2 (Requirement 13).
- Any Phase 2 work in the MVP. The MVP only records the data Phase 2 needs (Requirement 9).
- A native phone companion app (Android or iOS) and watch-to-phone messaging (the Connect IQ Mobile SDK and the `Communications` permission).
- Automated FIT download through the Garmin Connect Developer Program API (a possible Phase 3 to remove the manual export step).
- Garmin Connect displaying the App's custom FitContributor fields. Garmin Connect does not show them for sideloaded apps; they are still written to the FIT File.
- Publishing to the Connect IQ Store (including beta/private listing and `.iq` export).
- Testing on, or listing in the manifest, devices other than `vivoactive3m` (including `vivoactive3mlte` and the plain vívoactive 3). The layout is designed to adapt so they can be added later.
- Simulator-based automated UI testing on the Linux build host.
- Future: extra time / more than 2 Periods as a user setting (the core support for 1–4 Periods is kept for it).
