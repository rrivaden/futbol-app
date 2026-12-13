# Requirements Document

## Introduction

The Futbol app today is a Garmin Connect IQ watch-app in Monkey C for the vívoactive 3 Music. It records a player's football (soccer) match: Periods with a Match Clock, Stoppage Time and end-of-half alerts, On pitch / Sideline switching with app-owned Playing Time and Sideline time, live Data Pages, optional score tracking and Position, Knockout matches with Extra Time and a penalty Shootout, a Summary, Save / Discard / Resume, settings, and a native activity with FIT developer fields. Its behaviour is defined by four specs in `.kiro/specs/`: `futbol-activity-tracker`, `match-clock-and-labels-fix`, `extra-time-and-penalties` and `in-match-focus-loss-hardening`.

This phase adds:

1. A **Wear OS app** and a **watchOS app** with the same functionality as the Garmin App, each saving the Match as a soccer workout in the platform health store (Health Connect on Android, HealthKit on Apple).
2. **Phone companion apps** for Android and iOS with the extended scope the user chose (decision 3, option C): match history and detail, Health Connect writing on Android, settings editing pushed to the watch, a live match view, a heat map, and import of Garmin FIT files.
3. A **monorepo** in which the Garmin, Android and Apple apps keep their specs, behaviour vectors, data schema and fixtures in one shared location, so the three implementations are checked against the same expected behaviour.
4. A **test strategy that needs no watch**: emulators and simulators with simulated GPS, heart rate and health store writes, plus optional CI.

Terminology follows the four existing specs (Match, Period, Half Length, ET Length, Match Clock, Stoppage Time, Playing Time, Sideline, Break, Full-Time Decision, Shootout, Kick, Summary Screen, Match Menu, Lock, Knockout At Kickoff).

### Decisions taken by the user

- Feature parity means everything the Garmin App does today, including extra time, penalties and the Sideline features, plus a workout saved in the platform health store.
- **Decision 1 (taken by the user): two fully native app families.** The user was offered a shared Kotlin Multiplatform core and asked what the benefit of two fully native apps would be; after that answer the user chose the native approach. The Android apps (Wear OS app and Android companion) are written in Kotlin and the Apple apps (watchOS app and iOS companion) in Swift. No source is shared between the Android, Apple and Garmin implementations. Within each family, the watch app and its companion share one native core library. design.md records the benefits of the native option and a short note on the rejected shared-core option.
- "Keep as much as possible in a single location" therefore means a monorepo in which the three implementations share specs, behaviour vectors, the Match Record schema, fixtures and tools, not source. The user wanted the Garmin App reorganized "if we can get to share the source code"; with decision 1 it cannot, so the reorganization was put to the user as decision 2.
- **Decision 2 (taken by the user): move the Garmin App into `garmin/`** (option A in design.md). Requirement 12 applies in full.
- **Decision 3 (taken by the user): extended companions** (option C in design.md). Both companions receive Match_Records and show history and detail (Requirements 9 and 10); the Android_Companion writes Health Connect (Requirement 7); and both add settings editing pushed to the watch (Requirement 18), a live match view (Requirement 19), a heat map (Requirement 20) and Garmin FIT import (Requirement 21). The user also chose:
  - the heat map is drawn on the phone after the watch has synced the Match, on a plain pitch outline with no map tiles, so the apps stay offline (Requirement 15);
  - the live match view gets a status update about every 10 s while it is open on the phone, plus an immediate update on match events.
- The user has a Mac for watchOS/iOS builds and simulators. The current development machine is Linux (the Build Host). The user owns neither watch.

### Assumptions

- The Mac is Apple Silicon: the design uses arm64 Wear OS and phone emulator images there, and current Xcode releases target Apple Silicon first. If the Mac is Intel, spike S1 records the gaps.
- The Build Host has no `/dev/kvm` (checked), so Android emulators run on the Mac. Gradle builds and JVM tests run on the Build Host.
- Minimum platforms: Wear OS 4 (API 33), watchOS 10, Android 10 (API 29) for the phone, iOS 17. Wear OS 4 is the oldest version with emulator synthetic data integrated with Health Services; watchOS 10 is needed for the vertical-page and Always On APIs used in the design.
- English only, as on Garmin.
- No store publishing. Apps are installed on emulators and simulators (and later, by the user, on a real watch).
- No server, account or cloud service of this project's own is involved. Data moves only through the platform health stores, the platform watch-phone channels, and FIT files the user picks on the phone.
- The live match view is read-only: the phone shows the Match but does not control it.
- Settings pushed from the phone never change a Match in progress; the watch applies them when no Match is in progress.
- Imported Garmin FIT matches are shown in the companion history only and are not written to a Health_Store, because Garmin Connect may already sync the same activity there.

## Glossary

- **Garmin_App**: the existing Connect IQ watch-app (Monkey C).
- **Wear_App**: the new Wear OS watch app (Kotlin, Jetpack Compose for Wear OS, Health Services).
- **Watch_App**: the new watchOS app (Swift, SwiftUI, HealthKit).
- **Android_Companion**: the new Android phone app (Kotlin, Jetpack Compose, Health Connect).
- **iOS_Companion**: the new iOS phone app (Swift, SwiftUI).
- **Companion**: the Android_Companion or the iOS_Companion.
- **Live_Status**: the small read-only snapshot of a Match in progress (state, Period label, Match Clock, Stoppage Time, score, Playing Time, Sideline flag, distance, heart rate) that a watch app sends to its Companion for the live match view.
- **Heat_Map**: a density drawing of a Match's route points on a plain pitch outline, with no map tiles.
- **FIT_Import**: the Companion feature that reads a Garmin `.fit` activity file picked by the user and turns it into a Match_Record.
- **Settings_Push**: a settings change made on a Companion and sent to its watch app.
- **Android_Core**: the pure Kotlin library (no Android framework imports) that holds the match rules, presenters, Match_Journal and Match_Record code for the Wear_App and the Android_Companion.
- **Apple_Core**: the Swift package (Foundation only) that holds the match rules, presenters, Match_Journal and Match_Record code for the Watch_App and the iOS_Companion.
- **Core**: any of the Garmin_App core (`source/core`), Android_Core or Apple_Core.
- **Strings_Table**: the table in design.md "Strings" that lists (a) the Garmin string ids the new apps use with the Garmin text, (b) the Garmin ids the new apps do not use, with the reason, and (c) the new-platform-only ids with their exact texts.
- **Reference_Core**: the Garmin_App core. Its current behaviour is the definition of correct match behaviour for this phase.
- **Behaviour_Vector**: a JSON file in `shared/vectors/` that lists a settings set, a timed sequence of intents and metrics, and the expected read-model values after given steps.
- **Vector_Runner**: the test code in each Core that executes Behaviour_Vectors.
- **Vector_Generator**: the Node tool that turns Behaviour_Vectors into Monkey C test source for the Garmin_App.
- **Parity_Matrix**: the table in design.md that maps every Garmin_App feature to each new platform's APIs.
- **Match_Record**: the JSON document that describes one finished Match (settings, Periods, totals, score, Shootout, route and heart-rate samples), defined by `shared/schema/match-record.schema.json`.
- **Match_Journal**: the append-only on-watch log of timed intents of the current Match, used to recover the Match after the process is killed.
- **Health_Store**: Health Connect (Android) or HealthKit (Apple).
- **Primary_Action**: the new platforms' equivalent of the Garmin Physical Button (start, Sideline toggle, next Period, half prompt, reopen Full-Time Decision, "End shootout?", leave Summary).
- **Hardware_Primary_Action**: a Primary_Action input that is not a screen touch: a Wear OS multifunction button (`KEYCODE_STEM_1`) where the watch has one, or the watchOS Double Tap gesture where the watch supports it.
- **Action_Bar**: an on-screen Primary_Action control at the bottom of each in-match screen.
- **Build_Host**: the Linux development machine.
- **Mac**: the user's macOS machine with Xcode, simulators and the Android emulator.
- **Mailbox**: the existing request mechanism (`scripts/sim-request.sh` and `scripts/mac-sim.sh --watch`) through which the Build_Host asks the Mac to run a fixed action.

## Requirements

### Requirement 1: Code sharing and code locations

**User Story:** As the developer, I want one native codebase per platform family with its match rules in one library, so that the watch app and its companion never disagree and each platform uses its own tools.

#### Acceptance Criteria

1. THE Wear_App and THE Android_Companion SHALL take all match rules (state machine, Periods, Match Clock, Stoppage Time, alerts timing, Sideline and Playing Time, Shootout, score, settings validation, input policy, formatting) from the Android_Core, and neither app SHALL reimplement them.
2. THE Watch_App and THE iOS_Companion SHALL take all match rules from the Apple_Core, and neither app SHALL reimplement them.
3. THE Android_Core SHALL build and run its tests on the Build_Host with no Android SDK and no emulator.
4. THE Apple_Core SHALL import no framework other than Foundation, and SHALL build and run its tests on the Build_Host (Swift toolchain in Docker) and on the Mac.
5. No source file SHALL be shared or generated across the Android, Apple and Garmin implementations, except Monkey C test source generated from Behaviour_Vectors (Requirement 11).
6. THE repository SHALL keep the shared, non-source artifacts in `shared/`: Behaviour_Vectors, the Match_Record schema and fixtures, the simulated route and heart-rate fixtures, and a Parity_Matrix checklist.

### Requirement 2: Feature parity

**User Story:** As a player with a Wear OS watch or an Apple Watch, I want the same match tracking I would get on the Garmin watch, so that the app works the same way whichever watch I wear.

#### Acceptance Criteria

1. THE Wear_App and THE Watch_App SHALL each implement every feature below, with the behaviour defined by the four existing specs, except the adaptations listed for that feature in the Parity_Matrix:
   - F1 pre-match screen with GPS and HR status, Half Length × Periods, start hint, and settings access;
   - F2 match start with a Session and Period 1, and the "Can't start" error;
   - F3 Match Clock per Period, independent of the Sideline, with the Count down display;
   - F4 Stoppage Time "+mm:ss" past the Period Length;
   - F5 end-of-half alert and banner (HALF TIME, FULL TIME, ET HALF TIME, END OF ET), once per crossing, re-armed by a length change above the clock;
   - F6 half prompt on the Primary_Action once the half is due ("Half time?", "Full time?", "ET half time?", "End of ET?");
   - F7 On pitch / Sideline toggle with distinct cues, the Sideline screen with Resume, Stop and End half areas, and the Session timer running throughout;
   - F8 app-owned Playing Time and Sideline time per Period and in total, and on-pitch distance per Period;
   - F9 two Data Pages (progress ring, lock and no-GPS icons, score, Period label, Match Clock, Stoppage, distance, HR with zone; time of day, Playing Time, speed, max speed, calories), cyclic page change, "--" for missing values, metric or statute units;
   - F10 HR zone next to the heart rate when zones are available;
   - F11 End half from the Match Menu with a confirmation that names the Period;
   - F12 Break screens (HALF TIME, EXTRA TIME, ET HALF TIME, FULL TIME) with Break duration, completed Period distance, Playing Time, average HR and Sideline time, and the next-Period hint;
   - F13 End match from a Break with confirmation;
   - F14 Knockout setting and the Full-Time Decision, including back to the FULL TIME Break screen and reopening it;
   - F15 Extra Time with two ET Halves of ET Length, their labels, banners and prompts;
   - F16 the Shootout: four tap areas, Kick marks, Undo kick, the 30-Kick cap, the decided banner once per change, End shootout with confirmation, and the Shootout Match Menu;
   - F17 score tracking: goal taps, the goal cue and GOAL flash, Undo Goal with "No goals", the score display, and a mid-match toggle that applies at the next Match;
   - F18 the Lock, including the unlock cue;
   - F19 back never exits, stops or discards a Match;
   - F20 the Summary Screen: totals page and one page per Period played, Elapsed Time frozen or live by end reason, score line with the Shootout Score;
   - F21 the Save menu (Save, Discard with confirmation, Resume by end reason) with "Saved", "Save failed" and "Discard failed";
   - F22 settings: Half Length, ET Length with its cap rules, Knockout, Count down, Position, Score tracking, persistence, validation, defaults and "Not saved";
   - F23 a native soccer workout with GPS route, HR, distance, speed and calories, one lap per Period, and the match facts the Garmin_App writes as FIT developer fields;
   - F24 the GPS rule: route recorded in Periods, not in Breaks, and location off after Save or Discard;
   - F25 the focus-loss hardening: no exit without a deliberate action, every unmapped input consumed in a Match, bounded work and memory, and a safe end when the platform stops the app;
   - F26 toasts and overlays (Saved, errors, No goals, No kicks, GOAL flash, banners) that never change the Match state;
   - F27 the broadcast look: palette colours, team colours, icons for ball, whistle, flag, heart, play, pause, chevrons and flame;
   - F28 Number of Periods fixed at 2.
2. THE Parity_Matrix SHALL list every Garmin_App feature F1 to F28 plus the Garmin-only items (Recording tip, FIT file and Garmin tools, memory and globals budgets, screenshot tour build, Garmin layout math), and for each give the Android_Core or Apple_Core component, the Wear OS API, the watchOS API and the companion role, or "not applicable" with a reason.
3. WHEN a feature is adapted on a platform (for example the Primary_Action instead of the Physical Button), THE Parity_Matrix SHALL state the difference and the reason, and the adapted behaviour SHALL be covered by a test on that platform.
4. FOR ALL Behaviour_Vectors that target a Core, that Core SHALL produce the expected values (Requirement 11), so that the three Cores implement the same match rules.
5. THE Wear_App and THE Watch_App SHALL show, for every string id in list (a) of the Strings_Table, the same text as the Garmin_App `resources/strings/strings.xml`; SHALL not show the ids in list (b); and SHALL show the texts in list (c) exactly as written there for the new-platform-only labels, hints and toasts.

### Requirement 3: Input mapping

**User Story:** As a player, I want controls that fit my watch and still resist sweat and contact, so that I can run a match without looking for buttons that my watch does not have.

#### Acceptance Criteria

1. THE Wear_App and THE Watch_App SHALL provide the Primary_Action through the Action_Bar on every in-match screen and on the pre-match and Summary screens, labelled with the action it performs in the current state, using the Action_Bar labels by state in the Strings_Table, which are drawn from lists (a) and (c) (for example "Start", "Sideline", "On pitch", "2nd half", "Options", "End shootout").
2. WHERE the watch has a Hardware_Primary_Action, THE Wear_App and THE Watch_App SHALL map it to the Primary_Action with the Garmin Physical Button rules, including while the Lock is on.
3. WHILE the Lock is on, THE Wear_App and THE Watch_App SHALL ignore taps on the Action_Bar like any other tap; the Primary_Action SHALL then be available only through the Hardware_Primary_Action or after unlocking.
4. THE Wear_App and THE Watch_App SHALL pass tap positions within the content area above the Action_Bar to the Core input policy, so that goal halves, Sideline areas and Shootout quadrants follow the Garmin rules on that area.
5. WHEN the user holds the content area for at least 0.8 s (a new-platform value; the Garmin_App uses the system hold, whose duration the device decides), THE apps SHALL open the Match Menu when unlocked and unlock when locked, with the Garmin_App rules for each state.
6. WHEN the user swipes up or down, or turns the rotary input (Wear OS crown or bezel, Digital Crown) by one detent, THE apps SHALL change the Data Page or Summary page through the Core input policy (cyclic, ignored while locked).
7. WHILE a Match is in progress, THE Wear_App SHALL disable swipe-to-dismiss and consume the system back event, and THE Watch_App SHALL show no back control on in-match screens, so that back never leaves a Match screen. WHILE a Match is in progress and an overlay is shown, back SHALL close only that overlay.
8. WHILE a Match is in progress, THE apps SHALL consume every key event they do not map, as the Garmin_App does.
9. THE Parity_Matrix SHALL state that system buttons the platform does not deliver to apps (Wear OS primary crown button, Apple side button and Digital Crown press) are not used.

### Requirement 4: Background, Always On and recovery

**User Story:** As a player, I want the match to keep recording when my wrist is down or the screen dims, and to come back if the watch closes the app, so that I never lose a match.

#### Acceptance Criteria

1. FROM kickoff until Save or Discard completes (including the Summary Screen and the Save menu), THE Wear_App SHALL run the Match in a foreground service with an Ongoing Activity, its service type derived from the granted permissions as in design.md (Wear `MatchService`), and THE Watch_App SHALL keep its `HKWorkoutSession` alive (running, or paused in the Summary Screen and Save menu), so that the platform keeps the app alive and offers a direct way back to it. In this requirement and in design.md, "a Match is in progress" means this whole interval.
2. FROM kickoff until Save or Discard completes, THE Core tick (1 Hz) SHALL run whether or not the screen is on, so that the end-of-half alert fires on time.
3. WHILE the screen is in ambient or Always On mode, THE apps SHALL show the Period label, the score (if on) and a Match Clock that stays current, and SHALL not run per-second redraws of their own.
4. WHILE a Match is in progress, THE apps SHALL append every intent with its time to the Match_Journal, and SHALL persist route and heart-rate samples at least every 60 s.
5. WHEN the app starts and finds a Match_Journal with the platform workout still active, THE app SHALL rebuild the Match by replaying the Match_Journal through the Core, reattach to the platform workout, show the screen for the recovered state and show "Match recovered".
6. WHEN the app starts and finds a Match_Journal with no active platform workout, THE app SHALL build a Match_Record from the Match_Journal with the end reason STOPPED, or LOST if the Match_Journal holds a `recorderLost` entry, save it as in Requirement 7 or 8, clear the Match_Journal and open the pre-match screen.
7. IF the Match_Journal cannot be read, THEN THE app SHALL discard it, log an error and open the pre-match screen.
8. FOR ALL intent sequences, replaying the Match_Journal SHALL give the same Match state, Period, Match Clock, Playing Time, Sideline time, score and Shootout as the live Match (round-trip property).
9. IF the platform ends the workout during a Match (Wear OS exercise ended by the system, HealthKit session failure), THEN THE app SHALL enter the Summary Screen with the end reason LOST and show "Recording ended by the watch"; the Save menu SHALL offer Save and Discard and no Resume, and nothing SHALL be written until the user chooses. IF the app is killed in this state, THEN the Match_Journal holds the `recorderLost` entry and recovery SHALL take the criterion 4.6 path (Match_Record saved with the end reason LOST).
10. IF the system kills the Wear_App process during a Match, THEN THE Wear_App SHALL restart its match service without user action and continue the Match as in criterion 4.5 (route paused until the app is opened); IF the platform refuses the restart in the foreground, THEN THE Wear_App SHALL post a "Match recovered" notification that opens the app (not shown if the user denied notifications), keep the Match_Journal, and complete recovery when the user opens the app. A restart that has no permitted background foreground-service type (only location granted) SHALL be treated as refused.
    - Note (user decision 2026-12-12, task 5.12): on Wear OS 7 (API 37) the restart succeeds, but Health Services ends the exercise about 5.5 s later (`AUTO_END_PERMISSION_LOST`), so the Match does not continue; it ends as LOST by criterion 4.9 (Summary, data recorded so far kept, Save or Discard). Accepted; `ACCESS_BACKGROUND_LOCATION` is not requested. See design "Restart after process death (Wear OS)".

### Requirement 5: Alerts and haptics

**User Story:** As a player, I want to feel the end of the half, a goal and a Sideline switch, so that I can tell them apart without looking.

#### Acceptance Criteria

1. THE Wear_App SHALL play distinct vibration waveforms for the end-of-half alert (two 1 s pulses 0.3 s apart), the Shootout decided cue (same as end of half), the goal cue (150 ms), going to the Sideline (600 ms), going back On pitch (300 ms) and unlocking with a hold (100 ms), as the Garmin_App does.
2. THE Watch_App SHALL map these cues to `WKHapticType` values: end of half `.notification` played twice 1.3 s apart, Shootout decided `.success`, goal `.click`, to the Sideline `.directionDown`, On pitch `.directionUp`, unlock `.click` (goal and unlock share a cue as the Garmin 150 ms and 100 ms pulses nearly do; they occur in different states).
3. THE apps SHALL respect the system's vibration and sound settings, and SHALL play no tone of their own. This is an adaptation: the Garmin_App also plays `TONE_ALARM` at the end of the half where the device supports tones and tones are on (not on the vívoactive 3 Music); watch speakers are usually silent during workouts and system sound settings apply on the new platforms (Parity_Matrix F5).
4. WHILE the screen is off or dimmed during a Match, THE apps SHALL still play the end-of-half alert.

### Requirement 6: Settings

**User Story:** As a player, I want the same settings on every watch, so that my match format is the same everywhere.

#### Acceptance Criteria

1. THE Wear_App and THE Watch_App SHALL offer Half Length, ET Length, Knockout match, Count down, Position and Score tracking with the Garmin_App keys, ranges, defaults, cap rules, validation and mid-match effects.
2. THE Wear_App SHALL persist settings with `SharedPreferences`. THE Watch_App SHALL persist settings with `UserDefaults`. WHEN `commit()` returns false, THE Wear_App SHALL show "Not saved" and still use the value for the run. THE Watch_App SHALL show no "Not saved" toast, because `UserDefaults` cannot report a failed write (Parity_Matrix F22 adaptation).
3. THE apps SHALL offer a "Max HR" setting (Off, or 100 to 230 bpm, default Off) because neither platform exposes the user's HR zones to apps. WHERE Max HR is set to m, THE Core SHALL use the six zone bounds `[r(0.5m), r(0.6m), r(0.7m), r(0.8m), r(0.9m), m]`, where r is integer round-half-up (`(m·p + 50) / 100` in integer arithmetic for p = 50, 60, 70, 80, 90), with the Garmin `HrZones.zoneFor` rules: HR below the first bound shows no zone, HR above m shows zone 5. For example m = 185 gives `[93, 111, 130, 148, 167, 185]`. WHERE Max HR is Off, THE apps SHALL show the heart rate without a zone.
4. THE apps SHALL take metric or statute units from the platform locale's measurement system.
5. THE Recording tip (Garmin "Every Second" Data Recording) SHALL be Garmin-only and SHALL NOT appear on the new apps.
6. FOR ALL valid settings, storing then loading SHALL return the same values (round-trip property) in each Core, using the Garmin_App keys plus `maxHr`.

### Requirement 7: Recording on Wear OS and Health Connect

**User Story:** As a player with a Wear OS watch, I want the match saved as a soccer workout in Health Connect, so that my other health apps see it.

#### Acceptance Criteria

1. WHEN a Match starts, THE Wear_App SHALL start a Health Services exercise of type `SOCCER` with auto-pause off and the data types among heart rate, distance, speed, calories and location that the watch supports and whose permissions are granted (heart rate types only with the heart-rate permission; location only with the location permission), and SHALL not pause the exercise until the Match reaches the Summary Screen.
2. THE Wear_App SHALL mark one Health Services lap at each kickoff after the first, so that each Period is one lap as on the Garmin_App.
3. WHILE in a Break, THE Wear_App SHALL keep the exercise running and SHALL not add location samples to the route.
4. WHEN the user saves the Match, THE Wear_App SHALL end the exercise, build the Match_Record and keep it in an on-watch outbox until the Android_Companion confirms it.
5. WHEN the user discards the Match, THE Wear_App SHALL end the exercise and keep no Match_Record.
6. WHEN the Android_Companion receives a valid Match_Record, IT SHALL write to Health Connect one `ExerciseSessionRecord` (exercise type soccer, one `ExerciseLap` per Period, the route, a title with the score line) plus heart rate, distance, total calories and speed records over the Match, using client record ids derived from the Match id so that a repeated write replaces and does not duplicate.
7. IF Health Connect is unavailable, needs an update, or a permission is missing, THEN THE Android_Companion SHALL keep the Match_Record, mark it "Not in Health Connect", offer Retry and the permission flow, and still confirm receipt to the watch.
8. WHERE Health Connect is available on the watch itself (spike S4) and the user has chosen no Android_Companion, THE Wear_App MAY write the same records directly. WHERE Health Connect is not available on the watch, or the Android_Companion is chosen, the Health_Store requirement for Wear OS depends on the Android_Companion, and THE Wear_App SHALL NOT write to Health Connect directly.
9. IF neither the activity-recognition or heart-rate permission nor the location permission is granted, THEN THE Wear_App SHALL not start the Match and SHALL show "Permissions needed", which opens the permission flow; with at least one of them granted the Match starts and the values without a permission show "--".
10. IF another app owns a Health Services exercise when the user starts a Match, THEN THE Wear_App SHALL not start the Match and SHALL show "Another workout is active".
11. THE platform start checks of criteria 7.9 and 7.10 and Requirement 8.5 SHALL run before the Match start is handed to the Core, so that each shows only its own message; "Can't start" SHALL be shown only when the platform API fails after these checks passed.

### Requirement 8: Recording on watchOS and HealthKit

**User Story:** As a player with an Apple Watch, I want the match saved as a soccer workout in Health, so that it shows in Fitness and Health on my iPhone.

#### Acceptance Criteria

1. WHEN a Match starts, THE Watch_App SHALL start an `HKWorkoutSession` with activity type `.soccer` and location type `.outdoor`, and an `HKLiveWorkoutBuilder` with a live data source, and SHALL not pause the session until the Match reaches the Summary Screen.
2. THE Watch_App SHALL record location with Core Location only during Periods and add it to an `HKWorkoutRouteBuilder`.
3. WHEN the user saves the Match, THE Watch_App SHALL add one `.segment` workout event per Period (kickoff to end of the Period) carrying the per-Period facts of the Garmin FIT lap fields (Period number, Stoppage Time, Playing Time, Sideline time) as event metadata, add the match facts of the Garmin FIT session fields as workout metadata (match id, half length, number of periods, position, scores, Shootout Score, ET length, total Playing Time, total Sideline time, end reason) with the keys in design.md "Health store mapping", finish the workout and the route, and keep the Match_Record in the outbox for the iOS_Companion.
4. WHEN the user discards the Match, THE Watch_App SHALL end the session and discard the builder, so that no workout is saved.
5. IF HealthKit authorization for workouts is missing, THEN THE Watch_App SHALL not start the Match and SHALL show "Health access needed" with a way to request it.
6. IF finishing the workout fails, THEN THE Watch_App SHALL show "Save failed", stay in the Save menu and allow Save again.

### Requirement 9: Match Record and sync

**User Story:** As a player, I want finished matches to reach my phone by themselves, so that I can review them there.

#### Acceptance Criteria

1. THE Match_Record SHALL be defined once in `shared/schema/match-record.schema.json` with a schema version, and THE Android_Core and THE Apple_Core SHALL encode and decode it and pass the shared fixtures in `shared/fixtures/match-record/`.
2. THE Wear_App SHALL send each saved Match_Record to the phone with the Wear OS Data Layer (`DataClient` data item with the record as an asset), and SHALL delete it from the outbox only after the Android_Companion confirms it. THE Wear_App and THE Android_Companion SHALL have the same `applicationId` and SHALL be signed with the same key on every build machine (design.md "Android identity, signing and sync retry"), because the Data Layer only connects such apps.
3. THE Watch_App SHALL send each saved Match_Record with `WCSession.transferFile`, and SHALL delete it from the outbox only after the iOS_Companion confirms it.
4. WHILE no phone is reachable, THE watch apps SHALL keep the outbox and show "n not synced" on the pre-match screen when the outbox is not empty. WHILE the outbox is not empty, THE Wear_App SHALL re-send every pending record when `MatchService` starts, each time the pre-match screen is shown, and when the phone capability `futbol_phone` becomes reachable; WHILE the outbox is not empty, THE Watch_App SHALL re-queue every pending record that has no outstanding `WCSessionFileTransfer` at launch, each time the pre-match screen is shown and when `WCSession` activation completes. With an empty outbox these events SHALL trigger no send.
5. WHEN a companion receives a Match_Record, IT SHALL validate it (schema version, size and value limits in design.md) before storing it; IF it is invalid, THEN IT SHALL reject it, log a warning and send a rejection, and the watch SHALL mark it rejected and stop resending it.
6. FOR ALL valid Match_Records, encoding then decoding SHALL return an equal record in each Core (round-trip property), and a record encoded by the Android_Core SHALL decode in the Apple_Core and the other way round (checked with the shared fixtures).

### Requirement 10: Companion apps (decision 3, option C)

**User Story:** As a player, I want to see my match history and details on my phone, so that I can check playing time, scores and my route after the game.

#### Acceptance Criteria

1. THE Android_Companion and THE iOS_Companion SHALL show a list of received Matches, newest first, with date, score line (if any) and Playing Time.
2. WHEN the user opens a Match, THE companion SHALL show the Summary totals, one section per Period with the same values as the watch Summary Screen, the Shootout (if any), and the route as a line drawing with no map tiles. WHEN the Match has no route samples, THE companion SHALL still show the route section, with the placeholder text "No route" (a new-platform-only text in Strings_Table list (c)) in place of the drawing.
3. THE Android_Companion SHALL show for each Match whether it is in Health Connect, and SHALL offer Retry when it is not.
4. THE companions SHALL store Matches on the phone only and SHALL request no network permission or entitlement.
5. THE companions SHALL let the user delete a Match from the companion's own list; deletion SHALL NOT delete the workout from the Health_Store.
6. THE Companions SHALL also provide settings editing (Requirement 18), the live match view (Requirement 19), the Heat_Map (Requirement 20) and FIT_Import (Requirement 21).

### Requirement 11: Shared behaviour vectors

**User Story:** As the developer, I want one set of expected behaviours that every implementation must pass, so that three codebases stay in step without shared source.

#### Acceptance Criteria

1. THE repository SHALL hold Behaviour_Vectors in `shared/vectors/` with a JSON schema, covering at least: a regulation Match with Sideline stretches; every end path (Stop, End half in the last Period, End match in a Break, End match in the Full-Time Decision, End shootout) with Resume from each; Knockout off and on; Extra Time; a Shootout including the decided rule and the Kick cap; goals and Undo Goal; Half Length and ET Length changes during a Match with alert re-arming; the Lock; tap, swipe and back mapping tables; Period naming; score line and time formatting; settings validation and defaults; the Summary Elapsed Time after Stop, a wait in the Save menu, Resume and Stop again; and the Max HR zone bounds for Max HR 100, 185 and 230.
2. EACH Behaviour_Vector SHALL be checked first against the Reference_Core (the Garmin_App) before any new Core is required to pass it.
3. THE Vector_Generator SHALL generate Monkey C test source from the Behaviour_Vectors for the Garmin_App test build, and THE Garmin_App test suite SHALL pass the generated tests.
4. THE Android_Core and THE Apple_Core test suites SHALL take every Behaviour_Vector that targets them from `shared/vectors/` (read at test time, or embedded into generated test source at build time from those files, never copied by hand) and SHALL pass them.
5. A Behaviour_Vector MAY name the Cores it targets; a vector for behaviour that exists only on the new platforms (for example presenter texts, Match_Journal replay, the "Recording ended by the watch" path) SHALL exclude the Reference_Core.
6. IF a Behaviour_Vector is malformed, THEN the Vector_Generator and each Vector_Runner SHALL fail with the file name and the reason, never skip it silently.
7. THE Android_Core and THE Apple_Core test suites SHALL check that every id in Strings_Table list (a) has the text with the same id in the Garmin_App `strings.xml`, that no id of list (b) is defined, and that every id of list (c) has the text in the Strings_Table.

### Requirement 12: Repository layout and Garmin App preservation

**User Story:** As the developer, I want the Garmin App to keep working exactly as today inside the new layout, so that the new phase costs it nothing.

#### Acceptance Criteria

1. THE Garmin_App sources (`manifest.xml`, `monkey.jungle`, `tour.jungle`, `source/`, `resources/`, `test/`) SHALL move to `garmin/` with `git mv` in one commit that also contains the `GARMIN_DIR` path edits in `scripts/build.sh` and no other content change, so that every commit builds and `git log --follow` works for the moved files.
2. After the move, `scripts/build.sh` SHALL keep its commands, outputs (`bin/futbol.prg`, `bin/futbol-test.prg`, `bin/futbol-tour.prg`) and options, and `scripts/mac-sim.sh` and `scripts/sim-request.sh` SHALL keep working with no change on the Mac side other than updating the script copy.
3. After the move, the README SHALL describe the new layout and the Garmin build, test and simulator steps with the new paths.
4. THE Garmin_App SHALL pass all existing tests with `scripts/build.sh run-tests-batched`, before and after any reorganization and after the generated vector tests are added.
5. THE Garmin_App release build SHALL keep its FIT output, memory budget, 253-globals limit and `(:tour)` rule; the generated vector tests SHALL be `(:test)` code only.
6. THE existing specs in `.kiro/specs/` SHALL stay unchanged; paths in them refer to the layout at the time they were written.

### Requirement 13: Testing without watches

**User Story:** As a developer with no Wear OS watch and no Apple Watch, I want every platform tested on emulators and simulators with simulated sensors, so that I can trust the apps before anyone wears them.

#### Acceptance Criteria

1. THE Android_Core and THE Apple_Core SHALL have unit and property tests for every rule module (ported from the Garmin_App tests, with a seeded generator and at least 100 iterations per property) plus the Behaviour_Vectors.
2. THE Wear_App SHALL have JVM tests on the Build_Host for its adapters (with fakes for Health Services, Data Layer, vibration and storage) and screenshot tests of every screen (Robolectric with Roborazzi), and instrumented tests on a Wear OS emulator on the Mac.
3. THE Wear_App emulator tests SHALL use Health Services synthetic data (Wear OS 4 or later emulator) for heart rate, location, speed, distance and calories, and SHALL check that the Data Pages show non-"--" values for each.
4. THE Watch_App SHALL have XCTest tests for its adapters with fakes, and XCUITest tests on the watchOS simulator that drive a Match through every end path with a simulated route (`shared/fixtures/routes/pitch-loop.gpx`) and capture a screenshot of every screen.
5. THE apps SHALL have a demo mode, enabled only in debug builds by a launch argument, that replaces time, metrics and the recorder with fakes so that a full Match (2 × 45 + 2 × 15 + Shootout) runs in under 2 minutes for UI tests and screenshots.
6. THE Health_Store writes SHALL be verified by reading them back: an instrumented test on an Android phone emulator (API 34 or later, Health Connect built in) writes a fixture Match_Record and reads the session, laps, route and heart rate by client record id; an XCTest on the watchOS simulator finishes a short real workout and reads the `HKWorkout` by its match id metadata. Health permissions SHALL be granted without manual steps where the platform allows it: `adb shell pm grant` on Android; on the watchOS simulator, a setup UI test (`HealthAuthSetupTest`) that accepts the HealthKit authorization sheet and runs first, with a documented one-time manual grant per simulator as the fallback (design.md "HealthKit authorization in tests"). WHEN the fallback is used, THE `HKWorkout` read-back test SHALL still run and SHALL not be skipped or blocked; the manual grant is a precondition outside CI control, documented in `docs/testing.md`.
7. THE sync SHALL be verified at two levels: adapter tests with fakes on every run, and an end-to-end check on paired emulators (Wear OS + phone) and paired simulators (watchOS + iOS) before each phase sign-off.
8. THE design SHALL list the checks that only a real watch can do (for example real GPS on a pitch, sweat and palm touches, haptic strength, battery over 90 minutes, Hardware_Primary_Action behaviour, Always On on hardware), so that the user can run them later.

### Requirement 14: Build split between Linux and the Mac

**User Story:** As the developer, I want to know what builds where, so that I can work on the Build_Host and use the Mac only for what needs it.

#### Acceptance Criteria

1. THE Build_Host SHALL build and test, natively or in a Docker image where the host's glibc 2.26 is too old for a tool (spike S3): the Garmin_App (as today), the Android_Core, the Wear_App and Android_Companion APKs with their JVM, lint and screenshot tests, the Apple_Core with `swift test` in a Docker Swift image, and the Vector_Generator.
2. THE Mac SHALL build and test: the Watch_App and iOS_Companion with Xcode, the Apple_Core with Xcode's toolchain, the Android emulator tests, and the Garmin simulator (as today).
3. THE Mailbox SHALL gain fixed actions that sync the source tree from the Build_Host and run each Mac test suite, returning a result file and logs to the Build_Host; any other word SHALL still be rejected. Because these actions run build scripts taken from the Build_Host tree, THE Mac SHALL accept them only when the user starts `mac-sim.sh` with `--allow-build-actions`, and the design SHALL state this trust change (design.md "Trust").
4. THE Xcode project SHALL be generated from a text spec (`apple/project.yml`, XcodeGen) so that it can be edited on the Build_Host; the generated `.xcodeproj` SHALL not be committed.
5. WHERE CI is enabled, a GitHub Actions workflow SHALL run the Build_Host test set on every push, and a manually triggered macOS job SHALL run the Mac test set.

### Requirement 15: Privacy and permissions (non-functional)

**User Story:** As a player, I want my health and location data to stay on my devices, so that this project never handles it anywhere else.

#### Acceptance Criteria

1. THE Wear_App and THE Android_Companion manifests SHALL not contain the `INTERNET` permission, and a build check SHALL fail if the merged manifest gains it.
2. THE Watch_App and THE iOS_Companion SHALL contain no networking code; THE Watch_App SHALL have no entitlement beyond `com.apple.developer.healthkit`, and its Info.plist SHALL declare only the `workout-processing` background mode and the location-when-in-use and Health usage descriptions. THE iOS_Companion SHALL have no entitlement.
3. THE apps SHALL request only the permissions listed in design.md, each with its rationale text, at the moment it is first needed.
4. THE apps SHALL not log route coordinates, heart-rate values or scores at any level in release builds.

### Requirement 16: Performance and robustness (non-functional)

**User Story:** As a player, I want the app to stay responsive and stable through a long match, so that it never fails at 90 minutes.

#### Acceptance Criteria

1. THE Core tick SHALL do work that does not grow with Match length, and THE apps SHALL hold at most one in-memory copy of route and heart-rate samples.
2. THE apps SHALL record a 2 × 45 + 2 × 15 minute Match with a 30-Kick Shootout on the emulator or simulator in demo mode without a crash, and a real-time 2 × 10 minute Match with simulated sensors.
3. THE Core SHALL be called only on the main thread; platform callbacks SHALL hand their data to the main thread before calling the Core, checked by assertions in debug builds.

### Requirement 17: Decision record

**User Story:** As the user, I want the open decisions laid out with their trade-offs, so that I can decide before implementation starts.

#### Acceptance Criteria

1. THE design SHALL record decision 1 (two fully native app families) as decided by the user, with the benefits of the native option that answered the user's question and a short note on the rejected shared-core option.
2. THE design SHALL analyze open decision 2 (Garmin reorganization) and open decision 3 (companion scope and sync), give the options with their trade-offs and a recommendation for each, and state which tasks change with each option. IF the user has not explicitly chosen an option for open decision 2 or open decision 3, THEN implementation SHALL remain blocked until the user explicitly selects an option for each; the recommended option SHALL NOT be applied by default.
3. THE tasks SHALL start with the spikes that confirm the platform assumptions the design depends on, and SHALL not start an app phase until its spikes pass or the design is revised.
4. THE design SHALL record the user's choices: decision 2 option A (move the Garmin_App into `garmin/`) and decision 3 option C (extended companions), with the heat-map and live-view choices listed under "Decisions taken by the user".

### Requirement 18: Settings editing from the phone

**User Story:** As a player, I want to set up my match format on my phone before the game, so that I don't have to scroll through pickers on the watch.

#### Acceptance Criteria

1. THE Companions SHALL offer the same settings as the watch apps (Half Length, ET Length, Knockout match, Count down, Position, Score tracking, Max HR), with the ranges, defaults and cap rules of the Core `SettingsModel`.
2. THE Companions SHALL show the watch's current settings as last reported by the watch, and SHALL show "Watch not connected" when the watch is not reachable and no settings have been reported yet.
3. WHEN the user changes a setting on a Companion, THE Companion SHALL send a Settings_Push to its watch app: the Android_Companion with the Wear OS Data Layer, the iOS_Companion with WatchConnectivity, both delivered by the system when the watch becomes reachable.
4. WHEN a watch app receives a Settings_Push, IT SHALL validate every value with the Core `SettingsModel`, persist the valid values as in Requirement 6.2, ignore invalid values with a warning log, and report its resulting settings back to the Companion.
5. WHILE a Match is in progress, THE watch app SHALL keep a received Settings_Push pending and SHALL apply it only after Save or Discard completes, so that a phone change never alters a Match in progress.
6. WHEN settings are changed on both the watch and a Companion, THE watch's settings SHALL win: the watch reports its settings after every change, and the Companion SHALL replace its shown values with the reported ones.
7. FOR ALL valid settings, a Settings_Push encoded by a Companion and decoded by its watch app SHALL give the same values (round-trip property).

### Requirement 19: Live match view on the phone

**User Story:** As a player or a parent on the sideline, I want to follow the match clock and score on the phone, so that I can see the match state without looking at the watch.

#### Acceptance Criteria

1. WHILE a Match is in progress and the live match view is open in the foreground on a Companion, THE watch app SHALL send a Live_Status to that Companion about every 10 s, and immediately after each goal, Undo Goal, Sideline toggle, Period start or end, Shootout Kick, and the end of the Match.
2. WHILE the live match view is not open, or no Match is in progress, THE watch app SHALL send no Live_Status.
3. THE watch apps SHALL send Live_Status only over the platform's live messaging channel (Wear OS `MessageClient`, WatchConnectivity `sendMessage`) and SHALL drop a Live_Status that cannot be delivered, with no queueing or retry.
4. THE Companion SHALL show the latest Live_Status: Period label, Match Clock advanced locally between updates, Stoppage Time, score (if on), Playing Time, On pitch or Sideline, distance and heart rate, with "--" for missing values.
5. IF no Live_Status has arrived for 30 s while the live match view is open, THEN THE Companion SHALL show "Watch not connected" and stop advancing the clock.
6. THE live match view SHALL be read-only: the Companion SHALL offer no control that changes the Match.
7. THE Live_Status SHALL be built by a presenter in each Core from the same read model the watch screens use, so that the phone shows the same values as the watch at the moment of sending.
8. WHEN a Companion receives a Live_Status, IT SHALL validate it (size and value limits in design.md) and SHALL ignore an invalid one with a warning log.

### Requirement 20: Heat map

**User Story:** As a player, I want to see where on the pitch I spent my time, so that I can understand my positioning after the game.

#### Acceptance Criteria

1. WHEN the user opens a synced or imported Match that has route samples, THE Companion SHALL show a Heat_Map of the route points recorded during Periods, drawn on a plain pitch outline with no map tiles.
2. THE Companion SHALL compute the Heat_Map on the phone from the Match_Record after the watch has synced it; no Heat_Map SHALL be computed or shown on the watch.
3. THE Companion SHALL let the user show the Heat_Map for the whole Match or for one Period.
4. THE Companion SHALL fit the pitch outline to the route's extent and orient it along the route's main axis, so that the Heat_Map needs no setup by the user.
5. WHEN the Match or the chosen Period has no route samples, THE Companion SHALL show the placeholder "No route" in place of the Heat_Map.
6. THE Heat_Map density grid SHALL be computed by each Core, and FOR ALL route fixtures in `shared/fixtures/`, the Android_Core and the Apple_Core SHALL produce the same grid (checked by a Behaviour_Vector targeting `android` and `apple`).
7. THE Heat_Map SHALL fetch nothing from the network (Requirement 15).

### Requirement 21: Garmin FIT import

**User Story:** As a player who also uses the Garmin App, I want to bring my Garmin matches into the phone app, so that all my matches are in one history.

#### Acceptance Criteria

1. THE Companions SHALL let the user pick a `.fit` file with the platform file picker (Android Storage Access Framework, iOS document picker) and SHALL read only the file the user picked.
2. WHEN the picked file is a Garmin_App soccer activity, THE Companion SHALL build a Match_Record from it: one Period per lap, the match facts from the Garmin_App FIT developer fields (`docs/fit-schema.md`), the route from the record positions and speeds, and the heart-rate samples.
3. WHEN the picked file is a valid FIT activity without the Garmin_App developer fields, THE Companion SHALL import it with the values the file holds and "--" for the Futbol facts it lacks, or SHALL reject it with "Not a Futbol activity"; design.md SHALL state which.
4. IF the file is not a valid FIT file, exceeds the size limit in design.md, or fails Match_Record validation (Requirement 9.5), THEN THE Companion SHALL import nothing and SHALL show "Import failed".
5. WHEN a file with the same FIT activity id as an imported Match is picked again, THE Companion SHALL replace the existing Match and SHALL not add a duplicate.
6. THE Companions SHALL mark imported Matches as imported from Garmin, SHALL show them in the same list and detail views as synced Matches, and SHALL not write them to a Health_Store.
7. THE FIT decoding SHALL use the Garmin FIT SDK for the platform, SHALL run on the phone only, and SHALL not reimplement match rules; the mapping from FIT messages to a Match_Record SHALL be tested with FIT fixtures produced by the Garmin_App simulator and kept in `shared/fixtures/fit/`.
8. FOR ALL FIT fixtures in `shared/fixtures/fit/`, the Android_Companion and the iOS_Companion SHALL produce Match_Records that are equal apart from their local ids (checked through the shared expected-record fixtures).

## Out of Scope

- Publishing to Google Play, the App Store or the Connect IQ Store; real-device provisioning beyond what the user does later.
- Testing on physical watches in this phase (the real-watch checklist is delivered for later).
- Any shared source across Kotlin, Swift and Monkey C (decision 1), including Kotlin Multiplatform and transpilers; only Monkey C test source generated from Behaviour_Vectors is in scope.
- A Garmin phone integration (Connect IQ Mobile SDK, `Communications` permission). Garmin matches reach the Companions only through FIT_Import of a file the user picks.
- Sprint analysis and other derived stats beyond the Heat_Map (the Phase 2 PWA of `futbol-activity-tracker` stays a separate idea).
- Map tiles under the Heat_Map or the route, and any other network access by the apps.
- Controlling a Match from the phone.
- Tiles, complications, widgets and watch faces.
- Localization beyond English.
- Any backend, account or cloud sync of this project's own.
- Changes to the Garmin_App's behaviour or FIT output.
