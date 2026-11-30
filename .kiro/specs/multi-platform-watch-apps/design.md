# Multi-Platform Watch Apps Design

## Overview

This phase adds a Wear OS app and a watchOS app with the Garmin App's full feature set, each saving the Match as a soccer workout in its platform health store, plus Android and iOS phone companions. The user chose two fully native app families (decision 1). The Android family (Wear_App and Android_Companion) is Kotlin and shares one pure Kotlin library, the Android_Core. The Apple family (Watch_App and iOS_Companion) is Swift and shares one Foundation-only Swift package, the Apple_Core. No source crosses the Android, Apple and Garmin boundaries.

Each new Core is a port of the Garmin core (`source/core`), which stays the Reference_Core: its current behaviour defines what "same functionality" means. The three Cores are kept in step by **Behaviour_Vectors**: JSON files in `shared/vectors/` that script a Match (settings, timed intents, metrics) and state the expected read-model values. Each vector is first run against the Garmin core through generated Monkey C tests, then the Kotlin and Swift test suites read the same files and must pass them. The vectors, the Match_Record schema, the fixtures, the Strings_Table and the specs are what the monorepo shares.

Platform code is thin and native: Compose for Wear OS with Health Services on the watch and Health Connect on the phone; SwiftUI with HealthKit, Core Location and WatchConnectivity on Apple. Testing needs no watch: Core tests and Android JVM tests (including screenshots) run on the Linux Build_Host (natively, or in Docker where glibc 2.26 is too old), the Apple_Core also tests on Linux in a Swift Docker image, and emulator/simulator tests (synthetic Health Services data, simulated routes, real Health Connect and HealthKit writes read back) run on the Mac, driven from the Build_Host through the existing Mailbox.

The design does not change the Garmin App's behaviour. It recommends moving it into `garmin/` (open decision 2) and a small companion scope with Data Layer and WatchConnectivity file transfer (open decision 3). Both remain the user's call; the tasks name what changes with each option.

### Research notes

Checked on the vendors' documentation while writing (November 2026), and repeated in the phase 0 spikes where the design depends on them (the spikes record the actual versions, since some of these could not be checked offline):

- Kotlin 2.4 is the current stable line. Its watchOS targets are tier 2 (`watchosArm64`, `watchosSimulatorArm64`) or tier 3 (`watchosDeviceArm64`) and build only on a macOS host. This informed the note on the rejected shared core.
- Health Services on Wear OS 4 (API 33) and later integrates emulator synthetic data with the exercise lifecycle (no adb commands), and Android Studio has a Wear Health Services sensor panel. The extended emulator controls (GPS playback) are not compatible with Health Services data generation on Wear OS 4 and later. Health Services recommends a foreground service plus the Ongoing Activity API for the whole exercise.
- On API 34 and later, `startForeground` with type `health` requires a granted `ACTIVITY_RECOGNITION`, `BODY_SENSORS` or `HIGH_SAMPLING_RATE_SENSORS` permission (on API 36, a health permission such as `READ_HEART_RATE`), and type `location` requires a granted location permission; otherwise it throws `SecurityException`. Health Services also rejects `ExerciseConfig` data types whose permission is missing.
- Health Connect is documented for Android phones (built in from Android 14, an app on Android 13 and lower, SDK 28 and later); its client is `androidx.health.connect:connect-client` and needs `compileSdk 36`. No Wear OS integration is documented, so the design writes to Health Connect from the phone. Spike S4 checks `HealthConnectClient.getSdkStatus()` on the Wear emulator.
- The Wear OS Data Layer connects only apps with the same `applicationId` signed with the same certificate.
- The Build_Host has no `/dev/kvm`, so no Android emulator can run on it with acceleration. It runs glibc 2.26 (`ldd --version`), which made the Garmin native tools unusable there and is why `tools/sim-docker` exists; spike S3 checks the Android SDK tools and Robolectric native graphics against it.
- `xcrun simctl privacy` has no HealthKit service, so HealthKit authorization in simulator tests is accepted through the UI (see "HealthKit authorization in tests").

## Decisions

### Decision 1 (user decision): two fully native app families

This decision is closed. The user asked about the benefit of the native approach and then chose it ("Lets go with the native app approach"). It is recorded here, not analyzed as an open option.

The Wear_App and Android_Companion are Kotlin; the Watch_App and iOS_Companion are Swift. Each family shares one native Core between its watch app and its companion.

What the user asked, "What is the benefit of two fully native apps?", answered for the record:

- Each family uses only its vendor's toolchain. The watchOS build is plain Xcode and SwiftPM, with no Gradle step, no Kotlin/Native framework and no Objective-C bridge in the debugger.
- No interop boundary: Swift code gets Swift enums, optionals and value types instead of exported Kotlin classes, and Swift concurrency and SwiftUI observation work directly with the Core.
- Smaller watch binary and one memory model on the platform with the least mature Kotlin support.
- Each family can follow its platform's releases on its own schedule (no Kotlin release has to support a new Xcode first).
- Health, workout, location and sync APIs are native in either option, so the native option loses nothing there.

The cost the user accepted: three Cores (Monkey C, Kotlin, Swift) implement the same rules, the about 2,700 lines of Garmin rules (`source/core`) and their about 21,000 lines of tests are ported twice, and every future rule change is made three times. The design reduces the risk of drift with the Behaviour_Vectors (one expected behaviour for all three), ported property tests, and a text-parity test against the Strings_Table.

**Rejected: shared Kotlin Multiplatform core.** One Kotlin core would have served the Wear_App, Watch_App and both companions, leaving only UI and health adapters native; it would have halved the core porting work and let every core test run on the JVM. The user chose the native toolchains above instead, which avoids its tier 2 watchOS targets, the macOS-only Kotlin/Native build, the Objective-C interop layer and the extra runtime on the watch. A Rust core with UniFFI bindings was not considered further: it adds a fourth language and its watchOS target (`arm64_32-apple-watchos`) is tier 3.

### Open decision 2: what the Garmin App shares, and whether to reorganize it

Monkey C cannot share source with Kotlin or Swift, and with decision 1 neither can Kotlin and Swift. The user's condition for the reorganization was "if we can get to share the source code"; that cannot happen, so this section states what is shared instead and whether the move is still worth it. What all three can share:

| Shared artifact | Garmin | Android | Apple | Recommendation |
|---|---|---|---|---|
| Specs (`.kiro/specs/`) | yes | yes | yes | Keep; this spec refers to the four existing ones |
| Behaviour_Vectors (`shared/vectors/`) | generated Monkey C tests | read by JVM tests | read by `swift test` | **Yes**, the main parity mechanism |
| User-visible texts | `resources/strings/strings.xml` is the source of list (a) | parity test against the Strings_Table | parity test | **Yes**, a test, not generation |
| Match_Record schema and fixtures | not used (Garmin writes FIT) | codec tests | codec tests | Yes, Android and Apple only |
| Simulated route and HR fixtures (`shared/fixtures/`) | not used (Garmin sim has its own) | emulator tests | simulator tests | Yes |
| Parity checklist (`shared/parity.md`) | yes | yes | yes | Yes |
| Node tools (`tools/`) | fit-check, match-report | Vector_Generator | Vector_Generator | Keep in `tools/` |

Rejected ways to share more with Garmin: generating Monkey C source from Kotlin or Swift (no tool exists, and Monkey C's 253-globals limit, memory budget and typecheck rules would need a custom transpiler), and making the Garmin App a thin client of a phone core (needs the `Communications` permission and a phone in every match).

Generating `strings.xml` and the Kotlin/Swift string tables from one JSON file was considered. It would touch the Garmin resource build for no behaviour gain, so the design keeps `strings.xml` as the source and adds parity tests against the Strings_Table instead (Requirement 11.7).

**Options for the Garmin layout:**

- **A. Move the Garmin App into `garmin/` (recommended).** `git mv manifest.xml monkey.jungle tour.jungle source resources test garmin/` in one commit that also contains the `GARMIN_DIR` edits in `scripts/build.sh`, so every commit builds. `scripts/`, `tools/`, `docs/`, `bin/` and the developer key stay at the root, so `scripts/build.sh` keeps its commands and output paths, and the Mac-side `mac-sim.sh` keeps fetching `bin/futbol.prg` from the same `REMOTE_DIR`. `scripts/build.sh` gets `GARMIN_DIR="$PROJECT_ROOT/garmin"` for the jungle, the batch jungles (`base.sourcePath` with `$GARMIN_DIR/source`), the test directory (`plan_test_batches` and the `cp` in `cmd_run_tests_batched`) and the tour jungle; the README gets the new layout. `monkey.jungle` and `tour.jungle` use paths relative to themselves and need no change. History stays reachable with `git log --follow`, because the commit makes no other content change. Cost: one commit, verified by `run-tests-batched`, `release` and `tour` giving the same results as before the move.
  - Benefit: the root then holds only the per-platform folders and the shared ones. `source/`, `resources/` and `test/` at the root would otherwise read as belonging to every app, and new tools would have to know that "test" means Monkey C.
  - Limit, stated plainly: the move does not make Garmin share source. It is worth it only for clarity and symmetry. Vectors work in either layout.
- **B. Keep the Garmin App at the root.** No change to the Garmin build. The Android and Apple apps go under `android/` and `apple/` next to `source/`, `resources/` and `test/`.

Recommendation: **A**, because the cost is one low-risk, reversible commit and the repository becomes self-explanatory. Choose B if you prefer not to touch a working Garmin build at all. Tasks affected: phase 1 only (skipped for B); generated Monkey C vector tests go to `garmin/test/` (A) or `test/` (B), see "Generated Monkey C tests".

### Open decision 3: companion scope and watch-to-phone sync

Facts that drive the choice:

- HealthKit on Apple Watch syncs workouts to the iPhone by itself. The Apple health requirement is met without an iOS_Companion.
- Health Connect is a phone platform. The Wear_App can record a Health Services exercise, but only an app on the phone can write it to Health Connect (unless spike S4 finds Health Connect on the watch). So on Android, the companion is part of meeting the health store requirement.
- Neither platform shows the Futbol facts (Periods, Playing Time, Sideline time, score, Shootout) in its own health apps.

**Options:**

| | A. Minimal companions (recommended) | B. No companions | C. Extended companions |
|---|---|---|---|
| Android | Receive Match_Record, write Health Connect, history and detail | No Health Connect write (fails Requirement 7.6 unless S4 finds HC on the watch) | A + settings editing pushed to the watch, live match view, Garmin FIT import, heat map |
| iOS | Receive Match_Record, history and detail | Workout in Health/Fitness only; no Futbol facts on the phone | A + same extras as Android |
| Sync | Data Layer `DataClient` asset / WatchConnectivity `transferFile` | none | A + `MessageClient` / `sendMessage` streams for live view |
| Extra work | 2 small apps, ~5 screens each | none | roughly 3× A |
| Risk | paired-emulator and paired-simulator setup | — | live streaming during a match drains the watch battery; FIT import adds the Garmin FIT SDK to both phones |

Recommendation: **A**, with the Android_Companion built right after the Wear_App (it completes Android health parity) and the iOS_Companion built last (it is purely additive). C's extras go to the backlog.

**Sync mechanism per platform (for A and C):**

- **Wear OS → Android.** Chosen: `DataClient.putDataItem` at path `/futbol/match/<uuid>` with the Match_Record JSON as an `Asset`, plus `MessageClient` messages `/futbol/ack/<uuid>` and `/futbol/reject/<uuid>` back. Data items are persisted and delivered by Google Play services when the devices connect, even if neither app is running, and an asset carries records over the 100 KB data-item limit. Rejected: `MessageClient` alone (delivered only if connected now, no retry), `ChannelClient` (both apps must be running).
- **watchOS → iOS.** Chosen: `WCSession.transferFile` with metadata `["id": uuid, "schema": 1]`, plus `transferUserInfo(["ack": uuid])` or `["reject": uuid, "reason": text]` back. Both are queued by the system and delivered in the background across app launches. Rejected: `sendMessage` (only while reachable), `transferUserInfo` for the record itself (meant for small dictionaries), reading HealthKit on the phone (workout metadata holds only scalars, so per-Period stats would need many keys, and the iOS_Companion would need HealthKit read access).

Tasks affected: phase 6 (Android_Companion) and phase 9 (iOS_Companion) are dropped for B, and with B the Wear_App outbox and sync tasks (5.10, 5.11) and the Watch_App outbox and sync tasks (8.8, 8.9) are dropped too. With C, the backlog items move into new phases after phase 9.

## Technology stack (locked once this design is approved)

| Area | Choice |
|---|---|
| Garmin App | Unchanged: Monkey C, Connect IQ SDK 9.3.0, `vivoactive3m`, Run No Evil tests in Docker |
| Android build | Gradle wrapper, Kotlin 2.4.x (exact patch pinned in `android/gradle/libs.versions.toml` in task 3.1), the current stable Android Gradle Plugin that supports it, JDK 17 (Corretto 17 is on the Build_Host), `compileSdk 36` |
| Android_Core | `kotlin("jvm")` library, `kotlinx-serialization-json` only; tests `kotlin.test` on JUnit 5 |
| Wear_App | `minSdk 33` (Wear OS 4), `targetSdk 36`; Compose for Wear OS Material 3; `androidx.health:health-services-client`; `androidx.wear:wear-ongoing`; `androidx.wear:wear` (ambient); `play-services-wearable`; `kotlinx-coroutines-android` in adapters only |
| Android_Companion | `minSdk 29`, `targetSdk 36`; Compose Material 3; `androidx.health.connect:connect-client` (latest stable at task time); `play-services-wearable` |
| Android tests | JUnit 4 + Robolectric + Roborazzi (JVM, screenshots) on the Build_Host; AndroidX Test + Compose UI test on emulators on the Mac |
| Android on the Build_Host | Native Android command-line SDK if spike S3 passes on glibc 2.26; otherwise every `scripts/android.sh` Build_Host command runs inside `tools/android-docker/` (Ubuntu 22.04, JDK 17, command-line SDK), the same pattern as `tools/sim-docker` for Garmin |
| Apple build | Xcode on the Mac (version recorded by spike S1), Swift 6 language mode, XcodeGen (`apple/project.yml`); deployment targets watchOS 10, iOS 17 |
| Apple_Core | SwiftPM package, `swift-tools-version: 6.0`, Foundation only; XCTest |
| Apple apps | SwiftUI, HealthKit, Core Location, WatchKit (haptics, `WKApplicationDelegate`), WatchConnectivity |
| Apple tests | XCTest on macOS and in the official `swift` Docker image (same Swift version as the Mac's Xcode) on the Build_Host; XCTest and XCUITest on simulators |
| Shared tools | Node.js 18+ (already used) for the Vector_Generator, with `ajv` pinned for JSON Schema validation |
| CI (optional) | GitHub Actions: `ubuntu-latest` job, manually triggered `macos-latest` job |

Exact versions of every library are pinned in the version catalog (Android) and `Package.resolved` / `project.yml` (Apple) when each module is created; upgrades are separate tasks.

## Repository layout

Shown for option A of decision 2. With option B, the `garmin/` contents stay at the root.

```
futbol-app/
├── garmin/                       Connect IQ app (moved, decision 2 A)
│   ├── manifest.xml  monkey.jungle  tour.jungle
│   ├── source/{core,platform,ui}/  resources/
│   └── test/                     existing tests, plus Vec<Name>Test.mc (generated, git-ignored)
├── android/                      Gradle root (settings.gradle.kts, gradlew, gradle/libs.versions.toml)
│   ├── debug.keystore            shared debug signing key (committed, debug only, not a secret)
│   ├── core/                     :core   pure Kotlin, package futbol.core
│   ├── wear/                     :wear   Wear OS app, package futbol.wear
│   └── phone/                    :phone  Android companion, package futbol.phone
├── apple/
│   ├── project.yml               XcodeGen spec (generated Futbol.xcodeproj is git-ignored)
│   ├── FutbolCore/               SwiftPM package: Sources/FutbolCore, Tests/FutbolCoreTests
│   ├── FutbolWatch/              watchOS app (sources, Info.plist, entitlements)
│   ├── FutbolPhone/              iOS companion
│   └── FutbolWatchTests/  FutbolWatchUITests/  FutbolPhoneTests/
├── shared/
│   ├── vectors/                  *.json, vector.schema.json, README.md
│   ├── schema/                   match-record.schema.json
│   ├── fixtures/
│   │   ├── match-record/         valid-*.json, invalid-*.json
│   │   ├── routes/pitch-loop.gpx 105 × 68 m pitch loop, 1 Hz, about 4 m/s
│   │   └── hr/match-hr.csv       HR trace for fakes and demo mode
│   └── parity.md                 F1..F28 × platform checklist with test references
├── tools/  fit-check/  match-report/  sim-docker/  vectorgen/  android-docker/ (only if S3 needs it)
├── scripts/  build.sh (Garmin)  android.sh  apple.sh  vectors.sh  mac-sim.sh  sim-request.sh
├── docs/  fit-schema.md  match-record.md  testing.md
├── developer_key.*               Garmin signing key (git-ignored, unchanged, read by scripts/build.sh)
├── bin/                          build outputs (git-ignored, unchanged)
└── .github/workflows/            optional CI
```

`scripts/android.sh` wraps Gradle (`core-test`, `jvm-test`, `shots`, `lint`, `assemble`, `emu-test`). `scripts/apple.sh` wraps SwiftPM, XcodeGen and `xcodebuild` (`core-test`, `core-test-docker`, `gen`, `watch-test`, `watch-ui-test`, `ios-test`). `scripts/vectors.sh` validates the vectors and runs the generator. Each prints a short summary and writes the full log to a file, like `build.sh`.

## Architecture

Both families use the Garmin App's three layers. The Core is pure and owns every rule. Platform adapters implement the Core's ports with platform APIs. The UI renders presenter models and turns input into Core calls.

```mermaid
flowchart TB
  subgraph AND["Android family (Kotlin)"]
    WUI[Wear UI: Compose for Wear OS] --> WSVC[MatchService: foreground service]
    WSVC --> AC[(Android_Core)]
    WSVC --> WAD[Adapters: Health Services, haptics, prefs, journal, samples, outbox]
    WAD -->|DataClient asset| PL[Phone listener]
    PUI[Phone UI: Compose] --> AC
    PL --> AC
    PL --> HC[(Health Connect)]
  end
  subgraph APL["Apple family (Swift)"]
    SUI[Watch UI: SwiftUI] --> HOST[MatchHost: main actor]
    HOST --> XC[(Apple_Core)]
    HOST --> SAD[Adapters: HealthKit, Core Location, haptics, defaults, journal, samples, outbox]
    SAD --> HK[(HealthKit)]
    SAD -->|transferFile| IOS[iOS companion]
    IOS --> XC
  end
  V[[shared/vectors]] -.->|read by tests| AC
  V -.->|read by tests| XC
  V -.->|generated tests| G[(Garmin core)]
```

### Core modules (same structure in all three Cores)

The Kotlin and Swift Cores mirror the Garmin core file by file, so a rule change can be found and repeated in each. Names keep the Garmin read-model and intent names (`onButton`, `onEndHalfConfirmed`, `clockMs`, `periodPlayingMs`, ...) so the Behaviour_Vectors use one vocabulary.

| Garmin (`source/core`) | Android_Core (`futbol.core`) | Apple_Core (`FutbolCore`) | Notes |
|---|---|---|---|
| `MatchController.mc` | `MatchController.kt` | `MatchController.swift` | Adds `onRecorderLost()`, `restore(journal)`, journal emission |
| `MatchState.mc` | `MatchState.kt` (enums) | `MatchState.swift` | Adds `EndReason.LOST` (new platforms only) |
| `MatchClock.mc`, `Periods.mc`, `Shootout.mc`, `ScoreTracker.mc` | same names | same names | Straight ports |
| `PeriodStats.mc`, `PeriodStatsAccumulator.mc` | same | same | `Long` milliseconds instead of 32-bit `Number` |
| `SettingsModel.mc` | `SettingsModel.kt` | `SettingsModel.swift` | Adds `maxHr` (Off or 100..230) |
| `InputPolicy.mc` | `InputPolicy.kt` | `InputPolicy.swift` | Same rules on the content area (above the Action_Bar) |
| `Format.mc`, `Units.mc`, `HrZones.mc` | same | same | `HrZones.fromMaxHr(max)` added |
| `Ports.mc` | `Ports.kt` (interfaces) | `Ports.swift` (protocols) | See Ports |
| `FitSchema.mc` | `MatchFacts.kt` | `MatchFacts.swift` | The same facts as plain values, no FIT ids |
| `Layout.mc` | not ported | not ported | Native layout systems replace chord math |
| `Log.mc` | `Logger` port | `Logger` protocol | Adapters map to `android.util.Log` / `os.Logger` |
| UI label helpers (`Renderer.periodName`, `endHalfLabel`, `endText`), `MatchMenu` item rules, `Toast.halfTimeIfDue`, `Theme` colours | `present/*.kt`, `Theme.kt`, `Strings.kt` | `Present/*.swift`, `Theme.swift`, `Strings.swift` | Moved from UI into presenters so both watch apps and companions share them within a family |
| — | `journal/`, `record/` | `Journal/`, `Record/` | Match_Journal and Match_Record (new) |

### Ports

Kotlin interfaces and Swift protocols with the same members:

```text
TimeSource     nowMs(): Long      monotonic, includes sleep, survives process death until reboot
                                  (Android SystemClock.elapsedRealtime(); Apple clock_gettime_nsec_np(CLOCK_MONOTONIC) / 1e6)
               epochMs(): Long    wall clock, only for Match_Record timestamps
MetricsPort    read(): MetricsSnapshot   timerTimeMs?, elapsedTimeMs?, distanceM?, hr?, avgHr?, maxHr?,
                                         speedMps?, maxSpeedMps?, calories?, gps: NONE|WEAK|OK, hrSensorOk?
RecorderPort   create(spec: FieldSpec): Boolean; start(); stop(); addLap(); updateFacts(facts: MatchFacts);
               save(): Boolean; discard(): Boolean; isRecording(): Boolean
GpsPort        enable(); disable()               route gate and location on/off
AlertPort      endOfHalf(); goalTick(); shootoutDecided(); sideline(on: Boolean)
KeyValueStore  get(key): Stored?; set(key, Stored): Boolean     Stored = Int | Bool | Double | Text
JournalPort    append(entry): Boolean; readAll(): List<JournalEntry>?; clear()
Logger         e/w/i/d(tag, msg)
```

`RecorderPort.updateFacts` replaces the Garmin `setLapFields`, `refreshLive`, `setSessionFields` and `setKnockoutFields`. The Core calls it at the same moments (every tick while a Period runs, at each lap boundary, at kickoff, on goals, settings changes and Shootout end), so the facts at save equal the Garmin FIT field values. `MatchFacts` holds period, stoppage seconds, lap and total Playing Time and Sideline seconds, half length, number of periods, position, home and away score (or null), ET length (or null when Knockout At Kickoff is off) and Shootout Score (or null when not played).

**`elapsedTimeMs` and `timerTimeMs` on the new platforms.** On Garmin, `elapsedTimeMs` is `Activity.Info.elapsedTime` (`source/platform/ActivityMetrics.mc`): wall-clock time since the Session started, including time stopped in the Summary and Save menu. `MatchController.summaryElapsedMs()` and its frozen value read it. Health Services active duration and `HKLiveWorkoutBuilder.elapsedTime` exclude paused time, so neither adapter uses them for this field. Both metrics adapters set `elapsedTimeMs = TimeSource.nowMs() − startedAtMs`, where `startedAtMs` is the `TimeSource.nowMs()` value when the first `RecorderPort.start()` of the Match succeeds (`create()` and the first `start()` run in the same kickoff intent, and Garmin's elapsed time also counts from the Session start). The recorder adapter owns `startedAtMs` and hands it to the metrics adapter; it equals the `t` of the kickoff Match_Journal entry, so recovery restores it (the monotonic `TimeSource` survives process death). Before kickoff `elapsedTimeMs` is null. `timerTimeMs` comes from the platform active duration (Health Services `ExerciseUpdate.activeDurationCheckpoint`, `HKLiveWorkoutBuilder.elapsedTime`) and stays diagnostic only, as on Garmin. The vector `summary-elapsed.json` (Stop, 60 s in the Save menu, Resume, Stop again) supplies `elapsedTimeMs` in its metrics steps with this rule's values (wall-clock since kickoff, pauses included), as the Garmin fakes do, and pins `summaryElapsedMs` in all three Cores. The adapter side of the rule is tested with the same script in `HsMetricsTest` (JVM) and `HKMetricsTests` (XCTest): after the 60 s pause, `elapsedTimeMs` has grown by 60 s while `timerTimeMs` has not.

`KeyValueStore.Stored` keeps the Garmin rule that a stored value of the wrong type (for example `15.0` or `"15"` for `etLen`) loads as the default; vectors exercise it.

### Threading and the tick

The Core is single-threaded and called only on the main thread: the Wear_App's `MatchService` main looper and the Watch_App's main actor. Adapters receive platform callbacks on other threads (Health Services, HealthKit builder delegate, Core Location, Data Layer, WatchConnectivity), copy the values into their own cached snapshot, and post to the main thread before any Core call. Debug builds assert this (`check(Looper.myLooper() == Looper.getMainLooper())`, `dispatchPrecondition(condition: .onQueue(.main))`).

The tick is 1 Hz while the app is in the foreground or a Match is in progress, as on Garmin. Wear: a `Handler` on the service's main looper re-posted every second against `elapsedRealtime`. Apple: a `DispatchSourceTimer` on the main queue. During a Match both keep running with the screen off, because the foreground service (Wear) and the running `HKWorkoutSession` (Apple) keep the process scheduled. Spike S6 confirms the Apple timer and haptics while the simulator is in Always On.

### Presenters

Presenters turn the Core read model into screen models of plain strings, flags and numbers, so the UI only lays them out. They live in each Core and are shared by the watch app and the companion of a family.

| Model | Content |
|---|---|
| `PreMatchModel` | title, GPS status (`--`/weak/OK), HR status, "45 min × 2", hint, unsynced count |
| `DataPageModel` (page 0) | ring fraction, stoppage flag, lock and no-GPS flags, score pills, Period label, clock text, count-down marker, stoppage text, distance, HR, zone |
| `DataPageModel` (page 1) | Playing Time, speed, max speed, calories, unit labels (time of day is formatted by the UI) |
| `SidelineModel` | title "Sideline", clock, Period, stoppage, Playing Time, area labels (Resume, Stop, "End 1st half") |
| `BreakModel` | title by Break kind, Break duration, completed Period distance, Playing Time, average HR, Sideline time, hint |
| `ShootoutModel` | title, Shootout Score, Kick marks per team, Match score, area labels |
| `SummaryModel` | page list: totals page and one page per Period, with header and rows |
| `MenuModel` | ordered items (id, label, sublabel, enabled) for the Match Menu, Full-Time Decision, half prompt, Save menu and Settings |
| `ActionBarModel` | label and enabled flag of the Primary_Action in the current state (new) |
| `OverlayEvents` | one-shot banner, GOAL flash, decided banner and toast events, derived from alert and decided counters as `Toast.halfTimeIfDue` does |

The Garmin labels in `Renderer` and the menu item rules in `MatchMenu.mc` are the reference for these presenters; presenter vectors (targets `android`, `apple`) pin their outputs.

### Match_Journal and recovery

Wear OS can kill a background process, and watchOS relaunches a workout app after a crash through `handleActiveWorkoutRecovery`. The Garmin App saves the Session in `onStop`; the new apps recover the Match instead (Requirement 4), because both platforms keep the workout running after the process dies.

- **Entries.** The Core emits one `JournalEntry` for every accepted intent and settings change: `{t, do, args, m}` where `t` is `TimeSource.nowMs()`, `do` and `args` use the Behaviour_Vector intent vocabulary, and `m` holds the metrics the Core read at that moment (distance, HR, speed) so replay rebuilds the on-pitch odometer. Ticks are not journaled. When a Period closes, the entry also carries its `PeriodStats`, so finished Periods are restored exactly. The first entry records the settings and `epochMs` at kickoff.
- **Storage.** One JSON line per entry, appended to `journal.jsonl` in app-private storage and synced to disk (`FileDescriptor.sync()`, `FileHandle.synchronize()`). A Match produces a few hundred entries at most.
- **Replay.** `MatchController.restore(entries, now)` resets the Core, feeds each entry through the same intent methods with a replay `TimeSource` and `MetricsPort` set from the entry, then switches back to the live ports at `now`. The open Period's HR average and maximum restart from the recovery time (documented loss; distance and times are exact).
- **Samples.** Route points and HR samples go to `samples.bin` (fixed 36-byte little-endian records: kind byte and padding to 4 bytes, `Int64` epoch ms, then for a route point `Float64` lat and lon, `Float32` accuracy and `Float32` speed with NaN for null; for an HR sample `Int32` bpm and zero padding) every 60 s and at each state change, so recovery keeps the route.
- **Cleared** on Save and Discard completion.

### Match_Record

One JSON document per finished Match, schema version 1, defined in `shared/schema/match-record.schema.json` and documented in `docs/match-record.md`. It is the outbox file, the sync payload and the companion's stored match.

```json
{
  "schema": 1,
  "id": "6f1c0e0e-6a1d-4b7e-9d43-2b5f3c1a9e10",
  "app": "wear",
  "appVersion": "0.1.0",
  "startEpochMs": 1793000000000,
  "endEpochMs": 1793006600000,
  "endReason": "ENDED_AT_SHOOTOUT",
  "settings": { "halfLen": 45, "numPeriods": 2, "etLen": 15, "knockoutAtKickoff": true, "scoreOn": true, "position": 3 },
  "periods": [
    { "period": 1, "kickoffEpochMs": 1793000000000, "endEpochMs": 1793002820000, "durationMs": 2820000,
      "stoppageMs": 120000, "playingMs": 2400000, "sidelineMs": 420000,
      "distanceM": 4120.5, "avgHr": 151, "maxHr": 182, "maxSpeedMps": 7.4 }
  ],
  "totals": { "playingMs": 0, "sidelineMs": 0, "elapsedMs": 0, "distanceM": null, "avgHr": null, "maxHr": null, "maxSpeedMps": null, "calories": null },
  "score": { "home": 2, "away": 2 },
  "shootout": { "kicks": [ { "home": true, "scored": true }, { "home": false, "scored": false } ] },
  "route": [ [1793000001000, 52.37021, 4.89512, 4.0, 3.1], [1793000002000, 52.37024, 4.89515, 4.0, null] ],
  "hr": [ [1793000001000, 132] ]
}
```

`score` is present only when score tracking was on at kickoff, `shootout` only when one was played. `route` items are `[epochMs, lat, lon, accuracyM, speedMps]`, where `speedMps` is the location's own speed or null: on Wear the `LocationData` speed from Health Services when present, else the latest `SPEED` sample within 2 s of the point, else null; on watchOS `CLLocation.speed`, null when `speedAccuracy` < 0. `hr` items are `[epochMs, bpm]`. The fifth element is what the Health Connect `SpeedRecord` samples are built from (Health store mapping). The Core's `MatchRecordBuilder` builds it from the final read model plus the sample log; `MatchRecordCodec` encodes and decodes plain UTF-8 JSON (no compression: a 2-hour Match with 1 Hz route and HR is about 350 KB, well within both transports, and plain JSON needs no compression library on Linux Swift); `MatchRecordValidator` checks the limits in Validation rules.

## Strings

The Strings_Table defines text parity (Requirements 2.5 and 11.7). `Strings.kt` (Android_Core) and `Strings.swift` (Apple_Core) each hold lists (a) and (c) as `id → text`, with `$1$`/`$2$` placeholders kept as in `strings.xml` and filled by the presenters. The parity tests (Property 8) parse `resources/strings/strings.xml` (`garmin/resources/...` under decision 2 A) and check the three lists below. Any id not in one of the lists fails the test, so a new Garmin string forces a decision here.

**(a) Garmin ids used on the new platforms, text equal to `strings.xml`:** `AppName`, `StatusOk`, `StatusWeak`, `HalfFormat`, `Sideline`, `Resume`, `Stop`, `AvgLabel`, `Half1st`, `Half2nd`, `PeriodFormat`, `EtHalf1st`, `EtHalf2nd`, `DpPlayingTime`, `DpMax`, `DpKm`, `DpMi`, `DpKmh`, `DpMph`, `DpKcal`, `EndHalfFormat`, `Settings`, `Lock`, `UndoGoal`, `EndHalfConfirmFormat`, `EndMatch`, `EndMatchConfirm`, `HalfPrompt`, `FullPrompt`, `EtHalfPrompt`, `EndOfEtPrompt`, `Pause`, `ExtraTimePrompt`, `PenaltiesPrompt`, `ExtraTime`, `Penalties`, `UndoKick`, `EndShootout`, `EndShootoutConfirm`, `NoKicks`, `Save`, `Discard`, `DiscardConfirm`, `Saved`, `NoGoals`, `CantStart`, `SaveFailed`, `DiscardFailed`, `NotSaved` (shown by the Wear_App only, Parity F22), `NextMatch`, `HalfLength`, `Position`, `ScoreTracking`, `CountDown`, `EtLength`, `Knockout`, `ClockLeft`, `MinFormat`, `PosNone`, `PosGK`, `PosDEF`, `PosMID`, `PosFWD`, `FullTime`, `SumPlay`, `SumElapsed`, `SumDist`, `SumHr`, `SumMaxSpd`, `SumCal`, `GoalFlash`, `HalfTimeBanner`, `FullTimeBanner`, `ExtraTimeTitle`, `EtHalfTimeBanner`, `EndOfEtBanner`, `PenaltiesTitle`, `HomeWinsFormat`, `AwayWinsFormat`, `Home`, `Away`.

**(b) Garmin ids not used on the new platforms:**

| Id | Garmin text | Reason |
|---|---|---|
| `PressToStart` | Press to start | Refers to the physical button; the Action_Bar label `ActStart` replaces it |
| `NextPeriodHint` | Press for $1$ | Same; the Action_Bar shows the next Period name from list (a) |
| `OptionsHint` | Press for options | Same; the Action_Bar shows `ActOptions` |
| `RecordingTip`, `RecordingTipText` | Recording tip, For heat maps … Every Second. | Garmin-only setting (Parity G1, Requirement 6.5) |
| `PlayLabel`, `DpZone` | Play, Z | Defined but not referenced by the Garmin UI today (`source/ui`); the new apps use `SumPlay` and show the zone as a number |

**(c) New-platform-only ids, exact texts:**

| Id | Text | Where |
|---|---|---|
| `ActStart` | Start | Action_Bar, PreMatch |
| `ActOnPitch` | On pitch | Action_Bar, Sideline screen |
| `ActOptions` | Options | Action_Bar, FULL TIME Break screen (reopens the Full-Time Decision) and Summary (opens the Save menu) |
| `MatchRecovered` | Match recovered | Toast after recovery (Requirement 4.5); Wear notification when a background restart is refused (Requirement 4.10) |
| `RecorderLost` | Recording ended by the watch | Toast (Requirement 4.9) |
| `PermissionsNeeded` | Permissions needed | Wear toast (Requirement 7.9) |
| `HealthAccessNeeded` | Health access needed | watchOS toast (Requirement 8.5) |
| `AnotherWorkout` | Another workout is active | Wear toast (Requirement 7.10) |
| `UnsyncedFormat` | $1$ not synced | PreMatch row (Requirement 9.4) |
| `MaxHr` | Max HR | Settings item (Requirement 6.3) |
| `MaxHrOff` | Off | Max HR value when not set |
| `NotInHealthConnect` | Not in Health Connect | Android_Companion detail (Requirement 7.7) |
| `Retry` | Retry | Android_Companion detail |

Action_Bar labels by state, produced by `ActionBarModel`: PreMatch `ActStart`; Playing `Sideline`, or the half prompt id (`HalfPrompt`, `FullPrompt`, `EtHalfPrompt`, `EndOfEtPrompt`) once the half is due; Sideline screen `ActOnPitch`; Break the next Period name (`Half2nd`, `EtHalf1st`, `EtHalf2nd`); FULL TIME Break `ActOptions`; Shootout `EndShootout`; Summary `ActOptions`. Other companion screen texts (list headers, empty states, the Health Connect `notes`) are companion UI text outside text parity.

## Parity Matrix

Every current Garmin feature, with the component in each new Core ("Core"), the Wear OS and watchOS APIs, and the companion's role. Behaviour is that of the four existing specs unless the row says otherwise. `shared/parity.md` repeats this table as a checklist with test names per platform.

| # | Garmin feature (today) | Core (Kotlin and Swift) | Wear OS | watchOS | Companion |
|---|---|---|---|---|---|
| F1 | Pre-match: GPS and HR status, "45 min × 2", "Press to start", hold → Settings, back exits | `PreMatchModel`, `InputPolicy.onBack` | `ExerciseClient.prepareExerciseAsync` warms sensors; `onAvailabilityChanged` gives `LocationAvailability` (→ `--`/weak/OK) and HR `DataTypeAvailability`; back = `finish()` | `CLLocationManager` `horizontalAccuracy` (<0 `--`, >20 m weak, ≤20 m OK); HR status from an `HKAnchoredObjectQuery` on heart rate after `session.prepare()` (spike S6 checks that samples arrive before `startActivity`; if not, HR status shows `--` until kickoff); no back on root | Shows nothing live |
| F2 | Start: Session + Period 1, clocks start, "Can't start" | `onButton`, `startFailed()` | `ExerciseClient.startExerciseAsync(ExerciseConfig(SOCCER, dataTypes, isAutoPauseAndResumeEnabled = false, isGpsEnabled = <location granted>))` with `dataTypes` = supported ∩ permitted (see `HsRecorder`); another app's exercise, missing permissions and missing HealthKit access are caught first by the platform `StartGate` with their own toasts | `HKWorkoutSession(.soccer, .outdoor)` + `HKLiveWorkoutBuilder` + `HKLiveWorkoutDataSource`; `startActivity(with:)`, `beginCollection(withStart:)` | — |
| F3 | Match Clock per Period, Count down display | `MatchClock`, `Format.displayClockMs` | Compose text from `DataPageModel`; ambient shows minutes only, updated each minute | SwiftUI text; Always On uses `Text(timerInterval:countsDown:)` so the system keeps it current | — |
| F4 | Stoppage "+mm:ss" | `MatchController.stoppageMs`, `Format.plusMmss` | as F3 | as F3 | Summary rows |
| F5 | End-of-half alert + banner once per crossing, re-arm on length change | `tick()`, `alertCount`, `OverlayEvents` | `Vibrator` waveform `[0, 1000, 300, 1000]`; no tone (adaptation, below) | `WKInterfaceDevice.play(.notification)` twice, 1.3 s apart; no tone (adaptation, below) | — |
| F6 | Half prompt on the button once due | `endHalfDue`, `MenuModel` (prompt) | Primary_Action (Action_Bar, `KEYCODE_STEM_1`) opens the prompt dialog | Primary_Action (Action_Bar, Double Tap) opens the prompt sheet | — |
| F7 | On pitch / Sideline toggle, Sideline screen quadrants, timer keeps running | `onButton`, `InputPolicy.onTap` (PAUSED areas), `SidelineModel`, `AlertPort.sideline` | Same screen with three tap areas; 600/300 ms pulses | Same; `.directionDown` / `.directionUp` | — |
| F8 | App-owned Playing/Sideline time, on-pitch odometer | `PeriodStatsAccumulator` | — | — | Summary rows |
| F9 | Two Data Pages, cyclic swipe, "--", units | `DataPageModel`, `InputPolicy.onSwipe`, `Units` | Compose `Canvas` ring + text; vertical drag and `onRotaryScrollEvent` → `onSwipe`; units from `LocaleData.getMeasurementSystem` (API 34+), else locale country (US, LR, MM statute) | `Canvas`/`Circle().trim` ring; `DragGesture` and `.digitalCrownRotation` detents → `onSwipe`; units from `Locale.current.measurementSystem`; calories are active kcal (adaptation, below) | — |
| F10 | HR zone from the user profile | `HrZones.zoneFor`, `HrZones.fromMaxHr` | No profile zone API: zones from the Max HR setting | No zone API: zones from the Max HR setting | Zone shown nowhere else |
| F11 | End half from Match Menu with confirmation | `MenuModel` | Compose Wear `AlertDialog` | `.confirmationDialog` | — |
| F12 | Break screens with stats and hint | `BreakModel`, `Periods.breakKind` | Compose screen | SwiftUI screen | — |
| F13 | End match in a Break | `onEndMatchConfirmed` | dialog | dialog | — |
| F14 | Knockout, Full-Time Decision, FULL TIME screen | `onFullTimeEndMatch`, `onExtraTimeChosen`, `onPenaltiesChosen`, `MenuModel` | full-screen list | full-screen `List` sheet | — |
| F15 | Extra Time (ET1/ET2, ET Length, banners, prompts) | `Periods`, `periodLengthMs` | as F3–F6 | as F3–F6 | Period sections "1st ET half" |
| F16 | Shootout: quadrants, marks, Undo kick, cap 30, decided banner, End shootout | `Shootout`, `onKick`, `InputPolicy` (SHOOTOUT), `ShootoutModel` | Compose screen; 4 tap areas on the content area | SwiftUI screen; `SpatialTapGesture` | Shootout section |
| F17 | Score: goal halves, cue, GOAL flash, Undo Goal, "Next match" sublabel | `ScoreTracker`, `onGoal`, `MenuModel` | 150 ms pulse | `.click` | Score line |
| F18 | Lock: taps and swipes ignored, hold to unlock with the unlock cue (100 ms, `InputDelegates._shortVibe`), button still works | `setLocked`, `InputPolicy` | App lock; unlock cue 100 ms pulse; `KEYCODE_STEM_1` still works; Action_Bar ignored while locked (adaptation) | App lock; unlock cue `.click`; Double Tap still works; Action_Bar ignored while locked (adaptation). Water Lock (system) is independent | — |
| F19 | Back never exits during a Match | `InputPolicy.onBack`, `consumesUnmapped` | `windowSwipeToDismiss=false`, `BackHandler`, `onKeyDown` consumes unmapped keys | No back control on match screens; sheets close only themselves | — |
| F20 | Summary: totals + per-Period pages, frozen/live Elapsed, score line | `SummaryModel`, `summaryElapsedMs`, `Format.scoreLine` | vertical pages; `elapsedTimeMs` = now − first `start()`, pauses included (Ports) | vertical pages; same `elapsedTimeMs` rule | Match detail reuses `SummaryModel` |
| F21 | Save menu, Discard confirm, Resume, failure toasts | `onSaveChosen`, `onDiscardConfirmed`, `onResumeChosen` | Save = two-phase finalize (see Wear design) | Save = two-phase finalize (see watchOS design) | Receives the saved record |
| F22 | Settings (Half Length, ET Length, Knockout, Count down, Position, Score), persistence, "Not saved" | `SettingsModel`, `MenuModel` | `SharedPreferences.commit()`; Wear `Picker` for numbers | `UserDefaults` (cannot report failure, so "Not saved" never shows: adaptation); `Picker` with Digital Crown | — (settings editing is backlog) |
| F23 | Native activity, one lap per Period, FIT developer fields | `RecorderPort`, `MatchFacts`, `MatchRecordBuilder` | Health Services exercise `SOCCER`, `markLapAsync` at each later kickoff; facts in the Match_Record; Health Connect via the companion (see mapping below) | HealthKit workout `.soccer`; `.lap` events at kickoffs, `.segment` events per Period, facts as workout metadata (see mapping below) | Android: writes Health Connect |
| F24 | GPS on in Periods, off in Breaks and after Save/Discard | `GpsPort` calls | Exercise keeps GPS on (data types are fixed at start); the adapter drops location samples while disabled | `startUpdatingLocation` / `stopUpdatingLocation`; route points added only while enabled | Route drawing |
| F25 | Focus-loss hardening: timer runs whole Match, safe stop, consume input, bounded work | Core rules unchanged; `onRecorderLost`, journal | Foreground service (type from granted permissions, see Permissions) from kickoff until Save/Discard completes + Ongoing Activity; journal recovery | Running `HKWorkoutSession` keeps the app alive; `handleActiveWorkoutRecovery` + journal | — |
| F26 | Toasts and overlays never change state | `OverlayEvents` | Compose overlay with its own timer | SwiftUI overlay with its own timer | — |
| F27 | Broadcast look: palette, team colours, icons | `Theme` colour tokens | Material Symbols where they exist; vector drawables for ball, whistle, flag | SF Symbols where they exist; SwiftUI `Shape`s for ball, whistle, flag | Same tokens |
| F28 | Number of Periods fixed at 2 | `SettingsModel`: forced to 2 at app start, as `FutbolApp.onStart` | — | — | — |
| G1 | Recording tip (Every Second) | not ported | not applicable: Health Services and HealthKit record at their own rates | not applicable | — |
| G2 | FIT file, `tools/fit-check`, `tools/match-report` | not ported | replaced by Match_Record + companion detail | same | — |
| G3 | Memory budget, 253 globals, `(:tour)` rule | not applicable | Requirement 16 instead | Requirement 16 instead | — |
| G4 | Screenshot tour build | demo mode ports | Roborazzi screenshots + demo mode | XCUITest screenshots + demo mode | — |
| G5 | Layout chord math (`Layout.mc`) | not ported | Compose layout, round and square screens | SwiftUI layout | — |

Adaptations stated for rows that do not name them inline:

- **F5 tone.** The Garmin_App also plays `TONE_ALARM` at the end of the half where the device supports tones and `tonesOn` is set; the vívoactive 3 Music has no speaker, so today's target plays none. The new apps play no tone at all: watch speakers are usually silent during workouts, and the system sound and vibration settings apply (Requirement 5.3).
- **F9 calories (watchOS).** Garmin `calories` is total energy. The `HKLiveWorkoutBuilder` collects active energy by default, so the Watch_App shows active kcal. If spike S6 shows `basalEnergyBurned` samples arriving in the simulator, `HKMetrics` adds them and shows total kcal instead; S6 records the choice. Wear OS uses `CALORIES_TOTAL`, which is total energy as on Garmin.
- **F22 "Not saved" (watchOS).** `UserDefaults` cannot report a failed write, so the Watch_App never shows "Not saved" (Requirement 6.2).

### Health store mapping

| Garmin FIT | Health Connect (written by the Android_Companion) | HealthKit (written by the Watch_App) |
|---|---|---|
| Sport Cardio, name "Soccer" | `ExerciseSessionRecord`, `EXERCISE_TYPE_SOCCER`, title "Futbol 2-2 (4-3 pen)" (or "Futbol" with no score), `notes` as below | `HKWorkout` `.soccer`, `.outdoor` |
| One lap per Period | One `ExerciseLap` per Period (kickoff to end of Period); `ExerciseLap` has no metadata | One `.segment` `HKWorkoutEvent` per Period (kickoff to end of Period); a `.lap` event at each later kickoff |
| Records: position, HR, speed, distance | `ExerciseRoute` inside the session; `HeartRateRecord` (one per Period interval); `SpeedRecord` (one per Period interval) with one sample per `route` item whose fifth element `speedMps` is not null; `DistanceRecord` and `TotalCaloriesBurnedRecord` over the Match | Builder samples (HR, active energy, distance as collected), `HKWorkoutRoute` from `HKWorkoutRouteBuilder` |
| Lap developer fields 0 `period`, 1 `stoppage_time`, 10 `playing_time`, 11 `sideline_time` (per Period) | Not representable as fields: one `notes` line per Period (format below); exact values stay in the Match_Record | Metadata on each `.segment` event: `FutbolPeriod` (0), `FutbolStoppageSeconds` (1), `FutbolPlayingSeconds` (10), `FutbolSidelineSeconds` (11) |
| Session developer fields 2 `half_length`, 3 `num_periods`, 4 `position`, 5 `home_score`, 6 `away_score`, 7 `et_length`, 8 `pen_home`, 9 `pen_away`, 12 `total_playing_time`, 13 `total_sideline_time` | Score in the title; total Playing Time and Sideline time in the `notes` totals line; the rest stays in the Match_Record only | Workout metadata: `FutbolHalfLength` (2), `FutbolNumPeriods` (3), `FutbolPosition` (4), `FutbolHomeScore` (5), `FutbolAwayScore` (6), `FutbolEtLength` (7), `FutbolPenHome` (8), `FutbolPenAway` (9), `FutbolTotalPlayingSeconds` (12), `FutbolTotalSidelineSeconds` (13); plus `FutbolMatchId` and `FutbolEndReason`, which are not FIT fields. Absent keys mean not applicable, as absent FIT fields do |
| Idempotency | Every record's `Metadata.activelyRecorded(device = Device(type = TYPE_WATCH), clientRecordId = "<matchId>-<kind>-<n>", clientRecordVersion = 1)`; a retry upserts | `finalize()` runs once per Match id; its steps are idempotent |

All HealthKit metadata values are `NSNumber` integers (seconds, counts, enum ordinals as in `FitSchema.mc`), except `FutbolMatchId` and `FutbolEndReason`, which are strings. The Health Connect `notes` text is built by the Android_Core presenter `HealthNotes.format(record)`, pinned by a `present` vector with target `android` only: one line per Period `"<Period name>: Play <m:ss>, Sideline <m:ss>, Stoppage +<m:ss>"` (Period names from Strings_Table list (a), for example `1st half`), then `"Total: Play <m:ss>, Sideline <m:ss>"`, lines joined with `\n`. Per-Period distance, HR and max speed stay in the Match_Record only.

## Wear OS app

### Components (`android/wear`, package `futbol.wear`)

| Component | Role |
|---|---|
| `MainActivity` | Compose host. `windowSwipeToDismiss=false` theme. Binds to `MatchService`, collects its `StateFlow<Screen>` and forwards input. Routes the root screen by `MatchState` like `ViewRouter`. |
| `MatchService` | `LifecycleService`, started and bound when the activity starts. Owns the `MatchController`, all adapters and the tick. Calls `startForeground(id, notification, type)` at kickoff with an Ongoing Activity (`OngoingActivity.Builder` with a `Status` chronometer part for the Match Clock and the activity as touch intent), where `type` comes from `ServiceTypes.forGranted(perms)` (below); `stopForeground(STOP_FOREGROUND_REMOVE)` only after Save or Discard completes, so the service stays in the foreground through the Summary and the Save menu (Requirement 4.1). Exists while the UI is open or a Match is in progress. On start it also triggers the outbox re-send ("Android identity, signing and sync retry"). Restart after process death is in "Restart after process death (Wear OS)" below. |
| `HsRecorder : RecorderPort` | `create` (synchronous, called by `onButton` only after `StartGate.check()` returned no block): uses the capabilities and permission set cached by the last `StartGate.check()`, builds `ExerciseConfig` with `DataTypes.forConfig(supported, perms)` (below) and `isGpsEnabled` = location granted, and returns true. It returns false on an API error or exception, or when the gate had no capabilities (below); false always leads to the Garmin "Can't start" path. If the gate had no capabilities (its capability check failed), `create()` returns false and logs W, which shows "Can't start" as the "Gate errors" rule says; an empty service-type or data-type set with capabilities present is a defect and is logged E. First `start()`: `startExerciseAsync`; later `start()` (Resume from the Save menu): `resumeExerciseAsync`. `stop()` (Summary): `pauseExerciseAsync`. `addLap()`: `markLapAsync`. `finalize()`: `endExerciseAsync`, then the Match_Record is built and written to the outbox. `save()` returns `finalize()`'s result. `discard()`: `endExerciseAsync`, drop samples. |
| `StartGate` (`futbol.wear.StartGate`) | `suspend fun check(): StartBlock?`, see "Start gate" below. |
| `HsMetrics : MetricsPort` | `ExerciseUpdateCallback` keeps the latest values: HR, distance total, speed, max speed (`SPEED_STATS` or its own maximum), calories, average/max HR (`HEART_RATE_BPM_STATS` or its own), location availability. `elapsedTimeMs` and `timerTimeMs` follow the rule in Ports. Applies the sensor validation rules. |
| `RouteGate : GpsPort` | In PreMatch `enable()` starts `prepareExerciseAsync` for the status. In a Match it only gates: location samples go to the sample log only while enabled. |
| `Haptics : AlertPort` | `VibratorManager.defaultVibrator`, `VibrationEffect.createWaveform`, waveforms of Requirement 5.1. Also has `unlock()` (100 ms), called by the UI after a hold unlocks, outside the Core port, as Garmin's `_shortVibe` lives in `InputDelegates`. |
| `PrefsStore : KeyValueStore` | `SharedPreferences` `"futbol"`, `commit()` result as the write result. |
| `FileJournal : JournalPort`, `SampleLog` | Files in `filesDir`, as in Match_Journal. |
| `Outbox`, `DataLayerSync` | `filesDir/outbox/<id>.json` plus `<id>.state` (`pending`, `sent`, `rejected`). Sends with `DataClient` and re-sends by the retry rule in "Android identity, signing and sync retry"; `OutboxListenerService : WearableListenerService` receives ack/reject messages and `onCapabilityChanged` even when the app is closed, deletes acked files and the data item. |
| UI | `PreMatchScreen`, `DataPageScreen`, `SidelineScreen`, `BreakScreen`, `ShootoutScreen`, `SummaryScreen`, `SaveMenu`, `MatchMenu`, `SettingsScreen` (+ number pickers), confirmation dialogs, `ActionBar`, overlays (toast, banner, GOAL flash). Each takes a presenter model and callbacks; no Core access. |

### Permissions, foreground-service type and data types (Wear OS)

On API 34 and later, `startForeground` throws `SecurityException` if the service type needs a permission that is not granted, and Health Services rejects data types whose permission is missing. Two pure functions in the Wear_App (`futbol.wear.perm`, JVM-tested for every combination of the four permissions) derive both from the granted set at kickoff:

- `ServiceTypes.forGranted(perms)`: `FOREGROUND_SERVICE_TYPE_HEALTH` if `ACTIVITY_RECOGNITION`, or `BODY_SENSORS` (API 33–35), or `READ_HEART_RATE` (API 36+) is granted; plus `FOREGROUND_SERVICE_TYPE_LOCATION` if `ACCESS_FINE_LOCATION` is granted. Empty if neither applies.
- `DataTypes.forConfig(supported, perms)`: the capability set for `SOCCER` intersected with the permitted types. `HEART_RATE_BPM` and `HEART_RATE_BPM_STATS` need `BODY_SENSORS` / `READ_HEART_RATE`; `LOCATION` needs `ACCESS_FINE_LOCATION`; `DISTANCE_TOTAL`, `SPEED`, `SPEED_STATS` and `CALORIES_TOTAL` need `ACTIVITY_RECOGNITION`. Spike S4 records the permission table the Health Services version in use actually enforces; a difference updates this list before phase 5.

If `ServiceTypes.forGranted` or `DataTypes.forConfig` is empty, `StartGate.check()` returns `PERMISSIONS`, the Match does not start, and PreMatch shows "Permissions needed" (Strings_Table list (c)), whose tap opens the permission flow (Requirement 7.9). Otherwise the Match starts and values without a permission show "--".

### Start gate (both watch apps)

Platform reasons for not starting a Match must reach the UI as their own toast, and `RecorderPort.create(spec): Boolean` cannot carry them: on Garmin a false `create()` sets `startFailed()`, which `PreMatchView.mc` turns into "Can't start". Some checks are also asynchronous (`getCurrentExerciseInfoAsync`, HealthKit authorization), and `create()` is synchronous. The Core contract therefore stays unchanged, and each watch app adds a platform `StartGate` that the UI awaits before it calls `controller.onButton()` on PreMatch:

```text
StartGate (platform layer; Wear: futbol.wear.StartGate, Apple: StartGate in FutbolWatch)
  Wear:  suspend fun check(): StartBlock?     Apple: func check() async -> StartBlock?
  StartBlock = PERMISSIONS | HEALTH_ACCESS | OTHER_WORKOUT
  Wear:  PERMISSIONS   if ServiceTypes.forGranted(perms) is empty
                       or DataTypes.forConfig(supported, perms) is empty
                       (supported = getCapabilitiesAsync() for SOCCER, cached for create())
         OTHER_WORKOUT if getCurrentExerciseInfoAsync() reports
                       exerciseTrackedStatus == OTHER_APP_IN_PROGRESS
  Apple: HEALTH_ACCESS if authorizationStatus(for: .workoutType()) != .sharingAuthorized
  Order: PERMISSIONS (or HEALTH_ACCESS) first, then OTHER_WORKOUT; the first block found is returned.
```

- **UI rule.** On the PreMatch Primary_Action the UI sets a `starting` flag, ignores further Primary_Actions while it is set, and awaits `check()`. On a block it shows that block's toast (`PermissionsNeeded`, `HealthAccessNeeded`, `AnotherWorkout`), clears the flag and does not call `onButton`. On null it calls `controller.onButton()` on the main thread only if the root screen is still PreMatch (a hold may have opened Settings meanwhile), then clears the flag. A block is logged at W.
- **Toast taps.** "Permissions needed" opens the Wear permission flow. "Health access needed" calls `HKHealthStore.requestAuthorization` with the types in `HKRecorder.create`; if the user had already denied, the system shows no sheet, and the toast text stays the only cue (the user changes it in Settings > Health on the iPhone). "Another workout is active" has no tap action.
- **Gate errors.** If `getCapabilitiesAsync` or `getCurrentExerciseInfoAsync` throws or does not complete in 5 s, `check()` returns null for that check and logs W; a real problem then surfaces from `create()`/`start()` as "Can't start".
- **Result.** `create()` returning false means an API error, or (Wear) a failed capability check; both keep the Garmin "Can't start" path, so the four toasts never appear together.
- **Tests.** JVM tests of `futbol.wear.StartGate` with fake `ExerciseClient` and permission wrappers (each block, the order, the throw and the timeout cases, null when everything is granted), and of the UI rule with a fake gate (no `onButton` on a block, one `onButton` for two quick presses). XCTest of the Apple `StartGate` with a fake authorization wrapper for each `HKAuthorizationStatus` value.

### Restart after process death (Wear OS)

watchOS relaunches the Watch_App through `handleActiveWorkoutRecovery`. On Wear OS the foreground notification and the Ongoing Activity go away with the process, so `MatchService` asks the system to restart it:

- `MatchService.onStartCommand` always returns `START_STICKY`. Android keeps the restart mode returned by the most recent `onStartCommand`, and kickoff calls only `startForeground`, not `onStartCommand`, so the value returned when the activity first starts the service on PreMatch is the one that applies during the Match. An idle service that the system restarts finds no Match_Journal and stops at once ("System restart with no Match_Journal" below).
- **System restart** (null intent) with a non-empty Match_Journal: the service runs recovery ("Match_Journal and recovery") and calls `startForeground` with `ServiceTypes.forGranted(perms)` minus `FOREGROUND_SERVICE_TYPE_LOCATION`, because a service started from the background may not use a while-in-use type on API 34 and later. The route then pauses until the activity next starts the service (documented loss, logged I). If `ServiceTypes.forGranted(perms)` minus `FOREGROUND_SERVICE_TYPE_LOCATION` is empty (the user granted only `ACCESS_FINE_LOCATION`), the service does not call `startForeground`, because a type set of none throws `MissingForegroundServiceTypeException` on `targetSdk` 34 and later; it takes the notification path below directly. If `startForeground` throws `ServiceStartNotAllowedException` (the parent of `ForegroundServiceStartNotAllowedException` and of the `ForegroundServiceTypeException` family, including `MissingForegroundServiceTypeException`) or `SecurityException`, the service also takes the notification path. Notification path: the service logs W, posts a notification "Match recovered" (`MatchRecovered`) whose content intent opens `MainActivity`, and stops itself; the Match_Journal stays on disk, and recovery completes when the activity next starts the service. If `POST_NOTIFICATIONS` is not granted, the notification is not shown; the service logs W "recovery waits for app start" instead of posting it and stops, and recovery completes when the user opens the app.
- **System restart with no Match_Journal** (no Match was in progress, or the Match_Journal was cleared after Save or Discard): the service logs I "restarted by system, nothing to recover" and calls `stopSelf()`.
- **Activity start** (the user opens the app): recovery runs as described in "Match_Journal and recovery", and the full service type set applies. If the service is already running after a system restart, the activity's start upgrades the foreground type by calling `startForeground` again with the full set.
- **Logging.** On a null-intent restart the service logs I "restarted by system" before recovery, so tests can tell a real restart from a process that was never killed.
- **Tests.** `adb shell am kill` cannot be used: it kills only background processes, and a process hosting a foreground service is skipped. Task 5.12 kills the process mid-Match with the method spike S4 recorded: `adb root` then `adb shell kill -9 $(adb shell pidof io.github.rrivaden.futbol)` if S4 found that `adb root` works on the image, otherwise `adb shell am crash io.github.rrivaden.futbol`. The test asserts that the PID changed and that the "restarted by system" line was logged, and only then that the tick and the end-of-half alert continue. A second case uses `adb shell am force-stop` (no automatic restart) followed by opening the app. A JVM/Robolectric test in task 5.9 asserts that `onStartCommand` returns `START_STICKY` before kickoff. Further JVM/Robolectric cases in task 5.9: a null-intent restart with only `ACCESS_FINE_LOCATION` granted and a non-empty Match_Journal posts the notification, calls no `startForeground` and stops; a `startForeground` that throws `MissingForegroundServiceTypeException` or `ForegroundServiceStartNotAllowedException` takes the same path; with `POST_NOTIFICATIONS` denied, no notification is posted, the W line is logged and the service stops.
- **Spike S4 outcome.** S4 records whether `adb root` works on the Wear image (else the kill uses `am crash`) and whether `startForeground` with type `health` succeeds on a `START_STICKY` restart after the kill or throws `ForegroundServiceStartNotAllowedException`. If it throws, the notification path above becomes the normal path: Requirement 4.10's first sentence changes to "SHALL post a 'Match recovered' notification that opens the app", the end-of-half alert after a process kill is a known loss (Risks), and task 5.12 tests the notification path only.

### Input on Wear OS

- **Primary_Action**: the `ActionBar` (bottom 20 % of the screen, chord-limited on round screens) and `KEYCODE_STEM_1` in `MainActivity.onKeyDown` when `WearableButtons.getButtonCount(context) > 1`. `KEYCODE_STEM_2`/`STEM_3` are consumed with no action during a Match.
- **Taps**: a custom detector in `pointerInput` on the content area (see Hold). Positions are passed in content-area pixels with the content area's width and height, so `InputPolicy.onTap` keeps its integer `w/2`, `h/2` rules.
- **Hold**: 0.8 s, a new-platform value (Garmin uses the system hold). `detectTapGestures(onLongPress)` fires once at `viewConfiguration.longPressTimeoutMillis` and cannot measure 0.8 s, so taps and holds share one detector. `withTimeoutOrNull` returns null both on timeout and when `waitForUpOrCancellation()` returns null (pointer consumed by the page detector or moved out of bounds), so the detector records cancellation separately:

  ```kotlin
  awaitEachGesture {
      val down = awaitFirstDown()
      var cancelled = false
      val up = withTimeoutOrNull(800) {
          waitForUpOrCancellation().also { if (it == null) cancelled = true }
      }
      when {
          cancelled -> Unit                       // consumed by the page detector or left bounds
          up == null -> onHold()                  // 800 ms with the finger still down
          (up.position - down.position).getDistance() < viewConfiguration.touchSlop -> onTap(down.position)
      }
  }
  ```

  A hold fires at 800 ms while the finger is still down, and the later up is ignored, so tap and hold cannot both fire. A cancelled gesture (a page drag) gives neither. Task 5.5 tests this with Compose UI JVM tests: a 60 dp vertical drag within 300 ms changes the page and calls neither `onHold` nor `onTap`; an 850 ms press calls `onHold` once; a 100 ms press calls `onTap` once.
- **Pages**: vertical drag over 48 dp, or 1 rotary detent (accumulated `onRotaryScrollEvent` delta over 1 detent).
- **Back**: `BackHandler(enabled = InputPolicy.onBack(locked, state))` consumes; PreMatch back calls `finish()`; overlays handle their own back.
- **Ambient**: `AmbientLifecycleObserver`; the ambient screen shows Period label, score and the Match Clock in minutes, redrawn on each ambient update (about once a minute). The Ongoing Activity chip on the watch face shows the live clock.

### Permissions (Wear OS)

`BODY_SENSORS` (API 33–35) and `android.permission.health.READ_HEART_RATE` (API 36+), `ACCESS_FINE_LOCATION`, `ACTIVITY_RECOGNITION`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_HEALTH`, `FOREGROUND_SERVICE_LOCATION`, `POST_NOTIFICATIONS`, `VIBRATE`. Requested on the first PreMatch, with a one-line rationale each, and again from the "Permissions needed" toast. `POST_NOTIFICATIONS` is not part of the Start gate: a denial only hides the "Match recovered" notification after a refused background restart ("Restart after process death (Wear OS)"), and recovery then waits until the user opens the app. No `INTERNET`.

## watchOS app

### Components (`apple/FutbolWatch`)

| Component | Role |
|---|---|
| `FutbolWatchApp` + `AppDelegate: WKApplicationDelegate` | Entry point. `handleActiveWorkoutRecovery()` calls `HKHealthStore.recoverActiveWorkoutSession` and hands the session to `MatchHost.recover`. Info.plist: `WKApplication`, `WKRunsIndependentlyOfCompanionApp = true`, `WKBackgroundModes = [workout-processing]`, `NSHealthShareUsageDescription`, `NSHealthUpdateUsageDescription`, `NSLocationWhenInUseUsageDescription`. Entitlement `com.apple.developer.healthkit`. |
| `StartGate` | `func check() async -> StartBlock?`, see "Start gate" under Wear OS app. |
| `MatchHost` (`@MainActor`, `@Observable`) | Owns the `MatchController`, adapters and the 1 Hz timer; publishes the current screen model. |
| `HKRecorder: RecorderPort` | Authorization types (requested on first PreMatch and from the "Health access needed" toast): share workout, workout route, heart rate, active energy, distance walking/running; read heart rate, active energy, distance. `create` (synchronous, called by `onButton` only after `StartGate.check()` returned no block): creates session and builder and calls `prepare()`; returns false only if `HKWorkoutSession(healthStore:configuration:)` throws, which leads to the Garmin "Can't start" path. First `start()`: `startActivity(with:)` + `beginCollection`. Later `start()`: `resume()`. `stop()` (Summary): `pause()`; the session stays paused, not ended, through the Summary and the Save menu until Save or Discard completes (Requirement 4.1). If spike S6 shows a paused session lets the app be suspended, `stop()` leaves the session running and `finalize()` pauses it first (S6 fallback). Under the S6 fallback, a later `start()` does not call `resume()` because the session was never paused; it only resets the adapter's paused flag. `addLap()`: `addWorkoutEvents([.lap at now])`. `finalize()` (async, each step recorded so a retry continues): add one `.segment` event per Period with its lap metadata, add the workout metadata (both per Health store mapping), `end()`, `endCollection(at:)`, `finishWorkout()`, `routeBuilder.finishRoute(with:metadata:)`, write the Match_Record to the outbox. `save()` returns `finalize()`'s result. `discard()`: `end()` + `discardWorkout()`. Delegate `didFailWithError` and unexpected `.ended` → `controller.onRecorderLost()`. |
| `HKMetrics: MetricsPort` | `elapsedTimeMs` and `timerTimeMs` per the rule in Ports. `HKLiveWorkoutBuilderDelegate.didCollectDataOf`: latest HR, HR statistics average/maximum, active energy sum (plus basal energy if S6 confirms it, see Parity F9), distance sum when collected (spike S6; otherwise distance summed from route points); speed and max speed from `CLLocation.speed` with `speedAccuracy` ≥ 0; `hrSensorOk` = an HR sample in the last 10 s. |
| `LocationGate: GpsPort` | `CLLocationManager` (`activityType = .fitness`, `desiredAccuracy = kCLLocationAccuracyBest`, `allowsBackgroundLocationUpdates = true` during a Match). `enable()` starts updates; `disable()` stops them; points with `horizontalAccuracy` ≤ 50 m go to the route builder and the sample log only while enabled. |
| `WatchHaptics: AlertPort` | `WKInterfaceDevice.current().play(_:)` per Requirement 5.2. |
| `DefaultsStore: KeyValueStore` | `UserDefaults.standard`, keys prefixed `futbol.`; `set` returns true. |
| `FileJournal`, `SampleLog`, `Outbox`, `WatchSync` | Files in Application Support. `WatchSync` activates `WCSession`, calls `transferFile` for each pending record, and handles `didReceiveUserInfo` ack/reject. |
| UI | Same screen set as Wear in SwiftUI; root view switches on state; menus and prompts as sheets; confirmations as `.confirmationDialog`. |

### Input on watchOS

- **Primary_Action**: the Action_Bar button; on watchOS 11 and later a hidden button with `.handGestureShortcut(.primaryAction)` gives Double Tap on supporting watches. The hidden button stays enabled while locked; the visible Action_Bar ignores taps while locked. (A visible button cannot tell a tap from a Double Tap.) Spike S6 checks that Double Tap fires a zero-opacity button; if it does not, the hidden button is dropped, Double Tap is not supported, and the Parity_Matrix F6/F18 rows say so (Lock then leaves the Primary_Action to unlocking).
- **Taps**: `SpatialTapGesture` on the content area. **Hold**: `LongPressGesture(minimumDuration: 0.8)` (new-platform value; Garmin uses the system hold) composed with `exclusively(before:)` the tap.
- **Pages**: `DragGesture` vertical over 30 pt, and `.digitalCrownRotation` with detents (1 detent = 1 page).
- **Back**: match screens are roots with no navigation stack, so there is no back control. Sheets use `.interactiveDismissDisabled()` where the Garmin overlay ignores back (Save menu), and close only themselves otherwise.
- **Always On**: `@Environment(\.isLuminanceReduced)`: a reduced view with Period, score and `Text(timerInterval:)` for the clock (count up from the Period's kickoff, or down to the Period Length when Count down is on and the half is not due).

## Android_Companion

| Component | Role |
|---|---|
| `PhoneListenerService : WearableListenerService` | On a data item at `/futbol/match/<uuid>`: reads the asset (limit 4 MiB), decodes and validates with the Android_Core, stores `filesDir/matches/<id>.json` (atomic write via temp file + rename), sends `/futbol/ack/<id>` (or `/futbol/reject/<id>` with the reason), deletes the data item, and tries the Health Connect write. A record already stored is acked again with no second write. |
| `HealthConnectWriter` | Maps a Match_Record to the records in Health store mapping and calls `insertRecords` once. Requires `WRITE_EXERCISE`, `WRITE_EXERCISE_ROUTE`, `WRITE_HEART_RATE`, `WRITE_SPEED`, `WRITE_DISTANCE`, `WRITE_TOTAL_CALORIES_BURNED`. A background attempt that is refused stays pending; pending records are written when the app is next in the foreground. Stores the result in `<id>.health` (`written`, `pending:<reason>`). |
| UI | `MatchListScreen`, `MatchDetailScreen` (reuses `SummaryModel`; route as a `Canvas` polyline with north up and a scale bar, like the match report), Health Connect status with Retry, permission screen, privacy policy screen. |
| Manifest | Health Connect rationale activity (`androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE`) and the API 34+ `VIEW_PERMISSION_USAGE` activity-alias with category `HEALTH_PERMISSIONS`; `<queries>` for the Health Connect package; no `INTERNET`. |

## Android identity, signing and sync retry

The Wear OS Data Layer delivers data items and messages only between apps with the same `applicationId` signed with the same certificate.

- **Identity.** Both `:wear` and `:phone` set `applicationId = "io.github.rrivaden.futbol"`. Their Kotlin `namespace` values differ (`futbol.wear`, `futbol.phone`); the namespace only affects the generated `R` and `BuildConfig` classes. The two APKs install on different devices, so the shared id does not conflict.
- **Signing.** Both modules use one debug signing config pointing at `android/debug.keystore` (committed, the standard debug values: store and key password `android`, key alias `androiddebugkey`, documented in `docs/testing.md` as debug-only and not a secret). The Build_Host, the Mac and CI therefore produce APKs with the same certificate, so a watch APK built on one machine syncs with a phone APK built on another. No release signing config is defined in this phase (no store publishing).
- **Capability.** The Android_Companion declares the capability `futbol_phone` in `res/values/wear.xml` (`android_wear_capabilities`). The Wear_App looks it up with `CapabilityClient.getCapability("futbol_phone", FILTER_REACHABLE)` and listens through `OutboxListenerService.onCapabilityChanged`.
- **Retry rule (Wear_App).** `DataLayerSync.resendPending()` re-puts every outbox record in state `pending` or `sent` (not yet acked) at path `/futbol/match/<id>`, with `PutDataMapRequest.setUrgent()` and a `sentAtMs` field set to `TimeSource.epochMs()`, so each put is a changed data item and is delivered again. It runs: when `MatchService` starts, each time PreMatch is shown, and when `futbol_phone` becomes reachable. A record leaves the outbox only on `/futbol/ack/<id>`; on `/futbol/reject/<id>` it is marked `rejected` and never re-sent. Re-sending is safe because the phone re-acks a record it already stored, with no second Health Connect write. This also covers a lost ack: the phone deleted the data item, the watch still holds the record, and the next trigger re-puts it.
- **Retry rule (Watch_App)**, for symmetry: at launch, each time PreMatch is shown and on `WCSession` activation completion, `WatchSync` calls `transferFile` for every pending record that is not in `WCSession.outstandingFileTransfers` (Requirement 9.4).

## iOS_Companion

| Component | Role |
|---|---|
| `PhoneSync` (`WCSessionDelegate`) | `didReceive(file:)`: moves the file into Application Support, decodes and validates with the Apple_Core, stores `matches/<id>.json`, replies with `transferUserInfo(["ack": id])` or a reject; duplicates are acked again. |
| UI | Match list and detail as on Android (SwiftUI `Canvas` route). No HealthKit access: the workout is already in Health through the watch. |
| Project | Bundle ids: iOS_Companion `io.github.rrivaden.futbol`, Watch_App `io.github.rrivaden.futbol.watchkitapp` (`WKCompanionAppBundleIdentifier` = the iOS id). The iOS target embeds the watch target (XcodeGen `dependencies` with `embed: true`). With option B of decision 3, the watch target is built as a watch-only app with the same bundle id instead. |

## Data Models

### Behaviour_Vector format (`shared/vectors/vector.schema.json`)

```json
{
  "id": "ko-et-shootout-01",
  "title": "Knockout on: 2 x 45, extra time, shootout decided 4-3, End shootout (steps abridged here)",
  "targets": ["garmin", "android", "apple"],
  "kind": "match",
  "store": { "halfLen": 45, "knockout": true, "scoreOn": true, "etLen": 15 },
  "steps": [
    { "t": 0, "metrics": { "distanceM": 0.0, "hr": 120, "speedMps": 0.0 } },
    { "t": 0, "do": "button" },
    { "t": 61000, "do": "goal", "home": true, "expect": { "home": 1, "away": 0, "alerts": { "goalTick": 1 } } },
    { "t": 2700000, "do": "tick", "expect": { "state": "PLAYING", "alertCount": 1, "endHalfDue": true } },
    { "t": 2760000, "do": "endHalfConfirmed", "expect": { "state": "HALFTIME", "breakKind": "BREAK_HALF_TIME", "gps": "off" } }
  ],
  "final": {
    "state": "SAVE_MENU", "endReason": "ENDED_AT_SHOOTOUT",
    "periodStats": [ { "period": 1, "durationMs": 2760000, "stoppageMs": 60000, "playingMs": 2760000, "sidelineMs": 0 } ],
    "recorder": ["create", "start", "addLap", "addLap", "addLap", "stop"],
    "facts": { "halfLen": 45, "numPeriods": 2, "home": 1, "away": 1, "etLen": 15, "penHome": 4, "penAway": 3 }
  }
}
```

- The example's `steps` are abridged; `final` describes the state after End shootout is confirmed and the Summary is left (`summaryDone`), so the state is `SAVE_MENU` and the recorder's last call is `stop`.
- `t` is the absolute fake time in ms, monotonic within a vector. A step sets the time, then the metrics (if any), then runs `do`, then checks `expect`.
- `do` vocabulary (Core method in brackets): `button` (`onButton`), `resumeTap`, `stopTap`, `endHalfConfirmed`, `endMatchConfirmed`, `fullTimeEndMatch`, `extraTime`, `penalties`, `kick` (`home`, `scored`), `undoKick`, `endShootoutConfirmed`, `summaryDone`, `save`, `discardConfirmed`, `resume`, `goal` (`home`), `undoGoal`, `lock` (`on`), `setting` (`key`, `value`, calls the matching `apply*`), `tick`, `appExit`; new platforms only: `recorderLost`, `recorderFails` (next `create`/`save`/`discard` returns false).
- `expect` and `final` keys (all optional): `state`, `period`, `endReason`, `clockMs`, `stoppageMs`, `periodPlayingMs`, `totalPlayingMs`, `periodSidelineMs`, `totalSidelineMs`, `halftimeMs`, `summaryElapsedMs`, `alertCount`, `decidedCount`, `home`, `away`, `pens`, `locked`, `endHalfDue`, `isLastPeriod`, `offersExtraTime`, `breakKind`, `returns` (result of this step's call), `gps` (`on`/`off`), `alerts` (counts per cue), `recorder` (the lifecycle subsequence `create`, `start`, `stop`, `addLap`, `save`, `discard`), `facts` (Garmin: last values written to the FakeRecorder fields; new Cores: last `MatchFacts`), `periodStats` (listed fields only).
- Table kinds (no steps; `cases` array): `tap`, `swipe`, `back`, `consumesUnmapped`, `periods`, `format`, `scoreLine`, `units`, `hrZones`, `settingsLoad`, `settingsSet`, `shootout`, `present` (android and apple only: state script plus expected presenter model fields).
- Strict parsing: unknown keys, unknown `do` values, a `t` that goes backwards or a missing `expect` target fail the vector with its file name and JSON pointer.

Initial vector set (Requirement 11.1): `regulation.json`, `sideline.json`, `end-paths.json` (one vector per end path with Resume), `summary-elapsed.json` (Stop, 60 s in the Save menu, Resume, Stop again; see Ports), `knockout-off-preservation.json`, `extra-time.json`, `shootout.json`, `score.json`, `length-changes.json`, `lock.json`, `input-tables.json`, `periods-format.json` (including the `hrZones` cases of Property 5), `settings.json`, `tour.json` (2 × 45 + 2 × 15 + a 10-Kick Shootout with Sideline stretches and goals; also the demo-mode script), plus `present-*.json`, `journal.json` and `recorder-lost.json` for the new Cores only.

### Generated Monkey C tests

`tools/vectorgen/gen.mjs` validates every vector with `ajv` against the schema, skips vectors whose `targets` exclude `garmin`, and writes one file per vector file, flat in the Garmin test directory: `garmin/test/Vec<Name>Test.mc` (decision 2 A) or `test/Vec<Name>Test.mc` (B), where `<Name>` is the vector file name in PascalCase. Each file is one `(:test) module`, one `(:test)` function per vector (split into several functions when a vector has more than 40 steps, to stay under the simulator watchdog), using the existing rig pieces in `test/Fakes.mc` (`FakeTime`, `FakeRecorder`, `FakeMetrics`, `FakeGps`, `FakeAlerts`, `MemoryStore`). Every failed check calls `logger.error` with the vector id, step index and the expected and actual values, and the function returns false. `scripts/build.sh test`, `run-tests` and `run-tests-batched` run `scripts/vectors.sh gen` first. Writing flat files needs no change to the batch planner: `plan_test_batches` lists the test directory with `os.listdir` and `cmd_run_tests_batched` copies `test/$f`, so `Vec*Test.mc` files are planned and copied like any other test file (each takes a `logger as Test.Logger` parameter, so the planner counts it as a test, not a helper). The generated module is named `Vec<Name>` and declares nothing else, so no other file references it and the planner never groups it. `scripts/build.sh test` picks the files up through the `source;test` `base.sourcePath` in `monkey.jungle`. The generator deletes stale `Vec*Test.mc` files before writing. `.gitignore` gains `test/Vec*Test.mc` (B) or `garmin/test/Vec*Test.mc` (A); no handwritten test may use the `Vec` prefix. `node tools/vectorgen/gen.mjs --self-test` checks the generator on a fixture vector and its expected Monkey C output.

### Settings keys

The Garmin keys and rules unchanged: `halfLen` (1..60, 45), `numPeriods` (forced 2), `position` (0..4, 0), `scoreOn` (true), `clockDown` (true), `etLen` (1..halfLen, 15 capped), `knockout` (false); `remindOff` is Garmin-only. New: `maxHr` (Int 100..230, absent = Off).

## Validation rules (external inputs)

| Input | Where validated | Rules | On failure |
|---|---|---|---|
| Stored settings | `SettingsModel.load` (Core) | Garmin types and ranges; `maxHr` Int 100..230 | Default; `etLen` cap write as today |
| Settings changes from UI | `SettingsModel.set*` (Core) | Same | Rejected, previous value kept; UI pickers only offer valid values |
| Sensor values | Metrics adapters | HR Int 20..250; speed 0..15 m/s; distance ≥ 0 and not decreasing; calories ≥ 0; route point `horizontalAccuracy` (or HS accuracy) ≤ 50 m, lat −90..90, lon −180..180 | Value becomes null ("--"), decreasing distance keeps the previous value, bad point dropped; logged at debug |
| Tap coordinates | UI | Clamped into the content area before `InputPolicy.onTap` | — |
| Match_Record received by a companion | `MatchRecordValidator` (Core), called by the companion before storing | Required: `schema` = 1, `id` UUID, `app` in {`wear`, `watchos`}, `startEpochMs`/`endEpochMs` in 2020-01-01..2100-01-01, end ≥ start, end − start ≤ 6 h, `endReason` known, `settings` within the settings rules with `numPeriods` 2; `periods` 1..4 items numbered 1..k in order, non-overlapping within the Match, `durationMs` ≤ 6 h, `stoppageMs` ≤ `durationMs`, `playingMs` + `sidelineMs` ≤ `durationMs` + 1000; optional stats: distance 0..50,000 m, HR 20..250 with avg ≤ max, max speed 0..15 m/s, calories 0..10,000; `score` 0..255 each, present iff `scoreOn`; `shootout.kicks` ≤ 30 per team; `route` and `hr` ≤ 30,000 items each, times within the Match and not decreasing; each `route` item has exactly 5 elements with lat −90..90, lon −180..180, accuracy 0..50 m and `speedMps` 0..15 or null; file ≤ 4 MiB. Unknown keys are ignored (forward compatible within version 1). | Whole record rejected with the first failing rule as the reason; reject message to the watch; logged at warning |
| Data Layer / WatchConnectivity messages | `DataLayerSync`, `PhoneListenerService`, `WatchSync`, `PhoneSync` | Path `/futbol/(match\|ack\|reject)/<uuid>`; ack/reject payload a known outbox id; userInfo with exactly `ack` or `reject` + `reason` (≤ 200 chars) | Ignored, logged at debug |
| Behaviour_Vectors | Generator and each Vector_Runner | Schema and strict parsing above | Test failure naming file and pointer |
| Match_Journal at launch | `MatchController.restore` | Each line parses; `t` not decreasing; first entry is a kickoff entry | Journal discarded, error logged, PreMatch |

## Invariants and their owners

| Invariant | Owner | Why there |
|---|---|---|
| Match rules (states, Periods, clocks, laps, Shootout, settings) | Core only | One place per family; pinned to Garmin by vectors |
| The platform workout is not paused before the Summary, and never auto-pauses | Core calls `stop()`/`start()` only at Summary and Resume; recorder adapters disable auto-pause (`isAutoPauseAndResumeEnabled = false`; HealthKit never pauses by itself) | The Core knows when; only the adapter can configure the platform |
| One lap per Period | Core calls `addLap()`; adapters add no laps of their own | Same rule as Garmin |
| Route only during Periods | `GpsPort` adapters gate samples on the Core's `enable`/`disable` | The platforms cannot stop GPS mid-exercise the same way |
| Core accessed on the main thread only | Adapters, with debug assertions | Callbacks arrive on platform threads |
| A Match_Record built by the Core is valid | `MatchRecordBuilder`, property test against the validator | A watch must never send a record its own companion rejects |
| Companion stores only valid records | Companion calls `MatchRecordValidator` (trust boundary: data from another device) | |
| A Match appears at most once in the Health_Store | Android: companion upsert by client record id; Apple: `finalize()` once per Match id | Retries and duplicate deliveries are expected |
| A Match_Record leaves the watch outbox only after a companion ack | `Outbox` | Data must not be lost while offline |
| No network access | Manifests (build check), entitlements | Privacy (Requirement 15) |
| The foreground-service type and the exercise data types need only granted permissions | Wear_App `ServiceTypes` and `DataTypes` (pure functions, JVM-tested) | Only the platform layer knows the granted set; a wrong type crashes with `SecurityException` |
| `elapsedTimeMs` counts wall-clock time since the first `start()`, pauses included | Metrics adapters (rule in Ports) | The Core only reads the value, as on Garmin; the platform durations exclude pauses |
| Watch and phone APKs share `applicationId` and signing certificate | Gradle config (`android/debug.keystore`, one signing config) | The Data Layer silently drops traffic otherwise |
| Shared texts equal the Garmin texts | Core `Strings` + parity tests | One wording across watches |

## Error Handling

| Operation | Failure | Recoverable? | Caller receives | Log |
|---|---|---|---|---|
| Permission request (Wear: HR, location, activity recognition, notifications) | Some denied, at least one of activity recognition / HR / location granted | Yes | Match starts with the foreground-service type and data types derived from the granted set; values without a permission show "--", no-GPS icon without location | I, once per launch |
| Permission request (Wear) | Activity recognition, HR and location all denied, or no supported data type is permitted | Yes | `StartGate.check()` returns `PERMISSIONS`; `onButton` is not called, no `startForeground`; toast "Permissions needed", stays PreMatch; tapping it opens the permission flow | W |
| Permission request (watchOS location) | Denied | Yes | Match starts with no route and the no-GPS icon | I, once per launch |
| HealthKit authorization (watchOS) | Workout share not authorized | Yes | `StartGate.check()` returns `HEALTH_ACCESS`; `onButton` is not called; toast "Health access needed", stays PreMatch; tapping it requests authorization again | W |
| Start exercise (Wear) | Another app owns an exercise | Yes | `StartGate.check()` returns `OTHER_WORKOUT`; `onButton` is not called; toast "Another workout is active", stays PreMatch | W |
| Start gate check (Wear) | `getCapabilitiesAsync` or `getCurrentExerciseInfoAsync` throws or takes over 5 s | Yes | That check passes; any real problem surfaces from `create()`/`start()` as "Can't start" | W |
| Start exercise / workout session | API error or exception after the gate passed | Yes | `create()`/`start()` false → existing `startFailed` path, toast "Can't start" (the only start toast in this case), stays PreMatch | E |
| Service restart after process death (Wear) | On a `START_STICKY` restart, the reduced type set (granted types minus location) is empty, or `startForeground` throws `ServiceStartNotAllowedException` (includes `ForegroundServiceStartNotAllowedException` and `MissingForegroundServiceTypeException`) or `SecurityException` | Yes | No `startForeground` call for an empty set; notification "Match recovered" opening the app (not shown, W "recovery waits for app start" logged instead, if `POST_NOTIFICATIONS` is denied); service stops; Match_Journal kept; recovery completes when the activity starts the service | W |
| Platform ends the workout mid-Match | Wear `ExerciseEndReason` other than user end; HealthKit `didFailWithError` or unexpected `.ended` | No (session gone) | `onRecorderLost()` (journaled as `recorderLost`): Summary with `EndReason.LOST` and toast "Recording ended by the watch"; the Save menu offers Save and Discard, no Resume; nothing is written until the user chooses. Save builds the Match_Record (Wear) or runs `finalize()` with what the builder has, or a non-live `HKWorkoutBuilder` from the sample log if the builder is unusable (Apple). If the app is killed in this state, recovery finds no active workout and takes the "Recovery with no active platform workout" path with end reason LOST | E |
| Save (`finalize`) | Any step fails | Yes | `onSaveChosen()` false → "Save failed", stays in the Save menu; Save again resumes from the failed step | E |
| Outbox write at Save | Disk error | Wear: yes (the record is the only copy) / Apple: workout already in HealthKit | Wear: treated as Save failure. Apple: "Saved", record not queued | E |
| Discard | Platform error | Yes | Existing "Discard failed" toast, stays in the Save menu | E |
| Settings write | `commit()` false (Wear) | Yes | Existing "Not saved" toast, value used for the run. watchOS: `UserDefaults` reports no failure, so no toast (Parity F22 adaptation) | W |
| Journal append | I/O error | Yes for the Match, not for recovery | No UI; recovery disabled for this Match | E, once |
| Sample log flush | I/O error | Yes | Samples stay in memory, retried at the next flush | W, once per Match |
| Journal unreadable at launch | Parse error, bad order | Yes | Journal discarded, PreMatch | E |
| Recovery with no active platform workout | Reboot, workout ended | Yes | Match_Record built from journal and samples with end reason `STOPPED`, or `LOST` if the journal holds a `recorderLost` entry; saved as above (Wear: outbox; Apple: non-live `HKWorkoutBuilder` plus outbox), PreMatch | W |
| Sync delivery | Phone unreachable | Yes | Outbox keeps the record; PreMatch shows "n not synced" | I |
| Companion validation | Invalid record | No (for that record) | Reject message; watch marks it `rejected`, stops resending, excludes it from the count | W on both sides |
| Companion storage | Disk error | Yes | No ack; the watch retries on the next delivery | E |
| Health Connect write | Unavailable, update needed, permission missing, I/O | Yes | Record kept, marked "Not in Health Connect", Retry and permission flow in the detail screen; ack already sent | W |
| Duplicate delivery | Same id stored | — | Re-ack, no second write | D |
| Malformed vector | Schema or parse error | No (for the run) | Test failure with file and pointer | — |

Logging follows the Garmin `Log` levels (E/W/I/D). Release builds keep E, W and I; no route coordinates, HR values or scores are logged at any level in release builds (Requirement 15.4).

## Testing Strategy

### Per platform

| Implementation | Where | Unit and property | Vectors | UI / screenshots | Sensors | Health store | Sync |
|---|---|---|---|---|---|---|---|
| Garmin_App | Build_Host (Docker), Mac sim | Existing suite unchanged | Generated Monkey C tests in `run-tests-batched` | Existing tour | Existing | FIT check (existing) | — |
| Android_Core | Build_Host | Ported Garmin tests, seeded `Prng` port, ≥100 iterations; journal replay, record round-trip, builder-valid properties | Reads `shared/vectors` (system property `futbol.shared`) | — | Fakes | — | — |
| Wear_App | Build_Host: JVM; Mac: emulator | Adapter tests with fakes for Health Services callbacks, vibrator, prefs, files, Data Layer (Robolectric) | Through the Core | Roborazzi screenshots of every screen and overlay, round and square, from presenter fixtures (`./gradlew :wear:verifyRoborazziDebug`) | Emulator (Wear OS 5 arm64 image): Health Services synthetic data and the sensor panel; demo mode for fast UI tests | — (via companion) | Fake Data Layer; paired-emulator E2E |
| Android_Companion | Build_Host: JVM; Mac: phone emulator | Listener and writer tests with fakes | Through the Core | Roborazzi | — | Instrumented test on a phone emulator (API 34+, Health Connect built in): grants health permissions with `adb shell pm grant`, writes a fixture record, reads the session, laps, route and heart rate by client record id; repeats the write and checks no duplicate | Fake + E2E |
| Apple_Core | Build_Host (`swift` Docker image) and Mac | Ported Garmin tests, same properties as Kotlin | Reads `shared/vectors` (path from `#filePath`, override `FUTBOL_SHARED_DIR`) | — | Fakes | — | — |
| Watch_App | Mac | XCTest for adapters with fake HealthKit and location wrappers | Through the Core | XCUITest on the watchOS simulator: demo mode drives every end path and attaches a screenshot per screen | Simulated route: scheme location `shared/fixtures/routes/pitch-loop.gpx` (and `xcrun simctl location`); HR and energy from the simulator's workout data where available (S6), else demo mode | After `HealthAuthSetupTest` (see HealthKit authorization in tests), XCTest finishes a 2 × 1 min real workout with Half Length 1, queries `HKWorkout` by `FutbolMatchId`, checks `.soccer`, 2 segment events, metadata and a route | Fake WC + paired-simulator E2E |
| iOS_Companion | Mac | XCTest for `PhoneSync` and storage | Through the Core | XCUITest list/detail screenshots | — | — | Fake + E2E |

### Demo mode

Debug builds only, enabled by a launch argument (`--es futbol.demo 1` intent extra on Wear, `-FutbolDemo` on Apple). It swaps in a `DemoTime` (real time plus a jump the script raises), `DemoMetrics` (from `shared/fixtures/hr/match-hr.csv` and the pitch route) and a `DemoRecorder` that logs instead of starting a workout, then runs the scripted Match from the `tour` vector (2 × 45 + 2 × 15 + a 10-Kick Shootout) in under 2 minutes. It is the equivalent of the Garmin `(:tour)` build; release builds compile it out (`BuildConfig.DEBUG`, `#if DEBUG`).

### HealthKit authorization in tests

Android grants permissions with `adb shell pm grant`. Apple has no equivalent for HealthKit: `xcrun simctl privacy` has no HealthKit service, and the authorization sheet would block an unattended XCTest.

- **Setup UI test.** `FutbolWatchUITests/HealthAuthSetupTest` launches the Watch_App with `-FutbolRequestHealthAuth` (debug only), which calls `HKHealthStore.requestAuthorization` for the types in `HKRecorder.create`. The test waits up to 10 s for the system sheet, taps "Turn On All" and then "Allow" (the test first queries the buttons in the app's own `XCUIApplication` element tree, where the HealthKit sheet is presented over the app, and otherwise handles them in an `addUIInterruptionMonitor` handler; spike S6 records which of the two works and the test keeps only that one), and asserts that `authorizationStatus(for: .workoutType())` is `.sharingAuthorized` by reading a debug label the app shows. If the status is already authorized, the test passes without UI.
- **Order.** `scripts/apple.sh watch-test` and `watch-ui-test` run `HealthAuthSetupTest` first, with `-only-testing`, then the rest of the suites. A failure of the setup test stops the run with "HealthKit authorization not granted: see docs/testing.md".
- **Persistence.** Spike S6 checks that the authorization persists across test runs until the simulator is erased; the scripts never erase the simulator.
- **Location.** `xcrun simctl privacy <udid> grant location io.github.rrivaden.futbol.watchkitapp` before the run.
- **Fallback.** If S6 shows the sheet cannot be driven from XCUITest, `docs/testing.md` documents a one-time manual grant per simulator (run the app once with `-FutbolRequestHealthAuth` and accept), and the scripts check the status as above and fail with the same message when it is missing.

### Simulated sensors and what they prove

- Wear: Health Services synthetic data on a Wear OS 4+ emulator produces HR, location, speed, distance and calories during an exercise; the sensor panel switches capability sets (for example no GPS) and values. Instrumented test `SyntheticExerciseTest` starts a real Match, waits 30 s and checks that the Data Pages show non-"--" values, then removes HR capability and checks "--". Hardware button: `adb shell input keyevent KEYCODE_STEM_1`.
- Apple: the route GPX plays through Core Location; the workout builder in the simulator provides HR and energy samples (confirmed or ruled out by S6; the test asserts only the types S6 confirmed).
- Both: deterministic Core tests use fakes; emulator and simulator tests check wiring, not rules.

### Sync end to end

Before each phase sign-off: Wear emulator paired with a Google Play phone emulator through Android Studio's pairing assistant (one-time manual setup, documented in `docs/testing.md`), save a demo Match, check the companion list, the Health Connect record and the outbox deletion; then turn the phone emulator off, save another, turn it on and check delivery. Apple: paired watch and iPhone simulators (`xcrun simctl pair`), same steps with `transferFile`.

### Real-watch checklist (for later, Requirement 13.8)

Real GPS track and distance on a pitch; sweat, wet-screen and palm touches with and without the Lock; Hardware_Primary_Action (stem button, Double Tap) during play; haptic strength of each cue with the watch on the wrist; Always On and wrist-down alerts at 45:00; battery over a 2 × 45 match with extra time; the app surviving a 15-minute Halftime with no input; Health Connect and Health/Fitness display of a real Match; recovery after force-stopping the app mid-Match; the time to recover after the system kills the app mid-Match (Wear `START_STICKY` restart, watchOS workout recovery) and whether the end-of-half alert still fires on time; the Ongoing Activity chip and returning to the app from the watch face.

## Build split and automation

| Task | Build_Host (Linux) | Mac |
|---|---|---|
| Garmin build, tests, tour shots | yes (as today) | simulator via `mac-sim.sh` (as today) |
| Vector validation and generation | yes | — |
| Android_Core tests | yes | optional |
| Wear and phone APKs, JVM tests, lint, Roborazzi | yes | optional |
| Android emulator tests (Wear, phone, paired E2E) | no (no KVM) | yes |
| Apple_Core tests | yes (`swift` Docker image) | yes |
| XcodeGen, watchOS/iOS builds, XCTest, XCUITest, simulator E2E | no | yes |

**Mailbox actions.** The Mac's `mac-sim.sh --watch` gains fixed words: `android-emu-test`, `apple-core-test`, `watch-test`, `watch-ui-test`, `ios-test`. Each first rsyncs the Build_Host tree into `~/futbol-src` on the Mac over the existing ssh connection (the file list and limits in Trust below), then runs the matching `scripts/android.sh` or `scripts/apple.sh` command there, and uploads `results/<id>.txt` (pass/fail summary), the log and screenshots to `~/futbol-sim/results/<id>/` on the Build_Host. `scripts/sim-request.sh` accepts the new words, with a default timeout of 1800 s for them. Any other word is still rejected with `error: unknown action`.

**Trust.** Today every Mailbox word runs fixed logic inside the Mac's own copy of `mac-sim.sh`. The new words run `scripts/android.sh`, `scripts/apple.sh`, Gradle and Xcode build phases taken from the Build_Host tree, so anyone who can write to that tree can run code on the Mac under the user's account. This widens the trust the Mac places in the Build_Host, and the user turns it on knowingly:

- The new words are accepted only when the user starts `mac-sim.sh --watch --allow-build-actions`. Without the flag they are rejected with `error: build actions not enabled`, and the existing Garmin words work as today.
- The sync copies only the output of `git ls-files --cached --others --exclude-standard` (tracked files plus untracked files that are not ignored, so a new file not yet `git add`ed still reaches the Mac) plus the two git-ignored generated sets, `garmin/test/Vec*Test.mc` (or `test/Vec*Test.mc` under decision 2 B) and `shared/fixtures/match-record/generated/*.json`, from the Build_Host into `~/futbol-src`. `rsync --delete` has no effect with `--files-from`, so the list is turned into include rules that make it authoritative, and files deleted or renamed on the Build_Host are removed on the Mac:

  ```sh
  # Build_Host side: write the list as rsync include rules
  { git ls-files --cached --others --exclude-standard; ls garmin/test/Vec*Test.mc shared/fixtures/match-record/generated/*.json 2>/dev/null; } \
    | sed 's|^|+ /|' > "$rules"
  printf '%s\n' '+ */' '- *' >> "$rules"
  # Mac side (rules file copied first):
  rsync -a --delete --delete-excluded --prune-empty-dirs --filter=". $rules" "$DEVDESK:$REMOTE_DIR/" ~/futbol-src/
  ```

  `--delete-excluded` removes every file in `~/futbol-src` that is not in the list; deletion stays confined to `~/futbol-src` because it is the only destination. Under decision 2 B the Garmin glob is `test/Vec*Test.mc`. The generated globs may match nothing; the cross-core test then fails with its own message (task 7.7).
- The actions need no credentials, no keychain items and no signing identity beyond the free local development signing Xcode uses for simulators; they are run by the user's normal account, never with `sudo`.
- `docs/testing.md` states this trust model next to the flag.

**CI (optional, task 10.1).** `.github/workflows/ci.yml`: on push, an `ubuntu-latest` job runs vector validation, the Android_Core tests, Android JVM and Roborazzi tests, lint, the merged-manifest `INTERNET` check and `swift test` in the Swift container. A `workflow_dispatch` `macos-latest` job runs the Apple builds and simulator tests. Garmin tests stay local (the Connect IQ SDK download needs a Garmin account). macOS minutes on private repositories count at a multiplier against the plan's allowance; check current GitHub pricing before enabling the macOS job.

## Spikes (phase 0)

Each spike has a pass condition; a failed spike updates this design before its phase starts.

| Spike | Checks | Pass | Fallback |
|---|---|---|---|
| S1 Mac toolchain | Xcode version, watchOS and iOS simulators, XcodeGen; a minimal watch app with the HealthKit entitlement builds and runs in the simulator without a paid developer account | App runs and HealthKit authorization sheet appears | Note the account requirement; simulator-only testing still possible |
| S2 Swift on Linux | Official `swift` image with the Mac's Swift version builds and tests a Foundation-only package with JSON decoding on the Build_Host | `swift test` passes in Docker | Apple_Core tests run on the Mac only |
| S3 Android on Linux | Record the Build_Host glibc (`ldd --version`, 2.26 today); command-line SDK (`aapt2`, `d8`), Gradle build of an empty Wear app and one Robolectric + Roborazzi test (native graphics) run natively on the Build_Host | Build and test pass natively | First: `tools/android-docker/` (Ubuntu 22.04, JDK 17, command-line SDK) wraps every Build_Host command of `scripts/android.sh`, as `tools/sim-docker` does for Garmin. Last resort: screenshots and builds move to the Mac |
| S4 Wear emulator | Wear OS 5 arm64 image on the Mac; `SOCCER` exercise with synthetic data delivers HR, location, speed, distance, calories within 30 s; `KEYCODE_STEM_1` reaches the activity; `HealthConnectClient.getSdkStatus()` on the watch; record whether `adb root` works on the image; kill the process mid-exercise with `adb root` + `kill -9`, or with `adb shell am crash io.github.rrivaden.futbol` if root is unavailable (task 5.12 uses the method recorded here), and record whether the `START_STICKY` restart's `startForeground(health)` succeeds or throws `ForegroundServiceStartNotAllowedException` | All five data types and the key arrive; the permission each data type needs is recorded (input to `DataTypes.forConfig`); the restart outcome is recorded | Missing types are computed in the adapter (distance and speed from location); if the restart's `startForeground` throws, Requirement 4.10 uses the notification path only ("Restart after process death (Wear OS)") |
| S5 Data Layer | Paired Wear + phone emulators, both APKs with `applicationId` `io.github.rrivaden.futbol` and signed with `android/debug.keystore`, the watch APK built on the Build_Host and the phone APK on the Mac; a 500 KB asset data item reaches a phone listener service while the phone app is not running; the ack message returns; `futbol_phone` capability is reported reachable | Delivered and acked | `ChannelClient` with the companion opened manually |
| S6 watchOS workout | `.soccer` session in the watch simulator; which builder types arrive; GPX route plays; the 1 Hz timer and haptics keep working with the simulator in Always On; with the session paused (as in the Summary and Save menu), Always On for 2 minutes keeps the 1 Hz timer running and the app is not suspended; `finishWorkout` result is queryable; `recoverActiveWorkoutSession` after killing the app; `HealthAuthSetupTest` accepts the HealthKit sheet; Double Tap fires a zero-opacity `.handGestureShortcut(.primaryAction)` button; HR samples arrive after `prepare()` and before `startActivity`; whether basal energy samples arrive | Workout saved and queryable, timer keeps running, HealthKit authorization granted by the setup test and still granted on a second run without simulator erase | Demo-mode metrics for UI tests; distance from route; if a paused session lets the app be suspended, keep the session running through the Summary and Save menu and pause it only at the start of `finalize()` (`timerTimeMs` is then diagnostic only, as stated in Ports); manual one-time HealthKit grant (see "HealthKit authorization in tests"); no Double Tap (F6/F18 rows updated); HR status `--` until kickoff; active kcal only |
| S7 WatchConnectivity | Paired simulators; `transferFile` watch → phone and `transferUserInfo` back | Both delivered | `sendMessage` while both apps are open, for tests only |
| S8 Health Connect | Phone emulator API 34+: `pm grant` of health permissions, insert a session with laps and route, read back by client record id, upsert; record whether reading back needs `READ_EXERCISE`, `READ_EXERCISE_ROUTE` and `READ_HEART_RATE` declared (if so, in a debug-only manifest for task 6.6) | Read back equals written, no duplicate | Manual permission grant in the test setup |
| S9 Vector generator | One handwritten vector → generated Monkey C test passes in `run-tests-batched` within the globals limit | Pass | Vectors for Garmin run as table tests only |

## Correctness Properties

New properties, implemented in both the Android_Core and the Apple_Core with a seeded generator and at least 100 iterations. The Garmin properties (Shootout, Periods, InputPolicy, Settings, Format, Units, PeriodStats, MatchController laps, end paths, Break invariants, Playing Time equivalence) are ported with their existing numbering in comments.

1. **Vectors pass**: every Behaviour_Vector targeting the Core gives its expected values. *Validates: Requirements 2.4, 11.4.*
2. **Journal round-trip**: for random intent sequences, `restore(journal)` gives the same state, Period, clock, Playing and Sideline time, score, Shootout and closed `PeriodStats` as the live controller. *Validates: Requirement 4.8.*
3. **Match_Record round-trip and validity**: for random finished Matches, the built record passes the validator and `decode(encode(r)) == r`; every shared valid fixture decodes, every invalid fixture is rejected with the fixture's stated rule. *Validates: Requirements 9.1, 9.6.*
4. **Settings round-trip with Max HR**: all keys including `maxHr` round-trip; invalid stored values load defaults. *Validates: Requirements 6.3, 6.6.*
5. **Zones from Max HR**: for every m in 100..230, `fromMaxHr(m)` equals `[(50m+50)/100, (60m+50)/100, (70m+50)/100, (80m+50)/100, (90m+50)/100, m]` (integer division, so round-half-up), the bounds are strictly ascending, and `zoneFor(hr)` on them is non-decreasing in `hr`, gives no zone below the first bound and zone 5 above m, as the Garmin `zoneFor`. The `hrZones` table vector pins m = 100 → `[50, 60, 70, 80, 90, 100]`, m = 185 → `[93, 111, 130, 148, 167, 185]`, m = 230 → `[115, 138, 161, 184, 207, 230]`. *Validates: Requirement 6.3.*
6. **Recorder lost**: from any in-Match state, `onRecorderLost()` reaches Summary with `LOST`, freezes Elapsed, and the Save menu offers no Resume. *Validates: Requirement 4.9.*
7. **Overlay events once**: each end-of-half alert and each change to a Decided Shootout produces exactly one banner event. *Validates: Requirement 2.1 (F5, F16).*
8. **Text parity**: every id in Strings_Table list (a) has the text of the same id in `strings.xml`, no id of list (b) is defined in `Strings`, every id of list (c) has its table text, and every `strings.xml` id is in list (a) or (b). *Validates: Requirements 2.5, 11.7.*

## Risks

- **Three Cores drift.** Mitigated by vectors run on every build of every Core, the parity checklist, and the rule that a behaviour change lands first as a vector against the Garmin core.
- **Simulators do not behave like watches** (sensor data, background scheduling, haptics). Mitigated by spikes, by keeping rules in fakes-tested Cores, and by the real-watch checklist.
- **Paired-emulator setup is manual and fragile** (Play image, Google sign-in, pairing assistant). Mitigated by adapter tests with fakes on every run; E2E only at phase sign-off.
- **Wear OS may refuse a foreground restart after process death.** If spike S4 shows `startForeground` throws on a `START_STICKY` restart, the end-of-half alert is missed after the system kills the app until the user opens it from the "Match recovered" notification. The same path applies when the user granted only location (no foreground type is left for a background restart). If `POST_NOTIFICATIONS` is also denied, the notification is not shown and the user has no cue until they open the app. Mitigated by the Match_Journal (no Match data is lost) and by the real-watch checklist measuring how often this happens.
- **Health Connect background writes may be refused.** Mitigated by writing pending records when the companion is in the foreground.
- **Platform API changes** (Wear OS 6 permissions, watchOS releases). Mitigated by pinned versions and minimum OS levels.

## Backlog (not in this phase)

Settings editing from the phone; a live match view on the phone; heat map and sprint estimates in the companions; import of Garmin FIT files into the companions; tiles and complications; Apple Watch Ultra Action button through App Intents; localization; store publishing; generating the three string tables from one source.

## Traceability

| Requirement | Design sections |
|---|---|
| 1 | Decision 1, Repository layout, Core modules |
| 2 | Parity Matrix, Strings, Presenters, Health store mapping |
| 3 | Strings (Action_Bar labels), Input on Wear OS, Input on watchOS, Parity F6, F18, F19 |
| 4 | Match_Journal and recovery, Restart after process death (Wear OS), Threading and the tick, Wear and watchOS components |
| 5 | Parity F5, F7, F17, F18 and adaptations, components `Haptics`, `WatchHaptics` |
| 6 | Settings keys, Parity F10, F22, G1 |
| 7 | Wear OS app (Permissions, foreground-service type and data types; Start gate), Android_Companion, Android identity, signing and sync retry, Health store mapping |
| 8 | watchOS app, Start gate, Health store mapping |
| 9 | Match_Record, Decision 3 sync, Android identity, signing and sync retry, Validation rules |
| 10 | Decision 3, Android_Companion, iOS_Companion |
| 11 | Decision 2, Strings, Behaviour_Vector format, Generated Monkey C tests |
| 12 | Decision 2 option A |
| 13 | Testing Strategy (including HealthKit authorization in tests), Spikes |
| 14 | Technology stack, Build split and automation (Trust), Spike S3 |
| 15 | Permissions, Invariants, Error Handling (logging) |
| 16 | Threading and the tick, Validation rules |
| 17 | Decisions, Spikes |

## Responses to the design review

The first draft's review (verdict CHANGES_REQUESTED) is answered below by finding number.

- **1 (HIGH), skipped as incorrect.** Decision 1 was taken by the user ("Lets go with the native app approach", after asking about the benefit of native apps). It stays recorded as a user decision with a short note on the rejected shared core, and Kotlin Multiplatform stays out of scope. Decision 2 is framed on that outcome.
- **2** Added the "Strings" section with lists (a), (b) and (c) and the Action_Bar labels per state; Requirements 2.5, 3.1, 11.7 and Property 8 refer to it.
- **3** Ports defines `elapsedTimeMs` as now − first `start()` with pauses included, `timerTimeMs` from the platform active duration; `summary-elapsed.json` vector and adapter tests; Parity F20 and both metrics adapters state it.
- **4** Added "Permissions, foreground-service type and data types (Wear OS)" with `ServiceTypes.forGranted` and `DataTypes.forConfig`, the "Permissions needed" path (Requirement 7.9), error rows, an invariant, and JVM tests per permission combination.
- **5** Added "Android identity, signing and sync retry": shared `applicationId`, committed debug keystore, `futbol_phone` capability, re-send triggers with `setUrgent()` and `sentAtMs`; Requirements 9.2 and 9.4; S5 checks cross-machine signing.
- **6** Added "HealthKit authorization in tests" (`HealthAuthSetupTest` run first, location grant with `simctl privacy`, manual fallback); S6 pass condition and Requirement 13.6.
- **7** Route items gain a fifth element `speedMps` (or null) with its source per platform; validator, sample log and `SpeedRecord` mapping updated.
- **8** Health store mapping split into lap fields (0, 1, 10, 11 → `.segment` event metadata; Health Connect `notes` lines) and session fields (2–9, 12, 13 → workout metadata) with field ids; Requirement 8.3.
- **9** Requirement 6.3 and Property 5 give the six bounds with integer round-half-up and vectors for 100, 185 and 230.
- **10** Requirement 4.1/4.2 and `MatchService`/`HKRecorder` keep the foreground service and the workout session until Save or Discard completes.
- **11** Requirement 4.9 and the Error Handling rows: Summary with LOST, Save and Discard offered, nothing written until the user chooses; killed in that state → recovery with end reason LOST.
- **12** Requirement 6.2 separates Wear ("Not saved" on `commit()` false) from watchOS (no toast); F22 adaptation and the Settings write error row agree.
- **13** Generated tests are flat files `Vec<Name>Test.mc` in the Garmin test directory, git-ignored, so the batch planner needs no change (option b).
- **14** Added "Trust" under Build split: `--allow-build-actions`, `git ls-files` sync confined to `~/futbol-src`, no credentials, normal account; Requirement 14.3.
- **15** S3 records glibc and runs Roborazzi natively, with `tools/android-docker/` as the first fallback and the Mac last; Requirement 14.1 and the technology stack.
- **16** Unlock cue added to Requirements 5.1/5.2, F18 and `Haptics`; the F5 tone adaptation is stated with its reason (Requirement 5.3).
- **17** Vector example title ends at End shootout and the example notes that steps are abridged and why `final` is `SAVE_MENU`.
- **18** Requirement 3.5 and both input sections call 0.8 s a new-platform value.
- **19** Layout shows `developer_key.*` at the root and `bin/` separately.
- **20** Requirement 12.1, decision 2 option A and task 1.2 put the moves and the `GARMIN_DIR` edits in one commit.
- **21** Requirement 15.2 names the HealthKit entitlement and the `workout-processing` Info.plist background mode.
- **22** S6 checks Double Tap on a zero-opacity button and HR samples before `startActivity`, with fallbacks.
- **23** F28 reads "forced to 2 at app start, as `FutbolApp.onStart`".
- **24** F9 adaptation: watchOS shows active kcal unless S6 confirms basal energy samples.
- **25** The spec folder is committed on `main` after the revised spec is approved (a later step; `.agents/` is not committed).

## Responses to the revision review

The revision review (verdict CHANGES_REQUESTED, 3 MEDIUM, 3 NIT) is answered below by finding number.

- **1** Added "Start gate (both watch apps)": a platform `StartGate.check()` returning `PERMISSIONS`, `HEALTH_ACCESS` or `OTHER_WORKOUT`, awaited by the UI on the PreMatch Primary_Action before `onButton`; a block shows its own toast and the Core is not called. `HsRecorder.create` and `HKRecorder.create` are synchronous and return false only on an API error, which keeps the Garmin "Can't start" path. Error rows, Requirements 7.10 and 7.11, `StartGate` component rows and tasks 5.3, 5.12 and 8.3 updated, with tests per block.
- **2** Added "Restart after process death (Wear OS)": `START_STICKY` while a Match is in progress, recovery on a null-intent restart with `startForeground` minus the location type, a "Match recovered" notification and stop if `startForeground` throws, full types when the activity starts the service. Requirement 4.10, an error row, task 5.12 (`am kill` and `am force-stop` + reopen) and the real-watch checklist updated.
- **3** "Trust" and task 3.4 now sync `git ls-files --cached --others --exclude-standard` plus `Vec*Test.mc` and `shared/fixtures/match-record/generated/*.json`; task 7.7 fails with "run scripts/android.sh core-test first" when the generated directory is empty.
- **4** Requirement 4.6 reads "with the end reason STOPPED, or LOST if the Match_Journal holds a `recorderLost` entry".
- **5** "Input on Wear OS" uses one custom `awaitEachGesture` detector with `withTimeoutOrNull(800)` for hold and touch-slop taps.
- **6** S6 (design and task 0.6) checks a paused session in Always On for 2 minutes; the fallback keeps the session running in the Summary and pauses it in `finalize()`, also noted under `HKRecorder.stop()`.
- **Unverified note on Health Connect reads** S8 now records whether the companion's read-back test needs `READ_*` permissions in a debug-only manifest.

## Responses to revision review 2
Revision review 2 (verdict CHANGES_REQUESTED, 4 MEDIUM, 3 NIT) is answered below by finding number.
- **1** `MatchService.onStartCommand` always returns `START_STICKY`; a null-intent restart with no Match_Journal logs I and calls `stopSelf()`. Task 5.9 adds a JVM/Robolectric test that the value returned before kickoff is `START_STICKY`.
- **2** The restart test kills the process with `adb root` + `kill -9 <pid>` (or `am crash`), asserts a new PID and the I-level "restarted by system" line, and only then checks the tick and the alert. S4 (design and task 0.4) records whether `startForeground(health)` succeeds on a sticky restart; the fallback rewrites Requirement 4.10's first sentence to the notification path, adds the missed alert to Risks and limits task 5.12 to the notification path.
- **3** The hold detector records cancellation separately from the timeout; task 5.5 adds Compose UI JVM tests for a page drag (neither callback), an 850 ms press (hold) and a 100 ms press (tap).
- **4** "Trust" and task 3.4 turn the file list into rsync include rules and run `rsync -a --delete --delete-excluded --prune-empty-dirs --filter='. rules'`; task 3.4 checks that a file deleted on the Build_Host disappears from `~/futbol-src`.
- **5** `HsRecorder.create` returns false and logs W when the gate had no capabilities; only an empty set with capabilities present is a defect logged E.
- **6** `HKRecorder`: under the S6 fallback a later `start()` does not call `resume()` and only resets the adapter's paused flag.
- **7** Task 0.8 records whether the read-back needs `READ_EXERCISE`, `READ_EXERCISE_ROUTE` and `READ_HEART_RATE` declared, and if so task 6.6 uses a debug-only manifest.
## Responses to revision review 3
Revision review 3 (verdict CHANGES_REQUESTED, 1 MEDIUM, 3 NIT) is answered below by finding number.
- **1** "System restart": an empty reduced type set skips `startForeground` and takes the notification path; the catch is widened to `ServiceStartNotAllowedException` or `SecurityException` in the bullet and the error row. Task 5.9 adds the location-only restart case.
- **2** S4 (design row and task 0.4) records whether `adb root` works, else kills with `am crash`; the Tests bullet and task 5.12 use the method S4 recorded; the unverified `adb root` claim is dropped.
- **3** The Start gate Result bullet and task 5.3 say `create()` returns false on an API error or (Wear) when the gate had no capabilities.
- **4** Without `POST_NOTIFICATIONS` the notification is not shown; the service logs W "recovery waits for app start" and stops. Added to the bullet, the error row, Permissions (Wear OS) and Risks.
