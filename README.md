# Futbol Activity Tracker

Connect IQ watch-app for the vívoactive 3 Music (`vivoactive3m`, SDK 9.3.0).

## Repository layout

```
garmin/            Connect IQ app: manifest.xml, monkey.jungle, tour.jungle
  source/          core/, platform/, ui/, FutbolApp.mc
  resources/       drawables/, fit/, strings/
  test/            Run No Evil tests (*.mc)
scripts/           build.sh (Garmin), mac-sim.sh, sim-request.sh
tools/             fit-check/, match-report/, sim-docker/
docs/              fit-schema.md, testing.md, baseline-garmin.md
spikes/            phase 0 spike projects (kept as records), each with run-<sN>.sh
android/           debug.keystore (shared debug signing key, debug only)
developer_key.*    Garmin signing key (git-ignored)
bin/               build outputs (git-ignored)
```

Run every command from the repository root. `scripts/build.sh` reads the app from `garmin/` and writes to `bin/`. The Android apps (`android/`), the Apple apps (`apple/`) and the shared vectors and fixtures (`shared/`) are added in later phases of `.kiro/specs/multi-platform-watch-apps/`.

The Mac request mailbox and its build actions, the simulators and emulators, and the phase 0 spike results are described in [`docs/testing.md`](docs/testing.md).
To set up a new machine (toolchains, restoring the Garmin developer key, build and test commands), see [`docs/setup.md`](docs/setup.md).

## Prerequisites

- Connect IQ SDK 9.3.0, selected in the SDK Manager (`~/.Garmin/ConnectIQ/current-sdk.cfg`), or `monkeyc` on `PATH`.
- `vivoactive3m` device files, downloaded in the SDK Manager.
- Java, for `monkeyc`.
- Docker, for headless tests on Linux.
- A developer key: `scripts/build.sh key` creates `developer_key.der` with openssl and never overwrites an existing key.

## Build

Both builds typecheck at `-l 2` and print the `.prg` size against the memory budget.

- `scripts/build.sh release` builds `bin/futbol.prg`.
- `scripts/build.sh test` builds `bin/futbol-test.prg` with the Run No Evil tests (`--unit-test`).

## Tests

`scripts/build.sh run-tests` builds the test `.prg`, then runs it headless in a Docker image (Ubuntu 22.04 + Xvfb, SDK mounted read-only) with `monkeydo bin/futbol-test.prg vivoactive3m -t`. It exits non-zero unless every test passes. Timeouts, in seconds:

- `SIM_READY_TIMEOUT`: simulator start (default 60).
- `TEST_TIMEOUT`: test run (default 900).

Without Docker (macOS, SDK 9.3.0), after `scripts/build.sh test`:

```
connectiq &
monkeydo bin/futbol-test.prg vivoactive3m -t
```

## Run in the Mac simulator
`scripts/mac-sim.sh` runs on the Mac (macOS `/bin/bash` 3.2 is fine). The Mac connects out over ssh/scp to the build host (the remote build machine that has the SDK and this repo); the build host never connects to the Mac. The build host keeps a copy of the script in `~/futbol-sim/`. Set `DEVDESK` to the build host's ssh destination before every run, for example `export DEVDESK=user@buildhost`; the script stops with an error if it is not set.

One-time setup on the Mac:
```
mkdir -p ~/futbol-sim
scp <buildhost>:futbol-sim/mac-sim.sh ~/futbol-sim/ && chmod +x ~/futbol-sim/mac-sim.sh
```
Normal run: build on the build host over ssh, copy `bin/futbol.prg` to `~/futbol-sim/futbol.prg`, start the Connect IQ simulator if it is not running, and run the app on vivoactive3m with `monkeydo`. Logs show in the terminal; Ctrl-C stops.
```
~/futbol-sim/mac-sim.sh             # build, download, run
~/futbol-sim/mac-sim.sh --no-build  # download and run the last build
```
Watch mode: don't build on the Mac side. Build on the build host as usual (`scripts/build.sh`); the Mac polls `bin/futbol.prg` every `POLL_SECONDS` (default 5) by sha256 and, on start and on every new build, downloads it, checks the hash, stops the previous `monkeydo` and reruns the app. Each load prints `==> New build <hash> loaded at <time>`. Ctrl-C stops `monkeydo`, uploads the log one last time and exits.
```
~/futbol-sim/mac-sim.sh --watch
POLL_SECONDS=10 ~/futbol-sim/mac-sim.sh --watch
```
Logs: each `monkeydo` run writes `~/futbol-sim/logs/sim-<YYYYmmdd-HHMMSS>.log` on the Mac (first line: build hash and start time). The script uploads it to `~/futbol-sim/logs/` on the build host under the same name and as `~/futbol-sim/logs/latest.log`: every poll cycle in watch mode when the log changed, and on exit in both modes. Read it on the build host with `tail -F ~/futbol-sim/logs/latest.log` (`-F` keeps following when an upload replaces the file). Logs hold only the app's `println` output and simulator output. `--no-upload` keeps them on the Mac only.

All ssh/scp calls share one connection (`ControlPath=~/.ssh/futbol-sim-%C`, `ControlPersist=10m`), so polling does not re-authenticate. If ssh access to the build host stops working (for example expired credentials), watch mode prints warnings and keeps polling; fix your ssh access from the Mac and it picks up again on the next poll. Watch mode uses `BatchMode=yes`, so accept the build host's host key once with a normal run or a plain `ssh` first.

FIT uploads (watch mode): when you save an activity in the simulator it writes a `.fit` file somewhere on the Mac. Every 3rd poll the watcher searches `$TMPDIR`, `/tmp` and `~/Library/Application Support/Garmin/ConnectIQ` (5 levels deep) for `.fit`/`.FIT` files modified after the watcher started. Each new or changed file is copied to `~/futbol-sim/fit/` on the Mac and uploaded to `~/futbol-sim/fit/<YYYYmmdd-HHMMSS>-<name>` on the build host, once (`~/futbol-sim/fit/.uploaded` on the Mac records path, size and mtime). It prints `==> Uploaded FIT <name>`, then builds a match report for it (see [Match report](#match-report)).

Request mailbox (watch mode): the build host can't reach the Mac, so it leaves requests in `~/futbol-sim/requests/<id>.req` and the Mac picks them up on its next poll. A request holds one word from a fixed list; anything else gets `error: unknown action` and nothing runs. The result goes to `~/futbol-sim/results/<id>.txt` (`ok <action> <time>` or `error: <reason>`, plus uploaded files), and the request is then deleted. Use the helper on the build host:
```
scripts/sim-request.sh ping                     # is the watcher alive?
scripts/sim-request.sh screenshot               # simulator window -> ~/futbol-sim/results/<id>.png
scripts/sim-request.sh upload-fit               # search for and upload FIT files now
scripts/sim-request.sh upload-logs              # upload changed logs, plus latest.log
scripts/sim-request.sh report-latest            # match report for the newest uploaded FIT
scripts/sim-request.sh reload --timeout 120     # restart the app on the current build (new log)
```
It waits up to 60 s by default (`--timeout SEC`), prints the result and the `.png` path, and exits non-zero on an error or a timeout. The first screenshot makes macOS ask for Screen Recording permission for your terminal app (System Settings > Privacy & Security > Screen Recording). Grant it and restart the terminal and the watcher; until then captures show only the desktop. If the simulator window is not found, the screenshot is the full screen. `--no-upload` turns off FIT uploads, match reports and requests as well as log uploads.

`DEVDESK` (build host ssh destination, e.g. `user@buildhost`) is required. `REMOTE_DIR` (project path relative to the remote home, default `workplace/futbol-garmin-app`) overrides the default. If ssh fails, check your ssh access to `$DEVDESK` and retry.
## Sideload

1. Connect the watch over USB. It mounts over MTP (on macOS use Android File Transfer or OpenMTP).
2. Copy `bin/futbol.prg` into `GARMIN/APPS` on the watch.
3. Eject the watch, unplug it, and start Futbol from the app list.

## Verify on the watch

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
- The FIT check: Export Original from Garmin Connect, run `tools/fit-check` (task 13.2), and check the map in Garmin Connect on Android. Repeat this and the match check after any change to recording code.

## Memory budget

Requirement 10.5 caps peak memory at 75% of the device's watch-app limit.

| Item | Value | Source |
|---|---|---|
| watchApp `memoryLimit` | 1,048,576 bytes (1 MiB) | `~/.Garmin/ConnectIQ/Devices/vivoactive3m/compiler.json` |
| Budget (75%) | 786,432 bytes | Req 10.5 |

How it is checked:

- `scripts/build.sh release` and `scripts/build.sh test` print the `.prg` size against the budget and print a `WARNING` above 90% of it. The check never fails the build. The `.prg` size is only a proxy.
- Debug builds log `I/FutbolApp: mem peak <bytes> used <bytes>` once a minute from `System.getSystemStats().usedMemory`. Read the peak after a full 2 × 45 minute run in the simulator or from `GARMIN/APPS/LOGS/<APP>.TXT` on the watch.

## Logging

`Log.e/w/i/d(tag, msg)` prints `E/`, `W/`, `I/` or `D/<tag>: <msg>` with `System.println`. `E/`, `W/` and `I/` lines print in every build; `D/` lines only in debug builds.
## FIT check
`tools/fit-check/check.mjs` decodes a FIT file exported from the watch with `@garmin/fitsdk` (pinned to 21.218.0) and checks it against `docs/fit-schema.md` (Requirement 9.7). It needs Node.js 18 or later.
```
cd tools/fit-check && npm ci && cd -
node tools/fit-check/check.mjs <file.fit> [--periods N] [--score on|off]
```
- `--periods N`: Periods played. Default: the number of distinct `period` values on the laps, which must be 1..k with no gaps. A match ended early with End Match has fewer laps than the configured `num_periods`; that difference is reported as INFO.
- `--score on|off`: whether score tracking was on at match start. Without it, `home_score` and `away_score` are reported as info.

Each check prints PASS, FAIL or INFO with a reason: sport = soccer; records about 1 s apart while the timer runs, mostly with positions; lap count = Periods played; timer start and stop events; developer field ids, lap fields (`period`, `stoppage_time`), session fields (`half_length`, `num_periods`, `position`, scores) and no record-level developer fields. The exit code is 0 if all pass, 1 if any fail, 2 for a usage or read error.

`node tools/fit-check/check.mjs --self-test` encodes synthetic soccer activities and checks that the passing and failing cases come out as expected.
Garmin Connect labels for the developer fields come from `garmin/resources/fit/fitContributions.xml` (see `docs/fit-schema.md`). Garmin Connect only shows them for apps installed from the Connect IQ Store; a sideloaded `.prg` still writes the fields, so check them with `tools/fit-check`.
## Match report
`tools/match-report/report.mjs` turns one FIT file into one self-contained HTML page for a phone or laptop browser. It uses the same pinned `@garmin/fitsdk` (21.218.0) and Node.js 18 or later.
```
cd tools/match-report && npm ci && cd -
node tools/match-report/report.mjs <file.fit> [-o out.html] [--units metric|statute]
node tools/match-report/report.mjs --self-test [-o sample.html]
```
What it shows, in the watch's dark theme:
- Header: date and local time, sport, the final score as Home/Away pills (only if score tracking was on), position (None/GK/DEF/MID/FWD), half length and halves played (e.g. `1 of 2` after End Match).
- Totals: playing time (timer time), elapsed time, distance, average and max HR, max speed, calories. Metric by default; `--units statute` for miles and mph.
- Halves: one card per lap with duration, stoppage time, playing time, distance, HR and max speed, plus bars that compare the halves.
- Route: the GPS track as a line (north up, 1:1 aspect, scale bar), or "No GPS track recorded".
- Heart rate and speed charts over the whole match, with timer stop/start and new-period markers. HR zone bands appear when the file holds zones or a max HR.
- Footer: the file name and the `tools/fit-check` results.
Missing values show as `--`. A file that fails the CRC check (e.g. one the simulator was still writing) exits 2 and writes nothing. The page has no scripts and loads nothing from the network: no fonts, CDNs or map tiles, so it works offline and the GPS track stays in the file. Reports are written with mode 600.

On the Mac, `mac-sim.sh --watch` makes a report after every FIT upload. It runs the tool on the build host into `~/futbol-sim/reports/<name>.html`, copies it to `~/futbol-sim/reports/<name>.html` on the Mac and prints `==> Match report: ~/futbol-sim/reports/<name>.html (open it in your browser)`. Open it with `open ~/futbol-sim/reports/<name>.html`, or start the watcher with `OPEN_REPORTS=1` to open each one automatically. A failed report is only a warning. `scripts/sim-request.sh report-latest` on the build host does the same for the newest uploaded FIT file.

How it differs from Garmin Connect: it works for sideloaded builds and simulator runs that never reach Connect, and it shows the app's own developer fields (period, stoppage time, position, score) even though Connect hides them for apps not installed from the Store. The route is a plain line with no map underneath, and there is no account, sync or cloud copy. Connect still has the map view, training effect and history; use it (Export Original) for the on-watch FIT check.
## Future ideas
- Extra time: more than 2 Periods as a setting. Number of Periods is fixed at 2 for now; the core still supports 1–4.
