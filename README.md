# Futbol

Futbol records a player's football (soccer) match on a watch: Periods with a Match Clock and Stoppage Time, On pitch / Sideline time, live Data Pages, optional score and Position, Knockout matches with Extra Time and a penalty Shootout, a Summary, and Save / Discard / Resume.

The app started as a Garmin Connect IQ watch app. It is being ported, with the same features, to Wear OS and Apple Watch, each with a phone companion. The spec for the port is in [`.kiro/specs/multi-platform-watch-apps/`](.kiro/specs/multi-platform-watch-apps/) (`requirements.md`, `design.md`, `tasks.md`).

Decisions taken by the user (recorded in `requirements.md` and `design.md`):

- Decision 1: two fully native app families. Kotlin for Wear OS and the Android companion, Swift for watchOS and the iOS companion. No source is shared between Garmin, Android and Apple. Within each family the watch app and the companion share one core library.
- Decision 2 A: the Garmin app lives in `garmin/`.
- Decision 3 C: extended companions (match history and detail, Health Connect on Android, settings pushed to the watch, live match view, heat map, Garmin FIT import).

The three families share specs, behaviour vectors, the Match_Record schema and test fixtures in `shared/`, not source.

## The apps

| App | Folder | Language | Target |
|---|---|---|---|
| Garmin watch app | `garmin/` | Monkey C | vívoactive 3 Music (`vivoactive3m`), Connect IQ SDK 9.3.0 |
| Wear OS app (Wear_App) | `android/wear` | Kotlin, Compose | Wear OS, minSdk 33 |
| Android companion (Android_Companion) | `android/phone` | Kotlin, Compose | Android, minSdk 29 |
| Android core (Android_Core) | `android/core` | Kotlin (JVM library) | used by `wear` and `phone` |
| Apple Watch app (Watch_App) | `apple/FutbolWatch` | Swift, SwiftUI | watchOS 10 |
| iOS companion (iOS_Companion) | `apple/FutbolPhone` | Swift, SwiftUI | iOS 17 |
| Apple core (Apple_Core) | `apple/FutbolCore` | Swift package | used by `FutbolWatch` and `FutbolPhone` |

The Garmin core (`garmin/source/core`) is the reference. The expected values in the behaviour vectors (`shared/vectors/`) come from it, and the Android and Apple cores must produce the same values.

## Features at a glance

Scope per app, from the design. Which test proves each feature on each platform is in [`shared/parity.md`](shared/parity.md).

| Feature | Garmin | Wear OS | Apple Watch | Android companion | iOS companion |
|---|---|---|---|---|---|
| Match timing (Periods, Match Clock, Stoppage Time, alerts) | yes | yes | yes | shown in detail | shown in detail |
| Extra Time | yes | yes | yes | shown in detail | shown in detail |
| Penalty Shootout | yes | yes | yes | shown in detail | shown in detail |
| Sideline (On pitch / Sideline, Playing Time) | yes | yes | yes | shown in detail | shown in detail |
| Score, Lock, Summary, Save / Discard / Resume | yes | yes | yes | score in list and detail | score in list and detail |
| Health store save | FIT activity (Garmin Connect) | Health Services exercise, then Health Connect through the companion | HealthKit workout | writes Health Connect | no (the watch writes HealthKit) |
| Match sync (Match_Record to the phone) | no | sends | sends | receives, history and detail | receives, history and detail |
| Settings pushed from the phone | no | receives | receives | edits and pushes | edits and pushes |
| Live match view | no | sends status | sends status | shows | shows |
| Heat map | no | no | no | yes | yes |
| Garmin FIT import | no | no | no | yes | yes |

Notes:

- Number of Periods is fixed at 2 on every watch; the cores support 1 to 4.
- The heat map is drawn on a plain pitch outline with no map tiles. The Wear and phone apps do not request the `INTERNET` permission (Requirement 15).
- Imported FIT matches are never written to Health Connect (Requirement 21.6).

## Repository layout

```
garmin/              Connect IQ app: manifest.xml, monkey.jungle, tour.jungle
  source/            core/ (reference core), platform/, ui/, FutbolApp.mc
  resources/         drawables/, fit/, strings/
  test/              Run No Evil tests; Vec*Test.mc are generated from shared/vectors (git-ignored)
android/             Gradle project (settings.gradle.kts: :core, :wear, :phone)
  core/              Android_Core
  wear/              Wear_App
  phone/             Android_Companion
  debug.keystore     shared debug signing key (debug only)
apple/               project.yml (XcodeGen), Package.swift (Linux check harness)
  FutbolCore/        Apple_Core (Swift package)
  FutbolWatch/       Watch_App (Logic/, Platform/, UI/)
  FutbolPhone/       iOS_Companion (Logic/, Platform/, UI/)
  FutbolWatchTests/, FutbolWatchUITests/, FutbolPhoneTests/, FutbolPhoneUITests/
  tools/             wcd-shim/ (simulator-only WatchConnectivity shim for `scripts/apple.sh sync-e2e`)
shared/
  vectors/           Behaviour_Vectors and vector.schema.json
  schema/            match-record.schema.json
  fixtures/          match records, FIT files, routes, HR samples
  parity.md          parity checklist (which test proves each feature)
scripts/             build.sh (Garmin), android.sh, apple.sh, vectors.sh,
                     mac-sim.sh (Mac watcher), sim-request.sh (Mailbox client), lib/
tools/               vectorgen/, fit-check/, match-report/, fit-fixtures/, sim-docker/
docs/                setup.md, testing.md, match-record.md, fit-schema.md, baseline-garmin.md
spikes/              phase 0 spike projects (S1, S4 to S8; index in spikes/README.md), kept as records; not built by CI, not maintained
.github/workflows/   ci.yml
developer_key.*      Garmin signing key (git-ignored)
bin/                 build output (git-ignored)
```

## Build and test

Run every command from the repository root. Toolchains and machine setup are in [`docs/setup.md`](docs/setup.md); test details, simulators, emulators and checkpoints are in [`docs/testing.md`](docs/testing.md). `scripts/<name>.sh help` lists every command of a script and its environment variables.

The Linux machine (the Build_Host) builds and tests everything that does not need macOS or an emulator. A Mac runs the watchOS and iOS builds and every simulator or emulator test.

On the Build_Host:

- `scripts/build.sh key`: create the Garmin developer key once (never overwrites one).
- `scripts/build.sh release`: Garmin release build, `bin/futbol.prg`.
- `scripts/build.sh run-tests-batched`: Garmin tests, headless in Docker (`run-tests` runs them in one batch).
- `scripts/build.sh tour-shots`: Garmin screenshot tour.
- `scripts/vectors.sh check`: check the shared vectors and Match_Record fixtures.
- `scripts/vectors.sh gen`: generate the Garmin vector tests, `garmin/test/Vec<Name>Test.mc` (the Garmin test builds do this themselves).
- `scripts/android.sh core-test`: Android_Core JVM tests.
- `scripts/android.sh jvm-test`: Wear and phone JVM tests (Robolectric).
- `scripts/android.sh shots`: Roborazzi screenshots against the committed baselines (`shots record` writes new ones).
- `scripts/android.sh lint`: Android lint and the merged-manifest `INTERNET` check.
- `scripts/android.sh assemble`: both debug APKs.
- `scripts/apple.sh core-test-docker`: Apple_Core tests in the `swift` Docker image.
- `node tools/fit-check/check.mjs --self-test` and `node tools/match-report/report.mjs --self-test`: FIT tool self-tests.

On the Mac (by hand, or from the Build_Host through the Mailbox word in brackets):

- `scripts/android.sh emu-test` (`android-emu-test`): instrumented tests on the Wear and phone emulators.
- `scripts/apple.sh core-test` (`apple-core-test`): Apple_Core tests with Xcode's Swift.
- `scripts/apple.sh watch-build`: build the Watch_App and its test bundles.
- `scripts/apple.sh watch-test` (`watch-test`): Watch_App XCTest on the watch simulator.
- `scripts/apple.sh watch-ui-test` (`watch-ui-test`): Watch_App XCUITest.
- `scripts/apple.sh ios-test` (`ios-test`): iOS_Companion XCTest and XCUITest.
- `scripts/apple.sh sync-e2e` (`sync-e2e`): watch-to-phone sync end to end on the paired simulators.
- `~/futbol-sim/mac-sim.sh --watch --allow-build-actions`: start the Mailbox watcher.

Scripts that run on the Mac must stay compatible with macOS `/bin/bash` 3.2; `docs/setup.md` shows how to check them under bash 3.2 in Docker. There is no physical Wear OS watch or Apple Watch: the new apps are tested on emulators and simulators only.

## The Mailbox

The Build_Host cannot reach the Mac, so the Mac connects out to it. `scripts/sim-request.sh <word>` on the Build_Host leaves a request in `~/futbol-sim/requests/<id>.req`; the watcher on the Mac (`scripts/mac-sim.sh --watch`) picks it up on its next poll, runs one action from a fixed list, and uploads the result to `~/futbol-sim/results/<id>.txt` and `~/futbol-sim/results/<id>/`. Build words (`android-emu-test`, `apple-core-test`, `watch-test`, `watch-ui-test`, `ios-test`, `sync-e2e`) work only when the watcher was started with `--allow-build-actions`; they copy the Build_Host's tree to `~/futbol-src` on the Mac and run a fixed script there. While an action runs, its live log is only on the Mac, in `~/futbol-sim/results/<id>/action.log`; the Build_Host sees the pending request until the action ends. The words, the trust model and the device rules are in [`docs/testing.md`](docs/testing.md) ("Mailbox build actions and trust").

## CI

[`.github/workflows/ci.yml`](.github/workflows/ci.yml) uses no secrets.

- The `linux` job runs on every push: vectors and fixtures, the Node tool self-tests, the Mac script tests under the runner's bash and bash 3.2, Android core, JVM, screenshot and lint checks, Apple_Core tests and the Watch_App and iOS_Companion Logic Linux harness (`apple/Package.swift`) in the `swift` Docker image.
- The `macos` job runs only by hand ("Run workflow"): Apple_Core, the Watch_App unit tests (without the HealthKit grant tests) and `ios-test` on the runner's simulators.
- Garmin is not built in CI: the Connect IQ SDK download needs a Garmin account, and the developer key is never committed.

What CI leaves to the Mac is listed in [`docs/testing.md`](docs/testing.md) ("CI").

## Status and parity

[`shared/parity.md`](shared/parity.md) has one row per feature (F1 to F28 from the Garmin app, G1 to G5 Garmin-only items, C1 to C4 companion features) and one column per core and app. A cell holds the test that proves the row on that platform, or `n/a` with the design's reason. Open cells are `[ ]`. The task list with progress is [`.kiro/specs/multi-platform-watch-apps/tasks.md`](.kiro/specs/multi-platform-watch-apps/tasks.md).

## Garmin app details

### Prerequisites

- Connect IQ SDK 9.3.0, selected in the SDK Manager (`~/.Garmin/ConnectIQ/current-sdk.cfg`), or `monkeyc` on `PATH`.
- The `vivoactive3m` device files, downloaded in the SDK Manager.
- Java, for `monkeyc`; Docker, for the headless tests; `openssl`, for `scripts/build.sh key`.

`scripts/build.sh release` and `scripts/build.sh test` typecheck at `-l 2` and print the `.prg` size against the memory budget. `scripts/build.sh run-tests` builds the test `.prg` and runs it headless in a Docker image (Ubuntu 22.04 and Xvfb, SDK mounted read-only). It exits non-zero unless every test passes. `SIM_READY_TIMEOUT` (default 60 s) limits the simulator start and `TEST_TIMEOUT` (default 900 s) the test run.

### Run in the Mac simulator

`scripts/mac-sim.sh` runs on the Mac. It reaches the Build_Host over ssh and scp; the Build_Host never connects to the Mac. Set `DEVDESK` to the Build_Host's ssh destination before every run, for example `export DEVDESK=user@buildhost`. `REMOTE_DIR` (default `workplace/futbol-garmin-app`, relative to the remote home) sets the project path.

One-time setup on the Mac, and again after each change to the script:

```
mkdir -p ~/futbol-sim
scp <buildhost>:workplace/futbol-garmin-app/scripts/mac-sim.sh ~/futbol-sim/ && chmod +x ~/futbol-sim/mac-sim.sh
```

Modes:

```
~/futbol-sim/mac-sim.sh             # build on the Build_Host, download bin/futbol.prg, run it on vivoactive3m
~/futbol-sim/mac-sim.sh --no-build  # download and run the last build
~/futbol-sim/mac-sim.sh --watch     # Mailbox; the simulator starts on the first screenshot or reload request
~/futbol-sim/mac-sim.sh --watch --garmin  # start the simulator at once and reload every new build
```

In watch mode the script also:

- saves each `monkeydo` run's log as `~/futbol-sim/logs/sim-<YYYYmmdd-HHMMSS>.log` and uploads it to the Build_Host under the same name and as `~/futbol-sim/logs/latest.log` (follow it with `tail -F`);
- uploads `.fit` files the simulator saves to `~/futbol-sim/fit/` on the Build_Host and makes a match report for each (`OPEN_REPORTS=1` opens it in the browser);
- answers the Garmin Mailbox words: `ping`, `screenshot`, `upload-fit`, `upload-logs`, `report-latest`, `reload`.

`--no-upload` turns off log, FIT and report uploads and the Mailbox. The first `screenshot` asks for macOS Screen Recording permission for the terminal; grant it and restart the terminal and the watcher. The first `screenshot` or `reload` starts the simulator and can take a minute, so send it with `--timeout 120`. Time limits and connection handling are in [`docs/testing.md`](docs/testing.md).

### Sideload

1. Connect the watch over USB. It mounts over MTP (on macOS use Android File Transfer or OpenMTP).
2. Copy `bin/futbol.prg` into `GARMIN/APPS` on the watch.
3. Eject the watch, unplug it, and start Futbol from the app list.

### Verify on the watch

The simulator could not check these. The design lists a fallback for each.

- Which key event the button sends (`KEY_ENTER` or `KEY_START`).
- The hold gesture, swipe right and the lock.
- The back override in the `Menu2` menus.
- The view pop order after a `Confirmation`.
- Real font sizes and layout fit on every page and the Summary.
- GPS and HR status on the pre-match screen.
- HR zones read through `UserProfile`.
- Tone support (`Attention.playTone`).
- The memory peak after a full 2 × 45 min match with Halftime, stoppage and at least 3 substitution pauses (see Memory budget).
- The FIT check: Export Original from Garmin Connect, run `tools/fit-check`, and check the map in Garmin Connect on Android. Repeat this and the match check after any change to recording code.

### Memory budget

Requirement 10.5 of the Garmin spec caps peak memory at 75% of the watch-app limit: 786,432 bytes of the 1,048,576-byte `memoryLimit` in `~/.Garmin/ConnectIQ/Devices/vivoactive3m/compiler.json`.

- `scripts/build.sh release` and `scripts/build.sh test` print the `.prg` size against the budget and a `WARNING` above 90% of it. The check never fails the build; the `.prg` size is only a proxy.
- Debug builds log `I/FutbolApp: mem peak <bytes> used <bytes>` once a minute. Read the peak after a full 2 × 45 minute run in the simulator, or from `GARMIN/APPS/LOGS/<APP>.TXT` on the watch.

### Logging

`Log.e/w/i/d(tag, msg)` prints `E/`, `W/`, `I/` or `D/<tag>: <msg>` with `System.println`. `D/` lines print only in debug builds.

### FIT check

`tools/fit-check/check.mjs` decodes a FIT file from the watch with `@garmin/fitsdk` 21.218.0 and checks it against [`docs/fit-schema.md`](docs/fit-schema.md). It needs Node.js 18 or later.

```
cd tools/fit-check && npm ci && cd -
node tools/fit-check/check.mjs <file.fit> [--periods N] [--score on|off]
```

- `--periods N`: Periods played. Default: the number of distinct `period` values on the laps.
- `--score on|off`: whether score tracking was on at match start.

Each check prints PASS, FAIL or INFO with a reason. The exit code is 0 if all pass, 1 if any fail, 2 for a usage or read error. Garmin Connect shows the developer fields only for apps installed from the Connect IQ Store; a sideloaded `.prg` still writes them, so check them with this tool.

### Match report

`tools/match-report/report.mjs` turns one FIT file into one self-contained HTML page: header with date, score and position, totals, one card per half, the GPS route as a line, and HR and speed charts. The page loads nothing from the network. Reports are written with mode 600.

```
cd tools/match-report && npm ci && cd -
node tools/match-report/report.mjs <file.fit> [-o out.html] [--units metric|statute]
```

`mac-sim.sh --watch` makes a report after every FIT upload, in `~/futbol-sim/reports/<name>.html` on both machines. `scripts/sim-request.sh report-latest` does the same for the newest uploaded FIT file.
