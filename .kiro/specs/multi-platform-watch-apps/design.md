# Multi-Platform Watch Apps Design

## Overview

This phase adds a Wear OS app and a watchOS app with the Garmin App's full feature set, each saving the Match as a soccer workout in its platform health store, plus Android and iOS phone companions. The user chose two fully native app families (decision 1). The Android family (Wear_App and Android_Companion) is Kotlin and shares one pure Kotlin library, the Android_Core. The Apple family (Watch_App and iOS_Companion) is Swift and shares one Foundation-only Swift package, the Apple_Core. No source crosses the Android, Apple and Garmin boundaries.

Each new Core is a port of the Garmin core (`source/core`), which stays the Reference_Core: its current behaviour defines what "same functionality" means. The three Cores are kept in step by **Behaviour_Vectors**: JSON files in `shared/vectors/` that script a Match (settings, timed intents, metrics) and state the expected read-model values. Each vector is first run against the Garmin core through generated Monkey C tests, then the Kotlin and Swift test suites read the same files and must pass them. The vectors, the Match_Record schema, the fixtures, the Strings_Table and the specs are what the monorepo shares.

Platform code is thin and native: Compose for Wear OS with Health Services on the watch and Health Connect on the phone; SwiftUI with HealthKit, Core Location and WatchConnectivity on Apple. Testing needs no watch: Core tests and Android JVM tests (including screenshots) run on the Linux Build_Host (natively, or in Docker where glibc 2.26 is too old), the Apple_Core also tests on Linux in a Swift Docker image, and emulator/simulator tests (synthetic Health Services data, simulated routes, real Health Connect and HealthKit writes read back) run on the Mac, driven from the Build_Host through the existing Mailbox.

The design does not change the Garmin App's behaviour. The user has taken decisions 2 and 3 (recorded 2026-12-06, Requirement 17.4): the Garmin App moves into `garmin/` (decision 2 A), and both companions get the extended scope (decision 3 C): Match_Record sync with Data Layer and WatchConnectivity file transfer, history and detail, Health Connect on Android, plus settings editing pushed to the watch, a live match view, a heat map and Garmin FIT import ("Companion extensions (decision 3 C)").

### Research notes

Checked on the vendors' documentation while writing (November 2026), and repeated in the phase 0 spikes where the design depends on them (the spikes record the actual versions, since some of these could not be checked offline):

- Kotlin 2.4 is the current stable line. Its watchOS targets are tier 2 (`watchosArm64`, `watchosSimulatorArm64`) or tier 3 (`watchosDeviceArm64`) and build only on a macOS host. This informed the note on the rejected shared core.
- Health Services on Wear OS 4 (API 33) and later integrates emulator synthetic data with the exercise lifecycle (no adb commands), and Android Studio has a Wear Health Services sensor panel. The extended emulator controls (GPS playback) are not compatible with Health Services data generation on Wear OS 4 and later. Health Services recommends a foreground service plus the Ongoing Activity API for the whole exercise.
- On API 34 and later, `startForeground` with type `health` requires a granted `ACTIVITY_RECOGNITION`, `BODY_SENSORS` or `HIGH_SAMPLING_RATE_SENSORS` permission (on API 36, a health permission such as `READ_HEART_RATE`), and type `location` requires a granted location permission; otherwise it throws `SecurityException`. Health Services also rejects `ExerciseConfig` data types whose permission is missing.
- Health Connect is documented for Android phones (built in from Android 14, an app on Android 13 and lower, SDK 28 and later); its client is `androidx.health.connect:connect-client` and needs `compileSdk 36` or later; the project compiles against API 37.1 for all modules (spike S3, "Technology stack"). No Wear OS integration is documented, so the design writes to Health Connect from the phone. S4 found no Health Connect on the Wear emulator (`getSdkStatus()` = `SDK_UNAVAILABLE`), so the Wear_App has no direct Health Connect write path and Health Connect is written only by the Android_Companion (Requirement 7.8).
- The Wear OS Data Layer connects only apps with the same `applicationId` signed with the same certificate.
- The Build_Host has no `/dev/kvm`, so no Android emulator can run on it with acceleration. It runs glibc 2.26 (`ldd --version`), which made the Garmin native tools unusable there and is why `tools/sim-docker` exists; spike S3 checks the Android SDK tools and Robolectric native graphics against it.
- `xcrun simctl privacy` has no HealthKit service, so HealthKit authorization in simulator tests is accepted through the UI (see "HealthKit authorization in tests").

## Decisions

All three decisions are taken by the user. Decisions 2 and 3 were analyzed as open decisions with a recommendation each (Requirement 17.2); the user chose decision 2 = **A** and decision 3 = **C**, as recorded in `requirements.md` "Decisions taken by the user", and the choices were confirmed at the phase 0 checkpoint on 2026-12-06 (Requirement 17.4). The options and the recommendations stay below as the record.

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

### Decision 2 (user decision): A, move the Garmin App into `garmin/`

Recorded 2026-12-06: the user chose option A below. Phase 1 runs, generated Monkey C vector tests go to `garmin/test/`, and Requirement 12 applies in full. The analysis that preceded the choice follows.

#### What the Garmin App shares, and whether to reorganize it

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

Recommendation (before the choice): **A**, because the cost is one low-risk, reversible commit and the repository becomes self-explanatory. The user chose **A**. Tasks affected: phase 1 runs; generated Monkey C vector tests go to `garmin/test/` (see "Generated Monkey C tests"). The option B paths that remain elsewhere in this design are kept as the record only.

### Decision 3 (user decision): C, extended companions

Recorded 2026-12-06: the user chose option C below, with two sub-choices: the Heat_Map is drawn on the phone after the watch has synced the Match, on a plain pitch outline with no map tiles (the apps stay offline, Requirement 15); and the live match view gets a Live_Status about every 10 s while it is open on the phone, plus an immediate update at match events. C contains all of option A. Its extra features are designed in "Companion extensions (decision 3 C)". The analysis that preceded the choice follows.

#### Companion scope and watch-to-phone sync

Facts that drive the choice:

- HealthKit on Apple Watch syncs workouts to the iPhone by itself. The Apple health requirement is met without an iOS_Companion.
- Health Connect is a phone platform. The Wear_App can record a Health Services exercise, but only an app on the phone can write it to Health Connect. So on Android, the companion is part of meeting the health store requirement. S4 found no Health Connect on the Wear emulator (`SDK_UNAVAILABLE`), so (Requirement 7.8) the Wear_App has no direct Health Connect write path, and Health Connect is written only by the Android_Companion. With option B, Android would have no Health Connect write at all (Requirement 7.6 not met).
- Neither platform shows the Futbol facts (Periods, Playing Time, Sideline time, score, Shootout) in its own health apps.

**Options:**

| | A. Minimal companions (recommended) | B. No companions | C. Extended companions |
|---|---|---|---|
| Android | Receive Match_Record, write Health Connect, history and detail | No Health Connect write (fails Requirement 7.6 unless S4 finds HC on the watch) | A + settings editing pushed to the watch, live match view, Garmin FIT import, heat map |
| iOS | Receive Match_Record, history and detail | Workout in Health/Fitness only; no Futbol facts on the phone | A + same extras as Android |
| Sync | Data Layer `DataClient` asset / WatchConnectivity `transferFile` | none | A + `MessageClient` / `sendMessage` streams for live view |
| Extra work | 2 small apps, ~5 screens each | none | roughly 3× A |
| Risk | paired-emulator and paired-simulator setup | — | live streaming during a match drains the watch battery; FIT import adds the Garmin FIT SDK to both phones |

Recommendation (before the choice): **A**, with C's extras in the backlog. The user chose **C**. The build order stays: the Android_Companion right after the Wear_App (it completes Android health parity) and the iOS_Companion last; each companion phase then adds C's extras in its own task group (tasks 6.20 to 6.35 and 9.20 to 9.34). The spikes support C: S5 showed the Data Layer delivers to a closed phone app, S7 showed `sendMessage` and `updateApplicationContext` both ways between running apps (with the simulator-only `wcd` shim for queued transfers).

**Sync mechanism per platform (for A and C):**

- **Wear OS → Android.** Chosen: `DataClient.putDataItem` at path `/futbol/match/<uuid>` with the Match_Record JSON as an `Asset`, plus `MessageClient` messages `/futbol/ack/<uuid>` and `/futbol/reject/<uuid>` back. Data items are persisted and delivered by Google Play services when the devices connect, even if neither app is running, and an asset carries records over the 100 KB data-item limit. Rejected: `MessageClient` alone (delivered only if connected now, no retry), `ChannelClient` (both apps must be running).
- **watchOS → iOS.** Chosen: `WCSession.transferFile` with metadata `["id": uuid, "schema": 1]`, plus `transferUserInfo(["ack": uuid])` or `["reject": uuid, "reason": text]` back. Both are queued by the system and delivered in the background across app launches. Rejected: `sendMessage` (only while reachable), `transferUserInfo` for the record itself (meant for small dictionaries), reading HealthKit on the phone (workout metadata holds only scalars, so per-Period stats would need many keys, and the iOS_Companion would need HealthKit read access). No whole record goes through `sendMessage`/`sendMessageData`: S7 showed a 512,000-byte `sendMessageData` fail with `WCErrorDomain` 7009 while 64 KB chunks worked. Every live message of option C stays under 64 KB (the Live_Status codec caps it at 4 KiB), so no chunking is needed.
- **Option C additions.** Settings_Push and the settings report use the persistent, latest-wins channels: Data Layer `DataClient` data items with `setUrgent()` on Android, `WCSession.updateApplicationContext` on Apple. The live match view uses the live channels while both apps are open: `MessageClient` on Android, `WCSession.sendMessageData` on Apple. Details in "Companion extensions (decision 3 C)".

Tasks affected: with C (chosen), every [D3-A] task stays (phases 6 and 9, and 3.2, 5.10, 5.11, 8.8, 8.9), and the [D3-C] task groups 6.20 to 6.35 and 9.20 to 9.34 are added. For the record: with B, phases 6 and 9 and the outbox and sync tasks 5.10, 5.11, 8.8 and 8.9 would have been dropped.

## Technology stack (locked once this design is approved)

| Area | Choice |
|---|---|
| Garmin App | Unchanged: Monkey C, Connect IQ SDK 9.3.0, `vivoactive3m`, Run No Evil tests in Docker |
| Android build | Gradle wrapper, Kotlin 2.4.x (exact patch pinned in `android/gradle/libs.versions.toml` in task 3.1), the current stable Android Gradle Plugin that supports it (S3 used Gradle 9.9.3 and AGP 9.5.3 with built-in Kotlin), JDK 21 (see the Java row), compileSdk 37.1 in every Android module: `compileSdk { version = release(37) { minorApiLevel = 1 } }`, because current AndroidX (Compose BOM 2026.11.01 / Compose 1.13.0, `androidx.core` 1.19.0, Wear Compose 1.7.2) fails `checkDebugAarMetadata` below 37.1 (spike S3). `minSdk` and `targetSdk` stay as in the Wear_App and Android_Companion rows |
| Java (Android build and tests) | JDK 21 (Amazon Corretto 21) for everything: the Gradle daemon, Kotlin `jvmToolchain(21)` in every module, the Robolectric and Roborazzi `Test` tasks (Robolectric 4.18 needs Java 21 for SDK 35+ sandboxes, spike S3) and the Android_Core JVM tests. Bytecode target stays Java 17 for every module that ends up in an APK, `:core` included: in `:wear` and `:phone` `android { compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 } }`, in `:core` `java { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }`, and in all three Kotlin `compilerOptions { jvmTarget = JvmTarget.JVM_17 }`, set explicitly because `jvmToolchain(21)` would otherwise default them to 21. Reason: Android's documented Java support ends at Java 17 (API 34) and the apps run on API 29 (phone) and 33 (Wear), so a 21 target gains nothing in Kotlin code and leaves D8 and desugaring to handle class files that newer Android releases do not document ([Java versions in Android builds](https://developer.android.com/build/jdks)). On the Build_Host the system Java is the headless Corretto 17 JRE without `javac`, so `scripts/android.sh` sets `JAVA_HOME` to the user-home Corretto 21 JDK under `~/.local/jdk/` (installed by spike S3) and sets `org.gradle.java.installations.auto-download=false`. On the Mac, Corretto 21: `scripts/android.sh` sets `JAVA_HOME=$(/usr/libexec/java_home -v 21)` and never uses Android Studio's bundled JBR (version 25 since late 2026; S4's first run found no JDK 21, request `20261203-185143-7252eaad`; S5 built the phone APK with Corretto 21 from `java_home -v 21`). If no JDK 21 is found, the action ends with `needs-user: brew install --cask corretto@21`. Java 25 is the newest LTS; the user chose 21 |
| Android SDK packages | `platform-tools`, `platforms;android-37.1` (the API 37.1 platform; S3 also installed `android-36` and `android-37.0`, which the build does not need), the `build-tools` version AGP requests (36.1.0 in S3), `cmdline-tools;latest`; on the Mac also `emulator`, the Wear OS 7 (API 37) arm64 image used by S4 (`system-images;android-37.0;android-wear-signed;arm64-v8a`) and the API 34 Google Play phone image of S5 and S8 |
| Android_Core | `kotlin("jvm")` library, `kotlinx-serialization-json` only; tests `kotlin.test` on JUnit 5 |
| Wear_App | `minSdk 33` (Wear OS 4), `targetSdk 36`; Compose for Wear OS Material 3; `androidx.health:health-services-client`; `androidx.wear:wear-ongoing`; `androidx.wear:wear` (ambient); `play-services-wearable`; `kotlinx-coroutines-android` in adapters only |
| Android_Companion | `minSdk 29`, `targetSdk 36`; Compose Material 3; `androidx.health.connect:connect-client` (latest stable at task time); `play-services-wearable`; Garmin FIT Java SDK `com.garmin:fit` (Maven Central, pinned at task time) for FIT_Import, in `:phone` only, never in `:core` or `:wear` |
| Android tests | JUnit 4 + Robolectric + Roborazzi (JVM, screenshots) on the Build_Host; AndroidX Test + Compose UI test on emulators on the Mac |
| Android on the Build_Host | Native Android command-line SDK if spike S3 passes on glibc 2.26 (it passed natively, so this is the path taken); otherwise every `scripts/android.sh` Build_Host command runs inside `tools/android-docker/` (Ubuntu 22.04, JDK 21, command-line SDK), the same pattern as `tools/sim-docker` for Garmin |
| Apple build | Xcode on the Mac (version recorded by spike S1), Swift 6 language mode, XcodeGen (`apple/project.yml`); deployment targets watchOS 10, iOS 17 |
| Apple_Core | SwiftPM package, `swift-tools-version: 6.0`, Foundation only; XCTest |
| Apple apps | SwiftUI, HealthKit, Core Location, WatchKit (haptics, `WKApplicationDelegate`), WatchConnectivity; the iOS_Companion target only also links the Garmin FIT Swift SDK (`FITSwiftSDK` from `github.com/garmin/fit-swift-sdk`, macOS 12 / iOS 14 and later, pinned in `project.yml` and `Package.resolved`) for FIT_Import; never `FutbolCore` or the Watch_App ([FIT SDK downloads](https://developer.garmin.com/fit/get-the-sdk/)) |
| Apple tests | XCTest on macOS and in the official `swift` Docker image (same Swift version as the Mac's Xcode) on the Build_Host; XCTest and XCUITest on simulators |
| Shared tools | Node.js 18+ (already used) for the Vector_Generator, with `ajv` pinned for JSON Schema validation |
| CI (optional) | GitHub Actions: `ubuntu-latest` job, manually triggered `macos-latest` job |

Exact versions of every library are pinned in the version catalog (Android) and `Package.resolved` / `project.yml` (Apple) when each module is created; upgrades are separate tasks.

## Repository layout

Decision 2 = A (user decision): the Garmin App lives in `garmin/`.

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
│   ├── FutbolWatchTests/  FutbolWatchUITests/  FutbolPhoneTests/  FutbolPhoneUITests/
│   └── tools/wcd-shim/           simulator-only WatchConnectivity shim (moved from spikes/s7-watchconnectivity/SimFix/), never linked into an app
├── shared/
│   ├── vectors/                  *.json, vector.schema.json, README.md
│   ├── schema/                   match-record.schema.json
│   ├── fixtures/
│   │   ├── match-record/         valid-*.json, invalid-*.json
│   │   ├── routes/pitch-loop.gpx 105 × 68 m pitch loop, 1 Hz, about 4 m/s
│   │   ├── hr/match-hr.csv       HR trace for fakes and demo mode
│   │   └── fit/                  Garmin_App FIT files (*.fit) with expected Match_Records (*.expected.json), FIT_Import
│   │                             (decision 3 C); plus the non-Futbol, corrupt and truncated cases
│   └── parity.md                 F1..F28 × platform checklist with test references
├── spikes/                       phase 0 throwaway projects, one per Mac spike (s1-watch/, s8-health-connect/, ...), each with run-<sN>.sh
├── tools/  fit-check/  match-report/  sim-docker/  vectorgen/  fit-fixtures/ (Node, `@garmin/fitsdk`: builds the non-Futbol FIT fixtures)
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
    WAD <-->|DataClient settings, MessageClient live| PSYNC[Phone settings and live clients]
    PUI[Phone UI: Compose] --> AC
    PUI --> PSYNC
    PUI -->|system file picker| FIT[FIT_Import: FIT Java SDK]
    FIT --> AC
    PL --> AC
    PL --> HC[(Health Connect)]
  end
  subgraph APL["Apple family (Swift)"]
    SUI[Watch UI: SwiftUI] --> HOST[MatchHost: main actor]
    HOST --> XC[(Apple_Core)]
    HOST --> SAD[Adapters: HealthKit, Core Location, haptics, defaults, journal, samples, outbox]
    SAD --> HK[(HealthKit)]
    SAD -->|transferFile| IOS[iOS companion]
    SAD <-->|applicationContext settings, sendMessageData live| IOS
    IOS --> XC
    IUI[FIT_Import: Files app picker, FIT Swift SDK] --> IOS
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
| — | `settings/SettingsPush.kt`, `live/` (`LiveStatus`, `LiveStatusBuilder`, `LiveScheduler`, `LiveView`), `heat/HeatMap.kt`, `fit/` (`FitActivity`, `FitImportMapper`) | `Settings/SettingsPush.swift`, `Live/`, `Heat/HeatMap.swift`, `Fit/` | Decision 3 C (new): Settings_Push codec and merge, Live_Status, Heat_Map grid, FIT-to-Match_Record mapping. Pure code; the FIT SDKs and the transports stay in the apps |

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
KeyValueStore  get(key): Stored?; set(key, Stored): Boolean     Stored = Int | Long | Bool | Double | Text
JournalPort    append(entry): Boolean; readAll(): List<JournalEntry>?; clear()
Logger         e/w/i/d(tag, msg)
```

`RecorderPort.updateFacts` replaces the Garmin `setLapFields`, `refreshLive`, `setSessionFields` and `setKnockoutFields`. The Core calls it at the same moments (every tick while a Period runs, at each lap boundary, at kickoff, on goals, settings changes and Shootout end), so the facts at save equal the Garmin FIT field values. `MatchFacts` holds period, stoppage seconds, lap and total Playing Time and Sideline seconds, half length, number of periods, position, home and away score (or null), ET length and Shootout Score. `MatchFacts` carries the Garmin FIT values, because the Garmin-derived vectors that target `android` pin them (`etLen: 0` until Extra time is chosen, `penHome`/`penAway: 255` until a Shootout starts, as `MatchController._pushKnockoutFields` writes them), and the time facts saturate as `FitSchema.secU16` does. `etLen`, `penHome` and `penAway` are null only when the Session has no knockout fields (Knockout At Kickoff off); home and away score are null when the score fields are absent. `MatchRecordBuilder` maps `penHome`/`penAway` 255 to "no `shootout` object" and `etLen` 0 to "no Extra time".

**`elapsedTimeMs` and `timerTimeMs` on the new platforms.** On Garmin, `elapsedTimeMs` is `Activity.Info.elapsedTime` (`source/platform/ActivityMetrics.mc`): wall-clock time since the Session started, including time stopped in the Summary and Save menu. `MatchController.summaryElapsedMs()` and its frozen value read it. Health Services active duration and `HKLiveWorkoutBuilder.elapsedTime` exclude paused time, so neither adapter uses them for this field. Both metrics adapters set `elapsedTimeMs = TimeSource.nowMs() − startedAtMs`, where `startedAtMs` is the `TimeSource.nowMs()` value when the first `RecorderPort.start()` of the Match succeeds (`create()` and the first `start()` run in the same kickoff intent, and Garmin's elapsed time also counts from the Session start). The recorder adapter owns `startedAtMs` and hands it to the metrics adapter; it equals the `t` of the kickoff Match_Journal entry, so recovery restores it (the monotonic `TimeSource` survives process death). Before kickoff `elapsedTimeMs` is null. `timerTimeMs` comes from the platform active duration (Health Services `ExerciseUpdate.activeDurationCheckpoint`, `HKLiveWorkoutBuilder.elapsedTime`) and stays diagnostic only, as on Garmin. The vector `summary-elapsed.json` (Stop, 60 s in the Save menu, Resume, Stop again) supplies `elapsedTimeMs` in its metrics steps with this rule's values (wall-clock since kickoff, pauses included), as the Garmin fakes do, and pins `summaryElapsedMs` in all three Cores. The adapter side of the rule is tested with the same script in `HsMetricsTest` (JVM) and `HKMetricsTests` (XCTest): after the 60 s pause, `elapsedTimeMs` has grown by 60 s while `timerTimeMs` has not.

`KeyValueStore.Stored` keeps the Garmin rule that a stored value of the wrong type (for example `15.0` or `"15"` for `etLen`) loads as the default; vectors exercise it. `Stored.Long` exists because a stored 64-bit value must load as the default and never be truncated (`4294967326.toInt()` is 30, a valid Half Length); Android `SharedPreferences` can return it. `SettingsModel.set*`, `apply*` and `MatchController.apply*` take `Any?` and check the type (`is Int`), as the Garmin setters take `Object?`, because vectors pass `"30"`, `true`, `{ "float": 30.0 }`, `null` and values beyond 32 bits. A store that throws on read counts as absent; a failed write sets `lastWriteFailed`.

**Read model for the Match_Record builder.** The Core keeps what `MatchRecordBuilder` needs, so the builder never edits the controller: per Period the kickoff and end `nowMs`, the `nowMs` of the entry into Summary (the last one after a Resume), the settings snapshot and `epochMs` taken at the first kickoff, the Shootout Kicks in order, and `totals.elapsedMs` and `calories` from the last metrics read. The builder converts `epoch = kickoffEpochMs + (t − kickoffNowMs)`. The Core also defines the sample-log types `RoutePoint(epochMs, lat, lon, accuracyM, speedMps?)` and `HrSample(epochMs, bpm)`; `samples.bin` stays adapter code. The `MatchController` constructor takes every port above, including `JournalPort` and `Logger`, from the first version, so later tasks do not change it.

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
| `LiveStatus` (watch side, built by `LiveStatusBuilder`) | decision 3 C: the Live_Status values taken from the same read model and `DataPageModel` inputs as the watch screens (Requirement 19.7), see "Live match view" |
| `LiveViewModel` (companion side) | decision 3 C: Period label, Match Clock and Stoppage texts advanced locally, score, Playing Time, On pitch or Sideline, distance, HR, "--" for missing values, or "Watch not connected" |
| `HeatMapModel` | decision 3 C: pitch frame (size and rotation), grid size, cell counts and the normalised intensity per cell for the chosen selection, or the "No route" placeholder |

The Garmin labels in `Renderer` and the menu item rules in `MatchMenu.mc` are the reference for these presenters; presenter vectors (targets `android`, `apple`) pin their outputs.

### Match_Journal and recovery

Wear OS can kill a background process, and watchOS relaunches a workout app after a crash through `handleActiveWorkoutRecovery`. The Garmin App saves the Session in `onStop`; the new apps recover the Match instead (Requirement 4), because both platforms keep the workout running after the process dies. Exception (Wear OS 7, API 37, user decision 2026-12-12): after a system restart Health Services ends the exercise about 5.5 s later with `AUTO_END_PERMISSION_LOST`, so the recovered Match ends as LOST (Summary, `held` record, Save or Discard); see "API 37 crash restart" in "Restart after process death (Wear OS)".

- **Entries.** The Core emits one `JournalEntry` for every accepted intent and settings change: `{t, do, args, m}` where `t` is `TimeSource.nowMs()`, `do` and `args` use the Behaviour_Vector intent vocabulary, and `m` holds the metrics the Core read at that moment (distance, HR, speed) so replay rebuilds the on-pitch odometer. Ticks are not journaled. When a Period closes, the `endHalfConfirmed` entry also carries its `PeriodStats` and, in `stats.samples`, the Period's HR and speed accumulators (`hrSum`, `hrCount` and the raw sample `maxHr` and `maxSpeedMps`), so finished Periods are restored exactly and a Period reopened by Resume after recovery merges its earlier samples as the live Core does. `samples` is optional: a journal written without it still replays, and a Period reopened from it restarts HR and speed at the recovery. The first entry records the settings and `epochMs` at kickoff.
- **Storage.** One JSON line per entry, appended to `journal.jsonl` in app-private storage and synced to disk (`FileDescriptor.sync()`, `FileHandle.synchronize()`). A Match produces a few hundred entries at most.
- **Replay.** `MatchController.restore(entries, now)` resets the Core and feeds each entry through the same intent methods. Replay runs on inert `RecorderPort`, `GpsPort`, `AlertPort` and `JournalPort` implementations, so it never creates a second platform exercise, never vibrates and never appends to the journal again. Time and metrics come from a `SwitchableTimeSource` and a replay `MetricsPort` set from each entry; `MatchClock` and `PeriodStatsAccumulator` keep the `TimeSource` they were built with, so the controller switches the delegate to the live source at `now` instead of replacing the port. `MatchClock` accumulates `nowMs` deltas, not ticks, so the clock is exact. After the last entry `restore` reconciles the live adapters: no `create` or `start`, one `updateFacts` with the restored facts, and `gps.enable()` whenever a Match is in progress (kickoff taken, not yet saved or discarded, in any state including Summary and the Save menu) and GPS is not off for a Break, else `disable()`. This mirrors the live Core, where GPS is on from kickoff and goes off only for a Break; reconciling by "Period open" would leave a Match resumed from STOPPED or FINISHED without GPS. Three values depend on ticks, which are not journaled, and are rebuilt explicitly: `_alertFired` is re-derived as `clockMs() >= periodLengthMs()` (no second end-of-half alert after recovery), the closed `PeriodStats` of each Period and its HR and speed accumulators are set from the entries through a `PeriodStatsAccumulator` method that replaces the record (`restoreLastRecord(stats, samples)`), and the last metrics snapshot is set from the last entry's `m`. The open Period's HR average and maximum restart from the recovery time (documented loss; distance and times are exact).
- **Recovery without a platform workout.** `MatchController.endRecovered()` enters Summary from a restored state with end reason `STOPPED`, or `LOST` if the journal holds a `recorderLost` entry (Requirement 4.6). The adapter then builds the Match_Record from the journal and `samples.bin` (Wear: into the outbox as `held`). The adapter calls `endRecovered(clearJournal = false)`, writes the record, then clears the journal, so a kill in between replays the same journal and rewrites the same Match id (the Swift side does the same). On Wear the order is: query the current exercise (5 s timeout) and register its callback, then `restore()`, then `endRecovered()` if no owned exercise exists; the live adapters treat `enable()` and `updateFacts` as cache-only while no exercise is owned, so the route gate stays off. The one-shot “Match recovered” toast is a Wear-side counter event (the Core emits none).
- **Append failure.** On the first `JournalPort.append` that returns false the Core logs E once, calls `clear()` and stops appending until the next kickoff (a journal with a gap replays to a wrong state): recovery is disabled for this Match, the Match goes on.
- **`onRecorderLost()`.** Journaled as `recorderLost` with argument `elapsedMs`, the Elapsed value it froze (from the metrics read before the intent, which the entry's `m` does not hold); replay sets the last metrics' Elapsed from it before calling `onRecorderLost()`, so the restored Summary shows the same Elapsed. An entry without `elapsedMs` replays with the previous entry's metrics. In PRE_MATCH it is a no-op and is not journaled. In PLAYING, PAUSED, HALFTIME, FULL_TIME and SHOOTOUT it takes the Summary entry path with `EndReason.LOST` and freezes Elapsed from the last metrics read; it does not call `stop()` (the session is gone) and makes no GPS call. In SUMMARY and SAVE_MENU it sets `endReason = LOST` and keeps the state and the frozen Elapsed. While the end reason is `LOST`, `MatchState.allows(RESUME)` is false, so the Core rejects Resume and not only the menu. `save()` and `discard()` still run. A `lostCount` counter, read like `alertCount`, drives the "Recording ended by the watch" toast once through `OverlayEvents`.
- **Samples.** Route points and HR samples go to `samples.bin` (fixed 36-byte little-endian records: kind byte and padding to 4 bytes, `Int64` epoch ms, then for a route point `Float64` lat and lon, `Float32` accuracy and `Float32` speed with NaN for null; for an HR sample `Int32` bpm and zero padding) every 60 s and at each state change, so recovery keeps the route.
- **Cleared** by the Core (`JournalPort.clear()`) after a successful `save()` or `discard()`.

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
  "shootout": { "home": 1, "away": 0, "kicks": [ { "home": true, "scored": true }, { "home": false, "scored": false } ] },
  "route": [ [1793000001000, 52.37021, 4.89512, 4.0, 3.1], [1793000002000, 52.37024, 4.89515, 4.0, null] ],
  "hr": [ [1793000001000, 132] ]
}
```

`score` is present only when score tracking was on at kickoff, `shootout` only when one was played; `shootout.home` and `shootout.away` are the Shootout Score, and `kicks` is present on watch records (counts must match it) and absent on FIT imports, whose file holds only the Shootout Score. `route` items are `[epochMs, lat, lon, accuracyM, speedMps]`, where `speedMps` is the location's own speed or null: on Wear the `LocationData` speed from Health Services when present, else the `SPEED` sample within 2 s of the point if the capability set offers `SPEED`, else the speed computed from this and the previous fix (as `HsMetrics` does; S4: `SPEED` is not a `SOCCER` capability on the emulator), else null; on watchOS `CLLocation.speed`, null when `speedAccuracy` < 0; on a FIT import the record's `enhanced_speed`.

**Imported records (decision 3 C, "Garmin FIT import").** The same schema version 1 also describes a Match imported from a Garmin FIT file: `app` is `"garmin"`, an `import` object `{ "fitActivityId": "<manufacturer>-<product>-<serial>-<time_created>" }` identifies the source activity, `endReason` is null (the FIT file holds none), and `accuracyM` in `route` items may be null (FIT records hold no accuracy unless `gps_accuracy` is present). Watch records (`app` `wear` or `watchos`) never have `import`, and for them `endReason` stays required and `accuracyM` non-null. Task 2.7 creates the schema with these rules from the start, so no version change is needed. `hr` items are `[epochMs, bpm]`. The fifth element is what the Health Connect `SpeedRecord` samples are built from (Health store mapping). The Core's `MatchRecordBuilder` builds it from the final read model plus the sample log; `MatchRecordCodec` encodes and decodes plain UTF-8 JSON (no compression: a 2-hour Match with 1 Hz route and HR is about 350 KB, well within both transports, and plain JSON needs no compression library on Linux Swift); `MatchRecordValidator` checks the limits in Validation rules.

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
| `NoRoute` | No route | Android_Companion and iOS_Companion detail, route section placeholder when the Match_Record has no route samples (Requirement 10.2) |
| `NotInHealthConnect` | Not in Health Connect | Android_Companion detail (Requirement 7.7) |
| `Retry` | Retry | Android_Companion detail |
| `WatchNotConnected` | Watch not connected | Companion settings screen with no report and no reachable watch (Requirement 18.2); live match view after 30 s with no Live_Status (Requirement 19.5) |
| `ImportFailed` | Import failed | Companion toast after a failed FIT_Import (Requirement 21.4) |
| `NotFutbolActivity` | Not a Futbol activity | Companion toast for a valid FIT activity without the Garmin_App developer fields (Requirement 21.3) |
| `ImportedFromGarmin` | Imported from Garmin | Companion list and detail marker of an imported Match, in place of the Health Connect status (Requirement 21.6) |
| `WholeMatch` | Whole match | Companion Heat_Map selector entry for the whole Match (Requirement 20.3; user decision, 2026-12-13) |

Action_Bar labels by state, produced by `ActionBarModel`: PreMatch `ActStart`; Playing `Sideline`, or the half prompt id (`HalfPrompt`, `FullPrompt`, `EtHalfPrompt`, `EndOfEtPrompt`) once the half is due; Sideline screen `ActOnPitch`; Break the next Period name (`Half2nd`, `EtHalf1st`, `EtHalf2nd`); FULL TIME Break `ActOptions`; Shootout `EndShootout`; Summary `ActOptions`. Other companion screen texts (list headers, empty states, the Health Connect `notes`, the import button, the live view title) are companion UI text outside text parity. The companion settings screen reuses the Settings labels of list (a) (`HalfLength`, `EtLength`, `Knockout`, `CountDown`, `Position`, `ScoreTracking`) and `MaxHr`/`MaxHrOff` from list (c); the Heat_Map selector and the live view use the Period names of list (a).

## Parity Matrix

Every current Garmin feature, with the component in each new Core ("Core"), the Wear OS and watchOS APIs, and the companion's role, followed by rows C1 to C4 for the companion features of decision 3 C, which the Garmin App does not have. Behaviour is that of the four existing specs unless the row says otherwise. `shared/parity.md` repeats this table as a checklist with test names per platform.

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
| F9 | Two Data Pages, cyclic swipe, "--", units | `DataPageModel`, `InputPolicy.onSwipe`, `Units` | Compose `Canvas` ring + text; vertical drag and `onRotaryScrollEvent` → `onSwipe`; units from `LocaleData.getMeasurementSystem` (API 34+), else locale country (US, LR, MM statute) | `Canvas`/`Circle().trim` ring; `DragGesture` and `.digitalCrownRotation` detents → `onSwipe`; units from `Locale.current.measurementSystem`; calories are total kcal, active + basal energy (S6) | Live match view shows distance and HR (C2) |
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
| F22 | Settings (Half Length, ET Length, Knockout, Count down, Position, Score), persistence, "Not saved" | `SettingsModel`, `MenuModel` | `SharedPreferences.commit()`; Wear `Picker` for numbers | `UserDefaults` (cannot report failure, so "Not saved" never shows: adaptation); `Picker` with Digital Crown | Settings editing pushed to the watch (C1) |
| F23 | Native activity, one lap per Period, FIT developer fields | `RecorderPort`, `MatchFacts`, `MatchRecordBuilder` | Health Services exercise `SOCCER`, `markLapAsync` at each later kickoff; facts in the Match_Record; Health Connect via the companion (see mapping below) | HealthKit workout `.soccer`; `.lap` events at kickoffs, `.segment` events per Period, facts as workout metadata (see mapping below) | Android: writes Health Connect |
| F24 | GPS on in Periods, off in Breaks and after Save/Discard | `GpsPort` calls | Exercise keeps GPS on (data types are fixed at start); the adapter drops location samples while disabled | `startUpdatingLocation` / `stopUpdatingLocation`; route points added only while enabled | Route drawing; Heat_Map of the Period points (C3) |
| F25 | Focus-loss hardening: timer runs whole Match, safe stop, consume input, bounded work | Core rules unchanged; `onRecorderLost`, journal | Foreground service (type from granted permissions, see Permissions) from kickoff until Save/Discard completes + Ongoing Activity; journal recovery | Running `HKWorkoutSession` keeps the app alive; `handleActiveWorkoutRecovery` + journal | — |
| F26 | Toasts and overlays never change state | `OverlayEvents` | Compose overlay with its own timer | SwiftUI overlay with its own timer | — |
| F27 | Broadcast look: palette, team colours, icons | `Theme` colour tokens | Material Symbols where they exist; vector drawables for ball, whistle, flag | SF Symbols where they exist; SwiftUI `Shape`s for ball, whistle, flag | Same tokens |
| F28 | Number of Periods fixed at 2 | `SettingsModel`: forced to 2 at app start, as `FutbolApp.onStart` | — | — | — |
| G1 | Recording tip (Every Second) | not ported | not applicable: Health Services and HealthKit record at their own rates | not applicable | — |
| G2 | FIT file, `tools/fit-check`, `tools/match-report` | not ported | replaced by Match_Record + companion detail | same | — |
| G3 | Memory budget, 253 globals, `(:tour)` rule | not applicable | Requirement 16 instead | Requirement 16 instead | — |
| G4 | Screenshot tour build | demo mode ports | Roborazzi screenshots + demo mode | XCUITest screenshots + demo mode | — |
| G5 | Layout chord math (`Layout.mc`) | not ported | Compose layout, round and square screens | SwiftUI layout | — |
| C1 | Not on Garmin (decision 3 C): settings editing from the phone (Requirement 18) | `SettingsPushCodec`, `SettingsPushMerge`, `SettingsModel` validation | `SettingsInbox` receives `/futbol/settings/push` (`DataClient`), applies it when no Match is in progress, reports with `/futbol/settings/report` | `SettingsInbox` receives `applicationContext["settingsPush"]`, applies it when no Match is in progress, reports with its own `applicationContext["settingsReport"]` | Settings screen with the Core `SettingsModel` rules; "Watch not connected" |
| C2 | Not on Garmin (decision 3 C): live match view (Requirement 19) | `LiveStatusBuilder`, `LiveScheduler`, `LiveStatusCodec`, `LiveView` | `LiveSender` in `MatchService`: `MessageClient` `/futbol/live/status` while the phone holds a live lease | `LiveSender` in `MatchHost`: `sendMessageData` while the phone holds a live lease and `isReachable` | Read-only live screen; clock advanced locally; "Watch not connected" after 30 s |
| C3 | Not on Garmin (decision 3 C): Heat_Map (Requirement 20) | `HeatMap` grid and frame | — (nothing computed or shown on the watch) | — | Heat_Map section in the detail, whole Match or one Period, "No route" |
| C4 | Not on Garmin (decision 3 C): Garmin FIT import (Requirement 21) | `FitActivity`, `FitImportMapper`, `MatchRecordValidator` | — | — | System file picker, FIT SDK decode, imported Matches in list and detail marked "Imported from Garmin", never written to a Health_Store |

Adaptations stated for rows that do not name them inline:

- **F5 tone.** The Garmin_App also plays `TONE_ALARM` at the end of the half where the device supports tones and `tonesOn` is set; the vívoactive 3 Music has no speaker, so today's target plays none. The new apps play no tone at all: watch speakers are usually silent during workouts, and the system sound and vibration settings apply (Requirement 5.3).
- **F9 calories (watchOS).** Garmin `calories` is total energy. S6 showed `basalEnergyBurned` samples arriving from the builder, so `HKMetrics` shows active + basal = total kcal, as on Garmin. Wear OS uses `CALORIES_TOTAL`, which is total energy as on Garmin. No adaptation remains.
- **F22 "Not saved" (watchOS).** `UserDefaults` cannot report a failed write, so the Watch_App never shows "Not saved" (Requirement 6.2).

### Health store mapping

| Garmin FIT | Health Connect (written by the Android_Companion) | HealthKit (written by the Watch_App) |
|---|---|---|
| Sport Cardio, name "Soccer" | `ExerciseSessionRecord`, `EXERCISE_TYPE_SOCCER`, title "Futbol 2-2 (4-3 pen)" (or "Futbol" with no score), `notes` as below | `HKWorkout` `.soccer`, `.outdoor` |
| One lap per Period | One `ExerciseLap` per Period (kickoff to end of Period); `ExerciseLap` has no metadata | One `.segment` `HKWorkoutEvent` per Period (kickoff to end of Period); a `.lap` event at each later kickoff |
| Records: position, HR, speed, distance | `ExerciseRoute` inside the session; `HeartRateRecord` (one per Period interval); `SpeedRecord` (one per Period interval) with one sample per `route` item whose fifth element `speedMps` is not null; `DistanceRecord` and `TotalCaloriesBurnedRecord` over the Match | Builder samples (HR, active energy, basal energy, distance walking/running, all collected in S6), `HKWorkoutRoute` from `HKWorkoutRouteBuilder` |
| Lap developer fields 0 `period`, 1 `stoppage_time`, 10 `playing_time`, 11 `sideline_time` (per Period) | Not representable as fields: one `notes` line per Period (format below); exact values stay in the Match_Record | Metadata on each `.segment` event: `FutbolPeriod` (0), `FutbolStoppageSeconds` (1), `FutbolPlayingSeconds` (10), `FutbolSidelineSeconds` (11) |
| Session developer fields 2 `half_length`, 3 `num_periods`, 4 `position`, 5 `home_score`, 6 `away_score`, 7 `et_length`, 8 `pen_home`, 9 `pen_away`, 12 `total_playing_time`, 13 `total_sideline_time` | Score in the title; total Playing Time and Sideline time in the `notes` totals line; the rest stays in the Match_Record only | Workout metadata: `FutbolHalfLength` (2), `FutbolNumPeriods` (3), `FutbolPosition` (4), `FutbolHomeScore` (5), `FutbolAwayScore` (6), `FutbolEtLength` (7), `FutbolPenHome` (8), `FutbolPenAway` (9), `FutbolTotalPlayingSeconds` (12), `FutbolTotalSidelineSeconds` (13); plus `FutbolMatchId` and `FutbolEndReason`, which are not FIT fields. Absent keys mean not applicable, as absent FIT fields do |
| Idempotency | Every record's `Metadata.activelyRecorded(device = Device(type = TYPE_WATCH), clientRecordId = "<matchId>-<kind>-<n>", clientRecordVersion = 1)`, version 1 for every record; a retry upserts with no duplicate, and because an equal version overwrites (S8: only a lower version is ignored), a retry with changed content replaces the stored record. Imported Matches (`app` `garmin`) are never written (Requirement 21.6) | `finalize()` runs once per Match id; its steps are idempotent |

All HealthKit metadata values are `NSNumber` integers (seconds, counts, enum ordinals as in `FitSchema.mc`), except `FutbolMatchId` and `FutbolEndReason`, which are strings. The Health Connect `notes` text is built by the Android_Core presenter `HealthNotes.format(record)`, pinned by a `present` vector with target `android` only: one line per Period `"<Period name>: Play <mm:ss>, Sideline <mm:ss>, Stoppage +<mm:ss>"` (Period names from Strings_Table list (a), for example `1st half`), then `"Total: Play <mm:ss>, Sideline <mm:ss>"`, lines joined with `\n`. Each time is `Format.mmss` text (minutes are not wrapped into hours). Per-Period distance, HR and max speed stay in the Match_Record only.

## Components and Interfaces

The components and interfaces of each app are described in the sections that follow: "Wear OS app", "watchOS app", "Android_Companion", "Android identity, signing and sync retry", "iOS_Companion" and, for the decision 3 C features on all four apps, "Companion extensions (decision 3 C)". The Core modules and Ports shared by each family are described in "Architecture".

## Wear OS app

### Components (`android/wear`, package `futbol.wear`)

| Component | Role |
|---|---|
| `MainActivity` | Compose host. `windowSwipeToDismiss=false` theme. Binds to `MatchService`, collects its `StateFlow<Screen>` and forwards input. Routes the root screen by `MatchState` like `ViewRouter`. |
| `MatchService` | `LifecycleService`, started and bound when the activity starts. Owns the `MatchController`, all adapters and the tick. Calls `startForeground(id, notification, type)` at kickoff with an Ongoing Activity (`OngoingActivity.Builder` with a `Status` chronometer part for the Match Clock and the activity as touch intent), where `type` comes from `ServiceTypes.forGranted(perms)` (below); `stopForeground(STOP_FOREGROUND_REMOVE)` only after Save or Discard completes, so the service stays in the foreground through the Summary and the Save menu (Requirement 4.1). Exists while the UI is open or a Match is in progress. On start it also triggers the outbox re-send ("Android identity, signing and sync retry"). Restart after process death is in "Restart after process death (Wear OS)" below. |
| `HsRecorder : RecorderPort` | `create` (synchronous, called by `onButton` only after `StartGate.check()` returned no block): uses the capabilities and permission set cached by the last `StartGate.check()`, builds `ExerciseConfig` with `DataTypes.forConfig(supported, perms)` (below) and `isGpsEnabled` = location granted, and returns true. It returns false on an API error or exception, or when the gate had no capabilities (below); false always leads to the Garmin "Can't start" path. If the gate had no capabilities (its capability check failed), `create()` returns false and logs W, which shows "Can't start" as the "Gate errors" rule says; an empty service-type or data-type set with capabilities present is a defect and is logged E. First `start()`: `startExerciseAsync`; later `start()` (Resume from the Save menu): `resumeExerciseAsync`. `stop()` (Summary): `pauseExerciseAsync`. `addLap()`: `markLapAsync`. `save()` (a private `finalize` step, not a `RecorderPort` method) is synchronous: it first builds the Match_Record and writes it to the outbox as `pending` (promoting a `held` copy of the same id); a failure there is the Save failure, and Save again repeats the step idempotently per Match id. Then, only if `HsRecorder` still owns an exercise, it sets an own-end flag and calls `endExerciseAsync` without waiting; a missing exercise (after LOST or a recovered STOPPED) is not a failure, and a failed end is logged W and cleaned up at the next service start. The exercise-ended callback is ignored while the own-end flag is set; any other end is logged with its `ExerciseEndReason` and posts `onRecorderLost()`, as does a failed `startExerciseAsync` or `resumeExerciseAsync` future. `discard()`: the same end, drop samples, delete a `held` copy. |
| `StartGate` (`futbol.wear.StartGate`) | `suspend fun check(): StartBlock?`, see "Start gate" below. |
| `HsMetrics : MetricsPort` | `ExerciseUpdateCallback` keeps the latest values: HR, distance total, speed, max speed, calories, average/max HR (`HEART_RATE_BPM_STATS` or its own), location availability. Speed, average and maximum speed come from `SPEED`/`SPEED_STATS` when the capability set offers them, otherwise from consecutive `LOCATION` fixes (distance over time; both fixes ≤ 50 m accuracy and at most 5 s apart; else null). S4: `SPEED` and `SPEED_STATS` are not `SOCCER` capabilities on the Wear OS 7 emulator, so the computed path is the one tested there. `elapsedTimeMs` and `timerTimeMs` follow the rule in Ports. Applies the sensor validation rules. |
| `RouteGate : GpsPort` | In PreMatch `enable()` starts `prepareExerciseAsync` for the status. In a Match it only gates: location samples go to the sample log only while enabled. |
| `Haptics : AlertPort` | `VibratorManager.defaultVibrator`, `VibrationEffect.createWaveform`, waveforms of Requirement 5.1. Also has `unlock()` (100 ms), called by the UI after a hold unlocks, outside the Core port, as Garmin's `_shortVibe` lives in `InputDelegates`. |
| `PrefsStore : KeyValueStore` | `SharedPreferences` `"futbol"`, `commit()` result as the write result. |
| `FileJournal : JournalPort`, `SampleLog` | Files in `filesDir`, as in Match_Journal. |
| `Outbox`, `DataLayerSync` | `filesDir/outbox/<id>.json` plus `<id>.state` (`held`, `pending`, `sent`, `rejected`); `held` is a record written by recovery or by a live `onRecorderLost()` before the user chooses: never sent, never counted, promoted to `pending` on Save, deleted on Discard, promoted at service start if no journal and no Match remain. `<id>` is a name-based UUID of the kickoff `epochMs` journaled as the first entry, so a recovery after a crash between the outbox write and `clear()` writes the same file. Sends with `DataClient` and re-sends by the retry rule in "Android identity, signing and sync retry"; `OutboxListenerService : WearableListenerService` receives ack/reject messages and `onCapabilityChanged` even when the app is closed, deletes acked files and the data item. |
| UI | `PreMatchScreen`, `DataPageScreen`, `SidelineScreen`, `BreakScreen`, `ShootoutScreen`, `SummaryScreen`, `SaveMenu`, `MatchMenu`, `SettingsScreen` (+ number pickers), confirmation dialogs, `ActionBar`, overlays (toast, banner, GOAL flash). Each takes a presenter model and callbacks; no Core access. |
| `SettingsInbox`, `LiveSender` | Decision 3 C, see "Companion extensions (decision 3 C)": Settings_Push receipt, pending and apply, settings report; Live_Status sending while the phone holds a live lease. The Wear_App also declares the capability `futbol_watch` in `res/values/wear.xml`, so the companion can find the watch node. |

### Permissions, foreground-service type and data types (Wear OS)

On API 34 and later, `startForeground` throws `SecurityException` if the service type needs a permission that is not granted, and Health Services rejects data types whose permission is missing. Two pure functions in the Wear_App (`futbol.wear.perm`, JVM-tested for every combination of the four permissions) derive both from the granted set at kickoff:

- `ServiceTypes.forGranted(perms)`: `FOREGROUND_SERVICE_TYPE_HEALTH` if `ACTIVITY_RECOGNITION`, or `BODY_SENSORS` (API 33–35), or `READ_HEART_RATE` (API 36+) is granted; plus `FOREGROUND_SERVICE_TYPE_LOCATION` if `ACCESS_FINE_LOCATION` or `ACCESS_COARSE_LOCATION` is granted (the platform accepts either). Empty if neither applies.
- `DataTypes.forConfig(supported, perms)` (the granted set `perms` also carries `Build.VERSION.SDK_INT`): the capability set for `SOCCER` intersected with the permitted types, per the table S4 recorded on Wear OS 7 (each rejection named the missing permission). Heart rate types (`HEART_RATE_BPM`, `HEART_RATE_BPM_STATS`) need `READ_HEART_RATE` on API 36+ (S4: a granted `BODY_SENSORS` was rejected there) and `BODY_SENSORS` on API 33–35 (the API 33–35 rule is untested, real-watch checklist). `LOCATION` and the GPS flag (`setIsGpsEnabled(true)`) need `ACCESS_FINE_LOCATION` (`ACCESS_COARSE_LOCATION` alone is not enough: approximate fixes fail the 50 m accuracy rule), and the exercise must be started while `MainActivity` is visible (kickoff always is); an exercise already running keeps its location after HOME and after a restart. `DISTANCE_TOTAL` and `CALORIES_TOTAL` need `ACTIVITY_RECOGNITION`; `SPEED` and `SPEED_STATS`, where the capability set offers them, are treated the same way (S4 could not test them: not `SOCCER` capabilities on the emulator).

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
- **Tests.** `adb shell am kill` cannot be used: it kills only background processes, and a process hosting a foreground service is skipped. Task 5.12 kills the process with `adb shell am crash io.github.rrivaden.futbol` (S4: `adb root` is refused on the `user` build; the system restarted the process about 2 s later with a new PID). The test asserts a new PID, the "restarted by system" line, recovery with the running exercise and the foreground line, and then accepts one of two outcomes (user decision 2026-12-12, "API 37 crash restart" below): the tick rises and the end-of-half alert fires (the exercise survived), or the exercise ends with `AUTO_END_PERMISSION_LOST` and the Match reaches Summary with end reason LOST and a `held` record; `phases.txt` records which. Any other outcome fails. A second case uses `adb shell am force-stop` (no automatic restart) followed by opening the app. A JVM/Robolectric test in task 5.9 asserts that `onStartCommand` returns `START_STICKY` before kickoff. Further JVM/Robolectric cases in task 5.9: a null-intent restart with only `ACCESS_FINE_LOCATION` granted and a non-empty Match_Journal posts the notification, calls no `startForeground` and stops; a `startForeground` that throws `MissingForegroundServiceTypeException` or `ForegroundServiceStartNotAllowedException` takes the same path; with `POST_NOTIFICATIONS` denied, no notification is posted, the W line is logged and the service stops.
- **Spike S4 outcome.** S4 (Wear OS 7): the restart's `startForeground(health)` succeeds, so Requirement 4.10's first sentence stands and the notification path stays only for the location-only case and a refused restart. The exercise was still in progress after the restart and data, including location, arrived 0.3 s later. S4 looked only 0.3 s after the restart; task 5.12 later showed that the exercise does not last (next bullet). Untested on API 33–35 (real-watch checklist). Tasks 5.9 and 5.12 keep both paths; there is no notification-only variant.
- **API 37 crash restart (task 5.12, user decision 2026-12-12).** Evidence: Mailbox request `20261212-182007-5defbdab` (Wear OS 7, API 37 emulator). After `am crash` the system restarted the process 2 s later with a new PID; the service logged "restarted by system", recovered the journal with the running exercise and called `startForeground` with types 256 (health only, location dropped as above). About 5.5 s after the restart Health Services ended the exercise with `ExerciseEndReason.AUTO_END_PERMISSION_LOST`: a service restarted from the background cannot hold the location foreground-service type without `ACCESS_BACKGROUND_LOCATION`, and the exercise uses location. The app then follows the "Platform ends the workout mid-Match" path (Requirement 4.9): Summary with end reason LOST, everything recorded up to the end kept (a `held` Match_Record in the outbox), Save or Discard. The user accepted this outcome: on API 37 a crash or system kill mid-Match ends the Match as LOST. The app does not request `ACCESS_BACKGROUND_LOCATION`. Force-stop followed by opening the app keeps full recovery with the running exercise (same request, phase `recovery-forcestop` passed), because the activity start restores the full type set. Whether the exercise survives a system restart on Wear OS 4–6 and on a real watch is on the real-watch checklist.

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

`BODY_SENSORS` with `maxSdkVersion="35"` and `android.permission.health.READ_HEART_RATE` (the runtime request on API 36+ asks for `READ_HEART_RATE`), `ACCESS_FINE_LOCATION` and `ACCESS_COARSE_LOCATION` (requested together: with `targetSdk` 31 and later a FINE-only request is ignored), `ACTIVITY_RECOGNITION`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_HEALTH`, `FOREGROUND_SERVICE_LOCATION`, `POST_NOTIFICATIONS`, `VIBRATE`. Requested on the first PreMatch, with a one-line rationale each, and again from the "Permissions needed" toast. `POST_NOTIFICATIONS` is not part of the Start gate: a denial only hides the "Match recovered" notification after a refused background restart ("Restart after process death (Wear OS)"), and recovery then waits until the user opens the app. No `INTERNET`.

## watchOS app

### Components (`apple/FutbolWatch`)

| Component | Role |
|---|---|
| `FutbolWatchApp` + `AppDelegate: WKApplicationDelegate` | Entry point. `handleActiveWorkoutRecovery()` calls `HKHealthStore.recoverActiveWorkoutSession` and hands the session to `MatchHost.recover`, which assigns a new `HKLiveWorkoutDataSource(healthStore:workoutConfiguration:)` to the recovered builder before collecting (S6: the recovered builder had no `dataSource`). S6 tested recovery after a relaunch by the script; the automatic relaunch after a kill stays on the real-watch checklist. Info.plist: `WKApplication`, `WKRunsIndependentlyOfCompanionApp = true`, `WKBackgroundModes = [workout-processing]`, `NSHealthShareUsageDescription`, `NSHealthUpdateUsageDescription`, `NSLocationWhenInUseUsageDescription`. Entitlement `com.apple.developer.healthkit`. |
| `StartGate` | `func check() async -> StartBlock?`, see "Start gate" under Wear OS app. |
| `MatchHost` (`@MainActor`, `@Observable`) | Owns the `MatchController`, adapters and the 1 Hz timer; publishes the current screen model. |
| `HKRecorder: RecorderPort` | Authorization types (requested on first PreMatch and from the "Health access needed" toast): share and read workout, workout route, heart rate, active energy, basal energy, distance walking/running (S6 granted and collected all of them). `create` (synchronous, called by `onButton` only after `StartGate.check()` returned no block): creates session and builder and calls `prepare()`; returns false only if `HKWorkoutSession(healthStore:configuration:)` throws, which leads to the Garmin "Can't start" path. First `start()`: `startActivity(with:)` + `beginCollection`. Later `start()`: `resume()`. `stop()` (Summary): `pause()`; the session stays paused, not ended, through the Summary and the Save menu until Save or Discard completes (Requirement 4.1). S6: a paused session keeps the 1 Hz timer running in Always On (2.5 min tested), so no fallback is needed. `addLap()`: `addWorkoutEvents([.lap at now])`. `finalize()` (async, each step recorded so a retry continues): add one `.segment` event per Period with its lap metadata, add the workout metadata (both per Health store mapping), `end()`, `endCollection(at:)`, `finishWorkout()`, `routeBuilder.finishRoute(with:metadata:)`, write the Match_Record to the outbox. `save()` returns `finalize()`'s result. `discard()`: `end()` + `discardWorkout()`. Delegate `didFailWithError` and unexpected `.ended` → `controller.onRecorderLost()`. |
| `HKMetrics: MetricsPort` | `elapsedTimeMs` and `timerTimeMs` per the rule in Ports. `HKLiveWorkoutBuilderDelegate.didCollectDataOf`: latest HR, HR statistics average/maximum, calories = active + basal energy sums = total kcal, as on Garmin and Wear (S6, Parity F9); distance is the larger of the builder's `distanceWalkingRunning` sum and the route sum (`LocationGate`: consecutive accepted fixes, both ≤ 50 m accuracy and ≤ 5 s apart, great-circle distance, reset at kickoff, recovery and on enable/disable; the simulator's builder distance does not follow `simctl location`, phase 8 decision 15); speed and max speed from `CLLocation.speed` with `speedAccuracy` ≥ 0; `hrSensorOk` = an HR sample in the last 10 s. |
| `LocationGate: GpsPort` | `CLLocationManager` (`activityType = .fitness`, `desiredAccuracy = kCLLocationAccuracyBest`, `allowsBackgroundLocationUpdates = true` during a Match). `enable()` starts updates; `disable()` stops them; points with `horizontalAccuracy` ≤ 50 m go to the route builder and the sample log only while enabled. |
| `WatchHaptics: AlertPort` | `WKInterfaceDevice.current().play(_:)` per Requirement 5.2. |
| `DefaultsStore: KeyValueStore` | `UserDefaults.standard`, keys prefixed `futbol.`; `set` returns true. |
| `FileJournal`, `SampleLog`, `Outbox`, `WatchSync` | Files in Application Support. `WatchSync` activates `WCSession`, calls `transferFile` for each pending record by the retry rule in "Android identity, signing and sync retry" (only while the outbox is not empty), and handles `didReceiveUserInfo` ack/reject. |
| UI | Same screen set as Wear in SwiftUI; root view switches on state; menus and prompts as sheets; confirmations as `.confirmationDialog`. |
| `SettingsInbox`, `LiveSender` | Decision 3 C, see "Companion extensions (decision 3 C)": Settings_Push from `applicationContext`, pending and apply, settings report; Live_Status with `sendMessageData` while the phone holds a live lease. Both use the `WCSession` that `WatchSync` activates; `WatchSync` stays the only `WCSessionDelegate` and dispatches to them. |

### Input on watchOS

- **Primary_Action**: the Action_Bar button; on watchOS 11 and later a hidden button with `.handGestureShortcut(.primaryAction)` gives Double Tap on supporting watches. The hidden button stays enabled while locked; the visible Action_Bar ignores taps while locked. (A visible button cannot tell a tap from a Double Tap.) Keep the hidden `.handGestureShortcut(.primaryAction)` button. It cannot be tested on the simulator (S6: Device Hub has no Double Tap item and the hidden button is not hittable from XCUITest): UI tests drive the Primary_Action with the visible Action_Bar, and Double Tap is on the real-watch checklist.
- **Taps**: `SpatialTapGesture` on the content area. **Hold**: `LongPressGesture(minimumDuration: 0.8)` (new-platform value; Garmin uses the system hold) composed with `exclusively(before:)` the tap.
- **Pages**: `DragGesture` vertical over 30 pt, and `.digitalCrownRotation` with detents (1 detent = 1 page).
- **Back**: match screens are roots with no navigation stack, so there is no back control. Sheets use `.interactiveDismissDisabled()` where the Garmin overlay ignores back (Save menu), and close only themselves otherwise.
- **Always On**: `@Environment(\.isLuminanceReduced)`: a reduced view with Period, score and `Text(timerInterval:)` for the clock (count up from the Period's kickoff, or down to the Period Length when Count down is on and the half is not due).

## Android_Companion

| Component | Role |
|---|---|
| `PhoneListenerService : WearableListenerService` | On a data item at `/futbol/match/<uuid>`: reads the asset (limit 4 MiB), decodes and validates with the Android_Core, stores `filesDir/matches/<id>.json` (atomic write via temp file + rename), sends `/futbol/ack/<id>` (or `/futbol/reject/<id>` with the reason), deletes the data item, and tries the Health Connect write. A record already stored is acked again with no second write. |
| `HealthConnectWriter` | Maps a Match_Record to the records in Health store mapping and calls `insertRecords` once. Requires `WRITE_EXERCISE`, `WRITE_EXERCISE_ROUTE`, `WRITE_HEART_RATE`, `WRITE_SPEED`, `WRITE_DISTANCE`, `WRITE_TOTAL_CALORIES_BURNED`. A background attempt that is refused stays pending; pending records are written when the app is next in the foreground. Stores the result in `<id>.health` (`written`, `pending:<reason>`). |
| UI | `MatchListScreen` (newest first; each row shows the score line and Playing Time on one line, "2-1 · Play 83:00": `Format.scoreLine` or `FullTime`, then `SumPlay` and `Format.mmss(totals.playingMs)` as the Summary's Play row, imported Matches too; then the date and the Health Connect chip or the Garmin marker; Requirement 10.1), `MatchDetailScreen` (reuses `SummaryModel`; route as a `Canvas` polyline with north up and a scale bar, like the match report; when the record has no route samples the route section stays, with the "No route" placeholder in place of the drawing), Health Connect status with Retry, permission screen, privacy policy screen. |
| Manifest | Health Connect rationale activity (`androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE`) and the API 34+ `VIEW_PERMISSION_USAGE` activity-alias with category `HEALTH_PERMISSIONS`; `<queries>` for the Health Connect package; no `INTERNET`, and no storage permission (FIT_Import uses the Storage Access Framework). |
| `SettingsSync`, `LiveClient`, `FitImporter`, `SettingsScreen`, `LiveScreen`, Heat_Map section | Decision 3 C, see "Companion extensions (decision 3 C)". `PhoneListenerService` also receives the watch's `/futbol/settings/report` data item. |

## Android identity, signing and sync retry

The Wear OS Data Layer delivers data items and messages only between apps with the same `applicationId` signed with the same certificate.

- **Identity.** Both `:wear` and `:phone` set `applicationId = "io.github.rrivaden.futbol"`. Their Kotlin `namespace` values differ (`futbol.wear`, `futbol.phone`); the namespace only affects the generated `R` and `BuildConfig` classes. The two APKs install on different devices, so the shared id does not conflict.
- **Signing.** Both modules use one debug signing config pointing at `android/debug.keystore` (committed, the standard debug values: store and key password `android`, key alias `androiddebugkey`, documented in `docs/testing.md` as debug-only and not a secret). The Build_Host, the Mac and CI therefore produce APKs with the same certificate, so a watch APK built on one machine syncs with a phone APK built on another. No release signing config is defined in this phase (no store publishing).
- **Capability.** The Android_Companion declares the capability `futbol_phone` in `res/values/wear.xml` (`android_wear_capabilities`). The Wear_App looks it up with `CapabilityClient.getCapability("futbol_phone", FILTER_REACHABLE)` and listens through `OutboxListenerService.onCapabilityChanged`.
- **Retry rule (Wear_App).** `DataLayerSync.resendPending()` re-puts every outbox record in state `pending` or `sent` (not yet acked) at path `/futbol/match/<id>`, with `PutDataMapRequest.setUrgent()` and a `sentAtMs` field set to `TimeSource.epochMs()`, so each put is a changed data item and is delivered again. It runs, while the outbox is not empty: when `MatchService` starts, each time PreMatch is shown (the activity becomes visible on PreMatch, and Save, Discard or recovery returns the Core to PreMatch while the UI is visible, once per transition, after the Save outbox write), and when `futbol_phone` becomes reachable. With an empty outbox these triggers send nothing. A record leaves the outbox only on `/futbol/ack/<id>`; on `/futbol/reject/<id>` it is marked `rejected` and never re-sent. Re-sending is safe because the phone re-acks a record it already stored, with no second Health Connect write. This also covers a lost ack: the phone deleted the data item, the watch still holds the record, and the next trigger re-puts it.
- **Retry rule (Watch_App)**, for symmetry: while the outbox is not empty, at launch, each time PreMatch is shown and on `WCSession` activation completion, `WatchSync` calls `transferFile` for every pending record that is not in `WCSession.outstandingFileTransfers` (Requirement 9.4). With an empty outbox these triggers send nothing.

## iOS_Companion

| Component | Role |
|---|---|
| `PhoneSync` (`WCSessionDelegate`) | `didReceive(file:)`: moves the file into Application Support, decodes and validates with the Apple_Core, stores `matches/<id>.json`, replies with `transferUserInfo(["ack": id])` or a reject; duplicates are acked again. Acks and rejects are queued until `isPaired && isWatchAppInstalled`, flushed on activation and on `sessionWatchStateDidChange`, and re-queued on `WCErrorDomain` 7006 (S7: an ack sent before the phone saw `isWatchAppInstalled` failed with 7006, request `20261202-180441-3c5b92bf`; queueing fixed it). `PhoneSync` stays the only `WCSessionDelegate` and also dispatches the decision 3 C settings report and Live_Status messages. |
| UI | Match list and detail as on Android, with the same row text (`ListModel.rowText`, "2-1 · Play 83:00", Requirement 10.1) (SwiftUI `Canvas` route; the route section shows the "No route" placeholder when the record has no route samples). No HealthKit access: the workout is already in Health through the watch. Decision 3 C screens and `FitImporter`: see "Companion extensions (decision 3 C)". |
| Project | Bundle ids: iOS_Companion `io.github.rrivaden.futbol`, Watch_App `io.github.rrivaden.futbol.watchkitapp` (`WKCompanionAppBundleIdentifier` = the iOS id). The iOS target embeds the watch target (XcodeGen `dependencies` with `embed: true`). No entitlement (Requirement 15.2); Info.plist gains a `UTImportedTypeDeclarations` entry for `.fit` files (decision 3 C). |

## Companion extensions (decision 3 C)

Requirements 10.6 and 18 to 21. The same rules as the rest of the design apply:

- Every codec, merge rule, scheduling rule, grid algorithm and mapping lives in the family's Core (pure Kotlin, Foundation-only Swift), is called on the main thread (Requirement 16.3), and is pinned by Behaviour_Vectors with targets `android` and `apple` where both Cores must agree. The apps add only transports, files and screens.
- Transports are the platform watch-phone channels already in the design: Data Layer `DataClient` (with `setUrgent()`) and `MessageClient` on Android, `WCSession` on Apple. No `INTERNET` permission, no networking code, no map tiles; FIT_Import reads only a file the user picks with the system file picker (Requirement 15).
- Release logs carry sizes, sequence numbers, counts and rule names only, never heart rate, coordinates, scores or the content of a Live_Status (Requirement 15.4).

### Settings editing from the phone (Requirement 18)

**Formats** (Core `SettingsPushCodec`, UTF-8 JSON, at most 1 KiB):

```json
{ "schema": 1, "kind": "push", "seq": 1793000000000, "values": { "halfLen": 40, "maxHr": 185 } }
{ "schema": 1, "kind": "report", "appliedSeq": 1793000000000,
  "values": { "halfLen": 40, "numPeriods": 2, "etLen": 15, "knockout": false, "clockDown": true, "position": 3, "scoreOn": true, "maxHr": 185 } }
```

- Keys and types are those of "Settings keys"; `maxHr: null` means Off. A push never carries `numPeriods` (forced 2) or `remindOff` (Garmin only).
- A push holds only the keys the user changed on the Companion since the last report. `SettingsPushMerge.merge(pending, edit)` replaces an older pending value of the same key, and `seq` is the `epochMs` of the latest edit. A partial push keeps a stale phone view from overwriting watch values the user did not touch on the phone.
- A report holds the watch's full settings, and `appliedSeq` is the `seq` of the last push the watch applied (0 if none).

**Companion side** (`SettingsSync` and `SettingsScreen` on Android, the same on iOS):

- The screen offers Half Length, ET Length, Knockout match, Count down, Position, Score tracking and Max HR with the ranges, defaults and cap rules of the Core `SettingsModel` (ET Length capped to Half Length), reusing the Settings `MenuModel` labels (Requirement 18.1).
- It shows the values of the last report. With no report stored and the watch not reachable (Android: no `futbol_watch` node with `FILTER_REACHABLE`; Apple: `WCSession.isReachable` false), it shows the `SettingsModel` defaults and "Watch not connected" (Requirement 18.2). Edits stay possible and are delivered when the watch becomes reachable.
- An edit is shown at once, merged into the pending push (stored in `settings-push.json`) and sent (Requirement 18.3). Every report replaces all shown values (Requirement 18.6), so an edit still pending on the watch during a Match leaves the screen until the watch applies it and reports again.
- When a report's `appliedSeq` is at least the pending push's `seq`, the push is complete: Android deletes its push data item, Apple sends an empty application context. This keeps a reinstalled watch app from receiving an old push again.

**Transport.**

- Android: the phone puts the data item `/futbol/settings/push` (DataMap: `json` bytes, `seq`) with `setUrgent()`. The Data Layer keeps it and delivers it when the watch connects, whether or not the Wear_App is running, as S5 showed for the other direction. The Wear_App's `OutboxListenerService` (manifest filter on the `/futbol/settings` path prefix) hands it to `SettingsInbox`. The watch puts `/futbol/settings/report` with `setUrgent()` after every settings change (on the watch or from a push) and when `MatchService` starts; the phone's `PhoneListenerService` stores it as `settings-report.json`, and `SettingsScreen` also reads it with `DataClient.getDataItems` when it opens.
- Apple: the phone calls `updateApplicationContext(["settingsPush": data])`; the Watch_App reads `receivedApplicationContext` when `WCSession` activation completes and handles `didReceiveApplicationContext`. The watch reports with `updateApplicationContext(["settingsReport": data])`. Each side's application context holds only that one key. S7 showed `updateApplicationContext` delivered both ways on the paired simulators (with the `wcd` shim loaded).

**Watch side** (`SettingsInbox`, the same logic in both watch apps, with the decisions in the Core class `PendingSettings`):

- A received push is decoded and checked (Validation rules). A push that fails the codec is ignored with a W log. A valid push is stored as `settings-pending.json` in app-private storage, merged with any earlier pending push.
- When no Match is in progress (Match_Journal empty and the Core in PreMatch), `PendingSettings.apply(model)` calls the Core `SettingsModel` setters in the order `halfLen`, `etLen`, `knockout`, `clockDown`, `position`, `scoreOn`, `maxHr`, so the ET cap rule sees the new Half Length. A value the model rejects is ignored with a W log that names the key, not the value (Requirement 18.4). Values persist through `KeyValueStore` as in Requirement 6.2; on Wear a `commit()` false is logged W, and "Not saved" is shown only if PreMatch is on screen. The watch then stores `appliedSeq`, deletes the pending file and sends a report.
- While a Match is in progress, the push stays pending. `MatchService` (Wear) and `MatchHost` (Apple) call `SettingsInbox.applyPending()` right after Save or Discard completes and the Match_Journal is cleared, so a phone change never alters a Match in progress (Requirement 18.5). Recovery after a process kill keeps the pending file.
- When the user changes a setting on the watch, that key is removed from the pending push (`PendingSettings.onWatchChange(key)`) and the watch reports; the other pending keys stay. The watch's settings therefore win for every key changed on both sides (Requirement 18.6).
- Callbacks arrive on platform threads and are posted to the main thread before any Core call.

### Live match view (Requirement 19)

**Lease.** The watch sends Live_Status only while the Companion holds a live lease (Requirement 19.1, 19.2):

- The Companion's `LiveScreen` sends `open` when it comes to the foreground (Android `Lifecycle.Event.ON_RESUME`, iOS `scenePhase == .active` with the screen shown), again every 10 s while it stays there, and `close` when it leaves. Android: `MessageClient.sendMessage(node, "/futbol/live/open" | "/futbol/live/close", empty)` to the reachable `futbol_watch` nodes; Apple: `sendMessage(["live": "open" | "close"], replyHandler: nil)` while `isReachable`.
- The lease lasts 30 s from the last `open`, so two lost `open` messages do not end it, and a phone app that was killed stops the stream within 30 s. `close` ends it at once.
- The Wear_App's `MatchService` registers a `MessageClient` listener for `/futbol/live/` while it exists (UI open or Match in progress); the Watch_App's `WatchSync` handles `didReceiveMessage`. A lease received with no Match in progress is kept, so a Match started while the phone view is open streams at once.

**Scheduling** (Core `LiveScheduler`, pure, called after every accepted intent and on every 1 Hz tick):

- Send when a Match is in progress (kickoff until Save or Discard completes, as in Requirement 4.1), the lease is valid, and either an immediate event happened since the last send or no status was sent in the last 10 s, or none has been sent under this lease.
- Immediate events are read-model changes since the last sent status: home or away score changed (goal, Undo Goal), the On pitch / Sideline flag changed, a Period started or ended, the Shootout Kick count changed, or the state became the Summary (end of the Match). `LiveScheduler` compares read models, so it needs no knowledge of individual intents.

**Live_Status** (built by Core `LiveStatusBuilder` from the same read model and `DataPageModel` inputs as the watch screens, Requirement 19.7; Core `LiveStatusCodec`, UTF-8 JSON, at most 4 KiB):

```json
{ "schema": 1, "seq": 42, "state": "PLAYING", "period": 2, "clockMs": 1520000, "clockRunning": true,
  "countDown": true, "periodLengthMs": 2700000, "stoppageMs": 0, "home": 1, "away": 0,
  "playingMs": 2610000, "onPitch": true, "distanceM": 5230.0, "hr": 152 }
```

- `home` and `away` are absent when score tracking is off; `distanceM` and `hr` are null when the watch shows "--". `playingMs` is the Playing Time of the whole Match so far, not the current Period's Playing Time shown on Data Page 1 (user decision, 2026-12-13). `seq` counts up within a Match; the Companion ignores a status whose `seq` is not above the last one it showed.
- **Transport** (Requirement 19.3): Wear `MessageClient.sendMessage(node, "/futbol/live/status", bytes)` to the reachable `futbol_phone` nodes; Apple `WCSession.sendMessageData(bytes, replyHandler: nil, errorHandler:)` only while `isReachable`. A failed or impossible send is dropped (D log); `LiveSender` keeps no queue and never retries, and the next send is a fresh status. The 4 KiB cap keeps every message far below the 64 KB size that S7 showed `sendMessageData` accepts, so a Live_Status is never chunked.

**Companion view** (`LiveView.present(status, msSinceReceipt)` in the Core, `LiveScreen` in each Companion):

- Shows the Period label (the label the watch's Data Page shows: Period names of list (a); in a Break the Break title of `BreakModel`, in the Shootout `PenaltiesTitle`, in the Summary `FullTime`), the Match Clock as `Format.displayClockMs` with the sent Count down setting, Stoppage Time, the score if present, Playing Time, On pitch or Sideline, distance and heart rate, with "--" for missing values (Requirement 19.4).
- While `clockRunning`, the clock and the Stoppage Time derived from it advance by the time since receipt, measured on the phone's monotonic clock (`SystemClock.elapsedRealtime()`, `ProcessInfo.systemUptime`), never by comparing the two devices' wall clocks. Other values stay as sent.
- With no status for 30 s while the view is open (or none since it opened), the view shows "Watch not connected" and the clock stops at its last shown value (Requirement 19.5).
- The screen has no control that changes the Match (Requirement 19.6). A received status is checked by `LiveStatusCodec` and the Validation rules; an invalid one is ignored with a W log naming the rule (Requirement 19.8).

### Heat map (Requirement 20)

The Heat_Map is computed on the phone only, by Core `HeatMap.compute(record, selection)` with `selection` = whole Match or one Period number, after the Match_Record reached the phone by sync or FIT_Import (Requirements 20.1, 20.2). The watch apps have no Heat_Map code path and no Heat_Map screen. The algorithm is integer-based after one projection step, so the two Cores give the same grid:

1. **Points.** Route items whose time lies within a Period (`kickoffEpochMs` ≤ t ≤ `endEpochMs`) are frame points. The selection's points are the frame points of the chosen Period, or all of them for the whole Match.
2. **Projection.** Origin = the mean latitude and longitude of the frame points. `x = R·(lon − lon0)·cos(lat0)·π/180`, `y = R·(lat − lat0)·π/180`, R = 6,371,008.8 m, each rounded to integer centimetres (`Long`/`Int64`).
3. **Main axis** (Requirement 20.4). θ = ½·atan2(2·Sxy, Sxx − Syy) over the centred centimetre coordinates of the frame points, normalised to (−90°, 90°]; θ = 0 with fewer than 2 distinct points. cos θ and sin θ are rounded to fixed-point integers with scale 10⁹, and the rotation `u = x·c + y·s`, `v = −x·s + y·c` uses integer arithmetic with round-half-up division by 10⁹ (a shared `floorDiv` helper on both platforms). Any last-bit difference between JVM and Darwin or Glibc `cos`/`atan2` can then change a result only at an exact rounding boundary.
4. **Frame.** The bounding box of the frame points' (u, v), padded by 5 % per side and at least 20 m × 13 m around its centre; u is the long side. The pitch frame is the same for every selection of a Match, so the Periods compare on one outline.
5. **Grid.** 24 columns along u by 16 rows along v; each selected point adds 1 to its cell (column = ⌊(u − u_min)·24 / width⌋, clamped to 0..23; rows the same). `HeatMapModel` holds the counts, the maximum count and the intensity `count·255 / max` (integer division) per cell.
6. **Drawing.** A plain pitch outline on the frame (rectangle, halfway line, centre circle and penalty areas in the proportions of a 105 × 68 m pitch) with the cells as colour cells over it, drawn in Compose `Canvas` and SwiftUI `Canvas` with the `Theme` tokens; no map tiles and no network access (Requirement 20.7).
7. **No points.** With no selected points the section shows "No route" in place of the Heat_Map (Requirement 20.5).

The detail screen offers a selector with "Whole match" and the Period names of the Match (Requirement 20.3). The Heat_Map section appears for synced and imported Matches alike.

**Cross-core agreement** (Requirement 20.6). A table vector kind `heatMap` (targets `android`, `apple`) lists cases with a Match_Record fixture path (every fixture with route items in `shared/fixtures/match-record/`, including `valid-pitch-loop.json` built from `shared/fixtures/routes/pitch-loop.gpx`, and the expected records in `shared/fixtures/fit/`), a selection, and the expected θ (fixed point), frame (centimetres) and counts. Small cases (a 4-point rectangle, one point, points outside every Period) are computed by hand. For fixture-sized cases the expected values are recorded once from the Android_Core and reviewed; the Apple_Core must then match them exactly, and so must the Android_Core on every later run.

### Garmin FIT import (Requirement 21)

**Picking** (Requirement 21.1). The Companion's list screen offers "Import FIT file". Android: `ActivityResultContracts.OpenDocument` (Storage Access Framework, any MIME type, since `.fit` files have no reliable one); the app reads the returned URI once and does not call `takePersistableUriPermission`. iOS: `.fileImporter(allowedContentTypes: [UTType(importedAs: "com.garmin.fit")])`, with the imported type declared in Info.plist (`.fit`, conforming to `public.data`), and `startAccessingSecurityScopedResource()` around the read. Neither app needs a storage permission or an entitlement.

**Steps** (`FitImporter` in each Companion; decoding off the main thread, then mapping and validation on the main thread):

1. **Size.** At most 8 MiB, from `OpenableColumns.SIZE` / `URLResourceValues.fileSize`; the read also stops after 8 MiB + 1 byte, so a missing size cannot bypass the limit. A Garmin_App Match of 2 h is a few hundred KB. Larger → "Import failed" (Requirement 21.4).
2. **Decode** with the Garmin FIT SDK of the platform (Requirement 21.7): Java `com.garmin.fit` with the file integrity (CRC) check, Swift `FITSwiftSDK` `Decoder` with `checkIntegrity`. The app copies the decoded messages into the Core's neutral model `FitActivity` (`file_id`, sessions, laps, records, developer data ids, field descriptions, and developer field values keyed by developer data index and field number). An integrity or decode error, `file_id.type` other than activity, or no session → "Import failed".
3. **Futbol check** (Requirement 21.3, choice: **reject**). The file is a Garmin_App activity only if it has a `developer_data_id` whose `application_id` is the Garmin_App's manifest id `d5ab6c61-a7c3-46f6-9dad-a1ecb885baae` and field descriptions from it for session field 2 `half_length` and lap field 0 `period` (`docs/fit-schema.md`). Otherwise the Companion imports nothing and shows "Not a Futbol activity". Reason: a Match_Record needs the Periods and settings those fields carry; importing other activities would need nullable settings and Period facts in the schema, and their Summary and Heat_Map would be mostly "--".
4. **Map** with Core `FitImportMapper.map(activity, existingId)` (Requirement 21.2); no match rule is run (Requirement 21.7). FIT times are seconds since 1989-12-31 00:00 UTC (add 631,065,600 s for Unix time), so imported times have 1 s resolution:

| Match_Record field | From the FIT file |
|---|---|
| `id` | The id of the stored Match with the same `import.fitActivityId` (Requirement 21.5), else a new random UUID |
| `app`, `appVersion`, `import.fitActivityId` | `"garmin"`; `developer_data_id.application_version`; `file_id` `<manufacturer>-<product>-<serial_number>-<time_created>` |
| `startEpochMs`, `endEpochMs`, `endReason` | session `start_time`; `start_time + total_elapsed_time`; null |
| `settings` | `halfLen` = `half_length`, `numPeriods` = `num_periods`, `position` = `position`, `scoreOn` = `home_score` field present, `knockoutAtKickoff` = `et_length` field present, `etLen` = `et_length` when above 0, else the `SettingsModel` default capped to `halfLen` (the file does not hold the setting) |
| `periods[i]` (one per lap, in order) | `period` = lap field 0; `kickoffEpochMs` = lap `start_time`; `durationMs` = (`playing_time` + `sideline_time`) · 1000, `playingMs`, `sidelineMs` and `stoppageMs` from lap fields 10, 11 and 1; for files without fields 10 and 11, Playing Time is the lap `total_timer_time` and Sideline time 0, as `tools/fit-check` falls back; `endEpochMs` = kickoff + duration; `distanceM`, `avgHr`, `maxHr`, `maxSpeedMps` from the records within the Period, because the FIT lap totals include the Break after the Period. The distance includes Sideline stretches: the on-pitch odometer is not in the FIT file (stated in `docs/match-record.md`) |
| `totals` | `playingMs` and `sidelineMs` from session fields 12 and 13 (else the sums of the Periods); `elapsedMs` = `total_elapsed_time`; `distanceM`, `avgHr`, `maxHr`, `maxSpeedMps` (`enhanced_max_speed`) and `calories` (`total_calories`) from the session |
| `score` | `home_score`, `away_score` when present |
| `shootout` | `{home: pen_home, away: pen_away}` when both are present and not 255; no `kicks` |
| `route` | Records with a position inside a Period: degrees = semicircles · 180 / 2³¹, `accuracyM` = `gps_accuracy` or null, `speedMps` = `enhanced_speed` or null |
| `hr` | Records' `heart_rate` |

5. **Validate** with `MatchRecordValidator`, including the imported-record rules (Validation rules). An invalid record → "Import failed", nothing stored, W log with the rule (Requirement 21.4).
6. **Store** `matches/<id>.json` with the same atomic write as synced Matches, replacing a Match with the same `fitActivityId` (Requirement 21.5). An imported Match gets no Health Connect write and no `<id>.health` file; list and detail show "Imported from Garmin" in place of the Health Connect status, and it uses the same list, detail and Heat_Map views as synced Matches (Requirement 21.6).

**Fixtures** (Requirements 21.7, 21.8). `shared/fixtures/fit/` holds `regulation-score.fit`, `score-off.fit` and `knockout-et-shootout.fit`, recorded with the Garmin_App in the Connect IQ simulator on the Mac and fetched with the Mailbox word `upload-fit`, each with `<name>.expected.json` (the expected Match_Record without `id`, written from the mapping table and checked by hand against `tools/fit-check` output); `not-futbol.fit`, a valid activity with no developer data built by `tools/fit-fixtures/` with `@garmin/fitsdk` (already used by `tools/fit-check`); and `corrupt-crc.fit` and `truncated.fit`, derived from a fixture by the same tool. The Android_Companion JVM tests (Build_Host) and the iOS_Companion XCTest (Mac) decode every fixture with their SDK, map it and compare it with the expected record apart from `id`, so the two Companions produce equal records.

### Testing the decision 3 C features

| Feature | Core (Build_Host, both Cores) | Adapters | Screens | Emulator and simulator end to end (Mac) |
|---|---|---|---|---|
| Settings_Push (18) | `settingsPush` table vectors (codec cases, invalid values ignored per key, apply order and ET cap); Properties 9, 10 and 11 | Wear JVM: `SettingsInbox` with a fake Data Layer (push while idle, while in a Match, watch change after receipt, report after each change, `appliedSeq` deletes the item); phone JVM: `SettingsSync`. XCTest: the same with a fake `WCSession` wrapper | Roborazzi and XCUITest screenshots of the settings screen with a report, and with "Watch not connected" | Android: change Half Length on the phone with the Wear_App closed, open it, check the value and the report on the phone; during a demo Match the push stays pending and applies after Discard. Apple: the same with `applicationContext` |
| Live view (19) | `liveStatus` table vectors (builder fields per state script, triggers); Properties 12, 13 and 14 | Fake `MessageClient` / fake `WCSession`: lease open, keepalive, expiry, close; drop on a failed send with no retry | Screenshots of the live screen in Playing, Sideline, Break and "Watch not connected" | Watch in demo mode, phone live screen open: a status arrives within 12 s, a goal arrives at once, closing the screen stops the stream within 30 s |
| Heat_Map (20) | `heatMap` table vectors; Property 15 | — | Screenshots of the detail with a whole-Match and a one-Period Heat_Map, and "No route" | Covered by the sync and import end-to-end runs (detail opened) |
| FIT_Import (21) | `FitImportMapper` unit tests from hand-built `FitActivity` values; Property 16 | Phone JVM (Build_Host) and iOS XCTest (Mac): every fixture in `shared/fixtures/fit/` through the platform SDK against its expected record; not-Futbol, corrupt, truncated and over-limit (injected limit) cases; Property 17 (re-import replaces) against the companion store with an in-memory file system | Screenshots of an imported Match (list marker, detail) | Android instrumented test stubs the picker with Espresso-Intents (`intending(hasAction(ACTION_OPEN_DOCUMENT))` returning a fixture URI); iOS XCUITest launches with the debug-only argument `-FutbolImportFixture <name>`, which feeds the fixture through the same import path. The system picker UI itself is checked by hand once |

Preconditions of every end-to-end run: the Wear and phone emulators were paired once as in `docs/testing.md` (S5), and `scripts/android.sh` finds them by AVD name and never restarts them; on Apple, the simulator-only `wcd` shim is loaded in both simulators and the phone app is launched before any wait for delivery (S7), as in "Sync end to end".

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
- `do` vocabulary (Core method in brackets): `button` (`onButton`), `resumeTap`, `stopTap`, `endHalfConfirmed`, `endMatchConfirmed`, `fullTimeEndMatch`, `extraTime`, `penalties`, `kick` (`home`, `scored`), `undoKick`, `endShootoutConfirmed`, `summaryDone`, `save`, `discardConfirmed`, `resume`, `goal` (`home`), `undoGoal`, `lock` (`on`), `setting` (`key`, `value`, calls the matching `apply*`), `tick`, `appExit`; new platforms only: `recorderLost`, `recorderFails` (next `create`/`save`/`discard` returns false) and `restore` (replaces the controller with a fresh one built by `restore(entries, now)` from the `FakeJournal` entries at the step's `t`, then every `expect` key applies; `kind` `match`, targets exclude `garmin`, as for `recorderLost`). `journal.json` also uses a vector-level `journal` key (the entries to seed, in the `{t, do, args, m}` shape) and `endRecovered` as a `do`. Journal field names follow the vector vocabulary: `args` use `home`, `scored`, `on`, `key`, `value`; the Period-close entry adds `stats`; the kickoff entry adds `settings` and `epochMs`; a `maxHr` change is a `setting` entry.
- `expect` and `final` keys (all optional): `state`, `period`, `endReason`, `clockMs`, `stoppageMs`, `periodPlayingMs`, `totalPlayingMs`, `periodSidelineMs`, `totalSidelineMs`, `halftimeMs`, `summaryElapsedMs`, `alertCount`, `decidedCount`, `home`, `away`, `pens`, `locked`, `endHalfDue`, `isLastPeriod`, `offersExtraTime`, `breakKind`, `returns` (result of this step's call), `gps` (`on`/`off`), `alerts` (counts per cue), `recorder` (the lifecycle subsequence `create`, `start`, `stop`, `addLap`, `save`, `discard`), `facts` (Garmin: last values written to the FakeRecorder fields; new Cores: last `MatchFacts`), `periodStats` (listed fields only).
- Table kinds (no steps; `cases` array): `tap`, `swipe`, `back`, `consumesUnmapped`, `periods`, `format`, `scoreLine`, `units`, `hrZones`, `settingsLoad`, `settingsSet`, `shootout`, `present` (android and apple only: state script plus expected presenter model fields); decision 3 C, android and apple only: `settingsPush` (encoded push or report, expected decoded values or the failing rule, and the values after `PendingSettings.apply` on a given store), `liveStatus` (state script plus the expected Live_Status fields and the `LiveScheduler` send decisions at given times) and `heatMap` (Match_Record fixture path, selection, expected θ, frame and counts; see "Heat map").
- Strict parsing: unknown keys, unknown `do` values, a `t` that goes backwards or a missing `expect` target fail the vector with its file name and JSON pointer.

Initial vector set (Requirement 11.1): `regulation.json`, `sideline.json`, `end-paths.json` (one vector per end path with Resume), `summary-elapsed.json` (Stop, 60 s in the Save menu, Resume, Stop again; see Ports), `knockout-off-preservation.json`, `extra-time.json`, `shootout.json`, `score.json`, `length-changes.json`, `lock.json`, `input-tables.json`, `periods-format.json` (including the `hrZones` cases of Property 5), `settings.json`, `tour.json` (2 × 45 + 2 × 15 + a 10-Kick Shootout with Sideline stretches and goals; also the demo-mode script), plus `present-*.json`, `journal.json` and `recorder-lost.json` for the new Cores only, and for decision 3 C `settings-push.json`, `live-status.json` and `heat-map.json` (targets `android`, `apple`; they ship with `android` only from tasks 6.21 to 6.25, and the Apple_Core tasks of phase 9 add `apple` when they implement these kinds; user decision, 2026-12-13).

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
| Match_Record received by a companion | `MatchRecordValidator` (Core), called by the companion before storing | Required: `schema` = 1, `id` UUID, `app` in {`wear`, `watchos`, `garmin`}, `startEpochMs`/`endEpochMs` in 2020-01-01..2100-01-01, end ≥ start, end − start ≤ 6 h, `endReason` known for `wear`/`watchos` and null for `garmin`, `import.fitActivityId` (1..100 chars) present iff `app` is `garmin`, `settings` within the settings rules with `numPeriods` 2; `periods` 1..4 items numbered 1..k in order, non-overlapping within the Match, `durationMs` ≤ 6 h, `stoppageMs` ≤ `durationMs`, `playingMs` + `sidelineMs` ≤ `durationMs` + 1000; optional stats: distance 0..50,000 m, HR 20..250 with avg ≤ max, max speed 0..15 m/s, calories 0..10,000; `score` 0..255 each, present iff `scoreOn`; `shootout.home`/`away` 0..30, `shootout.kicks` ≤ 30 per team and, when present, its scored counts equal `home`/`away`; `kicks` required for `wear`/`watchos`; `route` and `hr` ≤ 30,000 items each, times within the Match and not decreasing; each `route` item has exactly 5 elements with lat −90..90, lon −180..180, accuracy 0..50 m (null allowed only for `garmin`) and `speedMps` 0..15 or null; file ≤ 4 MiB. Unknown keys are ignored (forward compatible within version 1). The validator walks the parsed JSON object tree and checks the numbered rules of `docs/match-record.md` in order 1..41, returning the first failing rule name (a wrong type is the rule of that field, not a decode error); only a record that passes is decoded into the typed model, and an optional key whose value is null counts as absent. | Whole record rejected with the first failing rule as the reason; reject message to the watch; logged at warning |
| Data Layer / WatchConnectivity messages | `DataLayerSync`, `PhoneListenerService`, `WatchSync`, `PhoneSync` | Path `/futbol/(match\|ack\|reject)/<uuid>`, `/futbol/settings/(push\|report)` or `/futbol/live/(open\|close\|status)`; ack/reject payload a known outbox id; userInfo with exactly `ack` or `reject` + `reason` (≤ 200 chars); application context with exactly `settingsPush` (phone to watch) or `settingsReport` (watch to phone), or empty; live message dictionaries with exactly `live` = `open` or `close`; `open`/`close` payloads empty | Ignored, logged at debug |
| Settings_Push and settings report (decision 3 C) | `SettingsPushCodec` (Core), on the watch for a push and on the phone for a report | ≤ 1 KiB, valid UTF-8 JSON, `schema` = 1, `kind` matches the channel, `seq`/`appliedSeq` 0..2100-01-01 in ms; known keys only (unknown keys ignored, D log); each value then checked by `SettingsModel` with the settings rules | Codec failure: whole message ignored, W. A value `SettingsModel` rejects: that key ignored, W naming the key (Requirement 18.4) |
| Live_Status (decision 3 C) | `LiveStatusCodec` (Core), on the Companion | ≤ 4 KiB, valid UTF-8 JSON, `schema` = 1, `seq` ≥ 0, `state` a known `MatchState`, `period` 1..4, `clockMs` and `playingMs` 0..6 h, `periodLengthMs` 1 min..60 min, `stoppageMs` ≤ `clockMs`, `home`/`away` 0..255 both or neither, `distanceM` 0..50,000 or null, `hr` 20..250 or null | Ignored, W naming the rule (Requirement 19.8) |
| Picked FIT file (decision 3 C) | `FitImporter` (Companion) and `MatchRecordValidator` (Core) | ≤ 8 MiB; FIT integrity check passes; `file_id.type` activity with ≥ 1 session; Garmin_App developer data id and fields (Futbol check); mapped record valid | "Import failed", or "Not a Futbol activity" for the Futbol check; nothing stored; W with the reason |
| Behaviour_Vectors | Generator and each Vector_Runner | Schema and strict parsing above | Test failure naming file and pointer |
| Match_Journal at launch | `MatchController.restore` | Each line parses; `t` not decreasing; first entry is a kickoff entry | Journal discarded, error logged, PreMatch |

Note on two limits above: the 1024-byte Settings_Push payload limit (`SettingsPushCodec.MAX_BYTES` in Android_Core, `SettingsPushCodec.maxBytes` in Apple_Core) and the 200-character reject-reason limit were chosen during implementation, not in the original design, and the user confirmed both.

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
| A Settings_Push never changes a Match in progress | Core `PendingSettings` (applies only when idle); `MatchService`/`MatchHost` call `applyPending()` after Save or Discard completes | The watch alone knows whether a Match is in progress (Requirement 18.5) |
| Live_Status is sent only under a live lease during a Match, and never queued | Core `LiveScheduler`; `LiveSender` keeps no backlog | Battery and Requirement 19.2, 19.3 |
| The Heat_Map is computed only on the phone, and the two Cores give the same grid | Core `HeatMap` (integer steps after projection), called only by the Companions; `heatMap` vectors | Requirement 20.2, 20.6 |
| Imported Matches are never written to a Health_Store | `HealthConnectWriter` skips `app` `garmin`; the iOS_Companion has no HealthKit access | Garmin Connect may already sync the activity (Requirement 21.6) |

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
| Platform ends the workout mid-Match | Wear `ExerciseEndReason` other than user end; HealthKit `didFailWithError` or unexpected `.ended` | No (session gone) | `onRecorderLost()` (journaled as `recorderLost`): Summary with `EndReason.LOST` and toast "Recording ended by the watch"; the Save menu offers Save and Discard, no Resume; nothing is queued for sync until the user chooses (Wear keeps a `held` outbox copy). Save builds the Match_Record (Wear) or runs `finalize()` with what the builder has, or a non-live `HKWorkoutBuilder` from the sample log if the builder is unusable (Apple). If the app is killed in this state, recovery finds no active workout and takes the "Recovery with no active platform workout" path with end reason LOST | E |
| Save (`finalize`) | Any step fails | Yes | `onSaveChosen()` false → "Save failed", stays in the Save menu; Save again resumes from the failed step (Wear: the outbox write is the step that can fail; ending the exercise is not awaited) | E |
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
| Settings_Push received (watch) | Codec failure | No (for that push) | Push ignored; no report change | W |
| Settings_Push applied (watch) | A value rejected by `SettingsModel` | Yes | That key ignored, the others applied; the report shows the resulting settings | W, naming the key |
| Settings_Push received during a Match | — | — | Kept pending; applied after Save or Discard completes | I |
| Settings send (companion) | Watch not reachable | Yes | Push kept by the Data Layer or the application context and delivered later; with no report yet, "Watch not connected" | D |
| Live_Status send (watch) | Not reachable, send fails | Yes | Status dropped, no retry; the next scheduled status is sent fresh | D |
| Live_Status receive (companion) | Invalid or out of order | Yes | Ignored; after 30 s with no valid status, "Watch not connected" and the clock stops | W (invalid), D (out of order) |
| FIT_Import | Over 8 MiB, decode or integrity error, not an activity, mapped record invalid | Yes | "Import failed", nothing stored | W |
| FIT_Import | Valid FIT activity without the Garmin_App developer fields | Yes | "Not a Futbol activity", nothing stored | I |
| FIT_Import storage | Disk error | Yes | "Import failed", existing Match unchanged (atomic write) | E |

Logging follows the Garmin `Log` levels (E/W/I/D). Release builds keep E, W and I; no route coordinates, HR values or scores are logged at any level in release builds (Requirement 15.4).

## Testing Strategy

### Per platform

| Implementation | Where | Unit and property | Vectors | UI / screenshots | Sensors | Health store | Sync |
|---|---|---|---|---|---|---|---|
| Garmin_App | Build_Host (Docker), Mac sim | Existing suite unchanged | Generated Monkey C tests in `run-tests-batched` | Existing tour | Existing | FIT check (existing) | — |
| Android_Core | Build_Host | Ported Garmin tests, seeded `Prng` port, ≥100 iterations; journal replay, record round-trip, builder-valid properties | Reads `shared/vectors` (system property `futbol.shared`) | — | Fakes | — | — |
| Wear_App | Build_Host: JVM; Mac: emulator | Adapter tests with fakes for Health Services callbacks, vibrator, prefs, files, Data Layer (Robolectric) | Through the Core | Roborazzi screenshots of every screen and overlay, round and square, from presenter fixtures (`./gradlew :wear:verifyRoborazziDebug`) | Emulator (Wear OS 7, API 37, arm64): Health Services synthetic data and the sensor panel; demo mode for fast UI tests | — (via companion) | Fake Data Layer; paired-emulator E2E |
| Android_Companion | Build_Host: JVM; Mac: phone emulator | Listener and writer tests with fakes; decision 3 C adapters and FIT fixtures (see "Testing the decision 3 C features") | Through the Core | Roborazzi | — | Instrumented test on a phone emulator (API 34+, Health Connect built in): grants only the six `WRITE_*` permissions with `adb shell pm grant` (no debug-only `READ_*` manifest: S8 read the app's own records back without any `READ_*`; `READ_EXERCISE_ROUTE` cannot be granted with `pm grant` on API 34), writes a fixture record, reads the session, laps, route and heart rate by client record id; repeats the write and checks no duplicate | Fake + E2E |
| Apple_Core | Build_Host (`swift` Docker image) and Mac | Ported Garmin tests, same properties as Kotlin | Reads `shared/vectors` (path from `#filePath`, override `FUTBOL_SHARED_DIR`) | — | Fakes | — | — |
| Watch_App | Mac | XCTest for adapters with fake HealthKit and location wrappers | Through the Core | XCUITest on the watchOS simulator: demo mode drives every end path and attaches a screenshot per screen. `scripts/apple.sh` picks the watch simulator by name (`Apple Watch Series 12 (42mm)`, override `SIM_UDID`), requires a running `DeviceHub` (or `Simulator`) process (Xcode 27 has no Simulator.app; Device Hub hosts the window), reaches Always On with Device Hub "Controls > Lock", and never erases the simulator (S1, S6) | Simulated route: scheme location `shared/fixtures/routes/pitch-loop.gpx` (and `xcrun simctl location`); HR and energy from the simulator's workout data where available (S6), else demo mode | After `HealthAuthSetupTest` (see HealthKit authorization in tests), XCTest finishes a 2 × 1 min real workout with Half Length 1, queries `HKWorkout` by `FutbolMatchId`, checks `.soccer`, 2 segment events, metadata and a route | Fake WC + paired-simulator E2E |
| iOS_Companion | Mac | XCTest for `PhoneSync` (ack queueing until `isPaired && isWatchAppInstalled`, re-queue on 7006) and storage; decision 3 C adapters and FIT fixtures | Through the Core | XCUITest list/detail screenshots | — | — | Fake + E2E: simulator E2E loads the simulator-only `wcd` shim (`apple/tools/wcd-shim/`) in both simulators, as `run-s7.sh` does, removes it on every exit path, and launches the phone app before waiting for delivery (S7: queued transfers are dropped without the shim, and the simulator does not wake the phone app in the background) |

### Demo mode

Debug builds only, enabled by a launch argument (`--es futbol.demo 1` intent extra on Wear, `-FutbolDemo` on Apple). It swaps in a `DemoTime` (real time plus a jump the script raises), `DemoMetrics` (from `shared/fixtures/hr/match-hr.csv` and the pitch route) and a `DemoRecorder` that logs instead of starting a workout, then runs the scripted Match from the `tour` vector (2 × 45 + 2 × 15 + a 10-Kick Shootout) in under 2 minutes. It is the equivalent of the Garmin `(:tour)` build; release builds compile it out (`BuildConfig.DEBUG`, `#if DEBUG`).

### HealthKit authorization in tests

Android grants permissions with `adb shell pm grant`. Apple has no equivalent for HealthKit: `xcrun simctl privacy` has no HealthKit service, and the authorization sheet would block an unattended XCTest.

- **Manual grant, the normal path (S6).** On watchOS 27.2 the HealthKit sheet is hosted by Carousel and its elements vanish between snapshot and tap, so no UI test can accept it. A one-time manual grant per simulator is a documented precondition in `docs/testing.md`: launch the Watch_App with `-FutbolRequestHealthAuth` (debug only; it calls `HKHealthStore.requestAuthorization` for the types in `HKRecorder.create`), tap Review, Turn On All including Workouts, and Allow (never X or Don't Allow, which gives `sharingDenied` until an erase). Requirement 13.6 allows this.
- **Setup UI test.** `FutbolWatchUITests/HealthAuthSetupTest` only reads the status: it launches the app and reads a debug label that shows `authorizationStatus(for: .workoutType())`, passes when it is `.sharingAuthorized`, and otherwise fails with "HealthKit authorization not granted: see docs/testing.md".
- **Order.** `scripts/apple.sh watch-test` and `watch-ui-test` run `HealthAuthSetupTest` first, with `-only-testing`, then the rest of the suites, including the `HKWorkout` read-back test. The read-back test is never skipped or stopped by the setup step; it checks the authorization status itself and fails with "HealthKit authorization not granted: see docs/testing.md" only when the grant is missing.
- **Persistence.** S6 showed the grant persists across test runs without an erase. Never erase the pinned simulator.
- **Location.** `xcrun simctl privacy <udid> grant location io.github.rrivaden.futbol.watchkitapp` before the run.

### Simulated sensors and what they prove

- Wear: Health Services synthetic data on a Wear OS 4+ emulator produces HR, location, distance and calories during an exercise (S4, Wear OS 7); speed is computed from the synthetic location, because `SPEED` is not a `SOCCER` capability there. If the synthetic location does not move, `SyntheticExerciseTest` asserts "--" for speed and says so in its output; the sensor panel switches capability sets (for example no GPS) and values. Instrumented test `SyntheticExerciseTest` starts a real Match, waits 30 s and checks that the Data Pages show non-"--" values, then removes HR capability and checks "--". Hardware button: `adb shell input keyevent KEYCODE_STEM_1`.
- Apple: the route GPX plays through Core Location; the workout builder in the simulator provides HR, active energy, basal energy and distance samples (all four confirmed by S6).
- Both: deterministic Core tests use fakes; emulator and simulator tests check wiring, not rules.

### Sync end to end

Before each phase sign-off: Wear emulator paired with a Google Play phone emulator, save a demo Match, check the companion list, the Health Connect record and the outbox deletion; then disconnect the phone without restarting its emulator (S5 precondition below; candidate: remove the phone's `adb forward` to `tcp:5601` and restore it afterwards, untested, so task 6.7 fixes the method or moves the case to the real-device checklist), save another, reconnect and check delivery. Apple: paired watch and iPhone simulators (`xcrun simctl pair`), same steps with `transferFile`. The decision 3 C runs ("Testing the decision 3 C features") use the same setup.

- **Android precondition.** The emulators were paired once as in `docs/testing.md` (S5: Google account and the Google Pixel Watch app on the phone emulator, Device Manager > Pair Wearable). `scripts/android.sh` finds the watch and the phone by AVD name (`adb -s <serial> emu avd name`, defaults `Wear_OS_XL_Round` and `Pixel_3a_API_34`), because Android Studio assigns new serials on each start; it names every `adb` call with `-s` and never stops or restarts a paired emulator.
- **Apple precondition.** Simulator E2E loads the simulator-only `wcd` shim in both simulators (as `run-s7.sh` does, removed on every exit path) and launches the phone app before waiting for delivery. Background wake-up of the phone app is on the real-device checklist. The shim moves from `spikes/s7-watchconnectivity/SimFix/` to `apple/tools/wcd-shim/` and is never linked into an app.

### Real-watch checklist (for later, Requirement 13.8)

Wear OS 4–6 (API 33–35): the permission table (`BODY_SENSORS` for heart rate), `startForeground(health)` after a sticky restart, and the `adb root` kill method; `SPEED` for `SOCCER` on real hardware; how often the system kills the process during a Match; Data Layer over Bluetooth and after the watch was out of range (lost-ack re-send); phone Doze; Double Tap on the hidden `.handGestureShortcut(.primaryAction)` button (untestable on the simulator, S6); the automatic watchOS relaunch after a kill (S6 tested a scripted relaunch only); WatchConnectivity background wake-up of the iOS_Companion without the simulator `wcd` shim (S7); the live match view's battery cost on the watch over a 2 × 45 Match with the view open; the system file picker with a real Garmin FIT file from the Downloads folder or the Files app; real GPS track and distance on a pitch; sweat, wet-screen and palm touches with and without the Lock; Hardware_Primary_Action (stem button, Double Tap) during play; haptic strength of each cue with the watch on the wrist; Always On and wrist-down alerts at 45:00; battery over a 2 × 45 match with extra time; the app surviving a 15-minute Halftime with no input; Health Connect and Health/Fitness display of a real Match; recovery after force-stopping the app mid-Match; crash recovery on Wear OS 4–6 and on a real watch (whether the exercise survives a `START_STICKY` restart or ends with `AUTO_END_PERMISSION_LOST` as on the API 37 emulator, "API 37 crash restart"); the time to recover after the system kills the app mid-Match (Wear `START_STICKY` restart, watchOS workout recovery) and whether the end-of-half alert still fires on time; the Ongoing Activity chip and returning to the app from the watch face.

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

**Mailbox actions.** The Mac's `mac-sim.sh --watch` gains fixed words: `android-emu-test`, `apple-core-test`, `watch-test`, `watch-ui-test`, `ios-test`. Each first rsyncs the Build_Host tree into `~/futbol-src` on the Mac over the existing ssh connection (the file list and limits in Trust below), then runs the matching `scripts/android.sh` or `scripts/apple.sh` command there, and uploads `results/<id>.txt` (pass/fail summary), the log and screenshots to `~/futbol-sim/results/<id>/` on the Build_Host. `scripts/sim-request.sh` accepts the new words, with a default timeout of 1800 s for them. Any other word is still rejected with `error: unknown action`. These build words are added in phase 0 (task 0.0, brought forward from task 3.4) so the agent can drive the Mac spikes; before phase 3 the scripts they call may not exist yet, and the action then reports the missing script as a failure. The watcher starts the Connect IQ simulator only when `screenshot` or `reload` first needs it (`--garmin` starts it at once). Every ssh, scp and rsync call has a time limit (`NET_TIMEOUT` 60 s, `BULK_TIMEOUT` 600 s), after which the shared ssh connection is reset (added after request `20261202-180441-3c5b92bf` hung); a result is uploaded as `.part`, renamed when complete, and re-sent until it arrives, and the action is not run again (details in `docs/testing.md`).

**Spike actions (phase 0 only).** Task 0.0 also adds the fixed words `spike-s1`, `spike-s4`, `spike-s5`, `spike-s6`, `spike-s7`, `spike-s8`. They follow the same sync and trust rules as the build words: accepted only with `--allow-build-actions`, the same rsync of the git file list into `~/futbol-src`, the same 1800 s default timeout. Each then runs `spikes/<dir>/run-<sN>.sh` from the synced tree (for example `spikes/s1-watch/run-s1.sh`, `spikes/s8-health-connect/run-s8.sh`) and uploads its summary, log and screenshots to `~/futbol-sim/results/<id>/` on the Build_Host. The spike throwaway projects therefore live under `spikes/` in the repository; `spikes/s1-watch` and `spikes/s8-health-connect` exist, and each remaining spike task creates its own directory and run script. Some spike steps stay manual: accepting the HealthKit sheet once per watch simulator (S1, S6) and pairing the Wear and phone emulators in Android Studio (S5). For these the run script waits for the step or ends with the summary `needs-user: <step>`, and the user repeats the action after doing it. The spike words are removed from `mac-sim.sh` and `sim-request.sh` at the phase 0 checkpoint (task 0.9), after which they are rejected with `error: unknown action`.

**Trust.** Today every Mailbox word runs fixed logic inside the Mac's own copy of `mac-sim.sh`. The new words (build words and spike words) run `scripts/android.sh`, `scripts/apple.sh`, `spikes/*/run-*.sh`, Gradle and Xcode build phases taken from the Build_Host tree, so anyone who can write to that tree can run code on the Mac under the user's account. This widens the trust the Mac places in the Build_Host, and the user turns it on knowingly:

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
| S3 Android on Linux | Record the Build_Host glibc (`ldd --version`, 2.26 today); command-line SDK (`aapt2`, `d8`), Gradle build of an empty Wear app and one Robolectric + Roborazzi test (native graphics) run natively on the Build_Host | Build and test pass natively | First: `tools/android-docker/` (Ubuntu 22.04, JDK 21, command-line SDK) wraps every Build_Host command of `scripts/android.sh`, as `tools/sim-docker` does for Garmin. Last resort: screenshots and builds move to the Mac |
| S4 Wear emulator | Wear OS arm64 image on the Mac (planned Wear OS 5; run on Wear OS 7, API 37, `android-37.0;android-wear-signed;arm64-v8a`, by user decision); `SOCCER` exercise with synthetic data delivers HR, location, speed, distance, calories within 30 s; `KEYCODE_STEM_1` reaches the activity; `HealthConnectClient.getSdkStatus()` on the watch (a direct Wear_App write path exists only if Health Connect is on the watch and no Android_Companion is chosen, Requirement 7.8); record whether `adb root` works on the image; kill the process mid-exercise with `adb root` + `kill -9`, or with `adb shell am crash io.github.rrivaden.futbol` if root is unavailable (task 5.12 uses the method recorded here), and record whether the `START_STICKY` restart's `startForeground(health)` succeeds or throws `ForegroundServiceStartNotAllowedException` | All five data types and the key arrive; the permission each data type needs is recorded (input to `DataTypes.forConfig`); the restart outcome is recorded | Missing types are computed in the adapter (distance and speed from location); if the restart's `startForeground` throws, Requirement 4.10 uses the notification path only ("Restart after process death (Wear OS)") |
| S5 Data Layer | Paired Wear + phone emulators, both APKs with `applicationId` `io.github.rrivaden.futbol` and signed with `android/debug.keystore`, the watch APK built on the Build_Host and the phone APK on the Mac; a 500 KB asset data item reaches a phone listener service while the phone app is not running; the ack message returns; `futbol_phone` capability is reported reachable | Delivered and acked | `ChannelClient` with the companion opened manually |
| S6 watchOS workout | `.soccer` session in the watch simulator; which builder types arrive; GPX route plays; the 1 Hz timer and haptics keep working with the simulator in Always On; with the session paused (as in the Summary and Save menu), Always On for 2 minutes keeps the 1 Hz timer running and the app is not suspended; `finishWorkout` result is queryable; `recoverActiveWorkoutSession` after killing the app; `HealthAuthSetupTest` accepts the HealthKit sheet; Double Tap fires a zero-opacity `.handGestureShortcut(.primaryAction)` button; HR samples arrive after `prepare()` and before `startActivity`; whether basal energy samples arrive | Workout saved and queryable, timer keeps running, HealthKit authorization granted by the setup test and still granted on a second run without simulator erase | Demo-mode metrics for UI tests; distance from route; if a paused session lets the app be suspended, keep the session running through the Summary and Save menu and pause it only at the start of `finalize()` (`timerTimeMs` is then diagnostic only, as stated in Ports); manual one-time HealthKit grant (see "HealthKit authorization in tests"); no Double Tap (F6/F18 rows updated); HR status `--` until kickoff; active kcal only |
| S7 WatchConnectivity | Paired simulators; `transferFile` watch → phone and `transferUserInfo` back | Both delivered | `sendMessage` while both apps are open, for tests only |
| S8 Health Connect | Phone emulator API 34+: `pm grant` of health permissions, insert a session with laps and route, read back by client record id, upsert; record whether reading back needs `READ_EXERCISE`, `READ_EXERCISE_ROUTE` and `READ_HEART_RATE` declared (if so, in a debug-only manifest for task 6.6) | Read back equals written, no duplicate | Manual permission grant in the test setup |
| S9 Vector generator | One handwritten vector → generated Monkey C test passes in `run-tests-batched` within the globals limit | Pass | Vectors for Garmin run as table tests only |

The Mac spikes (S1, S4, S5, S6, S7, S8) run through the Mailbox spike words ("Spike actions" under Build split), so task 0.0 comes before them.

### Spike results that changed this design

S3 (task 0.3) passed natively on the Build_Host; `tools/android-docker/` was not needed. Full record in `docs/testing.md`. Its findings drove two stack changes (user decisions, 2026-11-30):

- **compileSdk 37.1.** The throwaway Wear app (Gradle 9.9.3, AGP 9.5.3, Compose BOM 2026.11.01 / Compose 1.13.0, `androidx.core` 1.19.0, Wear Compose 1.7.2, `minSdk 33`, `targetSdk 36`) failed `checkDebugAarMetadata` until it compiled against API 37.1 with `compileSdk { version = release(37) { minorApiLevel = 1 } }`. The user chose the latest SDK over pinning older libraries to keep `compileSdk 36`. `minSdk` and `targetSdk` are unchanged.
- **JDK 21.** Robolectric 4.18.1 refused SDK 36 on Java 17 ("Android SDK 36 requires Java 21 (have Java 17)") and passed on a Java 21 test JVM. The Build_Host's system Corretto 17 is a headless JRE without `javac`, so Gradle needs a user-home JDK anyway. The user chose JDK 21 for the whole Android build and test chain instead of a 17 build with a 21 test toolchain; Android bytecode stays at target 17 (Java row of "Technology stack").

The Mac spikes (phase 0 checkpoint, task 0.9, 2026-12-06; all eight passed, full record and request ids in `docs/testing.md`) changed these sections:

- **S4 (Wear OS 7 by user decision; pass with the speed fallback).** Per-type permissions in `DataTypes.forConfig` and the manifest; speed computed from location in `HsMetrics` and the route; the kill with `am crash`; the sticky restart's `startForeground(health)` succeeds, so both restart paths stay; no Health Connect on the watch; Mac builds use Corretto 21 (Android Studio bundles JBR 25). Wear OS 4 to 6 (API 33–35) behaviour is untested; see the real-watch checklist.
- **S5 (pass as designed).** A data item with a 500 KB asset reached the force-stopped phone app in 709 ms and the ack returned; `futbol_phone` is reachable; `play-services-wearable` merges no `INTERNET`; one debug keystore gives the same certificate on both machines. No `ChannelClient` fallback and no "open the companion" step. Pairing is manual and the scripts find emulators by AVD name ("Sync end to end").
- **S6 (pass with the manual HealthKit grant).** The manual grant is the normal path ("HealthKit authorization in tests"); basal energy comes from the builder (`HKRecorder`, `HKMetrics`, Parity F9); S6 checked that the distance statistic is present, not that it grows, and on the simulator it stays near 0, so task 8.11 took the "distance from route" fallback (shown distance = larger of builder and route sums, see `HKMetrics`); the recovered builder needs a new data source (`AppDelegate`); no pause fallback; Double Tap is untestable on the simulator ("Input on watchOS"); the simulator is picked by name and Always On is reached with Device Hub "Controls > Lock".
- **S7 (pass with the simulator-only `wcd` shim).** Simulator E2E loads the shim and launches the phone app; `PhoneSync` queues acks until `isPaired && isWatchAppInstalled` and re-queues on 7006; no live message exceeds 64 KB.
- **S8 (pass).** No debug-only `READ_*` manifest; an equal `clientRecordVersion` overwrites (Health store mapping, Idempotency).

## Correctness Properties

New properties, implemented in both the Android_Core and the Apple_Core with a seeded generator and at least 100 iterations. The Garmin properties (Shootout, Periods, InputPolicy, Settings, Format, Units, PeriodStats, MatchController laps, end paths, Break invariants, Playing Time equivalence) are ported with their existing numbering in comments.

1. **Vectors pass**: every Behaviour_Vector targeting the Core gives its expected values. *Validates: Requirements 2.4, 11.4.*
2. **Journal round-trip**: for random intent sequences, `restore(journal)` gives the same state, Period, clock, Playing and Sideline time, score, Shootout and closed `PeriodStats` as the live controller. *Validates: Requirement 4.8.*
3. **Match_Record round-trip and validity**: for random finished Matches, the built record passes the validator and `decode(encode(r)) == r`; every shared valid fixture decodes, every invalid fixture is rejected with the fixture's stated rule. *Validates: Requirements 9.1, 9.6.*
4. **Settings round-trip with Max HR**: all keys including `maxHr` round-trip; invalid stored values load defaults. *Validates: Requirements 6.3, 6.6.*
5. **Zones from Max HR**: for every m in 100..230, `fromMaxHr(m)` equals `[(50m+50)/100, (60m+50)/100, (70m+50)/100, (80m+50)/100, (90m+50)/100, m]` (integer division, so round-half-up), the bounds are strictly ascending, and `zoneFor(hr)` on them is non-decreasing in `hr`, gives no zone below the first bound and zone 5 above m, as the Garmin `zoneFor`. The `hrZones` table vector pins m = 100 → `[50, 60, 70, 80, 90, 100]`, m = 185 → `[93, 111, 130, 148, 167, 185]`, m = 230 → `[115, 138, 161, 184, 207, 230]`. *Validates: Requirement 6.3.*
6. **Recorder lost**: from any in-Match state, `onRecorderLost()` reaches Summary with `LOST`, freezes Elapsed, and the Save menu offers no Resume (edges per "Match_Journal and recovery"; the Core rejects Resume while the end reason is `LOST`). *Validates: Requirement 4.9.*
7. **Overlay events once**: each end-of-half alert and each change to a Decided Shootout produces exactly one banner event. *Validates: Requirement 2.1 (F5, F16).*
8. **Text parity**: every id in Strings_Table list (a) has the text of the same id in `strings.xml`, no id of list (b) is defined in `Strings`, every id of list (c) has its table text, and every `strings.xml` id is in list (a) or (b). *Validates: Requirements 2.5, 11.7.*

Decision 3 C properties. Properties 9 to 16 run in both Cores with the same generator rules; Property 17 runs in the unit tests of both Companions (Android JVM on the Build_Host, iOS XCTest on the Mac), because the store is companion code:

9. **Settings_Push round-trip**: for any partial map of valid settings values and any `seq`, `decode(encode(push))` equals the push, and the same holds for any full report. *Validates: Requirement 18.7.*
10. **Settings apply**: for any store, any push with a random mix of valid and invalid values, and any set of keys changed on the watch after the push was received, `PendingSettings.apply` leaves every invalid key and every watch-changed key at its previous value, sets every other key to the pushed value (with the ET cap rule applied after Half Length), and the resulting settings pass `SettingsModel` validation and equal the report. *Validates: Requirements 18.4, 18.6.*
11. **A push never alters a Match in progress**: for any intent sequence and a push received at any step between kickoff and Save or Discard, the read model at every step equals the one of the same sequence without the push, and after Save or Discard completes the settings equal the result of Property 10. *Validates: Requirement 18.5.*
12. **Live_Status from the read model, round-trip and valid**: for any reachable Match state, the status built by `LiveStatusBuilder` has the Period, clock, Stoppage, score, Playing Time, Sideline flag, distance and HR of the watch's read model and `DataPageModel` inputs at that moment, passes the Live_Status validation rules, and `decode(encode(s)) == s`; every mutated status outside a limit is rejected. *Validates: Requirements 19.7, 19.8.*
13. **Live scheduling**: for any timeline of ticks, intents and lease `open`/`close` messages, `LiveScheduler` sends only while a Match is in progress and the lease is valid, sends at every immediate event (score, Sideline flag, Period start or end, Kick, Summary entry) and whenever 10 s passed since the last send, and never otherwise. *Validates: Requirements 19.1, 19.2.*
14. **Live view clock**: for any valid status and any time since receipt Δ, `LiveView.present` shows the clock at `clockMs + Δ` when `clockRunning` and `clockMs` otherwise while Δ < 30 s, and "Watch not connected" with the clock stopped when Δ ≥ 30 s; missing values show "--". *Validates: Requirements 19.4, 19.5.*
15. **Heat_Map invariants**: for any Match_Record with route items and Periods, the counts of a selection sum to the number of route items inside the selected Periods, the whole-Match grid equals the cell-wise sum of the per-Period grids, every frame point lies inside the frame, and the frame (size and θ) is the same for every selection. *Validates: Requirements 20.1, 20.3, 20.4.*
16. **FIT mapping validity**: for any generated `FitActivity` with the Garmin_App developer data id and fields, `FitImportMapper` gives a record that passes `MatchRecordValidator`, has one Period per lap in lap order and the facts of the developer fields; for any activity without them it gives the "Not a Futbol activity" result. *Validates: Requirements 21.2, 21.3.*
17. **Import idempotence**: for any sequence of imports of activities drawn from a small set of `fitActivityId`s, the store holds exactly one Match per `fitActivityId`, with the content of the last import and the id of the first. *Validates: Requirement 21.5.*

## Risks

- **Three Cores drift.** Mitigated by vectors run on every build of every Core, the parity checklist, and the rule that a behaviour change lands first as a vector against the Garmin core.
- **Simulators do not behave like watches** (sensor data, background scheduling, haptics). Mitigated by spikes, by keeping rules in fakes-tested Cores, and by the real-watch checklist.
- **Paired-emulator setup is manual and fragile** (Play image, Google sign-in, pairing assistant). Mitigated by adapter tests with fakes on every run; E2E only at phase sign-off.
- **Wear OS may refuse a foreground restart after process death.** S4 (Wear OS 7): the restart's `startForeground(health)` succeeds, so Requirement 4.10's first sentence stands; API 33–35 is untested (real-watch checklist). Where a restart is refused, the end-of-half alert is missed after the system kills the app until the user opens it from the "Match recovered" notification. The same path applies when the user granted only location (no foreground type is left for a background restart). If `POST_NOTIFICATIONS` is also denied, the notification is not shown and the user has no cue until they open the app. Mitigated by the Match_Journal (no Match data is lost) and by the real-watch checklist measuring how often this happens.
- **Requirement 4.10 on API 37: a system restart ends the Match as LOST** (user decision 2026-12-12, evidence request `20261212-182007-5defbdab`). The restart itself succeeds (`startForeground(health)`), but Health Services ends the exercise about 5.5 s later with `AUTO_END_PERMISSION_LOST` because the restarted service has no location foreground type. The Match does not continue as Requirement 4.10's first sentence describes; it takes the Requirement 4.9 path (Summary with LOST, data recorded so far kept as a `held` record, Save or Discard). Accepted by the user; `ACCESS_BACKGROUND_LOCATION` is not requested. Force-stop and reopen keeps full recovery. The real-watch checklist checks crash recovery on Wear OS 4–6 and on a real watch.
- **Health Connect background writes may be refused.** Mitigated by writing pending records when the companion is in the foreground.
- **Platform API changes** (Wear OS 6 permissions, watchOS releases). Mitigated by pinned versions and minimum OS levels.
- **Live view battery cost** (decision 3 C). Messages every 10 s keep the watch radio busy while the phone view is open. Mitigated by the 30 s lease (a closed or killed phone app stops the stream), statuses of about 300 bytes, no queueing, and a battery check on the real-watch checklist.
- **Heat_Map grids differ between the Cores** through last-bit differences of `cos`/`atan2` between the JVM and Darwin or Glibc. Mitigated by rounding to integer centimetres and fixed-point trigonometry, so only an exact rounding boundary can differ, and by the `heatMap` vectors on every build of both Cores.
- **FIT SDK dependency** (decision 3 C). Garmin FIT SDK releases can change decoded types or Swift package requirements. Mitigated by pinned versions, by keeping the SDK in the Companion targets only (the Cores take the neutral `FitActivity`), and by the shared FIT fixtures with expected records.

## Backlog (not in this phase)

Sprint estimates and other derived stats beyond the Heat_Map; tiles and complications; Apple Watch Ultra Action button through App Intents; localization; store publishing; generating the three string tables from one source.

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
| 10 | Decision 3, Android_Companion, iOS_Companion, Companion extensions (decision 3 C) |
| 11 | Decision 2, Strings, Behaviour_Vector format, Generated Monkey C tests |
| 12 | Decision 2 option A |
| 13 | Testing Strategy (including HealthKit authorization in tests), Spikes |
| 14 | Technology stack, Build split and automation (Trust), Spike S3 |
| 15 | Permissions, Invariants, Error Handling (logging), Companion extensions (transports, file picker, logging) |
| 16 | Threading and the tick, Validation rules |
| 17 | Decisions (17.4: decision 2 A and decision 3 C recorded 2026-12-06), Spikes, Spike results that changed this design |
| 18 | Companion extensions: Settings editing from the phone; Settings keys; Validation rules (Settings_Push); Parity C1; Properties 9 to 11 |
| 19 | Companion extensions: Live match view; Presenters (`LiveStatus`, `LiveViewModel`); Validation rules (Live_Status); Parity C2; Properties 12 to 14 |
| 20 | Companion extensions: Heat map; Presenters (`HeatMapModel`); Parity C3; Property 15 |
| 21 | Companion extensions: Garmin FIT import; Match_Record (imported records); Validation rules (picked FIT file); Parity C4; Properties 16 and 17 |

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
