# Testing

This file is the reference for testing the four apps: what runs where, the Mailbox between the Build_Host and the Mac, emulator and simulator setup, the manual HealthKit grant, the real-watch checklist, CI, and the results of every checkpoint. The spike records (phase 0) are at the end. Toolchain installation is in [`docs/setup.md`](setup.md).

Contents:
1. [What runs where](#what-runs-where)
2. [Mailbox](#mailbox)
3. [Emulator and simulator setup](#emulator-and-simulator-setup)
4. [The one-time HealthKit grant (manual, per simulator)](#the-one-time-healthkit-grant-manual-per-simulator)
5. [Real-watch checklist](#real-watch-checklist)
6. [CI](#ci)
7. [Test reference](#test-reference)
8. [Results](#results)
9. [History](#history)
10. [Spike records (phase 0)](#spike-records-phase-0)

There is no physical Wear OS watch or Apple Watch. Every test runs on an emulator, a simulator, or the JVM and Swift hosts. Whatever only a real watch can show is in the [real-watch checklist](#real-watch-checklist).

## What runs where

The Build_Host is Linux (Amazon Linux 2, x86_64, no `/dev/kvm`). It builds and runs everything that needs no device. The Mac (Apple M2 Pro, 16 GB, macOS 26) runs the Android emulators, the Apple simulators and the Connect IQ simulator window. The Build_Host cannot reach the Mac, so Mac work goes through the [Mailbox](#mailbox). Run every command from the repository root. `scripts/<name>.sh help` lists every command and its environment variables.

### Build_Host (Linux)

Durations are from the last logs in `bin/` with a warm Gradle cache; a cold run takes minutes. "Not recorded" means no log kept a time.

| Command | Module | Duration seen | Prerequisites |
|---|---|---|---|
| `scripts/build.sh release` | Garmin_App (`bin/futbol.prg`, vivoactive3m) | not recorded | Connect IQ SDK 9.3.0 in `CIQ_HOME`, `developer_key.der` (setup.md) |
| `scripts/build.sh run-tests-batched` (or `run-tests`) | Garmin_App unit tests; runs `scripts/vectors.sh gen` first | not recorded | SDK, Docker image `futbol-ciq-sim:9.3.0` |
| `scripts/build.sh tour`, `tour-shots` | Garmin screenshot tour (`~/futbol-sim/tour`) | not recorded | SDK, Docker |
| `scripts/vectors.sh check` (`gen`) | `shared/vectors/`, `shared/fixtures/match-record/` | not recorded | Node.js |
| `node tools/vectorgen/gen.mjs --self-test` | vector generator | not recorded | Node.js |
| `node tools/fit-check/check.mjs --self-test`, `node tools/match-report/report.mjs --self-test`, `node tools/fit-fixtures/gen.mjs --self-test` | FIT tools | not recorded | `npm ci` in each tool folder |
| `scripts/android.sh core-test` | Android_Core (`:core`); also writes the Android records `shared/fixtures/match-record/generated/generated-NNN.json` | 16 s | Corretto 21, Android SDK (compileSdk 37.1) |
| `scripts/android.sh jvm-test` | Wear_App and Android_Companion, Robolectric | 9 s | as above |
| `scripts/android.sh shots` (`shots record`) | Roborazzi screenshots (verify or record) | 52 s | as above |
| `scripts/android.sh lint` | lint of `:wear` and `:phone`, merged-manifest INTERNET check | 37 s | as above |
| `scripts/android.sh assemble` | both debug APKs | 8 s | as above |
| `scripts/apple.sh core-test-docker` | Apple_Core (`apple/FutbolCore`); also writes the Apple records `generated/apple-p3-NN.json` | not recorded | Docker, `swift:6.4.2-bookworm` |
| `scripts/apple.sh cross-core-test-docker` (`cross-core-test` with a local Swift) | Apple_Core decodes the Android records (task 7.7, see "Cross-core record check") | not recorded | `scripts/android.sh core-test` run first |
| `scripts/android.sh cross-core-test` | Android_Core decodes the Apple records (`:core:crossCoreTest`, task 7.7) | not recorded | `scripts/apple.sh core-test-docker` run first |
| Watch_App Linux harness (command in "Watch_App tests (phase 8)") | Foundation-only Logic of the Watch_App and the iOS_Companion (`apple/Package.swift`) | not recorded | Docker, same image |
| `bash scripts/lib/test-mac-devices.sh`, `test-android-select.sh`, `test-apple-select.sh`, `test-apple-live.sh` | Mac script libraries with fake binaries | not recorded | local bash and `bash:3.2` in Docker (setup.md, real path mount) |
| `scripts/sim-request.sh <word>` | Mailbox requester | the action's time | the Mac watcher running |

### Mac (Mailbox words)

Durations are whole actions as `action.log` reports them (`# exit <rc> after <N>s`): sync, build and tests. Every build word needs the watcher started with `--allow-build-actions`.

| Word | Runs on the Mac | Module | Duration seen | Prerequisites |
|---|---|---|---|---|
| `apple-core-test` | `scripts/apple.sh core-test` | Apple_Core with Xcode's Swift (without the cross-core test; the Mac `cross-core-test` has no Mailbox word) | 55 to 71 s | Xcode 27.2 |
| `watch-test` | `scripts/apple.sh watch-test` | `HealthAuthSetupTest`, then `FutbolWatchTests` | 263 to 538 s when passing | XcodeGen, pinned watch simulator, [HealthKit grant](#the-one-time-healthkit-grant-manual-per-simulator), Device Hub |
| `watch-ui-test` | `scripts/apple.sh watch-ui-test` | `HealthAuthSetupTest`, then `FutbolWatchUITests` (without `SyncE2EUITests` and `D3cE2EUITests`) | 610 to 1146 s when passing (273 s in phase 3, with fewer tests) | as `watch-test` |
| `ios-test` | `scripts/apple.sh ios-test` | `FutbolPhoneTests` and `FutbolPhoneUITests` (without `SyncE2EUITests` and `D3cE2EUITests`), or `apple/ios-test.select` | full run 486 to 575 s; a 2-step selection 377 s | the watch's paired iPhone simulator; first resolve of the FIT Swift SDK from GitHub |
| `sync-e2e` | `scripts/apple.sh sync-e2e` | paired-simulator sync and decision 3 C (`SyncE2EUITests`, `D3cE2EUITests`), steps of `apple/e2e.select` | 649 s (5 steps), 780 s (8 steps); D3-C requests not recorded as whole actions | pairing, HealthKit grant, `wcd` shim source, `apple/e2e.select` |
| `android-emu-test` | `scripts/android.sh emu-test` | instrumented tests, selection in `android/emu-test.select` | `main` 286 to 316 s; `real-match` 1538 s; `sync` 460 s; `d3c` 226 s; `inproc`, `phased`, `phone` not recorded | Corretto 21, AVDs `Wear_OS_XL_Round` and `Pixel_3a_API_34`; `sync` and `d3c` need the S5 pairing |

Garmin words (no `--allow-build-actions` needed):

| Word | What it does | Starts the Garmin simulator? |
|---|---|---|
| `screenshot` | Captures the simulator window (`results/<id>.png`) | Yes, on first use: downloads `bin/futbol.prg`, starts the simulator and the app, waits 3 s. Send the first one with `--timeout 120` |
| `reload` | Restarts the app with the current build | Yes, if it is not running yet (same load) |
| `upload-fit` | Searches for and uploads new FIT files to `~/futbol-sim/fit/` | No |
| `upload-logs` | Uploads changed simulator logs to `~/futbol-sim/logs/` | No |
| `report-latest` | Renders the match report of the newest uploaded FIT file | No |
| `ping` | Checks that the watcher is alive | No |

The phase 0 spike words (`spike-s1`, `spike-s4` … `spike-s8`) were removed in task 0.9 (2026-12-06). `sim-request.sh` rejects them with `unknown action`, and the watcher answers `error: unknown action`. A spike can still be run by hand on the Mac with its `spikes/s<N>-*/run-s<N>.sh`.

Machine requirements on the Mac:
- **Corretto 21** for every Android build there (`brew install --cask corretto@21`). `scripts/android.sh` takes `JAVA_HOME` if it is a JDK 21, else `/usr/libexec/java_home -v 21`. It never uses Android Studio's bundled JBR, which is now JBR 25.
- Xcode 27.2 with the watchOS and iOS 27.2 runtimes, and XcodeGen 2.49.0 (`brew install xcodegen`).
- Android SDK in `~/Library/Android/sdk` (or `ANDROID_HOME`), the Android Emulator, and the two AVDs below.
- The phone simulator is the pinned watch simulator's pair, so whatever the watch app queued (records, settings reports) can reach a phone UI test at `WCSession` activation. The Debug launch flag `-FutbolNoWatch` (`apple/FutbolPhone/Platform/DebugLaunch.swift`, task 9.34) skips that activation; the `SettingsLiveUITests`, `ImportUITests`, `MatchScreensUITests` and `HeatMapUITests` launches pass it, the `SyncE2EUITests` and `D3cE2EUITests` launches do not.
- `xcodebuild` runs with `-parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1` (and `-jobs 4` when building). Gradle runs with `--no-daemon --max-workers=4 -Dorg.gradle.jvmargs=-Xmx2g`.

## Mailbox

`scripts/sim-request.sh <word>` on the Build_Host writes `~/futbol-sim/requests/<id>.req` (one word). The watcher on the Mac (`mac-sim.sh --watch`) polls that folder over ssh every `POLL_SECONDS` (5 s), runs one action from its fixed list, and writes the result to `~/futbol-sim/results/<id>.txt` on the Build_Host. Build actions also upload their files to `~/futbol-sim/results/<id>/`. The id is `<YYYYmmdd-HHMMSS>-<8 hex>`.

### Start the watcher on the Mac

```sh
# once, and again after each change to mac-sim.sh
scp <buildhost>:workplace/futbol-garmin-app/scripts/mac-sim.sh ~/futbol-sim/ && chmod +x ~/futbol-sim/mac-sim.sh
# every session
DEVDESK=<user>@<buildhost> ~/futbol-sim/mac-sim.sh --watch --allow-build-actions
```

Rules:
- **The Mac runs its own copy of `mac-sim.sh`.** A change on the Build_Host does nothing on the Mac until you copy the file again and restart the watcher.
- **Restart the watcher to pick up a new word.** The running watcher knows only the words of the copy it started with. A word added later answers `error: unknown action` until the restart. This happened when `sync-e2e` was added, and again for the `--- devices ---` check line. `sim-request.sh` has the same list, so both copies must match.
- **Run only one watcher.** Two watchers poll the same requests folder and would both run a request. Stop the old one with Ctrl-C in its terminal before starting a new one (check with `pgrep -fl mac-sim.sh`).
- Do not restart the watcher between recording a Garmin FIT file and `upload-fit`: only FIT files newer than the watcher's start are uploaded.
- Leave `--allow-build-actions` off when you do not need it (see "Trust model").

Watcher options: `--garmin` starts the Connect IQ simulator with the watcher and runs every new build. `--no-upload` turns off the Mailbox and the uploads; `--watch` then starts the simulator at once. Without `--watch` the script builds, downloads and runs the Garmin app once. In watch mode the watcher downloads no `futbol.prg` and starts no Connect IQ simulator until a `screenshot` or `reload` needs it. After that it follows each new `bin/futbol.prg`, saves and uploads logs, and polls for FIT files. If the Build_Host has no `bin/futbol.prg` but an earlier session left one on the Mac, that one runs; with neither, the request ends with `error: could not start the Garmin simulator: <reason>` and the next request tries again.

### Requests and results

- Requests run one at a time, oldest id first. A request stays in `requests/` while its action runs and is deleted only after its result is in place.
- The result's first line is `ok <word> <time>`, `needs-user: <step>` or `error: …`. For build words the script's `summary.txt` follows (or the last 20 lines of its log), and the last lines are the device check under `--- devices ---`.
- `sim-request.sh` exits 0 for `ok`, 3 for `needs-user`, 2 for any other result, and 1 for its own errors (bad arguments, or no result in time). It waits 60 s for Garmin words and 1800 s for build words; `--timeout SEC` overrides both. When it gives up it deletes the request, so a request still queued never runs later. An action already running finishes, and its result still arrives in `results/<id>.txt`.
- `needs-user: <step>` means a manual step on the Mac is due: accept the HealthKit sheet, pair the emulators, open Device Hub, add a simulator. Do it, then send the same word again.
- **The full live log exists only on the Mac.** While an action runs, follow `~/futbol-sim/results/<id>/action.log` on the Mac (`tail -f`). The complete `action.log` and the results folder are uploaded after the action finishes. While it runs, the Build_Host gets only the progress file described below, so a build word shows signs of life there; a Garmin word shows none. If the progress lines stop coming, ask the person at the Mac to check the log and the watcher's Terminal before concluding the action hangs. A watcher started from a copy of `mac-sim.sh` older than the progress feature sends no progress file at all.
- Files per build action in `results/<id>/`: `action.log`, `summary.txt`, the script log (`android-emu-test.log`, `apple-<command>.log`), and for Apple runs the screenshots and attachment maps; for Android runs `phases.txt`, `<step>-instrument.txt`, `<step>-logcat.txt`.

### Progress while a build action runs

Only build words (`android-emu-test`, `apple-core-test`, `watch-test`, `watch-ui-test`, `ios-test`, `sync-e2e`) report progress. The Garmin words are short and report none.

- **Progress file.** Every `PROGRESS_SECONDS` (default 30 s) the watcher writes a header line `# <word> (request <id>) running for <4m10s>, updated <time>`, then the last 20 lines of `action.log`, each as `<line number><TAB><text>` (printable characters only, at most 300 per line). It uploads this to `~/futbol-sim/results/<id>.progress` on the Build_Host, first as `results/.<id>.progress.part` and then renamed, so a reader never sees half a file. The Mac keeps its copy as `~/futbol-sim/results/.<id>.progress` while the action runs.
- **The action never waits for an upload.** Each upload runs in the background with the usual `NET_TIMEOUT` limit. If one is still running when the next is due, the next is skipped. One still running when the action ends is stopped. So a slow or failing upload delays neither the action nor its result; a failure prints `warning: progress upload for request <id> failed (the action keeps running)` in the watcher's Terminal.
- **The progress file is removed with the result.** The step that moves `<id>.txt` into place and deletes the request also deletes `<id>.progress` and any `.part` file. If the result is not delivered, the progress file stays until a later poll delivers it (see "Time limits and connection handling").
- **`sim-request.sh` prints the progress.** While it waits, it reads the progress file every second. It prints the header as `==> Mac: <header>` whenever it changes, and each log line numbered above the last one it printed as `mac| <text>`, so no line appears twice. Lines that left the 20-line window before it saw them are counted: `mac| ... (<n> lines not shown; the full action.log comes with the result)`.
- **Heartbeat on the Mac.** Every `HEARTBEAT_SECONDS` (default 60 s) the watcher prints `==> running <word> for <4m10s>, last output: <last non-empty log line, at most 160 characters>` in its Terminal.

`PROGRESS_SECONDS` and `HEARTBEAT_SECONDS` are environment variables of the watcher, checked as positive integers when it starts with `--allow-build-actions`.

### Mailbox build actions and trust (`--allow-build-actions`)

Added in task 0.0 and extended in task 3.4 (design "Mailbox actions" and "Trust"). The build words run `scripts/android.sh` or `scripts/apple.sh` from a copy of the Build_Host's tree. Both scripts exit 0 (pass), 1 (fail or error) or 3 (a step needs the user, with a `needs-user: <step>` line in `summary.txt`). Under `FUTBOL_RESULT_DIR` they write `summary.txt` and their log there, and `apple.sh` also copies the test screenshots there. If a script is missing from `~/futbol-src`, the word answers `error: <word>: scripts/<name>.sh not found in ~/futbol-src`.

Each action:
1. Lists the files on the Build_Host over the watcher's shared ssh connection: `git ls-files --cached --others --exclude-standard` (tracked files plus untracked files that are not ignored) plus the git-ignored generated `garmin/test/Vec*Test.mc` and `shared/fixtures/match-record/generated/*.json`.
2. Turns the list into rsync include rules on the Mac (`+ /<path>` per file, then `+ */` and `- *`) and runs `rsync -a --delete --delete-excluded --prune-empty-dirs --filter='. <rules>' <buildhost>:<repo>/ ~/futbol-src/`. Files deleted or renamed on the Build_Host, and anything else in `~/futbol-src` that is not in the list, are deleted from `~/futbol-src`, and only from there. Paths rsync would read as patterns (`*`, `?`, `[`, `\`), names git prints quoted, and names with control characters or leading or trailing spaces are skipped and counted in the action log. The watcher refuses to sync into a `~/futbol-src` it did not create (a non-empty folder without its marker `~/futbol-sim/.futbol-src-owned`) or into a symlink. Git-ignored build output (`apple/build/`, `android/**/build/`, `android/.gradle/`, `bin/`) is never copied, and because of `--delete-excluded` the Mac's own copy of it is deleted on every action too. Each build word therefore does a full rebuild. Only state outside the tree, such as `~/.gradle` and the simulators and emulators, survives.
3. Runs the script from `~/futbol-src` as the user, with stdin closed and the environment variables `FUTBOL_RESULT_DIR` and `FUTBOL_ACTION`. The watcher stops it after `ACTION_TIMEOUT` seconds (default 1740, so the result arrives before `sim-request.sh` gives up at 1800 s): TERM, then KILL 10 s later.
4. Uploads the top-level regular files of that folder (not symlinks, at most 100 MB each) and `action.log` to `~/futbol-sim/results/<id>/` on the Build_Host, then writes `~/futbol-sim/results/<id>.txt`.

The tree is synced when the action starts, not when the request is queued. Changes made on the Build_Host while a request waits are part of its run.

### Trust model

Without `--allow-build-actions`, every Mailbox word runs fixed code inside the Mac's own copy of `mac-sim.sh`, and the build words answer `error: build actions not enabled`. With the flag, the Mac runs `scripts/android.sh`, `scripts/apple.sh`, and the Gradle builds and Xcode build phases they start, all taken from the Build_Host's tree. Anyone who can write to that tree (`~/workplace/futbol-garmin-app` on the Build_Host, or whatever `REMOTE_DIR` names) can therefore run code on the Mac as you. Turn the flag on only while you need it and only if you trust that tree. The actions need no credentials, keychain items or signing identity beyond the free local signing Xcode uses for simulators; they run as your normal account, never with `sudo`. The watcher opens no listening sockets; it only makes outgoing ssh, scp and rsync connections over the shared ssh connection it already uses. Every word is compared against the fixed list before anything else happens, and the word itself is never used in a path or a command.

### Time limits and connection handling

Every ssh, scp and rsync call the watcher makes has a time limit: `NET_TIMEOUT` (default 60 s) for small calls such as listing requests, reading a request, moving a result into place and deleting the request, and `BULK_TIMEOUT` (default 600 s) for rsync and file transfers (`futbol.prg`, logs, FIT files, reports, screenshots, `results/<id>/`). ssh's own `ConnectTimeout` and `ServerAlive*` options do not help a call that waits on a stuck shared (ControlMaster) connection, which is how request `20261202-180441-3c5b92bf` hung after its upload. A call that runs past its limit is stopped. The watcher prints `warning: <ssh|scp|rsync> timed out after <N>s; resetting the shared ssh connection` and closes that connection (`ssh -O exit`; if the master does not answer, it is killed and its socket removed), and the next call opens a new one. A result is uploaded as `results/.<id>.txt.part`, renamed to `<id>.txt`, and only then is the request deleted. If that fails it is tried once more. If it fails again the watcher prints `warning: RESULT OF REQUEST <id> NOT DELIVERED ...`, keeps the result on the Mac (`~/futbol-sim/results/<id>.txt`) and sends it on each following poll until it arrives (`==> Delivered the result of request <id>`). The action itself is not run again.

### Test selection files

A Mailbox word takes no argument. To choose tests, the Build_Host writes a selection file, sends the word, and deletes the file once the result exists. The files are untracked and must not be ignored: an ignored file is not copied to the Mac, so do not add them to `.gitignore`. **Keep the file until the result exists.** The tree is copied when the action starts, which can be long after the request was queued, so a file deleted or rewritten early changes what a queued request runs. Queue a request with a different selection only after the previous result has arrived.

`android/emu-test.select` (`android-emu-test`; read by `scripts/lib/android-select.sh`, tested by `scripts/lib/test-android-select.sh`). One word; an absent or blank file is `main`; any other content fails before the run.

| Word | Runs |
|---|---|
| `main` | in-process classes (`connectedDebugAndroidTest` without `futbol.wear.phased` and `RealMatchTest`), then the host-driven phases `recovery-crash`, `recovery-forcestop`, `gate-permissions`, `hr-denied`, `other-workout` (`am crash`, `am force-stop`, `pm revoke` between `am instrument` runs), and the phone tests |
| `inproc` | the in-process half of `main` |
| `phased` | the host-driven half of `main` |
| `real-match` | `RealMatchTest` only: a 2 × 10 min Match in real time; pre-match work capped at 400 s |
| `phone` | the phone module's instrumented tests only (task 6.6); the Wear emulator is not used |
| `sync` | paired-emulator sync end to end (task 6.7, `scripts/lib/android-sync.sh`), see "Checkpoint 6.7" |
| `d3c` | decision 3 C end to end (task 6.34, `scripts/lib/android-d3c.sh`), see "Checkpoint 6.34" |

`apple/e2e.select` (`sync-e2e`; read by `scripts/lib/apple-select.sh`, tested by `scripts/lib/test-apple-select.sh`):
- One step per line, run in order: `watch:<only-testing id>`, `phone:<only-testing id>` or `bgwatch:<only-testing id>`, for example `watch:FutbolWatchUITests/SyncE2EUITests/testSaveMatch`.
- `bgwatch:` (task 9.33, live view) starts that watch step in the background, alongside the next step, and waits for it after that step (or at the end). One background step at a time; it runs from its own copy of `Build/Products`. After such a pair `sync-e2e` reads both apps' "Futbol.Live" log lines into `phone-live.log` and `watch-live.log` and prints the `watch live:` and `live stream stop:` summary lines (see "Checkpoint 9.33").
- The single word `none` installs both apps, loads the shim, launches the phone app, runs nothing, and passes. `none` mixed with other lines fails.
- **An absent, empty or all-blank file fails** (`apple/e2e.select is absent or empty`), so a run cannot pass with zero tests. A bad line (unknown prefix, empty id, no colon) fails before any build. Exact duplicate lines are dropped.
- Each step has `E2E_STEP_TIMEOUT` (default 400 s); all steps share `E2E_BUDGET` (default 1500 s from the start of the command, builds included). A step that cannot finish inside the budget is reported `not run: budget` and fails the request. The first summary line is `selection: <n> step(s) (apple/e2e.select)`.

`apple/ios-test.select` (`ios-test`; same reader):
- Lines `unit:<only-testing id>` (run as step `phone-unit`) and `ui:<only-testing id>` (step `phone-ui`).
- An absent or blank file is the full run (`FutbolPhoneTests` and `FutbolPhoneUITests`). The first summary line is `selection: absent (...)` or `selection: <n> step(s) (apple/ios-test.select)`.

### One device set at a time (Mac resources)

The Mac has 16 GB, the user works on it, and the watcher runs one action at a time. Every device-using action first stops what it does not need. When it ends, on pass, fail, timeout and signals alike, it stops every simulator and emulator it booted and quits Device Hub (or Simulator) if it opened it. Devices and apps that were running before the action started are left running. Code: `scripts/lib/mac-devices.sh`, sourced by `apple.sh` and `android.sh` (EXIT trap), and `scripts/lib/mac-sweep.sh`, which the watcher runs around every build action. Fake-binary checks: `scripts/lib/test-mac-devices.sh`.

| Command | Before it starts | When it ends |
|---|---|---|
| `apple.sh watch-test`, `watch-ui-test` | all Android emulators killed; every Booted simulator shut down except the pinned watch (also the paired phone with `KEEP_PHONE=1`) | every Booted simulator except those Booted before the run is shut down; Device Hub or Simulator is quit if the run opened it |
| `apple.sh ios-test` | as above, keeping only the paired phone | as above |
| `apple.sh sync-e2e` | as above, keeping the phone and the watch | as above |
| `apple.sh core-test` (`apple-core-test`), `gen`, `watch-build`, `lock` | nothing stopped (`core-test` runs `swift test -j 4`) | nothing (the watcher's sweep still runs after `apple-core-test`) |
| `android.sh emu-test` (every selection, also `sync` and `d3c`) | every Booted Apple simulator shut down; emulators not needed killed | the emulators the run started are killed (also one still booting, not yet in `adb devices`); emulators that were running before stay |
| `core-test`, `jvm-test`, `shots`, `lint`, `assemble` | nothing (no devices) | nothing |

How it works. After the stops before the run, the script records what is still running (`md_snapshot`: Booted simulators, `adb devices` emulators, `qemu-system-* ... -avd` emulator processes, the `DeviceHub` and `Simulator` processes). Its EXIT trap (`md_cleanup`) stops everything else that runs then: GUI apps first (so they cannot boot a device again), then simulators, then emulators. It checks again `MD_SETTLE` seconds later (3) and repeats, up to 3 rounds, because a device can still be starting, or be booted again, when the run ends. The watcher does the same from outside the script: before the action, `mac-sweep.sh before` records what is running (in `~/futbol-sim/.devices-before`); after the action ends, `mac-sweep.sh after` stops whatever else is running. That covers an action the watcher had to kill at `ACTION_TIMEOUT` (TERM, then KILL 10 s later, which can cut the script's own cleanup short) and a watcher stopped with Ctrl-C during an action. The sweep has its own 300 s limit.

Stops are normal shutdowns only: `xcrun simctl shutdown <udid>` (60 s limit each), `adb -s <serial> emu kill` (waits up to 60 s until the serial is gone from `adb devices`), then `kill -TERM` for an emulator process that is still there, and `kill -TERM` for Device Hub or Simulator (`kill -KILL` after 15 s if it has not quit). The GUI apps are not quit with an AppleScript `quit`, because an Apple event to another app can raise an Automation permission prompt in an unattended run. **Nothing is erased and no AVD is wiped or deleted**, so the Wear-phone pairing and the HealthKit grant survive. `sync` and `d3c` find the paired emulators by AVD name, start them if they are not running, and restore the pairing's `adb forward` to `tcp:5601` when it is missing (request `20261214-210501-096929ff`: the emulators were started by the run and `sync-pairing` passed), so stopping them at the end does not lose the pairing. The Connect IQ simulator is never stopped: the watcher starts it on demand and owns it.

`KEEP_DEVICES=1` in the environment of a manual run (or of the watcher) skips every stop and shutdown. Each stop, start and keep decision is a `devices: ...` line in the logs (`apple-<command>.log`, `android-emu-test.log`, and the watcher's `action.log`). `summary.txt` gets `devices: stopped N (...), booting M` before the run. The script's log ends with `devices: stopped X, booted Y, shut down Z after` and `devices after cleanup (script): ...`; both stay out of `summary.txt` so its last lines stay the result or the `needs-user:` line. The result file ends with the watcher's check line, taken after its sweep:

```
--- devices ---
devices after cleanup: booted simulators: none; emulators: none; DeviceHub: not running; Simulator: not running; left over from this action: none
```

Each item that was running before the action is marked `(from before)` and is not counted as left over. Anything else after `left over from this action:` (a UDID as `simulator:<udid>`, an `emulator-<port>` serial, `emulator-pid:<pid>`, `DeviceHub`, `Simulator`) means the sweep could not stop it; the action log has the details. `not checked (...)` means the sweep did not run (off macOS, `KEEP_DEVICES=1`, no record from before the action, or no `scripts/lib/mac-sweep.sh` in `~/futbol-src`). Not covered: a spike, or anything started by hand on the Mac while an action runs (the sweep treats it as left over, because it was not running before).

## Emulator and simulator setup

All of this is done once on the Mac. **Never wipe, erase or delete these devices**: the pairing and the HealthKit grant live in them.

### Android emulators

| AVD | Image | Role |
|---|---|---|
| `Wear_OS_XL_Round` (`WEAR_AVD`) | Wear OS 7.0, `system-images;android-37.0;android-wear-signed;arm64-v8a`, API 37, `user` build | Wear_App |
| `Pixel_3a_API_34` (`PHONE_AVD`) | API 34, Google Play image (`google_apis_playstore`), arm64 | Android_Companion, Health Connect built in |

- `scripts/android.sh emu-test` finds the emulators by AVD name (Android Studio gives them new serials on each start). One that is not running is started headless: the watch on port 5580, the phone on 5590. `WATCH_SERIAL` and `PHONE_SERIAL` pick running devices instead.
- The Wear OS 7 image is a `user` build: no `adb root`. Tests kill the app with `adb shell am crash io.github.rrivaden.futbol` (S4).
- Wear OS 4 to 6 (API 33 to 35) is untested; it is on the real-watch checklist.
- `android/debug.keystore` is a **debug-only** key with a public password (`android`). It signs every debug APK, so APKs built on the Build_Host, the Mac and CI share one certificate (SHA-256 `d53d85ee3dfbb46b089178cdf965a40df9a65dfec2f9a6013a06795dc2d07bb4`) and can talk over the Data Layer. It must never sign a release build; `android/` has no release signing config. How it was made is in "Spike S5".

### One-time Wear-phone pairing (S5)

The `sync` and `d3c` selections need the two emulators paired. The Wear OS emulator pairing assistant needs a phone with Android 11+ and Google Play, and a companion app on the phone. "Wear OS by Google" is no longer offered on Play for Android 14+ phones, so use the Google Pixel Watch app, which the Android Studio guide names ([Connect a watch to a phone](https://developer.android.com/training/wearables/get-started/connect-phone)). Done once on 2026-12-05, in this order:
1. Android Studio > Device Manager: stop both emulators, then start `Pixel_3a_API_34` and `Wear_OS_XL_Round` from Device Manager, with windows.
2. On the phone emulator: Play Store, sign in with a Google account, install **Google Pixel Watch** (`com.google.android.apps.wear.companion`, 5.2.0.1030635967 was used).
3. Device Manager > `Wear_OS_XL_Round` > the 3-dot menu > **Pair Wearable** > `Pixel_3a_API_34` > **Next**, then follow the assistant (and the companion app on the phone) until both devices show as paired.
4. The pairing lives in the AVD data plus an `adb forward` on the phone to its port 5601 (the assistant set `tcp:60171 -> tcp:5601`, a random local port).

After a restart of the emulators, Android Studio re-pairs saved pairs. If the watch sees no connected node and the phone has no forward to `tcp:5601`, the `sync-pairing` phase (and `run-s5.sh`) adds `adb -s <phone> forward tcp:5601 tcp:5601` (loopback only on the Mac) and checks again for 60 s. If that does not help, repeat step 3. Reinstalling the phone app (`install -r`) and force-stopping it do not break the pairing.

### Apple simulators

#### Pinned watch simulator (S1, S6, S7)

| Device | UDID | Runtime |
|---|---|---|
| Apple Watch Series 12 (42mm), the pinned watch | `70897C5B-1E88-44D8-A496-8FC324C0B6D5` | watchOS 27.2 (24S118) |
| iPhone Air, its paired phone | `D1A97816-D24B-4A8B-8A6B-1B86BF5D2B4E` | iOS 27.2 |
| The pair | `FA45E801-DC4B-431A-9E4C-AA39A06C1A6C` | active and connected |

- `scripts/apple.sh` picks the watch by `SIM_UDID`, else by the exact name `SIM_NAME` (default `Apple Watch Series 12 (42mm)`) in the newest watchOS runtime of `simctl list devices`. The Mailbox passes no environment, so it always gets the 42mm device by name. The summary line `Watch simulator: … (picked by …)` shows which rule chose it.
- The phone is `PHONE_UDID`, else the phone paired with the watch in `simctl list pairs`. With no pair the command ends with `needs-user:`. Pair once with `xcrun simctl pair <watch-udid> <iphone-udid>`. Never `simctl unpair`.
- Xcode 27 has no `Simulator.app`. The simulator window belongs to Device Hub (`/Applications/Xcode.app/Contents/Applications/DeviceHub.app`, process `DeviceHub`). The watch commands need Device Hub open; if it does not come up within 15 s the command ends with `needs-user: open Device Hub (Xcode > Open Developer Tool > Device Hub) ...`.
- Always On: Device Hub "Controls > Lock" (it sets `isLuminanceReduced`), or `scripts/apple.sh lock` (needs Accessibility permission for the terminal). "Apple > Lock Screen" does not reach Always On (S6).
- The pinned watch holds the HealthKit grant (next section). The first runs of S1 used the 46mm `5003D313-B825-472B-9817-E47DD5E0B743`, which was erased; see "Spike S1".
- If the Health Access sheet is answered without allowing Workouts, HealthKit returns `sharingDenied` and does not ask again. Only `xcrun simctl erase <udid>` resets it, and then the grant must be given again. The watch simulator's Settings > Health screen hung on watchOS 27.2, so changing the permission there did not work.

#### WatchConnectivity shim (S7)

The simulator's `wcd` drops queued WatchConnectivity transfers (`transferFile`, `transferUserInfo`), so `sync-e2e` loads a small simulator-only dylib into `wcd` in both simulators (root cause in "Spike S7"). `scripts/apple.sh sync-e2e` builds it for both simulator SDKs into `apple/build/wcd-shim/`, sets it with `xcrun simctl spawn <dev> launchctl setenv DYLD_INSERT_LIBRARIES …`, restarts `wcd`, and checks it with `launchctl getenv`. It removes it again on every exit path. Each `simctl spawn … launchctl` call has `SPAWN_T` (30 s) and never fails the run. Source: `WCD_SHIM_SRC`, else `apple/tools/wcd-shim/*.m` (`s7wcdfix.m`, moved there from the S7 spike). The shim is never linked into an app, and real devices need nothing.

On the simulators the phone app is not woken in the background for a transfer. Tests launch the phone app and then wait for delivery; background wake-up is on the real-watch checklist.

### Decision 3 C preconditions

The decision 3 C tests (settings push, live view, heat map, FIT import) need:
- Android (`d3c`): the S5 pairing, Corretto 21 on the Mac, and the recorded FIT fixture `shared/fixtures/fit/regulation-score.fit` (the picker is stubbed with a `file://` copy of it).
- Apple (`ios-test` with `FitFixturesTests`, `ImportUITests`; `sync-e2e`): the pinned pair, the `wcd` shim source for `sync-e2e`, and the first resolve of the Garmin FIT Swift SDK from GitHub (see "Watch_App tests (phase 8)").
- The recorded FIT fixtures (`regulation-score.fit`, `score-off.fit`, `knockout-et-shootout.fit`) come from the Garmin simulator, played by hand (see "Task 6.20 recordings"). `tools/fit-fixtures --patch` patches their device fields; the synthetic ones (`not-futbol.fit`, `corrupt-crc.fit`, `truncated.fit`) are built by `tools/fit-fixtures --synthetic`.

## The one-time HealthKit grant (manual, per simulator)

XCUITest cannot accept the HealthKit sheet on watchOS 27.2 (S6: the sheet is hosted by Carousel and its elements vanish from the tree between snapshot and tap). So the grant is a manual precondition, given once per watch simulator. It is outside CI's control.

**Tests that need it.** They fail without it and are never skipped:
- `FutbolWatchUITests/HealthAuthSetupTest`: runs first in `watch-test` and `watch-ui-test`. It only reads the status that the debug label `futbol.debug.healthAuth` shows, and fails with "HealthKit authorization not granted: see docs/testing.md" until the grant is given. Its failure fails the command, but the suites after it still run.
- `FutbolWatchTests/Platform/WorkoutReadBackTests`: the `HKWorkout` read-back of a real 2 × 1 min Match.
- `FutbolWatchUITests/RecoveryUITests.testRelaunchWithTheRunningSessionRecoversPlaying`: a real workout.
- The watch steps of `FutbolWatchUITests/SyncE2EUITests` (`sync-e2e`): real Matches ("kickoff failed: is the HealthKit grant given").

Demo mode (`-FutbolDemo`, `-FutbolDemoManual`) never touches HealthKit, so `EndPathsUITests` does not need the grant.

**How to give it**, on the Mac, with the pinned simulator booted in Device Hub and the app installed by a `watch-test` run:
1. `xcrun simctl launch 70897C5B-1E88-44D8-A496-8FC324C0B6D5 io.github.rrivaden.futbol.watchkitapp -FutbolRequestHealthAuth`
2. On the watch screen tap Review, then Turn On All (Workouts included), then Allow. Never tap X or Don't Allow: that gives `sharingDenied`, which only an erase resets.
3. Send `watch-test` again.

The grant survives rebuilds, reinstalls of the same bundle id (`simctl install` over the old app), the device policy's shutdowns and simulator reboots (S1, S6). It is lost by `simctl erase`, by deleting the simulator, and with a new bundle id. A new watch simulator (for example after an Xcode update) needs the grant again. The location permission needs no manual step: `apple.sh` grants it with `xcrun simctl privacy <watch> grant location io.github.rrivaden.futbol.watchkitapp` on every run.

## Real-watch checklist

Checks that only real devices can do (Requirement 13.8, design "Real-watch checklist"). Run them when a real watch is available. The source of each item is in brackets.

Wear OS and Android:
- [ ] Wear OS 4 to 6 (API 33 to 35): the heart rate permission (`BODY_SENSORS` instead of `READ_HEART_RATE`) and the rest of the permission table. [S4]
- [ ] Wear OS 4 to 6: `startForeground(health)` after a `START_STICKY` restart, and the `adb root` kill method. [S4]
- [ ] Crash recovery on Wear OS 4 to 6 and on a real watch: does the exercise survive a `START_STICKY` restart, or end with `AUTO_END_PERMISSION_LOST` as on the API 37 emulator? [5.12]
- [ ] How often the system kills the process during a Match; the time to recover after a kill, and whether the end-of-half alert still fires on time. [S4, design]
- [ ] `SPEED` for `SOCCER` on real hardware (the emulator offers none; the app computes speed from location). [S4]
- [ ] Data Layer over Bluetooth instead of the emulator's forwarded link. [S5]
- [ ] Phone off: phone Bluetooth off (or out of range) while a Match is saved; no delivery while disconnected; delivery and ack after reconnecting. On emulators the disconnect held (`sync-phone-off`), but it is airplane mode plus a removed forward, not Bluetooth. [6.7]
- [ ] Lost-ack re-send after the watch was out of range. [S5]
- [ ] Phone Doze: delivery to the companion while the phone dozes. [S5]
- [ ] Health Connect display of a real Match. [design]
- [ ] The Ongoing Activity chip, and returning to the app from the watch face. [design]
- [ ] The system file picker with a real Garmin FIT file from the Downloads folder or the Files app. [design, 6.34 stubs the picker]

watchOS and iOS:
- [ ] Double Tap on the hidden `.handGestureShortcut(.primaryAction)` button (Device Hub has no Double Tap item). [S6]
- [ ] The automatic watchOS relaunch after a kill (only a scripted relaunch was tested). [S6]
- [ ] Builder distance grows during a real Match (on the simulator it stays near 0; the app shows the larger of the builder and route sums). [S6, 8.11]
- [ ] WatchConnectivity background wake-up of the iOS_Companion without the `wcd` shim. [S7]
- [ ] Phone off: phone Bluetooth off (or out of range) while a Match is saved; no delivery while disconnected; delivery and ack after reconnecting. On the simulators "offline" is "the phone app is closed". [9.4]
- [ ] Health and Fitness display of a real Match. [design]

Both platforms:
- [ ] Real GPS track and distance on a pitch, and how soon the first good fix arrives before kickoff. [Requirement 13.8]
- [ ] Sweat, wet-screen and palm touches, with and without the Lock. [Requirement 13.8]
- [ ] Hardware_Primary_Action (stem button, Double Tap) during play. [Requirement 13.8]
- [ ] Haptic strength of each cue with the watch on the wrist (the simulator only shows the call). [S6]
- [ ] Always On and wrist-down alerts at 45:00. [Requirement 13.8]
- [ ] Battery over a 2 × 45 Match with extra time. [Requirement 13.8]
- [ ] The live match view's battery cost on the watch over a 2 × 45 Match with the view open. [design]
- [ ] The app survives a 15-minute Halftime with no input. [design]
- [ ] Recovery after force-stopping the app mid-Match. [design]

## CI

`.github/workflows/ci.yml` (task 10.1) has two jobs and uses no secrets.
- The `linux` job runs on every push and on a manual run: `scripts/vectors.sh check`; the vectorgen, fit-check, match-report and fit-fixtures self-tests; `scripts/lib/test-mac-devices.sh` and `test-android-select.sh` under the runner's bash and under `bash:3.2` in Docker; `scripts/android.sh core-test`, `jvm-test`, `shots` (verify) and `lint` on Corretto 21 with the Gradle cache; then `scripts/apple.sh core-test-docker`, `scripts/apple.sh cross-core-test-docker` and `scripts/android.sh cross-core-test` (task 7.7, see "Cross-core record check"), which keeps the Android records as the artifact `android-records` (one day), and the Watch_App Linux harness (`apple/Package.swift`) in `swift:6.4.2-bookworm`. The manual `macos` job needs `linux`: it downloads `android-records` into `shared/fixtures/match-record/generated/` and runs `scripts/apple.sh cross-core-test` after `core-test`. `test-apple-select.sh` and `test-apple-live.sh` are not in CI; run them on the Build_Host.
- The `macos` job runs only from "Run workflow" (`workflow_dispatch`), because macOS minutes on a private repository count at a multiplier: `scripts/apple.sh core-test`, `watch-build`, the `FutbolWatchTests` suite and `scripts/apple.sh ios-test`, on the first Apple Watch and iPhone simulators of the runner's newest runtimes (passed as `SIM_UDID` and `PHONE_UDID`).

The runner cannot be given the one-time manual HealthKit grant, so `HealthAuthSetupTest` and `WorkoutReadBackTests` are not run there. `watch-ui-test`, `sync-e2e` and `android-emu-test` are not run either. They stay Mailbox actions on the Mac. Garmin is not in CI: the Connect IQ SDK download needs a Garmin account and the developer key is never committed, so `scripts/build.sh` runs on the Build_Host only.

## Test reference
### Watch_App tests (phase 8)

Mailbox words `watch-test` (XCTest: `FutbolWatchTests`) and `watch-ui-test` (XCUITest: `FutbolWatchUITests`). Both run `HealthAuthSetupTest` first; its failure fails the command but the suites after it still run. The Foundation-only part of the app (`apple/FutbolWatch/Logic`, tests in `apple/FutbolWatchTests/Logic`) also runs on the Build_Host through `apple/Package.swift`:

```bash
ROOT="$(realpath .)"   # bind mounts need the real path
docker run --rm --init --user "$(id -u):$(id -g)" -e HOME=/tmp -e FUTBOL_SHARED_DIR=/src/shared \
  -v "$ROOT:/src" -w /src/apple swift:6.4.2-bookworm swift test --scratch-path /src/apple/build/watch-logic-linux
```
The same manifest also builds the iOS_Companion's Foundation-only part (`apple/FutbolPhone/Logic`, tests in `apple/FutbolPhoneTests/Logic`; phase 9, D2), so this one command runs the watch and the phone Logic tests. Phone folders: `Logic/` (Foundation only), `Platform/` (adapters, app entry), `UI/` (SwiftUI); `FutbolPhoneTests/Logic/Support/TestShared.swift` is a copy of the watch tests' helper.

**List and detail screenshots (task 9.3).** Rows are `futbol.row.<full id>` (every fixture id starts with `5e1d0c4a`, so an 8-character prefix is not unique), and `-FutbolSeed <name>:noroute` gives the stripped copy its own id (`DebugLaunch.noRouteId`: first character of the last group becomes `e`, for example `5e1d0c4a-0000-4000-8000-e00000000001`), so a fixture and its no-route copy are two rows. Screenshots are in the results folder as `phone-ui-<n>.png`; `phone-ui-att-1.json` maps each export to its attachment name (`phone-list-empty`, `phone-list-seeded`, `phone-detail-regulation`, `phone-detail-regulation-route`, `phone-detail-noroute`, `phone-detail-knockout`, `phone-detail-imported`). The task 9.3 runs are in "History".

**FIT_Import SDK (task 9.31, plan D13).** `apple/project.yml` links the Garmin FIT Swift SDK to `FutbolPhone` only: `https://github.com/garmin/fit-swift-sdk`, exact tag `21.223.0` (the Java SDK release of the Android companion), commit `ba19a8a8c3c4162af3c437c626e63640e78ac5b0`. It depends on `https://github.com/apple/swift-collections.git` (from 1.2.0); the resolve on 2026-12-13 picked `1.7.7`, revision `1fafba0208bc3daf47ecd707fc41d2f40c4337e7`. The generated `Futbol.xcodeproj` (with its `Package.resolved`) is git-ignored, so these lines are the record; the Mac's first resolve fetches both from GitHub (do it before the `ios-test` request that runs `FitFixturesTests`). `apple/Package.swift` does not link the SDK: the Linux harness tests `FitImporter` with a fake decoder, and only `FutbolPhone/Platform/FitSdkDecoder.swift` imports `FITSwiftSDK`. `FutbolPhoneTests/Platform/FitFixturesTests.swift` (Mac) decodes every bundled `shared/fixtures/fit/*.fit` with the SDK; each one other than `not-futbol`, `corrupt-crc` and `truncated` needs a `.expected.json` and must map to it apart from `id`.

The SDK also builds and runs on Linux (swift:6.4.2-bookworm, checked 2026-12-13 with a throwaway package outside the repository: `FitDecoding.swift` and `FitSdkDecoder.swift` copied into one target that depends on `apple/FutbolCore` and a clone of the tag; an SDK-encoded Garmin_App activity decoded back to an equal `FitActivity`, developer fields included, and the three synthetic fixtures gave `.notFutbol`, `integrity`, `integrity`). It needs network in the container for swift-collections, so it is not part of the gates.

What `scripts/apple.sh` does for both words, after the build:

- **Location grant**: `xcrun simctl privacy <watch> grant location io.github.rrivaden.futbol.watchkitapp`.
- **Simulated route**: `xcrun simctl location <watch> start --speed=4 <waypoints>` with every 10th waypoint of `shared/fixtures/routes/pitch-loop.gpx`, the loop 4 times (no scheme location exists for the test action). The exit trap runs `simctl location <watch> clear`. A failure is a summary line, not fatal; `WorkoutReadBackTests` then fails on its route check.

**Precondition: the one-time HealthKit grant.** `HealthAuthSetupTest`, `WorkoutReadBackTests` and `RecoveryUITests.testRelaunchWithTheRunningSessionRecoversPlaying` need the manual grant on the pinned watch simulator; see "The one-time HealthKit grant (manual, per simulator)". Never erase the pinned simulator: the grant lives there.

Suites:

| Suite | Where | What it checks |
|---|---|---|
| `FutbolWatchTests/Logic/*` | Linux and Mac | Adapters, `StartGate`, `HKRecorder` over a fake backend, `HealthMapping`, journal, sample log, Outbox, recovery paths, `WatchSync`, input and overlay rules, Always On model, Settings pickers, demo script |
| `FutbolWatchTests/Platform/WorkoutReadBackTests` | Mac | A real 2 × 1 min Match through `MatchHost`, Save, then the `HKWorkout` queried by `FutbolMatchId`: `.soccer`, 2 segment events with their metadata, workout metadata, a route (about 2.5 min) |
| `FutbolWatchUITests/EndPathsUITests` | Mac | Every `end-paths.json` path in demo mode (`-FutbolDemoManual`), a screenshot per screen |
| `FutbolPhoneTests/Platform/FitFixturesTests` | Mac | Every bundled `shared/fixtures/fit/` file through `FitImporter` with the real FIT Swift SDK: recorded fixtures equal their `.expected.json` apart from `id`; `not-futbol` gives "Not a Futbol activity", `corrupt-crc` and `truncated` "Import failed"; an injected limit one byte under the file size refuses it |
| `FutbolPhoneUITests/MatchScreensUITests` | Mac | Empty list; four seeded records (`-FutbolSeed valid-regulation,valid-knockout-et-shootout,valid-imported-fit,valid-regulation:noroute`): rows `futbol.row.<full id>` newest first, score lines, the "Imported from Garmin" marker on the import only; each detail, `futbol.detail.route` with its scale bar, `futbol.detail.noroute` "No route" for the stripped copy; a screenshot of each |
| `FutbolWatchUITests/RecoveryUITests` | Mac | Scripted relaunch (`terminate`, `launch`): demo mode gives the no-session path, a real workout the recovered Playing screen with "Match recovered" |

Demo mode (debug builds): `-FutbolDemo` plays the `tour` vector in under 2 minutes; `-FutbolDemoManual` jumps the clock to the end of the Period on each Primary_Action in Playing, keeps its files in `FutbolDemo/` under Application Support (so a relaunch exercises recovery), `-FutbolDemoReset` empties them and `-FutbolDemoKnockout` turns Knockout on. Demo mode never touches the user's settings or HealthKit.

Always On by hand: Device Hub "Controls > Lock" (S6).

### Checkpoint 6.7: paired-emulator sync end to end (selection `sync`)
`android/emu-test.select` = `sync`, Mailbox word `android-emu-test`. Host-driven (`scripts/lib/android-sync.sh`), on both paired emulators; the run never restarts them during the run. Afterwards it stops them if it started them and leaves them running if they were running before (other devices are still stopped first; see "One device set at a time"). Watch steps are methods of `futbol.wear.e2e.SyncE2eTest`, the phone check is `futbol.phone.sync.SyncedRecordCheckTest`; both skip unless the host passes its arguments, so the `main`, `inproc` and `phone` selections are unchanged. Phases:
- `sync-pairing`: if the phone has no `adb forward` to `tcp:5601`, add `tcp:5601 -> tcp:5601` (as `run-s5.sh`); the watch must see a connected node within 60 s, else repeat the one-time pairing (S5).
- `sync-save`: phone app force-stopped; a short Match (Half Length 1 in real time, about 2 min, Finished, Health Services synthetic data) is saved on the watch (not with the debug demo ports: their recorder writes no outbox record, request `20261213-194324-b3ca637c`); the phone stores it (`files/matches/<id>.json`, checked with `run-as`), the watch outbox clears (ack), the `.health` state becomes `written` (from the listener, else after opening the phone app: the foreground retry), and `SyncedRecordCheckTest` reads the stored record back through the Core validator and the exercise session from Health Connect by client record id.
- `sync-duplicate`: the acked record is written back to the outbox as pending and re-put with the same id (a lost ack); the phone logs `duplicate <id8>`, re-acks, and the outbox clears.
- `sync-phone-off`: the phone's forward(s) to `tcp:5601` are removed, its Play services process is force-stopped, and the watch emulator is put in airplane mode (`cmd connectivity airplane-mode enable`; if the shell cannot set it, `svc wifi disable` and `svc data disable`). Removing the forward alone left the open connection up (request `20261213-202705-c27bf3b0`: the record arrived about 2 s after the save). No emulator is restarted. `SyncE2eTest#phoneDisconnected` must then see no connected phone node within 60 s before a second demo Match is saved (Health Services synthetic data, no network needed); it must not reach the phone within 45 s. The watch network and the forward are restored (also on every exit path of `android.sh`), and the record must arrive without a trigger within 150 s, else after opening the phone app and the watch app (PreMatch re-send); then the ack and the Health Connect write as above.
- Real-device checklist (6.7): if the watch still sees the phone node 60 s after the disconnect, the phase reports `SKIP: disconnect not possible on emulators (real-device checklist)` and does not fail the request; if the record arrives while the watch reports no node, the phase fails with "disconnect did not hold". Either way, check on real devices: phone Bluetooth off (or out of range) while a Match is saved, no delivery while disconnected, delivery and ack after reconnecting.
Results: `phases.txt` lines `sync-save.id=…`, `sync-phone-off.method=…`, `sync-phone-off.offline=…`, `sync-phone-off.delivery=passive|prematch-trigger …`, and `<step>-phone-logcat.txt` (the phone's `Futbol.*` lines).
Outcome: request `20261214-010022-e77cb20d` passed (see "Results" and "History").

### Checkpoint 6.34: decision 3 C end to end on the paired emulators (selection `d3c`)
Mailbox word `android-emu-test` with `d3c` in `android/emu-test.select` (task 6.34, `scripts/lib/android-d3c.sh`): the same paired emulators as `sync` (found by AVD name, never restarted, left running), host-driven `am instrument` runs of `futbol.wear.e2e.D3cE2eTest` on the watch and `futbol.phone.e2e.SettingsLiveE2ETest` and `FitImportE2ETest` on the phone. Phases: `sync-pairing`; `d3c-settings` (watch app force-stopped, Half Length edited in the phone's Settings screen, the push kept in the closed watch's `settings-pending.json`, the watch app opened: `appliedSeq` equals the push `seq`, nothing pending, the phone shows the report); `d3c-pending` (demo Match on the watch, run in the background: the phone's push stays pending 15 s with Half Length unchanged and applies after Discard); `d3c-live` (demo Match, the real live port wrapped to record lease messages and statuses: first status within 12 s, a goal within 2 s on the watch and shown on the phone within 5 s by the emulator clocks, the screen held 22 s so the 10 s cadence shows, then Back: no status for 40 s, the last status at most 30 s after the close); `d3c-fit` (picker stubbed by Espresso-Intents with a `file://` copy of `regulation-score.fit`, the Match stored under its `fitActivityId` and matching `.expected.json` on start, end and Period count); `d3c-restore` (the Half Length and ET Length found before `d3c-settings` pushed back and applied). The demo Matches use the demo ports with the tour player off and the demo clock pumped in real time by the test; the Settings_Push inbox and the live sender are the real ones. The demo store is in memory, so the pending case changes only the demo settings, but the demo service's report does reach the phone (the phone briefly shows the demo values until the next real report).
Outcome: request `20261214-211617-ef19fd24` passed (see "Results" and "History").

### Checkpoint 9.4: paired-simulator sync end to end (`sync-e2e`)
Mailbox word `sync-e2e` (needs the Mac's copy of `scripts/mac-sim.sh` with that word and a restarted watcher, see "Start the watcher"). The script installs both apps, loads the `wcd` shim in both simulators (S7), launches the phone app, then runs the steps of `apple/e2e.select` in order, each as its own `xcodebuild test-without-building` under `E2E_STEP_TIMEOUT` (400 s), all inside `E2E_BUDGET` (1500 s from the start of the command, builds included). The steps are `FutbolWatchUITests/SyncE2EUITests` and `FutbolPhoneUITests/SyncE2EUITests`; `watch-ui-test` and `ios-test` skip both classes (`-skip-testing`), because they need the paired simulators and the shim.
- **Real Matches, not demo mode.** Demo mode (`-FutbolDemoManual`) builds no `WCSessionAdapter` and no `WatchSync` (`apple/FutbolWatch/Platform/AppServices.swift`), so a demo save, and so `EndPathsUITests/testFinishedSave`, never reaches the phone. The watch steps play a short real Match (kickoff, End half from the Match Menu, End match at Halftime, Save), which needs the one-time HealthKit grant on the pinned watch simulator (as `RecoveryUITests`). No GPX route plays in `sync-e2e`, so the phone detail may show "No route"; either route section passes.
- **State between steps.** Each step is a separate test run. Phone steps `testStartsEmpty` and `testDuplicateKeepsOneRow` end with `terminate()`, so the phone app is closed during watch steps 2 and 6 whatever the runner does with the app at the end of a run (the order works whether the phone app is open or closed during step 4). The checks rely on S7 case B: a transfer to a closed phone app waits in `wcd` and arrives after the next launch; the phone's ack waits the same way until the watch app launches. Only phone step `testStartsEmpty` resets the phone store (`-FutbolResetStore`); the watch save steps launch with `-FutbolResetState`.
- **Offline case.** On the simulators "offline" is "the phone app is closed" (steps 5 to 8): the second Match stays "1 not synced" for 30 s with the phone app closed, then arrives as the second row after the phone app's launch, and the ack clears the watch. A real disconnect (phone Bluetooth off or out of range while a Match is saved, delivery and ack after reconnecting) cannot be made on paired simulators without unpairing them (`simctl unpair` loses the pairing), so it is on the real-watch checklist, with background wake-up of the phone app (S7).
- **Duplicate.** Step 4 relaunches the watch while the first record is still pending, so the watch may re-send it before the ack is processed; step 5 checks the list still has one row after 30 s. The deterministic duplicate (acked again, no second write) is covered by `PhoneSyncIntakeTests` on Linux.

Selection files (the Build_Host writes `apple/e2e.select`, sends `sync-e2e`, deletes the file). All eight steps in one file, in the order below (R3a then R3b), passed in 780 s (`20261214-052006-38a6f92d`), so later runs can use the joined file. The split into two requests was planned because the upper estimate of one request (about 1380 s) would leave the last steps under the 400 s that a step needs to start, so they would be reported `not run: budget`; it still works. R3b relies on the phone store and the watch Outbox that R3a leaves (one row, nothing pending), so do not run `ios-test` or `watch-ui-test` between them (both reset).

R3a (`apple/e2e.select`):
```
phone:FutbolPhoneUITests/SyncE2EUITests/testStartsEmpty
watch:FutbolWatchUITests/SyncE2EUITests/testSaveMatch
phone:FutbolPhoneUITests/SyncE2EUITests/testSavedMatchArrivesInTheList
watch:FutbolWatchUITests/SyncE2EUITests/testSaveThenPhoneAck
phone:FutbolPhoneUITests/SyncE2EUITests/testDuplicateKeepsOneRow
```
R3b (`apple/e2e.select`):
```
watch:FutbolWatchUITests/SyncE2EUITests/testSaveSecondMatchWhilePhoneClosed
phone:FutbolPhoneUITests/SyncE2EUITests/testSecondMatchArrivesAfterReconnect
watch:FutbolWatchUITests/SyncE2EUITests/testSecondMatchAcked
```
Expected timings (estimates; the R3 runs replace them with measured values):

| Part | Estimate | Limit |
|---|---|---|
| Setup: `xcodegen`, boot, `build-for-testing` FutbolPhone (embeds the watch app) and FutbolWatch, install, shim (5 s settle) | 300 to 450 s (first phone build in `ios-test` `20261213-222311-95f9d65d` was part of 575 s) | `TEST_TIMEOUT` 1500 s per build |
| phone `testStartsEmpty` | 40 to 60 s | 400 s |
| watch `testSaveMatch` (real Match, Save, "not synced" shown) | 100 to 160 s | 400 s |
| phone `testSavedMatchArrivesInTheList` (delivery wait up to 180 s; S7 case B took under 45 s; 10 s for the ack to leave) | 60 to 120 s | 400 s |
| watch `testSaveThenPhoneAck` (ack wait up to 120 s) | 40 to 100 s | 400 s |
| phone `testDuplicateKeepsOneRow` (30 s wait) | 60 to 80 s | 400 s |
| **R3a total** | **600 to 970 s** | `E2E_BUDGET` 1500 s; a step starts only with 400 s left, so the last step must start before 1100 s |
| watch `testSaveSecondMatchWhilePhoneClosed` (30 s pending check) | 130 to 190 s | 400 s |
| phone `testSecondMatchArrivesAfterReconnect` | 60 to 120 s | 400 s |
| watch `testSecondMatchAcked` | 40 to 100 s | 400 s |
| **R3b total** (setup again) | **530 to 860 s** | 1500 s |

If R3a and R3b both measure well under 1100 s, later runs can join them in one file (the eight lines in the order above, about 830 to 1380 s, still under the 1740 s `ACTION_TIMEOUT` but at risk of `not run: budget` for step 8).

Outcome: request `20261214-052006-38a6f92d` passed (see "Results" and "History" for the measured step times).

### Cross-core record check (task 7.7)
Each core decodes the Match_Records the other one wrote (Requirement 7.7). The records are git-ignored and live in `shared/fixtures/match-record/generated/`:
- `scripts/android.sh core-test` writes the Android records `generated-NNN.json` (the old `generated-*.json` are cleared first).
- `scripts/apple.sh core-test-docker` (or `core-test`) writes the Apple records `apple-p3-NN.json`.
- The normal core-test commands leave the cross-core tests out (`:core:test` excludes `CrossCoreRecordTest`; `core-test` and `core-test-docker` pass `--skip CrossCoreRecordTests.testAndroidRecords`), so they pass on a fresh checkout and on the Mac.
- `scripts/apple.sh cross-core-test-docker` (or `cross-core-test` with a local Swift) runs only `CrossCoreRecordTests.testAndroidRecords`; it fails with "run scripts/android.sh core-test first" when there is no Android record.
- `scripts/android.sh cross-core-test` runs `:core:crossCoreTest` (only `CrossCoreRecordTest`, never up to date); it fails with "run scripts/apple.sh core-test-docker first" when there is no Apple record.

Order on the Build_Host: `scripts/android.sh core-test`, `scripts/apple.sh core-test-docker`, `scripts/apple.sh cross-core-test-docker`, `scripts/android.sh cross-core-test`. CI runs the same order (see "CI"). The Mac `cross-core-test` has no Mailbox word; the Mailbox sync copies `generated/*.json` to the Mac along with the git file list (`scripts/mac-sim.sh`), so a Mac run sees the records the Build_Host last wrote.

### Checkpoint 9.33: decision 3 C end to end on the paired simulators (`sync-e2e`)
Settings push, settings report, FIT_Import and the live view, with real Matches on the watch (not demo mode: demo mode builds no `WCSessionAdapter`, so no `SettingsInbox` and no `LiveSender`; the one-time HealthKit grant is a precondition). The steps are `FutbolWatchUITests/D3cE2EUITests` and `FutbolPhoneUITests/D3cE2EUITests`; `watch-ui-test` and `ios-test` skip both classes. Three requests, each within `E2E_BUDGET` and none leaving a Match running for the next one. A `bgwatch:<id>` line starts that watch step in the background, alongside the next step, and is waited for after it.

R-a (`apple/e2e.select`):
```
watch:FutbolWatchUITests/D3cE2EUITests/testStartsAtDefaultHalfLength
phone:FutbolPhoneUITests/D3cE2EUITests/testPushHalfLengthWatchClosed
watch:FutbolWatchUITests/D3cE2EUITests/testPushAppliedAtNextLaunch
phone:FutbolPhoneUITests/D3cE2EUITests/testReportShownThenFitImport
```
R-b:
```
watch:FutbolWatchUITests/D3cE2EUITests/testStartMatchForPush
phone:FutbolPhoneUITests/D3cE2EUITests/testPushDuringMatch
watch:FutbolWatchUITests/D3cE2EUITests/testPushPendingDuringMatch
watch:FutbolWatchUITests/D3cE2EUITests/testPushAppliedAfterDiscard
```
R-c:
```
bgwatch:FutbolWatchUITests/D3cE2EUITests/testLiveMatchWithGoals
phone:FutbolPhoneUITests/D3cE2EUITests/testLiveStatusAndGoals
```
- **Live pair (R-c).** The phone step opens the live screen at once and keeps it open (it opens it again only when no status came within 15 s); the watch scores three home goals on host-clock multiples of 20 s, the first 45 s or more after kickoff, so the screen is open before the Match scores. The phone's `tearDown` closes the screen and keeps the app active 45 s, also after a failed check, so the stream-stop phase is always measured.
- **Live logs.** After the pair, `sync-e2e` reads the persisted "Futbol.Live" lines of both apps with `log show` into `phone-live.log` and `watch-live.log` (results folder) and prints two summary lines: `watch live: lease open received <n>, close <n> (didReceiveMessage <n>), sent <n>, dropped <n> (...)` (counts only, never fails the run) and `live stream stop: pass|FAIL (...)` from the phone log (`scripts/lib/apple-live.sh`, tested by `scripts/lib/test-apple-live.sh`): the last received status at most `LIVE_STOP_S` (30 s) after the last close.
- **Per-goal limit 12 s.** WatchConnectivity messages between the simulators take seconds (S7: watch → phone round trip 2.9 s, phone → watch 8.1 s), so "each goal at once" cannot be timed to 5 s here (`20261215-022511-2e1f83e0`: goals 3.47, 7.03 and 8.77 s after the scoring second, phone rx 2.8 to 6.8 s after the taps). The step records the delays and checks each goal within 12 s. The immediate send is proved by `LiveSenderTests.testAGoalIsSentImmediately` and on Android by the Checkpoint 6.34 run (goal sent 7 ms after it was scored).

Outcome: R-a `20261215-014638-acbb7610`, R-b `20261215-021240-46a643ad` and R-c `20261215-030343-1798b0a7` passed (see "Results" and "History").

### Checkpoint 9.34: Apple decision 3 C suites
The Apple side of checkpoint 9.34: on the Build_Host `scripts/apple.sh core-test-docker`, the Watch_App and phone Logic Linux harness (`apple/Package.swift`), `scripts/android.sh core-test` and `scripts/apple.sh cross-core-test-docker`; on the Mac `apple-core-test`, `watch-test`, `watch-ui-test` and `ios-test` (full runs; the D3-C and sync end to end classes are skipped there and run under `sync-e2e`, see "Checkpoint 9.33"). The seeded phone UI tests launch with `-FutbolNoWatch` (see "Mac (Mailbox words)").

Outcome (2026-12-15): Apple_Core, `watch-test` and `ios-test` pass; `watch-ui-test` first failed one test of the existing Watch UI suite (`EndPathsUITests.testEndedAtHalftimeResumeSave`, test races) and passed after `2ad3226` (`20261215-050357-f9b0734f`), see "Results" and "History".

### Task 6.20 recordings
The three recorded FIT fixtures (`regulation-score.fit`, `score-off.fit`, `knockout-et-shootout.fit`) are played by hand in the Connect IQ simulator on the Mac. There is no scripted path: the screenshot tour (`scripts/build.sh tour`) drives the app with a no-op recorder that writes no FIT file, the simulator has no input-injection command, and `upload-fit` only searches for and uploads FIT files (it never starts the simulator and never returns `needs-user`). `tools/fit-fixtures` builds the synthetic `not-futbol.fit`, `corrupt-crc.fit` and `truncated.fit` (`node gen.mjs --synthetic`) and, in patch mode (`node gen.mjs --patch`), the three recorded fixtures from the unpatched recordings in `shared/fixtures/fit/raw/<name>.sim.fit`: it overwrites the device fields the simulator leaves (`developer_data_id.application_id`, `file_id.serial_number`, session and lap average and maximum HR) and recomputes the CRCs. `npm run gen` writes all six; `npm run self-test` checks them all (`tools/fit-fixtures/README.md`).

**Setup.** On the Build_Host: `scripts/build.sh release` (a normal build, not `tour`). On the Mac: the watcher runs (`scripts/mac-sim.sh --watch`; build actions are not needed). Only FIT files newer than the watcher's start are uploaded, so do not restart the watcher between recording and upload. The orchestrator then sends `scripts/sim-request.sh reload --timeout 120`, which downloads `bin/futbol.prg` and starts the simulator (vivoactive3m) with the app.

**Simulator input.** Button: click the watch's button in the simulator window. Tap: click the screen. Hold: click and hold the screen for about 1 s. Swipe: drag on the screen (drag right = back). Before kick-off, start simulated sensor data (Simulation > FIT Data > Simulate Data, or Simulation > Activity Data and start it) so HR, speed and position are recorded. In the Pre-Match screen, hold opens Settings; selecting a toggle flips it, selecting Half Length or ET length opens a list of minutes; drag right to leave Settings.

Record one Match at a time and send `upload-fit` after each one, so each uploaded file maps to one fixture name.

1. `regulation-score.fit`: Settings: Half Length 1 min, Score tracking on, Knockout match off. Press the button to start. 1st half: tap the left half of the screen twice (two home goals, "GOAL!" each). After the clock reaches 1 min, press the button: "Half time?" > End 1st half. Halftime: press the button ("Press for 2nd half"). 2nd half: tap the right half once (away goal; score 2-1). After 1 min, press the button: "Full time?" > End 2nd half. Summary: press the button, then Save ("Saved").
2. `score-off.fit`: Settings: Half Length 1 min, Score tracking off, Knockout match off. Same flow as 1 with no taps (taps do nothing with score off): start, after 1 min button > End 1st half, button for the 2nd half, after 1 min button > End 2nd half, button, Save.
3. `knockout-et-shootout.fit`: Settings: Half Length 1 min, ET length 1 min, Score tracking on, Knockout match on. Start; 1st half: one tap left (1-0); End 1st half after 1 min; button for the 2nd half; one tap right (1-1); after 1 min button > End 2nd half. FULL TIME: the "Extra time?" menu opens; choose Extra time. ET break: press the button for the 1st ET half; no goals; after 1 min button > "ET half time?" > End. Press the button for the 2nd ET half; no goals; after 1 min button > "End of ET?" > End. The "Penalties?" menu opens; choose Penalties. Shootout, tap the quadrants in this order (top = scored, bottom = missed, left = home, right = away): top-left, top-right, top-left, bottom-right, top-left, bottom-right (home 3, away 1). Press the button: "End shootout?" > Yes. Summary: press the button, then Save.

**Where the file goes.** On Save the simulator writes the activity as `<YYYY-MM-DD-HH-MM-SS>.fit` in its temporary folder. The watcher searches `$TMPDIR`, `/tmp` and `~/Library/Application Support/Garmin/ConnectIQ` (depth 5) and uploads each new file once its size and mtime are stable, to `~/futbol-sim/fit/<YYYYmmdd-HHMMSS>-<YYYY-MM-DD-HH-MM-SS>.fit` on the Build_Host (it also does this by itself every third poll and renders a match report).

**Mailbox command.** After the person at the Mac reports "Saved", the orchestrator runs `scripts/sim-request.sh upload-fit` (default timeout 60 s). It expects `ok upload-fit <time>` and `uploaded: futbol-sim/fit/<name>.fit` (exit 0). `uploaded: none` means the file was already uploaded by a poll (take the newest file in `~/futbol-sim/fit/`) or not written yet; a `still changing (next search): <name>` line means run it again. Then copy the file to `shared/fixtures/fit/<fixture name>.fit`, check it with `node tools/fit-check/check.mjs`, and write `<fixture name>.expected.json` from the design's mapping table ("Garmin FIT import").

## Results

Every checkpoint and task run that the Mac did through the Mailbox, outside the spikes. The spike requests are in "Phase 0 spike summary" and each spike's section. Details of each run are in [History](#history).

### Build_Host checkpoints

| Checkpoint | Date | Result |
|---|---|---|
| 4.14 | 2026-12-10 | `scripts/vectors.sh check` OK (26 files, 61 vectors, 45 records); `scripts/android.sh core-test` 450 tests, 0 failures, 0 skipped (log `bin/android/core-test.log`). The Vector_Runner runs 60 vectors; `settings-load-remind-off-01` has no android target. The Core (Kotlin) column of `shared/parity.md` is filled: F1 to F28 and G4 covered, G1, G2, G3 and G5 `n/a`, C1 to C4 open until phase 6 |
| 5.13 (Build_Host part) | 2026-12-13 | `jvm-test` wear 203 tests, 0 failures, 0 skipped; `shots` verify passes against 112 baseline images; `lint` FAILED on `HsRecorder.kt:231` (`ExerciseEndReason.AUTO_END_PERMISSION_LOST` is a RestrictedApi error, log `bin/android/lint.log`), to be fixed before 5.13 was done (6.35 later had 0 lint errors). The Wear column of `shared/parity.md` is filled (F1 to F28 and G4, G5 covered; G3 open; C1, C2 open, need the phone) |
| 6.35 (Build_Host part) | 2026-12-14, on `f75b77a` | `core-test` 520 tests, 0 failures, 0 skipped (`VectorRunnerTest` 70 vectors, including `settings-push-*` 4, `live-status-*` 4 and `heat-map-fixtures-01`); `jvm-test` wear 235 and phone 128 tests, 0 failures, 0 skipped; `shots` verify passes against 120 wear and 22 phone baseline images; `lint` wear 0 errors, 12 warnings, phone 0 errors, 7 warnings, INTERNET check passes; `scripts/vectors.sh check` OK (29 files, 70 vectors, 45 fixture records, 0 errors) |
| 9.34 (Build_Host part) | 2026-12-15 | `scripts/apple.sh core-test-docker` pass, 442 + 7 tests (the vectors `settings-push-*`, `live-status-*` and `heat-map-fixtures-01`, whose cases are recorded from the Android_Core, and Properties 9 to 16); Watch_App and phone Logic Linux harness 116 tests, 0 failures; `scripts/android.sh core-test` 520 tests, 0 failures, then `scripts/apple.sh cross-core-test-docker` pass (1 test) |

### Final checkpoint (10.4)

Date 2026-12-15, on `7d665b9` plus the task 10.4 doc and parity changes (no code change). Build_Host runs one at a time; logs in `bin/checkpoint-10.4/` (not committed). The first pass sent no Mailbox request: the Mac results cited are the passing runs of checkpoints 8.11, 9.3, 9.4, 9.33 and 9.34 above. The last three parity cells were closed afterwards on `d20e80b` with four Mac requests (below).

| Check | Result |
|---|---|
| `scripts/build.sh run-tests-batched` (Garmin) | exit 0, 0 warnings, 6 batches (76, 68, 75, 82, 65, 21), TOTAL passed=387 failed=0 errors=0: equal to the Checkpoint 2.10 baseline in `docs/baseline-garmin.md` (351 Garmin tests plus 36 generated vector tests) |
| `scripts/android.sh core-test` | core 520 tests, 0 failures, 0 skipped; on `d20e80b` 521 (with `MatchControllerTickCostTest`) |
| `scripts/android.sh jvm-test` | wear 235, phone 128 tests, 0 failures, 0 skipped |
| `scripts/android.sh shots` | verify passes, wear 120 and phone 22 baseline images |
| `scripts/android.sh lint` | wear 0 errors, 12 warnings; phone 0 errors, 7 warnings; INTERNET check passes |
| `scripts/vectors.sh check` | OK, 29 files, 70 vectors (34 with a Garmin target), 45 Match_Record fixtures, 0 errors |
| `scripts/apple.sh core-test-docker` | pass, 442 + 7 tests, 0 failures (`swift:6.4.2-bookworm`); on `d20e80b` 443 + 7 (with `MatchControllerTickCostTests`) |
| Watch_App and phone Logic Linux harness (`apple/Package.swift`) | 116 tests, 0 failures (`swift:6.4.2-bookworm`, bind mount by real path); on `d20e80b` watch 112, phone 117 (with `DemoLongMatchTests` and `PhoneThemeTests`) |

Mac results the parity cells cite: `apple-core-test` `20261215-032108-6ee0a963` (442 + 7), `watch-test` `20261215-032405-8548e93c` (118) and `20261215-171201-83ccbdb0` (119), `watch-ui-test` `20261215-050357-f9b0734f` (8) and `20261215-165416-86bb596f` (9), `ios-test` `20261215-035849-31009345` (122 + 16) and `20261215-171939-a7f4fe55` (123 + 16), `sync-e2e` `20261214-052006-38a6f92d`, `20261215-014638-acbb7610`, `20261215-021240-46a643ad`, `20261215-030343-1798b0a7`, `android-emu-test` `20261213-175212-cdd00fc5` (`real-match`), `20261215-164954-1e95a21b` (`long-demo`), `20261214-010022-e77cb20d` (`sync`), `20261214-211617-ef19fd24` (`d3c`), `20261214-214808-3708bbf1` (`main`). Task 8.11 M4, the real-time 2 × 10 min Match on the watch simulator, was a manual run by the user at the Mac on `e8bbbda` (GPX route playing, Half Length 10: clock, distance and HR change, Always On keeps the clock current, end-of-half alert, Halftime, 2nd half, End, Save, "Saved" and "1 not synced"): pass.

Parity (`shared/parity.md`): 74 cells were open at the start of 10.4. All 74 are now filled with passing tests: the whole Core (Swift) column (F1 to F28, G4; footnote `[^swift]`), the whole watchOS column (F1 to F28, G3, G4, G5; footnote `[^wos]`), the Android comp. cells of F4, F8, F9, F15, F16, F17, F20, F22, F24 and F27, the iOS comp. cells of F9, F22 and F27 (the C2 and C1 tests, as footnotes f9 and f22 allow) and the Wear cell of G3. No cell was turned into `n/a` (the design fixes every `n/a`), and no cell is open.

The last three cells were closed on `d20e80b` (Android `571bcf1`, Apple `8fadddf`), with these Mac runs:

- F27, iOS comp.: `PhoneThemeTests.testColoursAreTheCoreThemeRoles` (`PhoneTheme` reads the Core `Theme` roles through `PhoneThemeRoles`). `ios-test` `20261215-171939-a7f4fe55`: pass, `FutbolPhoneTests` 123, `FutbolPhoneUITests` 16, 0 failures.
- G3, Wear: `MatchControllerTickCostTest` (Linux, `core-test`, 521) and `LongDemoMatchTest.twoBy45PlusEtAndThirtyKickShootout`. `android-emu-test` `20261215-164954-1e95a21b` (`long-demo`): pass, 1 test; `long.runtime_s=6`, `long.ticks=9720`, `long.us_per_tick_early=1102`, `long.us_per_tick_late=315`, `long.record_bytes=2353`, `long.record_periods=4`, `long.saved=valid`. Requirement 16.2 real time: `RealMatchTest` (`20261213-175212-cdd00fc5`).
- G3, watchOS: `MatchControllerTickCostTests` (Linux, `core-test-docker`, 443 + 7), `DemoLongMatchTests` and `LongDemoMatchUITests.testTwoBy45PlusEtAndThirtyKickShootout` (demo mode, `-FutbolDemoLong`, `DemoFastClock`). `watch-ui-test` `20261215-165416-86bb596f`: pass, `HealthAuthSetupTest` 1, `FutbolWatchUITests` 9 (the 8 earlier tests and `LongDemoMatchUITests`), 0 failures, 716.8 s; the `long-runtime` attachment reads 192 s (under the 300 s limit, so `watch-ui-test` keeps the test and no `-skip-testing` was added). `watch-test` `20261215-171201-83ccbdb0`: pass, `HealthAuthSetupTest` 1, `FutbolWatchTests` 119 (118 plus `DemoLongMatchTests`), 0 failures. Requirement 16.2 real time: task 8.11 M4, the manual run above.

Known issue (debug only, not a parity gap): on Wear the debug demo `DemoMetrics.read()` (`android/wear/src/debug/kotlin/futbol/wear/demo/DemoMetrics.kt`) loops over every second since the start to compute average and maximum HR and maximum speed, so each read is O(n) in Match length. The release build does not contain it. The measured tick cost in the long demo Match did not grow (1102 µs per tick early, 315 µs late, 9720 ticks), so it is left as is.

### Mac requests

| Checkpoint or task | Request | Word (selection) | Outcome |
|---|---|---|---|
| 3.5 | `20261207-161109-91c2610c` | `apple-core-test`, watcher without `--allow-build-actions` | `error: build actions not enabled` (expected) |
| 3.5 | `20261207-161116-badword1` | unknown word `frobnicate` | `error: unknown action` (expected); `sim-request.sh` rejects `spike-s1` locally |
| 3.5 | `20261207-161329-9e6c1bfa` | `apple-core-test` | ok |
| 3.5 | `20261207-161457-8b79a4fc` | `watch-test` | ok (before the device policy) |
| 3.5 | `20261207-230413-8616b5a1` | `ios-test` | ok (phone unit 1 test, phone UI 1 test) |
| 3.5 | `20261207-233440-e6035a75` | `watch-ui-test` | ok |
| 3.5 | `20261207-235142-61bfba9d` | `watch-test` | ok (with the device policy); its results folder did not reach the Build_Host |
| 3.5 | `20261208-162713-bfd2192b` | `android-emu-test` | ok (no `androidTest` sources yet; both debug APKs assembled) |
| 5.13 | `20261213-175212-cdd00fc5` | `android-emu-test` (`real-match`) | **pass**, 1532 s |
| 6.7 | `20261213-194324-b3ca637c` | `android-emu-test` (`sync`) | fail: the debug demo ports write no outbox record |
| 6.7 | `20261213-202705-c27bf3b0` | `android-emu-test` (`sync`) | fail: pairing and save passed, removing the forward alone did not disconnect |
| 6.7 | `20261214-010022-e77cb20d` | `android-emu-test` (`sync`) | **pass**, all four phases |
| 6.34 | `20261214-210501-096929ff` | `android-emu-test` (`d3c`) | fail in `d3c-pending` only (test bug, fixed in `afb4841`) |
| 6.34 | `20261214-211617-ef19fd24` | `android-emu-test` (`d3c`) | **pass**, every phase |
| 6.35 | `20261213-205132-4839e643` | `android-emu-test` (`main`) | pass (the reference run before `D3cE2eTest` was added) |
| 6.35 | `20261214-212455-ec41d969` | `android-emu-test` (`main`) | fail: `DemoEndPathsTest.stem1IsPrimaryAction` race |
| 6.35 | `20261214-213317-5c152848` | `android-emu-test` (`main`) | fail: `HealthConnectInstrumentedTest` read without a data origin filter |
| 6.35 | `20261214-214808-3708bbf1` | `android-emu-test` (`main`) | **pass** (on `f1e9645`) |
| 9.3 | `20261213-221904-d1828eb8` | `apple-core-test` | ok (FutbolCore 444 + 7 API tests; Vector_Runner 68, pending 0) |
| 9.3 | `20261213-222311-95f9d65d` | `ios-test` (full) | fail: 2 failures in `SettingsLiveUITests` (test fixed) |
| 9.3 | `20261213-225422-807b0ba9` | `ios-test` (full) | **pass**, 486 s |
| 9.4 | `20261214-044636-975153a8` | `sync-e2e` (R3a) | exit 143 before the first step (shim `launchctl` call; fixed) |
| 9.4 | `20261214-045707-23b2706b` | `sync-e2e` (R3a) | pass, five steps, 649 s |
| 9.4 | `20261214-050832-ceefd98e` | `sync-e2e` (R3b) | fail: `testSaveSecondMatchWhilePhoneClosed` (setup launched the phone app; fixed); steps 7 and 8 passed |
| 9.4 | `20261214-052006-38a6f92d` | `sync-e2e` (all eight steps) | **pass**, 780 s |
| 9.33 | `20261214-232715-eeed2c60` | `sync-e2e` (R-a) | fail: phone install, iPhone simulator Shutdown after the builds (`ensure_booted` added) |
| 9.33 | `20261214-234346-a3fb6c5a` | `sync-e2e` (R-a) | fail: navigation (steps now wait for menu rows) |
| 9.33 | `20261215-011219-1075529c` | `sync-e2e` (R-a) | fail: Half Length list scrolling on the watch |
| 9.33 | `20261215-013011-40e3bdbb` | `sync-e2e` (R-a) | fail: Half Length list scrolling on the watch (short drags now) |
| 9.33 | `20261215-014638-acbb7610` | `sync-e2e` (R-a) | **pass** (steps 74, 46, 19 and 20 s) |
| 9.33 | `20261215-015911-1f7135f3` | `sync-e2e` (R-b) | fail: a hold arrived as a tap (up to three holds now) |
| 9.33 | `20261215-021240-46a643ad` | `sync-e2e` (R-b) | **pass** (steps 81, 55, 54 and 62 s) |
| 9.33 | `20261215-022511-2e1f83e0` | `sync-e2e` (R-c) | fail: goal latency over the old 5 s limit (now 12 s) |
| 9.33 | `20261215-023910-4af5b549` | `sync-e2e` (R-c) | fail: no live status in 200 s, no watch log (watch live logs and the ordered pair added) |
| 9.33 | `20261215-025801-0c67272e` | `sync-e2e` (R-c) | fail: build error in the new watch log line (fixed) |
| 9.33 | `20261215-030343-1798b0a7` | `sync-e2e` (R-c) | **pass** (phone step 172 s, watch step 275 s; stream stop pass) |
| 9.34 (earlier run cited) | `20261214-202711-bb5f5163` | `ios-test` | `HeatMapUITests.testImportedMatch` showed 2 segments instead of 5 (test fixed in `b480f13`) |
| 9.34 (earlier run cited) | `20261214-230006-94f08bd8` | `watch-ui-test` | pass (last passing `watch-ui-test` before 9.34) |
| 9.34 | `20261215-032108-6ee0a963` | `apple-core-test` | **pass**, 442 + 7 tests |
| 9.34 | `20261215-032405-8548e93c` | `watch-test` | **pass**, `HealthAuthSetupTest` 1, `FutbolWatchTests` 118, 0 failures |
| 9.34 | `20261215-033238-51187041` | `watch-ui-test` | fail: 8 tests, 1 failure, `EndPathsUITests.testEndedAtHalftimeResumeSave` (hold reached the app as a tap) |
| 9.34 | `20261215-034719-b53fdac6` | `ios-test` (full, on `b480f13`) | fail: 2 failures in `SettingsLiveUITests` (watch's settings report replaced the seeded one) |
| 9.34 | `20261215-034758-416c56ac` | `watch-ui-test` | fail: 8 tests, 1 failure, the same test at `app.launch()` ("does not have a process ID") |
| 9.34 | `20261215-035849-31009345` | `ios-test` (full, on `0a0060f`) | **pass**, `FutbolPhoneTests` 122, `FutbolPhoneUITests` 16, 0 failures |
| 9.34 | `20261215-050357-f9b0734f` | `watch-ui-test` (on `2ad3226`) | **pass**, `HealthAuthSetupTest` 1, `FutbolWatchUITests` 8, 0 failures, 403.9 s, 38 screenshots |
| 10.4 | `20261215-164954-1e95a21b` | `android-emu-test` (`long-demo`, on `d20e80b`) | **pass**, `LongDemoMatchTest` 1 test, `long.runtime_s=6`, `long.ticks=9720`, µs per tick 1102 early, 315 late |
| 10.4 | `20261215-165416-86bb596f` | `watch-ui-test` (on `d20e80b`) | **pass**, `HealthAuthSetupTest` 1, `FutbolWatchUITests` 9, 0 failures, 716.8 s, 48 screenshots; `long-runtime` 192 s |
| 10.4 | `20261215-171201-83ccbdb0` | `watch-test` (on `d20e80b`) | **pass**, `HealthAuthSetupTest` 1, `FutbolWatchTests` 119, 0 failures |
| 10.4 | `20261215-171939-a7f4fe55` | `ios-test` (full, on `d20e80b`) | **pass**, `FutbolPhoneTests` 123, `FutbolPhoneUITests` 16, 0 failures |
| Shim path | `20261231-023626-d505b413` | `sync-e2e` (`none`, on `5721bac`) | **pass**: apps installed, `wcd shim: loaded in both simulators (s7wcdfix.m)` (shim at `apple/tools/wcd-shim/`), phone app launched, `wcd shim: removed, wcd restarted`; progress lines reached the Build_Host |
| List row | `20261231-030331-10617eea` | `ios-test` (full, on `5721bac`) | **pass**, `FutbolPhoneTests` 126, `FutbolPhoneUITests` 16, 0 failures; `MatchScreensUITests.testListAndDetails` passes with the row text `<score> · Play <mm:ss>` |

## History

Longer notes on the runs in [Results](#results), oldest first.

**Checkpoint 3.5 (2026-12-08).** Mailbox build actions verified on the Mac. `20261207-230413-8616b5a1` (`ios-test`) booted the iPhone simulator and shut it down after; `20261207-233440-e6035a75` (`watch-ui-test`) did the same with the watch simulator. For `20261207-235142-61bfba9d` only the `.txt` result arrived, not its results folder (left as an open check). For `20261208-162713-bfd2192b` the summary line is `devices: stopped 0 (0 Android, 0 simulators), booting 0; they are shut down after the run`, and there is no `*-androidTest-report.zip`, as expected without tests.

**Checkpoint 5.13, Mac part (2026-12-13).** Request `20261213-175212-cdd00fc5`, `android-emu-test` with `real-match`: RESULT PASS in 1532 s. `futbol.wear.RealMatchTest.twoHalvesOfTenMinutes` OK (1 test, 1323 s) on `Wear_OS_XL_Round` (API 37): `real.half1.alert_at_s=660`, `real.half2.alert_at_s=660` (clock at the first once-a-minute poll after the alert), `real.outbox=pending`, `real.journal=cleared`. The real-time 2 × 10 min Match with synthetic data completes on the Wear emulator.

**Checkpoint 6.7 (2026-12-14): pass**, request `20261214-010022-e77cb20d` (`selection: sync`, about 7 min 45 s on the Mac, all four phases PASS), with the app fix `0b61a30` (the outbox is sent when Save returns to PreMatch), the `Futbol.Intake` log check `433de96` and the watch airplane-mode disconnect `8749966`. `sync-pairing`: forward `tcp:5601` added, one connected node. `sync-save`: Match `35369c3e` (13090 B, 2 Periods) stored on the phone at once with the phone app force-stopped, outbox acked, Health Connect `written` by the listener, one exercise session read back by `SyncedRecordCheckTest`. `sync-duplicate`: re-put of the acked record took the duplicate path and was re-acked. `sync-phone-off`: `method=forward-removed+gms-stopped+watch-airplane`, the watch saw no node, Match `33e4040d` stayed `sent` and was not on the phone after 45 s (`offline=45s watch_state=sent`), then after the watch left airplane mode and the forward was restored it arrived without a trigger in about 4 s (`delivery=passive 4s`), was acked and written to Health Connect by the listener. The disconnect held on emulators (no SKIP); the real-watch checklist (phone Bluetooth off or out of range) still applies. Earlier runs: `20261213-194324-b3ca637c` saved with the debug demo ports, whose recorder writes no outbox record (the save now uses a real short Match); `20261213-202705-c27bf3b0` passed pairing and save, but removing the forward alone did not disconnect (the record arrived about 2 s after the save).

**Checkpoint 6.34 (2026-12-14): pass**, request `20261214-211617-ef19fd24` (about 3 min 45 s of phases after the installs, every phase PASS): push reached the closed watch before the first check and applied as soon as the app opened, report shown 33 ms into the check; pending push held 15 000 ms during the Match and applied after Discard; live first status 178 ms after the screen showed (watch: 2 ms after the open), goal sent 7 ms after it was scored and shown 336 ms later, 4 statuses while the screen was open, none after the close; FIT import stored 2 Periods. The first request, `20261214-210501-096929ff`, failed `d3c-pending` only (a test bug: the wait condition called `Emu.onMain` inside `Emu.waitFor`, which already runs on the main thread), fixed in `afb4841`.

**Checkpoint 6.35, Mac part (2026-12-14).** `android-emu-test` with selection `main` (no `android/emu-test.select`), the app code the same as in the passing `main` run `20261213-205132-4839e643` (only `D3cE2eTest` was added, and it skips outside the `d3c` selection). Request `20261214-212455-ec41d969` FAILED on `futbol.wear.DemoEndPathsTest.stem1IsPrimaryAction` ("STEM_1 did not pause"; wear 16 tests, 1 failure, 6 skipped); every recovery, gate and HR phase passed; phone 7 tests, 0 failures, 5 skipped. Request `20261214-213317-5c152848` passed the wear part (16 tests, 0 failures, 6 skipped) and every phase, but FAILED on the phone: `futbol.phone.health.HealthConnectInstrumentedTest.write_read_back_and_rewrite_without_duplicates`, `SecurityException` "Caller does not have permission to read data for the following (recordType: ExerciseSessionRecord) from other applications" at `readRecords` (the test read without `READ_*` and filtered by data origin afterwards). Both were test races, not app regressions (fixed in `f1e9645`). The STEM_1 key could reach the activity before Compose had drawn the PLAYING state, and WearRoot's Primary_Action acts on the last composed state, so the key was taken as a PreMatch Start press; the test now waits for window focus, a registered Primary_Action and two frames before each key. The Health Connect read had no data origin filter, so it asked for every app's records, which Health Connect rejects without `READ_*` permissions; the request now names the app as its only data origin, still without `READ_*`, as in spike S8. **Result: pass.** Request `20261214-214808-3708bbf1` (selection `main`, on `f1e9645`): wear 16 tests, 0 failures, 6 skipped; recovery-crash, recovery-forcestop, gate-permissions and hr-denied PASS; phone 7 tests, 0 failures, 5 skipped. With the `d3c` and `sync` passes (`20261214-211617-ef19fd24` and `20261214-010022-e77cb20d`), the Android columns of rows C1 to C4 in `shared/parity.md` are filled.

**Task 9.3 (2026-12-13).** `apple-core-test` `20261213-221904-d1828eb8` ok (FutbolCore 444 + 7 API tests, 0 failures; Vector_Runner ran 68, pending 0, heat-map cases included, so Darwin libm agrees with the vectors). `ios-test` `20261213-222311-95f9d65d` (full run, 575 s, first Xcode build of the phone: no compile errors): phone-unit 120 tests pass, phone-ui 16 tests, 1 skipped (`testRecordedFixtureOpensTheMatch`, task 6.20), 2 failures in `SettingsLiveUITests` (the picker value is the row's value, not a static text; fixed in the test). `ios-test` `20261213-225422-807b0ba9` (full run, 486 s) **pass**: phone-unit 120, phone-ui 16 tests with 1 skipped (6.20) and 0 failures, 20 screenshots. Both full runs stay under 900 s, so `ios-test` needs no split yet. Screenshot exports per attachment in the green run: list-empty 19, list-seeded 6, detail-regulation 17, regulation-route 11, noroute 14, knockout 18, imported 1.

**Checkpoint 9.4 (2026-12-14): pass.** `sync-e2e` `20261214-052006-38a6f92d` ran the eight steps in one file and passed all of them: 780 s for the action, setup (`xcodegen`, boot, both builds, install, shim) about 300 s, step 8 started 752 s after the command started (limit 1100 s). Steps as `xcodebuild` reported them: `testStartsEmpty` 25 s, `testSaveMatch` 50 s, `testSavedMatchArrivesInTheList` 30 s, `testSaveThenPhoneAck` 14 s, `testDuplicateKeepsOneRow` 57 s, `testSaveSecondMatchWhilePhoneClosed` 92 s, `testSecondMatchArrivesAfterReconnect` 29 s, `testSecondMatchAcked` 13 s; each runner adds about 20 s. The measured times are below the estimates in the table, so later runs can use the joined file; R3a and R3b still work as a split. Runs before it: `20261214-044636-975153a8` (R3a) ended with exit 143 before the first step, because `launchctl list` in the just-booted phone simulator took more than 8 s and under `set -e` and `pipefail` the stopped call ended the run (fixed: the shim's `simctl spawn launchctl` calls get `SPAWN_T`, 30 s, and never fail the run); `20261214-045707-23b2706b` (R3a) passed its five steps in 649 s; `20261214-050832-ceefd98e` (R3b) failed `testSaveSecondMatchWhilePhoneClosed` ("acked while the phone app was closed"), because the setup had launched the phone app, so the second Match was delivered and acked at once (fixed: the setup launches the phone app only when the first step is a phone step or the selection is `none`); its steps 7 and 8 passed.
**Checkpoint 9.33 (2026-12-15): pass.** R-a `20261215-014638-acbb7610` (steps 74, 46, 19 and 20 s), R-b `20261215-021240-46a643ad` (steps 81, 55, 54 and 62 s) and R-c `20261215-030343-1798b0a7` (phone step 172 s, watch step 275 s) passed. In R-c: `watch live: lease open received 6, close 1 (didReceiveMessage 7), sent 7, dropped 0 (not reachable 0, send error 0)`. The first status reached the phone 56.5 s after the step began, 8.2 s after its third open (the leases of the first two opens, 23 and 45 s before, never reached the watch); watch send to phone rx was 8.2 s for seq 1, then 0.9 to 3.6 s. Goal 1 was already in the first status shown; goals 2 and 3 showed 2.51 and 4.48 s after the scoring second. Stream stop: `live stream stop: pass (last rx seq=7 at 20:10:44, last closed at 20:10:46, -2s (limit 30s))`; the watch received the close at 20:10:46.89 and sent nothing more while its Match ran on for about 90 s (phone 45 s window: no rx). Earlier runs: `20261214-232715-eeed2c60` phone install failed (iPhone simulator Shutdown after the builds; `ensure_booted` added); `20261214-234346-a3fb6c5a` navigation (the steps now wait for menu rows, as the passing suites do); `20261215-011219-1075529c` and `20261215-013011-40e3bdbb` Half Length list scrolling on the watch (swipes fling past the target, crown steps too slow; short drags now); `20261215-015911-1f7135f3` a hold arrived as a tap (up to three holds now); `20261215-022511-2e1f83e0` goal latency over the old 5 s limit; `20261215-023910-4af5b549` no live status in 200 s with no watch log (watch live logs and the ordered pair added); `20261215-025801-0c67272e` build error in the new watch log line (fixed).

**Checkpoint 9.34 (2026-12-15).** Apple_Core, `watch-test`, `watch-ui-test` and `ios-test` pass; `watch-ui-test` first failed one test of the existing Watch UI suite (test races, fixed in `2ad3226`). Commits `b480f13`, `0a0060f` and `2ad3226`.
- Build_Host: see "Build_Host checkpoints" (9.34 row).
- Mac `apple-core-test` `20261215-032108-6ee0a963`: pass, 442 + 7 tests.
- Mac `watch-test` `20261215-032405-8548e93c`: pass, `HealthAuthSetupTest` 1 test, `FutbolWatchTests` 118 tests, 0 failures.
- Mac `watch-ui-test` `20261215-033238-51187041`: FAIL, 8 tests, 1 failure, `EndPathsUITests.testEndedAtHalftimeResumeSave` "menu item end_match not shown (input: holds 0, last none, press tap 0.68 s, state halftime)": the 1.2 s `press(forDuration:)` of `WatchUI.hold` reached the app as a 0.68 s tap, the race task 9.33 met in its own steps. Rerun `20261215-034758-416c56ac`: FAIL, 8 tests, 1 failure, the same test at `app.launch()` ("does not have a process ID"). The Watch_App code run in demo mode is unchanged since the last passing `watch-ui-test` `20261214-230006-94f08bd8` (the later commits touch `LiveSender`, `WCSessionAdapter` and `D3cE2EUITests` only, and demo mode builds no `WCSessionAdapter`), so both failures were test races. Commit `2ad3226` fixed them in the tests: the hold retry moved from `D3cE2EUITests.holdForMenu` into `WatchUI.hold` (shared by both suites), and `EndPathsUITests` got the launch retry.
- Mac `watch-ui-test` `20261215-050357-f9b0734f` (on `2ad3226`): pass, `HealthAuthSetupTest` 1/1, `FutbolWatchUITests` 8 tests, 0 failures (403.9 s, 38 screenshots). `WatchUI.hold` presses again while the app's hold count does not grow (simulator taps, `20261215-033238-51187041`), and `EndPathsUITests` relaunches once after "does not have a process ID" (`20261215-034758-416c56ac`); neither retry was needed in this run.
- Mac `ios-test` `20261215-034719-b53fdac6` (full run, on `b480f13`): `FutbolPhoneTests` 122 tests, 0 failures; `FutbolPhoneUITests` 16 tests, 2 failures, `SettingsLiveUITests.testSettingsWithAReport` ("halfLen") and `testSettingsWatchNotConnected`. `HeatMapUITests.testImportedMatch` and `ImportUITests.testNotFutbolFileShowsTheMessage` passed. Rerun `20261215-035849-31009345` (on `0a0060f`): pass, `FutbolPhoneTests` 122 tests and `FutbolPhoneUITests` 16 tests, 0 failures (`SyncE2EUITests` and `D3cE2EUITests` are skipped by `ios-test`).
- `HeatMapUITests.testImportedMatch` (2 segments instead of 5 in `20261214-202711-bb5f5163`): the test, not the code. `valid-imported-fit` has 4 Periods and `HeatMapOptions.of` gives 5 options (`HeatMapCacheTests.testImportedRecordGivesModelWithoutError` on Linux, as Android's `HeatMapSectionTest`); the tapped row was `futbol.row.66757462-6f6c-8738-8000-...`, a 1-Period watch record (`MatchIds` version 8 id) that the paired watch simulator still had queued and delivered after the reset. The test now opens the seeded row by id (`b480f13`).
- `ImportUITests.testNotFutbolFileShowsTheMessage` (flaky): the list took about 10 s to show to the XCUITest, longer than the 4 s toast. A toast from `-FutbolImportFixture` now stays 60 s (`b480f13`).
- `SettingsLiveUITests`: the phone simulator is the watch simulator's pair, so the watch's last settings report (from the 9.33 runs) arrived at activation and replaced the seeded report. The Debug flag `-FutbolNoWatch` skips `WCSession` activation; the SettingsLive, Import, MatchScreens and HeatMap UI tests pass it, the D3-C and sync end to end tests do not (`0a0060f`).
- `shared/parity.md`: the Core (Swift) cells of C1 to C4 and the iOS comp. cell of C3 are filled; the watchOS cells of C3 and C4 stay n/a (nothing on the watch).

## Spike records (phase 0)

Throwaway projects in `spikes/` (build output ignored by `spikes/.gitignore`). These sections record what each spike found; the setup they established is in "Emulator and simulator setup".

### Phase 0 spike summary

Checkpoint task 0.9. Details are in each spike's section below; the proposed design changes are in `.kiro/specs/multi-platform-watch-apps/checkpoint-0.9.md`.

| Spike | Result | Fallback taken | Request id | Implication |
|---|---|---|---|---|
| S1 Mac toolchain | Pass | None | `20261201-204216-064edb21` | Watch app with HealthKit builds and runs on the simulator without a paid account; Xcode 27.2, Swift 6.4.2, pinned Apple Watch Series 12 (42mm) |
| S2 Swift on Linux | Pass | None | none (run on the Build_Host, 2026-12-01) | Apple_Core tests run in `swift:6.4.2-bookworm` on the Build_Host; the tag follows the Mac's Swift |
| S3 Android on Linux | Pass, native | None (`tools/android-docker/` not created) | none (run on the Build_Host, 2026-11-30) | Android builds and Robolectric/Roborazzi run natively; compileSdk 37.1 and JDK 21 (already in the design) |
| S4 Wear emulator | Pass with fallback | Speed computed from location (`SPEED` not offered for `SOCCER`) | `20261203-185803-a5ef27c2` | Ran on Wear OS 7 (API 37) by user decision; per-type permissions differ from the design; kill with `am crash`; `START_STICKY` restart works; no Health Connect on the watch; Wear OS 5 untested |
| S5 Data Layer | Pass | None (`ChannelClient` not needed) | `20261205-172419-611f4e91` | Data item with a 500 KB asset reaches the force-stopped phone app and is acked; watch AVD `Wear_OS_XL_Round`, one-time manual pairing |
| S6 watchOS workout | Pass with fallback | Manual HealthKit grant (the design's HealthKit fallback); S6 pause fallback not needed | `20261201-233202-ab6aef6b` | `HealthAuthSetupTest` cannot accept the sheet on watchOS 27.2; basal energy and distance arrive from the builder; recovered builder needs a new data source; Double Tap untestable on the simulator |
| S7 WatchConnectivity | Pass (with a simulator-only `wcd` shim) | None (`sendMessage` fallback not needed) | `20261202-231102-fbf715ec` (result read from its results directory) | Queued transfers need the shim on the simulator; phone app not woken in the background there; wait for `isPaired && isWatchAppInstalled`, re-queue on 7006; chunk `sendMessageData` at 64 KB |
| S8 Health Connect | Pass | None (no debug-only manifest) | `20261201-030428-88c88399` | Own records read back without any `READ_*`; equal `clientRecordVersion` overwrites; `READ_EXERCISE_ROUTE` cannot be granted with `pm grant` |

### Spike S1: Mac toolchain

**Status: pass** (task 0.1, 2026-12-01, Mailbox request `20261201-204216-064edb21`). The throwaway watch app builds for the watchOS simulator without a paid account or `DEVELOPMENT_TEAM`, carries the HealthKit entitlement, installs and launches, and HealthKit reports workout sharing `sharingAuthorized` on the pinned simulator below. Results under "Results (2026-12-01)" below.

#### Watch simulator choice in run-s1.sh

The pinned device is in "Pinned watch simulator (S1, S6, S7)". Its HealthKit grant for S1Watch (all types, including Workouts) was given by hand in Device Hub on 2026-12-01; do not erase this simulator, or the sheet has to be accepted again. `run-s1.sh` picks it as follows: `S1_SIM_UDID` or `SIM_UDID` if set; otherwise the device named `S1_SIM_NAME` (default `Apple Watch Series 12 (42mm)`, exact name match) in the newest watchOS section of `simctl list devices available`; only if that name is missing, the first device of that section. The Mailbox passes no environment, so `spike-s1` always gets the 42mm device by name; the summary line `Watch simulator: … (picked by …)` shows which rule chose it. S6 and S7 use the same device and the same rule.

History (2026-12-01): request `20261201-165627-46439b31` (46mm `5003D313-B825-472B-9817-E47DD5E0B743`) reported `notDetermined` with the sheet shown; `20261201-174437-178098ae` and `20261201-174944-06498b3f` reported `sharingDenied` (the sheet had been answered without Workouts). After the 46mm simulator was erased, `20261201-184820-7005e357` failed at `simctl install` (`Mach error -308 (ipc/mig) server died`) and `simctl launch` (`Unable to lookup in current state: Shutting Down`) because the simulator was going down mid-run. `20261201-185705-80810772` waited over an hour for the watcher; after its restart it ran on the 42mm simulator (the old auto-pick took the first device of the newest watchOS section) and reported `notDetermined` with a fresh sheet. The sheet was accepted there (Review, allow all including Workouts), `run-s1.sh` was pinned to that device, and `20261201-204216-064edb21` passed. `20261201-185835-65d5fb16` was withdrawn; pings `20261201-203225-9d809f33` (timed out behind the queued run) and `20261201-203815-9a76e90b` (`ok ping`) checked the watcher.

Throwaway project: `spikes/s1-watch/` (`project.yml` for XcodeGen, `Sources/S1WatchApp.swift`, `run-s1.sh`). It is a watch-only app with the HealthKit entitlement, built for the watchOS simulator with ad-hoc signing ("Sign to Run Locally", no `DEVELOPMENT_TEAM`), so no paid developer account is needed. The app shows its HealthKit workout sharing status, asks for authorization at launch when started with `-S1RequestAuth YES`, and writes each status change to stderr as `S1 STATUS <status>`.

Preparation on the Mac: Xcode with a watchOS simulator runtime (Xcode > Settings > Components) and at least one Apple Watch simulator; XcodeGen (`brew install xcodegen`). The simulator window must be open so the watch screen is visible. In Xcode 27 there is no `Simulator.app` (neither at `$(xcode-select -p)/Applications/Simulator.app` nor under the bundle id `com.apple.iphonesimulator`): the simulator window belongs to Device Hub, `/Applications/Xcode.app/Contents/Applications/DeviceHub.app` (process `DeviceHub`), reached from Xcode's Device Hub. `run-s1.sh` accepts a running `DeviceHub` or `Simulator` process. If neither runs, it tries `open -b com.apple.iphonesimulator`, then opens `DeviceHub.app` or `Simulator.app` from the developer directory or Spotlight. If neither process is running after 15 s it ends with `needs-user: open the Simulator app (Xcode > Device Hub) so the watch screen is visible`. S6 and S7 reuse this check.

Run: `scripts/sim-request.sh spike-s1` on the Build_Host (or `spikes/s1-watch/run-s1.sh` by hand on the Mac; `S1_SIM_UDID=<udid>` or `SIM_UDID=<udid>` picks a simulator, `S1_SIM_NAME=<name>` another device name). `run-s1.sh`:

1. Records macOS, CPU, Xcode, Swift, SDKs, simulator runtimes and the XcodeGen version.
2. Picks the pinned simulator (see "Pinned watch simulator"), runs `xcodegen generate` and `xcodebuild build -sdk watchsimulator` without a team.
3. Checks the HealthKit entitlement in the code signature or the binary's `__entitlements` section.
4. Boots the simulator, makes sure the Simulator app is running (see above), installs the app, launches it with `simctl launch --stderr=<file> … -S1RequestAuth YES`, waits 8 s, takes a screenshot (`s1-sheet.png`) and reads the last `S1 STATUS` line (`s1-status.txt`).
5. Result: `sharingAuthorized` passes. `notDetermined` (the sheet is waiting) or no status ends with `needs-user: accept the Health Access sheet on the watch simulator`: accept it in the Simulator window, then send `spike-s1` again. `sharingDenied` ends with a `needs-user` line to allow workout sharing in the simulator's Settings (or erase the simulator).

Missing Xcode, XcodeGen or a watch simulator also ends with a `needs-user` line.

#### Results (2026-12-01)

From `summary.txt`, `s1.log`, `s1-status.txt` and `s1-sheet.png` of request `20261201-204216-064edb21` (files in `~/futbol-sim/results/20261201-204216-064edb21/` on the Build_Host). Versions match the first run, `20261201-165627-46439b31`.

| Item | Value |
|---|---|
| Mac | Apple M2 Pro, arm64, 10 cores, 16 GB RAM |
| macOS | 26.7.3 (25G342) |
| Xcode | 27.2 (build 27B52), `xcode-select -p` = `/Applications/Xcode.app/Contents/Developer` |
| Swift (Xcode) | Apple Swift 6.4.2 (`swiftlang-6.4.2.1.9`, `clang-2100.4.1.1`). The Command Line Tools had Swift 6.4 before Xcode was installed |
| SDKs | `iphoneos27.2`, `iphonesimulator27.2`, `watchos27.2`, `watchsimulator27.2` |
| watchOS simulator runtime | watchOS 27.2 (24S118) |
| iOS simulator runtimes | iOS 27.2 (24B8117); iOS 27.2 (24B91016s, `iOS-27-2-iPhone19-4`) |
| Simulator used | Apple Watch Series 12 (42mm), `70897C5B-1E88-44D8-A496-8FC324C0B6D5`, watchOS 27.2 (picked by name; pinned for S6/S7). The first runs used the 46mm `5003D313-B825-472B-9817-E47DD5E0B743` |
| XcodeGen | 2.49.0 (Homebrew) |

| Check | Result |
|---|---|
| `xcodegen generate` + `xcodebuild build -sdk watchsimulator`, no `DEVELOPMENT_TEAM` | Pass: `BUILD SUCCEEDED`, signing identity "Sign to Run Locally", `Signature=adhoc`, `TeamIdentifier=not set` |
| HealthKit entitlement in the built app | Pass: `com.apple.developer.healthkit` in the binary's `__entitlements` section (not in the ad-hoc code signature) |
| `simctl install` | Pass |
| Simulator GUI | Pass: `DeviceHub` running (Xcode 27 has no `Simulator.app`) |
| `simctl launch … -S1RequestAuth YES` | Pass. On a simulator without a grant the Health Access sheet ("S1Watch would like to access and update your Health data", Review button) appears (requests `20261201-165627-46439b31`, `20261201-185705-80810772`) |
| HealthKit workout sharing authorized | **Pass**: `s1-status.txt` = `S1 STATUS sharingAuthorized` (twice), `s1-sheet.png` shows "S1 HealthKit / sharingAuthorized" with the Request button. The grant given in Device Hub survived a rebuild (`rm -rf build`) and reinstall of the same bundle id (`simctl install` over the old app, no uninstall or erase) |

### Spike S2: Swift on Linux

**Status: pass** (task 0.2, run on the Build_Host on 2026-11-30 and again on 2026-12-01 with the Mac's Swift version; no Mailbox request). A throwaway Foundation-only SwiftPM package with JSON decoding (`JsonSpike`: `MatchSummary` and `MatchCodecTests`) builds and passes `swift test` in the official image on the Build_Host.

| Item | Value |
|---|---|
| Image | `swift:6.4.2-bookworm` (rerun 2026-12-01 to match Xcode 27.2's Swift 6.4.2, recorded by S1) |
| Digest | `sha256:ba9cf5581a1e3995eea88826033863114e2dbca8c0e7f6af1988d7cbb3fdce40` |
| Swift | 6.4.2 (`swift-6.4.2-RELEASE`), `x86_64-unknown-linux-gnu` |
| Tests | 3 of 3 passed (`testDecode`, `testMissingFieldRejected`, `testRoundTrip`) |
| Logs | `/tmp/futbol-s2-spike/` (`pull-6.4.2.log`, `test-6.4.2.log`; package in `JsonSpike/`) |

The first run (2026-11-30) used `swift:6.4.3-bookworm` (digest `sha256:92d8f5e313f768e936e0944ceca3c31bd93ff5be9d7453b4838098b49db8b38b`, logs `pull.log`, `test.log`) and also passed 3 of 3. The image tag must match the Mac's Swift version; spike S1 recorded 6.4.2, so use `swift:6.4.2-bookworm` until Xcode changes.

### Spike S3: Android on the Build_Host (Linux)

**Status: pass, native** (task 0.3, run on the Build_Host on 2026-11-30; no Mailbox request). The command-line SDK, a Gradle build of an empty Wear app, and one Robolectric + Roborazzi screenshot test with native graphics all run directly on the Build_Host. `tools/android-docker/` was not needed and was not created. The Mac fallback was not needed.

#### Build_Host

| Item | Value |
|---|---|
| OS | Amazon Linux 2, kernel 5.10, x86_64, no `/dev/kvm` |
| glibc (`ldd --version`) | 2.26 |
| System Java | `java-17-amazon-corretto-headless` 17.0.21.1 (JRE only, no `javac`) |

#### What was installed (all under the home directory, nothing system-wide)

| Component | Location | Version |
|---|---|---|
| Corretto 17 JDK (tarball) | `~/.local/jdk/amazon-corretto-17.0.21.1.2-linux-x64` | 17.0.21.1 |
| Corretto 21 JDK (tarball, test JVM only) | `~/.local/jdk/amazon-corretto-21.0.13.1.2-linux-x64` | 21.0.13.1 |
| Android command-line tools | `~/Android/Sdk/cmdline-tools/latest` | 23.0.0 (`sdkmanager` reports Android CLI 1.1.16919734; still works, prints a deprecation notice) |
| platform-tools | `~/Android/Sdk/platform-tools` | 37.0.3 |
| build-tools | `~/Android/Sdk/build-tools/36.1.0` | 36.1.0 |
| platforms | `~/Android/Sdk/platforms` | android-36, android-37.0, android-37.1 |

The system JRE cannot build Android code: Gradle fails with "Toolchain installation ... does not provide the required capabilities: [JAVA_COMPILER]". Set `JAVA_HOME` to the user-home JDK 17.

#### Checks

| Check | Result |
|---|---|
| `aapt2 version` (build-tools 36.1.0) | Runs. Needs at most `GLIBC_2.16` |
| `d8 --version` | Runs (D8 9.0.3-dev) |
| `adb version` | Runs (1.0.41, 37.0.3) |
| AGP's own aapt2 (`com.android.tools.build:aapt2:9.5.3-16666295`, from Maven) | Runs (`processDebugResources` succeeds) |
| `./gradlew :app:assembleDebug`, empty Wear app | `BUILD SUCCESSFUL`, `app-debug.apk` 30 MB |
| `./gradlew :app:recordRoborazziDebug`, `@GraphicsMode(NATIVE)`, `@Config(sdk = [34])`, Java 17 test JVM | 1 test, 0 failures; 454 × 454 PNG written |
| Same test with `@Config(sdk = [36])`, Java 17 test JVM | Fails: "Android SDK 36 requires Java 21 (have Java 17)" |
| Same test with `@Config(sdk = [36])`, Java 21 test JVM (Gradle toolchain for `Test` tasks only) | 1 test, 0 failures; PNG written |

Robolectric's native graphics runtime (`org.robolectric:nativeruntime`) loads and renders on glibc 2.26.

#### Throwaway project

`~/spike-s3/wearspike` (outside the repository, not committed): Gradle 9.9.3 wrapper, AGP 9.5.3 (built-in Kotlin), `org.jetbrains.kotlin.plugin.compose` 2.4.21, Compose BOM 2026.11.01, `activity-compose` 1.13.0, `androidx.wear.compose:compose-material3` 1.7.2, `minSdk 33`, `targetSdk 36`, Robolectric 4.18.1, Roborazzi 1.79.0 (Gradle plugin, core and compose), JUnit 4.13.2, `ui-test-junit4`. Logs are in `~/spike-s3/logs/` (`native-tools.log`, `native-assemble.log`, `native-roborazzi-sdk34.log`, `native-roborazzi-sdk36-jdk21.log`, `sdk-install*.log`).

The screenshot shows the text on a near-white background because the spike screen sets no background; this is the spike app, not a rendering fault.

#### Findings that affect the design's technology stack

1. **compileSdk.** Current AndroidX releases (Compose 1.13.0 via BOM 2026.11.01, `androidx.core` 1.19.0, Wear Compose 1.7.2) fail `checkDebugAarMetadata` unless the app compiles against API 37.1. The spike used `compileSdk { version = release(37) { minorApiLevel = 1 } }`. The design's `compileSdk 36` holds only with older library versions.
2. **Test JVM.** Robolectric 4.18.1 needs Java 21 for SDK 35+ sandboxes. Keep JDK 17 for the build and run `Test` tasks on a Java 21 toolchain, or limit Robolectric to `sdk = [33, 34]`.
The user then chose JDK 21 (Corretto 21) for the whole Android build and test chain, with Java 17 bytecode (design "Technology stack", Java row); items 2 and 3 describe the options as found.

3. **JDK.** The Build_Host's Corretto 17 is the headless JRE. `scripts/android.sh` must point `JAVA_HOME` at a full JDK (here the user-home tarball) and set `org.gradle.java.installations.paths` for the Java 21 test toolchain, with auto-download off.

#### Reproduce

```sh
export JAVA_HOME=~/.local/jdk/amazon-corretto-17.0.21.1.2-linux-x64
export ANDROID_HOME=~/Android/Sdk
cd ~/spike-s3/wearspike
./gradlew --no-daemon :app:assembleDebug
./gradlew --no-daemon :app:recordRoborazziDebug
```

### Spike S4: Wear emulator on the Mac

**Status: pass with the design's fallback for speed** (task 0.4, 2026-12-03, Mailbox request `20261203-185803-a5ef27c2`; results below). Image: **Wear OS 7.0**, package `system-images;android-37.0;android-wear-signed;arm64-v8a` (revision 1), API 37 (Android 17). Mailbox word: `spike-s4` (runs `spikes/s4-wear/run-s4.sh`).

**Wear OS 7 by user decision.** The design and task 0.4 name a Wear OS 5 (API 34) image. The user installed the Wear OS 7.0 image instead and chose to run S4 on it. Wear OS 5 (and Wear OS 4/6) behaviour is **untested**: the permission table, the `START_STICKY` restart and `adb root` go on the real-watch checklist for any watch on API 33–35.

Throwaway project: `spikes/s4-wear/` (AGP 9.5.3, Kotlin 2.4.21, Gradle 9.9.3 wrapper, compileSdk 37.1, `minSdk 33`, `targetSdk 36`, JDK 21 with Java 17 bytecode, `health-services-client` 1.1.0, `connect-client` 1.1.0; no `INTERNET`). The manifest declares both `BODY_SENSORS` and `android.permission.health.READ_HEART_RATE` (no `maxSdkVersion`), so the probe can tell which one Health Services enforces. `run-s4.sh`:
1. Uses a running watch device (`ro.build.characteristics` contains `watch`; the phone AVD `Pixel_3a_API_34` is skipped and left running), else picks the installed image `$ANDROID_HOME/system-images/android-*/android-wear*/arm64-v8a` with the highest API level (`S4_WEAR_IMAGE=<package or path>` overrides), reuses an AVD on that image or creates `S4_Wear_API_<api>[_<tag>]` with the image's `tag.id` and `target`, and starts it headless on port 5580 (`ANDROID_SERIAL=emulator-5580`). With no Wear image installed it ends with `needs-user:` and the SDK Manager steps. It records the image package, API level, fingerprint and Health package versions (`environment.txt`, `S4 RESULT image.*` and `os.*` lines).
2. Builds with JDK 21 if the Mac has one; otherwise it installs the APKs in `spikes/s4-wear/prebuilt/`, built on the Build_Host with Corretto 21 (refresh them there with `./gradlew assembleDebug assembleDebugAndroidTest` after a source change).
3. Probe (`S4ProbeTest`): per permission set (none, `BODY_SENSORS`, `READ_HEART_RATE`, `ACTIVITY_RECOGNITION`, `ACCESS_FINE_LOCATION` + `COARSE`), granted with `pm grant` after revoking the rest, it starts a `SOCCER` exercise with one data type at a time, with `MainActivity` in front; the location set runs once more without a visible activity.
4. Data (`S4DataTest`, every permission granted): `HealthConnectClient.getSdkStatus()`, the `SOCCER` capabilities, the first arrival per data type with the emulator's default synthetic data, and `input keyevent KEYCODE_STEM_1` into the activity.
5. Restart: starts the exercise from the activity, goes HOME, tries `adb root`, kills the process (`kill -9` with root, else `am crash`) and records the `START_STICKY` restart. Only type names and times are logged, never heart rate values or coordinates.

Requests: `20261203-185143-7252eaad` (`needs-user`: no JDK 21 on the Mac; Android Studio now bundles JBR 25.0.4.1; fixed by the `prebuilt/` fallback), `20261203-185244-aeb81276` (FAIL: `SPEED` is not a `SOCCER` capability, and the background-only probe rejected `LOCATION`; the emulator it created stayed running), `20261203-185803-a5ef27c2` (pass with fallback; probe with the activity in front). Earlier request `20261201-205338-33301de4` ended `needs-user` because the hardcoded Wear OS 5 image was missing.

#### Results (2026-12-03, request `20261203-185803-a5ef27c2`)
Mac: Darwin arm64, Android emulator 37.3.10.0; the AVD booted in about 27 s (cold boot, request `20261203-185244-aeb81276`).
| Item of task 0.4 | Result |
|---|---|
| Image | `system-images;android-37.0;android-wear-signed;arm64-v8a` ("Wear OS 7.0"), API 37, fingerprint `google/sdk_gwear_arm64/emu64a:17/CP2A.260330.028.E2/15706224:user/release-keys`, build type `user` (`ro.debuggable=0`), arm64-v8a. AVD `S4_Wear_API_37_0_android_wear_signed` (created by the script), serial `emulator-5580`. Health Services `com.google.android.wearable.healthservices` versionName `0.82.25.888698041` |
| APK install (`minSdk 33`, `targetSdk 36`, compileSdk 37.1) | Installs and runs on API 37 |
| `SOCCER` capabilities | Supported. Data types: `HeartRate` (sample and stats), `Location`, `Distance` and `Calories` (delta and total), `Steps`. **No `Speed` or `SpeedStats`** |
| Data within 30 s (default synthetic data, all permissions) | `HEART_RATE_BPM` 1.1 s, `HEART_RATE_BPM_STATS` 1.1 s, `DISTANCE_TOTAL` 1.1 s, `CALORIES_TOTAL` 1.1 s, `LOCATION` 15.1 s. `SPEED` cannot be configured (not a capability), so the design's fallback applies: the adapter computes speed (and its average and maximum) from the location fixes. The legacy `whs.USE_SYNTHETIC_PROVIDERS` broadcast changed nothing (request `20261203-185244-aeb81276`) |
| `KEYCODE_STEM_1` | `input keyevent KEYCODE_STEM_1` reaches `MainActivity.onKeyDown` |
| `HealthConnectClient.getSdkStatus()` on the watch | `SDK_UNAVAILABLE` (1); the framework `healthconnect` service is absent, although the packages `com.google.android.healthconnect.controller` (versionName `17`) and `com.google.android.health.connect.backuprestore` are installed. Requirement 7.8: the Wear_App has no direct Health Connect write path; Health Connect goes through the Android_Companion |
| `pm grant` | Every grant succeeded: `BODY_SENSORS`, `health.READ_HEART_RATE`, `ACTIVITY_RECOGNITION`, `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION`, `POST_NOTIFICATIONS` (11 runtime permissions granted in the all-permissions step) |
| Permission per Health Services data type (probe, activity in front) | See the table below |
| `adb root` | Does not work: `adbd cannot run as root in production builds` (user build) |
| Kill method for task 5.12 | `adb shell am crash io.github.rrivaden.futbol` (`CrashedByAdbException: shell-induced crash`). ActivityManager logs `Scheduling restart of crashed service … in 1000ms`; the restart came about 2 s later with a new PID (5037 → 5103) |
| `START_STICKY` restart, `startForeground(health)` | **Succeeds** (`restart.startForeground_health=ok`, null intent, "restarted by system" logged). ActivityManager logs `FGS type change … from 264 to 256` (health + location → health). The exercise was still `OWNED_EXERCISE_IN_PROGRESS`, and data arrived 0.3 s after the restart, including `LOCATION`. No `ForegroundServiceStartNotAllowedException`, so the design's S4 fallback for Requirement 4.10 is not needed on this image |

Permission each data type needs on Wear OS 7 (API 37, `targetSdk 36`); "accepted" means `startExerciseAsync` with that type alone succeeded, and every rejection is a `SecurityException: Missing permissions: [<permission>]` naming the permission:
| Data type | Needs | Notes |
|---|---|---|
| `HEART_RATE_BPM`, `HEART_RATE_BPM_STATS` | `android.permission.health.READ_HEART_RATE` | `BODY_SENSORS` granted (and reported granted by `checkSelfPermission`) is **not** enough: rejected with "Missing permissions: [android.permission.health.READ_HEART_RATE]" |
| `LOCATION` | `ACCESS_FINE_LOCATION`, effective only while the app is visible | With the same grant but no visible activity it is rejected with "Missing permissions: [ACCESS_FINE_LOCATION]" (while-in-use permission). An exercise already running keeps delivering `LOCATION` after HOME and after the restart |
| `setIsGpsEnabled(true)` | `ACCESS_FINE_LOCATION` | Rejected without it, also when only `HEART_RATE_BPM` is configured |
| `DISTANCE_TOTAL`, `CALORIES_TOTAL` | `ACTIVITY_RECOGNITION` | |
| `SPEED`, `SPEED_STATS` | — | Not supported for `SOCCER` on this image |

#### Implications for phase 5 (Wear_App)
- `DataTypes.forConfig` (design "Permissions, foreground-service type and data types"): on API 36+ the heart rate types need `READ_HEART_RATE` only; `BODY_SENSORS` counts only on API 33–35 (untested here, real-watch checklist). `LOCATION` and the GPS flag need `ACCESS_FINE_LOCATION`, and the exercise must be started while the activity is visible, which kickoff already is. `SPEED` and `SPEED_STATS` drop out of the capability intersection on this image, so the adapter computes speed, average and maximum from the `LOCATION` fixes (the design's S4 fallback for missing types); the Match_Record `route` speed is then the computed value.
- Wear_App manifest: `BODY_SENSORS` with `maxSdkVersion="35"` plus `android.permission.health.READ_HEART_RATE`, as design "Permissions (Wear OS)" lists; the runtime request on API 36+ must ask for `READ_HEART_RATE`.
- Requirement 4.10: the foreground restart with type `health` works after `am crash` on Wear OS 7; the notification path stays for the location-only case and any refused restart. Task 5.12 kills with `adb shell am crash io.github.rrivaden.futbol` (no `adb root` on the `user` image) and asserts the new PID and "restarted by system".
- Requirement 7.8: no Health Connect on the watch (`SDK_UNAVAILABLE`), so the Wear_App never writes Health Connect directly.
- Mac builds: Android Studio now bundles JBR 25, so `scripts/android.sh` on the Mac (task 3.x, `android-emu-test`) needs a JDK 21 there (for example Corretto 21 and `JAVA_HOME`), or APKs built on the Build_Host.
- Real-watch checklist: Wear OS 5 (API 34) permission table (`BODY_SENSORS`), `startForeground(health)` on a sticky restart, `SPEED` availability for `SOCCER` on real hardware, and how often the system kills the process during a Match.

### Spike S5: Data Layer

**Status: pass** (task 0.5, 2026-12-05, Mailbox request `20261205-172419-611f4e91`; files in `~/futbol-sim/results/20261205-172419-611f4e91/` on the Build_Host: `summary.txt`, `environment.txt`, `nodes-watch.txt`, `closed-watch.txt`, `closed-phone.txt`, `build.log`, `install.txt`). With the paired emulators, `futbol_phone` is reachable from the watch and a 500 KB asset data item sent with `setUrgent()` reaches the phone's `WearableListenerService` with the phone app force-stopped; size and SHA-256 match and the ack returns to the watch. The S5 fallback (`ChannelClient` with the companion opened manually) is **not needed**. Mailbox word: `spike-s5` (runs `spikes/s5-data-layer/run-s5.sh`).

Throwaway project: `spikes/s5-data-layer/` (AGP 9.5.3, Kotlin 2.4.21, Gradle 9.9.3 wrapper, compileSdk 37.1, `targetSdk 36`, JDK 21 with Java 17 bytecode, `play-services-wearable` 19.0.0, no other dependency). Two modules, both with `applicationId` `io.github.rrivaden.futbol` and the debug signing config `android/debug.keystore`:
- `:wear` (`minSdk 33`): `SendActivity`, started with `am start`. It records the connected nodes and `CapabilityClient.getCapability("futbol_phone", FILTER_REACHABLE / FILTER_ALL)` (counts and `isNearby` only), puts a data item at `/futbol/match/<uuid>` with a 500 KiB (512000-byte) random `Asset`, its `size`, `sha256` and `sentAtMs`, with `setUrgent()`, and waits up to 120 s for `/futbol/ack/<uuid>` through a `MessageClient` listener.
- `:phone` (`minSdk 29`): `res/values/wear.xml` declares the capability `futbol_phone`. `PhoneListenerService : WearableListenerService` with the `DATA_CHANGED` intent filter (`wear://*/futbol/match` prefix) reads the asset with `getFdForAsset` (limit 4 MiB), checks size and SHA-256, sends `/futbol/ack/<id>` (or `/futbol/reject/<id>`) to the source node and deletes the data item. A launcher `MainActivity` exists only for the fallback case below.

**`android/debug.keystore`** (repository root) is a **debug-only** key, created for S5 with `keytool -genkeypair -keystore android/debug.keystore -storepass android -alias androiddebugkey -keypass android -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Android Debug,O=Android,C=US"`. Its password is public by design; it must never sign a release build. Certificate SHA-256 `d53d85ee3dfbb46b089178cdf965a40df9a65dfec2f9a6013a06795dc2d07bb4`. Since task 3.1 the `android/` build (`:wear` and `:phone`, one debug signing config) signs every debug APK with it, so APKs built on the Build_Host, the Mac or CI share one certificate; `android/` defines no release signing config.

Build split (as the design requires): the watch APK is built on the Build_Host (`JAVA_HOME=~/.local/jdk/amazon-corretto-21.0.13.1.2-linux-x64 ./gradlew :wear:assembleDebug`, then copied to `spikes/s5-data-layer/prebuilt/wear-debug.apk`); `run-s5.sh` builds the phone APK on the Mac with `./gradlew :phone:assembleDebug` and the JDK 21 of `/usr/libexec/java_home -v 21` (Corretto 21; Android Studio's JBR is now 25 and is not used). Refresh `prebuilt/` after any `:wear` change.

`run-s5.sh`:
1. Uses running emulators, found by AVD name (`adb -s <serial> emu avd name`; defaults `Wear_OS_XL_Round` and `Pixel_3a_API_34`, `S5_WEAR_AVD` / `S5_PHONE_AVD` override), because Android Studio gives them new serials on each start; if a named AVD is not running, the watch is any device whose `ro.build.characteristics` contains `watch` and the phone the first other device (`S5_WATCH_SERIAL` / `S5_PHONE_SERIAL` override). Only with no watch or no phone running does it start the AVD headless (watch on port 5580, phone on 5590). It never stops or restarts an emulator, so a pairing survives the run. Every `adb` call names its device with `-s`.
2. Checks that the phone has Google Play, records both devices (`environment.txt`), builds the phone APK, compares both APKs' signing certificates with `apksigner verify --print-certs` (stops if they differ) and lists their permissions with `aapt2 dump permissions`.
3. Installs both APKs, then checks pairing: the watch app reports its connected nodes. With none, and a companion app installed but no `adb forward tcp:5601` on the phone (pairing done earlier, emulators restarted), it restores that forward once (loopback only on the Mac) and checks again. Still none ends with `needs-user:` and the pairing steps below.
4. Case `closed`: `am force-stop io.github.rrivaden.futbol` on the phone (no process, package in stopped state), then the watch sends and waits for the ack. The phone's `S5 RESULT phone.*` lines show whether Google Play services started the service (`phone.service_created`, new PID), the asset check and the ack.
5. Case `opened` (only if `closed` got no ack): the phone app's activity is started and sent HOME, then the same send. It tells a stopped-state problem from a delivery problem.
6. Passes when `futbol_phone` is reachable (≥ 1 node) and the `closed` case gets `ack size=512000 size_ok=true sha_ok=true`. Only counts, sizes, times and hashes are logged; no node names or accounts.

#### One-time pairing (manual, on the Mac)
The steps are in "One-time Wear-phone pairing (S5)". On 2026-12-05 the phone had been started headless by a spike, so both emulators were stopped first and started from Device Manager with windows. They came up as `emulator-5558` (phone) and `emulator-5556` (watch); the serials are not fixed, `run-s5.sh` finds the devices by AVD name. Both were left running after the pairing. At the time of S5 the forward-restore path had not been needed; request `20261214-210501-096929ff` later started both emulators and `sync-pairing` passed.
#### Results (2026-12-05)
Requests: `20261203-201908-217e5887` (FAIL: script bug, `set -e` stopped on an empty permission list; fixed), `20261203-202248-e0ca4be2` (`needs-user`: not paired, 0 connected nodes, no companion app), `20261205-172419-611f4e91` (**pass**, after the pairing above; `run-s5.sh` now finds the devices by AVD name).
| Check | Result |
|---|---|
| Watch | `emulator-5556`, AVD `Wear_OS_XL_Round`, Wear OS, API 37, `google/sdk_gwear_arm64/emu64a:17/CP2A.260330.028.E2/15706224:user/release-keys`, Google Play services 26.11.36 |
| Phone | `emulator-5558`, AVD `Pixel_3a_API_34`, API 34, `google/sdk_gphone64_arm64/emu64a:14/UE1A.230829.036.A4/12096271:user/release-keys`, Google Play services 26.45.31, Play Store 54.7.12-34, Google Pixel Watch 5.2.0.1030635967 (no Wear OS by Google) |
| Emulator / host | Android Emulator 37.3.10.0, macOS arm64 |
| Mac phone build | Corretto 21.0.13.1 from `java_home -v 21`, success |
| Signing | Watch APK (Build_Host) and phone APK (Mac) both SHA-256 `d53d85ee…07bb4`: **match** (`apksigner` 36.1.0 on the Build_Host, 36.0.0 on the Mac) |
| Permissions | Neither APK declares any permission: `play-services-wearable` 19.0.0 merges **no `INTERNET`** |
| Install | Both install (`install -r`) |
| Pairing | Paired: forward to phone `tcp:5601` present, 1 connected node (nearby) |
| `futbol_phone` reachable | **Yes**: `FILTER_REACHABLE` 1 node, `FILTER_ALL` 1 node, nearby |
| Delivery with the phone app closed | **Yes**: before the send the phone app had no process and `stopped=true` (after `am force-stop`); Google Play services created `PhoneListenerService` in a new process and delivered the data item |
| Size / SHA-256 | 512000 bytes, `size_ok=true sha_ok=true` on the phone (and echoed in the ack) |
| Latency | `putDataItem` 57 ms on the watch; phone receipt 709 ms after the watch's `sentAtMs` (both emulators share the Mac clock); ack on the watch 684 ms after the put completed |
| Ack | **Received** on the watch (`/futbol/ack/<id>`, `payload=ack size=512000 size_ok=true sha_ok=true`); the phone deleted the data item afterwards (1 item) |
| Case `opened` | Not run (only runs if `closed` gets no ack) |
#### Implications for phase 5 task 5.11 and phase 6 / open decision 3
- **Task 5.11 as designed.** A `DataClient` data item with an `Asset`, `setUrgent()` and `sentAtMs` reaches a force-stopped phone app's `WearableListenerService` (`DATA_CHANGED` filter on the `/futbol/match` path prefix) in well under a second, and the `MessageClient` ack returns. `OutboxListenerService` and the ack/reject handling can follow the design; no `ChannelClient` fallback and no "open the companion" step. The `futbol_phone` capability from `res/values/wear.xml` is visible to `CapabilityClient` with `FILTER_REACHABLE`, so the reachability trigger for re-send can use it. The phone deleting the data item after the ack works.
- **Signing and permissions.** One committed debug keystore gives the same certificate on the Build_Host and the Mac, so cross-machine builds can talk over the Data Layer; `android/` (task 3.1) keeps one signing config pointing at `android/debug.keystore`. The Wear_App and Android_Companion manifests need no `INTERNET` for the Data Layer.
- **Decision 3.** The Android sync of option A (and C) works with the phone app closed, as Requirement 9.2 assumes; the remaining cost of A on Android is the one-time manual emulator pairing (above), a precondition for any companion test on the Mac. The S5 fallback, which would have dropped the "phone app closed" sync, is not needed.

### Spike S6: watchOS workout

**Status: pass with the design's manual HealthKit grant fallback** (task 0.6, 2026-12-01, Mailbox request `20261201-233202-ab6aef6b`; files in `~/futbol-sim/results/20261201-233202-ab6aef6b/` on the Build_Host: `summary.txt`, `s6.log`, `s6-app.log`, `auth1.log`/`auth2.log` with `auth*-trees.txt`, `devicehub-menus.txt`, screenshots). The S6 fallback (pause only in `finalize()`) is **not needed**. The HealthKit grant was given by hand: `HealthAuthSetupTest` did not accept the sheet itself (see below). Mailbox word: `spike-s6`.

Environment: Xcode 27.2 (27B52), watchOS 27.2 simulator runtime, the pinned Apple Watch Series 12 (42mm) `70897C5B-1E88-44D8-A496-8FC324C0B6D5` (picked by name, see "Pinned watch simulator"), Device Hub running, no `DEVELOPMENT_TEAM`.

Throwaway project: `spikes/s6-workout/` (`project.yml`, `Sources/S6WorkoutApp.swift`, `UITests/S6WorkoutUITests.swift`, `pitch-loop.gpx`, `run-s6.sh`; bundle id `io.github.rrivaden.spike.s6workout2`, new so the grant starts at `notDetermined` without an erase). `run-s6.sh` builds the app and UI tests, runs `DoubleTapProbeTest`, `HealthAuthSetupTest` twice, plays the GPX with `simctl location start`, launches the app with `-S6Scenario workout` (`prepare()`, 15 s, `startActivity`, 75 s running, `pause()`, 150 s paused), moves it to Always On with the Device Hub menu item "Controls > Lock" during the running and the paused part, kills it with `simctl terminate`, relaunches it with `-S6Scenario recover` and ends, finishes and queries the workout. The app writes `S6 RESULT key=value` lines and one `S6 TICK` line per 1 Hz `DispatchSourceTimer` tick (scene state, `isLuminanceReduced`, gap since the previous tick).

#### Results (2026-12-01)

| Item (task 0.6) | Result |
|---|---|
| `.soccer` session | Pass: `session_create=ok activity=soccer`; states `notStarted → prepared → running → paused`, recovered `paused → ended` |
| Builder data types | `typesToCollect` and `builder_types` = ActiveEnergyBurned, BasalEnergyBurned, DistanceWalkingRunning, HeartRate; builder statistics present for all four; 48 HR samples |
| `pitch-loop.gpx` | Plays (9 waypoints × 4, 3 m/s): 226 locations received and inserted into the route builder before the kill, 15 more after recovery; `finishRoute` ok |
| 1 Hz timer and haptics in Always On, running session | Timer pass: Always On reached (`isLuminanceReduced` = true on 54 of the 74 running ticks, scene `inactive`), no suspension; max gap 1057 ms while away, 2250 ms once in the foreground (tick 20, the tick just before the Lock click). Haptics: `play(.click)` called 10 times while away; whether it is felt cannot be checked on the simulator |
| Paused session, Always On for 2 minutes | Pass: 152 ticks (about 2.5 min) away with `isLuminanceReduced` = true, max gap 1234 ms, 30 `play(.click)` calls; the app was not suspended. S6 fallback not needed |
| `finishWorkout` queryable | Pass: `endCollection`, `addMetadata`, `finishWorkout` ok; the query by run id finds 1 workout, `.soccer`, 75 s duration, statistics for all four types, metadata run id matches, 1 route. Events: lap 1, segment 1, pause 1 (added by `pause()`), resume 0 |
| `recoverActiveWorkoutSession` after killing the app | Pass after a relaunch: the system did not relaunch the app within 15 s of `simctl terminate`; `run-s6.sh` launched it, the recovery delegate was called, `recover_session=ok state=paused activity=soccer`, builder start date and elapsed time (75 s) intact, **builder `dataSource` absent** after recovery |
| `HealthAuthSetupTest` accepts the sheet; grant survives a second run without erase | Run 1 passed only because the grant was given by hand while the test waited (`auth_ui_taps=none`, `auth_ui_path=none`, `auth_ui_sheet_seen_in=none`; the status went from `notDetermined` to `sharingAuthorized` after about 50 s). Run 2: `auth_ui=already_authorized`, so the grant persists across runs without erase. The test itself never accepted the sheet (history below) |
| Double Tap on a zero-opacity `.handGestureShortcut(.primaryAction)` button | Not verifiable on the simulator: Device Hub has no Double Tap menu item. The hidden button is in the element tree but not hittable from XCUITest |
| HR samples after `prepare()`, before `startActivity` | Yes: 3 samples while `prepared` |
| Basal energy samples | Yes: `basal_energy_collected=yes`, statistic present in the builder and in the saved workout |
| HealthKit authorization | `sharingAuthorized` for workout, route, heart rate, active energy, basal energy and distance |

History (2026-12-01): `20261201-205532-da1b279f` and `20261201-230613-493f8707` ended `needs-user`. The sheet is hosted by Carousel (`com.apple.Carousel`), not the app: the test found and tapped `UIA.Health.WatchAuthSheet.ReviewButton` there, but the next query failed with "No matches found for Descendants matching type Button" (205532) or "… type Switch" on the Write Access page (230613), because the sheet's elements disappear from the tree between snapshot and tap. In `20261201-233202-ab6aef6b` the sheet was on screen (`auth1-1.png`, Write Access page) but absent from both the app and the Carousel trees, so the test tapped nothing. `20261201-231045-568e54c2` passed every item except that "Apple > Lock Screen" did not reach Always On (`isLuminanceReduced` never true), so its timer verdicts are invalid; it also found the old bundle id already granted, which is why the bundle id changed.

#### Implications for phase 8 (watchOS)

- **No S6 fallback.** `HKRecorder.stop()` pauses the session as designed; a paused session keeps the 1 Hz timer running in Always On.
- **Always On in tests:** Device Hub menu "Controls > Lock" (it sets `isLuminanceReduced`); "Apple > Lock Screen" does not.
- **Timer gaps.** The design derives every time from `TimeSource.nowMs()` timestamps (`MatchClock` accumulates `nowMs()` differences, `elapsedTimeMs = nowMs() − startedAtMs`); the tick only triggers a recompute and is not counted. A 2.25 s gap therefore delays one display update and at most one end-of-half alert check by about 1.25 s and causes no drift.
- **HealthKit grant: manual precondition.** The design's premise that `HealthAuthSetupTest` accepts the sheet is unproven on watchOS 27.2. The design's HealthKit fallback applies: a one-time manual grant per simulator (run the app with `-FutbolRequestHealthAuth`, tap Review, Turn On All including Workouts, Allow; never X or Don't Allow, which gives `sharingDenied` until an erase) is a precondition outside CI control, and `HealthAuthSetupTest` only checks the status. See "The one-time HealthKit grant (manual, per simulator)".
- **Recovery** must assign a new `HKLiveWorkoutDataSource` to the recovered builder; recovery was tested only with a relaunch, the automatic relaunch stays on the real-watch checklist.
- **Builder data:** the distance statistic is present, but S6 did not check that it grows. On the simulator it stays near 0 because it does not follow `simctl location`, so task 8.11 added the route-sum fallback (shown distance = larger of builder and route sums); basal energy arrives, so watchOS shows total kcal (Parity F9). HR status can show live values before kickoff.
- **Double Tap** stays open for the real-watch checklist; UI tests drive the Primary_Action with the visible button.

### Spike S7: WatchConnectivity

**Status: pass** (task 0.7, 2026-12-02, Mailbox request `20261202-231102-fbf715ec`). `transferFile` (watch → phone) and `transferUserInfo` (both directions) are delivered between the paired simulators, with the simulator-only `wcd` shim described below loaded. Mailbox word: `spike-s7` (runs `spikes/s7-watchconnectivity/run-s7.sh`). Throwaway apps: S7Phone (iOS) with the embedded S7Watch app, on the pinned watch simulator and its paired iPhone simulator.

The watcher hung while delivering this run's result (an ssh ControlMaster bug in `mac-sim.sh`, fixed separately), so no result file reached the Build_Host. The run is identified by its results directory, `~/futbol-sim/results/20261202-231102-fbf715ec/` (`summary.txt`, section "Verdicts", and `s7.log`). `run-s7.sh` itself finished: `RESULT: pass`, exit 0 after 281 s.

#### Results (2026-12-02)

| Item | Value |
|---|---|
| Xcode | 27.2 (27B52), no `DEVELOPMENT_TEAM` |
| Watch simulator | Apple Watch Series 12 (42mm), `70897C5B-1E88-44D8-A496-8FC324C0B6D5`, watchOS 27.2 (the S1 pin) |
| Phone simulator | iPhone Air, `D1A97816-D24B-4A8B-8A6B-1B86BF5D2B4E`, iOS 27.2 |
| Pair | `FA45E801-DC4B-431A-9E4C-AA39A06C1A6C`, active and connected (existing pair) |
| Shim | `s7wcdfix.dylib` loaded in `wcd` on both devices (`S7FIX loaded` and `forwarding resource` lines in both syslogs) |

| Check | Result |
|---|---|
| Activation | both `activated`, no error (watch 50 ms, phone 96 ms) |
| `isPaired` / `isWatchAppInstalled` (phone), `isCompanionAppInstalled` (watch) | yes / yes / yes; watch launches until the companion was seen: 1 |
| `transferFile` watch → phone (A, 512,000 bytes) | **pass**: delivered, size and SHA-256 match, latency 6,470 ms |
| `transferUserInfo` phone → watch ack (A) | **pass**: delivered on the first send, round trip 7,080 ms; deferrals 0, 7006 retries 0 |
| `transferUserInfo` watch → phone (`wprobe`) | **pass**: latency 6,545 ms |
| `transferUserInfo` phone → watch probe (after the ping) | **pass** |
| `updateApplicationContext` both ways | **pass** (phone → watch ack context round trip 11,051 ms; watch → phone context with the file) |
| `sendMessage` both ways | **pass** (phone → watch ack 8,111 ms; watch → phone ping, reply round trip 2,873 ms) |
| `sendMessageData` watch → phone, 512,000 bytes | one message: `WCErrorDomain` 7009 (payload too large) after 50 ms; 8 chunks of 64 KB: delivered, SHA-256 match, 19,580 ms |
| B: phone app not running | not woken in the background within 45 s (0 system launches); delivered within 45 s after launching the phone app; ack received |
| Cleanup | shim removed on both devices at 279 s (`DYLD_INSERT_LIBRARIES now ''`, `wcd` restarted) |

#### History

| Request | Result and cause |
|---|---|
| `20261201-235111-61112f05`, `20261202-004822-a3139b13`, `20261202-010857-104a20cd` | FAIL, no shim: `transferFile` and `transferUserInfo` reported success on the sender and never arrived. Cause: the simulator's `wcd` drops IDS resource transfers (see the root cause below). Led to the shim. |
| `20261202-180441-3c5b92bf` | FAIL, with the shim: transfers arrived, but the phone's A ack failed with `WCErrorDomain` 7006 because it was sent before the phone saw `isWatchAppInstalled`. Fixed by deferring the ack until `isPaired && isWatchAppInstalled` (details below). |
| `20261202-231102-fbf715ec` | pass (above). The ack went out on the first send, so the 7006 retry path was not exercised. |

#### Implications for phase 9 (companion and watchOS sync)

1. Queued transfers (`transferFile`, `transferUserInfo`) need the `wcd` shim on the simulator pair. Simulator end-to-end tests of the companion must load it the same way `run-s7.sh` does (`launchctl setenv DYLD_INSERT_LIBRARIES` in both simulators, restart `wcd`, remove it on every exit path). Without it, those tests fail on the simulator while the code is correct. Real devices need nothing.
2. The iOS simulator does not wake the phone app in the background for a transfer. Simulator tests must launch the phone app and then wait for delivery; background wake-up is left to the real-device checklist.
3. `sendMessageData` rejects a 512,000-byte message (7009). Live messages that carry a whole record must be chunked (64 KB chunks worked) or go through `transferFile`.
4. The phone must not send to the watch before `isPaired && isWatchAppInstalled`; queue and flush on activation and `sessionWatchStateDidChange`, and re-queue on 7006.

#### Root cause of the lost transfers on the simulator

In earlier runs `transferFile` and `transferUserInfo` reported success on the sender and never reached the receiver. In a simulator, IDS hands an incoming WatchConnectivity resource (a `transferUserInfo` or `transferFile` payload) to `wcd` through the message callback, which `wcd` does not implement, so `wcd` drops it. This was found and described by [SimRun](https://github.com/unixzii/SimRun) (`docs/pairing.md`, "WatchConnectivity"). It is a simulator defect; real devices are not affected.

Workaround: `apple/tools/wcd-shim/s7wcdfix.m` (moved from `spikes/s7-watchconnectivity/SimFix/`), a small dylib that adds the missing message method to `wcd` and forwards the resource to `wcd`'s resource method. Scope: simulator only, for the S7 run only; it is never shipped in an app. `run-s7.sh` builds it for both simulator SDKs, sets it with `xcrun simctl spawn <dev> launchctl setenv DYLD_INSERT_LIBRARIES …` on both devices and restarts `wcd`. The library does nothing in any other process. On exit, `launchctl unsetenv` removes it and `wcd` is restarted, which leaves the simulators stock. `S7_NO_FIX=1` runs without the dylib. The app code does not depend on it.

#### Earlier run 20261202-180441-3c5b92bf (with the dylib, FAIL)

`S7FIX` lines in both `wcd` syslogs show the dylib loaded and forwarding resources.

| Check | Result |
|---|---|
| `transferFile` watch → phone (A, 512,000 bytes) | delivered, size and SHA-256 match, ~64 s latency |
| `transferUserInfo` watch → phone (`wprobe`) | delivered |
| `transferUserInfo` phone → watch probe (after the ping) | delivered |
| `transferUserInfo` phone → watch ack (A) | **failed**, `WCErrorDomain` 7006 (watchAppNotInstalled). The phone sent the ack while it still saw `isWatchAppInstalled = no`; `sessionWatchStateDidChange` reported the app installed a moment later. The failed transfer's `userInfo` arrived empty in `didFinish`. |
| `updateApplicationContext` both ways | delivered (the phone's A ack context first threw 7006) |
| `sendMessage` probe watch → phone | pong received |
| `sendMessageData` with 512,000 bytes in one message | `WCErrorDomain` 7009 (payload too large) |
| B: phone app not running | not woken in the background; delivered after launching the phone app; ack received |

Verdict: FAIL, because the A ack was not delivered. The script exited (exit 1 after 652 s), and its cleanup ran: `s7.log` ends with both `wcd` restarts. The run still looked hung because no result file reached the build host after the results upload at 18:15. The stall was therefore in the watcher (`mac-sim.sh`) after it uploaded the results directory, not in `run-s7.sh`. Afterwards the user shut down and booted both simulators by hand to clear the shim.

#### Fixes tested by the passing run (`20261202-231102-fbf715ec`)

1. Phone ack: the phone queues the ack until `isPaired && isWatchAppInstalled`, and flushes the queue on activation and on `sessionWatchStateDidChange`. On a 7006 failure it re-queues the ack, up to 4 attempts. If the 7006 arrives after the watch state has already changed, it retries after 2 s. The verdict counts an ack delivered on a retry as a pass and reports the sends, deferrals and retries.
2. `run-s7.sh` hardening: every external command has a time limit (a bash 3.2 `tmo` helper; macOS has no `timeout`). The waits share a budget (`S7_BUDGET`, default 780 s), so a run takes about 15 min at most. The RESULT line is written before the exit cleanup. An `EXIT` trap stops background jobs and removes the shim on every exit path; it runs both devices in parallel, takes at most ~30 s and is idempotent. At start, the script reads `launchctl getenv DYLD_INSERT_LIBRARIES` on both devices and reports it in `Shim variable at start`. If an earlier run left the variable set, the cleanup removes it.

### Spike S8: Health Connect

**Status: pass** (task 0.8, 2026-12-01, Mailbox request `20261201-030428-88c88399`; results below). Throwaway project: `spikes/s8-health-connect/` (details in its `README.md`). A phone app (`minSdk 34`, compileSdk 37.1, `targetSdk 36`, `connect-client` 1.1.0, AGP 9.5.3, Kotlin 2.4.21, Gradle 9.9.3 wrapper, JDK 21 with Java 17 bytecode) with one instrumented test, `S8HealthConnectTest`, in two flavors: `writeonly` declares only the six `WRITE_*` permissions, `readback` also the six `READ_*` permissions. The four APKs build on the Build_Host (checked on 2026-11-30 with Corretto 21 and compileSdk 37.1 for task 0.0; the build needed two compile fixes in the test and an explicit `kotlinx-coroutines-android` 1.11.0 in the app).

Preparation on the Mac: Android Studio, a JDK 21 (`run-s8.sh` takes `JAVA_HOME` or Android Studio's bundled JBR only if it is version 21, else `/usr/libexec/java_home -v 21`; the 2026-12-01 run used JBR 21.0.10, but Android Studio now bundles JBR 25, so install Corretto 21), an API 34+ phone AVD (arm64, Google APIs or Google Play image) started in Device Manager, so that `adb devices` lists exactly one device (or set `ANDROID_SERIAL`).

Run: `scripts/sim-request.sh spike-s8` on the Build_Host (or `spikes/s8-health-connect/run-s8.sh` by hand on the Mac; `APK_DIR=<dir>` skips the build). `run-s8.sh`:

1. Checks the prerequisites and lists everything missing in one `needs-user:` result with the Android Studio steps for each: Android Studio in `/Applications`, `adb` (`$ANDROID_HOME/platform-tools`, default `~/Library/Android/sdk`), a JDK 21, SDK platform 37.1 (or an accepted SDK license, so Gradle installs it itself), the Android Emulator, a running device. With no device running, it starts the first existing API 34+ arm64 phone AVD headless (`-no-window`, log `emulator.log`) and waits up to 6 min for boot; the emulator keeps running afterwards. With no such AVD it ends with `needs-user:` and the Device Manager steps to create one. More than one device without `ANDROID_SERIAL` also ends with `needs-user:`.
2. Records the emulator (`environment.txt`: API level, fingerprint, ABI, Health Connect packages).
3. Builds both flavors with `./gradlew` on JDK 21: `JAVA_HOME` if it is 21, else Android Studio's JBR, else `/usr/libexec/java_home -v 21` (`build.log`).
4. Per flavor: uninstalls, installs app and test APKs, grants the flavor's permissions with `adb shell pm grant`, runs `am instrument` and collects the `S8 RESULT key=value` logcat lines (`<flavor>-install.txt`, `-grant.txt`, `-permstate.txt`, `-instrument.txt`, `-logcat.txt`).
5. Passes (`RESULT: pass`) when `round_trip=equal` and `upsert=no duplicate` hold in at least one flavor. `writeonly` passing means the read-back needs no `READ_*` declared; only `readback` passing means task 6.6 uses a debug-only manifest with the `READ_*` permissions.

#### Results (2026-12-01)

Mac: Apple M2 Pro, macOS 26.7.3, Android Studio's JBR 21.0.10, Android emulator 36.5.10.0. The script started the existing AVD `Pixel_3a_API_34` headless. Gradle installed SDK platform 37.1 itself (license already accepted); `BUILD SUCCESSFUL in 1m 24s`. Both flavors: `OK (4 tests)`.

| Check | Result |
|---|---|
| Emulator | API 34, `google/sdk_gphone64_arm64/emu64a:14/UE1A.230829.036.A4/12096271`, arm64-v8a, Google Play image (`google_apis_playstore`) |
| Health Connect | Built in; `com.google.android.healthconnect.controller` versionName `14-10541443`; `getSdkStatus()` = `SDK_AVAILABLE` |
| `pm grant`, `writeonly` (6 `WRITE_*`) | 6 of 6 granted |
| `pm grant`, `readback` (6 `WRITE_*` + 6 `READ_*`) | 11 of 12 granted. `READ_EXERCISE_ROUTE` fails: `SecurityException: ... is not a changeable permission type` (it is not a runtime permission that `pm grant` can change on API 34; route reads of other apps' routes go through a user consent flow) |
| Read-back needs `READ_*` declared? | **No.** `writeonly`, with no `READ_*` declared or granted, read its own session (1), HR (2), speed (2), distance (1) and calories (1) records by client record id, and the session's `exerciseRouteResult` was `Data` (the route, without `READ_EXERCISE_ROUTE`) |
| Read-back equality (`t3_roundTrip`) | `round_trip=equal` in both flavors: session (type soccer, title, notes, start/end, `clientRecordVersion` 1, actively recorded, device type watch), 2 laps, 240 route points (time, lat, lon, accuracy), 2 HR records, 2 speed records, distance, calories |
| Upsert, same ids and version 1 again (`t4_upsert`) | `upsert=no duplicate` in both flavors: one record per client record id, Health Connect record ids unchanged (`upsert.same_hc_id=true`) |
| Upsert with a changed title, same version 1 | Applied (`upsert.same_version_change_applied=true`): an equal `clientRecordVersion` overwrites, only a lower one is ignored |
| Upsert with a changed title, version 2 | Applied (`upsert.higher_version_change_applied=true`) |

What this means for later tasks:

- Task 6.6 runs against the normal `:phone` manifest (the six `WRITE_*` permissions); no debug-only manifest with `READ_*` is needed, and its setup grants only the `WRITE_*` permissions with `pm grant`. A debug manifest with `READ_EXERCISE_ROUTE` would not help anyway, because `pm grant` cannot grant it on API 34.
- The design's idempotency rule (version 1 for every record, a retry upserts) holds: a retry gives no duplicate. Because an equal version overwrites, a retry with changed content would replace the stored record rather than be ignored.

### Spike S9: Vector generator

**Status: pass** (task 2.4, run on the Build_Host; no Mailbox request). Pass condition (design, Spikes table): one handwritten vector becomes a generated Monkey C test that passes in `run-tests-batched` within the globals limit. The fallback, Garmin vectors as table tests only, was not needed.

- Vector: `shared/vectors/regulation.json`, id `regulation-01`, targets `garmin`, `android`, `apple`. Default settings (empty `store`: 2 × 45 min, score on, Knockout off): kickoff, metrics every 10 min, goals at 20:30 (home), 40:10 (away) and 23:00 of the second half (home), end-of-half alert at 45:00, End half after 2 min of stoppage, 15 min Half Time, second half with 3 min of stoppage, Summary (`FINISHED`), Save. 23 steps plus `final`, so one `(:test)` function.
- Expected values were captured from the Garmin core, as described in `shared/vectors/README.md` ("Where expected values come from").
- `scripts/build.sh run-tests-batched`: the generated `VecRegulationTest.mc` was planned into batch 5 as a test file (13 files, 356236 bytes, 45% of the size budget). TOTAL passed=352 failed=0 errors=0 (351 existing tests plus `VecRegulation.vecRegulation01`).
- No change to `tools/vectorgen/gen.mjs` was needed.
