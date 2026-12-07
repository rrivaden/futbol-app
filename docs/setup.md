# Setting up a new machine

How to restore the development environment from GitHub, for example after the build machine is lost. Versions below are the ones the repository pins or was last verified with (`scripts/`, `android/gradle/`, `apple/`, `tools/*/package.json`, `docs/testing.md`). The Kiro project context (specs in `.kiro/specs/`, steering in `.kiro/steering/`) is in the repository and needs no extra step.

## 1. Clone

```sh
mkdir -p ~/workplace && cd ~/workplace
git clone https://github.com/rrivaden/futbol-app.git futbol-garmin-app
cd futbol-garmin-app
```

`scripts/mac-sim.sh` looks for the project at `workplace/futbol-garmin-app` under the build machine's home directory unless `REMOTE_DIR` is set, so that path keeps the Mac side working without changes. Pushes go over HTTPS (`GIT_TERMINAL_PROMPT=0 git push`; see `.kiro/steering/git-publish.md`).

## 2. Restore the Garmin developer key

`developer_key.der` and `developer_key.pem` in the repository root sign the Connect IQ app. They are git-ignored (`developer_key.*`) and are **not** on GitHub. Restore both files from your secure storage (password manager or vault) into the repository root, with mode 600.

Keep using the same key: the app ID in `garmin/manifest.xml` is tied to it, and updates to the installed or published app must be signed with the same key. `scripts/build.sh key` creates a **new** key only when none exists; use it only for a fresh setup where losing the old signing identity is acceptable. Back up any new key the same way.

`android/debug.keystore` is committed on purpose: it is a debug-only key with a public password (see `docs/testing.md`) and never signs a release build.

## 3. Toolchains

### Garmin app (Linux build machine)

- Connect IQ SDK 9.3.0, selected in the SDK Manager (`~/.Garmin/ConnectIQ/current-sdk.cfg`), or `monkeyc` on `PATH`. `CIQ_HOME` overrides `~/.Garmin/ConnectIQ`.
- The `vivoactive3m` device files, downloaded in the SDK Manager.
- Java, to run `monkeyc`.
- `openssl` (only for `scripts/build.sh key`).
- Docker, for the headless simulator tests. `scripts/build.sh run-tests` builds the image `futbol-ciq-sim:9.3.0` from `tools/sim-docker/Dockerfile` (Ubuntu 22.04, Xvfb) and mounts the SDK read-only.

### Node.js tools

Node.js 18 or later (`engines` in each `package.json`) for `tools/vectorgen/` (vector checks and the generated Garmin tests), `tools/fit-check/` and `tools/match-report/`. Dependencies are pinned in each `package-lock.json`; `scripts/vectors.sh` runs `npm ci` itself, the others need `cd tools/<name> && npm ci` once.

### Android apps (`android/`)

- JDK 21 (Amazon Corretto 21). `scripts/android.sh` uses `JAVA_HOME` if it is a JDK 21, else the newest `~/.local/jdk/*corretto-21*` on Linux, or `/usr/libexec/java_home -v 21` on the Mac (`brew install --cask corretto@21`; never Android Studio's bundled JBR). Gradle toolchain auto-download is off (`android/gradle.properties`).
- Android SDK in `ANDROID_HOME` (default `~/Android/Sdk` on Linux, `~/Library/Android/sdk` on the Mac): command-line tools, platform-tools, and the platform for compileSdk 37.1 (`android/gradle/libs.versions.toml`). `docs/testing.md` ("S3") lists what the Linux machine had installed.
- Gradle comes from the wrapper (`android/gradlew`, Gradle 9.9.3); AGP 9.5.3 and Kotlin 2.4.21 come from the version catalog.
- Emulators (Mac only, for `emu-test`): a Wear OS 7 AVD (`system-images;android-37.0;android-wear-signed;arm64-v8a`, default name `Wear_OS_XL_Round`) and a phone AVD (default `Pixel_3a_API_34`), paired once by hand as described in `docs/testing.md` ("S5").

### Apple apps (`apple/`, Mac only)

- A Mac with Xcode and the watchOS and iOS simulator runtimes (Xcode > Settings > Components). Last verified with Xcode 27.2 and Swift 6.4.2 (`docs/testing.md`, "S1").
- XcodeGen 2.49.0 or later (`brew install xcodegen`); `apple/project.yml` is the source of truth and the generated `Futbol.xcodeproj` is git-ignored.
- The watch simulator "Apple Watch Series 12 (42mm)" with its paired iPhone. The one-time HealthKit grant and simulator details are in `docs/testing.md`.
- No paid developer account: the apps use "Sign to Run Locally" for the simulators.
- On Linux the Apple_Core tests run in Docker with the image `swift:6.4.2-bookworm` (`scripts/apple.sh core-test-docker`).

### Mac simulator link

The Mac reaches the build machine over ssh; the build machine never connects to the Mac. Set `DEVDESK` on the Mac and copy `scripts/mac-sim.sh` to `~/futbol-sim/` as described in `README.md` ("Run in the Mac simulator"). The request mailbox and its build actions (`--allow-build-actions`) are in `docs/testing.md`.

## 4. Build and test

Run every command from the repository root.

| What | Command |
|---|---|
| Garmin release build (`bin/futbol.prg`) | `scripts/build.sh release` |
| Garmin tests, headless in Docker | `scripts/build.sh run-tests-batched` (or `run-tests`) |
| Shared vectors and fixtures | `scripts/vectors.sh check` and `node tools/vectorgen/gen.mjs --self-test` |
| FIT tools | `node tools/fit-check/check.mjs --self-test`, `node tools/match-report/report.mjs --self-test` |
| Android JVM tests, lint, APKs | `scripts/android.sh core-test`, `jvm-test`, `shots`, `lint`, `assemble` |
| Android emulator tests (Mac) | `scripts/android.sh emu-test`, or Mailbox word `android-emu-test` |
| Apple_Core tests on Linux | `scripts/apple.sh core-test-docker` |
| Apple tests (Mac) | `scripts/apple.sh core-test`, `watch-test`, `watch-ui-test`, `ios-test` (Mailbox words `apple-core-test`, `watch-test`, `watch-ui-test`, `ios-test`) |

`scripts/<name>.sh help` lists every command and its environment variables.

### bash 3.2 checks for the Mac scripts

The scripts that run on the Mac must work with macOS `/bin/bash` 3.2. Check them under the local bash and under bash 3.2 in Docker. Mount the repository by its real path: if the home directory is a symlink, the symlinked path gives the container an empty mount and the checks fail with "No such file or directory".

```sh
bash scripts/lib/test-mac-devices.sh
docker run --rm -v "$(realpath .)":/src -w /src bash:3.2 bash scripts/lib/test-mac-devices.sh
```

## 5. What is not in Git

- `developer_key.*`: restore from secure storage (step 2).
- Build output and dependencies, recreated by the builds: `bin/`, `android/.gradle/`, `android/**/build/`, `apple/build/`, `apple/Futbol.xcodeproj/`, `apple/Generated/`, `tools/*/node_modules/`, the generated `garmin/test/Vec*Test.mc` and `shared/fixtures/match-record/generated/`, and the spike build folders.
- Machine-local state: the SDKs and JDKs above, `~/futbol-sim/` (Mailbox requests, results, logs, match reports), emulator AVDs and simulators, `.worktrees/` and new agent workflow files in `.agents/`.
