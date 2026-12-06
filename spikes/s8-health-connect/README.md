# Spike S8: Health Connect write and read-back (throwaway)

Design: `.kiro/specs/multi-platform-watch-apps/design.md`, "Spikes (phase 0)" row S8 and "Health store mapping". Task 0.8.

A minimal phone app (`minSdk 34`, compileSdk 37.1, `targetSdk 36`, `connect-client` 1.1.0, AGP 9.5.3, Kotlin 2.4.21, Gradle 9.9.3 wrapper, JDK 21 with Java 17 bytecode) with one instrumented test, `S8HealthConnectTest`:

| Test | What it does |
|---|---|
| `t1_environment` | Records API level, fingerprint, `getSdkStatus()` and the granted health permissions; fails unless `SDK_AVAILABLE` |
| `t2_readProbe` | Inserts the fixture, then reads each record type on its own and records `ok` or `denied` per type, and the session's `exerciseRouteResult` class |
| `t3_roundTrip` | Deletes, inserts and reads back by client record id: session (type soccer, title, notes, times, metadata), 2 laps, 240-point route, 2 HR records, 2 speed records, distance, calories. Asserts read equals written |
| `t4_upsert` | Inserts the same records again (same client record ids, version 1) and asserts one record per id; records whether a same-version change and a version-2 change are applied |

The fixture follows the design's mapping: `Metadata.activelyRecorded(Device(TYPE_WATCH), "<matchId>-<kind>-<n>", version)`, one `ExerciseLap` per Period, route only during play, one HR and one speed record per Period, distance and total calories over the Match.

Two product flavors answer "does read-back need `READ_*` declared?":

- `writeonly` (`…spike.s8.writeonly`) declares and is granted only the six `WRITE_*` permissions of `HealthConnectWriter`.
- `readback` (`…spike.s8.readback`) also declares and is granted `READ_EXERCISE`, `READ_EXERCISE_ROUTE`, `READ_HEART_RATE`, `READ_SPEED`, `READ_DISTANCE`, `READ_TOTAL_CALORIES_BURNED`.

Findings are logged as `S8 RESULT key=value` (logcat tag `S8`). No coordinates, HR values or scores are logged.

## Run on the Mac

1. Android Studio Device Manager: create and start a phone AVD, API 34 or later (Health Connect is built in), arm64 image. A Google APIs or Google Play image both work for S8.
2. Make sure `adb` is on `PATH` (`$ANDROID_HOME/platform-tools`) and `adb devices` lists exactly one device (or set `ANDROID_SERIAL`).
3. Build and run. The build needs a JDK 21 (`run-s8.sh` takes `JAVA_HOME` if it is 21, else Android Studio's bundled JBR, else `/usr/libexec/java_home -v 21`) and the Android SDK with platform 37.1 (`ANDROID_HOME`, default `~/Library/Android/sdk`). From the Build_Host: `scripts/sim-request.sh spike-s8` (the Mac watcher must run with `--allow-build-actions`, see `docs/testing.md`). By hand on the Mac:
   ```sh
   cd spikes/s8-health-connect
   ./run-s8.sh
   ```
   With no device running, the script starts the first existing API 34+ arm64 phone AVD headless and waits for boot. Anything missing (Android Studio, adb, JDK 21, SDK platform 37.1 without an accepted license, the emulator, an AVD) ends with one `needs-user:` result listing the Android Studio steps (exit 3); do them and run again.
   To use APKs built elsewhere (for example on the Build_Host once spike S3 has a working Android build), put the four APKs in one directory and run `APK_DIR=/that/dir ./run-s8.sh`. Gradle writes them to `app/build/outputs/apk/{writeonly,readback}/debug/` and `app/build/outputs/apk/androidTest/{writeonly,readback}/debug/`.
4. By hand, results go to `results/<timestamp>/`; send it back (at least `summary.txt`). Through the Mailbox they go to `FUTBOL_RESULT_DIR` and are uploaded to `~/futbol-sim/results/<id>/` on the Build_Host. It also holds `environment.txt`, `build.log`, and per variant `-install.txt`, `-grant.txt` (each `pm grant` result), `-permstate.txt`, `-instrument.txt` (raw `am instrument -r` output) and `-logcat.txt`.

The script uninstalls both variants first so grants start fresh. Test data stays in Health Connect after the run (visible in Settings > Health Connect); the next run deletes it before inserting.

## Reading the result

- `writeonly` passes: read-back of the app's own records needs no `READ_*` declared, and task 6.6 runs against the normal manifest.
- `writeonly` fails with `denied` and `readback` passes: task 6.6 adds a debug-only manifest (`src/debug/AndroidManifest.xml` in `:phone`) with the `READ_*` permissions, and its test setup grants them with `pm grant`.
- S8 passes when `round_trip=equal` and `upsert=no duplicate` hold in at least one variant.
- `upsert.same_version_change_applied` tells whether an upsert with an equal `clientRecordVersion` overwrites (`true`) or is ignored (`false`). The 2026-12-01 run on API 34 gave `true`; results are in `docs/testing.md`, "Spike S8".
