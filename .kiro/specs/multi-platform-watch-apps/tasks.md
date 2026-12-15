# Implementation Plan: Multi-Platform Watch Apps

## Overview

Two native app families (decision 1, decided by the user), following `design.md` in this directory: Kotlin for the Wear_App and Android_Companion with a shared Android_Core, Swift for the Watch_App and iOS_Companion with a shared Apple_Core, and the Garmin App unchanged. The plan goes from risk to features: spikes first, then the shared vectors proven against the Garmin core, then each Core before the app that uses it, then the apps, companions last.

Do not start until the user has approved this spec and explicitly chosen an option for open decisions 2 and 3; the recommended option is not applied by default (Requirement 17.2). Tasks marked **[D2-A]** apply only if the Garmin move (decision 2, option A) is approved. Tasks marked **[D3-A]** apply to companion option A (recommended); with option B they are skipped, with option C they stay and the backlog phases are added after phase 9.

Decisions recorded 2026-12-06 (task 0.9, Requirement 17.4): decision 2 = **A**, so every [D2-A] task runs; decision 3 = **C**, so every [D3-A] task stays (C includes A) and the **[D3-C]** task groups 6.20 to 6.35 (Android: Android_Core, Wear_App and Android_Companion parts of Requirements 18 to 21) and 9.20 to 9.34 (Apple: Apple_Core, Watch_App and iOS_Companion parts) are added at the end of the companion phases, each ending with its own checkpoint (design "Companion extensions (decision 3 C)").

Conventions for every task:

- Rules live only in the Cores. A behaviour change lands first as a Behaviour_Vector that passes on the Garmin core, then in the Android_Core and Apple_Core.
- Property tests use the seeded `Prng` port (same LCG as `test/Prng.mc`), at least 100 iterations, log seed and step on failure, and start with `// Feature: multi-platform-watch-apps, Property N: <title>` (ported Garmin properties keep the Garmin spec name and number in that comment).
- Commands write full output to a log file and print a summary (like `scripts/build.sh`): `scripts/build.sh run-tests-batched` (Garmin), `scripts/vectors.sh check`, `scripts/android.sh core-test|jvm-test|shots|lint|emu-test`, `scripts/apple.sh core-test-docker|core-test|gen|watch-test|watch-ui-test|ios-test`.
- Mac-only steps run through the Mailbox once task 0.0 is done (`scripts/sim-request.sh <action>`, with the user running `mac-sim.sh --watch --allow-build-actions` on the Mac); steps the design marks manual (HealthKit sheet per watch simulator, emulator pairing) are done by the user when an action reports `needs-user: <step>`.
- Each phase ends with a checkpoint task; do not start the next phase with a failing checkpoint.
- No `INTERNET` permission, no networking code, no logging of coordinates, HR values or scores in release builds.

## Tasks

- [x] 0. Spikes (design "Spikes (phase 0)")
  - [x] 0.0 Mailbox build and spike actions, brought forward from task 3.4: extend `scripts/sim-request.sh` (allowlist) and `scripts/mac-sim.sh --watch` with the build words `android-emu-test`, `apple-core-test`, `watch-test`, `watch-ui-test`, `ios-test` and the spike words `spike-s1`, `spike-s4`, `spike-s5`, `spike-s6`, `spike-s7`, `spike-s8`, accepted only with `mac-sim.sh --allow-build-actions` (design "Mailbox actions", "Spike actions" and "Trust"); before each action rsync the design's include rules (`git ls-files --cached --others --exclude-standard` plus the git-ignored generated globs, `+ */`, `- *`, then `rsync -a --delete --delete-excluded --prune-empty-dirs --filter='. rules'`) into `~/futbol-src`; build words run their `scripts/android.sh` or `scripts/apple.sh` command, spike words run `spikes/<dir>/run-<sN>.sh`, under the user's normal account; upload summary, log and screenshots to `~/futbol-sim/results/<id>/`; default timeout 1800 s; a spike step that needs the user ends with `needs-user: <step>`; without the flag the new words return `error: build actions not enabled`, any other word `error: unknown action`; restore `docs/testing.md` to one section per spike (keep the S3 section; rewrite S2 as pass with image `swift:6.4.3-bookworm` digest `sha256:92d8f5e313f768e936e0944ceca3c31bd93ff5be9d7453b4838098b49db8b38b`, Swift 6.4.3, 3/3 tests, logs `/tmp/futbol-s2-spike/`; S1 and S8 sections with the steps from `spikes/s1-watch/` and `spikes/s8-health-connect/README.md` and their run scripts; S4–S7 placeholders) and add the trust-model note next to `--allow-build-actions`
    - _Requirements: 14.3, 13.6, 17.3_
  - [x] 0.1 S1 Mac toolchain: record Xcode, Swift, watchOS/iOS simulator versions and the Mac's CPU in `docs/testing.md`; install XcodeGen; build and run a throwaway watch app with the HealthKit entitlement on the simulator without a paid account
    - _Requirements: 13.4, 14.2, 17.3_
  - [x] 0.2 S2 Swift on Linux: run `swift test` for a throwaway Foundation-only package with JSON decoding in the official `swift` image matching the Mac's Swift version on the Build_Host; record the image tag
    - _Requirements: 1.4, 14.1_
  - [x] 0.3 S3 Android on Linux: record the Build_Host glibc (`ldd --version`); install the Android command-line SDK on the Build_Host; build a throwaway Wear app and run one Robolectric + Roborazzi test natively; if either fails on glibc 2.26, create `tools/android-docker/` (Ubuntu 22.04, JDK 17, command-line SDK) and repeat inside it; the Mac is the last resort
    - _Requirements: 1.3, 13.2, 14.1_
  - [x] 0.4 S4 Wear emulator on the Mac: Wear OS 5 arm64 image; `SOCCER` exercise with synthetic data delivers HR, location, speed, distance and calories within 30 s; `adb shell input keyevent KEYCODE_STEM_1` reaches the activity; record `HealthConnectClient.getSdkStatus()` on the watch (this status decides Requirement 7.8: with Health Connect absent on the watch, or the Android_Companion chosen, the Wear_App has no direct Health Connect write path); record which permission each Health Services data type needs (input to `DataTypes.forConfig`); record whether `adb root` works on the image; kill the process mid-exercise with `adb root` + `kill -9`, or with `adb shell am crash io.github.rrivaden.futbol` if root is unavailable, and record the method for task 5.12; record whether the `START_STICKY` restart's `startForeground(health)` succeeds or throws `ForegroundServiceStartNotAllowedException` (if it throws, apply the design's S4 fallback for Requirement 4.10)
    - _Requirements: 7.1, 7.8, 7.9, 13.3_
  - [x] 0.5 S5 Data Layer: pair Wear and phone (Google Play image) emulators; both throwaway APKs use `applicationId` `io.github.rrivaden.futbol` and a committed `android/debug.keystore`, the watch APK built on the Build_Host and the phone APK on the Mac; the `futbol_phone` capability is reported reachable; a 500 KB asset data item reaches a phone `WearableListenerService` with the phone app closed; an ack message returns; document the one-time pairing steps in `docs/testing.md`
    - _Requirements: 9.2, 13.7_
  - [x] 0.6 S6 watchOS workout: `.soccer` session on the watch simulator; record which builder data types arrive; play `pitch-loop.gpx`; check the 1 Hz timer and haptics in Always On; pause the session, Always On for 2 minutes, check the 1 Hz timer kept running and the app was not suspended (else apply the design's S6 fallback: pause only in `finalize()`); `finishWorkout` result queryable; `recoverActiveWorkoutSession` after killing the app; a throwaway `HealthAuthSetupTest` accepts the HealthKit sheet and the grant survives a second run without simulator erase; Double Tap fires a zero-opacity `.handGestureShortcut(.primaryAction)` button; HR samples arrive after `prepare()` and before `startActivity`; whether basal energy samples arrive
    - _Requirements: 3.2, 4.1, 4.2, 8.1, 13.4, 13.6_
  - [x] 0.7 S7 WatchConnectivity: paired watch and iPhone simulators; `transferFile` watch → phone and `transferUserInfo` back
    - _Requirements: 9.3, 13.7_
  - [x] 0.8 S8 Health Connect: phone emulator API 34+; `adb shell pm grant` of the health write permissions; insert a session with laps and route; read back by client record id; upsert gives no duplicate; record whether the read-back needs `READ_EXERCISE`, `READ_EXERCISE_ROUTE` and `READ_HEART_RATE` declared (if so, task 6.6 uses a debug-only manifest)
    - _Requirements: 7.6, 13.6_
  - [x] 0.9 Spike checkpoint: write each spike's result (pass, or the fallback taken) into `docs/testing.md`; if any fallback changes the design, update `design.md` and ask the user before phase 4; confirm the user's explicit choices for open decisions 2 and 3 are recorded before phase 1
    - After the checkpoint, remove the spike words `spike-s1` … `spike-s8` from `scripts/mac-sim.sh` and `scripts/sim-request.sh` (design "Spike actions"); check they now return `error: unknown action` and the build words still work
    - Decisions recorded: D2 = A, D3 = C (2026-12-06); design changes from checkpoint-0.9.md applied (items 1 to 23 in `design.md`, Requirement 17.4).
    - Still open in this task: the spike-word removal above (copy the new `mac-sim.sh` to the Mac and restart the watcher), the Mailbox section of `docs/testing.md`, and moving the `wcd` shim from `spikes/s7-watchconnectivity/SimFix/` to `apple/tools/wcd-shim/` while keeping `spikes/*/build/` and the `prebuilt/` APKs out of git and out of the Mac sync (checkpoint-0.9.md section 4).
    - _Requirements: 17.2, 17.3, 17.4_

- [x] 1. Repository reorganization [D2-A]
  - [x] 1.1 Record the baseline: run `scripts/build.sh run-tests-batched`, `release` and `tour` on the current layout and save the totals and `.prg` sizes
    - _Requirements: 12.4_
  - [x] 1.2 In one commit: `git mv manifest.xml monkey.jungle tour.jungle source resources test garmin/` plus the `GARMIN_DIR` edits in `scripts/build.sh` (jungle path, batch jungle `base.sourcePath`, test directory in `plan_test_batches` and the `cp` of `cmd_run_tests_batched`, tour jungle), keeping every command, output path and option, and no other content change, so the commit builds and `git log --follow` works; check `tools/sim-docker/*` and `scripts/mac-sim.sh` still work unchanged (outputs stay in `bin/`)
    - _Requirements: 12.1, 12.2_
  - [x] 1.3 Update the README in a separate commit: layout section, Garmin paths, a pointer to `docs/testing.md`
    - _Requirements: 12.3_
  - [x] 1.4 Checkpoint: the three builds give the baseline totals and sizes; run the Mac simulator once with `mac-sim.sh --no-build` after a build
    - _Requirements: 12.2, 12.4, 12.5_

- [x] 2. Shared artifacts and Garmin vector tests
  - [x] 2.1 Create `shared/vectors/vector.schema.json` and `shared/vectors/README.md` exactly as in design "Behaviour_Vector format"
    - _Requirements: 11.1, 11.5, 11.6_
  - [x] 2.2 Create `tools/vectorgen/` (`package.json` with pinned `ajv`, `gen.mjs`, `--self-test` with a fixture vector and its expected Monkey C output); generated files are written flat as `garmin/test/Vec<Name>Test.mc` (or `test/Vec<Name>Test.mc` without [D2-A]), stale `Vec*Test.mc` files are deleted first, and `.gitignore` gains the matching `Vec*Test.mc` pattern; add `scripts/vectors.sh check|gen`
    - _Requirements: 11.3, 11.6_
  - [x] 2.3 Run `scripts/vectors.sh gen` from `scripts/build.sh test`, `run-tests` and `run-tests-batched`; no change to `plan_test_batches` (the files are flat in the test directory); check that a generated file is planned as a test, not a helper, and never grouped
    - _Requirements: 11.3, 12.4_
  - [x] 2.4 S9: write `regulation.json` (one vector) and get its generated test passing in `run-tests-batched`
    - _Requirements: 11.2, 11.3_
  - [x] 2.5 Write the remaining match vectors against the Garmin core: `sideline.json`, `end-paths.json` (every end path with Resume), `summary-elapsed.json` (Stop, 60 s in the Save menu, Resume, Stop again), `knockout-off-preservation.json`, `extra-time.json`, `shootout.json`, `score.json`, `length-changes.json`, `lock.json`, `tour.json`; every expected value must come from running the Garmin core, never from the new Cores
    - _Requirements: 11.1, 11.2_
  - [x] 2.6 Write the table vectors: `input-tables.json` (tap, swipe, back, consumesUnmapped), `periods-format.json` (periods, format, scoreLine, units, and hrZones for Max HR 100, 185 and 230 per design Property 5), `settings.json` (settingsLoad, settingsSet with invalid types), `shootout` decided cases
    - _Requirements: 11.1, 11.2_
  - [x] 2.7 Create `shared/schema/match-record.schema.json`, `docs/match-record.md` and `shared/fixtures/match-record/` (valid: regulation, knockout with ET and Shootout, score off, LOST, with 5-element `route` items including null speeds; invalid: one file per validation rule, each naming its rule in a `_expectRule` key)
    - Decision 3 C (design "Match_Record", imported records, and Validation rules): the schema also allows `app` `garmin` with an `import.fitActivityId`, a null `endReason` and null `accuracyM` for imported records only, and `shootout` gets `home`/`away` counts with `kicks` required for watch records and absent for imports; add valid and invalid fixtures for these rules, plus `valid-pitch-loop.json` built from `shared/fixtures/routes/pitch-loop.gpx` (used by the `heatMap` vectors)
    - _Requirements: 9.1, 9.5, 9.6_
  - [x] 2.8 Create `shared/fixtures/routes/pitch-loop.gpx` and `shared/fixtures/hr/match-hr.csv`
    - _Requirements: 13.4, 13.5_
  - [x] 2.9 Create `shared/parity.md` from the design's Parity Matrix as a checklist (feature × Wear, watchOS, companion) with a test-name column to fill in later phases
    - Include the decision 3 C rows C1 to C4 (settings from the phone, live match view, Heat_Map, FIT_Import) with Wear, watchOS and companion columns
    - _Requirements: 1.6, 2.2, 2.3_
  - [x] 2.10 Checkpoint: `scripts/vectors.sh check`, `node tools/vectorgen/gen.mjs --self-test` and `scripts/build.sh run-tests-batched` pass (existing tests plus generated ones); the release `.prg` size is unchanged
    - _Requirements: 11.2, 11.3, 12.4, 12.5_

- [x] 3. Build scripts and Mac automation
  - [x] 3.1 Create `android/` (Gradle wrapper, `settings.gradle.kts` with `:core`, `:wear`, `:phone`, `gradle/libs.versions.toml` pinning Kotlin 2.4.x, AGP, every library in the design's stack) and empty modules that build; `applicationId` `io.github.rrivaden.futbol` in `:wear` and `:phone` with namespaces `futbol.wear` and `futbol.phone`; one debug signing config using a committed `android/debug.keystore` (documented as debug-only in `docs/testing.md`); if S3 needed it, `scripts/android.sh` runs its Build_Host commands in `tools/android-docker/`; `scripts/android.sh` with all its commands (stubs where the module is empty)
    - Mac side (S4, S5): `scripts/android.sh` sets `JAVA_HOME=$(/usr/libexec/java_home -v 21)` (Corretto 21) and never uses Android Studio's bundled JBR 25; with no JDK 21 the action ends with `needs-user: brew install --cask corretto@21`
    - Emulators (S5): `scripts/android.sh` finds the watch and phone by AVD name (`adb -s <serial> emu avd name`, defaults `Wear_OS_XL_Round` and `Pixel_3a_API_34`, overridable), names every `adb` call with `-s`, and never stops or restarts a paired emulator; the Wear image is Wear OS 7 (API 37, `android-37.0;android-wear-signed;arm64-v8a`)
    - _Requirements: 1.3, 9.2, 14.1_
  - [x] 3.2 Create `apple/project.yml` (targets `FutbolWatch` `io.github.rrivaden.futbol.watchkitapp`, `FutbolPhone` `io.github.rrivaden.futbol` embedding it [D3-A], test and UI test targets), `apple/FutbolCore/Package.swift`, and `scripts/apple.sh` with all its commands; git-ignore the generated `.xcodeproj`
    - `scripts/apple.sh` (S1, S6): picks the watch simulator by name (`Apple Watch Series 12 (42mm)`, override `SIM_UDID`), requires a running `DeviceHub` (or `Simulator`) process, uses Device Hub "Controls > Lock" for Always On, never erases the simulator
    - Simulator E2E (S7): `scripts/apple.sh` loads the simulator-only `wcd` shim from `apple/tools/wcd-shim/` in both simulators as `run-s7.sh` does, removes it on every exit path, and launches the phone app before waiting for delivery; the shim is never linked into an app target
    - _Requirements: 1.4, 14.2, 14.4_
  - [x] 3.3 Add the merged-manifest check to `scripts/android.sh lint`: fail if `android.permission.INTERNET` appears in the Wear or phone merged manifest
    - _Requirements: 15.1_
  - [x] 3.4 Extend `scripts/mac-sim.sh --watch` and `scripts/sim-request.sh` with the fixed actions `android-emu-test`, `apple-core-test`, `watch-test`, `watch-ui-test`, `ios-test`, accepted only with `mac-sim.sh --allow-build-actions` (design "Trust"): rsync only the output of `git ls-files --cached --others --exclude-standard` plus the git-ignored generated `Vec*Test.mc` files and `shared/fixtures/match-record/generated/*.json` (written as rsync include rules `+ /<path>` followed by `+ */` and `- *`, then `rsync -a --delete --delete-excluded --prune-empty-dirs --filter='. rules'`, because `--delete` does nothing with `--files-from`; globs may match nothing) into `~/futbol-src`, with a check that a file deleted on the Build_Host disappears from `~/futbol-src` on the next action, run the script command under the user's normal account, upload summary, log and screenshots to `~/futbol-sim/results/<id>/`; default timeout 1800 s; unknown words still rejected; document the trust model in `docs/testing.md`
    - Done early in task 0.0; here only confirm the words work with the phase 3 modules.
    - Confirm the phase 0 Mailbox changes still hold (design "Mailbox actions"): the Connect IQ simulator starts only when `screenshot` or `reload` needs it (`--garmin` starts it at once); every ssh, scp and rsync call has a time limit (`NET_TIMEOUT` 60 s, `BULK_TIMEOUT` 600 s) with a reset of a stuck shared connection; results are uploaded as `.part`, renamed and re-sent until delivered, and the action is not run again
    - _Requirements: 14.3_
  - [x] 3.5 Checkpoint: with `--allow-build-actions` every new action returns `ok` with the empty modules; without it they return `error: build actions not enabled`; an unknown word returns `error: unknown action`
    - _Requirements: 14.3_

- [x] 4. Android_Core (`android/core`, package `futbol.core`)
  - [x] 4.1 Ports (`Ports.kt`), `MetricsSnapshot`, `FieldSpec`, `MatchFacts`, `Stored`, `Logger`, and test fakes mirroring `test/Fakes.mc`; `Prng` port
    - `MatchFacts` carries the Garmin FIT values (`etLen` 0 and `penHome`/`penAway` 255 until played, null only without knockout fields, `secU16` saturation); `Stored` has a `Long` variant (design "Ports")
    - `FakeRecorder.calls` logs only lifecycle calls; `facts` is the last `MatchFacts`, `factsAtLapClose` records one on each `addLap()` and successful `save()`, `updateFactsCount` counts updates; `FakeTime.epochMs()`, `FakeLogger` and per-cue `FakeAlerts` counts (including `sidelineOn`, `sidelineOff`); `FakeMetrics` derives `elapsedTimeMs` from `FakeRecorder` and `nullInfo` is all-null
    - _Requirements: 1.1, 13.1_
  - [x] 4.2 Port `MatchClock`, `Periods`, `Shootout`, `ScoreTracker`, `Format`, `Units`, `HrZones` (+ `fromMaxHr`) with their Garmin tests and properties
    - _Requirements: 1.1, 6.3, 13.1_
  - [x] 4.3 Port `SettingsModel` (+ `maxHr`) and `InputPolicy` with their tests and properties
    - The four `InputPolicy` tests that construct `MatchController` are ported in 4.4; setters take `Any?`
    - _Requirements: 6.1, 6.3, 6.6, 3.4_
  - [x] 4.4 Port `PeriodStats`, `PeriodStatsAccumulator`, `MatchState` and `MatchController` (all Garmin intents and read model, `updateFacts` at the Garmin field-write moments) with the Garmin controller tests and properties
    - The constructor takes every port of design "Ports" (including `JournalPort`, `Logger`); the read model adds the Match_Record builder inputs (design "Ports", "Read model for the Match_Record builder")
    - Tests that asserted Garmin recorder field calls are re-expressed on `FakeRecorder.facts`, `factsAtLapClose` and `updateFactsCount`; the FIT H-latch assertions are dropped with a line in `shared/parity.md`; new enum values (`LOST`, any new intent) are appended after the existing ones
    - _Requirements: 1.1, 2.1, 13.1_
  - [x] 4.5 Vector_Runner: read every vector targeting `android` from `shared/vectors` (system property `futbol.shared`), strict parsing, one JUnit dynamic test per vector
    - Declare `shared/` and `garmin/resources/strings/strings.xml` as `:core:test` inputs so a vector edit reruns the tests; map `gpsQuality` to `NONE`/`WEAK`/`OK` with the `PreMatchView.gpsStatus` rule; decimal `format` arguments are passed as `Float`; support the `restore` step and `journal` key
    - _Requirements: 2.4, 11.4, 11.6_
  - [x] 4.6 Property 1 (vectors pass) is the runner; write Property 7 (overlay events once) and Property 8 (text parity: `Strings.kt` lists (a) and (c) against the Garmin `strings.xml` and design "Strings", with "No route" part of list (c), list (b) absent, every `strings.xml` id in (a) or (b))
    - **Validates: Requirements 2.1, 2.5, 11.7**
  - [x] 4.7 Add `EndReason.LOST`, `onRecorderLost()`, and the `recorderLost`/`recorderFails` vectors (targets `android`, `apple`)
    - Semantics per design "Match_Journal and recovery" (`onRecorderLost()`); after the schema edit run `scripts/vectors.sh check`, `node tools/vectorgen/gen.mjs --self-test` and `scripts/build.sh run-tests-batched`; the new vectors do not target `garmin`
    - _Requirements: 4.9_
  - [x] 4.8 Write Property 6 (recorder lost)
    - **Validates: Requirement 4.9**
  - [x] 4.9 Match_Journal: `JournalEntry`, emission from the controller, `restore(entries, now)`, `journal.json` vectors
    - Extend `vector.schema.json`, `shared/vectors/README.md` and design "Behaviour_Vector format" with `do: "restore"`, `endRecovered` and the `journal` key (new Cores only); replay runs on inert ports with a `SwitchableTimeSource`, re-derives `_alertFired`, restores closed `PeriodStats` and the last metrics snapshot; append failure disables recovery for the Match; the Core clears the journal after a successful `save()`/`discard()`; add `endRecovered()` (Requirement 4.6) with vectors for "restore after the alert gives no second `endOfHalf`" and for STOPPED and LOST recovery
    - _Requirements: 4.4, 4.5, 4.8_
  - [x] 4.10 Write Property 2 (journal round-trip)
    - **Validates: Requirement 4.8**
  - [x] 4.11 Match_Record: model, `MatchRecordBuilder`, `MatchRecordCodec` (plain UTF-8 JSON), `MatchRecordValidator` with the design's limits; fixture tests (valid decode, each invalid rejected with its `_expectRule`)
    - The validator walks the parsed JSON tree and checks `docs/match-record.md` rules 1..41 in order, first failure wins; unknown keys are ignored; the codec treats a null optional key as absent so `decode(encode(r)) == r`
    - Decision 3 C: `MatchRecordValidator` includes the imported-record rules (`app` `garmin`, `import.fitActivityId`, null `endReason`, null `accuracyM`, `shootout` counts with optional `kicks`) and their fixtures
    - _Requirements: 9.1, 9.5, 9.6_
  - [x] 4.12 Write Property 3 (record round-trip and validity) and Property 4 (settings round-trip with Max HR), Property 5 (zones from Max HR)
    - P3 drives the real controller with `Prng` and a random sample log, and writes a fixed number of seeded records into `shared/fixtures/match-record/generated/` (cleared first) for task 7.7
    - **Validates: Requirements 6.3, 6.6, 9.1, 9.6**
  - [x] 4.13 Presenters (including `ActionBarModel` labels per state from design "Strings") and `Theme`/`Strings` per design "Presenters" and "Strings", with `present-*.json` vectors (targets `android`, `apple`) whose texts come from the Garmin UI (`Renderer`, `MatchMenu.mc`, `strings.xml`) and the Strings_Table list (c); `HealthNotes.format` with a `present` vector targeting `android`
    - Runs after 4.11 (`HealthNotes.format` takes a Match_Record); `StringsParityTest` hard-codes lists (a), (b) and (c) from design "Strings"; the `<m:ss>` in `HealthNotes` is `Format.mmss` text
    - Decision 3 C: `Strings.kt` list (c) also holds `WatchNotConnected`, `ImportFailed`, `NotFutbolActivity` and `ImportedFromGarmin` (design "Strings"), so Property 8 covers them
    - _Requirements: 2.1, 2.5_
  - [x] 4.14 Checkpoint: `scripts/android.sh core-test` passes on the Build_Host with every vector; fill the Core column of `shared/parity.md`
    - _Requirements: 1.3, 2.4, 13.1_

- [x] 5. Wear_App (`android/wear`)
  - [x] 5.1 Manifest (permissions per design, foreground service types, no `INTERNET`), `MainActivity` with `windowSwipeToDismiss=false`, `MatchService` owning the controller (foreground from kickoff until Save/Discard completes), the 1 Hz tick on the main looper, main-thread assertions; `ServiceTypes.forGranted` and `DataTypes.forConfig` with JVM tests for every combination of `ACTIVITY_RECOGNITION`, `BODY_SENSORS`/`READ_HEART_RATE` and `ACCESS_FINE_LOCATION`, including none (the gate's `PERMISSIONS` block, no `startForeground`)
    - Permissions per S4 (design "Permissions, foreground-service type and data types"): `BODY_SENSORS` with `maxSdkVersion="35"` plus `android.permission.health.READ_HEART_RATE`, and the runtime request on API 36+ asks for `READ_HEART_RATE`; `DataTypes.forConfig` uses the S4 table: heart rate types need `READ_HEART_RATE` on API 36+ and `BODY_SENSORS` on API 33–35, `LOCATION` and the GPS flag need `ACCESS_FINE_LOCATION` with the exercise started while `MainActivity` is visible, `DISTANCE_TOTAL` and `CALORIES_TOTAL` need `ACTIVITY_RECOGNITION`; `ACCESS_COARSE_LOCATION` is declared and requested together with `ACCESS_FINE_LOCATION` (FINE alone is ignored at `targetSdk` 31+), `ServiceTypes.forGranted` accepts either for the location type, `DataTypes`/GPS stay FINE-only; the JVM tests cover API 35 and API 36 for each combination, including COARSE-only
    - _Requirements: 3.7, 4.1, 4.2, 7.1, 7.9, 15.1, 15.3, 16.3_
  - [x] 5.2 Adapters: `PrefsStore`, `Haptics` (waveforms of Requirement 5.1, plus `unlock()` called by the UI), `RouteGate` (route items with `speedMps`), `HsMetrics` (validation rules; `elapsedTimeMs` = now − first `start()` and `timerTimeMs` from active duration, tested with the Stop, 60 s wait, Resume script), with JVM tests using fakes
    - `HsMetrics` speed (S4): from `SPEED`/`SPEED_STATS` when the capability set offers them, otherwise from consecutive `LOCATION` fixes (both ≤ 50 m accuracy and at most 5 s apart, else null), with JVM tests for both paths; `RouteGate` route `speedMps` uses the same fallback order
    - _Requirements: 5.1, 5.3, 6.2, 7.3_
  - [x] 5.3 `StartGate` (`futbol.wear.StartGate`: `PERMISSIONS` for an empty service type or data-type set, `OTHER_WORKOUT` from `getCurrentExerciseInfoAsync`, 5 s timeout and throw → pass with W log) and the PreMatch UI rule (await the gate, toast per block, no `onButton` on a block, `starting` flag); JVM tests for each block, the order, throw, timeout, all granted, and two quick presses giving one `onButton`. `HsRecorder`: synchronous `create` (`ExerciseConfig` from `DataTypes.forConfig` with the gate's cached capabilities, `isGpsEnabled` only with location; false on an API error or when the gate had no capabilities (W log) → "Can't start")/`start`/`stop`/`addLap`/`finalize`/`save`/`discard` per design, exercise-ended → `onRecorderLost` (Summary with LOST, Save and Discard, no Resume, nothing written until the user chooses); JVM tests with a fake `ExerciseClient` wrapper
    - _Requirements: 7.1, 7.2, 7.4, 7.5, 7.9, 7.10, 7.11, 4.9_
  - [x] 5.4 Ongoing Activity with the chronometer status, ambient screen (Period, score, clock in minutes)
    - _Requirements: 4.1, 4.3_
  - [x] 5.5 UI screens and overlays from presenter models; `ActionBar`; `KEYCODE_STEM_1`; taps, 0.8 s hold, vertical drag and rotary page change through `InputPolicy` with the custom hold detector that tracks cancellation (Compose UI JVM tests: a 60 dp vertical drag within 300 ms changes the page and calls neither `onHold` nor `onTap`; an 850 ms press calls `onHold` once; a 100 ms press calls `onTap` once); `BackHandler` (while a Match is in progress, back on an overlay closes only that overlay, with a test); unmapped keys consumed
    - _Requirements: 2.1, 3.1, 3.2, 3.3, 3.4, 3.5, 3.6, 3.7, 3.8_
  - [x] 5.6 Settings screen with pickers, including Max HR; units from the locale
    - _Requirements: 6.1, 6.3, 6.4, 6.5_
  - [x] 5.7 Roborazzi screenshot tests of every screen and overlay (round and square) from presenter fixtures; record the baseline images
    - _Requirements: 13.2_
  - [x] 5.8 Demo mode (debug only) with the `tour` vector script; release build check that demo classes are absent
    - _Requirements: 13.5_
  - [x] 5.9 `FileJournal`, `SampleLog` (36-byte records), `onStartCommand` always returns `START_STICKY` (JVM/Robolectric test that the value returned before kickoff is `START_STICKY`), a null-intent restart with no journal logs I and calls `stopSelf()`, a null-intent restart logs I "restarted by system", recovery at service start including a null-intent system restart (`startForeground` without the location type; no `startForeground` call when that set is empty; on `ServiceStartNotAllowedException`/`SecurityException` or an empty set a "Match recovered" notification opening the app, then stop, journal kept; without `POST_NOTIFICATIONS` no notification, W "recovery waits for app start", stop). JVM/Robolectric cases: null-intent restart with only `ACCESS_FINE_LOCATION` granted and a non-empty journal posts the notification, calls no `startForeground` and stops; `startForeground` throwing `MissingForegroundServiceTypeException` takes the notification path; `POST_NOTIFICATIONS` denied posts nothing, logs W and stops, (replay with an active exercise; build a STOPPED record without one, or LOST if the journal holds `recorderLost`; discard an unreadable journal), "Match recovered" toast; JVM tests
    - S4 outcome: the sticky restart's `startForeground(health)` succeeded on Wear OS 7, so both paths stay (restart with the reduced type set, and the notification path for the location-only case and a refused restart); no notification-only variant
    - _Requirements: 4.4, 4.5, 4.6, 4.7, 4.10_
  - [x] 5.10 `Outbox` (pending/sent/rejected, delete only on ack) and "n not synced" on PreMatch [D3-A]
    - _Requirements: 7.4, 9.4_
  - [x] 5.11 `DataLayerSync` and `OutboxListenerService` (data item with asset, `setUrgent()` and `sentAtMs`, ack/reject handling, message validation, `onCapabilityChanged` for `futbol_phone`); while the outbox is non-empty, re-send of every unacked record on `MatchService` start, on each PreMatch display and when `futbol_phone` becomes reachable, including the lost-ack case; fake Data Layer tests, including that an empty outbox sends nothing on each trigger [D3-A]
    - _Requirements: 9.2, 9.4, 9.5_
  - [x] 5.12 Instrumented tests on the Mac Wear emulator: `SyntheticExerciseTest` (real Match, non-"--" values within 30 s, HR capability removed gives "--"), every end path in demo mode, STEM_1 key, back consumed, recovery after killing the process with the method task 0.4 recorded: `adb root` + `adb shell kill -9 $(adb shell pidof io.github.rrivaden.futbol)` if root works, otherwise `adb shell am crash io.github.rrivaden.futbol` (not `am kill`, which skips foreground-service processes), asserting the PID changed and "restarted by system" was logged before checking that the tick and end-of-half alert continue (if S4 showed the restart's `startForeground` throws, test the "Match recovered" notification path only), and after `adb shell am force-stop` followed by opening the app; the gate toasts (all permissions revoked with `pm revoke`; another exercise started by a test helper app or skipped with a note if the emulator cannot run one)
    - Kill only with `adb shell am crash io.github.rrivaden.futbol` (S4: `adb root` is refused on the `user` image); assert a new PID and the "restarted by system" line; the `adb root` branch is not implemented
    - `SyntheticExerciseTest` (S4): speed is computed from the synthetic location; if the location does not move, assert "--" for speed and say so in the output
    - Runs on the Wear OS 7 (API 37) emulator found by AVD name; Wear OS 4–6 behaviour stays on the real-watch checklist (task 10.2)
    - Crash phase (user decision 2026-12-12): after the new PID, "restarted by system", recovery and foreground, it passes if the exercise survives (rising clock, end-of-half alert) or ends with `AUTO_END_PERMISSION_LOST` followed by Summary LOST and a held record; `phases.txt` records which. Crash recovery on Wear OS 4–6 and on a real watch goes on the real-watch checklist (task 10.2)
    - _Requirements: 4.5, 4.10, 7.9, 7.10, 13.2, 13.3, 16.2_
  - [x] 5.13 Checkpoint: `jvm-test`, `shots`, `lint` on the Build_Host and `android-emu-test` on the Mac pass; a real-time 2 × 10 min Match with synthetic data completes; fill the Wear column of `shared/parity.md`
    - _Requirements: 2.2, 2.3, 16.2_

- [x] 6. Android_Companion (`android/phone`) [D3-A]
  - [x] 6.1 Manifest (Health Connect permissions, rationale activity, `VIEW_PERMISSION_USAGE` alias, `<queries>`, no `INTERNET`), `res/values/wear.xml` declaring the `futbol_phone` capability, local match store with atomic writes
    - _Requirements: 10.4, 15.1, 15.3_
  - [x] 6.2 `PhoneListenerService`: asset size limit, decode and validate with the Android_Core, store, ack or reject, delete the data item, duplicate re-ack
    - _Requirements: 9.2, 9.5_
  - [x] 6.3 `HealthConnectWriter` per design mapping with client record ids (session with laps, route and `notes` from `HealthNotes.format`; `SpeedRecord` samples from the route items' `speedMps`); pending state and foreground retry
    - `SpeedRecord` samples come from the route `speedMps`, which on Wear is the computed speed when `SPEED` is not offered (S4); every record uses `clientRecordVersion = 1`, and because an equal version overwrites (S8), a retry with changed content replaces the stored record; skip records with `app` `garmin` (decision 3 C, Requirement 21.6)
    - _Requirements: 7.6, 7.7_
  - [x] 6.4 Match list and detail (reusing `SummaryModel`, route `Canvas`, or the "No route" placeholder in the route section when the record has no route samples), Health Connect status with Retry, delete from the list only
    - _Requirements: 10.1, 10.2, 10.3, 10.5_
  - [x] 6.5 JVM tests (listener, writer mapping with fakes) and Roborazzi screenshots, including a detail screenshot from a fixture with no route samples
    - _Requirements: 10.2, 13.2_
  - [x] 6.6 Instrumented Health Connect test on the phone emulator: write a fixture record, read back session, laps, route and heart rate by client record id, repeat with no duplicate
    - Grant only the six `WRITE_*` permissions with `pm grant`; no debug-only `READ_*` manifest (S8: own records read back without any `READ_*`; `READ_EXERCISE_ROUTE` cannot be granted with `pm grant` on API 34)
    - _Requirements: 13.6_
  - [x] 6.7 Checkpoint: paired-emulator end-to-end per design "Sync end to end" (including the phone-off case); fill the companion column of `shared/parity.md`
    - Precondition (S5): emulators paired once as in `docs/testing.md`, found by AVD name and never restarted; for the phone-off case, disconnect the phone without restarting its emulator (try removing and restoring the phone's `adb forward` to `tcp:5601`); if no such method works, move the case to the real-device checklist and say so in `docs/testing.md`
    - _Requirements: 9.4, 13.7_
  - [x] 6.20 FIT fixtures [D3-C]: record `regulation-score.fit`, `score-off.fit` and `knockout-et-shootout.fit` with the Garmin_App in the Connect IQ simulator on the Mac and fetch them with the Mailbox word `upload-fit` (the user drives the simulator Match if no scripted path exists; the action then ends with `needs-user: <step>`); write `<name>.expected.json` for each (expected Match_Record without `id`, per the design's mapping table, checked by hand against `tools/fit-check` output); create `tools/fit-fixtures/` (Node, `@garmin/fitsdk` pinned as in `tools/fit-check`) that builds `not-futbol.fit` (valid activity, no developer data), `corrupt-crc.fit` and `truncated.fit`; all into `shared/fixtures/fit/`
    - _Requirements: 21.3, 21.4, 21.7, 21.8_
  - [x] 6.21 Android_Core Settings_Push [D3-C]: `SettingsPushCodec` (push and report formats, 1 KiB limit, validation rules), `SettingsPushMerge` (partial push, newer edit wins, drop applied keys by `appliedSeq`), `PendingSettings` (`onPush`, `onWatchChange(key)`, `apply(model)` in the order `halfLen`, `etLen`, `knockout`, `clockDown`, `position`, `scoreOn`, `maxHr`, invalid keys ignored with a W log naming the key, idle-only); `shared/vectors/settings-push.json` (targets `android`, `apple`) with codec, invalid-value and ET-cap cases
    - _Requirements: 18.1, 18.4, 18.5, 18.6, 18.7_
  - [x] 6.22 Write Property 9 (Settings_Push round-trip), Property 10 (settings apply) and Property 11 (a push never alters a Match in progress) in Kotlin
    - **Validates: Requirements 18.4, 18.5, 18.6, 18.7**
  - [x] 6.23 Android_Core live view [D3-C]: `LiveStatusBuilder` (from the read model and `DataPageModel` inputs), `LiveStatusCodec` with the 4 KiB limit and the Live_Status validation rules, `LiveScheduler` (lease 30 s, 10 s cadence, immediate events from read-model changes), `LiveView.present(status, msSinceReceipt)` (local clock, "--", "Watch not connected" after 30 s); `shared/vectors/live-status.json` (targets `android`, `apple`)
    - _Requirements: 19.1, 19.2, 19.4, 19.5, 19.7, 19.8_
  - [x] 6.24 Write Property 12 (Live_Status from the read model, round-trip and valid), Property 13 (live scheduling) and Property 14 (live view clock) in Kotlin
    - **Validates: Requirements 19.1, 19.2, 19.4, 19.5, 19.7, 19.8**
  - [x] 6.25 Android_Core Heat_Map [D3-C]: `HeatMap.compute(record, selection)` per design "Heat map" (Period points, centimetre projection, fixed-point main axis, shared frame, 24 × 16 grid, intensity) and `HeatMapModel` with the "No route" case; `shared/vectors/heat-map.json` (targets `android`, `apple`) with hand-computed small cases and fixture-sized cases recorded once from the Android_Core and reviewed
    - _Requirements: 20.1, 20.3, 20.4, 20.5, 20.6_
  - [x] 6.26 Write Property 15 (Heat_Map invariants) in Kotlin
    - **Validates: Requirements 20.1, 20.3, 20.4**
  - [x] 6.27 Android_Core FIT mapping [D3-C]: neutral `FitActivity` model and `FitImportMapper.map(activity, existingId)` per the design's mapping table (Futbol check by the Garmin_App developer data id and fields, one Period per lap, record-based per-Period stats, older files without fields 10 and 11, Shootout counts without kicks, semicircles to degrees), result types for "Not a Futbol activity"; unit tests from hand-built `FitActivity` values
    - _Requirements: 21.2, 21.3, 21.7_
  - [x] 6.28 Write Property 16 (FIT mapping validity) in Kotlin
    - **Validates: Requirements 21.2, 21.3**
  - [x] 6.29 Wear_App settings and live [D3-C]: `res/values/wear.xml` capability `futbol_watch`; `SettingsInbox` (`/futbol/settings/push` through `OutboxListenerService`, `settings-pending.json`, apply when idle, `applyPending()` from `MatchService` after Save or Discard completes, watch changes call `onWatchChange`, report `/futbol/settings/report` with `setUrgent()` after every change and at `MatchService` start); `LiveSender` in `MatchService` (`MessageClient` listener for `/futbol/live/` while the service exists, `LiveScheduler` on each tick and intent, `/futbol/live/status` to the reachable `futbol_phone` nodes, drop on failure, no queue); main-thread posting; JVM tests with a fake Data Layer for each case in design "Testing the decision 3 C features"
    - _Requirements: 18.3, 18.4, 18.5, 18.6, 19.1, 19.2, 19.3, 16.3_
  - [x] 6.30 Android_Companion settings and live screens [D3-C]: `SettingsSync` (pending push in `settings-push.json`, `/futbol/settings/push` with `setUrgent()`, report from `PhoneListenerService` and `DataClient.getDataItems`, delete the push item once `appliedSeq` covers it) and `SettingsScreen` (Core `SettingsModel` rules, report values, "Watch not connected"); `LiveClient` (lease `open` on resume and every 10 s, `close` on pause, status validation and `seq` order) and the read-only `LiveScreen`; JVM tests with fakes and Roborazzi screenshots (settings with a report and "Watch not connected"; live in Playing, Sideline, Break and "Watch not connected")
    - _Requirements: 18.1, 18.2, 18.3, 18.6, 19.4, 19.5, 19.6, 19.8_
  - [x] 6.31 Android_Companion Heat_Map section [D3-C]: detail-screen section with the "Whole match" / Period selector, pitch outline and cells in `Canvas` from `HeatMapModel`, "No route" placeholder; for synced and imported Matches; Roborazzi screenshots (whole Match, one Period, "No route")
    - _Requirements: 20.1, 20.2, 20.3, 20.5, 20.7_
  - [x] 6.32 Android_Companion FIT_Import [D3-C]: add `com.garmin:fit` (pinned) to `:phone` only; "Import FIT file" with `ActivityResultContracts.OpenDocument` (no persisted permission, no storage permission); `FitImporter` (8 MiB limit from `OpenableColumns.SIZE` and a bounded read, decode with the integrity check off the main thread into `FitActivity`, map and validate on the main thread, atomic store replacing the Match with the same `fitActivityId`, "Import failed" / "Not a Futbol activity" toasts); "Imported from Garmin" marker in list and detail; `HealthConnectWriter` skips imported Matches; JVM tests that decode every `shared/fixtures/fit/` fixture with the SDK and compare with its expected record apart from `id`, plus the not-Futbol, corrupt, truncated and injected-limit cases; screenshots of an imported Match; `scripts/android.sh lint` still finds no `INTERNET`
    - _Requirements: 21.1, 21.2, 21.3, 21.4, 21.5, 21.6, 21.7, 21.8, 15.1_
  - [x] 6.33 Write Property 17 (import idempotence) against the companion store with an in-memory file system, in the `:phone` JVM tests
    - **Validates: Requirement 21.5**
  - [x] 6.34 Instrumented end to end on the paired Mac emulators [D3-C] (S5 preconditions: paired once, found by AVD name, never restarted): change Half Length on the phone with the Wear_App closed, open it and check the value and the report on the phone; push during a demo Match stays pending and applies after Discard; live screen open during a demo Match receives a status within 12 s and a goal at once, and closing it stops the stream within 30 s; FIT_Import with the picker stubbed by Espresso-Intents returning a fixture URI
    - _Requirements: 13.7, 18.3, 18.5, 19.1, 19.2, 21.1_
  - [x] 6.35 Checkpoint [D3-C]: `core-test` (including the new vectors), `jvm-test`, `shots` and `lint` on the Build_Host and `android-emu-test` on the Mac pass; fill the Android columns of rows C1 to C4 in `shared/parity.md`; ensure all tests pass, ask the user if questions arise
    - _Requirements: 2.2, 10.6_

- [x] 7. Apple_Core (`apple/FutbolCore`)
  - [x] 7.1 Ports, `MetricsSnapshot`, `FieldSpec`, `MatchFacts`, `Stored`, `Logger`, fakes and `Prng`, Foundation only
    - _Requirements: 1.2, 1.4_
  - [x] 7.2 Port `MatchClock`, `Periods`, `Shootout`, `ScoreTracker`, `Format`, `Units`, `HrZones` (+ `fromMaxHr`), `SettingsModel` (+ `maxHr`), `InputPolicy` with their tests and properties
    - _Requirements: 1.2, 6.1, 6.3, 13.1_
  - [x] 7.3 Port `PeriodStats`, `PeriodStatsAccumulator`, `MatchState`, `MatchController` (with `LOST`, `onRecorderLost`) with their tests and properties
    - _Requirements: 1.2, 2.1, 4.9, 13.1_
  - [x] 7.4 Vector_Runner reading `shared/vectors` (path from `#filePath`, override `FUTBOL_SHARED_DIR`), strict parsing
    - _Requirements: 2.4, 11.4, 11.6_
  - [x] 7.5 Match_Journal, Match_Record (builder, plain JSON codec with `JSONEncoder`/`JSONDecoder`), validator, fixture tests, presenters, `Theme`, `Strings`
    - _Requirements: 4.8, 9.1, 9.5, 9.6, 2.5_
    - The Swift journal matches the Android_Core (design "Match_Journal and recovery", task 4.10): `recorderLost` carries `elapsedMs` and replay freezes Elapsed from it; `restore` turns GPS on whenever a Match is in progress and GPS is not off for a Break (Summary and the Save menu included); the `endHalfConfirmed` entry carries `stats.samples` (`hrSum`, `hrCount`, raw `maxHr`, `maxSpeedMps`, optional) and replay restores the accumulators, so a Period reopened by Resume after recovery merges HR and speed as live
  - [x] 7.6 Write Properties 2 to 8 in Swift (Property 8 list (c) includes "No route")
    - **Validates: Requirements 2.5, 4.8, 4.9, 6.3, 6.6, 9.1, 9.6, 11.7**
  - [x] 7.7 Cross-core check: a record encoded by the Android_Core test suite into `shared/fixtures/match-record/generated/` (git-ignored) decodes in the Apple_Core, and the other way round; the Apple_Core cross-core test fails with "run scripts/android.sh core-test first" when that directory has no `.json` file, so a missing input never passes silently
    - _Requirements: 9.6_
  - [x] 7.8 Checkpoint: `scripts/apple.sh core-test-docker` on the Build_Host and `apple-core-test` on the Mac pass with every vector
    - _Requirements: 1.4, 2.4_

- [x] 8. Watch_App (`apple/FutbolWatch`)
  - [x] 8.1 App, `AppDelegate` with workout recovery, Info.plist keys, entitlement, `MatchHost` with the 1 Hz main-queue timer and main-actor checks
    - Recovery (S6): `MatchHost.recover` assigns a new `HKLiveWorkoutDataSource(healthStore:workoutConfiguration:)` to the recovered builder before collecting; the automatic relaunch after a kill stays on the real-watch checklist
    - _Requirements: 4.1, 4.2, 15.2, 16.3_
  - [x] 8.2 Adapters: `DefaultsStore`, `WatchHaptics` (Requirement 5.2, including the unlock `.click`), `LocationGate` (route items with `CLLocation.speed`, null when `speedAccuracy` < 0), `HKMetrics` (`elapsedTimeMs` rule with the Stop, 60 s wait, Resume script; active kcal or total per S6), with XCTest using fakes
    - `HKMetrics` (S6): calories = active + basal energy = total kcal; distance is the builder's `distanceWalkingRunning` sum (no route-sum fallback)
    - _Requirements: 5.2, 5.3, 6.2, 8.2_
  - [x] 8.3 Apple `StartGate` (`HEALTH_ACCESS` unless `authorizationStatus(for: .workoutType()) == .sharingAuthorized`) and the same PreMatch UI rule, with XCTest for each `HKAuthorizationStatus` value and the two-presses case; the "Health access needed" toast tap requests authorization. `HKRecorder` with synchronous `create` (false only if the session cannot be created → "Can't start"), session paused (not ended) through Summary and the Save menu, two-phase `finalize`, segment events with `FutbolPeriod`/`FutbolStoppageSeconds`/`FutbolPlayingSeconds`/`FutbolSidelineSeconds` metadata, lap events, workout metadata keys per the mapping, route builder, discard, failure → `onRecorderLost`
    - HealthKit types (S6): share and read workout, route, heart rate, active energy, basal energy, distance walking/running; `stop()` pauses the session (no S6 fallback: a paused session keeps the 1 Hz timer running in Always On)
    - _Requirements: 8.1, 8.3, 8.4, 8.5, 8.6, 7.11, 4.9_
  - [x] 8.4 UI screens and overlays from presenter models; Action_Bar; hidden Double Tap button; spatial taps, 0.8 s hold, drag and Digital Crown pages; no back on match screens; while a Match is in progress, back on an overlay closes only that overlay (with a test); Always On reduced view
    - Double Tap (S6): keep the hidden `.handGestureShortcut(.primaryAction)` button but do not test it on the simulator; UI tests drive the Primary_Action with the visible Action_Bar
    - _Requirements: 2.1, 3.1, 3.2, 3.3, 3.4, 3.5, 3.6, 3.7, 3.8, 4.3_
  - [x] 8.5 Settings with pickers, Max HR, units from the locale
    - _Requirements: 6.1, 6.3, 6.4, 6.5_
  - [x] 8.6 Demo mode (`-FutbolDemo`, `#if DEBUG`) with the `tour` vector script
    - _Requirements: 13.5_
  - [x] 8.7 `FileJournal`, `SampleLog`, recovery paths (active session, no session with a non-live `HKWorkoutBuilder` from the sample log, unreadable journal)
    - The recovery path assigns a new `HKLiveWorkoutDataSource` to the recovered builder (S6) and is tested with a scripted relaunch
    - Recovery without a session does the same as Wear (task 5.9): `endRecovered(clearJournal: false)`, persist the recovered Match_Record, then clear the journal, so a kill in between replays the same journal under the same Match id
    - _Requirements: 4.4, 4.5, 4.6, 4.7_
  - [x] 8.8 `Outbox` and "n not synced" [D3-A]
    - _Requirements: 9.4_
  - [x] 8.9 `WatchSync` (`transferFile`, ack/reject via userInfo, message validation; while the outbox is non-empty, re-queue every pending record with no outstanding `WCSessionFileTransfer` at launch, on each pre-match display and when `WCSession` activation completes) with fake WC tests, including that an empty outbox sends nothing on each trigger [D3-A]
    - The `WCSession` delegate in `WatchSync` also dispatches the decision 3 C messages (application context, live lease) to `SettingsInbox` and `LiveSender` in task 9.28; keep the dispatch open for them
    - _Requirements: 9.3, 9.4, 9.5_
  - [x] 8.10 `HealthAuthSetupTest` (design "HealthKit authorization in tests"), run first by `scripts/apple.sh watch-test` and `watch-ui-test`, plus the `simctl privacy` location grant and the manual-grant fallback in `docs/testing.md`; XCUITest: every end path in demo mode with a screenshot per screen; XCTest: a real 2 × 1 min workout with the GPX route, queried by `FutbolMatchId` (type, segment events with their metadata, workout metadata, route); with the manual-grant fallback this read-back test still runs and is never skipped (the grant is a precondition documented in `docs/testing.md`)
    - Manual grant is the normal path (S6): `HealthAuthSetupTest` only reads the status and fails with "HealthKit authorization not granted: see docs/testing.md"; the one-time manual grant per simulator (launch with `-FutbolRequestHealthAuth`, Review, Turn On All including Workouts, Allow) is a documented precondition; never erase the pinned simulator; Always On via Device Hub "Controls > Lock"
    - _Requirements: 13.4, 13.6, 16.2_
  - [x] 8.11 Checkpoint: `watch-test` and `watch-ui-test` pass on the Mac; a real-time 2 × 10 min Match completes on the simulator; fill the watchOS column of `shared/parity.md`
    - _Requirements: 2.2, 2.3, 16.2_

- [x] 9. iOS_Companion (`apple/FutbolPhone`) [D3-A]
  - [x] 9.1 `PhoneSync` (receive file, validate with the Apple_Core, store, ack or reject, duplicate re-ack) with XCTest
    - Queue acks and rejects until `isPaired && isWatchAppInstalled`; flush on activation and on `sessionWatchStateDidChange`; re-queue on `WCErrorDomain` 7006 (S7); XCTest with a fake `WCSession` wrapper for each case
    - _Requirements: 9.3, 9.5_
  - [x] 9.2 Match list and detail (reusing `SummaryModel`, route `Canvas`, or the "No route" placeholder in the route section when the record has no route samples), delete from the list only; no HealthKit and no networking
    - _Requirements: 10.1, 10.2, 10.4, 10.5, 15.2_
  - [x] 9.3 XCUITest screenshots of list and detail with fixture records, including a fixture with no route samples
    - _Requirements: 10.2, 13.4_
  - [x] 9.4 Checkpoint: paired-simulator end-to-end per design "Sync end to end"; fill the iOS column of `shared/parity.md`
    - Precondition (S7): `scripts/apple.sh` loads the `wcd` shim in both simulators (removed on every exit path) and launches the phone app before waiting for delivery; background wake-up of the phone app is on the real-device checklist
    - _Requirements: 9.4, 13.7_
  - [x] 9.20 Apple_Core Settings_Push [D3-C]: `SettingsPushCodec`, `SettingsPushMerge` and `PendingSettings` as in task 6.21, Foundation only; pass `shared/vectors/settings-push.json`
    - _Requirements: 18.1, 18.4, 18.5, 18.6, 18.7_
  - [x] 9.21 Write Properties 9, 10 and 11 in Swift
    - **Validates: Requirements 18.4, 18.5, 18.6, 18.7**
  - [x] 9.22 Apple_Core live view [D3-C]: `LiveStatusBuilder`, `LiveStatusCodec`, `LiveScheduler` and `LiveView` as in task 6.23; pass `shared/vectors/live-status.json`
    - _Requirements: 19.1, 19.2, 19.4, 19.5, 19.7, 19.8_
  - [x] 9.23 Write Properties 12, 13 and 14 in Swift
    - **Validates: Requirements 19.1, 19.2, 19.4, 19.5, 19.7, 19.8**
  - [x] 9.24 Apple_Core Heat_Map [D3-C]: `HeatMap.compute` and `HeatMapModel` as in task 6.25, with the same `floorDiv` and fixed-point rules; pass every case of `shared/vectors/heat-map.json` exactly, including the cases recorded from the Android_Core (a mismatch is a failure, never a re-recording)
    - _Requirements: 20.1, 20.3, 20.4, 20.5, 20.6_
  - [x] 9.25 Write Property 15 in Swift
    - **Validates: Requirements 20.1, 20.3, 20.4**
  - [x] 9.26 Apple_Core FIT mapping [D3-C]: `FitActivity` and `FitImportMapper` as in task 6.27, with unit tests from hand-built values; `Strings.swift` list (c) also holds `WatchNotConnected`, `ImportFailed`, `NotFutbolActivity` and `ImportedFromGarmin`
    - _Requirements: 21.2, 21.3, 21.7, 2.5_
  - [x] 9.27 Write Property 16 in Swift
    - **Validates: Requirements 21.2, 21.3**
  - [x] 9.28 Watch_App settings and live [D3-C]: `SettingsInbox` (`receivedApplicationContext` at activation and `didReceiveApplicationContext`, `settings-pending.json`, apply when idle, `applyPending()` from `MatchHost` after Save or Discard completes, report with `updateApplicationContext(["settingsReport": data])` after every change); `LiveSender` in `MatchHost` (lease from `didReceiveMessage`, `LiveScheduler`, `sendMessageData` only while `isReachable`, drop on error, no queue); dispatched from the `WatchSync` delegate; XCTest with a fake `WCSession` wrapper for each case
    - _Requirements: 18.3, 18.4, 18.5, 18.6, 19.1, 19.2, 19.3, 16.3_
  - [x] 9.29 iOS_Companion settings and live screens [D3-C]: settings sync (`updateApplicationContext(["settingsPush": data])`, an empty context once `appliedSeq` covers the push, report from the watch's context) and settings screen with "Watch not connected"; live client (lease `open` on `scenePhase == .active` and every 10 s, `close` on leaving, validation and `seq` order) and the read-only live screen; dispatched from `PhoneSync`; XCTest with fakes and XCUITest screenshots as in task 6.30
    - _Requirements: 18.1, 18.2, 18.3, 18.6, 19.4, 19.5, 19.6, 19.8_
  - [x] 9.30 iOS_Companion Heat_Map section [D3-C]: detail section with the "Whole match" / Period selector, SwiftUI `Canvas` pitch outline and cells, "No route"; XCUITest screenshots (whole Match, one Period, "No route")
    - _Requirements: 20.1, 20.2, 20.3, 20.5, 20.7_
  - [x] 9.31 iOS_Companion FIT_Import [D3-C]: add `FITSwiftSDK` (pinned, `github.com/garmin/fit-swift-sdk`) to the `FutbolPhone` target only in `project.yml`; `UTImportedTypeDeclarations` for `.fit`; `.fileImporter` with `startAccessingSecurityScopedResource()`; `FitImporter` with the same steps as task 6.32; debug-only launch argument `-FutbolImportFixture <name>`; "Imported from Garmin" marker; XCTest that decodes every `shared/fixtures/fit/` fixture with the SDK and compares with its expected record apart from `id` (so both companions produce equal records), plus the not-Futbol, corrupt, truncated and injected-limit cases; no entitlement and no networking code
    - _Requirements: 21.1, 21.2, 21.3, 21.4, 21.5, 21.6, 21.7, 21.8, 15.2_
  - [x] 9.32 Write Property 17 (import idempotence) against the iOS_Companion store in XCTest
    - **Validates: Requirement 21.5**
  - [x] 9.33 Paired-simulator end to end [D3-C] (S7 preconditions: `wcd` shim loaded in both simulators and removed on every exit path, phone app launched before any wait): settings push with the Watch_App not running, applied at its next launch; push during a demo Match pending until Discard; live screen receives a status within 12 s and a goal at once, and closing it stops the stream within 30 s; FIT_Import through `-FutbolImportFixture`
    - _Requirements: 13.7, 18.3, 18.5, 19.1, 19.2, 21.1_
  - [x] 9.34 Checkpoint [D3-C]: `apple-core-test` (including the new vectors and the `heat-map.json` cases recorded from the Android_Core), `watch-test`, `watch-ui-test` and `ios-test` pass on the Mac and `core-test-docker` on the Build_Host; fill the Apple columns of rows C1 to C4 in `shared/parity.md`; ensure all tests pass, ask the user if questions arise
    - _Requirements: 2.2, 10.6, 20.6, 21.8_

- [x] 10. Sign-off
  - [x] 10.1 Optional CI: `.github/workflows/ci.yml` with the Linux job on push and the manual macOS job, per design
    - _Requirements: 14.5_
  - [x] 10.2 Write `docs/testing.md` final version: what runs where, Mailbox actions, emulator and simulator setup, the one-time manual HealthKit grant per simulator as a precondition of the `HKWorkout` read-back test, the real-watch checklist
    - Add to the real-watch checklist (design): Wear OS 4–6 (API 33–35) permission table, `startForeground(health)` after a sticky restart, `SPEED` for `SOCCER` on real hardware, how often the system kills the process, Data Layer over Bluetooth and after the watch was out of range, phone Doze, Double Tap, the automatic watchOS relaunch, WatchConnectivity background wake-up, the live view's battery cost, the system file picker with a real Garmin FIT file
    - Document the decision 3 C test preconditions (S5 pairing, `wcd` shim, FIT fixtures from the Garmin simulator) and the Mac Corretto 21 requirement
    - _Requirements: 13.6, 13.8, 14.1, 14.2_
  - [x] 10.3 Update the README for all four apps
    - _Requirements: 12.3, 14.1_
  - [x] 10.4 Final checkpoint: every row of `shared/parity.md` has a passing test per platform or a stated "not applicable"; Garmin `run-tests-batched` still passes with its baseline totals plus the generated tests
    - Includes the decision 3 C rows C1 to C4 for both families
    - _Requirements: 2.2, 2.3, 12.4_

## Task Dependency Graph

```mermaid
flowchart TD
    P0[0. Spikes]
    P1["1. Repository reorganization [D2-A]"]
    P2[2. Shared artifacts and Garmin vector tests]
    P3[3. Build scripts and Mac automation]
    P4[4. Android_Core]
    P5[5. Wear_App]
    P6["6. Android_Companion [D3-A]"]
    P7[7. Apple_Core]
    P77[7.7 Cross-core check]
    P8[8. Watch_App]
    P9["9. iOS_Companion [D3-A]"]
    P6C["6.20-6.35 Android extensions [D3-C]"]
    P9C["9.20-9.34 Apple extensions [D3-C]"]
    P10[10. Sign-off]

    P0 --> P1
    P0 -->|if phase 1 is skipped| P2
    P1 --> P2
    P2 --> P3
    P3 --> P4
    P4 --> P5
    P5 -->|D3-A| P6
    P2 --> P7
    P3 --> P7
    P7 --> P77
    P4 --> P77
    P7 --> P8
    P8 -->|D3-A| P9
    P6 -->|D3-C| P6C
    P9 -->|D3-C| P9C
    P6C -->|vectors and FIT fixtures| P9C
    P5 --> P10
    P6 --> P10
    P8 --> P10
    P9 --> P10
    P6C --> P10
    P9C --> P10
```

```json
{
  "waves": [
    { "id": 0, "tasks": ["0.0", "0.2", "0.3"] },
    { "id": 1, "tasks": ["0.1", "0.8"] },
    { "id": 2, "tasks": ["0.4", "0.5", "0.6", "0.7"] },
    { "id": 3, "tasks": ["0.9"] },
    { "id": 4, "tasks": ["1.1"] },
    { "id": 5, "tasks": ["1.2"] },
    { "id": 6, "tasks": ["1.3"] },
    { "id": 7, "tasks": ["1.4"] },
    { "id": 8, "tasks": ["2.1", "2.7", "2.8", "2.9"] },
    { "id": 9, "tasks": ["2.2"] },
    { "id": 10, "tasks": ["2.3"] },
    { "id": 11, "tasks": ["2.4"] },
    { "id": 12, "tasks": ["2.5", "2.6"] },
    { "id": 13, "tasks": ["2.10"] },
    { "id": 14, "tasks": ["3.1", "3.2"] },
    { "id": 15, "tasks": ["3.3", "3.4"] },
    { "id": 16, "tasks": ["3.5"] },
    { "id": 17, "tasks": ["4.1"] },
    { "id": 18, "tasks": ["4.2"] },
    { "id": 19, "tasks": ["4.3"] },
    { "id": 20, "tasks": ["4.4"] },
    { "id": 21, "tasks": ["4.5"] },
    { "id": 22, "tasks": ["4.6"] },
    { "id": 23, "tasks": ["4.7"] },
    { "id": 24, "tasks": ["4.8"] },
    { "id": 25, "tasks": ["4.9"] },
    { "id": 26, "tasks": ["4.10"] },
    { "id": 27, "tasks": ["4.11"] },
    { "id": 28, "tasks": ["4.12"] },
    { "id": 29, "tasks": ["4.13"] },
    { "id": 30, "tasks": ["4.14"] },
    { "id": 31, "tasks": ["5.1"] },
    { "id": 32, "tasks": ["5.2"] },
    { "id": 33, "tasks": ["5.3"] },
    { "id": 34, "tasks": ["5.4"] },
    { "id": 35, "tasks": ["5.5"] },
    { "id": 36, "tasks": ["5.6"] },
    { "id": 37, "tasks": ["5.7"] },
    { "id": 38, "tasks": ["5.8"] },
    { "id": 39, "tasks": ["5.9"] },
    { "id": 40, "tasks": ["5.10"] },
    { "id": 41, "tasks": ["5.11"] },
    { "id": 42, "tasks": ["5.12"] },
    { "id": 43, "tasks": ["5.13"] },
    { "id": 44, "tasks": ["6.1"] },
    { "id": 45, "tasks": ["6.2"] },
    { "id": 46, "tasks": ["6.3"] },
    { "id": 47, "tasks": ["6.4"] },
    { "id": 48, "tasks": ["6.5", "6.6"] },
    { "id": 49, "tasks": ["6.7"] },
    { "id": 50, "tasks": ["6.20", "6.21"] },
    { "id": 51, "tasks": ["6.22", "6.23"] },
    { "id": 52, "tasks": ["6.24", "6.25"] },
    { "id": 53, "tasks": ["6.26", "6.27"] },
    { "id": 54, "tasks": ["6.28", "6.29"] },
    { "id": 55, "tasks": ["6.30"] },
    { "id": 56, "tasks": ["6.31"] },
    { "id": 57, "tasks": ["6.32"] },
    { "id": 58, "tasks": ["6.33"] },
    { "id": 59, "tasks": ["6.34"] },
    { "id": 60, "tasks": ["6.35"] },
    { "id": 61, "tasks": ["7.1"] },
    { "id": 62, "tasks": ["7.2"] },
    { "id": 63, "tasks": ["7.3"] },
    { "id": 64, "tasks": ["7.4"] },
    { "id": 65, "tasks": ["7.5"] },
    { "id": 66, "tasks": ["7.6", "7.7"] },
    { "id": 67, "tasks": ["7.8"] },
    { "id": 68, "tasks": ["8.1"] },
    { "id": 69, "tasks": ["8.2"] },
    { "id": 70, "tasks": ["8.3"] },
    { "id": 71, "tasks": ["8.4"] },
    { "id": 72, "tasks": ["8.5"] },
    { "id": 73, "tasks": ["8.6"] },
    { "id": 74, "tasks": ["8.7"] },
    { "id": 75, "tasks": ["8.8"] },
    { "id": 76, "tasks": ["8.9"] },
    { "id": 77, "tasks": ["8.10"] },
    { "id": 78, "tasks": ["8.11"] },
    { "id": 79, "tasks": ["9.1"] },
    { "id": 80, "tasks": ["9.2"] },
    { "id": 81, "tasks": ["9.3"] },
    { "id": 82, "tasks": ["9.4"] },
    { "id": 83, "tasks": ["9.20"] },
    { "id": 84, "tasks": ["9.21", "9.22"] },
    { "id": 85, "tasks": ["9.23", "9.24"] },
    { "id": 86, "tasks": ["9.25", "9.26"] },
    { "id": 87, "tasks": ["9.27", "9.28"] },
    { "id": 88, "tasks": ["9.29"] },
    { "id": 89, "tasks": ["9.30"] },
    { "id": 90, "tasks": ["9.31"] },
    { "id": 91, "tasks": ["9.32"] },
    { "id": 92, "tasks": ["9.33"] },
    { "id": 93, "tasks": ["9.34"] },
    { "id": 94, "tasks": ["10.1", "10.2", "10.3"] },
    { "id": 95, "tasks": ["10.4"] }
  ]
}
```

Each phase ends with its checkpoint task, and the next phase starts only after that checkpoint passes. Phases and tasks marked [D2-A] or [D3-A] are skipped according to the user's choices for open decisions 2 and 3. With the recorded choices (D2 = A, D3 = C, 2026-12-06) none is skipped, and the [D3-C] groups 6.20 to 6.35 and 9.20 to 9.34 run.
