---
inclusion: always
---

# Multi-platform watch apps: project context

Read this before working on the Wear OS, watchOS or companion apps, or on the scripts that build and test them. The full design is in `.kiro/specs/multi-platform-watch-apps/` (`requirements.md`, `design.md`, `tasks.md`).

## Direction

- The Garmin Connect IQ app (Monkey C, `garmin/`) is being ported to Wear OS and Apple Watch with full feature parity, including extra time, penalties and the sideline features. Each watch app saves the match as a workout in its platform health store (Health Connect on Android, HealthKit on Apple). Android and iOS phone companion apps come with them.
- Settled decisions (recorded in `requirements.md` "Decisions taken by the user" and in `design.md`); do not reopen them, and treat a review that calls them open as wrong:
  - Decision 1: two fully native app families. Kotlin for the Wear OS app and the Android companion (`android/`), Swift for the watchOS app and the iOS companion (`apple/`). No shared source between Garmin, Android and Apple, and no Kotlin Multiplatform; the shared-core option was rejected. "Single location" means one monorepo in which the three families share specs, cross-platform test vectors and fixtures (`shared/`), not source.
  - Decision 2 A: the Garmin app lives in `garmin/` (done).
  - Decision 3 C: extended companions (match sync, history and detail, Health Connect on Android, settings pushed to the watch, live match view, heat map, Garmin FIT import).
- For each new phase, write a design or plan and get it reviewed before implementing.

## Environment

- The main build machine (the "Build_Host" in the docs) is Linux. A Mac is used for watchOS and iOS builds and for the simulators and emulators that need macOS or hardware acceleration.
- There is no physical Wear OS watch or Apple Watch. Test on emulators and simulators only.

## Mac scripts and bash 3.2

- Scripts that run on the Mac (`scripts/mac-sim.sh`, `scripts/android.sh`, `scripts/apple.sh`, `scripts/lib/mac-devices.sh`) must stay compatible with macOS `/bin/bash` 3.2: no `timeout` command (use the scripts' own time-limit helpers), no `mapfile`, no associative arrays.
- Check them on the Linux host under the local bash (4 or later) and under bash 3.2 in Docker (`bash:3.2` image), for example with `scripts/lib/test-mac-devices.sh`. See `docs/setup.md` for the commands.
- Docker bind mounts must use the real path of the repository (`realpath`). If the checkout sits under a symlinked home directory, mounting the symlinked path leaves the container with an empty mount, and nearly every check fails with "No such file or directory". That is a mount problem, not a code failure.

## Mailbox progress

- The Build_Host cannot reach the Mac. It leaves requests in `~/futbol-sim/requests/<id>.req`, and the watcher on the Mac (`mac-sim.sh --watch`) picks them up (see `docs/testing.md`).
- While an action runs, its live output exists only on the Mac, in `~/futbol-sim/results/<id>/action.log` (follow it there with `tail -f`). The Build_Host sees only the pending `.req` file until the action ends; `action.log` and the results folder are uploaded after it finishes. From the Build_Host a slow action looks the same as a stuck one, so ask the person at the Mac to check the log before concluding it hangs.
