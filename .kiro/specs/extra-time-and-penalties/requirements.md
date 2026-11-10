# Requirements Document

## Introduction

The Futbol watch app (Connect IQ, vívoactive 3 Music, 240×240 round touch screen, one Physical Button) records a player's Match as a native Soccer activity. Today a Match is always 2 regulation halves. Ending the 2nd half goes straight to the Summary Screen.

This feature adds two knockout-match options for the player who wears the watch, both behind a new "Knockout match" setting that is off by default:

1. **Extra time.** With Knockout on, after the last regulation half the App offers "Extra time?". Extra time is two ET Halves of a configurable ET Length (default 15 min), played as Periods 3 and 4. They use the same Match Clock, Count down, Stoppage Time, alerts, laps and per-Period stats as regulation halves, with a Break before extra time and a Break between the ET Halves.
2. **Penalty shootout.** With Knockout on, after regulation or after extra time the player can start a Shootout and record each team's kicks as scored or missed with one tap. The Shootout Score is kept apart from the Match score (for example "2-2 (4-3 pen)"), shown on the Summary Screen, saved in the FIT File and shown by the match report tool.

With Knockout off, the App behaves and records exactly as today.

Terminology follows `.kiro/specs/futbol-activity-tracker/requirements.md` (Period, Half Length, Match Clock, Stoppage Time, Playing Time, Halftime, Session, Session timer, Summary Screen, Match Menu, Lock, FIT Schema) and `.kiro/specs/match-clock-and-labels-fix/bugfix.md` (last regulation half, FULL TIME banner, "Full time?" prompt, Paused quadrants).

Decisions confirmed by the user:

- ET Length defaults to 15 minutes and can be any whole number of minutes from 1 up to the current Half Length (changed from 5 to 30). When the Half Length is set below the current ET Length, the ET Length is lowered to the new Half Length and saved; the default 15 is capped the same way (for example Half Length 2 gives ET Length 2). If this happens during an ET Half, the current ET Half uses the lowered length from then on.
- A "Knockout match" setting (default off) controls whether the Full-Time Decision is offered. With Knockout off, ending the Last Regulation Half goes straight to the Summary Screen as today, with no extra tap.
- The App creates the new FIT fields (`et_length`, `pen_home`, `pen_away`) only when Knockout is on at kickoff, so regulation-only files recorded with Knockout off are unchanged. Trade-off: if the user turns Knockout on after kickoff, Extra Time and the Shootout are still played and the ET laps are still recorded with their Period numbers, but the FIT File has no `et_length`, `pen_home` or `pen_away` fields for that Match. The Shootout Score then appears only on the Summary Screen. This rule avoids relying on FitContributor field creation after the Session has started.
- Golden goal and silver goal are out of scope. An ET Half ends only when the user ends it.
- The App detects a decided Shootout and suggests ending it. The App never ends the Shootout automatically.
- The Shootout records one tap per Kick using four tap areas: left for home, right for away, top for scored, bottom for missed.
- The Shootout is not a Period and not a Lap. The Session timer stays paused and GPS stays off during the Shootout, so the FIT File has exactly one lap per Period played.
- With score tracking off, Extra Time and the Shootout are still offered. The Shootout records only the Shootout Score.
- Number of Periods stays fixed at 2 in the UI. Extra Time does not change the stored Number of Periods setting.

## Glossary

- **App**: the Futbol Connect IQ watch-app.
- **Match_Controller**: the core component (`source/core/MatchController.mc`) that owns match state, Periods, the Match Clock and the Session.
- **Settings_Model**: the core component (`source/core/SettingsModel.mc`) that validates and persists settings.
- **Recorder**: the platform component that writes the Session, laps and FitContributor fields to the FIT File.
- **Summary_Screen**: the post-match screen that shows totals and per-Period stats before save or discard.
- **Match_Report**: the Node tool `tools/match-report/report.mjs` that renders an HTML report from a FIT File.
- **FIT_Check**: the Node tool `tools/fit-check/check.mjs` that decodes and checks the App's FIT developer fields.
- **Knockout**: the Boolean "Knockout match" setting (storage key `knockout`, default off). When on, the App offers the Full-Time Decision after the Last Regulation Half.
- **Knockout At Kickoff**: the value of Knockout when the 1st Period of the Match started.
- **Regulation Period**: a Period whose number is 1..Number of Periods (1 and 2 with the fixed setting of 2). Its length is the Half Length.
- **Last Regulation Half**: the Regulation Period whose number equals Number of Periods.
- **Extra Time**: the two ET Halves played after the Last Regulation Half when the user chooses extra time.
- **ET Half**: one Period of Extra Time. The 1st ET Half is Period Number of Periods + 1 (Period 3) and the 2nd ET Half is Period Number of Periods + 2 (Period 4). Its length is the ET Length.
- **ET Length**: the configured duration of one ET Half, in whole minutes.
- **Period Length**: the Half Length for a Regulation Period and the ET Length for an ET Half.
- **Break**: a state between two Periods in which the Session timer is paused, the Match Clock is stopped and GPS is off. Halftime is the Break between Regulation Periods. The ET Break is the Break between the Last Regulation Half and the 1st ET Half. The ET Halftime is the Break between the two ET Halves.
- **Full-Time Decision**: the choice the App offers, with Knockout on, after the Last Regulation Half ends ("Extra time?") or after the 2nd ET Half ends ("Penalties?"), listing the options that are still available and "End match".
- **Shootout**: the penalty shootout state after the Last Regulation Half or after the 2nd ET Half. The Session timer is paused, GPS is off and no Period runs.
- **Kick**: one recorded penalty attempt by one team, with the result scored or missed.
- **Shootout Score**: the count of scored Kicks per team ("home-away").
- **Decided Shootout**: a Shootout whose winner is already fixed under the standard rule: during the first 5 Kicks per team, one team's scored Kicks exceed the other team's scored Kicks plus the other team's remaining Kicks out of 5; after that (sudden death), both teams have taken the same number of Kicks (at least 5) and their Shootout Scores differ.
- **Last Played Period**: the highest-numbered Period that was started in the Match.
- **Shootout Screen**: the screen shown during the Shootout.

## Requirements

### Requirement 1: Offer extra time and penalties after the last regulation half

**User Story:** As a player in a knockout match, I want the watch to ask whether extra time or penalties follow when I end the 2nd half, so that I can keep tracking the match without starting a new activity.

#### Acceptance Criteria

1. WHERE Knockout is on, WHEN the user ends the Last Regulation Half from any entry point (Match Menu confirmation, "Full time?" prompt, or the Paused Screen End half button), THE Match_Controller SHALL stop the Match Clock, close the Period's lap, pause the Session timer, disable GPS and show the Full-Time Decision titled "Extra time?" instead of the Summary_Screen.
2. THE Full-Time Decision after the Last Regulation Half SHALL contain the items "End match", "Extra time" and "Penalties", in that order, with "End match" focused first.
3. WHEN the user chooses "End match" in the Full-Time Decision, THE Match_Controller SHALL end the Match after the Last Played Period and show the Summary_Screen with end reason FINISHED.
4. WHEN the user chooses "Extra time" in the Full-Time Decision after the Last Regulation Half, THE Match_Controller SHALL enter the ET Break.
5. WHEN the user chooses "Penalties" in the Full-Time Decision, THE Match_Controller SHALL start the Shootout (Requirement 5).
6. WHEN the user presses back on the Full-Time Decision, THE App SHALL close the Full-Time Decision and show a Break screen titled "FULL TIME" with the hint "Press for options", leaving the Match unchanged.
7. WHILE the "FULL TIME" Break screen is shown, WHEN the user presses the Physical Button, THE App SHALL reopen the Full-Time Decision.
8. WHILE the Full-Time Decision or the "FULL TIME" Break screen is shown, THE App SHALL keep the Session timer paused, the Match Clock stopped, GPS off and record no lap.
9. WHEN the 2nd ET Half ends from any entry point, THE Match_Controller SHALL stop the Match Clock, close the Period's lap, pause the Session timer, disable GPS and show the Full-Time Decision titled "Penalties?" with the items "End match" and "Penalties", with "End match" focused first.
10. WHERE Knockout is off, WHEN the user ends the Last Regulation Half from any entry point, THE Match_Controller SHALL end the Match and show the Summary_Screen with end reason FINISHED exactly as today, without showing the Full-Time Decision.
11. WHEN the Last Regulation Half ends, THE Match_Controller SHALL read the current Knockout value at that moment, so that a Knockout change made earlier in the Match applies to that decision.

### Requirement 2: Play extra time

**User Story:** As a player, I want extra-time halves to work like normal halves, so that the clock, alerts and stats behave the way I already know.

#### Acceptance Criteria

1. WHILE in the ET Break, THE App SHALL show a Break screen titled "EXTRA TIME" with the elapsed Break duration and the hint "Press for 1st ET half".
2. WHILE in the ET Break or the ET Halftime, WHEN the user presses the Physical Button, THE Match_Controller SHALL start the next ET Half in the same way it starts a Regulation Period after Halftime: reset the Match Clock to 00:00 and start it, resume the Session timer, enable GPS and start a new lap.
3. WHEN the user ends the 1st ET Half from any entry point, THE Match_Controller SHALL stop the Match Clock, close the Period's lap, pause the Session timer, disable GPS and enter the ET Halftime.
4. WHILE in the ET Halftime, THE App SHALL show a Break screen titled "ET HALF TIME" with the elapsed Break duration, the completed ET Half's distance and Playing Time, and the hint "Press for 2nd ET half".
5. WHILE an ET Half is in progress, THE Match_Controller SHALL use the ET Length as the Period Length for Count down, Stoppage Time and the end-of-half alert.
6. WHEN the Match Clock reaches the ET Length in an ET Half, THE App SHALL vibrate, play a tone where tones are enabled, and show the end-of-half banner once per alert, whether or not the Session timer is paused.
7. WHILE the Match Clock is past the ET Length in an ET Half, THE App SHALL keep the ET Half running and show Stoppage Time as "+mm:ss".
8. WHILE an ET Half is in progress, THE App SHALL support pause, resume, Stop, Lock, goals and Undo Goal exactly as in a Regulation Period.
9. THE Match_Controller SHALL end an ET Half only when the user ends the ET Half.
10. WHILE in the ET Break or the ET Halftime, THE Match Menu SHALL contain "End match", and confirming "End match?" SHALL end the Match after the Last Played Period and show the Summary_Screen with only the Periods played.

### Requirement 3: Extra time length and knockout settings

**User Story:** As a player, I want to turn knockout matches on and set the extra-time half length, so that the app fits my competition's format.

#### Acceptance Criteria

1. THE Settings_Model SHALL provide an ET Length setting in whole minutes from 1 to the current Half Length, with a default of 15 capped to the Half Length.
2. IF a new ET Length value is below 1, above the current Half Length or is not a whole number, THEN THE Settings_Model SHALL reject the value and keep the previous value. WHEN the Half Length is set to a value below the current ET Length, THE Settings_Model SHALL lower the ET Length to the new Half Length and persist it; WHILE an ET Half is in progress, THE Match_Controller SHALL apply the lowered ET Length to the current ET Half with the same end-of-half alert rule as an ET Length change (criterion 6).
3. WHEN the user changes the ET Length, THE Settings_Model SHALL persist the value with `Application.Storage`, and THE Settings_Model SHALL load the same value after the App restarts.
4. IF the stored ET Length is missing or invalid (not a whole number from 1 to 60), THEN THE Settings_Model SHALL use 15. THE Settings_Model SHALL then cap the loaded ET Length to the loaded Half Length; WHEN the cap lowers it, THE Settings_Model SHALL save the capped value (the only write loading makes; if the write fails, the capped value still applies for the run and the failure is reported as for a failed setting write).
5. THE Settings menu SHALL always show the ET Length item, whatever the Knockout value, with its current value as a sub-label (for example "15 min"), and SHALL set the ET Length with the same kind of number picker as Half Length, listing 1 to the current Half Length.
6. WHEN the user changes the ET Length during a Match, THE Match_Controller SHALL apply the new ET Length to the current ET Half (if any) and to later ET Halves.
7. FOR ALL valid ET Length values, storing then loading the ET Length SHALL return the same value (round-trip property), and every existing settings key SHALL still round-trip unchanged.
8. THE Settings_Model SHALL provide the Knockout setting as a Boolean stored under the key `knockout`, with a default of off.
9. WHEN the user changes Knockout, THE Settings_Model SHALL persist the value with `Application.Storage`, and THE Settings_Model SHALL load the same value after the App restarts.
10. IF the stored Knockout value is missing or is not a Boolean, THEN THE Settings_Model SHALL use off.
11. THE Settings menu SHALL show Knockout as a toggle item labelled "Knockout match", of the same kind as the Count down item and placed next to the Count down item.
12. FOR ALL valid combinations of Knockout and every other settings key, storing then loading the settings SHALL return the same values (round-trip property).

### Requirement 4: Labels, banners and prompts for extra time

**User Story:** As a player, I want every screen to name the extra-time half I am in, so that I always know which part of the match is running.

#### Acceptance Criteria

1. THE App SHALL name the ET Halves "1st ET half" and "2nd ET half" in Break screen hints, Summary_Screen headers, End-half menu items, End-half confirmations, prompt items and the Paused Screen End half button (for example "End 1st ET half", "End 2nd ET half?").
2. WHERE a compact Period label is shown on a Data Page, THE App SHALL show "ET1" for the 1st ET Half and "ET2" for the 2nd ET Half.
3. WHEN the Match Clock reaches the ET Length in the 1st ET Half, THE App SHALL show the end-of-half banner with the text "ET HALF TIME".
4. WHEN the Match Clock reaches the ET Length in the 2nd ET Half, THE App SHALL show the end-of-half banner with the text "END OF ET".
5. WHILE the 1st ET Half is in progress and the Match Clock is past the ET Length, WHEN the user presses the Physical Button, THE App SHALL open the prompt titled "ET half time?" with the items "Pause" and "End 1st ET half".
6. WHILE the 2nd ET Half is in progress and the Match Clock is past the ET Length, WHEN the user presses the Physical Button, THE App SHALL open the prompt titled "End of ET?" with the items "Pause" and "End 2nd ET half".
7. WHEN the Match Clock reaches the Half Length in the Last Regulation Half, THE App SHALL show the "FULL TIME" banner and the "Full time?" prompt as it does today, whatever the Knockout value.
8. THE App SHALL use one Period-naming function for every Period label, so that Regulation Periods keep the names "1st half", "2nd half" and "Period n" and ET Halves get the names in 4.1.

### Requirement 5: Record a penalty shootout

**User Story:** As a player, I want to record each penalty as scored or missed for either team with one tap, so that the shootout result is saved with my match.

#### Acceptance Criteria

1. WHEN the Shootout starts, THE App SHALL show the Shootout Screen with the title "PENALTIES", the Shootout Score, each team's Kicks as marks in Kick order (scored and missed drawn differently), and the Match score where score tracking is enabled.
2. WHILE the Shootout Screen is shown and the Lock is off, THE App SHALL divide the screen into four tap areas on a w × h screen (integer w/2 and h/2): top-left records a scored home Kick, bottom-left records a missed home Kick, top-right records a scored away Kick and bottom-right records a missed away Kick.
3. THE Shootout Screen SHALL label each tap area inside the tap area (for example "Home ✓", "Home ✗", "Away ✓", "Away ✗") using the home and away team colours.
4. WHEN a Kick is recorded, THE App SHALL give a short vibration and update the Shootout Score and Kick marks.
5. WHEN the user chooses "Undo kick" from the Match Menu during the Shootout, THE Match_Controller SHALL remove the most recent Kick of either team.
6. IF the user chooses "Undo kick" and no Kick has been recorded, THEN THE App SHALL leave the Shootout unchanged and show "No kicks".
7. IF a team already has 30 recorded Kicks, THEN THE Match_Controller SHALL ignore further Kicks for that team.
8. THE Match_Controller SHALL accept Kicks in any team order and SHALL NOT require the teams to alternate.
9. WHILE the Shootout is in progress, THE Match_Controller SHALL keep the Session timer paused, GPS off, the Match Clock stopped and the Match score unchanged, and SHALL record no lap.
10. WHILE the Shootout Screen is shown and the Lock is on, THE App SHALL ignore every tap and show the lock indicator.
11. WHILE the Shootout Screen is shown, WHEN the user holds the screen, THE App SHALL open the Match Menu with the items "Undo kick", "End shootout", "Settings" and "Lock".
12. FOR ALL sequences of recorded Kicks, recording a Kick then undoing it SHALL restore the previous Shootout Score and Kick list (round-trip property).
13. FOR ALL sequences of recorded Kicks, each team's Shootout Score SHALL equal the number of that team's scored Kicks and SHALL be at most that team's number of Kicks (invariant).

### Requirement 6: End the penalty shootout

**User Story:** As a player, I want to end the shootout when it is over, with a banner when the result is decided, so that I do not end it by mistake or forget a kick.

#### Acceptance Criteria

1. WHEN the recorded Kicks make the Shootout a Decided Shootout, THE App SHALL vibrate once and show a banner naming the winner and the Shootout Score (for example "HOME WINS 4-3").
2. WHILE the Shootout is a Decided Shootout, THE Shootout Screen SHALL show the same layout as for an undecided Shootout, with the decided state indicated by the banner in 6.1 and the Shootout Score; the Physical Button opens "End shootout?" at any time (6.4), so the Shootout Screen has no separate finish hint.
3. WHEN the Kicks change from a Decided Shootout to an undecided Shootout (by Undo kick or by a further Kick), THE App SHALL show the decided banner again the next time the Shootout becomes a Decided Shootout, so that the banner is shown once per change to a Decided Shootout.
4. WHILE the Shootout Screen is shown, WHEN the user presses the Physical Button, THE App SHALL ask "End shootout?" for confirmation, also when the Lock is on.
5. WHEN the user confirms "End shootout?" or confirms "End shootout" from the Match Menu, THE Match_Controller SHALL end the Match and show the Summary_Screen.
6. WHEN the user cancels "End shootout?", THE App SHALL return to the Shootout Screen with the Shootout unchanged.
7. THE Match_Controller SHALL end the Shootout only when the user confirms the end.
8. FOR ALL Kick sequences, the decided check SHALL return the same result as a reference implementation of the Decided Shootout rule (model-based property).
9. WHEN the user presses back on the Shootout Screen, THE App SHALL leave the Shootout unchanged.

### Requirement 7: Summary, Save menu and Resume

**User Story:** As a player, I want the summary to include extra time and the shootout and let me go back if I ended too early, so that I can fix mistakes before saving.

#### Acceptance Criteria

1. THE Summary_Screen SHALL show each ET Half played with the same stats as a Regulation Period (Period Duration, Playing Time, distance, average HR, maximum HR, maximum speed) under the headers "1st ET half" and "2nd ET half".
2. THE Summary_Screen totals SHALL include the ET Halves played.
3. WHERE score tracking is enabled and a Shootout was played, THE Summary_Screen SHALL show the score as "home-away (home-away pen)" (for example "2-2 (4-3 pen)").
4. WHERE score tracking is disabled and a Shootout was played, THE Summary_Screen SHALL show only the Shootout Score (for example "Pens 4-3").
5. WHEN the Match ends by "End match" in the Full-Time Decision, by "End match" in a Break, or by ending the Shootout, THE Summary_Screen SHALL show the Elapsed Time frozen at the moment the Match ended while the Summary_Screen or the Save menu is shown.
6. WHEN the user chooses "Resume" after "End match" in the Full-Time Decision, THE Match_Controller SHALL reopen the Last Played Period as it does today after ending the last half: the Match Clock SHALL continue from its value when the Period ended, the Session timer SHALL resume, GPS SHALL be enabled and no new lap SHALL be added.
7. WHEN the user chooses "Resume" after "End match" in the ET Break or the ET Halftime, THE Match_Controller SHALL return to the same Break with the Session timer and Match Clock stopped, GPS off, no lap added and the Break duration continuing from its held value.
8. WHEN the user chooses "Resume" after ending the Shootout, THE Match_Controller SHALL return to the Shootout Screen with every recorded Kick kept.
9. WHEN the user chooses "Resume" after "Stop" in an ET Half, THE Match_Controller SHALL resume the Session timer and return to the primary Data Page with the Match Clock still running.
10. THE Summary_Screen SHALL fit inside the 240×240 round display without clipping with 4 Periods and a Shootout Score.

### Requirement 8: Recording extra time and the shootout in the FIT File

**User Story:** As a player, I want the saved activity to contain the extra time and the shootout result, so that my match history and match report are complete.

#### Acceptance Criteria

1. THE Recorder SHALL write each ET Half as one lap with the lap-level `period` field set to the ET Half's Period number (3 or 4) and `stoppage_time` measured against the ET Length.
2. WHERE Knockout At Kickoff is on, THE Recorder SHALL create the session-level fields `et_length`, `pen_home` and `pen_away` when the Session is created.
3. WHERE Knockout At Kickoff is off, THE Recorder SHALL create none of the fields `et_length`, `pen_home` and `pen_away` for that Match, including when Knockout is turned on later in the Match.
4. WHERE Knockout At Kickoff is on, THE Recorder SHALL write `et_length` (uint8, minutes) with the ET Length WHEN at least one ET Half was played, and a value of 0 otherwise.
5. WHERE Knockout At Kickoff is on, THE Recorder SHALL write `pen_home` and `pen_away` (uint8) with the final Shootout Score WHEN a Shootout was played.
6. THE FIT Schema SHALL distinguish a Match with no Shootout from a Shootout that ended 0-0 (for example with a field value that means "not played").
7. THE Recorder SHALL give every new field a new fixed id after the existing ids 0..6 and SHALL never reuse an id.
8. THE Recorder SHALL write the session-level `num_periods` field as the number of Regulation Periods (2) whether or not Extra Time was played.
9. THE repository SHALL document every new field in `docs/fit-schema.md` and `resources/fit/fitContributions.xml` with a label and unit, and SHALL document in `docs/fit-schema.md` that the new fields exist only when Knockout At Kickoff is on.
10. FIT_Check SHALL decode and validate the new fields, and SHALL accept FIT Files in which the new fields are absent. FIT_Check SHALL check `num_periods == 2` only for FIT Files that contain the new fields or laps with `period` greater than `num_periods`, because regulation-only FIT Files may have `num_periods` 1..4.
11. FOR ALL Matches with Extra Time, the number of laps in the FIT File SHALL equal the number of Periods played (invariant).

### Requirement 9: Match report

**User Story:** As a player, I want the match report to show extra time and the shootout, so that the report matches what happened.

#### Acceptance Criteria

1. WHEN a FIT File has laps with `period` greater than `num_periods`, THE Match_Report SHALL name those laps "1st ET half" and "2nd ET half", whether or not the `et_length` field exists.
2. WHEN a FIT File has ET laps, THE Match_Report SHALL show the Periods played as regulation plus extra time (for example "2 + ET") instead of "n of 2".
3. WHEN a FIT File has a played Shootout, THE Match_Report SHALL show the Shootout Score next to the scoreboard (for example "(4-3 pen)"), and WHERE no `home_score` field exists, THE Match_Report SHALL show the Shootout Score on its own.
4. WHEN a FIT File has no ET laps and no Shootout, THE Match_Report SHALL produce the same HTML as today.
5. THE Match_Report self-test SHALL include synthetic FIT Files for a regulation-only Match without the new fields, a Match with Extra Time, a Match with Extra Time and a Shootout, and a Match with ET laps but without the new fields.

### Requirement 10: Score tracking off

**User Story:** As a player who does not track goals, I want extra time and penalties to still work, so that the match structure is recorded.

#### Acceptance Criteria

1. WHERE score tracking is disabled and Knockout is on, THE App SHALL offer Extra Time and the Shootout in the Full-Time Decision as when score tracking is enabled.
2. WHERE score tracking is disabled, THE Shootout Screen SHALL show and record only the Shootout Score and Kick marks, without the Match score.
3. WHERE score tracking is disabled and Knockout At Kickoff is on, THE Recorder SHALL write `pen_home` and `pen_away` WHEN a Shootout was played and SHALL NOT write `home_score` or `away_score`.

### Requirement 11: Preservation of regulation-only matches

**User Story:** As a player in a league match, I want matches without extra time to work and record exactly as today, so that the new feature costs me nothing.

#### Acceptance Criteria

1. WHERE Knockout is off, WHEN the Last Regulation Half ends, THE Recorder SHALL write the same laps, the same lap fields, the same developer fields and the same values for fields 0..6 as today's App writes, with no `et_length`, `pen_home` or `pen_away` field.
2. WHERE Knockout At Kickoff is on, WHEN a Match ends without Extra Time and without a Shootout, THE Recorder SHALL write `et_length` as 0 and the "not played" Shootout value, and SHALL write the same laps and the same values for fields 0..6 as today's App.
3. WHILE a Regulation Period is in progress, THE App SHALL keep today's Match Clock, Count down, Stoppage Time, alerts, banners ("HALF TIME", "FULL TIME"), prompts ("Half time?", "Full time?"), Period names and Paused Screen quadrants (Resume top-left, Stop top-right, End half bottom).
4. WHILE in Halftime between Regulation Periods, THE App SHALL keep today's Halftime screen titled "HALF TIME", today's button behaviour and today's Match Menu with "End match".
5. WHEN "Stop" is tapped on the Paused Screen in any Period, THE Match_Controller SHALL show the Summary_Screen with end reason STOPPED, and "Resume" SHALL return to the Paused Period as today.
6. WHILE the Lock is on, THE App SHALL ignore taps and swipes in every Period, Break and the Shootout, and THE Physical Button SHALL keep today's locked behaviour in Periods.
7. WHEN the user swipes back during a Match, THE App SHALL not exit, stop or discard the Session in any Period, Break, Full-Time Decision or Shootout.
8. THE App SHALL keep the stored Number of Periods at 2, unchanged by Extra Time.
9. WHERE Knockout is off, FOR ALL regulation-only intent sequences, THE Match_Controller SHALL reach the same states and record the same laps as today's Match_Controller, with no extra step (model-based property).

### Requirement 12: Platform and code constraints (non-functional)

**User Story:** As the developer, I want the feature to respect the app's build and device limits, so that it still builds, fits in memory and passes the test suite.

#### Acceptance Criteria

1. THE App SHALL use only palette colours (each RGB channel 00, 55, AA or FF) for every new screen element.
2. THE App SHALL keep `source/core` free of `WatchUi`, `Graphics` and other UI or device-only imports, so that the Shootout rules, ET Length validation and Period naming logic are testable in core.
3. THE App SHALL stay under 253 globals in the release build.
4. THE App SHALL keep tour code inside `(:tour)`-annotated code only.
5. THE test suite SHALL put each test file in exactly one `(:test)` module.
6. THE App SHALL build with `monkeyc --typecheck` for `vivoactive3m` with SDK 9.3.0 and use no API above level 3.2.
7. THE App SHALL stay at or below 75% of the watch-app memory limit through a 2 × 45 + 2 × 15 minute Match with a 30-Kick Shootout.
