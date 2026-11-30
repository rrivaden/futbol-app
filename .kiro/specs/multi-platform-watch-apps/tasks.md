# Implementation Plan: Multi-Platform Watch Apps

## Overview

Two native app families (decision 1, decided by the user), following `design.md` in this directory: Kotlin for the Wear_App and Android_Companion with a shared Android_Core, Swift for the Watch_App and iOS_Companion with a shared Apple_Core, and the Garmin App unchanged. The plan goes from risk to features: spikes first, then the shared vectors proven against the Garmin core, then each Core before the app that uses it, then the apps, companions last.

Do not start until the user has approved this spec and answered open decisions 2 and 3. Tasks marked **[D2-A]** apply only if the Garmin move (decision 2, option A) is approved. Tasks marked **[D3-A]** apply to companion option A (recommended); with option B they are skipped, with option C they stay and the backlog phases are added after phase 9.

Conventions for every task:

- Rules live only in the Cores. A behaviour change lands first as a Behaviour_Vector that passes on the Garmin core, then in the Android_Core and Apple_Core.
- Property tests use the seeded `Prng` port (same LCG as `test/Prng.mc`), at least 100 iterations, log seed and step on failure, and start with `// Feature: multi-platform-watch-apps, Property N: <title>` (ported Garmin properties keep the Garmin spec name and number in that comment).
- Commands write full output to a log file and print a summary (like `scripts/build.sh`): `scripts/build.sh run-tests-batched` (Garmin), `scripts/vectors.sh check`, `scripts/android.sh core-test|jvm-test|shots|lint|emu-test`, `scripts/apple.sh core-test-docker|core-test|gen|watch-test|watch-ui-test|ios-test`.
- Mac-only steps run through the Mailbox once phase 3 is done (`scripts/sim-request.sh <action>`), or by hand on the Mac before that.
- Each phase ends with a checkpoint task; do not start the next phase with a failing checkpoint.
- No `INTERNET` permission, no networking code, no logging of coordinates, HR values or scores in release builds.

## Tasks

- [ ] 0. Spikes (design "Spikes (phase 0)")
  - [ ] 0.1 S1 Mac toolchain: record Xcode, Swift, watchOS/iOS simulator versions and the Mac's CPU in `docs/testing.md`; install XcodeGen; build and run a throwaway watch app with the HealthKit entitlement on the simulator without a paid account
    - _Requirements: 13.4, 14.2, 17.3_
  - [ ] 0.2 S2 Swift on Linux: run `swift test` for a throwaway Foundation-only package with JSON decoding in the official `swift` image matching the Mac's Swift version on the Build_Host; record the image tag
    - _Requirements: 1.4, 14.1_
  - [ ] 0.3 S3 Android on Linux: record the Build_Host glibc (`ldd --version`); install the Android command-line SDK on the Build_Host; build a throwaway Wear app and run one Robolectric + Roborazzi test natively; if either fails on glibc 2.26, create `tools/android-docker/` (Ubuntu 22.04, JDK 17, command-line SDK) and repeat inside it; the Mac is the last resort
    - _Requirements: 1.3, 13.2, 14.1_
  - [ ] 0.4 S4 Wear emulator on the Mac: Wear OS 5 arm64 image; `SOCCER` exercise with synthetic data delivers HR, location, speed, distance and calories within 30 s; `adb shell input keyevent KEYCODE_STEM_1` reaches the activity; record `HealthConnectClient.getSdkStatus()` on the watch; record which permission each Health Services data type needs (input to `DataTypes.forConfig`); record whether `adb root` works on the image; kill the process mid-exercise with `adb root` + `kill -9`, or with `adb shell am crash io.github.rrivaden.futbol` if root is unavailable, and record the method for task 5.12; record whether the `START_STICKY` restart's `startForeground(health)` succeeds or throws `ForegroundServiceStartNotAllowedException` (if it throws, apply the design's S4 fallback for Requirement 4.10)
    - _Requirements: 7.1, 7.8, 7.9, 13.3_
  - [ ] 0.5 S5 Data Layer: pair Wear and phone (Google Play image) emulators; both throwaway APKs use `applicationId` `io.github.rrivaden.futbol` and a committed `android/debug.keystore`, the watch APK built on the Build_Host and the phone APK on the Mac; the `futbol_phone` capability is reported reachable; a 500 KB asset data item reaches a phone `WearableListenerService` with the phone app closed; an ack message returns; document the one-time pairing steps in `docs/testing.md`
    - _Requirements: 9.2, 13.7_
  - [ ] 0.6 S6 watchOS workout: `.soccer` session on the watch simulator; record which builder data types arrive; play `pitch-loop.gpx`; check the 1 Hz timer and haptics in Always On; pause the session, Always On for 2 minutes, check the 1 Hz timer kept running and the app was not suspended (else apply the design's S6 fallback: pause only in `finalize()`); `finishWorkout` result queryable; `recoverActiveWorkoutSession` after killing the app; a throwaway `HealthAuthSetupTest` accepts the HealthKit sheet and the grant survives a second run without simulator erase; Double Tap fires a zero-opacity `.handGestureShortcut(.primaryAction)` button; HR samples arrive after `prepare()` and before `startActivity`; whether basal energy samples arrive
    - _Requirements: 3.2, 4.1, 4.2, 8.1, 13.4, 13.6_
  - [ ] 0.7 S7 WatchConnectivity: paired watch and iPhone simulators; `transferFile` watch → phone and `transferUserInfo` back
    - _Requirements: 9.3, 13.7_
  - [ ] 0.8 S8 Health Connect: phone emulator API 34+; `adb shell pm grant` of the health write permissions; insert a session with laps and route; read back by client record id; upsert gives no duplicate; record whether the read-back needs `READ_EXERCISE`, `READ_EXERCISE_ROUTE` and `READ_HEART_RATE` declared (if so, task 6.6 uses a debug-only manifest)
    - _Requirements: 7.6, 13.6_
  - [ ] 0.9 Spike checkpoint: write each spike's result (pass, or the fallback taken) into `docs/testing.md`; if any fallback changes the design, update `design.md` and ask the user before phase 4
    - _Requirements: 17.3_

- [ ] 1. Repository reorganization [D2-A]
  - [ ] 1.1 Record the baseline: run `scripts/build.sh run-tests-batched`, `release` and `tour` on the current layout and save the totals and `.prg` sizes
    - _Requirements: 12.4_
  - [ ] 1.2 In one commit: `git mv manifest.xml monkey.jungle tour.jungle source resources test garmin/` plus the `GARMIN_DIR` edits in `scripts/build.sh` (jungle path, batch jungle `base.sourcePath`, test directory in `plan_test_batches` and the `cp` of `cmd_run_tests_batched`, tour jungle), keeping every command, output path and option, and no other content change, so the commit builds and `git log --follow` works; check `tools/sim-docker/*` and `scripts/mac-sim.sh` still work unchanged (outputs stay in `bin/`)
    - _Requirements: 12.1, 12.2_
  - [ ] 1.3 Update the README in a separate commit: layout section, Garmin paths, a pointer to `docs/testing.md`
    - _Requirements: 12.3_
  - [ ] 1.4 Checkpoint: the three builds give the baseline totals and sizes; run the Mac simulator once with `mac-sim.sh --no-build` after a build
    - _Requirements: 12.2, 12.4, 12.5_

- [ ] 2. Shared artifacts and Garmin vector tests
  - [ ] 2.1 Create `shared/vectors/vector.schema.json` and `shared/vectors/README.md` exactly as in design "Behaviour_Vector format"
    - _Requirements: 11.1, 11.5, 11.6_
  - [ ] 2.2 Create `tools/vectorgen/` (`package.json` with pinned `ajv`, `gen.mjs`, `--self-test` with a fixture vector and its expected Monkey C output); generated files are written flat as `garmin/test/Vec<Name>Test.mc` (or `test/Vec<Name>Test.mc` without [D2-A]), stale `Vec*Test.mc` files are deleted first, and `.gitignore` gains the matching `Vec*Test.mc` pattern; add `scripts/vectors.sh check|gen`
    - _Requirements: 11.3, 11.6_
  - [ ] 2.3 Run `scripts/vectors.sh gen` from `scripts/build.sh test`, `run-tests` and `run-tests-batched`; no change to `plan_test_batches` (the files are flat in the test directory); check that a generated file is planned as a test, not a helper, and never grouped
    - _Requirements: 11.3, 12.4_
  - [ ] 2.4 S9: write `regulation.json` (one vector) and get its generated test passing in `run-tests-batched`
    - _Requirements: 11.2, 11.3_
  - [ ] 2.5 Write the remaining match vectors against the Garmin core: `sideline.json`, `end-paths.json` (every end path with Resume), `summary-elapsed.json` (Stop, 60 s in the Save menu, Resume, Stop again), `knockout-off-preservation.json`, `extra-time.json`, `shootout.json`, `score.json`, `length-changes.json`, `lock.json`, `tour.json`; every expected value must come from running the Garmin core, never from the new Cores
    - _Requirements: 11.1, 11.2_
  - [ ] 2.6 Write the table vectors: `input-tables.json` (tap, swipe, back, consumesUnmapped), `periods-format.json` (periods, format, scoreLine, units, and hrZones for Max HR 100, 185 and 230 per design Property 5), `settings.json` (settingsLoad, settingsSet with invalid types), `shootout` decided cases
    - _Requirements: 11.1, 11.2_
  - [ ] 2.7 Create `shared/schema/match-record.schema.json`, `docs/match-record.md` and `shared/fixtures/match-record/` (valid: regulation, knockout with ET and Shootout, score off, LOST, with 5-element `route` items including null speeds; invalid: one file per validation rule, each naming its rule in a `_expectRule` key)
    - _Requirements: 9.1, 9.5, 9.6_
  - [ ] 2.8 Create `shared/fixtures/routes/pitch-loop.gpx` and `shared/fixtures/hr/match-hr.csv`
    - _Requirements: 13.4, 13.5_
  - [ ] 2.9 Create `shared/parity.md` from the design's Parity Matrix as a checklist (feature × Wear, watchOS, companion) with a test-name column to fill in later phases
    - _Requirements: 1.6, 2.2, 2.3_
  - [ ] 2.10 Checkpoint: `scripts/vectors.sh check`, `node tools/vectorgen/gen.mjs --self-test` and `scripts/build.sh run-tests-batched` pass (existing tests plus generated ones); the release `.prg` size is unchanged
    - _Requirements: 11.2, 11.3, 12.4, 12.5_

- [ ] 3. Build scripts and Mac automation
  - [ ] 3.1 Create `android/` (Gradle wrapper, `settings.gradle.kts` with `:core`, `:wear`, `:phone`, `gradle/libs.versions.toml` pinning Kotlin 2.4.x, AGP, every library in the design's stack) and empty modules that build; `applicationId` `io.github.rrivaden.futbol` in `:wear` and `:phone` with namespaces `futbol.wear` and `futbol.phone`; one debug signing config using a committed `android/debug.keystore` (documented as debug-only in `docs/testing.md`); if S3 needed it, `scripts/android.sh` runs its Build_Host commands in `tools/android-docker/`; `scripts/android.sh` with all its commands (stubs where the module is empty)
    - _Requirements: 1.3, 9.2, 14.1_
  - [ ] 3.2 Create `apple/project.yml` (targets `FutbolWatch` `io.github.rrivaden.futbol.watchkitapp`, `FutbolPhone` `io.github.rrivaden.futbol` embedding it [D3-A], test and UI test targets), `apple/FutbolCore/Package.swift`, and `scripts/apple.sh` with all its commands; git-ignore the generated `.xcodeproj`
    - _Requirements: 1.4, 14.2, 14.4_
  - [ ] 3.3 Add the merged-manifest check to `scripts/android.sh lint`: fail if `android.permission.INTERNET` appears in the Wear or phone merged manifest
    - _Requirements: 15.1_
  - [ ] 3.4 Extend `scripts/mac-sim.sh --watch` and `scripts/sim-request.sh` with the fixed actions `android-emu-test`, `apple-core-test`, `watch-test`, `watch-ui-test`, `ios-test`, accepted only with `mac-sim.sh --allow-build-actions` (design "Trust"): rsync only the output of `git ls-files --cached --others --exclude-standard` plus the git-ignored generated `Vec*Test.mc` files and `shared/fixtures/match-record/generated/*.json` (written as rsync include rules `+ /<path>` followed by `+ */` and `- *`, then `rsync -a --delete --delete-excluded --prune-empty-dirs --filter='. rules'`, because `--delete` does nothing with `--files-from`; globs may match nothing) into `~/futbol-src`, with a check that a file deleted on the Build_Host disappears from `~/futbol-src` on the next action, run the script command under the user's normal account, upload summary, log and screenshots to `~/futbol-sim/results/<id>/`; default timeout 1800 s; unknown words still rejected; document the trust model in `docs/testing.md`
    - _Requirements: 14.3_
  - [ ] 3.5 Checkpoint: with `--allow-build-actions` every new action returns `ok` with the empty modules; without it they return `error: build actions not enabled`; an unknown word returns `error: unknown action`
    - _Requirements: 14.3_

- [ ] 4. Android_Core (`android/core`, package `futbol.core`)
  - [ ] 4.1 Ports (`Ports.kt`), `MetricsSnapshot`, `FieldSpec`, `MatchFacts`, `Stored`, `Logger`, and test fakes mirroring `test/Fakes.mc`; `Prng` port
    - _Requirements: 1.1, 13.1_
  - [ ] 4.2 Port `MatchClock`, `Periods`, `Shootout`, `ScoreTracker`, `Format`, `Units`, `HrZones` (+ `fromMaxHr`) with their Garmin tests and properties
    - _Requirements: 1.1, 6.3, 13.1_
  - [ ] 4.3 Port `SettingsModel` (+ `maxHr`) and `InputPolicy` with their tests and properties
    - _Requirements: 6.1, 6.3, 6.6, 3.4_
  - [ ] 4.4 Port `PeriodStats`, `PeriodStatsAccumulator`, `MatchState` and `MatchController` (all Garmin intents and read model, `updateFacts` at the Garmin field-write moments) with the Garmin controller tests and properties
    - _Requirements: 1.1, 2.1, 13.1_
  - [ ] 4.5 Vector_Runner: read every vector targeting `android` from `shared/vectors` (system property `futbol.shared`), strict parsing, one JUnit dynamic test per vector
    - _Requirements: 2.4, 11.4, 11.6_
  - [ ]* 4.6 Property 1 (vectors pass) is the runner; write Property 7 (overlay events once) and Property 8 (text parity: `Strings.kt` lists (a) and (c) against the Garmin `strings.xml` and design "Strings", list (b) absent, every `strings.xml` id in (a) or (b))
    - **Validates: Requirements 2.1, 2.5, 11.7**
  - [ ] 4.7 Add `EndReason.LOST`, `onRecorderLost()`, and the `recorderLost`/`recorderFails` vectors (targets `android`, `apple`)
    - _Requirements: 4.9_
  - [ ]* 4.8 Write Property 6 (recorder lost)
    - **Validates: Requirement 4.9**
  - [ ] 4.9 Match_Journal: `JournalEntry`, emission from the controller, `restore(entries, now)`, `journal.json` vectors
    - _Requirements: 4.4, 4.5, 4.8_
  - [ ]* 4.10 Write Property 2 (journal round-trip)
    - **Validates: Requirement 4.8**
  - [ ] 4.11 Match_Record: model, `MatchRecordBuilder`, `MatchRecordCodec` (plain UTF-8 JSON), `MatchRecordValidator` with the design's limits; fixture tests (valid decode, each invalid rejected with its `_expectRule`)
    - _Requirements: 9.1, 9.5, 9.6_
  - [ ]* 4.12 Write Property 3 (record round-trip and validity) and Property 4 (settings round-trip with Max HR), Property 5 (zones from Max HR)
    - **Validates: Requirements 6.3, 6.6, 9.1, 9.6**
  - [ ] 4.13 Presenters (including `ActionBarModel` labels per state from design "Strings") and `Theme`/`Strings` per design "Presenters" and "Strings", with `present-*.json` vectors (targets `android`, `apple`) whose texts come from the Garmin UI (`Renderer`, `MatchMenu.mc`, `strings.xml`) and the Strings_Table list (c); `HealthNotes.format` with a `present` vector targeting `android`
    - _Requirements: 2.1, 2.5_
  - [ ] 4.14 Checkpoint: `scripts/android.sh core-test` passes on the Build_Host with every vector; fill the Core column of `shared/parity.md`
    - _Requirements: 1.3, 2.4, 13.1_

- [ ] 5. Wear_App (`android/wear`)
  - [ ] 5.1 Manifest (permissions per design, foreground service types, no `INTERNET`), `MainActivity` with `windowSwipeToDismiss=false`, `MatchService` owning the controller (foreground from kickoff until Save/Discard completes), the 1 Hz tick on the main looper, main-thread assertions; `ServiceTypes.forGranted` and `DataTypes.forConfig` with JVM tests for every combination of `ACTIVITY_RECOGNITION`, `BODY_SENSORS`/`READ_HEART_RATE` and `ACCESS_FINE_LOCATION`, including none (the gate's `PERMISSIONS` block, no `startForeground`)
    - _Requirements: 3.7, 4.1, 4.2, 7.1, 7.9, 15.1, 15.3, 16.3_
  - [ ] 5.2 Adapters: `PrefsStore`, `Haptics` (waveforms of Requirement 5.1, plus `unlock()` called by the UI), `RouteGate` (route items with `speedMps`), `HsMetrics` (validation rules; `elapsedTimeMs` = now − first `start()` and `timerTimeMs` from active duration, tested with the Stop, 60 s wait, Resume script), with JVM tests using fakes
    - _Requirements: 5.1, 5.3, 6.2, 7.3_
  - [ ] 5.3 `StartGate` (`futbol.wear.StartGate`: `PERMISSIONS` for an empty service type or data-type set, `OTHER_WORKOUT` from `getCurrentExerciseInfoAsync`, 5 s timeout and throw → pass with W log) and the PreMatch UI rule (await the gate, toast per block, no `onButton` on a block, `starting` flag); JVM tests for each block, the order, throw, timeout, all granted, and two quick presses giving one `onButton`. `HsRecorder`: synchronous `create` (`ExerciseConfig` from `DataTypes.forConfig` with the gate's cached capabilities, `isGpsEnabled` only with location; false on an API error or when the gate had no capabilities (W log) → "Can't start")/`start`/`stop`/`addLap`/`finalize`/`save`/`discard` per design, exercise-ended → `onRecorderLost` (Summary with LOST, Save and Discard, no Resume, nothing written until the user chooses); JVM tests with a fake `ExerciseClient` wrapper
    - _Requirements: 7.1, 7.2, 7.4, 7.5, 7.9, 7.10, 7.11, 4.9_
  - [ ] 5.4 Ongoing Activity with the chronometer status, ambient screen (Period, score, clock in minutes)
    - _Requirements: 4.1, 4.3_
  - [ ] 5.5 UI screens and overlays from presenter models; `ActionBar`; `KEYCODE_STEM_1`; taps, 0.8 s hold, vertical drag and rotary page change through `InputPolicy` with the custom hold detector that tracks cancellation (Compose UI JVM tests: a 60 dp vertical drag within 300 ms changes the page and calls neither `onHold` nor `onTap`; an 850 ms press calls `onHold` once; a 100 ms press calls `onTap` once); `BackHandler`; unmapped keys consumed
    - _Requirements: 2.1, 3.1, 3.2, 3.3, 3.4, 3.5, 3.6, 3.7, 3.8_
  - [ ] 5.6 Settings screen with pickers, including Max HR; units from the locale
    - _Requirements: 6.1, 6.3, 6.4, 6.5_
  - [ ] 5.7 Roborazzi screenshot tests of every screen and overlay (round and square) from presenter fixtures; record the baseline images
    - _Requirements: 13.2_
  - [ ] 5.8 Demo mode (debug only) with the `tour` vector script; release build check that demo classes are absent
    - _Requirements: 13.5_
  - [ ] 5.9 `FileJournal`, `SampleLog` (36-byte records), `onStartCommand` always returns `START_STICKY` (JVM/Robolectric test that the value returned before kickoff is `START_STICKY`), a null-intent restart with no journal logs I and calls `stopSelf()`, a null-intent restart logs I "restarted by system", recovery at service start including a null-intent system restart (`startForeground` without the location type; no `startForeground` call when that set is empty; on `ServiceStartNotAllowedException`/`SecurityException` or an empty set a "Match recovered" notification opening the app, then stop, journal kept; without `POST_NOTIFICATIONS` no notification, W "recovery waits for app start", stop). JVM/Robolectric cases: null-intent restart with only `ACCESS_FINE_LOCATION` granted and a non-empty journal posts the notification, calls no `startForeground` and stops; `startForeground` throwing `MissingForegroundServiceTypeException` takes the notification path; `POST_NOTIFICATIONS` denied posts nothing, logs W and stops, (replay with an active exercise; build a STOPPED record without one, or LOST if the journal holds `recorderLost`; discard an unreadable journal), "Match recovered" toast; JVM tests
    - _Requirements: 4.4, 4.5, 4.6, 4.7, 4.10_
  - [ ] 5.10 `Outbox` (pending/sent/rejected, delete only on ack) and "n not synced" on PreMatch [D3-A]
    - _Requirements: 7.4, 9.4_
  - [ ] 5.11 `DataLayerSync` and `OutboxListenerService` (data item with asset, `setUrgent()` and `sentAtMs`, ack/reject handling, message validation, `onCapabilityChanged` for `futbol_phone`); re-send of every unacked record on `MatchService` start, on each PreMatch display and when `futbol_phone` becomes reachable, including the lost-ack case; fake Data Layer tests [D3-A]
    - _Requirements: 9.2, 9.4, 9.5_
  - [ ] 5.12 Instrumented tests on the Mac Wear emulator: `SyntheticExerciseTest` (real Match, non-"--" values within 30 s, HR capability removed gives "--"), every end path in demo mode, STEM_1 key, back consumed, recovery after killing the process with the method task 0.4 recorded: `adb root` + `adb shell kill -9 $(adb shell pidof io.github.rrivaden.futbol)` if root works, otherwise `adb shell am crash io.github.rrivaden.futbol` (not `am kill`, which skips foreground-service processes), asserting the PID changed and "restarted by system" was logged before checking that the tick and end-of-half alert continue (if S4 showed the restart's `startForeground` throws, test the "Match recovered" notification path only), and after `adb shell am force-stop` followed by opening the app; the gate toasts (all permissions revoked with `pm revoke`; another exercise started by a test helper app or skipped with a note if the emulator cannot run one)
    - _Requirements: 4.5, 4.10, 7.9, 7.10, 13.2, 13.3, 16.2_
  - [ ] 5.13 Checkpoint: `jvm-test`, `shots`, `lint` on the Build_Host and `android-emu-test` on the Mac pass; a real-time 2 × 10 min Match with synthetic data completes; fill the Wear column of `shared/parity.md`
    - _Requirements: 2.2, 2.3, 16.2_

- [ ] 6. Android_Companion (`android/phone`) [D3-A]
  - [ ] 6.1 Manifest (Health Connect permissions, rationale activity, `VIEW_PERMISSION_USAGE` alias, `<queries>`, no `INTERNET`), `res/values/wear.xml` declaring the `futbol_phone` capability, local match store with atomic writes
    - _Requirements: 10.4, 15.1, 15.3_
  - [ ] 6.2 `PhoneListenerService`: asset size limit, decode and validate with the Android_Core, store, ack or reject, delete the data item, duplicate re-ack
    - _Requirements: 9.2, 9.5_
  - [ ] 6.3 `HealthConnectWriter` per design mapping with client record ids (session with laps, route and `notes` from `HealthNotes.format`; `SpeedRecord` samples from the route items' `speedMps`); pending state and foreground retry
    - _Requirements: 7.6, 7.7_
  - [ ] 6.4 Match list and detail (reusing `SummaryModel`, route `Canvas`), Health Connect status with Retry, delete from the list only
    - _Requirements: 10.1, 10.2, 10.3, 10.5_
  - [ ] 6.5 JVM tests (listener, writer mapping with fakes) and Roborazzi screenshots
    - _Requirements: 13.2_
  - [ ] 6.6 Instrumented Health Connect test on the phone emulator: write a fixture record, read back session, laps, route and heart rate by client record id, repeat with no duplicate
    - _Requirements: 13.6_
  - [ ] 6.7 Checkpoint: paired-emulator end-to-end per design "Sync end to end" (including the phone-off case); fill the companion column of `shared/parity.md`
    - _Requirements: 9.4, 13.7_

- [ ] 7. Apple_Core (`apple/FutbolCore`)
  - [ ] 7.1 Ports, `MetricsSnapshot`, `FieldSpec`, `MatchFacts`, `Stored`, `Logger`, fakes and `Prng`, Foundation only
    - _Requirements: 1.2, 1.4_
  - [ ] 7.2 Port `MatchClock`, `Periods`, `Shootout`, `ScoreTracker`, `Format`, `Units`, `HrZones` (+ `fromMaxHr`), `SettingsModel` (+ `maxHr`), `InputPolicy` with their tests and properties
    - _Requirements: 1.2, 6.1, 6.3, 13.1_
  - [ ] 7.3 Port `PeriodStats`, `PeriodStatsAccumulator`, `MatchState`, `MatchController` (with `LOST`, `onRecorderLost`) with their tests and properties
    - _Requirements: 1.2, 2.1, 4.9, 13.1_
  - [ ] 7.4 Vector_Runner reading `shared/vectors` (path from `#filePath`, override `FUTBOL_SHARED_DIR`), strict parsing
    - _Requirements: 2.4, 11.4, 11.6_
  - [ ] 7.5 Match_Journal, Match_Record (builder, plain JSON codec with `JSONEncoder`/`JSONDecoder`), validator, fixture tests, presenters, `Theme`, `Strings`
    - _Requirements: 4.8, 9.1, 9.5, 9.6, 2.5_
  - [ ]* 7.6 Write Properties 2 to 8 in Swift
    - **Validates: Requirements 2.5, 4.8, 4.9, 6.3, 6.6, 9.1, 9.6, 11.7**
  - [ ] 7.7 Cross-core check: a record encoded by the Android_Core test suite into `shared/fixtures/match-record/generated/` (git-ignored) decodes in the Apple_Core, and the other way round; the Apple_Core cross-core test fails with "run scripts/android.sh core-test first" when that directory has no `.json` file, so a missing input never passes silently
    - _Requirements: 9.6_
  - [ ] 7.8 Checkpoint: `scripts/apple.sh core-test-docker` on the Build_Host and `apple-core-test` on the Mac pass with every vector
    - _Requirements: 1.4, 2.4_

- [ ] 8. Watch_App (`apple/FutbolWatch`)
  - [ ] 8.1 App, `AppDelegate` with workout recovery, Info.plist keys, entitlement, `MatchHost` with the 1 Hz main-queue timer and main-actor checks
    - _Requirements: 4.1, 4.2, 15.2, 16.3_
  - [ ] 8.2 Adapters: `DefaultsStore`, `WatchHaptics` (Requirement 5.2, including the unlock `.click`), `LocationGate` (route items with `CLLocation.speed`, null when `speedAccuracy` < 0), `HKMetrics` (`elapsedTimeMs` rule with the Stop, 60 s wait, Resume script; active kcal or total per S6), with XCTest using fakes
    - _Requirements: 5.2, 5.3, 6.2, 8.2_
  - [ ] 8.3 Apple `StartGate` (`HEALTH_ACCESS` unless `authorizationStatus(for: .workoutType()) == .sharingAuthorized`) and the same PreMatch UI rule, with XCTest for each `HKAuthorizationStatus` value and the two-presses case; the "Health access needed" toast tap requests authorization. `HKRecorder` with synchronous `create` (false only if the session cannot be created → "Can't start"), session paused (not ended) through Summary and the Save menu, two-phase `finalize`, segment events with `FutbolPeriod`/`FutbolStoppageSeconds`/`FutbolPlayingSeconds`/`FutbolSidelineSeconds` metadata, lap events, workout metadata keys per the mapping, route builder, discard, failure → `onRecorderLost`
    - _Requirements: 8.1, 8.3, 8.4, 8.5, 8.6, 7.11, 4.9_
  - [ ] 8.4 UI screens and overlays from presenter models; Action_Bar; hidden Double Tap button; spatial taps, 0.8 s hold, drag and Digital Crown pages; no back on match screens; Always On reduced view
    - _Requirements: 2.1, 3.1, 3.2, 3.3, 3.4, 3.5, 3.6, 3.7, 3.8, 4.3_
  - [ ] 8.5 Settings with pickers, Max HR, units from the locale
    - _Requirements: 6.1, 6.3, 6.4, 6.5_
  - [ ] 8.6 Demo mode (`-FutbolDemo`, `#if DEBUG`) with the `tour` vector script
    - _Requirements: 13.5_
  - [ ] 8.7 `FileJournal`, `SampleLog`, recovery paths (active session, no session with a non-live `HKWorkoutBuilder` from the sample log, unreadable journal)
    - _Requirements: 4.4, 4.5, 4.6, 4.7_
  - [ ] 8.8 `Outbox` and "n not synced" [D3-A]
    - _Requirements: 9.4_
  - [ ] 8.9 `WatchSync` (`transferFile`, ack/reject via userInfo, message validation) with fake WC tests [D3-A]
    - _Requirements: 9.3, 9.4, 9.5_
  - [ ] 8.10 `HealthAuthSetupTest` (design "HealthKit authorization in tests"), run first by `scripts/apple.sh watch-test` and `watch-ui-test`, plus the `simctl privacy` location grant and the manual-grant fallback in `docs/testing.md`; XCUITest: every end path in demo mode with a screenshot per screen; XCTest: a real 2 × 1 min workout with the GPX route, queried by `FutbolMatchId` (type, segment events with their metadata, workout metadata, route)
    - _Requirements: 13.4, 13.6, 16.2_
  - [ ] 8.11 Checkpoint: `watch-test` and `watch-ui-test` pass on the Mac; a real-time 2 × 10 min Match completes on the simulator; fill the watchOS column of `shared/parity.md`
    - _Requirements: 2.2, 2.3, 16.2_

- [ ] 9. iOS_Companion (`apple/FutbolPhone`) [D3-A]
  - [ ] 9.1 `PhoneSync` (receive file, validate with the Apple_Core, store, ack or reject, duplicate re-ack) with XCTest
    - _Requirements: 9.3, 9.5_
  - [ ] 9.2 Match list and detail (reusing `SummaryModel`, route `Canvas`), delete from the list only; no HealthKit and no networking
    - _Requirements: 10.1, 10.2, 10.4, 10.5, 15.2_
  - [ ] 9.3 XCUITest screenshots of list and detail with fixture records
    - _Requirements: 13.4_
  - [ ] 9.4 Checkpoint: paired-simulator end-to-end per design "Sync end to end"; fill the iOS column of `shared/parity.md`
    - _Requirements: 9.4, 13.7_

- [ ] 10. Sign-off
  - [ ]* 10.1 Optional CI: `.github/workflows/ci.yml` with the Linux job on push and the manual macOS job, per design
    - _Requirements: 14.5_
  - [ ] 10.2 Write `docs/testing.md` final version: what runs where, Mailbox actions, emulator and simulator setup, the real-watch checklist
    - _Requirements: 13.8, 14.1, 14.2_
  - [ ] 10.3 Update the README for all four apps
    - _Requirements: 12.3, 14.1_
  - [ ] 10.4 Final checkpoint: every row of `shared/parity.md` has a passing test per platform or a stated "not applicable"; Garmin `run-tests-batched` still passes with its baseline totals plus the generated tests
    - _Requirements: 2.2, 2.3, 12.4_
